if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ResourceBars_Options\HealthSection_Options.lua
--  Resource Bars options: HEALTH BAR section builder. Definitions only; the shared
--  helpers come from ns._ERB_OptEnv (filled by EUI_ResourceBars_Options.lua).
-------------------------------------------------------------------------------
local ns = EllesmereUI._ModuleNS["EllesmereUIResourceBars"]
if not ns then return end  -- module disabled: no options page
-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host are reset and dressed again by the next build instead of made anew;
-- elsewhere this is CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

-- Whether two bars of one Border Style agree on its offsets and shifts. A value
-- saved at the default its slider shows counts as unset, and Solid draws none.
local BORDER_OFFSET_KEYS = { "borderTextureOffset", "borderTextureOffsetY", "borderTextureShiftX", "borderTextureShiftY" }
local function Unset() end
-- The shift drawn while none is saved, as its slider shows it (whole units):
-- the style's default (i: 3 = X, 4 = Y), scaled to an exact Border Size as
-- ApplyBorderStyle scales it. Every bar's Border Options cog reads it.
function ns.ERB_BorderShiftDefault(c, i)
    local tex, size = c.borderTexture or "solid", c.borderSize or 1
    local def = select(i, EllesmereUI.GetBorderDefaults("resourcebars", tex, size))
    local px = EllesmereUI.BorderPx(c.borderSizePx, size, tex)
    if not px then return def end
    local PP, EM = EllesmereUI.PP, EllesmereUI.BORDER_EDGE_MAP
    return math.floor(PP.Snap(def * (px * PP.mult) / (EM[size] or EM[1])) + 0.5)
end
local function OwnBorderOffset(c, i)
    local v = c[BORDER_OFFSET_KEYS[i]]
    if not v then return nil end
    local tex, size = c.borderTexture or "solid", c.borderSize or 1
    local def
    if i > 2 then
        def = ns.ERB_BorderShiftDefault(c, i)
    else
        local function step() return size end
        def = select(i, EllesmereUI.BorderOffsetRowCfgs({
            addonKey = "resourcebars",
            getTex = function() return tex end,
            getStep = step, getSizeKey = step,
            getPx = function() return c.borderSizePx end,
            getX = Unset, getY = Unset,
        })).getValue()
    end
    if v == def then return nil end
    return v
end
function ns.ERB_SameBorderOffsets(a, b)
    local tex = a.borderTexture or "solid"
    if tex == "solid" or tex == "" then return true end
    for i = 1, #BORDER_OFFSET_KEYS do
        local k = BORDER_OFFSET_KEYS[i]
        if a[k] ~= b[k] and OwnBorderOffset(a, i) ~= OwnBorderOffset(b, i) then return false end
    end
    return true
end

-- Shared, context-aware HEALTH section builder. ctx.cfg() -> health config table
-- (DB().health). Returns the y after the rendered rows. ctx.advanced is always
-- false: the Advanced per-spec page was retired.
function ns.ERB_BuildHealthSection(parent, y, ctx)
    local env = ns._ERB_OptEnv
    local DB, PP, Refresh, SmoothRefresh = env.DB, env.PP, env.Refresh, env.SmoothRefresh
    local RefreshHealth, RebuildHealth, AddFormBarBtn, AddFormTextBtn = env.RefreshHealth, env.RebuildHealth, env.AddFormBarBtn, env.AddFormTextBtn
    local BuildHashCog, BuildThresholdSettingsButton = env.BuildHashCog, env.BuildThresholdSettingsButton
    local W = EllesmereUI.Widgets
    local _, h
    local function cfg() return ctx.cfg() end
    local function healthOff() local c = cfg(); return not (c and c.enabled) end

    local hdr
    hdr, h = W:SectionHeader(parent, "HEALTH BAR", y);  y = y - h
    -- Move in Unlock Mode on the title; handed back so the page's preview eye sits after it.
    -- A bar on the cursor has no mover.
    local unlockJump = EllesmereUI.BuildSectionUnlockJump(hdr, { key = "ERB_Health",
        disabled = function() return healthOff() or cfg().anchorTo == "mouse" end,
        disabledTooltip = function() return healthOff() and "Health Bar" or "Anchor to Cursor" end,
        requireState = function() return healthOff() and "enabled" or "disabled" end })
    local _hdrBotY = y  -- the header's bottom; the style note can sit between it and the content
    y = EllesmereUI.BlizzStyle.Note(parent, y, "resourcebars")

    local _advTop = y  -- content top; also used by the Simple override overlay
    -- Row 1: Show Health Bar | Orientation
    local healthEnableRow
    healthEnableRow, h = W:DualRow(parent, y,
        { type = "toggle", text = "Show Health Bar",
          getValue = function() local c = cfg(); return c and c.enabled end,
          -- Rows below Row 1 are hidden while off, so the flip must force the full rebuild
          setValue = EllesmereUI.DependentSetValue(
              function() local c = cfg(); return c and c.enabled end,
              function(v)
                  local c = cfg(); if not c then return end
                  c.enabled = v; RebuildHealth()
                  EllesmereUI:RefreshPage()
              end) },
        { type = "dropdown", text = "Orientation",
          disabled = healthOff,
          disabledTooltip = "Health Bar",
          values = { HORIZONTAL = "Horizontal", VERTICAL_UP = "Vertical Up", VERTICAL_DOWN = "Vertical Down" },
          order = { "HORIZONTAL", "VERTICAL_UP", "VERTICAL_DOWN" },
          getValue = function()
              local c = cfg(); local p = DB()
              return (c and c.orientation) or (p and p.general.orientation) or "HORIZONTAL"
          end,
          setValue = function(v)
              local c = cfg(); if not c then return end
              c.orientation = v; Refresh()
          end }
    );  y = y - h
    if EllesmereUI._comparePrebuild or not EllesmereUI._prebuilding then
    AddFormBarBtn(healthEnableRow._leftRegion, cfg, RebuildHealth)
    end

    -- Texture lists for the health overlays (EUI_ResourceBars_HealthIndicators.lua): the shared
    -- absorb styles (copied: the SharedMedia tail is appended into the copies) then the
    -- SharedMedia bar textures. The absorb rows keep None (their off switch); the max health
    -- reduction has its own toggle, so its list drops it.
    local hiNames = CopyTable(EllesmereUI.ABSORB_STYLE_NAMES)
    local hiOrder = CopyTable(EllesmereUI.ABSORB_STYLE_ORDER)
    local hiHealOrder = CopyTable(EllesmereUI.HEAL_ABSORB_STYLE_ORDER)
    local hiLossOrder = {}
    for _, k in ipairs(hiOrder) do
        if k ~= "none" then hiLossOrder[#hiLossOrder + 1] = k end
    end
    do
        local smNames, smSep = _G._ERB_BarTextureNames or {}, false
        for _, k in ipairs(_G._ERB_BarTextureOrder or {}) do
            if type(k) == "string" and k:find("^sm:") then
                if not smSep then
                    smSep = true
                    hiOrder[#hiOrder + 1] = "---"
                    hiHealOrder[#hiHealOrder + 1] = "---"
                    hiLossOrder[#hiLossOrder + 1] = "---"
                end
                hiNames[k] = smNames[k] or k
                hiOrder[#hiOrder + 1] = k
                hiHealOrder[#hiHealOrder + 1] = k
                hiLossOrder[#hiLossOrder + 1] = k
            end
        end
    end
    -- Preview swatch behind each menu row, resolved exactly like the overlay.
    hiNames._menuOpts = { itemHeight = 28, background = function(k)
        if k and k ~= "---" and k ~= "none" then return ns.HealthIndicatorTex(k) end
    end }

    -- Max health reduction overlay, off by default: its texture and color are listed while it is on.
    do
        local k = ns.HEALTH_INDICATORS[3]
        local function lossOff() local c = cfg(); return not (c and c[k.show] == true) end
        EllesmereUI.BuildInlineCog(healthEnableRow._leftRegion, {
            title = "Max Health Reduction",
            disabled = healthOff,
            disabledTooltip = "Health Bar",
            rows = {
                { type = "toggle", label = "Show Reduction",
                  get = function() local c = cfg(); return c and c[k.show] == true end,
                  set = function(v)
                      local c = cfg(); if not c then return end
                      c[k.show] = v or nil; RefreshHealth()
                  end },
                { type = "dropdown", label = "Texture", hidden = lossOff,
                  values = hiNames, order = hiLossOrder,
                  get = function() local c = cfg(); return c and c[k.style] or "striped" end,
                  set = function(v)
                      local c = cfg(); if not c then return end
                      c[k.style] = v; RefreshHealth()
                  end },
                { type = "colorpicker", label = "Color", hasAlpha = true, hidden = lossOff,
                  get = function()
                      local c = cfg(); local col = c and c[k.color]
                      if col then return col.r or k.r, col.g or k.g, col.b or k.b, col.a or k.a end
                      return k.r, k.g, k.b, k.a
                  end,
                  set = function(r, g, b, a)
                      local c = cfg(); if not c then return end
                      EllesmereUI._PickerKeys(c, nil, k.color)
                      c[k.color] = { r = r, g = g, b = b, a = a }; RefreshHealth()
                  end },
            },
        })
    end

    -- Per-spec health enables live in Spec Overrides: "Show Health Bar" is captured while editing as a group.

    -- Everything below Row 1 is hidden entirely while the bar is off.
    if not healthOff() then
    -- Absorb Style | Absorb Opacity, then Heal Absorb Style | Heal Absorb Opacity: None turns
    -- the overlay off, the inline swatch sets its color and the slider its opacity.
    for _, def in ipairs({
        { k = ns.HEALTH_INDICATORS[1], styleText = "Absorb Style", opacityText = "Absorb Opacity", order = hiOrder },
        { k = ns.HEALTH_INDICATORS[2], styleText = "Heal Absorb Style", opacityText = "Heal Absorb Opacity", order = hiHealOrder },
    }) do
        local k, styleText = def.k, def.styleText
        local function styleOf() local c = cfg(); return c and c[k.style] or "none" end
        local function styleOff() return styleOf() == "none" end
        local absorbRow
        absorbRow, h = W:DualRow(parent, y,
            { type = "dropdown", text = styleText, values = hiNames, order = def.order,
              getValue = styleOf,
              setValue = function(v)
                  local c = cfg(); if not c then return end
                  c[k.style] = (v ~= "none") and v or nil; RefreshHealth()
                  EllesmereUI:RefreshPage()
              end },
            { type = "slider", text = def.opacityText, min = 5, max = 100, step = 1,
              disabled = styleOff,
              disabledTooltip = styleText,
              getValue = function() local c = cfg(); return c and c[k.opacity] or k.opacityDef end,
              setValue = function(v)
                  local c = cfg(); if not c then return end
                  c[k.opacity] = v; RefreshHealth()
              end }
        );  y = y - h
        local rgn = absorbRow._leftRegion
        do
            local isHeal = k.key == "healAbsorb"
            local edgeKey = isHeal and "healAbsorbEdgeMode" or "absorbEdgeMode"
            local edgeDefault = isHeal and "overlay" or "overlayReverse"
            local edgeLabels = { overlay = "Overlay" }
            if not isHeal then
                edgeLabels.overlayReverse = "Overlay Reverse"
                edgeLabels.overlayReverseFull = "Overlay Reverse (Full)"
            end
            local lastVertical
            local function isVertical()
                local c, p = cfg(), DB()
                local ori = (c and c.orientation) or (p and p.general.orientation) or "HORIZONTAL"
                return ori == "VERTICAL_UP" or ori == "VERTICAL_DOWN"
            end
            local function syncLabels()
                local vertical = isVertical()
                if lastVertical == vertical then return false end
                lastVertical = vertical
                edgeLabels.right = vertical and "From Top Edge" or "From Right Edge"
                edgeLabels.left = vertical and "From Bottom Edge" or "From Left Edge"
                return true
            end
            local function get(key, fallback)
                local c = cfg()
                if c and c[key] ~= nil then return c[key] end
                return fallback
            end
            local function set(key, value)
                local c = cfg(); if not c then return end
                c[key] = value; RefreshHealth()
            end
            local function glowUnavailable()
                return styleOff() or isVertical() or get("absorbEdgeMode", "overlayReverse") == "left"
            end
            syncLabels()
            local rows = {
                    { type = "dropdown", label = "Placement", values = edgeLabels, ddWidth = 190,
                      order = isHeal and { "overlay", "right", "left" }
                          or { "overlay", "overlayReverse", "overlayReverseFull", "right", "left" },
                      disabled = isHeal and styleOff or nil,
                      disabledTooltip = styleText,
                      get = function() syncLabels(); return get(edgeKey, edgeDefault) end,
                      set = function(v) set(edgeKey, v) end },
            }
            if isHeal then
                rows[2] = { type = "slider", label = "Backing Opacity", min = 0, max = 100, step = 1,
                    disabled = styleOff, disabledTooltip = styleText,
                    get = function() return get("healAbsorbBgOpacity", 0) end,
                    set = function(v) set("healAbsorbBgOpacity", v) end }
            else
                rows[2] = { type = "dropdown", label = "Show Overshield",
                      tooltip = "Overshield is the part of an absorb beyond your missing health.",
                      values = { never = "Never", always = "Always", fromleft = "From Left" },
                      order = { "never", "always", "fromleft" },
                      itemDisabled = function(v)
                          return v == "fromleft" and get("absorbEdgeMode", "overlayReverse") ~= "overlay"
                      end,
                      get = function() return get("overshieldMode", "always") end,
                      set = function(v) set("overshieldMode", v) end }
                rows[3] = { type = "toggle", label = "Blizzard Glow Line",
                      disabled = glowUnavailable,
                      disabledTooltip = function()
                          if styleOff() then return "The glow line is not shown with Absorb Style None" end
                          return "The glow line is not shown on a vertical fill or with the From Left Edge placement"
                      end,
                      rawTooltip = true,
                      get = function() return get("absorbGlowLine", false) == true end,
                      set = function(v) set("absorbGlowLine", v) end }
                rows[4] = { type = "dropdown", label = "Glow Line Texture",
                      values = { blizzard = "Blizzard", pixelsGlow = "Pixels Glow Line", pixelsOvershield = "Pixels Overshield Line" },
                      order = { "blizzard", "pixelsGlow", "pixelsOvershield" },
                      disabled = function() return glowUnavailable() or get("absorbGlowLine", false) ~= true end,
                      disabledTooltip = "Blizzard Glow Line",
                      get = function() return get("absorbGlowLineTexture", "blizzard") end,
                      set = function(v) set("absorbGlowLineTexture", v) end }
            end
            local _, cogShow = EllesmereUI.BuildInlineCog(rgn, {
                title = isHeal and "Heal Absorb Rendering" or "Absorb Rendering",
                rows = rows,
            })
            if not EllesmereUI._prebuilding then
                EllesmereUI.RegisterWidgetRefresh(function()
                    if not syncLabels() then return end
                    local popup = cogShow and cogShow._popupFrame
                    if popup then
                        for _, child in ipairs({ popup:GetChildren() }) do
                            if child._invalidateMenu and not EllesmereUI._Pool.IsIdle(child) then child._invalidateMenu() end
                        end
                    end
                end)
            end
        end
        local swatchColorGet = function()
            local c = cfg(); local col = c and c[k.color]
            if col then return col.r or k.r, col.g or k.g, col.b or k.b, 1 end
            return k.r, k.g, k.b, 1
        end
        local swatchColorSet = function(r, g, b)
            local c = cfg(); if not c then return end
            EllesmereUI._PickerKeys(c, nil, k.color)
            c[k.color] = { r = r, g = g, b = b }; RefreshHealth()
        end
        EllesmereUI.PrebuildSwatchCapture(rgn, swatchColorGet, swatchColorSet)
        if not EllesmereUI._prebuilding then
            local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(
                rgn, absorbRow:GetFrameLevel() + 3,
                swatchColorGet,
                swatchColorSet, false, EllesmereUI.INLINE_SWATCH_SIZE)
            swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
            rgn._lastInline = swatch
            EllesmereUI.RegisterWidgetRefresh(function() updateSwatch() end)
            -- Blocked while the style is None, and for the outlined stripes, which carry their own colors.
            local swBlock = CreateFrame("Frame", nil, swatch)
            swBlock:SetAllPoints()
            swBlock:SetFrameLevel(swatch:GetFrameLevel() + 10)
            swBlock:EnableMouse(true)
            swBlock:SetScript("OnEnter", function()
                local tip = styleOff() and EllesmereUI.DisabledTooltip(styleText) or "This style uses its own colors"
                EllesmereUI.ShowWidgetTooltip(swatch, tip)
            end)
            swBlock:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            local function UpdateSwatchDis()
                local st = styleOf()
                local dis = st == "none" or st == "largeOutlinedStripes" or st == "largeOutlinedStripesR"
                swatch:SetAlpha(dis and 0.3 or 1)
                if dis then swBlock:Show() else swBlock:Hide() end
            end
            EllesmereUI.RegisterWidgetRefresh(UpdateSwatchDis)
            UpdateSwatchDis()
        end
    end

    -- Row 2: Height | Width. A MatchGuard (dimension matched to ANOTHER element via
    -- Unlock Mode) is a global relationship and greys the slider in BOTH modes: a
    -- matched dimension cannot be per-spec overridden (only the "apply to all bars"
    -- sync icons below are Simple-only). Orientation-aware: a vertical bar swaps the
    -- drawn axes, so the Height slider controls what the match calls Width.
    local function healthOri()
        local c, p = cfg(), DB()
        return (c and c.orientation) or (p and p.general and p.general.orientation)
    end
    local function guard(propKey)
        return ns.OrientedMatchGuard("ERB_Health", propKey, healthOri, healthOff, "Health Bar")
    end
    local hhDis, hhTip, hhRaw = guard("Height")
    local hwDis, hwTip, hwRaw = guard("Width")
    local healthSizeRow
    healthSizeRow, h = W:DualRow(parent, y,
        { type = "slider", text = "Height",
          min = 1, max = 40, step = 1,
          disabled = hhDis, disabledTooltip = hhTip, rawTooltip = hhRaw,
          getValue = function() local c = cfg(); return c and c.height or 20 end,
          setValue = function(v)
              local c = cfg(); if not c then return end
              c.height = v; SmoothRefresh()
              EllesmereUI:RefreshPage()
          end },
        { type = "slider", text = "Width",
          min = 50, max = 800, step = 1,
          disabled = hwDis, disabledTooltip = hwTip, rawTooltip = hwRaw,
          getValue = function() local c = cfg(); return c and c.width or 220 end,
          setValue = function(v)
              local c = cfg(); if not c then return end
              c.width = v; SmoothRefresh()
              EllesmereUI:RefreshPage()
          end }
    );  y = y - h
    if not ctx.advanced and ctx.syncRows then
        ctx.syncRows.healthHeight = healthSizeRow._leftRegion
        ctx.syncRows.healthWidth  = healthSizeRow._rightRegion
        if not EllesmereUI._prebuilding then
            local rgn = healthSizeRow._leftRegion
            EllesmereUI.BuildSyncIcon({
                region  = rgn,
                tooltip = "Apply Height to all Bars",
                onClick = function()
                    local p = DB(); if not p then return end
                    local v = p.health.height or 20
                    p.secondary.pipHeight = v; p.primary.height = v
                    SmoothRefresh(); EllesmereUI:RefreshPage()
                end,
                isSynced = function()
                    local p = DB(); if not p then return false end
                    local v = p.health.height or 20
                    return (p.secondary.pipHeight or 20) == v and (p.primary.height or 16) == v
                end,
                flashTargets = function() return { ctx.syncRows.healthHeight, ctx.syncRows.classHeight, ctx.syncRows.powerHeight } end,
            })
        end
        if not EllesmereUI._prebuilding then
            local rgn = healthSizeRow._rightRegion
            EllesmereUI.BuildSyncIcon({
                region  = rgn,
                tooltip = "Apply Width to all Bars",
                onClick = function()
                    local p = DB(); if not p then return end
                    local v = p.health.width or 220
                    p.secondary.pipWidth = v
                    p.primary.width = v
                    SmoothRefresh(); EllesmereUI:RefreshPage()
                end,
                isSynced = function()
                    local p = DB(); if not p then return false end
                    local v = p.health.width or 220
                    return (p.primary.width or 220) == v and (p.secondary.pipWidth or 214) == v
                end,
                flashTargets = function() return { ctx.syncRows.healthWidth, ctx.syncRows.classWidth, ctx.syncRows.powerWidth } end,
            })
        end
    end

    -- Health Border Style dropdown + inline offset cog. Style/size/color/cog operate on cfg(); the cross-bar "apply to all" sync icons (+ _syncRows registration) are Simple-only.
    do
        local texValues, texOrder = EllesmereUI.GetBorderTextureDropdown()
        local hpBsRow
        hpBsRow, h = W:DualRow(parent, y,
            EllesmereUI.BlizzStyle.Gate("resourcebars", { type="dropdown", text="Border Style",
              disabled = healthOff,
              disabledTooltip = "Health Bar",
              values=texValues, order=texOrder,
              getValue=function() local c = cfg(); return c and c.borderTexture or "solid" end,
              setValue=function(v)
                  local c = cfg(); if not c then return end
                  ns.ERB_PickBorderStyle(c, v)
                  RebuildHealth(); EllesmereUI:RefreshPage(true)
              end }),
            ns.ERB_ClassicBorderRow() and ns.ERB_ClassicBorderSizeCfg(cfg, healthOff, "Health Bar", RebuildHealth, "ERB_Health") or
            EllesmereUI.BlizzStyle.Gate("resourcebars", EllesmereUI.BorderPxSliderCfg(ns.ERB_BorderSizeSpec(cfg, 1, {
              text = "Border Size", trackWidth = 120,
              disabled = healthOff,
              disabledTooltip = "Health Bar",
              apply = function() RebuildHealth(); EllesmereUI:RefreshPage() end,
            }))));  y = y - h
        -- Width Offset | Height Offset: the textured border's outward offsets get their own row while a
        -- textured style is selected (the stock styles gate it away exactly like the row above).
        do
            local c = cfg()
            local tex = c and c.borderTexture or "solid"
            if tex ~= "solid" and tex ~= "" then
                local function step() local c = cfg(); return c and c.borderSize or 1 end
                local ocfgL, ocfgR = EllesmereUI.BorderOffsetRowCfgs({
                    addonKey = "resourcebars",
                    disabled = healthOff,
                    disabledTooltip = "Health Bar",
                    getTex = function() local c = cfg(); return c and c.borderTexture or "solid" end,
                    getStep = step, getSizeKey = step,
                    getPx = function() local c = cfg(); return c and c.borderSizePx end,
                    getX = function() local c = cfg(); return c and c.borderTextureOffset end,
                    setX = function(v) local c = cfg(); if c then c.borderTextureOffset = v end end,
                    getY = function() local c = cfg(); return c and c.borderTextureOffsetY end,
                    setY = function(v) local c = cfg(); if c then c.borderTextureOffsetY = v end end,
                    apply = function() RebuildHealth(); EllesmereUI:RefreshPage() end,
                })
                _, h = W:DualRow(parent, y,
                    EllesmereUI.BlizzStyle.Gate("resourcebars", ocfgL),
                    EllesmereUI.BlizzStyle.Gate("resourcebars", ocfgR));  y = y - h
            end
        end
        if not ns.ERB_ClassicBorderRow() then
            local rgn = hpBsRow._rightRegion
            -- Corner Radius (EllesmereUI_RoundedCorners.lua): an inline cog on the
            -- border size control. The stock styles keep the bars square.
            do
                EllesmereUI.BuildInlineCog(hpBsRow._rightRegion, {
                    title = "Corner Radius", tip = "Corner Radius",
                    disabled = function()
                        if healthOff() or EllesmereUI.BlizzStyle.Get("resourcebars") then return true end
                        local c = cfg(); return not EllesmereUI.RoundedStyleOK(c and c.borderTexture)
                    end,
                    disabledTooltip = function()
                        if EllesmereUI.BlizzStyle.Get("resourcebars") then return EllesmereUI.BlizzStyle.Label("resourcebars") end
                        if healthOff() then return "Health Bar" end
                        return "This option requires the Solid, Glow or Shadow border style."
                    end,
                    requireState = function() return EllesmereUI.BlizzStyle.Get("resourcebars") and "disabled" or "enabled" end,
                    rows = EllesmereUI.RoundedCornerRows({
                        { type = "slider", label = "Corner Radius", min = 0, max = EllesmereUI.ROUNDED_MAX_RADIUS, step = 1,
                          get = function() local c = cfg(); return c and c.cornerRadius or 0 end,
                          set = function(v) local c = cfg(); if not c then return end; ns.ERB_PickCornerRadius(c, v); RebuildHealth() end },
                    }, function() local c = cfg(); return c and c.cornerMask end,
                       function(v) local c = cfg(); if not c then return end; c.cornerMask = v; RebuildHealth() end),
                })
            end
            -- Border color, left of the cog: Gradient | Custom Color | Class Colored |
            -- Accent Colored (ns.ERB_BorderSwatches). Outside the prebuild guard: the
            -- search finds the Gradient (the builder returns there by itself).
            -- Locked with the bar, under Blizzard Style (no border of ours there)
            -- and at Border Size 0.
            local swOff, swTip = ns.ERB_BorderSwatchLock(cfg, healthOff, "Health Bar", "resourcebars")
            EllesmereUI.BuildInlineSwatches(rgn, ns.ERB_BorderSwatches(cfg,
                function() SmoothRefresh(); EllesmereUI:RefreshPage() end, rgn, swOff, swTip),
                { disabled = swOff, disabledTooltip = swTip })
        end
        do
            local rgn = hpBsRow._leftRegion
            local cogBtn = EllesmereUI.BuildInlineCog(rgn, {
                title = "Border Options",
                rows = {
                    { type = "slider", label = "Shift X", min = -10, max = 10, step = 1,
                      get = function()
                          local c = cfg(); if not c then return 0 end
                          local v = c.borderTextureShiftX
                          if v then return v end
                          return ns.ERB_BorderShiftDefault(c, 3)
                      end,
                      set = function(v)
                          local c = cfg(); if not c then return end
                          c.borderTextureShiftX = v == 0 and nil or v; RebuildHealth(); EllesmereUI:RefreshPage()
                      end },
                    { type = "slider", label = "Shift Y", min = -10, max = 10, step = 1,
                      get = function()
                          local c = cfg(); if not c then return 0 end
                          local v = c.borderTextureShiftY
                          if v then return v end
                          return ns.ERB_BorderShiftDefault(c, 4)
                      end,
                      set = function(v)
                          local c = cfg(); if not c then return end
                          c.borderTextureShiftY = v == 0 and nil or v; RebuildHealth(); EllesmereUI:RefreshPage()
                      end },
                    { type = "toggle", label = "Show Behind",
                      get = function() local c = cfg(); return c and c.borderBehind or false end,
                      set = function(v)
                          local c = cfg(); if not c then return end
                          c.borderBehind = v == false and nil or v; RebuildHealth(); EllesmereUI:RefreshPage()
                      end },
                },
            })
            if not EllesmereUI._prebuilding then
                local function UpdateCogVis()
                    local c = cfg()
                    local tex = c and c.borderTexture or "solid"
                    if tex == "solid" or ns.ERB_ClassicBorderRow() then cogBtn:Hide() else cogBtn:Show() end
                end
                EllesmereUI.RegisterWidgetRefresh(UpdateCogVis)
                UpdateCogVis()
            end
        end
        -- Cross-bar "apply to all" sync icons: Simple only
        if not ctx.advanced and ctx.syncRows and not EllesmereUI._prebuilding and ns.ERB_ClassicBorderRow() then
            ctx.syncRows.healthBorder = hpBsRow._rightRegion
            ns.ERB_ClassicBorderSync(hpBsRow._rightRegion, DB, "health", SmoothRefresh,
                function() return { ctx.syncRows.healthBorder, ctx.syncRows.classBorder, ctx.syncRows.powerBorder } end)
        elseif not ctx.advanced and ctx.syncRows and not EllesmereUI._prebuilding then
            ctx.syncRows.healthBorder = hpBsRow._rightRegion
            EllesmereUI.BuildSyncIcon({
                region  = hpBsRow._leftRegion,
                tooltip = "Apply Border Style to all Bars",
                onClick = function()
                    local p = DB(); if not p then return end
                    local was = ns.ERB_TexturedBars(p)
                    local s = p.health
                    local function apply(t)
                        t.borderTexture = s.borderTexture
                        t.borderTextureOffset = s.borderTextureOffset; t.borderTextureOffsetY = s.borderTextureOffsetY
                        t.borderTextureShiftX = s.borderTextureShiftX; t.borderTextureShiftY = s.borderTextureShiftY
                        t.borderR = s.borderR; t.borderG = s.borderG; t.borderB = s.borderB; t.borderA = s.borderA
                        ns.ERB_CopyBorderColor(t, s)
                        t.borderSize = s.borderSize
                        ns.ERB_CopyBorderPx(t, s)
                        t.borderBehind = s.borderBehind
                    end
                    apply(p.secondary); apply(p.primary)
                    SmoothRefresh(); EllesmereUI:RefreshPage(ns.ERB_TexturedBars(p) ~= was)
                end,
                isSynced = function()
                    local p = DB(); if not p then return false end
                    local bt = p.health.borderTexture or "solid"
                    local bh = p.health.borderBehind or false
                    return (p.secondary.borderTexture or "solid") == bt and (p.primary.borderTexture or "solid") == bt
                        and (p.secondary.borderBehind or false) == bh and (p.primary.borderBehind or false) == bh
                        and ns.ERB_SameBorderOffsets(p.health, p.secondary) and ns.ERB_SameBorderOffsets(p.health, p.primary)
                end,
                flashTargets = function() return { hpBsRow._leftRegion } end,
            })
            EllesmereUI.BuildSyncIcon({
                region  = hpBsRow._rightRegion,
                tooltip = "Apply Border to all Bars",
                onClick = function()
                    local p = DB(); if not p then return end
                    local was = ns.ERB_TexturedBars(p)
                    local r, g, b, a = p.health.borderR, p.health.borderG, p.health.borderB, p.health.borderA
                    local sz = p.health.borderSize or 1
                    local bt = p.health.borderTexture or "solid"
                    local cr, cm = p.health.cornerRadius or 0, p.health.cornerMask
                    p.secondary.borderR, p.secondary.borderG, p.secondary.borderB, p.secondary.borderA = r, g, b, a
                    p.secondary.borderSize = sz; p.secondary.borderTexture = bt; p.secondary.cornerRadius = cr; p.secondary.cornerMask = cm
                    ns.ERB_CopyBorderPx(p.secondary, p.health)
                    ns.ERB_CopyBorderPlacement(p.secondary, p.health)
                    ns.ERB_CopyBorderColor(p.secondary, p.health)
                    p.primary.borderR, p.primary.borderG, p.primary.borderB, p.primary.borderA = r, g, b, a
                    p.primary.borderSize = sz; p.primary.borderTexture = bt; p.primary.cornerRadius = cr; p.primary.cornerMask = cm
                    ns.ERB_CopyBorderPx(p.primary, p.health)
                    ns.ERB_CopyBorderPlacement(p.primary, p.health)
                    ns.ERB_CopyBorderColor(p.primary, p.health)
                    SmoothRefresh(); EllesmereUI:RefreshPage(ns.ERB_TexturedBars(p) ~= was)
                end,
                isSynced = function()
                    local p = DB(); if not p then return false end
                    local sr, sg, sb, sa, ssz = p.health.borderR, p.health.borderG, p.health.borderB, p.health.borderA, p.health.borderSize or 1
                    local sbt, scr, scm = p.health.borderTexture or "solid", p.health.cornerRadius or 0, p.health.cornerMask or 15
                    local function eq(t) return t.borderR == sr and t.borderG == sg and t.borderB == sb and t.borderA == sa and (t.borderSize or 1) == ssz and (t.borderTexture or "solid") == sbt and (t.cornerRadius or 0) == scr and (t.cornerMask or 15) == scm and ns.ERB_SameBorderPx(t, p.health) and ns.ERB_SameBorderColor(t, p.health) end
                    return eq(p.secondary) and eq(p.primary)
                end,
                flashTargets = function() return { ctx.syncRows.healthBorder, ctx.syncRows.classBorder, ctx.syncRows.powerBorder } end,
            })
        end
    end

    -- Row 4: Opacity | Fill Color (gradient/custom/class). The Opacity "apply to all" sync icon is Simple-only; the gradient swatch (start and end color, direction and off in its picker) disables while threshold coloring is on.
    local healthBorderRow
    healthBorderRow, h = W:DualRow(parent, y,
        { type = "slider", text = "Opacity",
          min = 0, max = 100, step = 5,
          disabled = healthOff,
          disabledTooltip = "Health Bar",
          getValue = function() local c = cfg(); return math.floor((c and c.barAlpha or 1) * 100 + 0.5) end,
          setValue = function(v)
              local c = cfg(); if not c then return end
              c.barAlpha = v / 100; RefreshHealth()
              EllesmereUI:RefreshPage()
          end },
        { type = "slider", text = "Fill Color", min = 0, max = 100, step = 1, trackWidth = 120,
          tooltip = "Fill opacity. Below 100 the world shows through.",
          disabled = healthOff,
          disabledTooltip = "Health Bar",
          getValue = function() local c = cfg(); return (c and c.fillOpacity) or 100 end,
          setValue = function(v)
              local c = cfg(); if not c then return end
              c.fillOpacity = v; RebuildHealth()
          end }
    );  y = y - h
    -- Fill Color inline swatches: gradient / custom / class. The call sits outside
    -- the search pre-build guard: the gradient swatch is indexed there.
    -- The class color the bar draws (the suite's class colors, Class Color Darken
    -- included), for the Class Colored swatch, the Gradient's Start and its Class chip.
    local function ClassRGB()
        local _, classFile = UnitClass("player")
        local cc = EllesmereUI.GetClassColor(classFile)
        return cc.r, cc.g, cc.b, 1
    end
    EllesmereUI.BuildInlineSwatches(healthBorderRow._rightRegion, {
            { tooltip = "Gradient", hasAlpha = true,
              disabled = function()
                  local c = cfg(); if not c then return true end
                  if not c.enabled then return true end
                  local tse = _G._ERB_ResolveThresholdSpecEntry and _G._ERB_ResolveThresholdSpecEntry(c)
                  return (tse and (tse.thresholdEnabled ~= false)) and true or false
              end,
              disabledTooltip = function()
                  local c = cfg()
                  if not c or not c.enabled then return "Health Bar" end
                  return "This option requires the threshold to be off in Threshold & Hash Lines"
              end,
              getValue = function()
                  local c = cfg()
                  if not c then return 0.20, 0.20, 0.80, 1 end
                  return c.gradientR, c.gradientG, c.gradientB, c.gradientA
              end,
              setValue = function(r, g, b, a)
                  local c = cfg(); if not c then return end
                  c.gradientR, c.gradientG, c.gradientB, c.gradientA = r, g, b, a
                  SmoothRefresh()
              end,
              -- The gradient runs from the fill color: the custom color, or the class color.
              gradientPicker = EllesmereUI.GradientPickerKeys(cfg, "gradientEnabled", "gradientDir", RebuildHealth, {
                  start = function()
                      local c = cfg()
                      if c and c.customColored then return c.fillR, c.fillG, c.fillB, 1 end
                      return ClassRGB()
                  end,
                  -- Start's chip: Class Colored, selected as its swatch does (the
                  -- picker reports the write and refreshes the page).
                  startModes = {
                      { id = "class", label = "Class", follows = "Follows your class color", color = ClassRGB,
                        on = function() local c = cfg(); return c ~= nil and not c.customColored end,
                        set = function()
                            local c = cfg(); if not c then return end
                            c.customColored = false
                            RebuildHealth()
                        end },
                  },
                  startCustom = function()
                      local c = cfg()
                      if not c then return 37/255, 193/255, 29/255, 1 end
                      return c.fillR, c.fillG, c.fillB, 1
                  end,
                  -- End's chip: the class color (gradientEndMode; unset = the picked end color).
                  endModes = (EllesmereUI.GradientEndModes(cfg, "gradientEndMode", RebuildHealth, { "class" }, nil,
                      { class = "Follows your class color" })),
                  setStart = function(r, g, b)
                      local c = cfg(); if not c then return end
                      c.fillR, c.fillG, c.fillB = r, g, b
                      if c.customColored then SmoothRefresh(); return end
                      c.customColored = true
                      RebuildHealth(); EllesmereUI:RefreshPage()
                  end,
                  startNote = function()
                      local c = cfg()
                      if c and not c.customColored then return "Class Colored. Picking a color switches the fill to Custom Colored." end
                  end,
                  snapshot = function()
                      local c = cfg()
                      return c and EllesmereUI.KeySnapshot(c, RebuildHealth, "gradientEnabled", "gradientDir",
                          "gradientR", "gradientG", "gradientB", "gradientA", "fillR", "fillG", "fillB", "customColored",
                          "gradientEndMode")
                  end,
              }) },
            { tooltip = "Custom Colored",
              hasAlpha = false,
              getValue = function()
                  local c = cfg()
                  if not c then return 37/255, 193/255, 29/255, 1 end
                  return c.fillR, c.fillG, c.fillB, 1
              end,
              setValue = function(r, g, b)
                  local c = cfg(); if not c then return end
                  c.fillR, c.fillG, c.fillB = r, g, b
                  if not c.customColored then c.customColored = true end
                  SmoothRefresh(); EllesmereUI:RefreshPage()
              end,
              onClick = function(self)
                  local c = cfg(); if not c then return end
                  if not c.customColored then
                      c.customColored = true
                      RebuildHealth(); EllesmereUI:RefreshPage()
                      return
                  end
                  if self._eabOrigClick then self._eabOrigClick(self) end
              end,
              refreshAlpha = function()
                  local c = cfg()
                  local isClassColored = not c or not c.customColored
                  return isClassColored and 0.3 or 1
              end },
            { tooltip = "Class Colored",
              getValue = ClassRGB,
              setValue = function() end,
              onClick = function()
                  local c = cfg(); if not c then return end
                  c.customColored = false
                  RebuildHealth(); EllesmereUI:RefreshPage()
              end,
              refreshAlpha = function()
                  local c = cfg()
                  local isClassColored = not c or not c.customColored
                  return isClassColored and 1 or 0.3
              end },
    }, { disabled = healthOff, disabledTooltip = "Health Bar" })
    if not ctx.advanced and ctx.syncRows and not EllesmereUI._prebuilding then
        ctx.syncRows.healthOpacity = healthBorderRow._leftRegion
        local rgn = healthBorderRow._leftRegion
        EllesmereUI.BuildSyncIcon({
            region  = rgn,
            tooltip = "Apply Opacity to all Bars",
            onClick = function()
                local p = DB(); if not p then return end
                local v = p.health.barAlpha or 1
                p.secondary.barAlpha = v; p.primary.barAlpha = v
                SmoothRefresh(); EllesmereUI:RefreshPage()
            end,
            isSynced = function()
                local p = DB(); if not p then return false end
                local v = p.health.barAlpha or 1
                return (p.secondary.barAlpha or 1) == v and (p.primary.barAlpha or 1) == v
            end,
            flashTargets = function() return { ctx.syncRows.healthOpacity, ctx.syncRows.classOpacity, ctx.syncRows.powerOpacity } end,
        })
    end

    -- Out of Combat Opacity & Visibility cog: Fade Out of Combat dims the Health bar to this alpha out of combat (100 = no fade; ns.ResolveBarAlpha in UpdateVisibility, which reacts to combat). Show When Health Missing shows the bar at its normal opacity while health is below full, a rule-hidden bar and a faded one alike (ns.ERB_MissingWanted / ns.ERB_MissingLiftFloor, same pass).
    do
        local rgn = healthBorderRow._leftRegion
        EllesmereUI.BuildInlineCog(rgn, {
            disabled = function() local c = cfg(); return c and not c.enabled end,
            disabledTooltip = "Health Bar",
            title = "Out of Combat Opacity & Visibility",
            rows = {
                { type = "toggle", label = "Fade Out of Combat",
                  get = function() local c = cfg(); return c and c.oocFadeEnabled == true end,
                  set = function(v)
                      local c = cfg(); if not c then return end
                      c.oocFadeEnabled = v; RefreshHealth()
                  end },
                { type = "slider", label = "Opacity",
                  min = 0, max = 100, step = 1,
                  disabled = function() local c = cfg(); return not (c and c.oocFadeEnabled) end,
                  get = function() local c = cfg(); return math.floor(((c and c.oocAlpha) or 0.5) * 100 + 0.5) end,
                  set = function(v)
                      local c = cfg(); if not c then return end
                      c.oocAlpha = v / 100; RefreshHealth()
                  end },
                { type = "toggle", label = "Show When Health Missing",
                  tooltip = "Shows the bar while health is below full, even if Visibility hides it.",
                  get = function() local c = cfg(); return c and c.showWhenMissing == true end,
                  set = function(v)
                      local c = cfg(); if not c then return end
                      c.showWhenMissing = v; RefreshHealth()
                  end },
            },
        })
    end

    -- Text Color disables when the bar is off OR Health Text is None
    local function healthTextDis()
        local c = cfg()
        if not c then return false end
        if not c.enabled then return true end
        return c.textFormat == "none"
    end
    local function healthTextDisTip()
        local c = cfg()
        if c and not c.enabled then return "Health Bar" end
        return "This option requires a Health Text format other than None"
    end

    local healthTextSizeRow
    local function SetHealthText(v)
        local c = cfg(); if not c then return end
        c.textFormat = v; RefreshHealth(); EllesmereUI:RefreshPage()
        ns.ERB_RefreshTextMenu(healthTextSizeRow and healthTextSizeRow._leftRegion)
    end
    healthTextSizeRow, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Health Text",
          disabled = healthOff,
          disabledTooltip = "Health Bar",
          values = ns.ERB_CustomTextValues(
              { none = "None", perhp = "Health %", perhpnosign = "Health % (No Sign)", curhpshort = "Health #", curmaxhp = "Health # / Max #", perhpnum = "Health % | #", both = "Health # | %" },
              ns.ERB_HealthTags, cfg,
              function(c)
                  local _, cls = UnitClass("player")
                  if c.textCustomColored == false and cls then return EllesmereUI.GetClassColor(cls) end
                  return { r = c.textFillR or 1, g = c.textFillG or 1, b = c.textFillB or 1 }
              end,
              SetHealthText, { examples = ns.ERB_HealthTagExamples, label = "Health Text", apply = RefreshHealth,
                  region = function() return healthTextSizeRow and healthTextSizeRow._leftRegion end }),
          order = { "none", "---", "custom", "---", "perhp", "perhpnosign", "curhpshort", "curmaxhp", "perhpnum", "both" },
          getValue = function() local c = cfg(); return c and c.textFormat or "none" end,
          setValue = SetHealthText },
        { type = "multiSwatch", text = "Text Color",
          disabled = healthTextDis,
          disabledTooltip = healthTextDisTip,
          swatches = {
            { tooltip = "Custom Colored",
              hasAlpha = true,
              getValue = function()
                  local c = cfg()
                  if not c then return 1, 1, 1, 1 end
                  return c.textFillR, c.textFillG, c.textFillB, c.textFillA
              end,
              setValue = function(r, g, b, a)
                  local c = cfg(); if not c then return end
                  c.textFillR, c.textFillG, c.textFillB, c.textFillA = r, g, b, a
                  RebuildHealth(); SmoothRefresh()
              end,
              onClick = function(self)
                  local c = cfg(); if not c then return end
                  if c.textCustomColored == false then
                      c.textCustomColored = true; RebuildHealth()
                      EllesmereUI:RefreshPage()
                      return
                  end
                  if self._eabOrigClick then self._eabOrigClick(self) end
              end,
              refreshAlpha = function()
                  local c = cfg()
                  local isClassColored = c and c.textCustomColored == false
                  return isClassColored and 0.3 or 1
              end },
            { tooltip = "Class Colored",
              getValue = ClassRGB,
              setValue = function() end,
              onClick = function()
                  local c = cfg(); if not c then return end
                  c.textCustomColored = false; RebuildHealth()
                  EllesmereUI:RefreshPage()
              end,
              refreshAlpha = function()
                  local c = cfg()
                  local isClassColored = c and c.textCustomColored == false
                  return isClassColored and 1 or 0.3
              end },
          } }
    );  y = y - h
    ns.ERB_AddCustomFormatAccessor(healthTextSizeRow._leftRegion, "Health Text", cfg, RefreshHealth)
    -- Health Text inline cog: anchor + x/y offsets
    do
        local rgn = healthTextSizeRow._leftRegion
        local cogBtn = EllesmereUI.BuildInlineCog(rgn, {
            disabled = function() local c = cfg(); return c and not c.enabled end,
            disabledTooltip = "Health Bar",
            title = "Health Text",
            rows = {
                { type = "dropdown", label = "Anchor",
                  values = { LEFT = "Left", CENTER = "Center", RIGHT = "Right" },
                  order = { "LEFT", "CENTER", "RIGHT" },
                  get = function() local c = cfg(); return c and c.textAnchor or "CENTER" end,
                  set = function(v)
                      local c = cfg(); if not c then return end
                      c.textAnchor = v; RefreshHealth()
                  end },
                { type = "slider", label = "X Offset", min = -100, max = 100, step = 1,
                  get = function() local c = cfg(); return c and c.textXOffset or 0 end,
                  set = function(v)
                      local c = cfg(); if not c then return end
                      c.textXOffset = v; RefreshHealth()
                  end },
                { type = "slider", label = "Y Offset", min = -100, max = 100, step = 1,
                  get = function() local c = cfg(); return c and c.textYOffset or 0 end,
                  set = function(v)
                      local c = cfg(); if not c then return end
                      c.textYOffset = v; RefreshHealth()
                  end },
            },
        })
        if EllesmereUI._comparePrebuild or not EllesmereUI._prebuilding then AddFormTextBtn(rgn, cogBtn, cfg, RefreshHealth) end
    end

    -- Row 5: Text Size | Threshold & Hash Lines
    local healthColorRow
    healthColorRow, h = W:DualRow(parent, y,
        { type = "slider", text = "Text Size", min = 8, max = 24, step = 1,
          disabled = healthTextDis,
          disabledTooltip = healthTextDisTip,
          getValue = function() local c = cfg(); return c and c.textSize or 11 end,
          setValue = function(v)
              local c = cfg(); if not c then return end
              c.textSize = v; RefreshHealth()
          end },
        { type = "label", text = "Threshold & Hash Lines" }
    );  y = y - h
    -- Threshold & Hash Lines editor: edits the health bar config (multi-spec, with the spec dropdown).

    local healthSettingsBtn
    ns.ERB_ThresholdCompare(healthColorRow._rightRegion, cfg, "thresholdPct")
    if not EllesmereUI._prebuilding then
    healthSettingsBtn = BuildThresholdSettingsButton({
        parentRgn = healthColorRow._rightRegion,
        getBarData = function() return cfg() end,
        pageParent = parent, pageHdr = hdr, pageHdrGap = _hdrBotY - _advTop,
        pageTopY = _advTop, pageBotY = function() return y end, pageBotExtra = 50,
        refreshFn = function() RefreshHealth(); SmoothRefresh() end,
        rebuildFn = function() RebuildHealth() end,
        disabledFn = healthOff,
        disabledTip = "Health Bar",
        roleShortcuts = true,
        thresholdLabel = "Threshold %",
        threshMin = 1, threshMax = 99,
        defaultR = 1.0, defaultG = 0.2, defaultB = 0.2, defaultA = 1,
    })
    end

    -- Bar-wide hash lines (the fallback when the active threshold entry has none of its own).
    BuildHashCog({
        parentRgn = healthColorRow._rightRegion,
        anchorTo = healthSettingsBtn,
        getBarData = function() return DB().health end,
        refreshFn = function() RebuildHealth() end,
        popupTitle = EllesmereUI.L("Health Bar Hash Lines"),
    })
    -- Thresholds have their own per-spec system, so lock the slot during a Spec Overrides editing session.
    if not EllesmereUI._prebuilding then
        EllesmereUI.SpecOverrides_AttachEditLock(healthColorRow._rightRegion,
            EllesmereUI.IS_FOREVER and "Thresholds have their own per-class system and can't be edited while editing a class group" or "Thresholds have their own per-spec system and can't be edited while editing a spec group")
    end
    end   -- close Health Bar hidden-while-disabled gate

    -- Simple page: cover these controls when the current spec overrides Health in Advanced, so edits here aren't silently ignored.
    if not ctx.advanced then ns.ERB_SimpleOverrideOverlay(parent, _advTop, y, "health") end

    return y, hdr, healthEnableRow, unlockJump
end
