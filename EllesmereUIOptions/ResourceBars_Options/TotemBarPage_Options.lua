if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ResourceBars_Options\TotemBarPage_Options.lua
--  Resource Bars options: Totem Bar page ("Totem Bars" on WoW Forever, where a
--  shaman's Call Totem Bar section follows the active totem bar's). Both sections
--  come from one builder over their own settings table. Definitions only; the
--  shared helpers come from ns._ERB_OptEnv (filled by EUI_ResourceBars_Options.lua).
-------------------------------------------------------------------------------
local ns = EllesmereUI._ModuleNS["EllesmereUIResourceBars"]
if not ns then return end  -- module disabled: no options page
-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host are reset and dressed again by the next build instead of made anew;
-- elsewhere this is CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

-- WoW Forever shamans get the Call Totem Bar section (and its preview group);
-- the runtime file loads for no other class.
function ns.ERB_HasCallTotemSection()
    return (EllesmereUI.IS_FOREVER and select(2, UnitClass("player")) == "SHAMAN") and true or false
end

local TIMER_OUTLINE_VALUES = {
    ["__global"] = { text = "EUI Global Default" },
    ["none"]     = { text = "Drop Shadow" },
    ["outline"]  = { text = "Outline" },
    ["thick"]    = { text = "Thick Outline" },
}
local TIMER_OUTLINE_ORDER = { "__global", "none", "outline", "thick" }

-- One totem bar section. S: title, key (the profile table), unlockKey, off()
-- (the section's controls grey while it returns true) with its disabled
-- tooltip (req, raw), and enableRow(y, sizeCfg, RefreshTotem) -> row, h: the
-- first row, whose left slot turns the bar on and whose right slot is sizeCfg
-- (Icon Size). mapIcon / mapTimer: the preview's click mapping keys.
-- flyoutCog: the Flyout Settings cog on Orientation (the call totem bar).
-- cornerRadius: the Corner Radius cog on Border Size (the active totem bar).
-- rangeRow: the Red When Out of Range row (the active totem bar, WoW Forever
-- Shamans).
local function BuildTotemSection(parent, y, S)
    local env = ns._ERB_OptEnv
    local DB = env.DB
    local _clickMappings = env._clickMappings
    local W = EllesmereUI.Widgets
    local _, h

    local function T()
        local p = DB()
        return p and p[S.key]
    end

    local function RefreshTotem()
        if _G._ERB_Apply then _G._ERB_Apply() end
        if EllesmereUI.NotifyElementResized then
            EllesmereUI.NotifyElementResized(S.unlockKey)
        end
        env.UpdateTotemPreview()
    end

    local totemOff = S.off
    local timerOff = function()
        local t = T()
        return totemOff() or (t and not t.showTimer)
    end
    local req, raw = S.req, S.raw
    -- req may be a function (the call totem bar names whichever switch locks it).
    local function ReqText()
        if type(req) == "function" then return req() end
        return req
    end

    local section
    section, h = W:SectionHeader(parent, S.title, y);  y = y - h
    EllesmereUI.BuildSectionUnlockJump(section, { key = S.unlockKey, disabled = totemOff, disabledTooltip = req, rawTooltip = raw })

    -- Row 1: the section's on switch | Icon Size (+ spacing cog)
    local row1
    row1, h = S.enableRow(y, { type = "slider", text = "Icon Size",
          min = 16, max = 60, step = 1,
          disabled = totemOff,
          disabledTooltip = req, rawTooltip = raw,
          getValue = function() local t = T(); return t and (t.iconSize or 30) end,
          setValue = function(v)
              local t = T(); if not t then return end
              t.iconSize = v; RefreshTotem()
          end }, RefreshTotem);  y = y - h

    -- Spacing cog on Icon Size (right region)
    do
        EllesmereUI.BuildInlineCog(row1._rightRegion, {
            title = "Icon Settings",
            rows = {
                { type = "slider", pixel = true, label = "Spacing", min = 0, max = 20, step = 1,
                  get = function() local t = T(); return t and (t.spacing or 2) end,
                  set = function(v)
                      local t = T(); if not t then return end
                      t.spacing = v; RefreshTotem()
                  end },
            },
        })
    end

    -- Row 2: Timer Size | Show Timer
    local timerRow
    timerRow, h = W:DualRow(parent, y,
        { type = "slider", text = "Timer Size",
          min = 6, max = 24, step = 1,
          disabled = timerOff,
          disabledTooltip = "Show Timer",
          getValue = function() local t = T(); return t and (t.timerSize or 11) end,
          setValue = function(v)
              local t = T(); if not t then return end
              t.timerSize = v; RefreshTotem()
          end },
        { type = "toggle", text = "Show Timer",
          disabled = totemOff,
          disabledTooltip = req, rawTooltip = raw,
          getValue = function() local t = T(); return t and t.showTimer ~= false end,
          setValue = function(v)
              local t = T(); if not t then return end
              t.showTimer = v; RefreshTotem()
              EllesmereUI:RefreshPage()
          end }
    );  y = y - h

    -- Timer Settings cog on Show Timer
    do
        local rows = {
            { type = "dropdown", label = "Font Outline",
              tooltip = "Outline style of the timer numbers. EUI Global Default follows the Resource Bars font outline.",
              values = TIMER_OUTLINE_VALUES, order = TIMER_OUTLINE_ORDER,
              get = function() local t = T(); return t and t.timerOutline or "__global" end,
              set = function(v)
                  local t = T(); if not t then return end
                  t.timerOutline = v; RefreshTotem()
              end },
        }
        if S.totemDurationCog then
            rows[#rows + 1] = { type = "toggle", label = "Show Totem Duration",
                tooltip = "While its totem is out, each element slot shows how long the totem has left. Once it is gone, the slot shows the spell's cooldown.",
                get = function() local t = T(); return t and t.showTotemDuration == true or false end,
                set = function(v)
                    local t = T(); if not t then return end
                    t.showTotemDuration = v and true or false
                    RefreshTotem(); EllesmereUI:RefreshPage()
                end }
        end
        EllesmereUI.BuildInlineCog(timerRow._rightRegion, {
            title = "Timer Settings",
            disabled = timerOff,
            disabledTooltip = function() return totemOff() and ReqText() or "Show Timer" end,
            rawTooltip = function() return totemOff() and raw or false end,
            rows = rows,
        })
    end

    -- Row 3: Border Style | Border Size (+ inline swatch + offset cog)
    do
        local texValues, texOrder = EllesmereUI.GetBorderTextureDropdown()
        local bsRow
        bsRow, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Border Style",
              disabled = totemOff,
              disabledTooltip = req, rawTooltip = raw,
              values = texValues, order = texOrder,
              getValue = function() local t = T(); return t and (t.borderTexture or "solid") end,
              setValue = function(v)
                  local t = T(); if not t then return end
                  ns.ERB_PickBorderStyle(t, v)
                  RefreshTotem(); EllesmereUI:RefreshPage(true)
              end },
            EllesmereUI.BorderPxSliderCfg(ns.ERB_BorderSizeSpec(T, 0, {
              text = "Border Size",
              disabled = totemOff,
              disabledTooltip = req, rawTooltip = raw,
              apply = function() RefreshTotem(); EllesmereUI:RefreshPage() end,
            }))
        );  y = y - h
        -- Width Offset | Height Offset: own row while a textured style is selected.
        do
            local t = T()
            local tex = t and t.borderTexture or "solid"
            if tex ~= "solid" and tex ~= "" then
                local function step() local t2 = T(); return t2 and (t2.borderSize or 0) or 0 end
                local ocfgL, ocfgR = EllesmereUI.BorderOffsetRowCfgs({
                    addonKey = "resourcebars",
                    disabled = totemOff,
                    disabledTooltip = req, rawTooltip = raw,
                    getTex = function() local t2 = T(); return t2 and (t2.borderTexture or "solid") or "solid" end,
                    getStep = step, getSizeKey = step,
                    getPx = function() local t2 = T(); return t2 and t2.borderSizePx end,
                    getX = function() local t2 = T(); return t2 and t2.borderTextureOffset end,
                    setX = function(v) local t2 = T(); if t2 then t2.borderTextureOffset = v end end,
                    getY = function() local t2 = T(); return t2 and t2.borderTextureOffsetY end,
                    setY = function(v) local t2 = T(); if t2 then t2.borderTextureOffsetY = v end end,
                    apply = function() RefreshTotem(); EllesmereUI:RefreshPage() end,
                })
                _, h = W:DualRow(parent, y, ocfgL, ocfgR);  y = y - h
            end
        end

        -- Corner Radius (S.cornerRadius: the active totem bar's buttons), an
        -- inline cog beside the Border Size slider, built before the swatch so
        -- the swatch lands left of it; outside the prebuild guard (the search
        -- indexes its row). The buttons round inside their border, so it needs
        -- one, on the styles bars round (EllesmereUI.AuraRadiusCogCfg greys it
        -- for any other style).
        if S.cornerRadius then
            local t0 = T()
            local cog = EllesmereUI.AuraRadiusCogCfg(t0 and t0.borderTexture or "solid",
                function() local t = T(); return t and t.cornerRadius or 0 end,
                function(v) local t = T(); if not t then return end; ns.ERB_PickCornerRadius(t, v); RefreshTotem() end,
                function() local t = T(); return totemOff() or not t or (t.borderSize or 0) == 0 end,
                function()
                    if totemOff() then return ReqText() end
                    return "This option requires a Border Size above 0."
                end)
            -- The section's lock is a whole sentence, as every other reason here.
            cog.rawTooltip = true
            EllesmereUI.BuildInlineCog(bsRow._rightRegion, cog)
        end

        -- Inline border color swatch on Border Size (the shared row swatch: it
        -- builds nothing in the search pre-build), locked at Border Size 0.
        do
            local function NoBorder() local t = T(); return not t or (t.borderSize or 0) == 0 end
            EllesmereUI.BuildInlineSwatches(bsRow._rightRegion, {
                { tooltip = "Border Color", hasAlpha = true,
                  getValue = function()
                      local t = T()
                      return (t and t.borderR or 0), (t and t.borderG or 0),
                             (t and t.borderB or 0), (t and t.borderA or 1)
                  end,
                  setValue = function(r, g, b, a)
                      local t = T(); if not t then return end
                      ns.ERB_SetBorderCustom(t, r, g, b, a)
                      RefreshTotem(); EllesmereUI:RefreshPage()
                  end },
            }, { disabled = NoBorder, disabledTooltip = "This option requires a Border Size above 0." })
        end

        -- Border Options cog on Border Style (left region): hidden for "solid",
        -- disabled with the section's controls while the bar is off
        do
            local rgn = bsRow._leftRegion
            local cogBtn = EllesmereUI.BuildInlineCog(rgn, {
                disabled = totemOff, disabledTooltip = req, rawTooltip = raw,
                title = "Border Options",
                rows = {
                    { type = "slider", label = "Shift X", min = -10, max = 10, step = 1,
                      get = function()
                          local t = T(); if not t then return 0 end
                          local v = t.borderTextureShiftX
                          if v then return v end
                          return ns.ERB_BorderShiftDefault(t, 3)
                      end,
                      set = function(v)
                          local t = T(); if not t then return end
                          t.borderTextureShiftX = v == 0 and nil or v; RefreshTotem(); EllesmereUI:RefreshPage()
                      end },
                    { type = "slider", label = "Shift Y", min = -10, max = 10, step = 1,
                      get = function()
                          local t = T(); if not t then return 0 end
                          local v = t.borderTextureShiftY
                          if v then return v end
                          return ns.ERB_BorderShiftDefault(t, 4)
                      end,
                      set = function(v)
                          local t = T(); if not t then return end
                          t.borderTextureShiftY = v == 0 and nil or v; RefreshTotem(); EllesmereUI:RefreshPage()
                      end },
                    { type = "toggle", label = "Show Behind",
                      get = function() local t = T(); return t and t.borderBehind or false end,
                      set = function(v)
                          local t = T(); if not t then return end
                          t.borderBehind = v == false and nil or v; RefreshTotem(); EllesmereUI:RefreshPage()
                      end },
                },
            })
            if not EllesmereUI._prebuilding then
                local function UpdateCogVis()
                    local t = T()
                    local tex = t and t.borderTexture or "solid"
                    if tex == "solid" then cogBtn:Hide() else cogBtn:Show() end
                end
                EllesmereUI.RegisterWidgetRefresh(UpdateCogVis)
                UpdateCogVis()
            end
        end
    end

    -- Row 4: Frame Strata | Orientation
    local tmStrataValues = EllesmereUI.FRAME_STRATA_LABELS
    local tmStrataOrder = EllesmereUI.FRAME_STRATA_ORDER_BASE
    local orientRow
    orientRow, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Frame Strata",
          tooltip = "Higher shows above other elements.",
          disabled = totemOff,
          disabledTooltip = req, rawTooltip = raw,
          values = tmStrataValues, order = tmStrataOrder,
          getValue = function()
              local t = T(); return t and t.frameStrata or "MEDIUM"
          end,
          setValue = function(v)
              local t = T(); if not t then return end
              t.frameStrata = v; RefreshTotem()
          end },
        { type = "dropdown", text = "Orientation",
          disabled = totemOff,
          disabledTooltip = req, rawTooltip = raw,
          values = { HORIZONTAL = "Horizontal", VERTICAL = "Vertical" },
          order = { "HORIZONTAL", "VERTICAL" },
          getValue = function() local t = T(); return t and (t.orientation or "HORIZONTAL") end,
          setValue = function(v)
              local t = T(); if not t then return end
              t.orientation = v; RefreshTotem()
              -- the Flyout Settings cog is live only in a column
              if S.flyoutCog then EllesmereUI:RefreshPage() end
          end }
    );  y = y - h

    -- Flyout Settings cog on Orientation: the side of a column the list of
    -- totems opens on. Greyed with the section while the bar is off, else
    -- while the bar is a row.
    if S.flyoutCog then
        local rgn = orientRow._rightRegion
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Flyout Settings",
            disabled = function()
                local t = T()
                return totemOff() or not (t and t.orientation == "VERTICAL")
            end,
            disabledTooltip = function()
                if totemOff() then return ReqText() end
                return "This option requires the Vertical orientation."
            end,
            rows = {
                { type = "dropdown", label = "Flyout Direction",
                  values = { RIGHT = "Right", LEFT = "Left" },
                  order = { "RIGHT", "LEFT" },
                  get = function() local t = T(); return t and (t.flyoutDirection or "RIGHT") end,
                  -- Read when a list opens; one that is open moves at once.
                  set = function(v)
                      local t = T(); if not t then return end
                      t.flyoutDirection = v
                      if ns.CT_PlaceFlyout then ns.CT_PlaceFlyout() end
                  end },
            },
        })
    end

    -- Row 5 (WoW Forever Shamans, the active totem bar): Red When Out of Range
    -- (totemBar.rangeTint, unset = on: the toggle saves false to turn it off).
    if S.rangeRow then
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Red When Out of Range",
              tooltip = "Tints a totem red while you are out of range of its buff. Only totems that buff you.",
              disabled = totemOff,
              disabledTooltip = req, rawTooltip = raw,
              getValue = function() local t = T(); return t and t.rangeTint ~= false end,
              setValue = function(v)
                  local t = T(); if not t then return end
                  if v then t.rangeTint = nil else t.rangeTint = false end
                  RefreshTotem()
              end },
            EllesmereUI.BlankRowCfg());  y = y - h
    end

    -- Click mappings for the preview's hit overlays (never from a hidden pre-build)
    if not EllesmereUI._prebuilding then
        _clickMappings[S.mapIcon] = { section = section, target = row1, slotSide = "right" }
        _clickMappings[S.mapTimer] = { section = section, target = timerRow, slotSide = "left" }
    end

    return y
end

-- Totem Bar options page
function ns.ERB_BuildTotemBarPage(pageName, parent, yOffset)
    local env = ns._ERB_OptEnv
    local DB, PP = env.DB, env.PP
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h
    local forever = EllesmereUI.IS_FOREVER

    parent._showRowDivider = true

    EllesmereUI:SetContentHeader(env._totemPreviewBuilder)

    -- Clear this page's own click mappings (shared table; never from a hidden pre-build)
    if not EllesmereUI._prebuilding then
        local m = env._clickMappings
        m.totemIcon, m.totemTimer, m.callTotemIcon, m.callTotemTimer = nil, nil, nil, nil
    end

    -- Blizzard's active totems (every class list). On WoW Forever it is the first
    -- of two totem bar sections.
    y = BuildTotemSection(parent, y, {
        title = forever and "ACTIVE TOTEM BAR" or "LAYOUT",
        key = "totemBar", unlockKey = "ERB_TotemBar", cornerRadius = true,
        rangeRow = ns.ERB_HasCallTotemSection(),
        mapIcon = "totemIcon", mapTimer = "totemTimer",
        off = function()
            local p = DB()
            return p and not p.totemBar.enabledClasses
        end,
        req = "Select a class above", raw = true,
        -- Enabled Classes dropdown (built over a blank label slot)
        enableRow = function(ry, sizeCfg, RefreshTotem)
            local ALL_CLASSES = EllesmereUI.CLASS_TOKEN_ORDER
            local classItems = {}
            classItems[#classItems + 1] = { key = "NONE", label = EllesmereUI.L("None (Disabled)") }
            -- WoW Forever lists only the classes that client has.
            local foreverOnly = forever and EllesmereUI.FOREVER_CLASS_SPEC
            for _, cf in ipairs(ALL_CLASSES) do
                if not foreverOnly or foreverOnly[cf] then
                    local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cf]
                    local name = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cf])
                        or (cf:sub(1, 1):upper() .. cf:sub(2):lower())
                    local hex = color and color.colorStr or "ffffffff"
                    classItems[#classItems + 1] = { key = cf, label = "|c" .. hex .. name .. "|r" }
                end
            end

            local row1, rh = W:DualRow(parent, ry, { type = "label", text = "Enabled Classes" }, sizeCfg)
            local function ClassOn(key)
                local p = DB()
                if not p then return false end
                if key == "NONE" then return not p.totemBar.enabledClasses end
                return p.totemBar.enabledClasses and p.totemBar.enabledClasses[key] or false
            end
            -- Compare Profiles reads the class boxes (None follows from them);
            -- the dropdown lends its setter.
            local cmpItems = {}
            for i = 2, #classItems do cmpItems[#cmpItems + 1] = classItems[i] end
            EllesmereUI.CompareCheckItems(row1._leftRegion, "Enabled Classes", cmpItems, ClassOn)

            -- Class dropdown on left region
            if not EllesmereUI._prebuilding then
            local leftRgn = row1._leftRegion
            local cbDD, cbDDRefresh
            cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                leftRgn, 210, leftRgn:GetFrameLevel() + 2,
                classItems,
                ClassOn,
                function(key, v)
                    local p = DB()
                    if not p then return end
                    if key == "NONE" then
                        p.totemBar.enabledClasses = nil
                    else
                        if not p.totemBar.enabledClasses then
                            p.totemBar.enabledClasses = {}
                        end
                        p.totemBar.enabledClasses[key] = v or nil
                        if not next(p.totemBar.enabledClasses) then
                            p.totemBar.enabledClasses = nil
                        end
                    end
                    local ddMenu = cbDD._ddMenu
                    if ddMenu then
                        for _, sf in ipairs({ ddMenu:GetChildren() }) do
                            local sc = sf.GetScrollChild and sf:GetScrollChild()
                            if sc then
                                for _, row in ipairs({ sc:GetChildren() }) do
                                    if row._updateCheck then row._updateCheck() end
                                end
                            end
                        end
                    end
                    RefreshTotem()
                    EllesmereUI:RefreshPage()
                end, nil, 8, false, nil, nil, { undo = "list" })
            EllesmereUI.PanelPP.Point(cbDD, "RIGHT", leftRgn, "RIGHT", -20, 0)
            leftRgn._control = cbDD
            leftRgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
            end
            return row1, rh
        end,
    })

    -- WoW Forever: Blizzard's call totem bar (Call of the Elements, the four
    -- element slots, Totemic Recall). Its own section shows or hides it
    -- (callTotemBar.hideBlizzard, unset = shown); the next one reskins it and
    -- moves it with Unlock Mode, greyed while it is hidden. Shamans only (the
    -- runtime file loads for no other class).
    if ns.ERB_HasCallTotemSection() then
        local function CallCfg()
            local p = DB()
            return p and p.callTotemBar
        end
        local function BlizzHidden()
            local c = CallCfg()
            return c and c.hideBlizzard == true or false
        end

        _, h = W:Spacer(parent, y, 16);  y = y - h
        _, h = W:SectionHeader(parent, "BLIZZARD'S TOTEM BAR", y);  y = y - h
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Show Blizzard's Totem Bar",
              tooltip = "Key bindings still work while hidden, but Call of the Elements totems can't be changed.",
              getValue = function() return not BlizzHidden() end,
              setValue = function(v)
                  local c = CallCfg()
                  if not c then return end
                  c.hideBlizzard = (not v) or nil
                  if ns.CT_Apply then ns.CT_Apply() end
                  EllesmereUI.NotifyElementResized("ERB_CallTotemBar")
                  env.UpdateTotemPreview()
                  EllesmereUI:RefreshPage()
              end },
            EllesmereUI.BlankRowCfg());  y = y - h

        _, h = W:Spacer(parent, y, 16);  y = y - h
        y = BuildTotemSection(parent, y, {
            title = "CALL TOTEM BAR",
            key = "callTotemBar", unlockKey = "ERB_CallTotemBar",
            mapIcon = "callTotemIcon", mapTimer = "callTotemTimer",
            flyoutCog = true,
            totemDurationCog = true,
            off = function()
                local c = CallCfg()
                return not (c and c.enabled) or BlizzHidden()
            end,
            req = function()
                if BlizzHidden() then return "Show Blizzard's Totem Bar" end
                return "Call Totem Bar"
            end,
            enableRow = function(ry, sizeCfg, RefreshTotem)
                return W:DualRow(parent, ry,
                    { type = "toggle", text = "Enable Call Totem Bar",
                      tooltip = "Reskins Blizzard's call totem bar and moves it with Unlock Mode.",
                      disabled = BlizzHidden,
                      disabledTooltip = "Show Blizzard's Totem Bar",
                      getValue = function()
                          local p = DB()
                          local c = p and p.callTotemBar
                          return c and c.enabled == true or false
                      end,
                      setValue = function(v)
                          local p = DB()
                          local c = p and p.callTotemBar
                          if not c then return end
                          c.enabled = v
                          RefreshTotem()
                          EllesmereUI:RefreshPage()
                      end },
                    sizeCfg)
            end,
        })
    end

    return math.abs(y)
end
