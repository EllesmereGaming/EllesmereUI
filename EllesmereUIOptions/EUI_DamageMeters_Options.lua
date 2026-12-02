if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_DamageMeters_Options.lua
--  Options page for EllesmereUI Damage Meters.
--  All settings are live (no Edit Mode, no reload required), except the WoW
--  Forever look's Border Style, latched with the look (reload popup).
-------------------------------------------------------------------------------
local ns = EllesmereUI._ModuleNS["EllesmereUIDamageMeters"]  -- module namespace (published by the module at its load)
if not ns then return end  -- module disabled: no options page
local EDM = ns.EDM
-- Blizzard Style paints its own window colors and bar tracks, so those
-- controls go inert under it; the Classic WoW UI box is tinted by the
-- configured colors and its rows keep the plain track, so they stay live.
local function DMBlizzArt() return EllesmereUI.BlizzStyle.Active("damagemeters") == "blizzard" end
local function DMBlizzGate(cfg, keepRow)
    if DMBlizzArt() then return EllesmereUI.BlizzStyle.Gate("damagemeters", cfg, keepRow) end
    return cfg
end

-------------------------------------------------------------------------------
--  The meter rows' and windows' border, Corner Radius and texture picks into
--  the settings table dm (profile.dm, shared by every window). The page's rows
--  and the Appearance look controls (EUI_Appearance_Adapters_Plates.lua) write
--  through these; the caller repaints.
-------------------------------------------------------------------------------
-- A Border Size slider's spec for EllesmereUI.BorderPxSliderCfg over the size
-- key k (its exact size beside it as k .. "Px", its style texKey) of getDM();
-- extra: the row's own fields.
local function SizeSpec(getDM, k, texKey, extra)
    local spec = {
        getStep = function() return tonumber(getDM()[k]) or 0 end,
        setStep = function(step) getDM()[k] = step end,
        getTex = function() return getDM()[texKey] or "solid" end,
        getPx = function() return getDM()[k .. "Px"] end,
        setPx = function(v) getDM()[k .. "Px"] = v end,
    }
    for key, x in pairs(extra or {}) do spec[key] = x end
    return spec
end
-- The rows' Border Style: the style's select color (Pixels grey), else white
-- for a textured style and black for Solid; its size; offsets and an exact
-- size go.
function ns.DMO_PickRowBorderStyle(dm, v)
    dm.borderTexture = v
    dm.borderTextureOffset = nil
    dm.borderTextureOffsetY = nil
    dm.borderTextureShiftX = nil
    dm.borderTextureShiftY = nil
    local selC = EllesmereUI.GetBorderSelectColor(v)
    if selC then
        dm.borderR, dm.borderG, dm.borderB, dm.borderA = selC.r, selC.g, selC.b, 1
    elseif v ~= "solid" then
        dm.borderR, dm.borderG, dm.borderB, dm.borderA = 1, 1, 1, 1
    else
        dm.borderR, dm.borderG, dm.borderB, dm.borderA = 0, 0, 0, 1
    end
    local defSz = EllesmereUI.GetBorderDefaultSize("damagemeters", v)
    if defSz then dm.borderSize = defSz end
    -- A style pick returns the surface to its legacy step; clear a set exact size (false travels, nil would not).
    if dm.borderSizePx then dm.borderSizePx = false end
end
function ns.DMO_RowBorderSizeSpec(getDM, extra) return SizeSpec(getDM, "borderSize", "borderTexture", extra) end
function ns.DMO_PickRowBorderColor(dm, r, g, b, a)
    dm.borderR, dm.borderG, dm.borderB, dm.borderA = r, g, b, a
end
-- The rows' Corner Radius (barCornerRadius, unset = square; 0 clears the key).
function ns.DMO_PickRowRadius(dm, v)
    dm.barCornerRadius = (v and v > 0) and v or nil
end
-- Why the rows' Corner Radius is greyed (nil: it is not): the drawn border does
-- not round (a style that does not, or Border Follows Bar), or Bar Separators
-- stand in for it (owner pick 2026-11-27: the rows stay square).
function ns.DMO_RowRadiusBlock(dm)
    if (dm.borderSize or 0) <= 0 then return nil end
    if dm.borderFollowFill then return "Border Follows Bar" end
    if dm.barSeparators and EllesmereUI.GetBorderCompanion(dm.borderTexture, "sepH") then return "Bar Separators" end
    if not EllesmereUI.RoundedStyleOK(dm.borderTexture or "solid") then
        return "This option requires the Solid, Glow or Shadow border style."
    end
end
-- A bar texture key (barTexture, breakdownBarTexture; spellHistoryBarTexture of
-- dm.spellHistory).
function ns.DMO_PickBarTexture(t, key, v)
    t[key] = v
end
-- The window's Border Style: the style's color (alpha 1) and Show Behind, its
-- size; the offsets back to 0 and an exact size cleared.
function ns.DMO_PickWindowBorderStyle(dm, v)
    dm.windowBorderTexture = v
    dm.windowBorderOffsetX = 0; dm.windowBorderOffsetY = 0
    local color, behind = EllesmereUI.GetBorderStyleSelectDefaults(v)
    dm.windowBorderColor = { r = color.r, g = color.g, b = color.b, a = 1 }
    dm.windowBorderBehind = behind
    local defaultSize = EllesmereUI.GetBorderDefaultSize("damagemeters", v)
    if defaultSize then dm.windowBorderSize = defaultSize end
    -- A style pick returns the surface to its legacy step; clear a set exact size (false travels, nil would not).
    if dm.windowBorderSizePx then dm.windowBorderSizePx = false end
end
function ns.DMO_WindowBorderSizeSpec(getDM, extra) return SizeSpec(getDM, "windowBorderSize", "windowBorderTexture", extra) end
-- The window's Corner Radius (windowCornerRadius, unset = square; 0 clears it).
function ns.DMO_PickWindowRadius(dm, v)
    dm.windowCornerRadius = (v and v > 0) and v or nil
end
-- Why the window's Corner Radius is greyed (nil: it is not): the drawn border
-- does not round, or sits below the header bar.
function ns.DMO_WinRadiusBlock(dm)
    if (tonumber(dm.windowBorderSize) or 0) <= 0 then return nil end
    if dm.windowBorderIncludeHeader == false then return "Include Headerbar" end
    if not EllesmereUI.RoundedStyleOK(dm.windowBorderTexture or "solid") then
        return "This option requires the Solid, Glow or Shadow border style."
    end
end
-- Why the window border's Gradient is greyed (nil: it is not); true second when
-- the reason is a stock look.
function ns.DMO_WindowGradientBlocked(dm)
    if EllesmereUI.BlizzStyle.Get("damagemeters") then return EllesmereUI.BlizzStyle.Label("damagemeters"), true end
    if (tonumber(dm.windowBorderSize) or 0) <= 0 then return "This option requires a Border Size above 0." end
    if not EllesmereUI.GetBorderGradientPainter(dm.windowBorderTexture or "solid") then
        return EllesmereUI.BORDER_GRADIENT_STYLES_TIP
    end
end
-- The window border color's mode (nil = Custom Color) and its Custom Color,
-- which selects Custom.
function ns.DMO_SetWindowColorMode(dm, mode)
    dm.windowBorderColorMode = mode
end
function ns.DMO_SetWindowCustomColor(dm, r, g, b, a)
    dm.windowBorderColor = { r = r, g = g, b = b, a = a or 1 }
    dm.windowBorderColorMode = nil
end
-- A window Border Color pick as the swatches make it (v.mode "custom" with
-- v.r .. v.a, "class" or "accent"): with the Gradient on and drawn the click
-- turns it off first (EllesmereUI.GradientSibling), then selects the mode; a
-- custom color then takes its color.
function ns.DMO_PickWindowBorderColor(dm, v)
    if dm.windowBorderGradientEnabled and ns.DMO_WindowGradientBlocked(dm) == nil then
        dm.windowBorderGradientEnabled = false
    end
    if v.mode == "custom" then
        if dm.windowBorderColorMode then ns.DMO_SetWindowColorMode(dm, nil) end
        ns.DMO_SetWindowCustomColor(dm, v.r, v.g, v.b, v.a)
    else
        ns.DMO_SetWindowColorMode(dm, v.mode)
    end
end

-- Page reuse: the frames this file builds go through the options frame pool
-- (EllesmereUI_FramePool.lua, the options addon's first file), which hands a
-- kept page its previous build's frames back reset to new; on any other
-- parent it is the plain CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame
local PoolIsIdle = EllesmereUI._Pool.IsIdle

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    if not EllesmereUI or not EllesmereUI.RegisterModule then return end
    if not EDM then return end
    -- Do nothing if the module is disabled / coming soon
    if not _G._EDM_DB then return end

    local function DB()
        local d = _G._EDM_DB
        if d and d.profile and d.profile.dm then return d.profile.dm end
        return {}
    end
    local function Cfg(k)    return DB()[k]  end
    local function Set(k, v) DB()[k] = v     end

    -- All settings are picked up on the next refresh cycle (0.3s combat,
    -- 2s idle). Just Set() and go -- except the WoW Forever look's Border
    -- Style, which asks for a reload.

    -- Shared capture button for both damage meter hotkeys (reset data, show/hide
    -- windows). Returns the button so the caller can anchor its cog to it.
    local function MakeKeybindButton(rgn, dbKey, tooltip)
        local kbBtn, refresh = EllesmereUI.BuildKeybindButton(rgn, {
            w = 120, h = 26, tooltip = tooltip, hint = true,
            get = function() return Cfg(dbKey) end,
            set = function(v)
                Set(dbKey, v)
                if ns.ApplyDMKeybinds then ns.ApplyDMKeybinds() end
            end,
        })
        EllesmereUI.PanelPP.Point(kbBtn, "RIGHT", rgn, "RIGHT", -10, 0)
        EllesmereUI.RegisterWidgetRefresh(refresh)
        return kbBtn
    end

    -- Bar texture dropdown values (same pattern as Resource Bars / Nameplates)
    local dmTexValues = {}
    local dmTexOrder = {}
    do
        EllesmereUI.AppendSharedMediaTextures(
            _G._EDM_BarTextureNames or {},
            _G._EDM_BarTextureOrder or {},
            nil,
            _G._EDM_BarTextures
        )
        local texNames = _G._EDM_BarTextureNames or {}
        local texOrder2 = _G._EDM_BarTextureOrder or {}
        local texLookup = _G._EDM_BarTextures or {}
        for _, key in ipairs(texOrder2) do
            if key ~= "---" then
                dmTexValues[key] = texNames[key] or key
            end
            dmTexOrder[#dmTexOrder + 1] = key
        end
        dmTexValues._menuOpts = {
            itemHeight = 28,
            background = function(key) return texLookup[key] end,
        }
    end

    -- Variant with "Match Damage Meters" at the top (for breakdown / spell history)
    local matchTexValues = { match = "Match Damage Meters" }
    local matchTexOrder  = { "match", "---" }
    for _, key in ipairs(dmTexOrder) do
        matchTexOrder[#matchTexOrder + 1] = key
        if key ~= "---" then
            matchTexValues[key] = dmTexValues[key]
        end
    end
    matchTexValues._menuOpts = dmTexValues._menuOpts

    local function BuildPage(_, parent, yOffset)
        local W  = EllesmereUI.Widgets
        local PP = EllesmereUI.PanelPP
        local y  = yOffset
        local h, hdr

        if EllesmereUI.ClearContentHeader then EllesmereUI:ClearContentHeader() end
        parent._showRowDivider = true

        local function Refresh() if ns.RefreshMeter then ns.RefreshMeter() end end
        local function ApplyHdr() if ns.ApplyHeader then ns.ApplyHeader() end end
        local function ApplyBrd() if ns.ApplyBorder then ns.ApplyBorder() end end
        local function ApplyWindowBrd() if ns.ApplyWindowBorder then ns.ApplyWindowBorder() end end
        local function ApplyIconBrd() if ns.ApplyIconBorder then ns.ApplyIconBorder() end end

        -- ── DISPLAY ─────────────────────────────────────────────────────
        hdr, h = W:SectionHeader(parent, "DISPLAY", y); y = y - h
        -- Every setting here is shared by all the windows, so the one button
        -- selects window 1, which always exists (its header button is New Window).
        EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EDM_Win1" })
        y = EllesmereUI.BlizzStyle.Note(parent, y, "damagemeters")

        -- Visibility (one control)
        local function VisApply()
            EllesmereUI.RequestVisibilityUpdate()
        end
        local visRow
        visRow, h = EllesmereUI.BuildVisibilityRow(W, parent, y,
            { getStore = DB, legacyKey = "visibility",
              caps = { partyIncludesRaid = false, luaDragonriding = true, meterData = true },
              onChanged = VisApply,
              onOptionChanged = VisApply },
            -- Refresh Rate moved up into the slot the Visibility Options dropdown left
            -- behind; its "(seconds)" suffix is attached below. Range widens once the
            -- cog's Unsafe Refresh Rate toggle is on (see below); that toggle rebuilds
            -- the page so this table is re-evaluated with the new min/tooltip.
            (Cfg("unsafeRefreshRate") and
            { type="slider", text="Refresh Rate",
              tooltip = "Faster than 0.5s can cost you frames in combat.",
              min = 0.2, max = 2, step = 0.05,
              getValue = function() return Cfg("refreshRate") or 1 end,
              setValue = function(v) Set("refreshRate", v) end,
              fmt = function(v) return format("%.2fs", v) end }
            or
            { type="slider", text="Refresh Rate",
              min = 0.5, max = 2, step = 0.1,
              getValue = function() return Cfg("refreshRate") or 1 end,
              setValue = function(v) Set("refreshRate", v) end,
              fmt = function(v) return format("%.2fs", v) end }))
        do
            local rgn = visRow._rightRegion
            -- Forward-declared so the row's set() can close the popup before the page
            -- rebuild below tears down the button it's anchored to: RefreshPage(true)
            -- recreates this whole block's frames, and a still-open popup left anchored
            -- to the old (now orphaned) cog button drifts to wherever that frame lands.
            local unsafeCogShow
            local _, _unsafeCogShow = EllesmereUI.BuildInlineCog(rgn, {
                title = "Refresh Rate",
                rows = {
                    { type = "toggle", label = "Unsafe Refresh Rate",
                      tooltip = "Allows Refresh Rate below 0.5s, which can cost you frames.",
                      get = function() return Cfg("unsafeRefreshRate") == true end,
                      set = function(v)
                          Set("unsafeRefreshRate", v)
                          if not v then
                              local floor = ns._REFRESH_RATE_FLOOR or 0.5
                              local r = Cfg("refreshRate")
                              if r and r < floor then Set("refreshRate", floor) end
                          end
                          if unsafeCogShow and unsafeCogShow._popupFrame then
                              unsafeCogShow._popupFrame:Hide()
                          end
                          EllesmereUI:RefreshPage(true)
                      end },
                },
                anchorTo = rgn._control,
            })
            if not EllesmereUI._prebuilding then
                unsafeCogShow = _unsafeCogShow
            end
        end
        y = y - h

        -- Window Border Style (+ directions submenu) | Border Size (+ color)
        local windowTexValues, windowTexOrder = EllesmereUI.GetBorderTextureDropdown()
        local windowBorderRow
        windowBorderRow, h = W:DualRow(parent, y,
            EllesmereUI.BlizzStyle.Gate("damagemeters", { type="dropdown", text="Border Style",
              values=windowTexValues, order=windowTexOrder,
              getValue=function() return Cfg("windowBorderTexture") or "solid" end,
              setValue=function(v)
                  ns.DMO_PickWindowBorderStyle(DB(), v)
                  -- force: the offset row below exists only for a textured style
                  ApplyWindowBrd(); EllesmereUI:RefreshPage(true)
              end }),
            EllesmereUI.BlizzStyle.Gate("damagemeters", EllesmereUI.BorderPxSliderCfg(ns.DMO_WindowBorderSizeSpec(DB, {
              text="Border Size", trackWidth=120,
              -- The border Gradient's swatch greys at size 0: refresh only on that edge.
              apply=(function()
                  local wasZero = (tonumber(Cfg("windowBorderSize")) or 0) <= 0
                  return function()
                      ApplyWindowBrd()
                      local zero = (tonumber(Cfg("windowBorderSize")) or 0) <= 0
                      if zero ~= wasZero then wasZero = zero; EllesmereUI:RefreshPage() end
                  end
              end)() }))))
        do
            local rgn = windowBorderRow._leftRegion
            -- The window's Corner Radius (windowCornerRadius, unset = square; 0
            -- clears the key): greyed while the drawn border does not round, or
            -- sits below the header bar (ns.DMO_WinRadiusBlock).
            local function WinRadiusBlock() return ns.DMO_WinRadiusBlock(DB()) end
            local winRadius = EllesmereUI.AuraRadiusRow(
                function() return Cfg("windowCornerRadius") or 0 end,
                function(v) ns.DMO_PickWindowRadius(DB(), v); ApplyWindowBrd() end,
                function() return WinRadiusBlock() ~= nil end)
            winRadius.disabledTooltip = WinRadiusBlock
            local directionBtn = EllesmereUI.BuildInlineCog(rgn, {
                title="Border Options",
                rows={
                    { type="toggle", label="Include Headerbar",
                      get=function() return Cfg("windowBorderIncludeHeader") ~= false end,
                      set=function(v) Set("windowBorderIncludeHeader", v); ApplyWindowBrd(); EllesmereUI:RefreshPage() end },
                    { type="toggle", label="Show Behind",
                      get=function() return Cfg("windowBorderBehind") or false end,
                      set=function(v) Set("windowBorderBehind", v); ApplyWindowBrd() end },
                    winRadius,
                },
                anchorTo = rgn._control,
            })
            if not EllesmereUI._prebuilding then
                if directionBtn then EllesmereUI.BlizzStyle.BlockInline("damagemeters", directionBtn, 0.15) end
            end
        end
        -- The window border's color: Custom Color, Class Colored or Accent Colored
        -- (windowBorderColorMode, unset = Custom; the alpha is always the Custom
        -- Color's), the selected swatch bright. Left of them the border's Gradient
        -- (the parent's gradient swatch): from the color as drawn (its Start) to
        -- its own color, through the border style's painter. While it is on the
        -- color swatches dim and a click on one turns it off. The search finds it
        -- under this row, so the list is built outside the prebuild guard.
        local function WinMode() return Cfg("windowBorderColorMode") end
        local function PlayerClassRGB()
            local cc = EllesmereUI._playerClass and EllesmereUI.GetClassColor(EllesmereUI._playerClass)
            if cc then return cc.r, cc.g, cc.b end
            return 1, 1, 1
        end
        local function WinColor()
            local c = Cfg("windowBorderColor") or {}
            local a = c.a or 1
            local mode = WinMode()
            if mode == "class" then
                local r, g, b = PlayerClassRGB()
                return r, g, b, a
            elseif mode == "accent" then
                local r, g, b = EllesmereUI.ResolveActiveAccent()
                return r, g, b, a
            end
            return c.r or 0, c.g or 0, c.b or 0, a
        end
        local function WinSetMode(mode)
            ns.DMO_SetWindowColorMode(DB(), mode)
            ApplyWindowBrd(); EllesmereUI:RefreshPage()
        end
        local function WindowGradientBlocked() return ns.DMO_WindowGradientBlocked(DB()) end
        local windowGradient = {
            tooltip = "Gradient", hasAlpha = false,
            disabled = function() return WindowGradientBlocked() ~= nil end,
            disabledTooltip = function() return (WindowGradientBlocked()) end,
            rawTooltip = function() local _, styled = WindowGradientBlocked(); return not styled end,
            requireState = "disabled",
            getValue = function()
                local c = Cfg("windowBorderGradientColor")
                if c then return c.r or 0.20, c.g or 0.20, c.b or 0.80, 1 end
                return 0.20, 0.20, 0.80, 1
            end,
            setValue = function(r, g, b)
                Set("windowBorderGradientColor", { r=r, g=g, b=b })
                ApplyWindowBrd()
            end,
            gradientPicker = EllesmereUI.GradientPickerKeys(DB, "windowBorderGradientEnabled", "windowBorderGradientDir", ApplyWindowBrd, {
                start = WinColor,
                setStart = function(r, g, b, a)
                    ns.DMO_SetWindowCustomColor(DB(), r, g, b, a)
                    ApplyWindowBrd()
                end,
                startHasAlpha = true,
                startNote = function()
                    local mode = WinMode()
                    if mode == "class" then return "Class Colored. Picking a color switches the border to Custom Color." end
                    if mode == "accent" then return "Accent Colored. Picking a color switches the border to Custom Color." end
                end,
                -- Start's chips: the row's Class Colored and Accent Colored swatches, in its order.
                startModes = {
                    { id = "class", label = "Class", follows = "Follows your class color",
                      on = function() return WinMode() == "class" end,
                      set = function() WinSetMode("class") end,
                      color = PlayerClassRGB },
                    { id = "accent", label = "Accent", follows = "Follows the accent color",
                      on = function() return WinMode() == "accent" end,
                      set = function() WinSetMode("accent") end,
                      color = function() return EllesmereUI.ResolveActiveAccent() end },
                },
                -- The Custom Color as stored (its swatch's color), also while on a mode.
                startCustom = function()
                    local c = Cfg("windowBorderColor") or {}
                    return c.r or 0, c.g or 0, c.b or 0, c.a or 1
                end,
                -- End's chips: the Gradient's end follows the same colors
                -- (windowBorderGradientEndMode, unset = the picked color).
                endModes = EllesmereUI.GradientEndModes(DB, "windowBorderGradientEndMode", ApplyWindowBrd,
                    { "class", "accent" }, nil, { class = "Follows your class color" }),
                snapshot = function()
                    return EllesmereUI.KeySnapshot(DB(), ApplyWindowBrd, "windowBorderGradientEnabled",
                        "windowBorderGradientDir", "windowBorderGradientColor", "windowBorderGradientEndMode",
                        "windowBorderColor", "windowBorderColorMode")
                end,
            }),
        }
        EllesmereUI.BuildInlineSwatches(windowBorderRow._rightRegion, {
            windowGradient,
            { tooltip = "Custom Color", hasAlpha = true,
              getValue = function()
                  local c = Cfg("windowBorderColor") or {}
                  return c.r or 0, c.g or 0, c.b or 0, c.a or 1
              end,
              setValue = function(r, g, b, a)
                  ns.DMO_SetWindowCustomColor(DB(), r, g, b, a)
                  ApplyWindowBrd()
              end,
              onClick = function(self)
                  if WinMode() then WinSetMode(nil); return end
                  if self._eabOrigClick then self._eabOrigClick(self) end
              end,
              refreshAlpha = function() return WinMode() and 0.3 or 1 end },
            { tooltip = "Class Colored", hasAlpha = false,
              getValue = PlayerClassRGB,
              setValue = function() end,
              onClick = function() WinSetMode("class") end,
              refreshAlpha = function() return WinMode() == "class" and 1 or 0.3 end },
            { tooltip = "Accent Colored", hasAlpha = false,
              getValue = function() return EllesmereUI.ResolveActiveAccent() end,
              setValue = function() end,
              onClick = function() WinSetMode("accent") end,
              refreshAlpha = function() return WinMode() == "accent" and 1 or 0.3 end },
        }, {
            -- A stock look draws its own frame art (the whole row hides there).
            disabled = function() return EllesmereUI.BlizzStyle.Get("damagemeters") and true or false end,
            disabledTooltip = function() return EllesmereUI.BlizzStyle.Label("damagemeters") end,
            requireState = "disabled",
        })
        y = y - h
        -- Width Offset | Height Offset: only while a textured style is selected
        -- (a solid border has no outward offsets). Built during prebuild too so
        -- the y advance is identical whenever it is present. The window's offsets
        -- ADD to the texture's own default (the renderer grows the border frame
        -- by them), so nil and 0 are the same: an addonKey with no registry row
        -- makes the row's default 0 and it stores every other value as picked.
        do
            local wTex = Cfg("windowBorderTexture") or "solid"
            if wTex ~= "" and wTex ~= "solid" then
                local ocfgL, ocfgR = EllesmereUI.BorderOffsetRowCfgs({
                    addonKey = "damagemeters_window",
                    getTex = function() return Cfg("windowBorderTexture") or "solid" end,
                    getStep = function() return tonumber(Cfg("windowBorderSize")) or 0 end,
                    getSizeKey = function() return nil end,
                    getPx = function() return Cfg("windowBorderSizePx") end,
                    getX = function() return Cfg("windowBorderOffsetX") end,
                    setX = function(v) Set("windowBorderOffsetX", v) end,
                    getY = function() return Cfg("windowBorderOffsetY") end,
                    setY = function(v) Set("windowBorderOffsetY", v) end,
                    apply = ApplyWindowBrd,
                })
                _, h = W:DualRow(parent, y,
                    EllesmereUI.BlizzStyle.Gate("damagemeters", ocfgL),
                    EllesmereUI.BlizzStyle.Gate("damagemeters", ocfgR))
                y = y - h
            end
        end

        -- Background Texture (or the WoW Forever border style) | Background Opacity.
        -- Refresh Rate and its "(seconds)"
        -- suffix moved up to the Visibility row. The Border Style is latched with
        -- the look (the windows are built with its insets), so picking another kind
        -- than the latched one asks for a reload; Slim Textured (Blizzard's live
        -- art) is the default and reads for an unset value, each pick is saved,
        -- and a kind this client has no art for draws Slim
        -- (EllesmereUI.ForeverBorderKind).
        local fvBorderCfg = EllesmereUI.BlizzStyle.Forever("damagemeters") and
            { type="dropdown", text="Border Style", undoDeep=true,
              tooltip="Applies after a UI reload.",
              values = { slim = "Slim", textured = "Slim Textured", heavy = "Heavy Bronze" },
              order  = { "slim", "textured", "heavy" },
              getValue = function()
                  local v = Cfg("foreverBorder")
                  return (v == "slim" or v == "heavy") and v or "textured"
              end,
              setValue = function(v)
                  Set("foreverBorder", v)
                  if EllesmereUI.ForeverBorderKind(v) == ns.DMFvKind() then return end
                  EllesmereUI:ShowConfirmPopup({
                      title       = "Reload Required",
                      message     = "Border Style changed. A UI reload is needed to apply it.",
                      confirmText = "Reload Now",
                      cancelText  = "Later",
                      reload      = true,
                  })
              end }
        local bgRow
        bgRow, h = W:DualRow(parent, y,
            fvBorderCfg or EllesmereUI.BlizzStyle.Gate("damagemeters", {
                type = "dropdown", text = "Background Texture", values = dmTexValues, order = dmTexOrder,
                getValue = function() return Cfg("bgTexture") or "none" end,
                setValue = function(v) Set("bgTexture", v); ns.ApplyBackground() end }),
            { type="slider", text="Background Opacity",
              min = 0, max = 1, step = 0.01,
              getValue = function() return Cfg("bgAlpha") or 0.75 end,
              setValue = function(v) Set("bgAlpha", v); if ns.ApplyBackground then ns.ApplyBackground() end end })
        -- Inline color swatch on Background Opacity
        do
            local rgn = bgRow._rightRegion
            local ctrl = rgn._control
            local bgSwatch, bgSwatchRefresh = EllesmereUI.BuildColorSwatch(
                rgn, bgRow:GetFrameLevel() + 3,
                function()
                    return (Cfg("bgR") or 0), (Cfg("bgG") or 0), (Cfg("bgB") or 0)
                end,
                function(r, g, b)
                    Set("bgR", r); Set("bgG", g); Set("bgB", b)
                    if ns.ApplyBackground then ns.ApplyBackground() end
                end,
                false, EllesmereUI.INLINE_SWATCH_SIZE)
            PP.Point(bgSwatch, "RIGHT", ctrl, "LEFT", -8, 0)
            EllesmereUI.RegisterWidgetRefresh(function() bgSwatchRefresh() end)
            if DMBlizzArt() then EllesmereUI.BlizzStyle.BlockInline("damagemeters", bgSwatch) end
        end
        y = y - h

        -- Always Show Player | Reset Data Keybind
        local rrRow
        rrRow, h = W:DualRow(parent, y,
            { type="toggle", text="Always Show Player",
              getValue = function() return Cfg("showPinnedSelf") ~= false end,
              setValue = function(v) Set("showPinnedSelf", v); Refresh() end },
            { type="label", text="Reset Data Keybind" })
        do
            EllesmereUI.BuildInlineCog(rrRow._leftRegion, {
                title = "Player Bar Settings", rows = {
                    { type = "toggle", label = "Show Player Marker",
                      tooltip = "Adds a white stripe to your own bar.",
                      get = function() return Cfg("showPlayerMarker") == true end,
                      set = function(v) Set("showPlayerMarker", v); Refresh() end },
                },
            })
        end
        -- "(seconds)" suffix for Refresh Rate, which lives in the Visibility row's right
        -- slot -- not this row.
        do
            local rgn = visRow._rightRegion
            local suffix = rgn:CreateFontString(nil, "OVERLAY")
            suffix:SetFont(EllesmereUI.EXPRESSWAY, 11, "")
            suffix:SetTextColor(1, 1, 1, 0.35)
            local rrLabel
            -- An idle pooled region keeps its last build's text: skip it.
            local regions = { rgn:GetRegions() }
            for i = 1, #regions do
                local reg = regions[i]
                if reg and reg.GetText and not PoolIsIdle(reg)
                    and EllesmereUI.EnKey(reg:GetText()) == "Refresh Rate" then
                    rrLabel = reg
                    break
                end
            end
            if rrLabel then
                suffix:SetPoint("LEFT", rrLabel, "RIGHT", 5, 0)
            else
                suffix:SetPoint("LEFT", rgn, "LEFT", 150, 0)
            end
            suffix:SetText(EllesmereUI.L("(seconds)"))
        end

        do
            local rgn = rrRow._rightRegion
            local kbBtn
            if not EllesmereUI._prebuilding then
                kbBtn = MakeKeybindButton(rgn, "resetDataKey")
            end

            -- Inline cog: hide reset button
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Reset Button",
                rows = {
                    { type = "toggle", label = "Hide Reset Button",
                      get = function() return Cfg("hideResetButton") == true end,
                      set = function(v) Set("hideResetButton", v); ApplyHdr() end },
                },
                anchorTo = kbBtn,
            })
        end
        y = y - h

        -- Test Bars: sample rows in every window until pressed again or combat
        -- starts; they stay after the options close. Not saved. The page refresh
        -- swaps the button text (_dmPreviewShown = the text last shown).
        _, h = W:DualRow(parent, y,
            { type="labeledButton", text="Test Bars",
              buttonText = function()
                  -- (the search prebuild's hidden copy is not the page shown)
                  if not EllesmereUI._prebuilding then ns._dmPreviewShown = ns._dmPreview == true end
                  return ns._dmPreview and "Hide Test Bars" or "Show Test Bars"
              end,
              tooltip = "Shows sample bars until combat starts.",
              onClick = function()
                  if ns.SetDMPreview then ns.SetDMPreview(not ns._dmPreview) end
                  EllesmereUI:RefreshPage()
              end },
            EllesmereUI.BlankRowCfg())
        y = y - h

        -- ── HEADER ──────────────────────────────────────────────────────
        _, h = W:SectionHeader(parent, "HEADER", y); y = y - h

        -- Row 1: Header Height | Opacity (+ inline bg color swatch)
        local hdrRow1
        hdrRow1, h = W:DualRow(parent, y,
            { type="slider", text="Header Height",
              min = 14, max = 40, step = 1,
              getValue = function() return Cfg("hdrHeight") or 22 end,
              setValue = function(v) Set("hdrHeight", v); ApplyHdr(); Refresh() end },
            { type="slider", text="Opacity",
              min = 0, max = 1, step = 0.01,
              getValue = function() return Cfg("hdrBgAlpha") or 1 end,
              setValue = function(v) Set("hdrBgAlpha", v); ApplyHdr() end })
        -- Inline color swatch on Opacity
        if not EllesmereUI._prebuilding then
            local rgn = hdrRow1._rightRegion
            local ctrl = rgn._control
            local hdrSwatch, hdrSwatchRefresh = EllesmereUI.BuildColorSwatch(
                rgn, hdrRow1:GetFrameLevel() + 3,
                function()
                    local c = Cfg("hdrBgColor")
                    if c then return c.r or 0x1B/255, c.g or 0x1B/255, c.b or 0x1B/255 end
                    return 0x1B/255, 0x1B/255, 0x1B/255
                end,
                function(r, g, b)
                    Set("hdrBgColor", { r = r, g = g, b = b })
                    ApplyHdr()
                end,
                false, EllesmereUI.INLINE_SWATCH_SIZE)
            PP.Point(hdrSwatch, "RIGHT", ctrl, "LEFT", -8, 0)
            EllesmereUI.RegisterWidgetRefresh(function() hdrSwatchRefresh() end)
            EllesmereUI.BlizzStyle.BlockInline("damagemeters", hdrSwatch)
        end
        y = y - h

        -- Row 2: Header Bottom Border (+ inline swatch) | Icon Size (+ inline dual swatches)
        local hdrBorderRow
        hdrBorderRow, h = W:DualRow(parent, y,
            -- Solid-only: a 0-4 px slider view over the same numeric key (no companion).
            EllesmereUI.BlizzStyle.Gate("damagemeters", { type="slider", text="Header Bottom Border",
              min=0, max=4, step=1,
              getValue=function() return tonumber(Cfg("hdrBottomBorderSize")) or 0 end,
              setValue=function(v) Set("hdrBottomBorderSize", tonumber(v) or 0); ApplyHdr() end }),
            { type="slider", text="Icon Size",
              min = 20, max = 30, step = 1,
              getValue = function() return Cfg("hdrIconSize") or 22 end,
              setValue = function(v) Set("hdrIconSize", v); ApplyHdr() end })
        if EllesmereUI.GetBorderCompanion(Cfg("windowBorderTexture"), "sepH") then
            EllesmereUI.BuildInlineCog(hdrBorderRow._leftRegion, EllesmereUI.BlizzStyle.Gate("damagemeters", {
                title = "Header Settings",
                rows = {
                    { type = "toggle", label = "Bottom Separator",
                      disabled = function() return Cfg("windowBorderIncludeHeader") == false or (Cfg("windowBorderSize") or 0) <= 0 end,
                      disabledTooltip = function()
                          if Cfg("windowBorderIncludeHeader") == false then return "Include Headerbar" end
                          return "Border Size"
                      end,
                      get = function() return Cfg("hdrBottomSeparator") == true end,
                      set = function(v) Set("hdrBottomSeparator", v); ApplyHdr() end },
                },
            }))
        end
        if not EllesmereUI._prebuilding then
            local rgn, ctrl = hdrBorderRow._leftRegion, hdrBorderRow._leftRegion._control
            local swatch, refreshSwatch = EllesmereUI.BuildColorSwatch(
                rgn, hdrBorderRow:GetFrameLevel() + 3,
                function()
                    local c = Cfg("hdrBottomBorderColor") or {}
                    return c.r or 0, c.g or 0, c.b or 0, c.a or 1
                end,
                function(r, g, b, a)
                    Set("hdrBottomBorderColor", { r=r, g=g, b=b, a=a or 1 })
                    ApplyHdr()
                end,
                true, EllesmereUI.INLINE_SWATCH_SIZE)
            PP.Point(swatch, "RIGHT", rgn._lastInline or ctrl, "LEFT", -8, 0)
            EllesmereUI.RegisterWidgetRefresh(refreshSwatch)
            EllesmereUI.BlizzStyle.BlockInline("damagemeters", swatch)
            rgn._lastInline = swatch
        end
        -- Inline dual swatches on Icon Size: right = Custom, left = Accent
        do
            local rgn = hdrBorderRow._rightRegion
            local ctrl = rgn._control

            -- Inline cog: icon visibility
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Icon Visibility",
                rows = {
                    { type = "toggle", label = "Mouseover Icons",
                      get = function() return Cfg("hdrMouseoverIcons") or false end,
                      set = function(v) Set("hdrMouseoverIcons", v); ApplyHdr() end },
                },
            })

            if not EllesmereUI._prebuilding then
                local customSwatch, updateCustom = EllesmereUI.BuildColorSwatch(
                    rgn, hdrBorderRow:GetFrameLevel() + 3,
                    function()
                        local c = Cfg("iconColor")
                        if c then return c.r or 1, c.g or 1, c.b or 1 end
                        return 1, 1, 1
                    end,
                    function(r, g, b)
                        Set("iconColorUseAccent", false)
                        Set("iconColor", { r = r, g = g, b = b })
                        if ns.ApplyIconColor then ns.ApplyIconColor() end
                        EllesmereUI:RefreshPage()
                    end,
                    false, EllesmereUI.INLINE_SWATCH_SIZE)
                PP.Point(customSwatch, "RIGHT", rgn._lastInline or ctrl, "LEFT", -8, 0)
                local origIconClick = customSwatch:GetScript("OnClick")
                customSwatch:SetScript("OnClick", function(self, ...)
                    if Cfg("iconColorUseAccent") then
                        Set("iconColorUseAccent", false)
                        if ns.ApplyIconColor then ns.ApplyIconColor() end
                        EllesmereUI:RefreshPage()
                        return
                    end
                    if origIconClick then origIconClick(self, ...) end
                end)
                customSwatch:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(customSwatch, "Custom Color")
                end)
                customSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

                local accentSwatch, updateAccent = EllesmereUI.BuildColorSwatch(
                    rgn, hdrBorderRow:GetFrameLevel() + 3,
                    function()
                        return EllesmereUI.ResolveActiveAccent()
                    end,
                    function()
                        Set("iconColorUseAccent", true)
                        if ns.ApplyIconColor then ns.ApplyIconColor() end
                        EllesmereUI:RefreshPage()
                    end,
                    false, EllesmereUI.INLINE_SWATCH_SIZE)
                PP.Point(accentSwatch, "RIGHT", customSwatch, "LEFT", -8, 0)
                accentSwatch:SetScript("OnClick", function()
                    Set("iconColorUseAccent", true)
                    if ns.ApplyIconColor then ns.ApplyIconColor() end
                    EllesmereUI:RefreshPage()
                end)
                accentSwatch:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(accentSwatch, "Accent Color")
                end)
                accentSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                rgn._lastInline = accentSwatch

                -- Classic WoW UI paints every header icon with vanilla art that
                -- carries its own colors, and WoW Forever tints the glyphs its
                -- own tan on their plates: both swatches inert. (Blizzard Style
                -- keeps the EUI glyphs, so the tint stays live there.)
                local stockIcons = EllesmereUI.BlizzStyle.Active("damagemeters") == "classic"
                    or EllesmereUI.BlizzStyle.Forever("damagemeters")
                local function refreshHdrIcon()
                    updateCustom(); updateAccent()
                    if stockIcons then
                        customSwatch:SetAlpha(0.3); accentSwatch:SetAlpha(0.3)
                        return
                    end
                    local useAccent = Cfg("iconColorUseAccent")
                    customSwatch:SetAlpha(useAccent and 0.3 or 1)
                    accentSwatch:SetAlpha(useAccent and 1 or 0.3)
                end
                EllesmereUI.RegisterWidgetRefresh(refreshHdrIcon)
                refreshHdrIcon()
                if stockIcons then
                    EllesmereUI.BlizzStyle.BlockInline("damagemeters", customSwatch)
                    EllesmereUI.BlizzStyle.BlockInline("damagemeters", accentSwatch)
                end
            end
        end
        y = y - h

        -- Row 3: Top Text Size (+ inline dual swatches)
        local hdrRow2
        hdrRow2, h = W:DualRow(parent, y,
            { type="slider", text="Text Size",
              min = 8, max = 18, step = 1,
              getValue = function() return Cfg("hdrFontSize") or 11 end,
              setValue = function(v) Set("hdrFontSize", v); ApplyHdr() end },
            { type="label", text="" })
        -- Inline dual swatches on Text Size: right = Custom, left = Accent
        do
            local rgn = hdrRow2._leftRegion
            local ctrl = rgn._control

            -- Inline cog: header text X/Y offset
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Title Position",
                rows = {
                    { type = "slider", label = "X Offset", min = -20, max = 20, step = 1,
                      get = function() return Cfg("hdrTextOffX") or 0 end,
                      set = function(v) Set("hdrTextOffX", v); ApplyHdr() end },
                    { type = "slider", label = "Y Offset", min = -20, max = 20, step = 1,
                      get = function() return Cfg("hdrTextOffY") or 0 end,
                      set = function(v) Set("hdrTextOffY", v); ApplyHdr() end },
                },
            })

            if not EllesmereUI._prebuilding then
                local customSwatch, updateCustom = EllesmereUI.BuildColorSwatch(
                    rgn, hdrRow2:GetFrameLevel() + 3,
                    function()
                        local c = Cfg("hdrTextColor")
                        if c then return c.r or 1, c.g or 1, c.b or 1 end
                        return 1, 1, 1
                    end,
                    function(r, g, b)
                        Set("hdrTextUseAccent", false)
                        Set("hdrTextColor", { r = r, g = g, b = b })
                        ApplyHdr(); EllesmereUI:RefreshPage()
                    end,
                    false, EllesmereUI.INLINE_SWATCH_SIZE)
                PP.Point(customSwatch, "RIGHT", rgn._lastInline or ctrl, "LEFT", -8, 0)
                local origHdrTextClick = customSwatch:GetScript("OnClick")
                customSwatch:SetScript("OnClick", function(self, ...)
                    if Cfg("hdrTextUseAccent") ~= false then
                        Set("hdrTextUseAccent", false)
                        ApplyHdr(); EllesmereUI:RefreshPage()
                        return
                    end
                    if origHdrTextClick then origHdrTextClick(self, ...) end
                end)
                customSwatch:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(customSwatch, "Custom Color")
                end)
                customSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

                local accentSwatch, updateAccent = EllesmereUI.BuildColorSwatch(
                    rgn, hdrRow2:GetFrameLevel() + 3,
                    function()
                        return EllesmereUI.ResolveActiveAccent()
                    end,
                    function()
                        Set("hdrTextUseAccent", true)
                        ApplyHdr(); EllesmereUI:RefreshPage()
                    end,
                    false, EllesmereUI.INLINE_SWATCH_SIZE)
                PP.Point(accentSwatch, "RIGHT", customSwatch, "LEFT", -8, 0)
                accentSwatch:SetScript("OnClick", function()
                    Set("hdrTextUseAccent", true)
                    ApplyHdr(); EllesmereUI:RefreshPage()
                end)
                accentSwatch:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(accentSwatch, "Accent Color")
                end)
                accentSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                rgn._lastInline = accentSwatch

                local function refreshHdrText()
                    updateCustom(); updateAccent()
                    local useAccent = Cfg("hdrTextUseAccent") ~= false
                    customSwatch:SetAlpha(useAccent and 0.3 or 1)
                    accentSwatch:SetAlpha(useAccent and 1 or 0.3)
                end
                EllesmereUI.RegisterWidgetRefresh(refreshHdrText)
                refreshHdrText()
            end
        end
        y = y - h

        -- ── BAR DESIGN ──────────────────────────────────────────────────
        _, h = W:SectionHeader(parent, "BARS", y); y = y - h

        -- Bar Texture | Bar Height
        _, h = W:DualRow(parent, y,
            DMBlizzGate({ type="dropdown", text="Bar Texture",
              values = dmTexValues, order = dmTexOrder,
              getValue = function() return Cfg("barTexture") or "none" end,
              setValue = function(v) ns.DMO_PickBarTexture(DB(), "barTexture", v); Refresh(); if ns.ApplySpellHistory then ns.ApplySpellHistory() end end }),
            { type="slider", text="Bar Height", min = 8, max = 40, step = 1,
              getValue = function() return Cfg("barHeight") or 18 end,
              setValue = function(v) Set("barHeight", v); Refresh() end })
        y = y - h

        -- Bar Color | Bar Fill Opacity
        _, h = W:DualRow(parent, y,
            { type="multiSwatch", text="Color",
              swatches = {
                  { tooltip = "Class Color",
                    hasAlpha = false,
                    getValue = function()
                        local cc = EllesmereUI._playerClass and EllesmereUI.GetClassColor(EllesmereUI._playerClass)
                        if cc then return cc.r, cc.g, cc.b end
                        return 0.96, 0.55, 0.73
                    end,
                    setValue = function() end,
                    onClick = function()
                        Set("showClassColor", true)
                        Refresh(); EllesmereUI:RefreshPage()
                    end,
                    refreshAlpha = function()
                        return Cfg("showClassColor") ~= false and 1 or 0.3
                    end },
                  { tooltip = "Custom Color",
                    hasAlpha = false,
                    getValue = function()
                        local c = Cfg("barColor")
                        if c then return c.r or 0.35, c.g or 0.55, c.b or 0.8 end
                        return 0.35, 0.55, 0.8
                    end,
                    setValue = function(r, g, b)
                        Set("barColor", { r = r, g = g, b = b })
                        Set("showClassColor", false); Set("barColorUseAccent", false)
                        Refresh(); EllesmereUI:RefreshPage()
                    end,
                    onClick = function(self)
                        if Cfg("showClassColor") ~= false or Cfg("barColorUseAccent") ~= false then
                            Set("showClassColor", false); Set("barColorUseAccent", false)
                            Refresh(); EllesmereUI:RefreshPage()
                            return
                        end
                        if self._eabOrigClick then self._eabOrigClick(self) end
                    end,
                    refreshAlpha = function()
                        if Cfg("showClassColor") ~= false then return 0.15 end
                        return Cfg("barColorUseAccent") ~= false and 0.3 or 1
                    end },
                  { tooltip = "Accent Color",
                    hasAlpha = false,
                    getValue = function()
                        return EllesmereUI.ResolveActiveAccent()
                    end,
                    setValue = function() end,
                    onClick = function()
                        Set("showClassColor", false); Set("barColorUseAccent", true)
                        Refresh(); EllesmereUI:RefreshPage()
                    end,
                    refreshAlpha = function()
                        if Cfg("showClassColor") ~= false then return 0.15 end
                        return Cfg("barColorUseAccent") ~= false and 1 or 0.3
                    end },
              } },
            { type="slider", text="Opacity",
              min = 0, max = 1, step = 0.01,
              getValue = function() return Cfg("barFillAlpha") or 1 end,
              setValue = function(v) Set("barFillAlpha", v); Refresh() end })
        y = y - h

        -- Bar Spacing | Icon Style
        local iconRow, h = W:DualRow(parent, y,
            { type="slider", pixel=true, text="Spacing", min = -1, max = 10, step = 1,
            getValue = function() return Cfg("barSpacing") or 2 end,
            setValue = function(v) Set("barSpacing", v); Refresh() end },
            { type="dropdown", text="Icon Style",
              values = _G._EDM_IconStyleValues or {},
              order  = _G._EDM_IconStyleOrder or {},
              getValue = function() return Cfg("iconStyle") or "spec" end,
              setValue = function(v) Set("iconStyle", v); ApplyIconBrd(); Refresh(); EllesmereUI:RefreshPage() end })
        y = y - h

        -- Icon crop and the optional seam use the existing Icon Style cog.
        do
            local rgn = iconRow._rightRegion
            local function ZoomKey()
                local style = Cfg("iconStyle") or "spec"
                return (style == "spec" or style == "blizzard") and "classIconZoom" or "spriteIconZoom"
            end
            local rows = {
                { type = "slider", label = "Zoom", min = 0, max = 0.20, step = 0.01,
                  get = function() local key = ZoomKey(); return Cfg(key) or (key == "classIconZoom" and 0.07 or 0) end,
                  set = function(v) Set(ZoomKey(), v); Refresh() end },
            }
            if EllesmereUI.GetBorderCompanion(Cfg("borderTexture"), "sepV") then
                rows[#rows + 1] = EllesmereUI.BlizzStyle.Gate("damagemeters", {
                    type = "toggle", label = "Separator",
                    disabled = function() return (Cfg("borderSize") or 0) <= 0 end,
                    disabledTooltip = "Border Size",
                    get = function() return Cfg("iconSeparator") == true end,
                    set = function(v) Set("iconSeparator", v); Refresh() end,
                })
            end
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Icon Settings", rows = rows, chain = false,
                disabled = function() return Cfg("iconStyle") == "none" end,
                disabledTooltip = "Icon Style",
            })
        end

        -- Border Style (+ cog) | Border Size (+ inline swatch)
        -- Shadow (Glow rendered behind) needs Show Behind support, which DM lacks,
        -- so it is excluded from the Damage Meters border-style dropdown.
        local texValues, texOrder = EllesmereUI.GetBorderTextureDropdown()
        texValues.shadow = nil
        for i = #texOrder, 1, -1 do
            if texOrder[i] == "shadow" then table.remove(texOrder, i) end
        end
        local bsRow
        bsRow, h = W:DualRow(parent, y,
            EllesmereUI.BlizzStyle.Gate("damagemeters", { type="dropdown", text="Border Style",
              values=texValues, order=texOrder,
              getValue=function() return Cfg("borderTexture") or "solid" end,
              setValue=function(v)
                  ns.DMO_PickRowBorderStyle(DB(), v)
                  -- force: the offset row below exists only for a textured style
                  ApplyBrd(); EllesmereUI:RefreshPage(true)
              -- keepRow: the cog on this slot is the only home of the Custom
              -- Icon Border toggle, which stays live under the style.
              end }, true),
            EllesmereUI.BlizzStyle.Gate("damagemeters", EllesmereUI.BorderPxSliderCfg(ns.DMO_RowBorderSizeSpec(DB, {
              text="Border Size", apply=ApplyBrd }))))
        y = y - h
        -- Width Offset | Height Offset: only while a textured style is selected
        -- (a solid border has no outward offsets). Built during prebuild too so
        -- the y advance is identical whenever it is present.
        do
            local bTex = Cfg("borderTexture") or "solid"
            if bTex ~= "" and bTex ~= "solid" then
                local ocfgL, ocfgR = EllesmereUI.BorderOffsetRowCfgs({
                    addonKey = "damagemeters",
                    getTex = function() return Cfg("borderTexture") or "solid" end,
                    getStep = function() return Cfg("borderSize") or 0 end,
                    getSizeKey = function() return Cfg("borderSize") or 0 end,
                    getPx = function() return Cfg("borderSizePx") end,
                    getX = function() return Cfg("borderTextureOffset") end,
                    setX = function(v) Set("borderTextureOffset", v) end,
                    getY = function() return Cfg("borderTextureOffsetY") end,
                    setY = function(v) Set("borderTextureOffsetY", v) end,
                    apply = ApplyBrd,
                })
                _, h = W:DualRow(parent, y,
                    EllesmereUI.BlizzStyle.Gate("damagemeters", ocfgL),
                    EllesmereUI.BlizzStyle.Gate("damagemeters", ocfgR))
                y = y - h
            end
        end
        -- Inline cog for border options (left region)
        do
            local rgn = bsRow._leftRegion
            -- The rows' Corner Radius (barCornerRadius, unset = square; 0 clears
            -- the key): greyed while the drawn border does not round (a style
            -- that does not, or Border Follows Bar) and while Bar Separators
            -- stand in for it (owner pick 2026-11-27: the rows stay square).
            local function RowRadiusBlock() return ns.DMO_RowRadiusBlock(DB()) end
            local rowRadius = EllesmereUI.AuraRadiusRow(
                function() return Cfg("barCornerRadius") or 0 end,
                function(v) ns.DMO_PickRowRadius(DB(), v); ApplyBrd() end,
                function() return RowRadiusBlock() ~= nil end)
            rowRadius.disabledTooltip = RowRadiusBlock
            rowRadius.requireState = function()
                if Cfg("borderFollowFill") or Cfg("barSeparators") then return "disabled" end
            end
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Border Options",
                rows = {
                    { type = "slider", label = "Shift X", min = -10, max = 10, step = 1,
                      get = function()
                          local v = Cfg("borderTextureShiftX")
                          if v then return v end
                          local tex = Cfg("borderTexture") or "solid"
                          local sz = Cfg("borderSize") or 1
                          local _, _, dsx = EllesmereUI.GetBorderDefaults("damagemeters", tex, sz)
                          return dsx
                      end,
                      set = function(v) Set("borderTextureShiftX", v == 0 and nil or v); ApplyBrd() end },
                    { type = "slider", label = "Shift Y", min = -10, max = 10, step = 1,
                      get = function()
                          local v = Cfg("borderTextureShiftY")
                          if v then return v end
                          local tex = Cfg("borderTexture") or "solid"
                          local sz = Cfg("borderSize") or 1
                          local _, _, _, dsy = EllesmereUI.GetBorderDefaults("damagemeters", tex, sz)
                          return dsy
                      end,
                      set = function(v) Set("borderTextureShiftY", v == 0 and nil or v); ApplyBrd() end },
                    { type = "toggle", label = "Custom Icon Border",
                      get = function() return Cfg("customIconBorder") or false end,
                      set = function(v)
                          Set("customIconBorder", v)
                          ApplyIconBrd()
                          -- force=true: the row is added/removed at build time,
                          -- so the fast refresh path is not enough
                          EllesmereUI:RefreshPage(true)
                      end },
                    { type = "toggle", label = "Border Follows Bar",
                      tooltip = "Border wraps only the filled part of each bar.",
                      get = function() return Cfg("borderFollowFill") or false end,
                      set = function(v)
                          Set("borderFollowFill", v)
                          ApplyBrd()
                          EllesmereUI:RefreshPage()
                      end },
                    EllesmereUI.BlizzStyle.Gate("damagemeters", {
                        type = "toggle", label = "Separators",
                        tooltip = "Replaces the bar border with a divider.",
                        -- Pixels and Pixels Textured only: no other style has divider art.
                        hidden = function() return not EllesmereUI.GetBorderCompanion(Cfg("borderTexture"), "sepH") end,
                        disabled = function() return Cfg("borderFollowFill") or (Cfg("borderSize") or 0) <= 0 end,
                        disabledTooltip = function() return Cfg("borderFollowFill") and "Border Follows Bar" or "Border Size" end,
                        requireState = function() return Cfg("borderFollowFill") and "disabled" or nil end,
                        get = function() return Cfg("barSeparators") == true end,
                        set = function(v) Set("barSeparators", v); ApplyBrd() end,
                    }),
                    { type = "toggle", label = "Include Icon in Bar Border",
                      disabled = function() return not Cfg("borderFollowFill") end,
                      get = function() return Cfg("borderFollowFillIcon") or false end,
                      set = function(v)
                          Set("borderFollowFillIcon", v)
                          ApplyBrd()
                      end },
                    EllesmereUI.BlizzStyle.Gate("damagemeters", rowRadius),
                },
                anchorTo = rgn._control,
            })
            -- Always visible: the popup hosts the Custom Icon Border toggle,
            -- which must stay reachable for the solid style too (the shift
            -- sliders are harmless no-ops for solid).
        end
        -- Inline color swatch on Border Size (right region)
        if not EllesmereUI._prebuilding then
            local rgn = bsRow._rightRegion
            local ctrl = rgn._control
            local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(
                rgn, bsRow:GetFrameLevel() + 3,
                function()
                    return Cfg("borderR") or 0, Cfg("borderG") or 0, Cfg("borderB") or 0, Cfg("borderA") or 1
                end,
                function(r, g, b, a)
                    ns.DMO_PickRowBorderColor(DB(), r, g, b, a)
                    ApplyBrd()
                end,
                true, EllesmereUI.INLINE_SWATCH_SIZE)
            PP.Point(swatch, "RIGHT", ctrl, "LEFT", -8, 0)
            EllesmereUI.RegisterWidgetRefresh(function() updateSwatch() end)
            EllesmereUI.BlizzStyle.BlockInline("damagemeters", swatch)
        end

        -- Icon Border row: shown only while "Custom Icon Border" is enabled
        -- (the toggle lives in the Border Style inline cog above). The whole
        -- block is skipped at build time; the toggle's set() rebuilds the page.
        if Cfg("customIconBorder") then
        local ibsRow
        ibsRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Icon Border Style",
            values=texValues, order=texOrder,
            getValue=function() return Cfg("iconBorderTexture") or "solid" end,
            setValue=function(v)
                Set("iconBorderTexture", v)
                Set("iconBorderTextureOffset", nil); Set("iconBorderTextureOffsetY", nil)
                Set("iconBorderTextureShiftX", nil); Set("iconBorderTextureShiftY", nil)
                local selC = EllesmereUI.GetBorderSelectColor(v)
                if selC then
                    -- The style's select color (Pixels grey).
                    Set("iconBorderR", selC.r); Set("iconBorderG", selC.g); Set("iconBorderB", selC.b); Set("iconBorderA", 1)
                elseif v ~= "solid" then
                    Set("iconBorderR", 1); Set("iconBorderG", 1); Set("iconBorderB", 1); Set("iconBorderA", 1)
                else
                    Set("iconBorderR", 0); Set("iconBorderG", 0); Set("iconBorderB", 0); Set("iconBorderA", 1)
                end
                local defSz = EllesmereUI.GetBorderDefaultSize("damagemeters_icon", v)
                if defSz then Set("iconBorderSize", defSz) end
                -- A style pick returns the surface to its legacy step; clear a set exact size (false travels, nil would not).
                if Cfg("iconBorderSizePx") then Set("iconBorderSizePx", false) end
                -- force: the offset row below exists only for a textured style
                ApplyIconBrd(); EllesmereUI:RefreshPage(true)
            end },
            EllesmereUI.BorderPxSliderCfg({ text="Icon Border Size",
            getStep=function() return Cfg("iconBorderSize") or 0 end,
            setStep=function(step) Set("iconBorderSize", step) end,
            getTex=function() return Cfg("iconBorderTexture") or "solid" end,
            getPx=function() return Cfg("iconBorderSizePx") end,
            setPx=function(v) Set("iconBorderSizePx", v) end,
            apply=ApplyIconBrd }))
        y = y - h
        -- Width Offset | Height Offset: only while a textured style is selected
        -- (a solid border has no outward offsets). Built during prebuild too so
        -- the y advance is identical whenever it is present.
        do
            local iTex = Cfg("iconBorderTexture") or "solid"
            if iTex ~= "" and iTex ~= "solid" then
                local ocfgL, ocfgR = EllesmereUI.BorderOffsetRowCfgs({
                    addonKey = "damagemeters_icon",
                    getTex = function() return Cfg("iconBorderTexture") or "solid" end,
                    getStep = function() return Cfg("iconBorderSize") or 0 end,
                    getSizeKey = function() return Cfg("iconBorderSize") or 0 end,
                    getPx = function() return Cfg("iconBorderSizePx") end,
                    getX = function() return Cfg("iconBorderTextureOffset") end,
                    setX = function(v) Set("iconBorderTextureOffset", v) end,
                    getY = function() return Cfg("iconBorderTextureOffsetY") end,
                    setY = function(v) Set("iconBorderTextureOffsetY", v) end,
                    apply = ApplyIconBrd,
                })
                _, h = W:DualRow(parent, y, ocfgL, ocfgR)
                y = y - h
            end
        end
        -- Inline cog for border options (left region)
        do
            local rgn = ibsRow._leftRegion
            local cogBtn = EllesmereUI.BuildInlineCog(rgn, {
                title = "Border Options",
                rows = {
                    { type = "slider", label = "Shift X", min = -10, max = 10, step = 1,
                      get = function()
                          local v = Cfg("iconBorderTextureShiftX")
                          if v then return v end
                          local tex = Cfg("iconBorderTexture") or "solid"
                          local sz = Cfg("iconBorderSize") or 1
                          local _, _, dsx = EllesmereUI.GetBorderDefaults("damagemeters_icon", tex, sz)
                          return dsx
                      end,
                      set = function(v) Set("iconBorderTextureShiftX", v == 0 and nil or v); ApplyIconBrd() end },
                    { type = "slider", label = "Shift Y", min = -10, max = 10, step = 1,
                      get = function()
                          local v = Cfg("iconBorderTextureShiftY")
                          if v then return v end
                          local tex = Cfg("iconBorderTexture") or "solid"
                          local sz = Cfg("iconBorderSize") or 1
                          local _, _, _, dsy = EllesmereUI.GetBorderDefaults("damagemeters_icon", tex, sz)
                          return dsy
                      end,
                      set = function(v) Set("iconBorderTextureShiftY", v == 0 and nil or v); ApplyIconBrd() end },
                },
                anchorTo = rgn._control,
            })
            if not EllesmereUI._prebuilding then
                local function UpdateCogVis()
                    local tex = Cfg("iconBorderTexture") or "solid"
                    if tex == "solid" then cogBtn:Hide() else cogBtn:Show() end
                end
                EllesmereUI.RegisterWidgetRefresh(UpdateCogVis)
                UpdateCogVis()
            end
        end
        -- Inline color swatch on Border Size (right region)
        if not EllesmereUI._prebuilding then
            local rgn = ibsRow._rightRegion
            local ctrl = rgn._control
            local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(
                rgn, ibsRow:GetFrameLevel() + 3,
                function()
                    return Cfg("iconBorderR") or 0, Cfg("iconBorderG") or 0, Cfg("iconBorderB") or 0, Cfg("iconBorderA") or 1
                end,
                function(r, g, b, a)
                    Set("iconBorderR", r); Set("iconBorderG", g); Set("iconBorderB", b); Set("iconBorderA", a)
                    ApplyIconBrd()
                end,
                true, EllesmereUI.INLINE_SWATCH_SIZE)
            PP.Point(swatch, "RIGHT", ctrl, "LEFT", -8, 0)
            EllesmereUI.RegisterWidgetRefresh(function() updateSwatch() end)
        end
        end -- if Cfg("customIconBorder")

        -- Show Breakdown on Hover (+ inline cog) | Background (opacity + swatch)
        local bdRow
        bdRow, h = W:DualRow(parent, y,
            { type="toggle", text="Show Breakdown on Hover",
              getValue = function() return Cfg("showHoverTooltip") ~= false end,
              setValue = function(v) Set("showHoverTooltip", v) end },
            DMBlizzGate({ type="slider", text="Background",
              min = 0, max = 1, step = 0.01,
              getValue = function() return Cfg("barBgAlpha") or 0 end,
              setValue = function(v) Set("barBgAlpha", v); if ns.ApplyBarBg then ns.ApplyBarBg() end end }))
        -- Inline custom + class color swatches on Background (right region).
        -- Custom paints a fixed track color; class tints each bar's track with
        -- that player's class color. Mirrors the Left/Right Text Size swatches.
        if not EllesmereUI._prebuilding then
            local rgn = bdRow._rightRegion
            local ctrl = rgn._control
            local barBgSwatch, barBgSwatchRefresh = EllesmereUI.BuildColorSwatch(
                rgn, bdRow:GetFrameLevel() + 3,
                function()
                    return (Cfg("barBgR") or 0), (Cfg("barBgG") or 0), (Cfg("barBgB") or 0)
                end,
                function(r, g, b)
                    Set("barBgUseClassColor", false)
                    Set("barBgR", r); Set("barBgG", g); Set("barBgB", b)
                    if ns.ApplyBarBg then ns.ApplyBarBg() end
                    EllesmereUI:RefreshPage()
                end,
                false, EllesmereUI.INLINE_SWATCH_SIZE)
            PP.Point(barBgSwatch, "RIGHT", ctrl, "LEFT", -8, 0)
            local origClick = barBgSwatch:GetScript("OnClick")
            barBgSwatch:SetScript("OnClick", function(self, ...)
                if Cfg("barBgUseClassColor") then
                    Set("barBgUseClassColor", false)
                    if ns.ApplyBarBg then ns.ApplyBarBg() end
                    EllesmereUI:RefreshPage()
                    return
                end
                if origClick then origClick(self, ...) end
            end)
            barBgSwatch:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(barBgSwatch, "Custom Color")
            end)
            barBgSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

            local barBgClassSwatch, barBgClassRefresh = EllesmereUI.BuildColorSwatch(
                rgn, bdRow:GetFrameLevel() + 3,
                function()
                    local clr = EllesmereUI._playerClass and EllesmereUI.GetClassColor(EllesmereUI._playerClass)
                    if clr then return clr.r, clr.g, clr.b end
                    return 1, 1, 1
                end,
                function()
                    Set("barBgUseClassColor", true)
                    if ns.ApplyBarBg then ns.ApplyBarBg() end
                    EllesmereUI:RefreshPage()
                end,
                false, EllesmereUI.INLINE_SWATCH_SIZE)
            PP.Point(barBgClassSwatch, "RIGHT", barBgSwatch, "LEFT", -8, 0)
            barBgClassSwatch:SetScript("OnClick", function()
                Set("barBgUseClassColor", true)
                if ns.ApplyBarBg then ns.ApplyBarBg() end
                EllesmereUI:RefreshPage()
            end)
            barBgClassSwatch:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(barBgClassSwatch, "Class Color")
            end)
            barBgClassSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

            local function refreshBarBg()
                barBgSwatchRefresh(); barBgClassRefresh()
                -- Blizzard Style rows use the stock shadow track: both swatches inert.
                if DMBlizzArt() then
                    barBgSwatch:SetAlpha(0.3); barBgClassSwatch:SetAlpha(0.3)
                    return
                end
                local useClass = Cfg("barBgUseClassColor")
                barBgSwatch:SetAlpha(useClass and 0.3 or 1)
                barBgClassSwatch:SetAlpha(useClass and 1 or 0.3)
            end
            EllesmereUI.RegisterWidgetRefresh(refreshBarBg)
            refreshBarBg()
            if DMBlizzArt() then
                EllesmereUI.BlizzStyle.BlockInline("damagemeters", barBgSwatch)
                EllesmereUI.BlizzStyle.BlockInline("damagemeters", barBgClassSwatch)
            end
        end
        do
            local rgn = bdRow._leftRegion
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Breakdown Settings",
                rows = {
                    { type = "dropdown", label = "Bar Texture",
                      values = matchTexValues, order = matchTexOrder,
                      get = function() return Cfg("breakdownBarTexture") or "match" end,
                      set = function(v) ns.DMO_PickBarTexture(DB(), "breakdownBarTexture", v); Refresh() end },
                    { type = "slider", label = "Scale", min = 80, max = 150, step = 1,
                      get = function() return (Cfg("hoverTooltipScale") or 100) end,
                      set = function(v) Set("hoverTooltipScale", v) end },
                    { type = "dropdown", label = "Anchor",
                      values = { row = "Above Hovered Row", center = "Center of Screen",
                                 left = "Left of Window", right = "Right of Window" },
                      order = { "row", "center", "left", "right" },
                      get = function() return Cfg("breakdownAnchorPoint") or "row" end,
                      set = function(v) Set("breakdownAnchorPoint", v) end },
                    { type = "toggle", label = "Show More Spells",
                      tooltip = "Shows 15 entries instead of 8.",
                      get = function() return Cfg("showAllBreakdownSpells") ~= false end,
                      set = function(v) Set("showAllBreakdownSpells", v) end },
                },
                anchorTo = rgn._control,
            })
        end
        y = y - h

        -- ── BAR TEXT ────────────────────────────────────────────────────
        _, h = W:SectionHeader(parent, "BAR TEXT", y); y = y - h

        -- Number Format | Hide Rank Numbers
        local hnRow
        hnRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Number Format",
              values = { [0] = "DPS", [1] = "Damage", [2] = "Damage (DPS)", [3] = "Damage | DPS" },
              order = { 0, 1, 2, 3 },
              getValue = function() return Cfg("numberFormat") or 2 end,
              setValue = function(v) Set("numberFormat", v); Refresh() end },
            { type="toggle", text="Hide Rank Numbers",
              getValue = function() return Cfg("hideNumbers") or false end,
              setValue = function(v) Set("hideNumbers", v); Refresh() end })
        do
            local rgn = hnRow._rightRegion
            local suffix = rgn:CreateFontString(nil, "OVERLAY")
            suffix:SetFont(EllesmereUI.EXPRESSWAY, 11, "")
            suffix:SetTextColor(1, 1, 1, 0.35)
            local hnLabel
            -- An idle pooled region keeps its last build's text: skip it.
            local regions = { rgn:GetRegions() }
            for i = 1, #regions do
                local reg = regions[i]
                if reg and reg.GetText and not PoolIsIdle(reg)
                    and EllesmereUI.EnKey(reg:GetText()) == "Hide Rank Numbers" then
                    hnLabel = reg
                    break
                end
            end
            if hnLabel then
                suffix:SetPoint("LEFT", hnLabel, "RIGHT", 5, 0)
            else
                suffix:SetPoint("LEFT", rgn, "LEFT", 150, 0)
            end
            suffix:SetText("(1, 2, 3)")
        end
        y = y - h

        -- Left Text Size (+ inline custom/class swatches) | Right Text Size (+ inline custom/class swatches)
        local btRow
        btRow, h = W:DualRow(parent, y,
            { type="slider", text="Left Text Size", min = 8, max = 18, step = 1, trackWidth = 120,
              getValue = function() return Cfg("leftFontSize") or Cfg("fontSize") or 11 end,
              setValue = function(v) Set("leftFontSize", v); Refresh() end },
            { type="slider", text="Right Text Size", min = 8, max = 18, step = 1, trackWidth = 120,
              getValue = function() return Cfg("rightFontSize") or Cfg("fontSize") or 11 end,
              setValue = function(v) Set("rightFontSize", v); Refresh() end })
        -- Left text inline swatches
        do
            local rgn = btRow._leftRegion
            local ctrl = rgn._control

            -- Inline cog: left text X/Y offsets (live via ns.ApplyBarTextOffsets),
            -- headed by the Name Format (players' names; in combat other players'
            -- names are secret and show whole).
            local leftRows = {
                { type = "slider", label = "X Offset", min = -20, max = 20, step = 1,
                  get = function() return Cfg("leftTextOffsetX") or 0 end,
                  set = function(v)
                      Set("leftTextOffsetX", v)
                      if ns.ApplyBarTextOffsets then ns.ApplyBarTextOffsets() end
                  end },
                { type = "slider", label = "Y Offset", min = -20, max = 20, step = 1,
                  get = function() return Cfg("leftTextOffsetY") or 0 end,
                  set = function(v)
                      Set("leftTextOffsetY", v)
                      if ns.ApplyBarTextOffsets then ns.ApplyBarTextOffsets() end
                  end },
            }
            local nameFormat = EllesmereUI.NameFormatCogRow(
                function() return Cfg("nameFormat") end,
                function(v)
                    Set("nameFormat", v)
                    ns.RefreshNames()
                end)
            nameFormat.tooltip = "Other players' names show in full during combat."
            table.insert(leftRows, 1, nameFormat)
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Left Text",
                rows = leftRows,
            })

            if not EllesmereUI._prebuilding then
                local customSwatch, updateCustom = EllesmereUI.BuildColorSwatch(
                    rgn, btRow:GetFrameLevel() + 3,
                    function()
                        local c = Cfg("leftTextColor")
                        if c then return c.r or 1, c.g or 1, c.b or 1 end
                        return 1, 1, 1
                    end,
                    function(r, g, b)
                        Set("leftTextUseClassColor", false)
                        Set("leftTextColor", { r = r, g = g, b = b })
                        Refresh(); EllesmereUI:RefreshPage()
                    end,
                    false, EllesmereUI.INLINE_SWATCH_SIZE)
                PP.Point(customSwatch, "RIGHT", rgn._lastInline or ctrl, "LEFT", -8, 0)
                local origClick = customSwatch:GetScript("OnClick")
                customSwatch:SetScript("OnClick", function(self, ...)
                    if Cfg("leftTextUseClassColor") then
                        Set("leftTextUseClassColor", false)
                        Refresh(); EllesmereUI:RefreshPage()
                        return
                    end
                    if origClick then origClick(self, ...) end
                end)
                customSwatch:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(customSwatch, "Custom Color")
                end)
                customSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

                local classSwatch, updateClass = EllesmereUI.BuildColorSwatch(
                    rgn, btRow:GetFrameLevel() + 3,
                    function()
                        local clr = EllesmereUI._playerClass and EllesmereUI.GetClassColor(EllesmereUI._playerClass)
                        if clr then return clr.r, clr.g, clr.b end
                        return 1, 1, 1
                    end,
                    function()
                        Set("leftTextUseClassColor", true)
                        Refresh(); EllesmereUI:RefreshPage()
                    end,
                    false, EllesmereUI.INLINE_SWATCH_SIZE)
                PP.Point(classSwatch, "RIGHT", customSwatch, "LEFT", -8, 0)
                classSwatch:SetScript("OnClick", function()
                    Set("leftTextUseClassColor", true)
                    Refresh(); EllesmereUI:RefreshPage()
                end)
                classSwatch:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(classSwatch, "Class Color")
                end)
                classSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                rgn._lastInline = classSwatch

                local function refreshLeft()
                    updateCustom(); updateClass()
                    local useClass = Cfg("leftTextUseClassColor")
                    customSwatch:SetAlpha(useClass and 0.3 or 1)
                    classSwatch:SetAlpha(useClass and 1 or 0.3)
                end
                EllesmereUI.RegisterWidgetRefresh(refreshLeft)
                refreshLeft()
            end
        end
        -- Right text inline swatches
        do
            local rgn = btRow._rightRegion
            local ctrl = rgn._control

            -- Inline cog: right text X/Y offsets (live via ns.ApplyBarTextOffsets)
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Right Text",
                rows = {
                    { type = "slider", label = "X Offset", min = -20, max = 20, step = 1,
                      get = function() return Cfg("rightTextOffsetX") or 0 end,
                      set = function(v)
                          Set("rightTextOffsetX", v)
                          if ns.ApplyBarTextOffsets then ns.ApplyBarTextOffsets() end
                      end },
                    { type = "slider", label = "Y Offset", min = -20, max = 20, step = 1,
                      get = function() return Cfg("rightTextOffsetY") or 0 end,
                      set = function(v)
                          Set("rightTextOffsetY", v)
                          if ns.ApplyBarTextOffsets then ns.ApplyBarTextOffsets() end
                      end },
                },
            })

            if not EllesmereUI._prebuilding then
                local customSwatch, updateCustom = EllesmereUI.BuildColorSwatch(
                    rgn, btRow:GetFrameLevel() + 3,
                    function()
                        local c = Cfg("rightTextColor")
                        if c then return c.r or 1, c.g or 1, c.b or 1 end
                        return 1, 1, 1
                    end,
                    function(r, g, b)
                        Set("rightTextUseClassColor", false)
                        Set("rightTextUseThreatGradient", false)
                        Set("rightTextColor", { r = r, g = g, b = b })
                        Refresh(); EllesmereUI:RefreshPage()
                    end,
                    false, EllesmereUI.INLINE_SWATCH_SIZE)
                PP.Point(customSwatch, "RIGHT", rgn._lastInline or ctrl, "LEFT", -8, 0)
                local origClick = customSwatch:GetScript("OnClick")
                customSwatch:SetScript("OnClick", function(self, ...)
                    if Cfg("rightTextUseClassColor") or Cfg("rightTextUseThreatGradient") then
                        Set("rightTextUseClassColor", false)
                        Set("rightTextUseThreatGradient", false)
                        Refresh(); EllesmereUI:RefreshPage()
                        return
                    end
                    if origClick then origClick(self, ...) end
                end)
                customSwatch:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(customSwatch, "Custom Color")
                end)
                customSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

                local classSwatch, updateClass = EllesmereUI.BuildColorSwatch(
                    rgn, btRow:GetFrameLevel() + 3,
                    function()
                        local clr = EllesmereUI._playerClass and EllesmereUI.GetClassColor(EllesmereUI._playerClass)
                        if clr then return clr.r, clr.g, clr.b end
                        return 1, 1, 1
                    end,
                    function()
                        Set("rightTextUseClassColor", true)
                        Set("rightTextUseThreatGradient", false)
                        Refresh(); EllesmereUI:RefreshPage()
                    end,
                    false, EllesmereUI.INLINE_SWATCH_SIZE)
                PP.Point(classSwatch, "RIGHT", customSwatch, "LEFT", -8, 0)
                classSwatch:SetScript("OnClick", function()
                    Set("rightTextUseClassColor", true)
                    Set("rightTextUseThreatGradient", false)
                    Refresh(); EllesmereUI:RefreshPage()
                end)
                classSwatch:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(classSwatch, "Class Color")
                end)
                classSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

                local function refreshRight()
                    updateCustom(); updateClass()
                    local useClass = Cfg("rightTextUseClassColor")
                    local gradient = Cfg("rightTextUseThreatGradient")
                    customSwatch:SetAlpha((useClass or gradient) and 0.3 or 1)
                    classSwatch:SetAlpha((useClass and not gradient) and 1 or 0.3)
                end
                EllesmereUI.RegisterWidgetRefresh(refreshRight)
                refreshRight()

                -- Value gradient: a swatch showing its color scale, toggled by a click.
                rgn._lastInline = classSwatch
                EllesmereUI.BuildInlineSwatches(rgn, {
                    { tooltip = "Colors each value on a green to red scale.",
                      gradient = { { 0, 1, 0 }, { 1, 1, 0 }, { 1, 0, 0 } },
                      getValue = function() return 1, 1, 1 end, setValue = function() end,
                      refreshAlpha = function() return Cfg("rightTextUseThreatGradient") and 1 or 0.3 end,
                      onClick = function()
                          Set("rightTextUseThreatGradient", not Cfg("rightTextUseThreatGradient"))
                          Refresh(); EllesmereUI:RefreshPage()
                      end },
                })
            end
        end
        y = y - h

        -- Force English Number Units (K/M/B) | (spacer)
        -- Only where the effective locale actually has its own abbreviation
        -- algorithm (currently the CJK wan/yi grouping tables in
        -- EllesmereUI_NumberFormat.lua): every other locale already gets
        -- K/M/B and the toggle would be a no-op, so the row is skipped for them.
        if EllesmereUI.LocaleHasNumberAbbreviation() then
            _, h = W:DualRow(parent, y,
                { type="toggle", text="Force English Units (K/M/B)",
                  getValue = function() return Cfg("forceEnglishUnits") or false end,
                  setValue = function(v)
                      Set("forceEnglishUnits", v)
                      if ns.RebuildNumberFormat then ns.RebuildNumberFormat() end
                      Refresh()
                  end },
                { type="spacer" })
            y = y - h
        end

        -- ── STANDALONE COMBAT TIMER ──────────────────────────────────
        hdr, h = W:SectionHeader(parent, "STANDALONE COMBAT TIMER", y); y = y - h
        EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EDM_CombatTimer",
            disabled = function() return not Cfg("standaloneTimer") end,
            disabledTooltip = "Standalone Combat Timer" })

        local function ApplySAT() if ns.ApplySATimer then ns.ApplySATimer() end end

        -- Standalone Combat Timer (with inline cog) | Timer Text Color
        local satRow
        satRow, h = W:DualRow(parent, y,
            { type="toggle", text="Standalone Combat Timer",
              getValue = function() return Cfg("standaloneTimer") or false end,
              setValue = EllesmereUI.SectionToggleSetValue(function(v)
                  Set("standaloneTimer", v); ApplySAT()
                  -- Timer unlock element rides this toggle: (un)register live
                  if ns.RegisterDMUnlock then ns.RegisterDMUnlock() end
                  if v and ns.ShowSATimerPreview then ns.ShowSATimerPreview()
                  elseif not v and ns.HideSATimerPreview then ns.HideSATimerPreview() end
              end) },
            { type="multiSwatch", text="Timer Text Color",
              disabled = function() return not Cfg("standaloneTimer") end,
              disabledTooltip = "Standalone Combat Timer",
              swatches = {
                  { tooltip = "Custom Color",
                    hasAlpha = false,
                    getValue = function()
                        local c = Cfg("standaloneTimerColor")
                        if c then return c.r or 1, c.g or 1, c.b or 1 end
                        return 1, 1, 1
                    end,
                    setValue = function(r, g, b)
                        Set("standaloneTimerColor", { r = r, g = g, b = b })
                        ApplySAT()
                    end,
                    onClick = function(self)
                        if Cfg("standaloneTimerUseAccent") then
                            Set("standaloneTimerUseAccent", false)
                            ApplySAT(); EllesmereUI:RefreshPage()
                            return
                        end
                        if self._eabOrigClick then self._eabOrigClick(self) end
                    end,
                    refreshAlpha = function()
                        if not Cfg("standaloneTimer") then return 0.15 end
                        return Cfg("standaloneTimerUseAccent") and 0.3 or 1
                    end },
                  { tooltip = "Accent Color",
                    hasAlpha = false,
                    getValue = function()
                        return EllesmereUI.ResolveActiveAccent()
                    end,
                    setValue = function() end,
                    onClick = function()
                        Set("standaloneTimerUseAccent", true)
                        ApplySAT(); EllesmereUI:RefreshPage()
                    end,
                    refreshAlpha = function()
                        if not Cfg("standaloneTimer") then return 0.15 end
                        return Cfg("standaloneTimerUseAccent") and 1 or 0.3
                    end },
              } })
        -- Inline cog: focused visual controls for the standalone timer.
        do
            local rgn = satRow._leftRegion
            local satFontValues, satFontOrder = EllesmereUI.BuildFontDropdownData()
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Standalone Timer Settings",
                minWidth = 300,
                rows = {
                    { type = "dropdown", label = "Font",
                      values = satFontValues,
                      order = satFontOrder,
                      get = function() return Cfg("standaloneTimerFont") or "__global" end,
                      set = function(v) Set("standaloneTimerFont", v); ApplySAT() end },
                    { type = "slider", label = "Font Size", min = 10, max = 40, step = 1,
                      get = function() return Cfg("standaloneTimerSize") or 26 end,
                      set = function(v) Set("standaloneTimerSize", v); ApplySAT() end },
                    { type = "dropdown", label = "Font Outline",
                      values = { INHERIT = "Default", NONE = "None", OUTLINE = "Thin", THICKOUTLINE = "Thick" },
                      order = { "INHERIT", "NONE", "OUTLINE", "THICKOUTLINE" },
                      get = function() return Cfg("standaloneTimerOutline") or "INHERIT" end,
                      set = function(v) Set("standaloneTimerOutline", v); ApplySAT() end },
                    { type = "dropdown", label = "Alignment",
                      values = { LEFT = "Left", CENTER = "Center", RIGHT = "Right" },
                      order = { "LEFT", "CENTER", "RIGHT" },
                      get = function()
                          local alignment = Cfg("standaloneTimerTextAlign")
                          if alignment then return alignment end
                          local anchor = Cfg("standaloneTimerAnchor") or "free"
                          if anchor == "free" then
                              return Cfg("standaloneTimerAlignLeft") and "LEFT" or "RIGHT"
                          end
                          return (anchor == "topleft" or anchor == "bottomleft") and "LEFT" or "RIGHT"
                      end,
                      set = function(v) Set("standaloneTimerTextAlign", v); ApplySAT() end },
                    { type = "toggle", label = "Show Decimal",
                      get = function() return Cfg("standaloneTimerDecimal") or false end,
                      set = function(v) Set("standaloneTimerDecimal", v); ApplySAT() end },
                    { type = "slider", label = "Frame Width", min = 40, max = 200, step = 1,
                      get = function() return Cfg("standaloneTimerWidth") or 70 end,
                      set = function(v) Set("standaloneTimerWidth", v); ApplySAT() end },
                    { type = "slider", label = "Frame Height", min = 20, max = 80, step = 1,
                      get = function() return Cfg("standaloneTimerHeight") or 32 end,
                      set = function(v) Set("standaloneTimerHeight", v); ApplySAT() end },
                    { type = "colorpicker", label = "Background Color", hasAlpha = true,
                      get = function()
                          local c = Cfg("standaloneTimerBackgroundColor") or { r = 0, g = 0, b = 0, a = 0 }
                          return c.r, c.g, c.b, c.a
                      end,
                      set = function(r, g, b, a)
                          Set("standaloneTimerBackgroundColor", { r = r, g = g, b = b, a = a }); ApplySAT()
                      end },
                    { type = "colorpicker", label = "Border Color", hasAlpha = true,
                      get = function()
                          local c = Cfg("standaloneTimerBorderColor") or { r = 0, g = 0, b = 0, a = 1 }
                          return c.r, c.g, c.b, c.a
                      end,
                      set = function(r, g, b, a)
                          Set("standaloneTimerBorderColor", { r = r, g = g, b = b, a = a }); ApplySAT()
                      end },
                    { type = "slider", label = "Border Size", min = 0, max = 4, step = 1,
                      get = function() return Cfg("standaloneTimerBorderSize") or 0 end,
                      set = function(v) Set("standaloneTimerBorderSize", v); ApplySAT() end },
                    { type = "dropdown", label = "Frame Strata",
                      values = EllesmereUI.FRAME_STRATA_LABELS,
                      order = EllesmereUI.FRAME_STRATA_ORDER_BASE,
                      get = function() return Cfg("standaloneTimerStrata") or "HIGH" end,
                      set = function(v) Set("standaloneTimerStrata", v); ApplySAT() end },
                },
            })
        end
        y = y - h

        -- Dependent rows: hidden entirely while the timer is disabled
        -- (SectionToggleSetValue on the master rebuilds the page).
        if Cfg("standaloneTimer") then
            -- Show Out of Combat (with inline cog) | Anchor to Windows
            local oocRow
            oocRow, h = W:DualRow(parent, y,
                { type="toggle", text="Show Out of Combat",
                  tooltip = "Shows the last fight's duration out of combat.",
                  getValue = function() return Cfg("standaloneTimerShowOOC") or false end,
                  setValue = function(v)
                      Set("standaloneTimerShowOOC", v); ApplySAT()
                      -- Turning it OFF mid-session: resume the preview (it was
                      -- skipped at panel-open while Show OOC covered the display)
                      if not v and ns.ShowSATimerPreview then ns.ShowSATimerPreview() end
                  end },
                { type="dropdown", text="Anchor to Windows",
                  values = { free = "Free Move", topleft = "Top Left", topright = "Top Right",
                             bottomleft = "Bottom Left", bottomright = "Bottom Right" },
                  order = { "free", "topleft", "topright", "bottomleft", "bottomright" },
                  getValue = function() return Cfg("standaloneTimerAnchor") or "free" end,
                  setValue = function(v) Set("standaloneTimerAnchor", v); ApplySAT() end })
            -- Inline cog on Show Out of Combat for the desaturation option
            do
                local rgn = oocRow._leftRegion
                EllesmereUI.BuildInlineCog(rgn, {
                    title = "Out of Combat Settings",
                    rows = {
                        { type = "toggle", label = "Desaturate Out of Combat",
                          disabled = function() return not Cfg("standaloneTimerShowOOC") end,
                          disabledTooltip = "Show Out of Combat",
                          get = function() return Cfg("standaloneTimerDesatOOC") or false end,
                          set = function(v) Set("standaloneTimerDesatOOC", v); ApplySAT() end },
                    },
                })
            end
            y = y - h

            -- "Hold Shift+Click..." label | Lock Position & Disable Click
            _, h = W:DualRow(parent, y,
                { type="label", text="Hold Shift+Click to Freely Move Standalone Timer" },
                { type="toggle", text="Lock Position & Disable Click",
                  getValue = function() return Cfg("standaloneTimerLocked") or false end,
                  setValue = function(v) Set("standaloneTimerLocked", v); ApplySAT() end })
            y = y - h
        end

        -- ── EXTRAS ───────────────────────────────────────────────────
        _, h = W:SectionHeader(parent, "EXTRAS", y); y = y - h

        -- Show Spell Tooltips | Show/Hide Windows Keybind (+ inline cog: what the keybind covers)
        local extrasRow
        extrasRow, h = W:DualRow(parent, y,
            { type="toggle", text="Show Spell Tooltips on Hover",
              getValue = function() return Cfg("showSpellTooltips") ~= false end,
              setValue = function(v) Set("showSpellTooltips", v) end },
            { type="label", text="Show/Hide Windows Keybind" })

        do
            local rgn = extrasRow._rightRegion
            local kbBtn
            if not EllesmereUI._prebuilding then
                kbBtn = MakeKeybindButton(rgn, "toggleWindowsKey",
                    "Hides or shows all meter windows. Not saved across reloads.")
            end

            -- Inline cog: which extra elements the keybind covers
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Keybind Scope",
                rows = {
                    { type = "toggle", label = "Include Combat Timer",
                      get = function() return Cfg("toggleIncludeTimer") == true end,
                      set = function(v)
                          Set("toggleIncludeTimer", v)
                          if ns.ApplyDMToggleState then ns.ApplyDMToggleState() end
                      end },
                    { type = "toggle", label = "Include Spell History",
                      get = function() return Cfg("toggleIncludeSpellHistory") == true end,
                      set = function(v)
                          Set("toggleIncludeSpellHistory", v)
                          -- Forced: turning the option off has to reach Spell History
                          -- too, and by then the flag no longer asks for it
                          if ns.ApplyDMToggleState then ns.ApplyDMToggleState(true) end
                      end },
                },
                anchorTo = kbBtn,
            })
        end
        y = y - h

        return math.abs(y)
    end

    ---------------------------------------------------------------------------
    --  Spell History options page
    ---------------------------------------------------------------------------
    local PAGE_SH = "Spell History"

    local function SHDB()
        local d = DB()
        if not d.spellHistory then d.spellHistory = {} end
        return d.spellHistory
    end

    local shGrowValues = {
        LEFT  = "Left",
        RIGHT = "Right",
        UP    = "Up",
        DOWN  = "Down",
    }
    local shGrowOrder = { "LEFT", "RIGHT", "UP", "DOWN" }

    local function RefreshSH()
        if ns.ApplySpellHistory then ns.ApplySpellHistory() end
    end

    local function BuildSpellHistoryPage(pageName, parent, yOffset)
        local W = EllesmereUI.Widgets
        local PP = EllesmereUI.PanelPP
        local y = yOffset
        local _, h, hdr

        parent._showRowDivider = true

        local iconOff = function() return not SHDB().iconEnabled end
        local barOff = function() return not SHDB().barEnabled end

        -- =====================================================================
        --  ICON HISTORY
        -- =====================================================================
        hdr, h = W:SectionHeader(parent, "ICON HISTORY", y);  y = y - h
        EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EDM_IconHistory", disabled = iconOff, disabledTooltip = "Icon History" })

        -- Row 1: Enable Icon History | "Hold Shift+Click..." label
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Enable Icon History",
              tooltip = "Shows a strip of recently cast spell icons.",
              getValue = function() return SHDB().iconEnabled end,
              setValue = function(v)
                  SHDB().iconEnabled = v; RefreshSH()
                  if ns.RegisterDMUnlock then ns.RegisterDMUnlock() end
                  EllesmereUI:RefreshPage()
              end },
            { type = "label", text = "Hold Shift+Click to Freely Move Icons" }
        );  y = y - h

        -- Row 2: Grow Direction | Visibility Options
        local SH_ICON_VIS_ITEMS = {
            { key = "iconHideInDungeon",      label = "Hide in Dungeons" },
            { key = "iconHideInRaid",         label = "Hide in Raids" },
            { key = "iconHideInDelve",        label = "Hide in Delves" },
            { key = "iconHideInPvP",          label = "Hide in PvP" },
            { key = "iconHideOutOfInstance",   label = "Hide out of Instances" },
        }
        -- No delves on WoW Forever: the list drops its Delves entry there.
        if EllesmereUI.IS_FOREVER then
            for i = #SH_ICON_VIS_ITEMS, 1, -1 do
                if SH_ICON_VIS_ITEMS[i].key == "iconHideInDelve" then table.remove(SH_ICON_VIS_ITEMS, i) end
            end
        end
        local iconVisRow
        iconVisRow, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Grow Direction",
              disabled = iconOff, disabledTooltip = "Icon History",
              values = shGrowValues, order = shGrowOrder,
              getValue = function() return SHDB().growDirection or "LEFT" end,
              setValue = function(v) SHDB().growDirection = v; RefreshSH() end },
            { type = "dropdown", text = "Visibility Options",
              disabled = iconOff, disabledTooltip = "Icon History",
              values = { __placeholder = "..." }, order = { "__placeholder" },
              getValue = function() return "__placeholder" end,
              setValue = function() end }
        );  y = y - h
        if not EllesmereUI._prebuilding then
            local rgn = iconVisRow._rightRegion
            if rgn._control then rgn._control:Hide() end
            local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2,
                SH_ICON_VIS_ITEMS,
                function(k) return SHDB()[k] or false end,
                function(k, v) SHDB()[k] = v; RefreshSH() end, nil, nil, nil, nil, nil, { undo = true })
            EllesmereUI.PanelPP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = cbDD
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
        end

        -- Row 3: Icon Size (+ icon zoom cog) | Max Icons
        local shSizeRow
        shSizeRow, h = W:DualRow(parent, y,
            { type = "slider", text = "Icon Size",
              min = 20, max = 60, step = 1,
              disabled = iconOff, disabledTooltip = "Icon History",
              getValue = function() return SHDB().iconSize or 36 end,
              setValue = function(v) SHDB().iconSize = v; RefreshSH() end },
            { type = "slider", text = "Max Icons",
              min = 1, max = 10, step = 1,
              disabled = iconOff, disabledTooltip = "Icon History",
              getValue = function() return SHDB().iconCount or 5 end,
              setValue = function(v) SHDB().iconCount = v; RefreshSH() end }
        );  y = y - h
        -- Inline cog on Icon Size: Icon Zoom (shared by the icon strip and the
        -- bar window, so it stays usable whenever either display is on).
        do
            local rgn = shSizeRow._leftRegion
            local shZoomOff = function() return iconOff() and barOff() end
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Icon Zoom",
                rows = {
                    { type = "slider", label = "Zoom", min = 0, max = 0.20, step = 0.01,
                      get = function() return SHDB().iconZoom or 0.08 end,
                      set = function(v) SHDB().iconZoom = v; RefreshSH() end },
                },
                disabled = shZoomOff, disabledTooltip = "Icon History or Bar History",
            })
        end

        -- Row 4: Icon Spacing | Opacity
        _, h = W:DualRow(parent, y,
            { type = "slider", pixel = true, text = "Icon Spacing",
              min = 0, max = 10, step = 1,
              disabled = iconOff, disabledTooltip = "Icon History",
              getValue = function() return SHDB().iconSpacing or 1 end,
              setValue = function(v) SHDB().iconSpacing = v; RefreshSH() end },
            { type = "slider", text = "Opacity",
              min = 0.1, max = 1, step = 0.01,
              disabled = iconOff, disabledTooltip = "Icon History",
              getValue = function() return SHDB().iconOpacity or 1 end,
              setValue = function(v) SHDB().iconOpacity = v; RefreshSH() end }
        );  y = y - h

        -- Row 5: Animation Style | Fade-Out Time
        local shAnimValues = {
            none  = "None",
            slide = "Slide In",
            fly   = "Fly In",
        }
        local shAnimOrder = { "none", "slide", "fly" }
        _, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Animation Style",
              disabled = iconOff, disabledTooltip = "Icon History",
              values = shAnimValues, order = shAnimOrder,
              getValue = function() return SHDB().iconAnimation or "slide" end,
              setValue = function(v) SHDB().iconAnimation = v end },
            { type = "slider", text = "Fade-Out Time",
              tooltip = "Seconds until icons fade. Paused in combat; 0 = never.",
              min = 0, max = 60, step = 1,
              disabled = iconOff, disabledTooltip = "Icon History",
              getValue = function() return SHDB().iconFadeTime or 0 end,
              setValue = function(v) SHDB().iconFadeTime = v; RefreshSH() end }
        );  y = y - h

        -- =====================================================================
        --  BAR HISTORY
        -- =====================================================================
        _, h = W:SectionHeader(parent, "BAR HISTORY", y);  y = y - h

        -- Row 1: Enable Bar History | Visibility Options
        local SH_BAR_VIS_ITEMS = {
            { key = "barHideInDungeon",      label = "Hide in Dungeons" },
            { key = "barHideInRaid",         label = "Hide in Raids" },
            { key = "barHideInDelve",        label = "Hide in Delves" },
            { key = "barHideInPvP",          label = "Hide in PvP" },
            { key = "barHideOutOfInstance",   label = "Hide out of Instances" },
        }
        -- No delves on WoW Forever: the list drops its Delves entry there.
        if EllesmereUI.IS_FOREVER then
            for i = #SH_BAR_VIS_ITEMS, 1, -1 do
                if SH_BAR_VIS_ITEMS[i].key == "barHideInDelve" then table.remove(SH_BAR_VIS_ITEMS, i) end
            end
        end
        local barVisRow
        barVisRow, h = W:DualRow(parent, y,
            { type = "toggle", text = "Enable Bar History",
              tooltip = "Shows recent spell casts as bars in their own window.",
              getValue = function() return SHDB().barEnabled end,
              setValue = function(v)
                  SHDB().barEnabled = v; RefreshSH()
                  EllesmereUI:RefreshPage()
              end },
            { type = "dropdown", text = "Visibility Options",
              disabled = barOff, disabledTooltip = "Bar History",
              values = { __placeholder = "..." }, order = { "__placeholder" },
              getValue = function() return "__placeholder" end,
              setValue = function() end }
        );  y = y - h
        if not EllesmereUI._prebuilding then
            local rgn = barVisRow._rightRegion
            if rgn._control then rgn._control:Hide() end
            local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2,
                SH_BAR_VIS_ITEMS,
                function(k) return SHDB()[k] or false end,
                function(k, v) SHDB()[k] = v; RefreshSH() end, nil, nil, nil, nil, nil, { undo = true })
            EllesmereUI.PanelPP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = cbDD
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
        end

        -- Row 2: Background Opacity (+ inline color swatch) | Hide Top Bar
        local bgRow
        bgRow, h = W:DualRow(parent, y,
            { type = "slider", text = "Background Opacity",
              min = 0, max = 1, step = 0.01,
              disabled = barOff, disabledTooltip = "Bar History",
              getValue = function() return SHDB().bgAlpha or 0.25 end,
              setValue = function(v) SHDB().bgAlpha = v; RefreshSH() end },
            { type = "toggle", text = "Hide Top Bar",
              disabled = barOff, disabledTooltip = "Bar History",
              getValue = function() return SHDB().hideTopBar end,
              setValue = function(v) SHDB().hideTopBar = v; RefreshSH() end }
        );  y = y - h
        -- Background color swatch on the opacity slider; none in the search
        -- pre-build (it indexes nothing, and the row is a stand-in there)
        if not EllesmereUI._prebuilding then
            local rgn = bgRow._leftRegion
            local ctrl = rgn._control
            local swatch, swatchRefresh = EllesmereUI.BuildColorSwatch(
                rgn, bgRow:GetFrameLevel() + 3,
                function()
                    return (SHDB().bgR or 0), (SHDB().bgG or 0), (SHDB().bgB or 0)
                end,
                function(r, g, b)
                    SHDB().bgR = r; SHDB().bgG = g; SHDB().bgB = b; RefreshSH()
                end,
                false, EllesmereUI.INLINE_SWATCH_SIZE)
            PP.Point(swatch, "RIGHT", ctrl, "LEFT", -8, 0)
            -- Blizzard Style paints the stock window art (color unused); the
            -- classic box is tinted by this color.
            if DMBlizzArt() then EllesmereUI.BlizzStyle.BlockInline("damagemeters", swatch) end
            local block = CreateFrame("Frame", nil, swatch)
            block:SetAllPoints(); block:SetFrameLevel(swatch:GetFrameLevel() + 10)
            block:EnableMouse(true)
            block:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(swatch, EllesmereUI.DisabledTooltip("Bar History"))
            end)
            block:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            EllesmereUI.RegisterWidgetRefresh(function()
                local off = barOff()
                swatch:SetAlpha(off and 0.3 or 1)
                if off then block:Show() else block:Hide() end
                swatchRefresh()
            end)
            local initOff = barOff()
            swatch:SetAlpha(initOff and 0.3 or 1)
            if initOff then block:Show() else block:Hide() end
        end

        -- Row 3: Bar Height | Max Bars
        _, h = W:DualRow(parent, y,
            { type = "slider", text = "Bar Height",
              min = 12, max = 32, step = 1,
              disabled = barOff, disabledTooltip = "Bar History",
              getValue = function() return SHDB().shBarHeight or 18 end,
              setValue = function(v) SHDB().shBarHeight = v; RefreshSH() end },
            { type = "slider", text = "Max Bars",
              min = 1, max = 10, step = 1,
              disabled = barOff, disabledTooltip = "Bar History",
              getValue = function() return SHDB().maxBars or 5 end,
              setValue = function(v) SHDB().maxBars = v; RefreshSH() end }
        );  y = y - h

        -- Row 4: Bar Texture | Text Size (+ inline dual swatches)
        local textRow
        textRow, h = W:DualRow(parent, y,
            DMBlizzGate({ type = "dropdown", text = "Bar Texture",
              disabled = barOff, disabledTooltip = "Bar History",
              values = matchTexValues, order = matchTexOrder,
              getValue = function() return SHDB().spellHistoryBarTexture or "match" end,
              setValue = function(v) ns.DMO_PickBarTexture(SHDB(), "spellHistoryBarTexture", v); RefreshSH() end }),
            { type = "slider", text = "Text Size",
              min = 8, max = 16, step = 1,
              disabled = barOff, disabledTooltip = "Bar History",
              getValue = function() return SHDB().textSize or 11 end,
              setValue = function(v) SHDB().textSize = v; RefreshSH() end }
        );  y = y - h

        -- Row 5: Bar Color | Opacity
        _, h = W:DualRow(parent, y,
            { type = "multiSwatch", text = "Bar Color",
              disabled = barOff, disabledTooltip = "Bar History",
              swatches = {
                  { tooltip = "Class Color",
                    hasAlpha = false,
                    getValue = function()
                        local cc = EllesmereUI._playerClass and EllesmereUI.GetClassColor(EllesmereUI._playerClass)
                        if cc then return cc.r, cc.g, cc.b end
                        return 0.96, 0.55, 0.73
                    end,
                    setValue = function() end,
                    onClick = function()
                        SHDB().barColorUseClass = true; SHDB().barColorUseAccent = false
                        RefreshSH(); EllesmereUI:RefreshPage()
                    end,
                    refreshAlpha = function()
                        return SHDB().barColorUseClass and 1 or 0.3
                    end },
                  { tooltip = "Custom Color",
                    hasAlpha = false,
                    getValue = function()
                        local c = SHDB().barColor
                        if c then return c.r or 0.298, c.g or 0.565, c.b or 0.494 end
                        return 0.298, 0.565, 0.494
                    end,
                    setValue = function(r, g, b)
                        SHDB().barColor = { r = r, g = g, b = b }
                        SHDB().barColorUseClass = false; SHDB().barColorUseAccent = false
                        RefreshSH(); EllesmereUI:RefreshPage()
                    end,
                    onClick = function(self)
                        if SHDB().barColorUseClass or SHDB().barColorUseAccent then
                            SHDB().barColorUseClass = false; SHDB().barColorUseAccent = false
                            RefreshSH(); EllesmereUI:RefreshPage()
                            return
                        end
                        if self._eabOrigClick then self._eabOrigClick(self) end
                    end,
                    refreshAlpha = function()
                        if SHDB().barColorUseClass then return 0.15 end
                        return SHDB().barColorUseAccent and 0.3 or 1
                    end },
                  { tooltip = "Accent Color",
                    hasAlpha = false,
                    getValue = function()
                        return EllesmereUI.ResolveActiveAccent()
                    end,
                    setValue = function() end,
                    onClick = function()
                        SHDB().barColorUseClass = false; SHDB().barColorUseAccent = true
                        RefreshSH(); EllesmereUI:RefreshPage()
                    end,
                    refreshAlpha = function()
                        if SHDB().barColorUseClass then return 0.15 end
                        return SHDB().barColorUseAccent and 1 or 0.3
                    end },
              } },
            { type = "slider", text = "Opacity",
              min = 0.1, max = 1, step = 0.01,
              disabled = barOff, disabledTooltip = "Bar History",
              getValue = function() return SHDB().barOpacity or 1 end,
              setValue = function(v) SHDB().barOpacity = v; RefreshSH() end }
        );  y = y - h

        if not EllesmereUI._prebuilding then
            local rgn = textRow._rightRegion
            local ctrl = rgn._control

            local customSwatch, updateCustom = EllesmereUI.BuildColorSwatch(
                rgn, textRow:GetFrameLevel() + 3,
                function()
                    local c = SHDB().textColor
                    if c then return c.r or 1, c.g or 1, c.b or 1 end
                    return 1, 1, 1
                end,
                function(r, g, b)
                    SHDB().textColorUseAccent = false
                    SHDB().textColor = { r = r, g = g, b = b }
                    RefreshSH(); EllesmereUI:RefreshPage()
                end,
                false, EllesmereUI.INLINE_SWATCH_SIZE)
            PP.Point(customSwatch, "RIGHT", ctrl, "LEFT", -8, 0)
            local origClick = customSwatch:GetScript("OnClick")
            customSwatch:SetScript("OnClick", function(self, ...)
                if SHDB().textColorUseAccent then
                    SHDB().textColorUseAccent = false
                    RefreshSH(); EllesmereUI:RefreshPage()
                    return
                end
                if origClick then origClick(self, ...) end
            end)
            customSwatch:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(customSwatch, "Custom Color")
            end)
            customSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

            local accentSwatch, updateAccent = EllesmereUI.BuildColorSwatch(
                rgn, textRow:GetFrameLevel() + 3,
                function()
                    return EllesmereUI.ResolveActiveAccent()
                end,
                function()
                    SHDB().textColorUseAccent = true
                    RefreshSH(); EllesmereUI:RefreshPage()
                end,
                false, EllesmereUI.INLINE_SWATCH_SIZE)
            PP.Point(accentSwatch, "RIGHT", customSwatch, "LEFT", -8, 0)
            accentSwatch:SetScript("OnClick", function()
                SHDB().textColorUseAccent = true
                RefreshSH(); EllesmereUI:RefreshPage()
            end)
            accentSwatch:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(accentSwatch, "Accent Color")
            end)
            accentSwatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

            local function MakeSwatchBlock(swatch)
                local block = CreateFrame("Frame", nil, swatch)
                block:SetAllPoints(); block:SetFrameLevel(swatch:GetFrameLevel() + 10)
                block:EnableMouse(true)
                block:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(swatch, EllesmereUI.DisabledTooltip("Bar History"))
                end)
                block:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                return block
            end
            local customBlock = MakeSwatchBlock(customSwatch)
            local accentBlock = MakeSwatchBlock(accentSwatch)

            local function refreshTextSwatches()
                updateCustom(); updateAccent()
                local off = barOff()
                local useAccent = SHDB().textColorUseAccent
                customSwatch:SetAlpha(off and 0.3 or (useAccent and 0.3 or 1))
                accentSwatch:SetAlpha(off and 0.3 or (useAccent and 1 or 0.3))
                if off then customBlock:Show(); accentBlock:Show()
                else customBlock:Hide(); accentBlock:Hide() end
            end
            EllesmereUI.RegisterWidgetRefresh(refreshTextSwatches)
            refreshTextSwatches()
        end

        return math.abs(y)
    end

    -- Combat start ends the Test Bars while the panel is closed: a cached page
    -- still says "Hide Test Bars", so refresh it on the next show.
    local function SyncTestBarsButton(pageName)
        if pageName == "Damage Meters" and (ns._dmPreview == true) ~= (ns._dmPreviewShown == true) then
            EllesmereUI:RefreshPage()
        end
    end

    local function ShowMeterWindows()
        for _, w in ipairs(ns._windows or {}) do
            if w._emptyVis ~= nil then
                w.UpdateVisibility()
            elseif w.frame then
                w.frame:SetAlpha(1); w.frame:EnableMouse(true); w.frame:Show()
            end
        end
    end

    EllesmereUI:RegisterModule("EllesmereUIDamageMeters", {
        title       = "Damage Meters",
        description = "Custom damage meter using Blizzard's built-in combat data.",
        searchTerms = "damage meters dps hps healing interrupts dispels spell history",
        pages       = { "Damage Meters", PAGE_SH },
        buildPage   = function(pageName, p, yOffset)
            -- This unconditionally forces every real damage-meter window (ns._windows,
            -- parented to UIParent) and the standalone timer preview live and
            -- mouse-interactive on screen -- not scoped to `p`/the hidden pre-build
            -- wrapper at all. During an off-screen search pre-build this would pop the
            -- player's real meter windows onto the screen with no interaction. Skip it;
            -- BuildPage/ BuildSpellHistoryPage build purely onto `p`, so still index
            -- normally during the hidden pass.
            if not EllesmereUI._prebuilding then
                ns._optionsOpen = true
                if ns.ShowSATimerPreview and Cfg("standaloneTimer") then ns.ShowSATimerPreview() end
                if ns.ApplySpellHistory then ns.ApplySpellHistory() end
                ShowMeterWindows()
            end
            if pageName == PAGE_SH then
                return BuildSpellHistoryPage(pageName, p, yOffset)
            end
            return BuildPage(pageName, p, yOffset)
        end,
        onPageCacheRestore = function(pageName)
            SyncTestBarsButton(pageName)
            ns._optionsOpen = true
            if ns.ShowSATimerPreview and Cfg("standaloneTimer") then ns.ShowSATimerPreview() end
            if ns.ApplySpellHistory then ns.ApplySpellHistory() end
            ShowMeterWindows()
        end,
        onReset = function()
            local d = _G._EDM_DB
            if d and d.ResetProfile then d:ResetProfile() end
        end,
        -- Mirrors RegisterOnHide below: SA Timer Preview + forced-visible
        -- meter windows, on module switch instead of just window close.
        onModuleLeave = function()
            if ns.HideSATimerPreview then ns.HideSATimerPreview() end
            ns._optionsOpen = false
            for _, w in ipairs(ns._windows or {}) do
                if w.UpdateVisibility then w.UpdateVisibility() end
            end
            if ns.ApplySpellHistory then ns.ApplySpellHistory() end
        end,
    })

    -- Show preview when panel opens on DM page, hide when panel closes
    EllesmereUI:RegisterOnShow(function()
        if EllesmereUI:GetActiveModule() == "EllesmereUIDamageMeters" then
            SyncTestBarsButton(EllesmereUI:GetActivePage())
            if ns.ShowSATimerPreview and Cfg("standaloneTimer") then ns.ShowSATimerPreview() end
            ns._optionsOpen = true
            ShowMeterWindows()
            if ns.ApplySpellHistory then ns.ApplySpellHistory() end
        end
    end)
    EllesmereUI:RegisterOnHide(function()
        if ns.HideSATimerPreview then ns.HideSATimerPreview() end
        ns._optionsOpen = false
        for _, w in ipairs(ns._windows or {}) do
            if w.UpdateVisibility then w.UpdateVisibility() end
        end
        if ns.ApplySpellHistory then ns.ApplySpellHistory() end
    end)
end)
-- LoadOnDemand: this addon loads after PLAYER_LOGIN, so the event above will never fire; run the init now.
if IsLoggedIn() then initFrame:GetScript("OnEvent")(initFrame) end
