if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Chat_Options.lua
--
--  Options page for EllesmereUI Chat: visibility, background opacity/color,
--  top accent line.
-------------------------------------------------------------------------------
local ns = EllesmereUI._ModuleNS["EllesmereUIChat"]  -- module namespace (published by the module at its load)
if not ns then return end  -- module disabled: no options page
local ECHAT = ns.ECHAT

-- The panel border's look picks over the chat table t. The DISPLAY rows and
-- the Appearance look controls (EUI_Appearance_Adapters_Skins.lua) call
-- these, so a pick from either place writes the same keys.
local Look = {}
ns.ECHAT_Look = Look
function Look.Radius(t, v) t.panelCornerRadius = v end
-- A style pick clears the offsets and shifts; a style with a select color
-- (Pixels grey) seeds the custom color (the color mode is kept, every other
-- style keeps its color). It lands on the style's default step, so an exact
-- pixel size paired with the old step is cleared (false, not nil: the clear
-- must travel through mirror sync).
function Look.BorderStyle(t, v)
    t.panelBorderTexture = v
    t.panelBorderOffsetX, t.panelBorderOffsetY = nil, nil
    t.panelBorderShiftX, t.panelBorderShiftY = nil, nil
    local selC = EllesmereUI.GetBorderSelectColor(v)
    if selC then t.panelBorderColor = selC end
    if t.panelBorderThicknessPx then t.panelBorderThicknessPx = false end
    local defSize = EllesmereUI.GetBorderDefaultSize("chat", v)
        or EllesmereUI.GetBorderTextureDefaultThickness(v)
    -- Unregistered SharedMedia borders default to the NUMBER 1; this key stores labels.
    if type(defSize) == "number" then defSize = EllesmereUI.BORDER_LABEL_OF_STEP[defSize] or "thin" end
    if defSize then t.panelBorderThickness = defSize end
end
-- Border Size in exact pixels (EllesmereUI.BorderPxSliderCfg) over the
-- panelBorderThickness label (the step the panel renders with; anything
-- unknown = thin) and its panelBorderThicknessPx companion. get returns the
-- chat table; extra: the row's own fields.
function Look.BorderSizeSpec(get, extra)
    local spec = extra or {}
    spec.getStep = function() return EllesmereUI.BORDER_STEP_OF_LABEL[get().panelBorderThickness or "none"] or 1 end
    spec.setStep = function(step) get().panelBorderThickness = EllesmereUI.BORDER_LABEL_OF_STEP[step] end
    spec.getTex = function() return get().panelBorderTexture or "solid" end
    spec.getPx = function() return get().panelBorderThicknessPx end
    spec.setPx = function(v) get().panelBorderThicknessPx = v end
    return spec
end
-- A color mode swatch's pick, and a Custom color pick (which selects Custom).
function Look.SetBorderMode(t, mode) t.panelBorderColorMode = mode end
function Look.SetBorderCustom(t, r, g, b, a)
    t.panelBorderColor = { r = r, g = g, b = b }
    t.panelBorderOpacity = a
    t.panelBorderColorMode = "custom"
end

-- Page reuse: the frames this file builds go through the options frame pool
-- (EllesmereUI_FramePool.lua, the options addon's first file), which hands a
-- kept page its previous build's frames back reset to new; on any other
-- parent it is the plain CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    if not EllesmereUI or not EllesmereUI.RegisterModule then return end
    if not ECHAT then return end

    local function DB()
        local d = _G._ECHAT_DB
        if d and d.profile and d.profile.chat then
            return d.profile.chat
        end
        return {}
    end
    local function Cfg(k)    return DB()[k]  end
    local function Set(k, v) DB()[k] = v     end

    local function RefreshAll()
        if ECHAT.ApplyBackground  then ECHAT.ApplyBackground()  end
        if ECHAT.ApplyFonts       then ECHAT.ApplyFonts()       end
        if ECHAT.RefreshVisibility then ECHAT.RefreshVisibility() end
        if ECHAT.ApplyChatBar     then ECHAT.ApplyChatBar()     end
    end

    local function BuildPage(pageName, parent, yOffset)
        local W  = EllesmereUI.Widgets
        local PP = EllesmereUI.PanelPP
        local y  = yOffset
        local _, h

        if EllesmereUI.ClearContentHeader then EllesmereUI:ClearContentHeader() end
        parent._showRowDivider = true

        local isChat = pageName == "Chat"
        local isTabs = pageName == "Tabs"
        local isSidebar = pageName == "Sidebar"

        -- Stock styles (Blizzard Style / Classic WoW UI) reveal Blizzard's own
        -- chat frame art and input box: the panel background, panel border and
        -- input layout rows only apply to the EllesmereUI look and hide there.
        -- Blizzard Style also shows Blizzard's own tabs (no Tabs page; a deep
        -- link lands on the banner alone); Classic keeps the tab typography.
        local BS = EllesmereUI.BlizzStyle
        local STOCK = BS and BS.Get("chat")
        -- WoW Forever (Blizzard Style's Forever variant) draws its own panel,
        -- input box and ghost tabs: the panel fill, input height and tab
        -- typography come back; every other stock gate stays.
        local FV = STOCK and BS.Forever("chat")
        if isTabs and STOCK then
            y = BS.Note(parent, y, "chat")
            if BS.Active("chat") == "blizzard" and not FV then isTabs = false end
        end

        if isChat then

        -- Chat position is an EUI unlock element now; the old Edit Mode
        -- reposition banner and its Force Chat on Screen link are gone.

        -- -- DISPLAY -----------------------------------------------------------
        local hdr
        hdr, h = W:SectionHeader(parent, "DISPLAY", y); y = y - h
        EllesmereUI.BuildSectionUnlockJump(hdr, { key = "ECHAT_MainChat" })
        if BS then y = BS.Note(parent, y, "chat") end

        -- Row 1: Visibility (one control; no mouseover for chat frames) | Lock Main Chat Size
        _, h = EllesmereUI.BuildVisibilityRow(W, parent, y,
            { getStore = DB, legacyKey = "visibility",
              caps = { partyIncludesRaid = false, noMouseover = true, luaDragonriding = true },
              onChanged = function()
                  if ECHAT.ResetIdleTimer then ECHAT.ResetIdleTimer() end
                  if ECHAT.ApplyIdleFadeHoverMotion then ECHAT.ApplyIdleFadeHoverMotion() end
                  RefreshAll()
              end,
              onOptionChanged = RefreshAll },
            { type="toggle", text="Lock Main Chat Size",
              getValue=function() return Cfg("lockChatSize") or false end,
              setValue=function(v)
                  Set("lockChatSize", v)
                  if ECHAT.ApplyLockChatSize then ECHAT.ApplyLockChatSize() end
              end })
        y = y - h

        -- Row 2: Background Opacity (+ inline color swatch) | Background
        -- Texture (Unit Frames bar texture catalogue incl. SharedMedia, with
        -- per-item texture preview backgrounds). Stock styles: Blizzard's own
        -- background (its tab menu's Background swatch sets it); WoW Forever
        -- fills its framed boxes with these.
        if not STOCK or FV then
        if ECHAT.RefreshBgTextureCatalogue then ECHAT.RefreshBgTextureCatalogue() end
        local btValues, btOrder = {}, {}
        do
            local texNames = ns.chatBgTextureNames or {}
            for _, key in ipairs(ns.chatBgTextureOrder or {}) do
                if key ~= "---" then
                    btValues[key] = texNames[key] or key
                    btOrder[#btOrder + 1] = key
                end
            end
            local texLookup = ns.chatBgTextures or {}
            btValues._menuOpts = {
                itemHeight = 28,
                background = function(key)
                    return texLookup[key]
                end,
            }
        end
        local bgRow
        bgRow, h = W:DualRow(parent, y,
            { type="slider", text="Background Opacity",
              min = 0, max = 1, step = 0.05,
              getValue=function() return Cfg("bgAlpha") or 0.65 end,
              setValue=function(v) Set("bgAlpha", v); RefreshAll() end },
            { type="dropdown", text="Background Texture",
              values=btValues, order=btOrder,
              getValue=function() return Cfg("bgTexture") or "none" end,
              setValue=function(v) Set("bgTexture", v); RefreshAll() end })
        -- The background's Gradient (the parent's gradient swatch, left of the
        -- color): from the background color to the Gradient color, both at the
        -- Background Opacity. WoW Forever's look fills its framed boxes flat.
        local function ApplyBg()
            if ECHAT.ApplyBackground then ECHAT.ApplyBackground() end
        end
        local bgGradient = { tooltip = "Gradient",
            disabled = STOCK and function() return true end or nil,
            disabledTooltip = STOCK and BS.Label("chat") or nil, requireState = "disabled",
            getValue = function()
                local c = Cfg("bgGradientColor")
                if c then return c.r, c.g, c.b end
                return 0.20, 0.20, 0.80
            end,
            setValue = function(r, g, b)
                Set("bgGradientColor", { r = r, g = g, b = b })
                ApplyBg()
            end,
            gradientPicker = EllesmereUI.GradientPickerKeys(DB, "bgGradientEnabled", "bgGradientDir", ApplyBg, {
                start = function()
                    return (Cfg("bgR") or 0.03), (Cfg("bgG") or 0.045), (Cfg("bgB") or 0.05)
                end,
                setStart = function(r, g, b)
                    Set("bgR", r); Set("bgG", g); Set("bgB", b)
                    ApplyBg()
                end,
                snapshot = function()
                    return EllesmereUI.KeySnapshot(DB(), ApplyBg, "bgGradientEnabled", "bgGradientDir",
                        "bgGradientColor", "bgR", "bgG", "bgB")
                end,
            }) }
        -- The Gradient, then the background color: dimmed while the Gradient is on;
        -- a click then turns it off.
        EllesmereUI.BuildInlineSwatches(bgRow._leftRegion, {
            bgGradient,
            { hasAlpha = false,
              getValue = function()
                  return (Cfg("bgR") or 0.03), (Cfg("bgG") or 0.045), (Cfg("bgB") or 0.05)
              end,
              setValue = function(r, g, b)
                  Set("bgR", r); Set("bgG", g); Set("bgB", b)
                  RefreshAll()
              end },
        })
        y = y - h
        end -- not STOCK or FV

        -- Row 3: Font (+ cog: Outline Mode) | Font Size
        do
            local fontValues, fontOrder = EllesmereUI.BuildFontDropdownData()
            local fontRow
            fontRow, h = W:DualRow(parent, y,
                { type="dropdown", text="Font", undoReload=true,  -- its Outline Mode cog too
                  values=fontValues, order=fontOrder,
                  getValue=function() return Cfg("font") or "__global" end,
                  setValue=function(v)
                      Set("font", v)
                      EllesmereUI:ShowConfirmPopup({
                          title       = "Reload Required",
                          message     = "Font changed. A UI reload is needed to apply the new font.",
                          confirmText = "Reload Now",
                          cancelText  = "Later",
                          reload      = true,
                      })
                  end },
                { type="slider", text="Font Size",
                  tooltip="Applies to every chat window; per-window sizes reset at next login.",
                  min = 8, max = 27, step = 1,
                  getValue=function()
                      if Cfg("chatFontSize") then return Cfg("chatFontSize") end
                      local cf = _G.ChatFrame1
                      if cf and cf.GetFont then
                          local _, fh = cf:GetFont()
                          if fh and fh > 0 then return math.floor(fh + 0.5) end
                      end
                      return 14
                  end,
                  setValue=function(v)
                      Set("chatFontSize", v)
                      if ECHAT.ApplyChatFontSize then ECHAT.ApplyChatFontSize(v) end
                  end })
            -- Cog for Outline Mode
            do
                local rrgn = fontRow._leftRegion
                local outlineValues = {
                    ["__global"] = { text = "EUI Global Default" },
                    ["none"]     = { text = "Drop Shadow" },
                    ["outline"]  = { text = "Outline" },
                    ["thick"]    = { text = "Thick Outline" },
                }
                local outlineOrder = { "__global", "none", "outline", "thick" }
                EllesmereUI.BuildInlineCog(rrgn, {
                    title = "Font Settings",
                    rows = {
                        { type="dropdown", label="Outline Mode",
                          values=outlineValues, order=outlineOrder,
                          get=function() return Cfg("outlineMode") or "__global" end,
                          set=function(v)
                              Set("outlineMode", v)
                              EllesmereUI:ShowConfirmPopup({
                                  title       = "Reload Required",
                                  message     = "Outline mode changed. A UI reload is needed to apply.",
                                  confirmText = "Reload Now",
                                  cancelText  = "Later",
                                  reload      = true,
                              })
                          end },
                        { type="slider", label="Line Spacing", min=0, max=10, step=1,
                          get=function() return Cfg("lineSpacing") or 0 end,
                          set=function(v)
                              Set("lineSpacing", v)
                              if ECHAT.ApplyFonts then ECHAT.ApplyFonts() end
                          end },
                    },
                })
            end
        end
        y = y - h

        -- Outer panel border. Without the extended background, visible tabs get
        -- matching individual borders instead of outlining empty tab-strip space.
        -- Stock styles: Blizzard's own frame border.
        if not STOCK then
            local texValues, texOrder = EllesmereUI.GetBorderTextureDropdown()
            local borderRow
            borderRow, h = W:DualRow(parent, y,
                { type="dropdown", text="Border Style",
                  values=texValues, order=texOrder,
                  getValue=function() return Cfg("panelBorderTexture") or "solid" end,
                  setValue=function(v)
                      Look.BorderStyle(DB(), v)
                      if ECHAT.ApplyExtendedBackground then ECHAT.ApplyExtendedBackground() end
                      -- Rebuild: the offset row below exists only for a textured style.
                      EllesmereUI:RefreshPage(true)
                  end },
                EllesmereUI.BorderPxSliderCfg(Look.BorderSizeSpec(DB, { text="Border Size", trackWidth=120,
                  apply=function()
                      if ECHAT.ApplyExtendedBackground then ECHAT.ApplyExtendedBackground() end
                  end })))
            y = y - h

            -- Width Offset | Height Offset: a textured style's outward offsets in their
            -- own row (Solid has none). Same registry row the panel renders with:
            -- "chat" + the thickness label as sizeKey.
            do
                local pTex = Cfg("panelBorderTexture")
                if pTex and pTex ~= "" and pTex ~= "solid" then
                    local ocfgL, ocfgR = EllesmereUI.BorderOffsetRowCfgs{
                        addonKey = "chat",
                        getTex=function() return Cfg("panelBorderTexture") or "solid" end,
                        getStep=function() return EllesmereUI.BORDER_STEP_OF_LABEL[Cfg("panelBorderThickness") or "none"] or 1 end,
                        getSizeKey=function() return Cfg("panelBorderThickness") or "none" end,
                        getPx=function() return Cfg("panelBorderThicknessPx") end,
                        getX=function() return Cfg("panelBorderOffsetX") end,
                        setX=function(v) Set("panelBorderOffsetX", v) end,
                        getY=function() return Cfg("panelBorderOffsetY") end,
                        setY=function(v) Set("panelBorderOffsetY", v) end,
                        apply=function()
                            if ECHAT.ApplyExtendedBackground then ECHAT.ApplyExtendedBackground() end
                        end }
                    _, h = W:DualRow(parent, y, ocfgL, ocfgR)
                    y = y - h
                end
            end

            -- Border options cog on Border Style (Corner Radius, Show Behind,
            -- shifts). The Corner Radius rounds the whole panel (the chat
            -- windows, the band behind the tabs, the sidebar and the borders)
            -- with or without a border; a style that does not round greys it.
            do
                local rgn = borderRow._leftRegion
                local radiusRow = EllesmereUI.AuraRadiusRow(
                    function() return Cfg("panelCornerRadius") or 0 end,
                    function(v)
                        Look.Radius(DB(), v)
                        if ECHAT.ApplyExtendedBackground then ECHAT.ApplyExtendedBackground() end
                    end,
                    function()
                        local tex = Cfg("panelBorderTexture")
                        return not EllesmereUI.RoundedStyleOK((tex == nil or tex == "") and "solid" or tex)
                    end)
                radiusRow.disabledTooltip = "This option requires the Solid, Glow or Shadow border style."
                radiusRow.rawTooltip = true
                EllesmereUI.BuildInlineCog(rgn, {
                    anchorTo = rgn._control,
                    title = "Border Options",
                    captureRegion = rgn,
                    rows = {
                        radiusRow,
                        { type="toggle", label="Show Behind",
                          get=function() return Cfg("panelBorderBehind") or false end,
                          set=function(v)
                              Set("panelBorderBehind", v)
                              if ECHAT.ApplyExtendedBackground then ECHAT.ApplyExtendedBackground() end
                          end },
                        { type="slider", label="Shift X", min=-10, max=10, step=1,
                          get=function()
                              local v = Cfg("panelBorderShiftX")
                              if v ~= nil then return v end
                              local _, _, value = EllesmereUI.GetBorderDefaults("chat",
                                  Cfg("panelBorderTexture") or "solid",
                                  Cfg("panelBorderThickness") or "none")
                              return value
                          end,
                          set=function(v)
                              Set("panelBorderShiftX", v == 0 and nil or v)
                              if ECHAT.ApplyExtendedBackground then ECHAT.ApplyExtendedBackground() end
                          end },
                        { type="slider", label="Shift Y", min=-10, max=10, step=1,
                          get=function()
                              local v = Cfg("panelBorderShiftY")
                              if v ~= nil then return v end
                              local _, _, _, value = EllesmereUI.GetBorderDefaults("chat",
                                  Cfg("panelBorderTexture") or "solid",
                                  Cfg("panelBorderThickness") or "none")
                              return value
                          end,
                          set=function(v)
                              Set("panelBorderShiftY", v == 0 and nil or v)
                              if ECHAT.ApplyExtendedBackground then ECHAT.ApplyExtendedBackground() end
                          end },
                    },
                })
            end

            -- The border's Gradient (the parent's gradient swatch, leftmost):
            -- from the border color (Custom, Accent or Class) to the Gradient
            -- color, at the border's opacity, painted by the border engine for
            -- the styles that have one.
            local function ApplyPanelBorder()
                if ECHAT.ApplyExtendedBackground then ECHAT.ApplyExtendedBackground() end
            end
            local function PanelBorderMode() return Cfg("panelBorderColorMode") or "custom" end
            -- Selects a color mode: the row's swatches and the picker's Start chips.
            local function PanelBorderSetMode(mode)
                Look.SetBorderMode(DB(), mode)
                ApplyPanelBorder()
                EllesmereUI:RefreshPage()
            end
            local function PanelBorderStart()
                local mode = PanelBorderMode()
                local a = Cfg("panelBorderOpacity")
                if a == nil then a = mode == "custom" and 0.18 or 0.5 end
                if mode == "accent" then
                    local r, g, b = EllesmereUI.GetAccentColor()
                    return r, g, b, a
                elseif mode == "class" then
                    local _, class = UnitClass("player")
                    local c = EllesmereUI.GetRawClassColor(class) or { r = 1, g = 1, b = 1 }
                    return c.r, c.g, c.b, a
                end
                local c = Cfg("panelBorderColor") or { r=1, g=1, b=1 }
                return c.r, c.g, c.b, a
            end
            local function PanelBorderNoPainter()
                local tex = Cfg("panelBorderTexture")
                return EllesmereUI.GetBorderGradientPainter((tex ~= nil and tex ~= "") and tex or "solid") == nil
            end
            local function PanelBorderNoSize()
                return (EllesmereUI.BORDER_STEP_OF_LABEL[Cfg("panelBorderThickness") or "none"] or 1) <= 0
            end
            local borderGradient = { tooltip = "Gradient",
                disabled = function() return PanelBorderNoSize() or PanelBorderNoPainter() end,
                disabledTooltip = function()
                    if PanelBorderNoPainter() then
                        return EllesmereUI.BORDER_GRADIENT_STYLES_TIP
                    end
                    return "This option requires a Border Size above 0."
                end,
                rawTooltip = true,
                getValue = function()
                    local c = Cfg("panelBorderGradientColor")
                    if c then return c.r, c.g, c.b end
                    return 0.20, 0.20, 0.80
                end,
                setValue = function(r, g, b)
                    Set("panelBorderGradientColor", { r = r, g = g, b = b })
                    ApplyPanelBorder()
                end,
                gradientPicker = EllesmereUI.GradientPickerKeys(DB, "panelBorderGradientEnabled",
                    "panelBorderGradientDir", ApplyPanelBorder, {
                        start = PanelBorderStart,
                        setStart = function(r, g, b, a)
                            local switched = PanelBorderMode() ~= "custom"
                            Set("panelBorderColor", { r = r, g = g, b = b })
                            -- An unset opacity reads 0.18 under Custom Color: that
                            -- default is not written (the Custom chip passes it back).
                            if not (Cfg("panelBorderOpacity") == nil and a and math.abs(a - 0.18) < 0.0005) then
                                Set("panelBorderOpacity", a)
                            end
                            Set("panelBorderColorMode", "custom")
                            ApplyPanelBorder()
                            if switched then EllesmereUI:RefreshPage() end
                        end,
                        startHasAlpha = true,
                        startNote = function()
                            local mode = PanelBorderMode()
                            if mode == "accent" then return "Accent Color. Picking a color switches the border to Custom Color." end
                            if mode == "class" then return "Class Colored. Picking a color switches the border to Custom Color." end
                        end,
                        -- Start's chips: the row's Accent and Class swatches, in the row's order.
                        startModes = {
                            { id = "accent", label = "Accent", follows = "Follows the accent color",
                              on = function() return PanelBorderMode() == "accent" end,
                              set = function() PanelBorderSetMode("accent") end,
                              color = function() return EllesmereUI.GetAccentColor() end },
                            { id = "class", label = "Class", follows = "Follows your class color",
                              on = function() return PanelBorderMode() == "class" end,
                              set = function() PanelBorderSetMode("class") end,
                              color = function()
                                  local _, class = UnitClass("player")
                                  local c = EllesmereUI.GetRawClassColor(class) or { r = 1, g = 1, b = 1 }
                                  return c.r, c.g, c.b
                              end },
                        },
                        -- The Custom Color as stored (its swatch's color), also while on a mode.
                        startCustom = function()
                            local c = Cfg("panelBorderColor") or { r=1, g=1, b=1 }
                            return c.r, c.g, c.b, Cfg("panelBorderOpacity") or 0.18
                        end,
                        -- End's chips: the Gradient's end follows the same colors
                        -- (panelBorderGradientEndMode, unset = the picked color).
                        endModes = EllesmereUI.GradientEndModes(DB, "panelBorderGradientEndMode", ApplyPanelBorder,
                            { "accent", "class" }, nil, { class = "Follows your class color" }),
                        snapshot = function()
                            return EllesmereUI.KeySnapshot(DB(), function()
                                ApplyPanelBorder()
                                EllesmereUI:RefreshPage()
                            end, "panelBorderGradientEnabled", "panelBorderGradientDir", "panelBorderGradientColor",
                                "panelBorderGradientEndMode", "panelBorderColor", "panelBorderOpacity",
                                "panelBorderColorMode")
                        end,
                    }) }

            -- Gradient, then the Custom, Accent and Class selectors beside Border Size.
            -- The modes dim while the Gradient is on; a click then turns it off.
            local function ModeAlpha(mode)
                return function() return PanelBorderMode() == mode and 1 or 0.3 end
            end
            EllesmereUI.BuildInlineSwatches(borderRow._rightRegion, {
                borderGradient,
                { tooltip = "Custom Color", hasAlpha = true,
                  getValue = function()
                      local c = Cfg("panelBorderColor") or { r=1, g=1, b=1 }
                      return c.r, c.g, c.b, Cfg("panelBorderOpacity") or 0.18
                  end,
                  setValue = function(r, g, b, a)
                      Look.SetBorderCustom(DB(), r, g, b, a)
                      if ECHAT.ApplyExtendedBackground then ECHAT.ApplyExtendedBackground() end
                  end,
                  onClick = function(self)
                      if (Cfg("panelBorderColorMode") or "custom") ~= "custom" then
                          PanelBorderSetMode("custom")
                          return
                      end
                      if self._eabOrigClick then self._eabOrigClick(self) end
                  end,
                  refreshAlpha = ModeAlpha("custom") },
                { tooltip = "Accent Color", hasAlpha = false,
                  getValue = function() return EllesmereUI.GetAccentColor() end,
                  setValue = function() end,
                  onClick = function() PanelBorderSetMode("accent") end,
                  refreshAlpha = ModeAlpha("accent") },
                { tooltip = "Class Color", hasAlpha = false,
                  getValue = function()
                      local _, class = UnitClass("player")
                      local c = EllesmereUI.GetRawClassColor(class) or { r = 1, g = 1, b = 1 }
                      return c.r, c.g, c.b
                  end,
                  setValue = function() end,
                  onClick = function() PanelBorderSetMode("class") end,
                  refreshAlpha = ModeAlpha("class") },
            })
        end -- not STOCK

        -- WoW Forever: the frame its kit draws round the panel, input box,
        -- tabs and sidebar buttons (Slim Textured, Blizzard's live art, is the
        -- default and reads for an unset value; each pick is saved). Latched
        -- with the look, so picking another kind than the latched one asks
        -- for a reload; a kind this client has no art for draws Slim
        -- (EllesmereUI.ForeverBorderKind). Odd last slot of the section.
        if FV then
            _, h = W:DualRow(parent, y,
                { type="dropdown", text="Border Style", undoDeep=true,
                  tooltip="Applies after a UI reload.",
                  values = { slim = "Slim", textured = "Slim Textured", heavy = "Heavy Bronze" },
                  order  = { "slim", "textured", "heavy" },
                  getValue=function()
                      local v = Cfg("foreverBorder")
                      return (v == "slim" or v == "heavy") and v or "textured"
                  end,
                  setValue=function(v)
                      Set("foreverBorder", v)
                      if EllesmereUI.ForeverBorderKind(v) == ns.ChatFvKind() then return end
                      EllesmereUI:ShowConfirmPopup({
                          title       = "Reload Required",
                          message     = "Border Style changed. A UI reload is needed to apply it.",
                          confirmText = "Reload Now",
                          cancelText  = "Later",
                          reload      = true,
                      })
                  end },
                EllesmereUI.BlankRowCfg())
            y = y - h
        end

        -- -- LOOT MESSAGES -----------------------------------------------------
        _, h = W:SectionHeader(parent, "LOOT MESSAGES", y); y = y - h
        local lootRow
        lootRow, h = W:DualRow(parent, y,
            { type="toggle", text="Only Show Roll Results",
              tooltip="In dungeons and raids, only shows the result of each loot roll in chat.",
              getValue=function() return Cfg("lootRollResultsOnly") == true end,
              setValue=function(v)
                  Set("lootRollResultsOnly", v)
                  ECHAT.ApplyLootFilter()
                  EllesmereUI:RefreshPage()
              end },
            EllesmereUI.BlankRowCfg())
        -- Cog for Only Show Roll Results
        EllesmereUI.BuildInlineCog(lootRow._leftRegion, {
            disabled = function() return Cfg("lootRollResultsOnly") ~= true end,
            disabledTooltip = "Only Show Roll Results",
            title = "Roll Messages",
            rows = {
                { type="toggle", label="Show Dropped Items",
                  tooltip="Also shows each item as its roll starts.",
                  get=function() return Cfg("lootRollShowDrops") == true end,
                  set=function(v) Set("lootRollShowDrops", v) end },
            },
        })
        y = y - h

        -- -- IDLE FADE ---------------------------------------------------------
        _, h = W:SectionHeader(parent, "IDLE FADE", y); y = y - h

        -- Row 1: Enable Idle Fade | Fade Delay
        _, h = W:DualRow(parent, y,
            { type="toggle", text="Enable Idle Fade",
              getValue=function() return Cfg("idleFadeEnabled") ~= false end,
              setValue=function(v)
                  Set("idleFadeEnabled", v)
                  if ECHAT.ResetIdleTimer then ECHAT.ResetIdleTimer() end
                  if ECHAT.ApplyIdleFadeHoverMotion then ECHAT.ApplyIdleFadeHoverMotion() end
                  EllesmereUI:RefreshPage()
              end },
            { type="slider", text="Fade Delay",
              min = 5, max = 30, step = 1,
              disabled=function() return Cfg("idleFadeEnabled") == false end,
              disabledTooltip="Enable Idle Fade",
              getValue=function() return Cfg("idleFadeDelay") or 15 end,
              setValue=function(v)
                  Set("idleFadeDelay", v)
                  if ECHAT.ResetIdleTimer then ECHAT.ResetIdleTimer() end
              end });  y = y - h

        -- Row 2: Fade Strength | Also Wake On (checkbox dropdown over the
        -- placeholder, which keeps the label, tooltip and disabled state; its
        -- getter reads every key the checklist writes, so the Spec Overrides
        -- gold walk marks the slot while one of them is overridden)
        local wakeRow
        wakeRow, h = W:DualRow(parent, y,
            { type="slider", text="Fade Strength",
              min = 0, max = 100, step = 1,
              disabled=function() return Cfg("idleFadeEnabled") == false end,
              disabledTooltip="Enable Idle Fade",
              getValue=function() return Cfg("idleFadeStrength") or 40 end,
              setValue=function(v)
                  Set("idleFadeStrength", v)
                  if ECHAT.ResetIdleTimer then ECHAT.ResetIdleTimer() end
              end },
            { type="dropdown", text="Also Wake On",
              values={ __placeholder = "..." }, order={ "__placeholder" },
              getValue=function()
                  local t = Cfg("idleFadeWake")
                  if t then
                      local groups = ECHAT.IDLE_WAKE_GROUPS
                      for i = 1, groups and #groups or 0 do local _ = t[groups[i].key] end
                  end
                  return "__placeholder"
              end,
              setValue=function() end,
              disabled=function() return Cfg("idleFadeEnabled") == false end,
              disabledTooltip="Enable Idle Fade" });  y = y - h
        if not EllesmereUI._prebuilding then
            local rgn = wakeRow._rightRegion
            if rgn._control then rgn._control:Hide() end
            local wakeItems = {}
            for _, g in ipairs(ECHAT.IDLE_WAKE_GROUPS or {}) do
                wakeItems[#wakeItems + 1] = { key = g.key, label = g.label }
            end
            local wakeDD, wakeRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2, wakeItems,
                function(key)
                    local t = Cfg("idleFadeWake")
                    return t and t[key] == true or false
                end,
                function(key, v)
                    local t = Cfg("idleFadeWake")
                    if not t then t = {}; Set("idleFadeWake", t) end
                    t[key] = v and true or nil
                    if ECHAT.ApplyIdleFadeWake then ECHAT.ApplyIdleFadeWake() end
                end,
                nil, nil, nil, nil, nil,
                -- notifyWrites: a tick inside a Spec or Conditional Override
                -- session is captured as it happens, under this row's name
                { undo = true, noAllLabel = true, notifyWrites = true,
                  disabled = function() return Cfg("idleFadeEnabled") == false end,
                  disabledTooltip = "Enable Idle Fade" })
            EllesmereUI.PanelPP.Point(wakeDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = wakeDD
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(wakeRefresh)
        end

        end -- isChat

        -- -- SIDEBAR -----------------------------------------------------------
        if isSidebar then
        _, h = W:SectionHeader(parent, "SIDEBAR", y); y = y - h
        if STOCK then y = BS.Note(parent, y, "chat") end

        -- Row 1: Sidebar Visibility (+ cog) | Sidebar Background
        local sidebarVisValues = {
            always    = { text = "Always" },
            mouseover = { text = "Mouseover" },
            never     = { text = "Never" },
        }
        local sidebarVisOrder = { "always", "mouseover", "never" }
        local SIDEBAR_ICON_LABELS = {
            showFriends    = "Friends",
            showGuild      = "Guild",
            showCommunities = "Communities",
            showDurability = "Durability",
            showCopy       = "Copy Chat",
            showPortals    = "M+ Portals",
            showVoice      = "Voice/Channels",
            showChatMenu   = "Chat Menu",
            showSettings   = "Settings",
        }
        -- Chain icons listed in the user's saved order (drag rows to reorder);
        -- Scroll is pinned to the sidebar bottom, so its row is fixed.
        local sidebarIconItems = {}
        local sidebarOrderedKeys = ECHAT.ResolveSidebarIconOrder and ECHAT.ResolveSidebarIconOrder()
            or { "showFriends", "showGuild", "showDurability", "showCopy", "showPortals", "showVoice", "showSettings" }
        for _, k in ipairs(sidebarOrderedKeys) do
            sidebarIconItems[#sidebarIconItems + 1] = { key = k, label = SIDEBAR_ICON_LABELS[k] }
        end
        sidebarIconItems[#sidebarIconItems + 1] = { key = "showScroll", label = "Scroll to Bottom", fixed = true }
        local sidebarRow
        sidebarRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Sidebar Visibility",
              values=sidebarVisValues, order=sidebarVisOrder,
              getValue=function() return Cfg("sidebarVisibility") or "always" end,
              setValue=function(v)
                  Set("sidebarVisibility", v)
                  if ECHAT.ApplySidebarVisibility then ECHAT.ApplySidebarVisibility() end
              end },
            -- Classic WoW UI and WoW Forever draw nothing behind the column;
            -- Blizzard Style's column backdrop follows this toggle.
            (function(cfg)
                if STOCK and (BS.Active("chat") == "classic" or FV) then BS.Gate("chat", cfg) end
                return cfg
            end)({ type="toggle", text="Hide Sidebar Background",
              getValue=function() return Cfg("hideSidebarBg") or false end,
              setValue=function(v)
                  Set("hideSidebarBg", v)
                  if ECHAT.ApplySidebarBackground then ECHAT.ApplySidebarBackground() end
              end }))
        -- Cog for Sidebar Visibility
        do
            local lrgn = sidebarRow._leftRegion
            EllesmereUI.BuildInlineCog(lrgn, {
                title = "Sidebar Settings",
                rows = {
                    { type="toggle", label="Show Sidebar on Right",
                      get=function() return Cfg("sidebarRight") or false end,
                      set=function(v)
                          Set("sidebarRight", v)
                          if ECHAT.ApplySidebarPosition then ECHAT.ApplySidebarPosition() end
                      end },
                },
            })
        end
        y = y - h

        local sidebarLayoutRow
        sidebarLayoutRow, h = W:DualRow(parent, y,
            { type="slider", text="Sidebar Width", min=30, max=100, step=1,
              getValue=function()
                  return Cfg("sidebarWidth") or (ECHAT.SidebarWidthDefault and ECHAT.SidebarWidthDefault() or 40)
              end,
              setValue=function(v)
                  Set("sidebarWidth", v)
                  if ECHAT.ApplySidebarWidth then ECHAT.ApplySidebarWidth() end
              end },
            { type="toggle", text="Separate Sidebar",
              getValue=function() return Cfg("sidebarSeparate") or false end,
              setValue=function(v)
                  Set("sidebarSeparate", v)
                  if ECHAT.ApplySidebarPosition then ECHAT.ApplySidebarPosition() end
                  if ECHAT.ApplyExtendedBackground then ECHAT.ApplyExtendedBackground() end
                  EllesmereUI:RefreshPage()
              end })
        do
            local lrgn = sidebarLayoutRow._rightRegion
            EllesmereUI.BuildInlineCog(lrgn, {
                disabled = function() return not Cfg("sidebarSeparate") end,
                disabledTooltip = "Separate Sidebar",
                title="Separate Sidebar",
                rows={
                    { type="slider", pixel=true, label="Sidebar Spacing",
                      min=0, max=30, step=1,
                      get=function() return Cfg("sidebarSeparateSpacing") or 8 end,
                      set=function(v)
                          Set("sidebarSeparateSpacing", v)
                          if ECHAT.ApplySidebarPosition then ECHAT.ApplySidebarPosition() end
                          if ECHAT.ApplyExtendedBackground then ECHAT.ApplyExtendedBackground() end
                      end },
                },
            })
        end
        y = y - h

        _, h = W:SectionHeader(parent, "ICONS", y); y = y - h

        -- Row 2: Sidebar Icons Color | (empty)
        local function MakeIconColorSwatches()
            return {
                { tooltip = "Custom Color",
                  hasAlpha = false,
                  getValue = function()
                      return (Cfg("iconR") or 1), (Cfg("iconG") or 1), (Cfg("iconB") or 1)
                  end,
                  setValue = function(r, g, b)
                      Set("iconR", r); Set("iconG", g); Set("iconB", b)
                      if ECHAT.ApplyIconColor then ECHAT.ApplyIconColor() end
                  end,
                  onClick = function(self)
                      if Cfg("iconUseAccent") then
                          Set("iconUseAccent", false)
                          if ECHAT.ApplyIconColor then ECHAT.ApplyIconColor() end
                          EllesmereUI:RefreshPage()
                          return
                      end
                      if self._eabOrigClick then self._eabOrigClick(self) end
                  end,
                  refreshAlpha = function()
                      return Cfg("iconUseAccent") and 0.3 or 1
                  end },
                { tooltip = "Accent Color",
                  hasAlpha = false,
                  getValue = function()
                      local ar, ag, ab = EllesmereUI.GetAccentColor()
                      return ar, ag, ab
                  end,
                  setValue = function() end,
                  onClick = function()
                      Set("iconUseAccent", true)
                      if ECHAT.ApplyIconColor then ECHAT.ApplyIconColor() end
                      EllesmereUI:RefreshPage()
                  end,
                  refreshAlpha = function()
                      return Cfg("iconUseAccent") and 1 or 0.3
                  end },
            }
        end
        local iconOptionsRow
        iconOptionsRow, h = W:DualRow(parent, y,
            -- The stock styles keep the stock column art (no tint).
            EllesmereUI.BlizzStyle.Gate("chat", { type="multiSwatch", text="Sidebar Icons Color",
              swatches = MakeIconColorSwatches() }),
            { type="dropdown", text="Sidebar Icons",
              values={ __placeholder = "..." }, order={ "__placeholder" },
              getValue=function() return "__placeholder" end,
              setValue=function() end })
        if not EllesmereUI._prebuilding then
            local rightRgn = iconOptionsRow._rightRegion
            if rightRgn._control then rightRgn._control:Hide() end
            local pendingIconReload = false
            -- The Shown Communities row below is built only while the Communities
            -- icon is on: turning the icon on or off rebuilds the page.
            local commRowBuilt = Cfg("showCommunities") == true
            local cbDD, cbDDRefresh = EllesmereUI.BuildReorderCBDropdown(
                rightRgn, 210, rightRgn:GetFrameLevel() + 2,
                sidebarIconItems,
                function(k) return Cfg(k) ~= false end,
                function(k, v)
                    if v and ECHAT.SidebarIconExists and not ECHAT.SidebarIconExists(k) then
                        pendingIconReload = true
                    end
                    Set(k, v)
                    if ECHAT.ApplySidebarIcons then ECHAT.ApplySidebarIcons() end
                end,
                { undoDeep = true, undoAfter = function() if ECHAT.ApplySidebarIcons then ECHAT.ApplySidebarIcons() end end,
                    hint2 = "Reload required - close dropdown to reload",
                    setOrder = function(orderedKeys)
                        local map = {}
                        for i, key in ipairs(orderedKeys) do map[key] = i end
                        Set("sidebarIconOrder", map)
                    end,
                    onClose = function(orderChanged)
                        if (Cfg("showCommunities") == true) ~= commRowBuilt then
                            EllesmereUI:RefreshPage(true)
                        end
                        if not orderChanged and not pendingIconReload then return end
                        pendingIconReload = false
                        EllesmereUI:ShowConfirmPopup({
                            title="Reload Required",
                            message="A UI reload is needed to apply your sidebar icon changes.",
                            confirmText="Reload Now", cancelText="Later",
                            reload = true,
                        })
                    end,
                })
            EllesmereUI.PanelPP.Point(cbDD, "RIGHT", rightRgn, "RIGHT", -20, 0)
            rightRgn._control = cbDD
            rightRgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
        end
        y = y - h

        -- Communities icon: which communities its count includes (account-wide,
        -- shared with the minimap Friends Online tooltip). Only while the icon is
        -- on: the Sidebar Icons dropdown rebuilds the page when it turns on or off.
        local COMM = EllesmereUI.Communities
        if COMM.Available() and Cfg("showCommunities") == true then
            local commRow
            commRow, h = W:DualRow(parent, y,
                { type="dropdown", text="Shown Communities",
                  tooltip="Communities counted by the Communities icon.",
                  values={ __placeholder="..." }, order={ "__placeholder" },
                  getValue=function() return "__placeholder" end, setValue=function() end },
                EllesmereUI.BlankRowCfg()
            );  y = y - h
            if not EllesmereUI._prebuilding then COMM.BuildPicker(commRow._leftRegion) end
        end

        -- Row 3: Sidebar Icon Size (+ cog: Icon Spacing) | Free Move Icons
        local sizeRow
        sizeRow, h = W:DualRow(parent, y,
            { type="slider", text="Sidebar Icon Size",
              min = 0.5, max = 2.0, step = 0.05,
              getValue=function() return Cfg("sidebarIconScale") or 1.0 end,
              setValue=function(v)
                  Set("sidebarIconScale", v)
                  if ECHAT.ApplySidebarIconScale then ECHAT.ApplySidebarIconScale() end
              end },
            { type="toggle", text="Free Move Icons",
              tooltip="Shift+Click a sidebar icon to drag it.",
              getValue=function() return Cfg("freeMoveIcons") or false end,
              setValue=function(v)
                  Set("freeMoveIcons", v)
                  if ECHAT.ApplySidebarIcons then ECHAT.ApplySidebarIcons() end
                  EllesmereUI:RefreshPage()
              end })
        do
            local lrgn = sizeRow._leftRegion
            EllesmereUI.BuildInlineCog(lrgn, {
                title = "Icon Settings",
                rows = {
                    -- The stock styles keep their own spacing (the visible
                    -- gap between button art; Blizzard's packing by default).
                    { type="slider", pixel=true, label="Icon Spacing",
                      min = 0, max = 30, step = 1,
                      get=function()
                          if STOCK then return Cfg("stockIconSpacing") or (ECHAT.SB_KIT and ECHAT.SB_KIT.gap) or 4 end
                          return Cfg("sidebarIconSpacing") or 10
                      end,
                      set=function(v)
                          Set(STOCK and "stockIconSpacing" or "sidebarIconSpacing", v)
                          if ECHAT.ApplySidebarIcons then ECHAT.ApplySidebarIcons() end
                      end },
                },
            })
        end
        -- "Reset" label next to the Free Move Icons toggle (only visible when enabled)
        if not EllesmereUI._prebuilding then
            local rgn = sizeRow._rightRegion
            local resetFS = rgn:CreateFontString(nil, "OVERLAY")
            resetFS:SetFont(EllesmereUI.EXPRESSWAY or "Fonts\\FRIZQT__.TTF", 12, "")
            resetFS:SetTextColor(1, 1, 1, 0.8)
            resetFS:SetText(EllesmereUI.L("Reset"))
            resetFS:SetPoint("RIGHT", rgn._control, "LEFT", -8, 0)
            local hitBtn = CreateFrame("Button", nil, rgn)
            hitBtn:SetAllPoints(resetFS)
            hitBtn:SetFrameLevel(rgn:GetFrameLevel() + 5)
            hitBtn:SetScript("OnEnter", function() resetFS:SetTextColor(1, 0.3, 0.3, 1) end)
            hitBtn:SetScript("OnLeave", function() resetFS:SetTextColor(1, 1, 1, 0.8) end)
            hitBtn:SetScript("OnClick", function()
                Set("iconPositions", {})
                if ECHAT.ApplySidebarIcons then ECHAT.ApplySidebarIcons() end
            end)
            local function UpdateResetVis()
                local on = Cfg("freeMoveIcons")
                resetFS:SetShown(on)
                hitBtn:SetShown(on)
            end
            UpdateResetVis()
            EllesmereUI.RegisterWidgetRefresh(UpdateResetVis)
        end
        y = y - h

        -- Row 4: Scroll Button on Chat Panel | (empty)
        _, h = W:DualRow(parent, y,
            { type="toggle", text="Scroll Button on Chat Panel",
              getValue=function() return Cfg("scrollButtonOnChat") == true end,
              setValue=function(v)
                  Set("scrollButtonOnChat", v)
                  if ECHAT.ApplySidebarIcons then ECHAT.ApplySidebarIcons() end
                  if ECHAT.ApplySidebarVisibility then ECHAT.ApplySidebarVisibility() end
              end },
            { type="label", text="" });  y = y - h

        end -- isSidebar

        -- -- CHAT BAR ----------------------------------------------------------
        if pageName == "Chat Bar" then
            local function ApplyBar()
                if ECHAT.ApplyChatBar then ECHAT.ApplyChatBar() end
            end
            local function BarOff() return not Cfg("chatBarEnabled") end
            local function Slider(text, key, lo, hi, step, def)
                return { type="slider", text=text, min=lo, max=hi, step=step,
                    disabled=BarOff, disabledTooltip="Enable Chat Bar",
                    getValue=function() return Cfg(key) or def end,
                    setValue=function(v) Set(key, v); ApplyBar() end }
            end
            local function Toggle(text, key)
                return { type="toggle", text=text,
                    disabled=BarOff, disabledTooltip="Enable Chat Bar",
                    getValue=function() return Cfg(key) ~= false end,
                    setValue=function(v) Set(key, v); ApplyBar() end }
            end

            -- Intro as the other pages draw it (Gamepad): centered dim text on
            -- a sized host, no row background. Chrome only, skipped by search.
            if not EllesmereUI._prebuilding then
                local PPP = EllesmereUI.PanelPP
                local introHost = CreateFrame("Frame", nil, parent)
                PPP.Size(introHost, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, 44)
                PPP.Point(introHost, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y - 20)
                local intro = EllesmereUI.MakeFont(introHost, 14, nil, 1, 1, 1, 0.65)
                intro:SetPoint("TOPLEFT", introHost, "TOPLEFT", 0, -2)
                intro:SetPoint("TOPRIGHT", introHost, "TOPRIGHT", 0, -2)
                intro:SetJustifyH("CENTER")
                intro:SetWordWrap(true)
                intro:SetText(EllesmereUI.L("Shows a row of buttons that switch the chat channel of the input box.") .. "\n"
                    .. EllesmereUI.L("Channels with a number (General, Trade) can only be picked out of combat."))
            end
            y = y - 48

            local hdr
            hdr, h = W:SectionHeader(parent, "CHAT BAR", y); y = y - h
            EllesmereUI.BuildSectionUnlockJump(hdr, { key = "ECHAT_ChatBar",
                disabled = BarOff, disabledTooltip = "Enable Chat Bar" })

            -- Font: the EUI global font by default, as the tab font; the size
            -- sits in the cog next to the dropdown. Also on the Fonts page.
            local fontValues, fontOrder = EllesmereUI.BuildFontDropdownData()
            local fontRow
            fontRow, h = W:DualRow(parent, y,
                { type="toggle", text="Enable Chat Bar",
                  getValue=function() return Cfg("chatBarEnabled") == true end,
                  setValue=function(v)
                      Set("chatBarEnabled", v)
                      ApplyBar()
                      EllesmereUI:RefreshPage()
                  end },
                { type="dropdown", text="Font",
                  disabled=BarOff, disabledTooltip="Enable Chat Bar",
                  values=fontValues, order=fontOrder,
                  getValue=function() return Cfg("chatBarFont") or "__global" end,
                  setValue=function(v) Set("chatBarFont", v); ApplyBar() end })
            EllesmereUI.BuildInlineCog(fontRow._rightRegion, {
                disabled = BarOff,
                disabledTooltip = "Enable Chat Bar",
                title = "Font Settings",
                rows = {
                    { type="slider", label="Font Size", min=8, max=20, step=1,
                      get=function() return Cfg("chatBarFontSize") or 11 end,
                      set=function(v) Set("chatBarFontSize", v); ApplyBar() end },
                },
            })
            y = y - h

            _, h = W:DualRow(parent, y,
                Slider("Button Width", "chatBarButtonWidth", 14, 40, 1, 22),
                Slider("Button Height", "chatBarButtonHeight", 14, 40, 1, 20))
            y = y - h

            -- The buttons follow the chat's look (Global Settings > Style):
            -- the stock looks and WoW Forever wear the sidebar's button art,
            -- so the fill applies to the EllesmereUI look only and is gated
            -- (dimmed, with the style's requirement tooltip) under the others.
            -- The fill takes the chat background's opacity until the toggle
            -- gives it its own, set in the cog.
            local customBgCfg = Toggle("Custom Background Opacity", "chatBarBgCustom")
            customBgCfg.tooltip = "Off: the buttons take the opacity of the chat background. On: set their own opacity in the menu next to the switch."
            customBgCfg.getValue = function() return Cfg("chatBarBgCustom") == true end
            if STOCK then BS.Gate("chat", customBgCfg) end
            local bgRow
            bgRow, h = W:DualRow(parent, y,
                Slider("Button Spacing", "chatBarSpacing", 0, 10, 1, 2),
                customBgCfg)
            EllesmereUI.BuildInlineCog(bgRow._rightRegion, {
                disabled = function()
                    return STOCK or BarOff() or Cfg("chatBarBgCustom") ~= true
                end,
                -- Under a stock look the switch's own gate tooltip speaks.
                disabledTooltip = not STOCK and function()
                    return BarOff() and "Enable Chat Bar" or "Custom Background Opacity"
                end or nil,
                title = "Background",
                rows = {
                    { type="slider", label="Opacity", min=0, max=100, step=5,
                      get=function()
                          local a = Cfg("chatBarBgAlpha") or Cfg("bgAlpha") or 0.65
                          return math.floor(a * 100 + 0.5)
                      end,
                      set=function(v) Set("chatBarBgAlpha", v / 100); ApplyBar() end },
                },
            })
            y = y - h

            local hideCfg = Toggle("Hide Unavailable Buttons", "chatBarHideUnavailable")
            hideCfg.tooltip = "Hides the buttons you cannot use right now: channels like Party outside a group or Officer without the rank, Raid Check unless you lead or assist the group, and Pull Timer where BigWigs or DBM would not let you start one and during boss encounters, Mythic+ and rated PvP. Off: they stay on the bar, dimmed, and ignore clicks."
            local combatCfg = Toggle("Dim in Combat", "chatBarDimInCombat")
            combatCfg.tooltip = "Dims the buttons you cannot use in combat: the numbered channels, Roll, Raid Check, Pull Timer and Reload UI. In combat they ignore clicks and hover either way."
            _, h = W:DualRow(parent, y, hideCfg, combatCfg); y = y - h

            -- Opt-in: opening the box from addon code may taint the chat type
            -- (EUI_Chat_Bar.lua, OpenChat), so the tooltip says what it risks.
            local openCfg = Toggle("Open Input Box on Click", "chatBarOpenOnClick")
            openCfg.getValue = function() return Cfg("chatBarOpenOnClick") == true end
            openCfg.tooltip = "Opens the chat input box when you click a channel button. Off: the click only picks the channel, and Enter opens the box on it.\n\nDuring boss encounters, Mythic+ and rated PvP the click never opens the box.\n\n|cffff4d4dWarning: opening the box from an addon may stop your messages from sending in those fights.|r"
            -- How the picked channel is marked in the EllesmereUI look
            -- (chatBarActiveStyle, EUI_Chat_Bar.lua).
            local markerCfg = { type="dropdown", text="Active Channel",
                tooltip="How the picked channel is marked: a line in the channel's color under the button, or the whole button filled with that color.",
                disabled=BarOff, disabledTooltip="Enable Chat Bar",
                values={ line = "Underline", fill = "Channel Color Fill" },
                order={ "line", "fill" },
                getValue=function() return Cfg("chatBarActiveStyle") or "line" end,
                setValue=function(v) Set("chatBarActiveStyle", v); ApplyBar() end }
            -- Blizzard Style, Classic and WoW Forever always fill the button.
            if STOCK then BS.Gate("chat", markerCfg) end
            _, h = W:DualRow(parent, y, openCfg, markerCfg); y = y - h

            -- Channels in pairs that belong together: the group finder's
            -- instance chat with the group, raid with its warning, guild with officers;
            -- the bar lays its buttons out in the same order.
            _, h = W:SectionHeader(parent, "CHANNELS", y); y = y - h
            _, h = W:DualRow(parent, y, Toggle("Say", "chatBarShowSay"), Toggle("Yell", "chatBarShowYell")); y = y - h
            _, h = W:DualRow(parent, y, Toggle("Instance", "chatBarShowInstance"), Toggle("Party", "chatBarShowParty")); y = y - h
            _, h = W:DualRow(parent, y, Toggle("Raid", "chatBarShowRaid"), Toggle("Raid Warning", "chatBarShowRaidWarning")); y = y - h
            _, h = W:DualRow(parent, y, Toggle("Guild", "chatBarShowGuild"), Toggle("Officer", "chatBarShowOfficer")); y = y - h
            _, h = W:DualRow(parent, y, Toggle("Emote", "chatBarShowEmote"), Toggle("World Channels", "chatBarShowWorldChannels")); y = y - h

            _, h = W:SectionHeader(parent, "TOOLS", y); y = y - h
            local readyCfg = Toggle("Raid Check", "chatBarShowReadyCheck")
            readyCfg.tooltip = "Right-click the button to start a role check."
            _, h = W:DualRow(parent, y, Toggle("Roll", "chatBarShowRoll"), readyCfg); y = y - h
            local timerRow
            timerRow, h = W:DualRow(parent, y, Toggle("Pull Timer", "chatBarShowPullTimer"), Toggle("Reload UI", "chatBarShowReload"))
            -- Cog: the Pull Timer button's timings (left click pulls,
            -- right click breaks). Dimmed and inert while the button is off.
            local function Num(key, def)
                return function() return Cfg(key) or def end
            end
            local function SetNum(key)
                return function(v) Set(key, v); ApplyBar() end
            end
            EllesmereUI.BuildInlineCog(timerRow._leftRegion, {
                disabled = function() return BarOff() or Cfg("chatBarShowPullTimer") == false end,
                disabledTooltip = "Pull Timer",
                title = "Pull Timer",
                rows = {
                    { type="slider", label="Pull Timer Duration", min = 3, max = 60, step = 1,
                      tooltip="Left-click the Pull Timer button to start a pull timer of this many seconds.",
                      get=Num("chatBarPullDuration", 10), set=SetNum("chatBarPullDuration") },
                    { type="slider", label="Break Duration (min)", min = 1, max = 30, step = 1,
                      tooltip="Right-click the Pull Timer button to start a break of this many minutes. It runs on the BigWigs or DBM break bar; without them it runs on the game's countdown, which boss mods in the group show as a pull.",
                      get=Num("chatBarBreakMinutes", 5), set=SetNum("chatBarBreakMinutes") },
                    { type="toggle", label="Announce Break",
                      tooltip="Tells your raid or group in chat when you start a break. Only the group's leader or an assist can start one.",
                      get=function() return Cfg("chatBarBreakAnnounce") ~= false end,
                      set=function(v) Set("chatBarBreakAnnounce", v); ApplyBar() end },
                },
            })
            y = y - h

        end

        if isTabs then
            -- Classic WoW UI (the vanilla tab sheet) and WoW Forever (the
            -- bronze tab) paint at Blizzard's tab geometry: only the
            -- TYPOGRAPHY section applies there.
            if not STOCK then
            _, h = W:SectionHeader(parent, "LAYOUT", y); y = y - h

            _, h = W:DualRow(parent, y,
                { type="toggle", text="Tabs Inside Chat Panel",
                  getValue=function() return Cfg("extendBgBehindTabs") or false end,
                  setValue=function(v)
                      Set("extendBgBehindTabs", v)
                      if ECHAT.ApplyTabPadding then ECHAT.ApplyTabPadding() end
                      if ECHAT.ApplyTabSpacing then ECHAT.ApplyTabSpacing() end
                      EllesmereUI:RefreshPage()
                  end },
                { type="slider", text="Tab Spacing", min=0, max=10, step=1,
                  disabled=function() return Cfg("extendBgBehindTabs") == true end,
                  disabledTooltip="Tabs Inside Chat Panel", requireState="disabled",
                  getValue=function() return Cfg("tabSpacing") or 1 end,
                  setValue=function(v)
                      Set("tabSpacing", v)
                      if ECHAT.ApplyTabSpacing then ECHAT.ApplyTabSpacing() end
                  end })
            y = y - h

            _, h = W:DualRow(parent, y,
                { type="slider", text="Tab Height", min=18, max=40, step=1,
                  getValue=function() return Cfg("tabHeight") or 24 end,
                  setValue=function(v)
                      Set("tabHeight", v)
                      if ECHAT.ApplyTabLayout then ECHAT.ApplyTabLayout() end
                  end },
                { type="slider", text="Inner Padding X", min=0, max=30, step=1,
                  getValue=function() return Cfg("tabInnerPaddingX") or 12 end,
                  setValue=function(v)
                      Set("tabInnerPaddingX", v)
                      if ECHAT.ApplyTabLayout then ECHAT.ApplyTabLayout() end
                  end })
            y = y - h
            end -- not STOCK (LAYOUT)

            _, h = W:SectionHeader(parent, "TYPOGRAPHY", y); y = y - h
            do
                local fontValues, fontOrder = EllesmereUI.BuildFontDropdownData()
                _, h = W:DualRow(parent, y,
                    { type="dropdown", text="Tab Font",
                      values=fontValues, order=fontOrder,
                      getValue=function() return Cfg("tabFont") or "__global" end,
                      setValue=function(v)
                          Set("tabFont", v)
                          if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                          if ECHAT.ApplyTabLayout then ECHAT.ApplyTabLayout() end
                      end },
                    { type="slider", text="Tab Font Size", min=8, max=24, step=1,
                      getValue=function() return Cfg("tabFontSize") or 11 end,
                      setValue=function(v)
                          Set("tabFontSize", v)
                          if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                          if ECHAT.ApplyTabLayout then ECHAT.ApplyTabLayout() end
                      end })
                y = y - h
            end

            local function FontColorSwatch(active)
                local key = active and "tabFontColorActive" or "tabFontColor"
                local fallback = active and {r=1,g=1,b=1,a=1} or {r=1,g=1,b=1,a=.65}
                if active then
                    local function SetMode(mode)
                        Set("tabFontColorActiveMode", mode)
                        if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                        EllesmereUI:RefreshPage()
                    end
                    return {
                        { tooltip="Custom Color", hasAlpha=true,
                          getValue=function()
                              local c=Cfg(key) or fallback
                              return c.r,c.g,c.b,c.a == nil and fallback.a or c.a
                          end,
                          setValue=function(r,g,b,a)
                              Set(key,{r=r,g=g,b=b,a=a})
                              Set("tabFontColorActiveMode","custom")
                              if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                          end,
                          onClick=function(self)
                              if (Cfg("tabFontColorActiveMode") or "custom") ~= "custom" then
                                  SetMode("custom"); return
                              end
                              if self._eabOrigClick then self._eabOrigClick(self) end
                          end,
                          refreshAlpha=function()
                              return (Cfg("tabFontColorActiveMode") or "custom") == "custom" and 1 or .3
                          end },
                        { tooltip="Accent Color", hasAlpha=false,
                          getValue=function() return EllesmereUI.GetAccentColor() end,
                          setValue=function() end,
                          onClick=function() SetMode("accent") end,
                          refreshAlpha=function()
                              return (Cfg("tabFontColorActiveMode") or "custom") == "accent" and 1 or .3
                          end },
                        { tooltip="Class Color", hasAlpha=false,
                          getValue=function()
                              local _,class=UnitClass("player")
                              local c=class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
                              return c and c.r or 1,c and c.g or 1,c and c.b or 1
                          end,
                          setValue=function() end,
                          onClick=function() SetMode("class") end,
                          refreshAlpha=function()
                              return (Cfg("tabFontColorActiveMode") or "custom") == "class" and 1 or .3
                          end },
                    }
                end
                local function SetMode(mode)
                    Set("tabFontColorMode", mode)
                    if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                    EllesmereUI:RefreshPage()
                end
                return {
                    { tooltip="Custom Color", hasAlpha=true,
                      getValue=function()
                          local c=Cfg(key) or fallback
                          return c.r,c.g,c.b,c.a == nil and fallback.a or c.a
                      end,
                      setValue=function(r,g,b,a)
                          Set(key,{r=r,g=g,b=b,a=a})
                          Set("tabFontColorMode","custom")
                          if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                      end,
                      onClick=function(self)
                          if (Cfg("tabFontColorMode") or "custom") ~= "custom" then
                              SetMode("custom"); return
                          end
                          if self._eabOrigClick then self._eabOrigClick(self) end
                      end,
                      refreshAlpha=function()
                          return (Cfg("tabFontColorMode") or "custom") == "custom" and 1 or .3
                      end },
                    { tooltip="Accent Color", hasAlpha=false,
                      getValue=function() return EllesmereUI.GetAccentColor() end,
                      setValue=function() end,
                      onClick=function() SetMode("accent") end,
                      refreshAlpha=function()
                          return (Cfg("tabFontColorMode") or "custom") == "accent" and 1 or .3
                      end },
                    { tooltip="Class Color", hasAlpha=false,
                      getValue=function()
                          local _,class=UnitClass("player")
                          local c=class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
                          return c and c.r or 1,c and c.g or 1,c and c.b or 1
                      end,
                      setValue=function() end,
                      onClick=function() SetMode("class") end,
                      refreshAlpha=function()
                          return (Cfg("tabFontColorMode") or "custom") == "class" and 1 or .3
                      end },
                }
            end
            _, h = W:DualRow(parent, y,
                { type="multiSwatch", text="Tab Font Color", swatches=FontColorSwatch(false) },
                { type="multiSwatch", text="Tab Font Color Active", swatches=FontColorSwatch(true) })
            y = y - h

            if not STOCK then
            _, h = W:SectionHeader(parent, "APPEARANCE", y); y = y - h
            -- The inactive background is a single custom color picker. The
            -- active background uses the common Custom, Accent, Class order;
            -- both reuse the existing color tables without new defaults.
            local TAB_BG_FALLBACK = {
                [false] = { r=.03, g=.045, b=.05, a=.44 },
                [true]  = { r=.03, g=.045, b=.05, a=.65 },
            }
            -- A tab background's Gradient (the parent's gradient swatch, first
            -- in each list): from the background color (the active one's
            -- Custom, Accent or Class) to the Gradient color, both at the
            -- background's opacity (its cog).
            local function TabBgGradient(active)
                local key = active and "tabBackgroundColorActive" or "tabBackgroundColor"
                local modeKey = "tabBackgroundColorActiveMode"
                local onKey = active and "tabBackgroundActiveGradientEnabled" or "tabBackgroundGradientEnabled"
                local dirKey = active and "tabBackgroundActiveGradientDir" or "tabBackgroundGradientDir"
                local colorKey = active and "tabBackgroundActiveGradientColor" or "tabBackgroundGradientColor"
                local fallback = TAB_BG_FALLBACK[active]
                local function Apply()
                    if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                end
                local function Mode()
                    return active and (Cfg(modeKey) or "custom") or "custom"
                end
                local snapshot, startModes, startCustom, endModes
                if active then
                    local endKey = "tabBackgroundActiveGradientEndMode"
                    snapshot = function()
                        return EllesmereUI.KeySnapshot(DB(), function() Apply(); EllesmereUI:RefreshPage() end,
                            onKey, dirKey, colorKey, endKey, key, modeKey)
                    end
                    -- The selected tab's color modes, as its Accent and Class swatches pick them.
                    local function SetMode(mode)
                        Set(modeKey, mode)
                        Apply()
                        EllesmereUI:RefreshPage()
                    end
                    startModes = {
                        { id = "accent", label = "Accent", follows = "Follows the accent color",
                          on = function() return Mode() == "accent" end,
                          set = function() SetMode("accent") end,
                          color = function() return EllesmereUI.GetAccentColor() end },
                        { id = "class", label = "Class", follows = "Follows your class color",
                          on = function() return Mode() == "class" end,
                          set = function() SetMode("class") end,
                          color = function()
                              local _, class = UnitClass("player")
                              local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
                              return c and c.r or 1, c and c.g or 1, c and c.b or 1
                          end },
                    }
                    -- The Custom Color as stored (its swatch's color), also while on a mode.
                    startCustom = function()
                        local c = Cfg(key) or fallback
                        return c.r, c.g, c.b, c.a == nil and fallback.a or c.a
                    end
                    -- End's chips: the Gradient's end follows the same colors (unset = the picked color).
                    endModes = EllesmereUI.GradientEndModes(DB, endKey, Apply, { "accent", "class" }, nil,
                        { class = "Follows your class color" })
                else
                    snapshot = function()
                        return EllesmereUI.KeySnapshot(DB(), Apply, onKey, dirKey, colorKey, key)
                    end
                end
                return { tooltip = "Gradient",
                    getValue = function()
                        local c = Cfg(colorKey)
                        if c then return c.r, c.g, c.b end
                        return 0.20, 0.20, 0.80
                    end,
                    setValue = function(r, g, b)
                        Set(colorKey, { r = r, g = g, b = b })
                        Apply()
                    end,
                    gradientPicker = EllesmereUI.GradientPickerKeys(DB, onKey, dirKey, Apply, {
                        start = function()
                            local mode = Mode()
                            if mode == "accent" then return EllesmereUI.GetAccentColor() end
                            if mode == "class" then
                                local _, class = UnitClass("player")
                                local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
                                return c and c.r or 1, c and c.g or 1, c and c.b or 1
                            end
                            local c = Cfg(key) or fallback
                            return c.r, c.g, c.b
                        end,
                        setStart = function(r, g, b)
                            local c = Cfg(key) or fallback
                            local a = c.a == nil and fallback.a or c.a
                            local switched = Mode() ~= "custom"
                            Set(key, { r = r, g = g, b = b, a = a })
                            if active then Set(modeKey, "custom") end
                            Apply()
                            if switched then EllesmereUI:RefreshPage() end
                        end,
                        startNote = active and function()
                            local mode = Mode()
                            if mode == "accent" then return "Accent Color. Picking a color switches the background to Custom Color." end
                            if mode == "class" then return "Class Colored. Picking a color switches the background to Custom Color." end
                        end or nil,
                        startModes = startModes,
                        startCustom = startCustom,
                        endModes = endModes,
                        snapshot = snapshot,
                    }) }
            end
            local function InactiveTabBgSwatches()
                local fallback = TAB_BG_FALLBACK[false]
                return {
                    TabBgGradient(false),
                    { tooltip="Custom Color", hasAlpha=false,
                      getValue=function()
                          local c=Cfg("tabBackgroundColor") or fallback
                          return c.r,c.g,c.b,c.a == nil and fallback.a or c.a
                      end,
                      setValue=function(r,g,b)
                          local c=Cfg("tabBackgroundColor") or fallback
                          local a=c.a == nil and fallback.a or c.a
                          Set("tabBackgroundColor",{r=r,g=g,b=b,a=a})
                          if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                      end },
                }
            end
            local function ActiveTabBgSwatches()
                local key = "tabBackgroundColorActive"
                local modeKey = "tabBackgroundColorActiveMode"
                local fallback = TAB_BG_FALLBACK[true]
                local function SetMode(mode)
                    Set(modeKey, mode)
                    if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                    EllesmereUI:RefreshPage()
                end
                return {
                    TabBgGradient(true),
                    { tooltip="Custom Color", hasAlpha=false,
                      getValue=function()
                          local c=Cfg(key) or fallback
                          return c.r,c.g,c.b,c.a == nil and fallback.a or c.a
                      end,
                      setValue=function(r,g,b)
                          local c=Cfg(key) or fallback
                          local a=c.a == nil and fallback.a or c.a
                          Set(key,{r=r,g=g,b=b,a=a}); Set(modeKey,"custom")
                          if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                      end,
                      onClick=function(self)
                          if (Cfg(modeKey) or "custom") ~= "custom" then
                              SetMode("custom"); return
                          end
                          if self._eabOrigClick then self._eabOrigClick(self) end
                      end,
                      refreshAlpha=function()
                          return (Cfg(modeKey) or "custom") == "custom" and 1 or .3
                      end },
                    { tooltip="Accent Color", hasAlpha=false,
                      getValue=function() return EllesmereUI.GetAccentColor() end,
                      setValue=function() end,
                      onClick=function() SetMode("accent") end,
                      refreshAlpha=function()
                          return (Cfg(modeKey) or "custom") == "accent" and 1 or .3
                      end },
                    { tooltip="Class Color", hasAlpha=false,
                      getValue=function()
                          local _,class=UnitClass("player")
                          local c=class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
                          return c and c.r or 1,c and c.g or 1,c and c.b or 1
                      end,
                      setValue=function() end,
                      onClick=function() SetMode("class") end,
                      refreshAlpha=function()
                          return (Cfg(modeKey) or "custom") == "class" and 1 or .3
                      end },
                }
            end
            local tabBgRow
            tabBgRow, h = W:DualRow(parent, y,
                { type="multiSwatch", text="Tab Background Color",
                  swatches=InactiveTabBgSwatches() },
                { type="multiSwatch", text="Tab Background Color Active",
                  swatches=ActiveTabBgSwatches() })
            local function AttachTabBgOpacityCog(rgn, active)
                local key = active and "tabBackgroundColorActive" or "tabBackgroundColor"
                local fallback = TAB_BG_FALLBACK[active]
                EllesmereUI.BuildInlineCog(rgn, {
                    title=active and "Active Tab Background" or "Tab Background",
                    captureRegion=rgn,
                    rows={
                        { type="slider", label="Opacity", min=0, max=100, step=1,
                          get=function()
                              local c=Cfg(key) or fallback
                              local a=c.a == nil and fallback.a or c.a
                              return math.floor(a*100+0.5)
                          end,
                          set=function(v)
                              local c=Cfg(key) or fallback
                              Set(key,{r=c.r,g=c.g,b=c.b,a=v/100})
                              if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                          end },
                    },
                })
            end
            AttachTabBgOpacityCog(tabBgRow._leftRegion, false)
            AttachTabBgOpacityCog(tabBgRow._rightRegion, true)
            y = y - h

            local function UnderlineMode()
                local mode = Cfg("activeUnderlineColorMode") or "accent"
                -- Legacy "border" profiles render and display as Custom,
                -- without rewriting the saved profile during initialization.
                return mode == "border" and "custom" or mode
            end
            local function UnderlineSwatches()
                return {
                    { tooltip="Custom Color", hasAlpha=true,
                      getValue=function()
                          local c=Cfg("activeUnderlineColor") or {r=.05,g=.82,b=.61,a=1}
                          return c.r,c.g,c.b,c.a == nil and 1 or c.a
                      end,
                      setValue=function(r,g,b,a)
                          Set("activeUnderlineColor",{r=r,g=g,b=b,a=a})
                          Set("activeUnderlineColorMode","custom")
                          if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                      end,
                      onClick=function(self)
                          if UnderlineMode() ~= "custom" then
                              Set("activeUnderlineColorMode","custom")
                              if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                              EllesmereUI:RefreshPage(); return
                          end
                          if self._eabOrigClick then self._eabOrigClick(self) end
                      end,
                      refreshAlpha=function() return UnderlineMode() == "custom" and 1 or .3 end },
                    { tooltip="Accent Color", hasAlpha=false,
                      getValue=function() return EllesmereUI.GetAccentColor() end,
                      setValue=function() end,
                      onClick=function()
                          Set("activeUnderlineColorMode","accent")
                          if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                          EllesmereUI:RefreshPage()
                      end,
                      refreshAlpha=function() return UnderlineMode() == "accent" and 1 or .3 end },
                    { tooltip="Class Color", hasAlpha=false,
                      getValue=function()
                          local _,cl=UnitClass("player")
                          local c=cl and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cl]
                          return c and c.r or 1,c and c.g or 1,c and c.b or 1
                      end,
                      setValue=function() end,
                      onClick=function()
                          Set("activeUnderlineColorMode","class")
                          if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                          EllesmereUI:RefreshPage()
                      end,
                      refreshAlpha=function() return UnderlineMode() == "class" and 1 or .3 end },
                }
            end

            -- Texture belongs to the tab appearance controls, alongside the
            -- combined underline toggle and its inline color choices.
            if ECHAT.RefreshBgTextureCatalogue then ECHAT.RefreshBgTextureCatalogue() end
            local btValues, btOrder = {}, {}
            do
                local texNames = ns.chatBgTextureNames or {}
                for _, key in ipairs(ns.chatBgTextureOrder or {}) do
                    if key ~= "---" then
                        btValues[key] = texNames[key] or key
                        btOrder[#btOrder + 1] = key
                    end
                end
                local texLookup = ns.chatBgTextures or {}
                btValues._menuOpts = {
                    itemHeight = 28,
                    background = function(key) return texLookup[key] end,
                }
            end
            local underlineRow
            underlineRow, h = W:DualRow(parent, y,
                { type="toggle", text="Active Underline",
                  getValue=function() return Cfg("activeUnderline") ~= false end,
                  setValue=function(v)
                      Set("activeUnderline",v)
                      if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                  end },
                { type="dropdown", text="Tab Texture",
                  values=btValues, order=btOrder,
                  getValue=function() return Cfg("tabBackgroundTexture") or "none" end,
                  setValue=function(v)
                      Set("tabBackgroundTexture", v)
                      if ECHAT.ApplyTabAppearance then ECHAT.ApplyTabAppearance() end
                  end })
            if not EllesmereUI._prebuilding then
            EllesmereUI.BuildInlineSwatches(
                underlineRow._leftRegion, UnderlineSwatches())
            end
            y = y - h

            -- (No tab idle-fade section: the per-tab fade layer was removed
            -- 2026-07-20 -- Blizzard's own tab alpha machinery always won and
            -- the setting visibly did nothing. Tabs fade with the chat panel
            -- via the dock; see _ApplyAlpha in EUI_Chat_Visibility.lua.)

            _, h = W:SectionHeader(parent, "BORDER", y); y = y - h
            _, h = W:DualRow(parent, y,
                { type="toggle", text="Sync Border with Chat Panel",
                  tooltip="Tabs outside the panel use the panel's border.",
                  disabled=function() return Cfg("extendBgBehindTabs") == true end,
                  disabledTooltip="Tabs Inside Chat Panel",
                  requireState="disabled",
                  getValue=function() return Cfg("syncTabBorder") ~= false end,
                  setValue=function(v)
                      Set("syncTabBorder", v)
                      if ECHAT.ApplyTabBorders then ECHAT.ApplyTabBorders() end
                      EllesmereUI:RefreshPage()
                  end },
                { type="label", text="" })
            y = y - h
            local syncTabs = function() return Cfg("syncTabBorder") ~= false end
            local tabBordersDisabled = function()
                return Cfg("extendBgBehindTabs") == true or syncTabs()
            end
            local function TabBorderDisabledTip()
                if Cfg("extendBgBehindTabs") then return "Tabs Inside Chat Panel" end
                return "Sync Border with Chat Panel"
            end
            local texValues, texOrder = EllesmereUI.GetBorderTextureDropdown()
            local borderRow
            borderRow, h = W:DualRow(parent, y,
                { type="dropdown", text="Border Style",
                  disabled=tabBordersDisabled, disabledTooltip=TabBorderDisabledTip, requireState="disabled",
                  values=texValues, order=texOrder,
                  getValue=function() return Cfg("tabBorderTexture") or "solid" end,
                  setValue=function(v)
                      Set("tabBorderTexture", v)
                      Set("tabBorderOffsetX", nil); Set("tabBorderOffsetY", nil)
                      Set("tabBorderShiftX", nil); Set("tabBorderShiftY", nil)
                      -- A style with a select color (Pixels grey) seeds the custom
                      -- color; the color mode is kept, every other style keeps its color.
                      local selC = EllesmereUI.GetBorderSelectColor(v)
                      if selC then Set("tabBorderColor", selC) end
                      -- A style pick lands on the style's default step, so an exact
                      -- pixel size paired with the old step is cleared (false, not
                      -- nil: the clear must travel through mirror sync).
                      if Cfg("tabBorderThicknessPx") then Set("tabBorderThicknessPx", false) end
                      local def = EllesmereUI.GetBorderDefaultSize("chat", v)
                          or EllesmereUI.GetBorderTextureDefaultThickness(v)
                      -- Unregistered SharedMedia borders default to the NUMBER 1; this key stores labels.
                      if type(def) == "number" then def = EllesmereUI.BORDER_LABEL_OF_STEP[def] or "thin" end
                      if def then Set("tabBorderThickness", def) end
                      if ECHAT.ApplyTabBorders then ECHAT.ApplyTabBorders() end
                      -- Rebuild: the offset row below exists only for a textured style.
                      EllesmereUI:RefreshPage(true)
                  end },
                EllesmereUI.BorderPxSliderCfg{ text="Border Size",
                  disabled=tabBordersDisabled, disabledTooltip=TabBorderDisabledTip, requireState="disabled",
                  -- The step a tab renders with from its own keys: its label as a step, anything unknown = thin.
                  getStep=function() return EllesmereUI.BORDER_STEP_OF_LABEL[Cfg("tabBorderThickness") or "none"] or 1 end,
                  setStep=function(step) Set("tabBorderThickness", EllesmereUI.BORDER_LABEL_OF_STEP[step]) end,
                  getTex=function() return Cfg("tabBorderTexture") or "solid" end,
                  getPx=function() return Cfg("tabBorderThicknessPx") end,
                  setPx=function(v) Set("tabBorderThicknessPx", v) end,
                  apply=function()
                      if ECHAT.ApplyTabBorders then ECHAT.ApplyTabBorders() end
                  end })
            y = y - h

            -- Width Offset | Height Offset: a textured tab style's outward offsets in
            -- their own row (Solid has none). Same registry row a tab renders with
            -- from its own keys: "chat" + the thickness label as sizeKey. Disabled
            -- exactly like the Border Size slot.
            do
                local tTex = Cfg("tabBorderTexture")
                if tTex and tTex ~= "" and tTex ~= "solid" then
                    local ocfgL, ocfgR = EllesmereUI.BorderOffsetRowCfgs{
                        addonKey = "chat",
                        disabled=tabBordersDisabled, disabledTooltip=TabBorderDisabledTip, requireState="disabled",
                        getTex=function() return Cfg("tabBorderTexture") or "solid" end,
                        getStep=function() return EllesmereUI.BORDER_STEP_OF_LABEL[Cfg("tabBorderThickness") or "none"] or 1 end,
                        getSizeKey=function() return Cfg("tabBorderThickness") or "none" end,
                        getPx=function() return Cfg("tabBorderThicknessPx") end,
                        getX=function() return Cfg("tabBorderOffsetX") end,
                        setX=function(v) Set("tabBorderOffsetX", v) end,
                        getY=function() return Cfg("tabBorderOffsetY") end,
                        setY=function(v) Set("tabBorderOffsetY", v) end,
                        apply=function()
                            if ECHAT.ApplyTabBorders then ECHAT.ApplyTabBorders() end
                        end }
                    _, h = W:DualRow(parent, y, ocfgL, ocfgR)
                    y = y - h
                end
            end

            do
                local rgn = borderRow._leftRegion
                EllesmereUI.BuildInlineCog(rgn, {
                    chain = false,
                    disabled = tabBordersDisabled,
                    disabledTooltip = TabBorderDisabledTip,
                    title="Tab Border Options", captureRegion=rgn,
                    rows={
                        { type="slider", label="Shift X", min=-10, max=10, step=1,
                          get=function()
                              local v=Cfg("tabBorderShiftX"); if v~=nil then return v end
                              local _,_,d=EllesmereUI.GetBorderDefaults("chat",Cfg("tabBorderTexture") or "solid",Cfg("tabBorderThickness") or "none"); return d
                          end,
                          set=function(v) Set("tabBorderShiftX", v == 0 and nil or v); ECHAT.ApplyTabBorders() end },
                        { type="slider", label="Shift Y", min=-10, max=10, step=1,
                          get=function()
                              local v=Cfg("tabBorderShiftY"); if v~=nil then return v end
                              local _,_,_,d=EllesmereUI.GetBorderDefaults("chat",Cfg("tabBorderTexture") or "solid",Cfg("tabBorderThickness") or "none"); return d
                          end,
                          set=function(v) Set("tabBorderShiftY", v == 0 and nil or v); ECHAT.ApplyTabBorders() end },
                    },
                })
            end

            do
                local function SetMode(mode)
                    if tabBordersDisabled() then return end
                    Set("tabBorderColorMode", mode); ECHAT.ApplyTabBorders(); EllesmereUI:RefreshPage()
                end
                local function ModeAlpha(mode)
                    return function()
                        if tabBordersDisabled() then return .15 end
                        return (Cfg("tabBorderColorMode") or "custom") == mode and 1 or .3
                    end
                end
                EllesmereUI.BuildInlineSwatches(borderRow._rightRegion, {
                    { hasAlpha = true,
                      getValue = function() local c=Cfg("tabBorderColor") or {r=1,g=1,b=1}; return c.r,c.g,c.b,Cfg("tabBorderOpacity") or 0.18 end,
                      setValue = function(r,g,b,a) Set("tabBorderColor",{r=r,g=g,b=b}); Set("tabBorderOpacity",a); Set("tabBorderColorMode","custom"); ECHAT.ApplyTabBorders() end,
                      onClick = function(self)
                          if tabBordersDisabled() then return end
                          if (Cfg("tabBorderColorMode") or "custom") ~= "custom" then SetMode("custom") elseif self._eabOrigClick then self._eabOrigClick(self) end
                      end,
                      refreshAlpha = ModeAlpha("custom") },
                    { hasAlpha = false,
                      getValue = function() return EllesmereUI.GetAccentColor() end,
                      setValue = function() end,
                      onClick = function() SetMode("accent") end,
                      refreshAlpha = ModeAlpha("accent") },
                    { hasAlpha = false,
                      getValue = function() local _,cl=UnitClass("player"); local c=cl and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cl]; return c and c.r or 1,c and c.g or 1,c and c.b or 1 end,
                      setValue = function() end,
                      onClick = function() SetMode("class") end,
                      refreshAlpha = ModeAlpha("class") },
                })
            end

            -- Row: Active Tab Border (+ inline color swatch)
            local activeBorderRow
            activeBorderRow, h = W:DualRow(parent, y,
                { type="toggle", text="Active Tab Border",
                  disabled=tabBordersDisabled, disabledTooltip=TabBorderDisabledTip,
                  getValue=function() return Cfg("activeTabBorder") ~= false end,
                  setValue=function(v)
                      Set("activeTabBorder", v)
                      if ECHAT.ApplyTabBorders then ECHAT.ApplyTabBorders() end
                      EllesmereUI:RefreshPage()
                  end },
                { type="label", text="" })
            if not EllesmereUI._prebuilding then
                local rgn = activeBorderRow._leftRegion
                local swatch, refreshSwatch = EllesmereUI.BuildColorSwatch(
                    rgn, activeBorderRow:GetFrameLevel() + 3,
                    function()
                        local c = Cfg("tabBorderColorActive") or { r=1, g=1, b=1 }
                        return c.r, c.g, c.b, c.a == nil and 0.18 or c.a
                    end,
                    function(r, g, b, a)
                        Set("tabBorderColorActive", { r=r, g=g, b=b, a=a })
                        if ECHAT.ApplyTabBorders then ECHAT.ApplyTabBorders() end
                    end,
                    true, EllesmereUI.INLINE_SWATCH_SIZE)
                PP.Point(swatch, "RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
                rgn._lastInline = swatch
                swatch:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(swatch, "Active Border Color")
                end)
                swatch:SetScript("OnLeave", EllesmereUI.HideWidgetTooltip)
                local function RefreshActiveSwatch()
                    refreshSwatch()
                    local off = tabBordersDisabled() or Cfg("activeTabBorder") == false
                    swatch:SetAlpha(off and 0.3 or 1)
                end
                EllesmereUI.RegisterWidgetRefresh(RefreshActiveSwatch)
                RefreshActiveSwatch()
            end
            y = y - h
            end -- not STOCK (APPEARANCE, BORDER)
        end -- isTabs

        if isChat then
        -- -- INPUT FIELD -------------------------------------------------------
        _, h = W:SectionHeader(parent, "INPUT FIELD", y); y = y - h

        -- Stock styles keep Blizzard's own input box, its height and place.
        -- WoW Forever's box is ours, always below: its height alone.
        if not STOCK or FV then
        local ebHeightCfg = { type="slider", text="Edit Box Height", min=10, max=60, step=1,
              getValue=function() return Cfg("editBoxHeight") or 23 end,
              setValue=function(v)
                  Set("editBoxHeight", v)
                  if ECHAT.ApplyInputPosition then ECHAT.ApplyInputPosition() end
              end }
        if FV then
        _, h = W:DualRow(parent, y, ebHeightCfg, EllesmereUI.BlankRowCfg())
        else
        _, h = W:DualRow(parent, y,
            { type="toggle", text="Input on Top",
              getValue=function() return Cfg("inputOnTop") or false end,
              setValue=function(v)
                  Set("inputOnTop", v)
                  if ECHAT.ApplyInputPosition then ECHAT.ApplyInputPosition() end
              end },
            ebHeightCfg)
        end
        y = y - h
        end -- not STOCK or FV

        do
            local fontValues, fontOrder = EllesmereUI.BuildFontDropdownData()
            fontValues.__chat = "Chat Font"
            table.insert(fontOrder, 1, "__chat")
            _, h = W:DualRow(parent, y,
                { type="dropdown", text="Edit Box Font",
                  values=fontValues, order=fontOrder,
                  getValue=function() return Cfg("editBoxFont") or "__chat" end,
                  setValue=function(v)
                      Set("editBoxFont", v)
                      if ECHAT.ApplyFonts then ECHAT.ApplyFonts() end
                  end },
                { type="slider", text="Edit Box Font Size", min=8, max=24, step=1,
                  getValue=function()
                      if Cfg("editBoxFontSize") then return Cfg("editBoxFontSize") end
                      local size
                      if FCF_GetChatWindowInfo then size = select(2, FCF_GetChatWindowInfo(1)) end
                      return size or 12
                  end,
                  setValue=function(v)
                      Set("editBoxFontSize", v)
                      if ECHAT.ApplyFonts then ECHAT.ApplyFonts() end
                  end })
            y = y - h
        end

        -- -- EXTRAS ------------------------------------------------------------
        _, h = W:SectionHeader(parent, "EXTRAS", y); y = y - h

        -- Row 1: Remember Last Chat Lines (+ cog: Max Lines) | Hide Tooltip on Hover
        local histRow
        histRow, h = W:DualRow(parent, y,
            { type="toggle", text="Remember Last Chat Lines",
              tooltip="Restores recent lines after a reload or relog, per character.",
              getValue=function() return Cfg("persistChatHistory") == true end,
              setValue=function(v)
                  Set("persistChatHistory", v)
                  if ECHAT.OnSessionHistoryToggled then
                      ECHAT.OnSessionHistoryToggled(v)
                  elseif ECHAT.InitChatSessionHistory then
                      ECHAT.InitChatSessionHistory()
                  end
              end },
            { type="toggle", text="Hide Tooltip on Hover",
              getValue=function() return Cfg("hideTooltipOnHover") or false end,
              setValue=function(v) Set("hideTooltipOnHover", v) end })
        do
            local lrgn = histRow._leftRegion
            EllesmereUI.BuildInlineCog(lrgn, {
                title = "Session History",
                rows = {
                    { type="slider", label="Max Lines to Keep",
                      min = 20, max = 300, step = 10,
                      get=function() return Cfg("persistChatHistoryMaxLines") or 100 end,
                      set=function(v) Set("persistChatHistoryMaxLines", v) end },
                },
            })
        end
        y = y - h

        -- Sound dropdown: shallow-copy the runtime tables so _menuOpts
        -- (preview icon) doesn't pollute the shared tables.
        local whisperSoundValues = {}
        local whisperSoundPaths = ECHAT.WHISPER_SOUND_PATHS or {}
        local whisperSoundNames = ECHAT.WHISPER_SOUND_NAMES or { none = "Blizzard Default", mute = "None" }
        local whisperSoundOrder = ECHAT.WHISPER_SOUND_ORDER or { "none", "mute" }
        for k, v in pairs(whisperSoundNames) do whisperSoundValues[k] = v end
        whisperSoundValues._menuOpts = {
            itemHeight = 26,
            maxTextWidthPct = 0.8,
            searchable = true,
            iconAtlas = function(key)
                if key == "none" then return nil end
                if not whisperSoundPaths[key] then return nil end
                return EllesmereUI.SOUND_ICON_ATLAS
            end,
            iconPressedAtlas = function(key)
                if not whisperSoundPaths[key] then return nil end
                return EllesmereUI.SOUND_ICON_PRESSED_ATLAS
            end,
            iconOnClick = function(key)
                local path = whisperSoundPaths[key]
                if path then PlaySoundFile(path, "Master") end
            end,
            iconTooltip = function() return "Preview Sound" end,
        }

        -- Row 2: Hide Borders (+ inline inner-border swatches) | Whisper Sound
        -- Stock styles draw none of these borders (Blizzard's frame border
        -- is the border), so the toggle and its swatches are blocked there.
        local hideBordersCfg = { type="toggle", text="Hide Borders",
              getValue=function() return Cfg("hideBorders") or false end,
              setValue=function(v)
                  Set("hideBorders", v)
                  if ECHAT.ApplyBorders then ECHAT.ApplyBorders() end
                  EllesmereUI:RefreshPage()
              end }
        if BS then BS.Gate("chat", hideBordersCfg) end
        local extrasBorderRow
        extrasBorderRow, h = W:DualRow(parent, y,
            hideBordersCfg,
            { type="dropdown", text="Whisper Sound",
              values=whisperSoundValues, order=whisperSoundOrder,
              getValue=function() return Cfg("whisperSoundKey") or "none" end,
              setValue=function(v)
                  Set("whisperSoundKey", v)
                  ECHAT.ApplyWhisperMute()
              end })
        do
            local function SetInnerMode(mode)
                if Cfg("hideBorders") then return end
                Set("innerBorderColorMode", mode)
                if ECHAT.ApplyBorders then ECHAT.ApplyBorders() end
                if ECHAT.ApplyExtendedBackground then ECHAT.ApplyExtendedBackground() end
                if ECHAT.ApplyTabSeparators then ECHAT.ApplyTabSeparators() end
                EllesmereUI:RefreshPage()
            end
            local function InnerAlpha(mode)
                return function()
                    local off = Cfg("hideBorders") or STOCK
                    return off and 0.3 or ((Cfg("innerBorderColorMode") or "custom") == mode and 1 or 0.3)
                end
            end
            -- Accent mode swatch sits left of the custom one (select-mode-
            -- first convention, matching the tab border color trio).
            EllesmereUI.BuildInlineSwatches(extrasBorderRow._leftRegion, {
                { tooltip = "Accent Inner Border Color", hasAlpha = false,
                  getValue = function() return EllesmereUI.GetAccentColor() end,
                  setValue = function() end,
                  onClick = function() SetInnerMode("accent") end,
                  refreshAlpha = InnerAlpha("accent") },
                { tooltip = "Inner Border Color", hasAlpha = true,
                  getValue = function()
                      local c = Cfg("innerBorderColor") or { r=1, g=1, b=1, a=0.06 }
                      return c.r, c.g, c.b, c.a == nil and 0.06 or c.a
                  end,
                  setValue = function(r, g, b, a)
                      Set("innerBorderColor", { r=r, g=g, b=b, a=a })
                      Set("innerBorderColorMode", "custom")
                      if ECHAT.ApplyBorders then ECHAT.ApplyBorders() end
                      if ECHAT.ApplyExtendedBackground then ECHAT.ApplyExtendedBackground() end
                      if ECHAT.ApplyTabSeparators then ECHAT.ApplyTabSeparators() end
                  end,
                  onClick = function(self)
                      if Cfg("hideBorders") then return end
                      if (Cfg("innerBorderColorMode") or "custom") ~= "custom" then
                          SetInnerMode("custom")
                      elseif self._eabOrigClick then
                          self._eabOrigClick(self)
                      end
                  end,
                  refreshAlpha = InnerAlpha("custom") },
            }, {
                -- BlizzStyle.BlockInline's blocker and tooltip.
                disabled = function() return BS and BS.Get("chat") and true or false end,
                disabledTooltip = function() return BS.Label("chat") end,
                requireState = "disabled",
            })
        end
        -- Cog on Whisper Sound: the on-screen alert. A change while it is on
        -- shows a sample alert with the player's own name.
        local function WhisperAlertSample()
            if Cfg("whisperAlert") == true and ECHAT.ShowWhisperAlert then
                ECHAT.ShowWhisperAlert("CHAT_MSG_WHISPER", UnitName("player"),
                    EllesmereUI.L("This is how a whisper looks."), UnitGUID("player"))
            end
        end
        EllesmereUI.BuildInlineCog(extrasBorderRow._rightRegion, {
            title = "Whisper Alert",
            rows = {
                { type="toggle", label="Show Alert on Screen",
                  tooltip="When someone whispers you, their name pops up on screen for a few seconds. Works for Battle.net whispers too. Move it in Unlock Mode.",
                  get=function() return Cfg("whisperAlert") == true end,
                  set=function(v)
                      Set("whisperAlert", v)
                      WhisperAlertSample()
                  end },
                { type="toggle", label="Show Message",
                  disabled=function() return Cfg("whisperAlert") ~= true end,
                  disabledTooltip="Show Alert on Screen",
                  tooltip="Also shows what they wrote, under their name (up to two lines). Turn off to see only who whispered you.",
                  get=function() return Cfg("whisperAlertMessage") ~= false end,
                  set=function(v)
                      Set("whisperAlertMessage", v)
                      WhisperAlertSample()
                  end },
                { type="slider", label="Duration", min=1, max=30, step=1,
                  disabled=function() return Cfg("whisperAlert") ~= true end,
                  disabledTooltip="Show Alert on Screen",
                  tooltip="How many seconds the alert stays on screen before it fades out.",
                  get=function() return tonumber(Cfg("whisperAlertDuration")) or 5 end,
                  set=function(v) Set("whisperAlertDuration", v) end },
            },
        })
        y = y - h

        -- Row 3: Timestamp All Messages | Timestamps
        do
            local tsValues = {
                ["__blizzard"]  = { text = "Use Blizzard Setting" },
                ["none"]        = { text = "None" },
                ["%I:%M "]      = { text = "03:27" },
                ["%I:%M:%S "]   = { text = "03:27:32" },
                ["%I:%M %p "]   = { text = "03:27 PM" },
                ["%I:%M:%S %p "] = { text = "03:27:32 PM" },
                ["%H:%M "]      = { text = "15:27" },
                ["%H:%M:%S "]   = { text = "15:27:32" },
            }
            local tsOrder = {
                "__blizzard", "none", "---",
                "%I:%M ", "%I:%M:%S ", "%I:%M %p ", "%I:%M:%S %p ", "---",
                "%H:%M ", "%H:%M:%S ",
            }
            _, h = W:DualRow(parent, y,
                { type="toggle", text="Timestamp All Messages",
                  tooltip="Also stamps system, loot, achievement and addon lines.",
                  disabled=function() return (Cfg("timestampFormat") or "%I:%M ") == "none" end,
                  disabledTooltip="Set a Timestamps format first",
                  getValue=function() return Cfg("timestampAll") == true end,
                  setValue=function(v)
                      Set("timestampAll", v)
                      if ECHAT.ApplyTimestampCVar then ECHAT.ApplyTimestampCVar() end
                      if ECHAT.EngineQueueRebuildAll then ECHAT.EngineQueueRebuildAll() end
                  end },
                { type="dropdown", text="Timestamps",
                  values=tsValues, order=tsOrder,
                  getValue=function() return Cfg("timestampFormat") or "%I:%M " end,
                  setValue=function(v)
                      Set("timestampFormat", v)
                      if ECHAT.ApplyTimestampCVar then ECHAT.ApplyTimestampCVar() end
                      EllesmereUI:RefreshPage()
                  end })
        end
        y = y - h

        -- Row 4: Shortened Channel Names (+ Use Letters cog) | Class Colored Names
        -- (a checkbox dropdown over the placeholder, which keeps the label and
        -- tooltip; its getter reads both keys the checklist writes, so the Spec
        -- Overrides gold walk marks the slot while either is overridden):
        -- Name of Chatter (classColorChatter, on unless false: the game's own
        -- sender coloring, off holds its chatClassColorOverride CVar) and Names
        -- in Messages (classColorNames, the engine's message text coloring).
        local abbrevRow
        abbrevRow, h = W:DualRow(parent, y,
            { type="toggle", text="Shortened Channel Names",
              tooltip="Shortens channel prefixes, like [Party] to [P].",
              getValue=function() return Cfg("abbreviateChannels") == true end,
              setValue=function(v)
                  Set("abbreviateChannels", v)
                  if ECHAT.EngineSetChannelAbbrev then ECHAT.EngineSetChannelAbbrev(v) end
                  if ECHAT.EngineQueueRebuildAll then ECHAT.EngineQueueRebuildAll() end
                  EllesmereUI:RefreshPage()
              end },
            { type="dropdown", text="Class Colored Names",
              values={ __placeholder = "..." }, order={ "__placeholder" },
              getValue=function()
                  local _ = Cfg("classColorChatter"), Cfg("classColorNames")
                  return "__placeholder"
              end,
              setValue=function() end })
        do
            -- Cog: world channels as letters (the old Ge / T / LD / WD / LFG)
            -- instead of their numbers. Dimmed and inert while the toggle is off.
            local lrgn = abbrevRow._leftRegion
            EllesmereUI.BuildInlineCog(lrgn, {
                disabled = function() return Cfg("abbreviateChannels") ~= true end,
                disabledTooltip = "Shortened Channel Names",
                title = "Shortened Channel Names",
                rows = {
                    { type="toggle", label="Use Letters",
                      tooltip="Letters instead of numbers for General, Trade and similar.",
                      get=function() return Cfg("abbreviateChannelLetters") == true end,
                      set=function(v)
                          Set("abbreviateChannelLetters", v)
                          if ECHAT.EngineSetChannelAbbrevLetters then ECHAT.EngineSetChannelAbbrevLetters(v) end
                          if ECHAT.EngineQueueRebuildAll then ECHAT.EngineQueueRebuildAll() end
                      end },
                },
            })
        end
        if not EllesmereUI._prebuilding then
            local rgn = abbrevRow._rightRegion
            if rgn._control then rgn._control:Hide() end
            local ccnItems = {
                { key = "classColorChatter", label = "Name of Chatter" },
                { key = "classColorNames", label = "Names in Messages",
                  tooltip = "Class colors names inside Say, Yell, Party and Raid text." },
            }
            local ccnDD, ccnRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2, ccnItems,
                function(key)
                    if key == "classColorChatter" then return Cfg(key) ~= false end
                    return Cfg(key) == true
                end,
                function(key, v)
                    Set(key, v and true or false)
                    if key == "classColorChatter" then
                        if ECHAT.ApplyChatterClassColor then ECHAT.ApplyChatterClassColor() end
                    else
                        if ECHAT.ApplyClassColorNames then ECHAT.ApplyClassColorNames(v) end
                        if ECHAT.EngineQueueRebuildAll then ECHAT.EngineQueueRebuildAll() end
                    end
                end,
                nil, nil, nil, nil, nil,
                -- notifyWrites: a tick inside a Spec or Conditional Override
                -- session is captured as it happens, under this row's name
                { undo = true, noAllLabel = true, notifyWrites = true })
            EllesmereUI.PanelPP.Point(ccnDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = ccnDD
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(ccnRefresh)
        end
        y = y - h

        end -- isChat

        return math.abs(y)
    end

    _G._EBS_BuildChatPage = BuildPage

    -- Blizzard Style shows Blizzard's own chat tabs, which take none of the
    -- Tabs page's settings, so the page is not offered there (WoW Forever
    -- paints its own tabs with the Tabs page's typography).
    local blizzTabsStyle = EllesmereUI.BlizzStyle and EllesmereUI.BlizzStyle.Active("chat") == "blizzard"
        and not EllesmereUI.BlizzStyle.Forever("chat")
    local chatPages = blizzTabsStyle and { "Chat", "Sidebar", "Chat Bar" } or { "Chat", "Tabs", "Sidebar", "Chat Bar" }
    -- Chat Bubbles live in Blizzard Skins+: this tab links straight there, so it
    -- is offered only while that module is loaded.
    if EllesmereUI._ModuleNS["EllesmereUIBlizzardSkin"] then chatPages[#chatPages + 1] = "Chat Bubbles" end

    EllesmereUI:RegisterModule("EllesmereUIChat", {
        title       = "Chat",
        description = "Chat frame reskin, clickable URLs, copy chat, sidebar icons.",
        pages       = chatPages,
        pageLinks   = { ["Chat Bubbles"] = { module = "EllesmereUIBlizzardSkin", page = "Chat Bubbles" } },
        buildPage   = function(pageName, p, yOffset) return BuildPage(pageName, p, yOffset) end,
        searchTerms = "chat tabs border spacing background sidebar friends voice url copy whisper channel abbreviate shortened class color names timestamps timestamp all messages font size chat bar channel buttons say party raid guild roll ready check pull",
        onReset = function()
            local d = _G._ECHAT_DB
            if d and d.ResetProfile then d:ResetProfile() end
            RefreshAll()
            EllesmereUI:InvalidatePageCache()
        end,
    })
end)
-- LoadOnDemand: this addon loads after PLAYER_LOGIN, so the event above will never fire; run the init now.
if IsLoggedIn() then initFrame:GetScript("OnEvent")(initFrame) end
