if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EllesmereUI_AuraKit.lua Shared engine for the 12.1 aura container system. Every
-- EllesmereUI module consumes aura displays through this file; modules never call
-- AddAuraGroup / AddAuraSlot / button setters directly. Centralizing this gives us one
-- place for filter-string normalization (exact-string dedup inside the engine),
-- decoration presets, the restyle registry, and combat-safe creation.

local AK = {}
EllesmereUI.AuraKit = AK

local InCombatLockdown = InCombatLockdown
local CreateFrame = CreateFrame
local issecretvalue = issecretvalue or function() return false end

------------------------------------------------------------------------------
-- Filter normalization
--
-- The engine batches aura parsing per container by EXACT filter string. Two
-- groups only share one scan if their strings are byte-identical, so every
-- filter in the suite is built through AK.Filter to guarantee one canonical
-- token order: base polarity first (HELPFUL/HARMFUL), then the remaining
-- tokens sorted alphabetically (negated tokens sort by their bare name).
------------------------------------------------------------------------------

local filterCache = {}

local function TokenSortKey(token)
    if token:sub(1, 1) == "!" then
        return token:sub(2) .. "!" -- negation sorts directly after its bare token
    end
    return token
end

function AK.Filter(...)
    local key = table.concat({ ... }, "|")
    local cached = filterCache[key]
    if cached then return cached end

    local base, rest = nil, {}
    for i = 1, select("#", ...) do
        local token = select(i, ...)
        if token == "HELPFUL" or token == "HARMFUL" then
            base = token
        else
            rest[#rest + 1] = token
        end
    end
    table.sort(rest, function(a, b) return TokenSortKey(a) < TokenSortKey(b) end)

    local out
    if base and #rest > 0 then
        out = base .. "|" .. table.concat(rest, "|")
    else
        out = base or table.concat(rest, "|")
    end

    filterCache[key] = out
    return out
end

------------------------------------------------------------------------------
-- Duration text formatters
--
-- SetDurationText accepts a NumericFormatter object evaluated engine-side against the
-- (possibly secret) remaining duration. A SecondsFormatter cannot drop the unit on
-- seconds, so this is a banded NumericRuleFormatter that reads like Blizzard's buff
-- frame: bare seconds ("10"), then "2m" from 90 seconds, "2h" from 90 minutes and "2d"
-- from 36 hours, each rounded up. Seconds round up as well, so the text never reads 0
-- while time remains, unless the account turns on Global Settings' Round Timer
-- Seconds Down, which rounds them down as Blizzard's buff frame does.
------------------------------------------------------------------------------

local durationFormatter, durationFormatterS
local preciseDurationFormatters = {}
-- One second past Blizzard's switch to hours and to days; see the band note below.
local HOURS_AT, DAYS_AT = 5401, 129601

-- Round Timer Seconds Down, read once: every timer keeps the formatter it was
-- handed, so a change waits for the reload its row asks for.
local secondsDown
local function SecondsRoundDown()
    if secondsDown == nil then
        secondsDown = EllesmereUIDB and EllesmereUIDB.timerSecondsDown == true or false
    end
    return secondsDown
end

local function BuildRuleDurationFormatter(withSecondsUnit, preciseThreshold, decimalThreshold)
    if not (C_StringUtil and C_StringUtil.CreateNumericRuleFormatter
        and Enum.NumericRuleFormatRounding) then
        return nil
    end
    local Up = Enum.NumericRuleFormatRounding.Up
    local secRound = SecondsRoundDown() and Enum.NumericRuleFormatRounding.Down or Up
    local formatter = C_StringUtil.CreateNumericRuleFormatter()
    -- Schema per the field-proven CDM threshold formatter: step/rounding
    -- live at the BREAKPOINT level; components carry only the divisor.
    -- (The original nested step/rounding inside components -- silently
    -- rejected or default-rounded depending on validation strictness.)
    --
    -- The engine picks a band by the raw value, and when that band's rounding
    -- carries the value into the next band it formats the raw value with the
    -- next band's rules. So hours and days start one second past Blizzard's
    -- switch, keeping the rounded-up "90m" and "36h" in their own band, while
    -- minutes start at 90 seconds itself: the seconds count down from "89" in
    -- either rounding, as Blizzard's do.
    local seconds = { threshold = 0, format = withSecondsUnit and "%ds" or "%d", step = 1, rounding = secRound }
    local hours = { threshold = HOURS_AT, format = "%dh", step = 3600, rounding = Up, components = { { div = 3600 } } }
    local days = { threshold = DAYS_AT, format = "%dd", step = 86400, rounding = Up, components = { { div = 86400 } } }
    local points
    -- > 60, not > 0: with the threshold at exactly one minute the m:ss band is
    -- empty and the table would carry duplicate 60-thresholds -- the standard
    -- table renders identically there.
    if preciseThreshold and preciseThreshold > 60 then
        -- Below the selected threshold, a clock-style value such as 5:23; under
        -- a minute plain seconds, as in the standard table (rounded-up seconds
        -- carry 59.5 into the clock, which reads it as exactly 1:00). Minutes
        -- start one second past the threshold so the clock reads "10:00" before
        -- "9:59"; at 90 minutes the clock runs up to the hours.
        points = {
            seconds,
            { threshold = 60, format = "%d:%02d", step = 1, rounding = secRound,
                components = { { div = 60 }, { mod = 60 } } },
        }
        if preciseThreshold + 1 < HOURS_AT then
            points[#points + 1] = { threshold = preciseThreshold + 1, format = "%dm", step = 60, rounding = Up,
                components = { { div = 60 } } }
        end
        points[#points + 1] = hours
        points[#points + 1] = days
    else
        points = {
            seconds,
            { threshold = 90, format = "%dm", step = 60, rounding = Up, components = { { div = 60 } } },
            hours,
            days,
        }
    end
    -- Decimals Below: tenths under the threshold, whole seconds from it up.
    if decimalThreshold then
        seconds.threshold = decimalThreshold
        table.insert(points, 1, { threshold = 0, format = withSecondsUnit and "%.1fs" or "%.1f",
            rounding = Enum.NumericRuleFormatRounding.Nearest })
    end
    local ok = pcall(formatter.SetBreakpoints, formatter, points)
    if not ok then return nil end
    return formatter
end

-- Fallback if the rule formatter is unavailable/rejected: compact
-- one-letter units ("10s"/"2m") -- closest a SecondsFormatter gets.
local function BuildSecondsDurationFormatter()
    local curve = C_CurveUtil.CreateCurve()
    curve:AddPoint(61,        Enum.SecondsFormatterInterval.Minutes)
    curve:AddPoint(3601,      Enum.SecondsFormatterInterval.Hours)
    curve:AddPoint(86401,     Enum.SecondsFormatterInterval.Days)

    local formatter = C_StringUtil.CreateSecondsFormatter()
    formatter:SetDefaultAbbreviation(Enum.SecondsFormatterAbbreviation.OneLetter)
    formatter:SetMinInterval(Enum.SecondsFormatterInterval.Seconds)
    formatter:SetMaxIntervalCurve(curve)
    formatter:SetDesiredUnitCount(1)
    if formatter.SetStripIntervalWhitespace and Enum.SecondsFormatterIntervalWhitespace then
        formatter:SetStripIntervalWhitespace(Enum.SecondsFormatterIntervalWhitespace.Strip)
    end
    return formatter
end

-- showSecondsUnit: seconds readings keep their unit ("10s" instead of "10");
-- minutes and up are identical. Two cached instances -- omitting the arg
-- (every pre-existing caller) returns the bare-seconds formatter. The
-- SecondsFormatter fallback shows the unit in both variants (it cannot drop
-- it) -- the accepted degraded look either way.
-- decimalThreshold (seconds, optional): tenths below it. Pair it with
-- AK.DECIMAL_UPDATE_INTERVAL as the binding's update interval, so the tenths
-- redraw often enough to read.
function AK.GetDurationFormatter(showSecondsUnit, preciseThreshold, decimalThreshold)
    preciseThreshold = tonumber(preciseThreshold)
    if preciseThreshold and preciseThreshold > 0 then
        -- The UI tops out at 90 minutes, where the hours begin. Clamp saved and
        -- imported values too so a malformed profile cannot put the bands out
        -- of order.
        preciseThreshold = math.max(60, math.floor(preciseThreshold + 0.5))
        if preciseThreshold > 5400 then preciseThreshold = 5400 end
    else
        preciseThreshold = nil
    end
    decimalThreshold = tonumber(decimalThreshold)
    if decimalThreshold and decimalThreshold > 0 then
        -- Stay under the next band's 60.
        decimalThreshold = math.min(59, math.max(1, math.floor(decimalThreshold + 0.5)))
    else
        decimalThreshold = nil
    end
    if preciseThreshold or decimalThreshold then
        local key = (showSecondsUnit and "s" or "b") .. (preciseThreshold or 0) .. "d" .. (decimalThreshold or 0)
        if preciseDurationFormatters[key] == nil then
            preciseDurationFormatters[key] = BuildRuleDurationFormatter(showSecondsUnit,
                preciseThreshold, decimalThreshold) or false
        end
        return preciseDurationFormatters[key] or AK.GetDurationFormatter(showSecondsUnit)
    end
    if showSecondsUnit then
        if not durationFormatterS then
            durationFormatterS = BuildRuleDurationFormatter(true) or BuildSecondsDurationFormatter()
        end
        return durationFormatterS
    end
    if not durationFormatter then
        durationFormatter = BuildRuleDurationFormatter() or BuildSecondsDurationFormatter()
    end
    return durationFormatter
end

AK.DECIMAL_UPDATE_INTERVAL = 0.1

-- Stamp for live duration rebinds (d.durationFmtS). Suffixes only when set,
-- keeping the "b<threshold>" shape the Unit Frame rebind compares against.
function AK.DurationFmtStamp(style)
    local stamp = (style.durationShowSeconds and "s" or "b") .. tostring(style.durationPrecisionThreshold or 0)
    if style.durationDecimalThreshold then
        stamp = stamp .. "d" .. tostring(style.durationDecimalThreshold)
    end
    if style.durationColorKey then
        stamp = stamp .. "c" .. style.durationColorKey
    end
    return stamp
end

------------------------------------------------------------------------------
-- Styles and the button registry
--
-- A style describes how a button is decorated. Buttons are Blizzard-owned
-- AuraButton frames, so per-button state lives in an external weak-keyed
-- table (never written onto the button itself). Regions we create are
-- children of the button, anchored inside it; that is a hard engine rule.
------------------------------------------------------------------------------

AK.styles = {}

-- Per-button region refs: bd[button] = { icon, cooldown, stackCarrier, stack,
-- duration, borderHost, styleKey }
local bd = setmetatable({}, { __mode = "k" })

-- styleButtons[styleKey][button] = true, weak keys, for restyling.
local styleButtons = {}

local function GetStyleSet(styleKey)
    local set = styleButtons[styleKey]
    if not set then
        set = setmetatable({}, { __mode = "k" })
        styleButtons[styleKey] = set
    end
    return set
end

-- Style keys whose apply hit a denied button call while auras were secret.
-- 12.1 (build 68745+): engine aura buttons carry the
-- DenyTaintedAccessWhenAurasAreSecret access restriction, applied by the engine
-- immediately AFTER initializeFrame returns -- so creation-window decoration is always
-- legal, but post-creation reads/writes on the BUTTON object from addon code are
-- rejected in secret contexts (our own child regions stay writable). Deferred keys
-- re-queue when the restriction lifts; see the lift watcher below the restyle worker.
local deferredRestyles = {}

-- The button whose initializeFrame callback is running (AK.MakeInitializer):
-- its creation window, where every call into it is legal whatever the aura
-- restriction says (the engine applies the access restriction right after the
-- callback returns). AK.InCreationWindow / AK.CanTouchButton read it.
local initButton

-- Textured dispel ring (style.dispelBorderTexture): the eight slices of an edge file,
-- in a fixed order (the registration loop walks the array part; the named keys are
-- what EllesmereUI.LayoutSecretBorderEdges anchors).
local RING_SLICES = { "topLeft", "topRight", "bottomLeft", "bottomRight", "top", "bottom", "left", "right" }

-- Style keys whose textured ring is laid out from an exact border px. That geometry
-- is pixels at UIParent scale, so a UI scale change moves it, and the engine keeps
-- the geometry it snapshotted at registration: the UI-scale re-apply
-- (EllesmereUI.RegisterPxReapply) restyles these keys, whose changed setKey then
-- re-registers the ring. AK is registered as the owner only while the set has keys.
local pxRingStyles = {}
local function RestylePxRings()
    for key in pairs(pxRingStyles) do AK.RestyleSoon(key) end
end

local function TrackPxRing(d, active)
    local key = d.styleKey
    if not key or d.akRingPx == active then return end
    d.akRingPx = active
    if active then
        if not next(pxRingStyles) then EllesmereUI.RegisterPxReapply(AK, RestylePxRings) end
        pxRingStyles[key] = (pxRingStyles[key] or 0) + 1
    else
        local count = pxRingStyles[key] - 1
        pxRingStyles[key] = count > 0 and count or nil
        if not next(pxRingStyles) then EllesmereUI.RegisterPxReapply(AK, nil) end
    end
end

-- Dispel-type ICON channel (style.dispelTypeIcon): ONE texture per button
-- registered with the engine's NATIVE Icon style
-- (Enum.CustomAuraButtonDispelTypeTextureStyle.Icon). Per aura, the engine
-- stamps the RaidFrame-Icon-Debuff<Type> atlas via AuraUtil.
-- SetAuraDispelTypeIcon, writes a white vertex color, and hides on untyped
-- auras (ShouldShowDispelTypeForAura -- showWithoutDispelType unset), all in
-- Blizzard_CustomAuraButton.lua. The aura's dispel type is never read by our
-- code: identical in and out of the secret-value system. NO customDispelColorMap
-- rides along -- the first build of this channel registered five one-hot
-- alpha-mapped textures and the C-side options processor rejected the maps
-- (all five rendered; the rollback also unhooked the ring until /reload).
-- One options table shared across all buttons (engine securecopies per call).
local DISPEL_ICON_POINTS = {
    topleft = "TOPLEFT", top = "TOP", topright = "TOPRIGHT",
    left = "LEFT", center = "CENTER", right = "RIGHT",
    bottomleft = "BOTTOMLEFT", bottom = "BOTTOM", bottomright = "BOTTOMRIGHT",
}
local DISPEL_ICON_OPTS
do
    local iconStyle = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
        and Enum.CustomAuraButtonDispelTypeTextureStyle.Icon
    if iconStyle ~= nil then
        DISPEL_ICON_OPTS = { style = iconStyle, showWhenHarmful = true, showWhenHelpful = false }
    end
end

-- An icon's texcoords under a style. A shaped icon (iconShape with a mask) keeps
-- its button's rect and takes coordinates past 0-1, as Action Bars' shaped icons
-- do: the mask's opening is the button's middle visRatio (each shape's art leaves
-- shapeInsetPx of its 128 clear on every side), and the art's middle (1 - 2 * zoom)
-- fills it, the crop an unshaped icon takes at the same Icon Zoom. Shared with the
-- Player Aura Bars options preview.
function AK.IconTexCoord(style)
    if style.iconShape and style.iconShape ~= "none" and style.shapeMaskPath then
        local visRatio = (128 - 2 * (style.shapeInsetPx or 17)) / 128
        local half = (0.5 - (style.iconZoom or 0.055)) / visRatio
        return 0.5 - half, 0.5 + half, 0.5 - half, 0.5 + half
    end
    local tc = style.texCoord
    if tc then return tc[1], tc[2], tc[3], tc[4] end
    if style.iconCrop then
        local z = style.iconZoom or 0.07
        return z, 1 - z, z, 1 - z
    end
    return 0, 1, 0, 1
end

local function ApplyStyleToRegions(button, style)
    local d = bd[button]
    if not d then return end

    -- The engine's flow layout only ANCHORS group buttons; their physical size
    -- is entirely ours to set (group layout elementWidth/Height feeds the flow
    -- math only). An unsized button renders nothing. SetSize on aura buttons
    -- is an engine-wrapped call, so restyles skip it when unchanged.
    local w = style.width or 32
    local h = style.height or style.width or 32
    local b = style.border
    local radius = b and b.cornerRadius
    -- Icons round on the styles bars round on (Solid, Glow, Shadow).
    if radius and (radius <= 0 or (b.size or 1) <= 0 or (b.edgePx or 1) <= 0
        or (b.texture and b.texture ~= "" and not EllesmereUI.RoundedStyleOK(b.texture))
        or style.shapeMaskPath or style.blizzRoundArt or style.blizzBorder) then radius = nil end
    local wasRounded = d.auraRound and d.auraRound.on
    if (radius or wasRounded) and not d.plainCell and not AK.CanTouchButton(button) then
        AK.DeferRestyle(d.styleKey)
        return
    end
    if wasRounded and not radius then
        EllesmereUI.RoundAuraCorners(button, d, d.icon, d.cooldown, d.borderHost, 0)
    end
    if radius and d.akBlizzRoundMasked then AK.ApplyBlizzRoundArt(button, d, style, true) end
    if d.appliedW ~= w or d.appliedH ~= h then
        -- Stamp AFTER the call: SetSize on the button is denied while auras
        -- are secret, and a pre-stamped failure would make the
        -- restriction-lift retry skip the resize as "unchanged".
        button:SetSize(w, h)
        d.appliedW, d.appliedH = w, h
    end

    -- One mask shared by the icon, cooldown swipe, and base/dispel border art.
    local shapeActive = style.iconShape and style.iconShape ~= "none" and style.shapeMaskPath
    if shapeActive then
        if not d.shapeMask then
            d.shapeMask = button:CreateMaskTexture()
        end
        d.shapeMask:SetTexture(style.shapeMaskPath, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        d.shapeMask:SetAllPoints(button)
        d.shapeMask:Show()
    elseif d.shapeMask then
        d.shapeMask:Hide()
    end

    if d.icon then
        d.icon:SetTexCoord(AK.IconTexCoord(style))

        -- AddMaskTexture is change-guarded and deferred like d.borderHost's anchor
        -- below: denied while auras are secret, retried once the restriction lifts.
        if shapeActive then
            if d.akIconShapeKey ~= style.iconShape then
                local ok = pcall(function()
                    pcall(d.icon.RemoveMaskTexture, d.icon, d.shapeMask)
                    d.icon:AddMaskTexture(d.shapeMask)
                end)
                if ok then
                    d.akIconShapeKey = style.iconShape
                elseif d.styleKey and AK.AurasRestricted() then
                    deferredRestyles[d.styleKey] = true
                end
            end
        elseif d.akIconShapeKey then
            if not d.shapeMask or pcall(d.icon.RemoveMaskTexture, d.icon, d.shapeMask) then
                d.akIconShapeKey = nil
            elseif d.styleKey and AK.AurasRestricted() then
                deferredRestyles[d.styleKey] = true
            end
        end
    end

    if d.cooldown then
        d.cooldown:SetReverse(style.cooldownReverse ~= false)
        d.cooldown:SetDrawEdge(style.cooldownDrawEdge == true)
        d.cooldown:SetHideCountdownNumbers(true) -- duration text comes from the binding, not the swipe
        -- Hidden-swipe gate. SetShown alone does not stick: the engine calls
        -- Cooldown:SetCooldown on this frame whenever the slot's aura data
        -- refreshes, and that native API implicitly re-Shows the frame.
        -- Withholding the frame from SetDurationCooldown does not work either --
        -- that registration is the button's DURATION SOURCE, so a button
        -- without one loses its duration TEXT along with the swipe.
        -- SetDrawSwipe is the knob that means what we want: keep the cooldown
        -- registered and running, draw no swipe from it. It is persistent
        -- cooldown STYLE rather than visibility (SetCooldown never resets it),
        -- and it is annotated AllowedWhenTainted. With swipe, edge, and
        -- countdown numbers all off, a re-shown frame draws nothing, so the
        -- engine's re-Show is harmless.
        local hideSwipe = style.hideSwipe == true
        d.cooldown:SetShown(not hideSwipe)
        if d.akHideSwipe ~= hideSwipe then
            d.akHideSwipe = hideSwipe
            if d.cooldown.SetDrawSwipe then d.cooldown:SetDrawSwipe(not hideSwipe) end
        end

        -- Clip the swipe to the shape and recolor its silhouette to match, instead
        -- of a plain square/circle radial. Both calls are on our own d.cooldown
        -- region, not the button -- no guard needed.
        local cdMaskKey = shapeActive and style.iconShape or nil
        if d.akCdMaskKey ~= cdMaskKey then
            if cdMaskKey then
                pcall(d.cooldown.AddMaskTexture, d.cooldown, d.shapeMask)
                if d.cooldown.SetSwipeTexture then
                    pcall(d.cooldown.SetSwipeTexture, d.cooldown, style.shapeMaskPath)
                end
            else
                if d.shapeMask then pcall(d.cooldown.RemoveMaskTexture, d.cooldown, d.shapeMask) end
                if d.cooldown.SetSwipeTexture then pcall(d.cooldown.SetSwipeTexture, d.cooldown, "") end
            end
            d.akCdMaskKey = cdMaskKey
        end
    end

    -- Modules with their own text pipeline (fonts, anchors, outline rules) set
    -- noDefaultFonts and do all text styling in style.applyExtra instead.
    -- Text anchors are change-guarded (stamp AFTER the calls): SetPoint
    -- with the button as the relative frame is policed by the 12.1 button
    -- access restriction while auras are secret, and unchanged anchors must
    -- make zero button-involving calls so restyles stay live in-instance.
    if d.stack and not style.noDefaultFonts then
        local f = style.stackFont or STANDARD_TEXT_FONT
        d.stack:SetFont(f, style.stackFontSize or 12, style.stackFontFlags or "OUTLINE")
        local sp = style.stackPoint or "BOTTOMRIGHT"
        local sKey = sp .. "|" .. (style.stackX or 2) .. "|" .. (style.stackY or -2)
        if d.akStackAnchor ~= sKey then
            d.stack:ClearAllPoints()
            d.stack:SetPoint(sp, button, sp, style.stackX or 2, style.stackY or -2)
            d.akStackAnchor = sKey
        end
        local c = style.stackColor
        if c then d.stack:SetTextColor(c.r, c.g, c.b, c.a or 1) end
    end

    if d.duration then
        if not style.noDefaultFonts then
            local f = style.durationFont or STANDARD_TEXT_FONT
            d.duration:SetFont(f, style.durationFontSize or 11, style.durationFontFlags or "OUTLINE")
            local dp = style.durationPoint or "TOP"
            local drp = style.durationRelPoint or "BOTTOM"
            local aKey = dp .. "|" .. drp .. "|" .. (style.durationX or 0) .. "|" .. (style.durationY or -2)
            if d.akDurAnchor ~= aKey then
                d.duration:ClearAllPoints()
                d.duration:SetPoint(dp, button, drp, style.durationX or 0, style.durationY or -2)
                d.akDurAnchor = aKey
            end
        end
        -- The engine keeps writing the text either way; visibility is ours.
        d.duration:SetShown(not style.hideDurationText)
    end

    if d.borderHost then
        local PP = EllesmereUI.PP
        if PP and b then
            if shapeActive and style.shapeBorderPath then
                -- A previous non-shaped style may have left either PP strips or
                -- the secret-safe eight-slice texture set on this owned host.
                -- Clear both before the shape ring takes over.
                if d.borderMade then
                    if EllesmereUI.ApplySecretSafeBorderStyle then
                        EllesmereUI.ApplySecretSafeBorderStyle(d.borderHost, d, 0,
                            0, 0, 0, 0, "solid")
                    else
                        PP.HideBorder(d.borderHost)
                    end
                end
                PP:ApplyMaskedShapeBorder(d.borderHost, d.shapeMask, style.shapeBorderPath,
                    style.shapeBorderSize or b.size or 1, b[1] or 0, b[2] or 0, b[3] or 0, b[4] or 1)
            else
                PP:HideMaskedShapeBorder(d.borderHost)
                if b.texture and EllesmereUI.ApplyBorderStyle then
                    -- Aura buttons can expose restricted geometry. Give the owned
                    -- border host an explicit public size (change-guarded because
                    -- anchoring to the aura button is denied while restricted).
                    local borderRect = (style.width or 18) .. "|" .. (style.height or style.width or 18)
                    if d.akBorderRect ~= borderRect then
                        d.borderHost:ClearAllPoints()
                        d.borderHost:SetPoint("CENTER", button, "CENTER")
                        d.borderHost:SetSize(style.width or 18, style.height or style.width or 18)
                        d.akBorderRect = borderRect
                    end
                    if b.behindUnitFrame then
                        d.borderHost:SetFrameLevel(math.max(0, (b.unitFrameLevel or 1) - 1))
                    else
                        d.borderHost:SetFrameLevel(b.behind
                            and math.max(0, (d.buttonFrameLevel or 1) - 1)
                            or (d.cooldown:GetFrameLevel() + 1))
                    end
                    -- addonKey/sizeKey pick the per-module texture offset defaults a
                    -- style leaves nil; CDM passes its own so a textured border sits
                    -- where the module's other icons put theirs.
                    local appliedSize = (b.texture and b.texture ~= "" and b.texture ~= "solid")
                        and (b.textureSize or b.size or 1) or (b.size or 1)
                    -- b.edgePx: the surface's exact size (EllesmereUI.BorderPx), nil = legacy.
                    EllesmereUI.ApplySecretSafeBorderStyle(d.borderHost, d, appliedSize,
                        b[1] or 0, b[2] or 0, b[3] or 0, b[4] or 1,
                        b.texture or "solid", b.offsetX, b.offsetY, b.shiftX, b.shiftY,
                        b.addonKey or "unitframes", b.sizeKey or b.size or 1, b.edgeScale, b.edgePx)
                    d.borderMade = true
                else
                    -- Solid border on the plain PP path. A style that came back
                    -- from a textured pick leaves the eight-slice edges on this
                    -- host and may never have built PP strips (the textured lane
                    -- only hides them), so presence is decided by the strips
                    -- themselves, not by borderMade.
                    -- A textured exact size registered this host for the UI-scale
                    -- re-apply: the size-0 solid call unregisters it and hides the
                    -- edges (the strips and the host are shown again below).
                    if d._pxsbEdge then
                        EllesmereUI.ApplySecretSafeBorderStyle(d.borderHost, d, 0, 0, 0, 0, 0, "solid")
                    else
                        local edges = d._secretBorderEdges
                        if edges then for _, tex in pairs(edges) do tex:Hide() end end
                        -- The set is off: its drawn geometry goes with it
                        -- (EllesmereUI.ApplySecretSafeBorderStyle's rule).
                        d._sbEdge = nil
                    end
                    local solidPx = b.edgePx or b.size or 1
                    if PP.GetBorders(d.borderHost) then
                        PP.UpdateBorder(d.borderHost, solidPx, b[1] or 0, b[2] or 0, b[3] or 0, b[4] or 1)
                        PP.ShowBorder(d.borderHost)
                    else
                        PP.CreateBorder(d.borderHost, b[1] or 0, b[2] or 0, b[3] or 0, b[4] or 1,
                            solidPx, "OVERLAY", 7)
                    end
                    d.borderMade = true
                end
            end
            d.borderHost:Show()
        else
            if d._pxsbEdge then
                EllesmereUI.ApplySecretSafeBorderStyle(d.borderHost, d, 0, 0, 0, 0, 0, "solid")
            end
            d.borderHost:Hide()
            if PP then PP:HideMaskedShapeBorder(d.borderHost) end
        end
    end

    local rounded
    if radius and not d.akIconShapeKey then
        rounded = EllesmereUI.RoundAuraCorners(button, d, d.icon, d.cooldown, d.borderHost, radius, w, h, b.texture)
        if not rounded and not d.plainCell and AK.AurasRestricted() then AK.DeferRestyle(d.styleKey) end
    end

    -- Engine dispel-type border (style.dispelBorder): textures the engine shows only on
    -- typed (dispellable) auras and tints per dispel type -- per-aura dispel data is
    -- secret, so show/hide and color are ENGINE decisions. The ART is entirely ours,
    -- registered purely as a tint target, and the user's dispel palette rides in via
    -- customDispelColorMap (68824).
    --
    -- FOUR SOLID STRIPS, not one ring-shaped texture: the engine applies options,
    -- visibility and SetVertexColor per registered texture (Blizzard_CustomAuraButton
    -- iterates the whole list), so a four-texture ring is as legal as a one-texture
    -- one. Thickness is GEOMETRY -- a cropped band texture goes sub-texel at large
    -- icon sizes and bilinear-fades to alpha < 1, letting the static border bleed
    -- into the dispel tint; solid strips never sample. Strips also stay off
    -- SetTexCoord, which AddDispelTypeTexture stamps as a secret aspect on every
    -- texture it takes (along with Alpha, VertexColor and Shown), and off
    -- style.width: they hang from the holder, which SetAllPoints the button, so the
    -- button rect drives the ring without ever being read (button rects are
    -- restricted).
    --
    -- The strips live on a dedicated holder one frame level over the static border host
    -- so the recolor always draws ON TOP of the border strips; the text carrier sits one
    -- more above. Registration follows the static border: no border configured, no
    -- dispel recolor (live parity). 68914 reworked the border API into the dispel-type
    -- texture system: the tint-our-own-art style is now PreserveAsset on
    -- Enum.CustomAuraButtonDispelTypeTextureStyle (the old CustomAuraButtonBorderStyle
    -- enum is deleted; its Color value is the ancestor, kept as a fallback for stale PTR
    -- builds). The style MUST resolve: registering without it takes the BorderWithIcon
    -- default, which stamps Blizzard atlas art over ours. PreserveAsset is also the only
    -- style that leaves our geometry alone -- it calls SetAuraBorderColor and nothing
    -- else, no SetTexture and no SetTexCoord.
    --
    -- Shaped bars (style.iconShape) use a SEPARATE single-texture path (d.dispelShapeTex)
    -- instead of the 4 strips: a hexagon/circle/etc outline cannot be built from 4
    -- rectangles. It reuses the pre-shaped <shape>_border.tga art, WHOLE-texture (never
    -- SetTexCoord-cropped -- that cropping is exactly what caused the bug the strips
    -- above replaced) and clipped by the hardware mask (d.shapeMask), sized via the same
    -- mask-expand math as the base border (bExp = 7 - borderPx). The two sets are
    -- mutually exclusive per button; whichever is inactive is kept hidden every pass so a
    -- shape toggle never leaves the other set's textures stuck visible after their
    -- registration is cleared.
    local dispelTint = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
        and Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset
    if dispelTint == nil then
        local legacy = (Enum and Enum.CustomAuraButtonBorderStyle) or AuraButtonBorderStyle
        dispelTint = legacy and legacy.Color
    end
    -- Blizzard Style (style.blizzBorder): ONE texture registered with the
    -- engine's built-in Border style -- the engine stamps Blizzard's own
    -- per-dispel-type debuff border atlas on it (red for untyped debuffs via
    -- showWithoutDispelType), so this IS the stock aura border, art and color
    -- both engine-owned. No static border, no palette, no strips.
    local blizzBorderStyle = style.blizzBorder and button.AddDispelTypeTexture
        and Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
        and Enum.CustomAuraButtonDispelTypeTextureStyle.Border
    -- Textured ring (style.dispelBorderTexture = a border texture key or file path, set
    -- only by a module's opt-in): a fourth set beside the Blizzard border, the shape
    -- ring and the strips. Eight slices cut from the edge art, laid on the aura
    -- border's own geometry (SecretBorderGeometry, the numbers its textured border is
    -- drawn with) and tinted per dispel type by the engine through PreserveAsset like
    -- the strips, so white art takes the dispel color. Only beside a textured aura
    -- border of positive size (a size-0 border keeps the strips), never with the
    -- Blizzard border or a shaped icon. A rounded icon (a Corner Radius on Solid,
    -- Glow or Shadow) draws the rounded ring instead (RoundAuraDispel, the branch
    -- before this one). Every other style pays this one nil test.
    local ringPath
    if style.dispelBorderTexture and style.dispelBorder and not blizzBorderStyle and not shapeActive then
        local rb = style.border
        if rb and rb.texture and rb.texture ~= "" and rb.texture ~= "solid"
            and (rb.textureSize or rb.size or 1) > 0 then
            ringPath = EllesmereUI.ResolveBorderTexture(style.dispelBorderTexture)
        end
    end
    -- Both ring widths follow the physical pixel grid.
    if rounded or (ringPath and style.border.edgePx) then
        TrackPxRing(d, true)
    elseif d.akRingPx then
        TrackPxRing(d, nil)
    end
    if style.dispelBorder and d.dispelHolder
        and (button.AddDispelTypeTexture or button.SetAuraBorder) and dispelTint ~= nil then
        if blizzBorderStyle then
            if not d.blizzBorderTex then
                -- Hidden on creation (the engine shows it per aura); no vertex
                -- prewrite needed, the Border style writes white itself.
                local tex = d.dispelHolder:CreateTexture(nil, "OVERLAY")
                if tex.SetSnapToPixelGrid then
                    tex:SetSnapToPixelGrid(false)
                    tex:SetTexelSnappingBias(0)
                end
                tex:Hide()
                d.blizzBorderTex = tex
            end
        elseif rounded and (style.dispelBorderPx or 2) > 0 then
            EllesmereUI.RoundAuraDispel(rounded, d.dispelHolder, style.dispelBorderPx or 2)
        elseif shapeActive and style.shapeBorderPath then
            if not d.dispelShapeTex then
                -- Neutral white tint base, written ONCE here (same rule as the strips
                -- below): registration turns VertexColor into an engine-driven secret
                -- aspect, so this must never be re-written on later restyle passes.
                local tex = d.dispelHolder:CreateTexture(nil, "OVERLAY")
                tex:SetVertexColor(1, 1, 1, 1)
                if tex.SetSnapToPixelGrid then
                    tex:SetSnapToPixelGrid(false)
                    tex:SetTexelSnappingBias(0)
                end
                tex:Hide()
                d.dispelShapeTex = tex
            end
            -- Unlike VertexColor, SetTexture isn't secret-tainted by registration --
            -- must track shape changes here too, or the ring keeps whatever shape's
            -- art was loaded when the texture was first created.
            if d.akDispelShapeTexPath ~= style.shapeBorderPath then
                d.dispelShapeTex:SetTexture(style.shapeBorderPath)
                d.akDispelShapeTexPath = style.shapeBorderPath
            end
        elseif ringPath then
            if not d.dispelRing then
                -- Same rules as the strips below: hidden, white tint base, and the
                -- slice texcoords written ONCE here, before any registration turns
                -- TexCoord, Alpha, VertexColor and Shown into engine aspects.
                local uv = EllesmereUI.SECRET_BORDER_UV
                local ring = {}
                for i = 1, #RING_SLICES do
                    local key = RING_SLICES[i]
                    local tex = d.dispelHolder:CreateTexture(nil, "OVERLAY")
                    tex:SetTexCoord(unpack(uv[key]))
                    tex:SetVertexColor(1, 1, 1, 1)
                    tex:Hide()
                    ring[i] = tex
                    ring[key] = tex
                end
                d.dispelRing = ring
            end
            -- SetTexture is not a registration aspect (the shape ring swaps its art the
            -- same way); the path is also in setKey, so new art re-registers.
            if d.akDispelRingPath ~= ringPath then
                local ring = d.dispelRing
                for i = 1, #RING_SLICES do ring[i]:SetTexture(ringPath, true, true) end
                d.akDispelRingPath = ringPath
            end
        elseif not d.dispelStrips then
            -- Flat white: the engine multiplies its dispel color in through SetVertexColor,
            -- so white is the neutral tint base. Written once here, while VertexColor is
            -- still ours -- registration turns it into a secret aspect. Textures on our own
            -- holder, never parented to the button, so creating them outside the button's
            -- one legal creation window is fine.
            --
            -- Hidden on creation. A texture is shown by default, and the engine is what
            -- shows these (per aura, on a typed one) -- if the registration below is denied
            -- while auras are secret, an unhidden strip set would sit on the icon as a plain
            -- WHITE ring until the restriction lifts and the deferred restyle re-runs.
            local strips = {}
            for i = 1, 4 do
                local tex = d.dispelHolder:CreateTexture(nil, "OVERLAY")
                tex:SetColorTexture(1, 1, 1, 1)
                if tex.SetSnapToPixelGrid then
                    tex:SetSnapToPixelGrid(false)
                    tex:SetTexelSnappingBias(0)
                end
                tex:Hide()
                strips[i] = tex
            end
            d.dispelStrips = strips
        end
    end

    -- Dispel-type icon texture (see the channel catalog above). No art or tint
    -- prewrites: the engine stamps atlas and vertex color per aura paint, and
    -- registration turns Alpha/VertexColor/TexCoords/Shown into engine-driven
    -- secret aspects anyway. Hidden on creation for the same reason as the
    -- strips: the engine is what shows it. OVERLAY sublevel 2 draws it above
    -- the recolor ring on the shared holder. Requires the NATIVE
    -- AddDispelTypeTexture plus the Icon enum -- never the legacy alias.
    if style.dispelTypeIcon and d.dispelHolder and not d.dispelIconTex
        and button.AddDispelTypeTexture and DISPEL_ICON_OPTS then
        local tex = d.dispelHolder:CreateTexture(nil, "OVERLAY", nil, 2)
        if tex.SetSnapToPixelGrid then
            tex:SetSnapToPixelGrid(false)
            tex:SetTexelSnappingBias(0)
        end
        tex:Hide()
        d.dispelIconTex = tex
    end

    -- The four sets are mutually exclusive: whichever are inactive stay hidden.
    local dispelTexSet
    if blizzBorderStyle and d.blizzBorderTex then
        dispelTexSet = { d.blizzBorderTex }
        if d.dispelStrips then
            for i = 1, 4 do d.dispelStrips[i]:Hide() end
        end
        if d.dispelShapeTex then d.dispelShapeTex:Hide() end
        if d.dispelRing then
            for i = 1, #RING_SLICES do d.dispelRing[i]:Hide() end
        end
    elseif shapeActive and d.dispelShapeTex then
        dispelTexSet = { d.dispelShapeTex }
        if d.dispelStrips then
            for i = 1, 4 do d.dispelStrips[i]:Hide() end
        end
        if d.blizzBorderTex then d.blizzBorderTex:Hide() end
        if d.dispelRing then
            for i = 1, #RING_SLICES do d.dispelRing[i]:Hide() end
        end
    elseif ringPath and d.dispelRing then
        dispelTexSet = d.dispelRing
        if d.dispelStrips then
            for i = 1, 4 do d.dispelStrips[i]:Hide() end
        end
        if d.dispelShapeTex then d.dispelShapeTex:Hide() end
        if d.blizzBorderTex then d.blizzBorderTex:Hide() end
    elseif d.dispelStrips then
        dispelTexSet = d.dispelStrips
        if d.dispelShapeTex then d.dispelShapeTex:Hide() end
        if d.blizzBorderTex then d.blizzBorderTex:Hide() end
        if d.dispelRing then
            for i = 1, #RING_SLICES do d.dispelRing[i]:Hide() end
        end
    elseif d.dispelRing then
        -- Ring built, no strips, and the ring no longer wanted (dispel border off):
        -- it is still the set to clear and park below.
        dispelTexSet = d.dispelRing
        if d.dispelShapeTex then d.dispelShapeTex:Hide() end
        if d.blizzBorderTex then d.blizzBorderTex:Hide() end
    end

    local roundSet = d.auraRound and d.auraRound.dispel
    if roundSet then
        if rounded and style.dispelBorder and (style.dispelBorderPx or 2) > 0 then
            if dispelTexSet then
                for i = 1, #dispelTexSet do dispelTexSet[i]:Hide() end
            end
            dispelTexSet = roundSet
        else
            roundSet[1]:Hide()
            if not dispelTexSet then dispelTexSet = roundSet end
        end
    end

    if dispelTexSet or d.dispelIconTex then
        -- Level re-assert (change-guarded): a style can move the border host's level;
        -- the ring stays FOUR levels above it (PP strip container at +1, DM fx
        -- border-override container at +2, DM per-filter glow at +3 -- the dispel
        -- recolor always wins over every border and glow), the text carrier one more.
        -- All owned frames -- legal under restriction.
        local bl = d.borderHost and d.borderHost:GetFrameLevel() or 0
        if d.akDispelLvl ~= bl then
            d.dispelHolder:SetFrameLevel(bl + 4)
            if d.stackCarrier then d.stackCarrier:SetFrameLevel(bl + 5) end
            d.akDispelLvl = bl
        end

        if not dispelTexSet or dispelTexSet == roundSet then
            -- Icons only, or rounded geometry already laid out above.
        elseif blizzBorderStyle and d.blizzBorderTex then
            -- The stock buff frame draws its 40px border round a 30px icon: a
            -- sixth of the icon on each side. Anchored to the holder (button
            -- rects are restricted) from the style's own size. Folded into
            -- setKey below: the engine snapshots geometry at registration.
            local bw, bh = style.width or 18, style.height or style.width or 18
            local geomKey = bw .. "|" .. bh
            if d.akBlizzGeom ~= geomKey then
                local ox, oy = bw / 6, bh / 6
                d.blizzBorderTex:ClearAllPoints()
                d.blizzBorderTex:SetPoint("TOPLEFT", d.dispelHolder, "TOPLEFT", -ox, oy)
                d.blizzBorderTex:SetPoint("BOTTOMRIGHT", d.dispelHolder, "BOTTOMRIGHT", ox, -oy)
                d.akBlizzGeom = geomKey
            end
        elseif shapeActive and d.dispelShapeTex then
            -- Same bExp mask-expand math as PP.ApplyMaskedShapeBorder, inlined since that
            -- helper also writes SetVertexColor, which would fight the engine's per-aura
            -- tint once registered. shapeBorderSize (not raw dispelBorderPx) so this ring
            -- uses the same remapped units as the base shaped border.
            local px = style.shapeBorderSize or style.dispelBorderPx or 2
            local geomKey = style.iconShape .. "|" .. px
            if d.akDispelGeom ~= geomKey then
                local PPx = EllesmereUI.PP
                local bExp = 7 - math.min(px, 7)
                -- Pcall'd like the icon's own reposition above: an uncaught error would
                -- abort the rest of this function, and the geomKey guard would never
                -- retry with the same inputs.
                local ok = pcall(function()
                    d.dispelShapeTex:ClearAllPoints()
                    PPx.Point(d.dispelShapeTex, "TOPLEFT", d.dispelHolder, "TOPLEFT", -bExp, bExp)
                    PPx.Point(d.dispelShapeTex, "BOTTOMRIGHT", d.dispelHolder, "BOTTOMRIGHT", bExp, -bExp)
                    if d.shapeMask then
                        pcall(d.dispelShapeTex.RemoveMaskTexture, d.dispelShapeTex, d.shapeMask)
                        pcall(d.dispelShapeTex.AddMaskTexture, d.dispelShapeTex, d.shapeMask)
                    end
                end)
                if ok then
                    d.akDispelGeom = geomKey
                elseif d.styleKey and AK.AurasRestricted() then
                    deferredRestyles[d.styleKey] = true
                end
            end
        elseif dispelTexSet == d.dispelRing then
            -- The aura border's own geometry: the same arguments its textured lane
            -- passes ApplySecretSafeBorderStyle above, as numbers only. That call is
            -- not used for the ring: it rewrites color and Show on every pass and
            -- registers exact sizes for the UI-scale re-apply, all engine-owned here.
            -- Change-guarded on the numbers (no per-pass string); the key built on a
            -- change is the setKey, because the engine snapshots geometry at
            -- registration. Pcall'd like the shape ring's reposition.
            if ringPath then
                local rb = style.border
                local sz = rb.textureSize or rb.size or 1
                local edge, aL, aT, aR, aB = EllesmereUI.SecretBorderGeometry(d.dispelHolder, sz,
                    rb.texture, rb.offsetX, rb.offsetY, rb.shiftX, rb.shiftY,
                    rb.addonKey or "unitframes", rb.sizeKey or rb.size or 1, rb.edgeScale, rb.edgePx)
                if d.akRingEdge ~= edge or d.akRingL ~= aL or d.akRingT ~= aT or d.akRingR ~= aR
                    or d.akRingB ~= aB or d.akRingKeyPath ~= ringPath then
                    local ring, holder = d.dispelRing, d.dispelHolder
                    local ok = pcall(function()
                        for i = 1, #RING_SLICES do ring[i]:ClearAllPoints() end
                        EllesmereUI.LayoutSecretBorderEdges(ring, holder, edge, aL, aT, aR, aB)
                    end)
                    if ok then
                        d.akRingEdge, d.akRingL, d.akRingT, d.akRingR, d.akRingB = edge, aL, aT, aR, aB
                        d.akRingKeyPath = ringPath
                        d.akDispelRingKey = "tex:" .. ringPath .. "|" .. edge .. "|" .. aL
                            .. "|" .. aT .. "|" .. aR .. "|" .. aB
                    elseif d.styleKey and AK.AurasRestricted() then
                        deferredRestyles[d.styleKey] = true
                    end
                end
            end
        else
            -- Physical-pixel thickness by GEOMETRY. t converts the user's setting into this
            -- frame's units via the holder's effective scale (our frame -- readable). The
            -- side strips are inset by t top and bottom so no two strips ever overlap at a
            -- corner: a dispel color carrying alpha < 1 would double-blend there and read as
            -- four darker corner pixels. Change-guarded on t alone -- the anchors are fixed
            -- to the holder, which tracks the button, so nothing else can move them.
            local px = style.dispelBorderPx or 2
            local t = px
            local eff = d.dispelHolder:GetEffectiveScale()
            if eff and eff > 0 then
                local PPx = EllesmereUI.PP
                t = px * ((PPx and PPx.perfect) or 0.75) / eff
            end
            if d.akDispelT ~= t then
                local st = d.dispelStrips
                st[1]:ClearAllPoints()
                st[1]:SetPoint("TOPLEFT", d.dispelHolder, "TOPLEFT", 0, 0)
                st[1]:SetPoint("TOPRIGHT", d.dispelHolder, "TOPRIGHT", 0, 0)
                st[1]:SetHeight(t)
                st[2]:ClearAllPoints()
                st[2]:SetPoint("BOTTOMLEFT", d.dispelHolder, "BOTTOMLEFT", 0, 0)
                st[2]:SetPoint("BOTTOMRIGHT", d.dispelHolder, "BOTTOMRIGHT", 0, 0)
                st[2]:SetHeight(t)
                st[3]:ClearAllPoints()
                st[3]:SetPoint("TOPLEFT", d.dispelHolder, "TOPLEFT", 0, -t)
                st[3]:SetPoint("BOTTOMLEFT", d.dispelHolder, "BOTTOMLEFT", 0, t)
                st[3]:SetWidth(t)
                st[4]:ClearAllPoints()
                st[4]:SetPoint("TOPRIGHT", d.dispelHolder, "TOPRIGHT", 0, -t)
                st[4]:SetPoint("BOTTOMRIGHT", d.dispelHolder, "BOTTOMRIGHT", 0, t)
                st[4]:SetWidth(t)
                d.akDispelT = t
            end
        end

        -- Icon geometry (change-guarded; folded into setKey below because the
        -- engine snapshots a texture's geometry at registration time, so any
        -- change here must ride a clear+re-add cycle to take effect). Anchored
        -- to the holder, never the button (button rects are restricted).
        local icg = style.dispelTypeIcon
        if icg and d.dispelIconTex then
            local geomKey = (icg.pos or "center") .. "|" .. (icg.size or 16)
                .. "|" .. (icg.offX or 0) .. "|" .. (icg.offY or 0)
            if d.akDispelIconGeom ~= geomKey then
                local point = DISPEL_ICON_POINTS[icg.pos] or "CENTER"
                d.dispelIconTex:SetSize(icg.size or 16, icg.size or 16)
                d.dispelIconTex:ClearAllPoints()
                d.dispelIconTex:SetPoint(point, d.dispelHolder, point, icg.offX or 0, icg.offY or 0)
                d.akDispelIconGeom = geomKey
            end
        end

        -- Registration follows the static border AND a nonzero thickness
        -- (0 = the user disabled the dispel recolor outright). setKey additionally
        -- tracks WHICH texture set (strip vs shape) is meant to be registered, so a
        -- shape toggle forces the same clear+re-add cycle a palette edit does --
        -- AddDispelTypeTexture has no "swap one entry" semantics, the whole
        -- registration is all-or-nothing either way.
        local borderWant = (style.dispelBorder and dispelTexSet ~= nil
            and ((blizzBorderStyle and d.blizzBorderTex)
                or (style.border and (style.dispelBorderPx or 2) > 0))) and true or false
        local iconWant = (style.dispelTypeIcon and d.dispelIconTex ~= nil) and true or false
        local want = borderWant or iconWant
        local mapFP = style.dispelColorFP or ""
        -- Includes the size-derived px: the engine snapshots this texture's geometry
        -- at registration time, so a border-size-only change (same shape, same want)
        -- needs the same clear+re-add cycle or the OLD ring geometry keeps rendering.
        -- Ring-only styles keep their historical keys ("strip"/"shape:...") so
        -- shipping the icon channel forces no re-registration on them; the icon
        -- suffix folds in the icon geometry for the same snapshot reason. The
        -- Blizzard border folds in its own geometry key the same way.
        local setKey = "noborder"
        if borderWant then
            if rounded and dispelTexSet == roundSet then
                setKey = rounded.dispelKey
            elseif blizzBorderStyle and d.blizzBorderTex then
                setKey = "blizz:" .. (d.akBlizzGeom or "")
            elseif shapeActive and d.dispelShapeTex then
                setKey = "shape:" .. style.iconShape .. "|" .. (style.shapeBorderSize or style.dispelBorderPx or 2)
            elseif dispelTexSet == d.dispelRing then
                -- "tex:<path>|<edge>|<offsets>", built only when the ring's geometry
                -- changes (a UI scale move under an exact size included).
                setKey = d.akDispelRingKey or "tex:"
            else
                setKey = "strip"
            end
        end
        if iconWant then
            setKey = setKey .. "|icons:" .. (d.akDispelIconGeom or "")
        end
        if d.dispelBorderOn ~= want or (want and (d.akDispelMapFP ~= mapFP or d.akDispelSet ~= setKey)) then
            -- Stamp only on SUCCESS: these are button calls, denied while auras are
            -- secret; a pre-stamped failure would strand the registration in the wrong
            -- state after the restriction lifts. A restricted failure defers this
            -- style key to the lift drain. AddDispelTypeTexture APPENDS (unlike the
            -- old set-semantics alias), so a re-registration must clear first -- and
            -- if the clear is denied, the add is skipped too, or the button would
            -- accumulate duplicate entries.
            local clearFn = button.ClearDispelTypeTextures or button.ClearAuraBorder
            if want then
                local proceed = true
                if d.dispelBorderOn then
                    proceed = (clearFn and pcall(clearFn, button)) and true or false
                end
                if proceed then
                    -- ALL OR NOTHING (1 add for a shape, 4 for strips). A denial can land
                    -- on any one of them, and a partial set is worse than none: the engine
                    -- would tint some sides/none and leave the rest sitting in the user's
                    -- static border color. On any failure the whole set is cleared again
                    -- (the clear is a full reset -- "self.dispelTypeTextures = {}") and
                    -- the style key is deferred to the restriction lift, which re-runs
                    -- this from a known-empty state. One options table shared across every
                    -- add: the engine securecopies it per call, so sharing it cannot leak
                    -- between them.
                    local addFn = button.AddDispelTypeTexture or button.SetAuraBorder
                    -- Nothing is registered right now (fresh or just cleared), so
                    -- Shown is ours again: park whichever set this cycle does not
                    -- re-add, or it would keep the engine's last visible state.
                    if not borderWant and dispelTexSet then
                        for i = 1, #dispelTexSet do dispelTexSet[i]:Hide() end
                    end
                    if not iconWant and d.dispelIconTex then
                        d.dispelIconTex:Hide()
                    end
                    local added = true
                    if borderWant then
                        local opts
                        if blizzBorderStyle and d.blizzBorderTex then
                            -- Stock art needs no palette; untyped debuffs get the
                            -- stock red "None" border like the buff frame.
                            opts = { style = blizzBorderStyle, showWhenHarmful = true,
                                showWhenHelpful = false, showWithoutDispelType = true }
                        else
                            opts = { style = dispelTint, showWhenHarmful = true,
                                showWhenHelpful = style.dispelHelpful == true,
                                customDispelColorMap = style.dispelColorMap }
                        end
                        for i = 1, #dispelTexSet do
                            if not pcall(addFn, button, dispelTexSet[i], opts) then
                                added = false
                                break
                            end
                        end
                    end
                    if added and iconWant then
                        -- Native call only (creation gated on it): the legacy
                        -- alias predates the Icon style.
                        if not pcall(button.AddDispelTypeTexture, button,
                            d.dispelIconTex, DISPEL_ICON_OPTS) then
                            added = false
                        end
                    end
                    if added then
                        d.dispelBorderOn = want
                        d.akDispelMapFP = mapFP
                        d.akDispelSet = setKey
                    else
                        -- Rollback. dispelBorderOn goes FALSE rather than keeping its old
                        -- value: the clear above already succeeded, so nothing is
                        -- registered now whatever the flag said before.
                        if clearFn then pcall(clearFn, button) end
                        d.dispelBorderOn = false
                        if d.styleKey and AK.AurasRestricted() then
                            deferredRestyles[d.styleKey] = true
                        end
                    end
                elseif d.styleKey and AK.AurasRestricted() then
                    deferredRestyles[d.styleKey] = true
                end
            else
                if clearFn and pcall(clearFn, button) then
                    if dispelTexSet then
                        for i = 1, #dispelTexSet do dispelTexSet[i]:Hide() end
                    end
                    if d.dispelIconTex then d.dispelIconTex:Hide() end
                    d.dispelBorderOn = want
                elseif d.styleKey and AK.AurasRestricted() then
                    deferredRestyles[d.styleKey] = true
                end
            end
        end
    end

    -- Tooltip behavior (68914 button APIs): combat-only hiding and anchor
    -- overrides from the 4-state tooltip mode (style.tooltipCombatHide /
    -- style.tooltipAnchor = "cursor"). Button-surface calls: change-guarded,
    -- stamped on success only, deferred to the restriction lift when denied.
    -- API-existence guards keep stale builds inert. Skipped entirely for
    -- noTooltips styles: these buttons must never show a tooltip, and
    -- configuring tooltip behaviour re-arms the button's mouse as a side
    -- effect (the nameplate click/tooltip eater), so never touch the tooltip
    -- surface of a button that has no tooltip to configure.
    if not style.noTooltips then
        -- Style flip noTooltips -> tooltips (e.g. the unit-frame aura-tooltip
        -- toggle re-enabled): this button's motion was disabled by the pass
        -- below, and the tooltip-config calls underneath are change-guarded by
        -- stamps that still match, so nothing else would re-arm it. Re-enable
        -- explicitly, only for buttons we ourselves turned off (akMotionOff),
        -- so buttons that were never noTooltips see zero new calls.
        if d.akMotionOff and button.SetMouseMotionEnabled then
            if pcall(button.SetMouseMotionEnabled, button, true) then
                d.akMotionOff = nil
            elseif d.styleKey and AK.AurasRestricted() then
                deferredRestyles[d.styleKey] = true
            end
        end
        if button.SetHideTooltipInCombat then
            local wantCombat = style.tooltipCombatHide and true or false
            if d.akTipCombat ~= wantCombat then
                if pcall(button.SetHideTooltipInCombat, button, wantCombat) then
                    d.akTipCombat = wantCombat
                elseif d.styleKey and AK.AurasRestricted() then
                    deferredRestyles[d.styleKey] = true
                end
            end
        end
        if button.SetTooltipAnchorPoint then
            local wantAnchor = (style.tooltipAnchor == "cursor")
                and "ANCHOR_CURSOR" or "ANCHOR_BOTTOMLEFT"
            if d.akTipAnchor ~= wantAnchor then
                if pcall(button.SetTooltipAnchorPoint, button, wantAnchor) then
                    d.akTipAnchor = wantAnchor
                elseif d.styleKey and AK.AurasRestricted() then
                    deferredRestyles[d.styleKey] = true
                end
            end
        end
    end

    -- Re-assert the mouse state the style wants. It has to run AFTER the tooltip calls
    -- above: configuring tooltip behaviour on an engine button turns its mouse back on,
    -- which silently re-opened the nameplate click-eater. Motion needs the same
    -- treatment: the module motion passes are change-guarded by stamps that still read
    -- "off" after the engine flips it back, so they never repair it (field evidence:
    -- debuff tooltips appearing over empty space beside nameplates, whose styles set
    -- noTooltips). Running here also covers every Restyle, so a settings change cannot
    -- re-open either one. Same deferral as the neighbours above when the button is
    -- locked down while auras are secret.
    -- The click channel is symmetric, unlike the click-off-only pass this used to be.
    -- A style that GAINS cancelButtons later only reaches its already-created buttons
    -- through Restyle (PAB's per-bar "Right-Click to Cancel" toggled off and back on, a
    -- profile switch into a profile that has it on), and nothing undid the earlier
    -- SetMouseClickEnabled(false) -- the bar stayed click-through until the next
    -- /reload, with the right-click landing on the container below the icon. Field
    -- report 2026-08-12: player buffs that cannot be right-click cancelled, /fstack
    -- showing no button above the AuraContainer. SetCancelAuraButtons is re-asserted in
    -- the same breath: it ran at button creation only, so the re-enabled toggle also
    -- needed its click token registered again (Blizzard's own
    -- AuraButtonSharedMixin:SetCancelAuraButtons -> RegisterForClicks). Change-guarded
    -- by stamps, both deferred to the restriction lift like the neighbours above.
    if style.cancelButtons then
        if d.akClickOff and button.SetMouseClickEnabled then
            if pcall(button.SetMouseClickEnabled, button, true) then
                d.akClickOff = nil
            elseif d.styleKey and AK.AurasRestricted() then
                deferredRestyles[d.styleKey] = true
            end
        end
        if d.akCancel ~= style.cancelButtons and button.SetCancelAuraButtons then
            if pcall(button.SetCancelAuraButtons, button, style.cancelButtons) then
                d.akCancel = style.cancelButtons
            elseif d.styleKey and AK.AurasRestricted() then
                deferredRestyles[d.styleKey] = true
            end
        end
    elseif button.SetMouseClickEnabled then
        -- Re-asserted every pass (not stamp-guarded): configuring tooltip behaviour on
        -- an engine button turns its mouse back on, which silently re-opened the
        -- nameplate click-eater. The stamp only records that WE own the off state, for
        -- the re-arm above.
        if pcall(button.SetMouseClickEnabled, button, false) then
            d.akClickOff = true
        elseif d.styleKey and AK.AurasRestricted() then
            deferredRestyles[d.styleKey] = true
        end
    end
    if style.noTooltips and button.SetMouseMotionEnabled then
        if pcall(button.SetMouseMotionEnabled, button, false) then
            -- Deliberately re-asserted every pass (the engine re-arms motion
            -- as a side effect of tooltip config); the stamp only records
            -- that WE own the off state, for the flip-back re-arm above.
            d.akMotionOff = true
        elseif d.styleKey and AK.AurasRestricted() then
            deferredRestyles[d.styleKey] = true
        end
    end

    -- Mouse-area insets (style.hitInsetX / hitInsetY, UI units per side). The
    -- engine's aura buttons share one tooltip, and every button's OnLeave hides
    -- it without checking who owns it (AuraButtonPrivateMixin:HideTooltip). Where
    -- neighbouring buttons overlap (negative spacing) the cursor stands on both,
    -- so the button it is leaving hides the tooltip the next one just showed:
    -- tooltips that vanish when moving from one icon onto the next. Insetting
    -- each mouse area by half the overlap keeps the areas apart while the icons
    -- still overlap. Change-guarded, deferred to the restriction lift when denied.
    local hitX, hitY = style.hitInsetX or 0, style.hitInsetY or 0
    if (d.akHitX or 0) ~= hitX or (d.akHitY or 0) ~= hitY then
        if button.SetHitRectInsets
            and pcall(button.SetHitRectInsets, button, hitX, hitX, hitY, hitY) then
            d.akHitX, d.akHitY = hitX, hitY
        elseif d.styleKey and AK.AurasRestricted() then
            deferredRestyles[d.styleKey] = true
        end
    end

    -- Weapon-enchant cells (stamped by AK.EnchantCellInit): the stock
    -- temp-enchant ring under Blizzard Style, re-fitted on every restyle.
    if d.enchantCell then AK.ApplyBlizzEnchantRing(button, d, style) end

    -- Blizzard Style nameplate cells: the stock rounded mask and ring.
    if style.blizzRoundArt or d.blizzRoundRing then
        AK.ApplyBlizzRoundArt(button, d, style, shapeActive)
    end

    -- Module-specific styling pass; runs at init and on every Restyle.
    if style.applyExtra then
        style.applyExtra(button, d, style)
    end
end

-- SetDurationText options, 68914 schema: formatter -> textFormatter,
-- textColorCurve -> textColor = { curve, property }, and binding-level knobs
-- (updateInterval, expiredText, zeroDurationText, timeModifier) no longer
-- exist as bare options -- they travel on a caller-configured
-- DurationTextBinding passed as options.binding (the engine copies it at
-- registration). The old one-arg SetTextColorCurve consumer bug is fixed
-- upstream in 68914, so color curves are live for the first time.

-- The curve property the engine recolors against; RemainingDuration is 0, so resolve
-- with an explicit nil check (never `and/or` an enum that can legitimately be zero).
function AK.DurationTextColor(curve)
    if not curve then return nil end
    local e = Enum and Enum.DurationTextBindingProperty
    local prop = e and e.RemainingDuration
    if prop == nil then prop = 0 end
    return { curve = curve, property = prop }
end

-- Builds a SetDurationText options table in the 68914 schema. When a
-- binding-level knob (updateInterval) is requested, the formatter and the
-- knob are configured on a fresh binding and passed via options.binding;
-- otherwise the plain textFormatter key suffices.
function AK.BuildDurationTextOpts(formatter, colorCurve, updateInterval)
    local opts
    if updateInterval and C_DurationUtil and C_DurationUtil.CreateDurationTextBinding then
        local binding = C_DurationUtil.CreateDurationTextBinding()
        if formatter then binding:SetFormatter(formatter) end
        binding:SetUpdateInterval(updateInterval)
        opts = { binding = binding }
    else
        opts = { textFormatter = formatter }
    end
    if colorCurve then
        opts.textColor = AK.DurationTextColor(colorCurve)
    end
    return opts
end

-- Registration armor: an uncaught error inside SetDurationText aborts the
-- whole engine CreateFrameBatch (killing the AddAuraSlot/AddAuraGroup that
-- triggered it), so every attempt is pcall-wrapped and degrades in steps --
-- full options, then without the color binding, then bare. This is the
-- standing rule for novel engine option paths, kept even though the 68824
-- one-arg SetTextColorCurve bug this guard was born for is fixed.
-- Returns (registered, full): registered = some registration landed;
-- full = the complete option set landed. Callers that stamp-after-success
-- (BmRebindDurationCurve) key off these -- this function never throws, so
-- a denied button call under restriction must be visible in the returns.
function AK.SetDurationTextSafe(button, fontString, durationOpts)
    if pcall(button.SetDurationText, button, fontString, durationOpts) then
        return true, true
    end
    if durationOpts.textColor ~= nil then
        durationOpts.textColor = nil
        if pcall(button.SetDurationText, button, fontString, durationOpts) then
            return true, false
        end
    end
    if pcall(button.SetDurationText, button, fontString, {}) then
        return true, false
    end
    return false, false
end

-- 12.2 CHANGE [aura application count]: given no formatter, the 12.2 engine
-- draws an aura's count from 1 up, where live draws it only above 1 (PTR
-- report 2026-12-14: a "1" on auras that never stack). A rule formatter that
-- writes nothing below 2 and the count from 2 up keeps live's look. Built
-- once; nil where the client refuses it (the bare registration then stands).
local countFormatter
if EllesmereUI.IS_122 == true then
    local SU, R = C_StringUtil, Enum.NumericRuleFormatRounding
    if SU and SU.CreateNumericRuleFormatter and R then
        local f = SU.CreateNumericRuleFormatter()
        if pcall(f.SetBreakpoints, f, {
            { threshold = 0, format = "", rounding = R.Down },
            { threshold = 2, format = "%d", step = 1, rounding = R.Down },
        }) then countFormatter = f end
    end
end

-- 12.2 CHANGE [aura application count]: an aura button's count text, with the
-- formatter above. Every caller asks only on 12.2 (live keeps its bare
-- registration). Armored like SetDurationTextSafe: a refused formatter falls
-- back to the bare registration instead of aborting the engine batch.
function AK.SetApplicationCountSafe(button, fontString)
    if countFormatter and pcall(button.SetApplicationCount, button, fontString, { formatter = countFormatter }) then
        return
    end
    button:SetApplicationCount(fontString, {})
end

-- Returns the initializeFrame callback for a style. It runs ONCE per created
-- button (buttons are pre-created in engine batches of 10, so it fires at
-- group-declare time, not per shown aura), and it receives the PUBLIC button
-- reference. All region wiring happens here. rec: the group record of an
-- aura group (AK.AddGroupToContainer), which numbers its buttons in build
-- order for AK.ButtonCanShow.
function AK.MakeInitializer(styleKey, extra, rec)
    local built = 0
    local function Init(button)
        local style = AK.styles[styleKey] or {}
        local d = {}
        bd[button] = d
        d.styleKey = styleKey
        if rec then
            built = built + 1
            d.akGroup, d.akIndex = rec, built
            rec.buttons[built] = button
        end

        -- Bare mode: no standard regions at all. The button is a pure
        -- presence-driven host (engine still drives its visibility); the
        -- module builds whatever it wants in applyExtra/extra.
        if style.noRegions then
            ApplyStyleToRegions(button, style)
            GetStyleSet(styleKey)[button] = true
            if extra then extra(button, d, style) end
            return
        end

        -- Create every region first, style them, and only THEN register them
        -- with the button: each Set* registration immediately runs the engine's
        -- UpdateAuraDisplay, which SetText()s our font strings -- an unstyled
        -- FontString has no font assigned and hard-errors inside the engine.

        d.icon = button:CreateTexture(nil, "ARTWORK")
        d.icon:SetAllPoints(button)

        -- CooldownFrameTemplate supplies the swipe/edge textures; a bare
        -- Cooldown renders no swipe at all. The template carries no frame
        -- scripts, so it is aspect-safe on button children.
        d.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
        d.cooldown:SetAllPoints(button)

        -- Level order above the swipe: border first (as close to the icon as possible),
        -- then the text carrier -- duration/stack text must never render behind the
        -- border strips. The three holders below are pure art/text carriers stacked
        -- over the whole button, so none of them may take mouse input: on a NAMEPLATE
        -- aura they sit between the cursor and the plate's own click region, and a
        -- click that lands on one is swallowed instead of switching target --
        -- unmissable in M+, where every enemy plate is covered in debuff icons. The
        -- button itself keeps its mouse for tooltips. (EUI_Nameplates_AuraContainers
        -- does the same for its glow host.)
        d.borderHost = CreateFrame("Frame", nil, button)
        d.borderHost:SetAllPoints(button)
        d.borderHost:SetFrameLevel(d.cooldown:GetFrameLevel() + 1)
        d.borderHost:EnableMouse(false)
        -- Cache while initializeFrame still has legal button access. A textured
        -- Shadow selected later must never call button:GetFrameLevel() after the
        -- engine has applied DenyTaintedAccessWhenAurasAreSecret.
        d.buttonFrameLevel = button:GetFrameLevel()

        -- Dispel-ring holder: its own frame between the border host and the text
        -- carrier so the engine-tinted ring ALWAYS WINS over every border AND the DM
        -- per-filter glow. +4, not +3: PP.CreateBorder parks its strips on a CONTAINER
        -- child at borderHost+1, the DM per-filter border override's container lands at
        -- borderHost+2, and the DM per-filter glow itself sits at borderHost+3
        -- (ApplyDmFx / PAB_ApplyDmFx) -- the ring clears all three. Created
        -- UNCONDITIONALLY here -- this is the only guaranteed-legal window for
        -- parenting a frame to the button, and a style can gain dispelBorder later via
        -- a settings toggle (UF) when the window is long closed.
        d.dispelHolder = CreateFrame("Frame", nil, button)
        d.dispelHolder:SetAllPoints(button)
        d.dispelHolder:SetFrameLevel(d.borderHost:GetFrameLevel() + 4)
        d.dispelHolder:EnableMouse(false)

        -- Stack and duration text ride a carrier frame above the cooldown,
        -- borders, DM glow, and dispel ring so none of them can cover the text.
        d.stackCarrier = CreateFrame("Frame", nil, button)
        d.stackCarrier:SetAllPoints(button)
        d.stackCarrier:SetFrameLevel(d.borderHost:GetFrameLevel() + 5)
        d.stackCarrier:EnableMouse(false)
        d.stack = d.stackCarrier:CreateFontString(nil, "OVERLAY")
        d.duration = d.stackCarrier:CreateFontString(nil, "OVERLAY")

        -- Engine aura buttons come CLICK-enabled. On nameplates a click-alive
        -- icon sits between the cursor and the plate's click region, eating
        -- target-switch clicks (measured in-game: the M+ "takes several
        -- clicks to swap target" report was an EUI plate aura icon with
        -- clicks on). This is the ONLY reliable place to turn them off:
        -- post-creation writes on the button are denied in secret contexts
        -- (12.x DenyTaintedAccessWhenAurasAreSecret), which is combat --
        -- exactly when it matters. Motion stays per-style so tooltips keep
        -- working where styles want them. Styles that wire a click action
        -- (cancelButtons: player buffs right-click-to-cancel, applied below)
        -- keep their clicks -- those buttons overlay nothing clickable.
        if not style.cancelButtons then
            pcall(button.SetMouseClickEnabled, button, false)
        end

        ApplyStyleToRegions(button, style)

        button:SetIcon(d.icon)
        -- Re-registering the icon re-runs the button's visibility: the kick for
        -- the animations it runs itself (AK.KickShownAnimations).
        d.akKickIcon = d.icon
        button:SetDurationCooldown(d.cooldown)
        -- 12.2 CHANGE [aura application count]
        if EllesmereUI.IS_122 == true then AK.SetApplicationCountSafe(button, d.stack) else button:SetApplicationCount(d.stack, {}) end

        -- style.durationFormatter: a module whose countdown must agree with a
        -- neighboring non-AuraKit display supplies its own rule formatter.
        -- Omitted (every pre-existing style) keeps the shared one.
        local durationOpts = AK.BuildDurationTextOpts(
            style.durationFormatter or AK.GetDurationFormatter(style.durationShowSeconds,
                style.durationPrecisionThreshold, style.durationDecimalThreshold),
            style.durationColorCurve, style.durationUpdateInterval)
        AK.SetDurationTextSafe(button, d.duration, durationOpts)
        -- Formatter-choice stamp for live rebinds (style.applyExtra reruns on
        -- restyles; duration opts otherwise land only here at creation).
        d.durationFmtS = AK.DurationFmtStamp(style)

        -- Creation-time guarantee, stamp-guarded: ApplyStyleToRegions above already
        -- wires the click token on this pass, so this only fires if that call was
        -- denied (secret-value lockdown), leaving the deferred restyle to repair it.
        if style.cancelButtons and d.akCancel ~= style.cancelButtons then
            button:SetCancelAuraButtons(style.cancelButtons)
            d.akCancel = style.cancelButtons
        end

        GetStyleSet(styleKey)[button] = true

        if extra then extra(button, d, style) end
    end
    -- Holds the button's creation window open for the whole body and always
    -- closes it, also when the body errors (raised again after, so the
    -- engine still reports it).
    return function(button)
        initButton = button
        local ok, err = pcall(Init, button)
        initButton = nil
        if not ok then error(err, 0) end
    end
end

-- A cell of `styleKey` on a plain frame of the caller's (no engine aura button
-- behind it): the same regions and style pass as an engine button's
-- initializer, registered for restyles, minus the engine registrations (icon,
-- duration, stacks, cancel), which the caller drives itself. For content the
-- engine has no source for (WoW Forever's weapon imbues). Returns frame, d.
function AK.CreateStyledCell(parent, styleKey, extra)
    local style = AK.styles[styleKey] or {}
    local button = CreateFrame("Frame", nil, parent)
    local d = { plainCell = true }
    bd[button] = d
    d.styleKey = styleKey
    d.icon = button:CreateTexture(nil, "ARTWORK")
    d.icon:SetAllPoints(button)
    d.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    d.cooldown:SetAllPoints(button)
    d.borderHost = CreateFrame("Frame", nil, button)
    d.borderHost:SetAllPoints(button)
    d.borderHost:SetFrameLevel(d.cooldown:GetFrameLevel() + 1)
    d.borderHost:EnableMouse(false)
    d.buttonFrameLevel = button:GetFrameLevel()
    d.dispelHolder = CreateFrame("Frame", nil, button)
    d.dispelHolder:SetAllPoints(button)
    d.dispelHolder:SetFrameLevel(d.borderHost:GetFrameLevel() + 4)
    d.dispelHolder:EnableMouse(false)
    d.stackCarrier = CreateFrame("Frame", nil, button)
    d.stackCarrier:SetAllPoints(button)
    d.stackCarrier:SetFrameLevel(d.borderHost:GetFrameLevel() + 5)
    d.stackCarrier:EnableMouse(false)
    d.stack = d.stackCarrier:CreateFontString(nil, "OVERLAY")
    d.duration = d.stackCarrier:CreateFontString(nil, "OVERLAY")
    ApplyStyleToRegions(button, style)
    GetStyleSet(styleKey)[button] = true
    if extra then extra(button, d, style) end
    return button, d
end

-- Re-applies a style to every registered button (settings changed). Geometry
-- owned by the container (element sizes, spacing, growth) is re-driven by the
-- caller through AK.ApplyContainerLayout / group setters, not here.
function AK.Restyle(styleKey)
    local style = AK.styles[styleKey]
    local set = styleButtons[styleKey]
    if not style or not set then return end
    for button in pairs(set) do
        ApplyStyleToRegions(button, style)
    end
end

-- Deferred, time-sliced restyle. Group frame pools are 10x their visible count (engine
-- count-obfuscation batches), so one style flip can cover thousands of registered
-- buttons -- synchronous restyles froze the client on raid-frame settings changes. This
-- queues the key and re-decorates a bounded number of buttons per frame; re-queuing a
-- key already in flight re-processes it with the latest style table (resolved at apply
-- time). The worker frame is hidden whenever the queue is empty.
local RESTYLE_BUDGET = 200 -- buttons per frame

local restyleQueue = {}
local restyleWork
local restyler = CreateFrame("Frame")
restyler:Hide()
restyler:SetScript("OnUpdate", function(self)
    local budget = RESTYLE_BUDGET
    while budget > 0 do
        if not restyleWork then
            local key = next(restyleQueue)
            if not key then
                self:Hide()
                return
            end
            restyleQueue[key] = nil
            local set = styleButtons[key]
            if AK.styles[key] and set then
                local buttons = {}
                for b in pairs(set) do buttons[#buttons + 1] = b end
                restyleWork = { key = key, buttons = buttons, index = 1 }
            end
        end
        if restyleWork then
            local w = restyleWork
            local style = AK.styles[w.key]
            local n = #w.buttons
            local restricted = AK.AurasRestricted()
            while budget > 0 and w.index <= n do
                local button = w.buttons[w.index]
                -- Advance BEFORE applying: an error must never wedge the
                -- queue on one button. (Field incident, 12.1 build 68745:
                -- a denied button call under aura secrecy retried the same
                -- button every frame forever -- a 1298-error storm.)
                w.index = w.index + 1
                if style then
                    local ok, err = pcall(ApplyStyleToRegions, button, style)
                    if not ok then
                        if type(err) == "string" and w.wd ~= false
                            and string.find(err, "script ran too long", 1, true) then
                            -- The client watchdog killed the slice, not this button:
                            -- rewind, keep the work item, and resume next frame on a
                            -- fresh execution budget. Capped so a pathological button
                            -- still falls through to the normal error handling below.
                            w.wd = (w.wd or 0) + 1
                            if w.wd > 3 then w.wd = false end
                            if w.wd then
                                w.index = w.index - 1
                                return
                            end
                        end
                        if restricted then
                            -- Expected under secrecy: button-object writes
                            -- are denied. Re-run the whole key at lift.
                            deferredRestyles[w.key] = true
                        else
                            geterrorhandler()(err)
                        end
                    end
                end
                budget = budget - 1
            end
            if w.index > n then restyleWork = nil end
        end
    end
end)

function AK.RestyleSoon(styleKey)
    restyleQueue[styleKey] = true
    restyler:Show()
end

------------------------------------------------------------------------------
-- Restriction-lift watcher. Aura secrecy is instance-gated (combat end, encounter end,
-- zoning) plus the /euidev forced-restriction CVars; on each edge, re-probe and drain
-- the deferred restyles. Fail-open: still restricted just means wait for the next edge.
-- Modules with their own deferred (skipped-without-stamping) work register a callback;
-- callbacks must self-guard with a dirty flag so idle firings cost one boolean test.
------------------------------------------------------------------------------

local liftCallbacks = {}
function AK.OnRestrictionLift(fn)
    liftCallbacks[#liftCallbacks + 1] = fn
    return function()
        for i = #liftCallbacks, 1, -1 do
            if liftCallbacks[i] == fn then
                table.remove(liftCallbacks, i)
                return
            end
        end
    end
end

local liftWatcher = CreateFrame("Frame")
liftWatcher:RegisterEvent("PLAYER_REGEN_ENABLED")
liftWatcher:RegisterEvent("PLAYER_ENTERING_WORLD")
liftWatcher:RegisterEvent("ZONE_CHANGED_NEW_AREA")
liftWatcher:RegisterEvent("ENCOUNTER_END")
liftWatcher:RegisterEvent("CVAR_UPDATE")
liftWatcher:SetScript("OnEvent", function(_, event, cvarName)
    if event == "CVAR_UPDATE" and cvarName
        and not string.find(cvarName, "RestrictionsForced", 1, true) then
        return
    end
    if not next(deferredRestyles) and #liftCallbacks == 0 then return end
    if AK.AurasRestricted() then return end
    for key in pairs(deferredRestyles) do
        deferredRestyles[key] = nil
        restyleQueue[key] = true
        restyler:Show()
    end
    local callbacks = {}
    for i = 1, #liftCallbacks do callbacks[i] = liftCallbacks[i] end
    for i = 1, #callbacks do
        callbacks[i]()
    end
end)

------------------------------------------------------------------------------
-- Container creation
--
-- spec = {
--   layout = { anchorPoint, growthH, growthV, padding = {l, r, t, b}, rowWidth },
--   groups = { { key, filter = {tokens...}, maxFrameCount, sortMethod,
--                sortDirection, candidateFilters, style, extraInit,
--                layout = { elementWidth, elementHeight, elementSpacing,
--                           lineSpacing, groupSpacing, groupLineSpacing,
--                           forceNewLine, layoutIndex } }, ... },  (68914 keys)
--   slots  = { { key, filter = {tokens...}, candidateFilters, sortMethod,
--                sortDirection, style, extraInit }, ... },
--   processAura = { ... } -- optional SetAuraProcessingPolicy options
-- }
--
-- Groups are ADD-ONLY on a container: declare everything up front; a disabled
-- group is maxFrameCount 0, never a removed one.
------------------------------------------------------------------------------

local containerData = setmetatable({}, { __mode = "k" })

-- Container-level layout setters. 68914 replaced the SetAuraLayout* family
-- with SetFlowLayout* (rowWidth generalized to maximumLineSize) and added a
-- flow axis; resolve per call with the old names as fallback so a stale PTR
-- build degrades to the previous behavior instead of erroring. Every module
-- goes through these instead of calling the container methods directly.
function AK.SetContainerAnchor(container, anchorPoint)
    local f = container.SetFlowLayoutAnchorPoint or container.SetAuraLayoutAnchorPoint
    if f then f(container, anchorPoint) end
end

function AK.SetContainerGrowth(container, growthH, growthV)
    local f = container.SetFlowLayoutGrowthDirection or container.SetAuraLayoutGrowthDirection
    if f then f(container, growthH, growthV) end
end

function AK.SetContainerPadding(container, l, r, t, b)
    local f = container.SetFlowLayoutPadding or container.SetAuraLayoutPadding
    if f then f(container, l, r, t, b) end
end

function AK.SetContainerRowWidth(container, rowWidth)
    -- nil resets to unlimited on both API generations
    local f = container.SetFlowLayoutMaximumLineSize or container.SetAuraLayoutRowWidth
    if f then f(container, rowWidth) end
end

-- Flow axis (68914+): Horizontal = lines are rows (the classic layout),
-- Vertical = lines are COLUMNS (fill down/up first, wrap sideways at the
-- line size). No-op on builds without the API -- callers degrade to the
-- old single-column vertical behavior there.
function AK.SetContainerAxis(container, vertical)
    local axes = AnchorUtil and AnchorUtil.FlowLayoutAxis
    local f = container.SetFlowLayoutAxis
    if not (axes and f) then return end
    f(container, vertical and axes.Vertical or axes.Horizontal)
end

function AK.ApplyContainerLayout(container, layout)
    if not layout then return end
    if layout.anchorPoint then AK.SetContainerAnchor(container, layout.anchorPoint) end
    if layout.growthH and layout.growthV then
        AK.SetContainerGrowth(container, layout.growthH, layout.growthV)
    end
    if layout.padding then
        local p = layout.padding
        AK.SetContainerPadding(container, p[1] or 0, p[2] or 0, p[3] or 0, p[4] or 0)
    end
    AK.SetContainerRowWidth(container, layout.rowWidth)
end

-- Incremental construction: each AddAuraGroup call eagerly creates a
-- 10-button engine batch through the full region initializer (~4-6ms), so
-- monolithic container builds produce frame spikes proportional to their
-- group count. Shell/AddGroup/AddSlot/Finish let builders spread that work
-- across the shared build scheduler below; CreateContainer composes them
-- for synchronous callers (settings-change swaps, small containers).

function AK.CreateContainerShell(parent, spec)
    -- Combat creation is legal since 68914 (PTR-7 notes; /euit3 field PASS
    -- 2026-07-23). The old in-combat zombie soft-fail -- and the OOC assert
    -- that guarded against it -- are gone.
    if not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
        C_AddOns.LoadAddOn("Blizzard_AuraContainer")
    end
    local container = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")

    -- Anchor and a provisional size up front: the engine drains its parse and
    -- layout phases from an OnUpdate armed in run-when-visible mode, so the
    -- container needs a renderable rect from the very first dirty mark. The
    -- engine replaces the size on every layout pass.
    if spec.point then
        container:SetPoint(unpack(spec.point))
    end
    container:SetSize(1, 1)

    if spec.processAura then
        container:SetAuraProcessingPolicy(CustomAuraContainerAuraProcessingPolicy.ProcessAura, spec.processAura)
    end

    AK.ApplyContainerLayout(container, spec.layout)

    containerData[container] = { spec = spec, slotFrames = {} }
    return container
end

------------------------------------------------------------------------------
-- Animations the button runs itself (12.1.5)
--
-- A group handed to button:AddAuraShownAnimation is played by Blizzard when
-- the button starts showing an aura and stopped whenever it has none
-- (CustomAuraButton ApplyVisibility, also on clear and release), so decoration
-- that animates costs nothing on hidden pooled buttons. The glow engine is the
-- one caller (EllesmereUI.Glows.BindEngineHost): it registers only the groups
-- the drawn style plays, since Blizzard plays every registered group on each
-- show. Once registered, a group's progress may not be queried (IsPlaying
-- throws); its setters, Play and Stop still work out of restriction. The
-- registrations are stamped in the button's weak bd entry (d.akShown), never
-- on the button.
--
-- While auras are restricted the button subtree refuses every call from our
-- code outside the creation window: such work is skipped and its style key
-- re-runs at the restriction lift (AK.DeferRestyle). Inside the creation
-- window every call is legal.
--
-- Registering does not refresh the button, and its shown state is secret even
-- out of restriction, so a group added or restarted outside the creation
-- window is played at once and the button is then made to re-run its own
-- visibility (the kick): re-registering an element it already holds runs its
-- display update, which stops the group again when the button has no aura and
-- leaves it playing when it shows one. The element is d.akKickIcon: the
-- standard icon, a module's own icon texture (AK.EnsureKickIcon with held), or
-- a hidden texture made for a bare button that registers no icon. Inside the
-- creation window no kick is needed: the engine updates the button right after
-- its initializer returns. Buttons without the API (WoW Forever) keep the
-- AK.ButtonCanShow gate below.
------------------------------------------------------------------------------
local animErrShown = false

-- A refused button call: deferred to the lift while auras are restricted,
-- else a real error, reported once a session. Returns false.
local function AnimCallFailed(d, err)
    if AK.AurasRestricted() then
        if d and d.styleKey then deferredRestyles[d.styleKey] = true end
    elseif not animErrShown then
        animErrShown = true
        geterrorhandler()(err)
    end
    return false
end

-- True while this button's initializeFrame callback runs.
function AK.InCreationWindow(button)
    return button ~= nil and button == initButton
end

-- May our code call into this button's subtree right now: inside its creation
-- window, or while auras are not restricted.
function AK.CanTouchButton(button)
    return (button ~= nil and button == initButton) or not AK.AurasRestricted()
end

-- Re-runs a style key once the aura restriction lifts (for module code that
-- skipped a button call it may not make yet).
function AK.DeferRestyle(styleKey)
    if styleKey then deferredRestyles[styleKey] = true end
end

-- Can the live button run animations itself (12.1.5+; not on WoW Forever).
function AK.CanRunAnimations(button)
    return button ~= nil and button.AddAuraShownAnimation ~= nil
        and button.RemoveAuraShownAnimation ~= nil
end

-- Registers (on = true) or removes one shown animation. Stamped after success
-- in d.akShown, so a repeat is free and never adds a group twice (the engine
-- asserts on a duplicate). A call the button refuses under restriction defers
-- d.styleKey to the lift (callers that can test first use AK.CanTouchButton).
-- true when the button's registration now matches on.
function AK.SetShownAnimation(button, d, ag, on)
    local reg = d.akShown
    if on then
        if reg and reg[ag] then return true end
    elseif not (reg and reg[ag]) then
        return true
    end
    if on then
        local ok, err = pcall(button.AddAuraShownAnimation, button, ag)
        -- "already been added": registered under a lost stamp, which is the state wanted.
        if not ok and not (type(err) == "string" and string.find(err, "already been added", 1, true)) then
            return AnimCallFailed(d, err)
        end
        if not reg then
            reg = {}
            d.akShown = reg
        end
        reg[ag] = true
        return true
    end
    local ok, err = pcall(button.RemoveAuraShownAnimation, button, ag)
    if not ok then return AnimCallFailed(d, err) end
    reg[ag] = nil
    return true
end

-- The kick (see above): plays groups[1..n], then has the button re-run its
-- visibility, which stops them again on a button with no aura. A no-op inside
-- the button's creation window; refused under restriction like the calls
-- above. true when it landed.
function AK.KickShownAnimations(button, d, groups, n)
    if button == initButton then return true end
    for i = 1, n do
        local ag = groups[i]
        local ok, err = pcall(ag.Play, ag)
        if not ok then return AnimCallFailed(d, err) end
    end
    local icon = d.akKickIcon
    -- A bare button without one: making and registering it is the kick.
    if not icon then return AK.EnsureKickIcon(button, d) end
    local ok, err = pcall(button.SetIcon, button, icon)
    if not ok then return AnimCallFailed(d, err) end
    return true
end

-- The kick element of a bare button (style.noRegions builds no icon). held: an
-- icon texture the module registered itself with button:SetIcon -- pass it, or
-- the kick would replace that registration with a hidden texture of its own.
-- Without held, a hidden texture is made on the button and registered as its
-- icon (the engine only ever sets its texture), in the creation window or out
-- of restriction. true once the button has a kick element.
function AK.EnsureKickIcon(button, d, held)
    if held then
        d.akKickIcon = held
        return true
    end
    if d.akKickIcon then return true end
    -- Made once: a refused step keeps it for the next attempt. It draws nothing
    -- before registration (no texture set), and is hidden before it is handed
    -- over, so the aura's art the engine then sets never shows.
    local tex = d.akKickTex
    if not tex then
        local ok
        ok, tex = pcall(button.CreateTexture, button, nil, "BACKGROUND")
        if not ok then return AnimCallFailed(d, tex) end
        d.akKickTex = tex
    end
    if not d.akKickHidden then
        local ok, err = pcall(tex.Hide, tex)
        if not ok then return AnimCallFailed(d, err) end
        d.akKickHidden = true
    end
    local ok, err = pcall(button.SetIcon, button, tex)
    if not ok then return AnimCallFailed(d, err) end
    d.akKickIcon = tex
    return true
end

-- Which of a group's buttons can ever show an aura: the fallback for buttons
-- that cannot run animations themselves (AK.CanRunAnimations false), and the
-- gate Nameplates puts on its glow setup on every client (a bound host on a
-- button that never shows would only cost build time and memory). The engine
-- hands a group's buttons out from the top of a stack:
-- AddAuraGroup builds one batch of GROUP_BATCH up front, an acquire pops the
-- last free button and a release pushes it back on top
-- (Blizzard_AuraContainerFrameProviders). While the
-- group's cap fits in that batch, the bottom (batch - cap) buttons are never
-- popped, so only the last <cap> buttons built can show. Decoration that costs
-- while its button is hidden (a playing glow animation) goes on those alone;
-- the rest still build it in the creation window and leave it stopped. The cap
-- is the highest the group ever had: released buttons go back on top in any
-- order, so every button a past cap reached stays in use. Slot and enchant
-- buttons always can show. A "no" marks the group gated: only gated groups
-- are re-dressed when their cap grows.
local GROUP_BATCH = 10

function AK.ButtonCanShow(button)
    local d = bd[button]
    local rec = d and d.akGroup
    if not rec or rec.allShow or rec.maxCap > GROUP_BATCH
        or d.akIndex > GROUP_BATCH - rec.maxCap then
        return true
    end
    rec.gated = true
    return false
end

-- Re-dresses group buttons that just became able to show, so the decoration
-- AK.ButtonCanShow held back starts on them. Under aura secrecy their child
-- writes are denied: the whole style re-runs once the restriction lifts.
local function RedressGroupButtons(rec, first, last)
    if not rec.gated then return end
    for i = first, last do
        local button = rec.buttons[i]
        local d = button and bd[button]
        local style = d and AK.styles[d.styleKey]
        if style and not pcall(ApplyStyleToRegions, button, style) then
            if AK.AurasRestricted() then
                deferredRestyles[d.styleKey] = true
            else
                AK.RestyleSoon(d.styleKey)
            end
        end
    end
end

function AK.AddGroupToContainer(container, g)
    local rec = { maxCap = g.maxFrameCount or math.huge, buttons = {} }
    container:AddAuraGroup(g.key, AK.Filter(unpack(g.filter)), {
        maxFrameCount = g.maxFrameCount,
        sortMethod = g.sortMethod,
        sortDirection = g.sortDirection,
        candidateFilters = g.candidateFilters,
        initializeFrame = AK.MakeInitializer(g.style, g.extraInit, rec),
        layout = g.layout,
    })
    -- A first batch of another size breaks the stack rule: every button can show.
    -- None built yet counts too: buttons made later may come one at a time.
    local built = #rec.buttons
    if built ~= GROUP_BATCH and rec.maxCap < GROUP_BATCH then
        rec.allShow = true
        RedressGroupButtons(rec, 1, built)
    end
    local cd = containerData[container]
    if cd then
        cd.groups = cd.groups or {}
        cd.groups[g.key] = rec
    end
end

-- A declared group's frame cap. Where the client can (12.1.5+), a cap of 0
-- also switches the group off: a disabled group is neither parsed nor
-- refreshed, and a container whose groups and slots are all off stops
-- watching UNIT_AURA. Before that build a cap of 0 only hides its frames.
-- Every cap write goes through here, so a group switched off always wakes
-- with its next cap. Both setters return at once on an unchanged value, so
-- only a real flip costs anything (the container re-parses, once per frame).
-- A cap above the group's highest yet brings more of its buttons into use
-- (AK.ButtonCanShow): those are re-dressed.
function AK.SetGroupCap(container, key, cap)
    if container.SetAuraGroupEnabled then
        if cap > 0 then container:SetAuraGroupEnabled(key, true) end
        container:SetAuraGroupMaxFrameCount(key, cap)
        if cap <= 0 then container:SetAuraGroupEnabled(key, false) end
    else
        container:SetAuraGroupMaxFrameCount(key, cap)
    end
    local cd = containerData[container]
    local rec = cd and cd.groups and cd.groups[key]
    if not rec or rec.allShow or cap <= rec.maxCap then return end
    local old = rec.maxCap
    rec.maxCap = cap
    if old >= GROUP_BATCH then return end
    RedressGroupButtons(rec, GROUP_BATCH - math.min(cap, GROUP_BATCH) + 1, GROUP_BATCH - old)
end

function AK.AddSlotToContainer(container, s)
    local f = container:AddAuraSlot(s.key, AK.Filter(unpack(s.filter)), {
        candidateFilters = s.candidateFilters,
        sortMethod = s.sortMethod,
        sortDirection = s.sortDirection,
        initializeFrame = AK.MakeInitializer(s.style, s.extraInit),
    })
    local cd = containerData[container]
    if cd then cd.slotFrames[s.key] = f end
    return f
end

------------------------------------------------------------------------------
-- Item enchantments (temporary weapon enchants: oils, imbues, stones)
--
-- Not auras (an enchantID, no spell ID) but engine display sources since
-- 12.1: the container builds the frame through the SAME initializer as an
-- aura group, resolves the icon off the inventory slot, shows the item
-- tooltip, and runs the protected CancelTemporaryEnchantment on a cancel
-- click (style.cancelButtons feeds SetCancelAuraButtons, as for auras).
AK.ITEM_ENCH_SLOTS = { "MainHand", "OffHand", "Ranged" }

-- Blizzard Style (style.blizzEnchant, set by the consumers' style builders):
-- the stock purple temp-enchant ring round a weapon-enchant cell, the one
-- piece of aura border art the engine does not stamp itself (its Border
-- style is harmful-only). 32px round a 30px icon in the stock buff frame,
-- so a thirtieth of the cell on each side; anchored to the border host
-- (button rects are restricted). Hidden, never destroyed, without the flag.
function AK.ApplyBlizzEnchantRing(button, d, style)
    local ring = d.blizzEnchantRing
    if not style.blizzEnchant then
        if ring then ring:Hide() end
        return
    end
    local host = d.borderHost or button
    if not ring then
        ring = host:CreateTexture(nil, "OVERLAY")
        ring:SetTexture("Interface\\Buttons\\UI-TempEnchant-Border")
        if ring.SetSnapToPixelGrid then
            ring:SetSnapToPixelGrid(false)
            ring:SetTexelSnappingBias(0)
        end
        d.blizzEnchantRing = ring
    end
    local w = style.width or 32
    local h = style.height or w
    local key = w .. "|" .. h
    if d.blizzEnchantGeom ~= key then
        local ex, ey = w / 30, h / 30
        ring:ClearAllPoints()
        ring:SetPoint("TOPLEFT", host, "TOPLEFT", -ex, ey)
        ring:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", ex, -ey)
        d.blizzEnchantGeom = key
    end
    ring:Show()
end

-- extraInit for AddItemEnchantmentsToContainer: marks the cell so the style
-- pass (ApplyStyleToRegions, at init and on every restyle) can tell it from
-- an aura button, and fits the ring once now (the pass ran before this hook).
function AK.EnchantCellInit(button, d, style)
    d.enchantCell = true
    AK.ApplyBlizzEnchantRing(button, d, style)
end

-- Blizzard Style (style.blizzRoundArt, set by the nameplate style builder):
-- the stock nameplate aura item look -- the full icon art under the rounded
-- Cooldown Manager mask, the ring overlay hung round the cell (6px by 5px
-- past a 25px item, so the overhang scales with the cell) and the rounded
-- stock swipe. The mask goes on the engine's icon region, so it rides the
-- same restriction guard as the shape mask; the ring sits on the border
-- host (button rects are restricted). Hidden, never destroyed, without the
-- flag. Yields to an icon shape, which owns the mask and swipe itself. The
-- ring is the retail art on WoW Forever too (EllesmereUI.StockAtlas) unless
-- style.blizzRoundNative (that client's own look) is set.
AK.BLIZZ_ROUND_MASK  = "UI-HUD-CoolDownManager-Mask"
AK.BLIZZ_ROUND_RING  = "UI-HUD-CoolDownManager-IconOverlay"
AK.BLIZZ_ROUND_SWIPE = "Interface\\HUD\\UI-HUD-CoolDownManager-Icon-Swipe"
function AK.ApplyBlizzRoundArt(button, d, style, shapeActive)
    local ring = d.blizzRoundRing
    local want = style.blizzRoundArt and not shapeActive
    if want and AK._blizzRoundOK == nil then
        AK._blizzRoundOK = (C_Texture and C_Texture.GetAtlasInfo
            and C_Texture.GetAtlasInfo(AK.BLIZZ_ROUND_MASK)
            and C_Texture.GetAtlasInfo(AK.BLIZZ_ROUND_RING)) and true or false
    end
    if not (want and AK._blizzRoundOK) then
        if ring then ring:Hide() end
        if d.akBlizzRoundMasked then
            if d.icon and d.blizzRoundMask then
                pcall(d.icon.RemoveMaskTexture, d.icon, d.blizzRoundMask)
            end
            if d.cooldown and d.cooldown.SetSwipeTexture then
                pcall(d.cooldown.SetSwipeTexture, d.cooldown, "")
            end
            d.akBlizzRoundMasked = nil
        end
        return
    end
    local host = d.borderHost or button
    if not ring then
        ring = host:CreateTexture(nil, "OVERLAY")
        if style.blizzRoundNative then
            ring:SetAtlas(AK.BLIZZ_ROUND_RING)
        else
            EllesmereUI.StockAtlas(ring, AK.BLIZZ_ROUND_RING)
        end
        if ring.SetSnapToPixelGrid then
            ring:SetSnapToPixelGrid(false)
            ring:SetTexelSnappingBias(0)
        end
        d.blizzRoundRing = ring
    end
    if not d.blizzRoundMask then
        local mask = button:CreateMaskTexture()
        mask:SetAtlas(AK.BLIZZ_ROUND_MASK)
        mask:SetAllPoints(button)
        d.blizzRoundMask = mask
    end
    if not d.akBlizzRoundMasked and d.icon then
        if pcall(d.icon.AddMaskTexture, d.icon, d.blizzRoundMask) then
            d.akBlizzRoundMasked = true
            if d.cooldown and d.cooldown.SetSwipeTexture then
                pcall(d.cooldown.SetSwipeTexture, d.cooldown, AK.BLIZZ_ROUND_SWIPE)
            end
        elseif d.styleKey and AK.AurasRestricted() then
            deferredRestyles[d.styleKey] = true
        end
    end
    local w = style.width or 32
    local h = style.height or w
    if d.blizzRoundW ~= w or d.blizzRoundH ~= h then
        local ex, ey = w * 0.24, h * 0.2
        ring:ClearAllPoints()
        ring:SetPoint("TOPLEFT", host, "TOPLEFT", -ex, ey)
        ring:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", ex, -ey)
        d.blizzRoundW, d.blizzRoundH = w, h
    end
    ring:Show()
end

-- Their position is LAYOUT data: they are a flow group of their own, and
-- `placement`/`layoutIndex` decides whether they lead or trail the aura
-- groups. Nothing may be anchored to a container (forbidden aspects).
function AK.SetContainerItemEnchantmentLayout(container, layout)
    if not (container and layout and container.SetItemEnchantmentLayout) then return end
    container:SetItemEnchantmentLayout(layout)
end

-- BOTH halves required: the inbound setter validates before it defaults, so a
-- method without a direction is a hard error engine-side.
function AK.SetContainerItemEnchantmentSort(container, sortMethod, sortDirection)
    if not (container and sortMethod and sortDirection
        and container.SetItemEnchantmentSortMethod) then return end
    container:SetItemEnchantmentSortMethod(sortMethod, sortDirection)
end

-- e = { style, extraInit, hidePermanent (default true: duration-bearing
-- only), maxSlots (declare only the first N of ITEM_ENCH_SLOTS, for a
-- display too small to hold all three), layout, sortMethod, sortDirection }.
-- ONE-WAY: with no addon-facing unregister, a consumer that must stop
-- showing them releases the container and builds a fresh one. Re-calling is
-- idempotent and re-applies layout and sort only.
function AK.AddItemEnchantmentsToContainer(container, e)
    if not (container and e and container.AddItemEnchantment) then return end
    local slotEnum = AuraContainerItemEnchantmentSlot
    if not slotEnum then return end
    local cd = containerData[container]
    if cd and not cd.itemEnchFrames then cd.itemEnchFrames = {} end
    local tracked = cd and cd.itemEnchFrames
    local names = AK.ITEM_ENCH_SLOTS
    local last = math.min(e.maxSlots or #names, #names)
    for i = 1, last do
        local name = names[i]
        local slot = slotEnum[name]
        -- HasItemEnchantment is engine-private and a second declaration for
        -- the same slot asserts, so the declared set is ours to keep. pcall'd
        -- anyway: ReleaseContainer drops the whole containerData entry, so a
        -- container that is released and then re-declared (no consumer does
        -- that today) would hit that assert with the tracking gone.
        if slot ~= nil and not (tracked and tracked[name]) then
            local ok, frame = pcall(container.AddItemEnchantment, container, slot, {
                initializeFrame = AK.MakeInitializer(e.style, e.extraInit),
                hidePermanent = e.hidePermanent ~= false,
            })
            if ok and tracked then tracked[name] = frame or true end
        end
    end
    AK.SetContainerItemEnchantmentLayout(container, e.layout)
    AK.SetContainerItemEnchantmentSort(container, e.sortMethod, e.sortDirection)
end

-- WoW Forever: an aura replaced by a new copy (range swap, another caster's
-- rank) can skip its removal and leave a stale cell; re-parse only then
-- (PR #3710). One player UNIT_AURA watch while a container is bound to the
-- player: a name -> instance IDs map, and an added aura's older copies under
-- its name probed; one the game no longer returns is the stale cell.
local FvWatchPlayer
do
    local containers, watch, listening, stale
    local byName, nameOf -- set by Seed: name -> { [instanceID] = true }, instanceID -> name
    local FILTERS = { "HELPFUL", "HARMFUL" }

    local function Reparse()
        for c in pairs(containers) do c:UpdateAllAuras() end
    end

    local function Remember(iid, name)
        nameOf[iid] = name
        local set = byName[name]
        if not set then set = {}; byName[name] = set end
        set[iid] = true
    end

    local function Forget(iid)
        local name = nameOf[iid]
        if name == nil then return end
        nameOf[iid] = nil
        local set = byName[name]
        if set then
            set[iid] = nil
            if next(set) == nil then byName[name] = nil end
        end
    end

    -- One scan of the player's auras; false while auras are restricted. An aura
    -- (or its ID or name) that reads secret outside a restriction is left out:
    -- the docs allow spells that are always secret, and one must neither raise
    -- here nor stop the watch.
    local function Seed()
        if byName then wipe(byName); wipe(nameOf) else byName, nameOf = {}, {} end
        if AK.AurasRestricted() then return false end
        for f = 1, #FILTERS do
            for i = 1, 255 do
                local a = C_UnitAuras.GetAuraDataByIndex("player", i, FILTERS[f])
                if not a then break end
                if not issecretvalue(a) then
                    local iid, name = a.auraInstanceID, a.name
                    if not (issecretvalue(iid) or issecretvalue(name)) then Remember(iid, name) end
                end
            end
        end
        return true
    end

    -- A payload read while auras are restricted (or secret whole) marks the map
    -- stale; the first event that reads again, or the aura kit's lift, reseeds
    -- and re-parses once (a restriction can outlast the lift's edges). A single
    -- entry that reads secret is skipped.
    local function OnAura(info)
        if stale then
            if AK.AurasRestricted() or not Seed() then return end
            stale = nil
            Reparse()
            return
        end
        if not info or issecretvalue(info) or AK.AurasRestricted() then stale = true return end
        local full = info.isFullUpdate
        if issecretvalue(full) then stale = true return end
        if full then
            if not Seed() then stale = true end
            return
        end
        local removed = info.removedAuraInstanceIDs
        if removed then
            if issecretvalue(removed) then stale = true return end
            for i = 1, #removed do
                local iid = removed[i]
                if not issecretvalue(iid) then Forget(iid) end
            end
        end
        local added = info.addedAuras
        if not added then return end
        if issecretvalue(added) then stale = true return end
        local ghost = false
        for i = 1, #added do
            local a = added[i]
            if not issecretvalue(a) then
                local iid, name = a.auraInstanceID, a.name
                if not (issecretvalue(iid) or issecretvalue(name)) then
                    local set = byName[name]
                    if set then
                        for old in pairs(set) do
                            if old ~= iid and not C_UnitAuras.GetAuraDataByAuraInstanceID("player", old) then
                                ghost = true
                                Forget(old)
                            end
                        end
                    end
                    Remember(iid, name)
                end
            end
        end
        if ghost then Reparse() end
    end

    -- A container bound to the player joins the set; one bound elsewhere or
    -- released (AK.ReleaseContainer: no unit) leaves it, and the last one to
    -- leave takes the watch off the event (the next one seeds it again).
    FvWatchPlayer = function(container, unitToken)
        if EllesmereUI.IS_FOREVER ~= true then return end
        if unitToken ~= "player" then
            if listening and containers[container] then
                containers[container] = nil
                if not next(containers) then
                    watch:UnregisterEvent("UNIT_AURA")
                    listening, stale = false, nil
                end
            end
            return
        end
        if not watch then
            containers = setmetatable({}, { __mode = "k" })
            watch = CreateFrame("Frame")
            watch:SetScript("OnEvent", function(_, _, _, info) OnAura(info) end)
            AK.OnRestrictionLift(function()
                if not stale or not Seed() then return end
                stale = nil
                Reparse()
            end)
        end
        if not listening then
            watch:RegisterUnitEvent("UNIT_AURA", "player")
            listening = true
            stale = not Seed() or nil
        end
        containers[container] = true
    end
end

-- Binds the unit, then requests a full refresh. Builders call it once their
-- content is declared, but the order is free: every group or slot
-- declaration, every unit change and the container's own show re-run the
-- engine's event registration (12.1 and WoW Forever), which holds UNIT_AURA
-- only while the container has content and is visible. Unit Frames binds
-- every element at build and declares an element's groups only once it is on.
function AK.FinishContainer(container, unitToken)
    container:SetUnit(unitToken)
    container:UpdateAllAuras()
    FvWatchPlayer(container, unitToken)
end

function AK.CreateContainer(parent, unitToken, spec)
    local container = AK.CreateContainerShell(parent, spec)

    if spec.groups then
        for i = 1, #spec.groups do
            AK.AddGroupToContainer(container, spec.groups[i])
        end
    end

    if spec.slots then
        for i = 1, #spec.slots do
            AK.AddSlotToContainer(container, spec.slots[i])
        end
    end

    AK.FinishContainer(container, unitToken)

    return container, containerData[container].slotFrames
end

------------------------------------------------------------------------------
-- Shared build scheduler
--
-- Time-budgeted queues for ALL deferred container construction (RF buttons, NP
-- bundle pool, UF units). Each module builds through its own worker frame
-- (AK.NewBuildWorker, called from the module's main chunk): the engine bills a
-- container's aura processing, and the buttons it builds, to the addon whose code
-- created the frame the build ran from, so a module's aura work shows on that
-- module's row instead of the parent's. Every worker runs its own jobs in FIFO order
-- and all of them draw on ONE per-frame budget, so the modules' builders can never
-- stack their work into the same frame. OnUpdate never ticks during a loading screen,
-- so queued work always lands in rendered gameplay frames; combat clamps the budget
-- (client combat watchdog), never the work. Explicit head/tail indices: consumed
-- slots are nil'd and the length operator is undefined on arrays with holes.
------------------------------------------------------------------------------

local BUILD_BUDGET_MS = 8
-- Login/reload window: module setup runs from timer-deferred OnEnable chains that
-- fire only AFTER the loading screen drops, so their build jobs cannot be caught by
-- the behind-the-screen burst -- they drain through the worker on low,
-- streaming-world fps. At the mid-session 8ms budget that read as seconds of missing
-- auras. Outside raids, the window runs a near-burst budget instead: the whole
-- post-login queue lands in a handful of frames during the world fade-in (the
-- user-stated contract: "spread over a few frames on reload/login"), and the gentle
-- budget resumes for everything mid-session.
local BUILD_BUDGET_LOGIN_MS = 250
local LOGIN_WINDOW_S = 15
local loginStamp = -LOGIN_WINDOW_S
-- ONE budget, every job combat-runnable: 68914 made container creation
-- legal in combat (/euit3 field PASS), which retired the whole
-- hold-lane/oocOnly regime -- jobs run in FIFO order whenever their worker
-- ticks, and the only pacing is the per-frame budget (combat-clamped).
local workers = {}
-- Budget spent this frame across every worker (GetTime() names the frame).
local spentStamp, spentMs = nil, 0

-- Job verdicts: nil = done; "again" = the job is a multi-atom stepper with
-- more bounded work left (front-requeued so it finishes before newer work,
-- with a budget check between atoms); "watchdog" = synthesized here, never
-- returned by jobs. The pcall exists for the client watchdog ("script ran too long"):
-- login contention can balloon one job's engine batches past the
-- per-execution limit, which previously aborted the whole tick AND lost the
-- dequeued job mid-flight (half-built unit). Jobs are written resumable
-- (existence-guarded stages), so a watchdog-killed job front-requeues and the
-- tick ends -- it resumes with a fresh execution budget next frame. Real
-- errors surface once and drop the job; the rest of the tick keeps draining.
local WATCHDOG_RETRIES = 3
local function RunJob(entry)
    local ok, verdict = pcall(entry.fn)
    if ok then return verdict end
    if type(verdict) == "string"
        and string.find(verdict, "script ran too long", 1, true) then
        entry.watchdogged = (entry.watchdogged or 0) + 1
        if entry.watchdogged <= WATCHDOG_RETRIES then return "watchdog" end
    end
    geterrorhandler()(verdict)
end

local function WorkerOnUpdate(self)
    local inCombat = InCombatLockdown()
    -- The turbo budget is OOC and non-raid only: raid-instance login can use the lower
    -- script watchdog before combat lockdown reflects the new world, so a 250ms drain
    -- can abort this outer loop beyond the per-job pcall. Restricted frames drain at
    -- the gentle budget; the regen wake re-arms the turbo for safe worlds.
    local budget = BUILD_BUDGET_MS
    if not inCombat and select(2, IsInInstance()) ~= "raid"
        and GetTime() - loginStamp < LOGIN_WINDOW_S then
        budget = BUILD_BUDGET_LOGIN_MS
    end
    local now = GetTime()
    if spentStamp ~= now then spentStamp, spentMs = now, 0 end
    if spentMs >= budget then return end
    local t0 = debugprofilestop()

    local queue = self._akQueue
    while self._akHead <= self._akTail do
        local head = self._akHead
        local entry = queue[head]
        queue[head] = nil
        self._akHead = head + 1
        if entry then
            local verdict = RunJob(entry)
            if verdict == "again" or verdict == "watchdog" then
                self._akHead = head
                queue[head] = entry
                if verdict == "watchdog" then
                    spentMs = spentMs + debugprofilestop() - t0
                    return
                end
            end
        end
        if spentMs + debugprofilestop() - t0 >= budget then
            spentMs = spentMs + debugprofilestop() - t0
            return
        end
    end
    spentMs = spentMs + debugprofilestop() - t0
    self._akQueue, self._akHead, self._akTail = {}, 1, 0
    self:Hide()
end

local function QueueOnWorker(worker, fn, label)
    local tail = worker._akTail + 1
    worker._akTail = tail
    worker._akQueue[tail] = { fn = fn, label = label }
    worker:Show()
end

-- A module's build worker. Call it from the module's MAIN CHUNK: the frame has
-- to be created in the module's own load context for its builds to bill the
-- module. worker:Queue(fn, label) queues a job on it.
function AK.NewBuildWorker()
    local worker = CreateFrame("Frame")
    worker:Hide()
    worker._akQueue, worker._akHead, worker._akTail = {}, 1, 0
    worker.Queue = QueueOnWorker
    worker:SetScript("OnUpdate", WorkerOnUpdate)
    workers[#workers + 1] = worker
    return worker
end

-- The parent's own worker, for callers that bring none.
local buildWorker = AK.NewBuildWorker()

-- Shows every worker holding jobs; true when any did.
local function WakeWorkers()
    local any = false
    for i = 1, #workers do
        local worker = workers[i]
        if worker._akHead <= worker._akTail then
            any = true
            worker:Show()
        end
    end
    return any
end

function AK.QueueBuildJob(fn, label, worker)
    QueueOnWorker(worker or buildWorker, fn, label)
end

-- Back-compat name: a combat-runnable job (declarations/setters on
-- EXISTING containers). Back-compat alias; identical to QueueBuildJob.
function AK.QueueLiveBuildJob(fn, label, worker)
    QueueOnWorker(worker or buildWorker, fn, label)
end

-- NO synchronous loading-screen burst: a long drain inside the PEW handler stacks onto
-- every other addon's login work in ONE script execution and trips the client watchdog
-- ("script ran too long") -- field-hit at 1500ms. It also cannot reach the RF/UF jobs,
-- which are enqueued by timer-deferred module setup AFTER the screen drops. PEW only
-- opens the workers' login window: outside raids the whole demand-architecture queue
-- drains in a handful of 250ms frames during the world fade-in; raids retain the safe
-- 8ms budget. Regen wake: a backlog that accrued under the gentle budget snaps in at
-- the turbo budget instead of trickling when the current world allows it.
local wakeFrame = CreateFrame("Frame")
wakeFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
wakeFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
wakeFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then
        if WakeWorkers() then loginStamp = GetTime() end
        return
    end
    -- A reconnect mid-pull lands here before InCombatLockdown reflects the fight;
    -- the turbo drain would run straight into the lower in-combat watchdog, so the
    -- window opens only out of combat (the regen wake snaps the backlog in at turbo
    -- once the pull ends).
    local fighting = UnitAffectingCombat("player")
    if issecretvalue and issecretvalue(fighting) then fighting = false end
    if not fighting then loginStamp = GetTime() end
    WakeWorkers() -- in case jobs were queued behind the screen
end)

-- Synchronous create-and-callback, in ANY combat state. Container creation
-- has been combat-legal since 68914 (see CreateContainerShell; RF/NP build
-- in combat through the queue above); the pre-68914 "queue until
-- PLAYER_REGEN_ENABLED" gate this wrapper used to carry left Player Aura Bars
-- (and the Movement Alert) blank until combat ended after an in-combat reload.
-- Kept as a wrapper so callers keep one entry point.
function AK.RequestContainer(parent, unitToken, spec, callback)
    local container, slotFrames = AK.CreateContainer(parent, unitToken, spec)
    if callback then callback(container, slotFrames) end
end

-- Releases a swapped-out container's tracked slot buttons from the restyle registry.
-- Abandoned containers can never be destroyed (frames are permanent), so without this
-- every swap leaves zombie buttons that all future Restyle passes keep re-decorating --
-- restyle cost grows with every swap. Group buttons are engine-created without a handle
-- list and are not individually tracked; group-based containers swap rarely
-- (filter-class changes), so their zombies are accepted for now.
function AK.ReleaseContainer(container)
    if not container then return end
    FvWatchPlayer(container)
    local data = containerData[container]
    local function Untrack(button)
        local d = type(button) == "table" and bd[button]
        if d then
            if d.akRingPx then TrackPxRing(d, nil) end
            if d.styleKey and styleButtons[d.styleKey] then
                styleButtons[d.styleKey][button] = nil
            end
            bd[button] = nil
        end
    end
    if data and data.slotFrames then
        for _, slotButton in pairs(data.slotFrames) do Untrack(slotButton) end
    end
    -- Item enchantment frames come back as handles on declaration, so unlike
    -- group buttons they can be untracked instead of left as restyle zombies.
    if data and data.itemEnchFrames then
        for _, enchButton in pairs(data.itemEnchFrames) do Untrack(enchButton) end
    end
    containerData[container] = nil
    container:Hide()
    -- Release its buttons now: a hidden container runs no aura pass, so they
    -- would keep the auras they show, and the animations they play themselves
    -- (bound glows) would run for the rest of the session. Switching a slot
    -- or group off clears its buttons at once; after the hide, so the switches
    -- register no events. pcall: a key the build never finished is no error.
    if data and data.slotFrames and container.SetAuraSlotEnabled then
        for key in pairs(data.slotFrames) do
            pcall(container.SetAuraSlotEnabled, container, key, false)
        end
    end
    if data and data.groups then
        for key in pairs(data.groups) do pcall(AK.SetGroupCap, container, key, 0) end
    end
end

------------------------------------------------------------------------------
-- Restriction probe
--
-- Prefer Blizzard's official secrecy query; retain the aura-data probe as a fallback
-- for builds where that API is unavailable. Never treat either as a data source.
--
-- Cached per frame time: while restricted, the probe THROWS (and catches) a
-- real Lua error, and error construction is the expensive part -- callers
-- (ABR reminder evaluators, QoL sweeps) hit this several times per pass.
-- Restriction is instance-gated state that cannot flip mid-frame; the RF
-- containers' own copy of this probe has always relied on the same fact.
------------------------------------------------------------------------------

-- ASYMMETRIC cache: only the RESTRICTED answer is cached (that is the one whose probe
-- throws -- error construction is the cost being amortized). The clear answer is
-- re-probed on every call, because a stale "false" sends callers into hard-erroring
-- scans when restriction engages within the frame window (field-hit: /euidev flips and
-- zone edges); the success probe is a cheap C call, so not caching it costs nothing. A
-- stale "true" merely suppresses a display for one frame -- safe.
local restrictedStamp = -1
function AK.AurasRestricted()
    local now = GetTime()
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then
        restrictedStamp = now
        return true
    end
    if now == restrictedStamp then return true end
    if pcall(C_UnitAuras.GetAuraDataByIndex, "player", 1, "HELPFUL") then
        return false
    end
    restrictedStamp = now
    return true
end

------------------------------------------------------------------------------
-- Offensive dispel capability: can the PLAYER remove Magic buffs or enrages
-- from an enemy (purge, spellsteal, soothe, tranquilizing shot). This asks
-- what the player knows, never what an aura is, so it keeps working in
-- restricted content. Shared by the nameplate and unit frame purge glows.
-- Lazy: the watcher frame exists only once a consumer asks or subscribes.
------------------------------------------------------------------------------
do
    -- { spellID, category ("Magic", "Enrage", or "Both"), requiredClass or nil, requiredTalent or nil }
    local SPELLS = {
        { 370,    "Magic",  nil       },  -- Purge (Shaman)
        { 378773, "Magic",  nil       },  -- Greater Purge (Shaman)
        { 528,    "Magic",  nil       },  -- Dispel Magic (Priest)
        { 32375,  "Magic",  nil       },  -- Mass Dispel (Priest)
        { 278326, "Magic",  nil       },  -- Consume Magic (Demon Hunter)
        { 19505,  "Magic",  "WARLOCK" },  -- Devour Magic (Felhunter)
        { 19801,  "Both",   nil       },  -- Tranquilizing Shot (Hunter)
        { 2908,   "Enrage", nil       },  -- Soothe (Druid)
        { 30449,  "Magic",  nil       },  -- Spellsteal (Mage)
        { 115078, "Enrage", "MONK", 450432 },  -- Paralysis (w/ Pressure Points talent)
    }
    local magic, enrage, built, watcher = false, false, false, nil
    local listeners = {}

    -- IsSpellKnown answers "does the player have this", which is the question a
    -- PASSIVE talent needs -- IsSpellInSpellBook says no for one. The globals
    -- IsPlayerSpell / IsSpellKnown exist only in Blizzard_DeprecatedSpellBook,
    -- behind the loadDeprecationFallbacks CVar, so they are never used here.
    local function Knows(spellID, bank)
        local BANK = Enum and Enum.SpellBookSpellBank
        if not (C_SpellBook and C_SpellBook.IsSpellKnown and BANK) then return false end
        local ok, v = pcall(C_SpellBook.IsSpellKnown, spellID, bank or BANK.Player)
        return ok and v == true
    end
    local function InBook(spellID, bank)
        local BANK = Enum and Enum.SpellBookSpellBank
        if not (C_SpellBook and BANK) then return false end
        if not C_SpellBook.IsSpellKnownOrInSpellBook then return Knows(spellID, bank) end
        local ok, v = pcall(C_SpellBook.IsSpellKnownOrInSpellBook, spellID, bank or BANK.Player)
        return ok and v == true
    end

    local function Rebuild()
        local wasMagic, wasEnrage = magic, enrage
        magic, enrage = false, false
        local _, playerClass = UnitClass("player")
        local BANK = Enum and Enum.SpellBookSpellBank
        for i = 1, #SPELLS do
            local e = SPELLS[i]
            local spellID, cat, reqClass, reqTalent = e[1], e[2], e[3], e[4]
            if not (reqClass and playerClass ~= reqClass) then
                local known
                if reqTalent then
                    known = Knows(reqTalent)
                elseif reqClass then
                    -- Pet bank: true only while that pet is actually out, which
                    -- is why UNIT_PET is registered below.
                    known = InBook(spellID, BANK and BANK.Pet)
                else
                    known = InBook(spellID)
                end
                if known then
                    if cat == "Magic" or cat == "Both" then magic = true end
                    if cat == "Enrage" or cat == "Both" then enrage = true end
                end
            end
        end
        -- The first pass has nothing to compare against, so it never notifies:
        -- consumers read the capability when they build.
        if built and (wasMagic ~= magic or wasEnrage ~= enrage) then
            for i = 1, #listeners do listeners[i]() end
        end
        built = true
    end

    local function Ensure()
        if watcher then return end
        watcher = CreateFrame("Frame")
        watcher:RegisterEvent("SPELLS_CHANGED")
        watcher:RegisterEvent("UNIT_PET")
        -- A talent swap does not reliably reach SPELLS_CHANGED first, and without
        -- these a talent-gated entry is only correct after a /reload.
        watcher:RegisterEvent("TRAIT_CONFIG_UPDATED")
        watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
        watcher:SetScript("OnEvent", function(_, event, unit)
            if event == "UNIT_PET" and unit ~= "player" then return end
            Rebuild()
        end)
        Rebuild()
    end

    -- canDispelMagic, canDispelEnrage.
    function AK.OffensiveDispelTypes()
        Ensure()
        return magic, enrage
    end

    -- fn() runs whenever either answer flips (talents, spec, pet).
    function AK.OnOffensiveDispelChange(fn)
        Ensure()
        listeners[#listeners + 1] = fn
    end
end
