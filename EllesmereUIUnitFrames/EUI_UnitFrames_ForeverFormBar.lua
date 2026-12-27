if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_UnitFrames_ForeverFormBar.lua  (WoW Forever only, druids only)
--
--  Power Type "Mana + Form Power" on the player frame: the power bar stays on
--  mana and a second bar shows the form's own power (Cat Form energy, Bear
--  Form rage) while the form runs on it. It is a child of the unit frame,
--  anchored to the power bar: an attached power bar sits in the frame's bar
--  clip (clipped to the frame box), which would cut off a bar outside it. It
--  hides and fades with the frame. The EllesmereUI look sets it against
--  the power bar on the side away from the health bar, in the frame's border
--  style (the power bar's own when detached), sharing the border line; a stock
--  look (Blizzard, Classic, WoW Forever) sets it under the frame art, lined up
--  with the power bar. Texture, background, opacity and fill direction follow
--  the power bar; the fill is the form power's color. Its text follows the
--  power bar's text settings (Power Text, Text Position and its cog, Text
--  Color) with the form's power; Smart shows the value.
--
--  The main file calls ns.UF_ForeverFormBar where the player power bar is
--  built and restyled; on every other client and class it stays nil.
--  Bottom-anchored player auras keep clear of the bar while it shows under
--  the frame (ns.UF_ForeverFormBarShown, read by the aura containers' bottom
--  reserve): each time it shows, hides or is laid out again, the bar asks
--  for one re-anchor on the next frame.
--  Cost: off = no frames, no events. On: UNIT_DISPLAYPOWER only, plus the
--  form power's events while the bar shows.
-------------------------------------------------------------------------------
local _, ns = ...
local EllesmereUI = _G.EllesmereUI
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
local _, playerClass = UnitClass("player")
if playerClass ~= "DRUID" then return end

local MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
local WHITE = "Interface\\Buttons\\WHITE8X8"
local UnitPower, UnitPowerMax, UnitPowerType = UnitPower, UnitPowerMax, UnitPowerType

-- Event host at file scope, so its work bills Unit Frames.
local evf = CreateFrame("Frame")
-- bar (the StatusBar), settings (player settings as last applied), on (the
-- option is on and the power bar draws), live (form power events registered),
-- shown (the bar shows, as the aura reserve last heard),
-- pt / token (the form's power type as last read), text ("cur" / "pct" /
-- "both" while the text shows, else nil) with its format strings fmtPct and
-- fmtBoth (built per apply, so a paint builds no string), interp (Smooth
-- Power Bars' interpolation for a value tick, else nil; a show, a form switch
-- and an apply land at once), reachT / reachB (the border outside the bar).
local S = { on = false, live = false, shown = false, reachT = 0, reachB = 0 }

local Secret = EllesmereUI.IsSecret

-- The bar while it shows, else nil: the bottom-anchored player auras reserve
-- the space it takes under the frame (EUI_UnitFrames_AuraContainers.lua), with
-- how far its border reaches above and below it.
function ns.UF_ForeverFormBarShown()
    if S.shown then return S.bar, S.reachT, S.reachB end
end
-- The bar while the option is on, shown or not: a class resource at Top stands on it.
function ns.UF_ForeverFormBarOn()
    if S.on then return S.bar end
end

-- One re-anchor of the player auras on the next frame (a no-op unless they
-- are bottom-anchored).
local function Reanchor()
    if EllesmereUI.UF_RequestResourceReanchor then EllesmereUI.UF_RequestResourceReanchor() end
end

-- The form text's own setting; unset follows the power bar's.
local function FormVal(s, key, base, def)
    local v = s[key]
    if v == nil then v = s[base] end
    if v == nil then v = def end
    return v
end

local function Paint(snap)
    local bar, pt = S.bar, S.pt
    if not (bar and pt) then return end
    bar:SetMinMaxValues(0, UnitPowerMax("player", pt))
    if not snap and S.interp then
        bar:SetValue(UnitPower("player", pt), S.interp)
    else
        bar:SetValue(UnitPower("player", pt))
    end
    local mode = S.text
    if mode == "cur" then
        bar.text:SetFormattedText("%d", UnitPower("player", pt))
    elseif mode == "pct" then
        bar.text:SetFormattedText(S.fmtPct, UnitPowerPercent("player", pt, true, CurveConstants.ScaleTo100))
    elseif mode == "curmax" then
        bar.text:SetFormattedText("%d / %d", UnitPower("player", pt), UnitPowerMax("player", pt))
    elseif mode == "both" then
        bar.text:SetFormattedText(S.fmtBoth, UnitPower("player", pt),
            UnitPowerPercent("player", pt, true, CurveConstants.ScaleTo100))
    end
end

-- The form power's color at Power Bar Opacity, and the power bar's background.
local function Color()
    local s, bar = S.settings, S.bar
    local info = S.token and EllesmereUI.GetPowerColor(S.token)
    local r, g, b = 1, 1, 1
    if info then r, g, b = info.r, info.g, info.b end
    local op = s.powerBarOpacity or 100
    if op <= 1.0 then op = op * 100 end
    bar:SetStatusBarColor(r, g, b, op / 100)
    -- Form Text Color: power-colored takes the form's color, else custom or
    -- white. Neither set follows the power bar's Text Color.
    local pc, tc = s.foreverFormTextPowerColor, s.foreverFormTextColor
    if pc == nil and tc == nil then pc, tc = s.powerPercentTextPowerColor, s.powerTextColor end
    if pc then
        bar.text:SetTextColor(r, g, b)
    elseif tc then
        bar.text:SetTextColor(tc.r, tc.g, tc.b, tc.a or 1)
    else
        bar.text:SetTextColor(1, 1, 1)
    end
    -- The power bar's background painter, Gradient included; forced, as Layout
    -- may have swapped the Textured Background since.
    if s.powerBgPowerColored then
        local f = EllesmereUI.GetPowerBgDarkenFactor()
        ns.UF_PaintPowerBg(bar.bg, s, r * f, g * f, b * f, true)
    else
        local c = s.customPowerBgColor
        if c then
            ns.UF_PaintPowerBg(bar.bg, s, c.r, c.g, c.b, true)
        else
            ns.UF_PaintPowerBg(bar.bg, s, 17/255, 17/255, 17/255, true)
        end
    end
end

local function SetLive(on)
    if S.live == on then return end
    S.live = on
    if on then
        evf:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
        evf:RegisterUnitEvent("UNIT_MAXPOWER", "player")
    else
        evf:UnregisterEvent("UNIT_POWER_FREQUENT")
        evf:UnregisterEvent("UNIT_MAXPOWER")
    end
end

-- Shows the bar while the form runs on a power other than mana. A secret
-- read keeps the last verdict. laidOut: the bar was just laid out, so a
-- shown bar may have moved.
local function Sync(laidOut)
    local bar = S.bar
    if not bar then return end
    local pt, token = UnitPowerType("player")
    if Secret(pt) or Secret(token) then
        if laidOut and S.shown then Reanchor() end
        return
    end
    local show = S.on and pt ~= MANA
    if show then
        S.pt, S.token = pt, token
        Color()
        Paint(true)
    end
    SetLive(show)
    bar:SetShown(show)
    if show ~= S.shown or (show and laidOut) then
        S.shown = show
        Reanchor()
    end
end

evf:SetScript("OnEvent", function(_, event, _, token)
    if event == "UNIT_DISPLAYPOWER" then
        Sync()
    elseif event == "UNIT_MAXPOWER" or Secret(token) or token == S.token then
        Paint()
    end
end)

local function Build(frame)
    local bar = CreateFrame("StatusBar", nil, frame)
    bar:SetStatusBarTexture(WHITE)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bar.bg = bg
    -- Border on its own child frame (the canonical pattern).
    local bdr = CreateFrame("Frame", nil, bar)
    bdr:SetAllPoints(bar)
    EllesmereUI.PP.CreateBorder(bdr, 0, 0, 0, 1, 1)
    bar.border = bdr
    -- Text on a frame over the border.
    local tf = CreateFrame("Frame", nil, bar)
    tf:SetAllPoints(bar)
    bar.textFrame = tf
    bar.text = tf:CreateFontString(nil, "OVERLAY")
    bar.text:SetWordWrap(false)
    bar:Hide()
    S.bar = bar
end

-- The Form Power Text settings (format, position, size, offsets, percent
-- sign); each unset one follows the power bar's. Smart shows the value (form
-- power is never mana).
local function StyleText(s)
    local fs = S.bar.text
    local pos = FormVal(s, "foreverFormTextPos", "powerPercentText", "none")
    local fmt = FormVal(s, "foreverFormTextFormat", "powerTextFormat", "perpp")
    if pos == "none" or fmt == "none" then
        S.text = nil
        fs:Hide()
        return
    end
    S.text = (fmt == "curpp" or fmt == "smart") and "cur" or (fmt == "curmaxpp" and "curmax")
        or (fmt == "both" and "both") or "pct"
    local sign = (FormVal(s, "foreverFormShowPercent", "powerShowPercent", true) ~= false) and "%%" or ""
    S.fmtPct, S.fmtBoth = "%d" .. sign, "%d | %d" .. sign
    EllesmereUI.ApplyModuleFont(fs, nil, FormVal(s, "foreverFormTextSize", "powerPercentSize", 9), "unitFrames")
    local ox = FormVal(s, "foreverFormTextX", "powerPercentX", 0)
    local oy = FormVal(s, "foreverFormTextY", "powerPercentY", 0)
    fs:ClearAllPoints()
    if pos == "left" then
        fs:SetJustifyH("LEFT")
        fs:SetPoint("LEFT", S.bar, "LEFT", 2 + ox, oy)
    elseif pos == "right" then
        fs:SetJustifyH("RIGHT")
        fs:SetPoint("RIGHT", S.bar, "RIGHT", -2 + ox, oy)
    else
        fs:SetJustifyH("CENTER")
        fs:SetPoint("CENTER", S.bar, "CENTER", ox, oy)
    end
    fs:Show()
end

-- Under the bars, every stock art ends at the power track's edge (vis.b is
-- the level badge's or portrait ring's, far lower). WoW Forever's track
-- has a rim below it, so the bar drops past that.
local FOREVER_RIM_DROP = 3

-- Where a built-in style's top / bottom line is centered in its edge cell, from
-- the cell's outer edge, measured as EllesmereUI._borderInk is. Others: the middle.
local LINE = { blizz = 0.589, lightspark = 0.179, pixels = 0.464, ["pixels-textured"] = 0.464 }

-- The border the bar wears (detached = the power bar's own): style, size, exact
-- size, and the gap to the power bar that puts both borders on one line.
local function BorderOf(s, detached, h, es)
    local PP = EllesmereUI.PP
    local tex, bs, raw, x, y, sx, sy, a
    if detached then
        tex, bs, raw = s.powerBorderStyle, s.powerBorderSize or 0, s.powerBorderSizePx
        x, y, sx, sy = s.powerBorderOffsetX, s.powerBorderOffsetY, s.powerBorderShiftX, s.powerBorderShiftY
        a = s.powerBorderAlpha
    else
        tex, bs, raw = s.borderTexture, s.borderSize or 1, s.borderSizePx
        x, y, sx, sy = s.borderTextureOffset, s.borderTextureOffsetY, s.borderTextureShiftX, s.borderTextureShiftY
        a = s.borderAlpha
    end
    if not tex or tex == "" then tex = "solid" end
    local px = EllesmereUI.BorderPx(raw, bs, tex)
    S.reachT, S.reachB = 0, 0
    if tex == "solid" then return tex, bs, px, -(px or bs) * PP.mult end
    if bs <= 0 then return tex, bs, px, 0 end
    local function Place(p)
        local edge, _, oy = EllesmereUI.BorderPlacement(bs, tex, x, y, sx, sy, "unitframes", bs, p, nil, es)
        return edge, oy
    end
    local edge, oy = Place(px)
    local line = LINE[tex] or 0.5
    local gap = oy - line * edge
    -- A bar too short for the corner art draws a smaller edge: overlapping
    -- corners double their shading.
    if h + 2 * oy < 2 * edge then
        px = math.floor(edge / PP.mult)
        repeat
            px = px - 1
            edge, oy = Place(px)
        until px <= 1 or h + 2 * oy >= 2 * edge
    end
    -- Border offsets far inside the bars must not pull this bar over the power bar.
    gap = PP.SnapForES(math.max(-4, gap + oy - line * edge), es)
    -- Up only as far as the power bar: a border over it would undock the bar.
    local _, _, t, b = EllesmereUI.BorderReach(bs, tex, x, y, sx, sy, "unitframes", bs, px, nil, a, es)
    S.reachT, S.reachB = math.max(0, math.min(t or 0, gap)), math.max(0, b or 0)
    return tex, bs, px, gap
end

-- Paints that border as the frame (or the detached power bar) paints its own.
local function StyleBorder(s, detached, tex, bs, px)
    local bdr = S.bar.border
    if detached then
        ns.UF_StylePowerBorder(bdr, s, tex, px)
    else
        local c = s.borderColor
        local r, g, b = c and c.r or 0, c and c.g or 0, c and c.b or 0
        if s.borderClassColored then
            local ok, cr, cg, cb = ns.ResolveBgClassColor("player")
            if ok then r, g, b = cr, cg, cb end
        end
        EllesmereUI.ApplyBorderStyle(bdr, bs, r, g, b, s.borderAlpha or 1, tex,
            s.borderTextureOffset, s.borderTextureOffsetY, s.borderTextureShiftX, s.borderTextureShiftY,
            "unitframes", bs, nil, px)
        ns.UF_ApplyBorderGradient(bdr, s, "player")
    end
end

local function Layout(frame, power, s)
    local bar, PP = S.bar, EllesmereUI.PP
    local pos = ns.UF_PowerPos(s)
    local detached = (pos == "detached_top" or pos == "detached_bottom")
    -- A stock look draws an attached power bar inside its frame art.
    local G = (not detached) and ns.UF_Blizz() and ns.UF_BlizzGeom(frame)
    local h, under
    -- Form Bar X / Y Offset (Power Type cog).
    local ox, oy = s.foreverFormBarX or 0, s.foreverFormBarY or 0
    bar:ClearAllPoints()
    if G and G.power and G.vis and G.h then
        -- Just under the art, lined up with the power bar.
        h = G.power.h
        local drop = ns.UF_Forever() and FOREVER_RIM_DROP or 0
        bar:SetPoint("TOPLEFT", power, "BOTTOMLEFT", ox, oy - drop)
        bar:SetPoint("TOPRIGHT", power, "BOTTOMRIGHT", ox, oy - drop)
        S.reachT, S.reachB = 0, 0
        EllesmereUI.ApplyBorderStyle(bar.border, 1, 0, 0, 0, 1, "solid")
    else
        -- Against the power bar, the two borders sharing one line.
        h = power:GetHeight()
        local tex, bs, px, gap = BorderOf(s, detached, h, bar:GetEffectiveScale())
        if pos == "above" or pos == "detached_top" then
            -- A class resource above the health bar stands on an attached power bar.
            if pos == "above" then oy = oy + PP.Scale(frame._classRowH or 0) end
            bar:SetPoint("BOTTOMLEFT", power, "TOPLEFT", ox, oy + gap)
            bar:SetPoint("BOTTOMRIGHT", power, "TOPRIGHT", ox, oy + gap)
        else
            bar:SetPoint("TOPLEFT", power, "BOTTOMLEFT", ox, oy - gap)
            bar:SetPoint("TOPRIGHT", power, "BOTTOMRIGHT", ox, oy - gap)
        end
        StyleBorder(s, detached, tex, bs, px)
        -- Show Behind: under what the border it copies sits under.
        if detached then
            under = s.powerBorderBehind and power
        else
            under = s.borderBehind and frame
        end
    end
    bar:SetHeight(math.max(1, h or 1))
    local fill = power:GetStatusBarTexture()
    bar:SetStatusBarTexture((fill and fill:GetTexture()) or WHITE)
    -- Textured Background: as the power bar's (Color() paints it next).
    ns.UF_TexBgTint(bar.bg, power.bg and power.bg._euiTexPath)
    bar:SetReverseFill(s.powerReverseFill and true or false)
    S.interp = s.smoothPowerBars and Enum and Enum.StatusBarInterpolation
        and Enum.StatusBarInterpolation.ExponentialEaseOut or nil
    bar.border:SetFrameLevel(under and math.max(0, under:GetFrameLevel() - 1) or (bar:GetFrameLevel() + 5))
end

-- frame: the player frame; power: its power bar; s: the player settings.
function ns.UF_ForeverFormBar(frame, power, s)
    local ov = s and s.powerTypeOverride
    S.on = (power and ov and ov.foreverDruid and s.foreverFormBar
        and ns.UF_PowerBarDraws(s)) and true or false
    if not S.on then
        evf:UnregisterAllEvents()
        S.live = false
        if S.bar then S.bar:Hide() end
        if S.shown then
            S.shown = false
            Reanchor()
        end
        return
    end
    if not S.bar then Build(frame) end
    local bar = S.bar
    if bar:GetParent() ~= frame then bar:SetParent(frame) end
    -- The power bar's strata (a detached one can sit higher) and a level over it.
    bar:SetFrameStrata(power:GetFrameStrata())
    bar:SetFrameLevel(power:GetFrameLevel() + 1)
    bar.textFrame:SetFrameLevel(bar:GetFrameLevel() + 6)
    S.settings, S.frame, S.power = s, frame, power
    Layout(frame, power, s)
    StyleText(s)
    evf:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
    Sync(true)
end

-- The form bar's own options re-apply only this bar: a full frame reload per
-- slider step visibly rebuilds the player frame.
function ns.UF_ForeverFormBarRelayout()
    if not (S.on and S.bar) then return end
    Layout(S.frame, S.power, S.settings)
    StyleText(S.settings)
    Sync(true)
end
