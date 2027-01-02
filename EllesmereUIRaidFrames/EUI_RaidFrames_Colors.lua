if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_RaidFrames_Colors.lua
--
--  Health percent and the class, health, name and power colors, the display
--  name, the top name bar, power text and level text.
--  Reads the earlier Raid Frames files through ns and ns._internals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._internals
-- EllesmereUIRaidFrames.lua or an earlier Raid Frames file failed to load.
if not I or I.broken then return end
I.broken = true

local pairs        = pairs
local wipe         = wipe
local type         = type
local tostring     = tostring
local UnitHealth            = UnitHealth
local UnitPower             = UnitPower
local UnitPowerType         = UnitPowerType
local UnitName              = UnitName
local UnitClass             = UnitClass
local UnitExists            = UnitExists
local UnitIsConnected       = UnitIsConnected
local UnitIsDeadOrGhost     = UnitIsDeadOrGhost
local UnitGetTotalHealAbsorbs = UnitGetTotalHealAbsorbs
local InCombatLockdown      = InCombatLockdown
local issecretvalue         = issecretvalue

local ApplyFont, defaults = I.ApplyFont, I.defaults
local DISPEL_COLORS, GetFFD, PixelSnap = I.DISPEL_COLORS, I.GetFFD, I.PixelSnap
local unitToButton = I.unitToButton

-- Health, max health and absorb text: the global Number Format for valueType
-- (Power Text keeps the module's default call).
local AbbreviateValue = ns.EllesmereUI.AbbreviateValue

local db
I.dbSetters[#I.dbSetters + 1] = function(v) db = v end

-------------------------------------------------------------------------------
--  Color helpers
-------------------------------------------------------------------------------
-- Safe health percent: returns 0-100, no secret value arithmetic. inv: the
-- missing-health percent instead (100-0, the reversed curve), for a bar under
-- Inverted Fill.
local function GetSafeHealthPercent(unit, inv)
    if inv then return UnitHealthPercent(unit, true, CurveConstants.ReverseTo100) end
    return UnitHealthPercent(unit, true, CurveConstants.ScaleTo100)
end

-- Classic health color curve: red (dead) -> yellow (mid) -> green (full). Built
-- once via C_CurveUtil and passed to UnitHealthPercent, which handles secret
-- values internally and returns a clean ColorMixin.
local classicHealthCurve
local function GetClassicHealthCurve()
    if classicHealthCurve then return classicHealthCurve end
    local curve = C_CurveUtil.CreateColorCurve()
    curve:SetType(Enum.LuaCurveType.Linear)
    curve:AddPoint(0, CreateColor(1, 0, 0, 1))     -- red at 0%
    curve:AddPoint(0.5, CreateColor(1, 1, 0, 1))   -- yellow at 50%
    curve:AddPoint(1, CreateColor(0, 1, 0, 1))     -- green at 100%
    classicHealthCurve = curve
    return curve
end

-- Custom Dynamic Colors: the Classic path with user-chosen stops. Live frames feed a C_CurveUtil
-- curve to UnitHealthPercent (secret-value safe); cached, rebuilt only when one of the three
-- colors or one of the two thresholds changes. do-block keeps the cache state off the
-- main-chunk local budget.
do
    local DEF100 = { r = 0, g = 1, b = 0 }
    local DEF50  = { r = 0xEC/255, g = 0xEC/255, b = 0x32/255 }
    local DEF0   = { r = 0xE3/255, g = 0x30/255, b = 0x30/255 }
    local dynCurve
    local r0, g0, b0, r50, g50, b50, r100, g100, b100, lowSaved, highSaved

    -- Low / High thresholds (percent): at or below Low the 0% color holds, at or above High
    -- the 100% color holds. Clamped to their slider ranges so the stops stay in order.
    local function Thresholds(s)
        return Clamp(s.dynamicLow or 0, 0, 20) / 100, Clamp(s.dynamicHigh or 100, 80, 100) / 100
    end

    function ns.GetCustomDynamicCurve(s)
        s = s or db.profile
        local c0   = s.dynamicColor0   or DEF0
        local c50  = s.dynamicColor50  or DEF50
        local c100 = s.dynamicColor100 or DEF100
        -- Every unit asks on every health paint: the saved thresholds are compared
        -- as they stand, and clamped only when the curve is built.
        local low, high = s.dynamicLow, s.dynamicHigh
        if not (dynCurve
            and r0   == c0.r   and g0   == c0.g   and b0   == c0.b
            and r50  == c50.r  and g50  == c50.g  and b50  == c50.b
            and r100 == c100.r and g100 == c100.g and b100 == c100.b
            and lowSaved == low and highSaved == high) then
            local lo, hi = Thresholds(s)
            dynCurve = C_CurveUtil.CreateColorCurve()
            dynCurve:SetType(Enum.LuaCurveType.Linear)
            dynCurve:AddPoint(0, CreateColor(c0.r, c0.g, c0.b, 1))
            if lo > 0 then dynCurve:AddPoint(lo, CreateColor(c0.r, c0.g, c0.b, 1)) end
            dynCurve:AddPoint(0.5, CreateColor(c50.r, c50.g, c50.b, 1))
            if hi < 1 then dynCurve:AddPoint(hi, CreateColor(c100.r, c100.g, c100.b, 1)) end
            dynCurve:AddPoint(1, CreateColor(c100.r, c100.g, c100.b, 1))
            r0, g0, b0       = c0.r, c0.g, c0.b
            r50, g50, b50    = c50.r, c50.g, c50.b
            r100, g100, b100 = c100.r, c100.g, c100.b
            lowSaved, highSaved = low, high
        end
        return dynCurve
    end

    -- Clean-number interpolation matching the curve, for previews where the
    -- percent is a known fake (0-1): flat past the Low / High thresholds, linear between.
    function ns.ResolveDynamicColor(s, pct01)
        s = s or db.profile
        local c0   = s.dynamicColor0   or DEF0
        local c50  = s.dynamicColor50  or DEF50
        local c100 = s.dynamicColor100 or DEF100
        local lo, hi = Thresholds(s)
        if pct01 >= hi then return c100.r, c100.g, c100.b end
        if pct01 <= lo then return c0.r, c0.g, c0.b end
        if pct01 >= 0.5 then
            local t = (pct01 - 0.5) / (hi - 0.5)
            return c50.r + (c100.r - c50.r) * t,
                   c50.g + (c100.g - c50.g) * t,
                   c50.b + (c100.b - c50.b) * t
        end
        local t = (pct01 - lo) / (0.5 - lo)
        return c0.r + (c50.r - c0.r) * t,
               c0.g + (c50.g - c0.g) * t,
               c0.b + (c50.b - c0.b) * t
    end

    -- The plain three-stop gradient of the frames that keep stops of their own (the pet
    -- frames, the party target frames): no thresholds. cache: a table the caller keeps,
    -- so each kind of frame has its own curve and differently colored kinds never
    -- rebuild each other's; built again only when a stop changed. A missing stop takes
    -- its default.
    function ns.RF_StopsCurve(cache, c0, c50, c100)
        c0, c50, c100 = c0 or DEF0, c50 or DEF50, c100 or DEF100
        if not (cache.curve
            and cache[1] == c0.r   and cache[2] == c0.g   and cache[3] == c0.b
            and cache[4] == c50.r  and cache[5] == c50.g  and cache[6] == c50.b
            and cache[7] == c100.r and cache[8] == c100.g and cache[9] == c100.b) then
            local curve = C_CurveUtil.CreateColorCurve()
            curve:SetType(Enum.LuaCurveType.Linear)
            curve:AddPoint(0, CreateColor(c0.r, c0.g, c0.b, 1))
            curve:AddPoint(0.5, CreateColor(c50.r, c50.g, c50.b, 1))
            curve:AddPoint(1, CreateColor(c100.r, c100.g, c100.b, 1))
            cache.curve = curve
            cache[1], cache[2], cache[3] = c0.r, c0.g, c0.b
            cache[4], cache[5], cache[6] = c50.r, c50.g, c50.b
            cache[7], cache[8], cache[9] = c100.r, c100.g, c100.b
        end
        return cache.curve
    end

    -- Its clean-number twin for the previews (pct01: a made-up 0-1 health).
    function ns.RF_StopsColorAt(c0, c50, c100, pct01)
        c0, c50, c100 = c0 or DEF0, c50 or DEF50, c100 or DEF100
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
end

-- The Classic curve's clean-number twin for the previews (pct01: a made-up 0-1 health).
function ns.RF_ClassicColorAt(pct01)
    if pct01 >= 0.5 then return 1 - (pct01 - 0.5) * 2, 1, 0 end
    return 1, pct01 * 2, 0
end

-- Class Color Reactive: the Custom Dynamic gradient whose 100% stop is the
-- unit's CLASS color -- full health reads as class identity, wounds bleed
-- into the reactive palette, fully reactive by 40%. One engine curve cached
-- per class token; the fingerprint names every input (0%/50% stops + the
-- class color, so Custom Class Colors edits rebuild too). Secret-safe: the
-- curve is evaluated inside UnitHealthPercent exactly like Classic/Dynamic.
do
    local DEF50 = { r = 0xEC/255, g = 0xEC/255, b = 0x32/255 }
    local DEF0  = { r = 0xE3/255, g = 0x30/255, b = 0x30/255 }
    local GRAY  = { r = 0.5, g = 0.5, b = 0.5 }
    local curves = {}   -- classToken -> { curve, r, g, b (class color used) }
    local r0, g0, b0, r50, g50, b50
    function ns.GetClassReactiveCurve(s, classToken)
        local EllesmereUI = ns.EllesmereUI  -- upvalue read, not a global read (see the taint note at the top of EllesmereUIRaidFrames.lua)
        s = s or db.profile
        local c0  = s.dynamicColor0  or DEF0
        local c50 = s.dynamicColor50 or DEF50
        if not (r0 == c0.r and g0 == c0.g and b0 == c0.b
            and r50 == c50.r and g50 == c50.g and b50 == c50.b) then
            wipe(curves)
            r0, g0, b0    = c0.r, c0.g, c0.b
            r50, g50, b50 = c50.r, c50.g, c50.b
        end
        local cc = EllesmereUI.GetClassColor(classToken) or GRAY
        local e = curves[classToken]
        if not (e and e.r == cc.r and e.g == cc.g and e.b == cc.b) then
            local curve = C_CurveUtil.CreateColorCurve()
            curve:SetType(Enum.LuaCurveType.Linear)
            -- Front-loaded class return: full reactive at 40% health, and the
            -- 0.75 stop carries 75% class weight, so identity snaps back
            -- quickly (40->75% climbs 0->75% class, 75->100% eases the rest).
            curve:AddPoint(0,    CreateColor(c0.r,  c0.g,  c0.b,  1))
            curve:AddPoint(0.4,  CreateColor(c50.r, c50.g, c50.b, 1))
            curve:AddPoint(0.75, CreateColor(
                c50.r + (cc.r - c50.r) * 0.75,
                c50.g + (cc.g - c50.g) * 0.75,
                c50.b + (cc.b - c50.b) * 0.75, 1))
            curve:AddPoint(1,    CreateColor(cc.r,  cc.g,  cc.b,  1))
            e = { curve = curve, r = cc.r, g = cc.g, b = cc.b }
            curves[classToken] = e
        end
        return e.curve
    end

    -- Clean-number twin for previews (fake 0-1 percents), mirroring the curve
    -- above: reactive 0-stop -> mid-stop below 40% health, front-loaded class
    -- weight above (75% class by 75% health, easing in the rest to 100%).
    function ns.ResolveClassReactiveColor(s, classToken, pct01)
        local EllesmereUI = ns.EllesmereUI  -- upvalue read, not a global read (see the taint note at the top of EllesmereUIRaidFrames.lua)
        s = s or db.profile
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
end

-- Textured Background (Health Bar Fill cog; off by default): the bar texture on the
-- bar backgrounds, tinted by the color each is painted. A tinted background's own
-- SetColorTexture tints the texture, so every existing paint keeps it: paint these
-- backgrounds only through SetColorTexture. The health background follows the fill
-- edge, so there the texture is a fixed full-size layer on the health bar, shown
-- while the fill is opaque, with the flat background under it painted clear.
do
    local SetColor  -- the stock SetColorTexture
    -- The options page pool hands a used texture out again with our keys wiped but
    -- this method still on it: without its key a painter takes itself off.
    local function PaintTinted(self, r, g, b, a)
        if not self._rfTexBgPath then
            self.SetColorTexture = nil
            return SetColor(self, r, g, b, a)
        end
        self:SetVertexColor(r, g, b, a)
    end
    local function PaintLayer(self, r, g, b, a)
        local layer = self._rfTexBgLayer
        if not layer then
            self.SetColorTexture = nil
            return SetColor(self, r, g, b, a)
        end
        SetColor(self, r, g, b, 0)
        layer:SetVertexColor(r, g, b, a)
    end
    -- The background texture path in settings s (nil = flat); the previews share it.
    function ns.RF_TexBgPath(s)
        if not (s and s.textureBg) then return nil end
        local key = s.healthBarTexture or "atrocity"
        if key == "none" then return nil end
        return ns.EllesmereUI.ResolveTexturePath(ns.healthBarTextures, key, nil)
    end
    -- Whether a health fill painted from s is opaque (dark: the Dark Mode Fill).
    function ns.RF_TexBgOpaque(s, dark)
        if dark then
            local _, _, _, a = ns.EllesmereUI.GetDarkModeFill()
            return a >= 1
        end
        return (s.healthBarOpacity or 100) >= 100
    end
    -- A background that never moves: swapped to the texture at path, tinted by its
    -- paints (vertical: turned with a vertical bar); nil puts the flat color back at
    -- the next paint.
    function ns.RF_TexBgTint(bg, path, vertical)
        if path then
            SetColor = SetColor or bg.SetColorTexture
            if bg._rfTexBgPath ~= path then
                bg:SetTexture(path)
                bg._rfTexBgPath = path
            end
            if vertical then bg:SetTexCoord(1, 0, 0, 0, 1, 1, 0, 1) else bg:SetTexCoord(0, 1, 0, 1) end
            bg.SetColorTexture = PaintTinted
        elseif bg.SetColorTexture == PaintTinted then
            bg._rfTexBgPath = nil
            bg.SetColorTexture = nil
            bg:SetVertexColor(1, 1, 1, 1)
            bg:SetTexCoord(0, 1, 0, 1)
        end
    end
    -- The health background's fixed layer (built once, turned as the fill is), shown
    -- while path is set; the next paint of bg tints it.
    function ns.RF_TexBgLayer(health, bg, path)
        if path then
            SetColor = SetColor or bg.SetColorTexture
            local layer = bg._rfTexBgLayer
            if not layer then
                layer = health:CreateTexture(nil, "BACKGROUND", nil, 2)
                layer:SetAllPoints(health)
                bg._rfTexBgLayer = layer
            end
            if layer._rfTexBgPath ~= path then
                layer:SetTexture(path)
                layer._rfTexBgPath = path
            end
            if health:GetRotatesTexture() then
                layer:SetTexCoord(1, 0, 0, 0, 1, 1, 0, 1)
            else
                layer:SetTexCoord(0, 1, 0, 1)
            end
            layer:Show()
            bg.SetColorTexture = PaintLayer
        elseif bg.SetColorTexture == PaintLayer then
            bg.SetColorTexture = nil
            if bg._rfTexBgLayer then bg._rfTexBgLayer:Hide() end
        end
    end
    -- Buttons that show a health layer at an opaque fill, whatever the fill is now:
    -- re-checked by every color push before ERF:UpdateAllFrames repaints (a Dark Mode
    -- Fill edit can cross 100 with no reload). Nil until the option is first on.
    local watched
    function ns.RF_TexBgRecheck()
        if not watched then return end
        for button, health in pairs(watched) do
            local d = GetFFD(button)
            local s = d._isParty and ns._scaledPartyProxy
                or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
            local path = ns.RF_TexBgPath(s)
            path = path and not d.kit and ns.RF_TexBgOpaque(s, s.healthColorMode == "dark") and path or nil
            if (path ~= nil) ~= (d.bg.SetColorTexture == PaintLayer) then
                ns.RF_TexBgLayer(health, d.bg, path)
                d._bgSt, d._bgA = nil, nil
                local u = button:GetAttribute("unit")
                if u and UnitExists(u) then ns._ApplyHealthBg(d, health, s, u) end
            end
        end
        if ns._PT_TexBgRecheck then ns._PT_TexBgRecheck() end
    end
    function ns.RF_TexBgWatch()
        if not watched then watched = setmetatable({}, { __mode = "k" }) end
        return watched
    end
    -- The raid, party and Extra Frames buttons (ReanchorAbsorbToFill: built, and
    -- every settings reload before both backgrounds repaint). s: the button's view.
    function ns.RF_TexBgApply(button, d, health, s)
        local path = ns.RF_TexBgPath(s)
        if not (path or d._rfTexBg) then return end
        d._rfTexBg = path and true or nil
        local hp = path and not d.kit and ns.RF_TexBgOpaque(s, s.healthColorMode == "dark") and path or nil
        if d.bg then ns.RF_TexBgLayer(health, d.bg, hp) end
        if d.powerBg then ns.RF_TexBgTint(d.powerBg, path) end
        if path and not d.kit then
            ns.RF_TexBgWatch()[button] = health
        elseif watched then
            watched[button] = nil
        end
    end
end

-- Dark mode colors come from the global per-profile palette via GetDarkModeFill()/GetDarkModeBg(),
-- fetched live at each use so settings changes show on the next refresh. Opacity honored here
-- (RF + UF); only Resource Bars keep their own alpha.

-- The status color's Gradient on a dead (offline false) or offline member's bar
-- (statusDeadGradientEnabled / Dir / Color, statusOfflineGradient..., off by
-- default): on, its direction and end color. Not under Textured Background,
-- whose health layer takes the status color as a tint of its own. The state
-- tests (UnitIsConnected, UnitIsDeadOrGhost) and the status colors are plain.
function ns.RF_StatusGradient(s, offline)
    if s.textureBg then return false end
    if offline then
        if s.statusOfflineGradientEnabled then
            return true, s.statusOfflineGradientDir, s.statusOfflineGradientColor
        end
    elseif s.statusDeadGradientEnabled then
        return true, s.statusDeadGradientDir, s.statusDeadGradientColor
    end
    return false
end

-- The status color over the whole bar (bg): the Gradient from the status color
-- c to the Gradient color gCol, or the flat color; both through Gradient.Solid,
-- so a Gradient's tint never stays under a flat color. The live bars and the
-- options preview share it.
function ns.RF_PaintStatusBg(bg, c, gOn, gDir, gCol)
    if gOn then
        ns.EllesmereUI.Gradient.Solid(bg, gDir or "HORIZONTAL", c.r, c.g, c.b, 1,
            gCol and gCol.r or 0.20, gCol and gCol.g or 0.20, gCol and gCol.b or 0.80, 1)
    else
        ns.EllesmereUI.Gradient.Solid(bg, nil, c.r, c.g, c.b, 1)
    end
end

-- Paints the health-bar background (and dims the fill) for life/connection state. Dead/offline:
-- bg covers the FULL bar (tint reads even at full last-known health), fill dims. Alive: bg covers
-- only the missing-health portion so it never bleeds behind the fill during the OOR fade.
-- Centralized so the full update and the lightweight UNIT_HEALTH update (which owns
-- death/resurrect transitions) stay in lockstep -- else a resurrect arriving only via UNIT_HEALTH
-- strands the tint. Colors overridable via the Status Colors swatch in Extras; inline fallbacks
-- allocate only when the DB key is missing.
function ns._ApplyHealthBg(d, health, s, unit, connected, deadOrGhost)
    local EllesmereUI = ns.EllesmereUI  -- upvalue read, not a global read (see the taint note at the top of EllesmereUIRaidFrames.lua)
    local bg = d.bg
    if connected == nil then connected = UnitIsConnected(unit) end
    if deadOrGhost == nil then deadOrGhost = UnitIsDeadOrGhost(unit) end
    -- Party Frames kit: the portrait greys out while offline, as stock does
    -- (every connection edge passes through here).
    local kp = d.kitPortrait
    if kp then
        local off = not connected
        if d._kitDesat ~= off then d._kitDesat = off; kp:SetDesaturated(off) end
    end
    -- Party portrait (EUI_RaidFrames_Portrait.lua): the same grey.
    local pt = d.pt
    if pt and pt._on and pt._desat ~= (not connected) then ns.RF_PtOffline(d, unit, connected) end
    -- Dead/offline: bg covers the FULL bar, fill dims. State+color stamped so
    -- a repeated tick in the same state re-applies nothing; entering either
    -- state clears the alive-path anchor/color stamps AND the fill-color
    -- stamp in _UpdateButtonHealth (the tint here overwrote its work).
    if not connected or deadOrGhost then
        local c = (not connected) and (s.statusColorOffline or { r = 0x66/255, g = 0x66/255, b = 0x66/255 })
            or (s.statusColorDead or { r = 0x24/255, g = 0x17/255, b = 0x17/255 })
        local st = (not connected) and 3 or 2
        -- Under Inverted Fill a corpse paints a full missing-health bar (UpdateButton):
        -- its own state, so that fill is hidden and the status color shows undimmed.
        local hideFill = deadOrGhost and health and health._euiInv
        if hideFill then st = st + 2 end
        -- The status color's Gradient joins the stamps (the same fields the alive
        -- path stamps its own Gradient in: a state change repaints either way).
        local gOn, gDir, gCol = ns.RF_StatusGradient(s, not connected)
        local bgChanged = d._bgSt ~= st or d._bgR ~= c.r or d._bgG ~= c.g or d._bgB ~= c.b
            or d._bgGE ~= gOn or d._bgGD ~= gDir or d._bgGC ~= gCol
        if bgChanged then
            d._bgSt, d._bgR, d._bgG, d._bgB = st, c.r, c.g, c.b
            d._bgGE, d._bgGD, d._bgGC = gOn, gDir, gCol
            d._bgTex, d._bgA = nil, nil
            d._hcR = nil
            if bg then
                bg:ClearAllPoints(); bg:SetAllPoints(health)
                ns.RF_PaintStatusBg(bg, c, gOn, gDir, gCol)
            end
            if health then
                if hideFill then health:SetStatusBarColor(0.3, 0.3, 0.3, 0)
                elseif not connected then health:SetStatusBarColor(0.3, 0.3, 0.3, 0.3)
                else health:SetStatusBarColor(0.3, 0.3, 0.3, 0.5) end
            end
        end
        local ovSt = (not connected) and 3 or 2
        if pt and pt._isBarOverlay and (bgChanged or pt._ovState ~= ovSt) then
            ns.RF_PtSyncBarOverlay(d, health, s, connected, deadOrGhost)
        end
        return
    end
    if not bg then return end
    -- Alive: the bg covers exactly the half of the bar the fill texture does NOT
    -- paint, so it hangs off the fill's leading edge -- the fill's right edge
    -- normally, its top edge on a vertical bar, and the opposite edge under
    -- Inverted Fill (where the fill paints missing health and the bg becomes the
    -- current-health surface). The anchor set changes only when the fill texture
    -- object, the axis, or the inversion does; all three change only in the
    -- restyle passes (ReloadFrames / ReloadPartyFrames), which clear d._bgSt right
    -- after, so the steady-state tick skips the reads and the anchor pass entirely.
    if d._bgSt ~= 1 then
        -- Axis and inversion both read off the bar, never the settings, so the
        -- bg follows the direction the fill actually paints.
        local vert = health.GetOrientation and health:GetOrientation() == "VERTICAL"
        local invert = health:GetReverseFill()
        local tex = health:GetStatusBarTexture()
        d._bgSt, d._bgTex, d._bgVert = 1, tex, vert
        d._bgA = nil
        bg:ClearAllPoints()
        if vert then
            if invert then
                bg:SetPoint("TOPLEFT", tex, "BOTTOMLEFT", 0, 0)
                bg:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 0, 0)
            else
                bg:SetPoint("TOPLEFT", health, "TOPLEFT", 0, 0)
                bg:SetPoint("BOTTOMRIGHT", tex, "TOPRIGHT", 0, 0)
            end
        else
            if invert then
                bg:SetPoint("TOPLEFT", health, "TOPLEFT", 0, 0)
                bg:SetPoint("BOTTOMRIGHT", tex, "BOTTOMLEFT", 0, 0)
            else
                bg:SetPoint("TOPLEFT", tex, "TOPRIGHT", 0, 0)
                bg:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", 0, 0)
            end
        end
    end
    local br, bgr, bb, ba
    if s.healthColorMode == "dark" then
        br, bgr, bb, ba = EllesmereUI.GetDarkModeBg()
    else
        -- Class-colored when bgClassColored, else custom (GetBgColor handles the secret-value
        -- guard + alpha = bgDarkness). MUST match the layout-pass and preview paths or this
        -- refresh clobbers the class-colored bg.
        br, bgr, bb, ba = ns.GetBgColor(unit, s)
    end
    -- The background Gradient (bgGradientEnabled / Dir / Color, off by default):
    -- not in Dark Mode, and not under Textured Background, whose health layer
    -- takes the color as a tint of its own (ns.RF_TexBgLayer).
    local gOn = (s.bgGradientEnabled and s.healthColorMode ~= "dark" and not s.textureBg) and true or false
    local gDir, gCol = gOn and s.bgGradientDir or nil, gOn and s.bgGradientColor or nil
    -- Its End mode (bgGradientEndMode, unset = the picked end color; the proxies
    -- read it false then): the occupant's class color, resolved here and stamped,
    -- so a new occupant or a class palette push repaints as the Start's class
    -- color does. Read only while the Gradient is on.
    local gEM = gOn and s.bgGradientEndMode
    local ger, geg, geb
    if gEM then
        ger, geg, geb = EllesmereUI.GradientEndColor(gEM, ns.RF_EndClassToken(d, unit), false,
            gCol and gCol.r or 0.20, gCol and gCol.g or 0.20, gCol and gCol.b or 0.80)
    end
    local bgChanged = d._bgR ~= br or d._bgG ~= bgr or d._bgB ~= bb or d._bgA ~= ba
        or d._bgGE ~= gOn or d._bgGD ~= gDir or d._bgGC ~= gCol
        or (gOn and (gEM or d._bgER) and (d._bgER ~= ger or d._bgEG ~= geg or d._bgEB ~= geb))
    if bgChanged then
        d._bgR, d._bgG, d._bgB, d._bgA = br, bgr, bb, ba
        d._bgGE, d._bgGD, d._bgGC = gOn, gDir, gCol
        d._bgER, d._bgEG, d._bgEB = ger, geg, geb
        if gOn then
            ns.EllesmereUI.Gradient.Solid(bg, gDir or "HORIZONTAL", br, bgr, bb, ba,
                ger or (gCol and gCol.r or 0.20), geg or (gCol and gCol.g or 0.20),
                geb or (gCol and gCol.b or 0.80), ba)
        else
            ns.EllesmereUI.Gradient.Solid(bg, nil, br, bgr, bb, ba)
        end
    end
    if pt and pt._isBarOverlay and (bgChanged or pt._ovState ~= 1) then
        ns.RF_PtSyncBarOverlay(d, health, s, true, false)
    end
end

-- The options preview's background: the same Gradient rule as the live one.
-- tok: the sample member's class token (false: none), for the End mode.
function ns.RF_PaintPreviewBg(bg, s, r, g, b, a, tok)
    local EllesmereUI = ns.EllesmereUI
    if s.bgGradientEnabled and s.healthColorMode ~= "dark" and not s.textureBg then
        local gc = s.bgGradientColor
        local er, eg, eb = gc and gc.r or 0.20, gc and gc.g or 0.20, gc and gc.b or 0.80
        local em = s.bgGradientEndMode
        if em then er, eg, eb = EllesmereUI.GradientEndColor(em, tok or false, false, er, eg, eb) end
        EllesmereUI.Gradient.Solid(bg, s.bgGradientDir or "HORIZONTAL", r, g, b, a, er, eg, eb, a)
    else
        EllesmereUI.Gradient.Solid(bg, nil, r, g, b, a)
    end
end

-- 12.2 CHANGE [UnitHealthPercent grants no Color]: the color curve
-- is read with the plain percent, the same input the call gives it on live.
local IS_122 = ns.EllesmereUI.IS_122 == true
local function HealthCurveColor(unit, curve)
    if IS_122 then return curve:Evaluate(UnitHealthPercent(unit, true)) end
    return UnitHealthPercent(unit, true, curve)
end
ns.RF_HealthCurveColor = HealthCurveColor

local function GetHealthColor(unit, s)
    local EllesmereUI = ns.EllesmereUI  -- upvalue read, not a global read (see the taint note at the top of EllesmereUIRaidFrames.lua)
    s = s or db.profile
    local mode = s.healthColorMode or "class"

    if mode == "dark" then
        local dfr, dfg, dfb = EllesmereUI.GetDarkModeFill()
        return dfr, dfg, dfb
    elseif mode == "classic" then
        -- Native WoW health gradient via Blizzard's curve system (secret-value safe)
        local color = HealthCurveColor(unit, GetClassicHealthCurve())
        if color and color.GetRGB then
            return color:GetRGB()
        end
        return 0, 1, 0
    elseif mode == "customDynamic" then
        -- User-customizable gradient via the same secret-safe curve path as Classic
        local color = HealthCurveColor(unit, ns.GetCustomDynamicCurve(s))
        if color and color.GetRGB then
            return color:GetRGB()
        end
        return 0, 1, 0
    elseif mode == "classReactive" then
        -- Class color at full health bleeding into the reactive palette as the
        -- unit takes damage (fully reactive by 40%); engine-evaluated per-class
        -- curve, so secret health never touches Lua.
        local _, classToken = UnitClass(unit)
        if classToken and not issecretvalue(classToken) then
            local color = HealthCurveColor(unit, ns.GetClassReactiveCurve(s, classToken))
            if color and color.GetRGB then
                return color:GetRGB()
            end
        end
        return 0.5, 0.5, 0.5
    elseif mode == "custom" then
        local c = s.customFillColor
        return c.r, c.g, c.b
    else -- "class"
        local _, classToken = UnitClass(unit)
        -- Secret-safe: a secret classToken would throw on GetClassColor's table index.
        if classToken and not issecretvalue(classToken) then
            local cc = EllesmereUI.GetClassColor(classToken)
            if cc then return cc.r, cc.g, cc.b end
        end
        return 0.5, 0.5, 0.5
    end
end

-- The health fill in the Class and Custom color modes: the Gradient
-- (healthGradientEnabled / Dir / Color, off by default; the start is the fill
-- color, the end the Gradient color, both at the bar's opacity) or the flat
-- color. The other modes paint from curves the game may keep secret, which a
-- gradient cannot take. Callers paint only when their color changed.
-- The Gradient's End mode (healthGradientEndMode, unset = the picked end color)
-- follows the class of d / unit (a live button) or of tok (a preview's sample
-- member; false: none); they are read only while an End mode is set.
local function RF_SetBarColor(tex, r, g, b, a) tex:GetParent():SetStatusBarColor(r, g, b, a) end
function ns.RF_PaintHealthFill(health, s, mode, r, g, b, a, d, unit, tok)
    if s.healthGradientEnabled and (mode == "class" or mode == "custom") then
        local tex = health:GetStatusBarTexture()
        if tex then
            local c = s.healthGradientColor
            local er, eg, eb = c and c.r or 0.20, c and c.g or 0.20, c and c.b or 0.80
            local em = s.healthGradientEndMode
            if em then
                if tok == nil then tok = ns.RF_EndClassToken(d, unit) end
                er, eg, eb = ns.EllesmereUI.GradientEndColor(em, tok, false, er, eg, eb)
            end
            ns.EllesmereUI.Gradient.Repaint(tex, s.healthGradientDir, r, g, b, a, er, eg, eb, a, RF_SetBarColor)
            -- A Health Bar Overlay portrait's fill copy takes the same Gradient
            -- (the copy hook saw only the white write above).
            if health._rfPtBd then ns.RF_PtFillGradient(health, s.healthGradientDir, r, g, b, er, eg, eb) end
            return
        end
    end
    health:SetStatusBarColor(r, g, b, a)
end

-- The class token a Gradient's End "class" mode follows on a live button: its
-- occupant's (d._clsTok, the identity cache the class fill keeps, cleared on
-- every reassignment, name update and reconnect), read once and cached while
-- plain. false when there is none or it is secret, never nil (nil would read
-- the player's class in EllesmereUI.GradientEndColor). Called only while an End
-- mode is set.
function ns.RF_EndClassToken(d, unit)
    local tok = d and d._clsTok
    if tok then return tok end
    if not unit then return false end
    local _, ct = UnitClass(unit)
    if ct and not issecretvalue(ct) then
        if d then d._clsTok = ct end
        return ct
    end
    return false
end

-- UTF-8 aware character-count cap for an in-frame display name. Shared by the
-- live frames (via ResolveDisplayName) and every preview surface. Skips secret
-- strings entirely (#, string.byte and string.sub all throw on secrets), so a
-- secret name shows verbatim and uncapped. nameMaxLength 0 = off.
-- Takes the caller's settings table `s` so a party override applies correctly.
function ns.CapName(display, s)
    if type(display) ~= "string" then return display end
    if issecretvalue and issecretvalue(display) then return display end
    if display == "" then return display end
    s = s or (db and db.profile)
    local maxLen = s and s.nameMaxLength or 15
    if not maxLen or maxLen <= 0 then return display end
    return EllesmereUI.Utf8Prefix(display, maxLen)
end

-- The Name Format (Text Display, nameFormat): the character name shaped by
-- EllesmereUI.ShortName; unset or "full" shows it whole. Nicknames are never
-- shortened. fmt (a tag's own modifier, [name:abbr]) takes the setting's place.
-- unit: whose name it is; the setting asks EllesmereUI.UnitNameFormat (WoW
-- Forever: First / Last Name leave a non-player's name whole, a mob a member
-- targets included). A tag's modifier shapes any name.
function ns.RF_FormatName(display, s, fmt, unit)
    local mode = fmt or (s and s.nameFormat)
    if not mode or mode == "full" then return display end
    if not fmt then mode = EllesmereUI.UnitNameFormat(mode, unit) end
    return EllesmereUI.ShortName(display, mode)
end

-- Fraction of the frame width the NAME text may fill before auto-truncating
-- (1.0 = full width). Every name-width SetWidth routes through this knob;
-- health text keeps its own inline budget.
ns.RF_NAME_WIDTH_FRACTION = 1.0

-- Display name for a unit. Nickname sources in order: Northern Sky Raid Tools (NSAPI), MethodInternal
-- (EasyNicknameAPI), TimelineReminders, the Liquid addon (LiquidAPI), RakGaming Aliases
-- (RG_UnitName), then CustomNames; falls back to the short character name. NSAPI
-- gets our addon key "EUI" (it has a dedicated per-addon setting + EUI_NICKNAME_TOGGLE callback):
-- NSAPI:GetName self-gates on its global nicknames toggle AND that checkbox and returns the short
-- name when unset, falling through to the next source. Every source gates itself entirely (no
-- EUI-side toggle); pcall keeps a misbehaving external API from breaking name rendering.
-- fmt: a tag's Name Format modifier in place of the setting (ns.RF_FormatName).
local function ResolveDisplayName(unit, applyCap, s, fmt)
    local name, surname = UnitName(unit)
    name = name or ""
    local display
    if NSAPI and NSAPI.GetName then
        local ok, dn = pcall(NSAPI.GetName, NSAPI, name, "EUI")
        if ok and type(dn) == "string"
           and not (issecretvalue and issecretvalue(dn)) and dn ~= "" and dn ~= name then
            display = dn
        end
    end
    -- MethodInternal nicknames (EasyNicknameAPI), second source.
    if not display and EasyNicknameAPI and EasyNicknameAPI.GetNicknameForUnitForSurface then
        local ok, dn, handled = pcall(
            EasyNicknameAPI.GetNicknameForUnitForSurface, unit, "raidFrames")
        if ok and handled == true then
            if type(dn) == "string"
               and not (issecretvalue and issecretvalue(dn)) and dn ~= "" then
                display = dn
            else
                display = ns.RF_FormatName(EllesmereUI.WithSurname(name, surname), s, fmt, unit)
            end
        end
    end
    -- TimelineReminders, gated by its own EllesmereUI checkbox. GetNickname falls back to the
    -- plain unit name when none is set, so HasNickname is checked first to keep the Ambiguate path.
    if not display then
        local TR = TimelineReminders
        if TR and TR.GetNickname and TR.HasNickname and TR.NicknamesEnabledForAddOn then
            local okGate, enabled = pcall(TR.NicknamesEnabledForAddOn, TR, ns.NICK_ADDON)
            if okGate and enabled then
                local okHas, has = pcall(TR.HasNickname, TR, unit)
                if okHas and has then
                    local ok, dn = pcall(TR.GetNickname, TR, unit)
                    if ok and type(dn) == "string"
                       and not (issecretvalue and issecretvalue(dn)) and dn ~= "" then
                        display = dn
                    end
                end
            end
        end
    end
    -- The Liquid addon's LiquidAPI.GetNicknameForEllesmereUI takes the raw UnitName string and returns a nickname or
    -- nil (unset / disabled provider-side / secret or empty name) -- it gates itself. pcall-wrapped
    -- (dot call, single arg, not a method); result re-checked as a clean non-empty string.
    if not display and LiquidAPI and LiquidAPI.GetNicknameForEllesmereUI then
        local ok, dn = pcall(LiquidAPI.GetNicknameForEllesmereUI, name)
        if ok and type(dn) == "string"
           and not (issecretvalue and issecretvalue(dn)) and dn ~= "" then
            display = dn
        end
    end
    -- RakGaming Aliases (RGA), gated on ns._rgaNick (maintained by
    -- RegisterRGALIASNicknames + RGA's module callbacks: true only while RGA is present AND its
    -- "ellesmereui" module is enabled), so this hot path costs one flag read and never dereferences
    -- RGA's settings shape. dn ~= name keeps the Ambiguate path for unaliased units.
    if not display and ns._rgaNick then
        local ok, dn = pcall(RG_UnitName, unit)
        if ok and type(dn) == "string"
           and not (issecretvalue and issecretvalue(dn)) and dn ~= "" and dn ~= name then
            display = dn
        end
    end
    -- CustomNames (LibStub library), set by RegisterCustomNames once it has loaded.
    -- UnitName returns the raw name when none is set, so dn ~= name keeps the
    -- Ambiguate path; a secret name is never compared.
    if not display and ns._customNames and not (issecretvalue and issecretvalue(name)) then
        local ok, dn = pcall(ns._customNames.UnitName, unit)
        if ok and type(dn) == "string"
           and not (issecretvalue and issecretvalue(dn)) and dn ~= "" and dn ~= name then
            display = dn
        end
    end
    if not display then
        if Ambiguate then name = Ambiguate(name, "short") end
        display = ns.RF_FormatName(EllesmereUI.WithSurname(name, surname), s, fmt, unit)
    end
    -- Cap only the in-frame name (applyCap), not the top name bar banner.
    if applyCap then display = ns.CapName(display, s) end
    return display
end

-- Background color: class color when bgClassColored, else the custom bg color.
-- Returns r, g, b, a (alpha = bgDarkness). Mirrors the health-fill class option.
function ns.GetBgColor(unit, s)
    s = s or db.profile
    local a = (s.bgDarkness or 50) / 100
    if s.bgClassColored and unit and UnitExists(unit) then
        local _, classToken = UnitClass(unit)
        -- classToken can be secret (out-of-range/uninspectable units) and indexing GetClassColor's
        -- tables with one throws "table index is secret"; fall back to custom bg when secret/nil.
        if classToken and not issecretvalue(classToken) then
            local cc = EllesmereUI.GetClassColor(classToken)
            if cc then return cc.r, cc.g, cc.b, a end
        end
    end
    -- Partial/imported profiles can lack the key (field report 2026-08-16).
    local c = s.customBgColor or defaults.customBgColor
    return c.r, c.g, c.b, a
end

-- Class/custom color resolution for the Top Name Bar text (no accent mode).
local function GetTopNameBarColor(unit, s)
    s = s or db.profile
    if (s.topNameBarTextColorMode or "class") == "custom" then
        local c = s.topNameBarTextColor or { r = 1, g = 1, b = 1 }
        return c.r, c.g, c.b
    end
    local _, classToken = UnitClass(unit)
    if classToken and not issecretvalue(classToken) then
        local cc = EllesmereUI.GetClassColor(classToken)
        if cc then return cc.r, cc.g, cc.b end
    end
    return 1, 1, 1
end

-- Top Name Bar text placement. With Attach Role Icons the name is bounded clear of a shown
-- icon's side (tnb._euiRoleIcon, "..." past it); a centred name keeps equal room both sides.
function ns.RF_PlaceTopNameText(tnbText, tnb, s)
    local align = s.topNameBarTextAlign or "center"
    local ox = s.topNameBarTextOffsetX or 0
    local oy = s.topNameBarTextOffsetY or 0
    tnbText:ClearAllPoints()
    local padL, padR
    if s.roleIconOnNameBar and tnb._euiRoleIcon ~= false then
        local pos = s.roleNameBarPosition or "left"
        local room = (s.roleIconSize or 14) + 4
        local rx = s.roleNameBarOffsetX or 0
        if pos:find("left") then padL = room + rx elseif pos:find("right") then padR = room - rx end
    end
    if padL or padR then
        padL, padR = math.max(4, padL or 4), math.max(4, padR or 4)
        if align ~= "left" and align ~= "right" then
            padL = math.max(padL, padR); padR = padL
        end
        tnbText:SetPoint("LEFT", tnb, "LEFT", padL + ox, oy)
        tnbText:SetPoint("RIGHT", tnb, "RIGHT", -padR + ox, oy)
        tnbText:SetJustifyH((align == "left" and "LEFT") or (align == "right" and "RIGHT") or "CENTER")
    elseif align == "left" then
        tnbText:SetPoint("LEFT", tnb, "LEFT", 4 + ox, oy); tnbText:SetJustifyH("LEFT")
    elseif align == "right" then
        tnbText:SetPoint("RIGHT", tnb, "RIGHT", -4 + ox, oy); tnbText:SetJustifyH("RIGHT")
    else
        tnbText:SetPoint("CENTER", tnb, "CENTER", ox, oy); tnbText:SetJustifyH("CENTER")
    end
    tnbText:SetJustifyV("MIDDLE")
end

-- Reserve the Top Name Bar's height from the TOP of a frame and style it. Shared by real buttons
-- and every preview so they never drift. Layout + appearance only; the caller sets name text +
-- color. Returns the reserved height (0 when disabled; health re-anchors flush to the top).
-- Show on Bottom (topNameBarBottom): the bar takes the frame's BOTTOM edge instead. Health starts
-- flush at the top (same height), and the power bar and the uniform anchor region (health +
-- power) end on the bar. Those two, and the bar's own edge, are re-anchored only while the option
-- is or just was on, so the top layout never touches them.
local function LayoutTopNameBar(s, baseH, powerH, healthBar, tnb, tnbBg, tnbText, powerBar, preview)
    local enabled = s.topNameBarEnabled
    local topBarH = enabled and PixelSnap(s.topNameBarHeight or 20) or 0
    local bottomY = (enabled and s.topNameBarBottom == true) and topBarH or 0
    local parent
    if healthBar then
        -- A party portrait's bars' area (EUI_RaidFrames_Portrait.lua), else the frame.
        parent = healthBar._euiBarArea or healthBar:GetParent()
        local topY = (bottomY > 0) and 0 or -topBarH
        healthBar:ClearAllPoints()
        healthBar:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, topY)
        healthBar:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, topY)
        healthBar:SetHeight(PixelSnap(baseH - ns.RF_HealthPowerInset(s, powerH) - topBarH))
        if bottomY > 0 or (healthBar._euiTnbBottomY or 0) > 0 then
            local uref = healthBar._euiUniformRef
            -- Aura containers protect these once anchored: a combat pass leaves
            -- them for the next one (the stamp stays unchanged).
            if not (InCombatLockdown() and ((powerBar and powerBar:IsProtected())
                or (uref and uref:IsProtected()))) then
                if uref then
                    uref:ClearAllPoints()
                    uref:SetPoint("TOPLEFT", healthBar, "TOPLEFT", 0, 0)
                    uref:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, bottomY)
                end
                if powerBar then
                    powerBar:ClearAllPoints()
                    powerBar:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, bottomY)
                    powerBar:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, bottomY)
                end
                healthBar._euiTnbBottomY = bottomY
            end
        end
    end
    if not tnb then return topBarH end
    if not enabled then
        if tnb._divider then ns.RF_ApplyTopNameDivider(tnb, s, preview) end
        tnb:Hide()
        return topBarH
    end
    if parent and (bottomY > 0 or tnb._euiTnbBottom) then
        tnb:ClearAllPoints()
        if bottomY > 0 then
            tnb:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
            tnb:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
        else
            tnb:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
            tnb:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
        end
        tnb._euiTnbBottom = (bottomY > 0) or nil
    end
    tnb:SetHeight(topBarH)
    if tnbBg then
        local bgc = s.topNameBarBgColor or {}
        tnbBg:SetColorTexture(bgc.r or 17/255, bgc.g or 17/255, bgc.b or 17/255, (s.topNameBarBgOpacity or 80) / 100)
    end
    if tnbText then
        ApplyFont(tnbText, s.topNameBarTextSize or 11)
        ns.RF_PlaceTopNameText(tnbText, tnb, s)
        -- Force re-layout on a JustifyH change (WoW doesn't relayout otherwise)
        local cur = tnbText:GetText()
        if cur then tnbText:SetText(""); tnbText:SetText(cur) end
    end
    tnb:Show()
    if s.topNameBarDivider == true or tnb._divider then ns.RF_ApplyTopNameDivider(tnb, s, preview) end
    return topBarH
end

-- Live name refresh for every raid, party and Extra Frames button. Fired by the external
-- nickname-provider callbacks so changes apply instantly without a /reload.
function ns.RefreshAllNames()
    local s = db and db.profile
    if not s then return end
    local function refresh(unit, btn)
        local d = GetFFD(btn)
        -- Party buttons read through the party proxy so a per-party cap applies.
        local bs = (d and d._isParty) and (ns._scaledPartyProxy or s) or (d and d._isExtra and ns._scaledExtraProxy) or s
        if d then ns.RF_TextNames(d, unit) end
        -- The Top Name Bar keeps the level in front of the name as the name does.
        local attach = ns.RF_TextNameAttach(bs)
        if d and d.topNameBarText and bs.topNameBarEnabled then
            if attach then
                ns._RFNameWithLevel(d.topNameBarText, ResolveDisplayName(unit, false, bs), unit, attach)
            else
                d.topNameBarText:SetText(ResolveDisplayName(unit, false, bs))
            end
            local tr, tg, tb = GetTopNameBarColor(unit, bs)
            d.topNameBarText:SetTextColor(tr, tg, tb)
        end
    end
    for unit, btn in pairs(unitToButton) do refresh(unit, btn) end
    for unit, btn in pairs(ns._partyUnitToButton) do refresh(unit, btn) end
    for unit, btn in pairs(ns._xfUnitToButton) do refresh(unit, btn) end
end

-- A preview text's color for its color mode: accent, class (classToken: the sample member's
-- class; none, as for a pet, reads white), power (pToken: the sample member's power type) or
-- custom (custom: the color). r, g, b: the color without one.
function ns.RF_PreviewTextColor(mode, custom, classToken, r, g, b, pToken)
    if mode == "accent" then
        local ar, ag, ab = EllesmereUI.ResolveActiveAccent()
        if ar then return ar, ag, ab end
    elseif mode == "class" then
        local cc = EllesmereUI.GetClassColor(classToken)
        return cc.r, cc.g, cc.b
    elseif mode == "power" then
        local pc = EllesmereUI.GetPowerColor(pToken or "MANA")
        if pc then return pc.r, pc.g, pc.b end
    elseif custom then
        return custom.r, custom.g, custom.b
    end
    return r, g, b
end

-- Anchor a FontString to the health bar using the shared position scheme of the texts.
-- Optional width clamps long values like health text.
function ns.AnchorRFText(fs, health, pos, ox, oy, width)
    if not fs or not health then return end
    fs:ClearAllPoints()
    if width then fs:SetWidth(width); fs:SetHeight(0) end
    ox = ox or 0; oy = oy or 0
    if pos == "topleft" then
        fs:SetPoint("TOPLEFT", health, "TOPLEFT", 2 + ox, -2 + oy)
        fs:SetJustifyH("LEFT"); fs:SetJustifyV("TOP")
    elseif pos == "top" then
        fs:SetPoint("TOP", health, "TOP", ox, -2 + oy)
        fs:SetJustifyH("CENTER"); fs:SetJustifyV("TOP")
    elseif pos == "topright" then
        fs:SetPoint("TOPRIGHT", health, "TOPRIGHT", -2 + ox, -2 + oy)
        fs:SetJustifyH("RIGHT"); fs:SetJustifyV("TOP")
    elseif pos == "left" then
        fs:SetPoint("LEFT", health, "LEFT", 2 + ox, oy)
        fs:SetJustifyH("LEFT"); fs:SetJustifyV("MIDDLE")
    elseif pos == "right" then
        fs:SetPoint("RIGHT", health, "RIGHT", -2 + ox, oy)
        fs:SetJustifyH("RIGHT"); fs:SetJustifyV("MIDDLE")
    elseif pos == "bottomleft" then
        fs:SetPoint("BOTTOMLEFT", health, "BOTTOMLEFT", 2 + ox, 2 + oy)
        fs:SetJustifyH("LEFT"); fs:SetJustifyV("BOTTOM")
    elseif pos == "bottom" then
        fs:SetPoint("BOTTOM", health, "BOTTOM", ox, 2 + oy)
        fs:SetJustifyH("CENTER"); fs:SetJustifyV("BOTTOM")
    elseif pos == "bottomright" then
        fs:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", -2 + ox, 2 + oy)
        fs:SetJustifyH("RIGHT"); fs:SetJustifyV("BOTTOM")
    else -- "center"
        fs:SetPoint("CENTER", health, "CENTER", ox, oy)
        fs:SetJustifyH("CENTER"); fs:SetJustifyV("MIDDLE")
    end
    -- Force re-render after a JustifyH change (mirrors the name/health text fns).
    local txt = fs:GetText()
    fs:SetText(""); fs:SetText(txt or "")
end

-------------------------------------------------------------------------------
--  Custom Health / Power Text: one EllesmereUI.TextTags catalog for both. A
--  piece is (unit, s, pv); unit nil is a preview (pv's made-up values, else the
--  schema sample). Values only reach a format setter, never a comparison. Dead
--  or offline keeps the text: [hp] names the status, [hp:pct] reads 0 (as UF).
-------------------------------------------------------------------------------
do
    local TextTags = EllesmereUI.TextTags
    local sformat, sfind, ssub, unpack = string.format, string.find, string.sub, unpack
    local UnitHealthMax, UnitPowerMax = UnitHealthMax, UnitPowerMax
    local UnitPowerPercent, UnitGetTotalAbsorbs = UnitPowerPercent, UnitGetTotalAbsorbs
    local UnitInRaid, GetRaidRosterInfo, IsInRaid = UnitInRaid, GetRaidRosterInfo, IsInRaid
    local SCHEMA = TextTags.UNIT.keys
    local IsZeroValue = EllesmereUI.IsZeroValue

    -- OFFLINE / DEAD, nil while alive and connected (clean booleans for group units).
    local function Status(unit, pv)
        if unit then
            if not UnitIsConnected(unit) then return EllesmereUI.L("OFFLINE") end
            if UnitIsDeadOrGhost(unit) then return EllesmereUI.L("DEAD") end
        elseif pv then
            if pv.offline then return EllesmereUI.L("OFFLINE") end
            if pv.dead then return EllesmereUI.L("DEAD") end
        end
    end

    local function GetHealth(unit, max)
        if max then return UnitHealthMax(unit) or 0 end
        return UnitHealth(unit, true) or 0
    end
    local function GetPower(unit, max)
        local pType = UnitPowerType(unit)
        if max then return UnitPowerMax(unit, pType) or 0 end
        return UnitPower(unit, pType) or 0
    end

    -- [hp], [pp] and their :max / :abr keys. Current health names the status, so
    -- Health / Max names it once ("DEAD / 150 K").
    local function Amount(key)
        local kind = ssub(key, 1, 2)
        local get = kind == "hp" and GetHealth or GetPower
        local max, abr = sfind(key, ":max", 1, true) ~= nil, sfind(key, ":abr", 1, true) ~= nil
        local status = kind == "hp" and not max
        local pctKey, perKey, def = kind .. "Pct", kind .. "Per", SCHEMA[key]
        local valueType = kind == "hp" and (max and "maxHealth" or "health") or "power"
        return function(unit, s, pv)
            local st = status and Status(unit, pv)
            if st then return st end
            local v
            if unit then
                v = get(unit, max)
            elseif pv and pv[perKey] then
                v = max and 100 * pv[perKey] or (pv[pctKey] or 0) * pv[perKey]
            else
                -- No preview values: the schema sample as the Number Format draws it.
                return TextTags.Sample(def)
            end
            if abr then return AbbreviateValue(v, valueType) end
            -- A preview value can be fractional: whole as %d had it.
            if not unit then v = math.floor(v) end
            return ns.EllesmereUI.FormatFullValue(v)
        end
    end

    local function HealthPct(unit, s, pv)
        if unit then
            if UnitIsDeadOrGhost(unit) then return "0" end
            return sformat("%d", GetSafeHealthPercent(unit) or 0)
        end
        if pv and pv.hpPct then return sformat("%d", pv.dead and 0 or pv.hpPct) end
        return SCHEMA["hp:pct"].sample
    end
    local function PowerPct(unit, s, pv)
        if unit then
            return sformat("%d", UnitPowerPercent(unit, UnitPowerType(unit), true, CurveConstants.ScaleTo100) or 0)
        end
        if pv and pv.ppPct then return sformat("%d", pv.ppPct) end
        return SCHEMA["pp:pct"].sample
    end

    -- Full and abbreviated amounts blank at zero, as the Unit Frames' Absorb Short.
    local function Absorb(key, get)
        local abr, def = sfind(key, ":abr", 1, true) ~= nil, SCHEMA[key]
        return function(unit)
            if not unit then return TextTags.Sample(def) end
            local v = get(unit) or 0
            if abr then
                if IsZeroValue(v) then return "" end
                return AbbreviateValue(v, "absorb")
            end
            return ns.EllesmereUI.FormatFullAmount(v)
        end
    end

    -- [name] and [target], plain or with a Name Format modifier ([name:abbr]):
    -- fmt, when given, takes the place of the text's Name Format, so the cap
    -- still comes last and nicknames stay whole. [name:last] and [target:last]
    -- show nothing for your own unit while your name is your first name alone
    -- (OwnSurnameHidden: WoW Forever, Blizzard's My Surname off).
    local function NamePiece(key, fmt)
        local sample = SCHEMA[key].sample
        return function(unit, s, pv)
            if unit and fmt == "last" and EllesmereUI.OwnSurnameHidden(unit) then return "" end
            if unit then return ResolveDisplayName(unit, true, s, fmt) end
            -- A preview member's name as its name text would show it.
            if fmt and pv and pv.rawName then
                return ns.CapName(ns.RF_FormatName(pv.rawName, s, fmt), s)
            end
            return pv and pv.name or sample
        end
    end
    -- The target's name through the same resolver, uncapped (Name Max Length is the
    -- unit's own name, and only a clean name could be capped); a secret one passes raw.
    local targetOf = setmetatable({}, { __index = function(t, unit)
        local v = unit .. "target"
        t[unit] = v
        return v
    end })
    local function TargetPiece(key, fmt)
        local sample = SCHEMA[key].sample
        return function(unit, s)
            if not unit then return sample end
            local tunit = targetOf[unit]
            if not UnitExists(tunit) then return "" end
            if fmt == "last" and EllesmereUI.OwnSurnameHidden(tunit) then return "" end
            local name = UnitName(tunit)
            if issecretvalue(name) then return name end
            return ResolveDisplayName(tunit, false, s, fmt)
        end
    end
    local function Group(unit)
        if not unit then return SCHEMA.group.sample end
        if not IsInRaid() then return "" end
        local idx = UnitInRaid(unit)
        if idx and not issecretvalue(idx) then
            local _, _, subgroup = GetRaidRosterInfo(idx)
            return subgroup or ""
        end
        return ""
    end

    local CATALOG = TextTags.Bind(TextTags.UNIT, {
        ["hp"] = Amount("hp"), ["hp:abr"] = Amount("hp:abr"), ["hp:max"] = Amount("hp:max"),
        ["hp:max:abr"] = Amount("hp:max:abr"), ["hp:pct"] = HealthPct,
        ["pp"] = Amount("pp"), ["pp:abr"] = Amount("pp:abr"), ["pp:max"] = Amount("pp:max"),
        ["pp:max:abr"] = Amount("pp:max:abr"), ["pp:pct"] = PowerPct,
        ["absorb"] = Absorb("absorb", UnitGetTotalAbsorbs),
        ["absorb:abr"] = Absorb("absorb:abr", UnitGetTotalAbsorbs),
        ["healabsorb"] = Absorb("healabsorb", UnitGetTotalHealAbsorbs),
        ["healabsorb:abr"] = Absorb("healabsorb:abr", UnitGetTotalHealAbsorbs),
        ["name"] = NamePiece("name"), ["name:first"] = NamePiece("name:first", "first"),
        ["name:last"] = NamePiece("name:last", "last"), ["name:abbr"] = NamePiece("name:abbr", "abbr"),
        ["target"] = TargetPiece("target"), ["target:first"] = TargetPiece("target:first", "first"),
        ["target:last"] = TargetPiece("target:last", "last"), ["target:abbr"] = TargetPiece("target:abbr", "abbr"),
        ["group"] = Group,
    })
    ns.RF_TextTags = CATALOG

    -- Compiled once per parse (the engine caches parses per template): fmt, the
    -- pieces in tag order, each piece's value class (cls), their count and the value
    -- classes the template reads.
    local compiled = setmetatable({}, { __mode = "k" })
    function ns.RF_CustomCompile(template)
        local parsed = TextTags.Parse(CATALOG, template)
        if not parsed then return nil end
        local cc = compiled[parsed]
        if cc then return cc end
        local keys, map, pieces, cls = parsed.keys, CATALOG.map, {}, {}
        for i = 1, #keys do pieces[i], cls[i] = map[keys[i]], SCHEMA[keys[i]].reads end
        cc = { fmt = parsed.fmt, pieces = pieces, cls = cls, n = #keys, reads = parsed.reads }
        compiled[parsed] = cc
        return cc
    end
    local Compile = ns.RF_CustomCompile

    -- Paints a template; returns the value classes it reads (TextTags' reads set),
    -- or false (blank) for a missing or empty one. args: a button's values for this
    -- text, kept between paints; a / b: only the pieces reading those classes are
    -- read again, the rest keep their values (a nil, a new template or no args:
    -- every piece, as on the previews).
    local scratch = {}
    local function CustomTextInto(fs, template, unit, s, pv, args, a, b)
        local cc = Compile(template)
        if not cc then
            fs:SetText("")
            return false
        end
        if not args then
            args, a = scratch, nil
        elseif args.cc ~= cc then
            args.cc, a = cc, nil
        end
        local pieces, cls, n = cc.pieces, cc.cls, cc.n
        for k = 1, n do
            if not a or cls[k] == a or cls[k] == b then args[k] = pieces[k](unit, s, pv) end
        end
        fs:SetFormattedText(cc.fmt, unpack(args, 1, n))
        return cc.reads
    end
    ns.RF_CustomTextInto = CustomTextInto
end

-- Health text in one of the health text modes (Custom texts paint through RF_CustomTextInto). A
-- unit's values are read only in the modes that show them; a preview (unit nil) shows made-up
-- ones, perPct per percent. Returns false for None or an unknown mode, which blank the text;
-- otherwise true. The whole percent is cut, never rounded, as on every other EllesmereUI frame:
-- "%d" takes a secret percent too.
function ns.RF_HealthTextInto(fs, mode, pct, unit, perPct)
    local v
    if mode == "percent" then
        fs:SetFormattedText("%d%%", pct)
    elseif mode == "percentNoSign" then
        fs:SetFormattedText("%d", pct)
    elseif mode == "number" then
        if unit then v = UnitHealth(unit, true) else v = pct * perPct end
        if v then fs:SetText(AbbreviateValue(v, "health")) end
    elseif mode == "numberPercent" or mode == "percentNumber" then
        if unit then v = UnitHealth(unit, true) else v = pct * perPct end
        local numStr = v and AbbreviateValue(v, "health") or "0"
        if mode == "numberPercent" then
            fs:SetFormattedText("%s | %d%%", numStr, pct)
        else
            fs:SetFormattedText("%d%% | %s", pct, numStr)
        end
    elseif mode == "missing" then
        if unit then v = UnitHealthMissing(unit, true) else v = (100 - pct) * perPct end
        fs:SetText(C_StringUtil.TruncateWhenZero(v))
        if v and fs:GetText() then fs:SetText(AbbreviateValue(v, "health")) end
    else
        fs:SetText("")
        return false
    end
    return true
end

-- Format a heal-absorb amount into a FontString. mode: "amount" (full), "short" (abbreviated like
-- 240k), "none"/nil (blank). C_StringUtil.TruncateWhenZero blanks at zero; its result (and GetText
-- after) is a SECRET string for a secret absorb, so ONLY feed it to SetText or test truthiness --
-- never compare it (== "" taints). "short" gates on GetText truthiness alone (non-nil exactly when
-- non-zero) before abbreviating.
function ns.FormatHealAbsorbInto(fs, amt, mode)
    if not fs then return end
    if not mode or mode == "none" then fs:SetText(""); return end
    fs:SetText(C_StringUtil.TruncateWhenZero(amt or 0))
    if mode == "short" and fs:GetText() then
        fs:SetText(AbbreviateValue(amt or 0, "absorb"))
    end
end

-- Update one button's Heal Absorb Texts. Called from the absorb-only event path
-- (UNIT_HEAL_ABSORB_AMOUNT_CHANGED), which runs no full button update.
function ns.UpdateHealAbsorbTextFor(button, unit)
    ns.RF_TextHealAbsorb(GetFFD(button), unit)
end

-- Maps a dispel type to its saved-color key. The "" type (Bleed/physical) is
-- stored under dispelColorBleed.
local DISPEL_COLOR_KEYS = {
    Magic   = "dispelColorMagic",
    Curse   = "dispelColorCurse",
    Disease = "dispelColorDisease",
    Poison  = "dispelColorPoison",
    [""]    = "dispelColorBleed",
}

-- Resolve a dispel type's color: user value (via the proxy `s`) falling back to the DISPEL_COLORS
-- default. Returns nil for an unknown/nil type so callers keep their own fallback behavior.
local function GetDispelColor(dtype, s)
    s = s or db.profile
    local key = DISPEL_COLOR_KEYS[dtype]
    if key then
        local c = s[key]
        if c then return c end
    end
    return DISPEL_COLORS[dtype]
end

local function GetPowerColor(unit)
    local _, pToken = UnitPowerType(unit)
    if pToken and EllesmereUI.GetPowerColor then
        local info = EllesmereUI.GetPowerColor(pToken)
        if info then return info.r, info.g, info.b end
    end
    local pType = UnitPowerType(unit) or 0
    local info = PowerBarColor[pType]
    if info then return info.r, info.g, info.b end
    return 0.5, 0.5, 0.5
end

-- The power fill: the Gradient (powerGradientEnabled / Dir / Color, off by
-- default) from the power color to the Gradient color on the fill texture, or
-- the flat power color. The power color is the power type's palette color, never
-- secret. d: a live button's state, whose fill paints through the memoized
-- Gradient.Paint once d._pwGrad names the texture already painted (the restyle
-- passes clear it where they swap the fill texture); without d (the previews)
-- it always paints.
function ns.RF_PaintPowerFill(power, s, r, g, b, d)
    local tex = s.powerGradientEnabled and power:GetStatusBarTexture()
    if not tex then
        if d then d._pwGrad = nil end
        power:SetStatusBarColor(r, g, b, 1)
        return
    end
    local G = ns.EllesmereUI.Gradient
    local paint = G.Repaint
    if d then
        if d._pwGrad == tex then paint = G.Paint end
        d._pwGrad = tex
    end
    local c = s.powerGradientColor
    paint(tex, s.powerGradientDir, r, g, b, 1,
        c and c.r or 0.20, c and c.g or 0.20, c and c.b or 0.80, 1, RF_SetBarColor)
end

-- Power type + color + bounds (+ the opt-in power-colored bg) for a button's
-- power bar: identity-class state that only moves on UNIT_DISPLAYPOWER, an
-- occupant change or a full paint -- Blizzard's CompactUnitFrame recolors
-- power on exactly those edges -- so the per-tick UNIT_POWER_UPDATE path pushes
-- the value alone. Stamps d._pwType (nil = not derived for this occupant).
-- force = full paint: settings may have changed, so the bg re-tints even when
-- the type/darken stamps still match.
ns._RFPowerTypeEdge = function(d, unit, force)
    local pType = UnitPowerType(unit) or 0
    local pr, pg, pb = GetPowerColor(unit)
    d._pwType = pType
    d.power:SetMinMaxValues(0, 100)
    local s = d._isParty and ns._scaledPartyProxy or (d._isExtra and ns._scaledExtraProxy) or ns._scaledProfile
    if s.powerGradientEnabled or d._pwGrad then
        ns.RF_PaintPowerFill(d.power, s, pr, pg, pb, d)
    else
        d.power:SetStatusBarColor(pr, pg, pb, 1)
    end
    if s.powerBgPowerColored and d.powerBg then
        local f = ns.EllesmereUI.GetPowerBgDarkenFactor()
        if force or d._pwBgTintType ~= pType or d._pwBgTintF ~= f then
            d.powerBg:SetColorTexture(pr * f, pg * f, pb * f, (s.powerBgDarkness or 70) / 100)
            d._pwBgTintType = pType
            d._pwBgTintF = f
        end
    end
    -- Power Text's color is identity-class state too (its Power mode is this type's color).
    if d._pwtOn then ns.RF_TextPowerColor(d, unit, s, pr, pg, pb) end
end

-------------------------------------------------------------------------------
--  Power Text formatting. The texts, their visibility (only while the power bar
--  shows) and the event paths live in EUI_RaidFrames_TextPaint.lua.
-------------------------------------------------------------------------------

-- Power text in one of its modes (Health Text's minus Missing). pct: the bar's percent
-- (UnitPowerPercent, which can be secret in combat: it only ever reaches a format setter).
-- unit + pType: the live unit, blank while dead or offline like Health Text (both checks return
-- clean booleans for group units); its amount is read only in the modes that show it and goes
-- straight through AbbreviateValue into the setter, never compared. A preview (unit nil)
-- shows made-up amounts, perPct per percent. Returns false when it blanks the text (dead,
-- offline, None or an unknown mode), otherwise true.
function ns.RF_PowerTextInto(fs, mode, pct, unit, pType, perPct)
    if unit and (UnitIsDeadOrGhost(unit) or not UnitIsConnected(unit)) then
        fs:SetText("")
        return false
    end
    if mode == "percent" then
        fs:SetFormattedText("%d%%", pct)
    elseif mode == "percentNoSign" then
        fs:SetFormattedText("%d", pct)
    elseif mode == "number" or mode == "numberPercent" or mode == "percentNumber" then
        local num
        if unit then num = AbbreviateValue(UnitPower(unit, pType), "power") else num = AbbreviateValue(pct * perPct, "power") end
        if mode == "number" then
            fs:SetText(num)
        elseif mode == "numberPercent" then
            fs:SetFormattedText("%s | %d%%", num, pct)
        else
            fs:SetFormattedText("%d%% | %s", pct, num)
        end
    else
        fs:SetText("")
        return false
    end
    return true
end

-------------------------------------------------------------------------------
--  Level formatting: the unit's level in front of the name ("60 Name", the WoW
--  Forever default, or "60 | Name") or on its own spot. UNIT_LEVEL (a level-only
--  repaint, ns._RFRepaintLevel) is registered only while some view shows the level.
--  The level is the effective one (scaled content), like the suite's other level
--  texts.
-------------------------------------------------------------------------------

-- The attached positions and their formats: known level, unknown ("??") level.
ns.RF_LEVEL_ATTACH = {
    name    = { "%d %s", "?? %s" },
    nameDiv = { "%d | %s", "?? | %s" },
}

-- The level as text: a secret level goes straight to the setter (never compared),
-- "??" for a unit too far above to read, blank while it is not known yet.
ns._RFLevelInto = function(fs, unit)
    local lvl = ns.EllesmereUI.UnitShownLevel(unit)
    if issecretvalue(lvl) then
        fs:SetFormattedText("%d", lvl)
    elseif not lvl or lvl == 0 then
        fs:SetText("")
    elseif lvl < 0 then
        fs:SetText("??")
    else
        fs:SetFormattedText("%d", lvl)
    end
end

-- The level the previews show on every sample member: the player's own.
ns._RFPreviewLevel = function()
    local lvl = UnitEffectiveLevel("player")
    if issecretvalue(lvl) or not lvl or lvl <= 0 then return 60 end
    return lvl
end

-- Attach to Name: the name text in an attached position's format (fmt, from
-- RF_LEVEL_ATTACH). The name (possibly secret) and the level only ever reach the
-- format setter; an unknown level, or a name not known yet (empty), leaves the
-- name alone.
ns._RFNameWithLevel = function(fs, name, unit, fmt)
    local lvl = ns.EllesmereUI.UnitShownLevel(unit)
    local nameKnown = issecretvalue(name) or (name ~= nil and name ~= "")
    if not nameKnown then
        fs:SetText(name)
    elseif issecretvalue(lvl) then
        fs:SetFormattedText(fmt[1], lvl, name)
    elseif not lvl or lvl == 0 then
        fs:SetText(name)
    elseif lvl < 0 then
        fs:SetFormattedText(fmt[2], name)
    else
        fs:SetFormattedText(fmt[1], lvl, name)
    end
end

I.GetClassicHealthCurve, I.GetDispelColor = GetClassicHealthCurve, GetDispelColor
I.GetHealthColor, I.GetPowerColor = GetHealthColor, GetPowerColor
ns.RF_GetHealthColor = GetHealthColor
I.GetSafeHealthPercent, I.GetTopNameBarColor = GetSafeHealthPercent, GetTopNameBarColor
I.LayoutTopNameBar, I.ResolveDisplayName = LayoutTopNameBar, ResolveDisplayName
I.broken = false
