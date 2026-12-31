if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_BlizzardSkin_Borders.lua
--
--  The border a player configures for a surface of this module (its keys share a
--  prefix: the tooltip's, the popups', menus' and buttons', the Timer Bars', the
--  Loot Window's and the window skins' blizzWin): drawing it, rounding it and
--  taking it off.
--  Reads EUI_BlizzardSkin_Core.lua through ns._internals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._internals
-- EUI_BlizzardSkin_Core.lua failed to load.
if not I or I.last ~= "main" then return end

local FFD, GetFFD = I.FFD, I.GetFFD

local WHITE = { r = 1, g = 1, b = 1 }
local DEFAULT_ACCENT = { r = 0.27, g = 0.86, b = 0.49 }
function ns.ConfiguredBorderColor(db, prefix)
    local mode = db[prefix .. "BorderColorMode"]
    if mode == "accent" then return EllesmereUI.ELLESMERE_GREEN or DEFAULT_ACCENT end
    if mode == "class" then
        local _, class = UnitClass("player")
        return RAID_CLASS_COLORS[class] or WHITE
    end
    return db[prefix .. "BorderColor"] or WHITE
end

local function _resolveConfiguredBorder(prefix, legacySize, colorOverride)
    local db = EllesmereUIDB or {}
    local key = db[prefix .. "BorderThickness"]
    local size = key and (EllesmereUI.BORDER_STEP_OF_LABEL[key] or 1) or (legacySize or 1)
    key = key or EllesmereUI.BORDER_LABEL_OF_STEP[size] or "thin"
    local mode = db[prefix .. "BorderColorMode"] or "custom"
    local color = colorOverride or ns.ConfiguredBorderColor(db, prefix)
    local alpha = db[prefix .. "BorderOpacity"]
    if alpha == nil then alpha = (mode == "custom") and EllesmereUI.RESKIN.BRD_ALPHA or .5 end
    return db, size, key, color, alpha
end
ns.ResolveConfiguredBorder = _resolveConfiguredBorder

-- The border Gradient of the popup, menu and button borders (Tooltips &
-- Menus > BLIZZARD POPUPS & MENUS), the Timer Bars' and the Loot
-- Window card's: <prefix>BorderGradientEnabled / Dir / Color, off by
-- default, from the border's color (a caller's override included) to the
-- Gradient color, or to the color its End mode follows
-- (<prefix>BorderGradientEndMode: unset = the picked color; "accent" /
-- "class" = the accent or the player's class color, read at each apply as
-- the border's own Accent and Class modes are). The tooltip's border has
-- none: its rounded outline and the engine aura tooltip's backdrop take one
-- color only.
local function _gradientKeys(prefix)
    return { on = prefix .. "BorderGradientEnabled", dir = prefix .. "BorderGradientDir",
        color = prefix .. "BorderGradientColor", mode = prefix .. "BorderGradientEndMode" }
end
local _borderGradientKeys = {
    popupMenu = _gradientKeys("popupMenu"),
    popupMenuButton = _gradientKeys("popupMenuButton"),
    timerBars = _gradientKeys("timerBars"),
    lootWindow = _gradientKeys("lootWindow"),
}

local function _applyConfiguredBorder(owner, prefix, legacySize, colorOverride, opacityOverride, normalizeScale, pixelSampling)
    if not owner or not EllesmereUI.ApplyBorderStyle then return end
    -- Read the level up front: it is the first widget call this makes, so it doubles as the restriction
    -- probe (a restricted layout inherited from the owner's anchor refuses every call).
    local okLvl, ownerLevel = pcall(owner.GetFrameLevel, owner)
    if not okLvl then return end
    local db, size, key, color, alpha = _resolveConfiguredBorder(prefix, legacySize, colorOverride)
    alpha = opacityOverride or alpha
    local data = GetFFD(owner)
    if not data.configBorder then
        data.configBorder = CreateFrame("Frame", nil, owner, "BackdropTemplate")
        data.configBorder:SetAllPoints(owner)
        data.configBorder:EnableMouse(false)
        EllesmereUI.PP.HideBorder(owner)
    end
    -- A popup button's border on whole physical pixels (the button is
    -- placed in UI units by Blizzard's layout, again on every show).
    if prefix == "popupMenuButton" and ns.WSkin and ns.WSkin.PixelSnap then
        ns.WSkin.PixelSnap(data.configBorder, owner)
    end
    -- Recomputed every apply so Show Behind works live. +4 not +5: the resurrect-accept
    -- glow overlay sits at +5 on the same buttons and a tie goes to the later-created sibling, so the border must never bury it.
    data.configBorder:SetFrameLevel(db[prefix .. "BorderBehind"]
        and math.max(0, ownerLevel - 1) or (ownerLevel + 4))
    local tex = db[prefix .. "BorderTexture"] or "solid"
    -- Exact Border Size (the <prefix>BorderThicknessPx companion); nil = the legacy step above, unchanged.
    local px = EllesmereUI.BorderPx(db[prefix .. "BorderThicknessPx"], size, tex)
    if normalizeScale and size > 0 and not px then px = math.max(1, EllesmereUI.BorderLegacyPx(size, tex)) end
    -- The textured art already carries its own color. Use the white art for a tint.
    if prefix == "blizzWin" and tex == "pixels-textured"
        and (colorOverride or color.r ~= 1 or color.g ~= 1 or color.b ~= 1) then tex = "pixels" end
    -- Rounded Buttons off (roundedButtons = false): a popup button's Pixels
    -- border in the square-cornered art (the Pixels art turns its own corner).
    local drawTex = tex
    if prefix == "popupMenuButton" and EllesmereUIDB and EllesmereUIDB.roundedButtons == false then
        drawTex = EllesmereUI.SquareBorderStyle(tex)
    end
    EllesmereUI.SetBorderPixelSampling(data.configBorder, pixelSampling)
    EllesmereUI.ApplyBorderStyle(data.configBorder, size, color.r, color.g, color.b, alpha,
        drawTex, db[prefix .. "BorderOffsetX"],
        db[prefix .. "BorderOffsetY"], db[prefix .. "BorderShiftX"], db[prefix .. "BorderShiftY"],
        "blizzardSkin", key, normalizeScale, px)
    -- The Gradient over the flat color just applied (which took an earlier
    -- one off). A style with no gradient painter keeps the flat color.
    -- pcall'd: a frame under a restricted anchor refuses the painter's reads.
    local gk = _borderGradientKeys[prefix]
    if gk and size > 0 and db[gk.on] then
        local paint = EllesmereUI.GetBorderGradientPainter(drawTex)
        if paint then
            local gc = db[gk.color]
            local er, eg, eb = gc and gc.r or 0.20, gc and gc.g or 0.20, gc and gc.b or 0.80
            local em = db[gk.mode]
            if em then er, eg, eb = EllesmereUI.GradientEndColor(em, nil, nil, er, eg, eb) end
            pcall(paint, data.configBorder, color.r, color.g, color.b, er, eg, eb, alpha,
                db[gk.dir] == "VERTICAL" and "VERTICAL" or "HORIZONTAL")
        end
    end
    return data.configBorder, size, key, color, px, tex, alpha
end
EllesmereUI._applyBlizzardConfiguredBorder = _applyConfiguredBorder

-- Corner Radius of a configured border (<prefix>BorderCornerRadius, unset =
-- square), or the radius the caller passes; its users are the static popups
-- and Blizzard's right-click menus. The body (the caller's own textures, up to
-- 9, kept by the caller; no roots, so no Blizzard texture is walked) is
-- rounded on the frame's own outer shape, so the background runs under the
-- border, and the border's ring is rounded apart, on the border frame
-- (EllesmereUI.RoundCorners with no body), drawn over the background and
-- growing inward from the edge (owner 2026-11-30: "the border to be the edge
-- of the box over the background and then grow inward"; a body masked inside
-- the ring left a see-through border a pixel outside the box). A style that
-- does not round (only Solid, Glow and Shadow do), or no border built yet,
-- stays square; with bodyAlways (the popup buttons) the body rounds on any
-- style and only the ring stays as its style draws it (the Pixels art
-- turns its own corner). Runs where the caller applies the border; nothing
-- is made while the radius is unset on a frame never rounded.
local _bodyOpts = { roots = {} }
local _ringOpts = { roots = {} }
local _noTextures = {}
local _roundedOwners = setmetatable({}, { __mode = "k" })  -- owner -> its border frame
-- A rounded ring is fitted to its frame's size at the pass (a Glow /
-- Shadow ring caps its corners at half its short side), and a popup is
-- often styled before Blizzard sizes it to its text: the ring kept the
-- corners of the small frame, nearly square around the rounded body. Its
-- frame (ours, hooked once) fits it again when it changes size, only when
-- the corners change at the new size (nothing while it is not rounded).
local _ringHooked = setmetatable({}, { __mode = "k" })
local function _ringResized(border) EllesmereUI.RoundedResized(border) end
local function _roundConfiguredBorder(owner, prefix, textures, radius, bodyAlways)
    if not owner then return end
    local db = EllesmereUIDB or {}
    radius = radius or tonumber(db[prefix .. "BorderCornerRadius"]) or 0
    local data = FFD[owner]
    local border = data and data.configBorder
    local style = db[prefix .. "BorderTexture"] or "solid"
    local ring = EllesmereUI.RoundedStyleOK(style)
    if radius > 0 and border and (ring or bodyAlways) then
        _bodyOpts.textures = textures
        EllesmereUI.RoundCorners(owner, radius, _bodyOpts)
        _bodyOpts.textures = nil
        if ring then
            _ringOpts.border, _ringOpts.style, _ringOpts.textures = border, style, _noTextures
            EllesmereUI.RoundCorners(border, radius, _ringOpts)
            _ringOpts.border = nil
            if not _ringHooked[border] then
                _ringHooked[border] = true
                border:HookScript("OnSizeChanged", _ringResized)
            end
        else
            -- a style picked since that does not round: its ring square again
            EllesmereUI.RoundCorners(border, 0)
        end
        _roundedOwners[owner] = border
    elseif _roundedOwners[owner] then
        EllesmereUI.RoundCorners(owner, 0)
        EllesmereUI.RoundCorners(_roundedOwners[owner], 0)
        _roundedOwners[owner] = nil
    end
end
EllesmereUI._roundBlizzardConfiguredBorder = _roundConfiguredBorder

-- Removes a border drawn by _applyConfiguredBorder for a setting that went back to its default.
EllesmereUI._hideBlizzardConfiguredBorder = function(owner)
    local data = owner and FFD[owner]
    local border = data and data.configBorder
    if not border then return end
    EllesmereUI.HideBorderStyle(border)
    border:Hide()
end
