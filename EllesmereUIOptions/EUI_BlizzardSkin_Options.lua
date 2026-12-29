if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_BlizzardSkin_Options.lua
-------------------------------------------------------------------------------
local ns = EllesmereUI._ModuleNS["EllesmereUIBlizzardSkin"]  -- module namespace (published by the module at its load)
if not ns then return end  -- module disabled: no options page
local PAGE_WINDOWSKINS   = "Blizzard Window Skins"
local PAGE_TOOLTIPS      = "Tooltips, Menus & Popups"
local PAGE_DRAGONRIDING  = "Dragon Riding"
local PAGE_CHATBUBBLES   = "Chat Bubbles"
-- Display-only tab labels: the page names above stay the pages' identities
-- (nav links, Unlock Mode, saved state).
EllesmereUI.TAB_LABEL_OVERRIDES[PAGE_WINDOWSKINS] = "Window Skins"
EllesmereUI.TAB_LABEL_OVERRIDES[PAGE_TOOLTIPS] = "Tooltips & Menus"
EllesmereUI.TAB_LABEL_OVERRIDES[PAGE_DRAGONRIDING] = "Skyriding"

-- The Window Skins page's Shifter banner: while Quality of Life is loaded and
-- its Shifter is off (shifterEnabled, off unless true).
function ns.WS_ShifterBannerWanted()
    return EllesmereUI._ModuleNS["EllesmereUIQoL"] ~= nil
        and not (EllesmereUIDB and EllesmereUIDB.shifterEnabled == true)
end

-- The standalone Friends List is this module with its Friends List card alone:
-- one page, the window look's settings and that card.
local FRIENDS_ONLY = EllesmereUI._FRIENDS_ONLY
if FRIENDS_ONLY then EllesmereUI.TAB_LABEL_OVERRIDES[PAGE_WINDOWSKINS] = "Friends List" end

-- The look picks of the account-wide <prefix>Border* surfaces (tooltips,
-- popups and menus, the Loot Window card, Timer Bars), the Window Skins and
-- popup radii and the Skyriding HUD. The rows below and the Appearance look
-- controls (EUI_Appearance_Adapters_Skins.lua) call these, so a pick from
-- either place writes the same keys.
local Look = {}
ns.BSK_Look = Look
-- The step a <prefix> border renders with: the stored label (an unknown one =
-- thin); unset = the legacy numeric tooltipBorderSize for the tooltip, 1 otherwise.
function Look.BorderStep(prefix)
    local key = EllesmereUIDB[prefix.."BorderThickness"]
    if key then return EllesmereUI.BORDER_STEP_OF_LABEL[key] or 1 end
    if prefix == "tooltip" then return EllesmereUIDB.tooltipBorderSize or 1 end
    return 1
end
-- Border Size in pixels (EllesmereUI.BorderPxSliderCfg) over
-- <prefix>BorderThickness (still a label) and its <prefix>BorderThicknessPx
-- companion; extra: the row's own fields.
function Look.BorderSizeSpec(prefix, extra)
    local spec = extra or {}
    spec.getStep = function() return Look.BorderStep(prefix) end
    spec.setStep = function(step) EllesmereUIDB[prefix.."BorderThickness"] = EllesmereUI.BORDER_LABEL_OF_STEP[step] or "thin" end
    spec.getTex = function() return EllesmereUIDB[prefix.."BorderTexture"] or "solid" end
    spec.getPx = function() return EllesmereUIDB[prefix.."BorderThicknessPx"] end
    spec.setPx = function(v) EllesmereUIDB[prefix.."BorderThicknessPx"] = v end
    return spec
end
-- A Border Style pick (a list with no Default entry): the style's own color
-- and Show Behind; the offsets and a set exact size clear.
function Look.BorderStyle(prefix, v)
    local db = EllesmereUIDB
    local c, b = EllesmereUI.GetBorderStyleSelectDefaults(v)
    db[prefix.."BorderTexture"] = v
    db[prefix.."BorderOffsetX"] = nil
    db[prefix.."BorderOffsetY"] = nil
    db[prefix.."BorderBehind"] = b
    db[prefix.."BorderColor"] = c
    if db[prefix.."BorderThicknessPx"] then db[prefix.."BorderThicknessPx"] = false end
end
-- The color of a Button Border Style pick (called before the style is written):
-- Shadow and Pixels seed their own, every other style keeps the one set. Shadow's
-- black goes with it, so the next style is not left drawing black; its mark
-- (fromShadow) tells it from a black the player picked, which stays.
function Look.PopupButtonStyleColor(v)
    local db = EllesmereUIDB
    local seed = EllesmereUI.GetBorderSelectColor(v)
    if v == "shadow" then
        seed = EllesmereUI.GetBorderStyleSelectDefaults(v)
        seed.fromShadow = true
    end
    local c = db.popupMenuButtonBorderColor
    if seed then
        db.popupMenuButtonBorderColor = seed
    elseif db.popupMenuButtonBorderTexture == "shadow" and c and c.fromShadow then
        db.popupMenuButtonBorderColor = nil
    end
end
-- Undo of a Border Style pick: its slot's own record (EUI_Options_Undo.lua) of the
-- <prefix>Border keys a pick writes, so undo and redo bring the color, offsets, size
-- and Show Behind back too (the keys sit in EllesmereUIDB itself, which is no undo
-- root). repaint: what the row draws after a pick, if anything; it writes no setting.
-- also: a key the pick writes beside them.
do
    local KEYS = { "Texture", "Color", "OffsetX", "OffsetY", "Thickness", "ThicknessPx", "Behind", "Opacity",
        "Sizes" }   -- the Window Skins' size per style
    local WHITE = { r = 1, g = 1, b = 1 }   -- what an unset color shows
    local function Copy(v)
        if type(v) ~= "table" then return v end
        local c = {}
        for k, x in pairs(v) do c[k] = x end
        return c
    end
    local function Same(a, b)
        if type(a) ~= "table" or type(b) ~= "table" then return a == b end
        for k, v in pairs(a) do if b[k] ~= v then return false end end
        for k in pairs(b) do if a[k] == nil then return false end end
        return true
    end
    function Look.BorderStyleUndo(prefix, repaint, also)
        local P = prefix.."Border"
        local function Read()
            local t = {}
            for _, k in ipairs(KEYS) do t[k] = Copy(EllesmereUIDB[P..k]) end
            if also then t.also = EllesmereUIDB[also] end
            return t
        end
        return {
            new = function() return {} end,
            open = function(rec) rec.old = Read() end,
            close = function(rec)
                rec.new = Read()
                rec.keys = {}
                for _, k in ipairs(KEYS) do
                    if not Same(rec.old[k], rec.new[k]) then rec.keys[#rec.keys + 1] = k end
                end
                rec.also = rec.old.also ~= rec.new.also
                return rec.keys[1] ~= nil or rec.also
            end,
            -- The style and the color are still this side's
            holds = function(rec, side)
                local s = rec[side]
                local a, b = EllesmereUIDB[P.."Color"] or WHITE, s.Color or WHITE
                return (EllesmereUIDB[P.."Texture"] or "solid") == (s.Texture or "solid")
                    and a.r == b.r and a.g == b.g and a.b == b.b and a.fromShadow == b.fromShadow
            end,
            apply = function(rec, side)
                for _, k in ipairs(rec.keys) do EllesmereUIDB[P..k] = Copy(rec[side][k]) end
                if rec.also then EllesmereUIDB[also] = rec[side].also end
                if repaint then repaint() end
                EllesmereUI:RefreshPage(true)
            end,
        }
    end
    Look.PopupButtonStyleUndo = Look.BorderStyleUndo("popupMenuButton")
end
-- A Border Style dropdown whose first entry, Default, leaves <prefix>BorderTexture
-- unset (the surface's own border): the write for a pick.
function Look.DefaultableBorderStyle(prefix, v)
    local db = EllesmereUIDB
    if v == "default" then
        db[prefix.."BorderTexture"] = nil
    else
        local c, b = EllesmereUI.GetBorderStyleSelectDefaults(v)
        db[prefix.."BorderTexture"] = v
        db[prefix.."BorderBehind"] = b
        db[prefix.."BorderColor"] = c
        -- Full opacity and the style's own size: the 18% default leaves textured art faded
        db[prefix.."BorderOpacity"] = 1
        local size = EllesmereUI.GetBorderDefaultSize(nil, v)
        if size then db[prefix.."BorderThickness"] = EllesmereUI.BORDER_LABEL_OF_STEP[size] end
    end
    db[prefix.."BorderOffsetX"] = nil
    db[prefix.."BorderOffsetY"] = nil
    if db[prefix.."BorderThicknessPx"] then db[prefix.."BorderThicknessPx"] = false end
end
-- The mark of Shadow's own black at key, for a write that leaves the color as it
-- is (a new opacity, the gradient picker's Custom chip).
function Look.ShadowMark(key, r, g, b)
    local c = EllesmereUIDB[key]
    return c and c.fromShadow and r == c.r and g == c.g and b == c.b or nil
end
-- A color mode swatch's pick, and a picked color (colorKey: where it saves,
-- default the Custom color), which selects its mode.
function Look.SetBorderMode(prefix, mode) EllesmereUIDB[prefix.."BorderColorMode"] = mode end
-- fromShadow: undo and redo say whether the color carried the mark (true / false).
function Look.SetBorderColor(prefix, mode, r, g, b, a, colorKey, fromShadow)
    local key = colorKey or (prefix.."BorderColor")
    if fromShadow == nil then fromShadow = Look.ShadowMark(key, r, g, b) end
    EllesmereUIDB[key] = { r = r, g = g, b = b, fromShadow = fromShadow or nil }
    EllesmereUIDB[prefix.."BorderOpacity"] = a
    EllesmereUIDB[prefix.."BorderColorMode"] = mode
end
-- A border Gradient's start (the Custom color, which selects Custom) and end.
function Look.GradientStart(prefix, r, g, b)
    local key = prefix.."BorderColor"
    EllesmereUIDB[key] = { r = r, g = g, b = b, fromShadow = Look.ShadowMark(key, r, g, b) }
    EllesmereUIDB[prefix.."BorderColorMode"] = "custom"
end
function Look.GradientColor(prefix, r, g, b) EllesmereUIDB[prefix.."BorderGradientColor"] = { r = r, g = g, b = b } end
-- Corner Radii. The tooltip's is a view over tooltipRoundedCorners
-- (EllesmereUI._setTooltipCornerRadius); popups and the Window Skins clear
-- their key at 0; Timer Bars store the value as it is.
function Look.TooltipRadius(v)
    if EllesmereUI._setTooltipCornerRadius then EllesmereUI._setTooltipCornerRadius(v) end
end
function Look.PopupRadius(v) EllesmereUIDB.popupMenuBorderCornerRadius = v > 0 and v or nil end
function Look.WindowRadius(v)
    if not EllesmereUIDB then EllesmereUIDB = {} end
    EllesmereUIDB.blizzWinCornerRadius = v > 0 and v or nil
end
function Look.TimerBarsRadius(v) EllesmereUIDB.timerBarsCornerRadius = v end
-- Corner Radius Sides: the round corners bits (nil = all).
function Look.TimerBarsCorners(v) EllesmereUIDB.timerBarsCornerMask = v end
function Look.TimerBarsTexture(v) EllesmereUIDB.timerBarsTexture = v end
-- The Skyriding HUD over its profile p: Corner Radius (0 clears the key),
-- Border Size (0-4), the border color (its table written in place) and the
-- bar texture.
function Look.EDR_Radius(p, v) p.cornerRadius = v > 0 and v or nil end
function Look.EDR_BorderSize(p, v) p.borderThickness = v end
function Look.EDR_BorderColor(p, r, g, b, a)
    local c = p.borderColor
    c.r, c.g, c.b, c.a = r, g, b, a
end
function Look.EDR_Texture(p, v) p.barTexture = v end
-- The Chat Bubbles settings table t (profile.chatBubbles): Corner Radius (0 =
-- square), Border (0-4) and the border color.
function Look.CB_Radius(t, v) t.cornerRadius = v end
function Look.CB_BorderSize(t, v) t.borderSize = v end
function Look.CB_BorderColor(t, r, g, b, a) t.borderColor = { r = r, g = g, b = b, a = a } end

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    if not EllesmereUI or not EllesmereUI.RegisterModule then return end
    -- Page reuse (EllesmereUI_FramePool.lua): a frame made under a page pool
    -- host comes from the pool and is dressed again by every later build; under
    -- any other parent it is a plain new frame.
    local CreateFrame = EllesmereUI._Pool.CreateFrame

    local barMenuCatalog
    local function BarTextureMenu()
        if not barMenuCatalog then
            local tex, names, order = EllesmereUI.BuildBarTextureTables()
            barMenuCatalog = { tex = tex, names = names, order = order }
        end
        local catalog = barMenuCatalog
        EllesmereUI.AppendSharedMediaTextures(catalog.names, catalog.order, nil, catalog.tex)
        local values, order = {}, {}
        for i, key in ipairs(catalog.order) do
            if key ~= "---" then values[key] = catalog.names[key] or key end
            order[i] = key
        end
        values._menuOpts = {
            itemHeight = 28,
            background = function(key) return EllesmereUI.ResolveTexturePath(catalog.tex, key, nil) end,
        }
        return values, order
    end

    -- Border rows shared by the Tooltips page and the Loot Window card, over a key prefix's
    -- <prefix>Border* settings (drawn by _applyConfiguredBorder, EUI_BlizzardSkin_TooltipSkin.lua).
    -- The step the skin renders with (Look.BorderStep).
    local BorderStep = Look.BorderStep
    -- Border Size in pixels over <prefix>BorderThickness (still a label) and its <prefix>BorderThicknessPx companion.
    -- The short track leaves room for the color swatches beside it.
    local function BorderSizeSlider(prefix, text, disabledFn, apply, disabledTooltip)
        return EllesmereUI.BorderPxSliderCfg(Look.BorderSizeSpec(prefix, {
            text = text, disabled = disabledFn, disabledTooltip = disabledTooltip, trackWidth = 120,
            apply = apply,
        }))
    end
    -- The registry sizeKey the skin passes beside the addonKey "blizzardSkin" (registered
    -- nowhere, so an UNSET offset resolves to 0/0, never to the global per-texture defaults).
    local function BorderSizeKey(prefix)
        return EllesmereUIDB[prefix.."BorderThickness"] or EllesmereUI.BORDER_LABEL_OF_STEP[BorderStep(prefix)] or "thin"
    end
    -- The Width Offset | Height Offset cfgs for a textured style; nil for a solid one (no offsets).
    local function BorderOffsetCfgs(prefix, disabledFn, apply, disabledTooltip)
        local tex = EllesmereUIDB[prefix.."BorderTexture"] or "solid"
        if tex == "" or tex == "solid" then return end
        return EllesmereUI.BorderOffsetRowCfgs{
            addonKey = "blizzardSkin", disabled = disabledFn, disabledTooltip = disabledTooltip,
            getTex = function() return EllesmereUIDB[prefix.."BorderTexture"] or "solid" end,
            getStep = function() return BorderStep(prefix) end,
            getSizeKey = function() return BorderSizeKey(prefix) end,
            getPx = function() return EllesmereUIDB[prefix.."BorderThicknessPx"] end,
            getX = function() return EllesmereUIDB[prefix.."BorderOffsetX"] end,
            setX = function(v) EllesmereUIDB[prefix.."BorderOffsetX"] = v end,
            getY = function() return EllesmereUIDB[prefix.."BorderOffsetY"] end,
            setY = function(v) EllesmereUIDB[prefix.."BorderOffsetY"] = v end,
            apply = apply,
        }
    end
    -- A Border Style dropdown whose first entry, Default, leaves <prefix>BorderTexture unset
    -- (the surface's own border): its values and order, and the write for a pick.
    local function DefaultableBorderValues()
        local values, order = EllesmereUI.GetBorderTextureDropdown()
        values.default = "Default"
        table.insert(order, 1, "default")
        return values, order
    end
    local SetDefaultableBorderStyle = Look.DefaultableBorderStyle
    -- A border's Gradient (the parent's gradient swatch): from the color its mode draws
    -- (Accent, Class, Custom or Quality: its Start) to its own color, over
    -- <prefix>BorderGradientEnabled / Dir / Color (unset = off; drawn by
    -- _applyConfiguredBorder for the popup, menu, Loot Window and Timer Bars prefixes).
    -- Greyed while disabledFn holds (reqTip names what it needs), at Border Size 0, on
    -- a style with no gradient painter, and on Default (defaultable: the Loot Window and
    -- Timer Bars, whose Default draws no configured border). quality: the row's
    -- { key, tip } Quality mode, as AttachBorderControls'. The stops' chips:
    -- Start's select the row's own Accent / Class (/ Quality) mode as its
    -- swatches do; End's are <prefix>BorderGradientEndMode (unset = the picked
    -- end color), resolved by _applyConfiguredBorder.
    local function BorderGradientEntry(prefix, disabledFn, apply, reqTip, quality, defaultable)
        local onKey, dirKey, colorKey = prefix.."BorderGradientEnabled", prefix.."BorderGradientDir", prefix.."BorderGradientColor"
        local modeKey, customKey = prefix.."BorderColorMode", prefix.."BorderColor"
        local endKey = prefix.."BorderGradientEndMode"
        local function Apply() if apply then apply() end end
        local function Off() return disabledFn and disabledFn() and true or false end
        local function Mode() return EllesmereUIDB[modeKey] or "custom" end
        local function ModeChip(id, label, follows, color)
            return { id = id, label = label, follows = follows, color = color,
                on = function() return Mode() == id end,
                set = function() EllesmereUIDB[modeKey] = id; Apply() end }
        end
        local startModes = {
            ModeChip("accent", "Accent", "Follows the accent color", function()
                local c = EllesmereUI.ELLESMERE_GREEN
                return c.r, c.g, c.b, 1
            end),
            ModeChip("class", "Class", "Follows your class color", function()
                local _, k = UnitClass("player")
                local c = k and RAID_CLASS_COLORS[k]
                if c then return c.r, c.g, c.b, 1 end
                return 1, 1, 1, 1
            end),
        }
        if quality then
            startModes[#startModes + 1] = ModeChip("quality", "Quality", quality.tip, function()
                local c = EllesmereUIDB[quality.key] or { r = 1, g = 1, b = 1 }
                return c.r, c.g, c.b, 1
            end)
        end
        local function NoSize() return BorderStep(prefix) <= 0 end
        local function NoPainter()
            local tex = EllesmereUIDB[prefix.."BorderTexture"]
            if tex == nil and defaultable then return true end
            return EllesmereUI.GetBorderGradientPainter(tex or "solid") == nil
        end
        return { tooltip = "Gradient", hasAlpha = false,
            disabled = function() return Off() or NoSize() or NoPainter() end,
            disabledTooltip = function()
                if Off() then return reqTip end
                if NoPainter() then
                    return EllesmereUI.BORDER_GRADIENT_STYLES_TIP
                end
                return "This option requires a Border Size above 0."
            end,
            rawTooltip = function() return not Off() end,
            getValue = function()
                local c = EllesmereUIDB[colorKey]
                if c then return c.r or 0.20, c.g or 0.20, c.b or 0.80, 1 end
                return 0.20, 0.20, 0.80, 1
            end,
            setValue = function(r, g, b)
                Look.GradientColor(prefix, r, g, b)
                Apply()
            end,
            gradientPicker = EllesmereUI.GradientPickerKeys(function() return EllesmereUIDB end, onKey, dirKey, Apply, {
                start = function()
                    local m = Mode()
                    if m == "accent" then
                        local c = EllesmereUI.ELLESMERE_GREEN
                        return c.r, c.g, c.b, 1
                    elseif m == "class" then
                        local _, k = UnitClass("player")
                        local c = k and RAID_CLASS_COLORS[k]
                        if c then return c.r, c.g, c.b, 1 end
                        return 1, 1, 1, 1
                    elseif m == "quality" and quality then
                        local c = EllesmereUIDB[quality.key] or { r = 1, g = 1, b = 1 }
                        return c.r, c.g, c.b, 1
                    end
                    local c = EllesmereUIDB[customKey] or { r = 1, g = 1, b = 1 }
                    return c.r, c.g, c.b, 1
                end,
                setStart = function(r, g, b)
                    Look.GradientStart(prefix, r, g, b)
                    Apply()
                end,
                startNote = function()
                    local m = Mode()
                    if m == "accent" then return "Accent Color. Picking a color switches the border to Custom Color." end
                    if m == "class" then return "Class Colored. Picking a color switches the border to Custom Color." end
                    if m == "quality" and quality then return quality.tip end
                end,
                startModes = startModes,
                startCustom = function()
                    local c = EllesmereUIDB[customKey] or { r = 1, g = 1, b = 1 }
                    return c.r, c.g, c.b, 1
                end,
                endModes = (EllesmereUI.GradientEndModes(function() return EllesmereUIDB end, endKey, Apply,
                    { "accent", "class" }, nil, { class = "Follows your class color" })),
                snapshot = function()
                    return EllesmereUI.KeySnapshot(EllesmereUIDB, Apply, onKey, dirKey, colorKey, customKey, modeKey, endKey)
                end,
            }) }
    end
    local WINDOW_BORDER_DEFAULT_PX = { solid = 1, glow = 12, shadow = 12 }
    local function SetWindowBorderStyle(style)
        local db = EllesmereUIDB
        local previous = db.blizzWinBorderTexture
        if style == (previous or "default") then return end
        local sizes = db.blizzWinBorderSizes or {}
        db.blizzWinBorderSizes = sizes
        if previous then
            local step = BorderStep("blizzWin")
            sizes[previous] = EllesmereUI.BorderPx(db.blizzWinBorderThicknessPx, step, previous)
                or EllesmereUI.BorderLegacyPx(step, previous)
        end
        SetDefaultableBorderStyle("blizzWin", style)
        local px = sizes[style] or (EllesmereUI._pixelArtBorders[style] and 16) or WINDOW_BORDER_DEFAULT_PX[style]
        if px then
            local step = px > 0 and EllesmereUI.BorderPxStep(px, style) or 0
            db.blizzWinBorderThickness = EllesmereUI.BORDER_LABEL_OF_STEP[step]
            db.blizzWinBorderThicknessPx = px > 0 and EllesmereUI.BorderPxString(px, step, style) or false
        end
    end
    -- A border row's inline controls: the Accent | Class | Custom color mode swatches left of
    -- its Border Size, and the Show Behind cog (allowBehind) left of its style. A cog built on
    -- the Border Size half before this call keeps its place beside the control: the swatches
    -- chain left of it. opts: apply = run after a pick (the Loot Window card's live refresh);
    -- quality = { key, tip } adds a Quality swatch whose own color is saved at key; gradient =
    -- the requirement its greyed Gradient names (the Gradient left of the mode swatches, which
    -- dim while it is on and turn it off on a click: EllesmereUI.GradientSibling).
    local function AttachBorderControls(row, prefix, disabledFn, allowBehind, opts)
        local apply = opts and opts.apply
        local left, right = row._leftRegion, row._rightRegion
        local gsc = opts and opts.gradient
            and BorderGradientEntry(prefix, disabledFn, apply, opts.gradient, opts.quality, opts.defaultable) or nil
        -- The offsets live in their own row below the style row (BorderOffsetCfgs); the cog
        -- keeps only Show Behind, so a surface without that option gets no cog at all.
        if allowBehind then
            local popupRows = {
                { type="toggle", label="Show Behind",
                  get=function() return EllesmereUIDB[prefix.."BorderBehind"] or false end,
                  set=function(v) EllesmereUIDB[prefix.."BorderBehind"]=v; if apply then apply() end end },
            }
            EllesmereUI.BuildInlineCog(left, {
                title = "Border Options", rows = popupRows,
                anchorTo = left._control,
                disabled = disabledFn,
                disabledTooltip = prefix == "tooltip" and "Reskin Tooltip" or "Reskin Popups and Menus",
            })
        end
        -- A pickable swatch (Custom, Quality) opens its color picker on a click while its mode
        -- is the active one; colorKey is where it saves (default the Custom color). While the
        -- row is off a click does nothing and the swatch dims to .15.
        local function ModeSwatch(mode, tip, getColor, pickable, colorKey)
            local function Off() return disabledFn and disabledFn() end
            local function SetColor(r, g, b, a, fromShadow)
                Look.SetBorderColor(prefix, mode, r, g, b, a, colorKey, fromShadow)
                if apply then apply() end
            end
            return { tooltip = tip, hasAlpha = pickable, getValue = getColor,
                setValue = SetColor,
                -- The buttons' Cancel puts the saved color itself back, Shadow's mark included.
                bindPicker = prefix == "popupMenuButton" and pickable and function()
                    return SetColor, EllesmereUI.KeySnapshot(EllesmereUIDB, apply,
                        prefix.."BorderColor", prefix.."BorderOpacity", prefix.."BorderColorMode")
                end or nil,
                onClick = function(self)
                    if Off() then return end
                    if not pickable or (EllesmereUIDB[prefix.."BorderColorMode"] or "custom")~=mode then
                        Look.SetBorderMode(prefix, mode)
                        if apply then apply() end
                        EllesmereUI:RefreshPage(); return
                    end
                    if self._eabOrigClick then self._eabOrigClick(self) end
                end,
                refreshAlpha = function()
                    if Off() then return .15 end
                    return (EllesmereUIDB[prefix.."BorderColorMode"] or "custom")==mode and 1 or .3
                end }
        end
        local function ClassColor()
            local _, class = UnitClass("player")
            local c = RAID_CLASS_COLORS[class]
            return c.r, c.g, c.b, 1
        end
        local function CustomColor()
            local c = EllesmereUIDB[prefix.."BorderColor"] or {r=1,g=1,b=1}
            return c.r, c.g, c.b, EllesmereUIDB[prefix.."BorderOpacity"] or EllesmereUI.RESKIN.BRD_ALPHA, c.fromShadow == true
        end
        -- Left to right: Gradient, Quality, then the color modes (the last one
        -- sits beside the control).
        local list = {}
        if gsc then list[#list + 1] = gsc end
        local q = opts and opts.quality
        if q then
            list[#list + 1] = ModeSwatch("quality",q.tip,function() local c=EllesmereUIDB[q.key] or {r=1,g=1,b=1}; return c.r,c.g,c.b,EllesmereUIDB[prefix.."BorderOpacity"] or EllesmereUI.RESKIN.BRD_ALPHA end,true,q.key)
        end
        if opts and opts.classAndCustom then
            list[#list + 1] = ModeSwatch("class", "Class Color", ClassColor, false)
            list[#list + 1] = ModeSwatch("custom", "Custom Color", CustomColor, true)
        else
            list[#list + 1] = ModeSwatch("custom", "Custom Color", CustomColor, true)
            list[#list + 1] = ModeSwatch("class", "Class Color", ClassColor, false)
            list[#list + 1] = ModeSwatch("accent","Accent Color",function() local c=EllesmereUI.ELLESMERE_GREEN; return c.r,c.g,c.b,1 end,false)
        end
        -- The search finds the Gradient under the row: the list is handed over in the
        -- prebuild too (the builder registers it and returns).
        EllesmereUI.BuildInlineSwatches(right, list)
    end

    -- Header builder for runtime-painted samples at their on-screen size: the panel's scale
    -- compensated, each shrunk only when wider than its column. cols = { { show, title } };
    -- show(header, place) builds or re-hangs a sample, place(root) runs before its paint and
    -- place(root, w, h) after it. Titled columns sit side by side, tops on one line under a
    -- small title (the Mythic+ Tools header previews' look); one untitled column centres.
    local PV_TITLE_H = 15
    local function SampleHeaderBuilder(cols)
        return function(header, hdrW)
            local building, H = true, 0
            local n = #cols
            local titled = cols[1].title ~= nil
            local titleH = titled and PV_TITLE_H or 0
            local st = {}
            local lblHost
            if titled then
                lblHost = CreateFrame("Frame", nil, header)
                lblHost:SetAllPoints(header)
                lblHost:SetFrameLevel(header:GetFrameLevel() + 3)
            end
            local function Layout()
                local s = UIParent:GetEffectiveScale() / header:GetEffectiveScale()
                local colW = ((building and hdrW or header:GetWidth()) - 2 * EllesmereUI.CONTENT_PAD) / n
                local maxH = 0
                for i = 1, n do
                    local c = st[i]
                    if c and c.w then
                        local fit = (c.w > 0) and math.min(1, colW / (c.w * s)) or 1
                        c.root:SetScale(s * fit)
                        maxH = math.max(maxH, c.h * s * fit)
                    end
                end
                local blockH = maxH + titleH
                H = math.max(80, math.ceil(blockH + 40))
                local setH = not building and header:IsVisible() and math.abs(header:GetHeight() - H) > 1
                local wNow = building and hdrW or header:GetWidth()
                local hNow = (building or setH) and H or header:GetHeight()
                -- Pixels per header unit, and the header's top left (nil before its first layout).
                local k = header:GetEffectiveScale() / EllesmereUI.PP.perfect
                local hl, ht = header:GetLeft(), header:GetTop()
                for i = 1, n do
                    local c = st[i]
                    if c and c.w then
                        local root = c.root
                        root:ClearAllPoints()
                        if titled then
                            -- The sample's top left on a whole physical pixel, hung from the
                            -- header's top left (a height change leaves it in place). The
                            -- header is an odd number of pixels wide, so its centre sits
                            -- between two pixels, and a 1 px border hung from it drew soft.
                            local hs = root:GetScale()
                            local cx = (-(n - 1) / 2 + (i - 1)) * colW
                            local x = wNow / 2 + cx - c.w * hs / 2
                            local y = hNow / 2 - blockH / 2 + titleH
                            if hl and ht then
                                x = math.floor((hl + x) * k + 0.5) / k - hl
                                y = ht - math.floor((ht - y) * k + 0.5) / k
                            else
                                x = math.floor(x * k + 0.5) / k
                                y = math.floor(y * k + 0.5) / k
                            end
                            root:SetPoint("TOPLEFT", header, "TOPLEFT", x / hs, -y / hs)
                            c.fs:ClearAllPoints()
                            c.fs:SetPoint("BOTTOMLEFT", root, "TOPLEFT", 0, 3)
                            c.fs:Show()
                        else
                            root:SetPoint("CENTER", header, "CENTER", 0, 0)
                        end
                    end
                end
                if setH then
                    EllesmereUI:SetContentHeaderHeightSilent(H)
                end
            end
            for i = 1, n do
                local c = { }
                st[i] = c
                if titled then
                    c.fs = EllesmereUI.MakeFont(lblHost, 11, nil, 1, 1, 1)
                    c.fs:SetAlpha(0.6)
                    c.fs:SetText(cols[i].title)
                    c.fs:Hide()
                end
                cols[i].show(header, function(root, w, h)
                    if not w then
                        root:SetScale(UIParent:GetEffectiveScale() / header:GetEffectiveScale())
                        return
                    end
                    c.root, c.w, c.h = root, w, h
                    Layout()
                end)
            end
            building = false
            return H
        end
    end
    -- Popups first, as the page's sections run.
    local TooltipHeaderBuilder = SampleHeaderBuilder({
        { title = EllesmereUI.L("Popups"), show = function(header, place)
            if EllesmereUI.ShowPopupPreview then EllesmereUI.ShowPopupPreview(header, place) end
        end },
        { title = EllesmereUI.L("Tooltip"), show = function(header, place)
            if EllesmereUI.ShowTooltipPreview then EllesmereUI.ShowTooltipPreview(header, place) end
        end },
    })
    local function TooltipPreviewRepaint()
        if EllesmereUI._repaintTooltipPreview then EllesmereUI._repaintTooltipPreview() end
    end
    local function PopupPreviewRepaint()
        if EllesmereUI._repaintPopupPreview then EllesmereUI._repaintPopupPreview() end
    end

    -- The Loss of Control preview: a frame of our own with the art and the keys
    -- of Blizzard's (LossOfControlFrame.xml), so one function dresses both.
    local LOC_PREVIEW_H = 136
    local function BuildLossOfControlPreview(parent, y)
        local host = CreateFrame("Frame", nil, parent)
        host:SetSize(parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, LOC_PREVIEW_H - 12)
        host:SetPoint("TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y)
        local bg = host:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, 0.03)

        local f = CreateFrame("Frame", nil, host)
        f:SetSize(256, 58)
        f:SetPoint("CENTER")
        f.blackBg = f:CreateTexture(nil, "BACKGROUND")
        f.blackBg:SetTexture("Interface\\Cooldown\\LoC-ShadowBG")
        f.blackBg:SetVertexColor(1, 1, 1, 0.6)
        f.blackBg:SetAllPoints()
        f.RedLineTop = f:CreateTexture(nil, "BACKGROUND")
        f.RedLineTop:SetTexture("Interface\\Cooldown\\Loc-RedLine")
        f.RedLineTop:SetSize(236, 27)
        f.RedLineTop:SetPoint("BOTTOM", f, "TOP")
        f.RedLineBottom = f:CreateTexture(nil, "BACKGROUND")
        f.RedLineBottom:SetTexture("Interface\\Cooldown\\Loc-RedLine")
        f.RedLineBottom:SetTexCoord(0, 1, 1, 0)
        f.RedLineBottom:SetSize(236, 27)
        f.RedLineBottom:SetPoint("TOP", f, "BOTTOM")
        f.Icon = f:CreateTexture(nil, "ARTWORK")
        f.Icon:SetTexture(132298)  -- Kidney Shot
        f.AbilityName = f:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
        f.AbilityName:SetText(LOSS_OF_CONTROL_DISPLAY_STUN)
        f.Cooldown = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
        f.Cooldown:SetAllPoints(f.Icon)
        f.Cooldown:SetHideCountdownNumbers(true)
        f.Cooldown:SetDrawBling(false)
        f.Cooldown:SetSwipeColor(0.17, 0, 0, 0.64)
        f.TimeLeft = CreateFrame("Frame", nil, f)
        f.TimeLeft:SetSize(200, 20)
        local number = f.TimeLeft:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
        number:SetText("6.0")
        f.TimeLeft.NumberText = number
        f.TimeLeft.SecondsText = f.TimeLeft:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
        f.TimeLeft.SecondsText:SetText(LOSS_OF_CONTROL_SECONDS)

        -- A 6 second stun on repeat, only while the preview is on screen.
        local ticker, left
        local function Tick()
            left = left - 0.1
            if left < 0.05 then
                left = 6
                f.Cooldown:SetCooldown(GetTime(), 6)
            end
            number:SetFormattedText("%.1f", left)
        end
        local function Start()
            if ticker then return end
            left = 0
            Tick()
            ticker = C_Timer.NewTicker(0.1, Tick)
        end
        host:SetScript("OnShow", Start)
        host:SetScript("OnHide", function()
            if ticker then ticker:Cancel(); ticker = nil end
        end)
        if host:IsVisible() then Start() end
        return f
    end

    local function BuildTooltipsPage(pageName, parent, yOffset)
        if not EllesmereUIDB then EllesmereUIDB = {} end
        local W = EllesmereUI.Widgets
        local y = yOffset
        local _, h
        -- The border row helpers (BorderSizeSlider, BorderOffsetCfgs, AttachBorderControls) sit
        -- above this page, shared with the Loot Window card.
        -- Width Offset | Height Offset right below a Border Style row, only while its style is
        -- textured (a solid border has no offsets). Built in every pass so the y advance never differs.
        local function BorderOffsetRow(prefix, disabledFn, apply)
            local ocfgL, ocfgR = BorderOffsetCfgs(prefix, disabledFn, apply)
            if ocfgL then _, h = W:DualRow(parent, y, ocfgL, ocfgR); y = y - h end
        end

        -- The sample tooltip and popup head the page.
        if not EllesmereUI._prebuilding then
            EllesmereUI:SetContentHeader(TooltipHeaderBuilder)
        elseif EllesmereUI.ClearContentHeader then
            EllesmereUI:ClearContentHeader()
        end
        parent._showRowDivider = true

        _, h = W:Spacer(parent, y, 20);  y = y - h

        _, h = W:SectionHeader(parent, "BLIZZARD POPUPS & MENUS", y);  y = y - h

        local function popupOff() return EllesmereUIDB.reskinPopupsMenus == false end
        _, h = W:DualRow(parent, y,
            { type="toggle", text="Reskin Popups and Menus", undoReload=true,
              getValue=function()
                  -- Seeded from the old master by the blizzskin_reskin_master_split_v1
                  -- migration; independent thereafter. Default on.
                  return not EllesmereUIDB or EllesmereUIDB.reskinPopupsMenus ~= false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.reskinPopupsMenus = v
                  -- Resurrect Accept Glow runs only under the reskin: sync a shown popup now
                  if EllesmereUI._EnsureResurrectGlow then EllesmereUI._EnsureResurrectGlow() end
                  EllesmereUI:RefreshPage()  -- update the border cog, swatch and glow disabled states
                  EllesmereUI:ShowConfirmPopup({
                      title       = "Reload Required",
                      message     = "Reskin setting requires a UI reload to fully apply.",
                      confirmText = "Reload Now",
                      cancelText  = "Later",
                      reload      = true,
                  })
              end },
            { type="toggle", text="Resurrect Accept Glow",
              disabled=popupOff, disabledTooltip="Reskin Popups and Menus",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.resurrectAcceptGlow or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.resurrectAcceptGlow = v
                  if EllesmereUI._EnsureResurrectGlow then EllesmereUI._EnsureResurrectGlow() end
              end }
        );  y = y - h

        do
            local texValues,texOrder=EllesmereUI.GetBorderTextureDropdown()
            local outer
            outer,h=W:DualRow(parent,y,
                {type="dropdown",text="Border Style",disabled=popupOff,values=texValues,order=texOrder,getValue=function() return EllesmereUIDB.popupMenuBorderTexture or "solid" end,setValue=function(v) Look.BorderStyle("popupMenu", v); EllesmereUI:RefreshPage(true) end},
                BorderSizeSlider("popupMenu","Border Size",popupOff,PopupPreviewRepaint)); y=y-h
            outer._leftRegion._undoRecord = Look.BorderStyleUndo("popupMenu")
            -- Corner Radius (popupMenuBorderCornerRadius, unset = square): the cog beside
            -- Border Size, the color swatches left of it. The static popups and Blizzard's
            -- right-click menus round their background and this border on a Solid, Glow or
            -- Shadow style (a menu's background is a rounded one of ours over Blizzard's).
            -- The popups' buttons always round, whatever this reads.
            local popupRadius = EllesmereUI.AuraRadiusCogCfg(
                function() return EllesmereUIDB.popupMenuBorderTexture end,
                function() return tonumber(EllesmereUIDB.popupMenuBorderCornerRadius) or 0 end,
                function(v)
                    Look.PopupRadius(v)
                    PopupPreviewRepaint()
                end,
                popupOff, "Reskin Popups and Menus", "enabled")
            popupRadius.rows[1].tooltip = "Also rounds Blizzard's right-click menus."
            EllesmereUI.BuildInlineCog(outer._rightRegion, popupRadius)
            AttachBorderControls(outer,"popupMenu",popupOff,true,{ apply = PopupPreviewRepaint, gradient = "Reskin Popups and Menus" })
            BorderOffsetRow("popupMenu",popupOff,PopupPreviewRepaint)
            local buttons
            buttons,h=W:DualRow(parent,y,
                {type="dropdown",text="Button Border Style",disabled=popupOff,values=texValues,order=texOrder,getValue=function() return EllesmereUIDB.popupMenuButtonBorderTexture or "solid" end,setValue=function(v) Look.PopupButtonStyleColor(v); EllesmereUIDB.popupMenuButtonBorderTexture=v; EllesmereUIDB.popupMenuButtonBorderOffsetX=nil; EllesmereUIDB.popupMenuButtonBorderOffsetY=nil; if EllesmereUIDB.popupMenuButtonBorderThicknessPx then EllesmereUIDB.popupMenuButtonBorderThicknessPx=false end; EllesmereUI:RefreshPage(true) end},
                BorderSizeSlider("popupMenuButton","Button Border Size",popupOff,PopupPreviewRepaint)); y=y-h
            buttons._leftRegion._undoRecord = Look.PopupButtonStyleUndo
            AttachBorderControls(buttons,"popupMenuButton",popupOff,nil,{ apply = PopupPreviewRepaint, gradient = "Reskin Popups and Menus" })
            BorderOffsetRow("popupMenuButton",popupOff,PopupPreviewRepaint)
        end

        _,h=W:DualRow(parent,y,
            {type="colorpicker",text="Button Background",hasAlpha=true,disabled=popupOff,getValue=function() local c=EllesmereUIDB.popupMenuButtonBackgroundColor or {r=.1,g=.1,b=.1,a=.8}; return c.r,c.g,c.b,c.a end,setValue=function(r,g,b,a) EllesmereUIDB.popupMenuButtonBackgroundColor={r=r,g=g,b=b,a=a}; PopupPreviewRepaint() end},
            {type="multiSwatch",text="Element & Text Color",disabled=popupOff,swatches={
                -- Effective mode comes from the skin file's resolver: unset =
                -- native unless the legacy Accent Colored Elements opt-in is present.
                -- All four highlights read it so the default state is shown truthfully.
                {tooltip="Native Colors",hasAlpha=false,getValue=function() return 1,1,1 end,setValue=function() end,onClick=function() EllesmereUIDB.popupMenuButtonTextColorMode="native"; PopupPreviewRepaint(); EllesmereUI:RefreshPage() end,refreshAlpha=function() local m=EllesmereUI._getPopupMenuElementMode and EllesmereUI._getPopupMenuElementMode() or "native"; return m=="native" and 1 or .3 end},
                {tooltip="Accent Color",hasAlpha=false,getValue=function() local c=EllesmereUI.ELLESMERE_GREEN; return c.r,c.g,c.b end,setValue=function() end,onClick=function() EllesmereUIDB.popupMenuButtonTextColorMode="accent"; PopupPreviewRepaint(); EllesmereUI:RefreshPage() end,refreshAlpha=function() local m=EllesmereUI._getPopupMenuElementMode and EllesmereUI._getPopupMenuElementMode() or "native"; return m=="accent" and 1 or .3 end},
                {tooltip="Custom Color",hasAlpha=false,getValue=function() local c=EllesmereUIDB.popupMenuButtonTextColor or {r=1,g=1,b=1}; return c.r,c.g,c.b end,setValue=function(r,g,b) EllesmereUIDB.popupMenuButtonTextColorMode="custom"; EllesmereUIDB.popupMenuButtonTextColor={r=r,g=g,b=b}; PopupPreviewRepaint() end,onClick=function(self) local m=EllesmereUI._getPopupMenuElementMode and EllesmereUI._getPopupMenuElementMode() or "native"; if m~="custom" then EllesmereUIDB.popupMenuButtonTextColorMode="custom"; PopupPreviewRepaint(); EllesmereUI:RefreshPage(); return end self._eabOrigClick(self) end,refreshAlpha=function() local m=EllesmereUI._getPopupMenuElementMode and EllesmereUI._getPopupMenuElementMode() or "native"; return m=="custom" and 1 or .3 end},
                {tooltip="Class Color",hasAlpha=false,getValue=function() local _,k=UnitClass("player"); local c=RAID_CLASS_COLORS[k]; return c.r,c.g,c.b end,setValue=function() end,onClick=function() EllesmereUIDB.popupMenuButtonTextColorMode="class"; PopupPreviewRepaint(); EllesmereUI:RefreshPage() end,refreshAlpha=function() local m=EllesmereUI._getPopupMenuElementMode and EllesmereUI._getPopupMenuElementMode() or "native"; return m=="class" and 1 or .3 end},
            }}); y=y-h

        -- Rounded Buttons (roundedButtons, unset = on; owner 2026-12-01): the
        -- window skins' buttons and Blizzard popups' buttons, so the popups'
        -- reskin switch does not grey it. Live: the window buttons at once, the
        -- popups at their next show.
        _,h=W:DualRow(parent,y,
            {type="toggle",text="Rounded Buttons",
             tooltip="Rounds the corners of the buttons in skinned windows and Blizzard popups.",
             getValue=function() return EllesmereUIDB.roundedButtons ~= false end,
             setValue=function(v)
                 if v then EllesmereUIDB.roundedButtons = nil else EllesmereUIDB.roundedButtons = false end
                 if EllesmereUI._RefreshButtonRounding then EllesmereUI._RefreshButtonRounding() end
                 PopupPreviewRepaint()
             end},
            {type="colorpicker",text="Popup Background",hasAlpha=true,
             -- The queue popups take the color too, under their own toggle.
             disabled=function() return popupOff() and EllesmereUIDB.reskinQueuePopup == false end,
             disabledTooltip="Reskin Popups and Menus or Reskin Queue Popup",
             tooltip="Covers Blizzard's popups, the queue and role check popups and the group finder's sign up dialog.",
             getValue=function()
                 local c, RS = EllesmereUIDB.popupMenuBackgroundColor, EllesmereUI.RESKIN
                 if c then return c.r, c.g, c.b, c.a end
                 return RS.BG_R, RS.BG_G, RS.BG_B, RS.QT_ALPHA
             end,
             setValue=function(r,g,b,a)
                 EllesmereUIDB.popupMenuBackgroundColor = { r=r, g=g, b=b, a=a or 1 }
                 PopupPreviewRepaint()
             end}); y=y-h

        _, h = W:Spacer(parent, y, 20);  y = y - h

        local hdr
        hdr, h = W:SectionHeader(parent, "BLIZZARD TOOLTIP", y);  y = y - h

        -- "Reskin Tooltip" (customTooltips) is the master for this section: its
        -- reskin-driven sub-settings gray out (and stop applying) when it is off.
        -- Per-line tooltip content settings (titles, item level, M+ score, detailed
        -- tooltips) live in the Tooltip Extras checklist below it. Settings
        -- independent of the skin (Detailed Tooltips, Show Health Strip, Spell ID
        -- on Tooltip, Show Max Stack) stay editable with the reskin off.
        local function ttReskinOff()
            return EllesmereUIDB and EllesmereUIDB.customTooltips == false
        end

        -- The Move in Unlock Mode button on the tooltip's first section: its
        -- mover exists only while the fixed anchor is live (reskin on, Anchor
        -- to Cursor off), so the button greys out as the Growth Direction row does.
        EllesmereUI.BuildSectionUnlockJump(hdr, {
            key = "EUI_TooltipAnchor",
            disabled = function()
                return ttReskinOff() or (EllesmereUIDB and EllesmereUIDB.tooltipAnchorCursor and true or false)
            end,
            disabledTooltip = function()
                if ttReskinOff() then return "Reskin Tooltip" end
                return "This option does not apply while Anchor to Cursor is enabled"
            end })

        -- Show Health Strip works without the reskin as well; its cog restyles
        -- the reskinned bar, so the cog locks with the reskin off.
        local function stripHidden()
            return not (EllesmereUIDB and EllesmereUIDB.tooltipHideHealthStrip == false)
        end

        -- Reskin Tooltip | Show Tooltips
        local ttShowRow
        ttShowRow, h = W:DualRow(parent, y,
            { type="toggle", text="Reskin Tooltip", undoReload=true,
              getValue=function()
                  return not EllesmereUIDB or EllesmereUIDB.customTooltips ~= false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.customTooltips = v
                  if EllesmereUI.SyncAuraTooltipSkin then EllesmereUI.SyncAuraTooltipSkin() end
                  EllesmereUI:RefreshPage()  -- gray/ungray the rest of the section now
                  EllesmereUI:ShowConfirmPopup({
                      title       = "Reload Required",
                      message     = "Reskin setting requires a UI reload to fully apply.",
                      confirmText = "Reload Now",
                      cancelText  = "Later",
                      reload      = true,
                  })
              end },
            { type="dropdown", text="Show Tooltips",
              disabled=ttReskinOff, disabledTooltip="Reskin Tooltip",
              values={ always="Always", outOfCombat="Out of Combat", outOfBossCombat="Out of Boss Combat", never="Never" },
              order={ "always", "outOfCombat", "outOfBossCombat", "never" },
              getValue=function() return (EllesmereUIDB and EllesmereUIDB.tooltipShowMode) or "always" end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.tooltipShowMode = v
                  EllesmereUI:RefreshPage()  -- update the Use Modifier cog disabled state
              end }
        );  y = y - h

        -- Corner Radius cog on Reskin Tooltip (left region): the game tooltip
        -- with a solid border only; a textured style keeps its art, so the cog
        -- locks with one. A view over tooltipRoundedCorners, which was an on /
        -- off switch: unset reads as the default radius (rounded, as before),
        -- false as 0 (square); the default radius is stored as unset, 0 as
        -- false, any other radius as its number.
        do
            EllesmereUI.BuildInlineCog(ttShowRow._leftRegion, {
                gap = 9,
                disabled = function()
                    return ttReskinOff() or (EllesmereUIDB.tooltipBorderTexture or "solid") ~= "solid"
                end,
                disabledTooltip = function()
                    return ttReskinOff() and "Reskin Tooltip" or "This option only applies to the Solid border style"
                end,
                title = "Reskin Tooltip",
                rows = {
                    EllesmereUI.AuraRadiusRow(
                        function()
                            if EllesmereUI._tooltipCornerRadius then return EllesmereUI._tooltipCornerRadius() end
                            return 0
                        end,
                        function(v)
                            Look.TooltipRadius(v)
                            TooltipPreviewRepaint()
                        end),
                },
            })
        end

        -- "Use Modifier" cog on Show Tooltips (right region): while the chosen
        -- modifier is held, suppression is lifted so a hidden tooltip can be
        -- read on hover (e.g. peeking a spell in combat). Disabled (blocked +
        -- dimmed) when the reskin is off or the mode is "Always" (nothing hides).
        do
            local rightRgn = ttShowRow._rightRegion
            local function showModOff()
                if ttReskinOff() then return true end
                return ((EllesmereUIDB and EllesmereUIDB.tooltipShowMode) or "always") == "always"
            end
            EllesmereUI.BuildInlineCog(rightRgn, {
                gap = 9,
                disabled = showModOff,
                disabledTooltip = function()
                    return ttReskinOff() and "Reskin Tooltip" or "This option requires Show Tooltips to be set to hide tooltips"
                end,
                title = "Show Tooltips",
                rows = {
                    { type="dropdown", label="Peek Modifier",
                      values={ none="None", shift="Shift", control="Control", alt="Alt" },
                      order={ "none", "shift", "control", "alt" },
                      get=function() return (EllesmereUIDB and EllesmereUIDB.tooltipShowModifier) or "none" end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.tooltipShowModifier = v
                      end },
                },
            })
        end

        -- Anchor to Cursor | Growth Direction
        local ttAnchorRow
        ttAnchorRow, h = W:DualRow(parent, y,
            { type="toggle", text="Anchor to Cursor",
              disabled=ttReskinOff, disabledTooltip="Reskin Tooltip",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.tooltipAnchorCursor or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.tooltipAnchorCursor = v
                  if EllesmereUI._applyTooltipCursorAnchor then EllesmereUI._applyTooltipCursorAnchor() end
                  -- Re-park the fixed anchor (and seed it if this profile never
                  -- has) so turning the cursor mode off resumes cleanly.
                  if EllesmereUI._applyTooltipFixedAnchor then EllesmereUI._applyTooltipFixedAnchor() end
                  EllesmereUI:RefreshPage()  -- update the position cog + Growth Direction disabled states
              end },
            -- Default screen-anchored tooltip only (see ApplyGrowthDirection in
            -- EUI_BlizzardSkin_TooltipAnchor.lua): Blizzard picks the anchored corner
            -- dynamically from the tooltip's screen position; "Expand Up"/"Expand Down"
            -- force the vertical component of that corner. The cursor anchor re-points
            -- the tooltip itself, so this grays out while Anchor to Cursor is on.
            { type="dropdown", text="Growth Direction",
              disabled=function()
                  return ttReskinOff() or (EllesmereUIDB and EllesmereUIDB.tooltipAnchorCursor and true or false)
              end,
              disabledTooltip=function()
                  if ttReskinOff() then return "Reskin Tooltip" end
                  return "This option does not apply while Anchor to Cursor is enabled"
              end,
              values={ default="Default", up="Expand Up", down="Expand Down" },
              order={ "default", "up", "down" },
              getValue=function()
                  return (EllesmereUIDB and EllesmereUIDB.tooltipGrowthDirection) or "default"
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.tooltipGrowthDirection = v
              end }
        );  y = y - h

        -- Position control on Anchor to Cursor (left region): position + X/Y offset
        do
            local leftRgn = ttAnchorRow._leftRegion
            local function ttCursorOff()
                return not (EllesmereUIDB and EllesmereUIDB.tooltipAnchorCursor)
            end
            EllesmereUI.BuildInlineCog(leftRgn, {
                gap = 9,
                -- Reskin Tooltip first: the cursor anchor stands down without it.
                disabled = function() return ttReskinOff() or ttCursorOff() end,
                disabledTooltip = function()
                    if ttReskinOff() then return "Reskin Tooltip" end
                    return "Anchor to Cursor"
                end,
                title = "Cursor Tooltip Position",
                rows = {
                    { type="dropdown", label="Position",
                      values={ bottomright="Bottom Right", bottomleft="Bottom Left",
                               topright="Top Right", topleft="Top Left",
                               right="Right", left="Left", top="Top", bottom="Bottom",
                               center="Center" },
                      order={ "bottomright", "bottomleft", "topright", "topleft",
                              "right", "left", "top", "bottom", "center" },
                      get=function() return EllesmereUIDB and EllesmereUIDB.tooltipCursorPosition or "top" end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.tooltipCursorPosition = v
                      end },
                    { type="slider", label="Offset X", min=-100, max=100, step=1,
                      get=function() return (EllesmereUIDB and EllesmereUIDB.tooltipCursorOffsetX) or 0 end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.tooltipCursorOffsetX = v
                      end },
                    { type="slider", label="Offset Y", min=-100, max=100, step=1,
                      get=function() return (EllesmereUIDB and EllesmereUIDB.tooltipCursorOffsetY) or 0 end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.tooltipCursorOffsetY = v
                      end },
                },
            })
        end

        -- Tooltip Extras | Spell ID on Tooltip
        -- Tooltip Extras (left): the per-line tooltip content as one checklist,
        -- each entry on the key it has always used. It stays active with the
        -- reskin off because Detailed Tooltips (the UberTooltips CVar) works with
        -- the default Blizzard tooltip too; the reskin-driven entries lock instead.
        local lockTip = EllesmereUI.DisabledTooltip("Reskin Tooltip")
        local ttExtraItems = {
            { key="tooltipPlayerTitles", label="Player Titles", lockedFn=ttReskinOff, lockedTooltip=lockTip },
            { key="tooltipItemLevel", label="Item Level", lockedFn=ttReskinOff, lockedTooltip=lockTip },
            { key="tooltipMythicScore", label="M+ Score", lockedFn=ttReskinOff, lockedTooltip=lockTip },
            { key="tooltipShowMount", label="Mount", lockedFn=ttReskinOff, lockedTooltip=lockTip,
              tooltip="Green check if you own the mount, red X if not." },
            { key="tooltipShowGuildRank", label="Guild Rank", lockedFn=ttReskinOff, lockedTooltip=lockTip },
            { key="tooltipShowTarget", label="Unit Target", lockedFn=ttReskinOff, lockedTooltip=lockTip },
            { key="tooltipLevelColor", label="Level Difficulty Color", lockedFn=ttReskinOff, lockedTooltip=lockTip },
            { key="tooltipClassLineColor", label="Class Colored Spec", lockedFn=ttReskinOff, lockedTooltip=lockTip },
            { key="tooltipFactionColor", label="Faction Color", lockedFn=ttReskinOff, lockedTooltip=lockTip },
            { key="tooltipGuildmateColor", label="Highlight Guildmates", lockedFn=ttReskinOff, lockedTooltip=lockTip },
            { key="tooltipCompactLevel", label="Compact Level Line", lockedFn=ttReskinOff, lockedTooltip=lockTip,
              tooltip="Shows just level and race, like \"90 Tauren\"." },
            { key="tooltipAFKTag", label="Away Tag", lockedFn=ttReskinOff, lockedTooltip=lockTip },
            { key="uber", label="Detailed Tooltips" },
        }
        -- Global search sees row labels and tooltips only, so this row's entry,
        -- registered before the row (the index keeps the first one), carries the
        -- checklist's names as search text; it is never shown.
        if EllesmereUI._RegisterSearchEntry then
            local words = {}
            local function Word(s)
                words[#words + 1] = s
                local loc = EllesmereUI.L(s)
                if loc ~= s then words[#words + 1] = loc end
            end
            for i = 1, #ttExtraItems do Word(ttExtraItems[i].label) end
            local label = "Tooltip Extras"
            local labelLoc = EllesmereUI.L(label)
            EllesmereUI._RegisterSearchEntry(label, labelLoc ~= label and labelLoc or nil,
                table.concat(words, " "), EllesmereUI._buildingModule, EllesmereUI._buildingPage,
                EllesmereUI._SearchSection(parent))
        end
        local ttExtrasRow
        ttExtrasRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Tooltip Extras",
              values={ __placeholder = "..." }, order={ "__placeholder" },
              getValue=function() return "__placeholder" end, setValue=function() end },
            -- Front-end duplicate of the toggle in Global Settings > Developer;
            -- same EllesmereUIDB.showSpellID key read by the tooltip logic in
            -- EllesmereUI.lua (no separate backend). Independent of the reskin.
            { type="toggle", text="Spell ID on Tooltip",
              getValue=function()
                  return EllesmereUI.SpellIDOn()
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.showSpellID = v
                  if EllesmereUI.SyncAuraSpellIDCVar then EllesmereUI.SyncAuraSpellIDCVar() end
                  EllesmereUI:RefreshPage()  -- update the Use Modifier cog disabled state
              end }
        );  y = y - h

        if not EllesmereUI._prebuilding then
            local PP = EllesmereUI.PanelPP
            local lrgn = ttExtrasRow._leftRegion
            if lrgn._control then lrgn._control:Hide() end
            -- Unset value of each reskin-driven key ("uber" is the CVar entry).
            local EXTRA_DEFAULTS = {
                tooltipPlayerTitles = false, tooltipItemLevel = true, tooltipMythicScore = true,
                tooltipShowMount = false, tooltipShowGuildRank = false, tooltipShowTarget = false,
                tooltipLevelColor = false, tooltipClassLineColor = false, tooltipFactionColor = false,
                tooltipGuildmateColor = false, tooltipCompactLevel = false, tooltipAFKTag = false,
            }
            local extrasDD, extrasRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                lrgn, 170, lrgn:GetFrameLevel() + 2, ttExtraItems,
                function(k)
                    if k == "uber" then return GetCVar("UberTooltips") == "1" end
                    local v = EllesmereUIDB and EllesmereUIDB[k]
                    if v == nil then return EXTRA_DEFAULTS[k] end
                    return v and true or false
                end,
                function(k, v)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    if k == "uber" then
                        -- Only enforced on login after the user has toggled it once.
                        EllesmereUIDB.uberTooltipsManual = true
                        EllesmereUIDB.uberTooltips = v
                        EllesmereUI.SetCVar("UberTooltips", v and "1" or "0", "EllesmereUIBlizzardSkin")
                    else
                        EllesmereUIDB[k] = v
                        TooltipPreviewRepaint()
                    end
                end, nil, nil, nil, nil, nil, { undo = true })
            PP.Point(extrasDD, "RIGHT", lrgn, "RIGHT", -20, 0)
            lrgn._control = extrasDD
            lrgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(extrasRefresh)
        end

        -- "Use Modifier" cog on Spell ID on Tooltip (right region): the spell/item
        -- ID lines only show while the chosen modifier is held. Disabled (blocked +
        -- dimmed) when Spell ID on Tooltip is off, mirroring the cursor-position cog.
        do
            local rightRgn = ttExtrasRow._rightRegion
            local function sidOff()
                return not EllesmereUI.SpellIDOn()
            end
            EllesmereUI.BuildInlineCog(rightRgn, {
                gap = 9,
                disabled = sidOff,
                disabledTooltip = "Spell ID on Tooltip",
                title = "Spell ID",
                rows = {
                    { type="dropdown", label="Use Modifier",
                      values={ none="None", shift="Shift", control="Control", alt="Alt" },
                      order={ "none", "shift", "control", "alt" },
                      get=function() return (EllesmereUIDB and EllesmereUIDB.spellIDModifier) or "none" end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.spellIDModifier = v
                          -- The engine's aura ID line follows the held key: re-sync the
                          -- CVar and the key watcher.
                          if EllesmereUI.SyncAuraSpellIDCVar then EllesmereUI.SyncAuraSpellIDCVar() end
                      end },
                    { type="toggle", label="Show Icon ID",
                      get=function() return not EllesmereUIDB or EllesmereUIDB.showIconID ~= false end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.showIconID = v
                      end },
                    { type="toggle", label="Show Item ID",
                      get=function() return not EllesmereUIDB or EllesmereUIDB.showItemID ~= false end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.showItemID = v
                      end },
                },
            })
        end

        -- Show Max Stack for Items | Show Player Buffs
        local ttStackRow
        ttStackRow, h = W:DualRow(parent, y,
            -- Independent of the reskin, so it is NOT gated by "Reskin
            -- Tooltip" -- like Spell ID on Tooltip.
            { type="toggle", text="Show Max Stack for Items",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.showItemMaxStacks or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.showItemMaxStacks = v
                  EllesmereUI:RefreshPage()  -- update the Use Modifier cog disabled state
              end },
            { type="toggle", text="Show Player Buffs",
              disabled=ttReskinOff, disabledTooltip="Reskin Tooltip",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.tooltipShowBuffs or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.tooltipShowBuffs = v
                  if EllesmereUI._applyTooltipBuffs then EllesmereUI._applyTooltipBuffs() end
                  EllesmereUI:RefreshPage()  -- update the position cog disabled state
              end }
        );  y = y - h

        -- "Use Modifier" cog on Show Max Stack for Items (left region): the Max
        -- Stack line only shows while the chosen modifier is held. Disabled
        -- (blocked + dimmed) when the toggle is off, mirroring the Spell ID cog.
        do
            local leftRgn = ttStackRow._leftRegion
            local function iStacksOff()
                return not (EllesmereUIDB and EllesmereUIDB.showItemMaxStacks)
            end
            EllesmereUI.BuildInlineCog(leftRgn, {
                gap = 9,
                disabled = iStacksOff,
                disabledTooltip = "Show Max Stack for Items",
                title = "Item Stacks",
                rows = {
                    { type="dropdown", label="Use Modifier",
                      values={ none="None", shift="Shift", control="Control", alt="Alt" },
                      order={ "none", "shift", "control", "alt" },
                      get=function() return (EllesmereUIDB and EllesmereUIDB.itemStackModifier) or "none" end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.itemStackModifier = v
                      end },
                },
            })
        end

        -- Tooltip Buffs cog on Show Player Buffs (right region)
        do
            local function ttBuffsOff()
                return ttReskinOff() or not (EllesmereUIDB and EllesmereUIDB.tooltipShowBuffs)
            end
            local function setBuffs(key, v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB[key] = v
                if EllesmereUI._applyTooltipBuffs then EllesmereUI._applyTooltipBuffs() end
            end
            EllesmereUI.BuildInlineCog(ttStackRow._rightRegion, {
                gap = 9,
                disabled = ttBuffsOff,
                disabledTooltip = function()
                    return ttReskinOff() and "Reskin Tooltip" or "Show Player Buffs"
                end,
                title = "Tooltip Buffs",
                rows = {
                    { type="dropdown", label="Position",
                      values={ bottom="Bottom", top="Top", left="Left", right="Right" },
                      order={ "bottom", "top", "left", "right" },
                      get=function() return EllesmereUIDB and EllesmereUIDB.tooltipBuffPosition or "bottom" end,
                      set=function(v) setBuffs("tooltipBuffPosition", v) end },
                    { type="slider", label="Icon Size", min=12, max=40, step=1,
                      get=function() return EllesmereUIDB and EllesmereUIDB.tooltipBuffSize or 20 end,
                      set=function(v) setBuffs("tooltipBuffSize", v) end },
                    { type="slider", label="Icons Per Row", min=1, max=16, step=1,
                      get=function() return EllesmereUIDB and EllesmereUIDB.tooltipBuffsPerRow or 8 end,
                      set=function(v) setBuffs("tooltipBuffsPerRow", v) end },
                    { type="slider", label="Offset X", min=-100, max=100, step=1,
                      get=function() return EllesmereUIDB and EllesmereUIDB.tooltipBuffOffsetX or 0 end,
                      set=function(v) setBuffs("tooltipBuffOffsetX", v) end },
                    { type="slider", label="Offset Y", min=-100, max=100, step=1,
                      get=function() return EllesmereUIDB and EllesmereUIDB.tooltipBuffOffsetY or 0 end,
                      set=function(v) setBuffs("tooltipBuffOffsetY", v) end },
                },
            })
        end

        -- Show Health Strip | Background
        -- Background, the unified tooltip background: controls BOTH the Blizzard
        -- tooltip reskin and the EUI custom tooltips (read live via
        -- EllesmereUI.GetTooltipBg). Defaults to the RESKIN palette (#111111 @ 92%);
        -- the next tooltip shown picks up changes, so no reload is needed. One
        -- setting, like the Dark Mode Background on Appearance > Bars: the opacity
        -- slider with its color as an inline swatch.
        local ttStripRow
        ttStripRow, h = W:DualRow(parent, y,
            { type="toggle", text="Show Health Strip",
              getValue=function() return not stripHidden() end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.tooltipHideHealthStrip = not v
                  if EllesmereUI._applyTooltipHealthStrip then EllesmereUI._applyTooltipHealthStrip() end
                  EllesmereUI:RefreshPage()  -- update the strip cog disabled state
              end },
            { type="slider", text="Background", min=0, max=100, step=1,
              tooltipOnControl="Background Opacity", trackWidth=120,
              disabled=ttReskinOff, disabledTooltip="Reskin Tooltip",
              getValue=function()
                  local a = (EllesmereUIDB and EllesmereUIDB.tooltipBgOpacity) or EllesmereUI.RESKIN.TT_ALPHA
                  return math.floor(a * 100 + 0.5)
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.tooltipBgOpacity = v / 100
                  if EllesmereUI.SyncAuraTooltipSkin then EllesmereUI.SyncAuraTooltipSkin() end
              end }
        );  y = y - h

        do
            local leftRgn = ttStripRow._leftRegion
            -- Health strip texture dropdown: the shared bar catalogue behind a
            -- "Blizzard" entry (the unset default). The triple lives on ns so the
            -- SharedMedia appender, which registers by table identity, gets the same
            -- tables on every build.
            if not ns.ttStripTex then
                local tex, names, order = EllesmereUI.BuildBarTextureTables()
                ns.ttStripTex = { tex = tex, names = names, order = order }
            end
            local st = ns.ttStripTex
            EllesmereUI.AppendSharedMediaTextures(st.names, st.order, nil, st.tex)
            local stripTexValues, stripTexOrder = { blizzard = "Blizzard" }, { "blizzard" }
            for _, key in ipairs(st.order) do
                if key ~= "---" then
                    stripTexValues[key] = st.names[key] or key
                    stripTexOrder[#stripTexOrder + 1] = key
                end
            end
            stripTexValues._menuOpts = {
                itemHeight = 28,
                background = function(key)
                    if key == "blizzard" then return "Interface\\TargetingFrame\\UI-StatusBar" end
                    return EllesmereUI.ResolveTexturePath(st.tex, key, nil)
                end,
            }
            local function applyStripStyle()
                if EllesmereUI._applyTooltipHealthStripStyle then EllesmereUI._applyTooltipHealthStripStyle() end
            end
            EllesmereUI.BuildInlineCog(leftRgn, {
                gap = 9,
                disabled = function() return ttReskinOff() or stripHidden() end,
                disabledTooltip = function()
                    return ttReskinOff() and "Reskin Tooltip" or "Show Health Strip"
                end,
                title = "Health Strip",
                rows = {
                    { type="dropdown", label="Texture",
                      values=stripTexValues, order=stripTexOrder,
                      get=function()
                          return EllesmereUIDB and EllesmereUIDB.tooltipHealthStripTexture or "blizzard"
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.tooltipHealthStripTexture = (v ~= "blizzard") and v or nil
                          applyStripStyle()
                      end },
                    { type="slider", label="Height", min=1, max=8, step=1,
                      get=function()
                          return EllesmereUIDB and EllesmereUIDB.tooltipHealthStripHeight or 3
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.tooltipHealthStripHeight = (v ~= 3) and v or nil
                          applyStripStyle()
                      end },
                },
            })
        end
        if not EllesmereUI._prebuilding then
            EllesmereUI.BuildInlineSwatches(ttStripRow._rightRegion, {
                { tooltip = "Background Color",
                  getValue = function()
                      local c = EllesmereUIDB and EllesmereUIDB.tooltipBgColor
                      if c then return c.r, c.g, c.b, 1 end
                      local R = EllesmereUI.RESKIN
                      return R.BG_R, R.BG_G, R.BG_B, 1
                  end,
                  setValue = function(r, g, b)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.tooltipBgColor = { r = r, g = g, b = b }
                      if EllesmereUI.SyncAuraTooltipSkin then EllesmereUI.SyncAuraTooltipSkin() end
                  end },
            }, { disabled = ttReskinOff, disabledTooltip = "Reskin Tooltip" })
        end

        -- Border Style | Border Size
        do
            local texValues,texOrder=EllesmereUI.GetBorderTextureDropdown()
            local tooltipBorder
            tooltipBorder,h=W:DualRow(parent,y,
                {type="dropdown",text="Border Style",disabled=ttReskinOff,values=texValues,order=texOrder,getValue=function() return EllesmereUIDB.tooltipBorderTexture or "solid" end,setValue=function(v) Look.BorderStyle("tooltip", v); if EllesmereUI.SyncAuraTooltipSkin then EllesmereUI.SyncAuraTooltipSkin() end; EllesmereUI:RefreshPage(true) end},
                BorderSizeSlider("tooltip","Border Size",ttReskinOff,function() if EllesmereUI.SyncAuraTooltipSkin then EllesmereUI.SyncAuraTooltipSkin() end end)); y=y-h
            tooltipBorder._leftRegion._undoRecord = Look.BorderStyleUndo("tooltip", EllesmereUI.SyncAuraTooltipSkin)
            -- The engine aura tooltip follows the border only when synced (the sync repaints the preview too)
            local function TooltipBorderApply()
                if EllesmereUI.SyncAuraTooltipSkin then EllesmereUI.SyncAuraTooltipSkin() else TooltipPreviewRepaint() end
            end
            AttachBorderControls(tooltipBorder,"tooltip",ttReskinOff,true,{ apply = TooltipBorderApply })
            BorderOffsetRow("tooltip",ttReskinOff,TooltipBorderApply)
        end

        -- Text Size Scale (tooltipFontScale): the game tooltip's title and body sizes
        -- (_ttFontSpec in EUI_BlizzardSkin_TooltipSkin.lua) and our own tooltips'
        -- (EllesmereUI.TooltipFontScale), both read only under the reskin. Mirrored
        -- on the Fonts page as Tooltip Font Size Scale. The section's last slot.
        local ttTextScaleCfg = { type="slider", text="Text Size Scale",
            min=0.7, max=1.5, step=0.05, format="%.0f%%",
            displayMul=100,
            disabled=ttReskinOff, disabledTooltip="Reskin Tooltip",
            getValue=function()
                return EllesmereUIDB and EllesmereUIDB.tooltipFontScale or 1.0
            end,
            setValue=function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.tooltipFontScale = v
                TooltipPreviewRepaint()
            end }

        -- Show Item Level for Items, WoW Forever only: its weapon and armor tooltips
        -- carry no item level line (retail's do). Independent of the reskin, like
        -- Show Max Stack for Items; the hook (EllesmereUI.lua, ItemLevelTooltipHook) is
        -- registered on first enable. The section's last row, beside Text Size Scale.
        -- Not the Tooltip Extras "Item Level", which is a hovered player's average
        -- item level, drawn by the reskin.
        if not EllesmereUI.IS_FOREVER then
            _, h = W:DualRow(parent, y, ttTextScaleCfg, EllesmereUI.BlankRowCfg());  y = y - h
        else
            local ilvlRow
            ilvlRow, h = W:DualRow(parent, y,
                { type="toggle", text="Show Item Level for Items",
                  getValue=function()
                      return EllesmereUIDB and EllesmereUIDB.tooltipItemLevelItems or false
                  end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.tooltipItemLevelItems = v
                      if v and EllesmereUI.ActivateItemLevelTooltip then EllesmereUI.ActivateItemLevelTooltip() end
                      EllesmereUI:RefreshPage()  -- update the cog disabled state
                  end },
                ttTextScaleCfg
            );  y = y - h

            -- Item Level cog: modifier, position, line color, difference with the equipped
            -- item, and bags/quivers. Disabled while the toggle is off.
            local function ilvlSet(key, v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB[key] = v
            end
            EllesmereUI.BuildInlineCog(ilvlRow._leftRegion, {
                gap = 9,
                disabled = function() return not (EllesmereUIDB and EllesmereUIDB.tooltipItemLevelItems) end,
                disabledTooltip = "Show Item Level for Items",
                title = "Item Level",
                rows = {
                    { type="dropdown", label="Use Modifier",
                      values={ none="None", shift="Shift", control="Control", alt="Alt" },
                      order={ "none", "shift", "control", "alt" },
                      get=function() return (EllesmereUIDB and EllesmereUIDB.tooltipItemLevelItemsModifier) or "none" end,
                      set=function(v) ilvlSet("tooltipItemLevelItemsModifier", v) end },
                    { type="dropdown", label="Position",
                      values={ bottom="Bottom", name="Next to Name" },
                      order={ "bottom", "name" },
                      get=function() return (EllesmereUIDB and EllesmereUIDB.tooltipItemLevelItemsPosition) or "bottom" end,
                      set=function(v) ilvlSet("tooltipItemLevelItemsPosition", v) end },
                    { type="dropdown", label="Color",
                      values={ gold="Gold", white="White", quality="Item Quality" },
                      order={ "gold", "white", "quality" },
                      get=function() return (EllesmereUIDB and EllesmereUIDB.tooltipItemLevelItemsColor) or "gold" end,
                      set=function(v) ilvlSet("tooltipItemLevelItemsColor", v) end },
                    { type="toggle", label="Compare with Equipped",
                      get=function() return EllesmereUIDB and EllesmereUIDB.tooltipItemLevelItemsCompare or false end,
                      set=function(v) ilvlSet("tooltipItemLevelItemsCompare", v) end },
                    { type="toggle", label="Include Bags and Quivers",
                      get=function() return EllesmereUIDB and EllesmereUIDB.tooltipItemLevelItemsBags or false end,
                      set=function(v) ilvlSet("tooltipItemLevelItemsBags", v) end },
                },
            })
        end

        -----------------------------------------------------------------------
        --  Blizzard Bars, Popups & Buttons: on-screen elements that are not
        --  windows, so they get plain toggles here rather than cards on the
        --  Window Skins page.
        --
        --  EXACTLY TWO configs per DualRow below. W:DualRow takes a left and
        --  a right and SILENTLY DROPS a third -- a row shipped with three once
        --  rendered only two toggles and nothing errored.
        -----------------------------------------------------------------------
        _, h = W:SectionHeader(parent, "BLIZZARD BARS, POPUPS & BUTTONS", y);  y = y - h

        -- The slot configs, laid out per client below: WoW Forever has no
        -- extra action button, so its toggle is not built there and the
        -- queue pair moves up a slot.
        local widgetCfg =
            { type="toggle", text="Reskin Widget Bars", undoReload=true,
              tooltip="Covers event objective and nameplate bars.",
              getValue=function()
                  return not EllesmereUIDB or EllesmereUIDB.reskinWidgetBars ~= false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.reskinWidgetBars = v and true or false
                  -- Reload-bound, like the window packs: turned OFF, the skin
                  -- registers no events at all rather than running and
                  -- returning early, so the decision is taken once at login.
                  EllesmereUI:ShowConfirmPopup({
                      title       = "Reload Required",
                      message     = "Widget bar reskin requires a UI reload to apply.",
                      confirmText = "Reload Now",
                      cancelText  = "Later",
                      reload      = true,
                  })
              end }
        local extraCfg = not EllesmereUI.IS_FOREVER and
            { type="toggle", text="Reskin Extra Action Buttons", undoReload=true,
              getValue=function()
                  -- DEFAULT OFF: opt-in, so nil reads as unchecked.
                  return EllesmereUIDB and EllesmereUIDB.reskinExtraActionButton == true
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.reskinExtraActionButton = v and true or false
                  if not v then
                      EllesmereUI:ShowConfirmPopup({
                          title       = "Reload Required",
                          message     = "Disabling the extra action button reskin requires a UI reload to restore Blizzard's default style.",
                          confirmText = "Reload Now",
                          cancelText  = "Later",
                          reload      = true,
                      })
                  end
              end } or nil
        local queueCfg =
            { type="toggle", text="Reskin Queue Popup", undoReload=true,
              getValue=function()
                  -- Independent, default on (not tied to any master reskin toggle).
                  return not EllesmereUIDB or EllesmereUIDB.reskinQueuePopup ~= false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.reskinQueuePopup = v
                  if not v and EllesmereUI.ShowConfirmPopup then
                      EllesmereUI:ShowConfirmPopup({
                          title       = "Reload Required",
                          message     = "Disabling queue popup reskin requires a UI reload to restore Blizzard's default style.",
                          confirmText = "Reload Now",
                          cancelText  = "Later",
                          reload      = true,
                      })
                  end
              end }
        local timerCfg =
            { type="toggle", text="Show Queue Timer",
              getValue=function()
                  return not EllesmereUIDB or EllesmereUIDB.showQueueTimer ~= false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.showQueueTimer = v
                  EllesmereUI:RefreshPage()  -- update the style cog + swatch disabled states
              end }

        local timerBarsCfg =
            { type="toggle", text="Reskin Timer Bars", undoReload=true,
              tooltip="Covers the breath, fatigue and feign death bars.",
              getValue=function()
                  -- DEFAULT OFF: opt-in, so nil reads as unchecked.
                  return EllesmereUIDB and EllesmereUIDB.reskinTimerBars == true
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.reskinTimerBars = v and true or false
                  if v and EllesmereUI._TimerBarsInstall then EllesmereUI._TimerBarsInstall() end
                  -- Shows or hides the TIMER BARS section below.
                  EllesmereUI:RefreshPage(true)
                  if not v then
                      EllesmereUI:ShowConfirmPopup({
                          title       = "Reload Required",
                          message     = "Disabling the timer bar reskin requires a UI reload to restore Blizzard's default style.",
                          confirmText = "Reload Now",
                          cancelText  = "Later",
                          reload      = true,
                      })
                  end
              end }
        local locCfg =
            { type="toggle", text="Reskin Loss of Control", undoReload=true,
              tooltip="The alert shown while you are stunned, silenced or otherwise lose control. Its position and size are set in Edit Mode.",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.reskinLossOfControl == true
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.reskinLossOfControl = v and true or false
                  if v and EllesmereUI._LossOfControlInstall then EllesmereUI._LossOfControlInstall() end
                  -- Shows or hides the LOSS OF CONTROL section below.
                  EllesmereUI:RefreshPage(true)
                  if not v then
                      EllesmereUI:ShowConfirmPopup({
                          title       = "Reload Required",
                          message     = "Disabling the Loss of Control reskin requires a UI reload to restore Blizzard's default style.",
                          confirmText = "Reload Now",
                          cancelText  = "Later",
                          reload      = true,
                      })
                  end
              end }
        local vehicleLeaveCfg =
            { type="toggle", text="Reskin Vehicle Leave Button", undoReload=true,
              tooltip="The button that leaves a vehicle or ends a taxi flight.",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.reskinVehicleLeaveButton == true
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.reskinVehicleLeaveButton = v and true or false
                  if v and EllesmereUI._VehicleLeaveInstall then EllesmereUI._VehicleLeaveInstall() end
                  if not v then
                      EllesmereUI:ShowConfirmPopup({
                          title       = "Reload Required",
                          message     = "Disabling the vehicle leave button reskin requires a UI reload to restore Blizzard's default style.",
                          confirmText = "Reload Now",
                          cancelText  = "Later",
                          reload      = true,
                      })
                  end
              end }
        local function QueueButtonOff()
            return not (EllesmereUIDB and EllesmereUIDB.reskinQueueButton == true)
        end
        local function SetQueueButton(key, v)
            if not EllesmereUIDB then EllesmereUIDB = {} end
            EllesmereUIDB[key] = v
            ns.ApplyQueueButton()
        end
        local queueButtonCfg =
            { type="toggle", text="Reskin Queue Status Button",
              tooltip="Replaces Blizzard's queue eye with a plain icon.",
              getValue=function() return not QueueButtonOff() end,
              setValue=function(v)
                  SetQueueButton("reskinQueueButton", v and true or false)
                  EllesmereUI:RefreshPage()  -- its cog and swatches
              end }
        -- The regions the inline controls below sit on, whichever slot their
        -- toggle took.
        local hudRow, queueRow, lastRow, widgetRgn, queueRgn, timerRgn, queueButtonRgn
        if extraCfg then
            hudRow, h = W:DualRow(parent, y, widgetCfg, extraCfg);  y = y - h
            queueRow, h = W:DualRow(parent, y, queueCfg, timerCfg);  y = y - h
            _, h = W:DualRow(parent, y, timerBarsCfg, vehicleLeaveCfg);  y = y - h
            lastRow, h = W:DualRow(parent, y, queueButtonCfg, locCfg);  y = y - h
            queueButtonRgn = lastRow and lastRow._leftRegion
            widgetRgn = hudRow and hudRow._leftRegion
            queueRgn = queueRow and queueRow._leftRegion
            timerRgn = queueRow and queueRow._rightRegion
        else
            hudRow, h = W:DualRow(parent, y, widgetCfg, queueCfg);  y = y - h
            queueRow, h = W:DualRow(parent, y, timerCfg, timerBarsCfg);  y = y - h
            lastRow, h = W:DualRow(parent, y, vehicleLeaveCfg, queueButtonCfg);  y = y - h
            queueButtonRgn = lastRow and lastRow._rightRegion
            _, h = W:DualRow(parent, y, locCfg, EllesmereUI.BlankRowCfg());  y = y - h
            widgetRgn = hudRow and hudRow._leftRegion
            queueRgn = hudRow and hudRow._rightRegion
            timerRgn = queueRow and queueRow._leftRegion
        end

        -- Minimum widget bar size (plate-hosted covers), a cog on "Reskin Widget
        -- Bars": the floor below which a shrunken nameplate's bar scales itself
        -- up. 0 = off (default, mirror Blizzard's rect exactly).
        if widgetRgn then
            local lrgn  = widgetRgn
            local function CogOff()
                -- Same default-on test the toggle itself uses: nil means on.
                return not (not EllesmereUIDB or EllesmereUIDB.reskinWidgetBars ~= false)
            end
            EllesmereUI.BuildInlineCog(lrgn, {
                anchorTo = lrgn._control,
                disabled = CogOff, disabledTooltip = "Reskin Widget Bars",
                tip = "Smaller bars, such as on nameplates, are scaled up to this size.",
                title = "Widget Bar Size",
                rows  = {
                    { type="slider", label="Minimum", min=0, max=24, step=1,
                      get=function()
                          local v = EllesmereUIDB and EllesmereUIDB.widgetBarMinSize
                          if type(v) == "number" then return v end
                          return 0
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.widgetBarMinSize = v
                          -- Live: the seam re-reads and books one refresh; nil
                          -- only while the reskin is off (cog greyed then).
                          if EllesmereUI._HUDWidgetSetMinSize then
                              EllesmereUI._HUDWidgetSetMinSize()
                          end
                      end },
                },
            })
        end

        -- Red "!" warning left of the Reskin Queue Popup toggle while a mover addon
        -- that conflicts with the reskin is loaded
        local _eqolLoaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("EnhanceQoL")
        if _eqolLoaded and queueRgn and not EllesmereUI._prebuilding then
            local rgn = queueRgn
            local toggle = rgn._control
            if toggle then
                local fontPath = (EllesmereUI.GetFontPath()) or "Fonts\\FRIZQT__.TTF"
                local warnBtn = CreateFrame("Button", nil, rgn)
                warnBtn:SetSize(28, 28)
                warnBtn:SetPoint("RIGHT", toggle, "LEFT", -4, 0)
                warnBtn:SetFrameLevel(rgn:GetFrameLevel() + 5)
                local warnFS = warnBtn:CreateFontString(nil, "OVERLAY")
                warnFS:SetFont(fontPath, 28, "")
                warnFS:SetTextColor(1, 0.3, 0.3, 1)
                warnFS:SetText("!")
                warnFS:SetPoint("CENTER")
                warnBtn:SetScript("OnEnter", function(self)
                    EllesmereUI.ShowWidgetTooltip(self, "Enhance QoL's Mover may conflict with this reskin. The reskin is auto-disabled when its mover is active.")
                end)
                warnBtn:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            end
        end

        -- Style cog + countdown text color swatch (left of it) on the Show Queue Timer toggle.
        if timerRgn then
            local PP = EllesmereUI.PanelPP
            local QT = EllesmereUI.QUEUE_TIMER
            local function timerOff()
                return EllesmereUIDB and EllesmereUIDB.showQueueTimer == false
            end
            local function Get(key, default)
                return (EllesmereUIDB and EllesmereUIDB[key]) or default
            end
            local function Set(key, v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB[key] = v
                if EllesmereUI.RefreshQueueTimerStyle then EllesmereUI.RefreshQueueTimerStyle() end
            end

            EllesmereUI.BuildInlineCog(timerRgn, {
                disabled = timerOff,
                disabledTooltip = "Show Queue Timer",
                title = "Queue Timer Style",
                rows = {
                    { type="slider", label="Text Size", min=6, max=24, step=1,
                      get=function() return Get("queueTimerTextSize", QT.TEXT_SIZE) end,
                      set=function(v) Set("queueTimerTextSize", v) end },
                    { type="slider", label="Bar Height", min=4, max=24, step=1,
                      get=function() return Get("queueTimerBarHeight", QT.BAR_HEIGHT) end,
                      set=function(v) Set("queueTimerBarHeight", v) end },
                    { type="slider", label="Text Offset Y", min=-20, max=20, step=1,
                      get=function() return Get("queueTimerTextOffsetY", QT.TEXT_OFFSET_Y) end,
                      set=function(v) Set("queueTimerTextOffsetY", v) end },
                },
            })

            if not EllesmereUI._prebuilding then
                local qtSwatch, qtSwatchRefresh = EllesmereUI.BuildColorSwatch(timerRgn,
                    timerRgn:GetFrameLevel() + 5,
                    function()
                        local c = EllesmereUIDB and EllesmereUIDB.queueTimerTextColor
                        return (c and c.r) or QT.TEXT_R, (c and c.g) or QT.TEXT_G, (c and c.b) or QT.TEXT_B
                    end,
                    function(r, g, b) Set("queueTimerTextColor", { r = r, g = g, b = b }) end,
                    false, EllesmereUI.INLINE_SWATCH_SIZE)
                PP.Point(qtSwatch, "RIGHT", timerRgn._lastInline or timerRgn._control, "LEFT", -8, 0)
                timerRgn._lastInline = qtSwatch
                qtSwatch:HookScript("OnEnter", function(self)
                    EllesmereUI.ShowWidgetTooltip(self, "Countdown Text Color")
                end)
                qtSwatch:HookScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

                -- Called at build time too: the refresh list only runs on page show.
                local function UpdQueueTimerState()
                    local off = timerOff()
                    qtSwatch:SetAlpha(off and 0.15 or 1); qtSwatch:EnableMouse(not off)
                    qtSwatchRefresh()
                end
                EllesmereUI.RegisterWidgetRefresh(UpdQueueTimerState)
                UpdQueueTimerState()
            end
        end

        -- Style cog, then the border and background swatches, on Reskin Queue
        -- Status Button. The look's unset values live with the runtime.
        if queueButtonRgn then
            local QLook = ns.QueueButtonLook
            local function LookSlider(label, key, lo, hi)
                return { type="slider", label=label, min=lo, max=hi, step=1,
                    get=function() return QLook(key) end,
                    set=function(v) SetQueueButton("queueButton" .. key, v) end }
            end
            local function LookSwatch(tooltip, key)
                return { tooltip = tooltip, hasAlpha = true,
                    getValue = function() local c = QLook(key); return c.r, c.g, c.b, c.a or 1 end,
                    setValue = function(r, g, b, a) SetQueueButton("queueButton" .. key, { r = r, g = g, b = b, a = a or 1 }) end }
            end
            EllesmereUI.BuildInlineCog(queueButtonRgn, {
                disabled = QueueButtonOff, disabledTooltip = "Reskin Queue Status Button",
                title = "Queue Status Button",
                rows = {
                    LookSlider("Button Size", "Size", 20, 48),
                    LookSlider("Icon Size", "IconSize", 12, 36),
                    LookSlider("Border Size", "BorderSize", 0, 4),
                    EllesmereUI.AuraRadiusRow(function() return QLook("CornerRadius") end,
                        function(v) SetQueueButton("queueButtonCornerRadius", v) end),
                    { type="toggle", label="Pulse Animation",
                      get=function() return QLook("Pulse") end,
                      set=function(v) SetQueueButton("queueButtonPulse", v and true or false) end },
                },
            })
            EllesmereUI.BuildInlineSwatches(queueButtonRgn, {
                LookSwatch("Border Color", "BorderColor"),
                LookSwatch("Background Color", "BgColor"),
            }, { disabled = QueueButtonOff, disabledTooltip = "Reskin Queue Status Button" })
        end

        -----------------------------------------------------------------------
        --  Timer Bars: Blizzard's breath, fatigue and feign death bars
        --  (EUI_BlizzardSkin_HUD.lua). Shown only while "Reskin Timer Bars"
        --  (above) is on. Look settings apply live through
        --  EllesmereUI._TimerBarsRefresh; only turning it off needs a reload.
        -----------------------------------------------------------------------
        local TB = EllesmereUI.TIMER_BARS
        if TB and EllesmereUIDB.reskinTimerBars == true then
            local prefix = "timerBars"
            local function Get(key, default)
                local v = EllesmereUIDB[key]
                if v == nil then return default end
                return v
            end
            local function apply()
                if EllesmereUI._TimerBarsRefresh then EllesmereUI._TimerBarsRefresh() end
            end
            local function Set(key, v)
                EllesmereUIDB[key] = v
                apply()
            end
            local function GetColor(key, default)
                local c = EllesmereUIDB[key] or default
                return c.r, c.g, c.b, 1
            end
            local function SetColor(key)
                return function(r, g, b) Set(key, { r = r, g = g, b = b }) end
            end
            -- The Accent fill as the bar draws it (Window Skins' bar fill)
            local function AccentFill()
                local r, g, b = TB.AccentFill()
                return r, g, b, 1
            end
            local function typeColorsOn() return Get("timerBarsTypeColors", false) == true end
            local function textOff() return Get("timerBarsShowText", true) == false end
            local function borderOff() return not EllesmereUIDB[prefix.."BorderTexture"] end

            _, h = W:SectionHeader(parent, "TIMER BARS", y);  y = y - h

            local timerBarTexValues, timerBarTexOrder = BarTextureMenu()

            -- Fill Color (opacity + Custom | Class | Accent) | Background (opacity + color)
            local colorRow
            colorRow, h = W:DualRow(parent, y,
                { type="slider", text="Fill Color", min=0, max=100, step=1, trackWidth=120,
                  tooltip="Opacity of the bar fill.",
                  getValue=function() return Get("timerBarsFillOpacity", TB.FILL_OPACITY) end,
                  setValue=function(v) Set("timerBarsFillOpacity", v) end },
                { type="slider", text="Background", min=0, max=100, step=1, trackWidth=120,
                  tooltip="Opacity of the bar background.",
                  getValue=function() return Get("timerBarsBgOpacity", 100) end,
                  setValue=function(v) Set("timerBarsBgOpacity", v) end }
            ); y = y - h
            if not EllesmereUI._prebuilding then
                local function FillMode() return Get("timerBarsFillMode", "accent") end
                local function ModeSwatch(mode, tip, getValue, setValue)
                    return { tooltip = tip,
                      disabled = typeColorsOn, disabledTooltip = "Color by Timer Type", requireState = "disabled",
                      getValue = getValue, setValue = setValue or function() end,
                      onClick = function(self)
                          if FillMode() ~= mode or not setValue then
                              Set("timerBarsFillMode", mode); EllesmereUI:RefreshPage()
                              return
                          end
                          if self._eabOrigClick then self._eabOrigClick(self) end
                      end,
                      refreshAlpha = function() return FillMode() == mode and 1 or 0.3 end }
                end
                EllesmereUI.BuildInlineSwatches(colorRow._leftRegion, {
                    ModeSwatch("custom", "Custom Color",
                        function() if EllesmereUIDB.timerBarsFillColor then return GetColor("timerBarsFillColor") end return AccentFill() end,
                        function(r, g, b)
                            EllesmereUI._PickerKeys(EllesmereUIDB, nil, "timerBarsFillColor")
                            EllesmereUIDB.timerBarsFillMode = "custom"
                            Set("timerBarsFillColor", { r = r, g = g, b = b })
                        end),
                    ModeSwatch("class", "Class Color", function()
                        local _, classFile = UnitClass("player")
                        local cc = classFile and EllesmereUI.GetClassColor(classFile)
                        if cc then return cc.r, cc.g, cc.b, 1 end
                        return 1, 1, 1, 1
                    end),
                    ModeSwatch("accent", "Accent Color", AccentFill),
                })
            end
            -- The background's Gradient (the parent's gradient swatch) before its color:
            -- from the Background color (its Start) to its own color, at the Background
            -- opacity. Keys timerBarsBgGradientEnabled / Dir / Color, unset = off. Built
            -- outside the prebuild guard (the builder registers it for the search).
            EllesmereUI.BuildInlineSwatches(colorRow._rightRegion, {
                { tooltip = "Gradient", hasAlpha = false,
                  getValue = function() return GetColor("timerBarsBgGradientColor", { r = 0.20, g = 0.20, b = 0.80 }) end,
                  setValue = SetColor("timerBarsBgGradientColor"),
                  gradientPicker = EllesmereUI.GradientPickerKeys(function() return EllesmereUIDB end,
                      "timerBarsBgGradientEnabled", "timerBarsBgGradientDir", apply, {
                          start = function() return GetColor("timerBarsBgColor", TB.BG) end,
                          setStart = SetColor("timerBarsBgColor"),
                          snapshot = function()
                              return EllesmereUI.KeySnapshot(EllesmereUIDB, apply, "timerBarsBgGradientEnabled",
                                  "timerBarsBgGradientDir", "timerBarsBgGradientColor", "timerBarsBgColor")
                          end,
                      }) },
                { tooltip = "Background Color",
                  getValue = function() return GetColor("timerBarsBgColor", TB.BG) end,
                  setValue = SetColor("timerBarsBgColor") },
            })

            -- Color by Timer Type (Breath | Fatigue | Feign Death) | Bar Texture
            local typeRow
            typeRow, h = W:DualRow(parent, y,
                { type="toggle", text="Color by Timer Type",
                  getValue=typeColorsOn,
                  setValue=function(v) Set("timerBarsTypeColors", v and true or false); EllesmereUI:RefreshPage() end },
                { type="dropdown", text="Bar Texture",
                  values=timerBarTexValues, order=timerBarTexOrder,
                  getValue=function() return Get("timerBarsTexture", "none") end,
                  setValue=function(v) Look.TimerBarsTexture(v); apply() end }
            ); y = y - h
            if not EllesmereUI._prebuilding then
                local function TypeSwatch(tk, tip)
                    return { tooltip = tip,
                      disabled = function() return not typeColorsOn() end, disabledTooltip = "Color by Timer Type",
                      getValue = function() return GetColor("timerBars"..tk.."Color", TB.TYPE[tk]) end,
                      setValue = SetColor("timerBars"..tk.."Color") }
                end
                EllesmereUI.BuildInlineSwatches(typeRow._leftRegion, {
                    TypeSwatch("Breath", "Breath"),
                    TypeSwatch("Fatigue", "Fatigue"),
                    TypeSwatch("Feign", "Feign Death"),
                })
            end

            -- Width | Height, capped at Blizzard's timer frame (its size belongs to Edit Mode).
            _, h = W:DualRow(parent, y,
                { type="slider", text="Width", min=TB.MIN_W, max=TB.MAX_W, step=1,
                  getValue=function() return Get("timerBarsWidth", TB.WIDTH) end,
                  setValue=function(v) Set("timerBarsWidth", v) end },
                { type="slider", text="Height", min=TB.MIN_H, max=TB.MAX_H, step=1,
                  getValue=function() return Get("timerBarsHeight", TB.HEIGHT) end,
                  setValue=function(v) Set("timerBarsHeight", v) end }
            ); y = y - h

            -- Border Style | Border Size, as on the Loot Window card: Default keeps the 1px black edge.
            local bValues, bOrder = DefaultableBorderValues()
            local borderRow
            borderRow, h = W:DualRow(parent, y,
                { type="dropdown", text="Border Style",
                  values=bValues, order=bOrder,
                  getValue=function() return EllesmereUIDB[prefix.."BorderTexture"] or "default" end,
                  setValue=function(v)
                      SetDefaultableBorderStyle(prefix, v)
                      apply()
                      EllesmereUI:RefreshPage(true)
                  end },
                BorderSizeSlider(prefix, "Border Size", borderOff, apply, "Border Style")
            ); y = y - h
            borderRow._leftRegion._undoRecord = Look.BorderStyleUndo(prefix, apply)
            -- Corner Radius (EllesmereUI_RoundedCorners.lua): the cog beside Border Size, the
            -- color swatches left of it. Only a picked Solid, Glow or Shadow style rounds.
            do
                EllesmereUI.BuildInlineCog(borderRow._rightRegion, {
                    title = "Corner Radius", tip = "Corner Radius",
                    disabled = function()
                        return borderOff() or not EllesmereUI.RoundedStyleOK(EllesmereUIDB[prefix.."BorderTexture"])
                    end,
                    disabledTooltip = "This option requires the Solid, Glow or Shadow border style.",
                    rows = EllesmereUI.RoundedCornerRows({
                        { type = "slider", label = "Corner Radius", min = 0, max = EllesmereUI.ROUNDED_MAX_RADIUS, step = 1,
                          get = function() return Get("timerBarsCornerRadius", 0) end,
                          set = function(v) Look.TimerBarsRadius(v); apply() end },
                    }, function() return EllesmereUIDB.timerBarsCornerMask end,
                       function(v) Look.TimerBarsCorners(v); apply() end),
                })
            end
            AttachBorderControls(borderRow, prefix, borderOff, false, { apply = apply, gradient = "Border Style", defaultable = true })
            local ocfgL, ocfgR = BorderOffsetCfgs(prefix, borderOff, apply, "Border Style")
            if ocfgL then _, h = W:DualRow(parent, y, ocfgL, ocfgR); y = y - h end

            -- Show Name (cog + color) | blank
            local nameRow
            nameRow, h = W:DualRow(parent, y,
                { type="toggle", text="Show Name",
                  getValue=function() return Get("timerBarsShowText", true) ~= false end,
                  setValue=function(v) Set("timerBarsShowText", v and true or false); EllesmereUI:RefreshPage() end },
                EllesmereUI.BlankRowCfg()
            ); y = y - h
            do
                EllesmereUI.BuildInlineCog(nameRow._leftRegion, {
                    title = "Name Text",
                    disabled = textOff, disabledTooltip = "Show Name",
                    rows = {
                        { type="slider", label="Text Size", min=6, max=24, step=1,
                          get=function() return Get("timerBarsTextSize", TB.TEXT_SIZE) end,
                          set=function(v) Set("timerBarsTextSize", v) end },
                        { type="slider", label="Text Offset X", min=-100, max=100, step=1,
                          get=function() return Get("timerBarsTextX", 0) end,
                          set=function(v) Set("timerBarsTextX", v) end },
                        { type="slider", label="Text Offset Y", min=-20, max=20, step=1,
                          get=function() return Get("timerBarsTextY", 0) end,
                          set=function(v) Set("timerBarsTextY", v) end },
                    },
                })
            end
            if not EllesmereUI._prebuilding then
                EllesmereUI.BuildInlineSwatches(nameRow._leftRegion, {
                    { tooltip = "Text Color",
                      getValue = function() return GetColor("timerBarsTextColor", { r = 1, g = 1, b = 1 }) end,
                      setValue = SetColor("timerBarsTextColor") },
                }, { disabled = textOff, disabledTooltip = "Show Name" })
            end
        end
        -----------------------------------------------------------------------
        --  Loss of Control: Blizzard's alert (EUI_BlizzardSkin_HUD.lua). Shown
        --  only while "Reskin Loss of Control" (above) is on. Every setting
        --  applies live through EllesmereUI._LossOfControlRefresh.
        -----------------------------------------------------------------------
        if EllesmereUIDB and EllesmereUIDB.reskinLossOfControl == true then
            local preview
            local function apply()
                if EllesmereUI._LossOfControlRefresh then EllesmereUI._LossOfControlRefresh() end
                if preview then EllesmereUI._LossOfControlDress(preview, true) end
            end
            local function Get(key, default)
                local v = EllesmereUIDB[key]
                if v == nil then return default end
                return v
            end
            local function Set(key, v) EllesmereUIDB[key] = v; apply() end
            local function Swatch(key, tooltip, def)
                return { tooltip = tooltip,
                  getValue = function()
                      local c = EllesmereUIDB[key]
                      if c then return c.r, c.g, c.b, 1 end
                      return def, def, def, 1
                  end,
                  setValue = function(r, g, b) Set(key, { r = r, g = g, b = b }) end }
            end
            local function Toggle(key, default, text, tooltip)
                return { type="toggle", text=text, tooltip=tooltip,
                  getValue=function() return Get(key, default) end,
                  setValue=function(v) Set(key, v and true or false); EllesmereUI:RefreshPage() end }
            end
            local function CogToggle(key, default, label)
                return { type="toggle", label=label,
                  get=function() return Get(key, default) end,
                  set=function(v) Set(key, v and true or false); EllesmereUI:RefreshPage() end }
            end
            local function Slider(key, default, label, min, max)
                return { type="slider", label=label, min=min, max=max, step=1,
                  get=function() return Get(key, default) end,
                  set=function(v) Set(key, v) end }
            end
            local function Dropdown(key, default, label, values, order)
                return { type="dropdown", label=label, values=values, order=order,
                  get=function() return Get(key, default) end,
                  set=function(v) Set(key, v) end }
            end
            local anchorValues = { CENTER = "Center", TOP = "Top", BOTTOM = "Bottom", LEFT = "Left", RIGHT = "Right" }
            local anchorOrder  = { "CENTER", "TOP", "BOTTOM", "LEFT", "RIGHT" }
            local outlineValues = { none = "Drop Shadow", outline = "Outline", thick = "Thick Outline" }
            local outlineOrder  = { "none", "outline", "thick" }
            local function iconOff() return not Get("locCleanIcon", true) end
            local function layoutOff() return not Get("locCustomLayout", false) end

            _, h = W:SectionHeader(parent, "LOSS OF CONTROL", y);  y = y - h

            -- Live preview, dressed by the same code as Blizzard's frame.
            if not EllesmereUI._prebuilding then
                preview = BuildLossOfControlPreview(parent, y)
                EllesmereUI._LossOfControlDress(preview, true)
            end
            y = y - LOC_PREVIEW_H

            _, h = W:DualRow(parent, y,
                Toggle("locHideBg", true, "Hide Background"),
                Toggle("locHideGlow", true, "Hide Red Glow"));  y = y - h

            -- Icon Style (cog + border color) | Compact Icon Layout (cog)
            local iconRow
            iconRow, h = W:DualRow(parent, y,
                Toggle("locCleanIcon", true, "Icon Style"),
                Toggle("locCustomLayout", false, "Compact Icon Layout",
                    "Puts the timer and the ability name around the icon instead of beside it."));  y = y - h
            local radius = Slider("locIconCornerRadius", 0, "Corner Radius", 0, EllesmereUI.ROUNDED_MAX_RADIUS)
            radius.disabled = function() return Get("locIconBorderSize", 1) == 0 end
            radius.disabledTooltip = "Border Size"
            EllesmereUI.BuildInlineCog(iconRow._leftRegion, {
                title = "Icon Style",
                disabled = iconOff, disabledTooltip = "Icon Style",
                rows = {
                    Slider("locIconBorderSize", 1, "Border Size", 0, 6),
                    radius,
                    CogToggle("locCroppedIcon", false, "Cropped Icon"),
                    EllesmereUI.CropRow(function() return EllesmereUIDB.locCropAmount end,
                        function(v) Set("locCropAmount", v) end,
                        function() return not Get("locCroppedIcon", false) end, "Cropped Icon"),
                    CogToggle("locHideSwipe", false, "Hide Cooldown Swipe"),
                },
            })
            EllesmereUI.BuildInlineCog(iconRow._rightRegion, {
                title = "Compact Icon Layout",
                disabled = layoutOff, disabledTooltip = "Compact Icon Layout",
                rows = {
                    Dropdown("locTimerAnchor", "CENTER", "Timer Anchor", anchorValues, anchorOrder),
                    Slider("locTimerX", 0, "Timer Offset X", -80, 80),
                    Slider("locTimerY", 0, "Timer Offset Y", -80, 80),
                    Dropdown("locTextAnchor", "BOTTOM", "Ability Anchor", anchorValues, anchorOrder),
                    Slider("locTextX", 0, "Ability Offset X", -80, 80),
                    Slider("locTextY", 0, "Ability Offset Y", -80, 80),
                },
            })

            -- Timer Text (cog + color) | Ability Text (cog + color)
            local textRow
            textRow, h = W:DualRow(parent, y,
                Toggle("locShowTimer", true, "Timer Text"),
                Toggle("locShowText", true, "Ability Text"));  y = y - h
            EllesmereUI.BuildInlineCog(textRow._leftRegion, {
                title = "Timer Text",
                disabled = function() return not Get("locShowTimer", true) end, disabledTooltip = "Timer Text",
                rows = {
                    Slider("locTimerSize", 20, "Size", 8, 40),
                    Dropdown("locTimerOutline", "none", "Outline", outlineValues, outlineOrder),
                    CogToggle("locHideSeconds", true, "Hide \"seconds\" Text"),
                },
            })
            EllesmereUI.BuildInlineCog(textRow._rightRegion, {
                title = "Ability Text",
                disabled = function() return not Get("locShowText", true) end, disabledTooltip = "Ability Text",
                rows = {
                    Slider("locTextSize", 16, "Size", 8, 40),
                    Dropdown("locTextOutline", "none", "Outline", outlineValues, outlineOrder),
                },
            })

            if not EllesmereUI._prebuilding then
                EllesmereUI.BuildInlineSwatches(iconRow._leftRegion,
                    { Swatch("locIconBorderColor", "Icon Border Color", 0) },
                    { disabled = iconOff, disabledTooltip = "Icon Style" })
                EllesmereUI.BuildInlineSwatches(textRow._leftRegion,
                    { Swatch("locTimerColor", "Timer Text Color", 1) })
                EllesmereUI.BuildInlineSwatches(textRow._rightRegion,
                    { Swatch("locTextColor", "Ability Text Color", 1) })
            end
        end

        return math.abs(y)
    end

    ---------------------------------------------------------------------------
    --  Character Sheet card content (Blizzard Window Skins page). The style
    --  choice lives on the card header dropdown; everything here is the
    --  window's sub-settings, built as direct children of the page wrapper so
    --  inline search and nav deep-links still see them.
    ---------------------------------------------------------------------------
    -- Section headers inside window-skin cards: title indented 5px to sit
    -- with the card chrome (the divider stays full width).
    local function WSCardSection(parent, text, y)
        local W = EllesmereUI.Widgets
        local hf, h = W:SectionHeader(parent, text, y)
        if hf and hf._label then
            EllesmereUI.PanelPP.Point(hf._label, "BOTTOMLEFT", hf, "BOTTOMLEFT", 5, 8)
        end
        return hf, h
    end

    local function WSReloadPopup(message)
        EllesmereUI:ShowConfirmPopup({
            title       = "Reload Required",
            message     = message,
            confirmText = "Reload Now",
            cancelText  = "Later",
            reload      = true,
        })
    end

    local function PromptForCharacterTabsReload()
        if ns.ForeverBottomTabsNeedReload and ns.ForeverBottomTabsNeedReload() then
            WSReloadPopup("Changing Character Sheet tabs requires a UI reload.")
        end
    end

    local function BuildCharacterSheetContent(parent, y)
        local W = EllesmereUI.Widgets
        local _, h
        local PP = EllesmereUI.PanelPP

        local function themedOff()
            return EllesmereUIDB and EllesmereUIDB.themedCharacterSheet == false
        end
        -- The card's Blizz Default, as the sheet runs it this session (the
        -- choice is latched at load; a change reloads).
        local stock = ns.CharSheetStock()
        -- Blizz Default only: "Blizzard UI Color" (on unless turned off)
        -- paints every stat category in Blizzard's yellow, so the color
        -- swatches stand down while it is on. On WoW Forever Blizz Default
        -- keeps Blizzard's own stats list, colors included, so they always
        -- stand down.
        local function blizzColorsOn()
            return stock
                and (EllesmereUI.IS_FOREVER or not (EllesmereUIDB and EllesmereUIDB.charSheetBlizzColors == false))
        end

        local function AttachDisabledOverlay(target)
            if EllesmereUI._prebuilding then return end
            local block = CreateFrame("Frame", nil, target)
            block:SetAllPoints(target)
            block:SetFrameLevel(target:GetFrameLevel() + 10)
            block:EnableMouse(true)
            local bg = EllesmereUI.SolidTex(block, "BACKGROUND", 0, 0, 0, 0)
            bg:SetAllPoints()
            block:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(block, EllesmereUI.DisabledTooltip("Character Sheet"))
            end)
            block:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            local function refresh()
                if themedOff() then block:Show(); target:SetAlpha(0.3)
                else block:Hide(); target:SetAlpha(1) end
            end
            EllesmereUI.RegisterWidgetRefresh(refresh); refresh()
        end

        -- Blizz Default keeps Blizzard's own character sheet with our stats
        -- section, slot text and socket strip: the gem icons and Icon Zoom
        -- are the EllesmereUI sheet's own, so Gems leaves the Item Details
        -- list and Icon Zoom greys out there.
        local function csGate(cfg)
            if stock then
                cfg.disabled        = function() return true end
                cfg.disabledTooltip = "Character Sheet: Blizz Default"
                cfg.requireState    = "disabled"
                cfg.rawTooltip      = nil
                cfg._blizzGated     = true
            end
            return cfg
        end

        ---------------------------------------------------------------------------
        --  CORE OPTIONS
        ---------------------------------------------------------------------------
        _, h = WSCardSection(parent, "CORE OPTIONS", y);  y = y - h

        -- Blizzard's own slot icons under Blizz Default (the inspect sheet
        -- keeps its stored zoom).
        local iconZoomDefault = ns.ForeverIconZoomDefault or 0.07
        local function GetIconZoom()
            return (EllesmereUIDB and EllesmereUIDB.charSheetIconZoom) or iconZoomDefault
        end
        local iconZoomCfg = csGate({ type="slider", text="Icon Zoom", min=0, max=0.20, step=0.01,
              getValue=GetIconZoom,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.charSheetIconZoom = v
                  if EllesmereUI._refreshCharSheetIconZoom then EllesmereUI._refreshCharSheetIconZoom() end
              end })

        -- WoW Forever's Show Item Level, on the character sheet and the
        -- inspect sheet: one dropdown over the sheet's shown key (on unless
        -- false; Never writes it false and keeps the position) and its
        -- position key (beside the slot unless set, or inside its icon).
        local function ItemLevelDropdown(showKey, posKey, refresh, disabled, disabledTooltip)
            return { type="dropdown", text="Show Item Level",
              values={ never="Never", beside="Beside Slot", icontop="Icon Top", iconcenter="Icon Center", iconbottom="Icon Bottom" },
              order={ "never", "beside", "icontop", "iconcenter", "iconbottom" },
              disabled=disabled, disabledTooltip=disabledTooltip,
              getValue=function()
                  if EllesmereUIDB and EllesmereUIDB[showKey] == false then return "never" end
                  return EllesmereUIDB and EllesmereUIDB[posKey] or "beside"
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB[showKey] = v ~= "never"
                  if v ~= "never" then EllesmereUIDB[posKey] = v end
                  local fn = EllesmereUI[refresh]
                  if fn then fn() end
              end }
        end
        -- Ticking Show Item Stats there moves an item level that sits beside
        -- the slot into the icon's bottom, out of the stats line (Never and a
        -- position inside the icon stay). Only on that click: unticking moves
        -- nothing back, and nothing else ever moves the position.
        local function LevelIntoIcon(showKey, posKey)
            local db = EllesmereUIDB
            if db[showKey] ~= false and (db[posKey] or "beside") == "beside" then
                db[posKey] = "iconbottom"
            end
        end

        if not EllesmereUI.IS_FOREVER then
            -- Mythic+ Rating | Item Details: a checkbox dropdown, a view over
            -- the item level, upgrade track and gem keys (each on unless
            -- false). The gem icons are the EllesmereUI sheet's own, so Blizz
            -- Default leaves Gems out of the list. Tertiary Stats only adds to
            -- Stat Letters, so it locks while that is off.
            local function statLettersOff()
                return not (EllesmereUIDB and EllesmereUIDB.charSheetItemStats == true)
            end
            local ITEM_DETAILS = {
                { key="showItemLevel",    label="Item Level",    refresh="_refreshItemLevelVisibility" },
                { key="showUpgradeTrack", label="Upgrade Track", refresh="_refreshUpgradeTrackVisibility" },
                { key="charSheetItemStats", label="Stat Letters", refresh="_refreshCharSheetSlotLabels", optIn=true },
                { key="charSheetItemStatsTertiary", label="Tertiary Stats", refresh="_refreshCharSheetSlotLabels", optIn=true,
                  lockedFn=statLettersOff, excludeFromSummaryFn=statLettersOff,
                  lockedTooltip=EllesmereUI.DisabledTooltip("Stat Letters") },
            }
            if not stock then
                ITEM_DETAILS[#ITEM_DETAILS + 1] = { key="showGems", label="Gems", refresh="_refreshGemsVisibility" }
            end
            local coreRow1
            coreRow1, h = W:DualRow(parent, y,
                { type="toggle", text="Mythic+ Rating",
                  getValue=function() return EllesmereUIDB and EllesmereUIDB.showMythicRating or false end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.showMythicRating = v
                      if EllesmereUI._updateMythicRatingDisplay then EllesmereUI._updateMythicRatingDisplay() end
                  end },
                { type="label", text="Item Details" }
            );  y = y - h
            if not EllesmereUI._prebuilding then
                local rgn = coreRow1._rightRegion
                -- Keys are on unless false; an optIn key is off unless true.
                local refreshOf, optIn = {}, {}
                for _, item in ipairs(ITEM_DETAILS) do
                    refreshOf[item.key] = item.refresh
                    optIn[item.key] = item.optIn
                end
                local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                    rgn, 210, rgn:GetFrameLevel() + 2, ITEM_DETAILS,
                    function(key)
                        if optIn[key] then return EllesmereUIDB and EllesmereUIDB[key] == true or false end
                        return not (EllesmereUIDB and EllesmereUIDB[key] == false)
                    end,
                    function(key, v)
                        if not EllesmereUIDB then EllesmereUIDB = {} end
                        EllesmereUIDB[key] = v
                        local refresh = EllesmereUI[refreshOf[key]]
                        if refresh then refresh() end
                    end, nil, nil, nil, nil, nil, { undo = true })
                PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
                rgn._control = cbDD
                rgn._lastInline = nil
                EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
            end
            AttachDisabledOverlay(coreRow1)

            -- Socket Panel | Icon Zoom (greyed under Blizz Default). Both
            -- looks show the socket strip: under Blizz Default it hangs below
            -- Blizzard's sheet in its tab art
            -- (EllesmereUIBlizzardSkin_SocketPanel.lua).
            local socketRow
            socketRow, h = W:DualRow(parent, y,
                { type="toggle", text="Socket Panel",
                  tooltip="Click a socket to gem it.",
                  getValue=function() return EllesmereUIDB and EllesmereUIDB.charSheetSocketPanel ~= false end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.charSheetSocketPanel = v
                      if EllesmereUI._refreshCharSheetSocketPanel then EllesmereUI._refreshCharSheetSocketPanel() end
                      EllesmereUI:RefreshPage()
                  end },
                iconZoomCfg);  y = y - h
            AttachDisabledOverlay(socketRow)

            -- Inline cog on Socket Panel: stat letters on the gem icons (off
            -- unless turned on).
            do
                EllesmereUI.BuildInlineCog(socketRow._leftRegion, {
                    disabled = function() return EllesmereUIDB and EllesmereUIDB.charSheetSocketPanel == false end,
                    disabledTooltip = "Socket Panel",
                    title = "Socket Panel Settings",
                    rows = {
                        { type="toggle", label="Stat Letters",
                          tooltip="Letters: C Crit, H Haste, M Mastery, V Versatility.",
                          get=function() return EllesmereUIDB and EllesmereUIDB.charSheetSocketPanelStats == true or false end,
                          set=function(v)
                              if not EllesmereUIDB then EllesmereUIDB = {} end
                              EllesmereUIDB.charSheetSocketPanelStats = v
                              if EllesmereUI._refreshCharSheetSocketPanel then EllesmereUI._refreshCharSheetSocketPanel() end
                          end },
                    },
                })
            end
        else
            -- WoW Forever has no Mythic+, upgrade tracks or sockets. Show
            -- Item Stats (a key of this client's own, off unless turned on)
            -- shows each item's main and secondary stat (or its armor when
            -- it has none) and each weapon's damage per second. Icon Zoom
            -- greys out under Blizz Default.
            local statsRow
            statsRow, h = W:DualRow(parent, y,
                ItemLevelDropdown("showItemLevel", "charSheetItemLevelPos", "_refreshItemLevelVisibility"),
                { type="toggle", text="Show Item Stats",
                  getValue=function() return EllesmereUIDB and EllesmereUIDB.charSheetShowItemStats == true or false end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.charSheetShowItemStats = v
                      if v then LevelIntoIcon("showItemLevel", "charSheetItemLevelPos") end
                      if EllesmereUI._refreshUpgradeTrackVisibility then EllesmereUI._refreshUpgradeTrackVisibility() end
                      -- The Show Item Level dropdown beside it shows the move
                      EllesmereUI:RefreshPage()
                  end });  y = y - h
            AttachDisabledOverlay(statsRow)
        end

        -- Enchants (this sheet and the inspect sheet): a view over the
        -- sheet's shown key (on unless false) and its names key; None leaves
        -- the names key as it was. WoW Forever's enchants carry no icon, so
        -- the middle mode is the plain name there and Text the colored one.
        -- The Text Size cog shows only while the enchants show as text.
        local function EnchantValues()
            if EllesmereUI.IS_FOREVER then
                return { none="None", icons="Text", text="Colored Text" }
            end
            return { none="None", icons="Icons + Hover", text="Text" }
        end
        local function EnchantMode(showKey, namesKey)
            if EllesmereUIDB and EllesmereUIDB[showKey] == false then return "none" end
            if EllesmereUIDB and EllesmereUIDB[namesKey] then return "text" end
            return "icons"
        end
        local function SetEnchantMode(showKey, namesKey, v)
            if not EllesmereUIDB then EllesmereUIDB = {} end
            EllesmereUIDB[showKey] = v ~= "none"
            if v ~= "none" then EllesmereUIDB[namesKey] = v == "text" end
        end
        local function EnchantTextShown(showKey, namesKey)
            local mode = EnchantMode(showKey, namesKey)
            return mode == "text" or (EllesmereUI.IS_FOREVER and mode == "icons")
        end

        local enchGemRow
        enchGemRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Enchants",
              values=EnchantValues(), order={ "none", "icons", "text" },
              getValue=function() return EnchantMode("showEnchants", "charSheetEnchantNames") end,
              setValue=function(v)
                  SetEnchantMode("showEnchants", "charSheetEnchantNames", v)
                  if EllesmereUI._refreshEnchantsVisibility then EllesmereUI._refreshEnchantsVisibility() end
                  if EllesmereUI._refreshCharSheetSlotLabels then EllesmereUI._refreshCharSheetSlotLabels() end
                  -- Shows or hides the Text Size cog
                  EllesmereUI:RefreshPage()
              end },
            -- WoW Forever has no PvP item level: Icon Zoom takes its place.
            EllesmereUI.IS_FOREVER and iconZoomCfg or { type="toggle", text="Show PvP Item Level",
              getValue=function() return EllesmereUIDB and EllesmereUIDB.showPvpItemLevel or false end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.showPvpItemLevel = v
                  if EllesmereUI._updatePvpIlvlDisplay then EllesmereUI._updatePvpIlvlDisplay() end
              end }
        );  y = y - h
        AttachDisabledOverlay(enchGemRow)

        do
            local cogBtn = EllesmereUI.BuildInlineCog(enchGemRow._leftRegion, {
                title = "Enchant Text",
                rows = {
                    { type="slider", label="Text Size", min=6, max=20, step=1,
                      get=function() return (EllesmereUIDB and EllesmereUIDB.charSheetEnchantSize) or 9 end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.charSheetEnchantSize = v
                          if EllesmereUI._refreshCharSheetSlotLabels then EllesmereUI._refreshCharSheetSlotLabels() end
                      end },
                },
            })
            if not EllesmereUI._prebuilding then
                local function UpdateCogVis()
                    cogBtn:SetShown(EnchantTextShown("showEnchants", "charSheetEnchantNames"))
                end
                EllesmereUI.RegisterWidgetRefresh(UpdateCogVis)
                UpdateCogVis()
            end
        end

        -- Durability | Season Panel. The panel greys out with the sheet off;
        -- durability stays live either way. The panel is retail only.
        local seasonCfg
        if not EllesmereUI.IS_FOREVER then
            seasonCfg = { type="toggle", text="Season Panel",
              tooltip="Adds an Omnium Folio shortcut beside the socket panel.",
              disabled=themedOff, disabledTooltip="Character Sheet",
              getValue=function() return not (EllesmereUIDB and EllesmereUIDB.charSheetSeasonPanel == false) end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.charSheetSeasonPanel = v
                  if EllesmereUI._refreshCharSheetSocketPanel then EllesmereUI._refreshCharSheetSocketPanel() end
                  EllesmereUI:RefreshPage()
              end }
        end
        -- Gear flyout item levels: its own section on retail, beside
        -- Durability on WoW Forever (the section's only option there).
        -- Quality of Life draws the flyout's item levels and stat letters
        -- (EllesmereUIQoL_GearFlyout.lua, which this module's standalone build
        -- brings along), so their rows grey out while that file did not load.
        local function flyoutOff() return EllesmereUI._gearFlyout ~= true end
        local flyoutLevelsCfg = { type="toggle",
              text=EllesmereUI.IS_FOREVER and "Flyout Item Levels" or "Show Item Levels",
              disabled=flyoutOff, disabledTooltip="Quality of Life",
              getValue=function() return EllesmereUIDB and EllesmereUIDB.flyoutItemLevels or false end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.flyoutItemLevels = v
              end }
        local durSeasonRow
        durSeasonRow, h = W:DualRow(parent, y,
            { type="toggle", text="Show Item Durability",
              getValue=function() return EllesmereUIDB and EllesmereUIDB.showCharSheetDurability or false end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.showCharSheetDurability = v
                  if v then
                      if EllesmereUIDB.charSheetDurabilityLocation == nil then
                          EllesmereUIDB.charSheetDurabilityLocation = "model"
                      end
                      if EllesmereUIDB.charSheetDurabilityShowLabel == nil then
                          EllesmereUIDB.charSheetDurabilityShowLabel = true
                      end
                  end
                  if EllesmereUI._updateCharSheetDurability then EllesmereUI._updateCharSheetDurability() end
                  if EllesmereUI._updateScrollHeaderOffset then EllesmereUI._updateScrollHeaderOffset() end
                  EllesmereUI:RefreshPage()
              end },
            seasonCfg or (EllesmereUI.IS_FOREVER and flyoutLevelsCfg) or EllesmereUI.BlankRowCfg()
        );  y = y - h

        do
            local durRows = {
                    { type="dropdown", label="Location",
                      values={ model="Above Model", header="Stats Header", footer="Frame Footer" },
                      order={ "model", "header", "footer" },
                      get=function()
                          return EllesmereUIDB and EllesmereUIDB.charSheetDurabilityLocation or "model"
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.charSheetDurabilityLocation = v
                          if EllesmereUI._updateCharSheetDurability then EllesmereUI._updateCharSheetDurability() end
                          if EllesmereUI._updateScrollHeaderOffset then EllesmereUI._updateScrollHeaderOffset() end
                      end },
                    { type="toggle", label="Show Label",
                      get=function() return not EllesmereUIDB or EllesmereUIDB.charSheetDurabilityShowLabel ~= false end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.charSheetDurabilityShowLabel = v
                          if EllesmereUI._updateCharSheetDurability then EllesmereUI._updateCharSheetDurability() end
                      end },
            }
            -- WoW Forever: always above the model, so no Location.
            if EllesmereUI.IS_FOREVER then table.remove(durRows, 1) end
            EllesmereUI.BuildInlineCog(durSeasonRow._leftRegion, {
                disabled = function() return not (EllesmereUIDB and EllesmereUIDB.showCharSheetDurability) end,
                disabledTooltip = "Show Item Durability",
                title = "Durability Settings",
                rows = durRows,
            })

            -- Inline cog on Season Panel: the Great Vault shortcut is its own opt-in.
            if seasonCfg then
                EllesmereUI.BuildInlineCog(durSeasonRow._rightRegion, {
                    disabled = function() return themedOff() or (EllesmereUIDB and EllesmereUIDB.charSheetSeasonPanel == false) end,
                    disabledTooltip = function() return themedOff() and "Character Sheet" or "Season Panel" end,
                    title = "Season Panel Settings",
                    rows = {
                        { type="toggle", label="Great Vault Shortcut",
                          get=function() return EllesmereUIDB and EllesmereUIDB.charSheetSeasonVault == true or false end,
                          set=function(v)
                              if not EllesmereUIDB then EllesmereUIDB = {} end
                              EllesmereUIDB.charSheetSeasonVault = v
                              if EllesmereUI._refreshCharSheetSocketPanel then EllesmereUI._refreshCharSheetSocketPanel() end
                          end },
                    },
                })
            end
        end

        if EllesmereUI.IS_FOREVER then
            local tabsRow
            tabsRow, h = W:DualRow(parent, y,
                { type="toggle", text="Show Average Item Level",
                  disabled=themedOff, disabledTooltip="Character Sheet",
                  getValue=function() return not (EllesmereUIDB and EllesmereUIDB.charSheetShowAvgIlvl == false) end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.charSheetShowAvgIlvl = v
                      if EllesmereUI._refreshCharSheetAvgIlvl then EllesmereUI._refreshCharSheetAvgIlvl() end
                  end },
                EllesmereUI.BlankRowCfg()
            );  y = y - h
            AttachDisabledOverlay(tabsRow)
        end

        _, h = W:Spacer(parent, y, 10);  y = y - h

        ---------------------------------------------------------------------------
        --  GEAR FLYOUT
        ---------------------------------------------------------------------------
        -- The popup of same-slot items from an equipped slot. Item levels and
        -- stat letters enhance Blizzard's own flyout, so they stay live with the
        -- sheet off; the slot arrows belong to the sheet and grey out with it.
        -- The sheet's own slot letters live under Item Details (Stat Letters,
        -- Tertiary Stats). All off unless turned on.
        -- WoW Forever: its one option sits beside Durability instead.
        if not EllesmereUI.IS_FOREVER then
            _, h = WSCardSection(parent, "GEAR FLYOUT", y);  y = y - h

            local flyoutStatsCfg = { type="toggle", text="Show Item Stats",
                  tooltip="Letters: C Crit, H Haste, M Mastery, V Versatility.",
                  disabled=flyoutOff, disabledTooltip="Quality of Life",
                  getValue=function() return EllesmereUIDB and EllesmereUIDB.flyoutItemStats or false end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.flyoutItemStats = v
                      EllesmereUI:RefreshPage()
                  end }
            _, h = W:DualRow(parent, y, flyoutLevelsCfg, flyoutStatsCfg);  y = y - h

            _, h = W:DualRow(parent, y,
                { type="toggle", text="Tertiary Stat Letters",
                  tooltip="Letters: L Leech, A Avoidance, S Speed.",
                  disabled=function() return flyoutOff() or not (EllesmereUIDB and EllesmereUIDB.flyoutItemStats) end,
                  disabledTooltip=function() return flyoutOff() and "Quality of Life" or "Show Item Stats" end,
                  getValue=function() return EllesmereUIDB and EllesmereUIDB.flyoutItemStatsTertiary == true or false end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.flyoutItemStatsTertiary = v
                  end },
                { type="toggle", text="Hide Slot Flyout Arrows",
                  disabled=themedOff, disabledTooltip="Character Sheet",
                  getValue=function() return EllesmereUIDB and EllesmereUIDB.charSheetHideSlotFlyoutArrows == true end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.charSheetHideSlotFlyoutArrows = v
                      if EllesmereUI._refreshCharSheetSlotFlyoutArrows then EllesmereUI._refreshCharSheetSlotFlyoutArrows() end
                  end }
            );  y = y - h

            _, h = W:Spacer(parent, y, 10);  y = y - h
        end

        ---------------------------------------------------------------------------
        --  STAT DISPLAY
        ---------------------------------------------------------------------------
        -- WoW Forever keeps Blizzard's own stat list: none of these apply.
        if not EllesmereUI.IS_FOREVER then
        _, h = WSCardSection(parent, "STAT DISPLAY", y);  y = y - h

        -- Every control here is a view over the keys the sheet already reads
        -- (showStatCategory_*, the Secondary/Tertiary Raw and Both pairs, the
        -- highlight pair, showManaStat, showCrest_*, statCategoryColors):
        -- nothing new is stored and nothing is written until a control changes.
        -- key = the showStatCategory_ suffix, color = the statCategoryColors key.
        local STAT_SECTIONS = {
            { key = "Attributes",     label = "Attributes",      color = "Attributes",      def = { r = 0.047, g = 0.824, b = 0.616 } },
            { key = "SecondaryStats", label = "Secondary Stats", color = "Secondary Stats", def = { r = 0.471, g = 0.255, b = 0.784 } },
            { key = "Tertiary",       label = "Tertiary Stats",  color = "Tertiary Stats",  def = { r = 0.859, g = 0.325, b = 0.855 } },
            { key = "Attack",         label = "Attack",          color = "Attack",          def = { r = 1,     g = 0.353, b = 0.122 } },
            { key = "Defense",        label = "Defense",         color = "Defense",         def = { r = 0.247, g = 0.655, b = 1 } },
            { key = "Crests",         label = "Crests",          color = "Crests",          def = { r = 1,     g = 0.784, b = 0.341 } },
            { key = "PvP",            label = "PvP",             color = "PvP",             def = { r = 0.671, g = 0.431, b = 0.349 } },
        }
        -- Same test as the sheet's own UpdateStatCategoryVisibility
        local function SectionShown(key)
            return not (EllesmereUIDB and EllesmereUIDB["showStatCategory_" .. key] == false)
        end
        local function SecOrTerShown()
            return SectionShown("SecondaryStats") or SectionShown("Tertiary")
        end

        -- Stat Sections (checkbox dropdown + cog) | Show Diminishing Returns
        local sectionsRow
        sectionsRow, h = W:DualRow(parent, y,
            { type="label", text="Stat Sections" },
            { type="toggle", text="Show Diminishing Returns",
              getValue=function() return EllesmereUIDB and EllesmereUIDB.showAdjustedStats or false end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.showAdjustedStats = v
              end }
        );  y = y - h
        local leftRgn = sectionsRow._leftRegion
        if not EllesmereUI._prebuilding then
            -- Each section's color swatch sits on its row of the dropdown; dimmed while
            -- Blizzard UI Color applies or the section is unchecked.
            local items = {}
            for i, sec in ipairs(STAT_SECTIONS) do
                local key, label, colorKey, def = sec.key, sec.label, sec.color, sec.def
                items[i] = { key = key, label = label, swatch = {
                    get = function()
                        local c = EllesmereUIDB and EllesmereUIDB.statCategoryColors and EllesmereUIDB.statCategoryColors[colorKey]
                        if c then return c.r, c.g, c.b, 1 end
                        return def.r, def.g, def.b, 1
                    end,
                    set = function(r, g, b)
                        if not EllesmereUIDB then EllesmereUIDB = {} end
                        if not EllesmereUIDB.statCategoryColors then EllesmereUIDB.statCategoryColors = {} end
                        if not EllesmereUIDB.statCategoryUseColor then EllesmereUIDB.statCategoryUseColor = {} end
                        EllesmereUIDB.statCategoryColors[colorKey] = { r = r, g = g, b = b }
                        EllesmereUIDB.statCategoryUseColor[colorKey] = true
                        if EllesmereUI._refreshCharacterSheetColors then EllesmereUI._refreshCharacterSheetColors() end
                    end,
                    disabled = function() return blizzColorsOn() or not SectionShown(key) end,
                    -- Two requirements with opposite wording: pre-wrapped, so raw.
                    disabledTooltip = function()
                        if blizzColorsOn() then
                            return not EllesmereUI.IS_FOREVER
                                and EllesmereUI.DisabledTooltip("Blizzard UI Color", "disabled") or nil
                        end
                        return EllesmereUI.DisabledTooltip(label)
                    end,
                    rawTooltip = true,
                } }
            end
            local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                leftRgn, 210, leftRgn:GetFrameLevel() + 2, items,
                SectionShown,
                function(key, v)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    EllesmereUIDB["showStatCategory_" .. key] = v
                    if EllesmereUI._updateStatCategoryVisibility then
                        EllesmereUI._updateStatCategoryVisibility()
                    end
                    local sf = CharacterFrame and EllesmereUI._GetFFD(CharacterFrame).scrollFrame
                    if sf then sf:SetVerticalScroll(0) end
                    EllesmereUI:RefreshPage()
                end, nil, nil, nil, nil, nil, { undo = true })
            PP.Point(cbDD, "RIGHT", leftRgn, "RIGHT", -20, 0)
            leftRgn._control = cbDD
            leftRgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
        end
        do
            -- Cog: the per-section extras the old per-section rows held (outside the
            -- prebuild guard so the index pass sees its rows)
            local rows = {
                { type="toggle", label="Show Mana",
                  disabled=function() return not SectionShown("Attributes") end,
                  disabledTooltip="Attributes",
                  get=function() return EllesmereUIDB and EllesmereUIDB.showManaStat == true end,
                  set=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.showManaStat = v
                      if EllesmereUI._refreshStatsVisibility then EllesmereUI._refreshStatsVisibility() end
                  end },
                { type="reordercheck", label="Crests", ddWidth=150, undo=true,
                  disabled=function() return not SectionShown("Crests") end,
                  disabledTooltip="Crests",
                  items={
                      { key="Myth",       label="Myth",       fixed=true },
                      { key="Hero",       label="Hero",       fixed=true },
                      { key="Champion",   label="Champion",   fixed=true },
                      { key="Veteran",    label="Veteran",    fixed=true },
                      { key="Adventurer", label="Adventurer", fixed=true },
                  },
                  get=function(key) return not (EllesmereUIDB and EllesmereUIDB["showCrest_" .. key] == false) end,
                  set=function(key, v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB["showCrest_" .. key] = v
                      if EllesmereUI._refreshStatsVisibility then EllesmereUI._refreshStatsVisibility() end
                  end },
            }
            -- Blizz Default only (not WoW Forever, whose sheet has no
            -- EllesmereUI stats section): on unless turned off.
            if stock and not EllesmereUI.IS_FOREVER then
                rows[#rows + 1] = { type="toggle", label="Blizzard UI Color",
                  tooltip="Yellow item level and stat titles.",
                  get=function() return not (EllesmereUIDB and EllesmereUIDB.charSheetBlizzColors == false) end,
                  set=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.charSheetBlizzColors = v
                      if EllesmereUI._refreshCharacterSheetColors then EllesmereUI._refreshCharacterSheetColors() end
                      EllesmereUI:RefreshPage()
                  end }
            end
            EllesmereUI.BuildInlineCog(leftRgn, {
                title = "Stat Section Settings", rows = rows,
                disabled = themedOff, disabledTooltip = "Character Sheet",
            })
        end
        AttachDisabledOverlay(sectionsRow)

        -- Secondary/Tertiary Text | Secondary/Tertiary Highlights (both write
        -- the Secondary and the Tertiary keys; the Secondary pair is shown)
        local stRow
        stRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Secondary/Tertiary Text",
              values={ pct="Percent", value="Value", both="Value (Percent)" },
              order={ "pct", "value", "both" },
              disabled=function() return not SecOrTerShown() end,
              disabledTooltip="Secondary Stats or Tertiary Stats",
              getValue=function()
                  -- Both wins over Raw, as on the sheet
                  if EllesmereUIDB and EllesmereUIDB.showSecondaryBoth then return "both" end
                  if EllesmereUIDB and EllesmereUIDB.showSecondaryRaw then return "value" end
                  return "pct"
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  local raw, both = v == "value", v == "both"
                  EllesmereUIDB.showSecondaryRaw, EllesmereUIDB.showSecondaryBoth = raw, both
                  EllesmereUIDB.showTertiaryRaw, EllesmereUIDB.showTertiaryBoth = raw, both
                  if EllesmereUI._refreshStatFormats then EllesmereUI._refreshStatFormats() end
              end },
            { type="toggle", text="Secondary/Tertiary Highlights",
              tooltip="Hover a stat to highlight the gear with it.",
              disabled=function() return not SecOrTerShown() end,
              disabledTooltip="Secondary Stats or Tertiary Stats",
              getValue=function()
                  return EllesmereUIDB and (EllesmereUIDB.highlightSecondaryItems == true
                      or EllesmereUIDB.highlightTertiaryItems == true) or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.highlightSecondaryItems = v
                  EllesmereUIDB.highlightTertiaryItems = v
              end }
        );  y = y - h
        AttachDisabledOverlay(stRow)
        end -- not IS_FOREVER

        ---------------------------------------------------------------------------
        --  INSPECT SHEET
        ---------------------------------------------------------------------------
        _, h = WSCardSection(parent, "INSPECT SHEET", y);  y = y - h

        local themedInspectSheetRow
        themedInspectSheetRow, h = W:DualRow(parent, y,
            { type="toggle", text="Enable Inspect Sheet", undoReload=true,
              getValue=function()
                  return not EllesmereUIDB or EllesmereUIDB.themedInspectSheet ~= false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.themedInspectSheet = v
                  EllesmereUI:ShowConfirmPopup({
                      title       = "Reload Required",
                      message     = "Inspect Sheet theme setting requires a UI reload to fully apply.",
                      confirmText = "Reload Now",
                      cancelText  = "Later",
                      reload      = true,
                  })
                  EllesmereUI:RefreshPage()
              end },
            { type="dropdown", text="Enchants",
              values=EnchantValues(), order={ "none", "icons", "text" },
              disabled=function() return EllesmereUIDB and EllesmereUIDB.themedInspectSheet == false end,
              disabledTooltip="Inspect Sheet",
              getValue=function() return EnchantMode("inspectShowEnchants", "inspectEnchantNames") end,
              setValue=function(v)
                  SetEnchantMode("inspectShowEnchants", "inspectEnchantNames", v)
                  if EllesmereUI._refreshInspectSlotLabels then EllesmereUI._refreshInspectSlotLabels() end
                  -- Shows or hides the Text Size cog
                  EllesmereUI:RefreshPage()
              end }
        );  y = y - h

        -- Text Size (unset follows the character sheet's), shown only while
        -- the enchants show as text.
        do
            local cogBtn = EllesmereUI.BuildInlineCog(themedInspectSheetRow._rightRegion, {
                title = "Enchant Text",
                disabled = function() return EllesmereUIDB and EllesmereUIDB.themedInspectSheet == false end,
                disabledTooltip = "Inspect Sheet",
                rows = {
                    { type="slider", label="Text Size", min=6, max=20, step=1,
                      get=function()
                          return (EllesmereUIDB and (EllesmereUIDB.inspectEnchantSize or EllesmereUIDB.charSheetEnchantSize)) or 9
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.inspectEnchantSize = v
                          if EllesmereUI._refreshInspectSlotLabels then EllesmereUI._refreshInspectSlotLabels() end
                      end },
                },
            })
            if not EllesmereUI._prebuilding then
                local function UpdateCogVis()
                    cogBtn:SetShown(EnchantTextShown("inspectShowEnchants", "inspectEnchantNames"))
                end
                EllesmereUI.RegisterWidgetRefresh(UpdateCogVis)
                UpdateCogVis()
            end
        end

        -- Item Level | Upgrade Track, both off with the sheet (on unless the
        -- sheet's key is false, as its Enable toggle reads it). WoW Forever
        -- shows the character sheet's pair instead: Show Item Level (the
        -- same dropdown over this sheet's own keys) | Show Item Stats (off
        -- unless turned on); its slot text re-stacks around what shows, so a
        -- change restyles the slots.
        local function inspectOff()
            return EllesmereUIDB and EllesmereUIDB.themedInspectSheet == false
        end
        local function InspectLabelToggle(text, tooltip, key, refresh, optIn, onTick)
            return { type="toggle", text=text, tooltip=tooltip,
              disabled=inspectOff, disabledTooltip="Inspect Sheet",
              getValue=function()
                  if optIn then return EllesmereUIDB and EllesmereUIDB[key] == true or false end
                  return not (EllesmereUIDB and EllesmereUIDB[key] == false)
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB[key] = v
                  if v and onTick then onTick() end
                  local fn = EllesmereUI[refresh]
                  if fn then fn() end
                  -- The dropdown beside it shows what a tick moved
                  if onTick then EllesmereUI:RefreshPage() end
              end }
        end
        if EllesmereUI.IS_FOREVER then
            _, h = W:DualRow(parent, y,
                ItemLevelDropdown("inspectShowItemLevel", "inspectItemLevelPos", "_refreshInspectSlotLabels",
                    inspectOff, "Inspect Sheet"),
                InspectLabelToggle("Show Item Stats", nil,
                    "inspectShowItemStats", "_refreshInspectSlotLabels", true,
                    function() LevelIntoIcon("inspectShowItemLevel", "inspectItemLevelPos") end)
            );  y = y - h
            -- The inspected player's average item level (retail always shows it).
            _, h = W:DualRow(parent, y,
                InspectLabelToggle("Show Average Item Level", nil,
                    "inspectShowAvgIlvl", "_refreshInspectAverageItemLevelVisibility"),
                EllesmereUI.BlankRowCfg()
            );  y = y - h
        else
            _, h = W:DualRow(parent, y,
                InspectLabelToggle("Item Level", nil,
                    "inspectShowItemLevel", "_refreshInspectItemLevelVisibility"),
                InspectLabelToggle("Upgrade Track", nil,
                    "inspectShowUpgradeTrack", "_refreshInspectUpgradeTrackVisibility")
            );  y = y - h
        end

        return y
    end

    ---------------------------------------------------------------------------
    --  LFG Menu card content
    ---------------------------------------------------------------------------
    local function BuildLFGMenuContent(parent, y)
        local W = EllesmereUI.Widgets
        local _, h

        _, h = WSCardSection(parent, "QUALITY OF LIFE", y);  y = y - h

        _, h = W:DualRow(parent, y,
            { type="toggle", text="Remember Sign-Up Roles",
              tooltip="Re-applies your last Tank/Healer/DPS roles when you sign up.",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.lfgRememberRoles == true
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.lfgRememberRoles = v
                  if EllesmereUI._GroupFinder_RefreshQoL then EllesmereUI._GroupFinder_RefreshQoL() end
              end },
            { type="label", text="" }
        );  y = y - h

        return y
    end

    ---------------------------------------------------------------------------
    --  Friends List card content, on the card's own settings
    --  (EllesmereUIDB.friendsListCard through ns.FriendsCardGet / Set,
    --  EUI_BlizzardSkin_FriendsCard.lua): the friend entries' class icons, names
    --  and region icons and auto-accept, which runs whatever the card's look.
    --  Retail also colors the window's tabs and buttons in the accent; faction
    --  banners and that color are the EllesmereUI look's alone there. WoW Forever
    --  adds the custom friends list (its switch, Custom Friends List Tiles, and
    --  its Tile Height): the switch follows the card's look until picked (on
    --  while the card is skinned, off under Blizz Default), and the tile settings
    --  grey out while neither the tiles on Blizzard's cards nor that list draws.
    ---------------------------------------------------------------------------
    local function BuildFriendsCardContent(parent, y)
        local W = EllesmereUI.Widgets
        local _, row, h
        local Kit = EllesmereUI.FriendsKit
        local FOREVER = EllesmereUI.IS_FOREVER

        local CUSTOM = "Custom Friends List Tiles"
        local TILES = FOREVER and CUSTOM or "Friends List"
        local function customOff()
            return ns.FriendsCardGet("customTiles") ~= true
        end
        -- WoW Forever's Blizz Default keeps Blizzard's cards, so only the custom
        -- list draws tiles there; retail's Off touches nothing.
        local function tilesOff()
            return EllesmereUI.GetBlizzWindowStyle("socialui") == "off" and (not FOREVER or customOff())
        end
        local function tileGate(cfg, off)
            cfg.disabled = off or tilesOff
            cfg.disabledTooltip = TILES
            return cfg
        end
        -- Retail: the EllesmereUI look's own pieces.
        local function notSkinned()
            return EllesmereUI.GetBlizzWindowStyle("socialui") ~= "eui"
        end

        _, h = WSCardSection(parent, "DISPLAY", y);  y = y - h

        -- Custom Friends List Tiles | Tile Height: the custom friends list
        -- (EllesmereUI_FriendsList.lua) and its own height
        if FOREVER then
            local tileMin, tileMax = EllesmereUI.FriendsList.TileRange()
            row, h = W:DualRow(parent, y,
                { type="toggle", text=CUSTOM,
                  tooltip="Right-click a friend to set its group.",
                  getValue=function() return not customOff() end,
                  setValue=function(v)
                      ns.FriendsCardSet("customTiles", v and true or false)
                      EllesmereUI:RefreshPage()  -- the tile settings' disabled state
                  end },
                tileGate({ type="slider", text="Tile Height", min=tileMin, max=tileMax, step=1,
                  getValue=function() return ns.FriendsCardGet("tileHeight") end,
                  setValue=function(v) ns.FriendsCardSet("tileHeight", v) end }, customOff)
            );  y = y - h
        end

        -- Tile Features | Class Icon Theme
        row, h = W:DualRow(parent, y,
            tileGate({ type="dropdown", text="Tile Features",
              values={ __placeholder="..." }, order={ "__placeholder" },
              getValue=function() return "__placeholder" end, setValue=function() end }),
            tileGate({ type="dropdown", text="Class Icon Theme",
              values = Kit.ICON_STYLE_VALUES,
              order  = Kit.ICON_STYLE_ORDER,
              getValue=function() return ns.FriendsCardGet("iconStyle") end,
              setValue=function(v) ns.FriendsCardSet("iconStyle", v) end })
        );  y = y - h

        -- Tile Features: one checkbox dropdown over the three tile switches,
        -- each still its own key, in place of the row's placeholder.
        if not EllesmereUI._prebuilding then
            local rgn = row._leftRegion
            if rgn._control then rgn._control:Hide() end
            local banners = { key="factionBanners", label="Faction Banners" }
            if not FOREVER then
                banners.lockedFn, banners.excludeFromSummaryFn = notSkinned, notSkinned
                banners.lockedTooltip = EllesmereUI.DisabledTooltip("Friends List: EllesmereUI")
            end
            local dd, refresh = EllesmereUI.BuildVisOptsCBDropdown(rgn, 220, rgn:GetFrameLevel() + 2,
                {
                    banners,
                    { key="showRegionIcons", label="Region Icons",
                      tooltip="Only shown for friends outside your region." },
                    { key="classColorNames", label="Class Colored Names" },
                },
                function(key) return ns.FriendsCardGet(key) == true end,
                function(key, v) ns.FriendsCardSet(key, v and true or false) end,
                nil, nil, nil, nil, nil,
                { undo = true, disabled = tilesOff, disabledTooltip = TILES })
            EllesmereUI.PanelPP.Point(dd, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = dd
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(refresh)
        end

        -- Auto-Accept Friend Invites | Accent Colors (retail)
        row, h = W:DualRow(parent, y,
            { type="toggle", text="Auto-Accept Friend Invites",
              tooltip="Accepts group invites from friends.",
              getValue=function() return ns.FriendsCardGet("autoAcceptFriendInvites") == true end,
              setValue=function(v)
                  ns.FriendsCardSet("autoAcceptFriendInvites", v)
                  EllesmereUI:RefreshPage()  -- the guildmate cog's disabled state
              end },
            FOREVER and EllesmereUI.BlankRowCfg() or { type="toggle", text="Accent Colors",
              tooltip="Colors the window's tabs and buttons.",
              disabled=notSkinned, disabledTooltip="Friends List: EllesmereUI",
              getValue=function() return ns.FriendsCardGet("accentColors") == true end,
              setValue=function(v) ns.FriendsCardSet("accentColors", v and true or false) end }
        );  y = y - h

        -- Guildmates in a cog on Auto-Accept Friend Invites: it only extends
        -- that feature, so the cog blocks while the toggle is off.
        do
            EllesmereUI.BuildInlineCog(row._leftRegion, {
                title = "Auto Accept Settings",
                rows = {
                    { type="toggle", label="Accept Invites from Guildmates",
                      get=function() return ns.FriendsCardGet("autoAcceptGuildInvites") == true end,
                      set=function(v) ns.FriendsCardSet("autoAcceptGuildInvites", v) end },
                },
                disabled = function() return ns.FriendsCardGet("autoAcceptFriendInvites") ~= true end,
                disabledTooltip = "Auto-Accept Friend Invites",
            })
        end

        return y
    end

    local function BuildProfessionsContent(parent, y)
        local W = EllesmereUI.Widgets
        local _, h
        -- Profession Tabs runs only while this card is skinned.
        local function themedOff()
            return EllesmereUIDB and EllesmereUIDB.reskinProfessions == false
        end
        local function tabsUnavailable()
            if themedOff() then return "Profession Crafting" end
            if EllesmereUI.PadGamepadUI() then return "This option does not work with the Gamepad interface style." end
        end
        _, h = WSCardSection(parent, "PROFESSION CRAFTING OPTIONS", y);  y = y - h
        local forever = EllesmereUI.IS_FOREVER == true
        local row
        -- Recipe Rows: one checkbox dropdown over the recipe rows' icon and
        -- skill-up chance, each its own key (shown unless false), applied to
        -- the open window at once.
        local function rowsOff()
            return tabsUnavailable() ~= nil or (EllesmereUIDB and EllesmereUIDB.professionTabs == false) or false
        end
        local function rowsTip() return tabsUnavailable() or "Profession Tabs" end
        local recipeRows = { type="dropdown", text="Recipe Rows",
            tooltip="What each recipe in the profession window's lists shows.",
            disabled=rowsOff, disabledTooltip=rowsTip,
            values={ __placeholder="..." }, order={ "__placeholder" },
            getValue=function() return "__placeholder" end, setValue=function() end }
        local function AttachRecipeRows(dualRow)
            if EllesmereUI._prebuilding then return end
            local rgn = dualRow._rightRegion
            if rgn._control then rgn._control:Hide() end
            local dd, refresh = EllesmereUI.BuildVisOptsCBDropdown(rgn, 220, rgn:GetFrameLevel() + 2,
                {
                    { key="professionRowIcons", label="Recipe Icon" },
                    { key="professionRowChance", label="Skill-Up Chance",
                      tooltip="The chance of a skill point from one craft, in the recipe's difficulty color." },
                },
                function(key) return not (EllesmereUIDB and EllesmereUIDB[key] == false) end,
                function(key, v)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    -- Off saved as false, on as unset (never an and/or: false falls through it).
                    if v then EllesmereUIDB[key] = nil else EllesmereUIDB[key] = false end
                    if EllesmereUI._refreshProfessionRows then EllesmereUI._refreshProfessionRows() end
                end,
                nil, nil, nil, nil, nil,
                { undo = true, disabled = rowsOff, disabledTooltip = rowsTip })
            EllesmereUI.PanelPP.Point(dd, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = dd
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(refresh)
        end
        -- Unlearned Sort: the order of the Unlearned list, which only WoW
        -- Forever has (retail's own recipe list shows unlearned recipes).
        -- Retail's first row takes Recipe Rows in its place.
        local unlearnedSort = recipeRows
        if forever then
            unlearnedSort = { type="dropdown", text="Unlearned Sort",
              tooltip="The order of the Unlearned list beside the profession window.",
              disabled=function()
                  return tabsUnavailable() ~= nil or (EllesmereUIDB and EllesmereUIDB.professionTabs == false) or false
              end,
              disabledTooltip=function() return tabsUnavailable() or "Profession Tabs" end,
              values={ level="Skill Level", name="Name", category="Category" },
              order={ "level", "name", "category" },
              getValue=function() return (EllesmereUIDB and EllesmereUIDB.professionUnlearnedSort) or "level" end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.professionUnlearnedSort = v
                  if EllesmereUI._refreshProfessionUnlearned then EllesmereUI._refreshProfessionUnlearned() end
              end }
        end
        row, h = W:DualRow(parent, y,
            { type="toggle", text="Profession Tabs", undoReload=true,
              tooltip="Restyles the profession window: profession tabs, recipe icons with quality colors and skill-up chance, a skill-up panel under the recipe, and Most profitable and Unlearned lists.",
              disabled=function() return tabsUnavailable() ~= nil end,
              disabledTooltip=tabsUnavailable,
              getValue=function()
                  return not (EllesmereUIDB and EllesmereUIDB.professionTabs == false)
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.professionTabs = v
                  EllesmereUI:RefreshPage()  -- Unlearned Sort's disabled state
                  EllesmereUI:ShowConfirmPopup({
                      title       = "Reload Required",
                      message     = "Profession Tabs requires a UI reload to apply.",
                      confirmText = "Reload Now",
                      cancelText  = "Later",
                      reload      = true,
                  })
              end },
            unlearnedSort
        ); y = y - h
        if not forever then AttachRecipeRows(row) end
        -- Title Row Tabs (WoW Forever, opt-in): our tabs in the title row, as
        -- on retail. Turning it on warns first and saves only on Reload Now.
        if forever then
            row, h = W:DualRow(parent, y,
                { type="toggle", text="Title Row Tabs",
                  tooltip="Puts the profession tabs in the window's title row, as on retail. Other addons that add tabs or buttons to the profession window may not work with this.",
                  disabled=function()
                      return tabsUnavailable() ~= nil or (EllesmereUIDB and EllesmereUIDB.professionTabs == false) or false
                  end,
                  disabledTooltip=function() return tabsUnavailable() or "Profession Tabs" end,
                  getValue=function() return EllesmereUIDB and EllesmereUIDB.professionTitleTabs == true or false end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      if not v then
                          EllesmereUIDB.professionTitleTabs = nil
                          EllesmereUI:ShowConfirmPopup({
                              title       = "Reload Required",
                              message     = "Title Row Tabs requires a UI reload to apply.",
                              confirmText = "Reload Now",
                              cancelText  = "Later",
                              reload      = true,
                          })
                          return
                      end
                      EllesmereUI:ShowConfirmPopup({
                          title       = "Title Row Tabs",
                          message     = "Other addons that add tabs or buttons to the profession window may not work with Title Row Tabs. It requires a UI reload to apply.",
                          confirmText = "Reload Now",
                          cancelText  = "Cancel",
                          reload      = true,
                          onConfirm   = function() EllesmereUIDB.professionTitleTabs = true end,
                          onCancel    = function() EllesmereUI:RefreshPage() end,
                      })
                  end },
                recipeRows
            ); y = y - h
            AttachRecipeRows(row)
        end
        return y
    end

    local function BuildMerchantContent(parent, y)
        local W = EllesmereUI.Widgets
        local _, h

        local function themedOff()
            return EllesmereUIDB and EllesmereUIDB.reskinMerchant == false
        end

        local function AttachDisabledOverlay(target)
            if EllesmereUI._prebuilding then return end
            local block = CreateFrame("Frame", nil, target)
            block:SetAllPoints(target)
            block:SetFrameLevel(target:GetFrameLevel() + 10)
            block:EnableMouse(true)
            local bg = EllesmereUI.SolidTex(block, "BACKGROUND", 0, 0, 0, 0)
            bg:SetAllPoints()
            block:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(block, EllesmereUI.DisabledTooltip("Merchant"))
            end)
            block:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            local function refresh()
                if themedOff() then block:Show(); target:SetAlpha(0.3)
                else block:Hide(); target:SetAlpha(1) end
            end
            EllesmereUI.RegisterWidgetRefresh(refresh); refresh()
        end

        _, h = WSCardSection(parent, "MERCHANT OPTIONS", y);  y = y - h

        local function merchantShowAsListOn()
            return EllesmereUIDB and EllesmereUIDB.merchantShowAsList == true
        end

        local function expandUnavailable()
            if EllesmereUI.PadGamepadUI() then return "This option does not work with the Gamepad interface style." end
            if merchantShowAsListOn() then return "This option does not work with Show As List." end
        end
        local function setExpandSize(key, v)
            if not EllesmereUIDB then EllesmereUIDB = {} end
            EllesmereUIDB[key] = v
            if EllesmereUI._Merchant_RefreshExpand then EllesmereUI._Merchant_RefreshExpand() end
        end

        local row
        row, h = W:DualRow(parent, y,
            { type="toggle", text="Show As List", undoReload=true,
              getValue=merchantShowAsListOn,
              setValue=function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                local previousValue = EllesmereUIDB.merchantShowAsList
                EllesmereUIDB.merchantShowAsList = v

                -- Enabling the setting breaks the UI immediately, a reload is required
                EllesmereUI:ShowConfirmPopup({
                    title       = "Reload Required",
                    message     = "Merchant Show As List setting requires a UI reload to fully apply.",
                    confirmText = "Reload Now",
                    cancelText  = "Cancel",
                    reload      = true,
                    onCancel    = function()
                        EllesmereUIDB.merchantShowAsList = previousValue;
                        EllesmereUI:RefreshPage()
                    end,
                })
              end },
            { type="toggle", text="Expand Merchant UI",
              disabled=expandUnavailable, disabledTooltip=expandUnavailable,
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.merchantExpand == true
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.merchantExpand = v
                  if EllesmereUI._Merchant_RefreshExpand then EllesmereUI._Merchant_RefreshExpand() end
                  EllesmereUI:RefreshPage()
              end }
        ); y = y - h
        EllesmereUI.BuildInlineCog(row._leftRegion, {
            title = "Show As List",
            rows = {
                { type="slider", label="Row Height", min=24, max=40, step=1,
                  get=function() return (EllesmereUIDB and EllesmereUIDB.merchantListRowHeight) or 32 end,
                  set=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.merchantListRowHeight = v
                      if EllesmereUI._Merchant_RefreshRowHeight then EllesmereUI._Merchant_RefreshRowHeight() end
                  end },
            },
            gap = 9,
            disabled = function() return not merchantShowAsListOn() end,
            disabledTooltip = "Show As List",
        })
        EllesmereUI.BuildInlineCog(row._rightRegion, {
            title = "Expand Merchant UI Settings",
            rows = {
                { type="slider", label="Vendor Columns", min=2, max=6, step=1,
                  get=function() return (EllesmereUIDB and EllesmereUIDB.merchantCols) or 2 end,
                  set=function(v) setExpandSize("merchantCols", v) end },
                { type="slider", label="Vendor Rows", min=5, max=10, step=1,
                  get=function() return math.max(5, tonumber(EllesmereUIDB and EllesmereUIDB.merchantRows) or 6) end,
                  set=function(v) setExpandSize("merchantRows", v) end },
            },
            gap = 9,
            disabled = function()
                return expandUnavailable() or not (EllesmereUIDB and EllesmereUIDB.merchantExpand)
            end,
            disabledTooltip = function()
                return expandUnavailable() or "Expand Merchant UI"
            end,
        })
        AttachDisabledOverlay(row)

        row, h = W:DualRow(parent, y,
            { type="toggle", text="Bulk Buy",
              tooltip="Shift-click an item to buy multiple stacks.",
              disabled=function() return EllesmereUI.PadGamepadUI() end,
              disabledTooltip="This option does not work with the Gamepad interface style.",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.merchantBulkBuy == true or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.merchantBulkBuy = v
                  if EllesmereUI._Merchant_RefreshBulkBuy then EllesmereUI._Merchant_RefreshBulkBuy() end
              end },
            { type="toggle", text="Flag/Hide Owned Items",
              tooltip="Tints owned items red. Hiding them is in the merchant menu.",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.merchantMarkOwned == true
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.merchantMarkOwned = v
                  if EllesmereUI._Merchant_RefreshOwned then EllesmereUI._Merchant_RefreshOwned() end
              end }
        ); y = y - h
        AttachDisabledOverlay(row._rightRegion)

        _, h = W:DualRow(parent, y,
            { type="toggle", text="Show Item Level",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.merchantShowItemLevel == true
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.merchantShowItemLevel = v
                  if EllesmereUI._Merchant_RefreshItemLevels then EllesmereUI._Merchant_RefreshItemLevels() end
              end },
            EllesmereUI.BlankRowCfg()
        ); y = y - h

        return y
    end

    ---------------------------------------------------------------------------
    --  Loot Window card: BORDER, an optional border in place of the window
    --  border (ApplyLootBorder, EllesmereUIBlizzardSkin_WindowPacks.lua; Default
    --  leaves the setting unset), and ICON BORDER, the item icons' border in a
    --  picked style. The Tooltips page's border rows (the shared helpers above,
    --  under the "lootWindow" and "lootIcon" prefixes), plus a Quality color mode.
    ---------------------------------------------------------------------------
    local function BuildLootContent(parent, y)
        if not EllesmereUIDB then EllesmereUIDB = {} end
        local W = EllesmereUI.Widgets
        local _, h
        local prefix = "lootWindow"
        local iconPrefix = "lootIcon"

        local function lootOff()
            return EllesmereUI.GetBlizzWindowStyle("loot") == "off"
        end
        local function iconOff()
            return lootOff() or not EllesmereUIDB.lootIconBorder
        end
        local function refresh()
            if EllesmereUI._Loot_RefreshBorder then EllesmereUI._Loot_RefreshBorder() end
        end

        if EllesmereUI.IS_FOREVER then
            _, h = W:DualRow(parent, y,
                { type = "toggle", text = "Quality Color",
                  tooltip = "Colors the window border by the best item.",
                  disabled = function() return lootOff() or not ns.ForeverLootHasBorder() end,
                  disabledTooltip = function() return lootOff() and "Loot Window" or "a configured loot or window border" end,
                  getValue = ns.LootQualityBorderEnabled,
                  setValue = function(v)
                      EllesmereUIDB.foreverLootQualityBorder = v
                      refresh()
                  end },
                { type = "toggle", text = "Show Item Quality",
                  disabled = lootOff, disabledTooltip = "Loot Window",
                  getValue = function() return EllesmereUIDB.foreverLootQualityLabel ~= false end,
                  setValue = function(v)
                      EllesmereUIDB.foreverLootQualityLabel = v
                      refresh()
                  end })
            return y - h
        end

        _, h = WSCardSection(parent, "BORDER", y);  y = y - h

        -- Previously customized Loot borders keep their editor under EllesmereUI.
        -- New borders take their geometry from Global Settings.
        if EllesmereUIDB.blizzWinBorderTexture or not EllesmereUIDB.lootWindowBorderTexture then
            local function qualityOff() return EllesmereUIDB.lootWindowBorderColorMode ~= "quality" end
            local function borderOff() return lootOff() or not EllesmereUIDB.blizzWinBorderTexture end
            local qualityRow
            qualityRow, h = W:DualRow(parent, y,
                { type = "toggle", text = "Quality Color", disabled = borderOff,
                  disabledTooltip = function() return lootOff() and "Loot Window" or "a custom Border Style" end,
                  tooltip = "Colors the border by the best item.",
                  getValue = function() return not qualityOff() end,
                  setValue = function(v)
                      EllesmereUIDB.lootWindowBorderColorMode = v and "quality" or nil
                      refresh()
                  end },
                EllesmereUI.BlankRowCfg())
            if not EllesmereUI._prebuilding then
                EllesmereUI.BuildInlineSwatches(qualityRow._leftRegion, {
                    { tooltip = "Border color for Poor and Common items.",
                      getValue = function()
                          local c = EllesmereUIDB.lootWindowBorderQualityColor
                          if c then return c.r, c.g, c.b end
                          return 1, 1, 1
                      end,
                      setValue = function(r, g, b)
                          EllesmereUIDB.lootWindowBorderQualityColor = { r = r, g = g, b = b }
                          refresh()
                      end,
                      disabled = function() return borderOff() or qualityOff() end,
                      disabledTooltip = "Quality Color" },
                })
            end
            y = y - h
        else
            local texValues, texOrder = DefaultableBorderValues()

            local row
            row, h = W:DualRow(parent, y,
                { type="dropdown", text="Border Style",
                  disabled=lootOff, disabledTooltip="Loot Window",
                  values=texValues, order=texOrder,
                  getValue=function()
                      return EllesmereUIDB and EllesmereUIDB[prefix.."BorderTexture"] or "default"
                  end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      SetDefaultableBorderStyle(prefix, v)
                      refresh()
                      EllesmereUI:RefreshPage(true)
                  end },
                BorderSizeSlider(prefix, "Border Size", lootOff, refresh, "Loot Window")
            ); y = y - h
            row._leftRegion._undoRecord = Look.BorderStyleUndo(prefix, refresh)

            -- Accent | Class | Custom | Quality swatches beside Border Size, as on the Tooltips page.
            AttachBorderControls(row, prefix, lootOff, false, { apply = refresh, gradient = "Loot Window", defaultable = true,
                quality = { key = prefix.."BorderQualityColor",
                            tip = "Quality Color: the best item's, or this color for Poor and Common" } })

            -- Width | Height Offset, only for a textured style (art with built-in padding needs fitting).
            local ocfgL, ocfgR = BorderOffsetCfgs(prefix, lootOff, refresh, "Loot Window")
            if ocfgL then _, h = W:DualRow(parent, y, ocfgL, ocfgR); y = y - h end
        end

        -- ICON BORDER: the item icons' quality border in a picked style and size (color stays the item quality).
        _, h = WSCardSection(parent, "ICON BORDER", y);  y = y - h

        local iconValues, iconOrder = EllesmereUI.GetBorderTextureDropdown()
        local iconRow
        iconRow, h = W:DualRow(parent, y,
            { type="toggle", text="Icon Borders",
              disabled=lootOff, disabledTooltip="Loot Window",
              getValue=function() return EllesmereUIDB.lootIconBorder == true end,
              setValue=function(v)
                  EllesmereUIDB.lootIconBorder = v
                  refresh()
                  EllesmereUI:RefreshPage()
              end },
            { type="dropdown", text="Icon Border Style",
              disabled=iconOff, disabledTooltip="Icon Borders",
              values=iconValues, order=iconOrder,
              getValue=function() return EllesmereUIDB[iconPrefix.."BorderTexture"] or "solid" end,
              setValue=function(v)
                  local db = EllesmereUIDB
                  db[iconPrefix.."BorderTexture"] = v
                  db[iconPrefix.."BorderOffsetX"] = nil
                  db[iconPrefix.."BorderOffsetY"] = nil
                  if db[iconPrefix.."BorderThicknessPx"] then db[iconPrefix.."BorderThicknessPx"] = false end
                  refresh()
                  EllesmereUI:RefreshPage(true)
              end }
        ); y = y - h
        iconRow._rightRegion._undoRecord = Look.BorderStyleUndo(iconPrefix, refresh)

        local iconSize = BorderSizeSlider(iconPrefix, "Icon Border Size", iconOff, refresh, "Icon Borders")
        iconSize.trackWidth = nil  -- no swatches beside it: the full track
        -- Textured styles add the two offsets: Size | Width Offset, then Height Offset | blank.
        local icL, icR = BorderOffsetCfgs(iconPrefix, iconOff, refresh, "Icon Borders")
        if icL then
            _, h = W:DualRow(parent, y, iconSize, icL); y = y - h
            _, h = W:DualRow(parent, y, icR, EllesmereUI.BlankRowCfg()); y = y - h
        else
            _, h = W:DualRow(parent, y, iconSize, EllesmereUI.BlankRowCfg()); y = y - h
        end

        return y
    end

    local function BuildLootToastContent(parent, y)
        local W = EllesmereUI.Widgets
        local _, h

        _, h = WSCardSection(parent, "QUALITY OF LIFE", y);  y = y - h

        _, h = W:DualRow(parent, y,
            { type="toggle", text="Quality Strip",
              tooltip="Adds a quality-colored strip to the toast's left edge.",
              getValue=function()
                  return not EllesmereUIDB or EllesmereUIDB.lootToastQualityStrip ~= false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.lootToastQualityStrip = v
                  if EllesmereUI._LootToast_Refresh then EllesmereUI._LootToast_Refresh() end
              end },
            { type="toggle", text="Gold Toast Strip",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.lootToastQualityStripMoney == true
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.lootToastQualityStripMoney = v
                  if EllesmereUI._LootToast_Refresh then EllesmereUI._LootToast_Refresh() end
              end }
        ); y = y - h

        _, h = W:DualRow(parent, y,
            { type="slider", text="Toast Scale",
              min=0.5, max=1.5, step=0.05, format="%.0f%%",
              displayMul=100,
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.lootToastScale or 1.0
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.lootToastScale = v
                  if EllesmereUI._LootToast_Refresh then EllesmereUI._LootToast_Refresh() end
              end },
            { type="label", text="" }
        ); y = y - h

        return y
    end

    ---------------------------------------------------------------------------
    --  Gossip and Quest cards: Gossip & Quest Text Size, ONE key on both cards
    --  (`gossipQuestTextScale`, unset = 100%), so either card's slider moves
    --  the other's (owner 2026-11-30). The windows' texts, not their titles or
    --  buttons, under the EllesmereUI style (DialogScaled in
    --  EllesmereUIBlizzardSkin_WindowPacks.lua; a shown window follows at once).
    ---------------------------------------------------------------------------
    -- rightCfg: the row's right half (a function returning a fresh cfg), else blank.
    local function DialogTextContent(winKey, cardTitle, rightCfg)
        return function(parent, y)
            local W = EllesmereUI.Widgets
            local _, h = W:DualRow(parent, y,
                { type="slider", text="Gossip & Quest Text Size",
                  min=0.8, max=1.5, step=0.05, format="%.0f%%", displayMul=100,
                  disabled=function() return EllesmereUI.GetBlizzWindowStyle(winKey) == "off" end,
                  disabledTooltip=cardTitle,
                  getValue=function()
                      return EllesmereUIDB and EllesmereUIDB.gossipQuestTextScale or 1
                  end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.gossipQuestTextScale = v ~= 1 and v or nil
                      if EllesmereUI._DialogText_Refresh then EllesmereUI._DialogText_Refresh() end
                      -- the other card's slider, when both are open
                      EllesmereUI:RefreshPage()
                  end },
                rightCfg and rightCfg() or EllesmereUI.BlankRowCfg())
            return y - h
        end
    end

    -- Quest card: Blizzard Quest Styling (questBlizzardStyling, off unless
    -- true; owner 2026-12-01: "an option for users to use the pre-10.0 quest
    -- frame styles ... disabled by default so users can opt into the pre 10.0
    -- look"). Latched per session by the quest pack, so a change reloads.
    local function QuestStylingCfg()
        return { type="toggle", text="Blizzard Quest Styling",
            tooltip="Uses the quest window's look from before 10.0.",
            undoReload=true,
            disabled=function() return EllesmereUI.GetBlizzWindowStyle("quest") == "off" end,
            disabledTooltip="Quest",
            getValue=function() return EllesmereUIDB and EllesmereUIDB.questBlizzardStyling == true end,
            setValue=function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                if v then EllesmereUIDB.questBlizzardStyling = true else EllesmereUIDB.questBlizzardStyling = nil end
                WSReloadPopup("Changing Blizzard Quest Styling requires a UI reload.")
            end }
    end

    -- Map & Quest Log card (WoW Forever): Blizzard Quest Log Styling
    -- (mapQuestLogBlizzardStyling, off unless true; owner 2026-12-04: the quest
    -- log's look from before 10.0, as the Quest card's Blizzard Quest Styling).
    -- The map pack reads it once per session (MapQuestLogModern), so a change
    -- reloads. Greyed while the EUI Quest Tracker is not the one in use: the
    -- quest log takes the pre-10.0 look then anyway.
    local function BuildMapQuestLogContent(parent, y)
        local W = EllesmereUI.Widgets
        local function CardOff() return EllesmereUI.GetBlizzWindowStyle("worldmap") == "off" end
        local function TrackerOff()
            local qt = EllesmereUI._ModuleNS and EllesmereUI._ModuleNS.EllesmereUIQuestTracker
            return not (qt and type(qt.UseCustomTracker) == "function" and qt.UseCustomTracker() == true)
        end
        local _, h = W:DualRow(parent, y,
            { type="toggle", text="Blizzard Quest Log Styling",
              tooltip="Uses the quest log's look from before 10.0.",
              undoReload=true,
              disabled=function() return CardOff() or TrackerOff() end,
              disabledTooltip=function() return CardOff() and "Map & Quest Log" or "Enable EUI Quest Tracker" end,
              getValue=function() return EllesmereUIDB and EllesmereUIDB.mapQuestLogBlizzardStyling == true end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  if v then EllesmereUIDB.mapQuestLogBlizzardStyling = true else EllesmereUIDB.mapQuestLogBlizzardStyling = nil end
                  WSReloadPopup("Changing Blizzard Quest Log Styling requires a UI reload.")
              end },
            EllesmereUI.BlankRowCfg())
        return y - h
    end

    ---------------------------------------------------------------------------
    --  Mail card, ALT LIST section: the Alt List beside Send Mail
    --  (EllesmereUIBlizzardSkin_MailAlts.lua, ns.MailAlts), whatever the card's
    --  style. Sort, cap and minimum level ride the toggle's cog; Shown
    --  Characters lists every recorded character under its realm.
    ---------------------------------------------------------------------------
    local function BuildMailAltList(parent, y)
        local MA = ns.MailAlts
        if not MA then return y end
        local W = EllesmereUI.Widgets
        local _, row, h
        local REQ = "Show Alt List"
        local function On() return EllesmereUIDB and EllesmereUIDB.mailAltList == true end
        local function Off() return not On() end
        local function Get(key, default)
            local v = EllesmereUIDB and EllesmereUIDB[key]
            if v == nil then return default end
            return v
        end
        local function Set(key, v)
            if not EllesmereUIDB then EllesmereUIDB = {} end
            EllesmereUIDB[key] = v
            MA.Refresh()
        end
        -- Every recorded character, a header per realm (rebuilt on each open).
        local function Items()
            local items, lastRealm = {}, nil
            for _, e in ipairs(MA.Entries()) do
                if e.realm ~= lastRealm then
                    lastRealm = e.realm
                    items[#items + 1] = { isHeader = true, label = e.realm }
                end
                local c = EllesmereUI.GetClassColor(e.class)
                items[#items + 1] = {
                    key = e.guid,
                    label = EllesmereUI.HexColor(c.r, c.g, c.b) .. e.name .. "|r",
                    tooltip = MA.Describe(e),
                }
            end
            return items
        end

        _, h = WSCardSection(parent, "ALT LIST", y);  y = y - h

        row, h = W:DualRow(parent, y,
            { type="toggle", text="Show Alt List",
              tooltip=EllesmereUI.IS_FOREVER and "Its tabs also list your guild and your friends."
                  or nil,
              getValue=On,
              setValue=function(v)
                  Set("mailAltList", v)
                  EllesmereUI:RefreshPage()
              end },
            { type="dropdown", text="Shown Characters",
              disabled=Off, disabledTooltip=REQ,
              values={ __placeholder="..." }, order={ "__placeholder" },
              getValue=function() return "__placeholder" end, setValue=function() end }
        ); y = y - h

        do
            EllesmereUI.BuildInlineCog(row._leftRegion, {
                title = "Alt List",
                disabled = Off,
                disabledTooltip = REQ,
                rows = {
                    { type="dropdown", label="Sort By",
                      values={ recent="Last Played", level="Level", name="Name" },
                      order={ "recent", "level", "name" },
                      get=function() return Get("mailAltListSort", MA.DEFAULT_SORT) end,
                      set=function(v) Set("mailAltListSort", v) end },
                    { type="slider", label="Max Characters Shown", min=1, max=MA.MAX_ROWS, step=1,
                      get=function() return Get("mailAltListMax", MA.DEFAULT_MAX) end,
                      set=function(v) Set("mailAltListMax", v) end },
                    { type="slider", label="Minimum Level", min=1, max=GetMaxLevelForLatestExpansion(), step=1,
                      get=function() return Get("mailAltListMinLevel", MA.DEFAULT_MIN_LEVEL) end,
                      set=function(v) Set("mailAltListMinLevel", v) end },
                },
            })
        end
        if not EllesmereUI._prebuilding then
            -- Shown Characters: the checkbox dropdown in place of the row's
            -- placeholder; a long roster gets the search box.
            local rgn = row._rightRegion
            if rgn._control then rgn._control:Hide() end
            local dd, refresh = EllesmereUI.BuildVisOptsCBDropdown(rgn, 220, rgn:GetFrameLevel() + 2, Items,
                MA.IsShown, MA.SetShown, nil, 10, #MA.Entries() > 12, nil, nil,
                { undo = true, disabled = Off, disabledTooltip = REQ, countLabel = true })
            EllesmereUI.PanelPP.Point(dd, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = dd
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(refresh)
        end

        return y
    end

    ---------------------------------------------------------------------------
    --  Blizzard Window Skins page: one expandable card per reskinned window.
    --  Card headers are custom chrome, but every sub-setting ROW is a standard
    --  W: widget built as a direct child of the page wrapper, so inline search
    --  and nav deep-links keep working. Expand state is session-only; clicking
    --  a header rebuilds the page with that card open or closed.
    ---------------------------------------------------------------------------
    local WS_ARROW_DOWN = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-down3.png"
    local WS_ARROW_UP   = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-up3.png"
    local WS_CARD_INSET = 0    -- card edges align with the DualRow content width
    local WS_HEADER_H   = 54
    local WS_CARD_GAP   = 14

    local _wsExpanded = {}
    local _wsApplyAllStyle = "eui"  -- set-all dropdown pick (session-only)

    -- Style vocabulary shared by the per-card dropdowns and the set-all row.
    local WS_STYLE_VALUES = { eui = "EllesmereUI", off = "Blizz Default" }
    local WS_STYLE_ORDER  = { "eui", "off" }
    -- The Character Sheet's own: its Blizz Default keeps Blizzard's sheet
    -- with the EllesmereUI stats, slot text and socket panel; Off leaves the
    -- sheet untouched.
    -- The cards whose Blizz Default is a look of ours over Blizzard's window
    -- (STYLE_CARDS in EUI_BlizzardSkin_Core.lua): it and Off are two picks.
    local WS_THREE_VALUES = { eui = "EllesmereUI", blizzard = "Blizz Default", off = "Off" }
    local WS_THREE_ORDER  = { "eui", "blizzard", "off" }

    local function WSLook(key)
        return EllesmereUIDB and EllesmereUIDB[key]
    end
    local function WSLookSet(key, field, v)
        if not EllesmereUIDB then EllesmereUIDB = {} end
        local t = EllesmereUIDB[key]
        if not t then t = {}; EllesmereUIDB[key] = t end
        t[field] = v
        if field == "color" then t.useCustom = true end
        if EllesmereUI._WSkinRefreshLooks then EllesmereUI._WSkinRefreshLooks() end
    end

    -- Inline accent|custom swatch pair on a DualRow region (the standard
    -- dual-swatch treatment): custom sits nearest the control, accent left of
    -- it; the active mode renders bright, the other dimmed.
    local function AttachLookSwatches(rgn, row, key, disableWithToggle, unavailable)
        -- While off a click does nothing and both swatches dim to 0.15.
        local function Off()
            local c = WSLook(key)
            return (unavailable and unavailable()) or (disableWithToggle and c and c.enabled == false)
        end
        local function UseCustom()
            local c = WSLook(key)
            return c and c.useCustom
        end
        EllesmereUI.BuildInlineSwatches(rgn, {
            { tooltip = "Accent Color", hasAlpha = false,
              getValue = function() return EllesmereUI.ResolveActiveAccent() end,
              setValue = function()
                  WSLookSet(key, "useCustom", false)
                  EllesmereUI:RefreshPage()
              end,
              onClick = function()
                  if Off() then return end
                  WSLookSet(key, "useCustom", false)
                  EllesmereUI:RefreshPage()
              end,
              refreshAlpha = function() return Off() and 0.15 or (UseCustom() and 0.3 or 1) end },
            { tooltip = "Custom Color", hasAlpha = false,
              getValue = function()
                  local c = WSLook(key)
                  local col = c and c.color
                  if col then return col.r or 1, col.g or 1, col.b or 1 end
                  return 1, 1, 1
              end,
              setValue = function(r, g, b)
                  WSLookSet(key, "color", { r = r, g = g, b = b })
                  EllesmereUI:RefreshPage()
              end,
              onClick = function(self)
                  if Off() then return end
                  if not UseCustom() then
                      WSLookSet(key, "useCustom", true)
                      EllesmereUI:RefreshPage()
                      return
                  end
                  if self._eabOrigClick then self._eabOrigClick(self) end
              end,
              refreshAlpha = function() return Off() and 0.15 or (UseCustom() and 1 or 0.3) end },
        })
    end

    local WINDOWS = {
        {
            key   = "charsheet",
            searchText = EllesmereUI.IS_FOREVER and { "Use Side Tabs" } or nil,
            title = "Character Sheet",
            desc  = "Equipment panel with stat categories, item level, enchants, gems, and the inspect sheet.",
            reloadMsg = "Character Sheet theme setting requires a UI reload to fully apply.",
            styleValues = WS_THREE_VALUES,
            styleOrder  = WS_THREE_ORDER,
            -- What the set-all row's Blizz Default gives this card.
            blizzDefault = "blizzard",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                -- The inspect sheet turns on and off with the card; a change
                -- between two looks leaves Enable Inspect Sheet as it is set.
                if (EllesmereUIDB.themedCharacterSheet ~= false) ~= v then
                    EllesmereUIDB.themedInspectSheet = v
                end
                EllesmereUIDB.themedCharacterSheet = v
                -- Individual feature toggles retain their values.
            end,
            buildContent = BuildCharacterSheetContent,
        },
        {
            key   = "socialui",
            title = "Friends List",
            desc  = EllesmereUI.IS_FOREVER
                and "The Social window frame, border, title bar, Battle.net bar, search boxes, filter dropdowns and buttons, and the friend tiles with class icons, class-colored names and region icons. The side tab icons stay untouched."
                or "The friends window: its backdrop, border, tabs, search boxes and buttons, and friend entries with class icons, class-colored names and region icons. Blizz Default keeps Blizzard's window and adds those to its friend entries.",
            reloadMsg = "Changing the Friends List reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            styleValues  = not EllesmereUI.IS_FOREVER and WS_THREE_VALUES or nil,
            styleOrder   = not EllesmereUI.IS_FOREVER and WS_THREE_ORDER or nil,
            blizzDefault = not EllesmereUI.IS_FOREVER and "blizzard" or nil,
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinSocialUI = v
            end,
            searchText = EllesmereUI.IS_FOREVER and { "Custom Friends List Tiles", "Tile Height", "Tile Features", "Class Icon Theme", "Auto-Accept Friend Invites" } or { "Tile Features", "Class Icon Theme", "Accent Colors", "Auto-Accept Friend Invites" },
            buildContent = BuildFriendsCardContent,
        },
        {
            key   = "lfg",
            -- Forever's window is titled "Looking For Group"; the parens keep "lfg"
            -- searchable there (the card search indexes title + desc).
            title = EllesmereUI.IS_FOREVER and "Looking For Group (LFG)" or "LFG Menu",
            desc  = EllesmereUI.IS_FOREVER
                and "Looking For Group window: group listing, group browser and who list, plus the group tooltip."
                or "Group Finder and Premade Groups window, plus browsing quality-of-life extras.",
            reloadMsg = "Changing the Group Finder reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinLFGMenu = v
            end,
            -- Its one extra (Remember Sign-Up Roles) hooks retail's premade sign-up
            -- dialog, which Forever does not have.
            buildContent = not EllesmereUI.IS_FOREVER and BuildLFGMenuContent or nil,
        },
        {
            key   = "legacysystem",
            title = "Progress Legacy",
            desc  = "Restyles the Progress Legacy window (reward track, challenges and the legacy tree) in the EllesmereUI style.",
            reloadMsg = "Changing the Progress Legacy reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinLegacySystem = v
            end,
        },
        {
            key   = "greatvault",
            title = "Great Vault",
            desc  = "Weekly rewards window with custom tile backgrounds, progress colors, and completion states.",
            reloadMsg = "Changing the Great Vault reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinGreatVault = v
            end,
        },
        {
            key   = "adventureguide",
            title = "Adventure Guide",
            desc  = "Encounter Journal: instance select, boss details, loot lists, and the bottom nav tabs.",
            reloadMsg = "Changing the Adventure Guide reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinAdventureGuide = v
            end,
        },
        {
            key   = "collections",
            title = "Collections",
            desc  = "Mounts, pets, toys, heirlooms, appearances, and campsites.",
            reloadMsg = "Changing the Collections reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinCollections = v
            end,
        },
        {
            key   = "playerspells",
            title = "Talents & Spellbook",
            desc  = "The Player Spells window: talents, spec selection, and the spellbook.",
            reloadMsg = "Changing the Talents & Spellbook reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinPlayerSpells = v
            end,
        },
        {
            key   = "professionsbook",
            title = "Professions",
            desc  = "The professions overview book with squared icons and flat progress bars.",
            reloadMsg = "Changing the Professions reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinProfessionsBook = v
            end,
        },
        {
            key   = "professions",
            title = "Profession Crafting",
            desc  = "The profession crafting window: recipe list, schematic, specializations, and crafting orders.",
            reloadMsg = "Changing the Profession Crafting reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            searchText = EllesmereUI.IS_FOREVER and { "Profession Tabs", "Unlearned Sort", "Recipe Rows" } or { "Profession Tabs", "Recipe Rows" },
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinProfessions = v
            end,
            buildContent = BuildProfessionsContent,
        },
        {
            key   = "worldmap",
            title = "Map & Quest Log",
            desc  = "The world map window chrome and the quest log side panel.",
            reloadMsg = "Changing the Map & Quest Log reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinWorldMap = v
            end,
            buildContent = EllesmereUI.IS_FOREVER and BuildMapQuestLogContent or nil,
            searchText = EllesmereUI.IS_FOREVER and { "Blizzard Quest Log Styling" } or nil,
        },
        {
            key   = "guild",
            title = "Guild & Communities",
            desc  = "The Guild & Communities window: roster, chat, and the community list.",
            reloadMsg = "Changing the Guild & Communities reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinGuild = v
            end,
        },
        {
            key   = "calendar",
            title = "Calendar",
            desc  = "The monthly calendar grid, event dialogs, and navigation arrows.",
            reloadMsg = "Changing the Calendar reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinCalendar = v
            end,
        },
        {
            key   = "achievements",
            title = "Achievements",
            desc  = "The achievement window: categories, rows, progress bars, and search.",
            reloadMsg = "Changing the Achievements reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinAchievements = v
            end,
        },
        {
            key   = "mail",
            title = "Mail",
            desc  = "The mailbox: inbox rows, send mail, open mail, and attachment slots.",
            reloadMsg = "Changing the Mail reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinMail = v
            end,
            buildContent = BuildMailAltList,
            searchText = { "Show Alt List", "Shown Characters" },
        },
        {
            key   = "catalyst",
            title = "Catalyst",
            desc  = "The item conversion window (catalyst and similar kiosks).",
            reloadMsg = "Changing the Catalyst reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinCatalyst = v
            end,
        },
        {
            key   = "socket",
            title = "Gem Socketing",
            desc  = "The gem socketing window with squared gem slots.",
            reloadMsg = "Changing the Gem Socketing reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinSocket = v
            end,
        },
        {
            key   = "itemupgrade",
            title = "Item Upgrades",
            desc  = "The item upgrade window: upgrade slot, track selector, cost, and the currency strip.",
            reloadMsg = "Changing the Item Upgrades reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinItemUpgrade = v
            end,
        },
        {
            key   = "loot",
            title = "Loot Window",
            desc  = "The loot window: item rows with squared icons, kept item quality colors.",
            reloadMsg = "Changing the Loot Window reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinLoot = v
            end,
            buildContent = BuildLootContent,
        },
        {
            key   = "loottoast",
            title = "Loot Toasts",
            desc  = "The \"You received\" popups for loot, currency, and upgrades.",
            reloadMsg = "Changing the Loot Toasts reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinLootToast = v
            end,
            buildContent = BuildLootToastContent,
        },
        {
            key   = "bnettoast",
            title = "Friend Notifications",
            desc  = "The Battle.net popup when a friend comes online or goes offline, plus broadcasts and invites.",
            reloadMsg = "Changing the Friend Notifications reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinBNetToast = v
            end,
        },
        {
            -- WoW Forever only (dropped on retail below). Its spot is an Unlock Mode box.
            key   = "shardtransfer",
            title = "World Refresh Timer",
            desc  = "The world refresh countdown above the chat and its minimize button. Move it in Unlock Mode; it always stays on screen.",
            reloadMsg = "Changing the World Refresh Timer reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinShardTransfer = v
            end,
        },
        {
            key   = "lootroll",
            title = "Loot Roll Popups",
            desc  = "The need / greed / pass roll popups, with a squared icon and a flat roll timer.",
            reloadMsg = "Changing the Loot Roll Popups reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinLootRoll = v
            end,
        },
        {
            key   = "loothistory",
            title = "Loot Rolls Window",
            desc  = "The pending-rolls window: encounter picker, roll timer, and the result rows.",
            reloadMsg = "Changing the Loot Rolls Window reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinLootHistory = v
            end,
        },
        {
            key   = "groupinvite",
            title = "Group Invite Popup",
            desc  = "The \"you have been invited to a group\" dialogs, with your role and Accept / Decline.",
            reloadMsg = "Changing the Group Invite Popup reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinGroupInvite = v
            end,
        },
        {
            key   = "readycheck",
            title = "Ready Check",
            desc  = "The ready check prompt with its Yes / No buttons.",
            reloadMsg = "Changing the Ready Check reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinReadyCheck = v
            end,
        },
        {
            key   = "housing",
            title = "Housing Dashboard",
            desc  = "The housing dashboard window background, border, and title bar.",
            reloadMsg = "Changing the Housing Dashboard reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinHousing = v
            end,
        },
        {
            key   = "micromenu",
            title = "Micro Menu",
            desc  = "Flattens the micro menu buttons into the EllesmereUI style.",
            reloadMsg = "Changing the Micro Menu reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinMicroMenu = v
            end,
        },
        {
            key   = "bagbar",
            title = "Bag Bar",
            desc  = "Flattens the bag bar slot buttons into the EllesmereUI style.",
            reloadMsg = "Changing the Bag Bar reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinBagBar = v
            end,
        },
        {
            key   = "dressup",
            title = "Dressing Room",
            desc  = "The item preview / transmog dressing room window.",
            reloadMsg = "Changing the Dressing Room reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinDressUp = v
            end,
        },
        {
            key   = "transmog",
            title = "Transmogrifier",
            desc  = "The transmogrification window at the transmogrifier.",
            reloadMsg = "Changing the Transmogrifier reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinTransmog = v
            end,
        },
        {
            key   = "merchant",
            title = "Merchant",
            desc  = "The vendor window: item list, buyback, and bottom money bar.",
            reloadMsg = "Changing the Merchant reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinMerchant = v
            end,
            buildContent = BuildMerchantContent,
        },
        {
            key   = "auctionhouse",
            title = "Auction House",
            desc  = "The auction house: browse, sell, and my auctions views.",
            reloadMsg = "Changing the Auction House reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinAuctionHouse = v
            end,
        },
        {
            key   = "macros",
            title = "Macros",
            desc  = "The macro editor: tabs, icon grid, text well, and buttons.",
            reloadMsg = "Changing the Macros reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinMacros = v
            end,
        },
        {
            -- Its enable key was Tooltips & Menus' Enable Blizzard Pause Menu;
            -- the card's first style follows most windows (BATCHES, the core).
            key   = "gamemenu",
            title = "Pause Menu",
            desc  = "The Escape menu: its frame, title and buttons, the EllesmereUI and Unlock Mode buttons included.",
            reloadMsg = "Changing the Pause Menu reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinGameMenu = v
            end,
        },
        {
            key   = "settings",
            title = "Options Panel",
            desc  = "Blizzard's options window chrome: frame, tabs, search, and category rail.",
            reloadMsg = "Changing the Options Panel reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinSettings = v
            end,
        },
        {
            key   = "addonlist",
            title = "AddOn List",
            desc  = "The addon manager: list rows, checkboxes, and buttons.",
            reloadMsg = "Changing the AddOn List reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinAddonList = v
            end,
        },
        {
            key   = "craftorders",
            title = "Crafting Orders",
            desc  = "The customer crafting orders window: browse, order form, and my orders.",
            reloadMsg = "Changing the Crafting Orders reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinCraftOrders = v
            end,
        },
        {
            key   = "trainer",
            title = "Trainer",
            desc  = "The class and profession trainer window: skill list, train button, and cost display.",
            reloadMsg = "Changing the Trainer reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinTrainer = v
            end,
        },
        {
            key   = "stable",
            title = "Pet Stable",
            desc  = "The hunter pet stable: pet model, XP bar, pet slots and the slot purchase row.",
            reloadMsg = "Changing the Pet Stable reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinStable = v
            end,
        },
        {
            key   = "keyring",
            title = "Keyring",
            desc  = "The keyring window: its frame, title and key slots. Skinned while EllesmereUI Bags handles your bags.",
            reloadMsg = "Changing the Keyring reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinKeyring = v
            end,
        },
        {
            key   = "gossip",
            title = "Gossip",
            desc  = "The NPC dialog window: greeting text, gossip and quest options, and goodbye button.",
            reloadMsg = "Changing the Gossip reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinGossip = v
            end,
            buildContent = DialogTextContent("gossip", "Gossip"),
            searchText = { "Gossip & Quest Text Size" },
        },
        {
            key   = "itemtext",
            title = "Item Text",
            desc  = "The reader for books, letters, and other readable items.",
            reloadMsg = "Changing the Item Text reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinItemText = v
            end,
        },
        {
            key   = "flightmap",
            title = "Flight Map",
            desc  = "The flight master's map: its frame, title and close button. The map and its flight paths stay untouched.",
            reloadMsg = "Changing the Flight Map reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinFlightMap = v
            end,
        },
        {
            key   = "quest",
            title = "Quest",
            desc  = "The NPC quest window: quest detail, progress, and reward panels plus the multi-quest greeting list.",
            reloadMsg = "Changing the Quest reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinQuest = v
            end,
            buildContent = DialogTextContent("quest", "Quest", QuestStylingCfg),
            searchText = { "Gossip & Quest Text Size", "Blizzard Quest Styling" },
        },
        {
            key   = "inspectrecipe",
            title = "Inspect Recipe",
            desc  = "The recipe preview window shown from a linked recipe or an inspected crafter.",
            reloadMsg = "Changing the Inspect Recipe reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinInspectRecipe = v
            end,
        },
        {
            key   = "delves",
            title = "Delves Companion",
            desc  = "Brann's configuration window: role and trinket slots, abilities, and the ability list.",
            reloadMsg = "Changing the Delves Companion reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinDelves = v
            end,
        },
        {
            key   = "queuestatus",
            title = "Queue Status",
            desc  = "The panel the minimap Group Finder eye shows on hover: queue titles, role icons and counts, and time in queue.",
            reloadMsg = "Changing the Queue Status reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinQueueStatus = v
            end,
        },
        {
            key   = "delvepicker",
            title = "Delve Tier Picker",
            desc  = "The delve difficulty window: tier dropdown, reward list and Enter button. The Map Properties row is left stock -- it is a Blizzard widget display and is not safe to restyle.",
            reloadMsg = "Changing the Delve Tier Picker reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinDelvePicker = v
            end,
        },
        {
            key   = "playerchoice",
            title = "Choice Windows",
            desc  = "Weekly and event choice windows such as Abundance harvests and \"how will you aid...\" pickers: option plates, headers, reward icons and buttons. Option artwork stays.",
            reloadMsg = "Changing the Choice Windows reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinPlayerChoice = v
            end,
        },
        {
            key   = "trade",
            title = "Trade",
            desc  = "The player-to-player trade window: frame, both item columns, the enchant slots, money rows and buttons. Item icons are squared and carry a rarity border. Both portraits are removed, as on every other window.",
            reloadMsg = "Changing the Trade reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinTrade = v
            end,
        },
        {
            key   = "flagcarrier",
            title = "Flag Carriers",
            -- A standalone build has no Shifter to move them with.
            desc  = EllesmereUI._IS_STANDALONE
                and "The battleground flag and orb carrier frames, dressed like EllesmereUI unit frames: health in the carrier's class color and power in its power color inside a thin black border, a square spec icon, a bordered trinket and cast bar, and the carrier's pet. The faction icon and the cast bar's fill stay as Blizzard draws them."
                or "The battleground flag and orb carrier frames, dressed like EllesmereUI unit frames: health in the carrier's class color and power in its power color inside a thin black border, a square spec icon, a bordered trinket and cast bar, and the carrier's pet. The faction icon and the cast bar's fill stay as Blizzard draws them. To move them, turn on Move Flag Carriers in Unlock Mode on the Quality of Life Shifter page.",
            reloadMsg = "Changing the Flag Carriers reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinFlagCarriers = v
            end,
        },
        {
            key   = "pvpscoreboard",
            title = "PvP Scoreboard",
            desc  = "The in-match and end-of-match battleground and arena scoreboards: frame, tabs, scrollbar, and buttons.",
            reloadMsg = "Changing the PvP Scoreboard reskin requires a UI reload to fully swap between Blizzard and Ellesmere styles.",
            setEnabled = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.reskinPVPScoreboard = v
            end,
        },
    }

    -- WoW Forever drops the cards for windows it does not skin or has no use
    -- for: the Delve Tier Picker and Housing Dashboard never load on that
    -- client, and the Great Vault has no content there. Retail drops the Bag
    -- Bar card (a Forever-only skin). Saved enable keys stay untouched.
    if EllesmereUI.IS_FOREVER then
        local foreverDropped = {
            greatvault = true,
            delvepicker = true, housing = true,
        }
        -- The Keyring skin applies only while EllesmereUI Bags keeps Blizzard's
        -- other bag frames parked, so without that module there is no card.
        if not (EllesmereUI._ModuleNS and EllesmereUI._ModuleNS.EllesmereUIBags) then
            foreverDropped.keyring = true
        end
        for i = #WINDOWS, 1, -1 do
            local win = WINDOWS[i]
            if foreverDropped[win.key] then
                table.remove(WINDOWS, i)
            elseif win.key == "worldmap" and EllesmereUI._IS_STANDALONE then
                -- Blizzard Quest Log Styling turns off a look only the EUI Quest
                -- Tracker brings, which a standalone build never has.
                win.buildContent, win.searchText = nil, nil
            end
        end
    else
        -- The Bag Bar, Progress Legacy, Pet Stable, Keyring and World Refresh
        -- Timer skins exist only on Forever; drop their cards on retail.
        for i = #WINDOWS, 1, -1 do
            local key = WINDOWS[i].key
            if key == "bagbar" or key == "legacysystem" or key == "stable" or key == "keyring"
                    or key == "shardtransfer" then
                table.remove(WINDOWS, i)
            end
        end
    end

    local function WSGetStyle(win)
        return EllesmereUI.GetBlizzWindowStyle(win.key)
    end

    if FRIENDS_ONLY then
        for i = #WINDOWS, 1, -1 do
            if WINDOWS[i].key ~= "socialui" then table.remove(WINDOWS, i) end
        end
        _wsExpanded.socialui = true
    end

    -- Applies a style to one window. Returns true when the change crosses the
    -- on/off boundary, or a card's Blizz Default one (= needs a reload). Apply to All refreshes once after writing the whole batch.
    local function WSSetStyle(win, style, batch)
        local old = WSGetStyle(win)
        if old == style then return false end
        if not EllesmereUIDB then EllesmereUIDB = {} end
        -- A pick here belongs to the whole UI's current look: the Style
        -- page's Apply to All saves it into that look's window slot when
        -- the look changes (EllesmereUI.SwapWindowSkinStyle).
        win.setEnabled(style ~= "off")
        if style ~= "off" then
            -- Remember which skin set this window uses; kept while "off" so
            -- re-enabling restores the same pick.
            if not EllesmereUIDB.blizzWindowSkinStyles then EllesmereUIDB.blizzWindowSkinStyles = {} end
            local styles = EllesmereUIDB.blizzWindowSkinStyles
            if style ~= "eui" or styles[win.key] ~= "modern" then styles[win.key] = style end
        end
        local oldClass = (old == "off" and 0) or (old == "blizzard" and 1) or 2
        local newClass = (style == "off" and 0) or (style == "blizzard" and 1) or 2
        local crossed = oldClass ~= newClass
        if not batch then
            ns.WSkin.RefreshStyles()
            if crossed then WSReloadPopup(win.reloadMsg) end
        end
        return crossed, true
    end

    -- Undo: Apply to All is one step over the cards it changed (the engine's
    -- own-record slot, see _UndoBegin): undo gives each card its own style
    -- back (stored pick included), redo the applied one, and the set-all
    -- dropdown shows the style applied on that side.
    local _wsAppliedStyle = "eui"   -- the style Apply to All last wrote (session-only)
    local WSApplyRecord = {
        new = function() return { cards = {} } end,
        open = function(rec)
            local styles = EllesmereUIDB and EllesmereUIDB.blizzWindowSkinStyles
            rec.dd = { old = _wsAppliedStyle }
            for _, win in ipairs(WINDOWS) do
                rec.cards[win] = { old = WSGetStyle(win), oldPick = styles and styles[win.key] }
            end
        end,
        close = function(rec)
            local styles = EllesmereUIDB and EllesmereUIDB.blizzWindowSkinStyles
            rec.dd.new = _wsAppliedStyle
            local changed = false
            for win, c in pairs(rec.cards) do
                c.new, c.newPick = WSGetStyle(win), styles and styles[win.key]
                if c.new == c.old and c.newPick == c.oldPick then rec.cards[win] = nil else changed = true end
            end
            return changed
        end,
        holds = function(rec, side)
            for win, c in pairs(rec.cards) do
                if WSGetStyle(win) ~= c[side] then return false end
            end
            return true
        end,
        apply = function(rec, side)
            local pickKey = side == "old" and "oldPick" or "newPick"
            local crossed = false
            for win, c in pairs(rec.cards) do
                crossed = WSSetStyle(win, c[side], true) or crossed
                local styles = EllesmereUIDB and EllesmereUIDB.blizzWindowSkinStyles
                if styles then styles[win.key] = c[pickKey] end
            end
            _wsAppliedStyle, _wsApplyAllStyle = rec.dd[side], rec.dd[side]
            ns.WSkin.RefreshStyles()
            if crossed then
                WSReloadPopup("Changing window skin styles requires a UI reload to fully apply.")
            end
        end,
    }

    -- A card's style as a dropdown row on another page (Action Bars' Menu,
    -- Bags & Rep Bars mirrors the Micro Menu and Bag Bar cards): the card's
    -- own list, read and write, reload popup included, greyed while window
    -- skins are off for the profile. nil for a card this client does not
    -- offer (the Bag Bar off WoW Forever).
    function EllesmereUI.WindowSkinStyleCfg(winKey, text, tooltip)
        local win
        for i = 1, #WINDOWS do
            if WINDOWS[i].key == winKey then win = WINDOWS[i]; break end
        end
        if not win then return nil end
        return { type = "dropdown", text = text, tooltip = tooltip, undoReload = true,
            values = win.styleValues or WS_STYLE_VALUES, order = win.styleOrder or WS_STYLE_ORDER,
            disabled = EllesmereUI.BlizzWindowSkinsKilled, disabledTooltip = "Window Skins",
            getValue = function() return WSGetStyle(win) end,
            setValue = function(v)
                WSSetStyle(win, v)
                EllesmereUI:RefreshPage()
            end }
    end

    -- One expandable card: custom header (mini-window glyph + title + style
    -- dropdown + chevron) over a shared card background, with the window's
    -- rows below when expanded. Returns the new y cursor.
    local function BuildWindowCard(parent, y, win)
        local PP = EllesmereUI.PanelPP
        local EG = EllesmereUI.ELLESMERE_GREEN
        local L  = EllesmereUI.L
        local hasSettings = win.buildContent ~= nil
        local expanded = hasSettings and _wsExpanded[win.key]
        local cardTop = y
        local brd  -- whole-card border, created with the bg below (hover closure)

        -- Explicit size + single TOPLEFT anchor (the widget contract): inline
        -- search re-anchors and restores direct children through their FIRST
        -- point only, so a frame that gets its width from a second point
        -- collapses to zero width the first time a search is cleared.
        local cardW = parent:GetWidth() - (EllesmereUI.CONTENT_PAD - WS_CARD_INSET) * 2
        local hdr = CreateFrame("Button", nil, parent)
        PP.Size(hdr, cardW, WS_HEADER_H)
        PP.Point(hdr, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD - WS_CARD_INSET, y)
        hdr:SetFrameLevel(parent:GetFrameLevel() + 3)

        -- Search metadata: the header acts as its own section, so searching a
        -- window's title or description returns the card (style dropdown and
        -- all) as a result. Deep links are unaffected: they match the exact
        -- section names created inside buildContent, never this joined string.
        -- win.searchText: the labels of a card's own settings (the Mail card's
        -- Alt List), each a locale key, found while the card is closed.
        local extra, extraLoc = "", ""
        if win.searchText then
            for _, label in ipairs(win.searchText) do
                extra = extra .. " " .. label
                extraLoc = extraLoc .. " " .. L(label)
            end
        end
        local searchName = win.title .. " " .. (win.desc or "") .. extra
        hdr._isSectionHeader = true
        hdr._sectionName = searchName
        -- The undo jump into this card names it as its section (nav pre-hook).
        win._sectionName = searchName
        local searchNameLoc = L(win.title) .. " " .. L(win.desc or "") .. extraLoc
        if searchNameLoc ~= searchName then hdr._sectionNameLoc = searchNameLoc end
        -- Undo names the header's own controls (style dropdown, layout cog)
        -- after the card; their setters only open a reload prompt.
        win._undoSlot = win._undoSlot or { text = win.title, undoReload = true }
        hdr._undoSlot = win._undoSlot

        -- Global (sidebar) search: the card header never goes through
        -- SectionHeader, so the index would otherwise have no entry for it --
        -- searching a window's title/description found it inline but not in
        -- the sidebar results. Register it with the same title + description
        -- keywords the inline pseudo-section matches (title as the display
        -- label, description via the tooltip field, which the fuzzy scorer
        -- also searches). section = the exact joined string stamped above, so
        -- a jump scrolls to and glows this header; the page's
        -- NavigateToElementSettings pre-hook expands the cards first.
        if EllesmereUI._RegisterSearchEntry then
            local titleLoc = L(win.title)
            local descSearch = win.desc or ""
            local descLoc = L(win.desc or "")
            if descLoc ~= descSearch then descSearch = descSearch .. " " .. descLoc end
            descSearch = descSearch .. extra
            if extraLoc ~= extra then descSearch = descSearch .. extraLoc end
            EllesmereUI._RegisterSearchEntry(win.title,
                titleLoc ~= win.title and titleLoc or nil,
                descSearch,
                EllesmereUI._buildingModule, EllesmereUI._buildingPage,
                searchName, nil, nil, true)
        end

        local layoutCog
        if win.key == "charsheet" and EllesmereUI.IS_FOREVER then
            hdr._sectionHeader = hdr
            layoutCog = EllesmereUI.BuildInlineCog(hdr, {
                title = "Character Sheet Layout",
                disabled = function() return WSGetStyle(win) ~= "eui" or ns.CharSheetStock() end,
                disabledTooltip = "the EllesmereUI Character Sheet",
                rows = {
                    { type = "toggle", label = "Use Side Tabs",
                      get = ns.ForeverSideTabsEnabled,
                      set = function(v)
                          EllesmereUIDB.charSheetForeverTabs = v
                          PromptForCharacterTabsReload()
                      end },
                },
            })
        end

        -- The index pass needs only the entry above and the card's rows, which
        -- build as their own job (one card per job, not the whole page at once).
        if EllesmereUI._prebuilding then
            if hasSettings and EllesmereUI._QueueIndexBuild then
                win._searchIndexed = true
                EllesmereUI._searchContext = win.title
                EllesmereUI._QueueIndexBuild(win.buildContent, y - WS_HEADER_H - 8)
                EllesmereUI._searchContext = nil
            end
            return y - WS_HEADER_H - WS_CARD_GAP
        end

        -- Hover wash (transparent when idle; the card bg below provides the fill)
        -- The header hover fill sits on the card (built below), inside its corners.
        local hbg

        -- Procedural mini-window glyph: a tiny framed "window" with a title
        -- bar. The bar lights up in accent while the reskin is enabled, but
        -- only on cards that actually have settings.
        local glyph = CreateFrame("Frame", nil, hdr)
        PP.Size(glyph, 22, 16)
        PP.Point(glyph, "LEFT", hdr, "LEFT", 16, 0)
        local glyphBrd = EllesmereUI.MakeBorder(glyph, 1, 1, 1, 0.35, PP)
        local glyphBar = glyph:CreateTexture(nil, "ARTWORK")
        glyphBar:SetHeight(4)
        PP.Point(glyphBar, "TOPLEFT", glyph, "TOPLEFT", 1, -1)
        PP.Point(glyphBar, "TOPRIGHT", glyph, "TOPRIGHT", -1, -1)
        if glyphBar.SetSnapToPixelGrid then glyphBar:SetSnapToPixelGrid(false); glyphBar:SetTexelSnappingBias(0) end

        local title = EllesmereUI.MakeFont(hdr, 14, nil, 1, 1, 1, 0.9)
        PP.Point(title, "TOPLEFT", hdr, "TOPLEFT", 50, -12)
        title:SetText(L(win.title))

        local desc = EllesmereUI.MakeFont(hdr, 11, nil, 1, 1, 1, 0.42)
        PP.Point(desc, "TOPLEFT", title, "BOTTOMLEFT", 0, -4)
        desc:SetWidth(590)
        desc:SetJustifyH("LEFT")
        desc:SetWordWrap(false)
        desc:SetText(L(win.desc))

        -- Expand chevron only on cards that actually have settings; cards
        -- without any are not expandable at all.
        local chev
        if hasSettings then
            chev = hdr:CreateTexture(nil, "OVERLAY")
            PP.Size(chev, 16, 16)
            PP.Point(chev, "RIGHT", hdr, "RIGHT", -16, 0)
            chev:SetTexture(expanded and WS_ARROW_UP or WS_ARROW_DOWN)
            chev:SetAlpha(0.45)
            if expanded then chev:SetVertexColor(EG.r, EG.g, EG.b) end
        end

        -- Style dropdown: pick EllesmereUI / Blizz Default for this
        -- window without expanding the card (the card's own list, when it
        -- has one).
        local dd = EllesmereUI.BuildDropdownControl(hdr, 148, hdr:GetFrameLevel() + 2,
            win.styleValues or WS_STYLE_VALUES, win.styleOrder or WS_STYLE_ORDER,
            function() return WSGetStyle(win) end,
            function(v)
                WSSetStyle(win, v)
                EllesmereUI:RefreshPage()
            end)
        PP.Point(dd, "RIGHT", hdr, "RIGHT", -44, 0)
        if layoutCog then
            layoutCog:ClearAllPoints()
            PP.Point(layoutCog, "RIGHT", dd, "LEFT", -8, 0)
        end

        local strip  -- accent strip on the header's left edge (created with bg)
        local function RefreshCardState()
            local on = WSGetStyle(win) ~= "off"
            glyphBrd:SetColor(1, 1, 1, on and 0.4 or 0.2)
            -- Glyph title bar: accent is reserved for cards that have settings; windows
            -- without any keep a gray bar darker than the glyph border.
            if not hasSettings then
                glyphBar:SetColorTexture(1, 1, 1, 0.12)
            elseif on then
                glyphBar:SetColorTexture(EG.r, EG.g, EG.b, 0.85)
            else
                glyphBar:SetColorTexture(1, 1, 1, 0.2)
            end
            -- Accent edge marks cards that actually have settings; windows
            -- without any keep the faint neutral strip.
            if strip then
                if hasSettings then
                    strip:SetColorTexture(EG.r, EG.g, EG.b, 0.7)
                else
                    strip:SetColorTexture(1, 1, 1, 0.10)
                end
            end
            if dd._refreshLabel then dd._refreshLabel() end
        end

        local function ApplyHeaderHover()
            hbg:SetColorTexture(1, 1, 1, 0.05)
            title:SetAlpha(1)
            chev:SetAlpha(0.85)
            if brd then brd:SetColor(1, 1, 1, 0.22) end
        end
        local function ClearHeaderHover()
            -- Moving between the header and its dropdown fires OnLeave first;
            -- keep the row highlight while the pointer is still inside the header.
            if hdr:IsMouseOver() then return end
            hbg:SetColorTexture(0, 0, 0, 0)
            title:SetAlpha(0.9)
            chev:SetAlpha(0.45)
            if brd then brd:SetColor(1, 1, 1, expanded and 0.16 or 0.12) end
        end
        -- Cards without settings are inert: no hover wash, no click-to-expand.
        -- Their dropdown still works on its own.
        if hasSettings then
            hdr:SetScript("OnEnter", ApplyHeaderHover)
            hdr:SetScript("OnLeave", ClearHeaderHover)
            -- The dropdown keeps its own hover scripts; hook (not replace) so the
            -- full row highlight also holds while the pointer is on the dropdown.
            dd:HookScript("OnEnter", ApplyHeaderHover)
            dd:HookScript("OnLeave", ClearHeaderHover)
            hdr:SetScript("OnClick", function()
                _wsExpanded[win.key] = not _wsExpanded[win.key]
                EllesmereUI:RefreshPage(true)
            end)
        end

        y = y - WS_HEADER_H

        if expanded then
            -- Divider between the header and the card's settings
            local div = hdr:CreateTexture(nil, "ARTWORK")
            div:SetColorTexture(1, 1, 1, 0.07)
            div:SetHeight(1)
            PP.Point(div, "BOTTOMLEFT", hdr, "BOTTOMLEFT", 1, 0)
            PP.Point(div, "BOTTOMRIGHT", hdr, "BOTTOMRIGHT", -1, 0)
            PP.DisablePixelSnap(div)

            y = y - 8
            -- The frames this build hands out for the card's settings carry
            -- its key (_undoCard): an undo jump to one of them opens this card
            -- alone (nav pre-hook below). A pool reset clears the key again.
            local IsIdle = EllesmereUI._Pool.IsIdle
            local before = {}
            if IsIdle then
                local kids = { parent:GetChildren() }
                for i = 1, #kids do
                    if not IsIdle(kids[i]) then before[kids[i]] = true end
                end
            end
            local above = parent._currentSection
            EllesmereUI._searchContext, EllesmereUI._searchNotSection = win.title, above and above._sectionName
            y = win.buildContent(parent, y)
            EllesmereUI._searchContext, EllesmereUI._searchNotSection = nil, nil
            if IsIdle then
                local kids = { parent:GetChildren() }
                for i = 1, #kids do
                    local k = kids[i]
                    if not before[k] and not IsIdle(k) then k._undoCard = win.key end
                end
            end
            y = y - 8
        elseif hasSettings then
            -- A closed card's settings stay searchable: queued once a session
            -- from a live build (the pass skips a page already built).
            if EllesmereUI._QueueIndexBuild and not win._searchIndexed then
                win._searchIndexed = true
                EllesmereUI._searchContext = win.title
                EllesmereUI._QueueIndexBuild(win.buildContent, y)
                EllesmereUI._searchContext = nil
            end
        end

        -- Card background + border spanning the header and any expanded content. Child
        -- of the header, NOT the page wrapper: the inline search walks direct wrapper
        -- children, and as a header child the bg is never collected as a row, follows
        -- the header wherever the search re-flows it, and hides/shows with it for free.
        -- Explicitly sized because the header's own rect is the only anchor left.
        local bg = CreateFrame("Frame", nil, hdr)
        bg:SetFrameLevel(parent:GetFrameLevel())
        PP.Size(bg, cardW, cardTop - y)
        PP.Point(bg, "TOPLEFT", hdr, "TOPLEFT", 0, 0)
        brd = EllesmereUI.MakeRoundedCard(bg, expanded and 0.16 or 0.12)
        hbg = bg:CreateTexture(nil, "BACKGROUND", nil, 1)
        hbg:SetAllPoints(hdr)
        hbg:SetColorTexture(0, 0, 0, 0)
        brd:Clip(hbg)

        -- Header-height only: the strip marks the header, never the expanded
        -- settings block below it.
        strip = bg:CreateTexture(nil, "ARTWORK")
        brd:Clip(strip)
        strip:SetWidth(2)
        PP.Point(strip, "TOPLEFT", hdr, "TOPLEFT", 1, -1)
        PP.Point(strip, "BOTTOMLEFT", hdr, "BOTTOMLEFT", 1, 1)
        if strip.SetSnapToPixelGrid then strip:SetSnapToPixelGrid(false); strip:SetTexelSnappingBias(0) end

        EllesmereUI.RegisterWidgetRefresh(RefreshCardState)
        RefreshCardState()

        return y - WS_CARD_GAP
    end

    -- Per-profile master kill switch (the ONLY per-profile setting in this
    -- section): profile-root key disableWindowSkins, resolved live by
    -- EllesmereUI.BlizzWindowSkinsKilled(). Skins install at load, so every
    -- toggle shows the reload popup.
    local function WSKillSwitchSet(disabled)
        local prof = EllesmereUI.GetActiveProfileData()
        if not prof then return end
        prof.disableWindowSkins = disabled and true or nil
        -- Structural change (settings <-> hero takeover): force a rebuild,
        -- a plain refresh only re-reads widget values on the cached page.
        EllesmereUI:RefreshPage(true)
        WSReloadPopup(disabled
            and "Window skins are now disabled for this profile. A UI reload is required to restore the stock Blizzard windows."
            or "Window skins are now enabled for this profile. A UI reload is required to apply them.")
    end

    -- Feature hero shown INSTEAD of the page content while window skins are
    -- disabled for this profile: the intro popup's art (three mini windows,
    -- eyebrow, bullets) rebuilt inline, with one big Enable button.
    local function BuildWindowSkinsDisabledHero(parent, yOffset)
        local PP = EllesmereUI.PanelPP
        local EG = EllesmereUI.ELLESMERE_GREEN
        local L  = EllesmereUI.L
        local MakeBorder = EllesmereUI.MakeBorder
        local FONT = EllesmereUI._font or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"

        local HERO_H = 470
        local host = CreateFrame("Frame", nil, parent)
        PP.Size(host, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, HERO_H)
        PP.Point(host, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, yOffset - 24)

        -- Three mini Blizzard "windows" with colored title bars (the intro
        -- popup's header visual): center one scaled up with a resize grip.
        local CARD_W, CARD_H, CARD_GAP = 124, 52, 14
        local titleColors = {
            { EG.r, EG.g, EG.b },
            { 0.25, 0.50, 0.90 },
            { 0.64, 0.39, 0.93 },
        }
        for i = 1, 3 do
            local isCenter = (i == 2)
            local w = CARD_W
            local ch = isCenter and (CARD_H + 10) or CARD_H
            local card = CreateFrame("Frame", nil, host)
            card:SetFrameLevel(host:GetFrameLevel() + 1)
            PP.Size(card, w, ch)
            PP.Point(card, "CENTER", host, "TOP", (i - 2) * (CARD_W + CARD_GAP), -64)
            local cbg = card:CreateTexture(nil, "BACKGROUND")
            cbg:SetAllPoints()
            cbg:SetColorTexture(0.121, 0.113, 0.106, 1)
            local c = titleColors[i]
            local bar = card:CreateTexture(nil, "ARTWORK")
            bar:SetColorTexture(c[1], c[2], c[3], isCenter and 0.95 or 0.75)
            bar:SetHeight(8)
            PP.Point(bar, "TOPLEFT", card, "TOPLEFT", 1, -1)
            PP.Point(bar, "TOPRIGHT", card, "TOPRIGHT", -1, -1)
            if bar.SetSnapToPixelGrid then bar:SetSnapToPixelGrid(false); bar:SetTexelSnappingBias(0) end
            local dot = card:CreateTexture(nil, "OVERLAY")
            dot:SetColorTexture(0, 0, 0, 0.4)
            PP.Size(dot, 4, 4)
            PP.Point(dot, "RIGHT", bar, "RIGHT", -3, 0)
            local l1 = card:CreateTexture(nil, "ARTWORK")
            l1:SetColorTexture(1, 1, 1, isCenter and 0.42 or 0.32)
            PP.Size(l1, w - 26, 5)
            PP.Point(l1, "TOPLEFT", card, "TOPLEFT", 13, -18)
            local l2 = card:CreateTexture(nil, "ARTWORK")
            l2:SetColorTexture(1, 1, 1, 0.18)
            PP.Size(l2, w - 46, 5)
            PP.Point(l2, "TOPLEFT", l1, "BOTTOMLEFT", 0, -7)
            if isCenter then
                local l3 = card:CreateTexture(nil, "ARTWORK")
                l3:SetColorTexture(1, 1, 1, 0.14)
                PP.Size(l3, w - 66, 5)
                PP.Point(l3, "TOPLEFT", l2, "BOTTOMLEFT", 0, -7)
                local grip = card:CreateTexture(nil, "OVERLAY")
                grip:SetColorTexture(EG.r, EG.g, EG.b, 0.85)
                PP.Size(grip, 5, 5)
                PP.Point(grip, "BOTTOMRIGHT", card, "BOTTOMRIGHT", -2, 2)
            end
            MakeBorder(card, 1, 1, 1, isCenter and 0.16 or 0.10, PP)
        end

        local eyebrow = host:CreateFontString(nil, "OVERLAY")
        eyebrow:SetFont(FONT, 13, "")
        eyebrow:SetTextColor(EG.r, EG.g, EG.b, 0.9)
        PP.Point(eyebrow, "TOP", host, "TOP", 0, -122)
        eyebrow:SetText(L("EUI FEATURE"))

        local title = host:CreateFontString(nil, "OVERLAY")
        title:SetFont(FONT, 25, "")
        title:SetTextColor(1, 1, 1, 1)
        PP.Point(title, "TOP", eyebrow, "BOTTOM", 0, -6)
        title:SetText(L("Blizzard Window Skinning"))

        local desc = host:CreateFontString(nil, "OVERLAY")
        desc:SetFont(FONT, 15, "")
        desc:SetTextColor(1, 1, 1, 0.5)
        desc:SetWidth(430)
        desc:SetJustifyH("CENTER")
        desc:SetWordWrap(true)
        PP.Point(desc, "TOP", title, "BOTTOM", 0, -12)
        desc:SetText(L("Blizzard's windows match the EllesmereUI theme with a WoW 2.0 Dark Theme, from the Dungeon Journal to the Auction House and beyond."))

        local BULLETS = {
            "Every major Blizzard window themed to match EUI",
            "Recolor the theme to any color and opacity you like",
            -- The Shifter is Quality of Life's: a standalone build has none.
            not EllesmereUI._IS_STANDALONE and "Scale any window larger or smaller with Shifter" or nil,
        }
        local prev
        for i, text in ipairs(BULLETS) do
            local bl = host:CreateFontString(nil, "OVERLAY")
            bl:SetFont(FONT, 14, "")
            bl:SetTextColor(1, 1, 1, 0.72)
            bl:SetJustifyH("LEFT")
            if i == 1 then
                PP.Point(bl, "TOP", host, "TOP", -20, -252)
                bl:SetPoint("LEFT", host, "CENTER", -160, 0)
            else
                PP.Point(bl, "TOPLEFT", prev, "BOTTOMLEFT", 0, -10)
            end
            bl:SetText(L(text))
            local bdot = host:CreateTexture(nil, "OVERLAY")
            bdot:SetColorTexture(EG.r, EG.g, EG.b, 1)
            PP.Size(bdot, 5, 5)
            PP.Point(bdot, "RIGHT", bl, "LEFT", -10, 0)
            prev = bl
        end

        local enableBtn = CreateFrame("Button", nil, host)
        PP.Size(enableBtn, 220, 40)
        PP.Point(enableBtn, "TOP", host, "TOP", 0, -344)
        enableBtn:SetFrameLevel(host:GetFrameLevel() + 2)
        EllesmereUI.MakeStyledButton(enableBtn, "Enable Window Skins", 15,
            EllesmereUI.WB_COLOURS, function() WSKillSwitchSet(false) end)

        local footnote = host:CreateFontString(nil, "OVERLAY")
        footnote:SetFont(FONT, 12, "")
        footnote:SetTextColor(1, 1, 1, 0.35)
        PP.Point(footnote, "TOP", enableBtn, "BOTTOM", 0, -12)
        footnote:SetText(L("Window skins are currently disabled for this profile."))

        -- Builders return the page's total HEIGHT (positive), same as the
        -- normal page's math.abs(y) tail.
        return math.abs(yOffset - 24 - HERO_H)
    end

    ---------------------------------------------------------------------------
    --  THIRD-PARTY ADDONS section: addons that registered for EUI skinning
    --  via EllesmereUI.RegisterSkin (SkinAPI). Deliberately independent of
    --  the per-profile kill switch and of every per-window setting -- window
    --  styles only decide WHICH theme third-party skins get -- so it renders
    --  on both the normal page and the disabled hero. Hidden entirely when
    --  no addon has registered. Skins install at load: turning a toggle ON
    --  applies live when possible, turning OFF is reload-bound.
    ---------------------------------------------------------------------------
    local function BuildThirdPartySection(parent, y)
        local W = EllesmereUI.Widgets
        local list = ns.GetThirdPartySkinList and ns.GetThirdPartySkinList()
        if not list or #list == 0 then return y end

        local _, h
        _, h = W:Spacer(parent, y, 10); y = y - h
        _, h = W:SectionHeader(parent, "THIRD-PARTY ADDONS", y); y = y - h

        local function MasterOff()
            return (EllesmereUIDB and EllesmereUIDB.thirdPartySkinsOff) and true or false
        end
        local function TurnedOn()
            -- Live-apply any skins that can install right now; only removal
            -- needs the reload.
            local fired = ns.TryDispatchThirdPartySkins and ns.TryDispatchThirdPartySkins()
            EllesmereUI:RefreshPage()
            if not fired then
                WSReloadPopup("Some addon skins could not apply live. A UI reload will fully apply them.")
            end
        end

        local items = {}
        items[1] = { type = "toggle", text = "Skin Third-Party Addons", undoReload = true,
            tooltip = "Only affects addons that support EllesmereUI skins.",
            getValue = function() return not MasterOff() end,
            setValue = function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.thirdPartySkinsOff = (not v) and true or nil
                if v then
                    TurnedOn()
                else
                    EllesmereUI:RefreshPage()
                    WSReloadPopup("Removing third-party addon skins requires a UI reload.")
                end
            end }
        for _, info in ipairs(list) do
            local name = info.name
            items[#items + 1] = { type = "toggle", text = name, undoReload = true,
                disabled = MasterOff,
                disabledTooltip = "Enable Skin Third-Party Addons",
                getValue = function()
                    local t = EllesmereUIDB and EllesmereUIDB.thirdPartySkinAddons
                    return not (t and t[name] == false)
                end,
                setValue = function(v)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    local t = EllesmereUIDB.thirdPartySkinAddons
                    if not t then t = {}; EllesmereUIDB.thirdPartySkinAddons = t end
                    if v then t[name] = nil else t[name] = false end
                    if v then
                        TurnedOn()
                    else
                        WSReloadPopup("Removing " .. name .. "'s skin requires a UI reload.")
                    end
                end }
        end
        local h2
        for i = 1, #items, 2 do
            _, h2 = W:DualRow(parent, y, items[i], items[i + 1] or { type = "label", text = "" })
            y = y - h2
        end
        return y
    end

    local function BuildWindowSkinsPage(pageName, parent, yOffset)
        local W = EllesmereUI.Widgets
        local PP = EllesmereUI.PanelPP
        local L  = EllesmereUI.L
        local y = yOffset
        local _, h

        parent._showRowDivider = true

        -- Per-profile kill switch takeover: while window skins are disabled
        -- for this profile, hide every setting and show the feature hero.
        -- Third-party skinning is decoupled from the kill switch, so its
        -- section stays reachable below the hero.
        if EllesmereUI.BlizzWindowSkinsKilled and EllesmereUI.BlizzWindowSkinsKilled() then
            local heroH = BuildWindowSkinsDisabledHero(parent, yOffset)
            local y2 = BuildThirdPartySection(parent, -heroH)
            return math.abs(y2)
        end

        if not FRIENDS_ONLY then
        _, h = W:Spacer(parent, y, 14);  y = y - h

        -- Hosted on a sized frame (not a raw region on the wrapper) so the
        -- inline search hides it while filtering and restores it on clear;
        -- regions are invisible to the search and would float over results.
        local introHost = CreateFrame("Frame", nil, parent)
        PP.Size(introHost, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, 20)
        PP.Point(introHost, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y)
        local intro = EllesmereUI.MakeFont(introHost, 13, nil, 1, 1, 1, 0.5)
        PP.Point(intro, "TOP", introHost, "TOP", 0, 0)
        intro:SetText(L("Pick a style for all reskinned Blizzard windows."))

        -- Per-profile master switch (top right; the only per-profile setting
        -- in this section). One step below Blizz Default: no-ops the whole
        -- window engine + CharacterSheet/Inspect + LFG skinning. Reload-bound.
        local disBtn = CreateFrame("Button", nil, introHost)
        PP.Size(disBtn, 160, 24)
        PP.Point(disBtn, "RIGHT", introHost, "RIGHT", 0, 0)
        disBtn:SetFrameLevel(introHost:GetFrameLevel() + 3)
        EllesmereUI.MakeStyledButton(disBtn, "Disable Window Skins", 11,
            EllesmereUI.WB_COLOURS, function() WSKillSwitchSet(true) end)
        disBtn:HookScript("OnEnter", function(s)
            EllesmereUI.ShowWidgetTooltip(s, L("Turns off ALL window skinning for this profile. Requires a reload."))
        end)
        disBtn:HookScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

        y = y - 28

        local allDD = EllesmereUI.BuildDropdownControl(parent, 170, parent:GetFrameLevel() + 3,
            WS_STYLE_VALUES, WS_STYLE_ORDER,
            function() return _wsApplyAllStyle end,
            function(v)
                _wsApplyAllStyle = v
                EllesmereUI:RefreshPage()
            end)
        PP.Point(allDD, "TOPLEFT", parent, "TOP", -145, y)
        allDD._ttText = "Style to apply to every window below."
        allDD._undoView = true   -- a pick only: Apply to All is the step
        EllesmereUI.RegisterWidgetRefresh(allDD._refreshLabel)   -- undo/redo set the pick

        local applyBtn = CreateFrame("Button", nil, parent)
        PP.Size(applyBtn, 110, 30)
        PP.Point(applyBtn, "LEFT", allDD, "RIGHT", 10, 0)
        applyBtn:SetFrameLevel(parent:GetFrameLevel() + 3)
        applyBtn._undoRecord = WSApplyRecord
        -- The step's text: the applied style, or none while a card holds
        -- another one (undo then gives the cards different styles back).
        local function appliedName()
            for _, win in ipairs(WINDOWS) do
                local want = (_wsAppliedStyle == "off" and win.blizzDefault) or _wsAppliedStyle
                if WSGetStyle(win) ~= want then return nil end
            end
            return L(WS_STYLE_VALUES[_wsAppliedStyle] or _wsAppliedStyle)
        end
        EllesmereUI.MakeStyledButton(applyBtn, "Apply to All", 12, EllesmereUI.WB_COLOURS, function()
            local u = EllesmereUI._UndoBegin(applyBtn, function() return _wsAppliedStyle end,
                function() end, "diff", appliedName)
            if u then u.label = "Apply to All" end
            local changed, crossed = false, false
            for _, win in ipairs(WINDOWS) do
                local style = (_wsApplyAllStyle == "off" and win.blizzDefault) or _wsApplyAllStyle
                local needsReload, didChange = WSSetStyle(win, style, true)
                changed = changed or didChange
                crossed = crossed or needsReload
            end
            if changed then ns.WSkin.RefreshStyles() end
            _wsAppliedStyle = _wsApplyAllStyle
            EllesmereUI._UndoEnd(u)
            EllesmereUI:RefreshPage()
            if crossed then
                WSReloadPopup("Changing window skin styles requires a UI reload to fully apply.")
            end
        end)
        y = y - 30 - 26
        end -- not FRIENDS_ONLY

        -- Moving the windows is Quality of Life's Shifter (owner 2026-12-01): a
        -- banner whose click opens the Shifter page on its Enable Shifter toggle,
        -- offered while Quality of Life is loaded and the Shifter is off. The
        -- answer a real build used is kept (not the search prebuild's): the page
        -- is rebuilt when it shows again with another (onPageCacheRestore below).
        local wantShifterBanner = ns.WS_ShifterBannerWanted()
        if not EllesmereUI._prebuilding then ns.WS_ShifterBannerBuilt = wantShifterBanner end
        if wantShifterBanner then
            y = EllesmereUI.BuildNoteRow(parent, y, function()
                local EG = EllesmereUI.ELLESMERE_GREEN
                return EllesmereUI.Lf("Want to move Blizzard's windows around? %s to drag any window.",
                    EllesmereUI.HexColor(EG.r, EG.g, EG.b) .. EllesmereUI.L("Enable Shifter") .. "|r")
            end, { banner = true, icon = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-info.png", size = 13,
                onClick = function()
                    EllesmereUI:NavigateToElementSettings("EllesmereUIQoL", "Shifter", "SHIFTER", nil, "Enable Shifter")
                end })
            y = y - 14
        end

        _, h = W:SectionHeader(parent, "GLOBAL SETTINGS", y); y = y - h
        local db = EllesmereUIDB
        local function borderOff() return not db.blizzWinBorderTexture end
        local function refreshBorder()
            if not FRIENDS_ONLY then ns.AdoptForeverLootBorder() end
            ns.WSkin.RefreshBorders()
        end
        local values = EllesmereUI.GetBorderTextureDropdown()
        values.default = "EllesmereUI"
        local borderRow
        borderRow, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Border Style", values = values,
              order = { "default", "solid", "glow", "shadow", "pixels", "pixels-textured" },
              getValue = function() return db.blizzWinBorderTexture or "default" end,
              setValue = function(v)
                  SetWindowBorderStyle(v)
                  refreshBorder()
                  EllesmereUI:RefreshPage(true)
              end },
            BorderSizeSlider("blizzWin", "Border Size", borderOff, refreshBorder, "a custom Border Style"))
        y = y - h
        borderRow._leftRegion._undoRecord = Look.BorderStyleUndo("blizzWin", function() ns.WSkin.RefreshBorders() end,
            "foreverLootGlobalBorder")
        AttachBorderControls(borderRow, "blizzWin", borderOff, false, { apply = refreshBorder, classAndCustom = true })

        local function backgroundStyle()
            if db.blizzWindowBackground then return db.blizzWindowBackground end
            if db.blizzWindowSkinStyles then
                for _, style in pairs(db.blizzWindowSkinStyles) do
                    if style == "modern" then return "custom" end
                end
            end
            return "eui"
        end
        local function backgroundColorOff() return backgroundStyle() ~= "custom" end
        -- The color only: the Background Style dropdown makes the style pick, so
        -- a color edit on an account with some windows on Modern recolors just
        -- those (the controls are greyed while the view reads EllesmereUI).
        local function setBackgroundColor(r, g, b, a)
            db.blizzWindowModernDefault = { r = r, g = g, b = b, a = a }
            ns.WSkin.RefreshStyles()
        end
        local backgroundRow
        backgroundRow, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Background Style", noUndo = true,
              tooltip = "Applies to all reskinned windows, replacing Modern's backgrounds.",
              values = { eui = "EllesmereUI", custom = "Custom Color" }, order = { "eui", "custom" },
              getValue = backgroundStyle,
              setValue = function(v)
                  db.blizzWindowBackground = v
                  db.blizzWindowLegacyBackgrounds = nil
                  ns.WSkin.RefreshStyles()
                  EllesmereUI:RefreshPage()
              end },
            -- noUndo: these also clear blizzWindowLegacyBackgrounds (account-wide),
            -- which a replay cannot bring back.
            { type = "slider", text = "Background Color", noUndo = true, min = 0, max = 100, step = 1, trackWidth = 120,
              tooltipOnControl = "Opacity Slider",
              disabled = backgroundColorOff, disabledTooltip = "Custom Color",
              getValue = function()
                  local _, _, _, a = ns.WSkin.GetModernBG()
                  return math.floor(a * 100 + 0.5)
              end,
              setValue = function(v)
                  local r, g, b = ns.WSkin.GetModernBG()
                  setBackgroundColor(r, g, b, v / 100)
              end })
        if not EllesmereUI._prebuilding then
            EllesmereUI.BuildInlineSwatches(backgroundRow._rightRegion, {
                { hasAlpha = true, tooltip = "Background color and opacity.",
                  getValue = ns.WSkin.GetModernBG,
                  setValue = function(r, g, b, a)
                      setBackgroundColor(r, g, b, a)
                      EllesmereUI:RefreshPage()
                  end,
                  disabled = backgroundColorOff,
                  disabledTooltip = "Custom Color" },
            })
        end
        y = y - h

        -- Retail's friends window has no bars, skinned tabs, links or rounded
        -- frame; Blizzard's Social window, a switch of theirs there, has.
        if not FRIENDS_ONLY or EllesmereUI.IS_FOREVER
           or (C_SocialUI and C_SocialUI.IsSystemEnabled and C_SocialUI.IsSystemEnabled()) then
        if not FRIENDS_ONLY then
        local fillRow
        local textureValues, textureOrder = BarTextureMenu()
        fillRow, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Bar Style", values = textureValues, order = textureOrder,
              getValue = function()
                  local fill = WSLook("blizzWinBarFill")
                  return fill and fill.texture or "none"
              end,
              setValue = function(v) WSLookSet("blizzWinBarFill", "texture", v) end },
            { type = "slider", text = "Bar Color", min = 10, max = 100, step = 1, trackWidth = 120,
              tooltip = "Opacity of the progress bar fill.",
              tooltipOnControl = "Opacity Slider",
              getValue = function()
                  local c = WSLook("blizzWinBarFill")
                  return math.floor(((c and c.alpha) or 0.95) * 100 + 0.5)
              end,
              setValue = function(v) WSLookSet("blizzWinBarFill", "alpha", v / 100) end })
        if not EllesmereUI._prebuilding then AttachLookSwatches(fillRow._rightRegion, fillRow, "blizzWinBarFill") end
        y = y - h
        end -- not FRIENDS_ONLY

        local accentRow
        accentRow, h = W:DualRow(parent, y,
            { type = "toggle", text = "Accent Bar",
              tooltip = "Marks the active tab.",
              disabled = ns.WSkin.UsesPixelBorders,
              disabledTooltip = "Select a non-Pixels border style", rawTooltip = true,
              getValue = ns.WSkin.AccentBarShown,
              setValue = function(v) WSLookSet("blizzWinAccentBar", "enabled", v) end },
            FRIENDS_ONLY and EllesmereUI.BlankRowCfg() or { type = "toggle", text = "Link Color",
              tooltip = "Tints links in skinned text, like quest rewards.",
              getValue = ns.WSkin.LinkColorEnabled,
              setValue = function(v) WSLookSet("blizzWinLinks", "enabled", v) end })
        if not EllesmereUI._prebuilding then
            AttachLookSwatches(accentRow._leftRegion, accentRow, "blizzWinAccentBar", false, ns.WSkin.UsesPixelBorders)
            if not FRIENDS_ONLY then AttachLookSwatches(accentRow._rightRegion, accentRow, "blizzWinLinks", true) end
        end
        y = y - h
        _, h = W:DualRow(parent, y,
            -- Corner Radius (blizzWinCornerRadius, unset = square): the reskinned
            -- windows' backdrops and atlas border, and the Loot Window card's own
            -- border on a Solid, Glow or Shadow style (WSkin.RoundShell). The
            -- bag windows stay square; the World Map rounds the corners its map
            -- canvas leaves free, none while maximized (WSkin.ShellSquareUnder).
            -- Above 0 the skins' checkboxes and page arrows round too, at a
            -- radius of their own (the window engine's Rounded controls);
            -- the skins' buttons always round, whatever this reads.
            -- Locked on a style that cannot round (Pixels, Pixels Textured),
            -- as every other Corner Radius on this page: the windows stay
            -- square there. The saved radius still rounds the checkboxes and
            -- page arrows and WoW Forever's Quest Details window (owner pick
            -- 2026-12-10: left as they are).
            { type = "slider", text = "Corner Radius",
              tooltip = "Some windows, like the character sheet, stay square.",
              disabled = function()
                  local style = db.blizzWinBorderTexture
                  return style ~= nil and style ~= "" and style ~= "default" and not EllesmereUI.RoundedStyleOK(style)
              end,
              disabledTooltip = "This option requires the EllesmereUI, Solid, Glow or Shadow border style.",
              rawTooltip = true,
              min = 0, max = EllesmereUI.ROUNDED_MAX_RADIUS, step = 1,
              getValue = function() return tonumber(WSLook("blizzWinCornerRadius")) or 0 end,
              setValue = function(v)
                  Look.WindowRadius(v)
                  if EllesmereUI._WSkinRefreshStyles then EllesmereUI._WSkinRefreshStyles() end
              end },
            EllesmereUI.BlankRowCfg())
        y = y - h
        end -- a skinned frame

        -- Breathing room between the global settings and the window cards.
        y = y - 30

        -- Cards with their own settings content (buildContent) sit at the top of the
        -- list, keeping their relative order; plain style-only cards follow in theirs.
        -- WINDOWS itself stays in its defined order -- the apply-all and reset loops
        -- don't care, and new entries keep being added by category there.
        local ordered = {}
        for _, win in ipairs(WINDOWS) do
            if win.buildContent then ordered[#ordered + 1] = win end
        end
        for _, win in ipairs(WINDOWS) do
            if not win.buildContent then ordered[#ordered + 1] = win end
        end
        for _, win in ipairs(ordered) do
            y = BuildWindowCard(parent, y, win)
        end

        y = BuildThirdPartySection(parent, y)

        _, h = W:Spacer(parent, y, 20);  y = y - h
        return math.abs(y)
    end

    ---------------------------------------------------------------------------
    --  Dragon Riding page
    ---------------------------------------------------------------------------
    local function EDR_DB()
        return ns.edrDB and ns.edrDB.profile
    end
    local function EDR_Cfg(k) local p = EDR_DB(); return p and p[k] end
    local function EDR_Set(k, v) local p = EDR_DB(); if p then p[k] = v end end
    local function EDR_SetField(k, field, v)
        local t = EDR_Cfg(k); if t then t[field] = v end
    end
    local function EDR_Rebuild() if ns.edrRebuild then ns.edrRebuild() end
        EllesmereUI:RefreshPage()
    end
    local function EDR_Redraw() if ns.edrRedraw then ns.edrRedraw() end end

    -------------------------------------------------------------------
    --  Bar texture dropdown tables (shared media path, same as ERB)
    -------------------------------------------------------------------
    local EDR_BAR_TEXTURES = ns.EDR_BAR_TEXTURES
    local _, EDR_BAR_TEXTURE_NAMES, EDR_BAR_TEXTURE_ORDER =
        EllesmereUI.BuildBarTextureTables()

    -- Live sample bubble in the content header; sized to the bubble plus margin.
    local function ChatBubblesHeaderBuilder(header)
        local building = true
        local function HeightFor(bubbleH) return math.max(80, math.floor(bubbleH + 40)) end
        local bubble = EllesmereUI.ChatBubbles.ShowPreview(header, function(bubbleH)
            local want = HeightFor(bubbleH)
            if not building and header:IsVisible() and math.abs(header:GetHeight() - want) > 1 then
                EllesmereUI:SetContentHeaderHeightSilent(want)
            end
        end)
        building = false
        return HeightFor(bubble:GetHeight())
    end

    -- Sample Skyriding HUD in the content header, painted by the HUD's own
    -- passes (ns.EDR_ShowSample).
    local SkyridingHeaderBuilder = SampleHeaderBuilder({ { show = function(header, place)
        if ns.EDR_ShowSample then ns.EDR_ShowSample(header, place) end
    end } })

    local function BuildChatBubblesPage(pageName, parent, yOffset)
        local W  = EllesmereUI.Widgets
        local PP = EllesmereUI.PanelPP
        local y  = yOffset
        local _, h

        parent._showRowDivider = true
        if not EllesmereUI._prebuilding then
            EllesmereUI:SetContentHeader(ChatBubblesHeaderBuilder)
        elseif EllesmereUI.ClearContentHeader then
            EllesmereUI:ClearContentHeader()
        end


        local CBM = EllesmereUI.ChatBubbles
        -- Reads never create the profile table; writes do.
        local function BBDB() return CBM.DB(true) end
        -- Same defaults table the renderer reads, so a widget can never offer a value the
        -- bubble would not actually draw.
        local function CBVal(key)
            local db = CBM.DB(false)
            local v = db and db[key]
            if v ~= nil then return v end
            return CBM.Defaults()[key]
        end
        -- Structural write: can change whether we draw at all, or which of Blizzard's
        -- CVars we hold down, so it runs the renderer's full pass.
        local function CBSet(key, v)
            local db = BBDB()
            if not db then return end
            db[key] = v
            CBM.Refresh()
        end
        -- Appearance write: nothing here can move a channel or one of Blizzard's CVars, so
        -- it only re-styles what is already on screen. Worth the split because a slider
        -- fires this per STEP while it is dragged, and the full pass re-diffs every event
        -- registration and round-trips Blizzard's three switches every time.
        local function CBSetStyle(key, v)
            local db = BBDB()
            if not db then return end
            db[key] = v
            CBM.RefreshStyle()
        end
        -- The same through a Look.CB_* pick, which the Appearance adapter calls too.
        local function CBLook(pick, ...)
            local db = BBDB()
            if not db then return end
            pick(db, ...)
            CBM.RefreshStyle()
        end
        local function CBColor(key)
            local c = CBVal(key)
            if not c then return 1, 1, 1, 1 end
            return c.r, c.g, c.b, c.a or 1
        end
        local function Off() return CBVal("enabled") ~= true end
        local GATE = "Enable Chat Bubbles Customization"
        -- The toggle's own label reads as an instruction; DisabledTooltip wraps whatever it
        -- is handed in "This option requires %1$s to be enabled", which needs a plain noun.
        local GATE_REQ = "Chat Bubbles"

        -- Red warning banner: NOT a section header for what follows -- our own bubbles
        -- never show inside instances, unconditionally, and that has to be visible before
        -- the player reads any option below it, not styled as their category label.
        -- Skipped while the search index prebuilds the page off screen: the banner carries
        -- no setting to index and parent:GetWidth() is not meaningful there. The height
        -- still comes off y in both passes, so everything below lands identically.
        if not EllesmereUI._prebuilding then
            local warnFrame = CreateFrame("Frame", nil, parent)
            PP.Size(warnFrame, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, 30)
            PP.Point(warnFrame, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y)
            local warnFS = EllesmereUI.MakeFont(warnFrame, 14, "", 1, 0.25, 0.25, 1)
            warnFS:SetPoint("LEFT", warnFrame, "LEFT", 0, 0)
            warnFS:SetText(EllesmereUI.L("Only works outside of Instances"))
        end
        y = y - 30

        _, h = W:SectionHeader(parent, "DISPLAY", y);  y = y - h

        local channelsRow
        channelsRow, h = W:DualRow(parent, y,
            { type="toggle", text=GATE,
              getValue=function() return CBVal("enabled") == true end,
              setValue=function(v)
                if not v then
                    CBSet("enabled", false)
                    EllesmereUI:RefreshPage()
                    return
                end
                local message = "EllesmereUI restyles Blizzard's chat bubbles and turns on the switches it needs. Party and Raid keep your current setting, and everything is put back when you turn this off."
                EllesmereUI:ShowConfirmPopup({
                    title = GATE,
                    message = message,
                    confirmText = "Enable",
                    cancelText = "Cancel",
                    -- Enable records the write as its own step over the profile
                    -- data (the bubble table may not exist yet); undo re-runs
                    -- the full pass, which releases the held CVars.
                    undoOwnStep = true,
                    onConfirm = function()
                        EllesmereUI._UndoDo(channelsRow._leftRegion, nil, nil,
                            EllesmereUI.GetActiveProfileData, CBM.Refresh, function()
                                CBSet("enabled", true)
                                EllesmereUI:RefreshPage()
                            end)
                    end,
                    onCancel = function() EllesmereUI:RefreshPage() end,
                })
              end },
            { type="dropdown", text="Channels",
              disabled = Off, disabledTooltip = GATE_REQ,
              values={ __placeholder = "..." }, order={ "__placeholder" },
              getValue=function() return "__placeholder" end,
              setValue=function() end });  y = y - h

        if not EllesmereUI._prebuilding then
            local rgn = channelsRow._rightRegion
            if rgn._control then rgn._control:Hide() end
            local channelItems = {
                { key="say",   label="Say" },
                { key="yell",  label="Yell" },
                { key="party", label="Party", tooltip="Includes instance chat." },
                { key="raid",  label="Raid" },
                { key="npc",   label="NPCs" },
                { key="emote", label="Emotes" },
            }
            local chDD, chDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 240, rgn:GetFrameLevel() + 2,
                channelItems,
                function(k) return CBVal(k) == true end,
                function(k, v) CBSet(k, v) end,
                nil, nil, nil, nil, nil, { undo = true, disabled = Off, disabledTooltip = GATE_REQ })
            EllesmereUI.PanelPP.Point(chDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = chDD
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(chDDRefresh)
        end

        -- Structural, not appearance: it decides which of Blizzard's switches we hold and at
        -- what value, so it takes the full pass. Half-empty right slot is allowed here because
        -- this is the last row of its section.
        _, h = W:DualRow(parent, y,
            { type="toggle", text="Hide Chat Bubbles in Instances",
              getValue=function() return CBVal("hideInInstances") == true end,
              setValue=function(v) CBSet("hideInInstances", v) end,
              disabled = Off, disabledTooltip = GATE_REQ },
            { type="label", text="" });  y = y - h

        _, h = W:SectionHeader(parent, "APPEARANCE", y);  y = y - h

        _, h = W:DualRow(parent, y,
            { type="slider", text="Padding", min=2, max=24, step=1,
              getValue=function() return CBVal("padding") end,
              setValue=function(v) CBSetStyle("padding", v) end,
              disabled = Off, disabledTooltip = GATE_REQ },
            { type="slider", text="Maximum Width", min=120, max=500, step=10,
              getValue=function() return CBVal("maxWidth") end,
              setValue=function(v) CBSetStyle("maxWidth", v) end,
              disabled = Off, disabledTooltip = GATE_REQ });  y = y - h

        local fontValues, fontOrder = EllesmereUI.BuildFontDropdownData()
        local fontBorderRow
        fontBorderRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Font",
              values=fontValues, order=fontOrder,
              getValue=function() return CBVal("font") end,
              setValue=function(v) CBSetStyle("font", v) end,
              disabled = Off, disabledTooltip = GATE_REQ },
            { type="slider", text="Border", min=0, max=4, step=1,
              getValue=function() return CBVal("borderSize") end,
              setValue=function(v) CBLook(Look.CB_BorderSize, v) end,
              disabled = Off, disabledTooltip = GATE_REQ });  y = y - h

        do
            -- Built BEFORE the swatch on purpose: the cog sits beside the control, and
            -- BuildInlineSwatches chains _lastInline, so the swatch lands to its left.
            EllesmereUI.BuildInlineCog(fontBorderRow._leftRegion, {
                disabled = Off,
                disabledTooltip = GATE_REQ,
                title = "Font",
                rows = {
                    { type = "slider", label = "Font Size", min = 8, max = 24, step = 1,
                      get = function() return CBVal("fontSize") end,
                      set = function(v) CBSetStyle("fontSize", v) end },
                    { type = "dropdown", label = "Outline",
                      values = { __global = "EUI Global Outline", none = "Drop Shadow",
                                 outline = "Outline", thick = "Thick Outline" },
                      order = { "__global", "none", "outline", "thick" },
                      get = function() return CBVal("outline") end,
                      set = function(v) CBSetStyle("outline", v) end },
                    { type = "toggle", label = "Follow Blizzard Default Color",
                      get = function() return CBVal("followBlizzardColor") == true end,
                      set = function(v)
                          CBSetStyle("followBlizzardColor", v)
                          EllesmereUI:RefreshPage()
                      end },
                },
            })
        end
        -- Corner Radius (cornerRadius, 0 = square): the cog beside Border, built before the
        -- swatch so the swatch lands to its left.
        EllesmereUI.BuildInlineCog(fontBorderRow._rightRegion, EllesmereUI.AuraRadiusCogCfg(nil,
            function() return tonumber(CBVal("cornerRadius")) or 0 end,
            function(v) CBLook(Look.CB_Radius, v) end,
            Off, GATE_REQ, "enabled"))
        if not EllesmereUI._prebuilding then
            -- BuildInlineSwatches, not a hand-rolled BuildColorSwatch: it is the house form for
            -- a swatch riding on a control half. It anchors through PP.Point, registers the
            -- swatch's refresh so a profile switch repaints it, and builds the greyed-out block
            -- plus tooltip from opts.disabled.
            EllesmereUI.BuildInlineSwatches(fontBorderRow._leftRegion, {
                { getValue = function() local r, g, b = CBColor("textColor"); return r, g, b, 1 end,
                  setValue = function(r, g, b) CBSetStyle("textColor", { r=r, g=g, b=b }) end,
                  -- Two reasons this swatch can be dead, so the tip is resolved per reason.
                  disabled = function() return Off() or CBVal("followBlizzardColor") == true end,
                  disabledTooltip = function()
                      return Off() and GATE_REQ or "Follow Blizzard Default Color"
                  end,
                  requireState = function() return Off() and "enabled" or "disabled" end },
            }, { disabled = Off, disabledTooltip = GATE_REQ })

            EllesmereUI.BuildInlineSwatches(fontBorderRow._rightRegion, {
                { getValue = function() return CBColor("borderColor") end,
                  setValue = function(r, g, b, a) CBLook(Look.CB_BorderColor, r, g, b, a) end,
                  hasAlpha = true },
            }, { disabled = Off, disabledTooltip = GATE_REQ })
        end

        local nameRow
        nameRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Show Speaker Name",
              disabled = Off, disabledTooltip = GATE_REQ,
              values={ __placeholder = "..." }, order={ "__placeholder" },
              getValue=function() return "__placeholder" end,
              setValue=function() end },
            { type="slider", text="Vertical Offset", min=-80, max=80, step=2,
              getValue=function() return CBVal("offsetY") end,
              setValue=function(v) CBSetStyle("offsetY", v) end,
              disabled = Off, disabledTooltip = GATE_REQ });  y = y - h

        -- Same build as the Channels dropdown above.
        do
            local rgn = nameRow._leftRegion
            if not EllesmereUI._prebuilding then
                if rgn._control then rgn._control:Hide() end
                local nameItems = {
                    { key="say",   label="Say" },
                    { key="yell",  label="Yell" },
                    { key="party", label="Party" },
                    { key="raid",  label="Raid" },
                    { key="npc",   label="NPCs" },
                    { key="emote", label="Emotes" },
                }
                local nmDD, nmDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                    rgn, 240, rgn:GetFrameLevel() + 2,
                    nameItems,
                    function(k)
                        local t = CBVal("showName")
                        return type(t) == "table" and t[k] == true
                    end,
                    function(k, v)
                        local db = BBDB(); if not db then return end
                        if type(db.showName) ~= "table" then db.showName = {} end
                        db.showName[k] = v or nil
                        CBM.RefreshStyle()
                    end,
                    nil, nil, nil, nil, nil, { undo = true, disabled = Off, disabledTooltip = GATE_REQ })
                EllesmereUI.PanelPP.Point(nmDD, "RIGHT", rgn, "RIGHT", -20, 0)
                rgn._control = nmDD
                rgn._lastInline = nil
                EllesmereUI.RegisterWidgetRefresh(nmDDRefresh)
            end

            EllesmereUI.BuildInlineCog(rgn, {
                disabled = Off,
                disabledTooltip = GATE_REQ,
                title = "Speaker Name",
                rows = {
                    { type = "dropdown", label = "Anchor",
                      values = { TOPLEFT = "Top Left", TOP = "Top", TOPRIGHT = "Top Right",
                                 BOTTOMLEFT = "Bottom Left", BOTTOM = "Bottom", BOTTOMRIGHT = "Bottom Right" },
                      order = { "TOPLEFT", "TOP", "TOPRIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" },
                      get = function() return CBVal("nameAnchor") end,
                      set = function(v) CBSetStyle("nameAnchor", v) end },
                    { type = "slider", label = "Font Size", min = 6, max = 24, step = 1,
                      get = function() return CBVal("nameFontSize") end,
                      set = function(v) CBSetStyle("nameFontSize", v) end },
                    { type = "slider", label = "X Offset", min = -50, max = 50, step = 1,
                      get = function() return CBVal("nameOffsetX") end,
                      set = function(v) CBSetStyle("nameOffsetX", v) end },
                    { type = "slider", label = "Y Offset", min = -50, max = 50, step = 1,
                      get = function() return CBVal("nameOffsetY") end,
                      set = function(v) CBSetStyle("nameOffsetY", v) end },
                },
            })
        end

        -- Last row of the section, so the empty right slot is allowed.
        local bgRow
        bgRow, h = W:DualRow(parent, y,
            { type="toggle", text="Background",
              getValue=function() return CBVal("background") ~= false end,
              setValue=function(v) CBSetStyle("background", v); EllesmereUI:RefreshPage() end,
              disabled = Off, disabledTooltip = GATE_REQ },
            { type="label", text="" });  y = y - h

        -- Color and opacity are one swatch but two stored keys, so the write goes straight
        -- to the DB rather than through CBSetStyle.
        if not EllesmereUI._prebuilding then
            EllesmereUI.BuildInlineSwatches(bgRow._leftRegion, {
                { getValue = function()
                      local r, g, b = CBColor("bgColor")
                      return r, g, b, CBVal("bgAlpha")
                  end,
                  setValue = function(r, g, b, a)
                      local db = BBDB(); if not db then return end
                      db.bgColor = { r=r, g=g, b=b }
                      db.bgAlpha = a
                      CBM.RefreshStyle()
                  end,
                  hasAlpha = true,
                  disabled = function() return Off() or CBVal("background") == false end,
                  disabledTooltip = function() return Off() and GATE_REQ or "Background" end },
            })
        end

        return math.abs(y)
    end

    local function BuildDragonRidingPage(pageName, parent, yOffset)
        local W = EllesmereUI.Widgets
        local y = yOffset
        local _, h

        parent._showRowDivider = true

        -- Append SharedMedia textures (safe to call multiple times)
        EllesmereUI.AppendSharedMediaTextures(
            EDR_BAR_TEXTURE_NAMES,
            EDR_BAR_TEXTURE_ORDER,
            nil,
            EDR_BAR_TEXTURES
        )
        local edrTexValues = {}
        local edrTexOrder  = {}
        for _, key in ipairs(EDR_BAR_TEXTURE_ORDER) do
            if key ~= "---" then
                edrTexValues[key] = EDR_BAR_TEXTURE_NAMES[key] or key
                edrTexOrder[#edrTexOrder + 1] = key
            end
        end
        edrTexValues._menuOpts = {
            itemHeight = 28,
            background = function(key) return EDR_BAR_TEXTURES[key] end,
        }

        local justifyValues = { LEFT = "Left", CENTER = "Center", RIGHT = "Right" }
        local justifyOrder  = { "LEFT", "CENTER", "RIGHT" }

        -- The bar art is chosen on Global Settings > Style ("Skyriding HUD")
        -- and latched for the session like every other module's style, so
        -- the rows below are laid out for the look the HUD renders.
        local BS = EllesmereUI.BlizzStyle
        local edrStyle = BS.Active("dragonriding")

        -- The sample HUD heads the page while the bar is on; off, the page
        -- hides everything below its first row and shows no header either.
        if not EllesmereUI._prebuilding and EDR_Cfg("enabled") == true then
            EllesmereUI:SetContentHeader(SkyridingHeaderBuilder)
        elseif EllesmereUI.ClearContentHeader then
            EllesmereUI:ClearContentHeader()
        end

        -- The Move in Unlock Mode button on the bar's first section, built
        -- whatever Enable Skyriding Bar says: its disabled state explains itself.
        local hdr
        hdr, h = W:SectionHeader(parent, "GENERAL", y); y = y - h
        EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EDR_Cluster",
            disabled = function() return EDR_Cfg("enabled") ~= true end,
            disabledTooltip = "Skyriding Bar" })
        y = BS.Note(parent, y, "dragonriding")
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Enable Skyriding Bar",
              getValue = function() return EDR_Cfg("enabled") == true end,
              -- DependentSetValue: everything below Row 1 is hidden while the
              -- bar is off; the flip forces the full rebuild.
              setValue = EllesmereUI.DependentSetValue(
                  function() return EDR_Cfg("enabled") == true end,
                  function(v) EDR_Set("enabled", v); EDR_Rebuild() end) },
            { type = "toggle", text = "Hide in Combat",
              disabled = function() return EDR_Cfg("enabled") ~= true end,
              disabledTooltip = "Skyriding Bar",
              getValue = function() return EDR_Cfg("hideInCombat") == true end,
              setValue = function(v) EDR_Set("hideInCombat", v); EDR_Rebuild() end }
        ); y = y - h

        -- Everything below Row 1 (the rest of GENERAL plus the LAYOUT and
        -- SPEED BAR sections) is HIDDEN entirely while the bar is off.
        if EDR_Cfg("enabled") == true then
        local function EDR_IsGems() return EDR_Cfg("vigorStyle") == "gems" end
        local function EDR_ShowSpeed() return EDR_Cfg("showSpeed") ~= false end
        local function EDR_ShowSW() return EDR_Cfg("showSecondWind") ~= false end
        local function EDR_WSOff() return EDR_Cfg("showWhirlingSurge") == false end
        -- The icon's automatic size, in the Icon Size slider's range.
        local function EDR_AutoIconSize()
            local v = math.floor(((ns.edrIconSize and ns.edrIconSize()) or 34) + 0.5)
            return math.max(16, math.min(80, v))
        end

        -- The parts the HUD shows. The speed bar's and Second Wind's own
        -- rows exist only while they are shown, so those two rebuild the page.
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Show Speed Bar",
              getValue = EDR_ShowSpeed,
              setValue = EllesmereUI.DependentSetValue(EDR_ShowSpeed,
                  function(v) EDR_Set("showSpeed", v); EDR_Rebuild() end) },
            { type = "toggle", text = "Show Second Wind",
              getValue = EDR_ShowSW,
              setValue = EllesmereUI.DependentSetValue(EDR_ShowSW,
                  function(v) EDR_Set("showSecondWind", v); EDR_Rebuild() end) }
        ); y = y - h
        local wsRow
        wsRow, h = W:DualRow(parent, y,
            { type = "toggle", text = "Show Whirling Surge",
              getValue = function() return not EDR_WSOff() end,
              setValue = function(v) EDR_Set("showWhirlingSurge", v); EDR_Rebuild() end },
            { type = "toggle", text = "Show Icon Cooldown Text",
              disabled = EDR_WSOff, disabledTooltip = "Show Whirling Surge",
              getValue = function() return EDR_Cfg("whirlingSurgeText") and EDR_Cfg("whirlingSurgeText").enabled ~= false end,
              setValue = function(v) EDR_SetField("whirlingSurgeText", "enabled", v); EDR_Redraw() end }
        ); y = y - h
        -- Icon size: automatic (as tall as the bars) while Auto Size is on;
        -- turning it off hands the slider the current automatic size.
        do
            EllesmereUI.BuildInlineCog(wsRow._leftRegion, {
                title = "Whirling Surge Icon",
                disabled = EDR_WSOff, disabledTooltip = "Show Whirling Surge",
                rows = {
                    { type = "toggle", label = "Auto Size",
                      tooltip = "Keeps the icon as tall as the bars.",
                      get = function() return EDR_Cfg("iconSize") == nil end,
                      set = function(v)
                          if v then
                              EDR_Set("iconSize", nil)
                          else
                              EDR_Set("iconSize", EDR_AutoIconSize())
                          end
                          EDR_Rebuild()
                      end },
                    { type = "slider", label = "Icon Size", min = 16, max = 80, step = 1,
                      disabled = function() return EDR_Cfg("iconSize") == nil end,
                      disabledTooltip = "Auto Size", requireState = "disabled",
                      get = function() return EDR_Cfg("iconSize") or EDR_AutoIconSize() end,
                      set = function(v) EDR_Set("iconSize", v); EDR_Rebuild() end },
                },
            })
        end
        -- Classic Gems replaces the charge row with Blizzard's original gems
        -- (the page rebuilds: the Charge row and the gem scale follow it).
        -- The cog holds the full-charge chime and, for the gems, their scale.
        local vigorRow
        vigorRow, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Vigor Style",
              values = { bars = "Bars", gems = "Classic Gems" },
              order  = { "bars", "gems" },
              tooltip = "Classic Gems is Blizzard's original vigor display.",
              getValue = function() return EDR_Cfg("vigorStyle") or "bars" end,
              setValue = EllesmereUI.DependentSetValue(EDR_IsGems,
                  function(v) EDR_Set("vigorStyle", v); EDR_Rebuild() end) },
            { type = "slider", pixel = true, text = "Stack Spacing", min = 0, max = 10, step = 1,
              -- The gap between pips: nothing to space with no pip row shown.
              disabled = function() return EDR_IsGems() and not EDR_ShowSW() end,
              disabledTooltip = "This option requires the Bars vigor style or Show Second Wind",
              getValue = function() return EDR_Cfg("stackSpacing") end,
              setValue = function(v) EDR_Set("stackSpacing", v); EDR_Rebuild() end }
        ); y = y - h
        do
            local vigorRows = {
                { type = "toggle", label = "Play Sound on Full Charge",
                  get = function() return EDR_Cfg("chargeSound") == true end,
                  set = function(v) EDR_Set("chargeSound", v) end },
            }
            if EDR_IsGems() then
                vigorRows[2] = { type = "slider", label = "Gem Scale", min = 0.5, max = 2.0, step = 0.05,
                    get = function() return EDR_Cfg("classicScale") or 1 end,
                    set = function(v) EDR_Set("classicScale", v); EDR_Rebuild() end }
            end
            EllesmereUI.BuildInlineCog(vigorRow._leftRegion, { title = "Vigor", rows = vigorRows })
        end
        _, h = W:DualRow(parent, y,
            { type = "slider", text = "Width", min = 80, max = 600, step = 1,
              getValue = function() return EDR_Cfg("width") end,
              setValue = function(v) EDR_Set("width", v); EDR_Rebuild() end },
            { type = "slider", pixel = true, text = "Element Spacing", min = 0, max = 12, step = 1,
              getValue = function() return EDR_Cfg("gap") end,
              setValue = function(v) EDR_Set("gap", v); EDR_Rebuild() end }
        ); y = y - h
        -- Border Size: the EllesmereUI border and its color on the
        -- EllesmereUI look; under Classic WoW UI the slot sizes the vanilla
        -- frame, as the Resource Bars' Border Size does; Blizzard Style's
        -- panel has no size to set.
        local borderCfg
        if edrStyle == "classic" then
            borderCfg = BS.ClassicBorderSizeCfg(
                function() return EDR_Cfg("classicFrameSize") end,
                function(v) EDR_Set("classicFrameSize", v); EDR_Rebuild() end)
        else
            borderCfg = BS.Gate("dragonriding",
                { type = "slider", text = "Border Size", min = 0, max = 4, step = 1,
                  getValue = function() return EDR_Cfg("borderThickness") or 0 end,
                  setValue = function(v)
                      local p = EDR_DB()
                      if p then Look.EDR_BorderSize(p, v) end
                      EDR_Redraw()
                      EllesmereUI:RefreshPage()
                  end })
        end
        local borderRow
        borderRow, h = W:DualRow(parent, y, borderCfg,
            { type = "dropdown", text = "Bar Texture",
              values = edrTexValues, order = edrTexOrder,
              getValue = function() return EDR_Cfg("barTexture") or "none" end,
              setValue = function(v)
                  local p = EDR_DB()
                  if p then Look.EDR_Texture(p, v) end
                  EDR_Redraw()
              end }
        ); y = y - h
        -- Corner Radius (cornerRadius, unset = square): the cog beside Border
        -- Size, the color swatch left of it. The speed bar, pips and icon round on
        -- the EllesmereUI look; the Blizzard and Classic WoW UI art frames the
        -- column itself, so the cog greys there, as it does while a border at
        -- Element Spacing 0 keeps every touching frame square.
        local function EDR_RadiusBlocked()
            local p = EDR_DB()
            return p and ns.EDR_RadiusBlocked and ns.EDR_RadiusBlocked(p) or false
        end
        local radiusCog = EllesmereUI.AuraRadiusCogCfg(nil,
            function() return tonumber(EDR_Cfg("cornerRadius")) or 0 end,
            function(v)
                local p = EDR_DB()
                if p then Look.EDR_Radius(p, v) end
                EDR_Redraw()
            end,
            function() return edrStyle ~= "eui" or EDR_RadiusBlocked() end,
            function()
                if edrStyle ~= "eui" then return BS.Label("dragonriding") end
                return "This option requires Element Spacing above 0 while a border is drawn."
            end)
        EllesmereUI.BuildInlineCog(borderRow._leftRegion, radiusCog)
        if not EllesmereUI._prebuilding and edrStyle == "eui" then
            local rgn = borderRow._leftRegion
            local ctrl = rgn._control
            local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(
                rgn, borderRow:GetFrameLevel() + 3,
                function() local t = EDR_Cfg("borderColor"); return t.r, t.g, t.b, t.a end,
                function(r, g, b, a) Look.EDR_BorderColor(EDR_DB(), r, g, b, a); EDR_Redraw() end,
                true, EllesmereUI.INLINE_SWATCH_SIZE)
            EllesmereUI.PanelPP.Point(swatch, "RIGHT", rgn._lastInline or ctrl, "LEFT", -8, 0)
            rgn._lastInline = swatch
            -- No border to color at size 0: dimmed and blocked.
            local block = CreateFrame("Frame", nil, swatch)
            block:SetAllPoints()
            block:SetFrameLevel(swatch:GetFrameLevel() + 10)
            block:EnableMouse(true)
            block:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(swatch, EllesmereUI.DisabledTooltip("This option requires a Border Size above 0."))
            end)
            block:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            local function UpdateSwatchState()
                if (EDR_Cfg("borderThickness") or 0) == 0 then
                    swatch:SetAlpha(0.3); block:Show()
                else
                    swatch:SetAlpha(1); block:Hide()
                end
            end
            EllesmereUI.RegisterWidgetRefresh(function() updateSwatch(); UpdateSwatchState() end)
            UpdateSwatchState()
        end
        _, h = W:Spacer(parent, y, 20); y = y - h

        -- A fill's Gradient (the parent's gradient swatch), from the fill's
        -- color (its Start) to its own color, first in the row's multiSwatch
        -- with that color after it. Keys <prefix>GradientEnabled / Dir / Color
        -- in the Skyriding profile, unset = off. The pips take their alpha
        -- from the charge state, so only the speed bar's fills (ownAlpha)
        -- carry an alpha in the Gradient.
        local function FillGradient(prefix, fillKey, ownAlpha)
            local onKey, dirKey, colorKey = prefix .. "GradientEnabled", prefix .. "GradientDir", prefix .. "GradientColor"
            return { tooltip = "Gradient", hasAlpha = ownAlpha,
                getValue = function()
                    local gc = EDR_Cfg(colorKey)
                    if gc then return gc.r or 0.20, gc.g or 0.20, gc.b or 0.80, ownAlpha and gc.a or 1 end
                    return 0.20, 0.20, 0.80, 1
                end,
                setValue = function(r, g, b, a)
                    EDR_Set(colorKey, { r = r, g = g, b = b, a = ownAlpha and a or 1 })
                    EDR_Redraw()
                end,
                gradientPicker = EllesmereUI.GradientPickerKeys(EDR_DB, onKey, dirKey, EDR_Redraw, {
                    start = function()
                        local c = EDR_Cfg(fillKey)
                        if not c then return 1, 1, 1, 1 end
                        return c.r, c.g, c.b, ownAlpha and (c.a or 1) or 1
                    end,
                    setStart = function(r, g, b, a)
                        local c = EDR_Cfg(fillKey); if not c then return end
                        c.r, c.g, c.b = r, g, b
                        if ownAlpha then c.a = a end
                        EDR_Redraw()
                    end,
                    startHasAlpha = ownAlpha,
                    snapshot = function()
                        local p = EDR_DB()
                        return p and EllesmereUI.KeySnapshot(p, EDR_Redraw, onKey, dirKey, colorKey, fillKey)
                    end,
                }) }
        end
        -- A color of the row that the Gradient does not start from (a bar's
        -- Background, the Hash Marker), inline left of the multiSwatch at its
        -- swatch size, so the Gradient never dims it.
        local function ExtraSwatch(rgn, key, tip)
            EllesmereUI.BuildInlineSwatches(rgn, {
                { tooltip = tip, hasAlpha = true,
                  getValue = function() local t = EDR_Cfg(key); return t.r, t.g, t.b, t.a end,
                  setValue = function(r, g, b, a) local p = EDR_Cfg(key); p.r, p.g, p.b, p.a = r, g, b, a; EDR_Redraw() end },
            }, { size = 24 })
        end

        -- Charge and Second Wind rows, each only while its part is shown
        -- (Classic Gems replaces the charge row); no section without either.
        local showCharges, showSW = not EDR_IsGems(), EDR_ShowSW()
        if showCharges or showSW then
            _, h = W:SectionHeader(parent, "LAYOUT", y); y = y - h
            if showCharges then
                local chargeRow
                chargeRow, h = W:DualRow(parent, y,
                    { type = "slider", text = "Charge Height", min = 2, max = 24, step = 1,
                      getValue = function() return EDR_Cfg("skyridingHeight") end,
                      setValue = function(v) EDR_Set("skyridingHeight", v); EDR_Rebuild() end },
                    { type = "multiSwatch", text = "Charge Color",
                      swatches = {
                        FillGradient("skyriding", "skyridingFilled", false),
                        { text = "Stacks",
                          getValue = function() local t = EDR_Cfg("skyridingFilled"); return t.r, t.g, t.b, t.a end,
                          setValue = function(r, g, b, a) local p = EDR_Cfg("skyridingFilled"); p.r, p.g, p.b, p.a = r, g, b, a; EDR_Redraw() end,
                          hasAlpha = true,
                          tooltip = "Charges" },
                      } }
                ); y = y - h
                ExtraSwatch(chargeRow._rightRegion, "skyridingBg", "Background")
            end
            if showSW then
                local swRow
                swRow, h = W:DualRow(parent, y,
                    { type = "slider", text = "Second Wind Height", min = 2, max = 24, step = 1,
                      getValue = function() return EDR_Cfg("secondWindHeight") end,
                      setValue = function(v) EDR_Set("secondWindHeight", v); EDR_Rebuild() end },
                    { type = "multiSwatch", text = "Second Wind Color",
                      swatches = {
                        FillGradient("secondWind", "secondWindFilled", false),
                        { text = "Second Wind",
                          getValue = function() local t = EDR_Cfg("secondWindFilled"); return t.r, t.g, t.b, t.a end,
                          setValue = function(r, g, b, a) local p = EDR_Cfg("secondWindFilled"); p.r, p.g, p.b, p.a = r, g, b, a; EDR_Redraw() end,
                          hasAlpha = true,
                          tooltip = "Second Wind" },
                      } }
                ); y = y - h
                ExtraSwatch(swRow._rightRegion, "secondWindBg", "Background")
            end
            _, h = W:Spacer(parent, y, 20); y = y - h
        end

        -- The speed bar's own section only while the bar is shown.
        if EDR_ShowSpeed() then
        _, h = W:SectionHeader(parent, "SPEED BAR", y); y = y - h
        _, h = W:DualRow(parent, y,
            { type = "slider", text = "Height", min = 4, max = 40, step = 1,
              getValue = function() return EDR_Cfg("speedHeight") end,
              setValue = function(v) EDR_Set("speedHeight", v); EDR_Rebuild() end },
            { type = "toggle", text = "Thrill Color Change",
              getValue = function() return EDR_Cfg("thrillColorToggle") == true end,
              setValue = function(v) EDR_Set("thrillColorToggle", v); EDR_Redraw() end }
        ); y = y - h
        local speedRow
        speedRow, h = W:DualRow(parent, y,
            { type = "multiSwatch", text = "Speed Color",
              swatches = {
                FillGradient("speed", "normalColor", true),
                { text = "Speed",
                  getValue = function() local t = EDR_Cfg("normalColor"); return t.r, t.g, t.b, t.a end,
                  setValue = function(r, g, b, a) local p = EDR_Cfg("normalColor"); p.r, p.g, p.b, p.a = r, g, b, a; EDR_Redraw() end,
                  hasAlpha = true,
                  tooltip = "Speed" },
              } },
            { type = "multiSwatch", text = "Thrill Color",
              swatches = {
                FillGradient("thrill", "thrillColor", true),
                { text = "Thrill",
                  getValue = function() local t = EDR_Cfg("thrillColor"); return t.r, t.g, t.b, t.a end,
                  setValue = function(r, g, b, a) local p = EDR_Cfg("thrillColor"); p.r, p.g, p.b, p.a = r, g, b, a; EDR_Redraw() end,
                  hasAlpha = true,
                  tooltip = "Thrill" },
              } }
        ); y = y - h
        ExtraSwatch(speedRow._leftRegion, "speedBarBg", "Background")
        ExtraSwatch(speedRow._rightRegion, "tickColor", "Hash Marker")
        local speedTextRow
        speedTextRow, h = W:DualRow(parent, y,
            { type = "toggle", text = "Show Speed Text",
              getValue = function() return EDR_Cfg("speedText") and EDR_Cfg("speedText").enabled ~= false end,
              setValue = function(v) EDR_SetField("speedText", "enabled", v); EDR_Redraw() end },
            { type = "dropdown", text = "Text Align",
              values = justifyValues, order = justifyOrder,
              getValue = function() return (EDR_Cfg("speedText") or {}).justify or "CENTER" end,
              setValue = function(v) EDR_SetField("speedText", "justify", v); EDR_Redraw() end }
        )
        do
        EllesmereUI.BuildInlineCog(speedTextRow._rightRegion, {
            title = "Speed Text Position",
            rows = {
                { type = "slider", label = "Size",     min = 6,    max = 32,  step = 1,
                  get = function() return (EDR_Cfg("speedText") or {}).size    or 12 end,
                  set = function(v) EDR_SetField("speedText", "size",    v); EDR_Redraw() end },
                { type = "slider", label = "Offset X", min = -200, max = 200, step = 1,
                  get = function() return (EDR_Cfg("speedText") or {}).offsetX or 0  end,
                  set = function(v) EDR_SetField("speedText", "offsetX", v); EDR_Redraw() end },
                { type = "slider", label = "Offset Y", min = -200, max = 200, step = 1,
                  get = function() return (EDR_Cfg("speedText") or {}).offsetY or 0  end,
                  set = function(v) EDR_SetField("speedText", "offsetY", v); EDR_Redraw() end },
            },
        })
        end
        y = y - h
        _, h = W:Spacer(parent, y, 20); y = y - h
        end -- Show Speed Bar
        end   -- close Dragon Riding hidden-while-disabled gate

        -- The wrapper is SetAllPoints-anchored, so SetHeight on it is inert;
        -- return the measured height so the scroll range is correct.
        return math.abs(y)
    end

    -- WoW Forever has no skyriding: the Dragon Riding tab is not registered there
    -- (its resident file returns at load, so the page would have no DB to read).
    -- Moving windows is a banner on Window Skins that opens Quality of Life's
    -- Shifter, not a tab of its own.
    local pages = EllesmereUI.IS_FOREVER and { PAGE_WINDOWSKINS, PAGE_TOOLTIPS, PAGE_CHATBUBBLES }
        or { PAGE_WINDOWSKINS, PAGE_TOOLTIPS, PAGE_CHATBUBBLES, PAGE_DRAGONRIDING }
    if FRIENDS_ONLY then pages = { PAGE_WINDOWSKINS } end
    -- Panel shown, or unfolded from its mini window (no page callback runs then): a shown
    -- sample catches up on writes it skipped while hidden (Unlock Mode, other pages). Each
    -- repaint checks that its own sample is the one on screen.
    local function CatchUpPreviews()
        TooltipPreviewRepaint()
        PopupPreviewRepaint()
        if ns.EDR_RepaintSample then ns.EDR_RepaintSample() end
    end
    if not FRIENDS_ONLY then
        EllesmereUI:RegisterOnShow(CatchUpPreviews)
        EllesmereUI:RegisterOnCollapse(function(on)
            if not on then CatchUpPreviews() end
        end)
    end
    EllesmereUI:RegisterModule("EllesmereUIBlizzardSkin", {
        title       = FRIENDS_ONLY and "Friends List" or "Blizzard Skins+",
        description = FRIENDS_ONLY and "A clean, modern friends list with class icons, class colors and region icons."
            or EllesmereUI.IS_FOREVER and "Themed Blizzard frames: window skins, tooltips, menus, popups, chat bubbles."
            or "Themed Blizzard frames: window skins, tooltips, menus, popups, chat bubbles, Dragon Riding HUD.",
        searchTerms = FRIENDS_ONLY and "friends list battle.net social window tiles class icons region auto accept invites border background"
            or "blizzard skin friends list battle.net social character sheet tooltip menu popup dragon riding skyriding window skins lfg group finder premade queue pause game menu great vault inspect collections mounts pets toys spellbook talents adventure guide encounter journal professions guild communities calendar achievements mail catalyst gem socket item upgrade upgrades crest loot window loot toast you received popup micro menu modern delves companion brann loot roll need greed pass disenchant loot rolls pending rolls group invite invited to a group role chat bubbles bubble speech balloon",
        pages       = pages,
        buildPage   = function(pageName, parent, yOffset)
            if pageName == PAGE_WINDOWSKINS then
                return BuildWindowSkinsPage(pageName, parent, yOffset)
            end
            if pageName == PAGE_TOOLTIPS then
                return BuildTooltipsPage(pageName, parent, yOffset)
            end
            if pageName == PAGE_CHATBUBBLES then
                return BuildChatBubblesPage(pageName, parent, yOffset)
            end
            if pageName == PAGE_DRAGONRIDING then
                return BuildDragonRidingPage(pageName, parent, yOffset)
            end
        end,
        -- The Tooltips, Chat Bubbles and Skyriding previews live in the content header; a
        -- cached page whose header was dropped rebuilds with it.
        getHeaderBuilder = function(pageName)
            if pageName == PAGE_TOOLTIPS then return TooltipHeaderBuilder end
            if pageName == PAGE_CHATBUBBLES then return ChatBubblesHeaderBuilder end
            if pageName == PAGE_DRAGONRIDING and EDR_Cfg("enabled") == true then
                return SkyridingHeaderBuilder
            end
        end,
        -- A kept page shown again: its preview paints again (the Fonts and Textures pages,
        -- Unlock Mode and a profile switch write its keys from elsewhere).
        onPageCacheRestore = function(pageName)
            -- The Shifter was switched on or off since the kept Window Skins page was
            -- built: build it again, a frame later (the Unit Frames tabs' rule), so its
            -- banner comes or goes.
            if pageName == PAGE_WINDOWSKINS and ns.WS_ShifterBannerWanted() ~= ns.WS_ShifterBannerBuilt then
                C_Timer.After(0, function()
                    if EllesmereUI:GetActiveModule() == "EllesmereUIBlizzardSkin"
                        and EllesmereUI:GetActivePage() == PAGE_WINDOWSKINS
                        and ns.WS_ShifterBannerWanted() ~= ns.WS_ShifterBannerBuilt then
                        EllesmereUI:RefreshPage(true)
                    end
                end)
            end
            if pageName == PAGE_TOOLTIPS then TooltipPreviewRepaint(); PopupPreviewRepaint() end
            if pageName == PAGE_DRAGONRIDING and ns.EDR_RepaintSample then ns.EDR_RepaintSample() end
        end,
        resetScope = "account",
        resetDisclaimer = not FRIENDS_ONLY and (EllesmereUI.IS_FOREVER and "Chat Bubbles, the tooltip's Unlock Mode position and the Disable Window Skins switch are reset only in your current profile. All other settings are shared by every profile and are reset for all of them."
            or "Skyriding, Chat Bubbles, the tooltip's Unlock Mode position and the Disable Window Skins switch are reset only in your current profile. All other settings are shared by every profile and are reset for all of them.") or nil,
        -- Detailed Tooltips in a standalone build, which leaves the CVar alone until a
        -- pick: a value set here goes back to the game's default (the suite sets it at login).
        resetGame = EllesmereUI._IS_STANDALONE and function()
            if EllesmereUI.CVarLastSet("UberTooltips", "EllesmereUIBlizzardSkin") == GetCVar("UberTooltips") then
                EllesmereUI.ResetCVar("UberTooltips", "EllesmereUIBlizzardSkin")
            end
        end or nil,
        onReset = function()
            -- Per-profile Skyriding HUD (no DB on WoW Forever).
            if ns.edrDB then ns.edrDB:ResetProfile() end
            -- Per-profile master kill switch: reset re-enables skins for the
            -- ACTIVE profile (other profiles keep their own choice).
            do
                local prof = EllesmereUI.GetActiveProfileData()
                if prof then prof.disableWindowSkins = nil end
                -- Per-profile Chat Bubbles; Refresh hands back any CVars it held.
                if prof then prof.chatBubbles = nil end
                if EllesmereUI.ChatBubbles then EllesmereUI.ChatBubbles.Refresh() end
            end
            if EllesmereUIDB then
                -- NOTE: these account-global keys also travel in profile exports via
                -- BLIZZ_SKIN_GLOBAL_KEYS in EllesmereUI_Profiles.lua (the "Window &
                -- Tooltip Skins" include). A new account-global setting on the Window
                -- Skins or Tooltips, Menus & Popups tab must be added to BOTH lists.
                EllesmereUIDB.thirdPartySkinsOff = nil
                EllesmereUIDB.thirdPartySkinAddons = nil
                EllesmereUIDB.customTooltips = nil
                EllesmereUIDB.reskinPopupsMenus = nil
                EllesmereUIDB.accentReskinElements = nil
                EllesmereUIDB.tooltipPlayerTitles = nil
                EllesmereUIDB.tooltipFontScale = nil
                EllesmereUIDB.tooltipRoundedCorners = nil
                EllesmereUIDB.tooltipMythicScore = nil
                EllesmereUIDB.tooltipAnchorCursor = nil
                EllesmereUIDB.tooltipCursorPosition = nil
                EllesmereUIDB.tooltipCursorOffsetX = nil
                EllesmereUIDB.tooltipCursorOffsetY = nil
                EllesmereUIDB.tooltipFixedPos = nil  -- stale key from the account-global build
                -- Per-profile fixed tooltip position: clearing it re-seeds from
                -- Blizzard's CURRENT Edit Mode spot on the next tooltip show.
                do
                    local prof = EllesmereUI.GetActiveProfileData()
                    if prof then prof.tooltipFixedPos = nil end
                end
                EllesmereUIDB.uberTooltips = nil
                EllesmereUIDB.uberTooltipsManual = nil
                EllesmereUIDB.tooltipHideHealthStrip = nil
                EllesmereUIDB.tooltipHealthStripTexture = nil
                EllesmereUIDB.tooltipHealthStripHeight = nil
                EllesmereUIDB.showItemMaxStacks = nil
                EllesmereUIDB.itemStackModifier = nil
                EllesmereUIDB.tooltipShowGuildRank = nil
                EllesmereUIDB.tooltipShowMount = nil
                EllesmereUIDB.tooltipShowTarget = nil
                EllesmereUIDB.tooltipLevelColor = nil
                EllesmereUIDB.tooltipClassLineColor = nil
                EllesmereUIDB.tooltipFactionColor = nil
                EllesmereUIDB.tooltipGuildmateColor = nil
                EllesmereUIDB.tooltipCompactLevel = nil
                EllesmereUIDB.tooltipAFKTag = nil
                EllesmereUIDB.tooltipShowBuffs = nil
                EllesmereUIDB.tooltipBuffPosition = nil
                EllesmereUIDB.tooltipBuffSize = nil
                EllesmereUIDB.tooltipBuffsPerRow = nil
                EllesmereUIDB.tooltipBuffOffsetX = nil
                EllesmereUIDB.tooltipBuffOffsetY = nil
                if EllesmereUI._applyTooltipBuffs then EllesmereUI._applyTooltipBuffs() end
                EllesmereUIDB.reskinQueuePopup = nil
                EllesmereUIDB.resurrectAcceptGlow = nil
                -- Clear any glow on a currently visible popup (the setting
                -- just went nil = off; hooks stay installed but inert).
                if EllesmereUI._EnsureResurrectGlow then EllesmereUI._EnsureResurrectGlow() end
                EllesmereUIDB.reskinGameMenu = nil
                EllesmereUIDB.popupMenuBackgroundColor=nil
                EllesmereUIDB.popupMenuButtonBackgroundColor=nil
                EllesmereUIDB.popupMenuButtonTextColorMode=nil
                EllesmereUIDB.popupMenuButtonTextColor=nil
                EllesmereUIDB.roundedButtons=nil
                if EllesmereUI._RefreshButtonRounding then EllesmereUI._RefreshButtonRounding() end
                for _,prefix in ipairs({"popupMenu","popupMenuButton","tooltip","lootWindow","lootIcon","timerBars","blizzWin"}) do
                    for _,suffix in ipairs({"BorderTexture","BorderThickness","BorderThicknessPx","BorderColor","BorderColorMode","BorderOpacity","BorderOffsetX","BorderOffsetY","BorderShiftX","BorderShiftY","BorderBehind","BorderGradientEnabled","BorderGradientDir","BorderGradientColor","BorderGradientEndMode","BorderCornerRadius"}) do
                        EllesmereUIDB[prefix..suffix]=nil
                    end
                end
                -- Legacy numeric key the tooltip Border Size still falls back
                -- to when tooltipBorderThickness is unset.
                EllesmereUIDB.tooltipBorderSize = nil
                if EllesmereUI.SyncAuraTooltipSkin then EllesmereUI.SyncAuraTooltipSkin() end
                EllesmereUIDB.reskinGreatVault = nil
                EllesmereUIDB.reskinLFGMenu = nil
                EllesmereUIDB.showQueueTimer = nil
                EllesmereUIDB.queueTimerTextColor = nil
                EllesmereUIDB.queueTimerTextSize = nil
                EllesmereUIDB.queueTimerBarHeight = nil
                EllesmereUIDB.queueTimerTextOffsetY = nil
                EllesmereUIDB.blizzWindowSkinStyles = nil
                EllesmereUIDB.blizzWindowModernBG = nil
                EllesmereUIDB.blizzWindowModernDefault = nil
                EllesmereUIDB.blizzWindowBackground = nil
                EllesmereUIDB.blizzWindowLegacyBackgrounds = nil
                EllesmereUIDB.blizzWinBorderSizes = nil
                EllesmereUIDB.blizzWinAccentBar = nil
                EllesmereUIDB.blizzWinBarFill = nil
                EllesmereUIDB.blizzWinLinks = nil
                EllesmereUIDB.blizzWinCornerRadius = nil
                EllesmereUIDB.reskinCollections = nil
                EllesmereUIDB.reskinPlayerSpells = nil
                EllesmereUIDB.reskinAdventureGuide = nil
                EllesmereUIDB.reskinProfessionsBook = nil
                EllesmereUIDB.reskinGuild = nil
                EllesmereUIDB.reskinCalendar = nil
                EllesmereUIDB.reskinAchievements = nil
                EllesmereUIDB.reskinMail = nil
                EllesmereUIDB.reskinCatalyst = nil
                EllesmereUIDB.reskinSocket = nil
                EllesmereUIDB.reskinItemUpgrade = nil
                EllesmereUIDB.reskinLoot = nil
                EllesmereUIDB.lootIconBorder = nil
                EllesmereUIDB.lootWindowBorderQualityColor = nil
                if EllesmereUI.IS_FOREVER then
                    EllesmereUIDB.foreverLootGlobalBorder = nil
                    EllesmereUIDB.foreverLootQualityBorder = nil
                    EllesmereUIDB.foreverLootQualityLabel = nil
                end
                EllesmereUIDB.reskinLootToast = nil
                EllesmereUIDB.reskinBNetToast = nil
                EllesmereUIDB.lootToastQualityStrip = nil
                EllesmereUIDB.lootToastQualityStripMoney = nil
                EllesmereUIDB.lootToastScale = nil
                EllesmereUIDB.reskinLootRoll = nil
                EllesmereUIDB.reskinLootHistory = nil
                EllesmereUIDB.reskinGroupInvite = nil
                EllesmereUIDB.reskinReadyCheck = nil
                EllesmereUIDB.reskinMicroMenu = nil
                EllesmereUIDB.reskinBagBar = nil
                EllesmereUIDB.reskinLegacySystem = nil
                EllesmereUIDB.reskinHousing = nil
                EllesmereUIDB.reskinProfessions = nil
                EllesmereUIDB.reskinWorldMap = nil
                EllesmereUIDB.reskinDressUp = nil
                EllesmereUIDB.reskinTransmog = nil
                EllesmereUIDB.reskinMerchant = nil
                EllesmereUIDB.reskinAuctionHouse = nil
                EllesmereUIDB.reskinMacros = nil
                EllesmereUIDB.reskinSettings = nil
                EllesmereUIDB.reskinAddonList = nil
                EllesmereUIDB.reskinCraftOrders = nil
                EllesmereUIDB.reskinTrainer = nil
                EllesmereUIDB.reskinStable = nil
                EllesmereUIDB.reskinKeyring = nil
                EllesmereUIDB.reskinShardTransfer = nil
                EllesmereUIDB.reskinGossip = nil
                EllesmereUIDB.reskinItemText = nil
                EllesmereUIDB.reskinFlightMap = nil
                EllesmereUIDB.reskinQuest = nil
                EllesmereUIDB.gossipQuestTextScale = nil
                EllesmereUIDB.questBlizzardStyling = nil
                EllesmereUIDB.mapQuestLogBlizzardStyling = nil
                EllesmereUIDB.reskinInspectRecipe = nil
                EllesmereUIDB.reskinDelves = nil
                EllesmereUIDB.reskinSocialUI = nil
                EllesmereUIDB.reskinQueueStatus = nil
                EllesmereUIDB.reskinDelvePicker = nil
                EllesmereUIDB.reskinPlayerChoice = nil
                EllesmereUIDB.reskinTrade = nil
                EllesmereUIDB.reskinFlagCarriers = nil
                EllesmereUIDB.reskinPVPScoreboard = nil
                EllesmereUIDB.reskinVehicleLeaveButton = nil
                EllesmereUIDB.reskinQueueButton = nil
                EllesmereUIDB.queueButtonSize = nil
                EllesmereUIDB.queueButtonIconSize = nil
                EllesmereUIDB.queueButtonBorderSize = nil
                EllesmereUIDB.queueButtonCornerRadius = nil
                EllesmereUIDB.queueButtonPulse = nil
                EllesmereUIDB.queueButtonBgColor = nil
                EllesmereUIDB.queueButtonBorderColor = nil
                EllesmereUIDB.windowSkinsStockSeeded = nil
                EllesmereUIDB.windowSkinStyleSlots = nil
                EllesmereUIDB.reskinWidgetBars = nil
                EllesmereUIDB.widgetBarMinSize = nil
                EllesmereUIDB.reskinExtraActionButton = nil
                EllesmereUIDB.reskinTimerBars = nil
                EllesmereUIDB.reskinLossOfControl = nil
                EllesmereUIDB.locHideBg = nil
                EllesmereUIDB.locHideGlow = nil
                EllesmereUIDB.locCleanIcon = nil
                EllesmereUIDB.locHideSwipe = nil
                EllesmereUIDB.locHideSeconds = nil
                EllesmereUIDB.locTextSize = nil
                EllesmereUIDB.locTextColor = nil
                EllesmereUIDB.locTimerSize = nil
                EllesmereUIDB.locTimerColor = nil
                EllesmereUIDB.locShowTimer = nil
                EllesmereUIDB.locCustomLayout = nil
                EllesmereUIDB.locShowText = nil
                EllesmereUIDB.locCroppedIcon = nil
                EllesmereUIDB.locCropAmount = nil
                EllesmereUIDB.locIconBorderSize = nil
                EllesmereUIDB.locIconBorderColor = nil
                EllesmereUIDB.locIconCornerRadius = nil
                EllesmereUIDB.locTimerAnchor = nil
                EllesmereUIDB.locTimerX = nil
                EllesmereUIDB.locTimerY = nil
                EllesmereUIDB.locTextAnchor = nil
                EllesmereUIDB.locTextX = nil
                EllesmereUIDB.locTextY = nil
                EllesmereUIDB.locTimerOutline = nil
                EllesmereUIDB.locTextOutline = nil
                EllesmereUIDB.timerBarsTexture = nil
                EllesmereUIDB.timerBarsFillMode = nil
                EllesmereUIDB.timerBarsFillColor = nil
                EllesmereUIDB.timerBarsFillOpacity = nil
                EllesmereUIDB.timerBarsBgColor = nil
                EllesmereUIDB.timerBarsBgGradientEnabled = nil
                EllesmereUIDB.timerBarsBgGradientDir = nil
                EllesmereUIDB.timerBarsBgGradientColor = nil
                EllesmereUIDB.timerBarsBgOpacity = nil
                EllesmereUIDB.timerBarsTypeColors = nil
                EllesmereUIDB.timerBarsBreathColor = nil
                EllesmereUIDB.timerBarsFatigueColor = nil
                EllesmereUIDB.timerBarsFeignColor = nil
                EllesmereUIDB.timerBarsShowText = nil
                EllesmereUIDB.timerBarsTextSize = nil
                EllesmereUIDB.timerBarsTextColor = nil
                EllesmereUIDB.timerBarsTextX = nil
                EllesmereUIDB.timerBarsTextY = nil
                EllesmereUIDB.timerBarsWidth = nil
                EllesmereUIDB.timerBarsHeight = nil
                EllesmereUIDB.timerBarsCornerRadius = nil
                EllesmereUIDB.timerBarsCornerMask = nil
                EllesmereUIDB.lfgRememberRoles = nil
                EllesmereUIDB.lfgSavedRoles = nil
                EllesmereUIDB.showMythicRating = nil
                EllesmereUIDB.showPvpItemLevel = nil
                EllesmereUIDB.charSheetSeasonPanel = nil
                EllesmereUIDB.charSheetSeasonVault = nil
                EllesmereUIDB.charSheetHideSlotFlyoutArrows = nil
                EllesmereUIDB.flyoutItemLevels = nil
                EllesmereUIDB.flyoutItemStats = nil
                EllesmereUIDB.charSheetItemStats = nil
                EllesmereUIDB.flyoutItemStatsTertiary = nil
                EllesmereUIDB.charSheetItemStatsTertiary = nil
                EllesmereUIDB.charSheetSocketPanelStats = nil
                EllesmereUIDB.showCharSheetDurability = nil
                EllesmereUIDB.charSheetDurabilityLocation = nil
                EllesmereUIDB.charSheetDurabilityShowLabel = nil
                EllesmereUIDB.showSecondaryRaw = nil
                EllesmereUIDB.showSecondaryBoth = nil
                EllesmereUIDB.showTertiaryRaw = nil
                EllesmereUIDB.showTertiaryBoth = nil
                EllesmereUIDB.showAdjustedStats = nil
                EllesmereUIDB.showManaStat = nil
                EllesmereUIDB.highlightSecondaryItems = nil
                EllesmereUIDB.highlightTertiaryItems = nil
                EllesmereUIDB.statCategoryColors = nil
                EllesmereUIDB.statSectionsOrder = nil
                EllesmereUIDB.showStatCategory_Attributes = nil
                EllesmereUIDB.showStatCategory_SecondaryStats = nil
                EllesmereUIDB.showStatCategory_Tertiary = nil
                EllesmereUIDB.showStatCategory_Attack = nil
                EllesmereUIDB.showStatCategory_Defense = nil
                EllesmereUIDB.showStatCategory_Crests = nil
                EllesmereUIDB.showStatCategory_PvP = nil
                EllesmereUIDB.showCrest_Myth = nil
                EllesmereUIDB.showCrest_Hero = nil
                EllesmereUIDB.showCrest_Champion = nil
                EllesmereUIDB.showCrest_Veteran = nil
                EllesmereUIDB.showCrest_Adventurer = nil
                EllesmereUIDB.charSheetCollapsedSections = nil
                EllesmereUIDB.charSheetBlizzColors = nil
                EllesmereUIDB.inspectEnchantNames = nil
                EllesmereUIDB.inspectEnchantSize = nil
                EllesmereUIDB.charSheetItemLevelPos = nil
                EllesmereUIDB.inspectItemLevelPos = nil
                EllesmereUIDB.charSheetShowItemStats = nil
                EllesmereUIDB.inspectShowItemStats = nil
                EllesmereUIDB.charSheetShowAvgIlvl = nil
                EllesmereUIDB.inspectShowAvgIlvl = nil
                -- The rest of what the export bundle carries for these two tabs
                -- (BLIZZ_SKIN_GLOBAL_KEYS): card and tooltip settings, defaults too.
                for _, k in ipairs({
                    "themedCharacterSheet", "themedInspectSheet", "statCategoryUseColor",
                    "showItemLevel", "showUpgradeTrack", "showGems", "showEnchants",
                    "charSheetSocketPanel", "charSheetIconZoom", "charSheetEnchantNames",
                    "charSheetEnchantSize", "charSheetForeverTabs", "inspectShowEnchants", "inspectShowItemLevel",
                    "inspectShowUpgradeTrack", "merchantShowAsList", "merchantListRowHeight", "merchantListSort",
                    "merchantShowItemLevel", "merchantBulkBuy", "merchantExpand", "merchantCols", "merchantRows",
                    "merchantMarkOwned", "merchantHideKnown", "professionTabs", "professionUnlearnedSort", "professionTitleTabs",
                    "professionRowIcons", "professionRowChance",
                    "tooltipItemLevel", "tooltipItemLevelItems", "tooltipItemLevelItemsModifier",
                    "tooltipItemLevelItemsColor", "tooltipItemLevelItemsCompare",
                    "tooltipItemLevelItemsBags", "tooltipItemLevelItemsPosition", "tooltipShowMode",
                    "tooltipShowModifier", "tooltipGrowthDirection", "tooltipBgColor",
                    "tooltipBgOpacity", "showSpellID", "spellIDModifier", "showIconID",
                    "showItemID", "friendsListCard",
                    "mailAltList", "mailAltListMax", "mailAltListMinLevel", "mailAltListSort",
                    "mailAltListTab",
                }) do EllesmereUIDB[k] = nil end
                -- Shown Characters (the roster itself is recorded data, not a setting)
                EllesmereUI.ClearCharField("mailAltHidden")
                EllesmereUIDB.characterFramePos = nil
                EllesmereUIDB.friendsFramePos = nil
            end
            ns.WSkin.RefreshStyles()
            ns.WSkin.RefreshBorders()
            ns.WSkin.RefreshLooks()
            if EllesmereUI._applyTooltipCursorAnchor then EllesmereUI._applyTooltipCursorAnchor() end
            if EllesmereUI._applyTooltipFixedAnchor then EllesmereUI._applyTooltipFixedAnchor() end
            if EllesmereUI._applyTooltipHealthStrip then EllesmereUI._applyTooltipHealthStrip() end
            if EllesmereUI._applyTooltipHealthStripStyle then EllesmereUI._applyTooltipHealthStripStyle() end
            if EllesmereUI._refreshCharSheetSocketPanel then EllesmereUI._refreshCharSheetSocketPanel() end
            if EllesmereUI._refreshCharSheetSlotFlyoutArrows then EllesmereUI._refreshCharSheetSlotFlyoutArrows() end
            if EllesmereUI._refreshStatFormats then EllesmereUI._refreshStatFormats() end
            if EllesmereUI._refreshCharSheetSlotLabels then EllesmereUI._refreshCharSheetSlotLabels() end
            if EllesmereUI._refreshInspectSlotLabels then EllesmereUI._refreshInspectSlotLabels() end
            -- The Friends List card (auto-accept and the tiles)
            ns.FriendsCardRefresh()
            -- The Mail card's Alt List (retail)
            if ns.MailAlts then ns.MailAlts.Refresh() end
        end,
    })

    -- Deep links (What's New, search) into the Window Skins page target rows
    -- that only exist while a card is expanded. Pre-hook: expand every card and
    -- drop the page cache so the nav's SelectPage cold-builds with all rows
    -- present before it resolves the section/highlight. An undo jump opens
    -- only the card its row sits in (_undoJump = that card's key) and keeps
    -- the other cards as they are.
    local origNav = EllesmereUI.NavigateToElementSettings
    if origNav then
        function EllesmereUI:NavigateToElementSettings(moduleName, pageName, sectionName, preSelectFn, highlightText)
            -- The original refuses in combat: no page state changes then.
            if InCombatLockdown() then
                return origNav(self, moduleName, pageName, sectionName, preSelectFn, highlightText)
            end
            local jump = EllesmereUI._undoJump
            if moduleName == "EllesmereUIBlizzardSkin" and pageName == PAGE_WINDOWSKINS
               and (sectionName or highlightText) and jump ~= true then
                local changed = false
                for _, win in ipairs(WINDOWS) do
                    if not _wsExpanded[win.key] and (not jump or jump == win.key) then
                        _wsExpanded[win.key] = true
                        changed = true
                    end
                    -- The card's rows sit in its own section (its header), not
                    -- in the page section the step names: the jump lands there.
                    if jump and jump == win.key and win._sectionName then
                        sectionName = win._sectionName
                    end
                end
                if changed and EllesmereUI.InvalidatePageCache then
                    EllesmereUI:InvalidatePageCache()
                end
            end
            return origNav(self, moduleName, pageName, sectionName, preSelectFn, highlightText)
        end
    end

    -- /efr: the Friends List card, opened on the page.
    SLASH_EFR1 = "/efr"
    SlashCmdList.EFR = function()
        if InCombatLockdown() then return end
        for _, win in ipairs(WINDOWS) do
            if win.key == "socialui" then
                local section = win.title .. " " .. win.desc
                for _, label in ipairs(win.searchText) do section = section .. " " .. label end
                EllesmereUI:NavigateToElementSettings("EllesmereUIBlizzardSkin", PAGE_WINDOWSKINS, section)
                return
            end
        end
    end

    SLASH_EBSK1 = "/ebsk"
    SlashCmdList.EBSK = function()
        if InCombatLockdown and InCombatLockdown() then return end
        EllesmereUI:ShowModule("EllesmereUIBlizzardSkin")
    end
end)
-- LoadOnDemand: this addon loads after PLAYER_LOGIN, so the event above will never fire; run the init now.
if IsLoggedIn() then initFrame:GetScript("OnEvent")(initFrame) end
