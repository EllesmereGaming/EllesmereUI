if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_Options.lua
--  Enhanced Bags Module Options for EllesmereUI
--  Registers the Bags module and builds the options UI
-------------------------------------------------------------------------------

if not EllesmereUI._ModuleNS["EllesmereUIBags"] then return end  -- module disabled: no options page

-- DB creation + login seeding live in EllesmereUIBags_DB.lua (resident; this
-- file is LoadOnDemand and only builds the options page).
local db = EllesmereUI._bagsDB

-- Page reuse: the frames this file builds go through the options frame pool
-- (EllesmereUI_FramePool.lua, the options addon's first file), which hands a
-- kept page its previous build's frames back reset to new; on any other
-- parent it is the plain CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")

    if not EllesmereUI or not EllesmereUI.RegisterModule then return end

    EllesmereUI:RegisterModule("EllesmereUIBags", {
        title = "Bags",
        description = "Enhanced inventory system with sidebar categories, item levels, and quality borders.",
        searchTerms = "bags inventory items slots reagent categories columns sidebar",
        pages = { "Bags", "Bank" },
        buildPage = function(pageName, parent, yOffset)
            if pageName == "Bank" then
                local okB, resB = pcall(function()
                local W = EllesmereUI.Widgets
                local y = yOffset
                local h, _
                -- The Bags module namespace: its bank display resolver
                local BagsNS = EllesmereUI._ModuleNS["EllesmereUIBags"]

                local function RefreshBank()
                    local bank = _G.EUI_BankFrame
                    if bank and bank.RefreshBank then bank:RefreshBank() end
                end

                -- Info label
                do
                    local fontPath = (EllesmereUI.GetFontPath("bags")) or "Fonts\\FRIZQT__.TTF"
                    local infoFrame = CreateFrame("Frame", nil, parent)
                    infoFrame:SetSize(parent:GetWidth(), 34)
                    infoFrame:SetPoint("TOP", parent, "TOP", 0, y - 10)
                    infoFrame._isSpacer = true
                    local line1 = infoFrame:CreateFontString(nil, "OVERLAY")
                    line1:SetFont(fontPath, 15, "")
                    line1:SetTextColor(1, 1, 1, 0.75)
                    line1:SetPoint("TOP", infoFrame, "TOP", 0, 0)
                    line1:SetJustifyH("CENTER")
                    line1:SetText(EllesmereUI.L("Right-click a tab in the bank sidebar to rename it or set its deposit filters."))
                    local line2 = infoFrame:CreateFontString(nil, "OVERLAY")
                    line2:SetFont(fontPath, 15, "")
                    line2:SetTextColor(1, 1, 1, 0.75)
                    line2:SetPoint("TOP", line1, "BOTTOM", 0, -2)
                    line2:SetJustifyH("CENTER")
                    line2:SetText(EllesmereUI.L("Window scale, icon zoom and item level settings are shared with the Bags page."))
                    y = y - 50
                end

                _, h = W:SectionHeader(parent, "DISPLAY", y); y = y - h

                -- Bank Display: a view over bankListView + bankCompactView (List wins when both are set)
                _, h = W:DualRow(parent, y,
                    { type="dropdown", text="Bank Display", undoReload=true,
                      values = { grid="Grid", list="List", compact="Compact" },
                      order  = { "grid", "list", "compact" },
                      getValue=function() return BagsNS.BankDisplayMode(db.profile) end,
                      setValue=function(v)
                          if v == BagsNS.BankDisplayMode(db.profile) then return end
                          db.profile.bankListView = (v == "list")
                          db.profile.bankCompactView = (v == "compact")
                          -- the Bags page's slot rows grey by this; rebuild it on next visit
                          EllesmereUI:InvalidateModulePageCache("EllesmereUIBags")
                          -- the grouping-dependent toggles grey in List View
                          EllesmereUI:RefreshPage()
                          EllesmereUI:ShowConfirmPopup({
                              title       = "Reload Required",
                              message     = "Bank display changed. A UI reload is needed to apply.",
                              confirmText = "Reload Now",
                              cancelText  = "Later",
                              reload      = true,
                          })
                      end },
                    EllesmereUI.BlankRowCfg()
                ); y = y - h

                _, h = W:SectionHeader(parent, "GROUPING", y); y = y - h

                -- Nest by Expansion | Group by Category
                _, h = W:DualRow(parent, y,
                    { type="toggle", text="Nest by Expansion",
                      tooltip="Only applies to the OneBank and OneWarbank views.",
                      getValue=function() return db.profile.bankNestByExpansion == true end,
                      setValue=function(v)
                          db.profile.bankNestByExpansion = v and true or false
                          RefreshBank()
                          EllesmereUI:RefreshPage()
                      end },
                    { type="toggle", text="Group by Category",
                      tooltip="Uses the same categories, order and renames as the All Items bag view.",
                      getValue=function() return db.profile.bankGroupByCategory == true end,
                      setValue=function(v)
                          db.profile.bankGroupByCategory = v and true or false
                          RefreshBank()
                          EllesmereUI:RefreshPage()
                      end }
                ); y = y - h

                _, h = W:DualRow(parent, y,
                    { type="toggle", text="Keep Layout While Taking Items Out",
                      tooltip="Freed slots stay empty until you close the bank, sort or change the view.",
                      disabled = function()
                          return db.profile.bankListView == true
                              or not (db.profile.bankNestByExpansion or db.profile.bankGroupByCategory)
                      end,
                      disabledTooltip = function()
                          if db.profile.bankListView == true then
                              return "This option requires the Grid or Compact bank display."
                          end
                          return "Turn on Nest by Expansion or Group by Category first."
                      end,
                      rawTooltip = true,
                      getValue=function() return db.profile.bankHoldLayout == true end,
                      setValue=function(v)
                          db.profile.bankHoldLayout = v and true or false
                          RefreshBank()
                      end },
                    EllesmereUI.BlankRowCfg()
                ); y = y - h

                _, h = W:SectionHeader(parent, "SIDEBAR", y); y = y - h

                _, h = W:DualRow(parent, y,
                    { type="toggle", text="Category Sidebar",
                      tooltip="Lists categories like the bags sidebar, covering your bank and warband together.",
                      getValue=function() return db.profile.bankCategorySidebar == true end,
                      setValue=function(v)
                          db.profile.bankCategorySidebar = v and true or false
                          RefreshBank()
                          EllesmereUI:RefreshPage()
                      end },
                    { type="toggle", text="Hide Bank Tabs in Sidebar",
                      tooltip="Tabs can only be renamed or filtered by right-clicking their sidebar entry.",
                      disabled = function() return db.profile.bankCategorySidebar ~= true end,
                      disabledTooltip = "Turn on Category Sidebar first, or the sidebar would have nothing left to navigate with.",
                      getValue=function() return db.profile.bankHideTabsInSidebar == true end,
                      setValue=function(v)
                          db.profile.bankHideTabsInSidebar = v and true or false
                          RefreshBank()
                      end }
                ); y = y - h

                _, h = W:DualRow(parent, y,
                    { type="toggle", text="Hide Empty Slots When Grouped",
                      tooltip="Turn off to keep free slots visible for depositing.",
                      disabled = function()
                          return db.profile.bankListView == true
                              or not (db.profile.bankNestByExpansion or db.profile.bankGroupByCategory)
                      end,
                      disabledTooltip = function()
                          if db.profile.bankListView == true then
                              return "The List View never shows empty slots."
                          end
                          return "Turn on Nest by Expansion or Group by Category first; the flat view has nowhere to move empty slots to."
                      end,
                      rawTooltip = true,
                      getValue=function() return db.profile.bankHideEmptyWhenNested == true end,
                      setValue=function(v)
                          db.profile.bankHideEmptyWhenNested = v and true or false
                          RefreshBank()
                      end },
                    EllesmereUI.BlankRowCfg()
                ); y = y - h

                -- auto deposit/withdraw (not on wow forever: no warband bank there).
                -- account-wide, so a shared profile never moves anyone's gold
                local AutoGold = BagsNS and BagsNS.AutoGold
                if AutoGold then
                    _, h = W:SectionHeader(parent, "WARBAND GOLD", y); y = y - h
                    local goldRow
                    goldRow, h = W:DualRow(parent, y,
                        { type="toggle", text="Auto Deposit/Withdraw",
                          tooltip="Moves gold so each character keeps the Amount. Applies to all characters.",
                          getValue=function() return AutoGold.Enabled() end,
                          setValue=function(v)
                              AutoGold.Set("bagAutoGold", v and true or nil)
                              EllesmereUI:RefreshPage()
                          end },
                        { type="input", text="Amount", inputStyle="popup", inputJustify="CENTER", placeholder="Amount", inputWidth=110,
                          tooltip="Leave empty to move nothing.",
                          disabled=function() return not AutoGold.Enabled() end,
                          disabledTooltip="Turn on Auto Deposit/Withdraw first.",
                          getValue=function()
                              local g = AutoGold.Target()
                              return g and tostring(g) or ""
                          end,
                          setValue=function(text)
                              -- Digits only, so 5,000 and 5000g read as 5000; empty clears it.
                              local g = tonumber((text or ""):gsub("%D", ""), 10)
                              AutoGold.Set("bagAutoGoldAmount", g and math.min(g, 9999999) or nil)
                          end }
                    ); y = y - h
                    do
                        EllesmereUI.BuildInlineCog(goldRow._leftRegion, {
                            title = "Auto Deposit/Withdraw",
                            disabled = function() return not AutoGold.Enabled() end,
                            disabledTooltip = "Auto Deposit/Withdraw",
                            rows = {
                                { type="toggle", label="Post Result to Chat",
                                  get=function() return AutoGold.ChatEnabled() end,
                                  set=function(v) AutoGold.Set("bagAutoGoldChat", v and true or nil) end },
                            },
                        })
                    end
                end

                local Offline = BagsNS and BagsNS.Offline
                if Offline then
                    _, h = W:SectionHeader(parent, "OFFLINE BANK", y); y = y - h
                    -- The view the bags window's offline Bank shows; unset, it follows the
                    -- bags' Default Selected Bag (Offline.BankLayout reads both).
                    _, h = W:DualRow(parent, y,
                        { type="dropdown", text="Offline Bank View",
                          values = { all="All Items", onebag="OneBag", multibag="MultiBag" },
                          order = { "all", "onebag", "multibag" },
                          disabled=function() return not Offline.Enabled() end,
                          disabledTooltip="Turn on Offline (Alt) Bags & Bank on the Bags page first.",
                          rawTooltip=true,
                          getValue=function() return Offline.BankLayout() end,
                          setValue=function(v)
                              db.profile.bagOfflineBankType = v
                              Offline.SyncButton()
                              EllesmereUI:RefreshPage()
                          end },
                        { type="toggle", text="Show Empty Slots",
                          tooltip="Show empty slots in their saved positions in OneBag and MultiBag.",
                          disabled=function() return not Offline.Enabled() or Offline.BankLayout() == "all" end,
                          disabledTooltip=function()
                              if not Offline.Enabled() then
                                  return "Turn on Offline (Alt) Bags & Bank on the Bags page first."
                              end
                              return "Pick OneBag or MultiBag in Offline Bank View first."
                          end,
                          rawTooltip=true,
                          getValue=function() return db.profile.bagOfflineBankShowEmpty == true end,
                          setValue=function(v)
                              db.profile.bagOfflineBankShowEmpty = v
                              Offline.SyncButton()
                          end }
                    ); y = y - h
                end

                _, h = W:Spacer(parent, y, 20); y = y - h
                return math.abs(y)
                end) -- end pcall
                if not okB then print("|cffff0000[Bank Options ERROR]|r " .. tostring(resB)) end
                return okB and resB or 0
            end

            if pageName ~= "Bags" then return end

            local ok, result = pcall(function()
            local W = EllesmereUI.Widgets
            local PP = EllesmereUI.PanelPP
            local y = yOffset
            local h, _

            local function ResetAndRefreshBagLayout()
                local bags = _G.EUI_Bags
                if not bags then return end
                bags._asCols = nil
                bags._asMaxGridW = nil
                bags._asMaxH = nil
                bags._compactCols, bags._compactW = nil, nil
                if bags.RefreshInventory then bags:RefreshInventory() end
            end

            -- slot size / spacing: the sliders fire every step while dragging,
            -- so the windows lay out once per frame at most
            local relayoutQueued = false
            local function Relayout()
                relayoutQueued = false
                ResetAndRefreshBagLayout()
                local bank = _G.EUI_BankFrame
                if bank and bank:IsVisible() and bank.RefreshBank then bank:RefreshBank() end
            end
            local function RelayoutSoon()
                if relayoutQueued then return end
                relayoutQueued = true
                C_Timer.After(0, Relayout)
            end

            local BagsNS = EllesmereUI._ModuleNS["EllesmereUIBags"]
            -- Bag Style value: "grid" | "list" | "compact" (any other saved value reads as Grid)
            local function BagDisplayValue()
                local m = db.profile.bagDisplayMode
                return (m == "list" or m == "compact") and m or "grid"
            end
            -- The Display sections follow the Bag Style: Grid and Compact share
            -- one, List has its own (the bank's own display does not add one).
            local bagList = BagDisplayValue() == "list"
            -- Slot Size, Slot Spacing and Slot Background only draw in Grid and
            -- Compact: they grey out while the bags and the bank both use List
            local function NoSlotGrid()
                return BagDisplayValue() == "list" and BagsNS.BankDisplayMode(db.profile) == "list"
            end
            local NO_SLOT_GRID = "This option requires the Grid or Compact display in the bags or the bank"

            ---------------------------------------------------------------------------
            --  LAYOUT
            ---------------------------------------------------------------------------
            _, h = W:SectionHeader(parent, "LAYOUT", y); y = y - h

            -- Bag Style | Default Selected Bag | Window Scale | Frame Strata |
            -- Slot Size | Slot Spacing | Auto-Size to Fit (not in List) |
            -- Background Color | Background Opacity | Slot Background |
            -- Keep Layout While Taking Items Out (not in List), two per row
            local layoutSlots = {
                { type="dropdown", text="Bag Style", undoReload=true,
                  values = { grid="Grid", list="List", compact="Compact" },
                  order  = { "grid", "list", "compact" },
                  getValue=function() return BagDisplayValue() end,
                  setValue=function(v)
                      if v == BagDisplayValue() then return end
                      db.profile.bagDisplayMode = v
                      EllesmereUI:RefreshPage(true)
                      EllesmereUI:ShowConfirmPopup({
                          title       = "Reload Required",
                          message     = "Bag display changed. A UI reload is needed to apply.",
                          confirmText = "Reload Now",
                          cancelText  = "Later",
                          reload      = true,
                      })
                  end },
                { type="dropdown", text="Default Selected Bag",
                  values = { all="All Items", onebag="OneBag", multibag="MultiBag" },
                  order  = { "all", "onebag", "multibag" },
                  getValue=function()
                      local t = db.profile.bagDefaultBagType
                      if t == "all" or t == "onebag" or t == "multibag" then return t end
                      return db.profile.bagDefaultOneBag and "onebag" or "all"
                  end,
                  setValue=function(v)
                      db.profile.bagDefaultBagType = v
                      if _G.EUI_Bags and _G.EUI_Bags:IsVisible() and _G.EUI_Bags.RefreshInventory then
                          _G.EUI_Bags:RefreshInventory()
                      end
                      EllesmereUI:RefreshPage()
                  end },
                { type="slider", text="Window Scale", min=50, max=150, step=5,
                  getValue=function() return math.floor((db.profile.bagScale or 1) * 100 + 0.5) end,
                  setValue=function(v)
                      BagsNS.SetBagScale(v / 100)
                      -- Auto-Size's caps are in the window's scale
                      RelayoutSoon()
                  end },
                -- Unset reads the retired Allow Windows Over Bags (BagFrameStrata)
                { type="dropdown", text="Frame Strata",
                  tooltip="Higher strata draw above other windows.",
                  values = EllesmereUI.FRAME_STRATA_LABELS,
                  order = EllesmereUI.FRAME_STRATA_ORDER_BASE,
                  getValue=function() return BagsNS.BagFrameStrata() end,
                  setValue=function(v)
                      db.profile.bagFrameStrata = v
                      if _G.EUI_Bags and _G.EUI_Bags.ApplyWindowLayering then
                          _G.EUI_Bags:ApplyWindowLayering()
                      end
                  end },
                { type="slider", text="Slot Size", min=24, max=56, step=1,
                  disabled=NoSlotGrid, disabledTooltip=NO_SLOT_GRID,
                  getValue=function() return db.profile.bagSlotSize or 34 end,
                  setValue=function(v)
                      db.profile.bagSlotSize = v
                      RelayoutSoon()
                  end },
                { type="slider", text="Slot Spacing", min=0, max=12, step=1,
                  disabled=NoSlotGrid, disabledTooltip=NO_SLOT_GRID,
                  getValue=function() return db.profile.bagSlotSpacing or 4 end,
                  setValue=function(v)
                      db.profile.bagSlotSpacing = v
                      RelayoutSoon()
                  end },
            }
            -- The List display has no Auto-Size to Fit (its rows take the grip-set width)
            if not bagList then
                layoutSlots[#layoutSlots + 1] = { type="toggle", text="Auto-Size to Fit",
                  -- WoW Forever and the Compact display fit the content, with no normal-size floor
                  tooltip=(EllesmereUI.IS_FOREVER or db.profile.bagDisplayMode == "compact")
                      and "Grows the window to fit the active tab. Resets when you close the bags."
                      or "Grows the window to fit the active tab, never below your normal size. Resets when you close the bags.",
                  getValue=function() return db.profile.bagAutoSize == true end,
                  setValue=function(v)
                      db.profile.bagAutoSize = v
                      ResetAndRefreshBagLayout()
                      EllesmereUI:RefreshPage()  -- the Auto-Size cog follows it
                  end }
            end
            -- background color/opacity and slot background, same for bags and bank
            local function ApplyBackgrounds()
                local bags, bank = _G.EUI_Bags, _G.EUI_BankFrame
                if bags then BagsNS.ApplyWindowBackground(bags.bg, bags.bgOverlay) end
                if bank then BagsNS.ApplyWindowBackground(bank._bg, bank._bgOverlay) end
            end
            -- The tint and its Gradient (the parent's gradient swatch): from the tint
            -- (its Start) to the Gradient color.
            local function BagsProfile() return db.profile end
            layoutSlots[#layoutSlots + 1] = { type="multiSwatch", text="Background Color",
                swatches = {
                    { tooltip = "Gradient", hasAlpha = true,
                      getValue = function()
                          -- An end opacity never picked is the tint's, as the runtime draws it.
                          local c = db.profile.bagBgColor
                          local sa = c and c.a or 0.25
                          local gc = db.profile.bagBgGradientColor
                          if gc then return gc.r, gc.g, gc.b, gc.a or sa end
                          return 0.20, 0.20, 0.80, sa
                      end,
                      setValue = function(r, g, b, a)
                          db.profile.bagBgGradientColor = { r = r, g = g, b = b, a = a }
                          ApplyBackgrounds()
                      end,
                      gradientPicker = EllesmereUI.GradientPickerKeys(BagsProfile, "bagBgGradientEnabled", "bagBgGradientDir",
                          ApplyBackgrounds, {
                              start = function()
                                  local c = db.profile.bagBgColor
                                  if c then return c.r, c.g, c.b, c.a or 0.25 end
                                  return 0, 0, 0, 0.25
                              end,
                              setStart = function(r, g, b, a)
                                  db.profile.bagBgColor = { r = r, g = g, b = b, a = a }
                                  ApplyBackgrounds()
                              end,
                              startHasAlpha = true,
                              snapshot = function()
                                  return EllesmereUI.KeySnapshot(db.profile, ApplyBackgrounds, "bagBgGradientEnabled",
                                      "bagBgGradientDir", "bagBgGradientColor", "bagBgColor")
                              end,
                          }) },
                    { tooltip = "Background Color", hasAlpha = true,
                      getValue = function()
                          local c = db.profile.bagBgColor
                          if c then return c.r, c.g, c.b, c.a or 0.25 end
                          return 0, 0, 0, 0.25
                      end,
                      setValue = function(r, g, b, a)
                          db.profile.bagBgColor = { r = r, g = g, b = b, a = a }
                          ApplyBackgrounds()
                      end },
                } }
            layoutSlots[#layoutSlots + 1] = { type="slider", text="Background Opacity", min=0, max=100, step=5,
                getValue=function() return db.profile.bagBgOpacity or 100 end,
                setValue=function(v)
                    db.profile.bagBgOpacity = v
                    ApplyBackgrounds()
                end }
            layoutSlots[#layoutSlots + 1] = { type="colorpicker", text="Slot Background", hasAlpha=true,
                disabled=NoSlotGrid, disabledTooltip=NO_SLOT_GRID,
                getValue=function()
                    local c = db.profile.bagSlotBgColor
                    if c then return c.r, c.g, c.b, c.a or 1 end
                    return 1, 1, 1, 1
                end,
                setValue=function(r, g, b, a)
                    db.profile.bagSlotBgColor = { r = r, g = g, b = b, a = a }
                    -- the picker fires every frame while dragging: retint, don't re-lay out
                    BagsNS.RetintSlotBackgrounds()
                end }
            -- The List display keeps no category places to hold
            if not bagList then
                layoutSlots[#layoutSlots + 1] = { type="toggle", text="Keep Layout While Taking Items Out",
                  tooltip="Freed slots stay empty until you close the bags, sort or change the view.",
                  getValue=function() return db.profile.bagHoldLayout == true end,
                  setValue=function(v)
                      db.profile.bagHoldLayout = v and true or false
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                  end }
            end
            -- Last: other characters' bags and banks, from the Syndicator addon, so
            -- the toggle is greyed out without it. Account-wide
            local Offline = BagsNS and BagsNS.Offline
            if Offline then
                layoutSlots[#layoutSlots + 1] = { type="toggle", text="Offline (Alt) Bags & Bank",
                  tooltip=EllesmereUI.IS_FOREVER
                      and "Shows your other characters' bags, bank and gold from Syndicator. Use the person button by the bags or bank title to see another character's bags or bank, and Bank in the bags sidebar for their bank, from anywhere. Applies to all characters."
                      or "Shows your other characters' bags, bank and gold, and the warband bank, from Syndicator. Use the person button by the bags or bank title to see another character's bags or bank, and Bank in the bags sidebar for their bank or the warband bank, from anywhere. Applies to all characters.",
                  disabled=function() return not Offline.Available() end,
                  disabledTooltip="This option requires the addon \"Syndicator\" to track all your character's bags. Please install it to enable this setting.",
                  rawTooltip=true,
                  getValue=function() return Offline.Enabled() end,
                  setValue=function(v) Offline.Set("bagOfflineBank", v) end }
            end
            -- Each slot's half of its row, by the slot's label: the inline cogs hang on them
            local slotRgn = {}
            for i = 1, #layoutSlots, 2 do
                local left, right = layoutSlots[i], layoutSlots[i + 1]
                local row
                row, h = W:DualRow(parent, y, left, right or EllesmereUI.BlankRowCfg()); y = y - h
                slotRgn[left.text] = row._leftRegion
                if right then slotRgn[right.text] = row._rightRegion end
            end

            do
                -- Inline cog on Window Scale: Anchor to Corner, for the bag and bank
                -- windows in every display (on unless turned off), and the corner
                -- each window holds (unset = its nearest).
                local function CornerRow(label, key)
                    return { type="dropdown", label=label, ddWidth=150,
                      tooltip="The corner this window grows and shrinks toward. Nearest picks the screen corner closest to it.",
                      values={ nearest="Nearest", TOPLEFT="Top Left", TOPRIGHT="Top Right",
                               BOTTOMLEFT="Bottom Left", BOTTOMRIGHT="Bottom Right" },
                      order={ "nearest", "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" },
                      disabled=function() return db.profile.bagAnchorCorner == false end,
                      disabledTooltip="Anchor to Corner",
                      get=function() return db.profile[key] or "nearest" end,
                      set=function(v)
                          db.profile[key] = v ~= "nearest" and v or nil
                          BagsNS.WindowCornerChanged()
                      end }
                end
                EllesmereUI.BuildInlineCog(slotRgn["Window Scale"], {
                    title = "Window Options",
                    rows = {
                        { type="toggle", label="Anchor to Corner",
                          tooltip="Windows grow and shrink toward a screen corner: their nearest, or the one set below.",
                          get=function() return db.profile.bagAnchorCorner ~= false end,
                          set=function(v)
                              db.profile.bagAnchorCorner = v and true or false
                              BagsNS.WindowCornerChanged()
                          end },
                        CornerRow("Bags Corner", "bagCornerPoint"),
                        CornerRow("Bank Corner", "bankCornerPoint"),
                    },
                })
            end

            -- Inline cog on Auto-Size to Fit: Shrink (follow the active tab down
            -- while open) and Max Height, the height cap as a share of the screen.
            -- Unset keeps the built-in 95% (and, outside WoW Forever and the
            -- Compact display, the normal-size floor); a set value wins over both.
            local autoSizeRgn = slotRgn["Auto-Size to Fit"]
            if autoSizeRgn then
                EllesmereUI.BuildInlineCog(autoSizeRgn, {
                    disabled = function() return db.profile.bagAutoSize ~= true end,
                    disabledTooltip = "Auto-Size to Fit",
                    title = "Auto-Size Options",
                    rows = {
                        { type="toggle", label="Shrink",
                          tooltip="Also shrinks the window when the active tab needs less room.",
                          get=function() return db.profile.bagAutoSizeShrink == true end,
                          set=function(v)
                              db.profile.bagAutoSizeShrink = v and true or nil
                              ResetAndRefreshBagLayout()
                          end },
                        { type="slider", label="Max Height (% of Screen)", min=30, max=95, step=5,
                          get=function() return db.profile.bagAutoSizeMaxPct or 95 end,
                          set=function(v)
                              -- the top of the range is the built-in cap: nothing saved
                              db.profile.bagAutoSizeMaxPct = v < 95 and v or nil
                              RelayoutSoon()  -- the slider fires every step while dragging
                          end },
                    },
                })
            end

            ---------------------------------------------------------------------------
            --  CATEGORIES
            ---------------------------------------------------------------------------
            _, h = W:SectionHeader(parent, "CATEGORIES", y); y = y - h

            -- Show Pinned Items | Show Recent Items (each with inline cog for OneBag)
            local pinRecRow
            pinRecRow, h = W:DualRow(parent, y,
                { type="toggle", text="Show Pinned Items",
                  getValue=function() return db.profile.bagShowPinnedItems ~= false end,
                  setValue=function(v)
                      db.profile.bagShowPinnedItems = v
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                      EllesmereUI:RefreshPage()
                  end },
                { type="toggle", text="Show Recent Items",
                  getValue=function() return db.profile.bagShowRecentItems ~= false end,
                  setValue=function(v)
                      db.profile.bagShowRecentItems = v
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                      EllesmereUI:RefreshPage()
                  end }
            ); y = y - h

            -- Inline cog for Show Pinned Items
            do
                EllesmereUI.BuildInlineCog(pinRecRow._leftRegion, {
                    chain = false,
                    disabled = function() return db.profile.bagShowPinnedItems == false end,
                    disabledTooltip = "Show Pinned Items",
                    title = "Pinned Items Options",
                    rows = {
                        { type="toggle", label="Show in OneBag/MultiBag",
                          get=function() return db.profile.bagPinnedInOneBag ~= false end,
                          set=function(v)
                              db.profile.bagPinnedInOneBag = v
                              if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          end },
                        { type="toggle", label="Hide Items in Their Categories",
                          tooltip="Pinned items also leave Recent Items.",
                          get=function() return db.profile.bagHidePinnedInCategories == true end,
                          set=function(v)
                              db.profile.bagHidePinnedInCategories = v
                              if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          end },
                        { type="toggle", label="Dim Items in OneBag/MultiBag",
                          disabled=function() return db.profile.bagPinnedInOneBag == false end,
                          disabledTooltip="Show in OneBag/MultiBag",
                          get=function() return db.profile.bagDimPinnedInOneBag == true end,
                          set=function(v)
                              db.profile.bagDimPinnedInOneBag = v
                              if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          end },
                        { type="toggle", label="Hide 'Hide' Button",
                          tooltip="Removes the Hide button from this section's header. Grid display only.",
                          get=function() return db.profile.bagHidePinnedHideLink == true end,
                          set=function(v)
                              db.profile.bagHidePinnedHideLink = v
                              if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          end },
                        -- Account-wide, on unless turned off: only the off state is stored.
                        { type="toggle", label="Pins per Character",
                          tooltip="Each character keeps its own pinned items.",
                          get=function() return not (EllesmereUIDB and EllesmereUIDB.bagPinsPerCharacter == false) end,
                          set=function(v)
                              if not EllesmereUIDB then return end
                              if v then
                                  EllesmereUIDB.bagPinsPerCharacter = nil
                              else
                                  EllesmereUIDB.bagPinsPerCharacter = false
                              end
                              if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          end },
                    },
                })
            end

            -- Inline cog for Show Recent Items: "Show in OneBag"
            do
                EllesmereUI.BuildInlineCog(pinRecRow._rightRegion, {
                    chain = false,
                    disabled = function() return db.profile.bagShowRecentItems == false end,
                    disabledTooltip = "Show Recent Items",
                    title = "Recent Items Options",
                    rows = {
                        { type="toggle", label="Show in OneBag/MultiBag",
                          get=function() return db.profile.bagRecentInOneBag == true end,
                          set=function(v)
                              db.profile.bagRecentInOneBag = v
                              if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          end },
                        { type="toggle", label="Hide 'Hide' Button",
                          tooltip="Removes the Hide button from this section's header. Grid display only.",
                          get=function() return db.profile.bagHideRecentHideLink == true end,
                          set=function(v)
                              db.profile.bagHideRecentHideLink = v
                              if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          end },
                        { type="toggle", label="Show Clear Button",
                          get=function() return db.profile.bagShowRecentClear == true end,
                          set=function(v)
                              db.profile.bagShowRecentClear = v
                              if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          end },
                        { type="toggle", label="New Items Only",
                          tooltip="Skips items you already carried, except gear, mail and trades.",
                          get=function() return db.profile.bagRecentNewOnly == true end,
                          set=function(v)
                              db.profile.bagRecentNewOnly = v
                              if v and _G.EUI_Bags and _G.EUI_Bags.SeedRecentCopies then _G.EUI_Bags.SeedRecentCopies() end
                              if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          end },
                        { type="toggle", label="Show Picked-Up Amount",
                          tooltip="Shows one entry per item with the amount picked up.",
                          get=function() return db.profile.bagRecentShowGained == true end,
                          set=function(v)
                              db.profile.bagRecentShowGained = v
                              -- Sums stop while off: drop them, so a later switch-on starts clean
                              if not v and _G.EUI_Bags and _G.EUI_Bags._recentGained then wipe(_G.EUI_Bags._recentGained) end
                              if v and _G.EUI_Bags and _G.EUI_Bags.SeedRecentCopies then _G.EUI_Bags.SeedRecentCopies() end
                              if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          end },
                    },
                })
            end

            -- Enabled Categories | Hide Categories with 0 Items
            local catRow
            catRow, h = W:DualRow(parent, y,
                { type="label", text="Enabled Categories" },
                { type="toggle", text="Hide Categories with 0 Items",
                  getValue=function() return db.profile.bagHideEmptyCategories ~= false end,
                  setValue=function(v)
                      db.profile.bagHideEmptyCategories = v
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                  end }
            ); y = y - h

            -- Enabled Categories dropdown (left side)
            if not EllesmereUI._prebuilding then
                -- Function, not a static table: re-evaluated on every menu open, so the
                -- list follows split-mode toggles and set changes without a page rebuild.
                local function BuildCatItems()
                    local catItems = {}
                    local mgr = _G.EUI_CategoryManager
                    if mgr then
                        -- The categories that can be turned off (the sidebar's Delete
                        -- turns off the same default ones)
                        for _, cat in ipairs(mgr:GetCategories()) do
                            if mgr:CanDisableCategory(cat) then
                                catItems[#catItems + 1] = { key = cat._defaultName, label = cat.name }
                            end
                        end
                    end
                    return catItems
                end

                if #BuildCatItems() > 0 then
                    local leftRgn = catRow._leftRegion
                    local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                        leftRgn, 210, leftRgn:GetFrameLevel() + 2,
                        BuildCatItems,
                        function(defName)
                            local dc = db.profile.bagDisabledCategories
                            return not (dc and dc[defName])
                        end,
                        function(defName, v)
                            if not db.profile.bagDisabledCategories then db.profile.bagDisabledCategories = {} end
                            if v then
                                db.profile.bagDisabledCategories[defName] = nil
                            else
                                db.profile.bagDisabledCategories[defName] = true
                            end
                            if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then
                                C_Timer.After(0.1, function()
                                    if _G.EUI_Bags:IsVisible() then _G.EUI_Bags:RefreshInventory() end
                                end)
                            end
                            EllesmereUI:RefreshPage()
                        end, nil, 10, true, nil, nil, { undo = true })
                    PP.Point(cbDD, "RIGHT", leftRgn, "RIGHT", -20, 0)
                    leftRgn._control = cbDD
                    leftRgn._lastInline = nil
                    EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
                end
            end

            -- Hide 'Add Category' Tab | Split Set Gear by Set (+ inline cog: set sections)
            local splitRow
            splitRow, h = W:DualRow(parent, y,
                { type="toggle", text="Hide 'Add Category' Tab",
                  getValue=function() return db.profile.bagHideAddCategory or false end,
                  setValue=function(v)
                      db.profile.bagHideAddCategory = v
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                  end },
                { type="toggle", text="Split Set Gear by Set",
                  tooltip="Gear in several sets goes to the first one.",
                  getValue=function() return db.profile.bagSplitSetGearBySet == true end,
                  setValue=function(v)
                      db.profile.bagSplitSetGearBySet = v
                      -- Re-resolves the selected view by stable key (indices shift)
                      if _G.EUI_Bags and _G.EUI_Bags.InvalidateSetCategories then
                          _G.EUI_Bags.InvalidateSetCategories()
                      elseif _G.EUI_CategoryManager then
                          _G.EUI_CategoryManager:OnEquipmentSetsChanged()
                      end
                      if _G.EUI_Bags and _G.EUI_Bags.UpdateSetEventRegistration then _G.EUI_Bags.UpdateSetEventRegistration() end
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                      EllesmereUI:RefreshPage()  -- the Set Sections cog follows it
                  end }
            ); y = y - h

            -- Inline cog on Split Set Gear by Set: each set as its own section, per window
            EllesmereUI.BuildInlineCog(splitRow._rightRegion, {
                chain = false,
                disabled = function() return db.profile.bagSplitSetGearBySet ~= true end,
                disabledTooltip = "Split Set Gear by Set",
                title = "Set Sections",
                rows = {
                    { type="toggle", label="Separate Sets in Bags",
                      get=function() return db.profile.bagSetSectionsSeparate == true end,
                      set=function(v)
                          db.profile.bagSetSectionsSeparate = v and true or false
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                      end },
                    -- On by default (today's bank); off nests the sets under Item Set Gear
                    { type="toggle", label=EllesmereUI.IS_FOREVER and "Separate Sets in Bank" or "Separate Sets in Bank & Warbank",
                      get=function() return db.profile.bankSetSectionsSeparate ~= false end,
                      set=function(v)
                          db.profile.bankSetSectionsSeparate = v and true or false
                          local bank = _G.EUI_BankFrame
                          if bank and bank.RefreshBank then bank:RefreshBank() end
                      end },
                },
            })

            -- Category Title Size (also on the Fonts page) | Hide Sidebar Icons When Collapsed
            _, h = W:DualRow(parent, y,
                { type="slider", text="Category Title Size", min=8, max=16, step=1,
                  getValue=function() return db.profile.bagCatTitleSize or 11 end,
                  setValue=function(v)
                      db.profile.bagCatTitleSize = v
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                  end },
                { type="toggle", text="Hide Sidebar Icons When Collapsed",
                  tooltip="Expand the collapsed sidebar from the Inventory title.",
                  getValue=function() return db.profile.bagHideSidebarIconsCollapsed == true end,
                  setValue=function(v)
                      db.profile.bagHideSidebarIconsCollapsed = v and true or false
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                  end }
            ); y = y - h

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
            local reagentBadgeRow
            reagentBadgeRow, h = W:DualRow(parent, y,
                { type="toggle", text="Categorize Reagent Bag Items",
                  tooltip="Files reagent bag items under their normal categories.",
                  getValue=function() return db.profile.bagCategorizeReagents == true end,
                  setValue=function(v)
                      db.profile.bagCategorizeReagents = v
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                  end },
                { type="dropdown", text="Reagent Bag Icon",
                  tooltip="Also keeps reagent bag stacks from merging in Merge Duplicate Items.",
                  values=reagentBadgeValues, order=reagentBadgeOrder,
                  getValue=function()
                      local v = db.profile.bagReagentBadge
                      return reagentBadgeValues[v] and v or "none"
                  end,
                  setValue=function(v)
                      db.profile.bagReagentBadge = v
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                      EllesmereUI:RefreshPage()  -- the cog's disabled state
                  end }
            ); y = y - h

            -- Inline cog on Reagent Bag Icon: the size of the badge
            EllesmereUI.BuildInlineCog(reagentBadgeRow._rightRegion, {
                disabled = function()
                    local v = db.profile.bagReagentBadge
                    return not (v and badges.styles[v])
                end,
                disabledTooltip = "Reagent Bag Icon",
                title = "Reagent Bag Icon Options",
                rows = {
                    { type="slider", label="Size", min=8, max=24, step=1,
                      get=function() return db.profile.bagReagentBadgeSize or 12 end,
                      set=function(v)
                          db.profile.bagReagentBadgeSize = v
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                      end },
                },
            })

            if not bagList then
                ---------------------------------------------------------------------------
                --  DISPLAY (GRID / COMPACT)
                ---------------------------------------------------------------------------
                _, h = W:SectionHeader(parent, "DISPLAY (GRID / COMPACT)", y); y = y - h

                -- Show Item Level: Never / Default Colors / Custom Colored (+ the Gear
                -- Track Rank cog and an inline swatch left of it, live only under
                -- Custom Colored) | Item Level Text Size. A view over the saved keys:
                -- showItemlevelInBags (false = Never) and itemlevelUseCustomColor
                -- (Custom Colored); viewing the page writes nothing.
                local function IlvlMode()
                    if db.profile.showItemlevelInBags == false then return "never" end
                    return db.profile.itemlevelUseCustomColor and "custom" or "default"
                end
                local ilvlRow
                ilvlRow, h = W:DualRow(parent, y,
                    { type="dropdown", text="Show Item Level",
                      values={ never = "Never", default = "Default Colors", custom = "Custom Colored" },
                      order={ "never", "default", "custom" },
                      getValue=IlvlMode,
                      setValue=function(v)
                          local p = db.profile
                          p.showItemlevelInBags = v ~= "never"
                          if v ~= "never" then p.itemlevelUseCustomColor = v == "custom" end
                          -- The first Custom Colored pick starts from white.
                          if v == "custom" and not p.itemlevelCustomColor then
                              p.itemlevelCustomColor = { r = 1, g = 1, b = 1 }
                          end
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          EllesmereUI:RefreshPage()  -- the swatch's and the cog's disabled states
                      end },
                    { type="slider", text="Item Level Text Size", min=8, max=16, step=1,
                      getValue=function() return db.profile.itemlevelFontSize or 12 end,
                      setValue=function(v)
                          db.profile.itemlevelFontSize = v
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshTextSizes then _G.EUI_Bags:RefreshTextSizes() end
                          local bank = _G.EUI_BankFrame
                          if bank and bank.RefreshTextSizes then bank:RefreshTextSizes() end
                      end }
                ); y = y - h

                -- Show Item Level's inlines: the cog nearest the control (Show Gear
                -- Track Rank, live while item levels show: the rank only renders
                -- beside them), then the Custom Colored swatch left of it.
                do
                    local rgn = ilvlRow._leftRegion
                    EllesmereUI.BuildInlineCog(rgn, {
                        disabled = function() return db.profile.showItemlevelInBags == false end,
                        disabledTooltip = "Show Item Level",
                        title = "Item Level Options",
                        rows = {
                            { type="toggle", label="Show Gear Track Rank",
                              get=function() return db.profile.bagShowTrackRank or false end,
                              set=function(v)
                                  db.profile.bagShowTrackRank = v
                                  if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                              end },
                        },
                    })

                    if not EllesmereUI._prebuilding then
                        local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(rgn, rgn:GetFrameLevel() + 5,
                            function()
                                local c = db.profile.itemlevelCustomColor
                                if c then return c.r, c.g, c.b, 1 end
                                return 1, 1, 1, 1
                            end,
                            function(r, g, b)
                                db.profile.itemlevelCustomColor = { r = r, g = g, b = b }
                                if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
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
                    end
                end

                -- Show BoE / Warbound Text (+ inline cog: Text Size) | Item Count Text Size
                local bindRow
                bindRow, h = W:DualRow(parent, y,
                    { type="toggle", text="Show BoE / Warbound Text",
                      getValue=function() return db.profile.bagDisplayBindType end,
                      setValue=function(v)
                          db.profile.bagDisplayBindType = v
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          local bank = _G.EUI_BankFrame
                          if bank and bank.RefreshBank then bank:RefreshBank() end
                          EllesmereUI:RefreshPage()  -- refresh the cog's disabled state
                      end },
                    { type="slider", text="Item Count Text Size", min=8, max=16, step=1,
                      tooltip="Also applies to keystone levels and dungeon abbreviations.",
                      getValue=function() return db.profile.bagCountFontSize or 11 end,
                      setValue=function(v)
                          db.profile.bagCountFontSize = v
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshTextSizes then _G.EUI_Bags:RefreshTextSizes() end
                          local bank = _G.EUI_BankFrame
                          if bank and bank.RefreshTextSizes then bank:RefreshTextSizes() end
                      end }
                ); y = y - h

                -- Inline cog (RESIZE) on Show BoE / Warbound Text: text size
                -- Skipped during the hidden search pre-build: that pass swaps the
                -- widget factory for the frameless absorber, so DualRow returns a
                -- plain table and CreateFrame/SetPoint against its regions throw.
                -- Nothing is lost from the index -- cog popup rows are not search
                -- entries, and the host rows were already registered by DualRow.
                -- Same for every region-chrome block below.
                do
                    EllesmereUI.BuildInlineCog(bindRow._leftRegion, {
                        chain = false,
                        disabled = function() return not db.profile.bagDisplayBindType end,
                        disabledTooltip = "Show BoE / Warbound Text",
                        title = "BoE / Warbound Text Options",
                        rows = {
                            { type="slider", label="Text Size", min=8, max=16, step=1,
                              get=function() return db.profile.bagBindTypeFontSize or 11 end,
                              set=function(v)
                                  db.profile.bagBindTypeFontSize = v
                                  if _G.EUI_Bags and _G.EUI_Bags.RefreshTextSizes then _G.EUI_Bags:RefreshTextSizes() end
                                  local bank = _G.EUI_BankFrame
                                  if bank and bank.RefreshTextSizes then bank:RefreshTextSizes() end
                              end },
                        },
                    })
                end

                -- Show Set Name on Gear (+ inline cog: Text Size; the bags' and the
                -- bank's slot buttons) | Nest by Expansion
                do
                    local setNameRow
                    setNameRow, h = W:DualRow(parent, y,
                        { type="toggle", text="Show Set Name on Gear",
                          getValue=function() return db.profile.bagShowSetGearName == true end,
                          setValue=function(v)
                              db.profile.bagShowSetGearName = v
                              if _G.EUI_Bags and _G.EUI_Bags.UpdateSetEventRegistration then _G.EUI_Bags.UpdateSetEventRegistration() end
                              if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                              local bank = _G.EUI_BankFrame
                              if bank and bank.RefreshBank then bank:RefreshBank() end
                              EllesmereUI:RefreshPage()  -- refresh the cog's disabled state
                          end },
                        { type="toggle", text="Nest by Expansion",
                          tooltip="Only in the All Items bag view.",
                          getValue=function() return db.profile.bagNestByExpansion == true end,
                          setValue=function(v)
                              db.profile.bagNestByExpansion = v and true or false
                              if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          end }
                    ); y = y - h

                    -- Inline cog (RESIZE) on Show Set Name on Gear: text size
                    do
                        EllesmereUI.BuildInlineCog(setNameRow._leftRegion, {
                            chain = false,
                            disabled = function() return db.profile.bagShowSetGearName ~= true end,
                            disabledTooltip = "Show Set Name on Gear",
                            title = "Set Name Text Options",
                            rows = {
                                { type="slider", label="Text Size", min=7, max=14, step=1,
                                  get=function() return db.profile.bagSetNameFontSize or 9 end,
                                  set=function(v)
                                      db.profile.bagSetNameFontSize = v
                                      if _G.EUI_Bags and _G.EUI_Bags.RefreshTextSizes then _G.EUI_Bags:RefreshTextSizes() end
                                      local bank = _G.EUI_BankFrame
                                      if bank and bank.RefreshTextSizes then bank:RefreshTextSizes() end
                                  end },
                            },
                        })
                    end
                end
            end

            if bagList then
                ---------------------------------------------------------------------------
                --  DISPLAY (LIST)
                ---------------------------------------------------------------------------
                _, h = W:SectionHeader(parent, "DISPLAY (LIST)", y); y = y - h

                -- Left Gap | Right Gap | Row Height | Text Size | Round Icons |
                -- Section Gold Value | Split by Type | Hide Row Stripes, two per row.
                local listSlots = {
                    { type="slider", text="Left Gap", min=0, max=50, step=1,
                      getValue=function() return db.profile.bagListGapL or 15 end,
                      setValue=function(v)
                          db.profile.bagListGapL = v
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          local bank = _G.EUI_BankFrame
                          if bank and bank.RefreshBank then bank:RefreshBank() end
                      end },
                    { type="slider", text="Right Gap", min=0, max=50, step=1,
                      getValue=function() return db.profile.bagListGapR or 23 end,
                      setValue=function(v)
                          db.profile.bagListGapR = v
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          local bank = _G.EUI_BankFrame
                          if bank and bank.RefreshBank then bank:RefreshBank() end
                      end },
                    { type="slider", text="Row Height", min=16, max=32, step=1,
                      getValue=function() return db.profile.bagListRowHeight or 24 end,
                      setValue=function(v)
                          db.profile.bagListRowHeight = v
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          local bank = _G.EUI_BankFrame
                          if bank and bank.RefreshBank then bank:RefreshBank() end
                      end },
                    -- Also on the Fonts page (List Text Size)
                    { type="slider", text="Text Size", min=8, max=16, step=1,
                      getValue=function() return db.profile.bagListFontSize or 11 end,
                      setValue=function(v)
                          db.profile.bagListFontSize = v
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          local bank = _G.EUI_BankFrame
                          if bank and bank.RefreshBank then bank:RefreshBank() end
                      end },
                    { type="toggle", text="Round Icons",
                      getValue=function() return db.profile.bagListRoundIcons == true end,
                      setValue=function(v)
                          db.profile.bagListRoundIcons = v and true or false
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                          local bank = _G.EUI_BankFrame
                          if bank and bank.RefreshBank then bank:RefreshBank() end
                      end },
                }
                listSlots[#listSlots + 1] = { type="toggle", text="Section Gold Value",
                  tooltip="Shows the total vendor sell price of each section.",
                  getValue=function() return db.profile.bagListSectionValue == true end,
                  setValue=function(v)
                      db.profile.bagListSectionValue = v and true or false
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                  end }
                local splitSlot = #listSlots + 1
                listSlots[splitSlot] = { type="label", text="Split by Type",
                  tooltip="Groups checked kinds under sub-headers. Group Gear by Slot overrides it for gear." }
                listSlots[#listSlots + 1] = { type="toggle", text="Hide Row Stripes",
                  getValue=function() return db.profile.bagListHideStripes == true end,
                  setValue=function(v)
                      db.profile.bagListHideStripes = v and true or false
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                      local bank = _G.EUI_BankFrame
                      if bank and bank.RefreshBank then bank:RefreshBank() end
                  end }
                local splitRow, splitLeft
                for i = 1, #listSlots, 2 do
                    local row
                    row, h = W:DualRow(parent, y, listSlots[i], listSlots[i + 1] or EllesmereUI.BlankRowCfg()); y = y - h
                    if splitSlot == i or splitSlot == i + 1 then splitRow, splitLeft = row, splitSlot == i end
                end

                -- Split by Type checkbox dropdown: a view over the three split toggles
                if splitRow and not EllesmereUI._prebuilding then
                    local splitRgn = splitLeft and splitRow._leftRegion or splitRow._rightRegion
                    local SPLIT_TYPES = {
                        { key = "bagListSplitArmor",       label = "Armor" },
                        { key = "bagListSplitWeapons",     label = "Weapons" },
                        { key = "bagListSplitProfessions", label = "Professions" },
                    }
                    local splitDD, splitDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                        splitRgn, 210, splitRgn:GetFrameLevel() + 2, SPLIT_TYPES,
                        function(key) return db.profile[key] == true end,
                        function(key, v)
                            db.profile[key] = v and true or false
                            if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                        end, nil, 10, nil, nil, nil, { undo = true })
                    PP.Point(splitDD, "RIGHT", splitRgn, "RIGHT", -20, 0)
                    splitRgn._control = splitDD
                    splitRgn._lastInline = nil
                    EllesmereUI.RegisterWidgetRefresh(splitDDRefresh)
                end
            end

            ---------------------------------------------------------------------------
            --  EXTRAS (every display)
            ---------------------------------------------------------------------------
            _, h = W:SectionHeader(parent, "EXTRAS", y); y = y - h

            -- Merge Duplicate Items | Group Gear by Slot (+ inline cog: Compact Slot Groups)
            local gearRow
            gearRow, h = W:DualRow(parent, y,
                { type="toggle", text="Merge Duplicate Items",
                  tooltip="Shows copies of an item as one icon. Never merges gear or OneBag and MultiBag slots.",
                  getValue=function() return db.profile.bagMergeDuplicates ~= false end,
                  setValue=function(v)
                      db.profile.bagMergeDuplicates = v and true or false
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                  end },
                { type="toggle", text="Group Gear by Slot",
                  tooltip="Adds equip-slot sub-headers to The Armory, Weapons / Trinkets, Armor and Item Set Gear.",
                  disabled=function()
                      local dc = db.profile.bagDisabledCategories
                      return dc and dc["Armor"] == true
                  end,
                  disabledTooltip="Armor",
                  getValue=function() return db.profile.bagArmoryGroupBySlot == true end,
                  setValue=function(v)
                      db.profile.bagArmoryGroupBySlot = v and true or false
                      ResetAndRefreshBagLayout()
                      EllesmereUI:RefreshPage()
                  end }
            ); y = y - h

            -- Inline cog for Group Gear by Slot: Compact Slot Groups. Grid display
            -- only, so not built for any other Bag Style.
            if BagDisplayValue() == "grid" then
                local function SlotCogState()
                    local dc = db.profile.bagDisabledCategories
                    if dc and dc["Armor"] == true then return true, "Armor" end
                    if db.profile.bagArmoryGroupBySlot ~= true then
                        return true, "Group Gear by Slot"
                    end
                    return false
                end
                local gearRgn = gearRow._rightRegion
                EllesmereUI.BuildInlineCog(gearRgn, {
                    anchorTo = gearRgn._control,
                    disabled = function() return (SlotCogState()) end,
                    disabledTooltip = function() local _, why = SlotCogState(); return why end,
                    title = "Armory Slot Group Options",
                    rows = {
                        { type="toggle", label="Compact Slot Groups",
                          tooltip="Places smaller slot groups side by side.",
                          get=function() return db.profile.bagCompactArmorySlotGroups == true end,
                          set=function(v)
                              db.profile.bagCompactArmorySlotGroups = v and true or false
                              ResetAndRefreshBagLayout()
                          end },
                    },
                })
            end

            -- Junk Item Visuals | Quality Item Border
            local junkRow
            junkRow, h = W:DualRow(parent, y,
                { type="label", text="Junk Item Visuals" },
                { type="toggle", text="Quality Item Border",
                  tooltip="Not shown on round list icons.",
                  getValue=function() return db.profile.bagQualityBorder ~= false end,
                  setValue=function(v)
                      db.profile.bagQualityBorder = v and true or false
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                      if _G.EUI_BagsReagent and _G.EUI_BagsReagent.RefreshInventory then _G.EUI_BagsReagent:RefreshInventory() end
                      if _G.EUI_BagsWindow and _G.EUI_BagsWindow.RefreshBags then _G.EUI_BagsWindow:RefreshBags() end
                      local bank = _G.EUI_BankFrame
                      if bank and bank.RefreshBank then bank:RefreshBank() end
                  end }
            ); y = y - h

            -- Junk Item Visuals dropdown (left side). The coin badge is drawn
            -- only by the bag window's Grid and Compact displays, so the List
            -- display lists Desaturate alone.
            if not EllesmereUI._prebuilding then
                local JUNK_VISUALS = {
                    { key = "bagDesaturateJunkItems", label = "Desaturate" },
                }
                if not bagList then
                    JUNK_VISUALS[2] = { key = "bagShowJunkCoin", label = "Show Coin Icon" }
                end
                local junkRgn = junkRow._leftRegion
                local junkDD, junkDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                    junkRgn, 210, junkRgn:GetFrameLevel() + 2, JUNK_VISUALS,
                    function(key) return db.profile[key] == true end,
                    function(key, v)
                        db.profile[key] = v and true or false
                        if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                        local bank = _G.EUI_BankFrame
                        if bank and bank.RefreshBank then bank:RefreshBank() end
                    end, nil, 10, nil, nil, nil, { undo = true })
                PP.Point(junkDD, "RIGHT", junkRgn, "RIGHT", -20, 0)
                junkRgn._control = junkDD
                junkRgn._lastInline = nil
                EllesmereUI.RegisterWidgetRefresh(junkDDRefresh)
            end

            -- Top Bar Icons (+ inline cog: Sort to Bottom) | Gold Tracking and History (+ inline cog: Show Coins)
            local iconsRow
            iconsRow, h = W:DualRow(parent, y,
                { type="label", text="Top Bar Icons",
                  tooltip="The Junk Icon is the Junk Marker." },
                { type="toggle", text="Gold Tracking and History",
                  tooltip="Shows gold from all your characters on hover.",
                  getValue=function() return EllesmereUI.GetGoldLedger().IsTracking() end,
                  setValue=function(v)
                      EllesmereUI.GetGoldLedger().SetTracking(v)
                      EllesmereUI:RefreshPage()  -- the Gold Tracking Options cog follows it
                  end }
            ); y = y - h

            -- Top Bar Icons dropdown (left side), its Sort Options cog to the left
            do
                local leftRgn = iconsRow._leftRegion
                if not EllesmereUI._prebuilding then
                    local TOP_BAR_ICONS = {
                        { key = "bagShowBagsIcon", label = "Bags" },
                        { key = "bagShowJunkIcon", label = "Junk" },
                        { key = "bagShowQuickIcon", label = "Quick Actions" },
                        { key = "bagShowSortIcon", label = "Sort" },
                    }
                    -- Protected Items (EllesmereUIBags_Protect.lua)
                    table.insert(TOP_BAR_ICONS, 3, { key = "bagShowProtectIcon", label = "Protect" })
                    if EllesmereUI.IS_FOREVER then
                        TOP_BAR_ICONS[#TOP_BAR_ICONS + 1] = { key = "bagShowKeyringIcon", label = "Keyring" }
                    end
                    local iconsDD, iconsDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                        leftRgn, 210, leftRgn:GetFrameLevel() + 2, TOP_BAR_ICONS,
                        function(key) return db.profile[key] ~= false end,
                        function(key, v)
                            db.profile[key] = v and true or false
                            local bags = _G.EUI_Bags
                            if bags and bags.SyncHeaderIcons then
                                if key == "bagShowJunkIcon" or key == "bagShowProtectIcon" then
                                    -- The Junk category exists only while the Junk Marker is
                                    -- on, and a protected grey leaves it only while Protected
                                    -- Items is on: rebuild the categories and re-resolve the
                                    -- selected view by stable key
                                    bags.InvalidateSetCategories()
                                    bags:SyncHeaderIcons()
                                    bags:RefreshInventory()
                                    -- An open bank greys (or stops greying) its junk too
                                    local bank = _G.EUI_BankFrame
                                    if bank then bank:RefreshBank() end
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

                EllesmereUI.BuildInlineCog(leftRgn, {
                    disabled = function() return db.profile.bagShowSortIcon == false end,
                    disabledTooltip = "Sort Icon",
                    title = "Sort Options",
                    rows = {
                        { type="toggle", label="Sort to Bottom",
                          tooltip="Packs items into the last slots, leaving empty ones on top. Not for category views.",
                          get=function() return db.profile.bagSortToBottom == true end,
                          set=function(v)
                              v = v and true or false
                              local p = db.profile
                              if v == (p.bagSortToBottom == true) then return end
                              -- MultiBag and the bank sort through Blizzard, whose
                              -- fill direction is a real game setting shared with
                              -- their Clean Up button. Stash the player's own value
                              -- on the way in so switching back off restores it
                              -- instead of leaving ours behind.
                              if C_Container.SetSortBagsRightToLeft and C_Container.GetSortBagsRightToLeft then
                                  if v then
                                      p.bagSortBlizzRTLWas = C_Container.GetSortBagsRightToLeft() and true or false
                                      C_Container.SetSortBagsRightToLeft(false)
                                  elseif p.bagSortBlizzRTLWas ~= nil then
                                      C_Container.SetSortBagsRightToLeft(p.bagSortBlizzRTLWas)
                                      p.bagSortBlizzRTLWas = nil
                                  end
                              end
                              p.bagSortToBottom = v
                          end },
                    },
                })

                -- Gold Tracking and History's cog: Show Coins, the coins of the gold summary
                local goldRows = {
                    { type="dropdown", label="Show Coins", ddWidth=190,
                      values={ gold="Only Gold", silver="Gold and Silver", copper="Gold, Silver and Copper" },
                      order={ "gold", "silver", "copper" },
                      get=function() return db.profile.bagGoldCoins end,
                      set=function(v) db.profile.bagGoldCoins = v end },
                }
                if EllesmereUI.IS_FOREVER then
                    goldRows[#goldRows + 1] = { type="dropdown", label="Factions", ddWidth=190,
                        values={ faction="My Faction", all="All Factions" },
                        order={ "faction", "all" },
                        get=function() return EllesmereUI.GetGoldLedger().FactionMode() end,
                        set=function(v) EllesmereUI.GetGoldLedger().SetFactionMode(v) end }
                end
                EllesmereUI.BuildInlineCog(iconsRow._rightRegion, {
                    disabled = function() return not EllesmereUI.GetGoldLedger().IsTracking() end,
                    disabledTooltip = "Gold Tracking and History",
                    title = "Gold Tracking Options",
                    rows = goldRows,
                })
            end

            -- Enabled Currencies | Icon Zoom
            local currRow
            currRow, h = W:DualRow(parent, y,
                { type="label", text="Enabled Currencies" },
                { type="slider", text="Icon Zoom", min=0, max=0.20, step=0.01,
                  getValue=function() return db.profile.bagItemIconZoom or 0.08 end,
                  setValue=function(v)
                      db.profile.bagItemIconZoom = v
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshIconZoom then _G.EUI_Bags:RefreshIconZoom() end
                      local bank = _G.EUI_BankFrame
                      if bank and bank.RefreshIconZoom then bank:RefreshIconZoom() end
                  end }
            ); y = y - h

            -- Enabled Currencies dropdown (left side)
            if not EllesmereUI._prebuilding then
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
                do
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
                end

                if #currencyItems > 0 then
                    local leftRgn = currRow._leftRegion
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
                end
            end

            -- Stack Splitter
            _, h = W:DualRow(parent, y,
                { type="toggle", text="Stack Splitter",
                  tooltip="Replaces Blizzard's split popup in OneBag, MultiBag, the reagent bag, bank and guild bank.",
                  getValue=function() return db.profile.bagStackSplitter == true end,
                  setValue=function(v) db.profile.bagStackSplitter = v and true or false end },
                { type="toggle", text="Open Bags with Character Window",
                  getValue=function() return db.profile.bagOpenWithCharacter == true end,
                  setValue=function(v)
                      db.profile.bagOpenWithCharacter = v and true or false
                      BagsNS.ToggleBagsWithCharacterFrame()
                  end }
            ); y = y - h

            -- Auto Open Bags | Auto Close Bags: absent or true = selected
            local autoRow
            autoRow, h = W:DualRow(parent, y,
                { type="label", text="Auto Open Bags" },
                { type="label", text="Auto Close Bags" }
            ); y = y - h
            local function AutoWindowsDropdown(rgn, setting)
                local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                    rgn, 210, rgn:GetFrameLevel() + 2,
                    BagsNS.BAG_AUTO_WINDOWS,
                    function(key) return BagsNS.BagAutoWindowOn(setting, key) end,
                    function(key, v)
                        local t = db.profile[setting]
                        if not t then t = {}; db.profile[setting] = t end
                        if v then t[key] = nil else t[key] = false end
                    end, nil, nil, nil, nil, nil, { undo = true })
                PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
                rgn._control = cbDD
                rgn._lastInline = nil
                EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
            end
            AutoWindowsDropdown(autoRow._leftRegion, "bagAutoOpenWindows")
            AutoWindowsDropdown(autoRow._rightRegion, "bagAutoCloseWindows")

            -- Slot Count Format | Separate Reagent Slots (WoW Forever: Separate
            -- 5th Bag Slot Counter)
            local countRow
            countRow, h = W:DualRow(parent, y,
                { type="dropdown", text="Slot Count Format",
                  values={ used_total="Used / Total", free_total="Free / Total", free="Free" },
                  order={ "used_total", "free_total", "free" },
                  getValue=function()
                      local v = db.profile.bagSlotCountFormat
                      return (v == "free_total" or v == "free") and v or "used_total"
                  end,
                  setValue=function(v)
                      db.profile.bagSlotCountFormat = v
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                  end },
                EllesmereUI.IS_FOREVER and { type="toggle", text="Separate 5th Bag Slot Counter",
                  tooltip="Counts the fifth bag apart from your other bags.",
                  getValue=function() return db.profile.bagSeparateFifthSlot == true end,
                  setValue=function(v)
                      db.profile.bagSeparateFifthSlot = v
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                  end } or { type="toggle", text="Separate Reagent Slots",
                  getValue=function() return db.profile.bagSeparateReagentSlots == true end,
                  setValue=function(v)
                      db.profile.bagSeparateReagentSlots = v
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                  end }
            ); y = y - h
            -- Inline cog on Slot Count Format: the count in the footer instead
            -- of the header
            EllesmereUI.BuildInlineCog(countRow._leftRegion, {
                title = "Slot Count Options",
                rows = {
                    { type="toggle", label="Show in Footer",
                      tooltip="Moves the slot count to the bottom-left of the gold bar, including separate reagent or fifth bag counts.",
                      get=function() return db.profile.bagSlotCountInFooter == true end,
                      set=function(v)
                          db.profile.bagSlotCountInFooter = v and true or false
                          if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
                      end },
                },
            })

            _, h = W:Spacer(parent, y, 20); y = y - h
            return math.abs(y)
            end) -- end pcall
            if not ok then print("|cffff0000[Bags Options ERROR]|r " .. tostring(result)) end
            return ok and result or 0
        end,
        onReset = function()
            -- Wipe per-profile data and re-apply defaults
            local bdb = EllesmereUI._bagsDB
            local p = bdb and bdb.profile
            if p then
                for k in pairs(p) do p[k] = nil end
                if bdb._profileDefaults then
                    EllesmereUI.Lite.DeepMergeDefaults(p, bdb._profileDefaults)
                end
            end
            if _G.EUI_Bags and _G.EUI_Bags.ApplyWindowLayering then
                _G.EUI_Bags:ApplyWindowLayering()
            end
            -- Wipe per-character data from root DB
            if EllesmereUIDB then
                EllesmereUIDB.bagPinnedItems = nil
                EllesmereUI.ClearCharField("bagPinned")
                EllesmereUIDB.bagPinsPerCharacter = nil
                EllesmereUIDB.bagItemAssignments = nil
                EllesmereUIDB.bagJunkPrev = nil
                EllesmereUIDB.bagCategoriesPerCharacter = nil
                EllesmereUI.ClearCharField("bagItemAssign")
                -- Legacy gold stores: they stay on disk until a gold module loads and absorbs them.
                EllesmereUIDB.characterGold = nil
                EllesmereUIDB.dataBarsGold = nil
                EllesmereUIDB.warbandGold = nil
                EllesmereUI.ClearCharField("bagCurrency")
                -- syndicator compatibility (bagTooltipCounts: the old tooltip item counts)
                EllesmereUIDB.bagOfflineBank = nil
                EllesmereUIDB.bagTooltipCounts = nil
                -- auto deposit/withdraw
                EllesmereUIDB.bagAutoGold = nil
                EllesmereUIDB.bagAutoGoldAmount = nil
                EllesmereUIDB.bagAutoGoldChat = nil
            end
            local bagsNS = EllesmereUI._ModuleNS and EllesmereUI._ModuleNS["EllesmereUIBags"]
            local Offline = bagsNS and bagsNS.Offline
            -- the switch went off: take Syndicator's callbacks back too
            if Offline then Offline.Sync(); Offline.SyncButton() end
            if bagsNS and bagsNS.AutoGold then bagsNS.AutoGold.Sync() end
            EllesmereUI:InvalidatePageCache()
        end,
    })
end)
-- LoadOnDemand: this addon loads after PLAYER_LOGIN, so the event above will never fire; run the init now.
if IsLoggedIn() then initFrame:GetScript("OnEvent")(initFrame) end
