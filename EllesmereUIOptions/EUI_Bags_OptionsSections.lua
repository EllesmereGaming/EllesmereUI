if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bags_OptionsSections.lua: the sections the Bags and Bank pages share; every control reads and writes through ctx.

if not EllesmereUI._ModuleNS["EllesmereUIBags"] then return end

local CreateFrame = EllesmereUI._Pool.CreateFrame
local BagsNS = EllesmereUI._ModuleNS["EllesmereUIBags"]

local Sections = {}
EllesmereUI._BagsSections = Sections

local function ResetAndRefreshBagLayout()
    local bags = _G.EUI_Bags
    if not bags then return end
    bags._asCols = nil
    bags._asMaxGridW = nil
    bags._asMaxH = nil
    bags._compactCols, bags._compactW = nil, nil
    if bags.RefreshInventory then bags:RefreshInventory() end
end

local function ResetLayout(ctx)
    if ctx.win == "bank" then ctx.refresh() else ResetAndRefreshBagLayout() end
end

-- slot size / spacing: the sliders fire every step while dragging,
-- so the windows lay out once per frame at most
local relayoutQueued = false
local function Relayout()
    relayoutQueued = false
    ResetAndRefreshBagLayout()
    BagsNS.RefreshOpenBank()
end
local function RelayoutSoon()
    if relayoutQueued then return end
    relayoutQueued = true
    C_Timer.After(0, Relayout)
end

-- "grid" | "list" | "compact" (any other saved value reads as Grid)
local function DisplayValue(ctx)
    local m = ctx.get("bagDisplayMode")
    return (m == "list" or m == "compact") and m or "grid"
end

-- BLANK keeps the Bags page's pairing; the bank flows its cells two per row.
local BLANK = {}
local function Cell(cfg, only, post) return { cfg = cfg, only = only, post = post } end

local function Flow(parent, y, ctx, cells)
    local W = EllesmereUI.Widgets
    local list = {}
    for _, c in ipairs(cells) do
        if c == BLANK then
            if ctx.win == "bags" then list[#list + 1] = c end
        elseif not c.only or c.only == ctx.win then
            list[#list + 1] = c
        end
    end
    local h
    for i = 1, #list, 2 do
        local a, b = list[i], list[i + 1]
        if b == BLANK then b = nil end
        local row
        row, h = W:DualRow(parent, y, a.cfg, b and b.cfg or EllesmereUI.BlankRowCfg()); y = y - h
        if a.post then a.post(row._leftRegion) end
        if b and b.post then b.post(row._rightRegion) end
    end
    return y
end

local B = {}

-------------------------------------------------------------------------------
--  VIEWS
-------------------------------------------------------------------------------
function B.views(parent, y, ctx, header)
    local W = EllesmereUI.Widgets
    local G, S = ctx.get, ctx.set
    local bank = ctx.win == "bank"
    local h, _
    _, h = W:SectionHeader(parent, header, y); y = y - h

    -- per window: above the bank's Synced with Bags overlay
    if bank then
        _, h = W:DualRow(parent, y,
            { type="dropdown", text="Default Bank View",
              values = { all="All Items", tabs="All Bank Tabs" },
              order  = { "all", "tabs" },
              getValue=function() return BagsNS.BankDefaultViewGet() end,
              setValue=function(v)
                  BagsNS.BankDefaultViewSet(v)
                  BagsNS.RefreshOpenBank()
                  -- Keep Layout greys by it on both pages
                  EllesmereUI:InvalidateModulePageCache("EllesmereUIBags")
                  EllesmereUI:RefreshPage(true)
              end },
            EllesmereUI.BlankRowCfg()); y = y - h
    end
    local top = y

    local cells = {}
    local function Add(cfg, only, post) cells[#cells + 1] = Cell(cfg, only, post) end
    Add({ type="dropdown", text="Default Selected Bag",
      values = { all="All Items", multibag="All Bags" },
      order  = { "all", "multibag" },
      getValue=function()
          return G("bagDefaultBagType") == "multibag" and "multibag" or "all" -- legacy until migration: "onebag" reads as All Items
      end,
      setValue=function(v)
          S("bagDefaultBagType", v)
          if _G.EUI_Bags and _G.EUI_Bags:IsVisible() and _G.EUI_Bags.RefreshInventory then
              _G.EUI_Bags:RefreshInventory()
          end
          EllesmereUI:RefreshPage()
      end }, "bags")
    cells[#cells + 1] = BLANK

    -- Show Pinned Items | Show Recent Items (each with inline cog)
    local pinRows = {
        { type="toggle", label=bank and "Show in All Bank Tabs" or "Show in All Bags",
          get=function() return G("bagPinnedInOneBag") ~= false end,
          set=function(v)
              S("bagPinnedInOneBag", v)
              ctx.refresh()
          end },
        { type="toggle", label="Hide Items in Their Categories",
          tooltip="Pinned items also leave Recent Items.",
          get=function() return G("bagHidePinnedInCategories") == true end,
          set=function(v)
              S("bagHidePinnedInCategories", v)
              ctx.refresh()
          end },
        { type="toggle", label=bank and "Dim Items in All Bank Tabs" or "Dim Items in All Bags",
          disabled=function() return G("bagPinnedInOneBag") == false end,
          disabledTooltip=bank and "Show in All Bank Tabs" or "Show in All Bags",
          get=function() return G("bagDimPinnedInOneBag") == true end,
          set=function(v)
              S("bagDimPinnedInOneBag", v)
              ctx.refresh()
          end },
    }
    -- Account-wide, on unless turned off: only the off state is stored.
    if not bank then
        pinRows[#pinRows + 1] = { type="toggle", label="Pins per Character",
          tooltip="Each character keeps its own pinned items.",
          get=function() return not (EllesmereUIDB and EllesmereUIDB.bagPinsPerCharacter == false) end,
          set=function(v)
              if not EllesmereUIDB then return end
              if v then
                  EllesmereUIDB.bagPinsPerCharacter = nil
              else
                  EllesmereUIDB.bagPinsPerCharacter = false
              end
              ctx.refresh()
          end }
    end
    Add({ type="toggle", text="Show Pinned Items",
      getValue=function() return G("bagShowPinnedItems") ~= false end,
      setValue=function(v)
          S("bagShowPinnedItems", v)
          ctx.refresh()
          EllesmereUI:RefreshPage()
      end }, nil, function(rgn)
        EllesmereUI.BuildInlineCog(rgn, {
            chain = false,
            disabled = function() return G("bagShowPinnedItems") == false end,
            disabledTooltip = "Show Pinned Items",
            title = "Pinned Items Options",
            rows = pinRows,
        })
    end)
    Add({ type="toggle", text="Show Recent Items",
      getValue=function() return G("bagShowRecentItems") ~= false end,
      setValue=function(v)
          S("bagShowRecentItems", v)
          ctx.refresh()
          EllesmereUI:RefreshPage()
      end }, "bags", function(rgn)
        EllesmereUI.BuildInlineCog(rgn, {
            chain = false,
            disabled = function() return G("bagShowRecentItems") == false end,
            disabledTooltip = "Show Recent Items",
            title = "Recent Items Options",
            rows = {
                { type="toggle", label="Show in All Bags",
                  get=function() return G("bagRecentInOneBag") == true end,
                  set=function(v)
                      S("bagRecentInOneBag", v)
                      ctx.refresh()
                  end },
                { type="toggle", label="Show Clear Button",
                  get=function() return G("bagShowRecentClear") == true end,
                  set=function(v)
                      S("bagShowRecentClear", v)
                      ctx.refresh()
                  end },
                { type="toggle", label="New Items Only",
                  tooltip="Skips items you already carried, except gear, mail and trades.",
                  get=function() return G("bagRecentNewOnly") == true end,
                  set=function(v)
                      S("bagRecentNewOnly", v)
                      if v and _G.EUI_Bags and _G.EUI_Bags.SeedRecentCopies then _G.EUI_Bags.SeedRecentCopies() end
                      ctx.refresh()
                  end },
                { type="toggle", label="Show Picked-Up Amount",
                  tooltip="Shows one entry per item with the amount picked up.",
                  get=function() return G("bagRecentShowGained") == true end,
                  set=function(v)
                      S("bagRecentShowGained", v)
                      -- Sums stop while off: drop them, so a later switch-on starts clean
                      if not v and _G.EUI_Bags and _G.EUI_Bags._recentGained then wipe(_G.EUI_Bags._recentGained) end
                      if v and _G.EUI_Bags and _G.EUI_Bags.SeedRecentCopies then _G.EUI_Bags.SeedRecentCopies() end
                      ctx.refresh()
                  end },
            },
        })
    end)
    return Flow(parent, y, ctx, cells), top
end

-------------------------------------------------------------------------------
--  LAYOUT
-------------------------------------------------------------------------------
function B.layout(parent, y, ctx, header)
    local W = EllesmereUI.Widgets
    local G, S = ctx.get, ctx.set
    local bank = ctx.win == "bank"
    local h, _
    _, h = W:SectionHeader(parent, header, y); y = y - h

    -- per window and never synced: above the bank's Synced with Bags overlay
    local lockCfg = { type="toggle", text="Lock Window Position",
        tooltip="Stops moving and resizing the window, like the lock in its corner.",
        getValue=function() return ctx.state("locked") == true end,
        setValue=function(v)
            ctx.setState("locked", v and true or false)
            ctx.refresh()
        end }
    -- Unset reads the retired Allow Windows Over Bags (BagFrameStrata)
    local strataCfg = not bank and { type="dropdown", text="Frame Strata",
        tooltip="Higher strata draw above other windows.",
        values = EllesmereUI.FRAME_STRATA_LABELS,
        order = EllesmereUI.FRAME_STRATA_ORDER_BASE,
        getValue=function() return BagsNS.BagFrameStrata() end,
        setValue=function(v)
            S("bagFrameStrata", v)
            if _G.EUI_Bags and _G.EUI_Bags.ApplyWindowLayering then
                _G.EUI_Bags:ApplyWindowLayering()
            end
        end } or EllesmereUI.BlankRowCfg()
    _, h = W:DualRow(parent, y, lockCfg, strataCfg); y = y - h
    local top = y

    local isList = DisplayValue(ctx) == "list"
    -- Slot Size, Slot Spacing and Slot Background grey out while every window they size uses List
    local function NoSlotGrid()
        if DisplayValue(ctx) ~= "list" then return false end
        if bank or not BagsNS.IsBankSynced("layout") then return true end
        return BagsNS.BankGet("bagDisplayMode") == "list"
    end
    local NO_SLOT_GRID = bank and "This option requires the Grid or Compact display"
        or "This option requires the Grid or Compact display in the bags or the bank"

    local cells = {
        Cell({ type="dropdown", text=bank and "Bank Display" or "Bag Style", undoReload=true,
          values = { grid="Grid", list="List", compact="Compact" },
          order  = { "grid", "list", "compact" },
          getValue=function() return DisplayValue(ctx) end,
          setValue=function(v)
              if v == DisplayValue(ctx) then return end
              S("bagDisplayMode", v)
              -- the Bags page's slot rows grey by the bank's display
              if bank then EllesmereUI:InvalidateModulePageCache("EllesmereUIBags") end
              EllesmereUI:RefreshPage(true)
              EllesmereUI:ShowConfirmPopup({
                  title       = "Reload Required",
                  message     = bank and "Bank display changed. A UI reload is needed to apply."
                      or "Bag display changed. A UI reload is needed to apply.",
                  confirmText = "Reload Now",
                  cancelText  = "Later",
                  reload      = true,
              })
          end }),
        Cell({ type="slider", text="Window Scale", min=50, max=150, step=5,
          getValue=function() return math.floor((G("bagScale") or 1) * 100 + 0.5) end,
          setValue=function(v)
              BagsNS.SetBagScale(v / 100, ctx.win)
              -- Auto-Size's caps are in the window's scale
              RelayoutSoon()
          end }, nil, function(rgn)
            -- Anchor to Nearest Corner, in every display (on unless turned off)
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Window Options",
                rows = {
                    { type="toggle", label="Anchor to Nearest Corner",
                      tooltip="Windows grow and shrink toward their nearest screen corner.",
                      get=function() return G("bagAnchorCorner") ~= false end,
                      set=function(v)
                          S("bagAnchorCorner", v and true or false)
                          BagsNS.WindowCornerChanged()
                      end },
                },
            })
        end),
        Cell({ type="slider", text="Slot Size", min=24, max=56, step=1,
          disabled=NoSlotGrid, disabledTooltip=NO_SLOT_GRID,
          getValue=function() return G("bagSlotSize") or 34 end,
          setValue=function(v)
              S("bagSlotSize", v)
              RelayoutSoon()
          end }),
        Cell({ type="slider", text="Slot Spacing", min=0, max=12, step=1,
          disabled=NoSlotGrid, disabledTooltip=NO_SLOT_GRID,
          getValue=function() return G("bagSlotSpacing") or 4 end,
          setValue=function(v)
              S("bagSlotSpacing", v)
              RelayoutSoon()
          end }),
    }
    -- The List display has no Auto-Size to Fit (its rows take the grip-set width)
    if not isList then
        local closeText = "Resets when you close the window."
        cells[#cells + 1] = Cell({ type="toggle", text="Auto-Size to Fit",
          -- WoW Forever and the Compact display fit the content, with no normal-size floor
          tooltip=(EllesmereUI.IS_FOREVER or G("bagDisplayMode") == "compact")
              and ("Grows the window to fit the active tab. " .. closeText)
              or ("Grows the window to fit the active tab, never below your normal size. " .. closeText),
          getValue=function() return G("bagAutoSize") == true end,
          setValue=function(v)
              S("bagAutoSize", v)
              ResetLayout(ctx)
              EllesmereUI:RefreshPage()  -- the Auto-Size cog follows it
          end }, nil, function(rgn)
            -- Shrink (follow the active tab down while open) and Max Height, the
            -- height cap as a share of the screen. Unset keeps the built-in 95%
            -- (and, outside WoW Forever and the Compact display, the normal-size
            -- floor); a set value wins over both.
            EllesmereUI.BuildInlineCog(rgn, {
                disabled = function() return G("bagAutoSize") ~= true end,
                disabledTooltip = "Auto-Size to Fit",
                title = "Auto-Size Options",
                rows = {
                    { type="toggle", label="Shrink",
                      tooltip="Also shrinks the window when the active tab needs less room.",
                      get=function() return G("bagAutoSizeShrink") == true end,
                      set=function(v)
                          -- the bank's own value is never nil: nil follows the bags
                          S("bagAutoSizeShrink", v and true or (bank and false or nil))
                          ResetLayout(ctx)
                      end },
                    { type="slider", label="Max Height (% of Screen)", min=30, max=95, step=5,
                      get=function() return G("bagAutoSizeMaxPct") or 95 end,
                      set=function(v)
                          -- the top of the range is the built-in cap: nothing saved
                          S("bagAutoSizeMaxPct", (v < 95 or bank) and v or nil)
                          RelayoutSoon()  -- the slider fires every step while dragging
                      end },
                },
            })
        end)
    end
    -- background color/opacity and slot background, each window by its own settings
    local function ApplyBackgrounds()
        local bags, bankF = _G.EUI_Bags, _G.EUI_BankFrame
        if bags then BagsNS.ApplyWindowBackground(bags.bg, bags.bgOverlay, bags._win) end
        if bankF then BagsNS.ApplyWindowBackground(bankF._bg, bankF._bgOverlay, bankF._win) end
    end
    -- The tint and its Gradient (the parent's gradient swatch): from the tint
    -- (its Start) to the Gradient color.
    cells[#cells + 1] = Cell({ type="multiSwatch", text="Background Color",
        swatches = {
            { tooltip = "Gradient", hasAlpha = true,
              getValue = function()
                  -- An end opacity never picked is the tint's, as the runtime draws it.
                  local c = G("bagBgColor")
                  local sa = c and c.a or 0.25
                  local gc = G("bagBgGradientColor")
                  if gc then return gc.r, gc.g, gc.b, gc.a or sa end
                  return 0.20, 0.20, 0.80, sa
              end,
              setValue = function(r, g, b, a)
                  S("bagBgGradientColor", { r = r, g = g, b = b, a = a })
                  ApplyBackgrounds()
              end,
              gradientPicker = EllesmereUI.GradientPickerKeys(ctx.profile, "bagBgGradientEnabled", "bagBgGradientDir",
                  ApplyBackgrounds, {
                      start = function()
                          local c = G("bagBgColor")
                          if c then return c.r, c.g, c.b, c.a or 0.25 end
                          return 0, 0, 0, 0.25
                      end,
                      setStart = function(r, g, b, a)
                          S("bagBgColor", { r = r, g = g, b = b, a = a })
                          ApplyBackgrounds()
                      end,
                      startHasAlpha = true,
                      snapshot = function()
                          return EllesmereUI.KeySnapshot(ctx.profile(), ApplyBackgrounds, "bagBgGradientEnabled",
                              "bagBgGradientDir", "bagBgGradientColor", "bagBgColor")
                      end,
                  }) },
            { tooltip = "Background Color", hasAlpha = true,
              getValue = function()
                  local c = G("bagBgColor")
                  if c then return c.r, c.g, c.b, c.a or 0.25 end
                  return 0, 0, 0, 0.25
              end,
              setValue = function(r, g, b, a)
                  S("bagBgColor", { r = r, g = g, b = b, a = a })
                  ApplyBackgrounds()
              end },
        } })
    cells[#cells + 1] = Cell({ type="slider", text="Background Opacity", min=0, max=100, step=5,
        getValue=function() return G("bagBgOpacity") or 100 end,
        setValue=function(v)
            S("bagBgOpacity", v)
            ApplyBackgrounds()
        end })
    cells[#cells + 1] = Cell({ type="colorpicker", text="Slot Background", hasAlpha=true,
        disabled=NoSlotGrid, disabledTooltip=NO_SLOT_GRID,
        getValue=function()
            local c = G("bagSlotBgColor")
            if c then return c.r, c.g, c.b, c.a or 1 end
            return 1, 1, 1, 1
        end,
        setValue=function(r, g, b, a)
            S("bagSlotBgColor", { r = r, g = g, b = b, a = a })
            -- the picker fires every frame while dragging: retint, don't re-lay out
            BagsNS.RetintSlotBackgrounds()
        end })
    -- Last: other characters' bags and banks, from the Syndicator addon, so
    -- the toggle is greyed out without it. Account-wide
    local Offline = BagsNS and BagsNS.Offline
    if Offline then
        cells[#cells + 1] = Cell({ type="toggle", text="Offline (Alt) Bags & Bank",
          tooltip=EllesmereUI.IS_FOREVER
              and "Shows your other characters' bags, bank and gold from Syndicator. Use the person button by the bags or bank title to see another character's bags or bank, and Bank in the bags sidebar for their bank, from anywhere. Applies to all characters."
              or "Shows your other characters' bags, bank and gold, and the warband bank, from Syndicator. Use the person button by the bags or bank title to see another character's bags or bank, and Bank in the bags sidebar for their bank or the warband bank, from anywhere. Applies to all characters.",
          disabled=function() return not Offline.Available() end,
          disabledTooltip="This option requires the addon \"Syndicator\" to track all your character's bags. Please install it to enable this setting.",
          rawTooltip=true,
          getValue=function() return Offline.Enabled() end,
          setValue=function(v) Offline.Set("bagOfflineBank", v) end }, "bags")
    end
    return Flow(parent, y, ctx, cells), top
end

-------------------------------------------------------------------------------
--  CATEGORIES
-------------------------------------------------------------------------------
-- Visible Categories: what a window can hide, ungrouped first, then each group's members under its name
local function VisibleCategoryItems()
    local items, groups, mgr = {}, {}, _G.EUI_CategoryManager
    if not mgr then return items end
    local cats, done = mgr:GetCategories(), {}
    for _, cat in ipairs(cats) do
        local g = cat.groupName
        if g and not done[g] then
            done[g] = true
            local list = { { isHeader = true, label = mgr:GroupDisplayName(g) } }
            for _, mi in ipairs(mgr:GetGroupMembers(g)) do
                local mc = cats[mi]
                if mgr:CanDisableCategory(mc) then list[#list + 1] = { key = mc._defaultName, label = mc.name } end
            end
            if #list > 1 then groups[#groups + 1] = list end
        elseif not g and mgr:CanDisableCategory(cat) then
            items[#items + 1] = { key = cat._defaultName, label = cat.name }
        end
    end
    for _, list in ipairs(groups) do
        for _, it in ipairs(list) do items[#items + 1] = it end
    end
    return items
end

function B.categories(parent, y, ctx, header)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local G, S = ctx.get, ctx.set
    local bank = ctx.win == "bank"
    local h, _
    _, h = W:SectionHeader(parent, header, y); y = y - h

    -- per window, never synced: above the bank's Synced with Bags overlay
    local visRow
    visRow, h = W:DualRow(parent, y, { type="label", text="Visible Categories" }, EllesmereUI.BlankRowCfg()); y = y - h
    if not EllesmereUI._prebuilding then
        local rgn = visRow._leftRegion
        local function Changed()
            ctx.refresh()
            EllesmereUI:RefreshPage()
        end
        local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            rgn, 210, rgn:GetFrameLevel() + 2, VisibleCategoryItems,
            function(key) return BagsNS.CategoryShownIn(key, ctx.win) end,
            function(key, v)
                BagsNS.SetCategoryShownIn(key, ctx.win, v)
                Changed()
            end, nil, 10, true, nil, nil, { undoDeep = true, undoAfter = Changed })
        PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
        rgn._control = cbDD
        rgn._lastInline = nil
        EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
    end
    local top = y

    local cells = {}
    local function Add(cfg, only, post) cells[#cells + 1] = Cell(cfg, only, post) end

    -- Hide Empty Categories (+ inline cog: Hide in Sidebar)
    Add({ type="toggle", text="Hide Empty Categories",
      tooltip="Hides category sections with no items in the item grid, except Pinned Items and categories you created.",
      getValue=function() return G("bagHideEmptyCategories") ~= false end,
      setValue=function(v)
          S("bagHideEmptyCategories", v)
          ctx.refresh()
      end }, nil, function(rgn)
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Empty Categories",
            rows = {
                { type="toggle", label="Hide in Sidebar",
                  tooltip="Also hides empty categories in the sidebar.",
                  disabled=function() return G("bagHideEmptyCategories") == false end,
                  disabledTooltip="Hide Empty Categories",
                  get=function()
                      local v = G("bagHideEmptyInSidebar")
                      if v == nil then return G("bagHideEmptyCategories") ~= false end -- legacy until migration
                      return v == true
                  end,
                  set=function(v)
                      S("bagHideEmptyInSidebar", v and true or false)
                      ctx.refresh()
                  end },
            },
        })
    end)
    Add({ type="toggle", text="Hide 'Add Category' Tab",
      getValue=function() return G("bagHideAddCategory") or false end,
      setValue=function(v)
          S("bagHideAddCategory", v)
          ctx.refresh()
      end })
    Add({ type="toggle", text="Split Set Gear by Set",
      tooltip="Gear in several sets goes to the first one.",
      getValue=function() return G("bagSplitSetGearBySet") == true end,
      setValue=function(v)
          S("bagSplitSetGearBySet", v)
          -- Re-resolves the selected view by stable key (indices shift)
          if _G.EUI_Bags and _G.EUI_Bags.InvalidateSetCategories then
              _G.EUI_Bags.InvalidateSetCategories()
          elseif _G.EUI_CategoryManager then
              _G.EUI_CategoryManager:OnEquipmentSetsChanged()
          end
          if _G.EUI_Bags and _G.EUI_Bags.UpdateSetEventRegistration then _G.EUI_Bags.UpdateSetEventRegistration() end
          ctx.refresh()
          EllesmereUI:RefreshPage()  -- the Set Sections cog follows it
      end }, "bags", function(rgn)
        EllesmereUI.BuildInlineCog(rgn, {
            chain = false,
            disabled = function() return G("bagSplitSetGearBySet") ~= true end,
            disabledTooltip = "Split Set Gear by Set",
            title = "Set Sections",
            rows = {
                { type="toggle", label="Separate Sets",
                  tooltip="Off nests the sets under Item Set Gear.",
                  get=function() return G("bagSetSectionsSeparate") == true end,
                  set=function(v)
                      S("bagSetSectionsSeparate", v and true or false)
                      ctx.refresh()
                      BagsNS.RefreshOpenBank()
                  end },
            },
        })
    end)
    Add({ type="toggle", text="Separate Sets",
      tooltip="Off nests the sets under Item Set Gear.",
      disabled=function() return G("bagSplitSetGearBySet") ~= true end,
      disabledTooltip="Split Set Gear by Set",
      getValue=function() return G("bagSetSectionsSeparate") == true end,
      setValue=function(v)
          S("bagSetSectionsSeparate", v and true or false)
          ctx.refresh()
      end }, "bank")
    Add({ type="toggle", text="Hide Sidebar Icons When Collapsed",
      tooltip="Expand the collapsed sidebar from the window title.",
      getValue=function() return G("bagHideSidebarIconsCollapsed") == true end,
      setValue=function(v)
          S("bagHideSidebarIconsCollapsed", v and true or false)
          ctx.refresh()
      end })

    -- Categorize Reagent Bag Items | Reagent Bag Icon
    local badges = BagsNS.BAG_REAGENT_BADGES
    local reagentBadgeValues, reagentBadgeOrder = { none = "None" }, badges.order
    for key, s in pairs(badges.styles) do reagentBadgeValues[key] = s.label end
    reagentBadgeValues._menuOpts = {
        iconAtlas = function(key)
            local s = badges.styles[key]
            return s and s.atlas
        end,
    }
    Add({ type="toggle", text="Categorize Reagent Bag Items",
      tooltip="Files reagent bag items under their normal categories.",
      getValue=function() return G("bagCategorizeReagents") == true end,
      setValue=function(v)
          S("bagCategorizeReagents", v)
          ctx.refresh()
      end }, "bags")
    Add({ type="dropdown", text="Reagent Bag Icon",
      tooltip="Also keeps reagent bag stacks from merging in Merge Duplicate Items.",
      values=reagentBadgeValues, order=reagentBadgeOrder,
      getValue=function()
          local v = G("bagReagentBadge")
          return reagentBadgeValues[v] and v or "none"
      end,
      setValue=function(v)
          S("bagReagentBadge", v)
          ctx.refresh()
          EllesmereUI:RefreshPage()  -- the cog's disabled state
      end }, "bags", function(rgn)
        -- the size of the badge
        EllesmereUI.BuildInlineCog(rgn, {
            disabled = function()
                local v = G("bagReagentBadge")
                return not (v and badges.styles[v])
            end,
            disabledTooltip = "Reagent Bag Icon",
            title = "Reagent Bag Icon Options",
            rows = {
                { type="slider", label="Size", min=8, max=24, step=1,
                  get=function() return G("bagReagentBadgeSize") or 12 end,
                  set=function(v)
                      S("bagReagentBadgeSize", v)
                      ctx.refresh()
                  end },
            },
        })
    end)

    -- Nest by Expansion | Keep Layout While Taking Items Out (the List display
    -- keeps no category places to hold)
    if DisplayValue(ctx) ~= "list" then
        -- Keep Layout holds All Items: greyed unless a window it drives opens there
        local function NoAllItems()
            if bank then return BagsNS.BankDefaultViewGet() ~= "all" end
            if G("bagDefaultBagType") ~= "multibag" then return false end
            return not (BagsNS.IsBankSynced("categories") and BagsNS.BankDefaultViewGet() == "all")
        end
        Add({ type="toggle", text="Nest by Expansion",
          tooltip="Only in the All Items view.",
          getValue=function() return G("bagNestByExpansion") == true end,
          setValue=function(v)
              S("bagNestByExpansion", v and true or false)
              ctx.refresh()
          end })
        Add({ type="toggle", text="Keep Layout While Taking Items Out",
          tooltip="Freed slots stay empty until you close the window, sort or change the view.",
          disabled=NoAllItems,
          disabledTooltip=bank and "This option requires All Items as the Default Bank View"
              or "This option requires All Items as the default view of the bags or the bank",
          getValue=function() return G("bagHoldLayout") == true end,
          setValue=function(v)
              S("bagHoldLayout", v and true or false)
              ctx.refresh()
          end })
    end
    return Flow(parent, y, ctx, cells), top
end

-------------------------------------------------------------------------------
--  DISPLAY (GRID / COMPACT)
-------------------------------------------------------------------------------
function B.grid(parent, y, ctx, header)
    if DisplayValue(ctx) == "list" then return y end
    local W = EllesmereUI.Widgets
    local G, S = ctx.get, ctx.set
    local h, _
    _, h = W:SectionHeader(parent, header, y); y = y - h
    local top = y

    -- Show Item Level: Never / Default Colors / Custom Colored (+ the Gear
    -- Track Rank cog and an inline swatch left of it, live only under
    -- Custom Colored) | Item Level Text Size. A view over the saved keys:
    -- showItemlevelInBags (false = Never) and itemlevelUseCustomColor
    -- (Custom Colored); viewing the page writes nothing.
    local function IlvlMode()
        if G("showItemlevelInBags") == false then return "never" end
        return G("itemlevelUseCustomColor") and "custom" or "default"
    end
    local cells = {
        Cell({ type="dropdown", text="Show Item Level",
          values={ never = "Never", default = "Default Colors", custom = "Custom Colored" },
          order={ "never", "default", "custom" },
          getValue=IlvlMode,
          setValue=function(v)
              S("showItemlevelInBags", v ~= "never")
              if v ~= "never" then S("itemlevelUseCustomColor", v == "custom") end
              -- The first Custom Colored pick starts from white.
              if v == "custom" and not G("itemlevelCustomColor") then
                  S("itemlevelCustomColor", { r = 1, g = 1, b = 1 })
              end
              ctx.refresh()
              EllesmereUI:RefreshPage()  -- the swatch's and the cog's disabled states
          end }, nil, function(rgn)
            -- the cog nearest the control (Show Gear Track Rank, live while item
            -- levels show: the rank only renders beside them), then the Custom
            -- Colored swatch left of it
            EllesmereUI.BuildInlineCog(rgn, {
                disabled = function() return G("showItemlevelInBags") == false end,
                disabledTooltip = "Show Item Level",
                title = "Item Level Options",
                rows = {
                    { type="toggle", label="Show Gear Track Rank",
                      get=function() return G("bagShowTrackRank") or false end,
                      set=function(v)
                          S("bagShowTrackRank", v)
                          ctx.refresh()
                      end },
                },
            })

            if EllesmereUI._prebuilding then return end
            local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(rgn, rgn:GetFrameLevel() + 5,
                function()
                    local c = G("itemlevelCustomColor")
                    if c then return c.r, c.g, c.b, 1 end
                    return 1, 1, 1, 1
                end,
                function(r, g, b)
                    S("itemlevelCustomColor", { r = r, g = g, b = b })
                    ctx.refresh()
                end, false, EllesmereUI.INLINE_SWATCH_SIZE)
            swatch:SetPoint("RIGHT", rgn._lastInline or rgn._control, "LEFT", -8, 0)
            rgn._lastInline = swatch
            local swatchBlock = CreateFrame("Frame", nil, swatch)
            swatchBlock:SetAllPoints()
            swatchBlock:SetFrameLevel(swatch:GetFrameLevel() + 10)
            swatchBlock:EnableMouse(true)
            swatchBlock:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(swatch, EllesmereUI.DisabledTooltip("This option requires Show Item Level to be set to Custom Colored"))
            end)
            swatchBlock:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            local function UpdateIlvlSwatch()
                local off = IlvlMode() ~= "custom"
                swatch:SetAlpha(off and 0.3 or 1)
                swatchBlock:SetShown(off)
            end
            UpdateIlvlSwatch()
            EllesmereUI.RegisterWidgetRefresh(UpdateIlvlSwatch)
            EllesmereUI.RegisterWidgetRefresh(updateSwatch)
        end),
        Cell({ type="slider", text="Item Level Text Size", min=8, max=16, step=1,
          getValue=function() return G("itemlevelFontSize") or 12 end,
          setValue=function(v)
              S("itemlevelFontSize", v)
              if _G.EUI_Bags and _G.EUI_Bags.RefreshTextSizes then _G.EUI_Bags:RefreshTextSizes() end
              local bank = _G.EUI_BankFrame
              if bank and bank.RefreshTextSizes then bank:RefreshTextSizes() end
          end }),

        -- Show BoE / Warbound Text (+ inline cog: Text Size) | Item Count Text Size
        Cell({ type="toggle", text="Show BoE / Warbound Text",
          getValue=function() return G("bagDisplayBindType") end,
          setValue=function(v)
              S("bagDisplayBindType", v)
              BagsNS.RefreshWindows()
              EllesmereUI:RefreshPage()  -- refresh the cog's disabled state
          end }, nil, function(rgn)
            EllesmereUI.BuildInlineCog(rgn, {
                chain = false,
                disabled = function() return not G("bagDisplayBindType") end,
                disabledTooltip = "Show BoE / Warbound Text",
                title = "BoE / Warbound Text Options",
                rows = {
                    { type="slider", label="Text Size", min=8, max=16, step=1,
                      get=function() return G("bagBindTypeFontSize") or 11 end,
                      set=function(v)
                          S("bagBindTypeFontSize", v)
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshTextSizes then _G.EUI_Bags:RefreshTextSizes() end
                          local bank = _G.EUI_BankFrame
                          if bank and bank.RefreshTextSizes then bank:RefreshTextSizes() end
                      end },
                },
            })
        end),
        Cell({ type="slider", text="Item Count Text Size", min=8, max=16, step=1,
          tooltip="Also applies to keystone levels and dungeon abbreviations.",
          getValue=function() return G("bagCountFontSize") or 11 end,
          setValue=function(v)
              S("bagCountFontSize", v)
              if _G.EUI_Bags and _G.EUI_Bags.RefreshTextSizes then _G.EUI_Bags:RefreshTextSizes() end
              local bank = _G.EUI_BankFrame
              if bank and bank.RefreshTextSizes then bank:RefreshTextSizes() end
          end }),

        -- Show Set Name on Gear (+ inline cog: Text Size; the bags' and the
        -- bank's slot buttons)
        Cell({ type="toggle", text="Show Set Name on Gear",
          getValue=function() return G("bagShowSetGearName") == true end,
          setValue=function(v)
              S("bagShowSetGearName", v)
              if _G.EUI_Bags and _G.EUI_Bags.UpdateSetEventRegistration then _G.EUI_Bags.UpdateSetEventRegistration() end
              BagsNS.RefreshWindows()
              EllesmereUI:RefreshPage()  -- refresh the cog's disabled state
          end }, nil, function(rgn)
            EllesmereUI.BuildInlineCog(rgn, {
                chain = false,
                disabled = function() return G("bagShowSetGearName") ~= true end,
                disabledTooltip = "Show Set Name on Gear",
                title = "Set Name Text Options",
                rows = {
                    { type="slider", label="Text Size", min=7, max=14, step=1,
                      get=function() return G("bagSetNameFontSize") or 9 end,
                      set=function(v)
                          S("bagSetNameFontSize", v)
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshTextSizes then _G.EUI_Bags:RefreshTextSizes() end
                          local bank = _G.EUI_BankFrame
                          if bank and bank.RefreshTextSizes then bank:RefreshTextSizes() end
                      end },
                },
            })
        end),
        BLANK,
    }
    return Flow(parent, y, ctx, cells), top
end

-------------------------------------------------------------------------------
--  DISPLAY (LIST)
-------------------------------------------------------------------------------
function B.list(parent, y, ctx, header)
    if DisplayValue(ctx) ~= "list" then return y end
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local G, S = ctx.get, ctx.set
    local h, _
    _, h = W:SectionHeader(parent, header, y); y = y - h
    local top = y

    local function RefreshBoth()
        if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
        BagsNS.RefreshOpenBank()
    end
    -- Left Gap | Right Gap | Row Height | Text Size | Round Icons |
    -- Section Gold Value | Split by Type | Hide Row Stripes, two per row.
    local cells = {
        Cell({ type="slider", text="Left Gap", min=0, max=50, step=1,
          getValue=function() return G("bagListGapL") or 15 end,
          setValue=function(v)
              S("bagListGapL", v)
              RefreshBoth()
          end }),
        Cell({ type="slider", text="Right Gap", min=0, max=50, step=1,
          getValue=function() return G("bagListGapR") or 23 end,
          setValue=function(v)
              S("bagListGapR", v)
              RefreshBoth()
          end }),
        Cell({ type="slider", text="Row Height", min=16, max=32, step=1,
          getValue=function() return G("bagListRowHeight") or 24 end,
          setValue=function(v)
              S("bagListRowHeight", v)
              RefreshBoth()
          end }),
        -- Also on the Fonts page (List Text Size)
        Cell({ type="slider", text="Text Size", min=8, max=16, step=1,
          getValue=function() return G("bagListFontSize") or 11 end,
          setValue=function(v)
              S("bagListFontSize", v)
              RefreshBoth()
          end }),
        Cell({ type="toggle", text="Round Icons",
          getValue=function() return G("bagListRoundIcons") == true end,
          setValue=function(v)
              S("bagListRoundIcons", v and true or false)
              RefreshBoth()
          end }),
        Cell({ type="toggle", text="Section Gold Value",
          tooltip="Shows the total vendor sell price of each section.",
          getValue=function() return G("bagListSectionValue") == true end,
          setValue=function(v)
              S("bagListSectionValue", v and true or false)
              ctx.refresh()
          end }),
        -- Split by Type checkbox dropdown: a view over the three split toggles
        Cell({ type="label", text="Split by Type",
          tooltip="Groups checked kinds under sub-headers. Group Gear by Slot overrides it for gear." }, nil, function(splitRgn)
            if EllesmereUI._prebuilding then return end
            local SPLIT_TYPES = {
                { key = "bagListSplitArmor",       label = "Armor" },
                { key = "bagListSplitWeapons",     label = "Weapons" },
                { key = "bagListSplitProfessions", label = "Professions" },
            }
            local splitDD, splitDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                splitRgn, 210, splitRgn:GetFrameLevel() + 2, SPLIT_TYPES,
                function(key) return G(key) == true end,
                function(key, v)
                    S(key, v and true or false)
                    ctx.refresh()
                end, nil, 10, nil, nil, nil, { undo = true })
            PP.Point(splitDD, "RIGHT", splitRgn, "RIGHT", -20, 0)
            splitRgn._control = splitDD
            splitRgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(splitDDRefresh)
        end),
        Cell({ type="toggle", text="Hide Row Stripes",
          getValue=function() return G("bagListHideStripes") == true end,
          setValue=function(v)
              S("bagListHideStripes", v and true or false)
              RefreshBoth()
          end }),
    }
    return Flow(parent, y, ctx, cells), top
end

-------------------------------------------------------------------------------
--  EXTRAS (every display)
-------------------------------------------------------------------------------
local function CurrencyItems()
    local currencyItems = {}
    if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyListSize then
        -- Expand all collapsed headers so we can see every currency,
        -- then restore them after scanning.
        local collapsedHeaders = {}
        local idx = 1
        while idx <= C_CurrencyInfo.GetCurrencyListSize() do
            local info = C_CurrencyInfo.GetCurrencyListInfo(idx)
            if info and info.isHeader and not info.isHeaderExpanded then
                collapsedHeaders[#collapsedHeaders + 1] = idx
                C_CurrencyInfo.ExpandCurrencyList(idx, true)
            end
            idx = idx + 1
        end

        local listSize = C_CurrencyInfo.GetCurrencyListSize()
        for i = 1, listSize do
            local info = C_CurrencyInfo.GetCurrencyListInfo(i)
            if info then
                if info.isHeader then
                    currencyItems[#currencyItems + 1] = { isHeader = true, label = info.name }
                else
                    local link = C_CurrencyInfo.GetCurrencyListLink(i)
                    if link then
                        local cID = C_CurrencyInfo.GetCurrencyIDFromLink(link)
                        if cID then
                            local cInfo = C_CurrencyInfo.GetCurrencyInfo(cID)
                            local cName = cInfo and cInfo.name or info.name
                            currencyItems[#currencyItems + 1] = {
                                key = cID, label = cName,
                                icon = (cInfo and cInfo.iconFileID) or info.iconFileID,
                            }
                        end
                    end
                end
            end
        end

        -- Restore collapsed headers (iterate in reverse so indices stay valid)
        for i = #collapsedHeaders, 1, -1 do
            C_CurrencyInfo.ExpandCurrencyList(collapsedHeaders[i], false)
        end
    end

    -- Retired lane: tracked ids that are no longer in Blizzard's
    -- currency list (seasonal currencies get delisted at rollover)
    -- would otherwise have NO checkbox anywhere -- stuck tracked
    -- forever, with no way off the bag footer. Built from the
    -- tracked set itself so unchecking always works; names resolve
    -- via GetCurrencyInfo, which still answers for delisted ids.
    -- Never auto-pruned: what renders stays the user's choice.
    local co = EllesmereUI._BagsCurrencyOrder
        and EllesmereUI._BagsCurrencyOrder()
    if co then
        local listed = {}
        for _, item in ipairs(currencyItems) do
            if item.key then listed[item.key] = true end
        end
        local retired = {}
        for cID in pairs(co) do
            if type(cID) == "number" and not listed[cID] then
                retired[#retired + 1] = cID
            end
        end
        table.sort(retired)
        if #retired > 0 then
            -- Top of the menu: a leftover seasonal currency is
            -- exactly what this dropdown gets opened to remove,
            -- so it never hides under the live headers.
            local block = {
                { isHeader = true, label = EllesmereUI.L("Retired") },
            }
            for _, cID in ipairs(retired) do
                local cInfo = C_CurrencyInfo.GetCurrencyInfo
                    and C_CurrencyInfo.GetCurrencyInfo(cID)
                block[#block + 1] = {
                    key = cID,
                    label = (cInfo and cInfo.name) or ("Currency " .. cID),
                    icon = cInfo and cInfo.iconFileID,
                }
            end
            for i = #block, 1, -1 do
                table.insert(currencyItems, 1, block[i])
            end
        end
    end
    return currencyItems
end

function B.extras(parent, y, ctx, header)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local G, S = ctx.get, ctx.set
    local bank = ctx.win == "bank"
    local h, _
    _, h = W:SectionHeader(parent, header, y); y = y - h
    local top = y
    local isList = DisplayValue(ctx) == "list"

    local cells = {}
    local function Add(cfg, only, post) cells[#cells + 1] = Cell(cfg, only, post) end

    -- Merge Duplicate Items | Group Gear by Slot (+ inline cog: Compact Slot Groups)
    Add({ type="toggle", text="Merge Duplicate Items",
      tooltip="Shows copies of an item as one icon. Never merges gear, or slots in All Bags or All Bank Tabs.",
      getValue=function() return G("bagMergeDuplicates") ~= false end,
      setValue=function(v)
          S("bagMergeDuplicates", v and true or false)
          ctx.refresh()
      end })
    -- The cog is Grid display only, so not built for any other Bag Style.
    local function ArmorHidden() return not BagsNS.CategoryShownIn("Armor", ctx.win) end
    local function SlotCogState()
        if ArmorHidden() then return true, "Armor" end
        if G("bagArmoryGroupBySlot") ~= true then
            return true, "Group Gear by Slot"
        end
        return false
    end
    Add({ type="toggle", text="Group Gear by Slot",
      tooltip="Adds equip-slot sub-headers to The Armory, Weapons / Trinkets, Armor and Item Set Gear.",
      disabled=ArmorHidden,
      disabledTooltip="Armor",
      getValue=function() return G("bagArmoryGroupBySlot") == true end,
      setValue=function(v)
          S("bagArmoryGroupBySlot", v and true or false)
          ResetLayout(ctx)
          EllesmereUI:RefreshPage()
      end }, nil, DisplayValue(ctx) == "grid" and function(gearRgn)
        EllesmereUI.BuildInlineCog(gearRgn, {
            anchorTo = gearRgn._control,
            disabled = function() return (SlotCogState()) end,
            disabledTooltip = function() local _, why = SlotCogState(); return why end,
            title = "Armory Slot Group Options",
            rows = {
                { type="toggle", label="Compact Slot Groups",
                  tooltip="Places smaller slot groups side by side.",
                  get=function() return G("bagCompactArmorySlotGroups") == true end,
                  set=function(v)
                      S("bagCompactArmorySlotGroups", v and true or false)
                      ResetLayout(ctx)
                  end },
            },
        })
    end or nil)

    -- Junk Item Visuals | Quality Item Border. The coin badge is drawn only by
    -- the Grid and Compact displays, so the List display lists Desaturate alone.
    Add({ type="label", text="Junk Item Visuals" }, nil, function(junkRgn)
        if EllesmereUI._prebuilding then return end
        local JUNK_VISUALS = {
            { key = "bagDesaturateJunkItems", label = "Desaturate" },
        }
        if not isList then
            JUNK_VISUALS[2] = { key = "bagShowJunkCoin", label = "Show Coin Icon" }
        end
        local junkDD, junkDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            junkRgn, 210, junkRgn:GetFrameLevel() + 2, JUNK_VISUALS,
            function(key) return G(key) == true end,
            function(key, v)
                S(key, v and true or false)
                BagsNS.RefreshWindows()
            end, nil, 10, nil, nil, nil, { undo = true })
        PP.Point(junkDD, "RIGHT", junkRgn, "RIGHT", -20, 0)
        junkRgn._control = junkDD
        junkRgn._lastInline = nil
        EllesmereUI.RegisterWidgetRefresh(junkDDRefresh)
    end)
    Add({ type="toggle", text="Quality Item Border",
      tooltip="Not shown on round list icons.",
      getValue=function() return G("bagQualityBorder") ~= false end,
      setValue=function(v)
          S("bagQualityBorder", v and true or false)
          if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
          if _G.EUI_BagsWindow and _G.EUI_BagsWindow.RefreshBags then _G.EUI_BagsWindow:RefreshBags() end
          BagsNS.RefreshOpenBank()
      end })

    -- Top Bar Icons (+ inline cog: Sort to Bottom) | Gold Tracking and History (+ inline cog: Show Coins)
    Add({ type="label", text="Top Bar Icons",
      tooltip=not bank and "The Junk Icon is the Junk Marker." or nil }, nil, function(leftRgn)
        if not EllesmereUI._prebuilding then
            local TOP_BAR_ICONS = { { key = "bagShowBagsIcon", label = "Bags" }, { key = "bagShowBankIcon", label = "Bank" } }
            if not bank then
                TOP_BAR_ICONS[#TOP_BAR_ICONS + 1] = { key = "bagShowProtectIcon", label = "Protect" }
                TOP_BAR_ICONS[#TOP_BAR_ICONS + 1] = { key = "bagShowJunkIcon", label = "Junk" }
                TOP_BAR_ICONS[#TOP_BAR_ICONS + 1] = { key = "bagShowQuickIcon", label = "Quick Actions" }
            end
            TOP_BAR_ICONS[#TOP_BAR_ICONS + 1] = { key = "bagShowSortIcon", label = "Sort" }
            if EllesmereUI.IS_FOREVER then
                TOP_BAR_ICONS[#TOP_BAR_ICONS + 1] = { key = "bagShowKeyringIcon", label = "Keyring" }
            end
            local iconsDD, iconsDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                leftRgn, 210, leftRgn:GetFrameLevel() + 2, TOP_BAR_ICONS,
                function(key) return G(key) ~= false end,
                function(key, v)
                    S(key, v and true or false)
                    local bags = _G.EUI_Bags
                    if bank then
                        local bankF = _G.EUI_BankFrame
                        if bankF and bankF.SyncHeaderIcons then bankF:SyncHeaderIcons() end
                    elseif bags and bags.SyncHeaderIcons then
                        if key == "bagShowJunkIcon" or key == "bagShowProtectIcon" then
                            -- The Junk category exists only while the Junk Marker is
                            -- on, and a protected grey leaves it only while Protected
                            -- Items is on: rebuild the categories and re-resolve the
                            -- selected view by stable key
                            bags.InvalidateSetCategories()
                            bags:SyncHeaderIcons()
                            bags:RefreshInventory()
                            -- An open bank greys (or stops greying) its junk too
                            local bankF = _G.EUI_BankFrame
                            if bankF then bankF:RefreshBank() end
                            -- WoW Forever's Junk Items window lists marked items only while the marker is on
                            _G.EUI_CategoryManager:OnJunkChanged()
                        else
                            bags:SyncHeaderIcons()
                        end
                    end
                    EllesmereUI:RefreshPage()  -- the Sort Options cog follows Sort Icon
                end, nil, 10, nil, nil, nil, { undo = true })
            PP.Point(iconsDD, "RIGHT", leftRgn, "RIGHT", -20, 0)
            leftRgn._control = iconsDD
            leftRgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(iconsDDRefresh)
        end

        if bank then return end
        EllesmereUI.BuildInlineCog(leftRgn, {
            disabled = function() return G("bagShowSortIcon") == false end,
            disabledTooltip = "Sort Icon",
            title = "Sort Options",
            rows = {
                { type="toggle", label="Sort to Bottom",
                  tooltip="Packs items into the last slots, leaving empty ones on top. Not for category views.",
                  get=function() return G("bagSortToBottom") == true end,
                  set=function(v)
                      v = v and true or false
                      if v == (G("bagSortToBottom") == true) then return end
                      -- MultiBag and the bank sort through Blizzard, whose
                      -- fill direction is a real game setting shared with
                      -- their Clean Up button. Stash the player's own value
                      -- on the way in so switching back off restores it
                      -- instead of leaving ours behind.
                      if C_Container.SetSortBagsRightToLeft and C_Container.GetSortBagsRightToLeft then
                          if v then
                              S("bagSortBlizzRTLWas", C_Container.GetSortBagsRightToLeft() and true or false)
                              C_Container.SetSortBagsRightToLeft(false)
                          elseif G("bagSortBlizzRTLWas") ~= nil then
                              C_Container.SetSortBagsRightToLeft(G("bagSortBlizzRTLWas"))
                              S("bagSortBlizzRTLWas", nil)
                          end
                      end
                      S("bagSortToBottom", v)
                  end },
            },
        })
    end)
    Add({ type="toggle", text="Gold Tracking and History",
      tooltip="Shows gold from all your characters on hover.",
      getValue=function() return EllesmereUI.GetGoldLedger().IsTracking() end,
      setValue=function(v)
          EllesmereUI.GetGoldLedger().SetTracking(v)
          EllesmereUI:RefreshPage()  -- the Gold Tracking Options cog follows it
      end }, "bags", function(rgn)
        -- Show Coins, the coins of the gold summary
        local goldRows = {
            { type="dropdown", label="Show Coins", ddWidth=190,
              values={ gold="Only Gold", silver="Gold and Silver", copper="Gold, Silver and Copper" },
              order={ "gold", "silver", "copper" },
              get=function() return G("bagGoldCoins") end,
              set=function(v) S("bagGoldCoins", v) end },
        }
        if EllesmereUI.IS_FOREVER then
            goldRows[#goldRows + 1] = { type="dropdown", label="Factions", ddWidth=190,
                values={ faction="My Faction", all="All Factions" },
                order={ "faction", "all" },
                get=function() return EllesmereUI.GetGoldLedger().FactionMode() end,
                set=function(v) EllesmereUI.GetGoldLedger().SetFactionMode(v) end }
        end
        EllesmereUI.BuildInlineCog(rgn, {
            disabled = function() return not EllesmereUI.GetGoldLedger().IsTracking() end,
            disabledTooltip = "Gold Tracking and History",
            title = "Gold Tracking Options",
            rows = goldRows,
        })
    end)

    -- Enabled Currencies | Icon Zoom
    Add({ type="label", text="Enabled Currencies" }, "bags", function(leftRgn)
        if EllesmereUI._prebuilding then return end
        local currencyItems = CurrencyItems()
        if #currencyItems == 0 then return end
        local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            leftRgn, 210, leftRgn:GetFrameLevel() + 2,
            currencyItems,
            -- Tracked currencies are per character (the module owns
            -- the accessor and its first-use seeding; see
            -- CurrencyOrder in EllesmereUIBags.lua). Reading
            -- db.profile.currencyOrder here would edit the legacy
            -- shared table that nothing renders any more.
            function(cID)
                local co = EllesmereUI._BagsCurrencyOrder
                    and EllesmereUI._BagsCurrencyOrder()
                return co and co[cID] and true or false
            end,
            function(cID, v)
                local co = EllesmereUI._BagsCurrencyOrder
                    and EllesmereUI._BagsCurrencyOrder()
                if not co then return end
                if v then
                    local maxOrder = 0
                    for _, ord in pairs(co) do
                        if type(ord) == "number" and ord > maxOrder then maxOrder = ord end
                    end
                    co[cID] = maxOrder + 1
                else
                    co[cID] = nil
                end
                if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then
                    C_Timer.After(0.1, function()
                        if _G.EUI_Bags:IsVisible() then _G.EUI_Bags:RefreshInventory() end
                    end)
                end
            end, nil, 10, true, nil, nil,
            -- A tick appends at the end: undo puts the order back.
            { undoDeep = function()
                  return EllesmereUI._BagsCurrencyOrder and EllesmereUI._BagsCurrencyOrder()
              end,
              undoAfter = function()
                  if _G.EUI_Bags and _G.EUI_Bags:IsVisible() then _G.EUI_Bags:RefreshInventory() end
              end })
        PP.Point(cbDD, "RIGHT", leftRgn, "RIGHT", -20, 0)
        leftRgn._control = cbDD
        leftRgn._lastInline = nil
        EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
    end)
    Add({ type="slider", text="Icon Zoom", min=0, max=0.20, step=0.01,
      getValue=function() return G("bagItemIconZoom") or 0.08 end,
      setValue=function(v)
          S("bagItemIconZoom", v)
          if _G.EUI_Bags and _G.EUI_Bags.RefreshIconZoom then _G.EUI_Bags:RefreshIconZoom() end
          local bankF = _G.EUI_BankFrame
          if bankF and bankF.RefreshIconZoom then bankF:RefreshIconZoom() end
      end })

    -- Stack Splitter | Open Bags with Character Window
    Add({ type="toggle", text="Stack Splitter",
      tooltip="Replaces Blizzard's split popup in All Bags, the reagent bag, bank and guild bank.",
      getValue=function() return G("bagStackSplitter") == true end,
      setValue=function(v) S("bagStackSplitter", v and true or false) end }, "bags")
    Add({ type="toggle", text="Open Bags with Character Window",
      getValue=function() return G("bagOpenWithCharacter") == true end,
      setValue=function(v)
          S("bagOpenWithCharacter", v and true or false)
          BagsNS.ToggleBagsWithCharacterFrame()
      end }, "bags")

    -- Auto Open Bags | Auto Close Bags: absent or true = selected
    local function AutoWindowsDropdown(setting)
        return function(rgn)
            local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2,
                BagsNS.BAG_AUTO_WINDOWS,
                function(key) return BagsNS.BagAutoWindowOn(setting, key) end,
                function(key, v)
                    local t = G(setting)
                    if not t then t = {}; S(setting, t) end
                    if v then t[key] = nil else t[key] = false end
                end, nil, nil, nil, nil, nil, { undo = true })
            PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = cbDD
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
        end
    end
    Add({ type="label", text="Auto Open Bags" }, "bags", AutoWindowsDropdown("bagAutoOpenWindows"))
    Add({ type="label", text="Auto Close Bags" }, "bags", AutoWindowsDropdown("bagAutoCloseWindows"))

    -- Slot Count Format (+ inline cog: the count in the footer instead of the header)
    Add({ type="dropdown", text="Slot Count Format",
      values={ used_total="Used / Total", free_total="Free / Total", free="Free" },
      order={ "used_total", "free_total", "free" },
      getValue=function()
          local v = G("bagSlotCountFormat")
          return (v == "free_total" or v == "free") and v or "used_total"
      end,
      setValue=function(v)
          S("bagSlotCountFormat", v)
          ctx.refresh()
      end }, nil, function(rgn)
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Slot Count Options",
            rows = {
                { type="toggle", label="Show in Footer",
                  tooltip="Moves the slot counts to the bottom-left of the gold bar.",
                  get=function() return G("bagSlotCountInFooter") == true end,
                  set=function(v)
                      S("bagSlotCountInFooter", v and true or false)
                      ctx.refresh()
                  end },
            },
        })
    end)
    return Flow(parent, y, ctx, cells), top
end

-- Returns the new y and the y below the section header (none when the window's display skips the section).
function Sections.Build(section, parent, y, ctx)
    return B[section.key](parent, y, ctx, section.label:upper())
end
