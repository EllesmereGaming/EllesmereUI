if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
-- EUI_GroupFinder_Options.lua: Group Finder settings page
-------------------------------------------------------------------------------
local ADDON_NAME = "EllesmereUIGroupFinder"
local ns = EllesmereUI._ModuleNS[ADDON_NAME]
if not ns then return end  -- module off: no page
local EUI = EllesmereUI

local PAGE_SEARCH = "Premade Search"
local PAGE_APPS = "Mythic+ Tracker"

-- The member and specialization icons' border color picks (the DISPLAY
-- swatches and the Appearance look controls call these,
-- EUI_Appearance_Adapters_Skins.lua): the mode (borderColorMode, unset =
-- Custom) and the Custom color.
local Look = {}
ns.EGF_Look = Look
function Look.PickMode(mode) ns.SetOwnListValue("borderColorMode", mode ~= "custom" and mode or nil) end
function Look.SetCustom(r, g, b, a) ns.SetOwnListValue("borderColor", { r = r, g = g, b = b, a = a }) end

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")

    local AddAppsSections, AddListSections, AddForeverSections

    -- the DISPLAY border color, both clients: Custom | Class Colored | Accent
    -- Colored (borderColorMode, unset = Custom, the color picked or the style's
    -- own). The Custom swatch opens its picker while Custom is the mode; a click
    -- on a dim swatch picks its mode.
    local function BorderColorSwatches(rgn)
        if not rgn then return end
        local function Mode() return ns.OwnListGet("borderColorMode") or "custom" end
        local function PickMode(mode)
            Look.PickMode(mode)
            EUI:RefreshPage()
        end
        local function ModeAlpha(mode) return function() return Mode() == mode and 1 or 0.3 end end
        EUI.BuildInlineSwatches(rgn, {
            { tooltip = "Custom Color", hasAlpha = true,
              getValue = function()
                  return ns.OwnListBorderCustomColor()
              end,
              setValue = function(r, g, b, a)
                  Look.SetCustom(r, g, b, a)
              end,
              onClick = function(self)
                  if Mode() ~= "custom" then PickMode("custom"); return end
                  if self._eabOrigClick then self._eabOrigClick(self) end
              end,
              refreshAlpha = ModeAlpha("custom") },
            { tooltip = "Class Colored", hasAlpha = false,
              getValue = function()
                  local _, cls = UnitClass("player")
                  local cc = cls and EUI.GetClassColor(cls)
                  if cc then return cc.r, cc.g, cc.b, 1 end
                  return 1, 1, 1, 1
              end,
              setValue = function() end,
              onClick = function() PickMode("class") end,
              refreshAlpha = ModeAlpha("class") },
            { tooltip = "Accent Colored", hasAlpha = false,
              getValue = function()
                  local a = EUI.ELLESMERE_GREEN
                  return a.r, a.g, a.b, 1
              end,
              setValue = function() end,
              onClick = function() PickMode("accent") end,
              refreshAlpha = ModeAlpha("accent") },
        })
    end

    -----------------------------------------------------------------------
    -- applications settings (greyed while the module's off)
    -----------------------------------------------------------------------
    local function APCfg() return ns.AppsCfg() end
    local function APGet(key, default)
        local c = APCfg()
        local v = c and c[key]
        if v == nil then return default end
        return v
    end
    local function APSet(key, val)
        local c = APCfg()
        if c then c[key] = val end
        ns.ApplyApplications()
    end
    local function ModOff() return not ns.Enabled() end
    local function APOff() return ModOff() or APGet("enabled", false) ~= true end
    local function APOffTip() return ModOff() and "Group Finder" or "Show Applications in Group Finder" end

    local function BuildSearchPage(pageName, parent, yOffset)
        local W = EUI.Widgets
        local y = yOffset
        local _, h

        -- sample groups up top, drawn as the list draws them
        if ns.OwnListPreviewBuild then
            EUI:SetContentHeader(ns.OwnListPreviewBuild)
        elseif EUI.ClearContentHeader then
            EUI:ClearContentHeader()
        end
        parent._showRowDivider = true

        -- the enable toggle reloads; the pgf warning takes the section's last row while it's loaded
        local PGFLoaded = ns.Blocked
        local function BgOpacity() return ns.OwnListGet("windowBgOpacity") or 100 end
        local function QuickOn() return EllesmereUIDB and EllesmereUIDB.quickSignup and true or false end
        _, h = W:SectionHeader(parent, "GENERAL", y); y = y - h
        -- the section's slots, two to a row; after(region) finishes one once its row stands
        local slots = {
            { type = "toggle", text = "Enable Group Finder",
              disabled = function() return PGFLoaded() and not ns.Enabled() end,
              disabledTooltip = "Premade Groups Filter", requireState = "disabled",
              tooltip = EUI.IS_FOREVER and "Requires a reload."
                  or "Requires a reload.",
              getValue = function() return ns.Enabled() end,
              setValue = function(v)
                  v = v and true or false
                  if v == ns.Enabled() then return end
                  -- only saved once the reload's confirmed
                  EUI:ShowConfirmPopup({
                      title       = v and "Enable Group Finder" or "Disable Group Finder",
                      message     = v and "Your UI will reload to turn on the Group Finder."
                                      or "Your UI will reload to turn off the Group Finder.",
                      confirmText = "Reload Now",
                      cancelText  = "Cancel",
                      reload      = true,
                      onConfirm   = function() ns.SetEnabled(v) end,
                      onCancel    = function() EUI:RefreshPage() end,
                  })
              end },
        }
        local after = {}
        -- the window look and the signup options are retail's (forever has no sign ups); the
        -- window is painted by Blizzard Skins+, which a standalone does not have
        if not EUI.IS_FOREVER and not EUI._IS_STANDALONE then
            slots[#slots + 1] = { type = "slider", text = "Background", min = 0, max = 100, step = 5,
              getValue = BgOpacity,
              setValue = function(v)
                  local was = BgOpacity() == 0
                  ns.SetWindowLook("windowBgOpacity", v)
                  -- the swatch greys out at 0
                  if was ~= (v == 0) then EUI:RefreshPage() end
              end }
            after[#slots] = function(rgn)
                EUI.BuildInlineSwatches(rgn, {
                    { tooltip = "Background tint color and strength.",
                      hasAlpha = true,
                      disabled = function() return BgOpacity() == 0 end,
                      disabledTooltip = "Background above 0",
                      getValue = function()
                          local c = ns.OwnListGet("windowBgColor")
                          if c then return c.r, c.g, c.b, c.a or 0.62 end
                          return 0, 0, 0, 0.62
                      end,
                      setValue = function(r, g, b, a)
                          ns.SetWindowLook("windowBgColor", { r = r, g = g, b = b, a = a })
                      end },
                })
            end
        end
        if not EUI.IS_FOREVER then
            -- the two signup switches are account-wide; the dropdown is a view over
            -- quickSignup and this profile's click count
            slots[#slots + 1] =
                { type = "dropdown", text = "Quick Signup",
                  tooltip = "Hold Shift to keep the note box open.",
                  values = { disabled = "Disabled", single = "Single-click", double = "Double-click", triple = "Triple-click" },
                  order = { "disabled", "single", "double", "triple" },
                  getValue = function()
                      if not QuickOn() then return "disabled" end
                      return ns.OwnListGet("signupClicks")
                  end,
                  setValue = function(v)
                      if v == "disabled" then
                          EllesmereUIDB.quickSignup = false
                      else
                          EllesmereUIDB.quickSignup = true
                          ns.SetOwnListValue("signupClicks", v)
                      end
                      if EUI._applyQuickSignup then EUI._applyQuickSignup() end
                  end }
            slots[#slots + 1] =
                { type = "toggle", text = "Persistent Signup Note",
                  tooltip = "A saved note you can copy into the Sign Up dialog.",
                  getValue = function() return EllesmereUIDB and EllesmereUIDB.persistSignupNote or false end,
                  setValue = function(v)
                      EllesmereUIDB.persistSignupNote = v
                      if EUI._applyPersistSignupNote then EUI._applyPersistSignupNote() end
                      EUI:RefreshPage()
                  end }
            after[#slots] = function(rgn)
                EUI.BuildInlineCog(rgn, {
                    gap = 9, tip = "Edit the saved signup note.",
                    disabled = function() return not (EllesmereUIDB and EllesmereUIDB.persistSignupNote) end,
                    disabledTooltip = "Persistent Signup Note",
                    show = function()
                        EUI:ShowInputPopup({
                            title = "Signup Note",
                            message = "Saved between reloads and relogs. In Group Finder, choose Copy, press Ctrl+C, then Ctrl+V.",
                            placeholder = "Enter signup note...",
                            initialText = EUI.GetPersistentSignupNote(),
                            maxLetters = 63,
                            inputHeight = 70,
                            multiline = true,
                            showCount = true,
                            allowEmpty = true,
                            confirmText = "Save",
                            onConfirm = function(note) EUI.SetPersistentSignupNote(note or "") end,
                        })
                    end,
                })
            end
            slots[#slots + 1] =
                { type = "toggle", text = "Cancel Oldest Application",
                  tooltip = "At the application limit, cancels your oldest one to make room.",
                  getValue = function() return ns.Cfg().cancelOldest == true end,
                  setValue = function(v) ns.Cfg().cancelOldest = v and true or false end }
            slots[#slots + 1] =
                { type = "toggle", text = "Cancel Mismatched Applications",
                  tooltip = "Cancels applications that no longer match your filters.",
                  getValue = function() return ns.Cfg().autoCancelMismatch == true end,
                  setValue = function(v) ns.Cfg().autoCancelMismatch = v and true or nil end }
        end
        for i = 1, #slots, 2 do
            local row
            row, h = W:DualRow(parent, y, slots[i], slots[i + 1] or EUI.BlankRowCfg());  y = y - h
            if after[i] then after[i](row._leftRegion) end
            if after[i + 1] then after[i + 1](row._rightRegion) end
        end
        if PGFLoaded() then
            _, h = W:DualRow(parent, y,
                { type = "label", text = EUI.COLOR_CODES.ERROR
                    .. EllesmereUI.L("Premade Groups Filter is loaded. Disable it to use the Group Finder.") .. "|r" },
                EUI.BlankRowCfg());  y = y - h
        end

        if EUI.IS_FOREVER then y = AddForeverSections(parent, y) else y = AddListSections(parent, y) end

        _, h = W:Spacer(parent, y, 20); y = y - h
        parent:SetHeight(math.abs(y - yOffset))
        return math.abs(y - yOffset)
    end

    -- applications page, reset buttons with it
    local function BuildAppsPage(parent, yOffset)
        local W = EUI.Widgets
        local y = yOffset
        local _, h
        if EUI.ClearContentHeader then EUI:ClearContentHeader() end
        parent._showRowDivider = true
        y = AddAppsSections(parent, y)
        _, h = W:Spacer(parent, y, 20); y = y - h
        parent:SetHeight(math.abs(y - yOffset))
        return math.abs(y - yOffset)
    end

    -- forever's group list: the retail settings that fit it (no sign ups, specs or ratings there)
    function AddForeverSections(parent, y)
        local W = EUI.Widgets
        local _, h
        local function Shown(key)
            local v = ns.Cfg()[key]
            if v == nil then v = ns.DEFAULTS[key] end
            return v and true or false
        end
        local function SetShown(key, v)
            ns.Cfg()[key] = v and true or false
            if ns.Redecorate then ns.Redecorate() end
        end
        _, h = W:SectionHeader(parent, "RESULTS LIST", y); y = y - h
        _, h = W:DualRow(parent, y,
            { type = "slider", text = "Leader Text Size", min = 8, max = 20, step = 1,
              getValue = function() return ns.OwnListSize("titleSize") end,
              setValue = function(v) ns.SetOwnListSize("titleSize", v) end },
            { type = "slider", text = "Label Text Size", min = 8, max = 20, step = 1,
              tooltip = "Size of the level and zone line.",
              getValue = function() return ns.OwnListSize("lineSize") end,
              setValue = function(v) ns.SetOwnListSize("lineSize", v) end })
        y = y - h
        _, h = W:DualRow(parent, y,
            { type = "slider", text = "Activity Text Size", min = 8, max = 20, step = 1,
              getValue = function() return ns.OwnListSize("nameSize") end,
              setValue = function(v) ns.SetOwnListSize("nameSize", v) end },
            { type = "slider", text = "Row Height", min = 28, max = 64, step = 1,
              getValue = function() return ns.OwnListRowHeight() end,
              setValue = function(v) ns.SetOwnListRowHeight(v) end })
        y = y - h
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Members in Tooltip",
              getValue = function() return Shown("classTooltip") end,
              setValue = function(v) SetShown("classTooltip", v) end },
            EUI.BlankRowCfg())
        y = y - h

        _, h = W:SectionHeader(parent, "DISPLAY", y); y = y - h
        local function Ours() return ns.OwnListGet("roleIcons") == "ellesmere" end
        local function Circle() return not Ours() or ns.OwnListGet("iconShape") ~= "square" end
        _, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Role Icon Style",
              values = { blizzard = "Blizzard", ellesmere = "EllesmereUI" }, order = { "blizzard", "ellesmere" },
              getValue = function() return ns.OwnListGet("roleIcons") end,
              setValue = function(v) ns.SetOwnListValue("roleIcons", v); EUI:RefreshPage() end },
            { type = "slider", text = "Role Icon Size", min = 100, max = 160, step = 5,
              getValue = function() return tonumber(ns.Cfg().iconSize) or ns.DEFAULTS.iconSize end,
              setValue = function(v)
                  ns.Cfg().iconSize = v
                  if ns.Redecorate then ns.Redecorate() end
              end })
        y = y - h
        _, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Icon Shape",
              values = { circle = "Circle", square = "Square" }, order = { "circle", "square" },
              disabled = function() return not Ours() end, disabledTooltip = "Role Icon Style: EllesmereUI",
              getValue = function() return ns.OwnListGet("iconShape") end,
              setValue = function(v) ns.SetOwnListValue("iconShape", v); EUI:RefreshPage() end },
            { type = "dropdown", text = "Missing Role Icons",
              values = { none = "None", blizzard = "Blizzard", ellesmere = "EllesmereUI" }, order = { "none", "blizzard", "ellesmere" },
              getValue = function() return ns.OwnListGet("missingIcons") end,
              setValue = function(v) ns.SetOwnListValue("missingIcons", v) end })
        y = y - h
        local texValues, texOrder = EUI.GetBorderTextureDropdown()
        local borderRow
        borderRow, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Border Style", undoDeep = true,
              values = texValues, order = texOrder,
              disabled = Circle, disabledTooltip = "Icon Shape: Square",
              getValue = function() return ns.OwnListGet("borderTexture") end,
              setValue = function(v)
                  -- a new style starts on its own color (an undo replay finds
                  -- the old style and color already back: the color stays)
                  if v ~= ns.OwnListGet("borderTexture") then ns.SetOwnListValue("borderColor", nil) end
                  ns.SetOwnListValue("borderTexture", v)
                  EUI:RefreshPage(true)
              end },
            { type = "slider", text = "Border Size", min = 0, max = 4, step = 1,
              disabled = function() return not Ours() end, disabledTooltip = "Role Icon Style: EllesmereUI",
              getValue = function() return tonumber(ns.OwnListGet("borderSize")) or 0 end,
              setValue = function(v) ns.SetOwnListValue("borderSize", v) end })
        y = y - h
        BorderColorSwatches(borderRow and borderRow._rightRegion)
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Show Group Leader",
              tooltip = "Shows a crown over the leader's icon.",
              getValue = function() return Shown("leaderCrown") end,
              setValue = function(v) SetShown("leaderCrown", v) end },
            { type = "toggle", text = "Dungeon Names",
              tooltip = "Short names, like BRD, on dungeon squares.",
              getValue = function() return Shown("dungeonAbbr") end,
              setValue = function(v) SetShown("dungeonAbbr", v) end })
        y = y - h
        return y
    end

    -- results list, display, the applicant list
    function AddListSections(parent, y)
        local W = EUI.Widgets
        local _, h
        _, h = W:SectionHeader(parent, "RESULTS LIST", y); y = y - h
        _, h = W:DualRow(parent, y,
            { type = "slider", text = "Title Text Size", min = 8, max = 20, step = 1,
              getValue = function() return ns.OwnListSize("titleSize") end,
              setValue = function(v) ns.SetOwnListSize("titleSize", v) end },
            { type = "slider", text = "Label Text Size", min = 8, max = 20, step = 1,
              tooltip = "Size of the playstyle and region tag line.",
              getValue = function() return ns.OwnListSize("lineSize") end,
              setValue = function(v) ns.SetOwnListSize("lineSize", v) end })
        y = y - h
        _, h = W:DualRow(parent, y,
            { type = "slider", text = "Dungeon / Raid Text Size", min = 8, max = 20, step = 1,
              getValue = function() return ns.OwnListSize("nameSize") end,
              setValue = function(v) ns.SetOwnListSize("nameSize", v) end },
            { type = "toggle", text = "Colored Group Names",
              tooltip = "Green for new groups, red when declined or locked.",
              getValue = function() return ns.Cfg().nameColors == true end,
              setValue = function(v)
                  ns.Cfg().nameColors = v and true or false
                  if ns.Redecorate then ns.Redecorate() end
              end })
        y = y - h
        _, h = W:DualRow(parent, y,
            { type = "slider", text = "Row Height", min = 20, max = 64, step = 1,
              tooltip = "Lines that no longer fit drop off, bottom first.",
              getValue = function() return ns.OwnListRowHeight() end,
              setValue = function(v) ns.SetOwnListRowHeight(v) end },
            { type = "toggle", text = "Applied Groups on Top",
              getValue = function() return ns.OwnListGet("appsFirst") ~= false end,
              setValue = function(v) ns.SetOwnListValue("appsFirst", v and true or false) end })
        y = y - h
        -- status color: a checklist, one color each
        local LINE_ITEMS = {
            { key = "lineDelisted",  label = "Delisted" },
            { key = "lineSigned",    label = "Signed Up" },
            { key = "lineAccepted",  label = "Accepted" },
            { key = "lineCancelled", label = "Canceled" },
            { key = "lineDeclined",  label = "Declined" },
            { key = "lineMismatch",  label = "No Longer Matches" },
        }
        for _, it in ipairs(LINE_ITEMS) do it.fixed = true end  -- a plain checklist, no reordering
        local lineRow
        lineRow, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Row Highlight",
              values = { none = "None", underline = "Underline", row = "Full Row" }, order = { "none", "underline", "row" },
              getValue = function()
                  local v = ns.OwnListGet("statusStyle")
                  return (v == "row" or v == "none") and v or "underline"
              end,
              setValue = function(v) ns.SetOwnListValue("statusStyle", v) end },
            { type = "dropdown", text = "Results Visibility",
              values = { dimmed = "Dimmed", hidden = "Hidden" }, order = { "dimmed", "hidden" },
              getValue = function() return ns.OwnListGet("visibility") end,
              setValue = function(v)
                  if v == ns.OwnListGet("visibility") then return end
                  ns.SetOwnListValue("visibility", v)
                  if ns.DimFiltersChanged then ns.DimFiltersChanged() end
              end })
        y = y - h
        do
            local rgn = lineRow._leftRegion
            -- the effect's style and each status's color (the list's own
            -- colors and keys: ns.STATUS_LINES, EUI_GroupFinder_ResultsList.lua)
            local function Picker(key, label)
                local line = ns.STATUS_LINES[key]
                return { type = "colorpicker", label = label,
                    get = function()
                        local c = ns.OwnListGet(line[5])
                        if type(c) == "table" then return c.r, c.g, c.b end
                        return line[2], line[3], line[4]
                    end,
                    set = function(r, g, b) ns.SetOwnListValue(line[5], { r = r, g = g, b = b }) end }
            end
            EUI.BuildInlineCog(rgn, {
                title = "Row Highlight",
                openUp = true,  -- a tall menu: up into the page, not off its bottom
                rows = {
                    { type = "reordercheck", label = "Visibility", items = LINE_ITEMS, undo = true,
                      get = function(key) return ns.OwnListGet(key) ~= false end,
                      set = function(key, v) ns.SetOwnListValue(key, v and true or false) end },
                    Picker("lineDelisted", "Delisted Color"),
                    { type = "slider", label = "Delisted Opacity", min = 0, max = 100, step = 5,
                      get = function() return tonumber(ns.OwnListGet("delistedOpacity")) or 50 end,
                      set = function(v) ns.SetOwnListValue("delistedOpacity", v) end },
                    Picker("lineSigned", "Signed Up Color"),
                    Picker("lineAccepted", "Accepted Color"),
                    Picker("lineCancelled", "Canceled Color"),
                    Picker("lineDeclined", "Declined Color"),
                    Picker("lineMismatch", "No Longer Matches Color"),
                },
            })
        end
        local rioRow
        rioRow, h = W:DualRow(parent, y,
            { type = "toggle", text = "Raider.IO Rating Colors",
              disabled = function() return not (RaiderIO and RaiderIO.GetScoreColor) end,
              disabledTooltip = "Raider.IO",
              getValue = function() return ns.Cfg().rioRatingColors ~= false end,
              setValue = function(v)
                  ns.Cfg().rioRatingColors = v and true or false
                  if ns.Redecorate then ns.Redecorate() end
              end },
            { type = "toggle", text = "Members in Tooltip",
              tooltip = "Adds the members' names to a group's tooltip.",
              getValue = function() return ns.Cfg().classTooltip ~= false end,
              setValue = function(v) ns.Cfg().classTooltip = v and true or false; EUI:RefreshPage() end });  y = y - h
        do
            -- the rating text shows with the game's colors too, so the cog stays
            -- open without Raider.IO
            EUI.BuildInlineCog(rioRow._leftRegion, {
                title = "Rating Text",
                rows = {
                    { type = "slider", label = "Rating Text Size", min = 8, max = 20, step = 1,
                      get = function() return ns.OwnListSize("scoreSize") end,
                      set = function(v) ns.SetOwnListSize("scoreSize", v) end },
                },
            })
            -- the class icon themes are the friends list's
            local Kit = EUI.FriendsKit
            local values = { below = "Names Below", text = "Text", spec = "Default Spec Icons", specEUI = "EllesmereUI Spec Icons" }
            local order = { "below", "text", "---1", "spec", "specEUI", "---2" }
            for _, k in ipairs(Kit.ICON_STYLE_ORDER) do
                values[k] = Kit.ICON_STYLE_VALUES[k]
                order[#order + 1] = k
            end
            EUI.BuildInlineCog(rioRow._rightRegion, {
                title = "Member Display",
                disabled = function() return ns.Cfg().classTooltip == false end,
                disabledTooltip = "Members in Tooltip",
                rows = {
                    { type = "dropdown", label = "Member Style", values = values, order = order, ddWidth = 170,
                      tooltip = "How group members are listed in the tooltip.",
                      get = function() return ns.Cfg().memberStyle or "below" end,
                      set = function(v) ns.Cfg().memberStyle = v end },
                },
            })
        end

        _, h = W:SectionHeader(parent, "DISPLAY", y); y = y - h
        local function Circle() return ns.OwnListGet("iconShape") ~= "square" end
        _, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Icon Shape",
              values = { circle = "Circle", square = "Square" }, order = { "circle", "square" },
              getValue = function() return ns.OwnListGet("iconShape") end,
              setValue = function(v) ns.SetOwnListValue("iconShape", v); EUI:RefreshPage(true) end },
            { type = "slider", text = "Role Icon Size", min = 100, max = 160, step = 5,
              getValue = function() return tonumber(ns.Cfg().iconSize) or ns.DEFAULTS.iconSize end,
              setValue = function(v)
                  ns.Cfg().iconSize = v
                  if ns.Redecorate then ns.Redecorate() end
              end })
        y = y - h
        local texValues, texOrder = EUI.GetBorderTextureDropdown()
        local borderRow
        borderRow, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Border Style", undoDeep = true,
              values = texValues, order = texOrder,
              disabled = Circle, disabledTooltip = "Icon Shape: Square",
              getValue = function() return ns.OwnListGet("borderTexture") end,
              setValue = function(v)
                  -- a new style starts on its own color (an undo replay finds
                  -- the old style and color already back: the color stays)
                  if v ~= ns.OwnListGet("borderTexture") then ns.SetOwnListValue("borderColor", nil) end
                  ns.SetOwnListValue("borderTexture", v)
                  EUI:RefreshPage(true)
              end },
            { type = "slider", text = "Border Size", min = 0, max = 4, step = 1,
              getValue = function() return tonumber(ns.OwnListGet("borderSize")) or 0 end,
              setValue = function(v) ns.SetOwnListValue("borderSize", v) end })
        y = y - h
        BorderColorSwatches(borderRow and borderRow._rightRegion)
        _, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Missing Role Icons",
              values = { none = "None", blizzard = "Blizzard", ellesmere = "EllesmereUI" }, order = { "none", "blizzard", "ellesmere" },
              getValue = function() return ns.OwnListGet("missingIcons") end,
              setValue = function(v)
                  ns.SetOwnListValue("missingIcons", v)
                  if ns.Redecorate then ns.Redecorate() end  -- blizzard's list too
              end },
            { type = "dropdown", text = "Raid Role Icons",
              values = { ellesmere = "EllesmereUI", blizzard = "Blizzard" }, order = { "ellesmere", "blizzard" },
              getValue = function() return ns.OwnListGet("raidRoleIcons") end,
              setValue = function(v) ns.SetOwnListValue("raidRoleIcons", v) end })
        y = y - h
        local rowArtCfg = { type = "toggle", text = "Row Art",
            getValue = function() return ns.Cfg().extraRowArt == true end,
            setValue = function(v)
                ns.Cfg().extraRowArt = v and true or false
                if ns.GFRetagRows then ns.GFRetagRows() end
            end }
        local function Shown(key, default)
            local v = ns.Cfg()[key]
            if v == nil then v = ns.DEFAULTS[key] end
            if v == nil then v = default end
            return v and true or false
        end
        local function SetShown(key, v)
            ns.Cfg()[key] = v and true or false
            if ns.Redecorate then ns.Redecorate() end
        end
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Show Specialization",
              getValue = function() return Shown("specIcons") end,
              setValue = function(v) SetShown("specIcons", v) end },
            { type = "toggle", text = "Show Group Leader",
              tooltip = "Shows a crown over the leader's icon.",
              getValue = function() return Shown("leaderCrown") end,
              setValue = function(v) SetShown("leaderCrown", v) end })
        y = y - h
        -- the third line: playstyle and region tag (rows already drawn take them now)
        local function SetLine(key, v)
            ns.Cfg()[key] = v and true or false
            if ns.Redecorate then ns.Redecorate() end
            if ns.GFRetagRows then ns.GFRetagRows() end
        end
        local tagsCfg
        if ns.RegionList() then
            tagsCfg = { type = "toggle", text = "Region Tags",
                getValue = function() return Shown("extraRegionTags", true) end,
                setValue = function(v) SetLine("extraRegionTags", v) end }
        end
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Leader Rating",
              getValue = function() return Shown("leaderRating") end,
              setValue = function(v) SetShown("leaderRating", v) end },
            { type = "toggle", text = "Show Playstyle",
              getValue = function() return Shown("extraShowPlaystyle", true) end,
              setValue = function(v) SetLine("extraShowPlaystyle", v) end })
        y = y - h
        local notesCfg = { type = "toggle", text = "Show Group Notes",
            tooltip = "Hover the group to read the whole note.",
            getValue = function() return ns.OwnListGet("groupNotes") == true end,
            setValue = function(v) ns.SetOwnListValue("groupNotes", v and true or false) end }
        -- Row Art closes the section, so a blank slot only ever sits in its last row
        if tagsCfg then
            _, h = W:DualRow(parent, y, tagsCfg, notesCfg); y = y - h
            _, h = W:DualRow(parent, y, rowArtCfg, EUI.BlankRowCfg())
        else
            _, h = W:DualRow(parent, y, notesCfg, rowArtCfg)
        end
        y = y - h

        -- the filter's dungeon / raid squares
        local function SetSquares(key, v)
            ns.Cfg()[key] = v and true or false
            if ns.Search_Layout then ns.Search_Layout() end
        end
        _, h = W:SectionHeader(parent, "DUNGEON / RAID ROW", y); y = y - h
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Dungeon Names",
              tooltip = "Short names, like KR, on dungeon squares.",
              getValue = function() return ns.Cfg().dungeonAbbr == true end,
              setValue = function(v) SetSquares("dungeonAbbr", v) end },
            { type = "toggle", text = "Dungeon Keystone Level",
              tooltip = "Shows your best keystone level this season.",
              getValue = function() return ns.Cfg().dungeonScore == true end,
              setValue = function(v) SetSquares("dungeonScore", v) end })
        y = y - h

        -- what Hide Applicant Info hides (the profile's streamer* keys)
        local HIDE_INFO_ITEMS = {
            { key = "streamerTitle",   label = "Title" },
            { key = "streamerDungeon", label = "Dungeon" },
            { key = "streamerNames",   label = "Class Names",    tooltip = "Shows class instead of name." },
            { key = "streamerSpec",    label = "Specialization" },
            { key = "streamerIlvl",    label = "Item Level" },
            { key = "streamerRating",  label = "Rating" },
            { key = "streamerKey",     label = "Key" },
            { key = "streamerNote",    label = "Note" },
        }
        -- the entries the applicant hover tooltip shows (Title and Dungeon are the listing's)
        local TIP_HIDE_KEYS = { "streamerNames", "streamerSpec", "streamerIlvl", "streamerRating", "streamerKey", "streamerNote" }
        _, h = W:SectionHeader(parent, "APPLICANT LIST", y); y = y - h
        local applicantRow
        applicantRow, h = W:DualRow(parent, y,
            { type = "slider", text = "Applicant Row Height", min = 20, max = 64, step = 1,
              getValue = function() return ns.OwnListGet("applicantRowHeight") or 36 end,
              setValue = function(v) ns.SetOwnListValue("applicantRowHeight", v) end },
            -- placeholder, the checklist replaces it
            { type = "dropdown", text = "Hide Applicant Info",
              values = { __placeholder = "..." }, order = { "__placeholder" },
              getValue = function() return "__placeholder" end,
              setValue = function() end })
        y = y - h
        -- Compare Profiles reads the boxes, frameless pass included.
        local function InfoHidden(key) return ns.OwnListGet(key) == true end
        EUI.CompareCheckItems(applicantRow._rightRegion, "Hide Applicant Info", HIDE_INFO_ITEMS, InfoHidden)
        if not EUI._prebuilding then
            local rgn = applicantRow._rightRegion
            if rgn._control then rgn._control:Hide() end
            local dd, ddRefresh = EUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2, HIDE_INFO_ITEMS,
                InfoHidden,
                function(key, v)
                    ns.SetOwnListValue(key, v and true or false)
                    EUI:RefreshPage()  -- the Hide in Tooltip cog follows the tooltip entries
                end, nil, nil, nil, nil, nil, { undo = true })
            EUI.PanelPP.Point(dd, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = dd
            rgn._lastInline = nil
            EUI.RegisterWidgetRefresh(ddRefresh)
        end
        -- after the checklist took the control's place, so the cog sits left of it
        EUI.BuildInlineCog(applicantRow._rightRegion, {
            title = "Hide Applicant Info",
            -- Hide in Tooltip acts only on the entries the tooltip shows
            disabled = function()
                for _, key in ipairs(TIP_HIDE_KEYS) do
                    if ns.OwnListGet(key) == true then return false end
                end
                return true
            end,
            disabledTooltip = "a Hide Applicant Info entry",
            rows = {
                { type = "toggle", label = "Hide in Tooltip",
                  tooltip = "Off: the hover tooltip and Raider.IO stay as the game shows them.",
                  get = function() return ns.OwnListGet("streamerTooltip") == true end,
                  set = function(v) ns.SetOwnListValue("streamerTooltip", v and true or false) end },
            },
        })
        _, h = W:DualRow(parent, y,
            { type = "toggle", text = "Class Colored Role Icons",
              getValue = function() return ns.OwnListGet("roleClassColors") == true end,
              setValue = function(v) ns.SetOwnListValue("roleClassColors", v and true or false) end },
            { type = "dropdown", text = "Applicant Icon Position",
              tooltip = "Where the leaver icon and the friend, guild and recent ally icon sit.",
              values = { left = "Left of Name", right = "Right of Name" }, order = { "left", "right" },
              getValue = function() return ns.OwnListGet("applicantIconSide") end,
              setValue = function(v) ns.SetOwnListValue("applicantIconSide", v) end })
        y = y - h
        _, h = W:DualRow(parent, y,
            { type = "dropdown", text = "Group Marker",
              tooltip = "How applicants who signed up together are marked.",
              values = { dot = "Dot", branch = "Branch", bracket = "Bracket" },
              order = { "dot", "branch", "bracket" },
              getValue = function() return ns.OwnListGet("groupMarker") end,
              setValue = function(v) ns.SetOwnListValue("groupMarker", v) end },
            { type = "toggle", text = "Group Icon",
              tooltip = "Shows a group icon and the group's size after the leader's name.",
              getValue = function() return ns.OwnListGet("groupIcon") == true end,
              setValue = function(v) ns.SetOwnListValue("groupIcon", v and true or false) end })
        y = y - h
        return y
    end

    local function ResetMessage(scope)
        if scope == "session" then return EllesmereUI.L("Reset the session application counts to zero?") end
        if scope == "account" then return EllesmereUI.L("Reset the account application counts to zero?") end
        return EllesmereUI.L("Reset the character application counts to zero?")
    end

    AddAppsSections = function(parent, y)
        local W = EUI.Widgets
        local _, h

        _, h = W:SectionHeader(parent, "M+ APPLICATIONS", y); y = y - h

        local scopeValues = { session = "Session", character = "Character", account = "Account" }
        _, h = W:DualRow(parent, y,
            { type="toggle", text="Show Applications in Group Finder",
              tooltip="A sidebar bar counting your Mythic+ application results.",
              disabled=ModOff, disabledTooltip="Group Finder",
              getValue=function() return APGet("enabled", false) == true end,
              setValue=function(v) APSet("enabled", v and true or false); EUI:RefreshPage() end },
            { type="dropdown", text="Counts Shown",
              tooltip="Hover the card for all three.",
              values=scopeValues, order={ "session", "character", "account" },
              disabled=APOff, disabledTooltip=APOffTip,
              getValue=function() return APGet("scope", "character") end,
              setValue=function(v) APSet("scope", v) end });  y = y - h

        -- application visibility: which results show on the bar (all on when unset)
        local VIS_LABEL = "Application Visibility"
        local VIS_ITEMS = {
            { key = "showAccepted",  label = "Accepted" },
            { key = "showDeclined",  label = "Declined" },
            { key = "showDelisted",  label = "Delisted" },
            { key = "showCancelled", label = "Cancelled" },
        }
        -- search only sees labels + tooltips, so this hidden entry carries the
        -- checklist's names
        if EllesmereUI._RegisterSearchEntry then
            local words = {}
            for i = 1, #VIS_ITEMS do
                local label = VIS_ITEMS[i].label
                words[#words + 1] = label
                local loc = EllesmereUI.L(label)
                if loc ~= label then words[#words + 1] = loc end
            end
            local labelLoc = EllesmereUI.L(VIS_LABEL)
            EllesmereUI._RegisterSearchEntry(VIS_LABEL, labelLoc ~= VIS_LABEL and labelLoc or nil,
                table.concat(words, " "), EllesmereUI._buildingModule, EllesmereUI._buildingPage,
                EllesmereUI._SearchSection(parent))
        end

        -- built-in textures, then sharedmedia's
        local tex, names, order = ns.BarTextureTables()
        local texValues, texOrder = {}, {}
        for _, key in ipairs(order) do
            if key ~= "---" then texValues[key] = names[key] or key end
            texOrder[#texOrder + 1] = key
        end
        texValues._menuOpts = { itemHeight = 28, background = function(key) return tex[key] end }
        local visRow
        visRow, h = W:DualRow(parent, y,
            -- placeholder, the checklist replaces it
            { type="dropdown", text=VIS_LABEL,
              disabled=APOff, disabledTooltip=APOffTip,
              values={ __placeholder = "..." }, order={ "__placeholder" },
              getValue=function() return "__placeholder" end,
              setValue=function() end },
            { type="dropdown", text="Bar Texture", values=texValues, order=texOrder,
              disabled=APOff, disabledTooltip=APOffTip,
              getValue=function() return APGet("texture", "none") end,
              setValue=function(v) APSet("texture", v) end });  y = y - h

        local function VisGet(key) return APGet(key, true) == true end
        -- Compare Profiles reads the boxes, frameless pass included.
        EUI.CompareCheckItems(visRow._leftRegion, VIS_LABEL, VIS_ITEMS, VisGet)
        if not EUI._prebuilding then
            local rgn = visRow._leftRegion
            if rgn._control then rgn._control:Hide() end
            local visDD, visDDRefresh = EUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2, VIS_ITEMS, VisGet,
                function(key, v) APSet(key, v and true or false) end,
                nil, nil, nil, nil, nil, { undo = true, disabled = APOff, disabledTooltip = APOffTip })
            EUI.PanelPP.Point(visDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = visDD
            rgn._lastInline = nil
            EUI.RegisterWidgetRefresh(visDDRefresh)
        end

        _, h = W:DualRow(parent, y,
            { type="toggle", text="Show Title",
              disabled=APOff, disabledTooltip=APOffTip,
              getValue=function() return APGet("showTitle", true) ~= false end,
              setValue=function(v) APSet("showTitle", v and true or false) end },
            EUI.BlankRowCfg());  y = y - h

        _, h = W:SectionHeader(parent, "RESET APPLICATION COUNTS", y); y = y - h
        local function Reset(label, scope)
            return function()
                EUI:ShowConfirmPopup({
                    title = label,
                    message = ResetMessage(scope),
                    confirmText = "Reset", cancelText = "Cancel",
                    onConfirm = function() ns.ResetApplications(scope) end,
                })
            end
        end
        -- on / off only changes with a reload, so build time is enough
        local offOpts
        if ModOff() then
            local tip = EUI.DisabledTooltip("Group Finder")
            offOpts = { { disabled = true, tooltip = tip }, { disabled = true, tooltip = tip }, { disabled = true, tooltip = tip } }
        end
        _, h = W:WideTripleButton(parent, "Reset Session", "Reset Character", "Reset Account", y,
            Reset("Reset Session", "session"), Reset("Reset Character", "character"), Reset("Reset Account", "account"),
            nil, offOpts)
        y = y - h
        return y
    end

    -- Compare Profiles' peek repaints the own-listing header preview under
    -- the other profile (it skips itself while hidden, sizes the header).
    EUI._comparePreview = EUI._comparePreview or {}
    EUI._comparePreview[ADDON_NAME] = function()
        if ns.OwnListPreviewPaint then ns.OwnListPreviewPaint() end
    end

    EUI:RegisterModule(ADDON_NAME, {
        title       = "Group Finder",
        description = EUI.IS_FOREVER and "Group list and search filters in the Looking For Group window."
            or "Premade Groups search filters, group list, applicant list and application tools in the Dungeons & Raids window.",
        -- no applications on forever
        pages       = EUI.IS_FOREVER and { PAGE_SEARCH } or { PAGE_SEARCH, PAGE_APPS },
        buildPage   = function(pageName, parent, yOffset)
            if pageName == PAGE_APPS then return BuildAppsPage(parent, yOffset) end
            return BuildSearchPage(pageName, parent, yOffset)
        end,
        -- a cached page whose header was dropped builds it again
        getHeaderBuilder = function(pageName)
            if pageName == PAGE_SEARCH then return ns.OwnListPreviewBuild end
        end,
        onReset     = function()
            ns.ResetSettings()
            -- the account-wide sign up switches live on this page
            if EllesmereUIDB then
                EllesmereUIDB.quickSignup = false
                EllesmereUIDB.persistSignupNote = false
                EllesmereUIDB.signupNote = nil
            end
            if EUI._applyQuickSignup then EUI._applyQuickSignup() end
            if EUI._applyPersistSignupNote then EUI._applyPersistSignupNote() end
            if ns.ResetOwnList then ns.ResetOwnList() end
            if ns.Enabled() and not EUI.IS_FOREVER then
                ns.Search_Layout()
                ns.ApplyApplications()
            end
        end,
    })
end)
-- LoadOnDemand: PLAYER_LOGIN already fired, so run it now.
if IsLoggedIn() then initFrame:GetScript("OnEvent")(initFrame) end
