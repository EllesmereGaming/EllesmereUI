if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Nameplates_ClassPower.lua
--
--  Class power on the target plate.
--  Reads the earlier nameplate files through ns and ns._npInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._npInternals
-- EllesmereUINameplates.lua or an earlier nameplate file failed to load.
if not I or I.broken then return end
I.broken = true

local type = type
-- 12.2 UNTAGGED [C_Spell.GetSpellCastCount]: a bar takes a secret only when it
-- carries the Scalar capability: a power count does, the Vengeance soul fragment
-- cast count does not, so the game fills that row (the site below, tagged the same).
local IS_122 = EllesmereUI.IS_122 == true
local PP = EllesmereUI.PP
local UnitHealthMax = UnitHealthMax
local C_UnitAuras = C_UnitAuras
local UnitIsUnit = UnitIsUnit
local Enum = Enum
local _, PLAYER_CLASS = UnitClass("player")
-- The energy bar beside the combo pips is WoW Forever's alone (rogues and druids):
-- every other client builds, registers and shows none of it.
ns.NP_ENERGY_BAR = EllesmereUI.IS_FOREVER == true and (PLAYER_CLASS == "ROGUE" or PLAYER_CLASS == "DRUID")

local defaults, GetClassPowerClassColors = I.defaults, I.GetClassPowerClassColors
local GetClassPowerCustomColor = I.GetClassPowerCustomColor
local GetShowClassPower, SetClassPowerTopPush = I.GetShowClassPower, I.SetClassPowerTopPush
local GetNativeClassPowerYOffset = I.GetNativeClassPowerYOffset or ns.GetClassPowerYOffset

local p
I.profileSetters[#I.profileSetters + 1] = function(v) p = v end

-- Assigned below; Layout holds the forward declaration its own readers use.
local GetClassPowerTopPush
-- Name and Cast keep a copy of classPowerType and add a setter to
-- I.classPowerTypeSetters.
local SetClassPowerType = I.SetClassPowerType

-------------------------------------------------------------------------------
--  Class Power Display (combo points, holy power, chi, etc.). Zero cost when disabled: no
--  events registered, no frames created. When on, a single watcher handles player
--  UNIT_POWER_UPDATE and shows pips only on the current target's nameplate.
-------------------------------------------------------------------------------
local classPowerWatcher
local classPowerWatcherFrame  -- created on first enable, reused after every disable
local classPowerType     -- Enum.PowerType value for the player's class resource, or nil
local classPowerMax = 0  -- max pips for the resource
local classPowerFormReq  -- required form ID (EllesmereUI.ShapeshiftFormID), or nil if no form check needed
local CP_PIP_W, CP_PIP_H, CP_PIP_GAP = 8, 3, 2  -- pip geometry

-- Optional pip shapes. Rectangle (default) and square are plain boxes (no mask); the rest are
-- carved from a square fill by a portrait-set mask (same shape art as the Cooldown Manager).
-- On ns (cap).
ns.CP_SHAPE = {
    WHITE = "Interface\\Buttons\\WHITE8X8",
    MASKS = {
        circle  = "Interface\\AddOns\\EllesmereUI\\media\\portraits\\circle_mask.tga",
        diamond = "Interface\\AddOns\\EllesmereUI\\media\\portraits\\diamond_mask.tga",
        hexagon = "Interface\\AddOns\\EllesmereUI\\media\\portraits\\hexagon_mask.tga",
        shield  = "Interface\\AddOns\\EllesmereUI\\media\\portraits\\shield_mask.tga",
    },
    -- Border outset per pixel of thickness: the mask's half-size (64) over its nearest edge,
    -- so growing the masked backplate by this much moves its nearest edge out by one pixel
    -- (the rest a little more).
    BORDER_GROW = { circle = 1.25, diamond = 1.6, hexagon = 1.2, shield = 1.36 },
    -- Shapes drawn on a 1:1 (square) footprint instead of the wide pip rectangle.
    SQUARE = { square = true, circle = true, diamond = true, hexagon = true, shield = true },
}

-- Resource-icon shapes: real Blizzard atlas art instead of a tinted shape. On ns.
ns.CP_ICON_SHAPE = { rune = true, holypower = true, shard = true,
                     combo = true, chi = true, arcane = true, essence = true }
-- Single-atlas resources have no distinct empty art, so dim their empty pips.
ns.CP_ICON_DIM_EMPTY = { arcane = true }
ns.CP_RUNE_SPEC = { [250] = "Blood", [251] = "Frost", [252] = "Unholy" }
-- Icon kind for a shape ("rune", "holypower", "essence", etc.), or nil if geometric.
function ns.GetPipIconKind(shape)
    return ns.CP_ICON_SHAPE[shape] and shape or nil
end
-- Atlas for a pip of the given icon kind, filled (active) or empty (background).
function ns.GetPipIconAtlas(kind, filled, index)
    if kind == "shard" then
        return filled and "Warlock-ReadyShard" or "Warlock-EmptyShard"
    elseif kind == "rune" then
        if not filled then return "DK-Rune-CD" end
        local spec = C_SpecializationInfo and C_SpecializationInfo.GetSpecialization()
        local specID = spec and C_SpecializationInfo.GetSpecializationInfo(spec)
        return "DK-" .. (ns.CP_RUNE_SPEC[specID or 0] or "Blood") .. "-Rune-Ready"
    elseif kind == "combo" then
        return filled and "uf-roguecp-icon-red" or "uf-roguecp-bg"
    elseif kind == "chi" then
        return filled and "uf-chi-icon" or "uf-chi-bg"
    elseif kind == "arcane" then
        return "Mage-ArcaneCharge"  -- one atlas for both states; empty is dimmed by the caller
    elseif kind == "essence" then
        return filled and "UF-Essence-Icon-Active" or "UF-Essence-BG"
    end
    return nil
end

-- Class/power color from the EUI global system. Bar-type keys (_BAR suffix)
-- return the power color; class resources return resource color > class color.
local CP_DEFAULT_COLOR = { 1.00, 0.84, 0.30 }
local function GetClassPipColor(classFile, powerKey)
    if EllesmereUI then
        if powerKey then
            local alias = powerKey:match("^(.+)_BAR$")
            local key = alias or powerKey
            local c = EllesmereUI.GetPowerColor(key)
            if c then return { c.r, c.g, c.b } end
        end
        local rc = EllesmereUI.GetResourceColor(classFile)
        if rc then return { rc.r, rc.g, rc.b } end
        local cc = EllesmereUI.GetClassColor(classFile)
        if cc then return { cc.r, cc.g, cc.b } end
    end
    return CP_DEFAULT_COLOR
end
-- What Class Color draws the current resource in, for its options swatch and preview.
function ns.NP_ClassPipColor()
    local c = GetClassPipColor(PLAYER_CLASS, type(classPowerType) == "string" and classPowerType or nil)
    return c[1], c[2], c[3], 1
end

-- Map class { powerType, maxPips (fallback) }; entries can be simple { type, max } or spec-keyed { [specID] = { type, max } }.
local CLASS_POWER_MAP = {
    ROGUE       = { Enum.PowerType.ComboPoints, 5 },
    DRUID       = { [103] = { Enum.PowerType.ComboPoints, 5 },    -- Feral (always)
                    [105] = { Enum.PowerType.ComboPoints, 5 } }, -- Resto (cat form only)
    PALADIN     = { Enum.PowerType.HolyPower,   5 },
    MONK        = { [268] = { "BREWMASTER_STAGGER", 1 },
                    [269] = { Enum.PowerType.Chi, 5 } },
    WARLOCK     = { Enum.PowerType.SoulShards,   5 },
    MAGE        = { [62]  = { Enum.PowerType.ArcaneCharges, 4 },  -- Arcane
                    [64]  = { "ICICLES", 5 } },                 -- Frost
    EVOKER      = { Enum.PowerType.Essence,      5 },
    DEMONHUNTER = { [581] = { "SOUL_FRAGMENTS_VENGEANCE", 6 },
                    [1480] = { "SOUL_FRAGMENTS_DEVOURER", 50 } },
    SHAMAN      = { [263] = { "MAELSTROM_WEAPON", 10 } },  -- Enhancement only
    PRIEST      = { [258] = { "INSANITY_BAR", 100 } },     -- Shadow only
    HUNTER      = { [255] = { "TIP_OF_THE_SPEAR", 3 } },   -- Survival only
    WARRIOR     = { [72]  = { "WHIRLWIND_STACKS", 4 },     -- Fury
                    [71]  = { "SWEEPING_STRIKES", 18 } },   -- Arms (12.1 cap: 12 + 6 Broad Strokes)
    DEATHKNIGHT = { [250] = { Enum.PowerType.Runes, 6 },
                    [251] = { Enum.PowerType.Runes, 6 },
                    [252] = { Enum.PowerType.Runes, 6 } },
}
-- The token a power event carries for each numeric resource above. A type missing
-- here repaints on every power event.
local CLASS_POWER_TOKEN = {
    [Enum.PowerType.ComboPoints]   = "COMBO_POINTS",
    [Enum.PowerType.HolyPower]     = "HOLY_POWER",
    [Enum.PowerType.Chi]           = "CHI",
    [Enum.PowerType.SoulShards]    = "SOUL_SHARDS",
    [Enum.PowerType.ArcaneCharges] = "ARCANE_CHARGES",
    [Enum.PowerType.Essence]       = "ESSENCE",
    [Enum.PowerType.Runes]         = "RUNES",
}

-- Apply the configured shape + optional border to one pip (and its bg). rectangle/square: plain
-- box, no mask. Other shapes: carve fill+bg with a mask. Border = one solid box behind the pip,
-- carved by the same mask when shaped. Idempotent. bSize is pip-local (pixel-snapped) units.
function ns.ApplyPipShape(plate, pip, shape, borderOn, bc, bSize)
    local bg = pip._bg
    -- Icon shapes draw real atlas art (set in the render): drop mask, borders, and the dark bg.
    if ns.CP_ICON_SHAPE[shape] then
        if pip._shapeMask then
            pcall(pip.RemoveMaskTexture, pip, pip._shapeMask)
            if bg then pcall(bg.RemoveMaskTexture, bg, pip._shapeMask) end
            pip._shapeMask:Hide()
        end
        if pip._borderBox then pip._borderBox:Hide() end
        if bg then bg:Hide() end
        return
    end
    local maskPath = ns.CP_SHAPE.MASKS[shape]
    if maskPath then
        if not pip._shapeMask then pip._shapeMask = plate:CreateMaskTexture() end
        local m = pip._shapeMask
        m:SetTexture(maskPath, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        m:ClearAllPoints()
        m:SetAllPoints(pip)
        m:Show()
        pcall(pip.RemoveMaskTexture, pip, m); pip:AddMaskTexture(m)
        if bg then pcall(bg.RemoveMaskTexture, bg, m); bg:AddMaskTexture(m) end
    elseif pip._shapeMask then
        pcall(pip.RemoveMaskTexture, pip, pip._shapeMask)
        if bg then pcall(bg.RemoveMaskTexture, bg, pip._shapeMask) end
        pip._shapeMask:Hide()
    end

    if borderOn then
        local a = bc.a or 1
        local box = pip._borderBox
        -- This pass runs on every power update (a 10 Hz poll for string resources): a box
        -- still shown with the shape, thickness and color it was painted with is left as
        -- it is. It hangs off the pip by anchors, so it follows the pip by itself; any
        -- hide (HidePipDecor, the icon shapes, the preview) makes the next pass paint it.
        if box and box:IsShown() and pip._bdShape == shape and pip._bdSize == bSize
           and pip._bdR == bc.r and pip._bdG == bc.g and pip._bdB == bc.b and pip._bdA == a then
            return
        end
        -- One solid box behind the pip, poking out on every side as the outline. Masked shapes
        -- carve it with their own mask, grown so each edge sits bSize out from the pip's edge.
        if not pip._borderBox then
            pip._borderBox = plate:CreateTexture(nil, "OVERLAY", nil, 1)
            pip._borderBox:SetTexture(ns.CP_SHAPE.WHITE)
        end
        box = pip._borderBox
        local grow = bSize * (ns.CP_SHAPE.BORDER_GROW[shape] or 1)
        box:SetVertexColor(bc.r, bc.g, bc.b, a)
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", pip, "TOPLEFT", -grow, grow)
        box:SetPoint("BOTTOMRIGHT", pip, "BOTTOMRIGHT", grow, -grow)
        if maskPath then
            if not pip._borderMask then pip._borderMask = plate:CreateMaskTexture() end
            local bm = pip._borderMask
            bm:SetTexture(maskPath, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            bm:ClearAllPoints()
            bm:SetAllPoints(box)
            bm:Show()
            pcall(box.RemoveMaskTexture, box, bm); box:AddMaskTexture(bm)
        elseif pip._borderMask then
            pcall(box.RemoveMaskTexture, box, pip._borderMask)
            pip._borderMask:Hide()
        end
        box:Show()
        pip._bdShape, pip._bdSize, pip._bdR, pip._bdG, pip._bdB, pip._bdA = shape, bSize, bc.r, bc.g, bc.b, a
    elseif pip._borderBox then
        pip._borderBox:Hide()
    end
end

-- Hide a pip's shape decorations (the solid border box).
function ns.HidePipDecor(pip)
    if pip._borderBox then pip._borderBox:Hide() end
end

-- Lazy-create pip textures on a plate (done once, then reused via show/hide)
local function EnsureClassPowerPips(plate)
    if plate._cpPips then return end
    plate._cpPips = {}
    local maxPossible = 10  -- safe upper bound (Maelstrom Weapon = 10)
    for i = 1, maxPossible do
        local bg = plate:CreateTexture(nil, "OVERLAY", nil, 2)
        bg:SetTexture(ns.CP_SHAPE.WHITE)
        bg:SetVertexColor(0.082, 0.082, 0.082, 1)
        bg:Hide()
        local pip = plate:CreateTexture(nil, "OVERLAY", nil, 3)
        pip:SetTexture(ns.CP_SHAPE.WHITE)
        pip:SetVertexColor(1, 1, 1, 1)
        PP.Size(pip, CP_PIP_W, CP_PIP_H)
        pip:Hide()
        pip._bg = bg
        plate._cpPips[i] = pip
    end
end

-- Lazy-create a single StatusBar for bar-type class resources (e.g. stagger)
local function EnsureClassPowerBar(plate)
    if plate._cpBar then return end
    local bar = CreateFrame("StatusBar", nil, plate)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetFrameLevel(plate:GetFrameLevel() + 5)
    bar:Hide()
    -- Background texture behind the bar
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.082, 0.082, 0.082, 1)
    bar._bg = bg
    plate._cpBar = bar
end

-- Energy bar beside the combo pips (WoW Forever: a rogue, a druid in cat form).
-- Off by default; the StatusBar is only built the first time it is shown.
function ns.CP_EnergyBarActive()
    return ns.NP_ENERGY_BAR and ns.GetClassPowerEnergyBar() == true
        and UnitPowerType("player") == Enum.PowerType.Energy
end

-- Combat as the watcher's own events report it (set while Hide When Full listens):
-- at PLAYER_REGEN_DISABLED the lockdown itself may not be up yet.
local energyInCombat = false

-- Hide When Full: alpha 0 while capped out of combat. Energy can be secret, so the
-- engine does the comparison through a step curve; the result is only fed to SetAlpha.
function ns.CP_EnergyFullAlpha()
    if energyInCombat or not ns.GetClassPowerEnergyHideFull() then return 1 end
    local curve = ns._cpEnergyFullCurve
    if not curve then
        curve = C_CurveUtil.CreateCurve()
        curve:SetType(Enum.LuaCurveType.Step)
        curve:AddPoint(0, 1)
        curve:AddPoint(1, 0)
        ns._cpEnergyFullCurve = curve
    end
    local a = UnitPowerPercent("player", Enum.PowerType.Energy, true, curve)
    if type(a) == "nil" then return 1 end
    return a
end

function ns.CP_HideEnergyBar(plate)
    if plate._cpEnergy then plate._cpEnergy:Hide() end
end

function ns.CP_UpdateEnergyBar(plate, anchorFrame, anchorRelPoint, leftAnchor, x, y, w, h, color, bgCol)
    local bar = plate._cpEnergy
    if not bar then
        bar = CreateFrame("StatusBar", nil, plate)
        bar:SetStatusBarTexture(ns.CP_SHAPE.WHITE)
        bar:SetFrameLevel(plate:GetFrameLevel() + 5)
        bar._bg = bar:CreateTexture(nil, "BACKGROUND")
        bar._bg:SetAllPoints()
        plate._cpEnergy = bar
    end
    bar:ClearAllPoints()
    bar:SetSize(w, h)
    bar:SetPoint(leftAnchor, anchorFrame, anchorRelPoint, x, y)
    -- straight to the bar: a secret takes neither a compare nor an `or`
    local energy = Enum.PowerType.Energy
    bar:SetMinMaxValues(0, UnitPowerMax("player", energy))
    bar:SetValue(UnitPower("player", energy))
    bar:SetStatusBarColor(color[1], color[2], color[3], 1)
    bar._bg:SetColorTexture(bgCol.r, bgCol.g, bgCol.b, bgCol.a)
    bar:SetAlpha(ns.CP_EnergyFullAlpha())
    bar:Show()
end

-- UNIT_POWER_FREQUENT path: value and Hide When Full only, no relayout.
function ns.CP_RefreshEnergyValue()
    local tp = ns._cachedTargetPlate
    local bar = tp and tp._cpEnergy
    if not (bar and bar:IsShown()) then return end
    bar:SetValue(UnitPower("player", Enum.PowerType.Energy))
    bar:SetAlpha(ns.CP_EnergyFullAlpha())
end

-- Update pip display on a plate (or hide if plate is nil)
local function UpdateClassPowerOnPlate(plate)
    if not plate or not plate._cpPips then return end
    if not classPowerType
       or (classPowerFormReq and EllesmereUI.ShapeshiftFormID() ~= classPowerFormReq) then
        for i = 1, #plate._cpPips do
            plate._cpPips[i]:Hide()
            if plate._cpPips[i]._bg then plate._cpPips[i]._bg:Hide() end
        end
        if plate._cpBar then plate._cpBar:Hide() end
        ns.CP_HideEnergyBar(plate)
        if _G._EWC then _G._EWC.Gate("np") end
        return
    end

    local cpScale = ns.GetClassPowerScale()
    local cpYOff = ns.GetClassPowerYOffset()
    local cpXOff = ns.GetClassPowerXOffset()
    local cpPos = ns.GetClassPowerPos()
    local bgCol = ns.GetClassPowerBgColor()

    -- Determine anchor: top or bottom of health bar, with cast bar avoidance
    local anchorPoint, anchorRelPoint, anchorFrame, yDir
    if cpPos == "top" then
        anchorPoint = "BOTTOM"
        anchorRelPoint = "TOP"
        anchorFrame = plate.health
        yDir = 1
    else
        -- Dodge the cast bar only when it hangs below the health bar (a raised
        -- cast bar would otherwise drag the pips up for every cast).
        if plate.isCasting and plate.cast:IsShown() and (plate._castDrop or -1) < 0 then
            anchorPoint = "TOP"
            anchorRelPoint = "BOTTOM"
            anchorFrame = plate.cast
            yDir = -1
        else
            anchorPoint = "TOP"
            anchorRelPoint = "BOTTOM"
            anchorFrame = plate.health
            yDir = -1
        end
    end

    local pointX, pointY
    if plate._npIndependentPositions then
        local parent, relative, x, y, point, u, v = ns.NP_ElementPositions.Anchors.ClassPowerAnchor(plate)
        if parent then
            anchorFrame, anchorRelPoint, anchorPoint = parent, relative, point
            cpXOff, cpYOff = x, y * yDir
            pointX, pointY = u, v
        end
    end

    -- Bar-type resource (Brewmaster Stagger): single StatusBar instead of pips
    if classPowerType == "BREWMASTER_STAGGER" then
        -- Hide all pips
        for i = 1, #plate._cpPips do
            plate._cpPips[i]:Hide()
            if plate._cpPips[i]._bg then plate._cpPips[i]._bg:Hide() end
            if plate._cpPips[i]._secretBar then plate._cpPips[i]._secretBar:Hide() end
        end
        EnsureClassPowerBar(plate)
        local bar = plate._cpBar
        local staggerCur = UnitStagger("player")
        local staggerMax = UnitHealthMax("player")
        local isSecretVal = issecretvalue and (issecretvalue(staggerCur) or issecretvalue(staggerMax))
        if not staggerCur then staggerCur = 0 end
        if not staggerMax or staggerMax <= 0 then staggerMax = 1 end

        local scaledW = CP_PIP_W * cpScale * 6  -- bar width: ~6 pips wide
        local scaledH = CP_PIP_H * cpScale
        bar:ClearAllPoints()
        bar:SetSize(scaledW, scaledH)
        bar:SetPoint(anchorPoint, anchorFrame, anchorRelPoint,
            cpXOff, yDir * cpYOff)
        bar:SetMinMaxValues(0, staggerMax)
        bar:SetValue(staggerCur)

        -- Stagger color thresholds: green < 30%, yellow 30-60%, red > 60%
        -- 12.2 CHANGE [ColorCurve:Evaluate takes a Scalar secret]: a secret one too.
        if isSecretVal and EllesmereUI.IS_122 == true and not issecretvalue(staggerMax) then
            local c = EllesmereUI.StaggerColor(staggerCur, staggerMax)
            bar:SetStatusBarColor(c.r, c.g, c.b, 1)
        elseif isSecretVal then
            -- Secret value: can't compare, use class color
            local cpColor = GetClassPipColor(PLAYER_CLASS)
            if not GetClassPowerClassColors() then
                local cc = GetClassPowerCustomColor()
                cpColor = { cc.r, cc.g, cc.b }
            end
            bar:SetStatusBarColor(cpColor[1], cpColor[2], cpColor[3], 1)
        else
            local pct = staggerCur / staggerMax
            if pct >= 0.6 then
                bar:SetStatusBarColor(1.0, 0.2, 0.2, 1)   -- red (heavy)
            elseif pct >= 0.3 then
                bar:SetStatusBarColor(1.0, 0.85, 0.2, 1)  -- yellow (moderate)
            else
                bar:SetStatusBarColor(0.2, 0.8, 0.2, 1)   -- green (light)
            end
        end

        bar._bg:SetColorTexture(bgCol.r, bgCol.g, bgCol.b, bgCol.a)
        bar:Show()
        return
    end

    -- Bar-type resource (Shadow Priest Insanity): single StatusBar
    if classPowerType == "INSANITY_BAR" then
        for i = 1, #plate._cpPips do
            plate._cpPips[i]:Hide()
            if plate._cpPips[i]._bg then plate._cpPips[i]._bg:Hide() end
            if plate._cpPips[i]._secretBar then plate._cpPips[i]._secretBar:Hide() end
        end
        EnsureClassPowerBar(plate)
        local bar = plate._cpBar
        local cur = UnitPower("player", 13) or 0  -- Enum.PowerType.Insanity = 13
        local maxI = UnitPowerMax("player", 13) or 100
        if issecretvalue and issecretvalue(maxI) then maxI = 100 end
        if not maxI or maxI <= 0 then maxI = 100 end

        local scaledW = CP_PIP_W * cpScale * 6
        local scaledH = CP_PIP_H * cpScale
        bar:ClearAllPoints()
        bar:SetSize(scaledW, scaledH)
        bar:SetPoint(anchorPoint, anchorFrame, anchorRelPoint,
            cpXOff, yDir * cpYOff)
        bar:SetMinMaxValues(0, maxI)
        bar:SetValue(cur)

        local cpColor = GetClassPipColor(PLAYER_CLASS, "INSANITY_BAR")
        if not GetClassPowerClassColors() then
            local cc = GetClassPowerCustomColor()
            cpColor = { cc.r, cc.g, cc.b }
        end
        bar:SetStatusBarColor(cpColor[1], cpColor[2], cpColor[3], 1)

        bar._bg:SetColorTexture(bgCol.r, bgCol.g, bgCol.b, bgCol.a)
        bar:Show()
        return
    end

    -- Bar-type resource (Hunter Focus for BM/MM): single StatusBar
    if classPowerType == "FOCUS_BAR" then
        for i = 1, #plate._cpPips do
            plate._cpPips[i]:Hide()
            if plate._cpPips[i]._bg then plate._cpPips[i]._bg:Hide() end
            if plate._cpPips[i]._secretBar then plate._cpPips[i]._secretBar:Hide() end
        end
        EnsureClassPowerBar(plate)
        local bar = plate._cpBar
        local cur = UnitPower("player", 2) or 0  -- Enum.PowerType.Focus = 2
        local maxF = UnitPowerMax("player", 2) or 100
        if issecretvalue and issecretvalue(maxF) then maxF = 100 end
        if not maxF or maxF <= 0 then maxF = 100 end

        local scaledW = CP_PIP_W * cpScale * 6
        local scaledH = CP_PIP_H * cpScale
        bar:ClearAllPoints()
        bar:SetSize(scaledW, scaledH)
        bar:SetPoint(anchorPoint, anchorFrame, anchorRelPoint,
            cpXOff, yDir * cpYOff)
        bar:SetMinMaxValues(0, maxF)
        bar:SetValue(cur)

        local cpColor = GetClassPipColor(PLAYER_CLASS, "FOCUS_BAR")
        if not GetClassPowerClassColors() then
            local cc = GetClassPowerCustomColor()
            cpColor = { cc.r, cc.g, cc.b }
        end
        bar:SetStatusBarColor(cpColor[1], cpColor[2], cpColor[3], 1)

        bar._bg:SetColorTexture(bgCol.r, bgCol.g, bgCol.b, bgCol.a)
        bar:Show()
        return
    end

    -- Bar-type resource (Devourer soul fragments): single StatusBar
    if classPowerType == "SOUL_FRAGMENTS_DEVOURER" then
        for i = 1, #plate._cpPips do
            plate._cpPips[i]:Hide()
            if plate._cpPips[i]._bg then plate._cpPips[i]._bg:Hide() end
            if plate._cpPips[i]._secretBar then plate._cpPips[i]._secretBar:Hide() end
        end
        EnsureClassPowerBar(plate)
        local bar = plate._cpBar
        local cur, maxC = 0, 50
        if EllesmereUI and EllesmereUI.GetSoulFragments then
            cur, maxC = EllesmereUI.GetSoulFragments()
            if not maxC or maxC <= 0 then maxC = 50 end
        end

        local scaledW = CP_PIP_W * cpScale * 6
        local scaledH = CP_PIP_H * cpScale
        bar:ClearAllPoints()
        bar:SetSize(scaledW, scaledH)
        bar:SetPoint(anchorPoint, anchorFrame, anchorRelPoint,
            cpXOff, yDir * cpYOff)
        bar:SetMinMaxValues(0, maxC)
        bar:SetValue(cur or 0)

        local cpColor = GetClassPipColor(PLAYER_CLASS)
        if not GetClassPowerClassColors() then
            local cc = GetClassPowerCustomColor()
            cpColor = { cc.r, cc.g, cc.b }
        end
        bar:SetStatusBarColor(cpColor[1], cpColor[2], cpColor[3], 1)

        bar._bg:SetColorTexture(bgCol.r, bgCol.g, bgCol.b, bgCol.a)
        bar:Show()
        return
    end

    -- Hide bar if switching from bar-type to pip-type
    if plate._cpBar then plate._cpBar:Hide() end

    local cur, maxP
    local isSecret = false
    local npEngine = false
    -- 12.2 UNTAGGED [C_Spell.GetSpellCastCount]: there the engine-slot branch below.
    if classPowerType == "SOUL_FRAGMENTS_VENGEANCE" and not IS_122 then
        cur = C_Spell and C_Spell.GetSpellCastCount and C_Spell.GetSpellCastCount(228477) or 0
        maxP = 6
        isSecret = true
    elseif classPowerType == "MAELSTROM_WEAPON" then
        cur, maxP = EllesmereUI.GetMaelstromWeapon()
    elseif classPowerType == "TIP_OF_THE_SPEAR" then
        cur, maxP = EllesmereUI.GetTipOfTheSpear()
    elseif classPowerType == "WHIRLWIND_STACKS" or classPowerType == "SWEEPING_STRIKES"
           or classPowerType == "SOUL_FRAGMENTS_VENGEANCE" then
        -- Soul Fragments keep the rectangle whatever the shape, as their pips do.
        isSecret = classPowerType == "SOUL_FRAGMENTS_VENGEANCE"
        -- Engine-slot display only (the cast-count simulator is retired):
        -- shared geometry below sizes the overlay, the pre-loop handoff
        -- positions it. Shaped/icon pip styles render the rectangle overlay
        -- for these two powers. Until the deferred build lands, Arm queues
        -- it and the row shows empty.
        if _G._EWC and _G._EWC.EngineOn("np", classPowerType) then
            npEngine = true
            cur, maxP = 0, _G._EWC.MaxApps(classPowerType)
        else
            if _G._EWC and ns._WCNP_Arm then ns._WCNP_Arm(classPowerType) end
            for i = 1, #plate._cpPips do
                plate._cpPips[i]:Hide()
                if plate._cpPips[i]._bg then plate._cpPips[i]._bg:Hide() end
            end
            return
        end
    elseif classPowerType == "ICICLES" then
        local count = 0
        if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
            local aura = C_UnitAuras.GetPlayerAuraBySpellID(205473)
            if aura then
                count = aura.applications or aura.charges or 0
                if count > 5 then count = 5 end
            end
        end
        cur, maxP = count, 5
    else
        -- Forever combo points belong to the target, and UnitPower still reports
        -- the previous target's count at the moment PLAYER_TARGET_CHANGED fires
        -- (measured on 1.60.1: up=3 while gcp=0 on the swap), with no later power
        -- event to correct it. Blizzard's own ComboFrame reads GetComboPoints.
        if EllesmereUI.IS_FOREVER == true and classPowerType == Enum.PowerType.ComboPoints
           and GetComboPoints then
            cur = GetComboPoints("player", "target") or 0
        else
            cur = UnitPower("player", classPowerType) or 0
        end
        maxP = UnitPowerMax("player", classPowerType) or classPowerMax
        if maxP <= 0 then maxP = classPowerMax end
        -- Runes: UnitPower doesn't return ready-rune count; iterate cooldowns
        if classPowerType == Enum.PowerType.Runes then
            cur = 0
            for i = 1, maxP do
                local _, _, ready = GetRuneCooldown(i)
                if ready then cur = cur + 1 end
            end
        end
    end
    -- The resource kind alone does not decide this: which values the client
    -- classifies depends on the client, and combo points come back secret on
    -- Forever. The pip fill below compares against cur, which raises on one.
    if not isSecret and issecretvalue and issecretvalue(cur) then isSecret = true end
    if maxP <= 0 then
        for i = 1, #plate._cpPips do
            plate._cpPips[i]:Hide()
            if plate._cpPips[i]._bg then plate._cpPips[i]._bg:Hide() end
        end
        ns.CP_HideEnergyBar(plate)
        return
    end

    -- Lock pip width/height/gap to exact physical pixel multiples in the PLATE'S local coords
    -- (pips are parented to the plate, so its effective scale decides screen pixels). PP.Scale
    -- snaps to UIParent's grid, wrong here: nameplates have their own scale stack.
    local cpShape     = ns.GetClassPowerShape()
    local cpBorderOn  = ns.GetClassPowerBorder()
    local cpBorderCol = ns.GetClassPowerBorderColor()
    -- isSecret (DH Vengeance partial fill) keeps a plain rectangle: its StatusBar
    -- overlay can't follow a shape mask cleanly.
    if isSecret then cpShape = "rectangle" end
    -- Icon shapes (rune/holypower/shard) draw real Blizzard art.
    local iconKind = ns.GetPipIconKind(cpShape)
    local squareShape = ns.CP_SHAPE.SQUARE[cpShape] or (iconKind ~= nil)
    local plateES = plate:GetEffectiveScale()
    local onePx = (plateES and plateES > 0) and (PP.perfect / plateES) or PP.mult or 1
    -- A pixel size or palette change repaints nothing by itself: the watcher's
    -- branch for unrelated power compares these two.
    plate._cpOnePx, plate._cpColorGen = onePx, EllesmereUI._dmGen
    local pipWPx   = math.floor((CP_PIP_W * cpScale) / onePx + 0.5)
    -- Non-rectangle shapes render on a square footprint (1:1).
    local pipHPx   = squareShape and pipWPx or math.floor((CP_PIP_H * cpScale) / onePx + 0.5)
    local pipGapPx = math.floor((ns.GetClassPowerGap() * cpScale) / onePx + 0.5)
    local borderPx = cpBorderOn and (ns.GetClassPowerBorderSize() * onePx) or 0
    local scaledW   = pipWPx   * onePx
    local scaledH   = pipHPx   * onePx
    local scaledGap = pipGapPx * onePx
    local stride = scaledW + scaledGap
    local groupW = maxP * scaledW + (maxP - 1) * scaledGap
    local halfGroup = math.floor((groupW / 2) / onePx + 0.5) * onePx

    local cpColor = CP_DEFAULT_COLOR
    if GetClassPowerClassColors() then
        cpColor = GetClassPipColor(PLAYER_CLASS)
    else
        local cc = GetClassPowerCustomColor()
        cpColor = { cc.r, cc.g, cc.b }
    end

    local emptyCol = ns.GetClassPowerEmptyColor()

    local leftAnchor = yDir == 1 and "BOTTOMLEFT" or "TOPLEFT"

    -- Energy bar: "inner" sits against the health bar and pushes the pips outward.
    local eShown = ns.CP_EnergyBarActive()
    local eInner = eShown and ns.GetClassPowerEnergyAnchor() == "inner"
    local eH = eShown and math.max(1, math.floor(ns.GetClassPowerEnergyHeight() / onePx + 0.5)) * onePx or 0
    local eGap = math.max(scaledGap, onePx)
    if pointX then
        -- Convert the selected point of the whole pip row to its native edge.
        cpXOff = cpXOff + halfGroup - (pointX + 0.5) * groupW
        cpYOff = cpYOff - (pointY + 0.5 * yDir) * scaledH * yDir - (eInner and (eH + eGap) or 0)
    end
    local pipY = yDir * (cpYOff + (eInner and (eH + eGap) or 0))

    -- Engine-owned warrior charge fill: size and anchor the shared overlay
    -- from the same math the pips would use, hand over the resolved color,
    -- park the legacy pips, and stop before any value work.
    if npEngine and ns._WCNP_Attach then
        ns._WCNP_Attach(anchorFrame, anchorRelPoint, leftAnchor,
            cpXOff - halfGroup, yDir * cpYOff, groupW, scaledH, scaledW,
            scaledGap, plateES, cpColor, emptyCol, bgCol, classPowerType)
        for i = 1, #plate._cpPips do
            local pip = plate._cpPips[i]
            pip:Hide()
            if pip._bg then pip._bg:Hide() end
            if pip._secretBar then pip._secretBar:Hide() end
            ns.HidePipDecor(pip)
        end
        if plate._cpBar then plate._cpBar:Hide() end
        return
    end

    for i = 1, #plate._cpPips do
        local pip = plate._cpPips[i]
        if i <= maxP then
            pip:ClearAllPoints()
            pip:SetSize(scaledW, scaledH)
            -- (i-1)*stride is an exact integer multiple of physical pixels, so every pip lands on the same grid.
            local pipLeftX = (i - 1) * stride - halfGroup + cpXOff
            pip:SetPoint(leftAnchor, anchorFrame, anchorRelPoint,
                pipLeftX, pipY)

            -- Background texture behind each pip
            local bg = pip._bg
            if bg then
                bg:ClearAllPoints()
                bg:SetAllPoints(pip)
                -- Reset from any prior icon socket; holy power re-sets these below.
                bg:SetTexture(ns.CP_SHAPE.WHITE)
                bg:SetTexCoord(0, 1, 0, 1)
                bg:SetDesaturated(false)
                bg:SetVertexColor(bgCol.r, bgCol.g, bgCol.b, bgCol.a)
                bg:Show()
            end

            -- Shape mask + optional border (size/anchor final by now). Skipped entirely on the
            -- untouched default (plain rectangle, no border, no prior shape decor) so users who
            -- never enable a shape pay nothing; a pip that ever had a mask/border keeps those
            -- fields so it still routes through ApplyPipShape to clean up when reverted.
            if cpShape ~= "rectangle" or cpBorderOn
               or pip._shapeMask or pip._borderBox then
                ns.ApplyPipShape(plate, pip, cpShape, cpBorderOn, cpBorderCol, borderPx)
            end

            if isSecret then
                if not pip._secretBar then
                    local sb = CreateFrame("StatusBar", nil, plate)
                    sb:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
                    sb:SetFrameLevel(plate:GetFrameLevel() + 5)
                    pip._secretBar = sb
                end
                local sb = pip._secretBar
                sb:ClearAllPoints()
                sb:SetAllPoints(pip)
                sb:SetMinMaxValues(i - 1, i)
                sb:SetValue(cur)
                sb:SetStatusBarColor(cpColor[1], cpColor[2], cpColor[3], 1)
                sb:Show()
                pip:SetTexture(ns.CP_SHAPE.WHITE)
                pip:SetTexCoord(0, 1, 0, 1)
                pip:SetVertexColor(emptyCol.r, emptyCol.g, emptyCol.b, emptyCol.a)
                pip:Show()
            else
                if pip._secretBar then pip._secretBar:Hide() end
                if iconKind == "holypower" then
                    -- Desaturated socket as the background, lit rune on top when filled. Point 5 reuses point 4 mirrored.
                    local n = (i - 1) % 5 + 1
                    local flip = (n == 5)
                    local idx = flip and 4 or n
                    if bg then
                        bg:SetAtlas("nameplates-holypower" .. idx .. "-off")
                        bg:SetDesaturated(true)
                        if flip then bg:SetTexCoord(1, 0, 0, 1) end
                        bg:SetVertexColor(1, 1, 1, bgCol.a)
                        bg:Show()
                    end
                    if i <= cur then
                        pip:SetAtlas("nameplates-holypower" .. idx .. "-on")
                        if flip then pip:SetTexCoord(1, 0, 0, 1) end
                        pip:SetVertexColor(1, 1, 1, 1)
                        pip:Show()
                    else
                        pip:Hide()
                    end
                elseif iconKind then
                    -- Real resource art: the atlas defines the look, no tint.
                    pip:SetAtlas(ns.GetPipIconAtlas(iconKind, i <= cur, i))
                    if (i > cur) and ns.CP_ICON_DIM_EMPTY[iconKind] then
                        pip:SetVertexColor(0.35, 0.35, 0.35, 1)  -- dim single-atlas empties
                    else
                        pip:SetVertexColor(1, 1, 1, 1)
                    end
                    pip:Show()
                else
                    pip:SetTexture(ns.CP_SHAPE.WHITE)
                    pip:SetTexCoord(0, 1, 0, 1)
                    if i <= cur then
                        pip:SetVertexColor(cpColor[1], cpColor[2], cpColor[3], 1)
                    else
                        pip:SetVertexColor(emptyCol.r, emptyCol.g, emptyCol.b, emptyCol.a)
                    end
                    pip:Show()
                end
            end
        else
            pip:Hide()
            if pip._bg then pip._bg:Hide() end
            if pip._secretBar then pip._secretBar:Hide() end
            ns.HidePipDecor(pip)
        end
    end

    if eShown then
        local eW = math.max(1, math.floor(groupW * ns.GetClassPowerEnergyWidth() / onePx + 0.5)) * onePx
        local eHalf = math.floor((eW / 2) / onePx + 0.5) * onePx
        local eEdge = eInner and cpYOff or (cpYOff + scaledH + eGap)
        ns.CP_UpdateEnergyBar(plate, anchorFrame, anchorRelPoint, leftAnchor,
            cpXOff - eHalf + ns.GetClassPowerEnergyXOffset(),
            yDir * eEdge + ns.GetClassPowerEnergyYOffset(), eW, eH, cpColor, bgCol)
    else
        ns.CP_HideEnergyBar(plate)
    end
    -- Top position: the name sits above the stack, so re-place it when the bar comes or goes.
    if (plate._cpEnergyShown or false) ~= eShown then
        plate._cpEnergyShown = eShown
        if cpPos == "top" and plate.RefreshNamePosition then plate:RefreshNamePosition() end
    end
end

local function HideClassPowerOnPlate(plate)
    if not plate or not plate._cpPips then return end
    plate._cpOnePx = nil
    ns.CP_HideEnergyBar(plate)
    for i = 1, #plate._cpPips do
        plate._cpPips[i]:Hide()
        if plate._cpPips[i]._bg then plate._cpPips[i]._bg:Hide() end
        if plate._cpPips[i]._secretBar then plate._cpPips[i]._secretBar:Hide() end
        ns.HidePipDecor(plate._cpPips[i])
    end
    if plate._cpBar then plate._cpBar:Hide() end
    -- Park the engine-slot overlay with the pips (target lost, form-hidden,
    -- watcher teardown all route through here).
    if _G._EWC then _G._EWC.Gate("np") end
end

-- Engine-slot warrior charge overlay on the target plate (see
-- EUI_ResourceBars_WarriorCharges.lua; guarded on _G._EWC so a disabled
-- ResourceBars addon leaves the simulator pips in charge). The proxy is
-- UIParent-parented and ANCHORED onto plate regions: anchor-derived geometry
-- needs no rect reads, so it stays legal in combat where the plate subtree
-- is unmeasurable. Sizes convert plate-local pixels into proxy units via the
-- two effective scales. Everything is change-gated on the proxy's own
-- fields, so the 10 Hz class-power poll pays a handful of compares while
-- nothing moves.

-- Arm: queue the deferred container build with belt colors (the handoff's
-- Recolor stash wins once armed). Runs per poll tick until built: Sync
-- early-outs on queued/built/latched-error, so it stays a few field tests.
ns._WCNP_Arm = function(powerKey)
    local ewc = _G._EWC
    if not ewc then return end
    local o = ns._wcnpOpts
    if not o then
        o = { texPath = "Interface\\Buttons\\WHITE8x8", ori = "HORIZONTAL",
              manualAttach = true, sep = {} }
        ns._wcnpOpts = o
    end
    if GetClassPowerClassColors() then
        local c = GetClassPipColor(PLAYER_CLASS) or CP_DEFAULT_COLOR
        o.r, o.g, o.b = c[1], c[2], c[3]
    else
        local cc = GetClassPowerCustomColor()
        o.r, o.g, o.b = cc.r, cc.g, cc.b
    end
    o.a = 1
    ewc.Sync("np", ewc.GetProxy("np"), powerKey, o)
end

ns._WCNP_Attach = function(anchorFrame, anchorRelPoint, leftAnchor, xOff,
        yOff, groupW, scaledH, cellW, gapW, plateES, cpColor, emptyCol,
        bgCol, powerKey)
    local ewc = _G._EWC
    if not ewc then return end
    local o = ns._wcnpOpts
    if not o then
        ns._WCNP_Arm(powerKey)
        o = ns._wcnpOpts
        if not o then return end
    end
    local p = ewc.GetProxy("np")
    local pES = p:GetEffectiveScale()
    local k = (pES and pES > 0 and plateES) and (plateES / pES) or 1
    local w, h = groupW * k, scaledH * k
    local dirty = not p:IsShown() or p._npPK ~= powerKey
    -- Geometry gate: reposition only when the layout actually moved (anchor
    -- frame swap on cast-bar avoidance, offsets, scale, cap changes).
    if p._npAF ~= anchorFrame or p._npLA ~= leftAnchor
       or p._npRP ~= anchorRelPoint or p._npX ~= xOff or p._npY ~= yOff
       or p._npW ~= w or p._npH ~= h then
        p._npAF, p._npLA, p._npRP = anchorFrame, leftAnchor, anchorRelPoint
        p._npX, p._npY, p._npW, p._npH = xOff, yOff, w, h
        p:SetSize(w, h)
        p:ClearAllPoints()
        -- SetPoint offsets apply in the POSITIONED frame's own scale: convert
        -- the plate-local offsets too.
        p:SetPoint(leftAnchor, anchorFrame, anchorRelPoint, xOff * k, yOff * k)
        dirty = true
    end
    -- Style gate: separator/empty/fill colors from the live settings.
    if p._npSR ~= bgCol.r or p._npSG ~= bgCol.g or p._npSB ~= bgCol.b
       or p._npSA ~= bgCol.a or p._npER ~= emptyCol.r or p._npEG ~= emptyCol.g
       or p._npEB ~= emptyCol.b or p._npEA ~= emptyCol.a
       or p._npCR ~= cpColor[1] or p._npCG ~= cpColor[2] or p._npCB ~= cpColor[3] then
        p._npSR, p._npSG, p._npSB, p._npSA = bgCol.r, bgCol.g, bgCol.b, bgCol.a
        p._npER, p._npEG, p._npEB, p._npEA = emptyCol.r, emptyCol.g, emptyCol.b, emptyCol.a
        p._npCR, p._npCG, p._npCB = cpColor[1], cpColor[2], cpColor[3]
        dirty = true
    end
    if dirty then
        p._npPK = powerKey
        o.r, o.g, o.b, o.a = cpColor[1], cpColor[2], cpColor[3], 1
        local s = o.sep
        s.r, s.g, s.b, s.a = bgCol.r, bgCol.g, bgCol.b, bgCol.a
        s.w = gapW * k
        s.cellW = cellW * k
        s.gap = gapW * k
        s.pad = 0
        s.stretch = nil
        local e = s.empty
        if not e then e = {}; s.empty = e end
        e.r, e.g, e.b, e.a = emptyCol.r, emptyCol.g, emptyCol.b, emptyCol.a
        s.emptyInset = 0
        ewc.Sync("np", p, powerKey, o)
    end
    ewc.Recolor("np", powerKey, cpColor[1], cpColor[2], cpColor[3], 1)
end

-- Return the extra Y offset that elements above the health bar need to clear
-- the class power pips (when pips are on top and visible on this plate).
GetClassPowerTopPush = function(plate)
    if not GetShowClassPower() or not classPowerType then return 0 end
    if ns.GetClassPowerPos() ~= "top" then return 0 end
    if not plate or not plate.unit or not UnitIsUnit(plate.unit, "target") then return 0 end
    if classPowerFormReq and classPowerFormReq ~= EllesmereUI.ShapeshiftFormID() then return 0 end
    local cpScale = ns.GetClassPowerScale()
    local cpYOff = GetNativeClassPowerYOffset()
    -- Square-footprint shapes are taller than the flat rectangle pip.
    local h = ns.CP_SHAPE.SQUARE[ns.GetClassPowerShape()] and CP_PIP_W or CP_PIP_H
    local push = h * cpScale + cpYOff
    if ns.CP_EnergyBarActive() then
        push = push + ns.GetClassPowerEnergyHeight() + math.max(ns.GetClassPowerGap() * cpScale, 1)
        -- past the pips, its Y offset can carry it further up
        if ns.GetClassPowerEnergyAnchor() ~= "inner" then
            push = push + math.max(ns.GetClassPowerEnergyYOffset(), 0)
        end
    end
    return push
end
SetClassPowerTopPush(GetClassPowerTopPush)

-- Find the target plate and update pips
local function RefreshClassPower()
    -- Form check (e.g. Druid combo points only in cat form)
    if classPowerFormReq and EllesmereUI.ShapeshiftFormID() ~= classPowerFormReq then
        -- Only need to hide pips on the target plate (others never have them)
        if ns._cachedTargetPlate then HideClassPowerOnPlate(ns._cachedTargetPlate) end
        return
    end
    -- PERF: only the target plate shows class power; skip iterating all plates
    if ns._cachedTargetPlate and ns._cachedTargetPlate.unit and UnitIsUnit(ns._cachedTargetPlate.unit, "target") then
        EnsureClassPowerPips(ns._cachedTargetPlate)
        UpdateClassPowerOnPlate(ns._cachedTargetPlate)
    end
end

-- Full refresh including repositioning of elements above the health bar.
-- Called on target change and settings change (not on every power tick).
local function RefreshClassPowerFull()
    -- Form check (e.g. Druid combo points only in cat form)
    local formHidden = classPowerFormReq and EllesmereUI.ShapeshiftFormID() ~= classPowerFormReq
    -- PERF: only the target plate shows pips; only it needs reposition for cpPush
    local tp = ns._cachedTargetPlate
    if tp and tp.unit then
        if not formHidden and UnitIsUnit(tp.unit, "target") then
            EnsureClassPowerPips(tp)
            UpdateClassPowerOnPlate(tp)
        else
            HideClassPowerOnPlate(tp)
        end
        tp:RefreshNamePosition()
        tp:UpdateRaidIcon()
    end
end

-- The aura rows take the class power push only when they are anchored (plate attach,
-- target change). A form or spec change moves the push under a kept target: attaching
-- the plate again re-anchors its rows and leaves their unit binding alone.
local function ReanchorTargetAuraRows()
    local tp = ns._cachedTargetPlate
    if not (tp and tp.unit and ns.NPC_AttachPlate) or ns.GetClassPowerPos() ~= "top" then return end
    if ns.NP_GetPlateAuraContainer(tp, "debuffs") or ns.NP_GetPlateAuraContainer(tp, "buffs")
       or ns.NP_GetPlateAuraContainer(tp, "cc") then
        ns.NPC_AttachPlate(tp, tp.unit)
    end
end

-- Forward declarations for mutual recursion on spec change
local DisableClassPowerWatcher
local ApplyClassPowerSetting

-- The energy bar's own events on the running watcher, by the settings as they
-- stand: every energy change while the bar is on, the combat edges while Hide
-- When Full is. Run as the watcher starts and on every settings apply (a
-- profile or override switch flips these with the watcher running); a flip
-- there repaints the target plate. Nothing at all off WoW Forever.
local energyEvents, energyCombatEvents = false, false
local function SyncEnergyEvents(quiet)
    local w = classPowerWatcher
    if not w or type(classPowerType) == "string" then return end
    local on = ns.NP_ENERGY_BAR and ns.GetClassPowerEnergyBar() == true
    local full = on and ns.GetClassPowerEnergyHideFull() == true
    if on == energyEvents and full == energyCombatEvents then return end
    if on ~= energyEvents then
        energyEvents = on
        if on then
            w:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
        else
            w:UnregisterEvent("UNIT_POWER_FREQUENT")
        end
    end
    if full ~= energyCombatEvents then
        energyCombatEvents = full
        if full then
            -- The watcher starts at login, where a fight in progress may not have
            -- its lockdown back yet.
            energyInCombat = (InCombatLockdown() or UnitAffectingCombat("player")) and true or false
            w:RegisterEvent("PLAYER_REGEN_DISABLED")
            w:RegisterEvent("PLAYER_REGEN_ENABLED")
        else
            energyInCombat = false
            w:UnregisterEvent("PLAYER_REGEN_DISABLED")
            w:UnregisterEvent("PLAYER_REGEN_ENABLED")
        end
    end
    if not quiet then RefreshClassPowerFull() end
end

-- Enable/disable the class power watcher
local function EnableClassPowerWatcher()
    if classPowerWatcher then return end  -- already active
    local info = CLASS_POWER_MAP[PLAYER_CLASS]
    -- Vanilla content has no specializations, so the spec-keyed entries above never
    -- resolve on Forever, and the flat ones name resources that client does not
    -- have. This is the whole set that exists there.
    if EllesmereUI.IS_FOREVER == true then
        info = (PLAYER_CLASS == "ROGUE" or PLAYER_CLASS == "DRUID")
            and { Enum.PowerType.ComboPoints, 5 } or nil
    end
    if not info then return end  -- class has no trackable resource

    -- Resolve spec-specific entries: if info has numeric specID keys, look up current spec
    if info[1] == nil then
        local spec = C_SpecializationInfo and C_SpecializationInfo.GetSpecialization()
        local specID = spec and C_SpecializationInfo.GetSpecializationInfo(spec)
        info = specID and info[specID]
        if not info then return end  -- current spec has no trackable resource
    end

    classPowerType = info[1]
    SetClassPowerType(classPowerType)
    classPowerMax = info[2]
    -- Druid Resto: cat form required. Feral always shows. On Forever there are no
    -- specs to tell them apart and combo points are cat-only for every druid.
    if EllesmereUI.IS_FOREVER == true then
        classPowerFormReq = (PLAYER_CLASS == "DRUID") and (DRUID_CAT_FORM or 1) or nil
    else
        local specIdx = C_SpecializationInfo and C_SpecializationInfo.GetSpecialization()
        local isResto = (PLAYER_CLASS == "DRUID" and specIdx == 4)
        classPowerFormReq = isResto and (DRUID_CAT_FORM or 1) or nil
    end
    -- Every spec change and setting toggle runs Disable + Enable: the one frame is
    -- reused, since WoW never frees a frame.
    classPowerWatcherFrame = classPowerWatcherFrame or CreateFrame("Frame")
    classPowerWatcher = classPowerWatcherFrame
    classPowerWatcher:Show()  -- Disable hides it; OnUpdate needs it shown

    -- String-type resources (custom-tracked): use OnUpdate poll + events
    if type(classPowerType) == "string" then
        local elapsed = 0
        classPowerWatcher:SetScript("OnUpdate", function(_, dt)
            elapsed = elapsed + dt
            if elapsed < 0.1 then return end
            elapsed = 0
            RefreshClassPower()
        end)
        classPowerWatcher:RegisterUnitEvent("UNIT_AURA", "player")
        classPowerWatcher:RegisterEvent("PLAYER_TARGET_CHANGED")
        classPowerWatcher:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
        -- Manual tracker events (Whirlwind, Bladestorm/Unhinged)
        -- so tracking works even without EllesmereUIResourceBars loaded.
        classPowerWatcher:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        classPowerWatcher:RegisterEvent("PLAYER_DEAD")
        classPowerWatcher:RegisterEvent("PLAYER_ALIVE")
        classPowerWatcher:RegisterEvent("PLAYER_REGEN_ENABLED")
        -- Stagger max is based on player health, so track health changes too
        if classPowerType == "BREWMASTER_STAGGER" then
            classPowerWatcher:RegisterUnitEvent("UNIT_HEALTH", "player")
            classPowerWatcher:RegisterUnitEvent("UNIT_MAXHEALTH", "player")
        end
        classPowerWatcher:SetScript("OnEvent", function(_, event, ...)
            if event == "PLAYER_SPECIALIZATION_CHANGED" then
                -- The event carries a unit and is delivered for GROUP MEMBERS too, so
                -- without this filter a raid full of spec swaps rebuilds the watcher
                -- (and every pip on the personal plate) over and over for nothing.
                local specUnit = ...
                if specUnit ~= "player" then return end
                -- Spec changed: tear down and rebuild (spec may no longer have this resource)
                DisableClassPowerWatcher()
                ApplyClassPowerSetting()
            elseif event == "PLAYER_TARGET_CHANGED" then
                RefreshClassPowerFull()
            elseif event == "PLAYER_REGEN_ENABLED" then
                RefreshClassPower()
            else
                RefreshClassPower()
            end
        end)
    else
        classPowerWatcher:RegisterUnitEvent("UNIT_POWER_UPDATE", "player")
        classPowerWatcher:RegisterUnitEvent("UNIT_MAXPOWER", "player")
        classPowerWatcher:RegisterEvent("PLAYER_TARGET_CHANGED")
        classPowerWatcher:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
        if classPowerFormReq then
            classPowerWatcher:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
            -- The Forever form read and the energy bar follow the power type, which
            -- may still be the old one at the form event.
            classPowerWatcher:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
        end
        -- WoW Forever: combo points moving to a new target keep their count, so no
        -- power event fires; the light refresh below repaints the target plate.
        if EllesmereUI.IS_FOREVER == true and classPowerType == Enum.PowerType.ComboPoints then
            classPowerWatcher:RegisterEvent("COMBO_TARGET_CHANGED")
        end
        -- Runes need their own event for per-rune cooldown changes
        if classPowerType == Enum.PowerType.Runes then
            classPowerWatcher:RegisterEvent("RUNE_POWER_UPDATE")
        end
        -- the energy bar's events, and the combat state its first paint reads
        SyncEnergyEvents(true)
        local shownToken = CLASS_POWER_TOKEN[classPowerType]
        classPowerWatcher:SetScript("OnEvent", function(_, event, unit, powerToken)
            if event == "PLAYER_SPECIALIZATION_CHANGED" then
                -- Group members' spec events land here too; see the filter note in the
                -- string-resource branch above.
                if unit ~= "player" then return end
                DisableClassPowerWatcher()
                ApplyClassPowerSetting()
                ReanchorTargetAuraRows()
            elseif event == "PLAYER_TARGET_CHANGED" then
                RefreshClassPowerFull()
            elseif event == "UPDATE_SHAPESHIFT_FORM" or event == "UNIT_DISPLAYPOWER" then
                RefreshClassPowerFull()
                ReanchorTargetAuraRows()
            elseif event == "UNIT_POWER_FREQUENT" then
                if issecretvalue(powerToken) or powerToken == "ENERGY" then
                    ns.CP_RefreshEnergyValue()
                end
            elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
                -- registered here only for Hide When Full (SyncEnergyEvents)
                energyInCombat = event == "PLAYER_REGEN_DISABLED"
                ns.CP_RefreshEnergyValue()
            elseif event == "UNIT_POWER_UPDATE" and shownToken and not issecretvalue(powerToken)
                and powerToken and powerToken ~= shownToken
                and not (energyEvents and powerToken == "ENERGY") then
                -- A power neither the pips nor the energy bar show. Repaint only if the
                -- pips are out of date: the plate's scale moved after they were fitted to
                -- whole pixels (grow-in, Target / Cast Scale), or the palette changed.
                local tp = ns._cachedTargetPlate
                if tp and tp._cpOnePx and (tp._cpColorGen ~= EllesmereUI._dmGen
                    or tp._cpOnePx ~= PP.perfect / tp:GetEffectiveScale()) then
                    RefreshClassPower()
                end
            else
                RefreshClassPower()
            end
        end)
    end
    RefreshClassPowerFull()
end

DisableClassPowerWatcher = function()
    if not classPowerWatcher then return end
    classPowerWatcher:UnregisterAllEvents()
    classPowerWatcher:SetScript("OnEvent", nil)
    classPowerWatcher:SetScript("OnUpdate", nil)
    classPowerWatcher:Hide()
    classPowerWatcher = nil
    classPowerType = nil
    SetClassPowerType(nil)
    classPowerFormReq = nil
    energyEvents, energyCombatEvents, energyInCombat = false, false, false
    -- PERF: only target plate had pips; only it needs cleanup
    local tp = ns._cachedTargetPlate
    if tp then
        HideClassPowerOnPlate(tp)
        if tp.unit then
            tp:RefreshNamePosition()
            tp:UpdateRaidIcon()
        end
    end
end

-- Called at startup and when the setting changes
ApplyClassPowerSetting = function()
    if GetShowClassPower() then
        EnableClassPowerWatcher()
        SyncEnergyEvents()
    else
        DisableClassPowerWatcher()
    end
end
ns.ApplyClassPowerSetting = ApplyClassPowerSetting
ns.NP_UpdateClassPowerOnPlate = UpdateClassPowerOnPlate
ns.RefreshClassPower = RefreshClassPowerFull
local function DarkenColor(r, g, b, factor)
    factor = factor or 0.60
    return r * factor, g * factor, b * factor
end
-- Out-of-combat darkening, gated by "Modify Out of Combat". On (default): enemies
-- confirmed in combat (clean boolean) keep full color, out-of-combat/secret states darken --
-- or, with "Change Color", take the flat Out of Combat Color rather than dimming.
local function MaybeDarken(r, g, b, inCombat)
    local on = (p and p.darkenEnemiesOOC)
    if on == nil then on = defaults.darkenEnemiesOOC end
    if not on then return r, g, b end
    if type(inCombat) == "boolean" and inCombat then return r, g, b end
    local recolor = (p and p.darkenOOCRecolor)
    if recolor == nil then recolor = defaults.darkenOOCRecolor end
    if recolor then
        local c = (p and p.darkenOOCColor) or defaults.darkenOOCColor
        return c.r, c.g, c.b
    end
    return DarkenColor(r, g, b)
end

I.ApplyClassPowerSetting, I.EnsureClassPowerPips = ApplyClassPowerSetting, EnsureClassPowerPips
I.GetClassPowerTopPush, I.HideClassPowerOnPlate = GetClassPowerTopPush, HideClassPowerOnPlate
I.MaybeDarken, I.UpdateClassPowerOnPlate = MaybeDarken, UpdateClassPowerOnPlate
I.broken = false
