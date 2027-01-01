if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI Action Bars - Spell Flyout Reskin
--  Reskins Blizzard's native SpellFlyout buttons to match the parent bar's
--  shape, borders, and zoom. Purely visual -- no secure state is touched.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...

local SHAPE_MASKS              = ns.SHAPE_MASKS
local SHAPE_BORDERS            = ns.SHAPE_BORDERS
local SHAPE_ZOOM_DEFAULTS      = ns.SHAPE_ZOOM_DEFAULTS
local SHAPE_ICON_EXPAND        = ns.SHAPE_ICON_EXPAND
local SHAPE_ICON_EXPAND_OFFSETS = ns.SHAPE_ICON_EXPAND_OFFSETS
local SHAPE_INSETS             = ns.SHAPE_INSETS
local ResolveBorderThickness   = ns.ResolveBorderThickness
local EAB                      = ns.EAB
local EFD                      = ns.EFD

-------------------------------------------------------------------------------
--  SkinBlizzardFlyoutButton
--  Apply shape/border/zoom to a single SpellFlyout button.
-------------------------------------------------------------------------------
-- The bar's Corner Radius on a flyout button (radius nil: square): its
-- solid strips drawn round with the icon and swipe inside them
-- (EllesmereUI.RoundAuraCorners; our mask and textures, the button's state in
-- EFD). The same buttons serve every bar's flyout, so each show sets the
-- caller's radius or takes a previous one off. reswipe: the caller has just
-- written the cooldown's square swipe.
local function RoundFlyoutButton(btn, fd, radius, reswipe)
    local st = fd.auraRound
    if not radius and not (st and st.on) then return end
    local cd = btn.cooldown
    if cd and cd:IsForbidden() then cd = nil end
    -- The template's own cooldown inset, read once before any rounding moved
    -- it: taking the rounding off puts the cooldown back there, not over the
    -- whole button (false: not an even inset from the button, the rect then).
    if cd and fd.cdInset == nil and not (st and st.on) then
        local p, rel, rp, x, y = cd:GetPoint(1)
        fd.cdInset = (p == "TOPLEFT" and rp == "TOPLEFT" and rel == btn and type(x) == "number"
            and type(y) == "number" and x >= 0 and x == -y) and x or false
    end
    local was = st and st.on and st.swipeStart
    local w, h = btn:GetSize()
    st = EllesmereUI.RoundAuraCorners(btn, fd, btn.icon or btn.Icon, cd, btn, radius or 0, w, h, "solid")
    if not st then return end
    st.swipeInset = fd.cdInset or nil
    -- A later flat or gradient write on the strips reaches the ring.
    EllesmereUI.TrackRoundedBorderColor(st, btn)
    if reswipe and cd and was == st.swipeStart then EllesmereUI.ApplyRoundedIconSwipe(cd, st) end
end

-- gs: the bar's settings while its Border Gradient is on (nil: flat).
-- radius: the bar's Corner Radius (ns.AB_RoundRadius; nil = square).
-- s: the bar's settings (Adjust Crop).
local function SkinBlizzardFlyoutButton(btn, shape, zoom, brdOn, cr, cg, cb, ca, sbR, sbG, sbB, sbA, brdSz, gs, radius, s)
    -- Strip default Blizzard art (one-time)
    local fd = EFD(btn)
    if not fd.blizzStripped then
        fd.blizzStripped = true
        local nt = btn.NormalTexture or btn:GetNormalTexture()
        if nt then nt:SetAlpha(0) end
        if btn.IconMask and EllesmereUI and EllesmereUI._hiddenParent then
            btn.IconMask:SetParent(EllesmereUI._hiddenParent)
        end
    end

    local icon = btn.icon or btn.Icon
    if not icon then return end

    if shape ~= "none" and shape ~= "cropped" and SHAPE_MASKS and SHAPE_MASKS[shape] then
        local maskTex = SHAPE_MASKS[shape]
        -- A custom shape never rounds: off first, before the shape's mask and swipe.
        RoundFlyoutButton(btn, fd, nil)
        if not fd.shapeMask then
            fd.shapeMask = btn:CreateMaskTexture()
        end
        local mask = fd.shapeMask
        mask:SetTexture(maskTex, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:ClearAllPoints()
        if brdSz and brdSz >= 1 then
            local PP = EllesmereUI and EllesmereUI.PP
            if PP then
                PP.Point(mask, "TOPLEFT", btn, "TOPLEFT", 1, -1)
                PP.Point(mask, "BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
            else
                mask:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
                mask:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
            end
        else
            mask:SetAllPoints(btn)
        end
        mask:Show()
        pcall(icon.RemoveMaskTexture, icon, mask)
        icon:AddMaskTexture(mask)

        -- Expand icon for shape inset
        local shapeOffset = SHAPE_ICON_EXPAND_OFFSETS and SHAPE_ICON_EXPAND_OFFSETS[shape] or 0
        local shapeDefault = (SHAPE_ZOOM_DEFAULTS and SHAPE_ZOOM_DEFAULTS[shape] or 6.0) / 100
        local iconExp = (SHAPE_ICON_EXPAND or 0) + shapeOffset + ((zoom or 0) - shapeDefault) * 200
        if iconExp < 0 then iconExp = 0 end
        local halfIE = iconExp / 2
        local PP = EllesmereUI and EllesmereUI.PP
        if PP then
            icon:ClearAllPoints()
            PP.Point(icon, "TOPLEFT", btn, "TOPLEFT", -halfIE, halfIE)
            PP.Point(icon, "BOTTOMRIGHT", btn, "BOTTOMRIGHT", halfIE, -halfIE)
        end

        -- Shape texcoord expand
        local insetPx = SHAPE_INSETS and SHAPE_INSETS[shape] or 17
        local visRatio = (128 - 2 * insetPx) / 128
        local expand = ((1 / visRatio) - 1) * 0.5
        icon:SetTexCoord(-expand, 1 + expand, -expand, 1 + expand)

        -- Mask cooldown
        if btn.cooldown and not btn.cooldown:IsForbidden() then
            pcall(btn.cooldown.RemoveMaskTexture, btn.cooldown, mask)
            pcall(btn.cooldown.AddMaskTexture, btn.cooldown, mask)
            if btn.cooldown.SetSwipeTexture then
                pcall(btn.cooldown.SetSwipeTexture, btn.cooldown, maskTex)
            end
            if btn.cooldown.SetUseCircularEdge then
                pcall(btn.cooldown.SetUseCircularEdge, btn.cooldown, true)
            end
        end

        -- Shape border
        if not fd.shapeBorder then
            fd.shapeBorder = btn:CreateTexture(nil, "OVERLAY", nil, 6)
        end
        local borderTex = fd.shapeBorder
        pcall(borderTex.RemoveMaskTexture, borderTex, mask)
        borderTex:ClearAllPoints()
        borderTex:SetAllPoints(btn)
        if brdOn and SHAPE_BORDERS and SHAPE_BORDERS[shape] then
            borderTex:SetTexture(SHAPE_BORDERS[shape])
            borderTex:SetVertexColor(sbR, sbG, sbB, sbA)
            borderTex:Show()
        else
            borderTex:Hide()
        end

        if fd.borders and EllesmereUI and EllesmereUI.PP then
            EllesmereUI.PP.HideBorder(btn)
        end
    else
        -- Square / cropped / none
        if fd.shapeMask then
            pcall(icon.RemoveMaskTexture, icon, fd.shapeMask)
            if btn.cooldown and not btn.cooldown:IsForbidden() then
                pcall(btn.cooldown.RemoveMaskTexture, btn.cooldown, fd.shapeMask)
                pcall(btn.cooldown.SetSwipeTexture, btn.cooldown, "")
            end
            fd.shapeMask:Hide()
        end
        if fd.shapeBorder then fd.shapeBorder:Hide() end

        icon:ClearAllPoints()
        icon:SetAllPoints(btn)
        if shape == "cropped" then
            -- The bar's Adjust Crop (80% tall unset): the top and bottom are cut,
            -- the art keeps its proportions.
            icon:SetTexCoord(ns.AB_CropTexCoords(zoom, s))
        elseif zoom and zoom > 0 then
            icon:SetTexCoord(zoom, 1 - zoom, zoom, 1 - zoom)
        else
            icon:SetTexCoord(0, 1, 0, 1)
        end

        local PP = EllesmereUI and EllesmereUI.PP
        if PP then
            if brdOn then
                if not fd.borders then
                    PP.CreateBorder(btn, 0, 0, 0, 1, 1, "OVERLAY", -1)
                    fd.borders = PP.GetBorders(btn)
                end
                PP.UpdateBorder(btn, brdSz, cr, cg, cb, ca)
                PP.ShowBorder(btn)
                -- The bar's Corner Radius over the strips (before the gradient,
                -- whose paint reaches the rounded ring).
                RoundFlyoutButton(btn, fd, radius, true)
                -- The bar's Border Gradient on these solid strips.
                if gs then ns.AB_PaintBorderGradient(btn, gs, true) end
            elseif fd.borders then
                PP.HideBorder(btn)
            end
        end
        if not brdOn then RoundFlyoutButton(btn, fd, nil) end
    end
end

-------------------------------------------------------------------------------
--  OnBlizzardFlyoutShow
--  Fired via HookScript on SpellFlyout. Reads the parent button's bar
--  settings and applies styling to every visible flyout button.
-------------------------------------------------------------------------------
local function OnBlizzardFlyoutShow(flyout)
    local caller = flyout:GetParent()
    if not caller then return end

    local barKey = EFD(caller).barKey
    if not barKey then return end

    local prof = EAB and EAB.db and EAB.db.profile
    if not prof then return end
    local s = prof.bars and prof.bars[barKey]
    if not s then return end

    local shape = s.buttonShape or "none"
    local zoom = ((s.iconZoom or prof.iconZoom or 5.5)) / 100
    local brdSz, brdPx = ResolveBorderThickness(s)
    local brdOn = brdSz > 0
    -- The flyout border is always solid strips: the bar's exact size flows only
    -- when the bar itself is solid (a textured bar's exact size is its edge art).
    if brdPx and (s.borderTexture or "solid") == "solid" then brdSz = brdPx end
    local brdColor = s.borderColor or { r = 0, g = 0, b = 0, a = 1 }
    local cr, cg, cb, ca = brdColor.r, brdColor.g, brdColor.b, brdColor.a or 1
    if s.borderClassColor then
        local _, ct = UnitClass("player")
        if ct then
            local cc = EllesmereUI.GetOwnClassColor(ct)
            if cc then cr, cg, cb = cc.r, cc.g, cc.b end
        end
    end
    local shapeBrdColor = s.shapeBorderColor or brdColor
    local sbR, sbG, sbB, sbA = shapeBrdColor.r, shapeBrdColor.g, shapeBrdColor.b, shapeBrdColor.a or 1
    if s.borderClassColor then
        local _, ct = UnitClass("player")
        if ct then
            local cc = EllesmereUI.GetOwnClassColor(ct)
            if cc then sbR, sbG, sbB = cc.r, cc.g, cc.b end
        end
    end

    -- Hide Blizzard's flyout background art (re-applied every show,
    -- Blizzard resets these textures each time the flyout opens)
    if flyout.Background then
        if flyout.Background.End then flyout.Background.End:SetAlpha(0) end
        if flyout.Background.Start then flyout.Background.Start:SetAlpha(0) end
        if flyout.Background.HorizontalMiddle then flyout.Background.HorizontalMiddle:SetAlpha(0) end
        if flyout.Background.VerticalMiddle then flyout.Background.VerticalMiddle:SetAlpha(0) end
        -- 12.2 CHANGE [flyout Background.BorderArt]: 12.2 draws the background as one
        -- frame texture instead of the pieces above.
        if EllesmereUI.IS_122 == true and flyout.Background.BorderArt then flyout.Background.BorderArt:SetAlpha(0) end
    end

    -- Skin each visible button. Classic WoW UI: the vanilla ring at the
    -- flyout button's own size in place of the EUI shape/border skin, painted
    -- once per button (its size never changes; the paint stamps classicArt
    -- in the button's record).
    local classic = ns.AB_Style() == "classic"
    local gs = s.borderGradientEnabled and s or nil
    local radius = ns.AB_RoundRadius(s)
    local children = { flyout:GetChildren() }
    for i = 1, #children do
        local child = children[i]
        if child and child:IsShown() and child.icon then
            if classic then
                if not ns.EFD(child).classicArt then ns.AB_PaintClassicButton(child) end
            else
                SkinBlizzardFlyoutButton(child, shape, zoom, brdOn, cr, cg, cb, ca, sbR, sbG, sbB, sbA, brdSz, gs, radius, s)
            end
        end
    end
end

-------------------------------------------------------------------------------
--  Hook Installation (at login, with PLAYER_ENTERING_WORLD as the retry when
--  SpellFlyout is not there yet).
-------------------------------------------------------------------------------
local function InstallBlizzFlyoutHook()
    local sf = _G.SpellFlyout
    if not sf or not EFD then return false end
    if EFD(sf).hooked then return true end
    EFD(sf).hooked = true
    sf:HookScript("OnShow", OnBlizzardFlyoutShow)
    return true
end
do
    -- Shell from the main file's pool: born at ActionBars' file scope so the
    -- handler work bills this addon (see the pool note there).
    local hookFrame = ns.TakeShell()
    hookFrame:RegisterEvent("PLAYER_LOGIN")
    hookFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    hookFrame:SetScript("OnEvent", function(self)
        if InstallBlizzFlyoutHook() then
            self:UnregisterAllEvents()
            self:SetScript("OnEvent", nil)
        end
    end)
end

-------------------------------------------------------------------------------
--  EABFlyout API (thin wrapper over Blizzard's SpellFlyout)
--  The main file calls IsVisible/IsMouseOver/GetFrame for mouseover-fade
--  logic (keep bar visible while flyout is open). RegisterButton is now
--  a no-op since Blizzard handles flyout dispatch natively.
-------------------------------------------------------------------------------
local EABFlyout = {}

function EABFlyout:RegisterButton() end

function EABFlyout:IsVisible()
    local sf = _G.SpellFlyout
    return sf and sf:IsVisible()
end

function EABFlyout:IsMouseOver(...)
    local sf = _G.SpellFlyout
    return sf and sf:IsMouseOver(...)
end

function EABFlyout:GetFrame()
    return _G.SpellFlyout
end

function EABFlyout:GetParent()
    local sf = _G.SpellFlyout
    return sf and sf:GetParent()
end

ns.EABFlyout = EABFlyout
