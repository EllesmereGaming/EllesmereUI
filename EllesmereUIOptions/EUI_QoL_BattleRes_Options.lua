if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_QoL_BattleRes_Options.lua
--  Options page for the BattleRes icon (registered under EllesmereUIQoL).
-------------------------------------------------------------------------------

if not EllesmereUI._ModuleNS["EllesmereUIQoL"] then return end  -- module disabled: no options page

-- Page reuse: frames this file builds go through the options frame pool
-- (EllesmereUI_FramePool.lua), which hands a kept page its previous build's
-- frames back reset to new; on any other parent it is the plain CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

local function DB()
    local fn = _G._EUI_BattleRes_DB
    return fn and fn() or nil
end

local function P()
    local d = DB()
    return d and d.profile and d.profile.battleRes
end

local function Cfg(key, fallback)
    local p = P()
    if not p then return fallback end
    if p[key] == nil then return fallback end
    return p[key]
end

local function Set(key, v)
    local p = P()
    if p then p[key] = v end
end

local function Refresh()
    if _G._EUI_BattleRes_Apply then _G._EUI_BattleRes_Apply() end
end

local SHAPE_VALUES = {
    none     = "None",
    cropped  = "Cropped",
    square   = "Square",
    circle   = "Circle",
    csquare  = "Curved Square",
    diamond  = "Diamond",
    hexagon  = "Hexagon",
    portrait = "Portrait",
    shield   = "Shield",
}
local SHAPE_ORDER = { "none", "cropped", "---", "square", "circle", "csquare", "diamond", "hexagon", "portrait", "shield" }

-- The look picks of both sections over a section's accessors (get / set: Cfg /
-- Set, or the Bloodlust pair). The rows below and the Appearance look
-- controls (EUI_Appearance_Adapters_Skins.lua) call these, so a pick from
-- either place writes the same keys.
local function PickShape(set, v) set("shape", v) end
local function PickCrop(set, v) set("iconCropPercent", v) end
local function PickRadius(set, v) set("borderCornerRadius", v) end
-- The stored word (none..strong) for a 0-4 pixel size, written only on a real
-- change: true when it wrote.
local function PickBorderSize(get, set, v)
    local word = EllesmereUI.BORDER_LABEL_OF_STEP[math.floor(v + 0.5)] or "thin"
    if word == (get("borderSize") or "thin") then return false end
    set("borderSize", word)
    return true
end
-- A Border Style pick takes the style's default color, Show Behind
-- (borderBehind) and size, as every Border Style list does.
local function PickBorderStyle(set, v)
    set("borderTexture", v)
    local color, behind = EllesmereUI.GetBorderStyleSelectDefaults(v)
    set("borderColor", { r = color.r, g = color.g, b = color.b, a = 1 })
    -- Written false too: an unset Bloodlust value would read Battle Res'.
    set("borderBehind", behind and true or false)
    local size = EllesmereUI.GetBorderDefaultSize("battleres", v)
    if type(size) == "number" then size = EllesmereUI.BORDER_LABEL_OF_STEP[size] end
    if size then set("borderSize", size) end
end
-- The Custom color (a pick), the Class Colored switch, and the border
-- Gradient's switch, direction, start (which leaves Class Colored) and end.
local function PickColor(set, r, g, b) set("borderColor", { r = r, g = g, b = b, a = 1 }) end
local function PickUseClass(set, on) set("borderUseClass", on) end
local function PickGradientOn(set, on) set("borderGradientEnabled", on and true or false) end
local function PickGradientDir(set, dir) set("borderGradientDir", dir) end
local function PickGradientStart(set, r, g, b)
    set("borderColor", { r = r, g = g, b = b, a = 1 })
    set("borderUseClass", false)
end
local function PickGradientColor(set, r, g, b) set("borderGradientColor", { r = r, g = g, b = b }) end

-- Border Size as a 0-4 pixel slider over the stored word (none..strong): the
-- border is solid only, so the step is the pixel count. It writes the same
-- word the dropdown wrote and only on a real change, so a Bloodlust value that
-- inherits Battle Res (nil) keeps inheriting while the slider merely shows it.
-- get/set/refresh are the page's accessors (Cfg/Set/Refresh or the BL_ trio).
local function BorderSizeSliderCfg(get, set, refresh, disabled, disabledTooltip)
    return { type="slider", text="Border Size", min=0, max=4, step=1, trackWidth=120,
      disabled=disabled, disabledTooltip=disabledTooltip,
      getValue=function()
          return EllesmereUI.BORDER_STEP_OF_LABEL[get("borderSize") or "thin"] or 1
      end,
      setValue=function(v)
          if PickBorderSize(get, set, v) then refresh() end
      end }
end

local VIS_VALUES = {
    MPLUS_AND_RAID = "M+ and Raid",
    MPLUS          = "M+",
    RAID           = "Raid",
    NEVER          = "Never",
}
local VIS_ORDER = { "MPLUS_AND_RAID", "MPLUS", "RAID", "NEVER" }

local ICON_ROWS_TIP = "This option requires Display Style to be set to Icon"
local TEXT_ROWS_TIP = "This option requires Display Style to be set to Text"
local GRADIENT_STYLES_TIP = EllesmereUI.BORDER_GRADIENT_STYLES_TIP

-- What the icon (its Unlock Mode key) is size-matched to, nil = nothing. The
-- icons are square, so a match on either axis sets Icon Size.
local function SizeMatchTarget(key)
    return EllesmereUI.GetWidthMatchTarget(key) or EllesmereUI.GetHeightMatchTarget(key)
end

local function SizeMatchTip(key)
    local name = EllesmereUI.GetBarLabel(SizeMatchTarget(key))
    return EllesmereUI.Lf("Size matched to %1$s. Unmatch in Unlock Mode to edit.", EllesmereUI.L(name))
end

-- A custom (masked) Icon Shape: its outline is the border, always solid.
local function IsCustomShape(get)
    local s = get("shape") or "none"
    return s ~= "none" and s ~= "cropped"
end

-- The border's Gradient (the parent's gradient swatch), first in a Border Color
-- list: from the border color (its Start: Custom or the class color) to its own
-- color. Keys borderGradientEnabled / borderGradientDir / borderGradientColor,
-- unset = off. get / set / refresh: the section's accessors (Cfg / Set /
-- Refresh, or the Bloodlust trio, whose reads proxy to Battle Res); slice: the
-- profile table Cancel puts back. Greyed for a square icon's Border Style
-- without a gradient painter (a custom shape's outline always takes it).
-- Both stops take a Class chip: Start's is the row's Class Colored swatch
-- (borderUseClass), End's borderGradientEndMode (unset = the picked end
-- color), read through get. proxied (Bloodlust): its End Custom chip stores
-- false, so the section stops following Battle Res' End mode, as its other
-- keys do once set here.
local END_MODE_KEY = "borderGradientEndMode"
-- The End stop's mode: "class", or nil for the picked end color (stored false
-- on Bloodlust, proxied, so it stops following Battle Res' End mode).
local function PickEndMode(set, proxied, id)
    if id then set(END_MODE_KEY, id)
    elseif proxied then set(END_MODE_KEY, false)
    else set(END_MODE_KEY, nil) end
end
local function PlayerClassRGB() return EllesmereUI.PlayerClassRGB(EllesmereUI.GetOwnClassColor) end
local function BorderGradientSwatch(get, set, refresh, slice, proxied)
    local view = setmetatable({}, { __index = function(_, k) return get(k) end })
    local endModes = EllesmereUI.GradientEndModes(function() return slice() and view end, END_MODE_KEY, refresh,
        { "class" }, slice, { class = "Follows your class color" })
    if proxied then
        endModes.clear = function() PickEndMode(set, true, nil); refresh() end
    end
    return { tooltip = "Gradient", hasAlpha = false,
        disabled = function()
            return not IsCustomShape(get)
                and not EllesmereUI.GetBorderGradientPainter(get("borderTexture") or "solid")
        end,
        disabledTooltip = function()
            if not IsCustomShape(get) and not EllesmereUI.GetBorderGradientPainter(get("borderTexture") or "solid") then
                return GRADIENT_STYLES_TIP
            end
            return ICON_ROWS_TIP
        end,
        rawTooltip = true,
        getValue = function()
            local gc = get("borderGradientColor")
            if gc then return gc.r or 0.20, gc.g or 0.20, gc.b or 0.80, 1 end
            return 0.20, 0.20, 0.80, 1
        end,
        setValue = function(r, g, b)
            PickGradientColor(set, r, g, b)
            refresh()
        end,
        gradientPicker = {
            enabled = function() return get("borderGradientEnabled") and true or false end,
            setEnabled = function(on) PickGradientOn(set, on); refresh() end,
            dir = function() return get("borderGradientDir") or "HORIZONTAL" end,
            setDir = function(dir) PickGradientDir(set, dir); refresh() end,
            start = function()
                if get("borderUseClass") then return PlayerClassRGB() end
                local c = get("borderColor")
                if c then return c.r or 0, c.g or 0, c.b or 0, 1 end
                return 0, 0, 0, 1
            end,
            setStart = function(r, g, b)
                PickGradientStart(set, r, g, b)
                refresh()
            end,
            startNote = function()
                if get("borderUseClass") then
                    return "Class Colored. Picking a color switches the border to Custom Color."
                end
            end,
            startModes = {
                { id = "class", label = "Class", follows = "Follows your class color", color = PlayerClassRGB,
                  on = function() return get("borderUseClass") and true or false end,
                  set = function() PickUseClass(set, true); refresh() end },
            },
            startCustom = function()
                local c = get("borderColor")
                if c then return c.r or 0, c.g or 0, c.b or 0, 1 end
                return 0, 0, 0, 1
            end,
            endModes = endModes,
            snapshot = function()
                local p = slice()
                return p and EllesmereUI.KeySnapshot(p, refresh, "borderGradientEnabled", "borderGradientDir",
                    "borderGradientColor", "borderColor", "borderUseClass", END_MODE_KEY)
            end,
        } }
end

-- The border color has no row of its own (its swatches sit on Border Size):
-- "Border Color" stays a settings search entry of the section it is built in.
local function IndexBorderColor(parent)
    if not EllesmereUI._RegisterSearchEntry then return end
    local label = "Border Color"
    local loc = EllesmereUI.L(label)
    EllesmereUI._RegisterSearchEntry(label, loc ~= label and loc or nil, nil,
        EllesmereUI._buildingModule, EllesmereUI._buildingPage, EllesmereUI._SearchSection(parent))
end

local function MakeBorderColorSwatches()
    return {
        BorderGradientSwatch(Cfg, Set, Refresh, P),
        { tooltip = "Custom Color",
          hasAlpha = false,
          getValue = function()
              local c = Cfg("borderColor")
              if c then return c.r or 0, c.g or 0, c.b or 0 end
              return 0, 0, 0
          end,
          setValue = function(r, g, b)
              PickColor(Set, r, g, b)
              Refresh()
          end,
          onClick = function(self)
              if Cfg("borderUseClass") then
                  PickUseClass(Set, false)
                  Refresh(); EllesmereUI:RefreshPage()
                  return
              end
              if self._eabOrigClick then self._eabOrigClick(self) end
          end,
          refreshAlpha = function()
              if Cfg("enabled") == false or Cfg("visibility") == "NEVER" then return 0.15 end
              return Cfg("borderUseClass") and 0.3 or 1
          end },
        { tooltip = "Class Colored",
          hasAlpha = false,
          getValue = PlayerClassRGB,
          setValue = function() end,
          onClick = function()
              PickUseClass(Set, true)
              Refresh(); EllesmereUI:RefreshPage()
          end,
          refreshAlpha = function()
              if Cfg("enabled") == false or Cfg("visibility") == "NEVER" then return 0.15 end
              return Cfg("borderUseClass") and 1 or 0.3
          end },
    }
end

-- Text display mode ("2 | 4:14"): shared predicates + swatches for the
-- Display Style controls.
local function TextModeOn()
    return (Cfg("displayMode") or "icon") == "text"
end

-- The square icon's Border Style (borderTexture, unset = Solid), shared by both
-- sections. A pick takes the style's default color, Show Behind (borderBehind)
-- and size, as every Border Style list does. get / set / refresh: the section's
-- accessors; offFn / offTip: the section's own lock (nil = none), shown first.
local function BorderStyleCfg(get, set, refresh, offFn, offTip)
    local values, order = EllesmereUI.GetBorderTextureDropdown()
    return { type="dropdown", text="Border Style", values=values, order=order, undoAfter=refresh,
      disabled=function() return (offFn and offFn()) or IsCustomShape(get) end,
      disabledTooltip=function()
          if offFn and offFn() then return offTip end
          return "This option requires Icon Shape to be set to None or Cropped"
      end,
      getValue=function() return get("borderTexture") or "solid" end,
      setValue=function(v)
          PickBorderStyle(set, v)
          refresh(); EllesmereUI:RefreshPage()
      end }
end

-- Corner Radius cog on Border Size (borderCornerRadius, unset = square): the
-- square shapes under a Solid, Glow or Shadow border above None round.
local function AttachRadiusCog(rgn, get, set, refresh, offFn, offTip)
    EllesmereUI.BuildInlineCog(rgn, EllesmereUI.AuraRadiusCogCfg(nil,
        function() return get("borderCornerRadius") or 0 end,
        function(v) PickRadius(set, v); refresh() end,
        function()
            return (offFn and offFn()) or IsCustomShape(get)
                or not EllesmereUI.RoundedStyleOK(get("borderTexture"))
                or (get("borderSize") or "thin") == "none"
        end,
        function()
            if offFn and offFn() then return offTip end
            if IsCustomShape(get) then return "This option requires Icon Shape to be set to None or Cropped" end
            if not EllesmereUI.RoundedStyleOK(get("borderTexture")) then
                return "This option requires the Solid, Glow or Shadow border style."
            end
            return "This option requires a Border Size above 0."
        end))
end

-- Adjust Crop cog on Icon Shape (iconCropPercent, unset = 10): how much of a
-- Cropped icon's top and bottom is cut.
local function AttachCropCog(rgn, get, set, refresh, offFn, offTip)
    EllesmereUI.BuildInlineCog(rgn, {
        title = "Icon Shape",
        disabled = function() return (offFn and offFn()) or (get("shape") or "none") ~= "cropped" end,
        disabledTooltip = function()
            if offFn and offFn() then return offTip end
            return "This option requires Icon Shape to be set to Cropped"
        end,
        rows = { EllesmereUI.CropRow(function() return get("iconCropPercent") end,
            function(v) PickCrop(set, v); refresh() end) },
    })
end

-- Settings cog holding one toggle, placed left of the row region's inline
-- controls (same shape as the Skip Cinematics cog). offFn greys and blocks
-- it; offReq is the DisabledTooltip requirement shown while blocked.
local function AttachToggleCog(rgn, title, label, get, set, offFn, offReq)
    EllesmereUI.BuildInlineCog(rgn, {
        title = title, gap = 9,
        rows = { { type="toggle", label=label, get=get, set=set } },
        disabled = offFn, disabledTooltip = offReq,
    })
end

local function BuildBattleResPage(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PP
    local y = yOffset
    local _, h, row

    if EllesmereUI.ClearContentHeader then EllesmereUI:ClearContentHeader() end
    parent._showRowDivider = true

    -- -- BATTLE RES ----------------------------------------------------
    _, h = W:SectionHeader(parent, "BATTLE RES", y); y = y - h

    -- Enable + Icon Size
    row, h = W:DualRow(parent, y,
        { type="dropdown", text="Enable BattleRes Icon",
          values=VIS_VALUES,
          order=VIS_ORDER,
          getValue=function() return Cfg("visibility") or "MPLUS_AND_RAID" end,
          setValue=function(v) Set("visibility", v); Refresh(); EllesmereUI:RefreshPage() end },
        { type="slider", text="Icon Size",
          disabled=function() return Cfg("visibility") == "NEVER" end,
          disabledTooltip="BattleRes Icon",
          min=16, max=120, step=1, isPercent=false,
          getValue=function() return Cfg("iconSize") or 40 end,
          setValue=function(v) Set("iconSize", v); Refresh() end })
    y = y - h

    -- Shape | Border Color
    row, h = W:DualRow(parent, y,
        { type="dropdown", text="Icon Shape",
          disabled=function() return Cfg("visibility") == "NEVER" end,
          disabledTooltip="BattleRes Icon",
          values=SHAPE_VALUES,
          order=SHAPE_ORDER,
          getValue=function() return Cfg("shape") or "none" end,
          setValue=function(v) PickShape(Set, v); Refresh() end },
        { type="multiSwatch", text="Border Color",
          disabled=function() return Cfg("visibility") == "NEVER" end,
          disabledTooltip="BattleRes Icon",
          swatches = MakeBorderColorSwatches() })
    y = y - h

    -- Border Size | Icon Zoom
    row, h = W:DualRow(parent, y,
        BorderSizeSliderCfg(Cfg, Set, Refresh,
          function() return Cfg("visibility") == "NEVER" end,
          "BattleRes Icon"),
        { type="slider", text="Icon Zoom",
          disabled=function()
              if Cfg("visibility") == "NEVER" then return true end
              local s = Cfg("shape") or "none"
              return s ~= "none" and s ~= "cropped"
          end,
          disabledTooltip=function()
              if Cfg("visibility") == "NEVER" then return "BattleRes Icon" end
              return "This option requires Icon Shape to be set to None or Cropped"
          end,
          min=0, max=20, step=0.5, isPercent=false,
          getValue=function() return Cfg("iconZoom") or 11 end,
          setValue=function(v) Set("iconZoom", v); Refresh() end })
    y = y - h

    -- Duration Size | Count Size, each with inline cog (X/Y offsets)
    row, h = W:DualRow(parent, y,
        { type="slider", text="Duration Size",
          disabled=function() return Cfg("visibility") == "NEVER" end,
          disabledTooltip="BattleRes Icon",
          min=8, max=30, step=1, isPercent=false,
          getValue=function() return Cfg("durationSize") or 12 end,
          setValue=function(v) Set("durationSize", v); Refresh() end },
        { type="slider", text="Count Size",
          disabled=function() return Cfg("visibility") == "NEVER" end,
          disabledTooltip="BattleRes Icon",
          min=8, max=20, step=1, isPercent=false,
          getValue=function() return Cfg("countSize") or 11 end,
          setValue=function(v) Set("countSize", v); Refresh() end })
    y = y - h

    -- Inline RESIZE cogs on Duration Size (left) and Count Size (right): X/Y offsets
    do
        local function _attachOffsetCog(rgn, popupTitle, xKey, yKey)
            EllesmereUI.BuildInlineCog(rgn, {
                title = popupTitle,
                rows = {
                    { type="slider", label="X Offset", min=-50, max=50, step=1,
                      get=function() return Cfg(xKey) or 0 end,
                      set=function(v) Set(xKey, v); Refresh() end },
                    { type="slider", label="Y Offset", min=-50, max=50, step=1,
                      get=function() return Cfg(yKey) or 0 end,
                      set=function(v) Set(yKey, v); Refresh() end },
                },
                gap = 6, chain = false,
                disabled = function() return Cfg("visibility") == "NEVER" end,
            })
        end
        _attachOffsetCog(row._leftRegion,  "Duration Position", "durationOffsetX", "durationOffsetY")
        _attachOffsetCog(row._rightRegion, "Count Position",    "countOffsetX",    "countOffsetY")
    end

    _, h = W:Spacer(parent, y, 20); y = y - h

    parent:SetHeight(math.abs(y - yOffset))
end

_G._EUI_BuildBattleResPage = BuildBattleResPage

-- Live preview hidden per tracker for this session only (a preview toggle is
-- never saved): shown again after a /reload.
local previewHidden = {}
local function PreviewHidden(key)
    return previewHidden[key] == true
end
local function SetPreviewHidden(key, hidden)
    previewHidden[key] = hidden or nil
end

-- Inline eye left of a row's control: shows/hides that tracker's live preview.
local function AttachPreviewEye(rgn, key, showTip, hideTip, setOwner, owner)
    local EYE_VISIBLE   = EllesmereUI.EYE_VISIBLE_ICON
    local EYE_INVISIBLE = EllesmereUI.EYE_INVISIBLE_ICON
    local eyeBtn = CreateFrame("Button", nil, rgn)
    eyeBtn:SetSize(26, 26)
    eyeBtn:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
    eyeBtn:SetFrameLevel(rgn:GetFrameLevel() + 5)
    EllesmereUI.SetGlyphAlpha(eyeBtn, 0.4)
    rgn._lastInline = eyeBtn
    local eyeTex = eyeBtn:CreateTexture(nil, "OVERLAY")
    eyeTex:SetAllPoints()
    local function RefreshEye()
        eyeTex:SetTexture(PreviewHidden(key) and EYE_VISIBLE or EYE_INVISIBLE)
    end
    RefreshEye()
    eyeBtn:SetScript("OnClick", function(self)
        SetPreviewHidden(key, not PreviewHidden(key))
        RefreshEye()
        local fn = _G[setOwner]
        if fn then fn((not PreviewHidden(key)) and owner or nil) end
        if self:IsMouseOver() then self:GetScript("OnEnter")(self) end
    end)
    eyeBtn:SetScript("OnEnter", function(self)
        EllesmereUI.SetGlyphAlpha(self, 0.7)
        EllesmereUI.ShowWidgetTooltip(self, PreviewHidden(key) and showTip or hideTip)
    end)
    eyeBtn:SetScript("OnLeave", function(self)
        EllesmereUI.SetGlyphAlpha(self, 0.4)
        EllesmereUI.HideWidgetTooltip()
    end)
end

-- Section-only builder for embedding in the Keys, Logs & Brez tab.
-- Returns total height consumed.
_G._EUI_BuildBattleResSection = function(parent, yOffset, W, PP)
    local y = yOffset
    local _, h, row, hdr

    hdr, h = W:SectionHeader(parent, "BATTLE RES", y); y = y - h
    EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EUI_BattleRes",
        disabled = function() return Cfg("visibility") == "NEVER" end,
        disabledTooltip = "BattleRes Icon" })

    -- Live preview: forces the icon on screen for as long as this page is (mirrors
    -- the Bloodlust Tracker section below). PollCharges falls back to stand-in
    -- charge data wherever the brez pool reports none, so it previews from anywhere.
    -- The OnSHOW hook is what makes revisits work: the options panel caches built
    -- pages and re-shows the wrapper without re-running this builder, so without it
    -- the preview would arm on the first visit only.
    if not EllesmereUI._prebuilding and _G._EUI_BattleRes_SetPreviewOwner then
        _G._EUI_BattleRes_SetPreviewOwner((not PreviewHidden("brez")) and parent or nil)
        if not parent._brPreviewHooked then
            parent._brPreviewHooked = true
            parent:HookScript("OnShow", function()
                if _G._EUI_BattleRes_SetPreviewOwner then
                    _G._EUI_BattleRes_SetPreviewOwner((not PreviewHidden("brez")) and parent or nil)
                end
            end)
            parent:HookScript("OnHide", function()
                if _G._EUI_BattleRes_UpdateVisibility then
                    _G._EUI_BattleRes_UpdateVisibility()
                end
            end)
        end
    end

    row, h = W:DualRow(parent, y,
        { type="dropdown", text="Enable BattleRes Icon",
          values=VIS_VALUES, order=VIS_ORDER,
          getValue=function() return Cfg("visibility") or "MPLUS_AND_RAID" end,
          -- DependentSetValue: the rows below Row 1 are hidden while Never;
          -- only the Never <-> shown flip forces the full rebuild.
          setValue=EllesmereUI.DependentSetValue(
              function() return Cfg("visibility") ~= "NEVER" end,
              function(v) Set("visibility", v); Refresh(); EllesmereUI:RefreshPage() end) },
        { type="slider", text="Icon Size",
          disabled=function()
              return Cfg("visibility") == "NEVER" or TextModeOn() or SizeMatchTarget("EUI_BattleRes") ~= nil
          end,
          disabledTooltip=function()
              if Cfg("visibility") == "NEVER" then return EllesmereUI.DisabledTooltip("BattleRes Icon") end
              if TextModeOn() then return ICON_ROWS_TIP end
              return SizeMatchTip("EUI_BattleRes")
          end,
          rawTooltip=true,
          min=16, max=120, step=1, isPercent=false,
          getValue=function() return Cfg("iconSize") or 40 end,
          setValue=function(v) Set("iconSize", v); Refresh() end })
    y = y - h

    -- Rows below are HIDDEN entirely while the icon is set to Never (the
    -- dropdown's DependentSetValue forces the rebuild on flips).
    if Cfg("visibility") ~= "NEVER" then
    -- Icon Shape (+ Adjust Crop cog, preview eye) | Icon Zoom
    row, h = W:DualRow(parent, y,
        { type="dropdown", text="Icon Shape",
          disabled=TextModeOn,
          disabledTooltip=ICON_ROWS_TIP,
          values=SHAPE_VALUES, order=SHAPE_ORDER,
          getValue=function() return Cfg("shape") or "none" end,
          setValue=function(v) PickShape(Set, v); Refresh() end },
        { type="slider", text="Icon Zoom",
          disabled=function()
              if TextModeOn() then return true end
              local s = Cfg("shape") or "none"
              return s ~= "none" and s ~= "cropped"
          end,
          disabledTooltip=function()
              if TextModeOn() then return ICON_ROWS_TIP end
              return "This option requires Icon Shape to be set to None or Cropped"
          end,
          min=0, max=20, step=0.5, isPercent=false,
          getValue=function() return Cfg("iconZoom") or 11 end,
          setValue=function(v) Set("iconZoom", v); Refresh() end })
    AttachCropCog(row._leftRegion, Cfg, Set, Refresh, TextModeOn, ICON_ROWS_TIP)
    if not EllesmereUI._prebuilding then
        AttachPreviewEye(row._leftRegion, "brez", "Show Battle Res preview",
            "Hide Battle Res preview", "_EUI_BattleRes_SetPreviewOwner", parent)
    end
    y = y - h

    -- Border Style | Border Size (+ Corner Radius cog, then the border color
    -- list: Gradient | Custom Color | Class Colored). Built outside the
    -- prebuild guard so the settings search finds the cog and the Gradient.
    row, h = W:DualRow(parent, y,
        BorderStyleCfg(Cfg, Set, Refresh, TextModeOn, ICON_ROWS_TIP),
        BorderSizeSliderCfg(Cfg, Set, Refresh, TextModeOn, ICON_ROWS_TIP))
    AttachRadiusCog(row._rightRegion, Cfg, Set, Refresh, TextModeOn, ICON_ROWS_TIP)
    EllesmereUI.BuildInlineSwatches(row._rightRegion, MakeBorderColorSwatches(),
        { disabled = TextModeOn, disabledTooltip = ICON_ROWS_TIP })
    IndexBorderColor(parent)
    y = y - h

    row, h = W:DualRow(parent, y,
        { type="slider", text="Duration Size",
          disabled=TextModeOn,
          disabledTooltip=ICON_ROWS_TIP,
          min=8, max=30, step=1, isPercent=false,
          getValue=function() return Cfg("durationSize") or 12 end,
          setValue=function(v) Set("durationSize", v); Refresh() end },
        { type="slider", text="Count Size",
          disabled=TextModeOn,
          disabledTooltip=ICON_ROWS_TIP,
          min=8, max=20, step=1, isPercent=false,
          getValue=function() return Cfg("countSize") or 11 end,
          setValue=function(v) Set("countSize", v); Refresh() end })
    y = y - h

    do
        local function _attachOffsetCog(rgn, popupTitle, xKey, yKey)
            EllesmereUI.BuildInlineCog(rgn, {
                title = popupTitle,
                rows = {
                    { type="slider", label="X Offset", min=-50, max=50, step=1,
                      get=function() return Cfg(xKey) or 0 end,
                      set=function(v) Set(xKey, v); Refresh() end },
                    { type="slider", label="Y Offset", min=-50, max=50, step=1,
                      get=function() return Cfg(yKey) or 0 end,
                      set=function(v) Set(yKey, v); Refresh() end },
                },
                gap = 6, chain = false,
                disabled = TextModeOn,
            })
        end
        _attachOffsetCog(row._leftRegion,  "Duration Position", "durationOffsetX", "durationOffsetY")
        _attachOffsetCog(row._rightRegion, "Count Position",    "countOffsetX",    "countOffsetY")
    end

    -- Display Style (icon vs text) + text-mode appearance. The count / timer
    -- color swatches sit inline on the dropdown, disabled outside text mode.
    local dispRow
    dispRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Display Style",
          values={ icon="Icon", text="Text" }, order={ "icon", "text" },
          getValue=function() return Cfg("displayMode") or "icon" end,
          setValue=function(v) Set("displayMode", v); Refresh(); EllesmereUI:RefreshPage() end },
        { type="slider", text="Text Size",
          disabled=function() return not TextModeOn() end,
          disabledTooltip=TEXT_ROWS_TIP,
          min=8, max=40, step=1, isPercent=false,
          getValue=function() return Cfg("textSize") or 14 end,
          setValue=function(v) Set("textSize", v); Refresh() end })
    y = y - h

    AttachToggleCog(dispRow._leftRegion, "Icon Settings", "Desaturate when No Charges",
        function() return Cfg("desaturateNoCharges") ~= false end,
        function(v) Set("desaturateNoCharges", v); Refresh() end,
        TextModeOn, ICON_ROWS_TIP)
    local function TextColorGet(colorKey)
        return function()
            local c = Cfg(colorKey)
            if c then return c.r or 1, c.g or 1, c.b or 1 end
            return 1, 1, 1
        end
    end
    local function TextColorSet(colorKey)
        return function(r, g, b)
            Set(colorKey, { r = r, g = g, b = b })
            Refresh()
        end
    end
    EllesmereUI.PrebuildSwatchCapture(dispRow._leftRegion, TextColorGet("textTimerColor"), TextColorSet("textTimerColor"), nil, "Timer Color")
    EllesmereUI.PrebuildSwatchCapture(dispRow._leftRegion, TextColorGet("textCountColor"), TextColorSet("textCountColor"), nil, "Count Color")
    if not EllesmereUI._prebuilding then
        local rgn = dispRow._leftRegion
        -- Builds one inline color swatch with the blocking-overlay disabled
        -- state (interactive only while Display Style is Text). Anchored
        -- right-to-left so the visual order matches the "2 | 4:14" line.
        local function MakeInlineTextSwatch(colorKey, tipText, anchorTo)
            local get = TextColorGet(colorKey)
            local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(rgn, rgn:GetFrameLevel() + 5,
                get, TextColorSet(colorKey), nil, EllesmereUI.INLINE_SWATCH_SIZE)
            EllesmereUI.NameCaptureAccessor(rgn, get, tipText)
            PP.Point(swatch, "RIGHT", anchorTo, "LEFT", -8, 0)
            swatch:HookScript("OnEnter", function()
                if TextModeOn() then EllesmereUI.ShowWidgetTooltip(swatch, tipText) end
            end)
            swatch:HookScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            local block = CreateFrame("Frame", nil, swatch)
            block:SetAllPoints()
            block:SetFrameLevel(swatch:GetFrameLevel() + 10)
            block:EnableMouse(true)
            block:SetScript("OnEnter", function() EllesmereUI.ShowWidgetTooltip(swatch, TEXT_ROWS_TIP) end)
            block:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            local function UpdateState()
                updateSwatch()
                if TextModeOn() then
                    swatch:SetAlpha(1); block:Hide()
                else
                    swatch:SetAlpha(0.3); block:Show()
                end
            end
            EllesmereUI.RegisterWidgetRefresh(UpdateState)
            UpdateState()
            return swatch
        end
        local timerSwatch = MakeInlineTextSwatch("textTimerColor", "Timer Color", rgn._lastInline or rgn._control)
        local countSwatch = MakeInlineTextSwatch("textCountColor", "Count Color", timerSwatch)
        rgn._lastInline = countSwatch
    end

    -- Font | Font Outline: text-display-only controls (the icon's duration /
    -- count texts keep the fixed module style), so both disable while
    -- Display Style is Icon. Mirrors the Chat module's font controls, but
    -- applies live -- no reload needed for these font strings.
    do
        local fontValues, fontOrder = EllesmereUI.BuildFontDropdownData()
        local outlineValues = {
            ["__global"] = { text = "EUI Global Default" },
            ["none"]     = { text = "Drop Shadow" },
            ["outline"]  = { text = "Outline" },
            ["thick"]    = { text = "Thick Outline" },
        }
        local outlineOrder = { "__global", "none", "outline", "thick" }
        row, h = W:DualRow(parent, y,
            { type="dropdown", text="Font",
              disabled=function() return not TextModeOn() end,
              disabledTooltip=TEXT_ROWS_TIP,
              values=fontValues, order=fontOrder,
              getValue=function() return Cfg("font") or "__global" end,
              setValue=function(v) Set("font", v); Refresh() end },
            { type="dropdown", text="Font Outline",
              disabled=function() return not TextModeOn() end,
              disabledTooltip=TEXT_ROWS_TIP,
              values=outlineValues, order=outlineOrder,
              getValue=function() return Cfg("outlineMode") or "__global" end,
              setValue=function(v) Set("outlineMode", v); Refresh() end })
        y = y - h
    end
    end   -- close BattleRes hidden-while-Never gate

    _, h = W:Spacer(parent, y, 20); y = y - h

    return math.abs(y - yOffset)
end

-------------------------------------------------------------------------------
--  BLOODLUST TRACKER
--  A 1:1 duplicate of the BattleRes section. Appearance keys proxy-read through
--  to the current battleRes values until the user overrides them here, so the
--  tracker "starts identical" to Brez but can diverge (the raid/party model).
--  Only the Enable dropdown and position are stored independently per icon.
-------------------------------------------------------------------------------
local function BL_DB()
    local fn = _G._EUI_Bloodlust_DB or _G._EUI_BattleRes_DB
    return fn and fn() or nil
end

local function BL_P()
    local d = BL_DB()
    return d and d.profile and d.profile.bloodlust
end

local function BL_BR()
    local d = BL_DB()
    return d and d.profile and d.profile.battleRes
end

-- Keys stored independently on the bloodlust profile (everything else proxies).
local BL_OWN_KEYS = {
    visibility = true, enabled = true, pos = true,
    showSated = true, showReady = true, readySize = true, readyColor = true,
    readyOffsetX = true, readyOffsetY = true, desaturateSated = true,
}

local function BL_Cfg(key, fallback)
    local bl = BL_P()
    if BL_OWN_KEYS[key] then
        if not bl then return fallback end
        if bl[key] == nil then return fallback end
        return bl[key]
    end
    -- Proxied appearance key: own override -> battleRes -> fallback.
    if bl and bl[key] ~= nil then return bl[key] end
    local br = BL_BR()
    if br and br[key] ~= nil then return br[key] end
    return fallback
end

local function BL_Set(key, v)
    local bl = BL_P()
    if bl then
        EllesmereUI._PickerKeys(bl, nil, key)
        bl[key] = v
    end
end

local function BL_Refresh()
    if _G._EUI_Bloodlust_Apply then _G._EUI_Bloodlust_Apply() end
end

local function MakeBloodlustBorderColorSwatches()
    return {
        BorderGradientSwatch(BL_Cfg, BL_Set, BL_Refresh, BL_P, true),
        { tooltip = "Custom Color",
          hasAlpha = false,
          getValue = function()
              local c = BL_Cfg("borderColor")
              if c then return c.r or 0, c.g or 0, c.b or 0 end
              return 0, 0, 0
          end,
          setValue = function(r, g, b)
              PickColor(BL_Set, r, g, b)
              BL_Refresh()
          end,
          onClick = function(self)
              if BL_Cfg("borderUseClass") then
                  PickUseClass(BL_Set, false)
                  BL_Refresh(); EllesmereUI:RefreshPage()
                  return
              end
              if self._eabOrigClick then self._eabOrigClick(self) end
          end,
          refreshAlpha = function()
              if BL_Cfg("enabled") == false or BL_Cfg("visibility") == "NEVER" then return 0.15 end
              return BL_Cfg("borderUseClass") and 0.3 or 1
          end },
        { tooltip = "Class Colored",
          hasAlpha = false,
          getValue = PlayerClassRGB,
          setValue = function() end,
          onClick = function()
              PickUseClass(BL_Set, true)
              BL_Refresh(); EllesmereUI:RefreshPage()
          end,
          refreshAlpha = function()
              if BL_Cfg("enabled") == false or BL_Cfg("visibility") == "NEVER" then return 0.15 end
              return BL_Cfg("borderUseClass") and 1 or 0.3
          end },
    }
end

-- Section-only builder for embedding in the Keys, Logs & Brez tab, directly
-- below the Battle Res section. Returns total height consumed.
_G._EUI_BuildBloodlustSection = function(parent, yOffset, W, PP)
    local y = yOffset
    local _, h, row, hdr

    hdr, h = W:SectionHeader(parent, "BLOODLUST TRACKER", y); y = y - h
    EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EUI_Bloodlust",
        disabled = function() return BL_Cfg("visibility") == "NEVER" end,
        disabledTooltip = "Bloodlust Icon" })

    -- Live preview: the icon is forced on screen for as long as this page is, so the
    -- ready label, sizes and offsets can be judged without waiting for a real lust.
    -- The runtime keys off the page's own visibility, so the OnHide hook only has to
    -- poke it; a hidden search pre-build never owns the preview.
    -- The OnSHOW hook is what makes revisits work: the options panel caches built
    -- pages and re-shows the wrapper without re-running this builder, so without it
    -- the preview would arm on the first visit only.
    if not EllesmereUI._prebuilding and _G._EUI_Bloodlust_SetPreviewOwner then
        _G._EUI_Bloodlust_SetPreviewOwner((not PreviewHidden("lust")) and parent or nil)
        if not parent._blPreviewHooked then
            parent._blPreviewHooked = true
            parent:HookScript("OnShow", function()
                if _G._EUI_Bloodlust_SetPreviewOwner then
                    _G._EUI_Bloodlust_SetPreviewOwner((not PreviewHidden("lust")) and parent or nil)
                end
            end)
            parent:HookScript("OnHide", function()
                if _G._EUI_Bloodlust_UpdateVisibility then
                    _G._EUI_Bloodlust_UpdateVisibility()
                end
            end)
        end
    end

    row, h = W:DualRow(parent, y,
        { type="dropdown", text="Enable Bloodlust Icon",
          values=VIS_VALUES, order=VIS_ORDER,
          getValue=function() return BL_Cfg("visibility") or "NEVER" end,
          -- DependentSetValue: the rows below Row 1 are hidden while Never;
          -- only the Never <-> shown flip forces the full rebuild.
          setValue=EllesmereUI.DependentSetValue(
              function() return BL_Cfg("visibility") ~= "NEVER" end,
              function(v)
                  local was = BL_Cfg("visibility") or "NEVER"
                  BL_Set("visibility", v)
                  if was == "NEVER" and v ~= "NEVER" and _G._EUI_Bloodlust_SeedPos then
                      _G._EUI_Bloodlust_SeedPos()
                  end
                  BL_Refresh(); EllesmereUI:RefreshPage()
              end) },
        { type="slider", text="Icon Size",
          disabled=function()
              return BL_Cfg("visibility") == "NEVER" or SizeMatchTarget("EUI_Bloodlust") ~= nil
          end,
          disabledTooltip=function()
              if BL_Cfg("visibility") == "NEVER" then return EllesmereUI.DisabledTooltip("Bloodlust Icon") end
              return SizeMatchTip("EUI_Bloodlust")
          end,
          rawTooltip=true,
          min=16, max=120, step=1, isPercent=false,
          getValue=function() return BL_Cfg("iconSize") or 40 end,
          setValue=function(v) BL_Set("iconSize", v); BL_Refresh() end })
    y = y - h

    -- Rows below are HIDDEN entirely while the icon is set to Never (the
    -- dropdown's DependentSetValue forces the rebuild on flips).
    if BL_Cfg("visibility") ~= "NEVER" then
    -- Icon Shape (+ Adjust Crop cog, preview eye) | Icon Zoom. Every key below
    -- reads Battle Res' value until it is changed here.
    row, h = W:DualRow(parent, y,
        { type="dropdown", text="Icon Shape",
          values=SHAPE_VALUES, order=SHAPE_ORDER,
          getValue=function() return BL_Cfg("shape") or "none" end,
          setValue=function(v) PickShape(BL_Set, v); BL_Refresh() end },
        { type="slider", text="Icon Zoom",
          disabled=function()
              local s = BL_Cfg("shape") or "none"
              return s ~= "none" and s ~= "cropped"
          end,
          disabledTooltip="This option requires Icon Shape to be set to None or Cropped",
          min=0, max=20, step=0.5, isPercent=false,
          getValue=function() return BL_Cfg("iconZoom") or 11 end,
          setValue=function(v) BL_Set("iconZoom", v); BL_Refresh() end })
    AttachCropCog(row._leftRegion, BL_Cfg, BL_Set, BL_Refresh)
    if not EllesmereUI._prebuilding then
        AttachPreviewEye(row._leftRegion, "lust", "Show Bloodlust preview",
            "Hide Bloodlust preview", "_EUI_Bloodlust_SetPreviewOwner", parent)
    end
    y = y - h

    -- Border Style | Border Size (+ Corner Radius cog, then the border color list).
    row, h = W:DualRow(parent, y,
        BorderStyleCfg(BL_Cfg, BL_Set, BL_Refresh),
        BorderSizeSliderCfg(BL_Cfg, BL_Set, BL_Refresh))
    AttachRadiusCog(row._rightRegion, BL_Cfg, BL_Set, BL_Refresh)
    EllesmereUI.BuildInlineSwatches(row._rightRegion, MakeBloodlustBorderColorSwatches())
    IndexBorderColor(parent)
    y = y - h

    row, h = W:DualRow(parent, y,
        { type="slider", text="Duration Size",
          min=8, max=30, step=1, isPercent=false,
          getValue=function() return BL_Cfg("durationSize") or 12 end,
          setValue=function(v) BL_Set("durationSize", v); BL_Refresh() end },
        { type="slider", text="Count Size",
          min=8, max=20, step=1, isPercent=false,
          getValue=function() return BL_Cfg("countSize") or 11 end,
          setValue=function(v) BL_Set("countSize", v); BL_Refresh() end })
    y = y - h

    do
        -- disabledFn/disabledText: optional, block the popup + grey the cog while
        -- the row it belongs to is disabled (Duration/Count Position pass neither
        -- and stay always-on, unchanged). anchorTo: optional, anchor the cog to
        -- something other than the row's own control while keeping rgn as parent
        -- (parenting it to the anchor instead would multiply the cog's disabled
        -- alpha by that anchor's, greying it into invisibility).
        local function _attachOffsetCog(rgn, popupTitle, xKey, yKey, disabledFn, disabledText, anchorTo)
            return EllesmereUI.BuildInlineCog(rgn, {
                title = popupTitle,
                rows = {
                    { type="slider", label="X Offset", min=-50, max=50, step=1,
                      get=function() return BL_Cfg(xKey) or 0 end,
                      set=function(v) BL_Set(xKey, v); BL_Refresh() end },
                    { type="slider", label="Y Offset", min=-50, max=50, step=1,
                      get=function() return BL_Cfg(yKey) or 0 end,
                      set=function(v) BL_Set(yKey, v); BL_Refresh() end },
                },
                gap = 6, chain = false, anchorTo = anchorTo,
                disabled = disabledFn, disabledTooltip = disabledText,
            })
        end
        _attachOffsetCog(row._leftRegion,  "Duration Position", "durationOffsetX", "durationOffsetY")
        _attachOffsetCog(row._rightRegion, "Count Position",    "countOffsetX",    "countOffsetY")

        -- Show Sated / Show Ready: independent toggles. Sated gates the real lockout
        -- countdown, Ready gates the label shown once that lockout is gone -- either,
        -- both or neither can be on.
        -- Toggle controls don't self-trigger a refresh pass (unlike sliders/
        -- dropdowns), so without the explicit RefreshPage() the Ready row below
        -- stays stale (not greyed/ungreyed) until something else repaints the page.
        row, h = W:DualRow(parent, y,
            { type="toggle", text="Show Icon when Sated",
              getValue=function() return BL_Cfg("showSated") ~= false end,
              setValue=function(v)
                  BL_Set("showSated", v); BL_Refresh(); EllesmereUI:RefreshPage()
              end },
            { type="toggle", text="Show Icon with Ready Text",
              tooltip="Shows Ready on the icon once the lockout ends.",
              getValue=function() return BL_Cfg("showReady") == true end,
              setValue=function(v)
                  BL_Set("showReady", v); BL_Refresh(); EllesmereUI:RefreshPage()
              end })
        y = y - h

        AttachToggleCog(row._leftRegion, "Sated Settings", "Desaturate when Sated",
            function() return BL_Cfg("desaturateSated") ~= false end,
            function(v) BL_Set("desaturateSated", v); BL_Refresh() end,
            function() return BL_Cfg("showSated") == false end, "Show Icon when Sated")

        -- Ready appearance: color swatch, offset cog and size slider on one row,
        -- disabled (not hidden) while Show Ready is off so the layout never
        -- reshuffles on the toggle.
        local function readyOff() return BL_Cfg("showReady") ~= true end
        row, h = W:DualRow(parent, y,
            { type="slider", text="Ready Size",
              disabled=readyOff,
              disabledTooltip="Show Icon with Ready Text",
              min=8, max=30, step=1, isPercent=false,
              getValue=function() return BL_Cfg("readySize") or 12 end,
              setValue=function(v) BL_Set("readySize", v); BL_Refresh() end },
            { type="label", text="" })
        y = y - h
        do
            local leftRgn = row._leftRegion
            -- The offset cog sits beside the slider and the swatch left of it,
            -- both parented to the row region like the other two.
            local readyCog = _attachOffsetCog(leftRgn, "Ready Position", "readyOffsetX", "readyOffsetY",
                readyOff, "Show Icon with Ready Text")
            local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(leftRgn, leftRgn:GetFrameLevel() + 5,
                function()
                    local c = BL_Cfg("readyColor")
                    if c then return c.r or 1, c.g or 1, c.b or 1 end
                    return 1, 1, 1
                end,
                function(r, g, b)
                    BL_Set("readyColor", { r = r, g = g, b = b })
                    BL_Refresh()
                end, false, EllesmereUI.INLINE_SWATCH_SIZE)
            PP.Point(swatch, "RIGHT", readyCog or leftRgn._control, "LEFT", -8, 0)
            -- The leftmost item: the label clamp's bound.
            leftRgn._lastInline = swatch
            EllesmereUI.RegisterWidgetRefresh(function()
                local off = readyOff()
                swatch:SetAlpha(off and 0.3 or 1)
                updateSwatch()
            end)
            -- The slider's own "disabled" already blocks clicks on itself; the
            -- swatch is a manual inline extra, so it needs the same click-block
            -- overlay the ActionBars range-color swatch uses.
            -- A hidden build hands back a stand-in swatch: no frame to block.
            if not EllesmereUI._prebuilding then
                local readyColorBlock = CreateFrame("Frame", nil, swatch)
                readyColorBlock:SetAllPoints()
                readyColorBlock:SetFrameLevel(swatch:GetFrameLevel() + 10)
                readyColorBlock:EnableMouse(true)
                readyColorBlock:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(swatch, EllesmereUI.DisabledTooltip("Show Icon with Ready Text"))
                end)
                readyColorBlock:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                EllesmereUI.RegisterWidgetRefresh(function()
                    readyColorBlock:SetShown(readyOff())
                end)
                readyColorBlock:SetShown(readyOff())
            end
        end
    end
    end   -- close Bloodlust hidden-while-Never gate

    _, h = W:Spacer(parent, y, 20); y = y - h

    return math.abs(y - yOffset)
end

-- The two sections' accessors and look picks, for the Appearance look
-- controls (EUI_Appearance_Adapters_Skins.lua): the same functions the rows
-- above call.
EllesmereUI._ModuleNS["EllesmereUIQoL"].BattleResLook = {
    Cfg = Cfg, Set = Set, P = P, BL_Cfg = BL_Cfg, BL_Set = BL_Set, BL_P = BL_P,
    BL_OWN_KEYS = BL_OWN_KEYS, END_MODE_KEY = END_MODE_KEY,
    TextModeOn = TextModeOn, IsCustomShape = IsCustomShape,
    Shape = PickShape, Crop = PickCrop, Radius = PickRadius,
    BorderStyle = PickBorderStyle, BorderSize = PickBorderSize,
    Color = PickColor, UseClass = PickUseClass,
    GradientOn = PickGradientOn, GradientDir = PickGradientDir,
    GradientStart = PickGradientStart, GradientColor = PickGradientColor, EndMode = PickEndMode,
}
