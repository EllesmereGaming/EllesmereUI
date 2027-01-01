if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_QoL_LootRolls_Options.lua
--  Builds the "Loot" page inside the Quality of Life module: a live preview of
--  the Loot Roll Frame in the content header, then its settings. Position and
--  size are also set in Unlock Mode (registered in EllesmereUIQoL_LootRolls.lua).
-------------------------------------------------------------------------------
if not EllesmereUI._ModuleNS["EllesmereUIQoL"] then return end  -- module disabled: no options page

-- The preview surface in the content header. Exported so the module's
-- getHeaderBuilder can hand it back when the page cache outlives its header.
local function HeaderBuilder(header, width)
    local LR = EllesmereUI._LootRolls
    if not LR then return 0 end
    local building = true
    local view = LR.CreateSettingsPreview(header, width, function(height)
        if not building and header:IsVisible() and math.abs(header:GetHeight() - height) > 1 then
            EllesmereUI:SetContentHeaderHeightSilent(height)
        end
    end)
    building = false
    return view.previewHeight
end
_G._EUI_LootRollsHeaderBuilder = HeaderBuilder

-- The eye's on-screen preview ends when the window closes; another QoL page
-- and another module end it through EUI_QoL_Options.lua.
EllesmereUI:RegisterOnHide(function()
    local LR = EllesmereUI._LootRolls
    if LR and LR.SamplesShown() then LR.ShowSamples(false) end
end)

-- Eye button left of the Enable toggle: shows the sample rolls in the real
-- frame, outside the options window.
local function AddPreviewEye(rgn, LR, off)
    if EllesmereUI._prebuilding then return end
    local VISIBLE, INVISIBLE = EllesmereUI.EYE_VISIBLE_ICON, EllesmereUI.EYE_INVISIBLE_ICON
    local eye = CreateFrame("Button", nil, rgn)
    eye:SetSize(26, 26)
    eye:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
    eye:SetFrameLevel(rgn:GetFrameLevel() + 5)
    rgn._lastInline = eye
    local tex = eye:CreateTexture(nil, "OVERLAY")
    tex:SetAllPoints()
    local function Refresh()
        local disabled = off()
        tex:SetTexture(LR.SamplesShown() and INVISIBLE or VISIBLE)
        EllesmereUI.SetGlyphAlpha(eye, disabled and 0.15 or 0.4)
    end
    eye:SetScript("OnShow", Refresh)
    eye:SetScript("OnClick", function()
        if off() then return end
        LR.ShowSamples(not LR.SamplesShown())
        Refresh()
        EllesmereUI.SetGlyphAlpha(eye, 0.7)
    end)
    eye:SetScript("OnEnter", function(self)
        if off() then
            EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.DisabledTooltip("Loot Roll Frame"))
            return
        end
        EllesmereUI.SetGlyphAlpha(self, 0.7)
        EllesmereUI.ShowWidgetTooltip(self, LR.SamplesShown() and "Hide preview" or "Preview on screen")
    end)
    eye:SetScript("OnLeave", function()
        EllesmereUI.HideWidgetTooltip()
        Refresh()
    end)
    Refresh()
    EllesmereUI.RegisterWidgetRefresh(Refresh)
end

local GROW = { DOWN = "Down", UP = "Up" }
local GROW_ORDER = { "DOWN", "UP" }
local TIMER_POS = { none = "None", icon = "On Icon", barLeft = "Bar Left", barRight = "Bar Right" }
local TIMER_POS_ORDER = { "none", "icon", "barLeft", "barRight" }
local TIMER_FORMAT = { mmss = "Minutes and Seconds (1:02)", sec = "Seconds (62)" }
local TIMER_FORMAT_ORDER = { "mmss", "sec" }
local TIP_GROW = { rightUp = "Right and Up", rightDown = "Right and Down",
    leftUp = "Left and Up", leftDown = "Left and Down" }
local TIP_GROW_ORDER = { "rightUp", "rightDown", "leftUp", "leftDown" }
local WINNER_POS = { left = "Left", center = "Center", right = "Right" }
local WINNER_POS_ORDER = { "left", "center", "right" }
local HIDE_ROW = { rollEnd = "After the Roll Ends", pick = "On Any Pick", pass = "On Pass or After Roll" }
local HIDE_ROW_ORDER = { "rollEnd", "pick", "pass" }
-- Whole sentences per client, so each is one translation key (WoW Forever has no transmog
-- roll, and its gamepad style has its own roll frame).
local TIP_ROLL_LIST = "Hover a roll's bar to list everyone's pick and roll."
local TIP_ENABLE = EllesmereUI.IS_FOREVER
    and "Replaces Blizzard's roll popups. Turning it off needs a reload. Off under the Gamepad style."
    or "Replaces Blizzard's roll popups. Turning it off needs a reload."

-- The page's writes over the lootRolls table p (LR.Cfg()). Its rows and the
-- Appearance look controls (EUI_Appearance_Adapters_Skins.lua) call these, so
-- a pick from either place writes the same keys.
local Look = {}
EllesmereUI._ModuleNS["EllesmereUIQoL"].LootRollsLook = Look
-- A setting written as it is (the page's bound rows).
function Look.Write(p, key, v) p[key] = v end
-- A color mode swatch's pick, and a Custom color pick (which selects Custom).
function Look.SetColorMode(p, modeKey, mode) p[modeKey] = mode end
function Look.SetColor(p, modeKey, colorKey, r, g, b)
    p[colorKey] = { r = r, g = g, b = b }
    p[modeKey] = "custom"
end
-- Corner Radius (barCornerRadius, unset = square; 0 clears the key).
function Look.Radius(p, v) p.barCornerRadius = (v and v > 0) and v or nil end
-- A Border Style pick seeds its color and size; a set exact size clears.
function Look.BorderStyle(p, v)
    p.barBorderStyle = v
    local c = EllesmereUI.GetBorderStyleSelectDefaults(v)
    p.barBorderColor = { r = c.r, g = c.g, b = c.b }
    p.barBorderSize = EllesmereUI.GetBorderDefaultSize(nil, v) or 1
    if p.barBorderSizePx then p.barBorderSizePx = false end
end
-- Border Size in exact pixels (EllesmereUI.BorderPxSliderCfg) over
-- barBorderSize and its barBorderSizePx companion; extra: the row's own fields.
function Look.BorderSizeSpec(LR, extra)
    local spec = extra or {}
    spec.getStep = function() return LR.Get("barBorderSize") or 1 end
    spec.setStep = function(step) local p = LR.Cfg(); if p then p.barBorderSize = step end end
    spec.getTex = function() return LR.Get("barBorderStyle") or "solid" end
    spec.getPx = function() return LR.Get("barBorderSizePx") end
    spec.setPx = function(v) local p = LR.Cfg(); if p then p.barBorderSizePx = v end end
    return spec
end
-- The timer bar rounds with no border drawn or on the styles bars round on.
function Look.BarRounds(LR)
    local style = LR.Get("barBorderStyle")
    return not (LR.Get("barBorder") and style and (LR.Get("barBorderSize") or 1) > 0
        and not EllesmereUI.RoundedStyleOK(style))
end

_G._EUI_BuildLootPage = function(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local LR = EllesmereUI._LootRolls
    local y = yOffset
    local _, h, hdr
    if not LR then return 0 end
    parent._showRowDivider = true

    EllesmereUI:SetContentHeader(HeaderBuilder)

    local function off()
        return not LR.Get("enabled")
    end
    -- Binds cfg to setting key; apply runs after a change. Greyed out while
    -- the frame is off.
    local function Bind(cfg, key, apply)
        cfg.disabled, cfg.disabledTooltip = off, "Loot Roll Frame"
        cfg.getValue = function() return LR.Get(key) end
        cfg.setValue = function(v)
            local p = LR.Cfg()
            if not p then return end
            Look.Write(p, key, v)
            if apply then apply() end
        end
        return cfg
    end
    local function Slider(key, text, min, max, step, tooltip)
        return Bind({ type = "slider", text = text, tooltip = tooltip, min = min, max = max, step = step or 1 },
            key, LR.ApplyStyle)
    end
    -- Custom | Accent | Quality swatches for a color mode key; the active one
    -- is bright. A click on the dim Custom swatch selects it, the next opens
    -- the picker (the suite's multiSwatch convention). defColor: the custom
    -- color an unset key reads as, for keys with no default (an unset mode
    -- then reads as Custom).
    local function ColorSwatches(modeKey, colorKey, defColor)
        local function SetMode(mode)
            local p = LR.Cfg()
            if not p then return end
            Look.SetColorMode(p, modeKey, mode)
            LR.ApplyStyle()
            EllesmereUI:RefreshPage()
        end
        local function Mode()
            return LR.Get(modeKey) or (defColor and "custom")
        end
        local function Bright(mode)
            return function() return Mode() == mode and 1 or 0.3 end
        end
        return {
            { tooltip = "Custom Color", hasAlpha = false,
              getValue = function()
                  local c = LR.Get(colorKey) or defColor
                  return c.r, c.g, c.b, 1
              end,
              setValue = function(r, g, b)
                  local p = LR.Cfg()
                  if not p then return end
                  EllesmereUI._PickerKeys(p, nil, colorKey)
                  Look.SetColor(p, modeKey, colorKey, r, g, b)
                  LR.ApplyStyle()
              end,
              onClick = function(self)
                  if Mode() ~= "custom" then SetMode("custom"); return end
                  if self._eabOrigClick then self._eabOrigClick(self) end
              end,
              refreshAlpha = Bright("custom") },
            { tooltip = "Accent Color", hasAlpha = false,
              getValue = function() return EllesmereUI.GetAccentColor() end,
              setValue = function() end,
              onClick = function() SetMode("accent") end,
              refreshAlpha = Bright("accent") },
            { tooltip = "Item Quality Color", hasAlpha = false,
              getValue = function()
                  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[4]
                  if c then return c.r, c.g, c.b end
                  return 0.64, 0.21, 0.93
              end,
              setValue = function() end,
              onClick = function() SetMode("quality") end,
              refreshAlpha = Bright("quality") },
        }
    end
    -- The Custom | Accent | Quality swatches inline on a row half, left of its
    -- control (and of its three dots, when those are built first). The row's
    -- tooltip says what they color. gradient: a gradient swatch put first.
    local function Swatches(rgn, modeKey, colorKey, disabled, disabledTooltip, gradient, defColor)
        local list = ColorSwatches(modeKey, colorKey, defColor)
        if gradient then table.insert(list, 1, gradient) end
        EllesmereUI.BuildInlineSwatches(rgn, list, {
            disabled = disabled or off, disabledTooltip = disabledTooltip or "Loot Roll Frame" })
    end
    -- The timer bar's Gradient (the parent's gradient swatch): from the bar's
    -- color (its Start: Custom, Accent or each roll's item quality) to its own
    -- color. Keys barGradientEnabled / Dir / Color, unset = off. Start's chips
    -- select the row's Accent and Item Quality modes (barColorMode) as its
    -- swatches do; End's Accent chip is barGradientEndMode (unset = the picked
    -- end color).
    local function QualitySample()
        local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[4]
        if c then return c.r, c.g, c.b, 1 end
        return 0.64, 0.21, 0.93, 1
    end
    local function BarGradient()
        local function Apply() LR.ApplyStyle() end
        local function BarMode(id, label, follows, color)
            return { id = id, label = label, follows = follows, color = color,
                on = function() return LR.Get("barColorMode") == id end,
                set = function()
                    local p = LR.Cfg()
                    if not p then return end
                    p.barColorMode = id
                    Apply()
                end }
        end
        return { tooltip = "Gradient", hasAlpha = false,
            getValue = function()
                local gc = LR.Get("barGradientColor")
                if gc then return gc.r or 0.20, gc.g or 0.20, gc.b or 0.80, 1 end
                return 0.20, 0.20, 0.80, 1
            end,
            setValue = function(r, g, b)
                local p = LR.Cfg()
                if not p then return end
                p.barGradientColor = { r = r, g = g, b = b }
                Apply()
            end,
            gradientPicker = EllesmereUI.GradientPickerKeys(LR.Cfg, "barGradientEnabled", "barGradientDir", Apply, {
                start = function()
                    local mode = LR.Get("barColorMode")
                    if mode == "custom" then
                        local c = LR.Get("barColor")
                        return c.r or 1, c.g or 1, c.b or 1, 1
                    elseif mode == "accent" then
                        local r, g, b = EllesmereUI.GetAccentColor()
                        return r, g, b, 1
                    end
                    -- Quality: the Item Quality Color swatch's sample (Epic).
                    return QualitySample()
                end,
                setStart = function(r, g, b)
                    local p = LR.Cfg()
                    if not p then return end
                    p.barColor = { r = r, g = g, b = b }
                    p.barColorMode = "custom"
                    Apply()
                end,
                startNote = function()
                    if LR.Get("barColorMode") ~= "custom" then
                        return "The bar's color. Picking a color switches it to Custom Color."
                    end
                end,
                startModes = {
                    BarMode("accent", "Accent", "Follows the accent color", function()
                        local r, g, b = EllesmereUI.GetAccentColor()
                        return r, g, b, 1
                    end),
                    BarMode("quality", "Quality", "Follows each roll's item quality", QualitySample),
                },
                startCustom = function()
                    local c = LR.Get("barColor")
                    return c.r or 1, c.g or 1, c.b or 1, 1
                end,
                endModes = (EllesmereUI.GradientEndModes(LR.Cfg, "barGradientEndMode", Apply, { "accent" })),
                snapshot = function()
                    local p = LR.Cfg()
                    return p and EllesmereUI.KeySnapshot(p, Apply, "barGradientEnabled", "barGradientDir",
                        "barGradientColor", "barColor", "barColorMode", "barGradientEndMode")
                end,
            }) }
    end

    -- A three-dot popup row bound to a setting key, like Bind.
    local function CogRow(row, key, apply)
        row.get = function() return LR.Get(key) end
        row.set = function(v)
            local p = LR.Cfg()
            if not p then return end
            Look.Write(p, key, v)
            local fn = apply or LR.ApplyStyle
            fn()
        end
        return row
    end
    -- The popup's options; disabled locks it (default: while the frame is off).
    local function CogOpts(title, rows, disabled, disabledTooltip)
        return { title = title, minWidth = 300, rows = rows, gap = 9,
                 disabled = disabled or off, disabledTooltip = disabledTooltip or "Loot Roll Frame" }
    end
    -- A setting other rows grey out by: the page refreshes after a change.
    local function Restyle()
        LR.ApplyStyle()
        EllesmereUI:RefreshPage()
    end

    -- Width and Icon Size also size the Unlock Mode mover.
    local function Resized()
        LR.ApplyStyle()
        if EllesmereUI._unlockActive and EllesmereUI.RepositionBarToMover then
            EllesmereUI.RepositionBarToMover("EUI_LootRolls")
        end
    end

    ---------------------------------------------------------------------------
    --  LOOT ROLLS
    ---------------------------------------------------------------------------
    hdr, h = W:SectionHeader(parent, "LOOT ROLLS", y);  y = y - h
    EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EUI_LootRolls", disabled = off,
        disabledTooltip = "Loot Roll Frame" })

    local enableRow
    enableRow, h = W:DualRow(parent, y,
        { type = "toggle", text = "Enable Loot Roll Frame", undoReload = true,
          tooltip = TIP_ENABLE,
          getValue = function() return not off() end,
          setValue = function(v)
              local p = LR.Cfg()
              if not p then return end
              p.enabled = v
              LR.Apply()
              EllesmereUI:RefreshPage()
              if not v and LR.Suppressed() then
                  EllesmereUI:ShowConfirmPopup({
                      title = "Reload Required",
                      message = "Blizzard's loot roll popups come back after a reload. Until then, rolls keep showing in the Loot Roll Frame.",
                      confirmText = "Reload Now",
                      cancelText = "Later",
                      reload = true,
                  })
              end
          end },
        Bind({ type = "dropdown", text = "Grow Direction", values = GROW, order = GROW_ORDER }, "grow", LR.ApplyStyle)
    );  y = y - h
    AddPreviewEye(enableRow._leftRegion, LR, off)

    local autoRow
    autoRow, h = W:DualRow(parent, y,
        { type = "toggle", text = "Auto-Confirm Bind on Pickup Rolls", undoReload = true,
          tooltip = "Skips the bind on pickup confirmation after you roll Need or Greed (pick which in its settings). Turning it off needs a reload.",
          getValue = function() return LR.Get("autoConfirmBoP") end,
          setValue = function(v)
              local p = LR.Cfg()
              if not p then return end
              p.autoConfirmBoP = v
              EllesmereUI:RefreshPage()
              if v then
                  LR.ApplyAutoConfirm()
              elseif LR.AutoConfirmActive() then
                  EllesmereUI:ShowConfirmPopup({
                      title = "Reload Required",
                      message = "The bind on pickup confirmation comes back after a reload. Until then, rolls keep confirming on their own.",
                      confirmText = "Reload Now",
                      cancelText = "Later",
                      reload = true,
                  })
              end
          end },
        EllesmereUI.BlankRowCfg()
    ); y = y - h
    local function NoApply() end
    EllesmereUI.BuildInlineCog(autoRow._leftRegion, CogOpts("Auto-Confirm Settings", {
        CogRow({ type = "toggle", label = "Need" }, "autoConfirmNeed", NoApply),
        CogRow({ type = "toggle", label = "Greed" }, "autoConfirmGreed", NoApply),
    }, function() return not LR.Get("autoConfirmBoP") end, "Auto-Confirm Bind on Pickup Rolls"))

    _, h = W:Spacer(parent, y, 20);  y = y - h

    ---------------------------------------------------------------------------
    --  LAYOUT
    ---------------------------------------------------------------------------
    _, h = W:SectionHeader(parent, "LAYOUT", y);  y = y - h

    local row
    row, h = W:DualRow(parent, y,
        Bind({ type = "slider", text = "Width", min = 200, max = 800, step = 10 }, "width", Resized),
        Bind({ type = "slider", text = "Icon Size", min = 24, max = 64, step = 1 },
            "iconSize", Resized)
    );  y = y - h
    EllesmereUI.BuildInlineCog(row._rightRegion, CogOpts("Icon Settings", {
        CogRow({ type = "toggle", label = "Zoom Icons" }, "iconZoom"),
        CogRow({ type = "toggle", label = "Show Icon Border" },
            "iconBorder", Restyle),
        CogRow({ type = "toggle", label = "Show Item Level" },
            "showIlvl"),
    }))
    Swatches(row._rightRegion, "iconBorderColorMode", "iconBorderColor",
        function() return off() or not LR.Get("iconBorder") end, "Show Icon Border")

    row, h = W:DualRow(parent, y,
        Slider("spacing", "Spacing", 0, 20, 1, "Space between rows."),
        Slider("textSize", "Text Size", 8, 24, 1, "Size of the item names. The swatches color them.")
    );  y = y - h
    Swatches(row._rightRegion, "nameColorMode", "nameColor")

    _, h = W:Spacer(parent, y, 20);  y = y - h

    ---------------------------------------------------------------------------
    --  DISPLAY
    ---------------------------------------------------------------------------
    _, h = W:SectionHeader(parent, "DISPLAY", y);  y = y - h

    -- The three dots first: the swatches then land left of them.
    local function noTimer()
        return off() or LR.Get("timerPos") == "none"
    end
    -- The runtime's own list (its SharedMedia textures included), never a copy.
    local _, textureValues, textureOrder = LR.BarTextureTables()
    row, h = W:DualRow(parent, y,
        Bind({ type = "dropdown", text = "Bar Texture", values = textureValues, order = textureOrder }, "barTexture", LR.ApplyStyle),
        Bind({ type = "dropdown", text = "Timer Position", values = TIMER_POS, order = TIMER_POS_ORDER },
            "timerPos", Restyle)
    );  y = y - h
    -- Corner Radius (barCornerRadius, unset = square; 0 clears the key).
    local radiusRow = EllesmereUI.AuraRadiusRow(
        function() return LR.Get("barCornerRadius") or 0 end,
        function(v)
            local p = LR.Cfg()
            if not p then return end
            Look.Radius(p, v)
            LR.ApplyStyle()
        end,
        function() return not Look.BarRounds(LR) end)
    radiusRow.disabledTooltip = "This option requires the Solid, Glow or Shadow border style."
    EllesmereUI.BuildInlineCog(row._leftRegion, CogOpts("Bar Settings", {
        CogRow({ type = "slider", label = "Bar Height", min = 2, max = 40, step = 1 },
            "barHeight"),
        CogRow({ type = "toggle", label = "Show Bar Border" },
            "barBorder", Restyle),
        radiusRow,
    }))
    Swatches(row._leftRegion, "barColorMode", "barColor", nil, nil, BarGradient())
    EllesmereUI.BuildInlineCog(row._rightRegion, CogOpts("Timer Settings", {
        CogRow({ type = "dropdown", label = "Timer Format", values = TIMER_FORMAT, order = TIMER_FORMAT_ORDER },
            "timerFormat"),
        CogRow({ type = "slider", label = "Timer Size", min = 8, max = 24, step = 1 }, "timerSize"),
    }, noTimer, "Timer Position"))
    Swatches(row._rightRegion, "timerColorMode", "timerColor", noTimer, "Timer Position")

    -- The timer bar's border: its style and size, the swatches its color
    -- (barBorderStyle / barBorderSize / barBorderSizePx / barBorderColorMode /
    -- barBorderColor). All unset, the bar keeps its 1px black edge.
    local function noBarBorder() return off() or not LR.Get("barBorder") end
    local borderValues, borderOrder = EllesmereUI.GetBorderTextureDropdown()
    row, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Border Style", values = borderValues, order = borderOrder,
          undoAfter = LR.ApplyStyle,
          disabled = noBarBorder, disabledTooltip = "Show Bar Border",
          getValue = function() return LR.Get("barBorderStyle") or "solid" end,
          setValue = function(v)
              local p = LR.Cfg()
              if not p then return end
              Look.BorderStyle(p, v)
              Restyle()
          end },
        EllesmereUI.BorderPxSliderCfg(Look.BorderSizeSpec(LR, { text = "Border Size",
          disabled = noBarBorder, disabledTooltip = "Show Bar Border",
          apply = LR.ApplyStyle }))
    );  y = y - h
    Swatches(row._rightRegion, "barBorderColorMode", "barBorderColor", noBarBorder, "Show Bar Border",
        nil, { r = 0, g = 0, b = 0 })

    row, h = W:DualRow(parent, y,
        Bind({ type = "toggle", text = "Show BoP" },
            "showBop", Restyle),
        Bind({ type = "toggle", text = "Show BoE" },
            "showBoe", Restyle)
    );  y = y - h
    Swatches(row._leftRegion, "bopColorMode", "bopColor",
        function() return off() or not LR.Get("showBop") end, "Show BoP")
    Swatches(row._rightRegion, "boeColorMode", "boeColor",
        function() return off() or not LR.Get("showBoe") end, "Show BoE")

    _, h = W:Spacer(parent, y, 20);  y = y - h

    ---------------------------------------------------------------------------
    --  ROLL RESULTS
    ---------------------------------------------------------------------------
    _, h = W:SectionHeader(parent, "ROLL RESULTS", y);  y = y - h

    -- These also decide whether the loot history is listened to.
    local function Reapply()
        LR.Apply()
        EllesmereUI:RefreshPage()
    end
    -- Hide Row "On Any Pick" takes every row away before its roll ends: no
    -- winner to show, no result to wait out.
    local function leavesOnPick()
        return LR.Get("hideRow") == "pick"
    end
    local PICK_TIP = "This option is unavailable while Hide Row is set to On Any Pick."
    local function LockOnPick(cfg, requirement)
        cfg.disabled = function() return off() or leavesOnPick() or (requirement and requirement.locked()) end
        cfg.disabledTooltip = function()
            if off() then return "Loot Roll Frame" end
            if leavesOnPick() then return PICK_TIP end
            return requirement and requirement.name
        end
        return cfg
    end

    row, h = W:DualRow(parent, y,
        LockOnPick(Bind({ type = "toggle", text = "Show Winner" }, "showWinner", Reapply)),
        Bind({ type = "toggle", text = "Show Roll List",
               tooltip = TIP_ROLL_LIST },
               "showRollList", Reapply)
    );  y = y - h
    local winnerLock = LockOnPick({}, { name = "Show Winner",
        locked = function() return not LR.Get("showWinner") end })
    EllesmereUI.BuildInlineCog(row._leftRegion, CogOpts("Winner Settings", {
        CogRow({ type = "dropdown", label = "Position", values = WINNER_POS, order = WINNER_POS_ORDER }, "winnerPos"),
        CogRow({ type = "slider", label = "Size", min = 8, max = 24, step = 1 }, "winnerSize"),
    }, winnerLock.disabled, winnerLock.disabledTooltip))
    EllesmereUI.BuildInlineCog(row._rightRegion, CogOpts("Roll List Settings", {
        CogRow({ type = "slider", label = "Size", min = 8, max = 24, step = 1 }, "rollListSize"),
        CogRow({ type = "dropdown", label = "Growth", values = TIP_GROW, order = TIP_GROW_ORDER },
            "tipGrow"),
    }, function() return off() or not LR.Get("showRollList") end, "Show Roll List"))

    local delay = LockOnPick(Bind({ type = "slider", text = "Result Delay", min = 1, max = 30, step = 1,
        tooltip = "Hovering a finished roll keeps it up." }, "resultDelay"))
    _, h = W:DualRow(parent, y,
        Bind({ type = "dropdown", text = "Hide Row", values = HIDE_ROW, order = HIDE_ROW_ORDER,
               tooltip = "When to hide a roll after you pick.\n\nAfter the Roll Ends: Hidden once everyone has picked and the Result Delay has passed.\nOn Any Pick: Hidden as soon as you pick.\nOn Pass or After Roll: Hidden as soon as you pass. Need and Greed are hidden after the roll ends." },
            "hideRow", Reapply),
        delay
    );  y = y - h

    _, h = W:DualRow(parent, y,
        Bind({ type = "toggle", text = "Show Roll Counts" },
            "showCounts", Reapply),
        Bind({ type = "toggle", text = "Hide Unavailable Roll Options",
               tooltip = "Hides the roll buttons an item does not allow, instead of graying them out." },
            "onlyAvailable", LR.ApplyStyle)
    );  y = y - h

    return math.abs(y)
end
