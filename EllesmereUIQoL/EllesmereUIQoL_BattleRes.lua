if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIQoL_BattleRes.lua
--  Runtime for the BattleRes icon. Polls GetSpellCharges(20484) and shows
--  the shared raid brez pool (charges + recharge timer) as a single icon.
-------------------------------------------------------------------------------

local _, ns = ...

local BREZ_SPELL_ID = 20484  -- Rebirth -- canonical shared brez pool spell ID

local SHAPE_MASKS = EllesmereUI.SHAPE_MASKS

-- Sits under EllesmereUIQoLDB.profile.battleRes so we don't clobber the
-- existing cursor / QoL feature data that already lives in that SavedVariable.
local defaults = {
    profile = {
        battleRes = {
            enabled        = true,
            visibility     = "MPLUS_AND_RAID",  -- MPLUS_AND_RAID | MPLUS | RAID | NEVER
            displayMode    = "icon",  -- icon | text ("2 | 4:14" line)
            iconSize       = 40,
            iconZoom       = 11,   -- percent
            shape          = "none",
            borderSize     = "thin",  -- none / thin / normal / heavy / strong
            borderColor    = { r = 0, g = 0, b = 0, a = 1 },
            borderUseClass = false,
            durationSize   = 12,
            durationOffsetX = 0,
            durationOffsetY = 0,
            countSize      = 11,
            countOffsetX   = 0,
            countOffsetY   = 0,
            desaturateNoCharges = true,  -- grey the icon at 0 charges (icon display only)
            textSize       = 14,
            textCountColor = { r = 1, g = 1, b = 1 },
            textTimerColor = { r = 1, g = 1, b = 1 },
            font           = "__global",  -- key into the shared font registry
            outlineMode    = "__global",  -- __global | none (shadow) | outline | thick
            pos            = nil,  -- { centerX, centerY } stored after first move
        },
        -- Bloodlust Tracker: additive sibling of battleRes. Stores ONLY its own keys
        -- here (enable, visibility, position). Appearance keys are left out on purpose
        -- so the runtime/options proxy-read through to the current battleRes values
        -- until the user overrides a setting on the tracker (the same "starts
        -- identical, can diverge" model used for raid/party frames). This keeps
        -- existing battleRes settings completely untouched for current users.
        bloodlust = {
            enabled    = true,
            visibility = "NEVER",  -- MPLUS_AND_RAID | MPLUS | RAID | NEVER
            pos        = nil,      -- { centerX, centerY } stored after first move
            -- Show Sated / Show Ready: independent toggles. Own keys, never proxied to
            -- battleRes (which has no ready state). Sated on / Ready off = the
            -- pre-existing behaviour (countdown only, hidden once it expires).
            showSated    = true,
            showReady    = false,
            readySize    = 12,
            readyColor   = { r = 1, g = 1, b = 1 },
            readyOffsetX = 0,
            readyOffsetY = 0,
            desaturateSated = true,  -- own key, independent of battleRes.desaturateNoCharges
        },
    },
}

local addon = {}
addon.db = nil
local function P()
    return addon.db and addon.db.profile and addon.db.profile.battleRes
end

local frame, iconTex, borderTex, durationFS, countFS, cooldownFrame, textFS

-- Options-page live preview: forces the icon on screen for as long as the owning
-- page is. Real charge data is used whenever the brez pool reports any; outside
-- a raid or key it reports none, so PollCharges falls back to the stand-in below
-- rather than previewing an icon with no count and no timer.
local _previewOwner
local function _previewActive()
    return _previewOwner ~= nil and _previewOwner:IsVisible() and true or false
end

local function IsTextMode()
    local p = P()
    return (p and p.displayMode) == "text"
end

-------------------------------------------------------------------------------
--  Font resolution -- mirrors the Chat module's font / outline settings:
--  "__global" follows the EUI global font defaults, a named key resolves
--  through the shared font registry, and outline overrides stay slug-gated.
-------------------------------------------------------------------------------
local function GetBrezFont()
    local p = P()
    local key = (p and p.font) or "__global"
    if key ~= "__global" and EllesmereUI and EllesmereUI.ResolveFontName then
        local path = EllesmereUI.ResolveFontName(key)
        if path then return path end
    end
    return (EllesmereUI.GetFontPath("extras")) or STANDARD_TEXT_FONT
end

local function GetBrezOutline()
    local p = P()
    local mode = (p and p.outlineMode) or "__global"
    if mode == "outline" then return (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG" end
    if mode == "thick" then return (EllesmereUI.SlugFlag("THICKOUTLINE, SLUG")) or "THICKOUTLINE, SLUG" end
    if mode == "none" then return "" end
    return (EllesmereUI.GetFontOutlineFlag("qol"))
        or (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG"
end

-- ONLY the text display ("2 | 4:14") routes through this; the icon's
-- duration / count texts keep the fixed house style via SetBrezIconFont
-- below. Empty flags = Drop Shadow mode, primed via FontObject (instance
-- shadow setters do not render).
local function SetBrezFont(fs, size)
    if not fs then return end
    local flags = GetBrezOutline()
    EllesmereUI.PrimeFontShadow(fs, flags == "")
    fs:SetFont(GetBrezFont(), size, flags)
end

-- Icon-mode duration / count texts: fixed module font + forced crisp
-- outline (slug-gated), untouched by the Font / Font Outline settings.
local function SetBrezIconFont(fs, size)
    if not fs then return end
    fs:SetFont((EllesmereUI.GetFontPath("extras")) or STANDARD_TEXT_FONT, size, (EllesmereUI.SlugFlag("OUTLINE, SLUG")) or "OUTLINE, SLUG")
end

-------------------------------------------------------------------------------
--  Shape application
-------------------------------------------------------------------------------
local BORDER_PX = { none = 0, thin = 1, normal = 2, heavy = 3, strong = 4 }

local function _resolveBorderColor(p)
    if p.borderUseClass then
        local _, ct = UnitClass("player")
        local cc = ct and EllesmereUI.GetOwnClassColor(ct)
        if cc then return cc.r, cc.g, cc.b, 1 end
    end
    local c = p.borderColor
    if c then return c.r or 0, c.g or 0, c.b or 0, c.a or 1 end
    return 0, 0, 0, 1
end

-- Snap a config-driven layout offset onto the pixel grid. The frame's own edges
-- and center are snapped already (ApplyShape / ApplyPosition), so snapping the
-- offset is what keeps the child anchored to it on the grid too.
local function _snapOff(v)
    local PP = EllesmereUI and EllesmereUI.PP
    if PP and PP.Snap then return PP.Snap(v) end
    return v
end

-- The border's Gradient (borderGradientEnabled / borderGradientDir /
-- borderGradientColor, off by default): from the border color to the
-- Gradient color, or to the player's class color while its End mode
-- (borderGradientEndMode, unset or false = the picked color) is "class".
-- Returns the direction and the end color while it is on, else nil. Shared
-- with the Bloodlust tracker, which reads the same keys through its own proxy.
local function _gradientEnd(on, dir, gc, endMode)
    if not on then return nil end
    local er, eg, eb = gc and gc.r or 0.20, gc and gc.g or 0.20, gc and gc.b or 0.80
    if endMode then er, eg, eb = EllesmereUI.GradientEndColor(endMode, nil, nil, er, eg, eb) end
    return dir == "VERTICAL" and "VERTICAL" or "HORIZONTAL", er, eg, eb
end
ns.QoL_GradientEnd = _gradientEnd

-- A PP edge border's Gradient, over the flat color PP.UpdateBorder has just
-- written (which also takes an earlier Gradient off). dir nil: none.
local function _paintEdgeGradient(host, r, g, b, a, dir, er, eg, eb)
    if not dir then return end
    EllesmereUI.GetBorderGradientPainter("solid")(host, r, g, b, er, eg, eb, a, dir)
end
ns.QoL_PaintEdgeGradient = _paintEdgeGradient

-- Custom-shape outline: the shape's mask grown by the border size and filled with
-- the border color behind the masked icon, leaving a ring exactly that thick.
-- dir, er, eg, eb: the border's Gradient (dir nil: the flat color). Every write
-- of the outline's color goes through the painter's Solid.
local function _applyShapeOutline(host, shape, bs, r, g, b, a, dir, er, eg, eb)
    local t = host._euiOutline
    local maskPath = shape and EllesmereUI.SHAPE_MASKS[shape]
    local PP = EllesmereUI and EllesmereUI.PP
    if not (maskPath and PP) or bs <= 0 then
        if t then t:Hide() end
        return
    end
    if not t then
        t = host:CreateTexture(nil, "BACKGROUND", nil, 7)
        host._euiOutlineMask = host:CreateMaskTexture()
        t:AddMaskTexture(host._euiOutlineMask)
        host._euiOutline = t
    end
    local m = host._euiOutlineMask
    -- The mask's opening is its middle (128 - 2 * inset) / 128: grow it by bs over
    -- that ratio so the outline reaches bs pixels past the icon's own edge.
    local inset = EllesmereUI.SHAPE_INSETS[shape] or 17
    local grow = _snapOff(PP.FromPixels(bs * 128 / (128 - 2 * inset)))
    m:ClearAllPoints()
    m:SetPoint("TOPLEFT", host, "TOPLEFT", -grow, grow)
    m:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", grow, -grow)
    m:SetTexture(maskPath, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    t:ClearAllPoints()
    t:SetAllPoints(m)
    EllesmereUI.Gradient.Solid(t, dir, r, g, b, a, er, eg, eb, a)
    t:Show()
end
-- Shared with the Bloodlust tracker (this file loads first).
ns.QoL_ApplyShapeOutline = _applyShapeOutline

-------------------------------------------------------------------------------
--  The square icon's border (Icon Shape None or Cropped), shared with the
--  Bloodlust tracker. Border Style (borderTexture, unset = Solid): Solid is
--  the PP edge strips on the icon frame, exactly as before; any other style
--  draws through EllesmereUI.ApplyBorderStyle on a child frame of the icon,
--  made the first time such a style is picked ("battleres" registry, the
--  action button tuning, sized by the same None..Strong word; borderBehind
--  puts it under the icon). Corner Radius (borderCornerRadius, unset = square)
--  rounds the icon, its swipe and the border through
--  EllesmereUI.RoundAuraCorners on Solid, Glow and Shadow above size 0, with
--  the pixel grid refit while it is on. Nothing is made while both are unset.
-------------------------------------------------------------------------------
local function _styleHost(host)
    local t = host._euiStyleBorder
    if not t then
        t = CreateFrame("Frame", nil, host)
        t:SetAllPoints(host)
        t:EnableMouse(false)
        host._euiStyleBorder = t
    end
    return t
end

-- The rounding pass from the arguments the last style pass kept on the host
-- (also the pixel grid refit: the strips took new widths).
local function _roundIcon(host)
    local radius = host._qolRRadius or 0
    local st = EllesmereUI.RoundAuraCorners(host, host, host._qolRIcon, host._qolRCd, host._qolRBorder,
        radius, host._qolRW, host._qolRH, host._qolRTex)
    local cd = host._qolRCd
    if st then
        EllesmereUI.TrackRoundedBorderColor(st, host._qolRBorder)
        -- A style pass anchors the swipe to the icon again: back on the rounded cell.
        if cd then EllesmereUI.ApplyRoundedIconSwipe(cd, st) end
    end
    local refit = st and _roundIcon or nil
    if (refit and true or nil) ~= host._qolRRefit then
        EllesmereUI.RegisterPxReapply(host, refit)
        host._qolRRefit = refit and true or nil
    end
end

-- A custom shape or the text display: the styled border hides and a rounded
-- icon goes square (its swipe back on the icon, untextured).
local function _squareBorderOff(host)
    if host._euiStyleBorder then host._euiStyleBorder:Hide() end
    local st = host.auraRound
    if st and st.on then
        host._qolRRadius = 0
        _roundIcon(host)
    end
end
ns.QoL_SquareBorderOff = _squareBorderOff

-- host: the icon frame (its PP strips, the styled border's parent, the
-- rounding's owner); icon / cd: its texture and cooldown; w, h: its size;
-- level: the PP strips' pinned level (nil = left as made); word: the size
-- (None..Strong); tex: the style; behind: under the icon; radius: Corner
-- Radius; r, g, b, a: the border color; dir, er, eg, eb: its Gradient (dir
-- nil: flat).
local function _applySquareBorder(host, icon, cd, w, h, level, word, tex, behind, radius,
    r, g, b, a, dir, er, eg, eb)
    local PP = EllesmereUI.PP
    local bs = BORDER_PX[word or "thin"] or 1
    if not tex or tex == "" then tex = "solid" end
    local styled = bs > 0 and tex ~= "solid"
    if not PP.GetBorders(host) then PP.CreateBorder(host, 0, 0, 0, 1, 1, "OVERLAY", 2) end
    if level then
        local brd = PP.GetBorders(host)
        if brd then brd:SetFrameLevel(level) end
    end
    if bs > 0 and not styled then
        PP.UpdateBorder(host, bs, r, g, b, a)
        PP.ShowBorder(host)
        _paintEdgeGradient(host, r, g, b, a, dir, er, eg, eb)
    else
        PP.HideBorder(host)
    end
    local border = host
    if styled then
        local sh = _styleHost(host)
        sh:SetFrameLevel(behind and math.max(0, host:GetFrameLevel() - 1) or level or (host:GetFrameLevel() + 1))
        -- A set Gradient stays through the restyle while it is on; a style
        -- without a painter keeps the flat color.
        local paint = dir and EllesmereUI.GetBorderGradientPainter(tex) or nil
        EllesmereUI.ApplyBorderStyle(sh, bs, r, g, b, a, tex, nil, nil, nil, nil,
            "battleres", word or "thin", nil, nil, paint and true or nil)
        if paint then paint(sh, r, g, b, er, eg, eb, a, dir) end
        border = sh
    elseif host._euiStyleBorder then
        host._euiStyleBorder:Hide()
    end
    local round = radius and radius > 0 and bs > 0 and EllesmereUI.RoundedStyleOK(tex)
    local st = host.auraRound
    if round or (st and st.on) then
        host._qolRIcon, host._qolRCd, host._qolRBorder = icon, cd, border
        host._qolRRadius, host._qolRW, host._qolRH, host._qolRTex = round and radius or 0, w, h, tex
        _roundIcon(host)
    end
end
ns.QoL_ApplySquareBorder = _applySquareBorder

local function ApplyShape()
    if not frame then return end
    local p = P()
    if not p then return end

    local PP = EllesmereUI and EllesmereUI.PP
    local shape = p.shape or "none"
    local bs = BORDER_PX[p.borderSize or "thin"] or 1

    -- Frame sizing: square by default; "cropped" is (1 - 2 x Adjust Crop) as
    -- tall as wide (iconCropPercent, unset = 10: 80%).
    local size = p.iconSize or 40
    local fw, fh = size, size
    if shape == "cropped" then fh = EllesmereUI.CropHeight(size, p.iconCropPercent) end
    if PP and PP.Snap then fw, fh = PP.Snap(fw), PP.Snap(fh) end
    frame:SetSize(fw, fh)
    iconTex:ClearAllPoints()
    iconTex:SetAllPoints(frame)

    -- Cooldown swirl: covers the icon area.
    if cooldownFrame then
        cooldownFrame:ClearAllPoints()
        cooldownFrame:SetAllPoints(frame)
    end

    -- Duration text (centered) and count text (bottom-right) -- positioned for
    -- every shape since the early-return below would otherwise skip them.
    SetBrezIconFont(durationFS, p.durationSize or 12)
    durationFS:ClearAllPoints()
    durationFS:SetPoint("CENTER", frame, "CENTER",
        _snapOff(p.durationOffsetX or 0), _snapOff(p.durationOffsetY or 0))

    SetBrezIconFont(countFS, p.countSize or 11)
    countFS:ClearAllPoints()
    countFS:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT",
        _snapOff(-2 + (p.countOffsetX or 0)), _snapOff(2 + (p.countOffsetY or 0)))

    -----------------------------------------------------------------------
    --  BASE CASE: "none" or "cropped" -- plain texture, no mask
    -----------------------------------------------------------------------
    if shape == "none" or shape == "cropped" then
        if iconTex._mask then
            -- Remove the mask from the cooldown swipe and reset its
            -- swipe texture BEFORE we nil out the mask reference.
            -- Otherwise the swipe stays cropped to the previous shape.
            if cooldownFrame and not cooldownFrame:IsForbidden() then
                pcall(cooldownFrame.RemoveMaskTexture, cooldownFrame, iconTex._mask)
                if cooldownFrame.SetSwipeTexture then
                    pcall(cooldownFrame.SetSwipeTexture, cooldownFrame, "")
                end
            end
            iconTex:RemoveMaskTexture(iconTex._mask)
            iconTex._mask:SetTexture(nil)
            iconTex._mask:ClearAllPoints()
            iconTex._mask:SetSize(0.001, 0.001)
            iconTex._mask:Hide()
            iconTex._mask = nil
        end
        borderTex:Hide()  -- shape-border atlas is for custom shapes only
        _applyShapeOutline(frame, nil, 0)

        local z = (p.iconZoom or 11) / 100
        if shape == "cropped" then
            -- Only the top and bottom are cut, the art keeps its proportions.
            iconTex:SetTexCoord(EllesmereUI.CropTexCoords(z, p.iconCropPercent))
        elseif z > 0 then
            iconTex:SetTexCoord(z, 1 - z, z, 1 - z)
        else
            iconTex:SetTexCoord(0, 1, 0, 1)
        end

        -- The border (Border Style, Corner Radius): the PP strips for Solid.
        -- Pinned above the swipe (cooldownFrame is frame + 1), as Bloodlust.
        local r, g, b, a = _resolveBorderColor(p)
        _applySquareBorder(frame, iconTex, cooldownFrame, fw, fh, frame:GetFrameLevel() + 2, p.borderSize, p.borderTexture,
            p.borderBehind, p.borderCornerRadius, r, g, b, a,
            _gradientEnd(p.borderGradientEnabled, p.borderGradientDir, p.borderGradientColor,
                p.borderGradientEnabled and p.borderGradientEndMode))
        return
    end

    -----------------------------------------------------------------------
    --  CUSTOM SHAPE: apply mask + shape-matching border overlay
    -----------------------------------------------------------------------
    if PP then PP.HideBorder(frame) end
    _squareBorderOff(frame)

    local maskPath = SHAPE_MASKS[shape]
    if maskPath then
        if not iconTex._mask then
            iconTex._mask = frame:CreateMaskTexture()
            iconTex._mask:SetAllPoints(iconTex)
            iconTex:AddMaskTexture(iconTex._mask)
        end
        iconTex._mask:SetTexture(maskPath, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        iconTex._mask:Show()
        iconTex:SetTexCoord(0, 1, 0, 1)
        -- Crop the cooldown swipe to the same shape (matches action bar
        -- behavior). Adds the icon's mask to the cooldown frame and uses
        -- the mask path as the swipe texture so the spinning swipe
        -- follows the custom outline rather than a square.
        if cooldownFrame and not cooldownFrame:IsForbidden() then
            pcall(cooldownFrame.AddMaskTexture, cooldownFrame, iconTex._mask)
            if cooldownFrame.SetSwipeTexture then
                pcall(cooldownFrame.SetSwipeTexture, cooldownFrame, maskPath)
            end
        end
    elseif cooldownFrame and not cooldownFrame:IsForbidden() then
        -- Default shape: remove any prior mask + restore default swipe.
        if iconTex._mask then
            pcall(cooldownFrame.RemoveMaskTexture, cooldownFrame, iconTex._mask)
        end
        if cooldownFrame.SetSwipeTexture then
            pcall(cooldownFrame.SetSwipeTexture, cooldownFrame, "")
        end
    end

    borderTex:Hide()
    local r, g, b, a = _resolveBorderColor(p)
    _applyShapeOutline(frame, shape, bs, r, g, b, a,
        _gradientEnd(p.borderGradientEnabled, p.borderGradientDir, p.borderGradientColor,
            p.borderGradientEnabled and p.borderGradientEndMode))

end

-------------------------------------------------------------------------------
--  Text display -- "2 | 4:14" (charges, then time until the next charge).
--  Alternative to the icon, toggled via displayMode; shares the same frame,
--  position, visibility, and unlock element.
-------------------------------------------------------------------------------
local _cntPfx, _timPfx = EllesmereUI.COLOR_CODES.WHITE, EllesmereUI.COLOR_CODES.WHITE
local _txtCount, _txtTime, _txtZero

local function _colorPrefix(c)
    return EllesmereUI.HexColor((c and c.r) or 1, (c and c.g) or 1, (c and c.b) or 1)
end

-- Compose the line only when a part actually changed (once per second while
-- recharging). The separator pipe is escaped as || for the renderer; the
-- count goes red at 0 charges, matching the icon display's count text.
local function _setTextDisplay(countStr, timeStr, isZero)
    if not textFS then return end
    if countStr == _txtCount and timeStr == _txtTime and isZero == _txtZero then return end
    _txtCount, _txtTime, _txtZero = countStr, timeStr, isZero
    local cpfx = isZero and "|cffff3333" or _cntPfx
    if timeStr ~= "" then
        textFS:SetFormattedText("%s%s|r |cffa6a6a6|||r %s%s|r", cpfx, countStr, _timPfx, timeStr)
    else
        textFS:SetFormattedText("%s%s|r", cpfx, countStr)
    end
end

-- Font, colors, and the frame's nominal box (read by the unlock mover).
-- Runs on settings changes only. While hidden the measurement uses a
-- placeholder string; live polling overwrites it the moment the tracker
-- shows (UpdateVisibility polls immediately on Show).
local function ApplyText()
    local p = P()
    if not p or not textFS then return end
    _cntPfx = _colorPrefix(p.textCountColor)
    _timPfx = _colorPrefix(p.textTimerColor)
    SetBrezFont(textFS, p.textSize or 14)
    -- Drop the dedupe caches so the next compose re-renders with new colors
    -- (the ticker repaints within half a second while shown).
    _txtCount, _txtTime, _txtZero = nil, nil, nil
    if not frame:IsShown() then
        _setTextDisplay("2", "4:14", false)
    end
    local w = textFS:GetStringWidth() or 0
    local h = textFS:GetStringHeight() or 0
    if w < 1 then w = (p.textSize or 14) * 4 end
    if h < 1 then h = p.textSize or 14 end
    local tw, th = math.ceil(w) + 4, math.ceil(h) + 2
    local PPt = EllesmereUI and EllesmereUI.PP
    if PPt and PPt.Snap then tw, th = PPt.Snap(tw), PPt.Snap(th) end
    frame:SetSize(tw, th)
end

-------------------------------------------------------------------------------
--  Position
-------------------------------------------------------------------------------
local function ApplyPosition()
    if not frame then return end
    local p = P()
    if not p then return end
    frame:ClearAllPoints()
    local pos = p.pos
    local cx = (pos and pos.centerX) or 0
    local cy = (pos and pos.centerY) or 200
    local PPp = EllesmereUI and EllesmereUI.PP
    if PPp and PPp.SnapCenterForDim then
        cx = PPp.SnapCenterForDim(cx, frame:GetWidth())
        cy = PPp.SnapCenterForDim(cy, frame:GetHeight())
    end
    frame:SetPoint("CENTER", UIParent, "CENTER", cx, cy)
end

-------------------------------------------------------------------------------
--  Visibility -- driven by encounter / keystone events, not polling.
-------------------------------------------------------------------------------
local _state = {
    inEncounter     = false,
    encounterIsRaid = false,
    inChallenge     = false,
}

-- Keystone/encounter state writers, shared with the Bloodlust tracker through
-- ns (this file loads first). Each icon passes its own state table.

local function _activeKeystoneLevel()
    -- IsChallengeModeActive only returns true when the timer is running,
    -- not just from having a keystone in bags inside a dungeon.
    if not C_ChallengeMode then return nil end
    if not C_ChallengeMode.IsChallengeModeActive or not C_ChallengeMode.IsChallengeModeActive() then
        return nil
    end
    if C_ChallengeMode.GetActiveKeystoneInfo then
        local lvl = C_ChallengeMode.GetActiveKeystoneInfo()
        return (lvl and lvl > 0) and lvl or nil
    end
    return nil
end

-- Re-read encounter and keystone state directly (zone-in, or events re-registered).
function ns.RefreshInstanceState(st)
    st.inEncounter = C_InstanceEncounter.IsEncounterInProgress() or false
    if st.inEncounter then
        local _, instanceType = GetInstanceInfo()
        st.encounterIsRaid = (instanceType == "raid")
    else
        st.encounterIsRaid = false
    end
    st.inChallenge = _activeKeystoneLevel() ~= nil
end

-- Mirrors EllesmereUIMythicTimer's keystone events plus ENCOUNTER_START/END
-- for raid bosses. Other events are ignored.
function ns.ApplyInstanceEvent(st, event)
    if event == "ENCOUNTER_START" then
        st.inEncounter = true
        local _, instanceType = GetInstanceInfo()
        st.encounterIsRaid = (instanceType == "raid")
    elseif event == "ENCOUNTER_END" then
        st.inEncounter = false
        st.encounterIsRaid = false
    elseif event == "CHALLENGE_MODE_START" or event == "WORLD_STATE_TIMER_START" then
        st.inChallenge = _activeKeystoneLevel() ~= nil
    elseif event == "CHALLENGE_MODE_COMPLETED"
        or event == "CHALLENGE_MODE_RESET"
        or event == "WORLD_STATE_TIMER_STOP" then
        st.inChallenge = false
    elseif event == "PLAYER_ENTERING_WORLD" then
        ns.RefreshInstanceState(st)
    end
end

local function ShouldShow()
    local p = P()
    if not p or not p.enabled then return false end
    local v = p.visibility or "MPLUS_AND_RAID"
    if v == "NEVER" then return false end
    -- Options preview: forced on screen while the page is up, skipping the instance
    -- and M+/raid gates below -- the point is to configure it from anywhere.
    if _previewActive() then return true end

    -- Hard gate: must be in a party or raid instance. Prevents any stuck state from
    -- showing the icon in town/open world. Unlock mode relies on the overlay mover for
    -- positioning feedback, so we never force-show the real icon here -- it would
    -- persist past an "exit without saving" since DoClose doesn't re-run visibility.
    local _, instanceType = GetInstanceInfo()
    if instanceType ~= "party" and instanceType ~= "raid" then return false end

    local wantMPlus = (v == "MPLUS_AND_RAID" or v == "MPLUS")
    local wantRaid  = (v == "MPLUS_AND_RAID" or v == "RAID")
    if wantMPlus and _state.inChallenge then return true end
    if wantRaid and _state.inEncounter and _state.encounterIsRaid then return true end
    return false
end

-------------------------------------------------------------------------------
--  Polling
-------------------------------------------------------------------------------
local function FormatTime(s)
    if not s or s <= 0 then return "" end
    local m = math.floor(s / 60)
    local sec = math.floor(s % 60)
    return string.format("%d:%02d", m, sec)
end
-- Shared with the Bloodlust tracker (identical display contract; this file
-- loads first).
ns.FormatTime = FormatTime

-- WoW Forever has no shared battle res charge pool, so the indicator does not
-- exist there: the shared helpers above stay defined, and nothing below runs
-- (no DB, frame, events, unlock mover or _G._EUI_BattleRes_* hooks), even when
-- a saved or imported profile has it enabled. Every reader of those hooks
-- nil-guards, and the options section and Fonts rows are not built there.
if EllesmereUI.IS_FOREVER then return end

-- The textured Border Styles of both icons (_applySquareBorder): the action
-- button tuning, keyed by the None..Strong size word they store.
EllesmereUI.RegisterBorderDefaults("battleres", EllesmereUI.BORDER_DEFAULTS_BUTTONS)

local _lastCountText, _lastDurText, _lastCountColor
local function _setCount(s, isZero)
    if s ~= _lastCountText then
        countFS:SetText(s)
        _lastCountText = s
    end
    local key = isZero and "zero" or "ok"
    if key ~= _lastCountColor then
        if isZero then countFS:SetTextColor(1, 0.2, 0.2, 1)
        else           countFS:SetTextColor(1, 1, 1, 1) end
        _lastCountColor = key
    end
end
local function _setDur(s)
    if s ~= _lastDurText then
        durationFS:SetText(s)
        _lastDurText = s
    end
end
local _lastDesat = false
local function _setDesat(want)
    want = want and true or false
    if want ~= _lastDesat then
        iconTex:SetDesaturated(want)
        _lastDesat = want
    end
end

-- Options preview stand-in. The shared brez pool only reports charges inside a
-- raid or key, and BREZ_SPELL_ID is Rebirth, so for most characters in most
-- places GetSpellCharges returns nothing and the preview would be a bare icon --
-- exactly the two texts the Count and Duration options tune. Same placeholder
-- count ApplyText measures with, plus a looping countdown.
local _previewExpiry = 0
local function _showPreviewCharges()
    if _previewExpiry <= GetTime() then
        -- Once per cycle: re-setting the SAME values each poll is idempotent, but
        -- re-setting new ones would restart the swipe animation twice a second.
        _previewExpiry = GetTime() + 90
        if cooldownFrame then cooldownFrame:SetCooldown(GetTime(), 90) end
    end
    local timeText = FormatTime(_previewExpiry - GetTime())
    if IsTextMode() then
        _setTextDisplay("2", timeText, false)
        return
    end
    _setCount("2", false)
    _setDur(timeText)
    _setDesat(false)
end

local function PollCharges()
    if not frame then return end
    local textMode = IsTextMode()
    local info = C_Spell and C_Spell.GetSpellCharges and C_Spell.GetSpellCharges(BREZ_SPELL_ID)
    if not info or not info.maxCharges then
        if _previewActive() then return _showPreviewCharges() end
        if textMode then
            _setTextDisplay("", "", false)
        else
            _setCount("", false); _setDur(""); _setDesat(false)
        end
        return
    end
    local charges, maxCharges = info.currentCharges, info.maxCharges
    local start, dur = info.cooldownStartTime, info.cooldownDuration
    local recharging = charges < maxCharges and start and dur and dur > 0
    local timeText = ""
    if recharging then
        local remaining = (start + dur) - GetTime()
        timeText = remaining > 0 and FormatTime(remaining) or ""
    end

    if textMode then
        _setTextDisplay(tostring(charges), timeText, charges <= 0)
        return
    end

    _setCount(tostring(charges), charges <= 0)
    _setDur(timeText)
    local p = P()
    _setDesat(p and p.desaturateNoCharges ~= false and charges <= 0)
    if cooldownFrame then
        if recharging then
            cooldownFrame:SetCooldown(start, dur)
        else
            cooldownFrame:Clear()
        end
    end
end

-- Ticker only runs while the icon is actually visible.
local _ticker
local function UpdateVisibility()
    if not frame then return end
    if ShouldShow() then
        if not frame:IsShown() then frame:Show() end
        if not _ticker then
            _ticker = C_Timer.NewTicker(0.5, PollCharges)
        end
        PollCharges()
    else
        if frame:IsShown() then frame:Hide() end
        if _ticker then _ticker:Cancel(); _ticker = nil end
        -- Preview just ended: drop the stand-in swipe and texts so no later path
        -- can surface them as if they were real charge data.
        if _previewExpiry ~= 0 and not _previewActive() then
            _previewExpiry = 0
            if cooldownFrame then cooldownFrame:Clear() end
            if IsTextMode() then
                _setTextDisplay("", "", false)
            else
                _setCount("", false); _setDur("")
            end
        end
    end
end
_G._EUI_BattleRes_UpdateVisibility = UpdateVisibility

-- The options page hands us its frame on build; _previewActive() takes it from there.
function _G._EUI_BattleRes_SetPreviewOwner(f)
    _previewOwner = f
    _previewExpiry = 0  -- every visit starts a fresh stand-in countdown
    UpdateVisibility()
end

-------------------------------------------------------------------------------
--  Frame creation
-------------------------------------------------------------------------------
local function CreateBrezFrame()
    if frame then return frame end
    frame = CreateFrame("Frame", "EllesmereUIBattleResIcon", UIParent)
    frame:SetFrameStrata("MEDIUM")
    frame:SetSize(40, 40)
    frame:Hide()

    iconTex = frame:CreateTexture(nil, "ARTWORK")
    iconTex:SetAllPoints(frame)
    local brezIcon
    if C_Spell and C_Spell.GetSpellTexture then
        brezIcon = C_Spell.GetSpellTexture(BREZ_SPELL_ID)
    end
    iconTex:SetTexture(brezIcon or 136080)
    iconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    borderTex = frame:CreateTexture(nil, "OVERLAY")
    borderTex:Hide()

    cooldownFrame = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
    cooldownFrame:SetAllPoints(frame)
    cooldownFrame:SetDrawEdge(false)
    cooldownFrame:SetHideCountdownNumbers(true)  -- we render our own duration text
    cooldownFrame:SetFrameLevel(frame:GetFrameLevel() + 1)

    -- Texts on frame + 3, above the border (frame + 2); a child of the swipe so
    -- they still hide with it.
    local textOverlay = CreateFrame("Frame", nil, cooldownFrame)
    textOverlay:SetAllPoints(frame)
    textOverlay:SetFrameLevel(frame:GetFrameLevel() + 3)

    durationFS = textOverlay:CreateFontString(nil, "OVERLAY")
    SetBrezIconFont(durationFS, 14)
    durationFS:SetText("")

    countFS = textOverlay:CreateFontString(nil, "OVERLAY")
    SetBrezIconFont(countFS, 12)
    countFS:SetText("")

    -- Text display ("2 | 4:14"): centered on the frame, shown instead of the
    -- icon elements when displayMode is "text". A default font is required
    -- before any SetText ("Font not set" error otherwise); ApplyText re-applies
    -- the configured size on top of it.
    textFS = frame:CreateFontString(nil, "OVERLAY")
    SetBrezFont(textFS, 14)
    textFS:SetPoint("CENTER", frame, "CENTER", 0, 0)
    textFS:SetText("")
    textFS:Hide()

    return frame
end

-------------------------------------------------------------------------------
--  Apply (settings entry point)
-------------------------------------------------------------------------------
local _syncEventRegistration  -- defined in the event section below
local function Apply()
    if not addon.db then return end
    if not frame then CreateBrezFrame() end
    if IsTextMode() then
        -- Text display: hide every icon element (duration/count texts are
        -- children of the cooldown frame, so they hide with it).
        iconTex:Hide()
        borderTex:Hide()
        if cooldownFrame then cooldownFrame:Clear(); cooldownFrame:Hide() end
        local PP = EllesmereUI and EllesmereUI.PP
        if PP and PP.GetBorders and PP.GetBorders(frame) then PP.HideBorder(frame) end
        _squareBorderOff(frame)
        _applyShapeOutline(frame, nil, 0)
        textFS:Show()
        ApplyText()
    else
        textFS:Hide()
        iconTex:Show()
        if cooldownFrame then cooldownFrame:Show() end
        ApplyShape()
    end
    ApplyPosition()
    _syncEventRegistration()
    UpdateVisibility()
    ns.BloodlustFollowLook()
end
_G._EUI_BattleRes_Apply = Apply

-- A Class Colored border, and a Gradient that ends in the class color, follow a new
-- class color: the look alone.
EllesmereUI.OnClassColorChanged(function()
    local p = P()
    if p and not IsTextMode() and (p.borderUseClass
        or (p.borderGradientEnabled and p.borderGradientEndMode == "class")) then
        ApplyShape()
    end
end)

-- QoL Reset: the Battle Res and Bloodlust slices back to their defaults (both
-- live in this file's defaults table).
function _G._EUI_BattleRes_Reset()
    local prof = addon.db and addon.db.profile
    if not prof then return end
    prof.battleRes, prof.bloodlust = {}, {}
    EllesmereUI.Lite.DeepMergeDefaults(prof, defaults.profile)
    Apply()
    if _G._EUI_Bloodlust_Apply then _G._EUI_Bloodlust_Apply() end
end

-------------------------------------------------------------------------------
--  Event handler (state writes live in ns.ApplyInstanceEvent above)
-------------------------------------------------------------------------------
local _eventFrame
local function OnEvent(_, event)
    ns.ApplyInstanceEvent(_state, event)
    UpdateVisibility()
end

-- Events are registered only while the icon can ever show (enabled and
-- visibility not NEVER) and unregistered when it cannot, so a disabled
-- tracker costs nothing on boss pulls / key starts. On (re-)registration the
-- encounter/keystone state is re-read directly, so enabling mid-fight or
-- mid-key still catches up on events missed while unregistered.
local _eventsRegistered = false
_syncEventRegistration = function()
    local p = P()
    local want = (p and p.enabled and (p.visibility or "MPLUS_AND_RAID") ~= "NEVER") and true or false
    if want == _eventsRegistered then return end
    _eventsRegistered = want
    if want then
        if not _eventFrame then
            _eventFrame = CreateFrame("Frame")
            _eventFrame:SetScript("OnEvent", OnEvent)
        end
        _eventFrame:RegisterEvent("ENCOUNTER_START")
        _eventFrame:RegisterEvent("ENCOUNTER_END")
        _eventFrame:RegisterEvent("CHALLENGE_MODE_START")
        _eventFrame:RegisterEvent("CHALLENGE_MODE_COMPLETED")
        _eventFrame:RegisterEvent("CHALLENGE_MODE_RESET")
        _eventFrame:RegisterEvent("WORLD_STATE_TIMER_START")
        _eventFrame:RegisterEvent("WORLD_STATE_TIMER_STOP")
        _eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
        ns.RefreshInstanceState(_state)
    else
        if _eventFrame then _eventFrame:UnregisterAllEvents() end
    end
end

-------------------------------------------------------------------------------
--  Unlock mode registration
-------------------------------------------------------------------------------
local function RegisterUnlock()
    if not EllesmereUI or not EllesmereUI.RegisterUnlockElements then return end
    local MK = EllesmereUI.MakeUnlockElement
    if not MK then return end
    local loadPos, clearPos = ns.CenterPosFns(P)
    local SIZE_FIELDS = { "iconSize", "textSize" }

    EllesmereUI:RegisterUnlockElements({
        MK({
            key   = "EUI_BattleRes",
            label = "Brez",
            group = "Quality of Life",
            order = 600,
            noAnchorTarget = true,  -- icon size changes; nothing should be anchored to it
            isHidden = function()
                local p = P()
                return not p or not p.enabled or (p.visibility == "NEVER")
            end,
            getFrame = function()
                if not frame then CreateBrezFrame() end
                return frame
            end,
            getSize = function()
                local p = P()
                if p and p.displayMode == "text" then
                    -- Text display: the frame is sized to the measured text
                    -- box by ApplyText, so report that instead of iconSize.
                    if not frame then CreateBrezFrame() end
                    local w, h = frame:GetWidth(), frame:GetHeight()
                    if w and w > 0 then return w, h end
                end
                local s = (p and p.iconSize) or 40
                return s, s
            end,
            -- Which of the two gives the size depends on the Display Style.
            sizeFromStore = true,
            sizeStore = function() return P(), SIZE_FIELDS, Apply end,
            linkedDimensions = true,  -- always square; one slider drives both
            setWidth = function(_, w)
                local p = P(); if not p then return end
                if p.displayMode == "text" then
                    -- Text display: the box width is measured from the rendered string
                    -- (ApplyText), never an input. Writing it into textSize turned the
                    -- unlock Cancel round-trip (getSize -> setWidth) into a 40-point font.
                    return
                end
                local PPb = EllesmereUI and EllesmereUI.PP
                p.iconSize = math.max(16, PPb and PPb.Snap(w) or math.floor(w + 0.5))
                Apply()
                if EllesmereUI._unlockActive then
                    EllesmereUI.RepositionBarToMover("EUI_BattleRes")
                end
            end,
            setHeight = function(_, h)
                local p = P(); if not p then return end
                if p.displayMode == "text" then
                    -- Text display: getSize reports the measured box, so a height equal
                    -- to the current one is the unlock round-trip (Cancel feeds the open
                    -- snapshot back) and leaves textSize alone; a different height is a
                    -- real resize, mapped back through ApplyText's box padding.
                    if frame and math.abs(h - frame:GetHeight()) < 0.5 then return end
                    p.textSize = math.max(8, math.min(40, math.floor(h + 0.5) - 2))
                else
                    local PPb = EllesmereUI and EllesmereUI.PP
                    p.iconSize = math.max(16, PPb and PPb.Snap(h) or math.floor(h + 0.5))
                end
                Apply()
                if EllesmereUI._unlockActive then
                    EllesmereUI.RepositionBarToMover("EUI_BattleRes")
                end
            end,
            savePos = function(_, point, relPoint, x, y)
                -- Unlock mode hands over CENTER/CENTER coords; on Cancel the frame
                -- still sits at the dragged spot, so never read the live position.
                local p = P(); if not p then return end
                p.pos = { centerX = x, centerY = y }
            end,
            loadPos = loadPos,
            clearPos = clearPos,
            applyPos = function()
                ApplyPosition()
            end,
        }),
    })
end
_G._EUI_BattleRes_RegisterUnlock = RegisterUnlock

-------------------------------------------------------------------------------
--  Init
-------------------------------------------------------------------------------
local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    if not EllesmereUI or not EllesmereUI.Lite or not EllesmereUI.Lite.NewDB then
        return
    end
    addon.db = EllesmereUI.Lite.NewDB("EllesmereUIQoLDB", defaults, true)
    _G._EUI_BattleRes_DB = function() return addon.db end
    CreateBrezFrame()
    -- Apply registers events (gated on enabled + visibility) and refreshes
    -- encounter/keystone state as part of _syncEventRegistration
    Apply()
    RegisterUnlock()
end)
