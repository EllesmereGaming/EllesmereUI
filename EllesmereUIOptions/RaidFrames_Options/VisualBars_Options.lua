if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  RaidFrames_Options\VisualBars_Options.lua
--  Raid Frames options: the Health Bar, Absorbs, Power Bar and Text Display
--  sections of the raid and party pages. Called by BuildVisualSections; returns
--  y and the Health Bar custom-border gates Dispels reuses. Shared helpers come
--  from ns._RFO_OptEnv.
-------------------------------------------------------------------------------
local ns = EllesmereUI._ModuleNS["EllesmereUIRaidFrames"]
if not ns then return end  -- module disabled: no options page

-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host (a kept page wrapper and every frame it hands out) are reset and
-- dressed again by the next build instead of made anew; elsewhere this is
-- CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

-- The eyeball hint's tip callout: built by the first raid build that shows it,
-- then kept for the session (every later raid build points it at its own eye).
local eyeHintTip

-- Panel close stops the health and power animations and resets the eye of each
-- tab's latest build (ns._eye[ctx]): registered once for the session, by the
-- first build that has the eyes.
local animEyesOnHide
local function StopAnimEyesOnHide()
    local eyes = ns._eye
    if ns._healthAnimActive then
        if ns.StopHealthAnim then ns.StopHealthAnim() end
        if eyes then
            for _, eye in pairs(eyes) do
                if eye.refreshHealthEye then eye.refreshHealthEye() end
            end
        end
    end
    if ns._powerAnimActive then
        if ns.StopPowerAnim then ns.StopPowerAnim() end
        if eyes then
            for _, eye in pairs(eyes) do
                if eye.refreshPowerEye then eye.refreshPowerEye() end
            end
        end
    end
end

-- The tab's settings as one table, for EllesmereUI.GradientEndModes: a read is
-- the tab's value (env.SGet: on a custom party section an unset party key reads
-- the raid's), a write goes to the stored key (env.SWrite). There the End's
-- Custom chip stores false, not nil, so the party keeps its own Custom while the
-- raid follows a mode (false reads as unset everywhere else).
local function TabSettingsView(env)
    return setmetatable({}, {
        __index = function(_, k) return env.SGet(k) end,
        __newindex = function(_, k, v)
            if v == nil and env.SKey(k) ~= k then v = false end
            env.SWrite(k, v)
        end,
    })
end

local function BuildVisualBars(parent, y, W, onSection, EYE)
    local env = ns._RFO_OptEnv
    local AbbreviateNumbers, absorbStyleOrder, absorbStyleValues, db = env.AbbreviateNumbers, env.absorbStyleOrder, env.absorbStyleValues, env.db
    local hbtOrder, hbtValues, healAbsorbStyleOrder, healthColorOrder = env.hbtOrder, env.hbtValues, env.healAbsorbStyleOrder, env.healthColorOrder
    local healthColorValues, IsPreviewOff, maxHealthStyleOrder = env.healthColorValues, env.IsPreviewOff, env.maxHealthStyleOrder
    local optState, PP, ReloadAndUpdate = env.optState, env.PP, env.ReloadAndUpdate
    local SGet, SGetPx, SSet, SVal = env.SGet, env.SGetPx, env.SSet, env.SVal
    local SWrite = env.SWrite
    local TexBgRowCfg = env.TexBgRowCfg
    -- The Gradients' End mode keys are read and written through it.
    local tabView = TabSettingsView(env)
    local _, h
    local row
    local _secY  -- section start tracker
    -------------------------------------------------------------------
    --  HEALTH BAR
    -------------------------------------------------------------------
    _secY = y
    local healthHeader
    healthHeader, h = W:SectionHeader(parent, "HEALTH BAR", y); y = y - h

    -- Eyeball: animate health bars (damage/healing simulation); built on raid + party pages, reads the active frame set via ns.PvActiveFrames().
    if not EllesmereUI._prebuilding then
        local EYE_VISIBLE   = EllesmereUI.EYE_VISIBLE_ICON
        local EYE_INVISIBLE = EllesmereUI.EYE_INVISIBLE_ICON
        -- State lives on ns (single shared ticker) so raid and party eyeball builds drive one animation and start/stop works across both. ns._healthAnimActive is the truth the renderer reads.
        ns._healthAnimState = ns._healthAnimState or {}

        local function StopHealthAnim()
            if ns._healthAnimTicker then
                ns._healthAnimTicker:Cancel()
                ns._healthAnimTicker = nil
            end
            ns._healthAnimActive = false
            -- Pause: persist animated values so they stay on screen.
            local phv = ns.PvHealthValues()
            if phv then
                for i, st in ipairs(ns._healthAnimState) do
                    phv[i] = st.current
                end
            end
        end
        -- Exposed for onModuleLeave below.
        ns.StopHealthAnim = StopHealthAnim

        local function StartHealthAnim()
            if ns._healthAnimTicker then return end
            ns._healthAnimActive = true
            wipe(ns._healthAnimState)

            local frames = ns.PvActiveFrames()
            for i = 1, ns.PvActiveCount() do
                local f = frames[i]
                if f and f._health then
                    ns._healthAnimState[i] = {
                        frame = f,
                        current = f._healthPct or (40 + math.random(60)),
                        target = 20 + math.random(80),
                        snapTimer = math.random() * 2,
                        nextSnap = 1.2 + math.random() * 1.6,
                    }
                end
            end

            local smoothInterp = Enum and Enum.StatusBarInterpolation
                and Enum.StatusBarInterpolation.ExponentialEaseOut
            ns._healthAnimTicker = C_Timer.NewTicker(0.1, function()
                if not ns._healthAnimActive then return end
                -- Real preview contract: ticks must render effective-overlay values only, never the panel view's swapped values.
                local s = ns.PvSettings()
                local smooth = s.smoothBars
                local invert = ns.RF_IsInvertedFill(s)

                for i, st in ipairs(ns._healthAnimState) do
                    local f = st.frame
                    if f and f._health and not f._pvHideHealthText then
                        -- Per-unit staggered timer, same cadence smooth or not.
                        st.snapTimer = st.snapTimer + 0.1
                        if st.snapTimer < st.nextSnap then
                        else
                            st.snapTimer = 0
                            st.nextSnap = 1.2 + math.random() * 1.6
                            st.current = st.target
                            st.target = 15 + math.random(85)

                            local barPct = invert and (100 - st.current) or st.current
                            if smooth and smoothInterp then
                                f._health:SetValue(barPct, smoothInterp)
                            else
                                f._health:SetValue(barPct)
                            end

                            -- The texts following health (Custom texts reading it included).
                            local pv = f._pv
                            if pv then
                                pv.hpPct = st.current
                                ns.RF_TextPreviewTick(f, "hp")
                            end

                            -- Fill color only moves in gradient modes. Its alpha: the Fill
                            -- Opacity, or the fill's share of it under a Health Bar Overlay.
                            local mode = s.healthColorMode
                            local fa = (mode == "classic" or mode == "customDynamic" or mode == "classReactive")
                                and ns.RF_SetHealthFillAlpha(f._health, (s.healthBarOpacity or 100) / 100, true)
                            if mode == "classic" then
                                local pct = st.current / 100
                                local r = pct < 0.5 and 1 or (1 - (pct - 0.5) * 2)
                                local g = pct > 0.5 and 1 or (pct * 2)
                                f._health:SetStatusBarColor(r, g, 0, fa)
                            elseif mode == "customDynamic" then
                                local r, g, b = ns.ResolveDynamicColor(s, st.current / 100)
                                f._health:SetStatusBarColor(r, g, b, fa)
                            elseif mode == "classReactive" then
                                local r, g, b = ns.ResolveClassReactiveColor(s, f._classToken, st.current / 100)
                                f._health:SetStatusBarColor(r, g, b, fa)
                            end
                        end -- snapTimer ready
                    end
                end
            end)
        end

        -- Eye button anchors to the section header's label FontString.
        local headerLabel
        for _, rgn in ipairs({ healthHeader:GetRegions() }) do
            if rgn.GetText and EllesmereUI.EnKey(rgn:GetText()) == "HEALTH BAR" then
                headerLabel = rgn; break
            end
        end
        local eyeBtn = CreateFrame("Button", nil, healthHeader)
        eyeBtn:SetSize(24, 24)
        if headerLabel then
            eyeBtn:SetPoint("LEFT", headerLabel, "RIGHT", 5, 0)
        else
            eyeBtn:SetPoint("LEFT", healthHeader, "BOTTOMLEFT", 85, 8)
        end
        eyeBtn:SetFrameLevel(healthHeader:GetFrameLevel() + 5)
        EllesmereUI.SetGlyphAlpha(eyeBtn, 0.4)
        local eyeTex = eyeBtn:CreateTexture(nil, "OVERLAY")
        eyeTex:SetAllPoints()
        local function RefreshHealthEye()
            if IsPreviewOff() then
                eyeTex:SetTexture(EYE_VISIBLE)
                EllesmereUI.SetGlyphAlpha(eyeBtn, 0.15)
                return
            end
            eyeTex:SetTexture(ns._healthAnimActive and EYE_INVISIBLE or EYE_VISIBLE)
            EllesmereUI.SetGlyphAlpha(eyeBtn, 0.4)
        end
        RefreshHealthEye()
        EYE.refreshHealthEye = RefreshHealthEye
        ns._stopHealthAnim = StopHealthAnim
        ns._startHealthAnim = StartHealthAnim
        eyeBtn:SetScript("OnClick", function()
            if IsPreviewOff() then return end
            if ns._healthAnimActive then
                StopHealthAnim()
            else
                if ns._indicatorsVisible then
                    ns._indicatorsVisible = false
                    if EYE.refreshIndicatorEye then EYE.refreshIndicatorEye() end
                end
                StartHealthAnim()
            end
            RefreshHealthEye()
            if ns.PvRefresh then ns.PvRefresh() end
        end)
        eyeBtn:SetScript("OnEnter", function(self)
            if IsPreviewOff() then
                EllesmereUI.ShowWidgetTooltip(self, "Enable preview to use")
                return
            end
            EllesmereUI.SetGlyphAlpha(self, 0.7)
            EllesmereUI.ShowWidgetTooltip(self, ns._healthAnimActive and "Stop health bar effects" or "Preview health bar effects")
        end)
        eyeBtn:SetScript("OnLeave", function(self)
            if not IsPreviewOff() then EllesmereUI.SetGlyphAlpha(self, 0.4) end
            EllesmereUI.HideWidgetTooltip()
        end)

        if not animEyesOnHide then
            animEyesOnHide = true
            EllesmereUI:RegisterOnHide(StopAnimEyesOnHide)
        end

        -- One-time eyeball hint, raid/main page only. On the panel body like
        -- the other panel tips: it hides with the window when it collapses and
        -- rides the panel scale. One tip for the session, anchored to the eye
        -- of the build that shows it and faded in only when it was hidden.
        -- ns._rfEyeHintTip holds it while undismissed (the page, module and
        -- panel hooks show and hide it through that field); Okay clears it.
        if not optState._partyCtx and not (EllesmereUIDB and EllesmereUIDB.rfEyeHintSeen) then
            if not eyeHintTip then
                eyeHintTip = EllesmereUI.BuildTipCallout(EllesmereUI._panelBody, {
                    width = 310, pp = PP,
                    text = EllesmereUI.L("Click this eye icon to preview live\nhealth bar effects like absorbs and healing."),
                    fontSize = 10, textTop = 12, textInset = 24, spacing = 4, bgAlpha = 0.95,
                    btnW = 70, btnH = 22, btnBottom = 10, btnFontSize = 10,
                    onOkay = function()
                        ns._rfEyeHintTip = nil
                        EllesmereUIDB = EllesmereUIDB or {}
                        EllesmereUIDB.rfEyeHintSeen = true
                    end,
                })
            end
            eyeHintTip:ClearAllPoints()
            eyeHintTip:SetPoint("TOP", eyeBtn, "BOTTOM", 0, -14)
            ns._rfEyeHintTip = eyeHintTip
            if not eyeHintTip:IsShown() then EllesmereUI.ShowTipCallout(eyeHintTip) end
        end
    end  -- health eyeball

    local texRow
    texRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Health Bar Texture", values=hbtValues, order=hbtOrder,
          getValue=function() return SVal("healthBarTexture", "atrocity") end,
          setValue=function(v) SSet("healthBarTexture", v) end },
        { type="slider", text="Fill Opacity", min=0, max=100, step=1,
          disabled=function() return SVal("healthColorMode", "class") == "dark" end,
          disabledTooltip="Not available in Dark Mode", rawTooltip=true,
          getValue=function() return SVal("healthBarOpacity", 100) end,
          setValue=function(v) SSet("healthBarOpacity", v) end });
    -- Vertical Fill cog lives in the Health Bar party-sync section, so an unsynced party tab keeps its own value.
    do
        local lrgn = texRow._leftRegion
        EllesmereUI.BuildInlineCog(lrgn, {
            title = "Health Bar Fill",
            rows = {
                ns.RF_PartyKitGate({ type="toggle", label="Vertical Fill",
                  get=function() return SVal("healthVerticalFill", false) end,
                  -- RefreshPage re-labels Absorbs Placement for the new axis; cog popups bake labels in on first build.
                  set=function(v) SSet("healthVerticalFill", v); EllesmereUI:RefreshPage() end }),
                ns.RF_PartyKitGate({ type="toggle", label="Fill Missing Health",
                  tooltip="The bar grows as the unit loses health.",
                  get=function() return SVal("healthInvertFill", false) end,
                  set=function(v) SSet("healthInvertFill", v) end }),
                TexBgRowCfg(SVal, SSet),
            },
        })
    end
    y = y - h

    row, h = W:DualRow(parent, y,
        { type="dropdown", text="Fill Color", values=healthColorValues, order=healthColorOrder,
          tooltip="Custom Dynamic Colors blends between three colors by health.",
          getValue=function() return SVal("healthColorMode", "class") end,
          setValue=function(v)
              SSet("healthColorMode", v)
              -- "dark" feeds the Dark Mode conditional-override condition.
              EllesmereUI.Conditions_Recheck()
              EllesmereUI:RefreshPage()
          end },
        { type="slider", text="Background", min=0, max=100, step=1,
          disabled=function() return SVal("healthColorMode", "class") == "dark" end,
          disabledTooltip="Not available in Dark Mode. Dark Mode colors can be adjusted in Appearance -> Bars.", rawTooltip=true,
          getValue=function() return SVal("bgDarkness", 50) end,
          setValue=function(v) SSet("bgDarkness", v) end });  y = y - h
    -- Fill Color's "dark" choice IS the Dark Mode condition's input, so lock the dropdown while a Dark Mode conditional is being edited -- else the override could capture a mode change that flips its own condition.
    if not EllesmereUI._prebuilding then
        EllesmereUI.SpecOverrides_AttachEditLock(row._leftRegion,
            "Fill Color's Dark Mode choice drives a Dark Mode override condition, so it can't be changed while editing an override",
            EllesmereUI.SpecOverrides_DarkCondEditActive)
    end
    -- Custom fill swatch plus the three Custom Dynamic stop swatches (100/50/0%) share one inline slot; the Fill Color mode decides which set is interactive.
    do
        local rgn = row._leftRegion

        -- Gradient thresholds cog: built first so every swatch lands left of it; live only in Custom Dynamic.
        local thresholdCog = EllesmereUI.BuildInlineCog(rgn, {
            disabled = function() return SVal("healthColorMode", "class") ~= "customDynamic" end,
            disabledTooltip = "Only available with Custom Dynamic Colors",
            rawTooltip = true,
            title = "Gradient Thresholds",
            rows = {
                { type="slider", label="Low Threshold (%)", min=0, max=20, step=1,
                  tooltip="At or below this health, the 0% color is used fully.",
                  get=function() return SVal("dynamicLow", 0) end,
                  set=function(v) SSet("dynamicLow", v) end },
                { type="slider", label="High Threshold (%)", min=80, max=100, step=1,
                  tooltip="At or above this health, the 100% color is used fully.",
                  get=function() return SVal("dynamicHigh", 100) end,
                  set=function(v) SSet("dynamicHigh", v) end },
            },
        })

        -- The fill Gradient (the parent's gradient swatch): from the fill color to
        -- its own end color, in the Class Color and Custom Color fills only (the
        -- other fills paint from curves the game may keep secret). Its Start is
        -- the fill color; a pick there switches the fill to Custom Color.
        local function FillMode() return SVal("healthColorMode", "class") end
        local function CustomFillRGB()
            local c = SGet("customFillColor")
            if c then return c.r, c.g, c.b, 1 end
            return 37/255, 193/255, 29/255, 1
        end
        local function PlayerClassRGB()
            local _, ct = UnitClass("player")
            local cc = ct and EllesmereUI.GetClassColor(ct)
            if cc then return cc.r, cc.g, cc.b, 1 end
            return 0.5, 0.5, 0.5, 1
        end
        -- Its stops' chips: Start's Class is the Class Color fill (the row's own
        -- mode), End's the new healthGradientEndMode (unset = the picked color).
        local healthEndModes = EllesmereUI.GradientEndModes(function() return tabView end,
            "healthGradientEndMode", ReloadAndUpdate, { "class" })
        local healthGradient = {
            tooltip = "Gradient", hasAlpha = false,
            disabled = function() local m = FillMode(); return m ~= "class" and m ~= "custom" end,
            disabledTooltip = "Gradients work with the Class Color and Custom Color fills.", rawTooltip = true,
            getValue = function()
                local c = SGet("healthGradientColor")
                if c then return c.r, c.g, c.b, 1 end
                return 0.20, 0.20, 0.80, 1
            end,
            setValue = function(r, g, b)
                SWrite("healthGradientColor", { r = r, g = g, b = b })
                ReloadAndUpdate()
            end,
            gradientPicker = {
                enabled = function() return SVal("healthGradientEnabled", false) == true end,
                setEnabled = function(v) SSet("healthGradientEnabled", v and true or false) end,
                dir = function() return SVal("healthGradientDir", "HORIZONTAL") == "VERTICAL" and "VERTICAL" or "HORIZONTAL" end,
                setDir = function(v) SSet("healthGradientDir", v) end,
                start = function()
                    if FillMode() == "custom" then return CustomFillRGB() end
                    return PlayerClassRGB()
                end,
                setStart = function(r, g, b)
                    SWrite("customFillColor", { r = r, g = g, b = b })
                    if FillMode() ~= "custom" then SSet("healthColorMode", "custom") else ReloadAndUpdate() end
                end,
                startModes = {
                    { id = "class", label = "Class",
                      on = function() return FillMode() == "class" end,
                      set = function() SSet("healthColorMode", "class") end,
                      color = PlayerClassRGB, follows = "Follows each unit's class color" },
                },
                startCustom = CustomFillRGB,
                endModes = healthEndModes,
                startNote = function()
                    if FillMode() == "class" then
                        return "Each member's class color (yours shown here). Picking a color switches the fill to Custom Color."
                    end
                end,
                snapshot = function()
                    local SKey = env.SKey
                    return EllesmereUI.KeySnapshot(env.db.profile, ReloadAndUpdate, SKey("healthGradientEnabled"),
                        SKey("healthGradientDir"), SKey("healthGradientColor"), SKey("healthGradientEndMode"),
                        SKey("customFillColor"), SKey("healthColorMode"))
                end,
            },
        }

        local customFillColorGet = function()
            local c = SGet("customFillColor")
            if c then return c.r, c.g, c.b, 1 end
            return 37/255, 193/255, 29/255, 1
        end
        local customFillColorSet = function(r, g, b)
            SWrite("customFillColor", { r=r, g=g, b=b })
            ReloadAndUpdate()
        end
        EllesmereUI.PrebuildSwatchCapture(rgn, customFillColorGet, customFillColorSet)
        -- The thresholds belong to Custom Dynamic alone: Class Reactive shows the 0% swatch
        -- too, and its curve ends at 0% whatever they say.
        local function Thresholded() return SVal("healthColorMode", "class") == "customDynamic" end
        local dynDefs = {
            { key = "dynamicColor100", def = { r = 0, g = 1, b = 0 }, label = "100%",
              tip = function()
                  local hi = SVal("dynamicHigh", 100)
                  if hi >= 100 or not Thresholded() then return "Health bar color at full (100%) health" end
                  return EllesmereUI.Lf("Health bar color at %d%% health and above", hi)
              end },
            { key = "dynamicColor50",  def = { r = 0xEC/255, g = 0xEC/255, b = 0x32/255 }, label = "50%",
              tip = function() return "Health bar color at half (50%) health" end },
            { key = "dynamicColor0",   def = { r = 0xE3/255, g = 0x30/255, b = 0x30/255 }, label = "0%",
              tip = function()
                  local lo = SVal("dynamicLow", 0)
                  if lo <= 0 or not Thresholded() then return "Health bar color at empty (0%) health" end
                  return EllesmereUI.Lf("Health bar color at %d%% health and below", lo)
              end },
        }
        local function DynColorGet(dd)
            return function()
                local c = SGet(dd.key) or dd.def
                return c.r, c.g, c.b, 1
            end
        end
        local function DynColorSet(dd)
            return function(r, g, b)
                SWrite(dd.key, { r=r, g=g, b=b })
                ReloadAndUpdate()
            end
        end
        for i = #dynDefs, 1, -1 do
            EllesmereUI.PrebuildSwatchCapture(rgn, DynColorGet(dynDefs[i]), DynColorSet(dynDefs[i]), nil, dynDefs[i].tip())
        end
        if not EllesmereUI._prebuilding then
            local swatch = EllesmereUI.BuildColorSwatch(
                rgn, row:GetFrameLevel() + 3,
                customFillColorGet,
                customFillColorSet, false, EllesmereUI.INLINE_SWATCH_SIZE)
            swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
            rgn._lastInline = swatch
            -- Blocking overlay: non-clickable + tooltip unless Fill Color is Custom.
            local block = CreateFrame("Frame", nil, swatch)
            block:SetAllPoints()
            block:SetFrameLevel(swatch:GetFrameLevel() + 10)
            block:EnableMouse(true)
            block:SetScript("OnEnter", function() EllesmereUI.ShowWidgetTooltip(swatch, "Only available with Custom fill color") end)
            block:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            -- While the Gradient is on, the Custom swatch dims and its click turns the Gradient off.
            -- Under Class Color the swatch is no mode of its own (the dropdown picks the fill), so
            -- there its click only turns the Gradient off: it is the row's one way off there
            -- (tester report 2026-11-27: the Gradient could not be turned off under Class Color).
            local customAlpha = EllesmereUI.GradientSibling(rgn, swatch,
                { refreshAlpha = function() return FillMode() == "custom" and 1 or 0.3 end,
                  offOnly = function() return FillMode() ~= "custom" end }, healthGradient, true)
            local function GradientOn()
                return healthGradient.gradientPicker.enabled() and not healthGradient.disabled()
            end

            -- Three gradient-stop swatches, built right-to-left so the visual order reads 100% | 50% | 0%; tooltips carry the pct.
            local dynSwatches = {}
            local prevAnchor = thresholdCog or rgn._control
            for i = #dynDefs, 1, -1 do
                local dd = dynDefs[i]
                local get = DynColorGet(dd)
                local sw = EllesmereUI.BuildColorSwatch(
                    rgn, row:GetFrameLevel() + 3,
                    get, DynColorSet(dd), false, 18)
                EllesmereUI.NameCaptureAccessor(rgn, get, dd.tip())
                sw:SetPoint("RIGHT", prevAnchor, "LEFT", (prevAnchor == thresholdCog or prevAnchor == rgn._control) and -8 or -6, 0)
                sw:HookScript("OnEnter", function() EllesmereUI.ShowWidgetTooltip(sw, dd.tip()) end)
                sw:HookScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                dynSwatches[i] = sw
                prevAnchor = sw
            end

            local function UpdateSwatchVis()
                local mode = SVal("healthColorMode", "class")
                local isDynamic = mode == "customDynamic"
                -- Class Reactive shares the dynamic stops but its 100% color IS
                -- the class color: only the 0%/50% swatches apply there.
                local isClassReactive = mode == "classReactive"
                -- Single custom swatch: live only in Custom mode, dimmed+blocked in other modes, fully HIDDEN in Dynamic/Class Reactive modes so it doesn't sit behind the dynamic swatches.
                -- Under Class Color with the Gradient on it stays dimmed but takes the click that
                -- turns the Gradient off (customAlpha's offOnly).
                if isDynamic or isClassReactive then
                    swatch:Hide(); block:Hide()
                else
                    swatch:Show()
                    if mode == "custom" or GradientOn() then swatch:SetAlpha(customAlpha()); block:Hide()
                    else swatch:SetAlpha(0.3); block:Show() end
                end
                for i, sw in ipairs(dynSwatches) do
                    -- dynSwatches[1] = the 100% stop (class-driven in Class Reactive).
                    if isDynamic or (isClassReactive and i > 1) then sw:Show() else sw:Hide() end
                end
            end
            EllesmereUI.RegisterWidgetRefresh(UpdateSwatchVis)
            UpdateSwatchVis()
        end
        -- The Gradient swatch, left of the Custom swatch (the search finds it as
        -- "Gradient" under this row). Hidden in the fills that show the three
        -- stop swatches, which take that place.
        EllesmereUI.BuildInlineSwatches(rgn, { healthGradient })
        if not EllesmereUI._prebuilding then
            local gradSw = rgn._lastInline
            local function GradientVis()
                local m = FillMode()
                gradSw:SetShown(m ~= "customDynamic" and m ~= "classReactive")
            end
            EllesmereUI.RegisterWidgetRefresh(GradientVis)
            GradientVis()
        end
    end
    -- Background Custom + Class swatch pair: clicking either toggles bgClassColored, the inactive one dims (mirrors the fill picker).
    -- The background Gradient (the parent's gradient swatch) sits left of them: from the
    -- background color (its Start; a pick there is the custom color) to its own color, not
    -- in Dark Mode or under Textured Background; while it is on the pair dims and a click
    -- on either turns it off. Its stops' chips: Start's Class is Class Colored
    -- Background (the row's own mode), End's the new bgGradientEndMode (unset =
    -- the picked color).
    local function BgPlayerClassRGB()
        local _, ct = UnitClass("player")
        local cc = ct and EllesmereUI.GetClassColor(ct)
        if cc then return cc.r, cc.g, cc.b, 1 end
        return 1, 1, 1, 1
    end
    local function CustomBgRGB()
        local c = SGet("customBgColor")
        if c then return c.r, c.g, c.b, 1 end
        return 17/255, 17/255, 17/255, 1
    end
    local bgGradient = {
        tooltip = "Gradient", hasAlpha = false,
        disabled = function() return SVal("healthColorMode", "class") == "dark" or SVal("textureBg", false) end,
        disabledTooltip = function()
            if SVal("healthColorMode", "class") == "dark" then
                return "Not available in Dark Mode. Dark Mode colors can be adjusted in Appearance -> Bars."
            end
            return "Not available with Textured Background."
        end, rawTooltip = true,
        getValue = function()
            local c = SGet("bgGradientColor")
            if c then return c.r, c.g, c.b, 1 end
            return 0.20, 0.20, 0.80, 1
        end,
        setValue = function(r, g, b)
            SWrite("bgGradientColor", { r = r, g = g, b = b })
            ReloadAndUpdate()
        end,
        gradientPicker = {
            enabled = function() return SVal("bgGradientEnabled", false) == true end,
            setEnabled = function(v) SSet("bgGradientEnabled", v and true or false) end,
            dir = function() return SVal("bgGradientDir", "HORIZONTAL") == "VERTICAL" and "VERTICAL" or "HORIZONTAL" end,
            setDir = function(v) SSet("bgGradientDir", v) end,
            start = function()
                if SVal("bgClassColored", false) then return BgPlayerClassRGB() end
                return CustomBgRGB()
            end,
            setStart = function(r, g, b)
                SWrite("customBgColor", { r = r, g = g, b = b })
                if SVal("bgClassColored", false) then SSet("bgClassColored", false) else ReloadAndUpdate() end
            end,
            startModes = {
                { id = "class", label = "Class",
                  on = function() return SVal("bgClassColored", false) and true or false end,
                  set = function() SSet("bgClassColored", true) end,
                  color = BgPlayerClassRGB, follows = "Follows each unit's class color" },
            },
            startCustom = CustomBgRGB,
            endModes = EllesmereUI.GradientEndModes(function() return tabView end,
                "bgGradientEndMode", ReloadAndUpdate, { "class" }),
            startNote = function()
                if SVal("bgClassColored", false) then
                    return "Each member's class color (yours shown here). Picking a color switches to the custom background color."
                end
            end,
            snapshot = function()
                local SKey = env.SKey
                return EllesmereUI.KeySnapshot(env.db.profile, ReloadAndUpdate, SKey("bgGradientEnabled"),
                    SKey("bgGradientDir"), SKey("bgGradientColor"), SKey("bgGradientEndMode"),
                    SKey("customBgColor"), SKey("bgClassColored"))
            end,
        },
    }
    -- The search finds the Gradient under the row, so the list is built outside the
    -- prebuild guard. The pair is blocked in Dark Mode, which has no background.
    EllesmereUI.BuildInlineSwatches(row._rightRegion, {
        bgGradient,
        { tooltip = "Custom Background Color", hasAlpha = false,
          getValue = function()
              local c = SGet("customBgColor")
              if c then return c.r, c.g, c.b, 1 end
              return 17/255, 17/255, 17/255, 1
          end,
          setValue = function(r, g, b)
              SWrite("customBgColor", { r=r, g=g, b=b })
              ReloadAndUpdate()
          end,
          onClick = function(self)
              if SVal("bgClassColored", false) then
                  SSet("bgClassColored", false)
                  ReloadAndUpdate(); EllesmereUI:RefreshPage()
                  return
              end
              if self._eabOrigClick then self._eabOrigClick(self) end
          end,
          refreshAlpha = function() return SVal("bgClassColored", false) and 0.3 or 1 end },
        -- Class swatch shows the player's class color and is not editable.
        { tooltip = "Class Colored Background", hasAlpha = false,
          getValue = BgPlayerClassRGB,
          setValue = function() end,
          onClick = function()
              SSet("bgClassColored", true)
              ReloadAndUpdate(); EllesmereUI:RefreshPage()
          end,
          refreshAlpha = function() return SVal("bgClassColored", false) and 1 or 0.3 end },
    }, {
        disabled = function() return SVal("healthColorMode", "class") == "dark" end,
        disabledTooltip = "Not available in Dark Mode. Dark Mode colors can be adjusted in Appearance -> Bars.",
        rawTooltip = true,
    })

    -- Rows the test panel's Edit buttons scroll to. The search prebuild's rows
    -- are stand-ins, so it records them in a scratch table instead.
    ns._editTargets = ns._editTargets or {}
    local editTargets = EllesmereUI._prebuilding and {} or ns._editTargets

    -- Heal Prediction: a checkbox dropdown over the toggle's keys. Players = healPrediction, as
    -- before; Pets = healPredictionPets, which with nothing saved reads off, and on WoW Forever
    -- follows Players (the runtime twin: ns.RF_HealPredPets).
    local function HealPredPets()
        local v = SGet("healPredictionPets")
        if v == nil then return EllesmereUI.IS_FOREVER == true and SVal("healPrediction", false) == true end
        return v == true
    end
    local function HealPredAny()
        return SVal("healPrediction", false) == true or HealPredPets()
    end
    local healPredRow
    healPredRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Heal Prediction",
          values={ __placeholder = "All" }, order={ "__placeholder" },
          getValue=function() return "__placeholder" end,
          setValue=function() end },
        { type="slider", text="Prediction Opacity", min=5, max=100, step=1,
          disabled=function() return not HealPredAny() end,
          disabledTooltip="Heal Prediction",
          getValue=function() return SVal("healPredOpacity", 75) end,
          setValue=function(v) SSet("healPredOpacity", v) end });  y = y - h
    editTargets.healPrediction = healPredRow
    local healPredColorGet = function()
        local c = SGet("healPredColor")
        if c then return c.r, c.g, c.b, 1 end
        return 102/255, 243/255, 102/255, 1
    end
    local healPredColorSet = function(r, g, b)
        SWrite("healPredColor", { r=r, g=g, b=b })
        ReloadAndUpdate()
    end
    local healPredItems = { { key = "players", label = "Players" }, { key = "pets", label = "Pets" } }
    local function HealPredOn(k)
        if k == "pets" then return HealPredPets() end
        return SVal("healPrediction", false) == true
    end
    local function HealPredWrite(k, v)
        if k == "pets" then
            SSet("healPredictionPets", v)
        else
            -- Pets still following Players keep what they show now.
            if EllesmereUI.IS_FOREVER == true and SGet("healPredictionPets") == nil then
                SWrite("healPredictionPets", HealPredPets())
            end
            SSet("healPrediction", v)
        end
    end
    -- Compare Profiles reads the boxes and the swatch, frameless pass included.
    EllesmereUI.CompareCheckItems(healPredRow._leftRegion, "Heal Prediction", healPredItems, HealPredOn, nil, HealPredWrite)
    local hpCmp = rawget(healPredRow._leftRegion, "_cmpCfg")
    local function WithColor(cfg)
        cfg.accessors[#cfg.accessors + 1] = { type = "colorpicker", text = "Heal Prediction Color",
            getValue = healPredColorGet, setValue = healPredColorSet }
        return cfg
    end
    if type(hpCmp) == "table" then WithColor(hpCmp)
    elseif hpCmp then rawset(healPredRow._leftRegion, "_cmpCfg", function() return WithColor(hpCmp()) end) end
    EllesmereUI.PrebuildSwatchCapture(healPredRow._leftRegion, healPredColorGet, healPredColorSet)
    if not EllesmereUI._prebuilding then
        local rgn = healPredRow._leftRegion
        if rgn._control then rgn._control:Hide() end
        local cbDD, cbRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            rgn, 170, rgn:GetFrameLevel() + 2, healPredItems, HealPredOn,
            function(k, v)
                HealPredWrite(k, v)
                EllesmereUI:RefreshPage()
            end, nil, nil, nil, nil, nil, { undo = true, notifyWrites = true })
        PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
        rgn._control = cbDD
        rgn._lastInline = nil
        local swatch, swatchUpdate = EllesmereUI.BuildColorSwatch(
            rgn, healPredRow:GetFrameLevel() + 3,
            healPredColorGet,
            healPredColorSet, false, EllesmereUI.INLINE_SWATCH_SIZE)
        swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
        rgn._lastInline = swatch
        -- A write from outside the row (undo, a Compare import) shows on the
        -- next page refresh: the dropdown's summary and the swatch's colour.
        local function UpdateHealPredSwatchVis()
            if cbRefresh then cbRefresh() end
            if swatchUpdate then swatchUpdate() end
            swatch:SetAlpha(HealPredAny() and 1 or 0.3)
        end
        EllesmereUI.RegisterWidgetRefresh(UpdateHealPredSwatchVis)
        UpdateHealPredSwatchVis()
    end

    -- Color Custom Borders (the Threat Borders and Dispel Border cogs) recolors the
    -- frame's own border, so it needs one to recolor: the EllesmereUI style, a Border
    -- Style other than Solid and a Border Size above 0 (runtime twin:
    -- ns.RF_CustomBorderOn), and no Compact Mode, whose shared outline stands in for
    -- the frame's border. Cog rows re-check this on every open.
    local function CustomBorderOff()
        if ns.RF_CompactOnTab(optState._partyCtx) then return true end
        if ns.RF_Stock and ns.RF_Stock() then return true end
        local tex = SGet("borderTexture")
        return tex == nil or tex == "" or tex == "solid" or SVal("borderSize", 1) <= 0
    end
    local function CustomBorderOffTip()
        if ns.RF_CompactOnTab(optState._partyCtx) then return "Compact Mode" end
        if ns.RF_Stock and ns.RF_Stock() then
            return EllesmereUI.BlizzStyle and EllesmereUI.BlizzStyle.Label("raidframes")
        end
        local tex = SGet("borderTexture")
        if tex == nil or tex == "" or tex == "solid" then
            return "This option requires a Border Style other than Solid."
        end
        return "This option requires a Border Size above 0."
    end

    local smoothThreatRow
    smoothThreatRow, h = W:DualRow(parent, y,
        { type="toggle", text="Smooth Health Bars",
          getValue=function() return SVal("smoothBars", true) end,
          setValue=function(v) SSet("smoothBars", v) end },
        { type="slider", text="Threat Borders", min=0, max=4, step=1,
          getValue=function() return SVal("threatBorderSize", 2) end,
          setValue=function(v) SSet("threatBorderSize", v) end });  y = y - h
    editTargets.threat = smoothThreatRow
    editTargets.animateBars = smoothThreatRow
    -- Cog on Threat Borders: Color Custom Borders recolors the frame's own border in
    -- the threat color on aggro, drawn instead of the inner border (the slider's
    -- size still applies whenever the recolor cannot).
    do
        local rgn = smoothThreatRow._rightRegion
        -- Its only row needs a custom border: dimmed, with the reason, until there is one.
        EllesmereUI.BuildInlineCog(rgn, {
            disabled = CustomBorderOff, disabledTooltip = CustomBorderOffTip, requireState = "disabled",
            title = "Threat Borders",
            rows = {
                { type="toggle", label="Color Custom Borders",
                  tooltip="Recolors the frame border instead of drawing a separate one.",
                  disabled=CustomBorderOff,
                  disabledTooltip=CustomBorderOffTip,
                  requireState="disabled",
                  get=function()
                      return not ns.RF_CompactOnTab(optState._partyCtx)
                          and SVal("threatCustomBorder", false)
                  end,
                  set=function(v)
                      if v and CustomBorderOff() then return end
                      SSet("threatCustomBorder", v)
                  end },
            },
        })
    end

    -------------------------------------------------------------------
    --  ABSORBS
    --  Own party-sync section ("absorbs"); pre-split profiles inherit the
    --  Health Bar sync state via ns._NormalizePartySyncSections.
    -------------------------------------------------------------------
    local absorbsHeader
    if onSection then onSection("healthBar", _secY, y) end; _secY = y
    absorbsHeader, h = W:SectionHeader(parent, "ABSORBS", y); y = y - h

    -- Eyeball: toggle shield/heal-absorb effects on the preview frames.
    if not EllesmereUI._prebuilding then
        local EYE_VISIBLE   = EllesmereUI.EYE_VISIBLE_ICON
        local EYE_INVISIBLE = EllesmereUI.EYE_INVISIBLE_ICON

        local abLabel
        for _, rgn in ipairs({ absorbsHeader:GetRegions() }) do
            if rgn.GetText and EllesmereUI.EnKey(rgn:GetText()) == "ABSORBS" then
                abLabel = rgn; break
            end
        end
        local eyeBtn = CreateFrame("Button", nil, absorbsHeader)
        eyeBtn:SetSize(24, 24)
        if abLabel then
            eyeBtn:SetPoint("LEFT", abLabel, "RIGHT", 5, 0)
        else
            eyeBtn:SetPoint("LEFT", absorbsHeader, "BOTTOMLEFT", 85, 8)
        end
        eyeBtn:SetFrameLevel(absorbsHeader:GetFrameLevel() + 5)
        EllesmereUI.SetGlyphAlpha(eyeBtn, 0.4)
        local eyeTex = eyeBtn:CreateTexture(nil, "OVERLAY")
        eyeTex:SetAllPoints()

        -- On ns so the preview renderer can read it.
        if ns._absorbsPreviewVisible == nil then ns._absorbsPreviewVisible = false end

        local function RefreshAbsorbEye()
            if IsPreviewOff() then
                eyeTex:SetTexture(EYE_VISIBLE)
                EllesmereUI.SetGlyphAlpha(eyeBtn, 0.15)
                return
            end
            eyeTex:SetTexture(ns._absorbsPreviewVisible and EYE_INVISIBLE or EYE_VISIBLE)
            EllesmereUI.SetGlyphAlpha(eyeBtn, 0.4)
        end
        EYE.refreshAbsorbEye = RefreshAbsorbEye
        RefreshAbsorbEye()
        eyeBtn:SetScript("OnClick", function()
            if IsPreviewOff() then return end
            ns._absorbsPreviewVisible = not ns._absorbsPreviewVisible
            -- Indicators suppress bar effects, so clear them.
            if ns._absorbsPreviewVisible and ns._indicatorsVisible then
                ns._indicatorsVisible = false
                if EYE.refreshIndicatorEye then EYE.refreshIndicatorEye() end
            end
            RefreshAbsorbEye()
            if ns.PvRefresh then ns.PvRefresh() end
        end)
        eyeBtn:SetScript("OnEnter", function(self)
            if IsPreviewOff() then
                EllesmereUI.ShowWidgetTooltip(self, "Enable preview to use")
                return
            end
            EllesmereUI.SetGlyphAlpha(self, 0.7)
            EllesmereUI.ShowWidgetTooltip(self, ns._absorbsPreviewVisible and "Hide shield effects on preview" or "Show shield effects on preview")
        end)
        eyeBtn:SetScript("OnLeave", function(self)
            if not IsPreviewOff() then EllesmereUI.SetGlyphAlpha(self, 0.4) end
            EllesmereUI.HideWidgetTooltip()
        end)
    end  -- absorbs eyeball

    -- The replayed pick painted the style's default opacity: the bump makes the
    -- frames read the settings the undo or redo put back and paint again.
    local function AbsorbUndoAfter()
        if ns._BumpAbsorbGen then ns._BumpAbsorbGen() end
        ReloadAndUpdate()
    end

    local absorbRow
    absorbRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Absorb Style", values=absorbStyleValues, order=absorbStyleOrder,
          undoDeep=true, undoAfter=AbsorbUndoAfter, undoColorShallow=true,
          getValue=function() return SVal("absorbStyle", "none") end,
          setValue=function(v)
              -- Blizzard Glow Line follows the pick: on with Default Blizz Frames, off when
              -- leaving it, else kept. A set value is stored explicitly, so a party that
              -- starts keeping its own style here keeps the line it showed; an unset one
              -- stays unset and keeps following the style.
              local was = SVal("absorbStyle", "none")
              local glow = SGetPx("absorbGlowLine", "absorbStyle")
              if v == "blizzardModern" then
                  glow = true
              elseif was == "blizzardModern" then
                  glow = false
              end
              if glow ~= nil then SWrite("absorbGlowLine", glow == true) end
              SSet("absorbStyle", v)
              if v == "clean" then
                  SSet("absorbOpacity", 30)
              elseif v ~= "blizzardModern" then
                  -- Blizzard (Modern) hardcodes color+opacity in the renderer; leave saved opacity untouched.
                  SSet("absorbOpacity", 90)
              end
              EllesmereUI:RefreshPage()
          end },
        { type="slider", text="Absorb Opacity", min=5, max=100, step=1,
          disabled=function()
              local st = SVal("absorbStyle", "none")
              return st == "none" or st == "blizzardModern"
          end,
          disabledTooltip="Absorb Style",
          getValue=function() return SVal("absorbOpacity", 90) end,
          setValue=function(v) SSet("absorbOpacity", v) end });  y = y - h
    editTargets.absorbs = absorbRow
    -- Inline cog: absorb placement (overlay / right edge / left edge)
    do
        local rgn = absorbRow._leftRegion
        -- Placement labels follow the FILL AXIS: saved values stay right/left (meaning the FAR/NEAR end of the fill), worded top/bottom on a vertical bar.
        -- MUTATE IN PLACE, never rebuild this table: RefreshPage's fast path skips a full rebuild and the cog popup is built once then cached, so a fresh table would never reach the widget. The popup re-reads values[get()] every show; _invalidateMenu makes an already-built menu re-read entries from this same table on next click.
        local absorbEdgeLabels = { overlay = "Overlay", overlayReverse = "Overlay Reverse", overlayReverseFull = "Overlay Reverse (Full)" }
        local absorbEdgeLabelsVert  -- last applied axis; nil until first sync
        -- (The Party Frames kit's bar always fills horizontally; decided at build.)
        local kitPage = ns.RF_OptPartyKit()
        -- Returns true ONLY when the axis flipped, so callers skip _invalidateMenu on unrelated refreshes -- it nils the cached menu and would break an open menu's wired click.
        local function SyncAbsorbEdgeLabels()
            local vert = (not kitPage) and SVal("healthVerticalFill", false) and true or false
            if absorbEdgeLabelsVert == vert then return false end
            absorbEdgeLabelsVert = vert
            absorbEdgeLabels.right = vert and "From Top Edge"    or "From Right Edge"
            absorbEdgeLabels.left  = vert and "From Bottom Edge" or "From Left Edge"
            return true
        end
        SyncAbsorbEdgeLabels()
        local _, cogShow = EllesmereUI.BuildInlineCog(rgn, {
            title = "Absorb Rendering",
            rows = {
                { type="dropdown", label="Placement",
                  values = absorbEdgeLabels,
                  -- Wide enough for "Overlay Reverse (Full)".
                  ddWidth = 190,
                  order = { "overlay", "overlayReverse", "overlayReverseFull", "right", "left" },
                  disabled = function() return SVal("absorbStyle", "none") == "blizzardModern" end,
                  disabledTooltip = "Default Blizz Frames uses a fixed placement",
                  rawTooltip = true,
                  get=function() SyncAbsorbEdgeLabels(); return SVal("absorbEdgeMode", "overlay") end,
                  set=function(v) SSet("absorbEdgeMode", v) end },
                { type="dropdown", label="Show Overshield",
                  tooltip="Overshield is the part of an absorb beyond missing health.",
                  values = { never = "Never", always = "Always", fromleft = "From Left" },
                  order = { "never", "always", "fromleft" },
                  -- From Left only exists in the plain Overlay placement:
                  -- edge modes have no overshield, Overlay Reverse
                  -- already clamps the whole absorb inside the fill and
                  -- its Full variant draws the excess from the origin edge.
                  itemDisabled=function(v)
                      return v == "fromleft" and SVal("absorbEdgeMode", "overlay") ~= "overlay"
                  end,
                  get=function()
                      -- Legacy boolean fallback: profiles saved before the
                      -- dropdown keep their toggle's meaning.
                      local m = SVal("overshieldMode", nil)
                      if m == nil then m = (SVal("showOvershield", true) == false) and "never" or "always" end
                      return m
                  end,
                  set=function(v)
                      -- Mirror the legacy boolean so pre-dropdown readers
                      -- (incl. the live-client profile) track Never/Always.
                      SSet("showOvershield", v ~= "never")
                      SSet("overshieldMode", v)
                  end },
                { type="toggle", label="Blizzard Glow Line",
                  tooltip="Adds a glow line where the shield meets current health.",
                  disabled = function()
                      if (not kitPage) and SVal("healthVerticalFill", false) == true then return true end
                      return SVal("absorbEdgeMode", "overlay") == "left" and SVal("absorbStyle", "none") ~= "blizzardModern"
                  end,
                  disabledTooltip = "The glow line is not shown on a vertical fill or with the From Left Edge placement",
                  rawTooltip = true,
                  get=function()
                      -- Unset follows the style: on for Default Blizz Frames only.
                      local g = SGetPx("absorbGlowLine", "absorbStyle")
                      if g == nil then return SVal("absorbStyle", "none") == "blizzardModern" end
                      return g == true
                  end,
                  set=function(v) SSet("absorbGlowLine", v and true or false) end },
            },
        })
        -- Re-label on page refresh (Vertical Fill fires one) and drop any built menu so its entries rebuild with the new wording.
        EllesmereUI.RegisterWidgetRefresh(function()
            if not SyncAbsorbEdgeLabels() then return end
            local pf = cogShow and cogShow._popupFrame
            if pf and pf.GetChildren then
                for _, child in ipairs({ pf:GetChildren() }) do
                    if child._invalidateMenu then child._invalidateMenu() end
                end
            end
        end)
    end
    local absorbColorGet = function()
        local c = SGet("absorbColor")
        if c then return c.r, c.g, c.b, 1 end
        return 1, 1, 1, 1
    end
    local absorbColorSet = function(r, g, b)
        SWrite("absorbColor", { r=r, g=g, b=b })
        ReloadAndUpdate()
    end
    EllesmereUI.PrebuildSwatchCapture(absorbRow._leftRegion, absorbColorGet, absorbColorSet)
    if not EllesmereUI._prebuilding then
        local rgn = absorbRow._leftRegion
        local swatch = EllesmereUI.BuildColorSwatch(
            rgn, absorbRow:GetFrameLevel() + 3,
            absorbColorGet,
            absorbColorSet, false, EllesmereUI.INLINE_SWATCH_SIZE)
        swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
        rgn._lastInline = swatch
        -- BuildColorSwatch has no disabled state, so a mouse-enabled frame on top eats clicks when the color isn't user-editable (no absorb, or hardcoded-color "Blizzard (Modern)").
        local swatchBlock = CreateFrame("Frame", nil, swatch)
        swatchBlock:SetAllPoints()
        swatchBlock:SetFrameLevel(swatch:GetFrameLevel() + 10)
        swatchBlock:EnableMouse(true)
        swatchBlock:Hide()
        local function UpdateAbsorbSwatchVis()
            local st = SVal("absorbStyle", "none")
            local off = (st == "none" or st == "blizzardModern")
            swatch:SetAlpha(off and 0.3 or 1)
            if off then swatchBlock:Show() else swatchBlock:Hide() end
        end
        EllesmereUI.RegisterWidgetRefresh(UpdateAbsorbSwatchVis)
        UpdateAbsorbSwatchVis()
    end

    local function CurAbsorbBarPos()
        local p = SGet("absorbBarPosition")
        if p then return p end
        return SVal("absorbBarEnabled", false) and "aboveRight" or "none"
    end
    local absorbBarRow
    absorbBarRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Absorb Bar",
          values={ none="None", aboveRight="Above Frame Right", aboveLeft="Above Frame Left", topRight="Top Right", topLeft="Top Left", rightVertical="Right Edge (Vertical)", leftVertical="Left Edge (Vertical)" },
          order={ "none", "aboveRight", "aboveLeft", "topRight", "topLeft", "rightVertical", "leftVertical" },
          getValue=function() return CurAbsorbBarPos() end,
          setValue=function(v)
              SWrite("absorbBarEnabled", v ~= "none")  -- keep legacy flag in sync
              SSet("absorbBarPosition", v)
              EllesmereUI:RefreshPage()
          end },
        { type="slider", text="Bar Height", min=1, max=20, step=1,
          disabled=function() return CurAbsorbBarPos() == "none" end,
          disabledTooltip="Absorb Bar",
          getValue=function() return SVal("absorbBarHeight", 4) end,
          setValue=function(v) SSet("absorbBarHeight", v) end });  y = y - h
    do
        local rgn = absorbBarRow._leftRegion
        EllesmereUI.BuildInlineCog(rgn, {
            -- Vertical Grow, its only setting, has no effect off the vertical positions.
            disabled = function()
                local p = CurAbsorbBarPos()
                return p ~= "rightVertical" and p ~= "leftVertical"
            end,
            disabledTooltip = "Only affects the vertical (Right/Left Edge) positions",
            rawTooltip = true,
            title = "Absorb Bar Rendering",
            rows = {
                { type="dropdown", label="Vertical Grow",
                  values = { up = "Up", down = "Down" },
                  order = { "up", "down" },
                  disabled = function()
                      local p = CurAbsorbBarPos()
                      return p ~= "rightVertical" and p ~= "leftVertical"
                  end,
                  disabledTooltip = "Only affects the vertical (Right/Left Edge) positions",
                  rawTooltip = true,
                  get=function() return SVal("absorbBarGrowDir", "up") end,
                  set=function(v) SSet("absorbBarGrowDir", v) end },
            },
        })
    end
    -- The size slider reads as width for the vertical positions; retitle live.
    do
        local lbl = absorbBarRow._rightRegion._label
        local function UpdateAbsorbBarSizeLabel()
            local p = CurAbsorbBarPos()
            local vertical = p == "rightVertical" or p == "leftVertical"
            lbl:SetText(EllesmereUI.L(vertical and "Bar Width" or "Bar Height"))
        end
        EllesmereUI.RegisterWidgetRefresh(UpdateAbsorbBarSizeLabel)
        UpdateAbsorbBarSizeLabel()
    end
    local absorbBarColorGet = function()
        local c = SGet("absorbBarColor")
        if c then return c.r, c.g, c.b, c.a or 1 end
        return 1, 1, 1, 1
    end
    local absorbBarColorSet = function(r, g, b, a)
        SWrite("absorbBarColor", { r=r, g=g, b=b, a=a })
        ReloadAndUpdate()
    end
    EllesmereUI.PrebuildSwatchCapture(absorbBarRow._rightRegion, absorbBarColorGet, absorbBarColorSet, true)
    if not EllesmereUI._prebuilding then
        local rgn = absorbBarRow._rightRegion
        local swatch = EllesmereUI.BuildColorSwatch(
            rgn, absorbBarRow:GetFrameLevel() + 3,
            absorbBarColorGet,
            absorbBarColorSet, true, EllesmereUI.INLINE_SWATCH_SIZE)
        swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
        rgn._lastInline = swatch
        local function UpdateAbsorbBarSwatchVis()
            swatch:SetAlpha(CurAbsorbBarPos() ~= "none" and 1 or 0.3)
        end
        EllesmereUI.RegisterWidgetRefresh(UpdateAbsorbBarSwatchVis)
        UpdateAbsorbBarSwatchVis()
    end

    local healAbsorbRow
    healAbsorbRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Heal Absorb Style", values=absorbStyleValues, order=healAbsorbStyleOrder,
          undoDeep=true, undoAfter=AbsorbUndoAfter, undoCogShallow=true, undoColorShallow=true,
          getValue=function() return SVal("healAbsorbStyle", "clean") end,
          setValue=function(v)
              SSet("healAbsorbStyle", v)
              if v == "clean" then
                  SSet("healAbsorbOpacity", 50)
              else
                  SSet("healAbsorbOpacity", 75)
              end
              EllesmereUI:RefreshPage()
          end },
        { type="slider", text="Heal Absorb Opacity", min=5, max=100, step=1,
          disabled=function() return SVal("healAbsorbStyle", "clean") == "none" end,
          disabledTooltip="Heal Absorb Style",
          getValue=function() return SVal("healAbsorbOpacity", 75) end,
          setValue=function(v) SSet("healAbsorbOpacity", v) end });  y = y - h
    editTargets.healAbsorbs = healAbsorbRow
    -- Inline cog: heal absorb placement (independent of shield absorb)
    do
        local rgn = healAbsorbRow._leftRegion
        -- Same axis-labelling contract as the shield absorb cog above (MUTATE IN PLACE; return true only on a real axis flip).
        local healAbsorbEdgeLabels = { overlay = "Overlay" }
        local healAbsorbEdgeLabelsVert  -- last applied axis; nil until first sync
        local kitPage = ns.RF_OptPartyKit()
        local function SyncHealAbsorbEdgeLabels()
            local vert = (not kitPage) and SVal("healthVerticalFill", false) and true or false
            if healAbsorbEdgeLabelsVert == vert then return false end
            healAbsorbEdgeLabelsVert = vert
            healAbsorbEdgeLabels.right = vert and "From Top Edge"    or "From Right Edge"
            healAbsorbEdgeLabels.left  = vert and "From Bottom Edge" or "From Left Edge"
            return true
        end
        SyncHealAbsorbEdgeLabels()
        local _, cogShow = EllesmereUI.BuildInlineCog(rgn, {
            title = "Heal Absorb Rendering",
            rows = {
                { type="dropdown", label="Placement",
                  values = healAbsorbEdgeLabels,
                  order = { "overlay", "right", "left" },
                  get=function() SyncHealAbsorbEdgeLabels(); return SVal("healAbsorbEdgeMode", "overlay") end,
                  set=function(v) SSet("healAbsorbEdgeMode", v) end },
                { type="slider", label="Backing Opacity", min=0, max=100, step=1,
                  get=function() return SVal("healAbsorbBgOpacity", 25) end,
                  set=function(v) SSet("healAbsorbBgOpacity", v) end },
                { type="toggle", label="Show Over Dispels",
                  get=function() return SVal("healAbsorbOverDispel", false) == true end,
                  set=function(v) SSet("healAbsorbOverDispel", v) end },
            },
        })
        EllesmereUI.RegisterWidgetRefresh(function()
            if not SyncHealAbsorbEdgeLabels() then return end
            local pf = cogShow and cogShow._popupFrame
            if pf and pf.GetChildren then
                for _, child in ipairs({ pf:GetChildren() }) do
                    if child._invalidateMenu then child._invalidateMenu() end
                end
            end
        end)
    end
    local healAbsorbColorGet = function()
        local c = SGet("healAbsorbColor")
        if c then return c.r or 0.8, c.g or 0.15, c.b or 0.15, 1 end
        return 0.8, 0.15, 0.15, 1
    end
    local healAbsorbColorSet = function(r, g, b)
        SWrite("healAbsorbColor", { r=r, g=g, b=b })
        ReloadAndUpdate()
    end
    EllesmereUI.PrebuildSwatchCapture(healAbsorbRow._leftRegion, healAbsorbColorGet, healAbsorbColorSet)
    if not EllesmereUI._prebuilding then
        local rgn = healAbsorbRow._leftRegion
        local swatch = EllesmereUI.BuildColorSwatch(
            rgn, healAbsorbRow:GetFrameLevel() + 3,
            healAbsorbColorGet,
            healAbsorbColorSet, false, EllesmereUI.INLINE_SWATCH_SIZE)
        swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
        rgn._lastInline = swatch
        -- Blocked for "none" and the pre-colored heal styles (healBlizzModern is hardcoded white).
        local swatchBlock = CreateFrame("Frame", nil, swatch)
        swatchBlock:SetAllPoints()
        swatchBlock:SetFrameLevel(swatch:GetFrameLevel() + 10)
        swatchBlock:EnableMouse(true)
        swatchBlock:Hide()
        local function UpdateHealAbsorbSwatchVis()
            local st = SVal("healAbsorbStyle", "clean")
            local off = (st == "none" or st == "healBlizzModern" or st == "largeOutlinedStripes" or st == "largeOutlinedStripesR")
            swatch:SetAlpha(off and 0.3 or 1)
            if off then swatchBlock:Show() else swatchBlock:Hide() end
        end
        EllesmereUI.RegisterWidgetRefresh(UpdateHealAbsorbSwatchVis)
        UpdateHealAbsorbSwatchVis()
    end

    do
        local function CurHealAbsorbBarPos()
            return SGet("healAbsorbBarPosition") or "none"
        end
        local healAbsorbBarRow
        healAbsorbBarRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Heal Absorb Bar",
              values={ none="None", belowAbsorb="Below Absorb Bar", aboveRight="Above Frame Right", aboveLeft="Above Frame Left", topRight="Top Right", topLeft="Top Left", rightVertical="Right Edge (Vertical)", leftVertical="Left Edge (Vertical)" },
              order={ "none", "belowAbsorb", "aboveRight", "aboveLeft", "topRight", "topLeft", "rightVertical", "leftVertical" },
              getValue=function() return CurHealAbsorbBarPos() end,
              setValue=function(v) SSet("healAbsorbBarPosition", v); EllesmereUI:RefreshPage() end },
            { type="slider", text="Bar Height", min=1, max=20, step=1,
              disabled=function() return CurHealAbsorbBarPos() == "none" end,
              disabledTooltip="Heal Absorb Bar",
              getValue=function() return SVal("healAbsorbBarHeight", 4) end,
              setValue=function(v) SSet("healAbsorbBarHeight", v) end });  y = y - h
        local healAbsorbBarColorGet = function()
            local c = SGet("healAbsorbBarColor")
            if c then return c.r, c.g, c.b, c.a or 1 end
            return 200/255, 29/255, 29/255, 1
        end
        local healAbsorbBarColorSet = function(r, g, b, a)
            SWrite("healAbsorbBarColor", { r=r, g=g, b=b, a=a })
            ReloadAndUpdate()
        end
        EllesmereUI.PrebuildSwatchCapture(healAbsorbBarRow._rightRegion, healAbsorbBarColorGet, healAbsorbBarColorSet, true)
        if not EllesmereUI._prebuilding then
            local rgn = healAbsorbBarRow._rightRegion
            local swatch = EllesmereUI.BuildColorSwatch(
                rgn, healAbsorbBarRow:GetFrameLevel() + 3,
                healAbsorbBarColorGet,
                healAbsorbBarColorSet, true, EllesmereUI.INLINE_SWATCH_SIZE)
            swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
            rgn._lastInline = swatch
            local function UpdateHealAbsorbBarSwatchVis()
                swatch:SetAlpha(CurHealAbsorbBarPos() ~= "none" and 1 or 0.3)
            end
            EllesmereUI.RegisterWidgetRefresh(UpdateHealAbsorbBarSwatchVis)
            UpdateHealAbsorbBarSwatchVis()
        end
        do
            local rgn = healAbsorbBarRow._leftRegion
            EllesmereUI.BuildInlineCog(rgn, {
                -- Vertical Grow is inert off the vertical positions.
                disabled = function()
                    local p = CurHealAbsorbBarPos()
                    return p ~= "rightVertical" and p ~= "leftVertical"
                end,
                disabledTooltip = "Only affects the vertical (Right/Left Edge) positions",
                rawTooltip = true,
                title = "Heal Absorb Bar Rendering",
                rows = {
                    { type="dropdown", label="Vertical Grow",
                      values = { up = "Up", down = "Down" },
                      order = { "up", "down" },
                      disabled = function()
                          local p = CurHealAbsorbBarPos()
                          return p ~= "rightVertical" and p ~= "leftVertical"
                      end,
                      disabledTooltip = "Only affects the vertical (Right/Left Edge) positions",
                      rawTooltip = true,
                      get=function() return SVal("healAbsorbBarGrowDir", "up") end,
                      set=function(v) SSet("healAbsorbBarGrowDir", v) end },
                },
            })
        end
        -- The size slider reads as width for the vertical positions; retitle live.
        do
            local lbl = healAbsorbBarRow._rightRegion._label
            local function UpdateHealAbsorbBarSizeLabel()
                local p = CurHealAbsorbBarPos()
                local vertical = p == "rightVertical" or p == "leftVertical"
                lbl:SetText(EllesmereUI.L(vertical and "Bar Width" or "Bar Height"))
            end
            EllesmereUI.RegisterWidgetRefresh(UpdateHealAbsorbBarSizeLabel)
            UpdateHealAbsorbBarSizeLabel()
        end
    end

    -- Max Health Texture (+cog+swatch) | Max Health Opacity. Styles mirror Heal Absorb plus "Max Health Stripes" first; no placement control, overlay is always right-anchored.
    do
        local maxHealthRow
        maxHealthRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Max Health Style", values=absorbStyleValues,
              order=maxHealthStyleOrder,
              getValue=function() return SVal("maxHealthStyle", "maxHealthStripes") end,
              setValue=function(v) SSet("maxHealthStyle", v); EllesmereUI:RefreshPage() end },
            { type="slider", text="Max Health Opacity", min=5, max=100, step=1,
              disabled=function() return SVal("maxHealthStyle", "maxHealthStripes") == "none" end,
              disabledTooltip="Max Health Style",
              getValue=function() return SVal("maxHealthOpacity", 100) end,
              setValue=function(v) SSet("maxHealthOpacity", v) end });  y = y - h
        -- Cog carries backing opacity only; placement is fixed right-side.
        do
            local rgn = maxHealthRow._leftRegion
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Max Health Rendering",
                rows = {
                    { type="slider", label="Backing Opacity", min=0, max=100, step=1,
                      get=function() return SVal("maxHealthBgOpacity", 100) end,
                      set=function(v) SSet("maxHealthBgOpacity", v) end },
                },
            })
        end
        -- Swatch tints the max health texture.
        local maxHealthColorGet = function()
            local c = SGet("maxHealthColor")
            if c then return c.r or 0.7, c.g or 0.1, c.b or 0.1, 1 end
            return 0.7, 0.1, 0.1, 1
        end
        local maxHealthColorSet = function(r, g, b)
            SWrite("maxHealthColor", { r=r, g=g, b=b })
            ReloadAndUpdate()
        end
        EllesmereUI.PrebuildSwatchCapture(maxHealthRow._leftRegion, maxHealthColorGet, maxHealthColorSet)
        if not EllesmereUI._prebuilding then
            local rgn = maxHealthRow._leftRegion
            local swatch = EllesmereUI.BuildColorSwatch(
                rgn, maxHealthRow:GetFrameLevel() + 3,
                maxHealthColorGet,
                maxHealthColorSet, false, EllesmereUI.INLINE_SWATCH_SIZE)
            swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
            rgn._lastInline = swatch
            -- Blocked for "none" and the pre-colored styles.
            local swatchBlock = CreateFrame("Frame", nil, swatch)
            swatchBlock:SetAllPoints()
            swatchBlock:SetFrameLevel(swatch:GetFrameLevel() + 10)
            swatchBlock:EnableMouse(true)
            swatchBlock:Hide()
            local function UpdateMaxHealthSwatchVis()
                local st = SVal("maxHealthStyle", "maxHealthStripes")
                local off = (st == "none" or st == "healBlizzModern" or st == "largeOutlinedStripes" or st == "largeOutlinedStripesR")
                swatch:SetAlpha(off and 0.3 or 1)
                if off then swatchBlock:Show() else swatchBlock:Hide() end
            end
            EllesmereUI.RegisterWidgetRefresh(UpdateMaxHealthSwatchVis)
            UpdateMaxHealthSwatchVis()
        end
    end

    -------------------------------------------------------------------
    --  POWER BAR
    -------------------------------------------------------------------
    local powerHeader
    if onSection then onSection("absorbs", _secY, y) end; _secY = y
    powerHeader, h = W:SectionHeader(parent, "POWER BAR", y); y = y - h

    -- Power bar animation: same pattern as health, serves raid + party.
    if not EllesmereUI._prebuilding then
        local EYE_VISIBLE   = EllesmereUI.EYE_VISIBLE_ICON
        local EYE_INVISIBLE = EllesmereUI.EYE_INVISIBLE_ICON
        -- On ns: single ticker, resolves the active preview at call time.
        ns._powerAnimState = ns._powerAnimState or {}

        local function StopPowerAnim()
            if ns._powerAnimTicker then
                ns._powerAnimTicker:Cancel()
                ns._powerAnimTicker = nil
            end
            ns._powerAnimActive = false
            local ppv = ns.PvPowerValues()
            if ppv then
                for i, st in ipairs(ns._powerAnimState) do
                    ppv[i] = st.current
                end
            end
        end
        -- Exposed for onModuleLeave below.
        ns.StopPowerAnim = StopPowerAnim

        local function StartPowerAnim()
            if ns._powerAnimTicker then return end
            ns._powerAnimActive = true
            wipe(ns._powerAnimState)

            local frames = ns.PvActiveFrames()
            for i = 1, ns.PvActiveCount() do
                local f = frames[i]
                if f and f._power and f._power:IsShown() then
                    local cur = f._powerPct or (50 + math.random(50))
                    ns._powerAnimState[i] = {
                        frame = f,
                        current = cur,
                        target = math.max(10, math.min(100, cur + math.random(-8, 8))),
                        snapTimer = math.random() * 3,
                        nextSnap = 1.8 + math.random() * 2.3,
                    }
                end
            end

            local pwSmoothInterp = Enum and Enum.StatusBarInterpolation
                and Enum.StatusBarInterpolation.ExponentialEaseOut
            ns._powerAnimTicker = C_Timer.NewTicker(0.1, function()
                if not ns._powerAnimActive then return end
                -- Effective overlay; see the health ticker note above.
                local smooth = ((ns.PvEffectiveProfile and ns.PvEffectiveProfile())
                    or db.profile).smoothPowerBars

                for i, st in pairs(ns._powerAnimState) do
                    local f = st.frame
                    if f and f._power then
                        st.snapTimer = st.snapTimer + 0.1
                        if st.snapTimer < st.nextSnap then
                        else
                            st.snapTimer = 0
                            st.nextSnap = 2.5 + math.random() * 3
                            st.current = st.target
                            st.target = math.max(10, math.min(100, st.current + math.random(-8, 8)))

                            if smooth and pwSmoothInterp then
                                f._power:SetValue(st.current, pwSmoothInterp)
                            else
                                f._power:SetValue(st.current)
                            end
                            -- The texts following power (Custom texts reading it included).
                            local pv = f._pv
                            if pv then
                                pv.ppPct = st.current
                                ns.RF_TextPreviewTick(f, "pp")
                            end
                        end
                    end
                end
            end)
        end

        local pwLabel
        for _, rgn in ipairs({ powerHeader:GetRegions() }) do
            if rgn.GetText and EllesmereUI.EnKey(rgn:GetText()) == "POWER BAR" then
                pwLabel = rgn; break
            end
        end
        local eyeBtn = CreateFrame("Button", nil, powerHeader)
        eyeBtn:SetSize(24, 24)
        if pwLabel then
            eyeBtn:SetPoint("LEFT", pwLabel, "RIGHT", 5, 0)
        else
            eyeBtn:SetPoint("LEFT", powerHeader, "BOTTOMLEFT", 85, 8)
        end
        eyeBtn:SetFrameLevel(powerHeader:GetFrameLevel() + 5)
        EllesmereUI.SetGlyphAlpha(eyeBtn, 0.4)
        local eyeTex = eyeBtn:CreateTexture(nil, "OVERLAY")
        eyeTex:SetAllPoints()
        local function RefreshPowerEye()
            if IsPreviewOff() then
                eyeTex:SetTexture(EYE_VISIBLE)
                EllesmereUI.SetGlyphAlpha(eyeBtn, 0.15)
                return
            end
            eyeTex:SetTexture(ns._powerAnimActive and EYE_INVISIBLE or EYE_VISIBLE)
            EllesmereUI.SetGlyphAlpha(eyeBtn, 0.4)
        end
        EYE.refreshPowerEye = RefreshPowerEye
        ns._stopPowerAnim = StopPowerAnim
        ns._startPowerAnim = StartPowerAnim
        RefreshPowerEye()
        eyeBtn:SetScript("OnClick", function()
            if IsPreviewOff() then return end
            if ns._powerAnimActive then
                StopPowerAnim()
            else
                if ns._indicatorsVisible then
                    ns._indicatorsVisible = false
                    if EYE.refreshIndicatorEye then EYE.refreshIndicatorEye() end
                end
                StartPowerAnim()
            end
            RefreshPowerEye()
        end)
        eyeBtn:SetScript("OnEnter", function(self)
            if IsPreviewOff() then
                EllesmereUI.ShowWidgetTooltip(self, "Enable preview to use")
                return
            end
            EllesmereUI.SetGlyphAlpha(self, 0.7)
            EllesmereUI.ShowWidgetTooltip(self, ns._powerAnimActive and "Stop power animation" or "Animate power bars")
        end)
        eyeBtn:SetScript("OnLeave", function(self)
            if not IsPreviewOff() then EllesmereUI.SetGlyphAlpha(self, 0.4) end
            EllesmereUI.HideWidgetTooltip()
        end)
        -- (The panel-close stop and eye reset: StopAnimEyesOnHide, at the top.)
    end  -- power eyeball

    -- Power bar is off when no role is selected.
    -- The Party Frames kit's mana bar always shows. Decided at build time:
    -- the page being built is only known then, and this runs on refreshes.
    local IsPowerOff = ns.RF_OptPartyKit() and function() return false end or function()
        return not SVal("powerShowForHealer", true) and not SVal("powerShowForTank", true) and not SVal("powerShowForDPS", false)
    end

    do
        local showForItems = {
            { key = "healer", label = "Healers" },
            { key = "tank",   label = "Tanks" },
            { key = "dps",    label = "DPS" },
        }
        local showForKeyMap = { healer = "powerShowForHealer", tank = "powerShowForTank", dps = "powerShowForDPS" }
        -- Party Frames kit: the stock mana bar always shows at the stock
        -- size, so this row (and its cog) hides on the Party page.
        row, h = W:DualRow(parent, y,
            ns.RF_PartyKitGate({ type="dropdown", text="Show Power Bar For",
              values={ __placeholder = "Healers, Tanks" }, order={ "__placeholder" },
              getValue=function() return "__placeholder" end,
              setValue=function() end }),
            ns.RF_PartyKitGate({ type="slider", text="Power Height", min=1, max=20, step=1,
              disabled=function() return IsPowerOff() end,
              disabledTooltip="Show Power Bar For",
              getValue=function() return SVal("powerHeight", 4) end,
              setValue=function(v) SSet("powerHeight", v) end }));  y = y - h
        -- Cog: uniform icon anchoring. Greyed + blocked while no role shows a power bar (nothing to ignore then).
        do
            local rgn = row._rightRegion
            EllesmereUI.BuildInlineCog(rgn, {
                disabled = IsPowerOff, disabledTooltip = "Show Power Bar For",
                title = "Power Height",
                rows = {
                    { type="toggle", label="Icons Ignore Power Bar",
                      tooltip="Anchors icons and text as if there were no power bar.",
                      get=function() return SVal("powerUniformAnchors", false) end,
                      set=function(v) SSet("powerUniformAnchors", v) end },
                    { type="toggle", label="Extend Health Bar Behind Power",
                      get=function() return SVal("extendHealthBehindPower", false) end,
                      set=function(v) SSet("extendHealthBehindPower", v) end },
                },
            })
        end
        -- Compare Profiles reads the boxes, frameless pass included.
        local function PowerShownFor(k) return SVal(showForKeyMap[k], true) end
        EllesmereUI.CompareCheckItems(row._leftRegion, "Show Power Bar For", showForItems, PowerShownFor)
        if not EllesmereUI._prebuilding then
            local rgn = row._leftRegion
            if rgn._control then rgn._control:Hide() end
            local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 170, rgn:GetFrameLevel() + 2,
                showForItems,
                PowerShownFor,
                function(k, v)
                    SSet(showForKeyMap[k], v)
                    if ns.UpdatePowerEventRegistration then ns.UpdatePowerEventRegistration() end
                    EllesmereUI:RefreshPage()
                end, nil, nil, nil, nil, nil, { undo = true })
            PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
            -- the summary follows a write from outside the menu (undo, a Compare import)
            if type(cbDDRefresh) == "function" then EllesmereUI.RegisterWidgetRefresh(cbDDRefresh) end
            rgn._control = cbDD
            rgn._lastInline = nil
        end
    end

    local pwBorderStyleValues = {
        eui     = "EllesmereUI",
        divider = "Divider",
        border  = "Border",
    }
    local pwBorderStyleOrder = { "eui", "divider", "border" }
    -- Classic WoW UI draws the stock health/power divider in place of the
    -- power border (Blizzard Style has none, so the row stays there).
    local function PwClassicGate(cfg)
        if EllesmereUI.BlizzStyle and EllesmereUI.BlizzStyle.Active("raidframes") == "classic" then
            return EllesmereUI.BlizzStyle.Gate("raidframes", cfg)
        end
        return cfg
    end
    local pwBdrRow
    local function CanMatchPowerBorder()
        local key = SGet("borderTexture")
        return not EllesmereUI.BlizzStyle.Get("raidframes") and EllesmereUI._pixelArtBorders[key] == true
    end
    local function MatchingPowerBorder()
        return SVal("powerBorderMatchFrame", false) and CanMatchPowerBorder() and SVal("powerBorderStyle", "eui") ~= "eui"
    end
    local pwSizeCfg
    if MatchingPowerBorder() then
        pwSizeCfg = EllesmereUI.BorderPxSliderCfg({
            getStep=function() return SVal("borderSize", 1) end,
            setStep=function() end,
            getTex=function() return SGet("borderTexture") end,
            getPx=function() return SGetPx("borderSizePx", "borderSize") end,
            setPx=function() end,
            disabled=function() return true end,
            disabledTooltip="Size and color follow the frame border while Match Frame Border is enabled.",
            rawTooltip=true,
        })
    else
        pwSizeCfg = { type="slider", text="Border Size", min=0, max=4, step=1,
            disabled=function() return IsPowerOff() or SVal("powerBorderStyle", "eui") == "eui" end,
            disabledTooltip="Show Power Bar For",
            getValue=function() return SVal("powerBorderSize", 1) end,
            setValue=function(v) SSet("powerBorderSize", v) end }
    end
    pwBdrRow, h = W:DualRow(parent, y,
        ns.RF_PartyKitGate(PwClassicGate({ type="dropdown", text="Border Style", values=pwBorderStyleValues, order=pwBorderStyleOrder,
          disabled=function() return IsPowerOff() end,
          disabledTooltip="Show Power Bar For",
          getValue=function() return SVal("powerBorderStyle", "divider") end,
          setValue=function(v)
              SSet("powerBorderStyle", v)
              EllesmereUI:RefreshPage(SVal("powerBorderMatchFrame", false) and CanMatchPowerBorder())
          end })),
        ns.RF_PartyKitGate(PwClassicGate(pwSizeCfg)));  y = y - h
    do
        EllesmereUI.BuildInlineCog(pwBdrRow._leftRegion, {
            disabled=function() return IsPowerOff() or not CanMatchPowerBorder() end,
            disabledTooltip=function() return IsPowerOff() and "Show Power Bar For" or "Pixels or Pixels Textured Border Style" end,
            title="Power Border Options",
            rows={
                ns.RF_PartyKitGate({ type="toggle", label="Match Frame Border",
                  get=function() return SVal("powerBorderMatchFrame", false) end,
                  set=function(v) SSet("powerBorderMatchFrame", v); EllesmereUI:RefreshPage(true) end }),
                ns.RF_PartyKitGate({ type="toggle", label="Match Highlight Colors",
                  tooltip="The divider follows hover and target colors.",
                  disabled=function() return not MatchingPowerBorder() or SVal("powerBorderStyle", "eui") ~= "divider" end,
                  disabledTooltip="Requires Match Frame Border and Divider.",
                  rawTooltip=true,
                  get=function() return SVal("powerBorderMatchColor", false) end,
                  set=function(v) SSet("powerBorderMatchColor", v) end }),
            },
        })
        local borderColorGet = function()
            if MatchingPowerBorder() then
                local c = SGet("borderColor")
                return c and c.r or 0, c and c.g or 0, c and c.b or 0, SVal("borderAlpha", 1)
            end
            local c = SGet("powerBorderColor")
            if c then return c.r, c.g, c.b, SVal("powerBorderAlpha", 1) end
            return 0, 0, 0, 1
        end
        local borderColorSet = function(r, g, b, a)
            SWrite("powerBorderColor", { r=r, g=g, b=b })
            SWrite("powerBorderAlpha", a)
            ReloadAndUpdate()
        end
        EllesmereUI.PrebuildSwatchCapture(pwBdrRow._rightRegion, borderColorGet, borderColorSet, true)
        if not EllesmereUI._prebuilding then
            local rgn = pwBdrRow._rightRegion
            local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(
                rgn, pwBdrRow:GetFrameLevel() + 3,
                borderColorGet,
                borderColorSet, true, EllesmereUI.INLINE_SWATCH_SIZE)
            swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
            rgn._lastInline = swatch
            local block = CreateFrame("Frame", nil, swatch)
            block:SetAllPoints(); block:SetFrameLevel(swatch:GetFrameLevel() + 10); block:EnableMouse(true)
            block:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(swatch, MatchingPowerBorder()
                    and "Size and color follow the frame border while Match Frame Border is enabled."
                    or EllesmereUI.DisabledTooltip("Border Style"))
            end)
            block:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            local function UpdatePwBdrSwatchState()
                local off = IsPowerOff() or SVal("powerBorderSize", 1) == 0 or SVal("powerBorderStyle", "eui") == "eui" or MatchingPowerBorder()
                if off then swatch:SetAlpha(0.3); block:Show() else swatch:SetAlpha(1); block:Hide() end
            end
            EllesmereUI.RegisterWidgetRefresh(function() if updateSwatch then updateSwatch() end; UpdatePwBdrSwatchState() end)
            UpdatePwBdrSwatchState()
        end
        -- Compare Profiles: while it follows the frame border this is no colour of its own
        EllesmereUI.NameCaptureAccessor(pwBdrRow._rightRegion, borderColorGet, nil, nil,
            function() return not MatchingPowerBorder() end)
    end

    local pwBgRow
    pwBgRow, h = W:DualRow(parent, y,
        { type="toggle", text="Smooth Power Bars",
          disabled=function() return IsPowerOff() end,
          disabledTooltip="Show Power Bar For",
          getValue=function() return SVal("smoothPowerBars", true) end,
          setValue=function(v) SSet("smoothPowerBars", v) end },
        { type="slider", text="Background", min=0, max=100, step=1,
          disabled=function() return IsPowerOff() end,
          disabledTooltip="Show Power Bar For",
          getValue=function() return SVal("powerBgDarkness", 70) end,
          setValue=function(v) SSet("powerBgDarkness", v) end });  y = y - h
    -- Power bg Custom + Power Colored swatch pair: clicking either toggles powerBgPowerColored, the inactive one dims (mirrors the health bg).
    EllesmereUI.BuildInlineSwatches(pwBgRow._rightRegion, {
        { tooltip = "Custom Colored Background", hasAlpha = false,
          getValue = function()
              local c = SGet("powerBgColor")
              if c then return c.r, c.g, c.b, 1 end
              return 0, 0, 0, 1
          end,
          setValue = function(r, g, b)
              SWrite("powerBgColor", { r=r, g=g, b=b })
              ReloadAndUpdate()
          end,
          onClick = function(self)
              if SVal("powerBgPowerColored", false) then
                  SSet("powerBgPowerColored", false)
                  EllesmereUI:RefreshPage()
                  return
              end
              if self._eabOrigClick then self._eabOrigClick(self) end
          end,
          refreshAlpha = function() return SVal("powerBgPowerColored", false) and 0.3 or 1 end },
        -- Power swatch shows the player's power color and is not editable.
        { tooltip = "Power Colored Background. Power colors can be adjusted in Appearance -> Colors.", hasAlpha = false,
          getValue = function()
              local _, pToken = UnitPowerType("player")
              local info = EllesmereUI.GetPowerColor(pToken or "MANA")
              local f = EllesmereUI.GetPowerBgDarkenFactor()
              if info then return info.r * f, info.g * f, info.b * f, 1 end
              return 0, 0.5 * f, f, 1
          end,
          setValue = function() end,
          onClick = function()
              SSet("powerBgPowerColored", true)
              EllesmereUI:RefreshPage()
          end,
          refreshAlpha = function() return SVal("powerBgPowerColored", false) and 1 or 0.3 end },
    })

    -- Fill Color: the fill Gradient (the parent's gradient swatch) from each
    -- member's power color (its Start, set in Appearance -> Colors) to its own
    -- end color, beside the Power Colored swatch, which shows that color and turns
    -- the Gradient off while it is on. The power color is never secret.
    local function PlayerPowerRGB()
        local _, pToken = UnitPowerType("player")
        local info = EllesmereUI.GetPowerColor(pToken or "MANA")
        if info then return info.r, info.g, info.b, 1 end
        return 0, 0.5, 1, 1
    end
    _, h = W:DualRow(parent, y,
        { type="multiSwatch", text="Fill Color",
          disabled=function() return IsPowerOff() end,
          disabledTooltip="Show Power Bar For",
          swatches = {
            { tooltip = "Gradient", hasAlpha = false,
              getValue = function()
                  local c = SGet("powerGradientColor")
                  if c then return c.r, c.g, c.b, 1 end
                  return 0.20, 0.20, 0.80, 1
              end,
              setValue = function(r, g, b)
                  SWrite("powerGradientColor", { r = r, g = g, b = b })
                  ReloadAndUpdate()
              end,
              gradientPicker = {
                  enabled = function() return SVal("powerGradientEnabled", false) == true end,
                  setEnabled = function(v) SSet("powerGradientEnabled", v and true or false) end,
                  dir = function() return SVal("powerGradientDir", "HORIZONTAL") == "VERTICAL" and "VERTICAL" or "HORIZONTAL" end,
                  setDir = function(v) SSet("powerGradientDir", v) end,
                  start = PlayerPowerRGB,
                  startNote = "Power Colored Fill. Power colors can be adjusted in Appearance -> Colors.",
                  snapshot = function()
                      local SKey = env.SKey
                      return EllesmereUI.KeySnapshot(env.db.profile, ReloadAndUpdate, SKey("powerGradientEnabled"),
                          SKey("powerGradientDir"), SKey("powerGradientColor"))
                  end,
              } },
            { tooltip = "Power Colored Fill. Power colors can be adjusted in Appearance -> Colors.",
              hasAlpha = false,
              getValue = PlayerPowerRGB,
              setValue = function() end,
              onClick = function() end },
          } },
        EllesmereUI.BlankRowCfg());  y = y - h

    -------------------------------------------------------------------
    --  TEXT DISPLAY
    -------------------------------------------------------------------
    if onSection then onSection("powerBar", _secY, y) end; _secY = y
    _, h = W:SectionHeader(parent, "TEXT DISPLAY", y); y = y - h

    y = ns.RFO_BuildTextDisplay(W, parent, y, { page = EllesmereUI._buildingPage, party = optState._partyCtx })
    -- The Name Format also shapes the Top Name Bar, so it has a row of its own,
    -- not a place on the Name tile. Raid Frames saves "full" (an unset party
    -- key reads the raid's).
    do
        local function Set(v) SSet("nameFormat", v) end
        local values, order, getValue = EllesmereUI.NameFormatMenu(
            function() return SVal("nameFormat", "full") end, Set)
        _, h = W:DualRow(parent, y,
            { type="dropdown", text="Name Format", values=values, order=order,
              getValue=getValue, setValue=Set },
            EllesmereUI.BlankRowCfg());  y = y - h
    end
    if onSection then onSection("textDisplay", _secY, y) end; _secY = y
    return y, CustomBorderOff, CustomBorderOffTip
end

-- Used by EUI_RaidFrames_Options.lua
ns.RFO_BuildVisualBars = BuildVisualBars
