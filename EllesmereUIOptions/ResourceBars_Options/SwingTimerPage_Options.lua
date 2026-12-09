if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ResourceBars_Options\SwingTimerPage_Options.lua
--  Resource Bars options: Swing Timer page. Definitions only; the shared
--  helpers come from ns._ERB_OptEnv (filled by EUI_ResourceBars_Options.lua).
-------------------------------------------------------------------------------
local ns = EllesmereUI._ModuleNS["EllesmereUIResourceBars"]
if not ns then return end  -- module disabled: no options page
-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host are reset and dressed again by the next build instead of made anew;
-- elsewhere this is CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

-- The Talent Conditions picker's texts, in the swing timer's words (made on
-- the first open).
local swingTalentTexts
local function SwingTalentTexts()
    if not swingTalentTexts then
        swingTalentTexts = {
            hint = EllesmereUI.L("Click a talent to require it: Taken, then Not Taken, then cleared. Every condition must hold for the swing timer to show."),
            none = EllesmereUI.L("No conditions: the swing timer always shows."),
            met = function(n)
                return EllesmereUI.Lf("%1$d condition(s), met by your current talents: the swing timer shows.", n)
            end,
            notMet = function(n)
                return EllesmereUI.Lf("%1$d condition(s), not met by your current talents: the swing timer is hidden.", n)
            end,
        }
    end
    return swingTalentTexts
end

-- Swing Timer page (WoW Forever only: the page exists only where the client
-- has C_SwingTimer; see EUI_ResourceBars_SwingTimer.lua). Same widget set as
-- the GCD Bar page, plus the row/text/range rows the swing timer adds.
function ns.ERB_BuildSwingTimerPage(pageName, parent, yOffset)
    local env = ns._ERB_OptEnv
    local DB, PP = env.DB, env.PP
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h

    parent._showRowDivider = true

    EllesmereUI.AppendSharedMediaTextures(
        _G._ERB_BarTextureNames or {},
        _G._ERB_BarTextureOrder or {},
        nil,
        _G._ERB_BarTextures
    )
    local texValues, texOrder = {}, {}
    do
        local texNames = _G._ERB_BarTextureNames or {}
        local texOrder2 = _G._ERB_BarTextureOrder or {}
        local texLookup = _G._ERB_BarTextures or {}
        for _, key in ipairs(texOrder2) do
            if key ~= "---" then texValues[key] = texNames[key] or key end
            texOrder[#texOrder + 1] = key
        end
        texValues._menuOpts = { itemHeight = 28, background = function(key) return texLookup[key] end }
    end

    local ST_TIP = "Swing Timer"
    local stOff = function() local p = DB(); return p and not p.swingTimer.enabled end

    local function RefreshST()
        if _G._ERB_Apply then _G._ERB_Apply() end
        if EllesmereUI.NotifyElementResized then
            EllesmereUI.NotifyElementResized("ERB_SwingTimer")
        end
    end

    local _sec
    _sec, h = W:SectionHeader(parent, "LAYOUT", y);  y = y - h
    EllesmereUI.BuildSectionUnlockJump(_sec, { key = "ERB_SwingTimer", disabled = stOff, disabledTooltip = ST_TIP })

    local sStrataValues = EllesmereUI.FRAME_STRATA_LABELS
    local sStrataOrder = EllesmereUI.FRAME_STRATA_ORDER_BASE

    -- Row: Enable Swing Timer (+ position cog) | Frame Strata
    local enableRow
    enableRow, h = W:DualRow(parent, y,
        { type = "toggle", text = "Enable Swing Timer",
          getValue = function() local p = DB(); return p and p.swingTimer.enabled end,
          setValue = function(v)
              local p = DB(); if not p then return end
              p.swingTimer.enabled = v; RefreshST(); EllesmereUI:RefreshPage()
          end },
        { type = "dropdown", text = "Frame Strata",
          tooltip = "Higher shows above other elements.",
          disabled = stOff, disabledTooltip = ST_TIP,
          values = sStrataValues, order = sStrataOrder,
          getValue = function() local p = DB(); return p and p.swingTimer.frameStrata or "MEDIUM" end,
          setValue = function(v) local p = DB(); if not p then return end; p.swingTimer.frameStrata = v; RefreshST() end }
    );  y = y - h
    -- Inline position cog (X/Y + unlock) on Enable, as on the GCD Bar page
    do
        local rgn = enableRow._leftRegion
        EllesmereUI.BuildInlineCog(rgn, {
            disabled = function() local p = DB(); return p and not p.swingTimer.enabled end,
            disabledTooltip = ST_TIP,
            title = "Swing Timer Position",
            rows = {
                { type = "slider", label = "X Offset", min = -600, max = 600, step = 1,
                  get = function()
                      local p = DB(); if not p then return 0 end
                      local g = p.swingTimer
                      if g.unlockPos and g.unlockPos.point then return g.unlockPos.x or 0 end
                      return g.anchorX or 0
                  end,
                  set = function(v)
                      local p = DB(); if not p then return end
                      local g = p.swingTimer
                      if g.unlockPos and g.unlockPos.point then g.unlockPos.x = v else g.anchorX = v end
                      RefreshST()
                  end },
                { type = "slider", label = "Y Offset", min = -600, max = 600, step = 1,
                  get = function()
                      local p = DB(); if not p then return 0 end
                      local g = p.swingTimer
                      if g.unlockPos and g.unlockPos.point then return g.unlockPos.y or 0 end
                      return g.anchorY or -130
                  end,
                  set = function(v)
                      local p = DB(); if not p then return end
                      local g = p.swingTimer
                      if g.unlockPos and g.unlockPos.point then g.unlockPos.y = v else g.anchorY = v end
                      RefreshST()
                  end },
            },
            footer = { unlockKey = "ERB_SwingTimer" },
        })
    end

    -- Row: Row Height | Width. Height is per row; the mover reports the whole stack.
    local shDis, shTip, shRaw = EllesmereUI.MatchGuard("ERB_SwingTimer", "Height", stOff, ST_TIP)
    local swDis, swTip, swRaw = EllesmereUI.MatchGuard("ERB_SwingTimer", "Width", stOff, ST_TIP)
    _, h = W:DualRow(parent, y,
        { type = "slider", text = "Row Height", min = 1, max = 60, step = 1,
          disabled = shDis, disabledTooltip = shTip, rawTooltip = shRaw,
          getValue = function() local p = DB(); return p and p.swingTimer.height or 12 end,
          setValue = function(v) local p = DB(); if not p then return end; p.swingTimer.height = v; RefreshST() end },
        { type = "slider", text = "Width", min = 50, max = 800, step = 1,
          disabled = swDis, disabledTooltip = swTip, rawTooltip = swRaw,
          getValue = function() local p = DB(); return p and p.swingTimer.width or 220 end,
          setValue = function(v) local p = DB(); if not p then return end; p.swingTimer.width = v; RefreshST() end }
    );  y = y - h

    -- Row: Row Spacing | Text Size (+ text offsets cog)
    local stTextRow
    stTextRow, h = W:DualRow(parent, y,
        { type = "slider", pixel = true, text = "Row Spacing", min = 0, max = 20, step = 1,
          disabled = stOff, disabledTooltip = ST_TIP,
          getValue = function() local p = DB(); return p and p.swingTimer.rowSpacing or 2 end,
          setValue = function(v) local p = DB(); if not p then return end; p.swingTimer.rowSpacing = v; RefreshST() end },
        { type = "slider", text = "Text Size", min = 6, max = 24, step = 1,
          disabled = stOff, disabledTooltip = ST_TIP,
          getValue = function() local p = DB(); return p and p.swingTimer.textSize or 11 end,
          setValue = function(v) local p = DB(); if not p then return end; p.swingTimer.textSize = v; RefreshST() end }
    );  y = y - h
    do
        local function OffsetRow(label, key)
            return { type = "slider", label = label, min = -100, max = 100, step = 1,
              get = function() local p = DB(); return p and p.swingTimer[key] or 0 end,
              set = function(v) local p = DB(); if not p then return end; p.swingTimer[key] = v; RefreshST() end }
        end
        EllesmereUI.BuildInlineCog(stTextRow._rightRegion, {
            disabled = stOff, disabledTooltip = ST_TIP,
            title = "Text Position",
            rows = {
                OffsetRow("Time X Offset", "timeX"),
                OffsetRow("Time Y Offset", "timeY"),
                OffsetRow("Label X Offset", "labelX"),
                OffsetRow("Label Y Offset", "labelY"),
            },
        })
    end

    -- Row: Visibility (shared checklist) | Idle Behavior
    -- Idle Behavior is one dropdown over the keys of the Hide When Idle toggle
    -- and the Show Fill Color When Idle cog row it took the place of, plus
    -- idleHidePerType: Nothing (both off), Hidden (hideWhenIdle), Hidden per
    -- Type (hideWhenIdle with idleHidePerType), Filled (idleShowFill). A
    -- profile saved with both old settings on reads Hidden and keeps drawing
    -- its idle rows filled until a pick, which sets all three keys.
    local IDLE_VALUES = { nothing = "Nothing", hidden = "Hidden", pertype = "Hidden per Type", filled = "Filled" }
    local IDLE_ORDER = { "nothing", "hidden", "pertype", "filled" }
    local function IdleMode()
        local p = DB()
        local g = p and p.swingTimer
        if not g then return "nothing" end
        if g.hideWhenIdle then return g.idleHidePerType == true and "pertype" or "hidden" end
        if g.idleShowFill == true then return "filled" end
        return "nothing"
    end
    local function SetIdleMode(v)
        local p = DB(); if not p then return end
        local g = p.swingTimer
        g.hideWhenIdle = (v == "hidden" or v == "pertype")
        g.idleHidePerType = (v == "pertype") or nil
        g.idleShowFill = (v == "filled") or nil
        RefreshST()
    end
    -- Global Search: the names these settings had.
    if EllesmereUI._RegisterSearchEntry then
        local L = EllesmereUI.L
        local loc = L("Idle Behavior")
        EllesmereUI._RegisterSearchEntry("Idle Behavior", loc ~= "Idle Behavior" and loc or nil,
            "Hide When Idle Show Fill Color When Idle " .. L("Hide When Idle") .. " " .. L("Show Fill Color When Idle"),
            EllesmereUI._buildingModule, EllesmereUI._buildingPage, "LAYOUT")
    end
    local stShowRow
    stShowRow, h = EllesmereUI.BuildVisibilityRow(W, parent, y,
        { getStore = function() local p = DB(); return p and p.swingTimer end,
          legacyKey = "visibility",
          caps = { partyIncludesRaid = false, luaDragonriding = true },
          disabledFn = stOff, disabledTooltip = ST_TIP,
          onChanged = function() RefreshST() end,
          onOptionChanged = function() RefreshST() end },
        { type = "dropdown", text = "Idle Behavior",
          tooltip = "Hidden per Type hides a weapon's row while it is not attacking.",
          disabled = stOff, disabledTooltip = ST_TIP,
          values = IDLE_VALUES, order = IDLE_ORDER,
          getValue = IdleMode,
          setValue = SetIdleMode }
    );  y = y - h
    -- Inline cog on Visibility: Forms and Talents. A druid picks the forms the
    -- timer shows in (the per-form map the other bars' cogs write); any class can
    -- require talents, saved per class so one profile serves every class. While
    -- they rule it out, the timer stands down like switched off. A class with no
    -- forms gets the talent picker straight from the cog.
    do
        local function STCfg() local p = DB(); return p and p.swingTimer end
        local condShow
        local function OpenTalents()
            local pf = condShow and condShow._popupFrame
            if pf and pf:IsShown() then pf:Hide() end
            local g = STCfg(); if not g then return end
            local _, class = UnitClass("player")
            local byClass = g.classTalentConditions
            EllesmereUI.ShowTalentConditionsPopup({
                title = EllesmereUI.Lf("Talent Conditions: %1$s", EllesmereUI.L("Swing Timer")),
                conds = byClass and byClass[class],
                texts = SwingTalentTexts(),
                fontKey = "resourceBars",
                onConfirm = function(list)
                    local q = STCfg(); if not q then return end
                    local t = q.classTalentConditions
                    if list then
                        if not t then t = {}; q.classTalentConditions = t end
                        t[class] = list
                    elseif t then
                        t[class] = nil
                        if not next(t) then q.classTalentConditions = nil end
                    end
                    RefreshST()
                end,
            })
        end
        local formRows = env.FormToggleRows(STCfg, RefreshST, "barDisabledForms")
        if formRows then
            formRows[#formRows + 1] = { type = "button", label = "Talent Conditions", action = OpenTalents }
            _, condShow = EllesmereUI.BuildInlineCog(stShowRow._leftRegion, {
                disabled = stOff, disabledTooltip = ST_TIP,
                title = "Forms and Talents",
                rows = formRows,
            })
        else
            EllesmereUI.BuildInlineCog(stShowRow._leftRegion, {
                disabled = stOff, disabledTooltip = ST_TIP,
                tip = "Talent Conditions",
                show = OpenTalents,
            })
        end
    end

    _, h = W:Spacer(parent, y, 16);  y = y - h

    _sec, h = W:SectionHeader(parent, "DISPLAY", y);  y = y - h

    -- Global Settings > Style: the rows wear the Resource Bars row's stock
    -- frame (ns.ST_Style), which gates the EUI border rows as on the other
    -- bars.
    local stStock = ns.ST_Style() ~= "eui"
    local stClassic = stStock and ns.ERB_BarsClassic()
    local function Gate(cfg)
        if stStock then return EllesmereUI.BlizzStyle.Gate("resourcebars", cfg) end
        return cfg
    end
    if stStock then y = EllesmereUI.BlizzStyle.Note(parent, y, "resourcebars") end

    -- Row: Border Style | Border Size (+ inline color swatch + offset cog).
    -- Classic WoW UI: the Border Size slot sizes the vanilla frame instead.
    do
        local btValues, btOrder = EllesmereUI.GetBorderTextureDropdown()
        local bsRow
        bsRow, h = W:DualRow(parent, y,
            Gate({ type="dropdown", text="Border Style",
              disabled = stOff, disabledTooltip = ST_TIP,
              values=btValues, order=btOrder,
              getValue=function() local p = DB(); return p and p.swingTimer.borderTexture or "solid" end,
              setValue=function(v)
                  local p = DB(); if not p then return end
                  ns.ERB_PickBorderStyle(p.swingTimer, v)
                  RefreshST(); EllesmereUI:RefreshPage(true)
              end }),
            stClassic and EllesmereUI.BlizzStyle.ClassicBorderSizeCfg(
                function() local p = DB(); return p and p.swingTimer.stockBorderScale end,
                function(v)
                    local p = DB(); if not p then return end
                    p.swingTimer.stockBorderScale = v
                    RefreshST()
                    EllesmereUI.ReapplyMatchPads("ERB_SwingTimer")
                    EllesmereUI:RefreshPage()
                end,
                { disabled = stOff, disabledTooltip = ST_TIP }) or
            Gate(EllesmereUI.BorderPxSliderCfg(ns.ERB_BorderSizeSpec(
              function() local p = DB(); return p and p.swingTimer end, 0, {
              text = "Border Size",
              disabled = stOff, disabledTooltip = ST_TIP,
              apply = function() RefreshST(); EllesmereUI:RefreshPage() end,
            }))));  y = y - h
        -- Width Offset | Height Offset: own row while a textured style is selected.
        do
            local p = DB()
            local tex = p and p.swingTimer.borderTexture or "solid"
            if tex ~= "solid" and tex ~= "" then
                local function step() local p = DB(); return p and (p.swingTimer.borderSize or 0) or 0 end
                local ocfgL, ocfgR = EllesmereUI.BorderOffsetRowCfgs({
                    addonKey = "resourcebars",
                    disabled = stOff, disabledTooltip = ST_TIP,
                    getTex = function() local p = DB(); return p and (p.swingTimer.borderTexture or "solid") or "solid" end,
                    getStep = step, getSizeKey = step,
                    getPx = function() local p = DB(); return p and p.swingTimer.borderSizePx end,
                    getX = function() local p = DB(); return p and p.swingTimer.borderTextureOffset end,
                    setX = function(v) local p = DB(); if p then p.swingTimer.borderTextureOffset = v end end,
                    getY = function() local p = DB(); return p and p.swingTimer.borderTextureOffsetY end,
                    setY = function(v) local p = DB(); if p then p.swingTimer.borderTextureOffsetY = v end end,
                    apply = function() RefreshST(); EllesmereUI:RefreshPage() end,
                })
                _, h = W:DualRow(parent, y, Gate(ocfgL), Gate(ocfgR));  y = y - h
            end
        end
        -- Corner Radius cog on the size slider (right region), the Border color
        -- swatch left of it (not in the search pre-build: the row is a
        -- stand-in there); neither on Classic WoW UI's frame size slider
        if not stClassic then
            -- Corner Radius (EllesmereUI_RoundedCorners.lua): an inline cog on the
            -- border size control. The stock styles keep the rows square.
            EllesmereUI.BuildInlineCog(bsRow._rightRegion, {
                title = "Corner Radius", tip = "Corner Radius",
                disabled = function() if stOff() or stStock then return true end; local p = DB(); return not EllesmereUI.RoundedStyleOK(p and p.swingTimer.borderTexture) end,
                disabledTooltip = function()
                    if stStock then return EllesmereUI.BlizzStyle.Label("resourcebars") end
                    if stOff() then return ST_TIP end
                    return "This option requires the Solid, Glow or Shadow border style."
                end,
                requireState = function() return stStock and "disabled" or "enabled" end,
                rows = EllesmereUI.RoundedCornerRows({
                    { type = "slider", label = "Corner Radius", min = 0, max = EllesmereUI.ROUNDED_MAX_RADIUS, step = 1,
                      get = function() local p = DB(); return p and p.swingTimer.cornerRadius or 0 end,
                      set = function(v) local p = DB(); if not p then return end; ns.ERB_PickCornerRadius(p.swingTimer, v); RefreshST() end },
                }, function() local p = DB(); return p and p.swingTimer.cornerMask end,
                   function(v) local p = DB(); if not p then return end; p.swingTimer.cornerMask = v; RefreshST() end),
            })
            if not EllesmereUI._prebuilding then
                EllesmereUI.BuildInlineSwatches(bsRow._rightRegion, {
                    { tooltip = "Border Color", hasAlpha = true,
                      disabled = function()
                          local p = DB()
                          return not (p and p.swingTimer.enabled and (p.swingTimer.borderSize or 0) > 0)
                      end,
                      disabledTooltip = function()
                          if stOff() then return ST_TIP end
                          return "This option requires a Border Size above 0."
                      end,
                      getValue = function()
                          local p = DB()
                          return (p and p.swingTimer.borderR or 0), (p and p.swingTimer.borderG or 0),
                                 (p and p.swingTimer.borderB or 0), (p and p.swingTimer.borderA or 1)
                      end,
                      setValue = function(r, g, b, a)
                          local p = DB(); if not p then return end
                          ns.ERB_SetBorderCustom(p.swingTimer, r, g, b, a)
                          RefreshST(); EllesmereUI:RefreshPage()
                      end },
                })
            end
        end
        do
            local rgn = bsRow._leftRegion
            local cogBtn = EllesmereUI.BuildInlineCog(rgn, {
                title = "Border Options",
                rows = {
                    { type = "slider", label = "Shift X", min = -10, max = 10, step = 1,
                      get = function() local p = DB(); if not p then return 0 end; local v = p.swingTimer.borderTextureShiftX; if v then return v end; local _, _, dsx = EllesmereUI.GetBorderDefaults("resourcebars", p.swingTimer.borderTexture or "solid", p.swingTimer.borderSize or 0); return dsx end,
                      set = function(v) local p = DB(); if not p then return end; p.swingTimer.borderTextureShiftX = v == 0 and nil or v; RefreshST(); EllesmereUI:RefreshPage() end },
                    { type = "slider", label = "Shift Y", min = -10, max = 10, step = 1,
                      get = function() local p = DB(); if not p then return 0 end; local v = p.swingTimer.borderTextureShiftY; if v then return v end; local _, _, _, dsy = EllesmereUI.GetBorderDefaults("resourcebars", p.swingTimer.borderTexture or "solid", p.swingTimer.borderSize or 0); return dsy end,
                      set = function(v) local p = DB(); if not p then return end; p.swingTimer.borderTextureShiftY = v == 0 and nil or v; RefreshST(); EllesmereUI:RefreshPage() end },
                    { type = "toggle", label = "Show Behind",
                      get = function() local p = DB(); return p and p.swingTimer.borderBehind or false end,
                      set = function(v) local p = DB(); if not p then return end; p.swingTimer.borderBehind = v == false and nil or v; RefreshST(); EllesmereUI:RefreshPage() end },
                },
            })
            local function UpdateCogVis()
                local p = DB()
                local tex = p and p.swingTimer.borderTexture or "solid"
                if tex == "solid" or stClassic then cogBtn:Hide() else cogBtn:Show() end
            end
            if not EllesmereUI._prebuilding then
                EllesmereUI.RegisterWidgetRefresh(UpdateCogVis)
                UpdateCogVis()
            end
        end
    end

    -- Row: Color (gradient / Main Hand / Off Hand / Ranged / class) | Background (+ bg swatch)
    local function StCfg() local p = DB(); return p and p.swingTimer end
    local function StClassRGB() local _, classFile = UnitClass("player"); local cc = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]; if cc then return cc.r, cc.g, cc.b, 1 end; return 1, 0.70, 0, 1 end
    local function RowSwatch(prefix, tip)
        return { tooltip = tip, hasAlpha = true,
            getValue = function()
                local p = DB(); if not p then return 1, 1, 1, 1 end
                local g = p.swingTimer
                return g[prefix .. "R"], g[prefix .. "G"], g[prefix .. "B"], g[prefix .. "A"]
            end,
            setValue = function(r, gg, b, a)
                local p = DB(); if not p then return end
                local g = p.swingTimer
                g[prefix .. "R"], g[prefix .. "G"], g[prefix .. "B"], g[prefix .. "A"] = r, gg, b, a
                if g.classColored then g.classColored = false end
                RefreshST(); EllesmereUI:RefreshPage()
            end,
            onClick = function(self)
                local p = DB(); if not p then return end
                if p.swingTimer.classColored then p.swingTimer.classColored = false; RefreshST(); EllesmereUI:RefreshPage(); return end
                if self._eabOrigClick then self._eabOrigClick(self) end
            end,
            refreshAlpha = function() local p = DB(); return (p and not p.swingTimer.classColored) and 1 or 0.3 end }
    end
    local colorRow
    colorRow, h = W:DualRow(parent, y,
        { type = "multiSwatch", text = "Color",
          disabled = stOff, disabledTooltip = ST_TIP,
          swatches = {
              { tooltip = "Gradient", hasAlpha = true,
                getValue = function() local p = DB(); if not p then return 0.20, 0.20, 0.80, 1 end; return p.swingTimer.gradientR, p.swingTimer.gradientG, p.swingTimer.gradientB, p.swingTimer.gradientA end,
                setValue = function(r, g, b, a) local p = DB(); if not p then return end; p.swingTimer.gradientR, p.swingTimer.gradientG, p.swingTimer.gradientB, p.swingTimer.gradientA = r, g, b, a; RefreshST() end,
                -- Each bar's gradient runs from its own color, so Start is shown
                -- (the Main Hand color, or the class color) and picked on the row.
                gradientPicker = EllesmereUI.GradientPickerKeys(StCfg, "gradientEnabled", "gradientDir", RefreshST, {
                    start = function()
                        local c = StCfg()
                        if c and not c.classColored then return c.mhR, c.mhG, c.mhB, c.mhA end
                        -- Class Colored as the Main Hand row draws it: the suite's class
                        -- color (darken included) at the row's own opacity.
                        local _, classFile = UnitClass("player")
                        local cc = EllesmereUI.GetClassColor(classFile)
                        return cc.r, cc.g, cc.b, (c and c.mhA) or 1
                    end,
                    startNote = "Each bar starts from its own color: Main Hand, Off Hand, Ranged or Class Colored, on this row.",
                    -- End's chip: the class color (gradientEndMode; unset = the picked end
                    -- color). Start is picked on the row, so it has no chips here.
                    endModes = (EllesmereUI.GradientEndModes(StCfg, "gradientEndMode", RefreshST, { "class" }, nil,
                        { class = "Follows your class color" })),
                    snapshot = function()
                        local c = StCfg()
                        return c and EllesmereUI.KeySnapshot(c, RefreshST, "gradientEnabled", "gradientDir",
                            "gradientR", "gradientG", "gradientB", "gradientA", "gradientEndMode")
                    end,
                }) },
              RowSwatch("mh", "Main Hand Color"),
              RowSwatch("oh", "Off Hand Color"),
              RowSwatch("r",  "Ranged Color"),
              { tooltip = "Class Colored",
                getValue = StClassRGB,
                setValue = function() end,
                onClick = function() local p = DB(); if not p then return end; p.swingTimer.classColored = true; RefreshST(); EllesmereUI:RefreshPage() end,
                refreshAlpha = function() local p = DB(); return (not p or p.swingTimer.classColored == true) and 1 or 0.3 end },
          } },
        { type = "slider", text = "Background", min = 0, max = 100, step = 1,
          disabled = stOff, disabledTooltip = ST_TIP,
          getValue = function() local p = DB(); return math.floor(((p and p.swingTimer.bgA or 0.7) * 100) + 0.5) end,
          setValue = function(v) local p = DB(); if not p then return end; p.swingTimer.bgA = v / 100; RefreshST() end }
    );  y = y - h
    -- The background Gradient (the parent's gradient swatch) beside it, from the
    -- Background Color (its Start); the search finds it, so the list is built
    -- outside the prebuild guard (the builder returns there by itself).
    local function STCfg() local p = DB(); return p and p.swingTimer end
    EllesmereUI.BuildInlineSwatches(colorRow._rightRegion, {
        { tooltip = "Gradient",
          getValue = function()
              local c = STCfg(); local gc = c and c.bgGradientColor
              if gc then return gc.r, gc.g, gc.b end
              return 0.20, 0.20, 0.80
          end,
          setValue = function(r, g, b)
              local c = STCfg(); if not c then return end
              c.bgGradientColor = { r = r, g = g, b = b }; RefreshST()
          end,
          gradientPicker = EllesmereUI.GradientPickerKeys(STCfg, "bgGradientEnabled", "bgGradientDir", RefreshST, {
              start = function()
                  local c = STCfg()
                  return (c and c.bgR or 0), (c and c.bgG or 0), (c and c.bgB or 0), 1
              end,
              setStart = function(r, g, b)
                  local c = STCfg(); if not c then return end
                  c.bgR, c.bgG, c.bgB = r, g, b; RefreshST()
              end,
              snapshot = function()
                  local c = STCfg()
                  return c and EllesmereUI.KeySnapshot(c, RefreshST, "bgGradientEnabled", "bgGradientDir", "bgGradientColor",
                      "bgR", "bgG", "bgB")
              end,
          }) },
        { tooltip = "Background Color",
          getValue = function() local p = DB(); return (p and p.swingTimer.bgR or 0), (p and p.swingTimer.bgG or 0), (p and p.swingTimer.bgB or 0) end,
          setValue = function(r, g, b) local p = DB(); if not p then return end; p.swingTimer.bgR, p.swingTimer.bgG, p.swingTimer.bgB = r, g, b; RefreshST() end },
    }, { disabled = stOff, disabledTooltip = ST_TIP })

    -- Row: Bar Texture | Deplete Fill
    _, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Bar Texture",
          disabled = stOff, disabledTooltip = ST_TIP,
          values = texValues, order = texOrder,
          getValue = function() local p = DB(); return p and p.swingTimer.texture or "none" end,
          setValue = function(v) local p = DB(); if not p then return end; ns.ERB_PickBarTexture(p.swingTimer, "texture", v); RefreshST() end },
        { type = "toggle", text = "Deplete Fill",
          disabled = stOff, disabledTooltip = ST_TIP,
          getValue = function() local p = DB(); return p and p.swingTimer.depleteFill end,
          setValue = function(v) local p = DB(); if not p then return end; p.swingTimer.depleteFill = v; RefreshST() end }
    );  y = y - h

    -- Row: Show Spark | Tracked Weapons (checkbox dropdown, built below)
    local sparkRow
    sparkRow, h = W:DualRow(parent, y,
        { type = "toggle", text = "Show Spark",
          disabled = stOff, disabledTooltip = ST_TIP,
          getValue = function() local p = DB(); return p and p.swingTimer.showSpark end,
          setValue = function(v) local p = DB(); if not p then return end; p.swingTimer.showSpark = v; RefreshST() end },
        { type = "dropdown", text = "Tracked Weapons",
          tooltip = "A row also needs a weapon in that slot.",
          disabled = stOff, disabledTooltip = ST_TIP,
          values = { __placeholder = "..." }, order = { "__placeholder" },
          getValue = function() return "__placeholder" end,
          setValue = function() end }
    );  y = y - h
    do
        -- Not tied to Show Spark: a combined off hand's spark shows either way.
        -- Colors: store keys <key>SparkR/G/B/A, unset by default; each swatch
        -- shows the color the bar paints (ST_SparkColor). A pick of the unset
        -- color (white, or a combined off hand's fill) stores nothing, so the
        -- picker's Cancel leaves an unset spark following its default.
        local function Near(x, y) return math.abs(x - y) < 0.002 end
        local function SparkSwatch(name, key)
            local prefix = key .. "Spark"
            return { tooltip = name, hasAlpha = true,
                getValue = function()
                    if ns.ST_SparkColor then return ns.ST_SparkColor(key) end
                    return 1, 1, 1, 1
                end,
                setValue = function(r, gg, b, a)
                    local p = DB(); if not p then return end
                    a = a or 1
                    if ns.ST_SparkColor then
                        local ur, ug, ub, ua = ns.ST_SparkColor(key, true)
                        if Near(r, ur) and Near(gg, ug) and Near(b, ub) and Near(a, ua) then
                            r, gg, b, a = nil, nil, nil, nil
                        end
                    end
                    local g = p.swingTimer
                    g[prefix .. "R"], g[prefix .. "G"], g[prefix .. "B"], g[prefix .. "A"] = r, gg, b, a
                    RefreshST()
                end }
        end
        EllesmereUI.BuildInlineCog(sparkRow._leftRegion, {
            disabled = stOff, disabledTooltip = ST_TIP,
            title = "Spark",
            rows = {
                { type = "slider", label = "Width", min = 1, max = 32, step = 1,
                  get = function() local p = DB(); return p and p.swingTimer.sparkWidth or 8 end,
                  set = function(v) local p = DB(); if not p then return end; p.swingTimer.sparkWidth = v; RefreshST() end },
                { type = "slider", pixel = true, label = "Overhang", min = 0, max = 20, step = 1,
                  get = function() local p = DB(); return p and p.swingTimer.sparkOverhang or 0 end,
                  set = function(v) local p = DB(); if not p then return end; p.swingTimer.sparkOverhang = v; RefreshST() end },
                { type = "multiswatch", label = "Spark Colors",
                  swatches = {
                      SparkSwatch("Main Hand", "mh"),
                      SparkSwatch("Off Hand", "oh"),
                      SparkSwatch("Ranged", "r"),
                  } },
            },
        })
    end
    do
        local rgn = sparkRow._rightRegion
        if not EllesmereUI._prebuilding then
            if rgn._control then rgn._control:Hide() end
            -- Checked = the row shows. The keys are the per-row toggles this
            -- list replaces (nil = on), so every profile carries over as is.
            local WEAPON_ITEMS = {
                { key = "showMH", label = "Main Hand" },
                { key = "showOH", label = "Off Hand" },
                { key = "showR",  label = "Ranged" },
            }
            local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2, WEAPON_ITEMS,
                function(k) local p = DB(); return not p or p.swingTimer[k] ~= false end,
                function(k, v)
                    local p = DB(); if not p then return end
                    p.swingTimer[k] = v
                    -- The cog's Combine Hands greys out while a hand is off.
                    RefreshST(); EllesmereUI:RefreshPage()
                end, nil, nil, nil, nil, nil, { undo = true })
            PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = cbDD
            rgn._lastInline = nil
            local function UpdateWeaponsDD()
                local off = stOff()
                cbDD:SetAlpha(off and 0.3 or 1)
                cbDD:EnableMouse(not off)
                cbDDRefresh()
            end
            UpdateWeaponsDD()
            EllesmereUI.RegisterWidgetRefresh(UpdateWeaponsDD)
        end
        -- Combine Hands needs both hands tracked, so it rides this row's cog.
        EllesmereUI.BuildInlineCog(rgn, {
            disabled = stOff, disabledTooltip = ST_TIP,
            title = "Tracked Weapons",
            rows = {
                { type = "toggle", label = "Always Show Rows",
                  tooltip = "Shows every ticked row even with no weapon in that slot.",
                  get = function() local p = DB(); return p and p.swingTimer.alwaysShowRows == true end,
                  set = function(v) local p = DB(); if not p then return end; p.swingTimer.alwaysShowRows = v; RefreshST() end },
                { type = "toggle", label = "Hide Label Without Weapon",
                  tooltip = "Drops the MH / OH / R label from rows with no weapon.",
                  disabled = function() local p = DB(); return not (p and p.swingTimer.alwaysShowRows) end,
                  disabledTooltip = "Always Show Rows",
                  get = function() local p = DB(); return p and p.swingTimer.hideLabelNoWeapon == true end,
                  set = function(v) local p = DB(); if not p then return end; p.swingTimer.hideLabelNoWeapon = v; RefreshST() end },
                { type = "toggle", label = "Show Shield As Off Hand",
                  tooltip = "Shows the Off Hand row, labelled Shield, while a shield is equipped.",
                  get = function() local p = DB(); return p and p.swingTimer.shieldRow == true end,
                  set = function(v) local p = DB(); if not p then return end; p.swingTimer.shieldRow = v; RefreshST() end },
                { type = "toggle", label = "Combine Hands",
                  tooltip = "Shows the off hand as a spark on the Main Hand bar.",
                  disabled = function() local p = DB(); return p and (p.swingTimer.showMH == false or p.swingTimer.showOH == false) end,
                  disabledTooltip = function() local p = DB(); return (p and p.swingTimer.showMH == false) and "Main Hand" or "Off Hand" end,
                  get = function() local p = DB(); return p and p.swingTimer.combineHands == true end,
                  set = function(v) local p = DB(); if not p then return end; p.swingTimer.combineHands = v; RefreshST() end },
            },
        })
    end

    -- Row: Show Time | Show Weapon Label
    _, h = W:DualRow(parent, y,
        { type = "toggle", text = "Show Time",
          disabled = stOff, disabledTooltip = ST_TIP,
          getValue = function() local p = DB(); return p and p.swingTimer.showTime ~= false end,
          setValue = function(v) local p = DB(); if not p then return end; p.swingTimer.showTime = v; RefreshST() end },
        { type = "toggle", text = "Show Weapon Label",
          tooltip = "Tags each row MH, OH or R.",
          disabled = stOff, disabledTooltip = ST_TIP,
          getValue = function() local p = DB(); return p and p.swingTimer.showLabel ~= false end,
          setValue = function(v) local p = DB(); if not p then return end; p.swingTimer.showLabel = v; RefreshST() end }
    );  y = y - h

    -- A cog's color row: store keys prefix .. R/G/B/A, `def` the fallback
    -- {r, g, b, a}; `off` (optional) greys it out with `offTip`.
    -- `shared` (optional): a prefix whose color shows while this one is unset.
    local function ColorRow(label, prefix, def, tip, off, offTip, shared)
        return { type = "colorpicker", label = label, tooltip = tip, hasAlpha = true,
            disabled = off, disabledTooltip = offTip,
            get = function()
                local p = DB(); local g = p and p.swingTimer
                if not g then return def[1], def[2], def[3], def[4] end
                local k = prefix
                if shared and g[prefix .. "R"] == nil then k = shared end
                return g[k .. "R"] or def[1], g[k .. "G"] or def[2], g[k .. "B"] or def[3], g[k .. "A"] or def[4]
            end,
            set = function(r, gg, b, a)
                local p = DB(); if not p then return end
                local g = p.swingTimer
                g[prefix .. "R"], g[prefix .. "G"], g[prefix .. "B"], g[prefix .. "A"] = r, gg, b, a
                RefreshST()
            end }
    end
    local stateNotFull = function() local p = DB(); return not p or p.swingTimer.attackState ~= "full" end
    local stateOff = function() local p = DB(); return not p or p.swingTimer.attackState == "off" end
    local guideOff = function() local p = DB(); return not p or (p.swingTimer.moveGuide or "off") == "off" end

    -- Row: Range Check (+ out-of-range alpha cog) | Attack State (+ colors cog)
    local stateRow
    stateRow, h = W:DualRow(parent, y,
        { type = "toggle", text = "Range Check",
          tooltip = "Dims a row while the target is out of that weapon's range.",
          disabled = stOff, disabledTooltip = ST_TIP,
          getValue = function() local p = DB(); return p and p.swingTimer.rangeCheck ~= false end,
          setValue = function(v) local p = DB(); if not p then return end; p.swingTimer.rangeCheck = v; RefreshST() end },
        { type = "dropdown", text = "Attack State",
          tooltip = "Colors queued attacks such as Heroic Strike.",
          disabled = stOff, disabledTooltip = ST_TIP,
          values = { off = "Off", queued = "Queued Only", full = "Full" },
          order = { "off", "queued", "full" },
          getValue = function() local p = DB(); return p and p.swingTimer.attackState or "queued" end,
          setValue = function(v) local p = DB(); if not p then return end; p.swingTimer.attackState = v; RefreshST(); EllesmereUI:RefreshPage() end }
    );  y = y - h
    do
        EllesmereUI.BuildInlineCog(stateRow._rightRegion, {
            disabled = stOff, disabledTooltip = ST_TIP,
            title = "Attack State Colors",
            rows = {
                ColorRow("On", "active", { 0.047, 0.824, 0.616, 1 }, "While the attack is on and a swing is running.", stateNotFull, "This option requires Attack State Full."),
                ColorRow("Waiting", "pending", { 0.659, 0.502, 0.949, 1 }, "While the attack is on but nothing is swinging.", stateNotFull, "This option requires Attack State Full."),
                ColorRow("Heroic Strike", "queueHS", { 1, 0.70, 0.20, 1 }, nil, stateOff, "This option requires an Attack State other than Off.", "queue"),
                ColorRow("Raptor Strike", "queueRaptor", { 1, 0.70, 0.20, 1 }, nil, stateOff, "This option requires an Attack State other than Off.", "queue"),
                ColorRow("Maul", "queueMaul", { 1, 0.70, 0.20, 1 }, nil, stateOff, "This option requires an Attack State other than Off.", "queue"),
                ColorRow("Cleave", "queueCleave", { 0.95, 0.35, 0.25, 1 }, nil, stateOff, "This option requires an Attack State other than Off."),
                { type = "toggle", label = "Queued On Main Hand Only",
                  disabled = stateOff, disabledTooltip = "This option requires an Attack State other than Off.",
                  get = function() local p = DB(); return p and p.swingTimer.queueMainHandOnly == true end,
                  set = function(v) local p = DB(); if not p then return end; p.swingTimer.queueMainHandOnly = v; RefreshST() end },
            },
        })
    end
    do
        EllesmereUI.BuildInlineCog(stateRow._leftRegion, {
            title = "Range Check",
            rows = {
                { type = "slider", label = "Out of Range Opacity", min = 0, max = 100, step = 1,
                  get = function() local p = DB(); return math.floor(((p and p.swingTimer.outOfRangeAlpha or 0.4) * 100) + 0.5) end,
                  set = function(v) local p = DB(); if not p then return end; p.swingTimer.outOfRangeAlpha = v / 100; RefreshST() end },
            },
        })
    end
    -- Row: Movement Guide (+ GO / STILL colors and Text Cue cog) | (blank: last
    -- row of the section)
    local guideRow
    guideRow, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Movement Guide",
          tooltip = "Marks when you can move (GO) or must stand still (STILL).",
          disabled = stOff, disabledTooltip = ST_TIP,
          values = { off = "Off", segments = "Segments", windup = "Wind-Up Bar" },
          order = { "off", "segments", "windup" },
          getValue = function() local p = DB(); return p and p.swingTimer.moveGuide or "off" end,
          setValue = function(v) local p = DB(); if not p then return end; p.swingTimer.moveGuide = v; RefreshST(); EllesmereUI:RefreshPage() end },
        EllesmereUI.BlankRowCfg()
    );  y = y - h
    do
        EllesmereUI.BuildInlineCog(guideRow._leftRegion, {
            disabled = function() return stOff() or guideOff() end,
            disabledTooltip = function() if stOff() then return ST_TIP end; return "Movement Guide" end,
            title = "Movement Guide",
            rows = {
                ColorRow("Go", "latency", { 0.949, 0.957, 0.969, 0.9 }, "The last stretch of each swing, as long as your latency."),
                ColorRow("Still", "aim", { 1, 0.82, 0.25, 0.6 }, "The half second to stand still before a wand or Auto Shot fires."),
                { type = "toggle", label = "Text Cue",
                  tooltip = "The Ranged row's time reads Move, then Still, then Go. Needs Show Time.",
                  get = function() local p = DB(); return p and p.swingTimer.moveCue == true end,
                  set = function(v) local p = DB(); if not p then return end; p.swingTimer.moveCue = v; RefreshST() end },
            },
        })
    end

    if not ns.ST_ShowRangeBands then return math.abs(y) end

    local rangeHeader
    rangeHeader, h = W:SectionHeader(parent, "HUNTER RANGE INDICATOR", y); y = y - h
    EllesmereUI.BuildSectionUnlockJump(rangeHeader, { key = "ERB_RangeBand" })
    local function RangeOption(kind, text, key, fallback)
        return { type = kind, text = text,
            getValue = function()
                local cfg = StCfg()
                if cfg and cfg[key] ~= nil then return cfg[key] end
                return fallback
            end,
            setValue = function(v)
                local cfg = StCfg()
                if cfg then cfg[key] = v; RefreshST() end
            end }
    end
    local function RangeSlider(text, key, value, min, max, step)
        local opt = RangeOption("slider", text, key, value)
        opt.min, opt.max, opt.step = min, max, step or 1
        return opt
    end
    local function RangeRow(left, right)
        local row, height = W:DualRow(parent, y, left, right)
        y = y - height
        return row
    end
    local texture = RangeOption("dropdown", "Indicator Texture", "indicatorTexture", "inherit")
    texture.values, texture.order = { inherit = "Use Swing Timer Texture" }, { "inherit" }
    for k, v in pairs(texValues) do texture.values[k] = v end
    for _, k in ipairs(texOrder) do table.insert(texture.order, k) end
    texture.setValue = function(v)
        local cfg = StCfg()
        if cfg then
            cfg.indicatorTexture = v ~= "inherit" and v or nil
            RefreshST()
        end
    end
    local enable = RangeOption("toggle", "Show Hunter Range Indicator", "showRangeBands", false)
    enable.tooltip = "Shows your range to a hostile target, including the hunter dead zone. Works with the swing bars turned off."
    RangeRow(enable, texture)
    local size = RangeSlider("Indicator Text Size", "indicatorTextSize", 11, 6, 48)
    size.getValue = function()
        local cfg = StCfg()
        return cfg and (cfg.indicatorTextSize or cfg.textSize) or 11
    end
    RangeRow(size, RangeSlider("Indicator Opacity", "indicatorOpacity", 100, 0, 100))

    RangeRow(RangeSlider("Width", "rangeWidth", 110, 30, 800), RangeSlider("Height", "rangeHeight", 25, 8, 100))
    RangeRow(RangeSlider("X Offset", "rangeX", 1, -1600, 1600, 0.5),
        RangeSlider("Y Offset", "rangeY", -24.5, -1000, 1000, 0.5))

    _, h = W:SectionHeader(parent, "RANGE INDICATOR COLORS", y); y = y - h
    local function ColorSwatch(label, band)
        local function get()
            local cfg = StCfg()
            if cfg then
                local color
                if band then color = cfg.indicatorColors and cfg.indicatorColors[band]
                else color = cfg.indicatorTextColor end
                if color then return unpack(color) end
                if band then return ns.ST_RangeBaseColor(cfg) end
            end
            return 1, 1, 1, 1
        end
        local function set(...)
            local cfg = StCfg()
            if not cfg then return end
            if band then
                cfg.indicatorColors = cfg.indicatorColors or {}
                cfg.indicatorColors[band] = { ... }
            else
                cfg.indicatorTextColor = { ... }
            end
            RefreshST()
        end
        return { type = "multiSwatch", text = label, swatches = {
            { tooltip = label, hasAlpha = true, getValue = get, setValue = set },
        } }
    end
    local function BandSwatch(band)
        return ColorSwatch(ns.ST_RangeLabels[band], band)
    end
    RangeRow(BandSwatch("MELEE"), BandSwatch("DEAD"))
    RangeRow(BandSwatch("Y10"), BandSwatch("Y15"))
    RangeRow(BandSwatch("Y20"), BandSwatch("Y25"))
    RangeRow(BandSwatch("Y30"), BandSwatch("Y35"))
    RangeRow(BandSwatch("MAX"), BandSwatch("SNIPER"))
    RangeRow(BandSwatch("OOR"), ColorSwatch("Text Color"))

    return math.abs(y)
end
