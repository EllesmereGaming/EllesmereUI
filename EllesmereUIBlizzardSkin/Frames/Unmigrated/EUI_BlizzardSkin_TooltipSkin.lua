if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_BlizzardSkin_TooltipSkin.lua
--
--  The game tooltip in the EllesmereUI style, with static popups, context
--  menus, the resurrect glow and the LFG queue popup.
--  Reads EUI_BlizzardSkin_Core.lua through ns._internals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._internals
-- EUI_BlizzardSkin_Core.lua or an earlier EUI_BlizzardSkin_*.lua file
-- failed to load.
if not I or I.last ~= "main" then return end

local FFD, GetFFD = I.FFD, I.GetFFD

-------------------------------------------------------------------------------
--  Tooltip / Context Menu / Static Popup Skinning
--  Restyles GameTooltip et al in EUI dark style; visual-only (alpha, backdrop color,
--  font). NEVER Hide/Show/SetParent Blizzard frames; hooks are hooksecurefunc post-hooks only.
-------------------------------------------------------------------------------
;(function()
    local _ttSkinned = {}
    local _isSecret = issecretvalue
    local _PP  -- resolved lazily
    local _select = select
    local _GameTooltip = GameTooltip
    local _RAID_CC = RAID_CLASS_COLORS
    local _nameL1 = nil  -- cached ref to GameTooltipTextLeft1

    local function _enabled()
        return not EllesmereUIDB or EllesmereUIDB.customTooltips ~= false
    end
    -- Popups + context menus reskin. customTooltips governs ONLY the game tooltip; reskinPopupsMenus
    -- is seeded from it once at login then independent. BLIZZARD WINDOW RESKINS (queue popup, game menu, group finder, great vault) are independent of BOTH masters
    -- (the game menu is a window skin: its Pause Menu card, EllesmereUI.GameMenuWindowStyle).
    local function _pmEnabled()
        return not EllesmereUIDB or EllesmereUIDB.reskinPopupsMenus ~= false
    end

    -- IsForbidden() reports only EXPLICIT marking. A forbidden LAYOUT aspect inherited from
    -- the frame a tooltip or menu is anchored to (Blizzard UI widget owners hand one to the
    -- tooltip they own, on hover) restricts every call on it and on everything anchored
    -- below it without ever setting that flag, so the only legal probe is a pcall'd read.
    -- Skip the pass instead of raising inside a Blizzard OnShow; the last-good skin stands and the next apply, off that anchor, runs normally.
    local function _ttUsable(tt)
        local ok, w = pcall(tt.GetWidth, tt)
        if not ok then return false end
        if _isSecret and _isSecret(w) then return false end
        return true
    end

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
        -- Read the level up front: it is the first widget call this makes, so it doubles as the restriction probe (see _ttUsable).
        local okLvl, ownerLevel = pcall(owner.GetFrameLevel, owner)
        if not okLvl then return end
        local db, size, key, color, alpha = _resolveConfiguredBorder(prefix, legacySize, colorOverride)
        alpha = opacityOverride or alpha
        local data = GetFFD(owner)
        if not data.configBorder then
            data.configBorder = CreateFrame("Frame", nil, owner, "BackdropTemplate")
            data.configBorder:SetAllPoints(owner)
            data.configBorder:EnableMouse(false)
            if not _PP then _PP = EllesmereUI.PP end
            if _PP and _PP.HideBorder then _PP.HideBorder(owner) end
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

    -- Element & Text Color mode. "native" = surfaces keep original coloring. UNSET resolves to native unless the user had the legacy Accent Colored Elements toggle on, so old choices carry forward with no migration write and a fresh install sees no change.
    local function _elementColorMode()
        local db = EllesmereUIDB or {}
        local mode = db.popupMenuButtonTextColorMode
        if mode == nil then
            mode = db.accentReskinElements and "accent" or "native"
        end
        return mode
    end
    EllesmereUI._getPopupMenuElementMode = _elementColorMode

    local function _getElementColor()
        local db = EllesmereUIDB or {}
        local mode = _elementColorMode()
        if mode == "custom" then
            local c = db.popupMenuButtonTextColor or { r=1, g=1, b=1 }
            return c.r, c.g, c.b
        elseif mode == "class" then
            local _, class = UnitClass("player")
            local c = class and RAID_CLASS_COLORS[class]
            if c then return c.r, c.g, c.b end
        end
        -- accent AND native both land here; callers gate on the mode first.
        local c = EllesmereUI.ELLESMERE_GREEN or { r=.27, g=.86, b=.49 }
        return c.r, c.g, c.b
    end
    EllesmereUI._getPopupMenuButtonTextColor = _getElementColor

    -- Rounded corners for a solid border: a rounded outline in the configured
    -- color and width on our own pixel layer, our bg masked to the same shape
    -- (state in FFD, nothing on the tooltip). A textured style keeps its square
    -- art. Returns true while the rounded outline stands in for the configured
    -- border.
    local function _ttRefit(layer)
        local o = FFD[layer] and FFD[layer].outline
        if o then o:Fit() end
    end

    -- The tooltip's Corner Radius, a view over tooltipRoundedCorners: unset
    -- (or true) reads as the outline's own default radius (the one
    -- EllesmereUI.MakeRoundedBorder draws without a radius), false as 0
    -- (square), a number as that radius (whole, at most the rounded art's
    -- largest).
    local TT_DEFAULT_RADIUS = 4
    local function _ttRadius(db)
        local v = db.tooltipRoundedCorners
        if v == false then return 0 end
        if type(v) == "number" then
            v = math.floor(v + 0.5)
            if v < 0 then return 0 end
            return math.min(v, EllesmereUI.ROUNDED_MAX_RADIUS)
        end
        return TT_DEFAULT_RADIUS
    end
    EllesmereUI._tooltipCornerRadius = function() return _ttRadius(EllesmereUIDB or {}) end
    -- The write of the view: the default radius goes back to unset, 0 to false.
    EllesmereUI._setTooltipCornerRadius = function(v)
        if not EllesmereUIDB then return end
        v = tonumber(v) or 0
        if v == TT_DEFAULT_RADIUS then
            EllesmereUIDB.tooltipRoundedCorners = nil
        elseif v <= 0 then
            EllesmereUIDB.tooltipRoundedCorners = false
        else
            EllesmereUIDB.tooltipRoundedCorners = v
        end
    end

    local function _ttRound(tt, legacySize)
        local db = EllesmereUIDB or {}
        local o = FFD[tt] and FFD[tt].round
        local radius = _ttRadius(db)
        local on = radius > 0
            and (db.tooltipBorderTexture or "solid") == "solid"
        local size, color, alpha, w
        if on then
            local _
            _, size, _, color, alpha = _resolveConfiguredBorder("tooltip", legacySize)
            -- The solid line's width in whole pixels, as the square border draws it.
            w = size > 0 and (EllesmereUI.BorderPx(db.tooltipBorderThicknessPx, size, "solid") or size) or 1
            w = math.max(1, math.floor(w + 0.5))
            -- The radius needs w + 1 and the art stops at ROUNDED_MAX_RADIUS:
            -- a wider line keeps the square border.
            on = w < EllesmereUI.ROUNDED_MAX_RADIUS
        end
        if not on then
            if o then o:SetShown(false) end
            return false
        end
        local fitted = not o or o.width ~= w
        if o then
            -- A new radius reshapes the same outline at its next fit.
            o.radius = radius
            o:SetWidth(w)
        else
            local data = GetFFD(tt)
            o = EllesmereUI.MakeRoundedBorder(tt, 1, 1, 1, 1, data.bg, radius, nil, w)
            GetFFD(o._frame).outline = o
            -- The tooltip grows with its lines while shown (no OnShow then).
            o._frame:SetScript("OnSizeChanged", _ttRefit)
            data.round = o
        end
        -- Show Behind, as _applyConfiguredBorder places the square border.
        local lvl = tt:GetFrameLevel()
        o._frame:SetFrameLevel(db.tooltipBorderBehind and math.max(0, lvl - 1) or (lvl + 4))
        o:SetColor(color.r, color.g, color.b, size > 0 and alpha or 0)
        o:SetShown(true)
        -- MakeRoundedBorder and SetWidth have just fitted a new shape.
        if not fitted then o:Fit() end
        return true
    end

    -- The health strip's side inset: clear of the rounded corners while the
    -- outline shows (the bar is Blizzard's, so it moves in instead of taking a
    -- mask), 1 on the square border. _sbInset: the live bar's, nil until the
    -- reskin has anchored it.
    local function _ttStripInset(tt)
        local o = FFD[tt] and FFD[tt].round
        if not o or o.off then return 1 end
        return o.br or o.radius
    end
    local _sbInset
local CLOSE_ICON = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png"

    local function _ttSkinCloseButton(btn)
        if not btn or btn:IsForbidden() then return end
        local d = GetFFD(btn)
        if not d.closeSkinned then
            d.closeSkinned = true
            for i = 1, _select("#", btn:GetRegions()) do
                local r = _select(i, btn:GetRegions())
                if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned then
                    r:SetAlpha(0)
                end
            end
            for _, fn in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture" }) do
                local getter = btn[fn]
                local tex = type(getter) == "function" and getter(btn)
                if tex and tex.SetAlpha then
                    tex:SetAlpha(0)
                end
            end
            local tex = btn:CreateTexture(nil, "OVERLAY", nil, 7)
            tex:SetTexture(CLOSE_ICON)
            tex:SetSize(12, 12)
            tex:SetPoint("CENTER", btn, "CENTER", 0, 0)
            tex:SetVertexColor(0.85, 0.85, 0.85, 1)
            GetFFD(tex).owned = true
            d.closeIcon = tex

            btn:HookScript("OnEnter", function()
                if d.closeIcon then d.closeIcon:SetVertexColor(1, 1, 1, 1) end
            end)
            btn:HookScript("OnLeave", function()
                if d.closeIcon then d.closeIcon:SetVertexColor(0.85, 0.85, 0.85, 1) end
            end)
        end
    end
        
    local function _ttSkin(tt, _, isEmbedded)
        if not tt or tt:IsForbidden() or not _enabled() then return end
        -- Embedded tooltips (EmbeddedItemTooltip, reward block inside a world-quest tooltip) render INSIDE a parent; skip bg/border to avoid a nested-tooltip look.
        if isEmbedded or tt.IsEmbedded then return end
        if not _ttUsable(tt) then return end
        if not _PP then _PP = EllesmereUI and EllesmereUI.PP end
        if tt.NineSlice then tt.NineSlice:SetAlpha(0) end
        if not GetFFD(tt).bg then
            GetFFD(tt).bg = tt:CreateTexture(nil, "BACKGROUND", nil, -8)
            GetFFD(tt).bg:SetAllPoints()
        end
        -- Unified user-customizable background (shared with EUI custom tooltips via GetTooltipBg); re-applied each call so a settings change shows immediately.
        GetFFD(tt).bg:SetColorTexture(EllesmereUI.GetTooltipBg())
        GetFFD(tt).bg:Show()
        if tt.CloseButton then
            _ttSkinCloseButton(tt.CloseButton)
        end
         -- Border size/color (Blizz UI Enhanced > Blizzard Tooltip > Border), same reapply-every-call pattern; size 0 hides the border.
        local _, _, _, _, legacySize = EllesmereUI.GetTooltipBorder()
        if _ttRound(tt, legacySize) then
            EllesmereUI._hideBlizzardConfiguredBorder(tt)
        else
            -- Back from the rounded path: shown first, so a size 0 apply still hides it.
            local cb = FFD[tt] and FFD[tt].configBorder
            if cb then cb:Show() end
            _applyConfiguredBorder(tt, "tooltip", legacySize)
        end
        if _sbInset and tt == _GameTooltip then
            local x = _ttStripInset(tt)
            if x ~= _sbInset then
                _sbInset = x
                GameTooltipStatusBar:SetPoint("BOTTOMLEFT", _GameTooltip, "BOTTOMLEFT", x, 1)
                GameTooltipStatusBar:SetPoint("BOTTOMRIGHT", _GameTooltip, "BOTTOMRIGHT", -x, 1)
            end
        end
    end
    -- The same look for Blizzard's tooltip-like frames that are not GameTooltips
    -- (their window packs call it on show).
    EllesmereUI._skinBlizzardTooltipFrame = _ttSkin
    -- The rounded outline the skin drew on a frame (nil: none yet; its off
    -- field is set while the skin draws the square border instead), for
    -- EllesmereUI.TooltipLookRadius.
    EllesmereUI._tooltipRoundOutline = function(tt)
        local d = tt and FFD[tt]
        return d and d.round
    end

    -- Face, outline and the two line sizes, with Blizzard's shared tooltip font objects
    -- synced to them. Lines another addon adds after OnShow (Raider.IO, Archon Tooltip)
    -- draw from those objects and never meet the per-line pass below; the login
    -- failsafe (ApplyModuleFontFailsafe) gives the objects our face but keeps their
    -- native size, so those lines came out larger than the rest of the tooltip.
    -- Synced only when a value changes, since a font object change re-flows every
    -- string inheriting it. Small takes the body size, as the per-line pass does.
    local _ttObjSynced = {}
    local function _ttFontSpec()
        local fp = EllesmereUI.GetFontPath("blizzardSkin") or STANDARD_TEXT_FONT
        local ol = EllesmereUI.GetFontOutlineFlag("blizzardSkin") or ""
        local scale = EllesmereUIDB and EllesmereUIDB.tooltipFontScale or 1.0
        local titleSize = math.floor(13 * scale + 0.5)
        local bodySize  = math.floor(11 * scale + 0.5)
        local objTitle  = EllesmereUI.ScaleUIFontSize(titleSize)
        local objBody   = EllesmereUI.ScaleUIFontSize(bodySize)
        local s = _ttObjSynced
        if s.fp ~= fp or s.ol ~= ol or s.title ~= objTitle or s.body ~= objBody then
            s.fp, s.ol, s.title, s.body = fp, ol, objTitle, objBody
            local setFace = EllesmereUI.SetFontObjectFace
            setFace(_G.GameTooltipHeaderText, fp, objTitle, ol)
            setFace(_G.GameTooltipText, fp, objBody, ol)
            setFace(_G.GameTooltipTextSmall, fp, objBody, ol)
        end
        return fp, ol, titleSize, bodySize
    end

    local function _ttFonts(tt, startFrom)
        if not tt or tt:IsForbidden() or not _enabled() then return end
        local fp, ol, titleSize, bodySize = _ttFontSpec()
        -- pcall'd for the same reason as _ttUsable, and this is the first widget call here.
        local okName, name = pcall(tt.GetName, tt)
        if not okName or not name then return end
        local nLines = tt.NumLines and tt:NumLines() or 30
        -- Font families (lines show players' names, guilds and notes), with no
        -- drop shadow, as the lines' own template font has none. A line already
        -- on the family is left alone.
        local SetFamily = EllesmereUI.SetFontFamily
        for i = (startFrom or 1), nLines do
            local left = _G[name .. "TextLeft" .. i]
            if not left then break end
            SetFamily(left, fp, (i == 1) and titleSize or bodySize, ol, false)
            local right = _G[name .. "TextRight" .. i]
            if right then SetFamily(right, fp, bodySize, ol, false) end
        end
    end

    local _ttRelaying = setmetatable({}, { __mode = "k" })
    local function _ttOnShow(self)
        _ttSkin(self)
        _ttFonts(self)
        -- Re-show to recalc size with the new fonts. Gated on the skin toggle (hook is
        -- uninstallable, must stay zero-cost when off). pcall'd: a tooltip rendering
        -- secret-capable content (e.g. SetSpellByID) denies a tainted re-Show as
        -- forbidden-object access (field-hit via Blizzard_PTRFeedback's tooltip hook,
        -- which Shows the tooltip from secure code with our OnShow hook behind it);
        -- the recalc is optional polish, the font writes above are region-level and legal regardless.
        if _enabled() and not _ttRelaying[self] then
            _ttRelaying[self] = true
            pcall(self.Show, self)
            _ttRelaying[self] = nil
        end
    end

    local function _ttHook(tt)
        if not tt or tt:IsForbidden() or _ttSkinned[tt] then return end
        _ttSkinned[tt] = true
        tt:HookScript("OnShow", _ttOnShow)
    end

    local function _accentEnabled()
        -- False in native mode so gated surfaces keep their else-branch look (unrecolored/plain white).
        return _elementColorMode() ~= "native"
    end

    -- Unified inspect system: while Show Item Level is active, one INSPECT_READY handler fills the tooltip ilvl cache from every inspect, whoever requested it; the tooltip's own requests are paced below.
    local _ilvlCache = {}       -- guid -> { ilvl = number, time = GetTime() }
    local _ilvlCacheTTL = 120
    -- Mount-name cache: short TTL, just enough to survive one hover's refresh ticks so an unmounted player is scanned once, not per tick. name=false means "scanned, none".
    local _mountCache = {}      -- guid -> { name = string|false, collected = bool|nil, time = GetTime() }
    local _mountCacheTTL = 3
    local _inspectPendingGUID = nil
    -- Inspect request pacing, one table so this chunk gains a single local. The server
    -- silently drops requests that arrive in a burst, and a dropped one yields no
    -- INSPECT_READY, so Blizzard's inspect window (which only opens on a matching one)
    -- stays shut. Hovering across raid frames used to fire one request per frame.
    -- Timings are tuned from one in-game log; the server's real limits are undocumented.
    local _insp = {
        active = false,         -- Show Item Level live: event registered, hooks doing work
        pruneAt = 0,            -- next time expired _ilvlCache entries are swept
        lastAny = 0,            -- last NotifyInspect from ANY source (ours, Blizzard, other addons)
        lastForeign = 0,        -- last NotifyInspect that was not ours
        prevForeign = 0,        -- lastForeign before the latest foreign call
        ourAt = -1,             -- GetTime() of our own last call; same frame in the hook = ours
        pendingAt = 0,          -- when our outstanding tooltip request went out
        dwellGUID = nil,        -- latest guid the tooltip wants inspected
        dwellAt = 0,            -- when that guid was first requested
        dwellArmed = false,     -- one dwell timer at a time
        MIN_GAP = 2,            -- seconds a tooltip request keeps clear of the previous one, whoever sent it
        DWELL = 0.9,            -- cursor must rest on the same unit this long before we ask; long enough that a
                                -- quick hover-then-Inspect never puts our request right before Blizzard's
        FOREIGN_WINDOW = 10,    -- another addon polling this recently: stay passive, use its data
        PENDING_TTL = 5,        -- our own request counts as lost after this, so a retry is allowed
    }
    -- GUID the visible GameTooltip was last populated for (set by the Unit post-call, cleared on hide); lets the async inspect handler confirm identity before touching it.
    local _tipShownGUID = nil
    -- True when any left line already shows label, so an appended score/ilvl line never duplicates one another Unit post-call produced. Matches label as a plain (non-pattern) substring, so "+" is literal.
    local function _tipHasLine(tt, label)
        local nm = tt.GetName and tt:GetName()
        if not nm then return false end
        local n = tt.NumLines and tt:NumLines() or 0
        for i = 1, n do
            local fs = _G[nm .. "TextLeft" .. i]
            local txt = fs and fs:GetText()
            if txt and not (_isSecret and _isSecret(txt)) and txt:find(label, 1, true) then
                return true
            end
        end
        return false
    end

    -- Returns the mount name shown on a unit and whether the LOCAL player has it collected
    -- (true/false, nil if unknown -- e.g. name came from the aura, not MountJournal). Collection state is the 11th return of GetMountInfoByID, per-character.
    local function _getMountedAuraName(unit)
        if not unit or (_isSecret and _isSecret(unit)) then return nil end
        if not UnitExists(unit) or not UnitIsPlayer(unit) then return nil end
        if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil end
        if not (C_MountJournal and C_MountJournal.GetMountFromSpell) then return nil end
        -- GetAuraDataByIndex hard-errors for tainted callers while auras are
        -- restricted instead of returning nil, so an issecretvalue() check
        -- comes too late -- skip outright (cosmetic addition, not worth the
        -- risk). Gate on the LIVE restriction probe: combat lockdown alone
        -- misses between-pull windows in protected instances AND forced
        -- restriction states, which is exactly where this scan detonated.
        local AK = EllesmereUI.AuraKit
        if InCombatLockdown()
            or (AK and AK.AurasRestricted and AK.AurasRestricted()) then
            return nil
        end

        for i = 1, 255 do
            local aura = C_UnitAuras.GetAuraDataByIndex(unit, i, "HELPFUL")
            if not aura then break end
            local spellID = aura.spellId
            if spellID and not (_isSecret and _isSecret(spellID)) then
                local mountID = C_MountJournal.GetMountFromSpell(spellID)
                if mountID and not (_isSecret and _isSecret(mountID)) and mountID > 0 then
                    local name, collected
                    if C_MountJournal.GetMountInfoByID then
                        local mountName, _, _, _, _, _, _, _, _, _, isCollected =
                            C_MountJournal.GetMountInfoByID(mountID)
                        if mountName and not (_isSecret and _isSecret(mountName)) then
                            name = mountName
                            if type(isCollected) == "boolean" then collected = isCollected end
                        end
                    end
                    if not name then
                        local auraName = aura.name
                        if auraName and not (_isSecret and _isSecret(auraName)) then
                            name = auraName
                        end
                    end
                    if name and name ~= "" then return name, collected end
                end
            end
        end
        return nil
    end
    -- InspectFrame_Show's NotifyInspect ran just before this post-hook, in the same frame,
    -- and was counted as foreign. It is the user's own inspect, not another addon
    -- polling, so it must not switch the tooltip to passive mode.
    local function _onInspectUnit()
        if _insp.active and _insp.lastForeign == GetTime() then
            _insp.lastForeign = _insp.prevForeign
        end
    end
    -- Caches every INSPECT_READY, including the ones other addons asked for, which is
    -- what lets the tooltip stay passive while such an addon polls the group.
    local _inspectFrame
    local function _onInspectReady(self, _, guid)
        -- Option turned off this session: stop listening; the next unit tooltip with it
        -- on re-activates. Same test as the tooltip pass, so the two never flip-flop
        -- (the reskin master only takes effect on /reload, when nothing is activated).
        if EllesmereUIDB and EllesmereUIDB.tooltipItemLevel == false then
            self:UnregisterEvent("INSPECT_READY")
            _insp.active = false
            return
        end
        if not guid or (_isSecret and _isSecret(guid)) then return end
        if guid == _inspectPendingGUID then _inspectPendingGUID = nil end
        -- Read item level through a token derived from THAT GUID, so it is captured even after the cursor left the unit and cached under the right GUID.
        if C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel and _G.UnitTokenFromGUID then
            local u = _G.UnitTokenFromGUID(guid)
            if u and not (_isSecret and _isSecret(u)) and UnitExists(u) then
                local val = C_PaperDollInfo.GetInspectItemLevel(u)
                if val and not (_isSecret and _isSecret(val)) and val > 0 then
                    -- One request fires a burst of 10+ events; update in place instead of allocating per event.
                    local entry = _ilvlCache[guid]
                    local now = GetTime()
                    if entry then
                        entry.ilvl = math.floor(val)
                        entry.time = now
                    else
                        -- Every inspect source feeds the cache now, so sweep expired
                        -- entries at most once per TTL, only when a new one is added.
                        if now >= _insp.pruneAt then
                            _insp.pruneAt = now + _ilvlCacheTTL
                            for g, e in pairs(_ilvlCache) do
                                if (now - e.time) >= _ilvlCacheTTL then _ilvlCache[g] = nil end
                            end
                        end
                        _ilvlCache[guid] = { ilvl = math.floor(val), time = now }
                    end
                end
            end
        end
        -- Append only while the tooltip still shows this GUID and the line is not already present.
        -- No primary info means a world-unit tooltip is fading out; re-Showing it would cancel the fade.
        local cached = _ilvlCache[guid]
        local ttd = GetFFD(_GameTooltip)
        if cached and _GameTooltip:IsShown() and _tipShownGUID == guid
            and _GameTooltip:GetPrimaryTooltipInfo()
            and not ttd.ilvlShown
            and not _tipHasLine(_GameTooltip, EllesmereUI.L("Item Level")) then
            local nBefore = _GameTooltip:NumLines() or 0
            _GameTooltip:AddDoubleLine(EllesmereUI.L("Item Level:"), cached.ilvl, 1, 1, 1, 1, 1, 1)
            _ttFonts(_GameTooltip, nBefore + 1)
            -- Runs for every source's result, also in combat; pcall'd like the re-Show in
            -- _ttOnShow, since a tainted re-Show can be denied as forbidden access.
            pcall(_GameTooltip.Show, _GameTooltip)
            ttd.ilvlShown = true
        end
    end
    -- Built and registered only while Show Item Level is on (from _ttInitData at login,
    -- or from the first unit tooltip after it is turned back on), so with it or the
    -- tooltip reskin off after a /reload nothing is registered, hooked or created.
    -- hooksecurefunc cannot be undone: after a mid-session toggle-off the hook returns
    -- at once. Passive mode starts only once another addon's request is actually seen;
    -- the first request just waits MIN_GAP, so it cannot land inside that polling.
    _insp.Activate = function()
        if _insp.active then return end
        _insp.active = true
        _insp.lastAny = GetTime()
        if not _inspectFrame then
            _inspectFrame = CreateFrame("Frame")
            _inspectFrame:SetScript("OnEvent", _onInspectReady)
            -- Every inspect request passes here, whoever sent it. A call is ours when it
            -- happens in the frame we stamped (GetTime() is fixed per frame), so a call
            -- that raised can never leave a stuck "ours" flag behind.
            hooksecurefunc("NotifyInspect", function()
                if not _insp.active then return end
                local t = GetTime()
                _insp.lastAny = t
                if _insp.ourAt ~= t then
                    _insp.prevForeign = _insp.lastForeign
                    _insp.lastForeign = t
                end
            end)
            if InspectUnit then hooksecurefunc("InspectUnit", _onInspectUnit) end
        end
        _inspectFrame:RegisterEvent("INSPECT_READY")
    end
    -- Exposed on EllesmereUI; nothing outside this file reads it today.
    EllesmereUI._inspectCache = _ilvlCache

    -- Re-derive a CLEAN literal group unit token for a GUID by matching it against
    -- tokens we build ourselves (player/raidN/partyN). On secure raid-frame unit
    -- tooltips, GetUnit()/UnitTokenFromGUID can return a secret/unusable token even
    -- though the GUID is clean, starving token-based APIs (M+ summary, inspect item level); a literal token built here is never secret.
    local function _CleanTokenForGUID(guid)
        if not guid or (_isSecret and _isSecret(guid)) then return nil end
        if UnitGUID("player") == guid then return "player" end
        if IsInRaid() then
            for i = 1, GetNumGroupMembers() do
                local tk = "raid" .. i
                local tg = UnitGUID(tk)
                if tg and not (_isSecret and _isSecret(tg)) and tg == guid then return tk end
            end
        else
            for i = 1, GetNumSubgroupMembers() do
                local tk = "party" .. i
                local tg = UnitGUID(tk)
                if tg and not (_isSecret and _isSecret(tg)) and tg == guid then return tk end
            end
        end
        return nil
    end

    -- Hard blocks for a tooltip request, checked before the dwell and again in it: the
    -- inspect window is open or waiting on this player, or the talent frame is inspecting
    -- someone (ClearInspectPlayer would retarget it). Timed hold-offs, passive mode
    -- included, are not blocks; _dwellTick waits them out.
    local function _inspBlocked(guid, now)
        local psf = PlayerSpellsFrame
        if psf and psf.IsInspecting and psf:IsInspecting() then return true end
        local f = InspectFrame
        if f then
            if f:IsShown() then return true end
            -- Blizzard keeps .unit on a window that never opened and shows it on any
            -- later matching INSPECT_READY, so never ask for that person ourselves.
            local u = f.unit
            if u and not (_isSecret and _isSecret(u)) then
                local g = UnitGUID(u)
                if g and not (_isSecret and _isSecret(g)) and g == guid then return true end
            end
        end
        return false
    end
    -- Tooltip-side inspect request, paced. It never fires straight out of the tooltip
    -- pass: a dwell timer runs first, so sweeping the cursor across raid frames costs
    -- one request instead of one per frame. It then yields to the shared request
    -- budget, and asks for no group member while another addon is polling the group --
    -- the INSPECT_READY handler caches whatever that addon asked for, so in a raid
    -- with such an addon running the tooltip adds requests only for non-members.
    -- The price is that an uncached player's item level appears a moment later.
    -- One named timer function, rescheduled while needed, so no closure per hover.
    local function _dwellTick()
        _insp.dwellArmed = false
        local guid = _insp.dwellGUID
        if not guid then return end
        local db = EllesmereUIDB
        -- Cursor moved on, option turned off, or combat started: drop it; the next tooltip pass re-arms.
        if _tipShownGUID ~= guid or not _GameTooltip:IsShown()
            or not (db and db.tooltipItemLevel ~= false) or InCombatLockdown() then
            _insp.dwellGUID = nil
            return
        end
        local now = GetTime()
        local cached = _ilvlCache[guid]
        if cached and (now - cached.time) < _ilvlCacheTTL then
            _insp.dwellGUID = nil
            return
        end
        if _inspBlocked(guid, now) then
            _insp.dwellGUID = nil
            return
        end
        -- Timing gates only postpone: wait for the dwell, the gap after anyone's last
        -- request (the user's own Inspect included), and our outstanding request's expiry.
        -- Raid frames never refresh their tooltip, so a dropped hover would stay blank.
        local readyAt = math.max(_insp.dwellAt + _insp.DWELL, _insp.lastAny + _insp.MIN_GAP)
        if guid == _inspectPendingGUID then
            readyAt = math.max(readyAt, _insp.pendingAt + _insp.PENDING_TTL)
        end
        -- Passive mode: a group member waits out another addon's polling, which will
        -- inspect them and feed the open tooltip through the handler. Anyone outside the
        -- group is never polled by it, so they keep the plain MIN_GAP pacing.
        local unit = _CleanTokenForGUID(guid)
        if unit then
            readyAt = math.max(readyAt, _insp.lastForeign + _insp.FOREIGN_WINDOW)
        end
        if readyAt > now then
            _insp.dwellArmed = true
            C_Timer.After(readyAt - now, _dwellTick)
            return
        end
        _insp.dwellGUID = nil
        if not unit and _G.UnitTokenFromGUID then
            local tu = _G.UnitTokenFromGUID(guid)
            if tu and not (_isSecret and _isSecret(tu)) then unit = tu end
        end
        -- Same last resort as _resolveTipIdentity: "mouseover" only when it provably maps to this guid.
        if not unit and UnitExists("mouseover") then
            local mg = UnitGUID("mouseover")
            if mg and not (_isSecret and _isSecret(mg)) and mg == guid then unit = "mouseover" end
        end
        if not unit or not UnitExists(unit) or not CanInspect(unit) then return end
        _inspectPendingGUID = guid
        _insp.pendingAt = now
        _insp.ourAt = now
        ClearInspectPlayer()
        NotifyInspect(unit)
    end
    -- Caller has already found no cached item level for guid.
    local function _requestTooltipInspect(guid)
        -- The pending dwell re-checks every gate itself; skip them on each refresh meanwhile.
        if _insp.dwellArmed and _insp.dwellGUID == guid then return end
        local now = GetTime()
        -- Hard-blocked now: arm nothing; a later tooltip refresh or re-hover asks again.
        if _inspBlocked(guid, now) then return end
        -- Always track the latest unit; a running timer picks up the retarget.
        if _insp.dwellGUID ~= guid then
            _insp.dwellGUID = guid
            _insp.dwellAt = now
        end
        if not _insp.dwellArmed then
            _insp.dwellArmed = true
            C_Timer.After(_insp.DWELL, _dwellTick)
        end
    end

    -- Resolve who this unit tooltip was populated for. SetUnit(u) stamps u's GUID into
    -- data.guid before this post-call runs, so data.guid is the authoritative identity,
    -- correct on the very first hover. The cursor-focus "mouseover" token is NOT trusted
    -- for identity: the secure focus system updates it on its own schedule and can still
    -- point at the previous frame's unit on fast movement/first hover. Returns (guid,
    -- token); token always maps to guid, used only by token-based APIs (class fallback, M+ summary, inspect). Either may be nil; callers then skip our extras.
    local function _resolveTipIdentity(tt, data)
        local guid = data and data.guid
        if guid and _isSecret and _isSecret(guid) then guid = nil end
        local token
        local ok, _, u = pcall(tt.GetUnit, tt)
        if ok and u and not (_isSecret and _isSecret(u)) and UnitExists(u) then
            local g = UnitGUID(u)
            if g and not (_isSecret and _isSecret(g)) then
                if not guid then guid = g end
                if g == guid then token = u end
            end
        end
        -- Covers our raid/party frames, where GetUnit()/UnitTokenFromGUID return secret tokens but the GUID is clean.
        if guid and not token then
            token = _CleanTokenForGUID(guid)
        end
        if guid and not token and _G.UnitTokenFromGUID then
            local tu = _G.UnitTokenFromGUID(guid)
            if tu and not (_isSecret and _isSecret(tu)) and UnitExists(tu) then token = tu end
        end
        -- Last resort: accept "mouseover" ONLY when it provably maps to the same authoritative
        -- guid -- recovers a usable token (M+/ilvl/title) where UnitTokenFromGUID returns secret, with no cursor-lag misattribution risk.
        if guid and not token and UnitExists("mouseover") then
            local mg = UnitGUID("mouseover")
            if mg and not (_isSecret and _isSecret(mg)) and mg == guid then
                token = "mouseover"
            end
        end
        return guid, token
    end

    -- "Targeting" line: who the hovered unit targets. Opt-in (default off). Needs a
    -- live unit token to build the relational target token, so hovers resolving only
    -- a GUID (our raid/party frames) skip it; identity-secret targets are skipped
    -- entirely. Refresh passes re-run the postprocessor while the tip is up, so an existing line is updated IN PLACE (never appended twice).
    local function _ttTargetLine(tt, unit)
        local db = EllesmereUIDB
        if not (unit and db and db.tooltipShowTarget) then return end
        local tu = unit .. "target"
        if C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret then
            local s = C_Secrets.ShouldUnitIdentityBeSecret(tu)
            if (_isSecret and _isSecret(s)) or s == true then return end
        end
        local label = EllesmereUI.L("Targeting:")
        local tName, r, g, b
        if UnitExists(tu) then
            if UnitIsUnit(tu, "player") then
                tName = EllesmereUI.L("You")
                r, g, b = 0.1, 1, 0.1
            else
                local n = UnitName(tu)
                if n and not (_isSecret and _isSecret(n)) then
                    tName = n
                    r, g, b = 0.9, 0.9, 0.9
                    if UnitIsPlayer(tu) then
                        local _, cf = UnitClass(tu)
                        local cc = cf and not (_isSecret and _isSecret(cf)) and _RAID_CC and _RAID_CC[cf]
                        if cc then r, g, b = cc.r, cc.g, cc.b end
                    else
                        local reaction = UnitReaction and UnitReaction(tu, "player")
                        local fc = reaction and not (_isSecret and _isSecret(reaction))
                            and FACTION_BAR_COLORS and FACTION_BAR_COLORS[reaction]
                        if fc then r, g, b = fc.r, fc.g, fc.b end
                    end
                end
            end
        end
        for i = 2, (tt.NumLines and tt:NumLines() or 0) do
            local lineL = _G["GameTooltipTextLeft" .. i]
            local txt = lineL and lineL:GetText()
            if txt and not (_isSecret and _isSecret(txt)) and txt == label then
                local lineR = _G["GameTooltipTextRight" .. i]
                if lineR then
                    if tName then
                        lineR:SetText(tName)
                        lineR:SetTextColor(r, g, b)
                    else
                        -- Target dropped mid-hover: blank the value, keep the row.
                        lineR:SetText("-")
                        lineR:SetTextColor(0.6, 0.6, 0.6)
                    end
                end
                return
            end
        end
        if tName then
            tt:AddDoubleLine(label, tName, 1, 1, 1, r, g, b)
        end
    end

    -- Hovered player's buffs as icons on the tooltip (opt-in, tooltipShowBuffs).
    -- One engine aura container on GameTooltip, built on first use; the unit is
    -- re-bound only when the hovered GUID changes.
    local _ttBuffs, _ttBuffsGUID, _ttBuffsUnit
    -- position = { container point, tooltip point, growthH, growthV, x, y }
    local _TT_BUFF_POS = {
        bottom = { "TOPLEFT", "BOTTOMLEFT", "Right", "Down", 0, -2 },
        top    = { "BOTTOMLEFT", "TOPLEFT", "Right", "Up", 0, 2 },
        left   = { "TOPRIGHT", "TOPLEFT", "Left", "Down", -2, 0 },
        right  = { "TOPLEFT", "TOPRIGHT", "Right", "Down", 2, 0 },
    }
    local function _ttBuffsLayout()
        local c = _ttBuffs
        if not c then return end
        local AK = EllesmereUI.AuraKit
        local db = EllesmereUIDB or {}
        if not db.tooltipShowBuffs then
            c:Hide()
            return
        end
        local size = db.tooltipBuffSize or 20
        local perRow = db.tooltipBuffsPerRow or 8
        local p = _TT_BUFF_POS[db.tooltipBuffPosition or "bottom"] or _TT_BUFF_POS.bottom
        local style = AK.styles.ttBuffs
        -- Only a size change restyles, and through the deferred restyle: the
        -- tooltip can be built from tainted code (a unit frame hover) while
        -- auras are secret, when the engine's aura buttons refuse tainted calls,
        -- and the deferred pass holds the restyle until that lifts.
        if style.width ~= size or style.height ~= size then
            style.width, style.height = size, size
            AK.RestyleSoon("ttBuffs")
        end
        c:SetAuraGroupLayout("buffs", { elementWidth = size, elementHeight = size, elementSpacing = 2, lineSpacing = 2 })
        AK.SetContainerRowWidth(c, perRow * size + (perRow - 1) * 2 + 0.4)
        c:ClearAllPoints()
        c:SetPoint(p[1], _GameTooltip, p[2], p[5] + (db.tooltipBuffOffsetX or 0), p[6] + (db.tooltipBuffOffsetY or 0))
        AK.SetContainerAnchor(c, p[1])
        local FD = AnchorUtil.FlowDirection
        AK.SetContainerGrowth(c, FD[p[3]], FD[p[4]])
    end
    EllesmereUI._applyTooltipBuffs = _ttBuffsLayout

    local function _ttShowBuffs(guid, unit)
        local db = EllesmereUIDB
        if not (unit and db and db.tooltipShowBuffs) then return end
        local AK = EllesmereUI.AuraKit
        if not _ttBuffs then
            -- noTooltips: no hover tooltips (they would take over GameTooltip);
            -- AuraKit keeps the buttons mouse-free through every restyle. Built
            -- at the saved size, so the buttons are decorated in the engine's
            -- creation window and the first show needs no restyle.
            local size = db.tooltipBuffSize or 20
            AK.styles.ttBuffs = { width = size, height = size, iconCrop = true, hideDurationText = true,
                noTooltips = true, border = { 0, 0, 0, 1, size = 1 } }
            local c = AK.CreateContainerShell(_GameTooltip, { point = { "TOPLEFT", _GameTooltip, "BOTTOMLEFT" } })
            -- Capped at 16 icons.
            AK.AddGroupToContainer(c, { key = "buffs", filter = { "HELPFUL" }, maxFrameCount = 16,
                style = "ttBuffs",
                layout = { elementWidth = size, elementHeight = size, elementSpacing = 2, lineSpacing = 2 } })
            _ttBuffs = c
            _ttBuffsLayout()
            -- Cleared on every tooltip rebuild; the unit post-call re-shows it for players.
            _GameTooltip:HookScript("OnTooltipCleared", function() c:Hide() end)
            _GameTooltip:HookScript("OnHide", function() _ttBuffsGUID = nil end)
        end
        if guid ~= _ttBuffsGUID or unit ~= _ttBuffsUnit then
            _ttBuffsGUID, _ttBuffsUnit = guid, unit
            _ttBuffs:SetUnit(unit)
            _ttBuffs:UpdateAllAuras()
        end
        _ttBuffs:Show()
    end

    -- Tooltip Extras level/guild/spec/faction lines: level number by difficulty, a compact
    -- level line, spec/class line in class color, Alliance/Horde line in faction color, and a
    -- guildmate's guild line in guild chat color. Secret text is left as Blizzard drew it.
    local _FACTION_CC = {
        [FACTION_HORDE] = PLAYER_FACTION_COLORS[0],
        [FACTION_ALLIANCE] = PLAYER_FACTION_COLORS[1],
    }
    -- Compact level line labels, colored like the target frame's portrait dragon.
    local _CLASSIFICATION = {
        elite = { ELITE, NORMAL_FONT_COLOR },
        rare = { MAP_LEGEND_RARE, LIGHTGRAY_FONT_COLOR },
        rareelite = { MAP_LEGEND_RAREELITE, LIGHTGRAY_FONT_COLOR },
        worldboss = { BOSS, RED_FONT_COLOR },
    }
    -- Level line patterns, anchored at the start, built from the client's own level format
    -- strings so they match in every locale ("Level %s" -> "^Level .-"). The anchor and the
    -- required number (or "??") keep a title like "Leveling Coach" from matching.
    local _LEVEL_PATTERNS = {}
    for _, fmt in ipairs({ TOOLTIP_UNIT_LEVEL, TOOLTIP_UNIT_LEVEL_RACE, TOOLTIP_UNIT_LEVEL_TYPE,
        UNIT_TYPE_LEVEL_TEMPLATE, UNIT_TYPE_PLUS_LEVEL_TEMPLATE, UNIT_LETHAL_LEVEL_TEMPLATE,
        UNIT_TYPE_LETHAL_LEVEL_TEMPLATE }) do
        if fmt:gsub("%%%d?%$?[sd]", ""):find("[^%s%p]") then
            -- Escape the magic characters, then turn the (now escaped) %s / %d / %1$s into ".-".
            local pat = "^" .. fmt:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%%%d?%%?%$?[sd]", ".-")
            _LEVEL_PATTERNS[#_LEVEL_PATTERNS + 1] = pat
        end
    end
    local function _isLevelText(text)
        if not text:find("[%d%?]") then return false end
        for _, pat in ipairs(_LEVEL_PATTERNS) do
            if text:find(pat) then return true end
        end
        return false
    end
    -- The guild line is the guild name, optionally followed by "-Realm", " (Rank)" or
    -- Guild Rank's " [Rank]"; matching the start keeps a guild named "Or" off "Level 80 Orc".
    local function _isGuildText(text, guildName)
        if text:sub(1, #guildName) ~= guildName then return false end
        local rest = text:sub(#guildName + 1)
        local two = rest:sub(1, 2)
        return rest == "" or rest:sub(1, 1) == "-" or two == " (" or two == " ["
    end
    -- One parts list for the compact level line, refilled on every build.
    local _compactParts = {}
    local function _ttLineColors(tt, data, unit, cc)
        local db = EllesmereUIDB
        if not (db and (EllesmereUI.IS_FOREVER or db.tooltipLevelColor or db.tooltipClassLineColor
            or db.tooltipFactionColor or db.tooltipGuildmateColor or db.tooltipCompactLevel)) then return end
        local guildName = unit and GetGuildInfo(unit)
        if guildName and _isSecret and _isSecret(guildName) then guildName = nil end
        local nLines = tt.NumLines and tt:NumLines() or 0
        -- Level line: the tooltip data's UnitLevel line type when the client tags it, else the
        -- first of lines 2-4 (after name, guild or title) that matches a level format.
        local levelIdx
        for _, ld in ipairs(data and data.lines or {}) do
            local t = ld.type
            if not (_isSecret and _isSecret(t)) and t == Enum.TooltipDataLineType.UnitLevel then
                levelIdx = ld.lineIndex
                break
            end
        end
        if not levelIdx then
            for i = 2, math.min(nLines, 4) do
                local text = _G["GameTooltipTextLeft" .. i]:GetText()
                if text and not (_isSecret and _isSecret(text))
                    and not (guildName and _isGuildText(text, guildName)) and _isLevelText(text) then
                    levelIdx = i
                    break
                end
            end
        end
        -- WoW Forever writes "??" for units 10+ above you; put back the level UnitLevel has.
        local realLvl
        if EllesmereUI.IS_FOREVER and levelIdx and unit then
            local eff, shown = UnitEffectiveLevel(unit), EllesmereUI.UnitShownLevel(unit)
            if not (_isSecret and (_isSecret(eff) or _isSecret(shown))) and eff and shown and shown ~= eff then
                realLvl = shown
            end
        end
        -- Difficulty color on every unit, friendly included; battle pet levels aren't
        -- comparable to the player's, so pets keep Blizzard's line.
        local hex, compact
        if levelIdx and unit and (db.tooltipLevelColor or db.tooltipCompactLevel)
            and not (UnitIsWildBattlePet(unit) or UnitIsBattlePetCompanion(unit)) then
            local lvl = EllesmereUI.UnitShownLevel(unit)
            local r, g, b
            if db.tooltipLevelColor then r, g, b = EllesmereUI.GetLevelColor(unit, lvl, true) end
            if r then hex = EllesmereUI.ColorText("%0", r, g, b) end
            -- Compact line: "90 Tauren" for players, "90 Elite Humanoid" for NPCs.
            local player = UnitIsPlayer(unit)
            if db.tooltipCompactLevel and not (_isSecret and (_isSecret(lvl) or _isSecret(player))) then
                local parts = _compactParts
                wipe(parts)
                parts[1] = EllesmereUI.ColorText(lvl > 0 and lvl or "??", r, g, b)
                if player then
                    parts[2] = UnitRace(unit)
                else
                    local cl = _CLASSIFICATION[UnitClassification(unit)]
                    if cl then parts[#parts + 1] = cl[2]:WrapTextInColorCode(cl[1]) end
                    parts[#parts + 1] = UnitCreatureType(unit)
                end
                local secret = false
                for _, v in ipairs(parts) do
                    if _isSecret and _isSecret(v) then secret = true end
                end
                if not secret then compact = table.concat(parts, " ") end
            end
        end
        local doClass = levelIdx and unit and cc and db.tooltipClassLineColor
        local guildColor = guildName and db.tooltipGuildmateColor and UnitIsInMyGuild(unit) and ChatTypeInfo.GUILD
        if not (hex or compact or realLvl or doClass or guildColor or db.tooltipFactionColor) then return end
        for i = 2, nLines do
            local line = _G["GameTooltipTextLeft" .. i]
            local text = line and line:GetText()
            if text and not (_isSecret and _isSecret(text)) then
                if i == levelIdx then
                    -- Compact rewrite, else color the number (or "??") only, leaving text
                    -- another addon already colored.
                    if compact then
                        line:SetText(compact)
                    else
                        local newText, n = text, 0
                        if realLvl then newText, n = newText:gsub("%?%?", realLvl, 1) end
                        if hex and not string.find(text, "|c", 1, true) then
                            local m
                            newText, m = newText:gsub("%d+", hex, 1)
                            if m == 0 then newText, m = newText:gsub("%?%?", hex, 1) end
                            n = n + m
                        end
                        if n > 0 then line:SetText(newText) end
                    end
                elseif guildColor and (not levelIdx or i < levelIdx) and _isGuildText(text, guildName) then
                    line:SetTextColor(guildColor.r, guildColor.g, guildColor.b)
                    guildColor = nil
                elseif _FACTION_CC[text] then
                    if db.tooltipFactionColor then
                        local fc = _FACTION_CC[text]
                        line:SetTextColor(fc.r, fc.g, fc.b)
                    end
                -- The spec/class line directly follows the level line on player tooltips.
                elseif doClass and i == levelIdx + 1 and text ~= PVP_ENABLED then
                    line:SetTextColor(cc.r, cc.g, cc.b)
                end
            end
        end
    end

    local function _ttUnitColor(tt, data)
        if tt ~= _GameTooltip or tt:IsForbidden() then return end
        local nLinesBefore = tt.NumLines and tt:NumLines() or 0
        -- Identity comes from the tooltip's own SetUnit data pass (data.guid), never the cursor-focus token, so it never lags to the previous frame.
        local guid, unit = _resolveTipIdentity(tt, data)
        -- Record who this render is for (so a late INSPECT_READY can confirm the tooltip still shows this person) and reset the ilvl marker, before any early return.
        _tipShownGUID = guid
        local ttd = GetFFD(tt)
        ttd.ilvlShown = false
        if not guid then return end
        -- Class and plain name from the authoritative GUID, with a live-token fallback. Non-players get no additions (GetPlayerInfoByGUID returns no class for non-player GUIDs, matching stock hover).
        local classFile, pname, prealm
        if GetPlayerInfoByGUID then
            local _, eClass, _, _, _, n, r = GetPlayerInfoByGUID(guid)
            if eClass and not (_isSecret and _isSecret(eClass)) then
                classFile, pname, prealm = eClass, n, r
            end
        end
        if not classFile and unit then
            if not UnitIsPlayer(unit) then
                -- No class additions on non-players, but Targeting still applies (checking a boss's target is the core case).
                _ttLineColors(tt, data, unit)
                _ttTargetLine(tt, unit)
                _ttFonts(tt, nLinesBefore)
                return
            end
            local _, cf = UnitClass(unit)
            if cf and not (_isSecret and _isSecret(cf)) then
                classFile = cf
                pname, prealm = UnitName(unit)
            end
        end
        if not classFile then return end
        if not _nameL1 then _nameL1 = _G.GameTooltipTextLeft1 end
        if not _nameL1 then return end
        local db = EllesmereUIDB
        -- Title hiding is default (tooltipPlayerTitles is opt-in). Rewrite line 1 ONLY when a title is genuinely present, so the no-title case never clobbers foreign line-1 formatting.
        if not (db and db.tooltipPlayerTitles) and pname
            and not (_isSecret and _isSecret(pname)) then
            local display = (prealm and prealm ~= "") and (pname .. "-" .. prealm) or pname
            local cur = _nameL1:GetText()
            -- Line 1 carries a title (or other decoration) when it differs from the plain name.
            -- With a clean token, confirm via UnitPVPName so an equivalent plain-name form is never rewritten; without one (our raid/party frames, secret token, GUID-only) fall back to the name-difference check.
            if cur and not (_isSecret and _isSecret(cur)) and cur ~= display then
                local strip
                if unit and UnitPVPName then
                    local titled = UnitPVPName(unit)
                    strip = titled and not (_isSecret and _isSecret(titled)) and titled ~= pname
                else
                    strip = true
                end
                if strip then _nameL1:SetText(display) end
            end
        end
        -- Away/busy tag after the name, in Blizzard's own <Away>/<Busy> wording.
        if unit and db and db.tooltipAFKTag then
            local afk, dnd = UnitIsAFK(unit), UnitIsDND(unit)
            local tag = not (_isSecret and (_isSecret(afk) or _isSecret(dnd)))
                and (afk and CHAT_FLAG_AFK or dnd and CHAT_FLAG_DND)
            local cur = tag and _nameL1:GetText()
            if cur and not (_isSecret and _isSecret(cur)) and not string.find(cur, tag, 1, true) then
                _nameL1:SetText(cur .. " " .. GRAY_FONT_COLOR:WrapTextInColorCode(tag))
            end
        end
        -- Recolor only (never replaces text): name line + health bar.
        local cc = _RAID_CC and _RAID_CC[classFile]
        if cc then
            _nameL1:SetTextColor(cc.r, cc.g, cc.b)
            if GameTooltipStatusBar then
                GameTooltipStatusBar:SetStatusBarColor(cc.r, cc.g, cc.b)
            end
        end
        _ttLineColors(tt, data, unit, cc)
        -- Guild rank next to guild name: Name-Realm [Rank]. Re-found every call (index varies
        -- per unit; titles shift it, so a cached index would decorate the wrong row). Deduped like the M+ line against refresh re-runs.
        if unit and db and db.tooltipShowGuildRank then
            local guildName, guildRankName = GetGuildInfo(unit)
            if guildName and guildRankName
                and not (_isSecret and (_isSecret(guildName) or _isSecret(guildRankName))) then
                local suffix = " [" .. guildRankName .. "]"
                for i = 2, nLinesBefore do
                    local line = _G["GameTooltipTextLeft" .. i]
                    local text = line and line:GetText()
                    if text and not (_isSecret and _isSecret(text))
                        and string.find(text, guildName, 1, true) then
                        if text:sub(-#suffix) ~= suffix then
                            line:SetText(text .. suffix)
                        end
                        break
                    end
                end
            end
        end
        -- M+ Score (append-only, deduped against an equivalent foreign line).
        if unit and db and db.tooltipMythicScore ~= false
            and C_PlayerInfo and C_PlayerInfo.GetPlayerMythicPlusRatingSummary then
            local info = C_PlayerInfo.GetPlayerMythicPlusRatingSummary(unit)
            local score = info and info.currentSeasonScore
            if score and not (_isSecret and _isSecret(score)) and score > 0
                and not _tipHasLine(tt, EllesmereUI.L("M+ Score:")) then
                local sColor = C_ChallengeMode and C_ChallengeMode.GetDungeonScoreRarityColor
                    and C_ChallengeMode.GetDungeonScoreRarityColor(score)
                local r, g, b = 1, 1, 1
                if sColor then r, g, b = sColor.r, sColor.g, sColor.b end
                tt:AddDoubleLine(EllesmereUI.L("M+ Score:"), score, 1, 1, 1, r, g, b)
            end
        end
        -- Mount name from the live helpful aura MountJournal recognizes. Opt-in (default off); per-GUID cached so refresh ticks on an unmounted player never re-walk the aura list.
        if unit and guid and db and db.tooltipShowMount and not _tipHasLine(tt, EllesmereUI.L("Mount:")) then
            local mountName, mountCollected
            local cached = _mountCache[guid]
            local now = GetTime()
            if cached and (now - cached.time) < _mountCacheTTL then
                mountName = cached.name
                mountCollected = cached.collected
            else
                local nm, col = _getMountedAuraName(unit)
                mountName = nm or false
                mountCollected = col
                -- Expired entries are dropped, so only the last few seconds of hovers stay
                -- cached and this loop stays tiny; this player's stale entry is refreshed
                -- in place rather than replaced.
                for g, e in pairs(_mountCache) do
                    if e ~= cached and (now - e.time) >= _mountCacheTTL then _mountCache[g] = nil end
                end
                if cached then
                    cached.name, cached.collected, cached.time = mountName, mountCollected, now
                else
                    _mountCache[guid] = { name = mountName, collected = mountCollected, time = now }
                end
            end
            if mountName then
                -- Green check / red X for whether YOU own this mount (nil = unknown, no marker).
                local valText = mountName
                if mountCollected == true then
                    valText = mountName .. " |TInterface\\RaidFrame\\ReadyCheck-Ready:0|t"
                elseif mountCollected == false then
                    valText = mountName .. " |TInterface\\RaidFrame\\ReadyCheck-NotReady:0|t"
                end
                tt:AddDoubleLine(EllesmereUI.L("Mount:"), valText, 1, 1, 1, 1, 1, 1)
            end
        end
        _ttShowBuffs(guid, unit)
        -- Who the hovered player currently targets (opt-in, default off).
        _ttTargetLine(tt, unit)
        -- Item Level. Cache keyed strictly by the authoritative GUID so reads/writes can never land under a different person.
        if db and db.tooltipItemLevel ~= false then
            -- Re-activates after a mid-session toggle back on (login activation is in _ttInitData).
            if not _insp.active then _insp.Activate() end
            local ilvl
            if unit and UnitIsUnit(unit, "player") then
                local _, equipped = GetAverageItemLevel()
                if equipped and equipped > 0 then ilvl = math.floor(equipped) end
            else
                local cached = _ilvlCache[guid]
                if cached and (GetTime() - cached.time) < _ilvlCacheTTL then
                    ilvl = cached.ilvl
                elseif unit then
                    if C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel then
                        local val = C_PaperDollInfo.GetInspectItemLevel(unit)
                        if val and not (_isSecret and _isSecret(val)) and val > 0 then
                            ilvl = math.floor(val)
                            _ilvlCache[guid] = { ilvl = ilvl, time = GetTime() }
                        end
                    end
                    local inspOpen = InspectFrame and InspectFrame:IsShown()
                    if not ilvl and not inspOpen
                        and CanInspect(unit) and not InCombatLockdown() then
                        -- Paced and re-checked there; timed gaps are waited out, not dropped.
                        _requestTooltipInspect(guid)
                    end
                end
            end
            if ilvl and not _tipHasLine(tt, EllesmereUI.L("Item Level")) then
                tt:AddDoubleLine(EllesmereUI.L("Item Level:"), ilvl, 1, 1, 1, 1, 1, 1)
                ttd.ilvlShown = true
            end
        end
        -- Re-apply our font to lines added after OnShow.
        _ttFonts(tt, nLinesBefore)
    end

    -- The given tooltips as one list with no holes. A tooltip this client lacks
    -- or has not loaded is a nil, and ipairs over the raw list stopped at the
    -- first one, so every tooltip after it went unhooked.
    local function _ttPresent(...)
        local t = {}
        for i = 1, select("#", ...) do
            local tt = select(i, ...)
            if tt then t[#t + 1] = tt end
        end
        return t
    end

    -- Visual reskin: dark bg/border (via _ttHook -> _ttSkin), EUI fonts, and restyled status bar. Gated on "Reskin Tooltip" (customTooltips).
    local function _ttInitVisual()
        -- Shared font objects in step from login, not from the first tooltip shown.
        _ttFontSpec()
        local tips = _ttPresent(
            _GameTooltip, ShoppingTooltip1, ShoppingTooltip2,
            ItemRefTooltip, ItemRefShoppingTooltip1, ItemRefShoppingTooltip2,
            FriendsTooltip, EmbeddedItemTooltip, GameSmallHeaderTooltip, QuickKeybindTooltip,
            _G.LibDBIconTooltip, _G.SettingsTooltip,
            QuestScrollFrame and QuestScrollFrame.StoryTooltip,
            QuestScrollFrame and QuestScrollFrame.CampaignTooltip)
        for i = 1, #tips do
            _ttHook(tips[i])
        end
        if SharedTooltip_SetBackdropStyle then
            -- Deferred: SharedTooltip_SetBackdropStyle can fire from secure Blizzard code
            -- (casting bar, combat UI); a synchronous _ttSkin in the hook would taint the call stack (BackdropTemplate OnLoad propagates to CastingBarFrame).
            hooksecurefunc("SharedTooltip_SetBackdropStyle", function(tt)
                C_Timer.After(0, function() _ttSkin(tt) end)
            end)
        end
        if GameTooltipStatusBar then
            local sbBg = GameTooltipStatusBar:CreateTexture(nil, "BACKGROUND")
            sbBg:SetAllPoints(); sbBg:SetColorTexture(0, 0, 0, 0.5)
            GameTooltipStatusBar:ClearAllPoints()
            GameTooltipStatusBar:SetPoint("BOTTOMLEFT", _GameTooltip, "BOTTOMLEFT", 1, 1)
            GameTooltipStatusBar:SetPoint("BOTTOMRIGHT", _GameTooltip, "BOTTOMRIGHT", -1, 1)
            _sbInset = 1  -- _ttSkin moves it clear of rounded corners on the next show
            -- Texture + height (the Show Health Strip cog); unset keeps UI-StatusBar at 3px.
            EllesmereUI._applyTooltipHealthStripStyle(true)
        end
        -- The skin's layers stay once made, so they are made here, before any
        -- show. A tooltip already up as the hooks go in gets no OnShow until it
        -- hides, and a first show the pass skips (an anchor whose layout cannot
        -- be read) gets none either: until its first hide, Blizzard's own
        -- restyle, such a tooltip showed Blizzard's border and background. So
        -- a tooltip up now takes the whole show pass, and the game tooltip,
        -- shown in every session, takes the skin while hidden.
        for i = 1, #tips do
            local tt = tips[i]
            local ok, shown = pcall(tt.IsShown, tt)
            if ok and not (_isSecret and _isSecret(shown)) and shown then
                _ttOnShow(tt)
            elseif tt == _GameTooltip then
                _ttSkin(tt)
            end
        end
    end

    -- Tooltip DATA additions: class-colored names, player-title control, M+ score,
    -- item level (via _ttUnitColor) and accent spell/macro titles. Each has its own
    -- toggle (tooltipPlayerTitles/tooltipMythicScore/tooltipItemLevel/accentReskinElements),
    -- gated by the customTooltips master (PLAYER_LOGIN calls this only when _enabled()),
    -- so disabling the reskin stops every tooltip option too. Idempotent: safe for the live re-apply path to call again.
    local _ttDataInited = false
    local function _ttInitData()
        if _ttDataInited then return end
        _ttDataInited = true
        -- Clear the recorded identity on hide so a late inspect result can never append to a closed/switched tooltip. HookScript (never SetScript) keeps the secure OnHide handler intact.
        _GameTooltip:HookScript("OnHide", function() _tipShownGUID = nil end)
        -- A fading tooltip no longer shows its unit either. Blizzard's own unit
        -- frames fade it with its info kept (UnitFrame_OnLeave), where the
        -- primary-info test in _onInspectReady cannot tell; and the dwell drops
        -- a request for a unit the cursor has left.
        if _GameTooltip.FadeOut then
            hooksecurefunc(_GameTooltip, "FadeOut", function() _tipShownGUID = nil end)
        end
        -- Item level inspect pacing starts at login, so the request history from other
        -- addons is already being tracked before the first hover.
        if not EllesmereUIDB or EllesmereUIDB.tooltipItemLevel ~= false then _insp.Activate() end
        -- Accent-color the title line for spells/macros (not items or units)
        local function _ttAccentTitle(tt)
            if tt ~= _GameTooltip or tt:IsForbidden() or not _accentEnabled() then return end
            if not _nameL1 then _nameL1 = _G.GameTooltipTextLeft1 end
            if _nameL1 then
                local r,g,b=_getElementColor(); _nameL1:SetTextColor(r,g,b)
            end
        end
        if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
            TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, _ttUnitColor)
            TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Spell, _ttAccentTitle)
            TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Macro, _ttAccentTitle)
        else
            _GameTooltip:HookScript("OnTooltipSetUnit", _ttUnitColor)
            _GameTooltip:HookScript("OnTooltipSetSpell", _ttAccentTitle)
        end
    end

    -- Back-compat full init (data + visual), used by the live re-apply path.
    local function _ttInit() _ttInitData(); _ttInitVisual() end

    -- Context menu skinning. Deliberately NOT memoised per frame: menu frames are
    -- pooled, so Blizzard hands the same frame back for the next menu and rebuilds
    -- its textures from the new description, silently undoing our background --
    -- an "already skinned" flag would skip reuse and leave Blizzard's background
    -- under our border. _menuSkinFrame is idempotent (skips owned regions,
    -- re-anchors relative to the frame, nothing accumulates), so running every pass self-heals reuse.

    -- Corner Radius of Blizzard's context menus: the popups' own setting
    -- (popupMenuBorderCornerRadius; owner 2026-11-30). Blizzard's background
    -- texture cannot take a mask here (an open menu's frame refuses new
    -- regions), so a rounded menu hides it (alpha 0) and draws the same color
    -- on a frame of ours, one per pooled menu frame, built once, rounded with
    -- the configured border. At radius 0, on a style that does not round, or
    -- with the reskin off, Blizzard's recolored background shows as before.
    local _menuRoundTex = {}
    local function _menuRound(frame)
        local d = GetFFD(frame)
        local db = EllesmereUIDB or {}
        local radius = tonumber(db.popupMenuBorderCornerRadius) or 0
        local body = d.roundBody
        -- The level read doubles as the restriction probe (_applyConfiguredBorder's).
        local okLvl, level = pcall(frame.GetFrameLevel, frame)
        if not (okLvl and radius > 0 and d.configBorder
                and EllesmereUI.RoundedStyleOK(db.popupMenuBorderTexture or "solid")) then
            if body then
                _roundConfiguredBorder(body, "popupMenu", nil, 0)
                body:Hide()
            end
            return false
        end
        if not body then
            body = CreateFrame("Frame", nil, frame)
            body:SetAllPoints(frame)
            body:EnableMouse(false)
            -- To the edge: the border draws over it (see _roundConfiguredBorder).
            local bg = body:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(body)
            d.roundBody, d.roundBg = body, bg
        end
        -- The border the rounding reads (_roundConfiguredBorder looks it up on its owner).
        GetFFD(body).configBorder = d.configBorder
        body:SetFrameLevel(level)
        local RS = EllesmereUI.RESKIN
        d.roundBg:SetColorTexture(RS.BG_R, RS.BG_G, RS.BG_B, 1)
        d.roundBg:SetAlpha(RS.CTX_ALPHA)
        body:Show()
        _menuRoundTex[1] = d.roundBg
        _roundConfiguredBorder(body, "popupMenu", _menuRoundTex, radius)
        _menuRoundTex[1] = nil
        return true
    end

    local function _menuSkinFrame(frame)
        if not frame or frame:IsForbidden() then return end
        if not _pmEnabled() then
            -- A pooled frame rounded before the reskin went off shows Blizzard's own again.
            local d = FFD[frame]
            if d and d.roundBody then d.roundBody:Hide() end
            return
        end
        if ns.WSkin and ns.WSkin.IsEmbeddedDropdownMenu and ns.WSkin.IsEmbeddedDropdownMenu(frame) then return end
        _applyConfiguredBorder(frame, "popupMenu", 1)
        local RS = EllesmereUI.RESKIN
        local alpha = _menuRound(frame) and 0 or RS.CTX_ALPHA
        -- Plain textures only (a mask texture answers IsObjectType("Texture") too).
        -- The background fills to the frame's edge and the border draws over it,
        -- growing inward (owner 2026-11-30; it stopped 1 in, which left the
        -- see-through border a pixel outside the box).
        for i = 1, _select("#", frame:GetRegions()) do
            local region = _select(i, frame:GetRegions())
            if region and region:GetObjectType() == "Texture" and not GetFFD(region).owned then
                region:SetColorTexture(RS.BG_R, RS.BG_G, RS.BG_B, 1)
                region:SetAlpha(alpha)
                region:ClearAllPoints()
                region:SetAllPoints(frame)
            end
        end
    end

    local function _menuOnOpen(manager, _, menuDescription)
        if not _pmEnabled() then return end
        -- Defer out of the secure context: this post-hook runs inside Blizzard's
        -- protected menu pipeline, so touching Blizzard objects here taints action bar buttons.
        --
        -- NEVER use menuDescription:AddMenuAcquiredCallback(): deferring the REGISTRATION
        -- doesn't help -- it plants an insecure Lua function that Blizzard itself CALLS
        -- from its pipeline, tainting the pipeline that builds the menu AND owns entry
        -- click handlers. Observed failure: right-click Whisper opened the chat edit box
        -- with a SECRET target name; the tainted ChatFrameUtil.OpenChat write made
        -- Blizzard's own ChatFrameEditBoxMixin:OnUpdate refuse SetText every frame (the terminating setText=0 never ran).
        --
        -- Self-owned staggered passes instead: fetch the menu frame from the manager and
        -- skin it ourselves, handing Blizzard nothing. Extra passes cover submenus and pooled frames acquired shortly after open.
        local function skinOpenMenu()
            local menu = manager.GetOpenMenu and manager:GetOpenMenu()
            if menu then
                _menuSkinFrame(menu)
            end
        end
        C_Timer.After(0, skinOpenMenu)
        C_Timer.After(0.05, skinOpenMenu)
        C_Timer.After(0.15, skinOpenMenu)
    end

    -- Submenu coverage via the style mixin. The manager hooks above only ever
    -- see the ROOT menu: GetOpenMenu returns the root even during a flyout, a
    -- submenu frame is a parentless SIBLING of the root, and hovering a submenu
    -- parent fires neither OpenMenu nor OpenContextMenu. Blizzard instead styles
    -- every menu level through one code path (Menu.lua, MenuManagerMixin:AcquireMenu ->
    -- SecureGenerate: Mixin(proxy, menuDescription:GetMenuMixin()); proxy:Generate()).
    -- GetMenuMixin() resolves to the GLOBAL MenuStyle1Mixin (MenuStyle2Mixin for
    -- WowStyle2), and the Mixin() copy happens at every open, so a hooksecurefunc
    -- on the mixin's Generate is copied onto each menu frame and hands us that
    -- exact frame as self -- root and every flyout, no frame ID needed.
    --
    -- NOT the AddMenuAcquiredCallback mistake: that callback is an insecure closure
    -- invoked BARE (Menu.lua 2354, no securecallfunction) in the same execution that
    -- builds entry click handlers. Here containment is double: hooksecurefunc's contract keeps
    -- hook taint from propagating into the calling execution (so the Mixin() copy
    -- stays secure), and Blizzard wraps this call site in securecallfunction because
    -- addon-supplied menu mixins are an anticipated input (see MenuUtil.lua's
    -- GetDefaultContextMenuMixin override). NEVER ASSIGN into the mixin table
    -- (plants a tainted function) -- hooksecurefunc only.
    --
    -- The hook only collects and schedules; skinning runs from our own timer after
    -- the secure execution finishes. While a menu is open the compositor replaces
    -- the frame's metatable and disallows CreateTexture/CreateFontString/CreateLine,
    -- so only the EXISTING background region may be recolored -- already how _menuSkinFrame operates.
    local _stylePending, _styleArmed = {}, false
    local function _styleFlush()
        _styleArmed = false
        for i = #_stylePending, 1, -1 do
            local f = _stylePending[i]
            _stylePending[i] = nil
            -- _menuSkinFrame re-checks IsForbidden and the enable toggle.
            _menuSkinFrame(f)
        end
    end
    local function _onStyleGenerate(menuFrame)
        _stylePending[#_stylePending + 1] = menuFrame
        if not _styleArmed then
            _styleArmed = true
            C_Timer.After(0, _styleFlush)
        end
    end

    local function _menuInit()
        if not _G.Menu or not _G.Menu.GetManager then return end
        local mgr = _G.Menu.GetManager()
        if not mgr then return end
        hooksecurefunc(mgr, "OpenMenu", function(self, ownerRegion, menuDescription)
            _menuOnOpen(self, ownerRegion, menuDescription)
        end)
        hooksecurefunc(mgr, "OpenContextMenu", function(self, ownerRegion, menuDescription)
            _menuOnOpen(self, ownerRegion, menuDescription)
        end)
        if _G.MenuStyle1Mixin and type(_G.MenuStyle1Mixin.Generate) == "function" then
            hooksecurefunc(_G.MenuStyle1Mixin, "Generate", _onStyleGenerate)
        end
        if _G.MenuStyle2Mixin and type(_G.MenuStyle2Mixin.Generate) == "function" then
            hooksecurefunc(_G.MenuStyle2Mixin, "Generate", _onStyleGenerate)
        end
    end

    local _popupRoundTex = {}
    -- The popups' buttons round (unless Rounded Buttons is off, below), at a radius of their own whatever the
    -- popup's (owner 2026-11-30: "force both the window skin buttons and popup
    -- buttons to have rounded corners and don't make it follow anything
    -- anymore"): the fill and the hover are the body, so the hover never
    -- shows past the corners, and the button border is the ring on a style
    -- that rounds; on any other (Pixels, whose art turns its own corner) the
    -- ring stays as drawn. The border frame sits over the button
    -- (_applyConfiguredBorder), so the hover draws under it. The static
    -- popups, the LFG queue popup and the role check share it.
    -- Rounded Buttons off (roundedButtons = false, owner 2026-12-01): square
    -- buttons, the window skins' too; read at every popup show.
    local POPUP_BUTTON_RADIUS = 4
    local _popupBtnTex = {}
    local function _roundPopupButton(btn)
        local d = GetFFD(btn)
        _popupBtnTex[1], _popupBtnTex[2] = d.bg, d.hov
        local radius = (EllesmereUIDB and EllesmereUIDB.roundedButtons == false) and 0 or POPUP_BUTTON_RADIUS
        _roundConfiguredBorder(btn, "popupMenuButton", _popupBtnTex, radius, true)
        _popupBtnTex[1], _popupBtnTex[2] = nil, nil
    end
    -- A popup's buttons, found once and kept in its frame data: Blizzard's
    -- dialogs hold them as ButtonContainer.Button1-4 and ExtraButton (globals
    -- <name>Button1-4, <name>ExtraButton) with no button1 key, which only the
    -- options preview's sample has. Every pass over the buttons (the skin, the
    -- recap hook, the color re-sync on each show) walks this one list.
    local function _popupButtons(popup)
        local d = GetFFD(popup)
        local list = d.buttons
        if list then return list end
        list = {}
        local name = popup.GetName and popup:GetName()
        local box = popup.ButtonContainer
        for i = 1, 4 do
            local b = popup["button" .. i] or (box and box["Button" .. i]) or (name and _G[name .. "Button" .. i])
            if b then list[#list + 1] = b end
        end
        local extra = popup.extraButton or popup.ExtraButton or (name and _G[name .. "ExtraButton"])
        if extra then list[#list + 1] = extra end
        d.buttons = list
        return list
    end

    local function _popupSkin(popup)
        if not popup or popup:IsForbidden() then return end
        if not _pmEnabled() then return end
        -- Plain textures only (GetObjectType, not IsObjectType: a mask texture
        -- answers IsObjectType("Texture") too). The Corner Radius mask is a
        -- region of the popup made on its first show; wiping its art on the
        -- next show took the background away on every later popup (owner
        -- report 2026-11-30).
        for i = 1, _select("#", popup:GetRegions()) do
            local r = _select(i, popup:GetRegions())
            if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned then
                r:SetTexture(nil)
                if r.SetAtlas then r:SetAtlas("") end
            end
        end
        if popup.BG then popup.BG:SetAlpha(0) end
        if popup.NineSlice then popup.NineSlice:SetAlpha(0) end
        if not GetFFD(popup).bg then
            local RS = EllesmereUI.RESKIN
            GetFFD(popup).bg = popup:CreateTexture(nil, "BACKGROUND", nil, -8)
            GetFFD(popup).bg:SetAllPoints()
            GetFFD(popup).bg:SetColorTexture(RS.BG_R, RS.BG_G, RS.BG_B, RS.QT_ALPHA)
            GetFFD(GetFFD(popup).bg).owned = true
            if not _PP then _PP = EllesmereUI and EllesmereUI.PP end
            if _PP and _PP.CreateBorder then
                _PP.CreateBorder(popup, 1, 1, 1, RS.BRD_ALPHA, 1, "OVERLAY", 7)
            end
        end
        GetFFD(popup).bg:Show()
        _applyConfiguredBorder(popup, "popupMenu", 1)
        -- Corner Radius (popupMenuBorderCornerRadius): our background and the
        -- configured border only (one shared list, read during the call).
        _popupRoundTex[1] = GetFFD(popup).bg
        _roundConfiguredBorder(popup, "popupMenu", _popupRoundTex)
        _popupRoundTex[1] = nil
        for _, btn in ipairs(_popupButtons(popup)) do
            if btn and not GetFFD(btn).skinned then
                GetFFD(btn).skinned = true
                local regions = { btn:GetRegions() }
                for j = 1, #regions do
                    local r = regions[j]
                    if r and r:GetObjectType() == "Texture" and r ~= btn:GetFontString() then
                        r:SetTexture(nil)
                        if r.SetAtlas then r:SetAtlas("") end
                    end
                end
                local btnBg = btn:CreateTexture(nil, "BACKGROUND", nil, -6)
                btnBg:SetAllPoints()
                GetFFD(btnBg).owned = true
                GetFFD(btn).bg = btnBg
                -- 5% white wash; the HIGHLIGHT layer only renders while the button is enabled and hovered.
                local hov = btn:CreateTexture(nil, "HIGHLIGHT")
                hov:SetColorTexture(1, 1, 1, 0.05)
                hov:SetAllPoints()
                GetFFD(hov).owned = true
                GetFFD(btn).hov = hov

                -- Mirror Blizzard's enabled/disabled state so buttons visibly dim when locked out (e.g. Release in boss combat).
                local function _euiRefreshEnabled(self)
                    local fs = self:GetFontString()
                    local enabled = (self.IsEnabled and self:IsEnabled()) and true or false
                    if fs then
                        if enabled then
                            -- Native mode enabled color is white.
                            if _elementColorMode() == "native" then
                                fs:SetTextColor(1, 1, 1, 1)
                            else
                                local r, g, b = _getElementColor()
                                fs:SetTextColor(r, g, b, 1)
                            end
                        else
                            fs:SetTextColor(0.4, 0.4, 0.4, 1)
                        end
                    end
                    if GetFFD(self).bg then
                        GetFFD(self).bg:SetAlpha(enabled and 1 or 0.5)
                    end
                end
                GetFFD(btn).refreshEnabled = _euiRefreshEnabled
                btn:HookScript("OnEnable",  _euiRefreshEnabled)
                btn:HookScript("OnDisable", _euiRefreshEnabled)
                _euiRefreshEnabled(btn)
            end
            if btn then
                local c = EllesmereUIDB and EllesmereUIDB.popupMenuButtonBackgroundColor or { r=.1,g=.1,b=.1,a=.8 }
                if GetFFD(btn).bg then GetFFD(btn).bg:SetColorTexture(c.r, c.g, c.b, c.a == nil and .8 or c.a) end
                _applyConfiguredBorder(btn, "popupMenuButton", 1)
                _roundPopupButton(btn)
            end
        end

        -- Hook UpdateRecapButton once per popup to keep our per-button enabled visual in sync with Blizzard's enable/disable swaps.
        if popup.UpdateRecapButton and not GetFFD(popup).recapHooked then
            GetFFD(popup).recapHooked = true
            hooksecurefunc(popup, "UpdateRecapButton", function(self)
                for _, b in ipairs(_popupButtons(self)) do
                    local fn = GetFFD(b).refreshEnabled
                    if fn then fn(b) end
                end
            end)
        end

        -- Every show: each button's enabled state and its Element & Text Color
        -- again (a popup shown already disabled; a color picked since its last show).
        for _, b in ipairs(_popupButtons(popup)) do
            local fn = GetFFD(b).refreshEnabled
            if fn then fn(b) end
        end
        local eb = popup.editBox or (popup.GetName and _G[popup:GetName() .. "EditBox"])
        if eb and not GetFFD(eb).skinned then
            GetFFD(eb).skinned = true
            -- Never strip this box's Texture regions: the template declares none, so they
            -- are the engine's own (its blinking caret among them), and SetTexture(nil)
            -- erases them for the session.
            -- Midnight edit boxes carry their art on a NineSlice child.
            if eb.NineSlice and eb.NineSlice.SetAlpha then
                eb.NineSlice:SetAlpha(0)
            end
            -- 6px left padding: box edge extends, text stays put.
            if EllesmereUI._WSkinPadInput then EllesmereUI._WSkinPadInput(eb) end
            local ebBg = eb:CreateTexture(nil, "BACKGROUND", nil, -6)
            ebBg:SetAllPoints()
            ebBg:SetColorTexture(0.05, 0.05, 0.05, 0.9)
            GetFFD(ebBg).owned = true
            -- Border matching the popup buttons: accent, or white in native.
            local borderR, borderG, borderB = 1, 1, 1
            if _elementColorMode() ~= "native" then
                borderR, borderG, borderB = _getElementColor()
            end
            if not _PP then _PP = EllesmereUI and EllesmereUI.PP end
            if _PP and _PP.CreateBorder then
                _PP.CreateBorder(eb, borderR, borderG, borderB, 0.5, 1, "OVERLAY", 7)
            end
        end
    end

    local function _popupInit()
        for i = 1, STATICPOPUP_NUMDIALOGS or 4 do
            local popup = _G["StaticPopup" .. i]
            if popup then
                popup:HookScript("OnShow", function(self) _popupSkin(self) end)
            end
        end
    end

    ---------------------------------------------------------------------------
    --  Resurrect Accept Glow (resurrectAcceptGlow, default OFF)
    --  Pulsating border around button1 of the RESURRECT StaticPopups. Runs only
    --  while reskinPopupsMenus is on too (its options row greys out under it).
    --  Zero cost until first enable: no hooks or frames exist before then. The
    --  overlay is our own frame (state in FFD); the pulse is a C-side Alpha AnimationGroup, so no per-frame Lua.
    ---------------------------------------------------------------------------
    local RES_WHICH = {
        RESURRECT             = true,
        RESURRECT_NO_SICKNESS = true,
        RESURRECT_NO_TIMER    = true,
    }
    local _resGlowHooked = false

    local function _resGlowEnabled()
        local db = EllesmereUIDB
        return db and db.resurrectAcceptGlow and db.reskinPopupsMenus ~= false or false
    end

    local function _resGlowButton(popup)
        return popup.button1
            or (popup.GetName and popup:GetName() and _G[popup:GetName() .. "Button1"])
    end

    -- Addon-owned overlay 3px outside the button, built once per button on first glow; state lives in FFD, never on the Blizzard frame.
    local function _resGlowGet(btn)
        local d = GetFFD(btn)
        if not d.resGlow then
            local ov = CreateFrame("Frame", nil, btn)
            ov:SetPoint("TOPLEFT", btn, "TOPLEFT", -3, 3)
            ov:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 3, -3)
            ov:SetFrameLevel(btn:GetFrameLevel() + 5)
            ov:Hide()
            if not _PP then _PP = EllesmereUI and EllesmereUI.PP end
            if _PP and _PP.CreateBorder then
                _PP.CreateBorder(ov, 1, 1, 1, 1, 2, "OVERLAY", 7)
            end
            local ag = ov:CreateAnimationGroup()
            ag:SetLooping("BOUNCE")
            local pulse = ag:CreateAnimation("Alpha")
            pulse:SetFromAlpha(1); pulse:SetToAlpha(0.15)
            pulse:SetDuration(0.7); pulse:SetSmoothing("IN_OUT")
            d.resGlow = ov
            d.resGlowAG = ag
        end
        return d.resGlow, d.resGlowAG
    end

    local function _resGlowStart(btn)
        local ov, ag = _resGlowGet(btn)
        if not ov then return end
        -- Color resolved every start so re-shows follow the current element color setting (same source as the popup skin).
        local EG = EllesmereUI.ELLESMERE_GREEN
        if _PP and _PP.SetBorderColor then
            if _accentEnabled() and EG then
                _PP.SetBorderColor(ov, EG.r, EG.g, EG.b, 1)
            else
                _PP.SetBorderColor(ov, 1, 1, 1, 1)
            end
        end
        ov:SetAlpha(1)
        ov:Show()
        if ag and not ag:IsPlaying() then ag:Play() end
    end

    -- Raw FFD read (not GetFFD): stopping must never allocate state for a button that never glowed.
    local function _resGlowStop(btn)
        local d = btn and FFD[btn]
        local ov = d and d.resGlow
        if ov then
            if d.resGlowAG then d.resGlowAG:Stop() end
            ov:Hide()
        end
    end

    local function _resGlowRefresh(popup)
        local btn = _resGlowButton(popup)
        if not btn then return end
        if _resGlowEnabled() and RES_WHICH[popup.which] and popup:IsShown() then
            _resGlowStart(btn)
        else
            _resGlowStop(btn)
        end
    end

    local function _resGlowRefreshAll()
        for i = 1, STATICPOPUP_NUMDIALOGS or 4 do
            local popup = _G["StaticPopup" .. i]
            if popup and not popup:IsForbidden() then _resGlowRefresh(popup) end
        end
    end

    -- Install OnShow/OnHide hooks once. Hooks cannot be uninstalled, so they self-gate (OnShow early-returns when off, OnHide is a raw weak-table lookup); never called before the first enable.
    local function _resGlowInit()
        if _resGlowHooked then return end
        _resGlowHooked = true
        for i = 1, STATICPOPUP_NUMDIALOGS or 4 do
            local popup = _G["StaticPopup" .. i]
            if popup then
                popup:HookScript("OnShow", function(self)
                    if not _resGlowEnabled() then return end
                    _resGlowRefresh(self)
                end)
                popup:HookScript("OnHide", function(self)
                    _resGlowStop(_resGlowButton(self))
                end)
            end
        end
    end

    -- Options-panel entry point: installs hooks on first enable and syncs visible popups on any flip, so no reload is needed.
    EllesmereUI._EnsureResurrectGlow = function()
        if _resGlowEnabled() then _resGlowInit() end
        if _resGlowHooked then _resGlowRefreshAll() end
        if EllesmereUI._repaintPopupPreview then EllesmereUI._repaintPopupPreview() end
    end

    do
        local f = CreateFrame("Frame")
        f:RegisterEvent("PLAYER_LOGIN")
        f:SetScript("OnEvent", function(self)
            self:UnregisterAllEvents()
            -- customTooltips is the master for ALL EUI tooltip handling (visual reskin
            -- AND data additions); off leaves tooltips alone, matching the grayed-out
            -- options. Context menu/static popup reskins (reskinPopupsMenus) and
            -- per-window reskins use their own keys, seeded from the old master once by the
            -- blizzskin_reskin_master_split_v1 migration at parent ADDON_LOADED.
            if _enabled() then
                _ttInitData()
                _ttInitVisual()
            end
            if EllesmereUI.SyncAuraTooltipSkin then EllesmereUI.SyncAuraTooltipSkin() end
            if _pmEnabled() then
                _menuInit()
                _popupInit()
            end
            -- Independent of both reskin masters. Default OFF; disabled users pay only this boolean check (no hooks, no frames).
            if _resGlowEnabled() then
                _resGlowInit()
            end
        end)
    end
    EllesmereUI._initTooltipSkins = function() _ttInit(); _menuInit(); _popupInit() end

    ---------------------------------------------------------------------------
    --  Options header sample (Blizzard Skins+ > Tooltips & Menus)
    --  A unit tooltip of our own, dressed by the live skin and font passes.
    --  Its lines follow the Tooltip Extras the way _ttUnitColor and
    --  _ttLineColors write them, from the player's own unit (never secret)
    --  plus a fixed M+ score and mount. Built the first time the page asks;
    --  no events, no OnUpdate.
    ---------------------------------------------------------------------------
    local _pv = {}  -- tt, strip, parent, place
    local _PV_SCORE = 2850
    local _PV_MOUNT_SPELL = 458  -- Brown Horse

    local function _pvLine(tt, text, c)
        if c then tt:AddLine(text, c.r, c.g, c.b) else tt:AddLine(text, 1, 1, 1) end
    end

    local function _pvPaint()
        local tt, parent = _pv.tt, _pv.parent
        if not tt then return end
        local db = EllesmereUIDB or {}
        local on = _enabled()
        -- Extras exist only under the reskin, as on the live tooltip.
        local x = on and db or {}
        local L = EllesmereUI.L
        if _pv.place then _pv.place(tt) end
        -- SetOwner clears the lines and re-owns the tooltip after the header was hidden.
        tt:SetOwner(parent, "ANCHOR_NONE")

        local _, classFile = UnitClass("player")
        local cc = classFile and _RAID_CC and _RAID_CC[classFile]
        local name = UnitName("player") or ""
        local title = (not on or x.tooltipPlayerTitles) and UnitPVPName("player")
        if title and _isSecret and _isSecret(title) then title = nil end
        local line1 = (title and title ~= "") and title or name
        if x.tooltipAFKTag then line1 = line1 .. " " .. GRAY_FONT_COLOR:WrapTextInColorCode(CHAT_FLAG_AFK) end
        _pvLine(tt, line1, on and cc or nil)

        -- Without a guild (or with a secret one) Blizzard's own words stand in, uncolored.
        local gName, gRank = GetGuildInfo("player")
        local inGuild = gName and not (_isSecret and (_isSecret(gName) or _isSecret(gRank)))
        if not inGuild then gName, gRank = GUILD, RANK end
        if x.tooltipShowGuildRank then gName = gName .. " [" .. (gRank or RANK) .. "]" end
        _pvLine(tt, gName, inGuild and x.tooltipGuildmateColor and ChatTypeInfo.GUILD or nil)

        -- Level line as _ttLineColors leaves it: compact, or the number colored by difficulty.
        local lvl, race = UnitEffectiveLevel("player"), UnitRace("player") or ""
        if _isSecret and _isSecret(lvl) then lvl = 0 end
        local r, g, b
        if x.tooltipLevelColor and EllesmereUI.GetLevelColor then r, g, b = EllesmereUI.GetLevelColor("player", lvl, true) end
        if x.tooltipCompactLevel then
            _pvLine(tt, EllesmereUI.ColorText(lvl, r, g, b) .. " " .. race)
        else
            local text = UNIT_TYPE_LEVEL_TEMPLATE:format(lvl, race)
            if r then text = text:gsub("%d+", EllesmereUI.ColorText("%0", r, g, b), 1) end
            _pvLine(tt, text)
        end

        local className = UnitClass("player") or ""
        local spec
        local idx = C_SpecializationInfo and C_SpecializationInfo.GetSpecialization()
        if idx then spec = select(2, C_SpecializationInfo.GetSpecializationInfo(idx)) end
        _pvLine(tt, spec and (spec .. " " .. className) or className, x.tooltipClassLineColor and cc or nil)

        local _, faction = UnitFactionGroup("player")
        if faction then _pvLine(tt, faction, x.tooltipFactionColor and _FACTION_CC[faction] or nil) end

        -- No Mythic+ on WoW Forever: the live line never shows there (no score above 0).
        if on and db.tooltipMythicScore ~= false and not EllesmereUI.IS_FOREVER
            and C_PlayerInfo and C_PlayerInfo.GetPlayerMythicPlusRatingSummary then
            local sc = C_ChallengeMode and C_ChallengeMode.GetDungeonScoreRarityColor
                and C_ChallengeMode.GetDungeonScoreRarityColor(_PV_SCORE)
            tt:AddDoubleLine(L("M+ Score:"), _PV_SCORE, 1, 1, 1, sc and sc.r or 1, sc and sc.g or 1, sc and sc.b or 1)
        end
        local mount = x.tooltipShowMount and C_Spell.GetSpellName(_PV_MOUNT_SPELL)
        if mount then
            tt:AddDoubleLine(L("Mount:"), mount .. " |TInterface\\RaidFrame\\ReadyCheck-Ready:0|t", 1, 1, 1, 1, 1, 1)
        end
        if x.tooltipShowTarget then
            tt:AddDoubleLine(L("Targeting:"), L("You"), 1, 1, 1, 0.1, 1, 0.1)
        end
        if on and db.tooltipItemLevel ~= false then
            local _, equipped = GetAverageItemLevel()
            if equipped and equipped > 0 then
                tt:AddDoubleLine(L("Item Level:"), math.floor(equipped), 1, 1, 1, 1, 1, 1)
            end
        end

        -- The look: the live skin and fonts, or Blizzard's own frame and fonts
        -- with the reskin off (a switch that waits for its reload).
        local data = GetFFD(tt)
        if on then
            if data.bg then data.bg:Show() end
            if data.configBorder then data.configBorder:Show() end
            _ttSkin(tt)
            _ttFonts(tt)
        else
            if tt.NineSlice then tt.NineSlice:SetAlpha(1) end
            if data.bg then data.bg:Hide() end
            if data.configBorder then data.configBorder:Hide() end
            if data.round then data.round:SetShown(false) end
            local nm = tt:GetName()
            for i = 1, tt:NumLines() do
                local left, right = _G[nm .. "TextLeft" .. i], _G[nm .. "TextRight" .. i]
                if left then left:SetFontObject(i == 1 and GameTooltipHeaderText or GameTooltipText) end
                if right then right:SetFontObject(GameTooltipText) end
            end
        end
        tt:Show()

        -- Health strip: inside the bottom edge under the reskin, styled by the
        -- live strip's own pass; Blizzard's bar below the tooltip without it.
        local strip = _pv.strip
        local below = 0
        if db.tooltipHideHealthStrip == false then
            if not strip then
                strip = CreateFrame("StatusBar", nil, tt)
                strip:SetMinMaxValues(0, 1)
                strip.bg = strip:CreateTexture(nil, "BACKGROUND")
                strip.bg:SetAllPoints()
                strip.bg:SetColorTexture(0, 0, 0, 0.5)
                _pv.strip = strip
            end
            strip:SetValue(1)
            strip:ClearAllPoints()
            if on then
                local x = _ttStripInset(tt)
                strip:SetPoint("BOTTOMLEFT", tt, "BOTTOMLEFT", x, 1)
                strip:SetPoint("BOTTOMRIGHT", tt, "BOTTOMRIGHT", -x, 1)
                strip:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
                strip:SetHeight(3)
                strip.bg:Show()
                if EllesmereUI._applyTooltipHealthStripStyle then EllesmereUI._applyTooltipHealthStripStyle(nil, strip) end
            else
                strip:SetPoint("TOPLEFT", tt, "BOTTOMLEFT", 2, -1)
                strip:SetPoint("TOPRIGHT", tt, "BOTTOMRIGHT", -2, -1)
                strip:SetStatusBarTexture("Interface\\TargetingFrame\\UI-TargetingFrame-BarFill")
                strip:SetHeight(8)
                strip.bg:Hide()
                below = 9
            end
            local c = cc or HIGHLIGHT_FONT_COLOR
            strip:SetStatusBarColor(c.r, c.g, c.b)
            strip:Show()
        elseif strip then
            strip:Hide()
        end
        if _pv.place then _pv.place(tt, tt:GetWidth(), tt:GetHeight() + below) end
    end

    -- A write on the Tooltips page: the shown sample paints again.
    EllesmereUI._repaintTooltipPreview = function()
        local p = _pv.tt and _pv.tt:GetParent()
        if p and p:IsVisible() then _pvPaint() end
    end

    -- Shows the sample under parent and paints it. place(tt) runs before the
    -- paint (scale it), place(tt, w, h) after it (anchor it, size the header).
    function EllesmereUI.ShowTooltipPreview(parent, place)
        if not _pv.tt then
            _pv.tt = CreateFrame("GameTooltip", "EllesmereUITooltipPreview", parent, "SharedTooltipTemplate")
            _pv.tt:SetClampedToScreen(false)
        end
        local tt = _pv.tt
        tt:SetParent(parent)
        tt:SetFrameStrata(parent:GetFrameStrata())
        tt:SetFrameLevel(parent:GetFrameLevel() + 5)
        _pv.parent, _pv.place = parent, place
        _pvPaint()
        return tt
    end

    -- Popup sample: Blizzard's resurrect dialog in its own words, dressed by
    -- _popupSkin and the resurrect glow like a live StaticPopup. Without the
    -- reskin since login it keeps Blizzard's dialog art; switched off later it
    -- dims, as the live popups wait for the reload.
    local _pp = {}  -- f, place, w / h (the sample's size in units), k (pixels per unit last sized at)

    local function _ppButton(f, text)
        local b = CreateFrame("Button", nil, f)
        b:SetSize(128, 21)
        b:EnableMouse(false)
        b:SetNormalTexture("Interface\\Buttons\\UI-DialogBox-Button-Up")
        b:GetNormalTexture():SetTexCoord(0, 1, 0, 0.71875)
        b:SetNormalFontObject(GameFontNormal)
        b:SetText(text)
        return b
    end

    -- The sample on whole physical pixels at its scale (the options header
    -- hangs its top left on one): an even width, so the buttons' centre line
    -- sits on a pixel, a whole height, the buttons' size and spots whole.
    -- Written again only when the scale changes.
    local function _ppWhole(f)
        local perfect = EllesmereUI.PP and EllesmereUI.PP.perfect
        local es = f:GetEffectiveScale()
        if not (perfect and perfect > 0 and es and es > 0) then return end
        local k = es / perfect
        if _pp.k == k then return end
        _pp.k = k
        local function Px(v) return math.floor(v * k + 0.5) / k end
        f:SetSize(2 * math.floor(_pp.w * k / 2 + 0.5) / k, Px(_pp.h))
        local bw, bh, gap, lift = Px(128), Px(21), Px(6), Px(16)
        f.button1:SetSize(bw, bh)
        f.button1:ClearAllPoints()
        f.button1:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -gap, lift)
        f.button2:SetSize(bw, bh)
        f.button2:ClearAllPoints()
        f.button2:SetPoint("BOTTOMLEFT", f, "BOTTOM", gap, lift)
    end

    -- The buttons' borders snap again where the sample now stands (the
    -- header moves it with no show or size change of the border).
    local function _ppResnap(f)
        local WS = ns.WSkin
        if not (WS and WS.PixelSnap) then return end
        local d1, d2 = FFD[f.button1], FFD[f.button2]
        if d1 and d1.configBorder then WS.PixelSnap(d1.configBorder, f.button1) end
        if d2 and d2.configBorder then WS.PixelSnap(d2.configBorder, f.button2) end
    end

    local function _ppPaint()
        local f = _pp.f
        if not f then return end
        if _pp.place then _pp.place(f) end
        _ppWhole(f)
        local on = _pmEnabled()
        f:Show()
        if on then _popupSkin(f) end
        _resGlowRefresh(f)
        f:SetAlpha((on or not GetFFD(f).bg) and 1 or 0.3)
        if _pp.place then _pp.place(f, f:GetWidth(), f:GetHeight()) end
        if on then _ppResnap(f) end
    end

    EllesmereUI._repaintPopupPreview = function()
        local p = _pp.f and _pp.f:GetParent()
        if p and p:IsVisible() then _ppPaint() end
    end

    -- Same contract as ShowTooltipPreview. Named: _popupSkin builds child names from it.
    function EllesmereUI.ShowPopupPreview(parent, place)
        local f = _pp.f
        if not f then
            f = CreateFrame("Frame", "EllesmereUIPopupPreview", parent)
            f.which = "RESURRECT"
            local bg = f:CreateTexture(nil, "BACKGROUND")
            bg:SetAtlas("UI-DialogBox-Background-Dark")
            bg:SetAllPoints()
            f.text = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            f.text:SetWidth(290)
            f.text:SetPoint("TOP", f, "TOP", 0, -16)
            f.text:SetText(RESURRECT_REQUEST:format(UnitName("player") or ""))
            f.button1 = _ppButton(f, ACCEPT)
            f.button1:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -6, 16)
            f.button2 = _ppButton(f, DECLINE)
            f.button2:SetPoint("BOTTOMLEFT", f, "BOTTOM", 6, 16)
            _pp.w, _pp.h = 320, 16 + f.text:GetStringHeight() + 16 + 21 + 16
            f:SetSize(_pp.w, _pp.h)
            _pp.f = f
        end
        f:SetParent(parent)
        f:SetFrameStrata(parent:GetFrameStrata())
        f:SetFrameLevel(parent:GetFrameLevel() + 5)
        _pp.place = place
        _ppPaint()
        return f
    end

    -- Mirror the tooltip skin onto the ENGINE aura tooltip (AuraButtonTooltip,
    -- the forbidden GameTooltip clone every aura container button uses -- addon
    -- hooks can never touch it directly). Build 68914 exposes global styling entry
    -- points for it: resolved DEFENSIVELY (public-env reachability is a field-verify
    -- item) and pcall'd throughout. Applied at login and from tooltip-skin setters; skin off restores the engine default style.
    function EllesmereUI.SyncAuraTooltipSkin()
        EllesmereUI._repaintTooltipPreview()
        local inb = _G.AuraContainerInbound
        if not inb then return end
        if _enabled() then
            if not inb.SetTooltipBackdrop then return end
            local cr, cg, cb, ca = EllesmereUI.GetTooltipBg()
            local _, _, _, _, legacySize = EllesmereUI.GetTooltipBorder()
            local db, size, key, color, alpha = _resolveConfiguredBorder("tooltip", legacySize)
            local info = {
                backdropInfo = {
                    bgFile = "Interface\\Buttons\\WHITE8X8",
                    insets = { left = 0, right = 0, top = 0, bottom = 0 },
                },
                centerColor = CreateColor(cr or 0, cg or 0, cb or 0, ca or 0.9),
            }
            -- Same style, size and placement as the GameTooltip border (ApplyBorderStyle,
            -- through EllesmereUI.BorderPlacement), drawn by the one backdrop the engine
            -- allows; insets keep the fill on the tooltip.
            if size > 0 then
                local tex = db.tooltipBorderTexture or "solid"
                local px = EllesmereUI.BorderPx(db.tooltipBorderThicknessPx, size, tex)
                local edgeFile = EllesmereUI.ResolveBorderTexture(tex)
                local edge, ox, oy, sx, sy
                if edgeFile then
                    edge, ox, oy, sx, sy = EllesmereUI.BorderPlacement(size, tex,
                        db.tooltipBorderOffsetX, db.tooltipBorderOffsetY,
                        db.tooltipBorderShiftX, db.tooltipBorderShiftY, "blizzardSkin", key, px)
                else
                    -- Solid: the PP line, (px or size) whole pixels inside the tooltip.
                    edgeFile = "Interface\\Buttons\\WHITE8X8"
                    edge, ox, oy, sx, sy = (px or size) * EllesmereUI.PP.mult, 0, 0, 0, 0
                end
                info.backdropInfo.edgeFile = edgeFile
                info.backdropInfo.edgeSize = edge
                info.backdropInfo.insets = { left = ox - sx, right = ox + sx, top = oy + sy, bottom = oy - sy }
                info.anchorOffsets = { left = sx - ox, right = sx + ox, top = sy + oy, bottom = sy - oy }
                info.borderColor = CreateColor(color.r, color.g, color.b, alpha)
            end
            pcall(inb.SetTooltipBackdrop, info)
        elseif inb.ResetTooltipStyle then
            pcall(inb.ResetTooltipStyle)
        end
    end

    ---------------------------------------------------------------------------
    --  LFG Queue Accept Popup: reskin + countdown timer bar
    --  Skins LFGDungeonReadyPopup the same way we skin StaticPopups, and
    --  adds an accent-colored countdown bar below the popup.
    ---------------------------------------------------------------------------
    do
        local TIMER_DURATION = 40
        local timerBar, timerText, timerEndTime

        -- Independent toggle, default on: this is a popup, not a window, so no master reskin setting (including window-skins style) governs it.
        local function IsQueueReskinOn()
            return not EllesmereUIDB or EllesmereUIDB.reskinQueuePopup ~= false
        end

        -- popup/dialog/closeBtn default to the LFG dungeon trio. The params
        -- exist so a caller can pass a different popup/dialog pair; PvP support
        -- was built on that and then SCRAPPED by maintainer call, so the LFG popup
        -- is currently the only caller and the defaults are always used.
        local function SkinQueuePopup(popup, dialog, closeBtn)
            popup = popup or LFGDungeonReadyPopup
            if not popup then return end

            -- Strip Blizzard border/decoration on popup and dialog, preserving dialog.background (the dungeon art image).
            dialog = dialog or LFGDungeonReadyDialog
            local keepTextures = {}
            if dialog and dialog.background then keepTextures[dialog.background] = true end
            if dialog and dialog.bottomArt then keepTextures[dialog.bottomArt] = true end
            -- Kept, but KNOCKED BACK. The dungeon art is dim and atmospheric so
            -- it sat behind the skin fine; the arena/BG art is bright and busy
            -- and fought it. Dimming keeps every queue type consistent (they all
            -- still show their own art) while letting the dark skin dominate.
            -- Re-applied every show: Blizzard re-sets the texture per pop.
            for _, frame in ipairs({ popup, dialog }) do
                if frame then
                    for i = 1, _select("#", frame:GetRegions()) do
                        local r = _select(i, frame:GetRegions())
                        if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned and not keepTextures[r] then
                            r:SetTexture(nil)
                            if r.SetAtlas then r:SetAtlas("") end
                        end
                    end
                    if frame.BG then frame.BG:SetAlpha(0) end
                    if frame.NineSlice then frame.NineSlice:SetAlpha(0) end
                    if frame.Border then frame.Border:SetAlpha(0) end
                end
            end

            closeBtn = closeBtn or _G.LFGDungeonReadyDialogCloseButton
            if closeBtn then
                for i = 1, _select("#", closeBtn:GetRegions()) do
                    local r = _select(i, closeBtn:GetRegions())
                    if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned then
                        r:SetAlpha(0)
                    end
                end
                if not GetFFD(closeBtn).icon then
                    local icoW, icoH = closeBtn:GetSize()
                    local ico = closeBtn:CreateTexture(nil, "OVERLAY", nil, 7)
                    ico:SetSize((icoW or 16) - 2, (icoH or 16) - 2)
                    ico:SetPoint("CENTER", closeBtn, "CENTER", -4, 4)
                    ico:SetAtlas("UI-QuestTrackerButton-Secondary-Collapse-Pressed")
                    GetFFD(ico).owned = true
                    GetFFD(closeBtn).icon = ico
                end
                GetFFD(closeBtn).icon:Show()
            end

            -- Our dark background + border (create once), anchored to the dialog (not the popup wrapper) so the skin follows if a mover addon drags LFGDungeonReadyDialog independently.
            if not GetFFD(popup).bg then
                local RS = EllesmereUI.RESKIN
                if not _PP then _PP = EllesmereUI and EllesmereUI.PP end
                local anchor = dialog or popup
                -- SIBLING, not a child. A child frame draws ABOVE its parent's
                -- own texture regions even at the same frame level, and
                -- genuinely went below it and this was invisible there.)
                --
                -- Parented to the dialog's own parent and one level down, it is
                -- a true sibling and draws underneath.
                local bgFrame = CreateFrame("Frame", nil, anchor)
                bgFrame:SetAllPoints(anchor)
                bgFrame:SetFrameLevel(math.max(1, anchor:GetFrameLevel() - 1))
                -- VISIBILITY MUST BE TIED MANUALLY. As a child of the dialog it
                -- inherited hide for free; as a SIBLING (which is what makes it
                -- draw below their art) it does not, so it survived the dialog
                -- closing and left a black box -- with the timer bar, which is
                -- parented to it, still ticking inside.
                GetFFD(popup).bgFrame = bgFrame
                GetFFD(popup).bg = bgFrame:CreateTexture(nil, "ARTWORK")
                GetFFD(popup).bg:SetAllPoints()
                GetFFD(popup).bg:SetColorTexture(RS.BG_R, RS.BG_G, RS.BG_B, RS.QT_ALPHA)
                GetFFD(GetFFD(popup).bg).owned = true
            end
            _applyConfiguredBorder(GetFFD(popup).bgFrame, "popupMenu", 1)

            -- Enter Dungeon / Leave Queue. Textures are re-stripped every show (Blizzard re-applies art per popup); bg/border created once.
            if dialog then
                for _, btnName in ipairs({ "enterButton", "leaveButton" }) do
                    local btn = dialog[btnName]
                    if btn then
                        -- Named Left/Middle/Right textures are swapped by C++ on mouse down, so SetTexture alone does not stick.
                        local regions = { btn:GetRegions() }
                        for j = 1, #regions do
                            local r = regions[j]
                            if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned and r ~= btn:GetFontString() then
                                r:SetAlpha(0)
                            end
                        end
                        if btn.Left then btn.Left:SetAlpha(0) end
                        if btn.Middle then btn.Middle:SetAlpha(0) end
                        if btn.Right then btn.Right:SetAlpha(0) end
                        if not GetFFD(btn).skinned then
                            GetFFD(btn).skinned = true
                            -- Hook SetAlpha on the named textures so C++ press state changes cannot make them visible again.
                            for _, texKey in ipairs({ "Left", "Middle", "Right" }) do
                                local tex = btn[texKey]
                                if tex and tex.SetAlpha then
                                    hooksecurefunc(tex, "SetAlpha", function(self, a)
                                        if a > 0 then self:SetAlpha(0) end
                                    end)
                                end
                            end
                            local EG = EllesmereUI.ELLESMERE_GREEN
                            local useAccent = _accentEnabled() and EG
                            local RS2 = EllesmereUI.RESKIN
                            local btnBg = btn:CreateTexture(nil, "BACKGROUND", nil, -6)
                            btnBg:SetAllPoints()
                            GetFFD(btnBg).owned = true
                            GetFFD(btn).bg = btnBg
                            -- 5% white wash; marked owned so the every-show re-strip above leaves it alone.
                            local hov = btn:CreateTexture(nil, "HIGHLIGHT")
                            hov:SetColorTexture(1, 1, 1, 0.05)
                            hov:SetAllPoints()
                            GetFFD(hov).owned = true
                            GetFFD(btn).hov = hov
                        end
                        -- Colors re-applied every show.
                        local c = EllesmereUIDB and EllesmereUIDB.popupMenuButtonBackgroundColor or { r=.1,g=.1,b=.1,a=.8 }
                        if GetFFD(btn).bg then GetFFD(btn).bg:SetColorTexture(c.r,c.g,c.b,c.a == nil and .8 or c.a) end
                        _applyConfiguredBorder(btn, "popupMenuButton", 1)
                        _roundPopupButton(btn)
                        local fs = btn:GetFontString()
                        if fs then
                            -- Native mode text is plain white.
                            if _elementColorMode() == "native" then
                                fs:SetTextColor(1, 1, 1, 1)
                            else
                                local r, g, b = _getElementColor()
                                fs:SetTextColor(r, g, b, 1)
                            end
                        end
                    end
                end
            end
        end

        local timerBorder, timerBg

        -- True once the user has touched ANY Queue Timer Style setting. Gates the
        -- unified style below off the Blizzard-style branch: reskin-off users chose
        -- the stock look, so an untouched profile keeps the legacy rendering
        -- byte-identically; the first setting they touch activates the unified
        -- style in both modes (and a section reset returns them to legacy).
        local function QueueTimerCustomized()
            local db = EllesmereUIDB
            return (db and (db.queueTimerTextColor ~= nil or db.queueTimerTextSize ~= nil
                or db.queueTimerBarHeight ~= nil or db.queueTimerTextOffsetY ~= nil))
                and true or false
        end

        -- Applied after either style branch, so the look holds with the reskin on or off.
        local function ApplyTimerStyle()
            if not timerBar then return end
            if GetFFD(timerBar).style == false and not QueueTimerCustomized() then
                -- Legacy stock rendering, exactly as before the style controls existed.
                timerText:SetFontObject("GameFontHighlight")
                timerText:ClearAllPoints()
                timerText:SetPoint("CENTER", timerBar, "CENTER", 0, 0)
                timerBar:SetHeight(9)
                return
            end
            local db = EllesmereUIDB or {}
            local QT = EllesmereUI.QUEUE_TIMER
            local c = db.queueTimerTextColor
            local fontPath = (EllesmereUI.GetFontPath("extras"))
                or "Fonts\\FRIZQT__.TTF"
            EllesmereUI.PrimeFontShadow(timerText, true)
            EllesmereUI.SetScaledFont(timerText, fontPath, db.queueTimerTextSize or QT.TEXT_SIZE, "")
            timerText:SetTextColor((c and c.r) or QT.TEXT_R, (c and c.g) or QT.TEXT_G,
                (c and c.b) or QT.TEXT_B, 1)
            timerText:ClearAllPoints()
            timerText:SetPoint("CENTER", timerBar, "CENTER", 0,
                db.queueTimerTextOffsetY or QT.TEXT_OFFSET_Y)
            timerBar:SetHeight(db.queueTimerBarHeight or QT.BAR_HEIGHT)
        end
        EllesmereUI.RefreshQueueTimerStyle = ApplyTimerStyle

        local function ShowQueueTimer(useEuiStyle)
            local popup = LFGDungeonReadyPopup
            if not popup then return end

            if not timerBar then
                local timerParent = GetFFD(popup).bgFrame or popup
                timerBar = CreateFrame("StatusBar", nil, timerParent)
                timerBar:SetMinMaxValues(0, TIMER_DURATION)

                timerBg = timerBar:CreateTexture(nil, "BACKGROUND")
                timerBg:SetAllPoints()
                timerBg:SetColorTexture(0, 0, 0, 0.7)

                -- Blizzard-style casting bar border (hidden in EUI style).
                timerBorder = timerBar:CreateTexture(nil, "OVERLAY")
                timerBorder:SetTexture(130874)
                timerBorder:SetSize(256, 64)
                timerBorder:SetPoint("TOP", timerBar, 0, 28)

                timerText = timerBar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")

                EllesmereUI.RegAccent({ type = "callback", fn = function()
                    if GetFFD(timerBar).style then
                        local r, g, b = EllesmereUI.GetAccentColor()
                        timerBar:SetStatusBarColor(r, g, b, 0.75)
                    end
                end })
            end

            -- Anchor to the dialog, not the popup wrapper, so the timer follows it when a mover addon drags the dialog independently.
            local dialog = LFGDungeonReadyDialog
            local anchorFrame = dialog or popup

            -- The bar's parent sits a level below the dialog so its backdrop draws under the dialog art; a raised countdown must not.
            timerBar:SetFrameLevel(anchorFrame:GetFrameLevel() + 5)

            timerBar:ClearAllPoints()
            if useEuiStyle then
                timerBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
                local mult = (_PP and _PP.mult) or 1
                timerBar:SetPoint("BOTTOMLEFT", anchorFrame, "BOTTOMLEFT", mult, mult)
                timerBar:SetPoint("BOTTOMRIGHT", anchorFrame, "BOTTOMRIGHT", -mult, mult)
                local ar, ag, ab = EllesmereUI.GetAccentColor()
                timerBar:SetStatusBarColor(ar, ag, ab, 0.75)
                timerBg:SetColorTexture(0, 0, 0, 0.5)
                timerBorder:Hide()
                timerBg:Show()
                GetFFD(timerBar).style = true
            else
                -- Blizzard style: stock bar texture + casting-bar border art.
                timerBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
                timerBar:SetPoint("TOP", anchorFrame, "BOTTOM", 0, -5)
                timerBar:SetWidth(190)
                timerBar:SetStatusBarColor(1, 0.1, 0)
                timerBorder:Show()
                timerBg:Show()
                GetFFD(timerBar).style = false
            end

            ApplyTimerStyle()

            -- Hide any other addon's timer bar parented to the popup.
            for _, child in ipairs({ popup:GetChildren() }) do
                if child ~= timerBar and child.GetObjectType
                   and child:GetObjectType() == "StatusBar" then
                    child:Hide()
                end
            end

            timerEndTime = GetTime() + TIMER_DURATION
            timerBar:SetValue(TIMER_DURATION)
            timerText:SetText(format("%d", TIMER_DURATION))
            timerBar:Show()

            timerBar:SetScript("OnUpdate", function(self)
                local remaining = timerEndTime - GetTime()
                if remaining <= 0 then
                    self:SetScript("OnUpdate", nil)
                    self:Hide()
                    return
                end
                self:SetValue(remaining)
                timerText:SetText(format("%d", math.ceil(remaining)))
            end)
        end

        -- The "queue missed" / role check status popup.
        local function SkinQueueStatus()
            local status = _G.LFGDungeonReadyStatus
            if not status or not IsQueueReskinOn() then return end
            -- Textures re-stripped every show.
            for i = 1, _select("#", status:GetRegions()) do
                local r = _select(i, status:GetRegions())
                if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned then
                    r:SetTexture(nil)
                    if r.SetAtlas then r:SetAtlas("") end
                end
            end
            if status.BG then status.BG:SetAlpha(0) end
            if status.NineSlice then status.NineSlice:SetAlpha(0) end
            if status.Border then status.Border:SetAlpha(0) end
            if not GetFFD(status).bg then
                local RS = EllesmereUI.RESKIN
                GetFFD(status).bg = status:CreateTexture(nil, "BACKGROUND", nil, -8)
                GetFFD(status).bg:SetAllPoints()
                GetFFD(status).bg:SetColorTexture(RS.BG_R, RS.BG_G, RS.BG_B, RS.QT_ALPHA)
                GetFFD(GetFFD(status).bg).owned = true
                if not _PP then _PP = EllesmereUI and EllesmereUI.PP end
                if _PP and _PP.CreateBorder then
                    _PP.CreateBorder(status, 1, 1, 1, RS.BRD_ALPHA, 1, "OVERLAY", 7)
                end
            end
        end

        -- Hook OnShow so the skin applies the moment the acceptance panel appears, before any specific event fires.
        local _statusHooked = false
        local function HookStatusOnShow()
            if _statusHooked then return end
            local status = _G.LFGDungeonReadyStatus
            if not status then return end
            _statusHooked = true
            status:HookScript("OnShow", function() SkinQueueStatus() end)
        end

        -- Accept/Decline both inherit stock UIPanelButtonTemplate and were never
        -- touched, same treatment as SkinQueuePopup's enterButton/leaveButton.
        local function SkinRoleCheckButton(btn)
            if not btn then return end
            local regions = { btn:GetRegions() }
            for j = 1, #regions do
                local r = regions[j]
                if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned and r ~= btn:GetFontString() then
                    r:SetAlpha(0)
                end
            end
            if btn.Left then btn.Left:SetAlpha(0) end
            if btn.Middle then btn.Middle:SetAlpha(0) end
            if btn.Right then btn.Right:SetAlpha(0) end
            if not GetFFD(btn).skinned then
                GetFFD(btn).skinned = true
                for _, texKey in ipairs({ "Left", "Middle", "Right" }) do
                    local tex = btn[texKey]
                    if tex and tex.SetAlpha then
                        hooksecurefunc(tex, "SetAlpha", function(self, a)
                            if a > 0 then self:SetAlpha(0) end
                        end)
                    end
                end
                local btnBg = btn:CreateTexture(nil, "BACKGROUND", nil, -6)
                btnBg:SetAllPoints()
                GetFFD(btnBg).owned = true
                GetFFD(btn).bg = btnBg
                local hov = btn:CreateTexture(nil, "HIGHLIGHT")
                hov:SetColorTexture(1, 1, 1, 0.05)
                hov:SetAllPoints()
                GetFFD(hov).owned = true
                GetFFD(btn).hov = hov
            end
            local c = EllesmereUIDB and EllesmereUIDB.popupMenuButtonBackgroundColor or { r=.1,g=.1,b=.1,a=.8 }
            if GetFFD(btn).bg then GetFFD(btn).bg:SetColorTexture(c.r,c.g,c.b,c.a == nil and .8 or c.a) end
            _applyConfiguredBorder(btn, "popupMenuButton", 1)
            _roundPopupButton(btn)
            local fs = btn:GetFontString()
            if fs then
                if _elementColorMode() == "native" then
                    fs:SetTextColor(1, 1, 1, 1)
                else
                    local r, g, b = _getElementColor()
                    fs:SetTextColor(r, g, b, 1)
                end
            end
        end

        -- The "Confirm your role" popup shown to the whole party when ANYONE queues
        -- (leader or otherwise) and roles aren't already locked in. LFG_PROPOSAL_SHOW
        -- only fires for the later group-found step, so this frame is hooked directly.
        -- Only the outer chrome is stripped; the role icons live on separate child
        -- buttons (RoleButtonTank/Healer/DPS), never direct regions of this frame.
        local function SkinRoleCheckPopup()
            local popup = _G.LFDRoleCheckPopup
            if not popup or not IsQueueReskinOn() then return end
            for i = 1, _select("#", popup:GetRegions()) do
                local r = _select(i, popup:GetRegions())
                if r and r:GetObjectType() == "Texture" and not GetFFD(r).owned then
                    r:SetTexture(nil)
                    if r.SetAtlas then r:SetAtlas("") end
                end
            end
            if popup.BG then popup.BG:SetAlpha(0) end
            if popup.NineSlice then popup.NineSlice:SetAlpha(0) end
            if popup.Border then popup.Border:SetAlpha(0) end
            if not GetFFD(popup).bg then
                local RS = EllesmereUI.RESKIN
                GetFFD(popup).bg = popup:CreateTexture(nil, "BACKGROUND", nil, -8)
                GetFFD(popup).bg:SetAllPoints()
                GetFFD(popup).bg:SetColorTexture(RS.BG_R, RS.BG_G, RS.BG_B, RS.QT_ALPHA)
                GetFFD(GetFFD(popup).bg).owned = true
                if not _PP then _PP = EllesmereUI and EllesmereUI.PP end
                if _PP and _PP.CreateBorder then
                    _PP.CreateBorder(popup, 1, 1, 1, RS.BRD_ALPHA, 1, "OVERLAY", 7)
                end
            end
            SkinRoleCheckButton(_G.LFDRoleCheckPopupAcceptButton)
            SkinRoleCheckButton(_G.LFDRoleCheckPopupDeclineButton)
        end

        -- Not gated behind any LFG event: unlike the proposal/status popups above,
        -- this frame is part of the always-loaded base UI and can show independently
        -- of any Dungeon Finder UI ever being opened locally, so it is hooked directly.
        local _roleCheckHooked = false
        local function HookRoleCheckOnShow()
            if _roleCheckHooked then return end
            local popup = _G.LFDRoleCheckPopup
            if not popup then return end
            _roleCheckHooked = true
            popup:HookScript("OnShow", function() SkinRoleCheckPopup() end)
            -- Blizzard may have already called :Show() before we got here (e.g. a
            -- party member who never opened the LFG UI themselves) -- HookScript
            -- only catches future shows, so skin the current one too.
            if popup:IsShown() then SkinRoleCheckPopup() end
        end
        HookRoleCheckOnShow()

        local lfgFrame = CreateFrame("Frame")
        lfgFrame:RegisterEvent("LFG_PROPOSAL_SHOW")
        lfgFrame:RegisterEvent("LFG_PROPOSAL_FAILED")
        lfgFrame:RegisterEvent("LFG_PROPOSAL_SUCCEEDED")
        -- Fallback retry only: HookRoleCheckOnShow already ran once at load. If
        -- LFDRoleCheckPopup somehow didn't exist yet at that point, this catches it
        -- the first time a role check actually happens, before the popup shows.
        lfgFrame:RegisterEvent("LFG_ROLE_CHECK_SHOW")
        lfgFrame:SetScript("OnEvent", function(_, event)
            if not EllesmereUIDB then return end
            if event == "LFG_ROLE_CHECK_SHOW" then
                HookRoleCheckOnShow()
            elseif event == "LFG_PROPOSAL_SHOW" then
                local reskinOn = IsQueueReskinOn()
                if reskinOn then
                    SkinQueuePopup()
                    HookStatusOnShow()
                end
                if EllesmereUIDB.showQueueTimer ~= false then
                    ShowQueueTimer(reskinOn)
                end
            else
                -- FAILED/SUCCEEDED: the status popup shows
                SkinQueueStatus()
            end
        end)

    end
end)()

I.last = "TooltipSkin"
