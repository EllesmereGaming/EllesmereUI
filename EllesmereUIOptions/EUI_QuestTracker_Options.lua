if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
-- EUI_QuestTracker_Options.lua
--
-- Options for the quest tracker, two pages on both clients: EUI Quest Tracker
-- (our own tracker, EllesmereUIQuestTracker_Custom.lua) and Quest Tracker for
-- Blizzard's tracker (labelled Blizzard Quest Tracker through tabLabels). A
-- row that affects one tracker only is on that tracker's page alone; a row
-- both trackers read shows on both pages over the same key, so the two always
-- agree.
-------------------------------------------------------------------------------
local ns = EllesmereUI._ModuleNS["EllesmereUIQuestTracker"]  -- module namespace (published by the module at its load)
if not ns then return end  -- module disabled: no options page
local EQT = ns.EQT

-- Page reuse: the frames this file builds go through the options frame pool
-- (EllesmereUI_FramePool.lua, the options addon's first file), which hands a
-- kept page its previous build's frames back reset to new; on any other
-- parent it is the plain CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

-- Page identities. Retail's one page and WoW Forever's Blizzard tab are the
-- same page, so every link to it keeps working.
local PAGE_BLIZZ = "Quest Tracker"
local PAGE_EUI   = "EUI Quest Tracker"

-- The background's look picks over the questTracker table t. The DISPLAY rows
-- and the Appearance look controls (EUI_Appearance_Adapters_Skins.lua) call
-- these, so a pick from either place writes the same keys.
local Look = {}
ns.EQT_Look = Look
function Look.Radius(t, v) t.bgCornerRadius = v end
-- A style with a select color (Pixels grey) seeds the custom color, its
-- opacity kept. A pick lands on the style's default size, so an exact size
-- paired with the old step is cleared (false, as the other border rows clear it).
function Look.BorderStyle(t, v)
    t.bgBorderTexture = v
    local selC = EllesmereUI.GetBorderSelectColor(v)
    if selC then
        local c = t.bgBorderColor
        selC.a = c and c.a
        t.bgBorderColor = selC
    end
    if t.bgBorderSizePx then t.bgBorderSizePx = false end
    local def = EllesmereUI.GetBorderDefaultSize("questtracker", v)
        or EllesmereUI.GetBorderTextureDefaultThickness(v)
    if type(def) == "string" then def = EllesmereUI.BORDER_STEP_OF_LABEL[def] end
    if def then t.bgBorderSize = def end
end
-- Border Size in exact pixels (EllesmereUI.BorderPxSliderCfg) over bgBorderSize
-- (0 = no border) and its bgBorderSizePx companion. get returns the table;
-- extra: the row's own fields.
function Look.BorderSizeSpec(get, extra)
    local spec = extra or {}
    spec.getStep = function() return get().bgBorderSize or 0 end
    spec.setStep = function(step) get().bgBorderSize = step end
    spec.getTex = function() return get().bgBorderTexture or "solid" end
    spec.getPx = function() return get().bgBorderSizePx end
    spec.setPx = function(v) get().bgBorderSizePx = v end
    return spec
end
-- The border shows (as EQT.ApplyChrome draws it): its swatches grey without.
function Look.BorderOn(t)
    local tex = t.bgBorderTexture or "solid"
    local step = t.bgBorderSize or 0
    if tex == "" or tex == "solid" then
        return (EllesmereUI.BorderPx(t.bgBorderSizePx, step, tex) or step) > 0
    end
    return step > 0
end
-- A color mode swatch's pick; a Custom color pick (the custom color's opacity
-- is the border's in every mode) selects Custom.
function Look.SetBorderMode(t, mode) t.bgBorderColorMode = mode end
function Look.SetBorderCustom(t, r, g, b, a)
    t.bgBorderColor = { r = r, g = g, b = b, a = a }
    t.bgBorderColorMode = "custom"
end

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    if not EllesmereUI or not EllesmereUI.RegisterModule then return end
    if not EQT then return end

    local function DB()
        local d = _G._EQT_DB
        if d and d.profile and d.profile.questTracker then
            return d.profile.questTracker
        end
        return {}
    end
    local function Cfg(k)    return DB()[k]  end
    local function Set(k, v) DB()[k] = v     end

    local function RefreshAll()
        if EQT.RefreshStateDriver then EQT.RefreshStateDriver() end
        if EQT.UpdateVisibility   then EQT.UpdateVisibility()   end
        if EQT.RestyleAll         then EQT.RestyleAll()         end
        if EQT.ApplyBackground    then EQT.ApplyBackground()    end
        if EQT.ApplyMasterHeaderVisibility then EQT.ApplyMasterHeaderVisibility() end
    end
    local function ApplyBg() if EQT.ApplyBackground then EQT.ApplyBackground() end end

    local function BuildPage(pageName, parent, yOffset)
        local W  = EllesmereUI.Widgets
        local PP = EllesmereUI.PanelPP
        local BLANK = EllesmereUI.BlankRowCfg
        local y  = yOffset
        local _, row, h

        if EllesmereUI.ClearContentHeader then EllesmereUI:ClearContentHeader() end
        parent._showRowDivider = true
        -- Our own tracker frame is the one in use (latched until reload).
        local CUSTOM = ns.UseCustomTracker()
        local FOREVER = EllesmereUI.IS_FOREVER
        -- The EUI Quest Tracker page; any other build of this function is
        -- Blizzard's tracker's page.
        local EUI_TAB = pageName == PAGE_EUI
        -- The EUI tracker's own rows grey out while it is not the one in use.
        local function Off() return not CUSTOM end
        local OFF_TIP = "Enable EUI Quest Tracker"
        -- Rows both trackers read on WoW Forever and only ours reads on retail
        -- (progress colors, the tracking tools): greyed there with the rest.
        local EUI_ONLY = (not FOREVER) and Off or nil

        -- On one of Blizzard's preset Edit Mode layouts the EUI tracker follows
        -- Blizzard's tracker and Unlock Mode cannot move it (EQT.Following,
        -- retail only): a warning at the top of its page. Built while that
        -- holds as the page is built; its text empties once the preset is left.
        if EUI_TAB and EQT.Following() == true then
            local presetTip = EllesmereUI.L("Your Edit Mode layout is a Blizzard preset.") .. "\n"
                .. EllesmereUI.L("Copy it in Edit Mode to move the quest tracker with Unlock Mode.")
            y = y - 14
            y = EllesmereUI.BuildNoteRow(parent, y, function()
                return EQT.Following() == true and presetTip or ""
            end, { warn = true })
            y = y - 10
        end

        -- Drag instructions (centered, above settings), Blizzard's page only: the
        -- EUI tracker always stays on screen (owner 2026-11-29). Wrapped in a
        -- Frame so the search system collects it as an orphan and auto-hides it
        -- during search. Not in the hidden pre-build.
        local function ForceOnScreen() return Cfg("forceOnScreen") == true end
        local function SetForceOnScreen(v)
            Set("forceOnScreen", v and true or false)
            if EQT.ApplyForceOnScreen then EQT.ApplyForceOnScreen() end
        end
        if not EUI_TAB and EllesmereUI._prebuilding then
            EllesmereUI.CompareGridCell({}, "Force Quest Tracker on Screen", ForceOnScreen, SetForceOnScreen)
        end
        if not EUI_TAB and not EllesmereUI._prebuilding then
            local fontPath = EllesmereUI.GetFontPath() or STANDARD_TEXT_FONT
            local infoFrame = CreateFrame("Frame", nil, parent)
            infoFrame:SetSize(parent:GetWidth() or 400, 20)
            infoFrame:SetPoint("TOP", parent, "TOP", 0, y - 20)
            infoFrame._isSpacer = true
            local infoLabel = infoFrame:CreateFontString(nil, "OVERLAY")
            infoLabel:SetFont(fontPath, 15, "")
            infoLabel:SetTextColor(1, 1, 1, 0.75)
            infoLabel:SetPoint("CENTER")
            infoLabel:SetJustifyH("CENTER")
            infoLabel:SetText(EllesmereUI.L("Reposition this element within Blizzard Edit Mode"))

            -- Accent toggle beneath the label. "Force Quest Tracker on Screen" keeps
            -- the tracker clamped to the screen; clicking again ("Allow Quest Tracker
            -- to be Moved Offscreen") releases it so it can be dragged off-screen. The
            -- choice is saved in the quest tracker DB (forceOnScreen) and re-applied at
            -- load by EQT.ApplyForceOnScreen() (Blizzard's tracker; the EUI tracker's
            -- is a no-op), so it persists through reload/logout. The click opens Edit
            -- Mode while Blizzard's tracker is in use, so the user can reposition the
            -- frame after toggling.
            local EG = EllesmereUI.ELLESMERE_GREEN
            local fosBtn = CreateFrame("Button", nil, parent)
            local fosFS = fosBtn:CreateFontString(nil, "OVERLAY")
            fosFS:SetFont(fontPath, 15, "")
            fosFS:SetTextColor(EG.r, EG.g, EG.b, 0.75)
            fosFS:SetPoint("CENTER")
            local function UpdateForceOnScreenLabel()
                local on = ForceOnScreen()
                fosFS:SetText(EllesmereUI.L(on and "Allow Quest Tracker to be Moved Offscreen" or "Force Quest Tracker on Screen"))
                fosBtn:SetSize(fosFS:GetStringWidth() + 12, 18)
            end
            UpdateForceOnScreenLabel()
            EllesmereUI.RegisterWidgetRefresh(UpdateForceOnScreenLabel)
            EllesmereUI.CompareGridCell(fosBtn, "Force Quest Tracker on Screen", ForceOnScreen, SetForceOnScreen)
            -- What a click writes, and its undo or redo (which open no Edit Mode).
            local function ClickForceOnScreen(v)
                SetForceOnScreen(v)
                UpdateForceOnScreenLabel()
            end
            fosBtn:SetPoint("TOP", infoLabel, "BOTTOM", 0, -10)
            fosBtn:SetScript("OnEnter", function() fosFS:SetTextColor(EG.r, EG.g, EG.b, 1) end)
            fosBtn:SetScript("OnLeave", function() fosFS:SetTextColor(EG.r, EG.g, EG.b, 0.75) end)
            fosBtn:SetScript("OnClick", function()
                if InCombatLockdown() then return end
                local u = EllesmereUI._UndoBegin(fosBtn, ForceOnScreen, ClickForceOnScreen, "toggle")
                if u then u.label = "Force Quest Tracker on Screen" end
                ClickForceOnScreen(not ForceOnScreen())
                if u then EllesmereUI._UndoEnd(u) end
                if EditModeManagerFrame and not CUSTOM then ShowUIPanel(EditModeManagerFrame) end
            end)
            y = y - 68
        end

        -- Stock styles (Blizzard Style / Classic WoW UI) keep Blizzard's own
        -- tracker art, text and quest icons: on Blizzard's page the border,
        -- header, background and Quest Text rows apply to the EllesmereUI look
        -- only. The EUI tracker always draws its own look.
        local BS = EllesmereUI.BlizzStyle
        local STOCK = (not EUI_TAB) and BS and BS.Get("questtracker") or false

        -- `default` must mirror the fallback in the matching Get*RGB()
        -- function in EllesmereUIQuestTracker_Skin.lua, or the swatch will
        -- show a color (black) that doesn't match what's actually rendered
        -- until the user picks one explicitly.
        local TITLE_KEYS, TITLE_DEFAULT = { r = "titleR", g = "titleG", b = "titleB" }, { 1.0, 0.910, 0.471 }
        local DONE_KEYS, DONE_DEFAULT = { r = "completedR", g = "completedG", b = "completedB" }, { 0.251, 1.0, 0.349 }
        local FOCUS_KEYS, FOCUS_DEFAULT = { r = "focusR", g = "focusG", b = "focusB" }, { 0.871, 0.251, 1.0 }
        local function ColorGetter(keys, default)
            return function()
                return (Cfg(keys.r) or default[1]), (Cfg(keys.g) or default[2]), (Cfg(keys.b) or default[3])
            end
        end
        local function ColorSetter(keys)
            return function(cr, cg, cb)
                EllesmereUI._PickerKeys(DB(), nil, keys.r, keys.g, keys.b)
                Set(keys.r, cr); Set(keys.g, cg); Set(keys.b, cb)
                RefreshAll()
            end
        end

        -- Class Color, Custom Color (free RGB picker) and Accent Color swatches
        -- of a color with modes (the header text, the header line). Default is
        -- Accent Color for both (headerUseAccent / lineUseAccent are treated as
        -- true until explicitly set to false). `customDefault` must mirror the
        -- fallback baked into the matching Get*RGB() function in
        -- EllesmereUIQuestTracker_Skin.lua.
        local function MakeColorModeSwatches(prefix, customDefault)
            local classKey  = prefix .. "ShowClassColor"
            local accentKey = prefix .. "UseAccent"
            local rKey, gKey, bKey = prefix .. "R", prefix .. "G", prefix .. "B"

            local function isClass()  return Cfg(classKey) == true end
            local function isAccent() return not isClass() and Cfg(accentKey) ~= false end

            local classSwatch = {
                tooltip = "Class Color", hasAlpha = false,
                getValue = function()
                    local cc = EllesmereUI._playerClass and EllesmereUI.GetClassColor(EllesmereUI._playerClass)
                    if cc then return cc.r, cc.g, cc.b end
                    return 1.0, 1.0, 1.0
                end,
                setValue = function() end,
                onClick = function()
                    Set(classKey, true); Set(accentKey, false)
                    RefreshAll(); EllesmereUI:RefreshPage()
                end,
                refreshAlpha = function() return isClass() and 1 or 0.3 end,
            }

            local customSwatch = {
                tooltip = "Custom Color", hasAlpha = false,
                getValue = function()
                    return (Cfg(rKey) or customDefault[1]), (Cfg(gKey) or customDefault[2]), (Cfg(bKey) or customDefault[3])
                end,
                setValue = function(r, g, b)
                    EllesmereUI._PickerKeys(DB(), nil, rKey, gKey, bKey, classKey, accentKey)
                    Set(rKey, r); Set(gKey, g); Set(bKey, b)
                    Set(classKey, false); Set(accentKey, false)
                    RefreshAll(); EllesmereUI:RefreshPage()
                end,
                onClick = function(self)
                    if isClass() or isAccent() then
                        Set(classKey, false); Set(accentKey, false)
                        RefreshAll(); EllesmereUI:RefreshPage()
                        return
                    end
                    if self._eabOrigClick then self._eabOrigClick(self) end
                end,
                refreshAlpha = function()
                    if isClass() then return 0.15 end
                    return isAccent() and 0.3 or 1
                end,
            }

            local accentSwatch = {
                tooltip = "Accent Color", hasAlpha = false,
                getValue = function() return EllesmereUI.ResolveActiveAccent() end,
                setValue = function() end,
                onClick = function()
                    Set(classKey, false); Set(accentKey, true)
                    RefreshAll(); EllesmereUI:RefreshPage()
                end,
                refreshAlpha = function() return isAccent() and 1 or 0.3 end,
            }

            return classSwatch, customSwatch, accentSwatch
        end

        -- Background (the slider formerly Background Opacity) and its inline
        -- controls on region rgn of row r: the EUI tracker's hover cog (its page
        -- only), the color swatch and the Gradient (the parent's gradient
        -- swatch, left of the color swatch: from the background color, its
        -- Start, to its own color, at the background's opacity; while it is on
        -- the color swatch dims and a click on it turns the gradient off).
        local bgCfg = { type="slider", text="Background",
              min = 0, max = 1, step = 0.05,
              getValue=function() return Cfg("bgAlpha") or 0.5 end,
              setValue=function(v) Set("bgAlpha", v); ApplyBg() end }
        local function BackgroundInline(r, rgn)
            if EUI_TAB then
                EllesmereUI.BuildInlineCog(rgn, {
                    title = "Background Settings",
                    disabled = Off, disabledTooltip = OFF_TIP,
                    rows = {
                        { type="toggle", label="Show Only When Hovered",
                          get=function() return Cfg("customBgHover") or false end,
                          set=function(v) Set("customBgHover", v); RefreshAll() end },
                        { type="toggle", label="Fade In and Out",
                          disabled=function() return not Cfg("customBgHover") end,
                          disabledTooltip="Requires Show Only When Hovered.", rawTooltip=true,
                          get=function() return Cfg("customBgFade") ~= false end,
                          set=function(v) Set("customBgFade", v) end },
                    },
                })
            end
            local bgGradient = {
                tooltip = "Gradient", hasAlpha = false,
                getValue = function()
                    local c = Cfg("bgGradientColor")
                    if c then return c.r or 0.20, c.g or 0.20, c.b or 0.80, 1 end
                    return 0.20, 0.20, 0.80, 1
                end,
                setValue = function(r, g, b) Set("bgGradientColor", { r = r, g = g, b = b }); ApplyBg() end,
                gradientPicker = EllesmereUI.GradientPickerKeys(DB, "bgGradientEnabled", "bgGradientDir", ApplyBg, {
                    start = function() return (Cfg("bgR") or 0), (Cfg("bgG") or 0), (Cfg("bgB") or 0), 1 end,
                    setStart = function(r, g, b) Set("bgR", r); Set("bgG", g); Set("bgB", b); ApplyBg() end,
                    snapshot = function()
                        return EllesmereUI.KeySnapshot(DB(), ApplyBg, "bgGradientEnabled", "bgGradientDir",
                            "bgGradientColor", "bgR", "bgG", "bgB")
                    end,
                }),
            }
            local bgColorGet = function()
                return (Cfg("bgR") or 0), (Cfg("bgG") or 0), (Cfg("bgB") or 0)
            end
            local bgColorSet = function(cr, cg, cb)
                Set("bgR", cr); Set("bgG", cg); Set("bgB", cb)
                ApplyBg()
            end
            EllesmereUI.PrebuildSwatchCapture(rgn, bgColorGet, bgColorSet)
            if not EllesmereUI._prebuilding then
                local bgSwatch, bgSwatchRefresh = EllesmereUI.BuildColorSwatch(
                    rgn, r:GetFrameLevel() + 3,
                    bgColorGet,
                    bgColorSet,
                    false, EllesmereUI.INLINE_SWATCH_SIZE)
                PP.Point(bgSwatch, "RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
                rgn._lastInline = bgSwatch
                local bgAlpha = EllesmereUI.GradientSibling(rgn, bgSwatch, {}, bgGradient, true)
                EllesmereUI.RegisterWidgetRefresh(function()
                    bgSwatchRefresh()
                    bgSwatch:SetAlpha(bgAlpha())
                end)
                bgSwatch:SetAlpha(bgAlpha())
            end
            -- The search finds the gradient under this row: built outside the prebuild guard.
            EllesmereUI.BuildInlineSwatches(rgn, { bgGradient })
        end

        -----------------------------------------------------------------------
        -- DISPLAY. The EUI page: Enable EUI Quest Tracker | Background,
        -- Visibility | Hide When In Raid, Border Style | Border Size, Header
        -- Text | Header Line. Blizzard's page: the same less the first row,
        -- then Background | Show Quest Icons and Hide All Objectives (under a
        -- stock style only Visibility and the two toggles).
        -----------------------------------------------------------------------
        local function BuildDisplay()
            local displayHdr
            displayHdr, h = W:SectionHeader(parent, "DISPLAY", y); y = y - h
            -- The EUI page's way to its mover (it has no drag line): Move in
            -- Unlock Mode on its first section, greyed while the EUI tracker is
            -- not the one in use (the key is Blizzard's tracker's then).
            if EUI_TAB then
                EllesmereUI.BuildSectionUnlockJump(displayHdr, { key = "EQT_Tracker",
                    disabled = Off, disabledTooltip = OFF_TIP })
            end
            if not EUI_TAB and BS then y = BS.Note(parent, y, "questtracker") end

            -- Enable EUI Quest Tracker | Background. The toggle shows what the
            -- profile asks for (its own pick, else on under the EllesmereUI
            -- style alone); the tracker in use changes at the reload.
            if EUI_TAB then
                local r
                r, h = W:DualRow(parent, y,
                    { type="toggle", text="Enable EUI Quest Tracker", undoDeep=true,
                      tooltip="Replaces Blizzard's quest tracker with ours. Requires a UI reload.",
                      getValue=function() return ns.CustomTrackerWanted(DB()) end,
                      setValue=function(v)
                          ns.SetCustomTrackerWanted(DB(), v)
                          EllesmereUI:ShowConfirmPopup({
                              title       = "Reload Required",
                              message     = "Switching quest trackers requires a UI reload to apply.",
                              confirmText = "Reload Now",
                              cancelText  = "Later",
                              reload      = true,
                          })
                      end },
                    bgCfg)
                BackgroundInline(r, r._rightRegion)
                y = y - h
            end

            -- Visibility | Hide When In Raid
            _, h = EllesmereUI.BuildVisibilityRow(W, parent, y,
                { getStore = DB, legacyKey = "visibility",
                  caps = { partyIncludesRaid = false, luaDragonriding = true },
                  onChanged = function() RefreshAll() end,
                  onOptionChanged = function() RefreshAll() end },
                { type="dropdown", text="Hide When In Raid",
                  values = { always = "Always", boss = "Boss Combat", never = "Never" },
                  order  = { "always", "boss", "never" },
                  getValue=function() return Cfg("hideInRaidMode") or "boss" end,
                  setValue=function(v) Set("hideInRaidMode", v); if EQT.UpdateVisibility then EQT.UpdateVisibility() end end })
            y = y - h

            if not STOCK then
            -- Border Style (+ Corner Radius cog) | Border Size (+ Custom, Accent
            -- and Class color swatches): the background's border and the
            -- rounding of the background and its border (EQT.ApplyChrome), both
            -- off by default. Border Size 0 draws none; the Corner Radius rounds
            -- the background with or without a border.
            do
                local function BorderOn() return Look.BorderOn(DB()) end
                local shownOn = BorderOn()
                local texValues, texOrder = EllesmereUI.GetBorderTextureDropdown()
                local borderRow
                borderRow, h = W:DualRow(parent, y,
                    { type="dropdown", text="Border Style", undoDeep=true,
                      values=texValues, order=texOrder,
                      getValue=function() return Cfg("bgBorderTexture") or "solid" end,
                      setValue=function(v)
                          Look.BorderStyle(DB(), v)
                          ApplyBg()
                          -- The Corner Radius cog reads the style live.
                          EllesmereUI:RefreshPage()
                      end },
                    EllesmereUI.BorderPxSliderCfg(Look.BorderSizeSpec(DB, { text="Border Size",
                      apply=function()
                          ApplyBg()
                          -- The color swatches follow the border showing or not.
                          local on = BorderOn()
                          if on ~= shownOn then
                              shownOn = on
                              EllesmereUI:RefreshPage()
                          end
                      end })))

                -- Corner Radius cog on Border Style: greyed under a style that does
                -- not round (EllesmereUI.RoundedStyleOK), read at every check.
                local radiusCog = EllesmereUI.AuraRadiusCogCfg(function() return Cfg("bgBorderTexture") or "solid" end,
                    function() return Cfg("bgCornerRadius") or 0 end,
                    function(v) Look.Radius(DB(), v); ApplyBg() end)
                radiusCog.captureRegion = borderRow._leftRegion
                EllesmereUI.BuildInlineCog(borderRow._leftRegion, radiusCog)

                -- Custom | Accent | Class color swatches beside Border Size (the
                -- custom color's opacity is the border's in every mode).
                local function Mode() return Cfg("bgBorderColorMode") or "custom" end
                local function PickMode(mode)
                    local was = Mode()
                    Look.SetBorderMode(DB(), mode)
                    ApplyBg()
                    if was ~= mode then EllesmereUI:RefreshPage() end
                end
                EllesmereUI.BuildInlineSwatches(borderRow._rightRegion, {
                    { tooltip = "Custom Color", hasAlpha = true,
                      getValue = function()
                          local c = Cfg("bgBorderColor")
                          local a = c and c.a
                          if a == nil then a = 0.18 end
                          return c and c.r or 1, c and c.g or 1, c and c.b or 1, a
                      end,
                      setValue = function(r, g, b, a)
                          local was = Mode()
                          Look.SetBorderCustom(DB(), r, g, b, a)
                          ApplyBg()
                          if was ~= "custom" then EllesmereUI:RefreshPage() end
                      end,
                      onClick = function(self)
                          if Mode() ~= "custom" then PickMode("custom"); return end
                          if self._eabOrigClick then self._eabOrigClick(self) end
                      end,
                      refreshAlpha = function() return Mode() == "custom" and 1 or 0.3 end },
                    { tooltip = "Accent Color", hasAlpha = false,
                      getValue = function() return EllesmereUI.GetAccentColor() end,
                      setValue = function() end,
                      onClick = function() PickMode("accent") end,
                      refreshAlpha = function() return Mode() == "accent" and 1 or 0.3 end },
                    { tooltip = "Class Color", hasAlpha = false,
                      getValue = function()
                          local _, class = UnitClass("player")
                          local c = EllesmereUI.GetClassColor(class)
                          return c.r, c.g, c.b
                      end,
                      setValue = function() end,
                      onClick = function() PickMode("class") end,
                      refreshAlpha = function() return Mode() == "class" and 1 or 0.3 end },
                }, { disabled = function() return not BorderOn() end,
                     disabledTooltip = "This option requires a Border Size above 0.", rawTooltip = true })
                y = y - h
            end

            -- Header Text (the header's size, with its Class / Custom / Accent
            -- colors inline: formerly Header Font Size and Header Color) | Header
            -- Line (formerly Show Top Line, with its colors inline: formerly Line
            -- Color). The line is a view over showTopLine (false = None) and, on
            -- the EUI tracker alone, topLinePos ("below" = under the tracker's
            -- Quests header; unset = above it), so no saved setting changes.
            -- Blizzard's page offers None and Above Header: its tracker draws
            -- the line at the top whatever topLinePos says.
            do
                local hClass, hCustom, hAccent = MakeColorModeSwatches("header", { 1.0, 1.0, 1.0 })
                local lClass, lCustom, lAccent = MakeColorModeSwatches("line", { 1.0, 1.0, 1.0 })
                local function LinePos()
                    if Cfg("showTopLine") == false then return "none" end
                    if EUI_TAB and Cfg("topLinePos") == "below" then return "below" end
                    return "above"
                end
                local hdrRow
                hdrRow, h = W:DualRow(parent, y,
                    { type="slider", text="Header Text",
                      min = 8, max = 24, step = 1,
                      getValue=function() return Cfg("headerFontSize") or 13 end,
                      setValue=function(v) Set("headerFontSize", v); RefreshAll() end },
                    { type="dropdown", text="Header Line",
                      values = EUI_TAB and { none = "None", above = "Above Header", below = "Below Header" }
                          or { none = "None", above = "Above Header" },
                      order  = EUI_TAB and { "none", "above", "below" } or { "none", "above" },
                      getValue = LinePos,
                      setValue = function(v)
                          if v == "none" then
                              Set("showTopLine", false)
                          else
                              Set("showTopLine", true)
                              Set("topLinePos", v == "below" and "below" or nil)
                          end
                          ApplyBg()
                          EllesmereUI:RefreshPage()
                      end })
                EllesmereUI.BuildInlineSwatches(hdrRow._leftRegion, { hClass, hCustom, hAccent })
                -- Header Line's cog: Opacity (lineAlpha 0..100, unset = 100; the
                -- EUI tracker's line, Blizzard's top line and section dividers),
                -- built first so it sits nearest the dropdown, the colors left of it.
                EllesmereUI.BuildInlineCog(hdrRow._rightRegion, {
                    title = "Header Line Settings",
                    disabled = EUI_TAB and function() return LinePos() == "none" end or nil,
                    disabledTooltip = EUI_TAB and "This option requires a Header Line." or nil,
                    rawTooltip = EUI_TAB or nil,
                    rows = {
                        { type="slider", label="Opacity", min=0, max=100, step=5,
                          get=function() return tonumber(Cfg("lineAlpha")) or 100 end,
                          set=function(v) Set("lineAlpha", v); RefreshAll() end },
                    },
                })
                -- On Blizzard's tracker the line color also paints the dividers
                -- under its section headers, so only the EUI page greys them.
                EllesmereUI.BuildInlineSwatches(hdrRow._rightRegion, { lClass, lCustom, lAccent },
                    EUI_TAB and { disabled = function() return LinePos() == "none" end,
                        disabledTooltip = "This option requires a Header Line.", rawTooltip = true } or nil)
                y = y - h
            end
            end -- not STOCK

            -- Blizzard's tracker: Background | Show Quest Icons, then Hide All
            -- Objectives. Under a stock style (no background of ours) the two
            -- toggles share a row; both stock styles show Blizzard's native
            -- icons, so Show Quest Icons is gated there.
            if not EUI_TAB then
                local iconsCfg = { type="toggle", text="Show Quest Icons", undoDeep=true,
                      tooltip="Uses Blizzard's own quest icons. Requires a UI reload.",
                      getValue=function() return Cfg("showQuestIcons") or false end,
                      setValue=function(v)
                          Set("showQuestIcons", v)
                          EllesmereUI:ShowConfirmPopup({
                              title       = "Reload Required",
                              message     = "Changing quest icons requires a UI reload to apply.",
                              confirmText = "Reload Now",
                              cancelText  = "Later",
                              reload      = true,
                          })
                      end }
                if BS then BS.Gate("questtracker", iconsCfg) end
                local masterCfg = { type="toggle", text="Hide All Objectives",
                      tooltip = "Hides the master header and its minimize button.",
                      -- The module's own rule, so the per-style default (hidden under
                      -- the EllesmereUI look, shown under the stock styles) reads true.
                      getValue=function()
                          if EQT.ShouldHideMasterHeader then return EQT.ShouldHideMasterHeader() end
                          return Cfg("hideAllObjectivesHeader") ~= false
                      end,
                      setValue=function(v)
                          Set("hideAllObjectivesHeader", v)
                          if EQT.ApplyMasterHeaderVisibility then EQT.ApplyMasterHeaderVisibility() end
                          if EQT.QueueResize then EQT.QueueResize() end
                      end }
                if STOCK then
                    _, h = W:DualRow(parent, y, iconsCfg, masterCfg); y = y - h
                else
                    local r
                    r, h = W:DualRow(parent, y, bgCfg, iconsCfg)
                    BackgroundInline(r, r._leftRegion)
                    y = y - h
                    _, h = W:DualRow(parent, y, masterCfg, BLANK()); y = y - h
                end
            end

            y = y - 10
        end

        -----------------------------------------------------------------------
        -- QUEST TEXT: Font | Quest Status Colors, Title Difficulty Colors (+
        -- the Title Color; retail: Title Color) | Title Text Size, Color
        -- Objectives by Progress (+ its colors and the dim; retail: Objective
        -- Text Size alone) | Objective Text Size. Every row is shared by both
        -- trackers.
        -----------------------------------------------------------------------
        local function BuildQuestText()
            _, h = W:SectionHeader(parent, "QUEST TEXT", y); y = y - h

            -- Font | Quest Status Colors (Completed and Focused: formerly
            -- Completed Color and Focused Color; its cog turns either off, which
            -- greys that swatch)
            local fontValues, fontOrder = EllesmereUI.BuildFontDropdownData()
            local function FocusColorOff() return Cfg("hideFocusColor") == true end
            local function DoneColorOff() return Cfg("hideCompletedColor") == true end
            local colorRow
            colorRow, h = W:DualRow(parent, y,
                { type="dropdown", text="Font", undoDeep=true,
                  values=fontValues, order=fontOrder,
                  getValue=function() return Cfg("font") or "__global" end,
                  setValue=function(v)
                      Set("font", v)
                      -- The custom tracker restyles live.
                      if CUSTOM then RefreshAll(); return end
                      EllesmereUI:ShowConfirmPopup({
                          title       = "Reload Required",
                          message     = "Font changed. A UI reload is needed to apply the new font.",
                          confirmText = "Reload Now",
                          cancelText  = "Later",
                          reload      = true,
                      })
                  end },
                { type="multiSwatch", text="Quest Status Colors",
                  swatches = {
                    { tooltip = "Completed", hasAlpha = false,
                      disabled = DoneColorOff, disabledTooltip = "Disable Completed Color",
                      requireState = "disabled",
                      getValue = ColorGetter(DONE_KEYS, DONE_DEFAULT), setValue = ColorSetter(DONE_KEYS) },
                    { tooltip = "Focused", hasAlpha = false,
                      disabled = FocusColorOff, disabledTooltip = "Disable Focused Color",
                      requireState = "disabled",
                      getValue = ColorGetter(FOCUS_KEYS, FOCUS_DEFAULT), setValue = ColorSetter(FOCUS_KEYS) },
                  } })
            EllesmereUI.BuildInlineCog(colorRow._rightRegion, {
                title = "Quest Status Colors",
                rows = {
                    { type="toggle", label="Disable Completed Color",
                      get=DoneColorOff,
                      set=function(v)
                          Set("hideCompletedColor", v); RefreshAll(); EllesmereUI:RefreshPage()
                      end },
                    { type="toggle", label="Disable Focused Color",
                      get=FocusColorOff,
                      set=function(v)
                          Set("hideFocusColor", v); RefreshAll(); EllesmereUI:RefreshPage()
                      end },
                },
            })
            y = y - h

            local titleSizeCfg = { type="slider", text="Title Text Size",
                  min = 8, max = 24, step = 1,
                  getValue=function() return Cfg("titleFontSize") or 12 end,
                  setValue=function(v) Set("titleFontSize", v); RefreshAll() end }
            local objSizeCfg = { type="slider", text="Objective Text Size",
                  min = 8, max = 24, step = 1,
                  getValue=function() return Cfg("objectiveFontSize") or 10 end,
                  setValue=function(v) Set("objectiveFontSize", v); RefreshAll() end }

            -- WoW Forever's two pages and the EUI tracker's page on retail;
            -- Blizzard's tracker's page on retail keeps the plain rows below
            -- (the skin leaves Blizzard's tracker's title colors alone there).
            if FOREVER or EUI_TAB then
                -- Title Difficulty Colors | Title Text Size. The toggle is the
                -- game's own showQuestDifficultyColor option (EQT.TitleDifficultyOn),
                -- which Blizzard's tracker and quest log follow and the custom
                -- tracker reads; its inline swatch, the Title Color, greys out
                -- while it is on.
                local r
                r, h = W:DualRow(parent, y,
                    { type="toggle", text="Title Difficulty Colors",
                      tooltip="This is the game's own option, so the quest log follows it.",
                      disabled=EUI_ONLY, disabledTooltip=OFF_TIP,
                      getValue=function() return EQT.TitleDifficultyOn() end,
                      setValue=function(v)
                          EllesmereUI.SetCVar("showQuestDifficultyColor", v and "1" or "0", "EllesmereUIQuestTracker")
                          RefreshAll(); EllesmereUI:RefreshPage()
                      end },
                    titleSizeCfg)
                EllesmereUI.BuildInlineSwatches(r._leftRegion, {
                    { tooltip = "Title Color", hasAlpha = false,
                      getValue = ColorGetter(TITLE_KEYS, TITLE_DEFAULT),
                      setValue = ColorSetter(TITLE_KEYS) },
                }, { disabled = EQT.TitleDifficultyOn,
                     disabledTooltip = "Title Difficulty Colors", requireState = "disabled" })
                y = y - h

                -- Color Objectives by Progress (+ cog: its three color stops, and
                -- Dim Completed Objectives at the bottom) | Objective Text Size.
                -- The cog opens with progress colors off too: only the stops grey.
                -- Dim Completed Objectives is one slider, a view over the old
                -- toggle and opacity (objDimCompleted, objDimAlpha 10..100): its
                -- amount is 100 - the opacity, 0 = the toggle off (the opacity
                -- kept), so no saved setting changes.
                r, h = W:DualRow(parent, y,
                    { type="toggle", text="Color Objectives by Progress",
                      disabled=EUI_ONLY, disabledTooltip=OFF_TIP,
                      getValue=function() return Cfg("objProgressColor") or false end,
                      setValue=function(v) Set("objProgressColor", v); RefreshAll(); EllesmereUI:RefreshPage() end },
                    objSizeCfg)
                local function ProgressOff() return not Cfg("objProgressColor") end
                local function Stop(label, name)
                    local d = EQT.OBJ_STOPS[name]
                    local kr, kg, kb = "obj" .. name .. "R", "obj" .. name .. "G", "obj" .. name .. "B"
                    return { type="colorpicker", label=label,
                        disabled=ProgressOff,
                        disabledTooltip="Requires Color Objectives by Progress.", rawTooltip=true,
                        get=function() return Cfg(kr) or d[1], Cfg(kg) or d[2], Cfg(kb) or d[3] end,
                        set=function(cr, cg, cb)
                            EllesmereUI._PickerKeys(DB(), nil, kr, kg, kb)
                            Set(kr, cr); Set(kg, cg); Set(kb, cb); RefreshAll()
                        end }
                end
                EllesmereUI.BuildInlineCog(r._leftRegion, {
                    disabled = EUI_ONLY, disabledTooltip = OFF_TIP,
                    title = "Objective Colors",
                    rows = {
                        Stop("Start Color", "Start"),
                        Stop("Halfway Color", "Mid"),
                        Stop("End Color", "End"),
                        { type="slider", label="Dim Completed Objectives", min=0, max=90, step=5,
                          get=function()
                              if not Cfg("objDimCompleted") then return 0 end
                              return 100 - (Cfg("objDimAlpha") or 45)
                          end,
                          set=function(v)
                              if v <= 0 then
                                  Set("objDimCompleted", false)
                              else
                                  Set("objDimCompleted", true)
                                  Set("objDimAlpha", 100 - v)
                              end
                              RefreshAll()
                          end },
                    },
                })
                y = y - h
            else
                -- Title Color | Title Text Size, then Objective Text Size.
                local r
                r, h = W:DualRow(parent, y, { type="label", text="Title Color" }, titleSizeCfg)
                EllesmereUI.PrebuildSwatchCapture(r._leftRegion, ColorGetter(TITLE_KEYS, TITLE_DEFAULT), ColorSetter(TITLE_KEYS))
                if not EllesmereUI._prebuilding then
                    local sw, swRefresh = EllesmereUI.BuildColorSwatch(
                        r._leftRegion, r:GetFrameLevel() + 3, ColorGetter(TITLE_KEYS, TITLE_DEFAULT), ColorSetter(TITLE_KEYS),
                        false, EllesmereUI.INLINE_SWATCH_SIZE)
                    PP.Point(sw, "RIGHT", r._leftRegion, "RIGHT", -20, 0)
                    EllesmereUI.RegisterWidgetRefresh(function() swRefresh() end)
                end
                y = y - h
                _, h = W:DualRow(parent, y, objSizeCfg, BLANK()); y = y - h
            end

            y = y - 10
        end

        -----------------------------------------------------------------------
        -- LAYOUT (the EUI page, right below Display): the EUI tracker's size,
        -- growth, scrollbar and spacing, greyed while it is not the tracker in
        -- use.
        -----------------------------------------------------------------------
        local function BuildLayout()
            _, h = W:SectionHeader(parent, "LAYOUT", y); y = y - h

            -- Width | Max Height (also the mover's size rows in Unlock Mode)
            local wMin, wMax, hMin, hMax = EQT.CustomSizeRange()
            local function ApplySize()
                if EQT.SyncPosition then EQT.SyncPosition() end
            end
            _, h = W:DualRow(parent, y,
                { type="slider", text="Width",
                  min = wMin, max = wMax, step = 1,
                  disabled=Off, disabledTooltip=OFF_TIP,
                  -- Only while the list keeps Blizzard's tracker's left edge and
                  -- the room from there is below the Width (EQT.ListWidth, retail),
                  -- with the way out: copy a preset layout, or move the list.
                  tooltip=function()
                      if Off() or EQT.ListWidth() >= (Cfg("customWidth") or 260) then return nil end
                      local tip = EllesmereUI.L("Limited to the space between Blizzard's quest tracker and the screen edge.") .. "\n"
                      if EQT.Following() == true then
                          return tip .. EllesmereUI.L("Your Edit Mode layout is a Blizzard preset.") .. "\n"
                              .. EllesmereUI.L("Copy it in Edit Mode to move the quest tracker with Unlock Mode.")
                      end
                      return tip .. EllesmereUI.L("Move the quest tracker in Unlock Mode to use its full width.")
                  end,
                  getValue=function() return Cfg("customWidth") or 260 end,
                  setValue=function(v) Set("customWidth", v); ApplySize() end },
                { type="slider", text="Max Height",
                  min = hMin, max = hMax, step = 1,
                  -- On a preset Edit Mode layout the list takes Blizzard's
                  -- tracker's height (EQT.Following, retail).
                  disabled=function() return Off() or EQT.Following() == true end,
                  disabledTooltip=function()
                      if not Off() and EQT.Following() == true then return "Controlled in Blizzard Edit Mode" end
                      return OFF_TIP
                  end,
                  rawTooltip=function() return not Off() and EQT.Following() == true end,
                  cmpShown=function() return EQT.Following() ~= true end,
                  getValue=function() return Cfg("customMaxHeight") or 450 end,
                  setValue=function(v) Set("customMaxHeight", v); ApplySize() end })
            y = y - h


            -- Grow Direction | Scrollbar
            _, h = W:DualRow(parent, y,
                { type="dropdown", text="Grow Direction",
                  values = { DOWN = "Down", UP = "Up" },
                  order  = { "DOWN", "UP" },
                  disabled=Off, disabledTooltip=OFF_TIP,
                  getValue=function() return Cfg("customGrowUp") and "UP" or "DOWN" end,
                  setValue=function(v) EQT.SetCustomGrowUp(v == "UP") end },
                { type="dropdown", text="Scrollbar",
                  values = { always = "Always", hover = "Hovered", hidden = "Hidden" },
                  order  = { "always", "hover", "hidden" },
                  disabled=Off, disabledTooltip=OFF_TIP,
                  getValue=function() return Cfg("customScrollbar") or "always" end,
                  setValue=function(v) Set("customScrollbar", v); RefreshAll() end })
            y = y - h


            -- Quest Spacing | Objective Spacing
            _, h = W:DualRow(parent, y,
                { type="slider", text="Quest Spacing",
                  min = 0, max = 20, step = 1,
                  disabled=Off, disabledTooltip=OFF_TIP,
                  getValue=function() return Cfg("customQuestSpacing") or 4 end,
                  setValue=function(v) Set("customQuestSpacing", v); RefreshAll() end },
                { type="slider", text="Objective Spacing",
                  min = 0, max = 10, step = 1,
                  disabled=Off, disabledTooltip=OFF_TIP,
                  getValue=function() return Cfg("customObjSpacing") or 1 end,
                  setValue=function(v) Set("customObjSpacing", v); RefreshAll() end })
            y = y - h


            y = y - 10
        end

        -----------------------------------------------------------------------
        -- QUEST LIST (the EUI page): the EUI tracker's own rows, greyed while
        -- it is not the tracker in use.
        -----------------------------------------------------------------------
        local function BuildQuestList()
            _, h = W:SectionHeader(parent, "QUEST LIST", y); y = y - h

            -- A quest click always opens Quest Details (owner 2026-11-29: the
            -- Quest Click choice is gone; Ctrl-click and the title's arrow fold),
            -- and every quest has its focus button (the Quest Focus choice is
            -- gone too; a saved one is never read).
            -- Group Quests by Zone (+ zone header color) | Zone Text Size.
            -- With no color pick the headers follow the header text's color, so
            -- the lit swatch is the one they show now.
            local zoneRow
            zoneRow, h = W:DualRow(parent, y,
                { type="toggle", text="Group Quests by Zone",
                  disabled=Off, disabledTooltip=OFF_TIP,
                  getValue=function() return Cfg("customGroupByZone") ~= false end,
                  setValue=function(v) Set("customGroupByZone", v); RefreshAll(); EllesmereUI:RefreshPage() end },
                { type="slider", text="Zone Text Size",
                  min = 8, max = 24, step = 1,
                  disabled=Off, disabledTooltip=OFF_TIP,
                  getValue=function() return Cfg("customZoneFontSize") or 13 end,
                  setValue=function(v) Set("customZoneFontSize", v); RefreshAll() end })
            local function ZoneAccent() return (select(4, EQT.CustomZoneRGB())) end
            local function PickZone(accent)
                local was = Cfg("customZoneUseAccent")
                Set("customZoneUseAccent", accent)
                EQT.RefreshCustom()
                if was ~= accent then EllesmereUI:RefreshPage() end
            end
            EllesmereUI.BuildInlineSwatches(zoneRow._leftRegion, {
                { tooltip = "Custom Colored", hasAlpha = false,
                  getValue = function()
                      if Cfg("customZoneUseAccent") == nil and not ZoneAccent() then
                          local r, g, b = EQT.CustomZoneRGB()
                          return r, g, b
                      end
                      return Cfg("customZoneR") or 1, Cfg("customZoneG") or 1, Cfg("customZoneB") or 1
                  end,
                  setValue = function(r, g, b)
                      EllesmereUI._PickerKeys(EQT.DB(), EQT.RefreshCustom, "customZoneR", "customZoneG", "customZoneB", "customZoneUseAccent")
                      Set("customZoneR", r); Set("customZoneG", g); Set("customZoneB", b)
                      PickZone(false)
                  end,
                  onClick = function(self)
                      if ZoneAccent() then PickZone(false); return end
                      if self._eabOrigClick then self._eabOrigClick(self) end
                  end,
                  refreshAlpha = function() return ZoneAccent() and 0.3 or 1 end },
                { tooltip = "Accent Colored", hasAlpha = false,
                  getValue = function() return EllesmereUI.ResolveActiveAccent() end,
                  setValue = function() end,
                  onClick = function() PickZone(true) end,
                  refreshAlpha = function() return ZoneAccent() and 1 or 0.3 end },
            }, { disabled = function() return Off() or Cfg("customGroupByZone") == false end,
                 disabledTooltip = function() return Off() and OFF_TIP or "Group Quests by Zone" end })
            y = y - h

            -- Wrap Text (the two wrap toggles as one checkbox dropdown, each
            -- entry over its old key) | Quest Item Buttons
            local wrapRow
            wrapRow, h = W:DualRow(parent, y,
                { type="dropdown", text="Wrap Text",
                  disabled=Off, disabledTooltip=OFF_TIP,
                  values={ __placeholder = "..." }, order={ "__placeholder" },
                  getValue=function() return "__placeholder" end,
                  setValue=function() end },
                { type="toggle", text="Quest Item Buttons",
                  tooltip="Buttons stay where they are until combat ends.",
                  disabled=Off, disabledTooltip=OFF_TIP,
                  getValue=function() return Cfg("customItemButtons") or false end,
                  setValue=function(v) Set("customItemButtons", v); RefreshAll() end })
            local WRAP_ITEMS = {
                { key = "customWrapTitles", label = "Quest Names" },
                { key = "customWrapObjectives", label = "Objectives" },
            }
            local function WrapOn(key) return Cfg(key) ~= false end
            -- Compare Profiles reads the boxes here; the dropdown lends its setter.
            EllesmereUI.CompareCheckItems(wrapRow._leftRegion, "Wrap Text", WRAP_ITEMS, WrapOn)
            if not EllesmereUI._prebuilding then
                local rgn = wrapRow._leftRegion
                if rgn._control then rgn._control:Hide() end
                local wrapDD, wrapDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                    rgn, 210, rgn:GetFrameLevel() + 2, WRAP_ITEMS,
                    WrapOn,
                    function(key, v) Set(key, v and true or false); RefreshAll() end,
                    nil, nil, nil, nil, nil, { undo = true, disabled = Off, disabledTooltip = OFF_TIP })
                PP.Point(wrapDD, "RIGHT", rgn, "RIGHT", -20, 0)
                rgn._control = wrapDD
                rgn._lastInline = nil
                EllesmereUI.RegisterWidgetRefresh(wrapDDRefresh)
            end
            y = y - h

            -- Flash Objective Updates | Collapse Completed Quests
            _, h = W:DualRow(parent, y,
                { type="toggle", text="Flash Objective Updates",
                  disabled=Off, disabledTooltip=OFF_TIP,
                  getValue=function() return Cfg("customFlashUpdates") or false end,
                  setValue=function(v) Set("customFlashUpdates", v); RefreshAll() end },
                { type="toggle", text="Collapse Completed Quests",
                  disabled=Off, disabledTooltip=OFF_TIP,
                  getValue=function() return Cfg("customCollapseCompleted") or false end,
                  setValue=function(v) Set("customCollapseCompleted", v); RefreshAll() end })
            y = y - h

            -- Quest Icons (owner 2026-11-29; its own key, not Blizzard's
            -- tracker's Show Quest Icons): None / Blizzard (the default) /
            -- Map Style / Dynamic (the progress ring) | Quest Click Behavior (owner
            -- 2026-12-01; its own key, customQuestClick, so a saved choice of
            -- the removed Quest Click is never read): Open Quest Details /
            -- Open Quest Log (the default; through Blizzard's header, out of
            -- combat).
            _, h = W:DualRow(parent, y,
                { type="dropdown", text="Quest Icons",
                  tooltip="Dynamic fills each quest's ring with its progress.",
                  disabled=Off, disabledTooltip=OFF_TIP,
                  values={ none = "None", blizzard = "Blizzard", map = "Map Style", dynamic = "Dynamic" },
                  order={ "none", "blizzard", "map", "dynamic" },
                  getValue=function() return Cfg("customQuestIcons") or "blizzard" end,
                  setValue=function(v) Set("customQuestIcons", v); RefreshAll() end },
                { type="dropdown", text="Quest Click Behavior",
                  tooltip="Open Quest Log works out of combat only.",
                  disabled=Off, disabledTooltip=OFF_TIP,
                  values={ details = "Open Quest Details", log = "Open Quest Log" },
                  order={ "details", "log" },
                  getValue=function() return Cfg("customQuestClick") or "log" end,
                  setValue=function(v) Set("customQuestClick", v); RefreshAll() end })
            y = y - h

            -- Target Buttons | Target Priority (WoW Forever, whose kill
            -- objectives name their mob)
            if FOREVER then
                _, h = W:DualRow(parent, y,
                    { type="toggle", text="Target Buttons",
                      tooltip="Adds a crosshair beside kill objectives. Click it to target that mob.",
                      disabled=Off, disabledTooltip=OFF_TIP,
                      getValue=function() return Cfg("customTargetButtons") or false end,
                      setValue=function(v) Set("customTargetButtons", v); RefreshAll(); EllesmereUI:RefreshPage() end },
                    { type="dropdown", text="Target Priority",
                      tooltip="Alive, Then Dead: a corpse only if no living mob is found.\nAlive Only: never a corpse.\nClosest: dead or alive.\n\nNeeds enemy nameplates. In combat, only the closest mob is checked.",
                      disabled=function() return Off() or not Cfg("customTargetButtons") end,
                      disabledTooltip=function() return Off() and OFF_TIP or "Target Buttons" end,
                      values={ first = "Alive, Then Dead", living = "Alive Only", any = "Closest" },
                      order={ "first", "living", "any" },
                      getValue=function() return Cfg("customTargetPick") or "first" end,
                      setValue=function(v) Set("customTargetPick", v); RefreshAll() end })
                y = y - h
            end

            y = y - 10
        end

        -----------------------------------------------------------------------
        -- TRACKING (the EUI page on both clients, Blizzard's page on WoW
        -- Forever): sorting, filters, zone auto-track, the progress
        -- announcements and sounds. Blizzard's page: sorting and
        -- filters edit the watch list (filtered quests are untracked and come
        -- back once they pass again) and wait behind the Experimental Quest
        -- Tools switch, which warns before it turns on. The EUI page: the
        -- tracker sorts and filters its own list, so it needs no switch and
        -- also sorts by Distance.
        -----------------------------------------------------------------------
        local function BuildTracking()
            _, h = W:SectionHeader(parent, "TRACKING", y); y = y - h
            -- The rows change nothing while the map is open (watch list edits wait
            -- for it to close, CanEditWatches), so the note says so up front.
            if not EUI_TAB then
                y = EllesmereUI.BuildNoteRow(parent, y,
                    "Sorting, filtering and auto-tracking don't update while the map or quest log is open, in combat or in dungeons. Close the map to apply them.",
                    { banner = true })
            end

            local ApplyWatches, ApplyProgress = EQT.ApplyQuestWatches, EQT.ApplyQuestProgress
            -- Quest Log Order is the base sort mode (a saved "default", the retired
            -- Blizzard order mode, reads as it, as does Distance on Blizzard's page).
            local function SortModeCfg()
                local m = Cfg("questSortMode")
                if m == nil or m == "default" then return "log" end
                if m == "distance" and not EUI_TAB then return "log" end
                return m
            end
            -- Section gate: Sort Quests, Filter Quests and Auto Track Zone Quests are
            -- built only while Experimental Quest Tools is on; turning it on or off
            -- rebuilds the page. The progress rows always show.
            local toolsOn = EUI_TAB or Cfg("questWatchExperimental") == true
            local function FilterRow(key, label)
                return { type="toggle", label=label,
                    get=function() return Cfg(key) or false end,
                    set=function(v) Set(key, v); ApplyWatches() end }
            end

            local sndValues, sndOrder = EllesmereUI.BuildSoundDropdownValues(EQT.Sounds())
            -- Preview through the module so the peon FileDataIDs play correctly.
            sndValues._menuOpts.iconOnClick = EQT.PlaySoundKey
            local announceCfg = { type="toggle", text="Announce Progress",
                  tooltip="Posts completed objectives to party chat. Never in raids.",
                  getValue=function() return Cfg("announceProgress") or false end,
                  setValue=function(v) Set("announceProgress", v); ApplyProgress() end }
            local objSoundCfg = { type="dropdown", text="Objective Complete Sound", values=sndValues, order=sndOrder,
                  getValue=function() return Cfg("soundObjective") or "none" end,
                  setValue=function(v) Set("soundObjective", v); ApplyProgress() end }
            local questSoundCfg = { type="dropdown", text="Quest Complete Sound", values=sndValues, order=sndOrder,
                  getValue=function() return Cfg("soundQuest") or "none" end,
                  setValue=function(v) Set("soundQuest", v); ApplyProgress() end }
            local sortCfg = { type="dropdown", text="Sort Quests",
                  values = { log = "Quest Log Order", zone = "Zone", level = "Level",
                             name = "Name", progress = "Progress", type = "Quest Type",
                             distance = EUI_TAB and "Distance" or nil },
                  order  = { "log", "zone", "level", "name", "progress", "type", EUI_TAB and "distance" or nil },
                  getValue=SortModeCfg,
                  setValue=function(v) Set("questSortMode", v); ApplyWatches() end }
            local filterCfg = { type="toggle", text="Filter Quests",
                  tooltip="Untracks quests that match the cog's filters.",
                  getValue=function() return Cfg("filterEnabled") or false end,
                  setValue=function(v) Set("filterEnabled", v); ApplyWatches(); EllesmereUI:RefreshPage() end }
            local autoCfg = { type="toggle", text="Auto Track Zone Quests",
                  getValue=function() return Cfg("autoTrackZone") or false end,
                  setValue=function(v) Set("autoTrackZone", v); ApplyWatches() end }
            local function SortCog(rgn)
                EllesmereUI.BuildInlineCog(rgn, {
                    disabled = EUI_ONLY, disabledTooltip = OFF_TIP,
                    title = "Sort Settings",
                    rows = {
                        { type="dropdown", label="Completed Quests",
                          values = { mixed = "Mixed In", top = "Top", bottom = "Bottom" },
                          order  = { "mixed", "top", "bottom" },
                          get=function() return Cfg("questSortCompleted") or "mixed" end,
                          set=function(v) Set("questSortCompleted", v); ApplyWatches() end },
                        { type="dropdown", label="Then By",
                          values = { none = "None", zone = "Zone", level = "Level", name = "Name",
                                     progress = "Progress", type = "Quest Type",
                                     distance = EUI_TAB and "Distance" or nil },
                          order  = { "none", "zone", "level", "name", "progress", "type", EUI_TAB and "distance" or nil },
                          disabled=function() return SortModeCfg() == "log" end,
                          disabledTooltip="Requires Sort Quests set to something other than Quest Log Order.", rawTooltip=true,
                          get=function()
                              local m = Cfg("questSortThenBy") or "none"
                              if m == "distance" and not EUI_TAB then return "none" end
                              return m
                          end,
                          set=function(v) Set("questSortThenBy", v); ApplyWatches() end },
                    },
                })
            end
            local function FilterCog(rgn)
                -- The header button turns Filter Quests on and off, so the filters
                -- count as in use while it shows.
                local function NoFilters() return not Cfg("filterEnabled") and not Cfg("filterHeaderToggle") end
                local rows = {
                    FilterRow("filterZone", "Current Zone Only"),
                    FilterRow("filterCompleted", "Hide Completed Quests"),
                    FilterRow("filterTrivial", "Hide Low Level Quests"),
                    FilterRow("filterRepeatable", "Hide Daily & Weekly Quests"),
                }
                for _, r in ipairs(rows) do r.disabled, r.disabledTooltip = NoFilters, "Filter Quests" end
                rows[#rows + 1] = FilterRow("filterHeaderToggle", "Show Toggle on Quests Header")
                -- Show All Quests is the EUI tracker's own and needs no filter: the
                -- cog stays open for it.
                if EUI_TAB then
                    local all = FilterRow("customShowAllQuests", "Show All Quests")
                    all.tooltip = "Lists every quest in your quest log. Filters still apply."
                    all.disabled, all.disabledTooltip = Off, OFF_TIP
                    table.insert(rows, 1, all)
                end
                EllesmereUI.BuildInlineCog(rgn, {
                    disabled = function()
                        if EUI_TAB and CUSTOM then return false end
                        return (EUI_ONLY and Off()) or NoFilters()
                    end,
                    disabledTooltip = function() return (EUI_ONLY and Off()) and OFF_TIP or "Filter Quests" end,
                    title = "Filter Settings",
                    rows = rows,
                })
            end

            if EUI_TAB then
                if EUI_ONLY then
                    for _, cfg in ipairs({ sortCfg, filterCfg, autoCfg, announceCfg, objSoundCfg, questSoundCfg }) do
                        cfg.disabled, cfg.disabledTooltip = EUI_ONLY, OFF_TIP
                    end
                end
                -- Sort Quests (+ completed placement cog) | Filter Quests (+ filters cog)
                row, h = W:DualRow(parent, y, sortCfg, filterCfg)
                SortCog(row._leftRegion)
                FilterCog(row._rightRegion)
                y = y - h
                -- Auto Track Zone Quests | Announce Progress, then the two sounds.
                _, h = W:DualRow(parent, y, autoCfg, announceCfg);  y = y - h
                _, h = W:DualRow(parent, y, objSoundCfg, questSoundCfg);  y = y - h
            else
                local expRgn  -- the row region, for the confirm's undo step
                local expCfg = { type="toggle", text="Experimental Quest Tools",
                      tooltip="Unlocks sorting, filtering and zone auto-tracking.",
                      getValue=function() return Cfg("questWatchExperimental") == true end,
                      cmpAsks=function(v) return v == true end,
                      setValue=function(v)
                          if not v then
                              Set("questWatchExperimental", false)
                              ApplyWatches(); EllesmereUI:RefreshPage(true)
                              return
                          end
                          -- Saved only once the warning is confirmed.
                          EllesmereUI:ShowConfirmPopup({
                              title       = EllesmereUI.L("Experimental Feature"),
                              message     = EllesmereUI.L("Quest sorting, filtering and zone auto-tracking are experimental and may cause occasional Lua errors. If you run into one, type /reload or turn this option off."),
                              confirmText = EllesmereUI.L("Enable"),
                              cancelText  = EllesmereUI.L("Cancel"),
                              -- Enable records the write as its own step; the
                              -- click itself wrote nothing.
                              undoOwnStep = expRgn and true or nil,
                              onConfirm   = function()
                                  local function Enable()
                                      Set("questWatchExperimental", true)
                                      ApplyWatches(); EllesmereUI:RefreshPage(true)
                                  end
                                  if expRgn then
                                      EllesmereUI._UndoDo(expRgn, nil, nil, true, ApplyWatches, Enable)
                                  else
                                      Enable()
                                  end
                              end,
                              onCancel    = function() EllesmereUI:RefreshPage() end,
                          })
                      end }
                if not toolsOn then
                    -- Experimental Quest Tools | Announce Progress, then the two sounds.
                    row, h = W:DualRow(parent, y, expCfg, announceCfg);  y = y - h
                    expRgn = row._leftRegion
                    _, h = W:DualRow(parent, y, objSoundCfg, questSoundCfg);  y = y - h
                else
                    -- Experimental Quest Tools | Sort Quests (+ completed placement cog)
                    row, h = W:DualRow(parent, y, expCfg, sortCfg)
                    expRgn = row._leftRegion
                    SortCog(row._rightRegion)
                    y = y - h
                    -- Filter Quests (+ filters cog) | Auto Track Zone Quests
                    row, h = W:DualRow(parent, y, filterCfg, autoCfg)
                    FilterCog(row._leftRegion)
                    y = y - h
                    -- Announce Progress | Objective Complete Sound, then Quest Complete Sound
                    _, h = W:DualRow(parent, y, announceCfg, objSoundCfg);  y = y - h
                    _, h = W:DualRow(parent, y, questSoundCfg, BLANK());  y = y - h
                end
            end

            y = y - 10
        end

        -----------------------------------------------------------------------
        -- EXTRAS: auto accept and turn in, the quest item hotkey (it uses the
        -- quest log, not a tracker) and Wowhead Quest Links. Both pages.
        -----------------------------------------------------------------------
        local function BuildExtras()
            _, h = W:SectionHeader(parent, "EXTRAS", y); y = y - h

            -- undoDeep: the cogs' two Hold Shift toggles switch each other off.
            row, h = W:DualRow(parent, y,
                { type="toggle", text="Auto Accept Quests", undoDeep=true,
                  getValue=function() return Cfg("autoAccept") or false end,
                  setValue=function(v)
                      Set("autoAccept", v)
                      if EQT.SyncAutoQuests then EQT.SyncAutoQuests() end
                  end },
                { type="toggle", text="Auto Turn In Quests", undoDeep=true,
                  getValue=function() return Cfg("autoTurnIn") or false end,
                  setValue=function(v)
                      Set("autoTurnIn", v)
                      if EQT.SyncAutoQuests then EQT.SyncAutoQuests() end
                  end })
            local acceptRows = {
                { type="toggle", label="Prevent Multi Quest Accept",
                  get=function() return Cfg("autoAcceptPreventMulti") ~= false end,
                  set=function(v) Set("autoAcceptPreventMulti", v) end },
                -- Hold Shift to Enable and Hold Shift to Skip are opposites: turning one on turns the other off.
                { type="toggle", label="Hold Shift to Enable",
                  get=function() return Cfg("autoAcceptShiftEnable") == true end,
                  set=function(v)
                      Set("autoAcceptShiftEnable", v)
                      if v then Set("autoAcceptShiftSkip", false) end
                  end },
                { type="toggle", label="Hold Shift to Skip",
                  get=function() return Cfg("autoAcceptShiftSkip") ~= false end,
                  set=function(v)
                      Set("autoAcceptShiftSkip", v)
                      if v then Set("autoAcceptShiftEnable", false) end
                  end },
                { type="toggle", label="Ignore Low Level Quests",
                  get=function() return Cfg("autoAcceptIgnoreTrivial") or false end,
                  set=function(v) Set("autoAcceptIgnoreTrivial", v) end },
            }
            -- WoW Forever has no older expansions to skip.
            if not FOREVER then
                acceptRows[#acceptRows + 1] = { type="toggle", label="Ignore Older Expansion Quests",
                    get=function() return Cfg("autoAcceptIgnoreOldExpansion") or false end,
                    set=function(v) Set("autoAcceptIgnoreOldExpansion", v) end }
            end
            EllesmereUI.BuildInlineCog(row._leftRegion, {
                title = "Auto Accept Settings",
                rows = acceptRows,
            })

            EllesmereUI.BuildInlineCog(row._rightRegion, {
                title = "Auto Turn In Settings",
                rows = {
                    { type="toggle", label="Hold Shift to Enable",
                      get=function() return Cfg("autoTurnInShiftEnable") == true end,
                      set=function(v)
                          Set("autoTurnInShiftEnable", v)
                          if v then Set("autoTurnInShiftSkip", false) end
                      end },
                    { type="toggle", label="Hold Shift to Skip",
                      get=function() return Cfg("autoTurnInShiftSkip") ~= false end,
                      set=function(v)
                          Set("autoTurnInShiftSkip", v)
                          if v then Set("autoTurnInShiftEnable", false) end
                      end },
                    { type="toggle", label="Pick Item Turn-Ins",
                      tooltip="Also turns in repeatable item turn-ins you carry the items for, once you have opened each this session.",
                      get=function() return Cfg("autoTurnInPickItems") == true end,
                      set=function(v) Set("autoTurnInPickItems", v) end },
                },
            })
            y = y - h

            -- Quest Item Hotkey row
            local kbRow
            kbRow, h = W:DualRow(parent, y,
                { type="label", text="" },
                { type="toggle", text="Wowhead Quest Links",
                    tooltip="Adds a copyable link to quests' right-click menu.",
                    getValue=function() return Cfg("wowheadQuestLinks") == true end,
                    setValue=function(v)
                        Set("wowheadQuestLinks", v)
                        EQT.ApplyQuestLinks()
                        EllesmereUI:RefreshPage()
                    end })
            EllesmereUI.BuildInlineCog(kbRow._rightRegion, {
                title = "Wowhead Link Settings",
                disabled = function() return not Cfg("wowheadQuestLinks") end,
                disabledTooltip = "Wowhead Quest Links",
                rows = {
                    { type="toggle", label="Use Client Language",
                      get=function() return Cfg("wowheadQuestClientLanguage") == true end,
                      set=function(v) Set("wowheadQuestClientLanguage", v) end },
                    { type="toggle", label="Jump to Comments",
                      get=function() return Cfg("wowheadQuestComments") == true end,
                      set=function(v) Set("wowheadQuestComments", v) end },
                },
            })
            if not EllesmereUI._prebuilding then
                local rgn = kbRow._leftRegion
                local SIDE_PAD = 20

                local label = EllesmereUI.MakeFont(rgn, 14, nil,
                    EllesmereUI.TEXT_WHITE_R, EllesmereUI.TEXT_WHITE_G, EllesmereUI.TEXT_WHITE_B)
                PP.Point(label, "LEFT", rgn, "LEFT", SIDE_PAD, 0)
                label:SetText(EllesmereUI.L("Quest Item Hotkey"))

                local kbBtn, refresh = EllesmereUI.BuildKeybindButton(rgn, {
                    w = 120, h = 26, pp = PP, level = 5,
                    get = function() return Cfg("questItemHotkey") end,
                    set = function(v)
                        Set("questItemHotkey", v)
                        if EQT.ApplyQuestItemHotkey then EQT.ApplyQuestItemHotkey() end
                    end,
                })
                PP.Point(kbBtn, "RIGHT", rgn, "RIGHT", -SIDE_PAD, 0)
                EllesmereUI.RegisterWidgetRefresh(refresh)
            end
            y = y - h
        end

        -- The EUI page: Display, Layout, Quest Text, Quest List, Tracking, Extras.
        -- Blizzard's page: Display, Tracking (WoW Forever), Quest Text (none
        -- under a stock style), Extras.
        BuildDisplay()
        if EUI_TAB then
            BuildLayout()
            BuildQuestText()
            BuildQuestList()
            BuildTracking()
        else
            if FOREVER then BuildTracking() end
            if not STOCK then BuildQuestText() end
        end
        BuildExtras()

        return math.abs(y)
    end

    _G._EBS_BuildQuestTrackerPage = BuildPage

    EllesmereUI:RegisterModule("EllesmereUIQuestTracker", {
        title       = "Quest Tracker",
        description = "Blizzard tracker skin, visibility rules, auto-accept/turn-in, quest-item hotkey.",
        -- The EUI tracker's page first, then Blizzard's (the one-page
        -- layout's identity, relabelled).
        pages       = { PAGE_EUI, PAGE_BLIZZ },
        tabLabels   = { [PAGE_BLIZZ] = "Blizzard Quest Tracker" },
        -- A Spec or Conditional Override entry saved under the old one-page
        -- layout's CUSTOM TRACKER section is listed, and opened by Go to
        -- Setting, on the EUI page that holds its row (EUI_NS.EntryPage).
        movedSections = { [PAGE_BLIZZ] = { ["CUSTOM TRACKER"] = PAGE_EUI } },
        buildPage   = function(pageName, p, yOffset) return BuildPage(pageName, p, yOffset) end,
        -- Title Difficulty Colors
        resetGame = function() EllesmereUI.ResetCVar("showQuestDifficultyColor", "EllesmereUIQuestTracker") end,
        onReset = function()
            local d = _G._EQT_DB
            if d and d.ResetProfile then d:ResetProfile() end
            RefreshAll()
            EllesmereUI:InvalidatePageCache()
        end,
    })

    SLASH_EQTOPTS1 = "/eqtopts"
    SlashCmdList.EQTOPTS = function()
        if InCombatLockdown and InCombatLockdown() then return end
        EllesmereUI:ShowModule("EllesmereUIQuestTracker")
    end
end)
-- LoadOnDemand: this addon loads after PLAYER_LOGIN, so the event above will never fire; run the init now.
if IsLoggedIn() then initFrame:GetScript("OnEvent")(initFrame) end
