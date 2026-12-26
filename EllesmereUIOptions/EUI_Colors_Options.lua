if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Colors_Options.lua -- Appearance > Colors. It registers nothing: the
--  Appearance module (EUI_Appearance_Options.lua) dispatches its builder.
--  The accent row (UI Accent Color | EUI Options Theme), then one row per
--  palette (Class, Power, Class Resource Colors): its swatches, each named
--  on hover (a color changed from its default offers Reset to Default above
--  its color picker), and its cog with the palette's Apply to All Profiles
--  and Pull Colors From. On WoW Forever only its classes, powers and class
--  resource show. Dark Mode sits on the Bars tab (EUI_Appearance_Bars.lua).
-------------------------------------------------------------------------------
local PP = EllesmereUI.PanelPP

-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host are reset and dressed again by the next build instead of made anew;
-- elsewhere this is CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

---------------------------------------------------------------------------
--  Colors Page
---------------------------------------------------------------------------
local CLASS_ORDER = EllesmereUI.CLASS_TOKEN_ORDER
local CLASS_LABELS = {
    WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter",
    ROGUE = "Rogue", PRIEST = "Priest", DEATHKNIGHT = "Death Knight",
    SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock",
    MONK = "Monk", DRUID = "Druid", DEMONHUNTER = "Demon Hunter",
    EVOKER = "Evoker",
}
local POWER_LABELS = {
    MANA = "Mana", RAGE = "Rage", FOCUS = "Focus", ENERGY = "Energy",
    RUNIC_POWER = "Runic Power", LUNAR_POWER = "Astral Power",
    INSANITY = "Insanity", MAELSTROM = "Maelstrom", FURY = "Fury",
    PAIN = "Pain", EBON_MIGHT = "Ebon Might",
}
local RESOURCE_LABELS = {
    ComboPoints = "Combo Points", HolyPower = "Holy Power",
    Chi = "Chi", SoulShards = "Soul Shards",
    ArcaneCharges = "Arcane Charges", Essence = "Essence",
    Runes = "Runes",
    SoulFragments = "Soul Fragments",
}
local GRADIENT_DIR_VALUES = {
    ["HORIZONTAL"] = "Left to Right",
    ["HORIZONTAL_REV"] = "Right to Left",
    ["VERTICAL"] = "Top to Bottom",
    ["VERTICAL_REV"] = "Bottom to Top",
}
local GRADIENT_DIR_ORDER = { "HORIZONTAL", "HORIZONTAL_REV", "VERTICAL", "VERTICAL_REV" }

-- WoW Forever has nine classes, four power types (hunter pets keep Focus) and
-- two class resources, Combo Points (Rogue, Druid in Cat Form) and the Buff
-- Stack Bar's Buff Stacks: the palettes and the preview show only those there.
local IS_FOREVER = EllesmereUI.IS_FOREVER == true
local FOREVER_POWERS = { MANA = true, RAGE = true, FOCUS = true, ENERGY = true }
local FOREVER_RESOURCES = { ComboPoints = true, BuffStacks = true }
-- A standalone build shows the palettes its module draws from, and the
-- darkening it reads where it has no Dark Mode (whose cog holds it elsewhere).
local HAS_POWER, HAS_RESOURCE = EllesmereUI._Offers("power"), EllesmereUI._Offers("resource")
local DARKEN = EllesmereUI._IS_STANDALONE and EllesmereUI._Offers("darken")
local function ClassShown(token)
    return not IS_FOREVER or EllesmereUI.FOREVER_CLASS_SPEC[token] ~= nil
end

-------------------------------------------------------------------------------
--  The Colors preview: the player's power and class resource colors and the
--  UI accent, as the modules draw them now (no class colors: the palette rows
--  below name and show every one; owner 2026-11-30, the dev's feedback). On
--  the look engine's preview host (registered at the first page build: this
--  file loads before the engine), built once a session and repainted only
--  when a color it shows changed.
-------------------------------------------------------------------------------
local COLORS_PV = "colors"
local pvColors = { groups = {} }
-- The class resource a class's preview pips show.
local PREVIEW_RESOURCE = {
    ROGUE = "ComboPoints", DRUID = "ComboPoints", PALADIN = "HolyPower", WARLOCK = "SoulShards",
    MONK = "Chi", DEATHKNIGHT = "Runes", EVOKER = "Essence", MAGE = "ArcaneCharges",
    DEMONHUNTER = "SoulFragments", SHAMAN = "MaelstromWeapon", HUNTER = "TipOfTheSpear",
    WARRIOR = "WhirlwindStacks",
}
local PV_BAR_W, PV_BAR_H, PV_PIP_W, PV_PIP_H, PV_PIP_GAP = 150, 12, 22, 8, 3

-- The effective color, as the palette rows read it.
local function PreviewPowerColor(pk)
    local db = EllesmereUI.GetCustomColorsDB()
    local c = (db.power and db.power[pk]) or EllesmereUI.DEFAULT_POWER_COLORS[pk]
    if c then return c.r, c.g, c.b end
    return 0.2, 0.45, 0.9
end

local function BuildColorsPreview(host)
    local PP = EllesmereUI.PanelPP
    local PK = EllesmereUI._Looks.PreviewKit
    local top = -PK.LABEL_H - 2
    pvColors.empty = PK.Host(host)
    local function Group(text, w, h)
        local g = PK.Group(host, text, {})
        g.label:SetText(text)
        g.on = true
        g.w, g.h = w, PK.LABEL_H + 2 + h
        pvColors.groups[#pvColors.groups + 1] = g
        return g
    end
    local function Swatch(parent, w, h, x, y, layer)
        local t = parent:CreateTexture(nil, layer or "ARTWORK")
        t:SetColorTexture(1, 1, 1, 1)
        PP.Size(t, w, h)
        PP.Point(t, "TOPLEFT", parent, "TOPLEFT", x, y)
        return t
    end
    -- The player's power: a bar two thirds full.
    local g
    if HAS_POWER then
        g = Group(EllesmereUI.L("Power Colors"), PV_BAR_W, PV_BAR_H)
        Swatch(g.frame, PV_BAR_W, PV_BAR_H, 0, top, "BACKGROUND"):SetColorTexture(0, 0, 0, 0.5)
        pvColors.fill = Swatch(g.frame, math.floor(PV_BAR_W * 0.64), PV_BAR_H, 0, top)
    end
    -- The player's class resource: five pips, three lit.
    if HAS_RESOURCE then
        g = Group(EllesmereUI.L("Class Resource Colors"), 5 * (PV_PIP_W + PV_PIP_GAP) - PV_PIP_GAP, PV_PIP_H)
    end
    pvColors.pips = {}
    for i = 1, HAS_RESOURCE and 5 or 0 do pvColors.pips[i] = Swatch(g.frame, PV_PIP_W, PV_PIP_H, (i - 1) * (PV_PIP_W + PV_PIP_GAP), top) end
    -- The accent: a switch, an active tab and a button. The switch is the
    -- settings toggle's own pill and knob (on), on a pixel layer
    -- (EllesmereUI.TogglePillFit); the button's outline is rounded as theirs.
    g = Group(EllesmereUI.L("UI Accent Color"), 214, 24)
    local sw = CreateFrame("Frame", nil, g.frame)
    PP.Size(sw, 28, 14)
    PP.Point(sw, "TOPLEFT", g.frame, "TOPLEFT", 0, top - 5)
    local L = EllesmereUI.MakePixelLayer(sw, EllesmereUI.TogglePillFit)
    local layer = L._frame
    local track = layer:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints(layer)
    local knob = layer:CreateTexture(nil, "ARTWORK")
    knob:SetVertexColor(EllesmereUI.TG_KNOB_ON_R, EllesmereUI.TG_KNOB_ON_G, EllesmereUI.TG_KNOB_ON_B, EllesmereUI.TG_KNOB_ON_A)
    L.track, L.knob, L.pad = track, knob, 2
    L.apply = function()
        knob:ClearAllPoints()
        knob:SetPoint("TOPLEFT", layer, "TOPLEFT", L.wp - L.padPx - L.d, -L.padPx)
    end
    L:Fit()
    pvColors.switch = track
    local tab = EllesmereUI.MakeFont(g.frame, 13, nil, 1, 1, 1, 1)
    tab:SetPoint("TOPLEFT", g.frame, "TOPLEFT", 40, top - 4)
    tab:SetText(EllesmereUI.L("Active tab"))
    pvColors.tabLine = g.frame:CreateTexture(nil, "ARTWORK")
    pvColors.tabLine:SetColorTexture(1, 1, 1, 1)
    PP.Height(pvColors.tabLine, 2)
    pvColors.tabLine:SetPoint("TOPLEFT", tab, "BOTTOMLEFT", 0, -3)
    pvColors.tabLine:SetPoint("TOPRIGHT", tab, "BOTTOMRIGHT", 0, -3)
    local btn = CreateFrame("Frame", nil, g.frame)
    PP.Size(btn, 100, 24)
    PP.Point(btn, "TOPLEFT", g.frame, "TOPLEFT", 114, top)
    pvColors.btnText = EllesmereUI.MakeFont(btn, 12, nil, 1, 1, 1, 1)
    pvColors.btnText:SetPoint("CENTER", btn, "CENTER", 0, 0)
    pvColors.btnText:SetText(EllesmereUI.L("Accent button"))
    pvColors.btnBorder = EllesmereUI.MakeRoundedBorder(btn, 1, 1, 1, 1)
end

local colorParts = {}
local function PaintColorsPreview(host)
    local E = EllesmereUI
    local _, cls = UnitClass("player")
    if E.IsSecret(cls) then cls = nil end
    local _, powerToken = UnitPowerType("player")
    if E.IsSecret(powerToken) or not E.DEFAULT_POWER_COLORS[powerToken or ""] then powerToken = "MANA" end
    local resKey = (not IS_FOREVER and PREVIEW_RESOURCE[cls or ""]) or "ComboPoints"
    local res = E.GetClassResourceColor(resKey) or { r = 1, g = 0.82, b = 0.29 }
    local EG = E.ELLESMERE_GREEN
    local p = colorParts
    wipe(p)
    p[#p + 1] = ("%.3f,%.3f,%.3f"):format(PreviewPowerColor(powerToken))
    p[#p + 1] = ("%.3f,%.3f,%.3f"):format(res.r, res.g, res.b)
    p[#p + 1] = ("%.3f,%.3f,%.3f"):format(EG.r, EG.g, EG.b)
    local key = table.concat(p, "|")
    local w = host:GetWidth()
    if key == pvColors.key and w == pvColors.laidW then return end
    if HAS_POWER then pvColors.fill:SetColorTexture(PreviewPowerColor(powerToken)) end
    for i, pip in ipairs(pvColors.pips) do
        pip:SetColorTexture(res.r, res.g, res.b, i <= 3 and 1 or 0.22)
    end
    -- The pill art is the texture: color it through its vertex color.
    pvColors.switch:SetVertexColor(EG.r, EG.g, EG.b, E.TG_ON_A)
    pvColors.tabLine:SetColorTexture(EG.r, EG.g, EG.b, 1)
    pvColors.btnText:SetTextColor(EG.r, EG.g, EG.b, 1)
    pvColors.btnBorder:SetColor(EG.r, EG.g, EG.b, 0.7)
    pvColors.empty:Hide()
    E._Looks.PreviewKit.Layout(host, pvColors.groups, E._Looks.PreviewKit.ROW_PAD)
    pvColors.key = host:IsVisible() and key or nil
    pvColors.laidW = w
end

local colorsPreviewOn
local function BuildColorsPreviewRow(parent, y)
    local Looks = EllesmereUI._Looks
    if not colorsPreviewOn then
        colorsPreviewOn = true
        Looks.RegisterPreview(COLORS_PV, { height = 80, build = BuildColorsPreview, paint = PaintColorsPreview })
    end
    return Looks.BuildPreview(parent, y, COLORS_PV)
end

-- The modules the palettes reach, for the Used by line (the loaded ones).
local USED_BY = {
    { "EllesmereUIUnitFrames", "Unit Frames" }, { "EllesmereUIRaidFrames", "Raid & Party Frames" },
    { "EllesmereUINameplates", "Nameplates" }, { "EllesmereUIResourceBars", "Resource & Cast Bars" },
    { "EllesmereUIDamageMeters", "Damage Meters" }, { "EllesmereUIChat", "Chat" },
}

-------------------------------------------------------------------------------
--  UI Accent Color | EUI Options Theme: one row, built by Global Settings >
--  General (its DISPLAY section) and by this page's ACCENT section. Both
--  copies read and write the same settings. Returns the row's height.
-------------------------------------------------------------------------------
function EllesmereUI._BuildAccentThemeRow(parent, y)
    local W = EllesmereUI.Widgets
    local themeValues = {}
    for _, name in ipairs(EllesmereUI.THEME_ORDER) do
        themeValues[name] = name
    end

    local themeRow, h = W:DualRow(parent, y,
        { type="multiSwatch", text="UI Accent Color",
          swatches = {
            { tooltip = "Class Color",
              getValue = function()
                  local cr, cg, cb = EllesmereUI.GetPlayerClassColor()
                  return cr, cg, cb, 1
              end,
              setValue = function() end,
              onClick = function()
                  -- Per-profile: set use-class, then re-resolve + apply live.
                  EllesmereUI.SetActiveProfileAccent(nil, true)
                  EllesmereUI.RefreshAccent()
                  EllesmereUI:RefreshPage()
              end,
              refreshAlpha = function()
                  return (select(1, EllesmereUI.GetActiveAccentState())) and 1 or 0.3
              end },
            { tooltip = "Custom Color",
              hasAlpha = false,
              getValue = function()
                  local _, ca = EllesmereUI.GetActiveAccentState()
                  if ca then return ca.r, ca.g, ca.b, 1 end
                  return EllesmereUI.DEFAULT_ACCENT_R, EllesmereUI.DEFAULT_ACCENT_G, EllesmereUI.DEFAULT_ACCENT_B, 1
              end,
              setValue = function(r, g, b)
                  local p = EllesmereUI.GetActiveProfileData()
                  if p and p.euiAccent then
                      EllesmereUI._PickerKeys(p.euiAccent, EllesmereUI.RefreshAccent, "custom", "useClass")
                  elseif p then
                      EllesmereUI._PickerKeys(p, EllesmereUI.RefreshAccent, "euiAccent")
                  end
                  -- Persists per-profile (custom + useClass=false), applies live.
                  EllesmereUI.SetAccentColor(r, g, b)
              end,
              onClick = function(self)
                  if select(1, EllesmereUI.GetActiveAccentState()) then
                      -- Switch class -> custom: clear the per-profile class flag and re-resolve (profile custom -> global -> theme).
                      EllesmereUI.SetActiveProfileAccent(nil, false)
                      EllesmereUI.RefreshAccent()
                      EllesmereUI:RefreshPage()
                      return
                  end
                  if self._eabOrigClick then self._eabOrigClick(self) end
              end,
              refreshAlpha = function()
                  return (select(1, EllesmereUI.GetActiveAccentState())) and 0.3 or 1
              end },
          } },
        { type="dropdown", text="EUI Options Theme",
          values=themeValues,
          order=EllesmereUI.THEME_ORDER,
          getValue=function()
            return EllesmereUI.GetActiveTheme()
          end,
          setValue=function(v)
            EllesmereUI.SetActiveTheme(v)
            -- Re-resolve the accent so the sidebar highlight tracks the theme.
            if EllesmereUI.RefreshAccent then
                EllesmereUI.RefreshAccent()  -- ApplyAccentLive already refreshes the page
            else
                EllesmereUI:RefreshPage()
            end
          end }
    )

    -- Inline color swatch on EUI Options Theme (right region)
    local tcGet = function()
        local db = EllesmereUIDB
        local sa = db and db.accentColor
        if sa then return sa.r, sa.g, sa.b, 1 end
        return EllesmereUI.GetAccentColor()
    end
    local tcUnset = function() EllesmereUI._applyBgTint(EllesmereUI.ResolveThemeColor("Custom Color")) end
    local tcSet = function(r, g, b)
        if not EllesmereUIDB then EllesmereUIDB = {} end
        EllesmereUI._PickerKeys(EllesmereUIDB, tcUnset, "accentColor")
        EllesmereUIDB.accentColor = { r = r, g = g, b = b }
        -- Only update the window background, not the accent color
        if EllesmereUI._applyBgTint then
            EllesmereUI._applyBgTint(r, g, b)
        end
    end
    EllesmereUI.PrebuildSwatchCapture(themeRow._rightRegion, tcGet, tcSet)
    if not EllesmereUI._prebuilding then
        local rightRgn = themeRow._rightRegion
        local function isCustomColorOff()
            return EllesmereUI.GetActiveTheme() ~= "Custom Color"
        end

        local tcSwatch, tcUpdateSwatch = EllesmereUI.BuildColorSwatch(rightRgn, rightRgn:GetFrameLevel() + 5, tcGet, tcSet, nil, EllesmereUI.INLINE_SWATCH_SIZE)
        PP.Point(tcSwatch, "RIGHT", rightRgn._control, "LEFT", -12, 0)
        rightRgn._lastInline = tcSwatch
        EllesmereUI.RegisterWidgetRefresh(function()
            local off = isCustomColorOff()
            tcSwatch:SetAlpha(off and 0.15 or 1)
            tcSwatch:EnableMouse(not off)
            tcUpdateSwatch()
        end)
        tcSwatch:SetAlpha(isCustomColorOff() and 0.15 or 1)
        tcSwatch:EnableMouse(not isCustomColorOff())
        tcSwatch:SetScript("OnEnter", function(self)
            if isCustomColorOff() then
                EllesmereUI.ShowWidgetTooltip(self, "This option is only available for the Custom Color Theme")
            end
        end)
        tcSwatch:SetScript("OnLeave", function()
            EllesmereUI.HideWidgetTooltip()
        end)
    end
    return h
end

function _G._EUI_BuildColorsPage(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h
    local MakeFont = EllesmereUI.MakeFont
    -- Swatches read/write the EFFECTIVE palette, resolved per section (per-profile
    -- -> the active profile's own; global -> that section's source profile's). Every
    -- editable case IS the active profile's table; the one locked case (a global
    -- section viewed from a non-source profile) is gated by that section's overlay below.
    local GetCustomColorsDB = EllesmereUI.GetCustomColorsDB
    local CLASS_COLOR_MAP = EllesmereUI.CLASS_COLOR_MAP
    local DEFAULT_POWER_COLORS = EllesmereUI.DEFAULT_POWER_COLORS
    local CONTENT_PAD = EllesmereUI.CONTENT_PAD or 20

    parent._showRowDivider = true

    -- Helper to save a color entry
    local function SaveColorEntry(category, key, data)
        local db = GetCustomColorsDB()
        if not db[category] then db[category] = {} end
        EllesmereUI._PickerKeys(db[category], EllesmereUI.ApplyColorsToOUF, key)
        db[category][key] = data
        EllesmereUI.ApplyColorsToOUF()
    end

    -- The palette rows' label inset (a DualRow label's).
    local GRID_SIDE_PAD = 20

    y = BuildColorsPreviewRow(parent, y)

    -------------------------------------------------------------------
    --  ACCENT: the options' accent color and the options panel theme
    -------------------------------------------------------------------
    _, h = W:SectionHeader(parent, "ACCENT", y);  y = y - h
    h = EllesmereUI._BuildAccentThemeRow(parent, y);  y = y - h
    _, h = W:Spacer(parent, y, 20);  y = y - h

    -------------------------------------------------------------------
    --  CLASS, POWER AND RESOURCE COLORS: one row per palette, its swatches
    --  (each named beside it; its color picker offers Reset to Default above
    --  it while the color differs from its default) and its
    --  cog holding the palette's Apply to All Profiles and Pull Colors From
    --  (EllesmereUI.ColorSectionApplyAll / ColorSectionPullFrom; a section
    --  with no setting of its own reads the old shared pair). While a
    --  palette mirrors another profile's colors (global mode, viewed from a
    --  different profile) its swatches -- not its cog -- sit under a
    --  click-blocking overlay.
    -------------------------------------------------------------------
    local PAL_HEADER = "CLASS, POWER AND RESOURCE COLORS"
    if not HAS_RESOURCE then PAL_HEADER = HAS_POWER and "CLASS AND POWER COLORS" or "CLASS COLORS" end
    _, h = W:SectionHeader(parent, PAL_HEADER, y);  y = y - h
    local profileOrder = select(1, EllesmereUI.GetProfileList()) or {}
    local pullValues = {}
    for _, n in ipairs(profileOrder) do pullValues[n] = n end
    local gates = {}   -- { ov, msg, section } per palette row
    -- Each color: its swatch with its name beside it (owner 2026-11-30, the
    -- dev's feedback: some thirty swatches named only on hover told nothing),
    -- in as many columns as the longest name lets fit left of the cog, a
    -- class name in its class color; the row as tall as its lines.
    local PAL_ROW_H, PAL_SW, PAL_LEFT = 46, 22, 230
    local PAL_LINE_H, PAL_NAME_GAP, PAL_COL_GAP, PAL_RIGHT = 30, 8, 18, 66
    local PAL_SECTION = { _sectionName = PAL_HEADER }

    local function RefreshAll()
        local rl = EllesmereUI._widgetRefreshList
        if rl then for i2 = 1, #rl do rl[i2]() end end
    end

    -- label: the English key (search, the cog's host and title); shown: its
    -- translation. items = { { label, getColor, setColor, default, resetFn }, ... }
    -- (default: the color's default, r, g, b).
    local function BuildPalette(section, label, shown, items)
        -- The row's search entry (its swatches hold nothing the search indexes).
        local loc = EllesmereUI.L(label)
        EllesmereUI._RegisterSearchEntry(label, loc ~= label and loc or nil, nil,
            EllesmereUI._buildingModule, EllesmereUI._buildingPage, PAL_HEADER)
        local rgn
        -- The prebuild's advance: four columns (the build measures the names).
        local rowH = math.max(PAL_ROW_H, math.ceil(#items / 4) * PAL_LINE_H + 16)
        if EllesmereUI._prebuilding then
            -- The cog below registers its rows from this stand-in.
            rgn = { _labelText = label, _sectionHeader = PAL_SECTION }
        else
            local rowW = parent:GetWidth() - CONTENT_PAD * 2
            local row = CreateFrame("Frame", nil, parent)
            PP.Size(row, rowW, PAL_ROW_H)
            PP.Point(row, "TOPLEFT", parent, "TOPLEFT", CONTENT_PAD, y)
            row._skipRowDivider = true
            EllesmereUI.RowBg(row, parent)
            -- An option row to the page's inline search (its label and section).
            row._isOptionRow = true
            row._labelText = label
            if loc ~= label then row._labelTextLoc = loc end
            row._sectionHeader = parent._currentSection
            rgn = CreateFrame("Frame", nil, row)
            rgn:SetAllPoints(row)
            rgn._labelText = label
            local lbl = MakeFont(rgn, 14, nil, 1, 1, 1, 0.9)
            lbl:SetPoint("LEFT", rgn, "LEFT", GRID_SIDE_PAD, 0)
            lbl:SetText(shown)

            local cells, nameW = {}, 0
            for i, item in ipairs(items) do
                -- Reset to Default: offered above the color picker while the
                -- color differs from its default (the picker closes after it;
                -- its own refresh repaints the page).
                local reset = {
                    color = item.default,
                    reset = function()
                        item.resetFn()
                        EllesmereUI.ApplyColorsToOUF()
                    end,
                }
                local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(rgn, rgn:GetFrameLevel() + 2,
                    function()
                        local c = item.getColor()
                        return c.r, c.g, c.b, 1
                    end,
                    function(r, g, b)
                        local c = item.getColor()
                        c.r = r; c.g = g; c.b = b
                        item.setColor(c)
                        RefreshAll()
                    end, false, PAL_SW, nil, reset)
                -- Repaint on page refresh/show (SelectPage re-runs the refresh list on show) so swatches survive a profile/global-source change.
                EllesmereUI.RegisterWidgetRefresh(updateSwatch)
                -- Its name beside it (and on hover), a class in its class color.
                local cc = item.classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[item.classToken]
                local name = cc and (EllesmereUI.HexColor(cc.r, cc.g, cc.b) .. item.label .. "|r") or item.label
                swatch:SetScript("OnEnter", function(self) EllesmereUI.ShowWidgetTooltip(self, name) end)
                swatch:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                local nm = MakeFont(rgn, 12, nil, 1, 1, 1, 0.75)
                nm:SetJustifyH("LEFT")
                nm:SetWordWrap(false)
                nm:SetText(item.label)
                if cc then nm:SetTextColor(cc.r, cc.g, cc.b, 0.9) end
                local w = (nm.GetUnboundedStringWidth and nm:GetUnboundedStringWidth()) or nm:GetStringWidth()
                nameW = math.max(nameW, math.ceil(w or 0))
                cells[i] = { sw = swatch, nm = nm }
            end
            local availW = rowW - PAL_LEFT - PAL_RIGHT
            local cellW = PAL_SW + PAL_NAME_GAP + nameW + PAL_COL_GAP
            local cols = math.max(1, math.min(#cells, math.floor((availW + PAL_COL_GAP) / cellW)))
            local lines = math.ceil(#cells / cols)
            rowH = math.max(PAL_ROW_H, lines * PAL_LINE_H + 16)
            PP.Size(row, rowW, rowH)
            local top = math.floor((rowH - lines * PAL_LINE_H) / 2 + (PAL_LINE_H - PAL_SW) / 2)
            local nameMax = math.min(nameW, availW - PAL_SW - PAL_NAME_GAP)
            for i, c in ipairs(cells) do
                local col, ln = (i - 1) % cols, math.floor((i - 1) / cols)
                PP.Point(c.sw, "TOPLEFT", rgn, "TOPLEFT", PAL_LEFT + col * cellW, -(top + ln * PAL_LINE_H))
                c.nm:SetPoint("LEFT", c.sw, "RIGHT", PAL_NAME_GAP, 0)
                c.nm:SetWidth(nameMax)
            end

            -- The palette's edit gate, over its swatches only (its cog stays open).
            local ov = CreateFrame("Frame", nil, row)
            ov:SetPoint("TOPLEFT", row, "TOPLEFT", PAL_LEFT - 10, 0)
            ov:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -56, 0)
            ov:SetFrameLevel(rgn:GetFrameLevel() + 20)
            ov:EnableMouse(true)
            ov:Hide()
            local tex = ov:CreateTexture(nil, "OVERLAY")
            tex:SetAllPoints()
            tex:SetColorTexture(17/255, 15/255, 12/255, 0.98)
            local msg = MakeFont(ov, 12, nil, 1, 1, 1)
            msg:SetTextColor(1, 1, 1, 0.56)
            msg:SetPoint("LEFT", ov, "LEFT", 10, 0)
            msg:SetPoint("RIGHT", ov, "RIGHT", -10, 0)
            msg:SetJustifyH("LEFT")
            msg:SetWordWrap(true)
            msg:SetMaxLines(2)
            gates[#gates + 1] = { ov = ov, msg = msg, section = section }
        end
        -- Outside the prebuild guard: the search pass indexes the cog's rows.
        EllesmereUI.BuildInlineCog(rgn, {
            title = label, anchorTo = rgn, relPoint = "RIGHT", gap = 16,
            rows = {
                { type="toggle", label="Apply to All Profiles",
                  tooltip="Share this section's colors across profiles.",
                  get=function() return EllesmereUI.ColorSectionApplyAll(section) end,
                  set=function(v)
                      EllesmereUI.SetColorSectionApplyAll(section, v)
                      EllesmereUI.ApplyColorsToOUF()
                      -- The popup greys Pull Colors From itself; the page repaints the gate.
                      EllesmereUI:RefreshPage()
                  end },
                { type="dropdown", label="Pull Colors From", ddWidth=150,
                  values=pullValues, order=profileOrder,
                  disabled=function() return not EllesmereUI.ColorSectionApplyAll(section) end,
                  disabledTooltip="Apply to All Profiles",
                  get=function() return EllesmereUI.ColorSectionPullFrom(section) end,
                  set=function(v)
                      EllesmereUI.SetColorSectionPullFrom(section, v)
                      EllesmereUI.ApplyColorsToOUF()
                      EllesmereUI:RefreshPage()
                  end },
            },
        })
        y = y - rowH
    end

    local classItems = {}
    for _, token in ipairs(CLASS_ORDER) do
      if ClassShown(token) then
        -- Class names are Blizzard-localized in every client language; use the client's own names, falling back to our English labels.
        local lbl = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or CLASS_LABELS[token]
        local def = CLASS_COLOR_MAP[token] or { r = 1, g = 1, b = 1 }
        classItems[#classItems + 1] = {
            label = EllesmereUI.L(lbl),
            classToken = token,
            getColor = function()
                local db = GetCustomColorsDB()
                if db.class and db.class[token] then return db.class[token] end
                return { r = def.r, g = def.g, b = def.b }
            end,
            setColor = function(c)
                SaveColorEntry("class", token, c)
            end,
            default = function() return def.r, def.g, def.b end,
            resetFn = function()
                local db = GetCustomColorsDB()
                if db.class then db.class[token] = nil end
            end,
        }
      end
    end

    BuildPalette("class", "Class Colors", EllesmereUI.L("Class Colors"), classItems)

    local POWER_ORDER = {
        "MANA", "RAGE", "FOCUS", "ENERGY", "RUNIC_POWER", "FURY",
        "LUNAR_POWER", "INSANITY", "MAELSTROM", "EBON_MIGHT",
    }
    local powerItems = {}
    for _, pk in ipairs(POWER_ORDER) do
      if not IS_FOREVER or FOREVER_POWERS[pk] then
        -- Power names are Blizzard global strings (already localized); fall back to our English labels for non-standard entries (e.g. Ebon Might).
        local lbl = _G[pk] or POWER_LABELS[pk] or pk
        local def = DEFAULT_POWER_COLORS[pk] or { r = 1, g = 1, b = 1 }
        powerItems[#powerItems + 1] = {
            label = EllesmereUI.L(lbl),
            classToken = nil,
            getColor = function()
                local db = GetCustomColorsDB()
                if db.power and db.power[pk] then return db.power[pk] end
                return { r = def.r, g = def.g, b = def.b }
            end,
            setColor = function(c)
                SaveColorEntry("power", pk, c)
            end,
            default = function() return def.r, def.g, def.b end,
            resetFn = function()
                EllesmereUI.ResetPowerColor(pk)
            end,
        }
      end
    end

    if HAS_POWER then BuildPalette("power", "Power Colors", EllesmereUI.L("Power Colors"), powerItems) end

    -- Class resource colors: saved under the "classResource" custom-colors
    -- category, the source the resource bar's "Class Resource Color" fill
    -- mode reads.
    if HAS_RESOURCE then
        -- Order + labels only; defaults live in the shared DEFAULT_CLASS_RESOURCE_COLORS, the source the resource bar's "Class Resource
        -- Color" fill mode reads.
        local items = {
            { key = "ComboPoints",     label = "Combo Points"     },
            { key = "Runes",           label = "Runes"            },
            { key = "SoulShards",      label = "Soul Shards"      },
            { key = "HolyPower",       label = "Holy Power"       },
            { key = "ArcaneCharges",   label = "Arcane Charges"   },
            { key = "Icicles",         label = "Icicles"          },
            { key = "FireBlast",       label = "Fire Blast"       },
            { key = "Chi",             label = "Chi"              },
            { key = "Essence",         label = "Essence"          },
            { key = "SoulFragments",   label = "Soul Fragments"   },
            { key = "MaelstromWeapon", label = "Maelstrom Weapon" },
            { key = "TipOfTheSpear",   label = "Tip of the Spear" },
            { key = "WhirlwindStacks", label = "Whirlwind Stacks" },
            { key = "SweepingStrikes", label = "Sweeping Strikes" },
            { key = "BuffStacks",      label = "Buff Stacks", foreverOnly = true },
        }
        local resourceItems = {}
        local RES_DEFAULTS = EllesmereUI.DEFAULT_CLASS_RESOURCE_COLORS
        for _, it in ipairs(items) do
          if (not IS_FOREVER and not it.foreverOnly) or (IS_FOREVER and FOREVER_RESOURCES[it.key]) then
            local key = it.key
            resourceItems[#resourceItems + 1] = {
                label = EllesmereUI.L(it.label),
                -- The saved color as the class and power swatches read theirs:
                -- never the palette cache, which Dark Mode's resource darken
                -- has already darkened (a write of it darkened it twice).
                getColor = function()
                    local cdb = GetCustomColorsDB()
                    local c = cdb.classResource and cdb.classResource[key]
                    if c then return c end
                    local d = RES_DEFAULTS[key] or { r = 1, g = 1, b = 1 }
                    return { r = d.r, g = d.g, b = d.b }
                end,
                setColor = function(c)
                    SaveColorEntry("classResource", key, c)
                end,
                default = function()
                    local d = RES_DEFAULTS[key]
                    if d then return d.r, d.g, d.b end
                end,
                resetFn = function()
                    local cdb = GetCustomColorsDB()
                    if cdb.classResource then cdb.classResource[key] = nil end
                end,
            }
          end
        end
        BuildPalette("classResource", "Class Resource Colors", EllesmereUI.L("Class Resource Colors"), resourceItems)
    end

    -- A standalone build with no Dark Mode: its Color Darkening amounts (the
    -- rows of the Bars tab's Dark Mode cog, the same keys).
    if DARKEN then
        local rows = {}
        local function Darken(what, key, label, tip)
            if not EllesmereUI._Offers("darken", what) then return end
            rows[#rows + 1] = { type = "slider", text = label, tooltip = tip, min = 0, max = 100, step = 5,
                getValue = function() return EllesmereUI._Looks.PreviewKit.DarkPalette()[key] or 0 end,
                setValue = function(v)
                    EllesmereUI.GetDarkModeDB()[key] = v
                    EllesmereUI.RefreshDarkMode()
                end }
        end
        Darken("class", "classDarken", "Darken Class Colors", "Darkens class colors wherever they are drawn.")
        Darken("resource", "resourceDarken", "Darken Resource Colors", "Darkens class resource colors wherever they are drawn.")
        Darken("power", "powerDarken", "Darken Power Colors", "Darkens power colors wherever they are drawn.")
        for i = 1, #rows, 2 do
            _, h = W:DualRow(parent, y, rows[i], rows[i + 1] or EllesmereUI.BlankRowCfg());  y = y - h
        end
    end

    -- Used by: the loaded modules the palettes reach (a line to read: no
    -- search entry). Not in a standalone build, which has one module.
    if not EllesmereUI._IS_STANDALONE then
        local names = {}
        for _, m in ipairs(USED_BY) do
            if EllesmereUI._ModuleNS and EllesmereUI._ModuleNS[m[1]] then names[#names + 1] = EllesmereUI.L(m[2]) end
        end
        if #names > 0 then
            if not EllesmereUI._prebuilding then
                local row = CreateFrame("Frame", nil, parent)
                PP.Size(row, parent:GetWidth() - CONTENT_PAD * 2, 32)
                PP.Point(row, "TOPLEFT", parent, "TOPLEFT", CONTENT_PAD, y)
                row._skipRowDivider = true
                EllesmereUI.RowBg(row, parent)
                local lbl = MakeFont(row, 13, nil, 1, 1, 1, 0.9)
                lbl:SetPoint("LEFT", row, "LEFT", GRID_SIDE_PAD, 0)
                lbl:SetText(EllesmereUI.L("Used by"))
                local txt = MakeFont(row, 12, nil, 1, 1, 1, 0.62)
                txt:SetPoint("LEFT", row, "LEFT", PAL_LEFT, 0)
                txt:SetPoint("RIGHT", row, "RIGHT", -GRID_SIDE_PAD, 0)
                txt:SetJustifyH("LEFT")
                txt:SetWordWrap(false)
                txt:SetText(EllesmereUI.Lf("%1$s and every Class Colored option", table.concat(names, ", ")))
            end
            y = y - 32
        end
    end

    _, h = W:Spacer(parent, y, 20);  y = y - h

    -- Color-edit gate: a GLOBAL-mode section takes its palette from ONE profile, so its editing is blocked while viewing any other. ONE
    -- overlay PER PALETTE ROW, judged by that section's own setting. Always created; a shared refresh callback
    -- shows/hides them and updates the message, so they stay correct after a profile or source change even on a cached page.
    if #gates > 0 then
        local function UpdateColorGate()
            for _, gt in ipairs(gates) do
                if EllesmereUI.IsColorEditingLocked(gt.section) then
                    local srcName = EllesmereUI.ColorSectionPullFrom(gt.section) or ""
                    gt.msg:SetText(EllesmereUI.Lf("Colors are shared globally from the \"%1$s\" profile.\nSwitch to it (or set Pull Colors From to this profile) to edit.", srcName))
                    gt.ov:Show()
                else
                    gt.ov:Hide()
                end
            end
        end
        UpdateColorGate()
        EllesmereUI.RegisterWidgetRefresh(UpdateColorGate)
    end

    if EllesmereUI._Offers("theme") then
        y = EllesmereUI.BuildNoteRow(parent, y, EllesmereUI.L("Colors are not part of a theme: switching themes leaves them as they are."))
    end

    return math.abs(y)
end
