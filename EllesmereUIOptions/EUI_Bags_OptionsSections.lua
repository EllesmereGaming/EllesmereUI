if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bags_OptionsSections.lua: the sections the Bags and Bank pages share; every control reads and writes through ctx.

if not EllesmereUI._ModuleNS["EllesmereUIBags"] then return end

local CreateFrame = EllesmereUI._Pool.CreateFrame
local BagsNS = EllesmereUI._ModuleNS["EllesmereUIBags"]

local Sections = {}
EllesmereUI._BagsSections = Sections

Sections.HEADERS = {
    layout = "WINDOW",
    items = "ITEMS",
    categories = "SIDEBAR",
    features = "FEATURES",
    behaviour = "BEHAVIOR",
    classtools = "CLASS TOOLS",
}

-- The sync sections each page section holds, in drawing order (only the shown display's of grid and list draws)
local PARTS = {
    layout = { "layout" }, items = { "grid", "list", "extras" }, categories = { "categories" },
    features = { "features" }, behaviour = { "behaviour" },
}

-- The sync sections a page section's rows belong to on the bank page (nil: none)
function Sections.SyncKeys(header, isList)
    if header == Sections.HEADERS.layout then return { "layout" } end
    if header == Sections.HEADERS.categories then return { "categories" } end
    if header == Sections.HEADERS.items then return { isList and "list" or "grid", "extras" } end
end

local function ResetAndRefreshBagLayout()
    local bags = _G.EUI_Bags
    if not bags then return end
    bags:ResetLayoutWidths()
    if bags.RefreshInventory then bags:RefreshInventory() end
end

local function ResetLayout(ctx)
    if ctx.win ~= "bank" then ResetAndRefreshBagLayout(); return end
    local bank = _G.EUI_BankFrame
    if bank and bank.ResetLayoutWidths then bank:ResetLayoutWidths() end
    ctx.refresh()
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
            -- a BLANK never starts a row
            if ctx.win == "bags" and #list % 2 == 1 then list[#list + 1] = c end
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

local P = {}

-------------------------------------------------------------------------------
--  WINDOW (sync section layout)
-------------------------------------------------------------------------------
function P.layout(ctx)
    local G, S = ctx.get, ctx.set
    local bank = ctx.win == "bank"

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
        Cell({ type="dropdown", text=bank and "Bank Display" or "Bag Display", undoReload=true,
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
            -- the corner each window grows and shrinks toward (unset = nearest); both on the Bags page
            if bank then return end
            local p = EllesmereUI._bagsDB.profile
            local function CornerRow(label, key, tip)
                return { type="dropdown", label=label, ddWidth=150,
                  tooltip=tip,
                  values={ nearest="Nearest", TOPLEFT="Top Left", TOPRIGHT="Top Right",
                           BOTTOMLEFT="Bottom Left", BOTTOMRIGHT="Bottom Right" },
                  order={ "nearest", "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" },
                  get=function() return p[key] or "nearest" end,
                  set=function(v)
                      p[key] = v ~= "nearest" and v or nil
                      BagsNS.WindowCornerChanged()
                  end }
            end
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Window Options",
                rows = {
                    CornerRow("Bags Corner", "bagCornerPoint",
                        "The corner the bags grow and shrink toward. Nearest picks the screen corner closest to them."),
                    CornerRow("Bank Corner", "bankCornerPoint",
                        "The corner the bank grows and shrinks toward. Nearest picks the screen corner closest to it."),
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
    -- background color/opacity and slot background, each window by its own settings
    local function ApplyBackgrounds()
        local bags, bankF = _G.EUI_Bags, _G.EUI_BankFrame
        if bags then BagsNS.ApplyWindowBackground(bags.bg, bags.bgOverlay, bags._win) end
        if bankF then BagsNS.ApplyWindowBackground(bankF.bg, bankF.bgOverlay, bankF._win) end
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
    -- The List display has no Auto-Size to Fit (its rows take the grip-set width)
    if not isList then
        local closeText = bank and "It grows at once, and shrinks back when you reopen the bank, finish a drag or change a setting."
            or "It grows at once, and shrinks back when you reopen the bags, finish a drag, change a setting, or a merchant opens or closes."
        cells[#cells + 1] = Cell({ type="toggle", text="Auto-Size to Fit",
          -- WoW Forever and the Compact display fit the content, with no normal-size floor
          tooltip=(EllesmereUI.IS_FOREVER or G("bagDisplayMode") == "compact")
              and ("Fits the window's height to the open view; the resize grip sets the width. " .. closeText)
              or ("Fits the window's height to the open view, never below your normal size; the resize grip sets the width. " .. closeText),
          getValue=function() return G("bagAutoSize") == true end,
          setValue=function(v)
              S("bagAutoSize", v)
              ResetLayout(ctx)
          end })
    end
    return cells
end

-------------------------------------------------------------------------------
--  SIDEBAR (sync section categories)
-------------------------------------------------------------------------------
function P.categories(ctx)
    local G, S = ctx.get, ctx.set
    local bank = ctx.win == "bank"

    local cells = {}
    local function Add(cfg, only, post) cells[#cells + 1] = Cell(cfg, only, post) end

    Add({ type="toggle", text="Hide Sidebar Icons When Collapsed",
      tooltip=bank and "Expand the collapsed sidebar from the Bank title." or "Expand the collapsed sidebar from the Inventory title.",
      getValue=function() return G("bagHideSidebarIconsCollapsed") == true end,
      setValue=function(v)
          S("bagHideSidebarIconsCollapsed", v and true or false)
          ctx.refresh()
      end })

    -- Keep Layout While Taking Items Out (the List display keeps no category places to hold)
    if DisplayValue(ctx) ~= "list" then
        Add({ type="toggle", text="Keep Layout While Taking Items Out",
          tooltip=bank and "Freed slots stay empty until you close the bank, sort or change the view."
              or "Freed slots stay empty until you close the bags, sort or change the view.",
          getValue=function() return G("bagHoldLayout") == true end,
          setValue=function(v)
              S("bagHoldLayout", v and true or false)
              ctx.refresh()
          end })
    end
    return cells
end

-- Reagent Bag Icon (+ inline cog: its size), the bags only; WoW Forever has no reagent bag
local function ReagentCell(ctx)
    local G, S = ctx.get, ctx.set
    local badges = BagsNS.BAG_REAGENT_BADGES
    local reagentBadgeValues, reagentBadgeOrder = { none = "None" }, badges.order
    local reagentOnly = EllesmereUI.IS_FOREVER and "none" or "bags"
    for key, st in pairs(badges.styles) do reagentBadgeValues[key] = st.label end
    reagentBadgeValues._menuOpts = {
        iconAtlas = function(key)
            local st = badges.styles[key]
            return st and st.atlas
        end,
    }
    return Cell({ type="dropdown", text="Reagent Bag Icon",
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
      end }, reagentOnly, function(rgn)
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
end

-------------------------------------------------------------------------------
--  ITEMS, Grid and Compact (sync section grid)
-------------------------------------------------------------------------------
function P.grid(ctx)
    if DisplayValue(ctx) == "list" then return nil end
    local G, S = ctx.get, ctx.set

    -- Show Item Level: Never / Default Colors / Custom Colored (+ the Gear
    -- Track Rank cog outside WoW Forever, which has no upgrade tracks, and an
    -- inline swatch left of it, live only under Custom Colored). A view over the saved keys:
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
            if not EllesmereUI.IS_FOREVER then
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
            end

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
        -- the text sizes are on the Fonts page
        Cell({ type="toggle", text=EllesmereUI.IS_FOREVER and "Show BoE Text" or "Show BoE / Warbound Text",
          getValue=function() return G("bagDisplayBindType") end,
          setValue=function(v)
              S("bagDisplayBindType", v)
              BagsNS.EachWindowFrame("RefreshInventory")
          end }),
        Cell({ type="toggle", text="Show Set Name on Gear",
          getValue=function() return G("bagShowSetGearName") == true end,
          setValue=function(v)
              S("bagShowSetGearName", v)
              if _G.EUI_Bags and _G.EUI_Bags.UpdateSetEventRegistration then _G.EUI_Bags.UpdateSetEventRegistration() end
              BagsNS.EachWindowFrame("RefreshInventory")
          end }),
        ReagentCell(ctx),
        BLANK,
    }
    return cells
end

-------------------------------------------------------------------------------
--  ITEMS, List (sync section list)
-------------------------------------------------------------------------------
function P.list(ctx)
    if DisplayValue(ctx) ~= "list" then return nil end
    local G, S = ctx.get, ctx.set

    -- Row Height | Round Icons | Section Gold Value, two per row (List Text Size is on the Fonts page)
    local cells = {
        Cell({ type="slider", text="Row Height", min=16, max=32, step=1,
          getValue=function() return G("bagListRowHeight") or 24 end,
          setValue=function(v)
              S("bagListRowHeight", v)
              BagsNS.EachWindowFrame("RefreshInventory")
          end }),
        Cell({ type="toggle", text="Round Icons",
          getValue=function() return G("bagListRoundIcons") == true end,
          setValue=function(v)
              S("bagListRoundIcons", v and true or false)
              BagsNS.EachWindowFrame("RefreshInventory")
          end }),
        Cell({ type="toggle", text="Section Gold Value",
          tooltip="Shows the total vendor sell price of each section.",
          getValue=function() return G("bagListSectionValue") == true end,
          setValue=function(v)
              S("bagListSectionValue", v and true or false)
              ctx.refresh()
          end }),
        ReagentCell(ctx),
        BLANK,
    }
    return cells
end

-------------------------------------------------------------------------------
--  ITEMS, every display (sync section extras)
-------------------------------------------------------------------------------
function P.extras(ctx)
    local G, S = ctx.get, ctx.set
    local bank = ctx.win == "bank"
    local isList = DisplayValue(ctx) == "list"

    local cells = {}
    local function Add(cfg, only, post) cells[#cells + 1] = Cell(cfg, only, post) end

    Add({ type="toggle", text="Quality Item Border",
      tooltip="Not shown on round list icons.",
      getValue=function() return G("bagQualityBorder") ~= false end,
      setValue=function(v)
          S("bagQualityBorder", v and true or false)
          if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
          if _G.EUI_BagsWindow and _G.EUI_BagsWindow.RefreshBags then _G.EUI_BagsWindow:RefreshBags() end
          BagsNS.RefreshOpenBank()
      end })
    -- The coin is drawn only by the Grid and Compact displays.
    Add({ type="toggle", text="Mark Junk Items",
      tooltip=isList and "Greys out junk." or "Greys out junk and puts a coin on it.",
      getValue=function() return G("bagMarkJunkItems") == true end,
      setValue=function(v)
          S("bagMarkJunkItems", v and true or false)
          BagsNS.EachWindowFrame("RefreshInventory")
      end })
    Add({ type="toggle", text="Merge Duplicate Items",
      tooltip=bank and "Shows copies of an item as one icon. Never merges gear or All Bank Tabs slots."
          or "Shows copies of an item as one icon. Never merges gear or All Bags slots.",
      getValue=function() return G("bagMergeDuplicates") ~= false end,
      setValue=function(v)
          S("bagMergeDuplicates", v and true or false)
          ctx.refresh()
      end })
    if DisplayValue(ctx) == "grid" then
        Add({ type="toggle", text="Compact Slot Groups",
          tooltip="Places smaller slot groups side by side.",
          getValue=function() return G("bagCompactArmorySlotGroups") == true end,
          setValue=function(v)
              S("bagCompactArmorySlotGroups", v and true or false)
              ResetLayout(ctx)
          end })
    end
    return cells
end

function P.features(ctx)
    local G, S = ctx.get, ctx.set
    local cells = {}
    local function Add(cfg, only, post) cells[#cells + 1] = Cell(cfg, only, post) end

    -- the bags' header features: each one whole, its icon with it
    local function Feature(key, text, tip, onByDefault)
        Add({ type="toggle", text=text, tooltip=tip,
          getValue=function()
              if onByDefault then return G(key) ~= false end
              return G(key) == true
          end,
          setValue=function(v)
              S(key, v and true or false)
              BagsNS.ApplyBagTopIcon(key)
          end }, "bags")
    end
    Feature("bagShowJunkIcon", "Junk Selling",
        "A header coin to mark junk, a Junk category, and Sell Junk at merchants.", true)
    -- Auto Sell Category: the categories sold at merchants (+ inline cog: Require Confirmation)
    local AutoSell = BagsNS.AutoSell
    if AutoSell then
        Add({ type="label", text="Auto Sell Category",
          tooltip="At a merchant, sells the items in the checked categories from your bags. Junk is left to Auto Sell Junk while it is on. Protected, pinned, set, quest, refundable and no-value items are never sold, and neither are items still loading." },
          "bags", function(rgn)
            local PP = EllesmereUI.PanelPP
            local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rgn, 210, rgn:GetFrameLevel() + 2, AutoSell.Choices,
                function(key) return AutoSell.IsOn(key) end,
                function(key, v) AutoSell.Set(key, v) end,
                nil, nil, nil, nil, nil, { undo = true, noAllLabel = true })
            PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = cbDD
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Auto Sell Category",
                rows = {
                    { type="toggle", label="Require Confirmation",
                      tooltip="Lists the items with their value before selling them.",
                      get=function() return AutoSell.Confirm() end,
                      set=function(v) S("bagAutoSellConfirm", v and true or false) end },
                },
            })
        end)
    end
    Feature("bagShowProtectIcon", "Item Protection",
        "Protects items from being sold, destroyed, traded or mailed by mistake. Ctrl + Right-Click an item to protect it.")
    Feature("bagShowQuickIcon", "Quick Actions",
        "Dims every item but the ones a spell you know works on. A click casts it.")

    -- Gold Tracking and History (+ inline cog: the summary's coins; Factions on WoW Forever)
    Add({ type="toggle", text="Gold Tracking and History",
      tooltip="Shows gold from all your characters on hover.",
      getValue=function() return EllesmereUI.GetGoldLedger().IsTracking() end,
      setValue=function(v)
          EllesmereUI.GetGoldLedger().SetTracking(v)
          EllesmereUI:RefreshPage()  -- the Gold Tracking Options cog follows it
      end }, "bags", function(rgn)
        local rows = {}
        if EllesmereUI.IS_FOREVER then
            rows[#rows + 1] = { type="dropdown", label="Factions", ddWidth=190,
              values={ faction="My Faction", all="All Factions" },
              order={ "faction", "all" },
              get=function() return EllesmereUI.GetGoldLedger().FactionMode() end,
              set=function(v) EllesmereUI.GetGoldLedger().SetFactionMode(v) end }
        end
        local coins, coinOrder = {}, {}
        for _, c in ipairs(BagsNS.SUMMARY_COINS or {}) do
            coins[c[1]] = c[2]
            coinOrder[#coinOrder + 1] = c[1]
        end
        rows[#rows + 1] = { type="dropdown", label="Gold Summary Coins", ddWidth=190,
          tooltip="The coins the gold summary shows when you hover the gold.",
          values=coins, order=coinOrder,
          get=function() return coins[G("bagGoldCoins")] and G("bagGoldCoins") or coinOrder[1] end,
          set=function(v) S("bagGoldCoins", v) end }
        EllesmereUI.BuildInlineCog(rgn, {
            disabled = function() return not EllesmereUI.GetGoldLedger().IsTracking() end,
            disabledTooltip = "Gold Tracking and History",
            title = "Gold Tracking Options",
            rows = rows,
        })
    end)
    -- other characters' bags and banks, from the Syndicator addon, so the toggle is greyed out without it. Account-wide
    local Offline = BagsNS and BagsNS.Offline
    if Offline then
        Add({ type="toggle", text="Offline (Alt) Bags & Bank",
          tooltip=EllesmereUI.IS_FOREVER
              and "Shows your other characters' bags, bank and gold from Syndicator. Use the person button by the bags or bank title to see another character's bags or bank, and the Bank icon in the bags header for their bank, from anywhere. Applies to all characters."
              or "Shows your other characters' bags, bank and gold, and the Warband Bank, from Syndicator. Use the person button by the bags or bank title to see another character's bags or bank, and the Bank icon in the bags header for their bank or the Warband Bank, from anywhere. Applies to all characters.",
          disabled=function() return not Offline.Available() end,
          disabledTooltip="This option requires the addon \"Syndicator\" to track all your characters' bags. Please install it to enable this setting.",
          rawTooltip=true,
          getValue=function() return Offline.Enabled() end,
          setValue=function(v) Offline.Set("bagOfflineBank", v) end }, "bags")
    end
    -- account-wide, on unless turned off: only the off state is stored
    Add({ type="toggle", text="Pins per Character",
      tooltip="Each character keeps its own pinned items. Applies to all characters.",
      getValue=function() return not (EllesmereUIDB and EllesmereUIDB.bagPinsPerCharacter == false) end,
      setValue=function(v)
          if not EllesmereUIDB then return end
          if v then EllesmereUIDB.bagPinsPerCharacter = nil else EllesmereUIDB.bagPinsPerCharacter = false end
          BagsNS.EachWindowFrame("RefreshInventory")
      end }, "bags")
    return cells
end

function P.behaviour(ctx)
    local PP = EllesmereUI.PanelPP
    local G, S = ctx.get, ctx.set
    local cells = {}
    local function Add(cfg, only, post) cells[#cells + 1] = Cell(cfg, only, post) end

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
    Add({ type="toggle", text="Open Bags with Character Window",
      getValue=function() return G("bagOpenWithCharacter") == true end,
      setValue=function(v)
          S("bagOpenWithCharacter", v and true or false)
          BagsNS.ToggleBagsWithCharacterFrame()
      end }, "bags")
    Add({ type="toggle", text="Stack Splitter",
      tooltip=EllesmereUI.IS_FOREVER and "Replaces Blizzard's split popup in All Bags, the bank and the guild bank."
          or "Replaces Blizzard's split popup in All Bags, the reagent bag, bank and guild bank.",
      getValue=function() return G("bagStackSplitter") == true end,
      setValue=function(v) S("bagStackSplitter", v and true or false) end }, "bags")
    Add({ type="toggle", text="Sort to Bottom",
      tooltip="Packs items into the last slots, leaving empty ones on top. Not for category views.",
      getValue=function() return G("bagSortToBottom") == true end,
      setValue=function(v) BagsNS.SetSortToBottom(v and true or false) end }, "bags")
    -- Unset reads the retired Allow Windows Over Bags (BagFrameStrata)
    Add({ type="dropdown", text="Frame Strata",
      tooltip="Above Other Windows draws the bags and the bank over most other windows.",
      values = { MEDIUM = "Normal", HIGH = "Above Other Windows" },
      order = { "MEDIUM", "HIGH" },
      getValue=function() return BagsNS.BagFrameStrata() end,
      setValue=function(v)
          S("bagFrameStrata", v)
          if _G.EUI_Bags and _G.EUI_Bags.ApplyWindowLayering then
              _G.EUI_Bags:ApplyWindowLayering()
          end
      end }, "bags")
    return cells
end

-- The Bags page's first row: what the customization panel holds, and its button
local CUSTOMIZATION_WORDS = { "Customization", "Views", "Top Bar Icons", "Bags Icon", "Bank Icon", "Sort Icon",
    "Open On", "All Items", "All Bags", "All Bank Tabs", "Hide Bank Tabs in Sidebar",
    "Footer", "Gold", "Silver", "Copper", "Currencies", "Add Currency...",
    "Free Slots", "Slot Count Format", "Show in Footer",
    "Categories", "Hide Empty", "Hide in Sidebar", "Hide 'Add Category' Tab", "Show When Empty", "Hide When Empty",
    "Hide in This Window", "Hide on This Character", "Sort By", "Group By", "Edit Category", "Edit Group", "Rule", "Priority",
    "Protect Its Items", "Hide in All Items", "Keep Gear per Character", "Duplicate",
    "Blacklist", "Whitelist", "Item Set Gear", "Group Categories By",
    "Pinned Items", "Show in All Bags", "Hide Items in Their Categories",
    "Recent Items", "Show Clear Button", "New Items Only", "Show Picked-Up Amount", "New Category...",
    "Item Lists", "New List...", "Edit List..." }

function Sections.CustomizationNote(bank)
    if bank then return EllesmereUI.L("Views, categories, item lists, top bar icons and the footer are set in Customization.") end
    return EllesmereUI.L("Views, categories, item lists, top bar icons, the footer and currencies are set in Customization.")
end

-- Centered note lines over a page's first row; returns the new y
function Sections.Note(parent, y, lines)
    local fontPath = (EllesmereUI.GetFontPath("bags")) or "Fonts\\FRIZQT__.TTF"
    local infoFrame = CreateFrame("Frame", nil, parent)
    infoFrame:SetSize(parent:GetWidth(), 17 * #lines)
    infoFrame:SetPoint("TOP", parent, "TOP", 0, y - 10)
    infoFrame._isSpacer = true
    local prev
    for _, text in ipairs(lines) do
        local fs = infoFrame:CreateFontString(nil, "OVERLAY")
        fs:SetFont(fontPath, 15, "")
        fs:SetTextColor(1, 1, 1, 0.75)
        if prev then fs:SetPoint("TOP", prev, "BOTTOM", 0, -2) else fs:SetPoint("TOP", infoFrame, "TOP", 0, 0) end
        fs:SetJustifyH("CENTER")
        fs:SetText(text)
        prev = fs
    end
    return y - 16 - 17 * #lines
end

function Sections.BuildTop(parent, y)
    local W = EllesmereUI.Widgets
    y = Sections.Note(parent, y, { Sections.CustomizationNote() })
    -- search finds the customization panel's settings on this row by their names
    if EllesmereUI._RegisterSearchEntry then
        local L, words = EllesmereUI.L, {}
        for _, s in ipairs(CUSTOMIZATION_WORDS) do
            words[#words + 1] = s
            local loc = L(s)
            if loc ~= s then words[#words + 1] = loc end
        end
        -- the client's own: WoW Forever has the keyring
        if EllesmereUI.IS_FOREVER then words[#words + 1] = "Keyring Icon" end
        local label, labelLoc = "Open Customization", L("Open Customization")
        EllesmereUI._RegisterSearchEntry(label, labelLoc ~= label and labelLoc or nil, table.concat(words, " "),
            EllesmereUI._buildingModule, EllesmereUI._buildingPage, nil)
    end
    local row, h = W:DualRow(parent, y,
        { type="button", text="Open Customization",
          disabled=function()
              return not BagsNS.OpenCustomization
                  or (BagsNS.PadUIStandDown and BagsNS.PadUIStandDown()) or false
          end,
          disabledTooltip="EllesmereUI's bags",
          onClick=function() BagsNS.OpenCustomization() end },
        EllesmereUI.BlankRowCfg())
    if EllesmereUI._NavTarget then EllesmereUI._NavTarget("EllesmereUIBags::Bags", "Open Customization", row) end
    return y - h
end

local B = {}

-------------------------------------------------------------------------------
--  CLASS TOOLS (WoW Forever, the bags only)
-------------------------------------------------------------------------------
function B.classtools(parent, y, ctx)
    local Reag, Tools, Shards = BagsNS.Reagents, BagsNS.ClassTools, BagsNS.Shards
    if ctx.win ~= "bags" or not (Reag and Tools and Shards) then return y end
    local W = EllesmereUI.Widgets
    local h, _
    _, h = W:SectionHeader(parent, Sections.HEADERS.classtools, y); y = y - h
    local top = y

    local function ToolToggle(text, key, tip)
        return { type="toggle", text=text, tooltip=tip,
            getValue=function() return Tools.On(key) end,
            setValue=function(v) Tools.Set(key, v) end }
    end

    -- Low Reagent Warning (+ inline cog: the warn share, your class's keep amounts) | Pet Food Marks
    local reagRow
    reagRow, h = W:DualRow(parent, y,
        { type="toggle", text="Low Reagent Warning",
          tooltip="Shows a header icon with your lowest class reagent. It turns red when one runs low.",
          -- the cog's keep amounts write into the nested bagReagentKeep
          undoDeep = true,
          getValue=function() return Reag.WarnOn() end,
          setValue=function(v)
              Reag.SetWarn(v)
              EllesmereUI:RefreshPage()  -- the cog's disabled state
          end },
        ToolToggle("Pet Food Marks", "pet", "Hunters: marks the food your current pet will eat.")
    ); y = y - h
    local warnValues, warnOrder = {}, {}
    for _, v in ipairs(Reag.WARNS) do
        local k = tostring(v)
        warnValues[k] = EllesmereUI.Lf("Warn Below %1$s", v .. "%")
        warnOrder[#warnOrder + 1] = k
    end
    local reagRows = {
        { type="dropdown", label="Threshold", values=warnValues, order=warnOrder,
          tooltip="Turns the icon red when a reagent drops below this share of its Keep amount.",
          get=function() return tostring(Reag.WarnPct()) end,
          set=function(v) Reag.SetWarnPct(tonumber(v)) end },
    }
    -- the label is read at the popup's first open, once Reag.List() has loaded the names
    for _, r in ipairs(Reag.List() or {}) do
        local rk, default = r[1], r[2]
        local values, order = {}, {}
        for _, v in ipairs(rk == "ammo" and Reag.AMMO_KEEPS or Reag.KEEPS) do
            local k = tostring(v)
            values[k] = v == 0 and EllesmereUI.L("Don't Watch") or EllesmereUI.Lf("Keep %1$s", v)
            order[#order + 1] = k
        end
        reagRows[#reagRows + 1] = setmetatable({ type="dropdown", values=values, order=order,
            get=function() return tostring(Reag.Keep(rk, default)) end,
            set=function(v) Reag.SetKeep(rk, default, tonumber(v)) end },
            { __index = function(_, k) if k == "label" then return Reag.Name(rk) end end })
    end
    EllesmereUI.BuildInlineCog(reagRow._leftRegion, {
        disabled = function() return not Reag.WarnOn() end,
        disabledTooltip = "Low Reagent Warning",
        title = "Low Reagent Warning",
        rows = reagRows,
    })

    -- Lockbox Marks | Old Conjured Items
    _, h = W:DualRow(parent, y,
        ToolToggle("Lockbox Marks", "lock",
            "Rogues: marks locked boxes, green when your lockpicking can open them, red when it can't yet."),
        ToolToggle("Old Conjured Items", "conj",
            "Mages: marks conjured food and water below the best rank you carry. A header icon deletes one stack per click.")
    ); y = y - h

    -- Delete Extra Shards (+ inline cog: how many to keep, Delete When Bags Open)
    local shardRow
    shardRow, h = W:DualRow(parent, y,
        { type="toggle", text="Delete Extra Shards",
          tooltip="Warlocks: a header icon deletes soul shards over the amount you keep, one per click.",
          getValue=function() return Shards.On() end,
          setValue=function(v)
              Shards.SetOn(v)
              EllesmereUI:RefreshPage()  -- the cog's disabled state
          end },
        EllesmereUI.BlankRowCfg()
    ); y = y - h
    local keepValues, keepOrder = { fill = "Fill Soul Bags" }, { "fill" }
    for _, v in ipairs(Shards.KEEPS) do
        local k = tostring(v)
        keepValues[k] = EllesmereUI.Lf("Keep %1$s", v)
        keepOrder[#keepOrder + 1] = k
    end
    EllesmereUI.BuildInlineCog(shardRow._leftRegion, {
        disabled = function() return not Shards.On() end,
        disabledTooltip = "Delete Extra Shards",
        title = "Delete Extra Shards",
        rows = {
            { type="dropdown", label="Keep", values=keepValues, order=keepOrder,
              get=function()
                  local n = Shards.Keep()
                  return n and tostring(n) or "fill"
              end,
              set=function(v) Shards.SetKeep(tonumber(v)) end },
            { type="toggle", label="Delete When Bags Open",
              tooltip="Opening your bags with a key or click deletes one extra shard. Off: only the shard icon deletes them.",
              get=function() return Shards.OnOpen() end,
              set=function(v) Shards.SetOnOpen(v) end },
        },
    })
    return y, top
end

local function Drawn(cells, ctx)
    for _, c in ipairs(cells) do
        if c ~= BLANK and (not c.only or c.only == ctx.win) then return true end
    end
    return false
end

-- Returns the new y and the y below the section header (none when nothing in it shows in this window).
-- onPart(syncKey, topY, endY): each sync section's rows, as drawn.
function Sections.Build(section, parent, y, ctx, onPart)
    if section == "classtools" then return B.classtools(parent, y, ctx) end
    local parts = {}
    for _, key in ipairs(PARTS[section]) do
        local cells = P[key](ctx)
        if cells and Drawn(cells, ctx) then parts[#parts + 1] = { key = key, cells = cells } end
    end
    if #parts == 0 then return y end
    local _, h = EllesmereUI.Widgets:SectionHeader(parent, Sections.HEADERS[section], y); y = y - h
    local top = y
    for _, part in ipairs(parts) do
        local from = y
        y = Flow(parent, y, ctx, part.cells)
        if onPart then onPart(part.key, from, y) end
    end
    return y, top
end
