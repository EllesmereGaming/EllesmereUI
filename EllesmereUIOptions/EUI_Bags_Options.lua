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

-- A page's centered info lines. Returns the height used.
local function InfoLabel(parent, y, ...)
    if EllesmereUI._prebuilding then return 0 end  -- not in the hidden pre-build
    local fontPath = (EllesmereUI.GetFontPath("bags")) or "Fonts\\FRIZQT__.TTF"
    local infoFrame = CreateFrame("Frame", nil, parent)
    local n = select("#", ...)
    infoFrame:SetSize(parent:GetWidth(), n * 17)
    infoFrame:SetPoint("TOP", parent, "TOP", 0, y - 10)
    infoFrame._isSpacer = true
    local above
    for i = 1, n do
        local line = infoFrame:CreateFontString(nil, "OVERLAY")
        line:SetFont(fontPath, 15, "")
        line:SetTextColor(1, 1, 1, 0.75)
        if above then line:SetPoint("TOP", above, "BOTTOM", 0, -2) else line:SetPoint("TOP", infoFrame, "TOP", 0, 0) end
        line:SetJustifyH("CENTER")
        line:SetText((select(i, ...)))
        above = line
    end
    return n * 17 + 16
end

-- A setting the bags and the bank share: both windows follow, at most once a frame
local function Repaint() EllesmereUI._ModuleNS["EllesmereUIBags"].RepaintShared() end

-- Makes row the Bags Customization row of both pages, which opens the customization panel
-- (the bag window's brush): it holds what is in the windows and how it is organized, the
-- pages how they look and behave. Search finds the panel's settings on this row by
-- words: their names there, and other names players may type for them
local panelGlow
local function PanelButton(row, section, words)
    if EllesmereUI._RegisterSearchEntry then
        local L, list = EllesmereUI.L, {}
        for _, s in ipairs(words) do
            list[#list + 1] = s
            local loc = L(s)
            if loc ~= s then list[#list + 1] = loc end
        end
        local label, labelLoc = row.text, L(row.text)
        EllesmereUI._RegisterSearchEntry(label, labelLoc ~= label and labelLoc or nil, table.concat(list, " "),
            EllesmereUI._buildingModule, EllesmereUI._buildingPage, section)
    end
    local ns = EllesmereUI._ModuleNS["EllesmereUIBags"]
    row.disabled = function()
        return not ns.OpenCustomization
            or (db.profile.enhancedBags == false and not EllesmereUI._IS_STANDALONE)
            or (ns.PadUIStandDown and ns.PadUIStandDown()) or false
    end
    row.disabledTooltip = "EllesmereUI's bags"
    -- the settings close and the panel flashes as a linked setting does, once it is out
    row.onClick = function()
        local panel = ns.OpenCustomization()
        if not panel then return end
        EllesmereUI:Hide()
        panelGlow = panelGlow or EllesmereUI.MakeSettingGlow({ color = EllesmereUI.ELLESMERE_GREEN })
        panelGlow(panel, ns.CustomizationSliding)
    end
    return row
end

-- WoW Forever's Gamepad style: the bags and bank stood down this session.
-- Returns the page's next y.
local function PadStyleNote(parent, y)
    local BagsNS = EllesmereUI._ModuleNS["EllesmereUIBags"]
    if not (BagsNS.PadUIStandDown and BagsNS.PadUIStandDown()) then return y end
    return EllesmereUI.BuildNoteRow(parent, y - 14,
        EllesmereUI.L("Bags and Bank are off under the Gamepad interface style.") .. "\n"
            .. EllesmereUI.L("Blizzard's own bags open instead, so the D-pad can navigate them."),
        { warn = true }) - 10
end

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

                y = PadStyleNote(parent, y)

                y = y - InfoLabel(parent, y,
                    EllesmereUI.L("The bank uses the categories and groups of your bags."),
                    EllesmereUI.L("Right-click a tab in the bank sidebar to rename it or set its deposit filters."),
                    EllesmereUI.L("Window scale, icon zoom and item level settings are shared with the Bags page."))

                _, h = W:SectionHeader(parent, "DISPLAY", y); y = y - h

                -- Bank Display | Bags Customization. Bank Display: a view over bankListView + bankCompactView (List wins when both are set)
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
                          -- Keep Layout While Taking Items Out is grayed in the List display
                          EllesmereUI:RefreshPage()
                          EllesmereUI:ShowConfirmPopup({
                              title       = "Reload Required",
                              message     = "Bank display changed. A UI reload is needed to apply.",
                              confirmText = "Reload Now",
                              cancelText  = "Later",
                              reload      = true,
                          })
                      end },
                    PanelButton({ type="labeledButton", text="Bags Customization", buttonText="Open", width=90 }, "DISPLAY", { "Customization", "Categories", "Group By", "Bank Views",
                        EllesmereUI.IS_FOREVER and "Separate Sets in Bank" or "Separate Sets in Bank & Warbank",
                        "Group by Category", "Nest by Expansion", "Category Sidebar", "Hide Empty Slots When Grouped",
                        "Fill Rows With Empty Slots" })
                ); y = y - h

                -- The bank lays out like the bags (EllesmereUIBags_BankWindow.lua),
                -- by their categories, groups and grouping settings; it keeps its own
                -- Keep Layout and the tab rows in its sidebar
                _, h = W:SectionHeader(parent, "LAYOUT", y); y = y - h
                _, h = W:DualRow(parent, y,
                    { type="toggle", text="Keep Layout While Taking Items Out",
                      tooltip="Freed slots stay empty until you close the bank, sort or change the view.",
                      disabled = function() return db.profile.bankListView == true end,
                      disabledTooltip = "This option requires the Grid or Compact bank display.",
                      getValue=function() return db.profile.bankHoldLayout == true end,
                      setValue=function(v)
                          db.profile.bankHoldLayout = v and true or false
                          RefreshBank()
                      end },
                    -- on only together with bankCategorySidebar, as the sidebar reads it (TabsShown)
                    { type="toggle", text="Hide Bank Tabs in Sidebar", undoDeep=true, undoAfter=RefreshBank,
                      tooltip="Tabs can only be renamed or filtered by right-clicking their sidebar entry.",
                      getValue=function() return db.profile.bankHideTabsInSidebar == true and db.profile.bankCategorySidebar == true end,
                      setValue=function(v)
                          db.profile.bankHideTabsInSidebar = v and true or false
                          if v then db.profile.bankCategorySidebar = true end
                          RefreshBank()
                      end }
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
                    -- The view the bags window's offline Bank shows, by the live bank's names;
                    -- unset, it follows the bags' Default Selected Bag (Offline.BankLayout reads both).
                    _, h = W:DualRow(parent, y,
                        { type="dropdown", text="Offline Bank View",
                          values = { all="All Items", onebag="OneBank", multibag="All Bank Tabs" },
                          order = { "all", "onebag", "multibag" },
                          undoDeep = true,  -- the setter also clears the bar's nested picks
                          disabled=function() return not Offline.Enabled() end,
                          disabledTooltip="Turn on Offline (Alt) Bags & Bank on the Bags page first.",
                          rawTooltip=true,
                          getValue=function() return Offline.BankLayout() end,
                          setValue=function(v)
                              db.profile.bagOfflineBankType = v
                              -- the bar's per-bank picks give way to the new default
                              db.profile.bagOfflineBankViews = nil
                              Offline.SyncButton()
                              EllesmereUI:RefreshPage()
                          end },
                        { type="toggle", text="Show Empty Slots",
                          tooltip="Show empty slots in their saved positions in OneBank and All Bank Tabs.",
                          disabled=function()
                              return not Offline.Enabled()
                                  or Offline.BankLayout("bank") == "all" and Offline.BankLayout("warband") == "all"
                          end,
                          disabledTooltip=function()
                              if not Offline.Enabled() then
                                  return "Turn on Offline (Alt) Bags & Bank on the Bags page first."
                              end
                              return "Pick OneBank or All Bank Tabs in Offline Bank View first."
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
                bags:ResetLayoutWidths()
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

            y = PadStyleNote(parent, y)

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
                                  EllesmereUI._PickerKeys(db.profile, nil, "bagBgColor")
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
                          EllesmereUI._PickerKeys(db.profile, nil, "bagBgColor")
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
                    EllesmereUI._PickerKeys(db.profile, nil, "bagSlotBgColor")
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

            if Offline then
                EllesmereUI.BuildInlineCog(slotRgn["Offline (Alt) Bags & Bank"], {
                    disabled = function() return not Offline.Enabled() end,
                    disabledTooltip = "Offline (Alt) Bags & Bank",
                    title = "Offline Bags & Bank Options",
                    rows = {
                        { type="toggle", label="Open Bank in Bank Window",
                          tooltip="Bank in the bags sidebar opens the saved bank in the bank window, beside the bags.",
                          get=function() return EllesmereUIDB ~= nil and EllesmereUIDB.bagOfflineBankWindow == true end,
                          set=function(v) Offline.Set("bagOfflineBankWindow", v) end },
                    },
                })
            end

            -- Inline cog on Auto-Size to Fit: Shrink (follow the active tab down
            -- while open), Fit Items Only (the category list sets no height) and
            -- Max Height, the height cap as a share of the screen.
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
                          tooltip="Also shrinks the window when the active tab needs less room, below its normal size, down to the category list's height.",
                          get=function() return db.profile.bagAutoSizeShrink == true end,
                          set=function(v)
                              db.profile.bagAutoSizeShrink = v and true or nil
                              ResetAndRefreshBagLayout()
                          end },
                        { type="toggle", label="Fit Items Only",
                          tooltip="The category list scrolls instead of making the window taller.",
                          get=function() return db.profile.bagAutoSizeItemsOnly == true end,
                          set=function(v)
                              db.profile.bagAutoSizeItemsOnly = v and true or nil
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

            -- Category Title Size (also on the Fonts page) | Hide Sidebar Icons When Collapsed.
            -- Which categories show, their order and options, Hide Empty and Hide 'Add
            -- Category' Tab: in the bags' customization panel
            _, h = W:DualRow(parent, y,
                { type="slider", text="Category Title Size", min=8, max=16, step=1,
                  getValue=function() return db.profile.bagCatTitleSize or 11 end,
                  setValue=function(v)
                      db.profile.bagCatTitleSize = v
                      Repaint()
                  end },
                { type="toggle", text="Hide Sidebar Icons When Collapsed",
                  tooltip="Expand the collapsed sidebar from the Inventory title.",
                  getValue=function() return db.profile.bagHideSidebarIconsCollapsed == true end,
                  setValue=function(v)
                      db.profile.bagHideSidebarIconsCollapsed = v and true or false
                      Repaint()
                  end }
            ); y = y - h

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
                          Repaint()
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
                -- beside them; WoW Forever has no upgrade tracks, so no cog there),
                -- then the Custom Colored swatch left of it.
                do
                    local rgn = ilvlRow._leftRegion
                    if not EllesmereUI.IS_FOREVER then
                        EllesmereUI.BuildInlineCog(rgn, {
                            disabled = function() return db.profile.showItemlevelInBags == false end,
                            disabledTooltip = "Show Item Level",
                            title = "Item Level Options",
                            rows = {
                                { type="toggle", label="Show Gear Track Rank",
                                  get=function() return db.profile.bagShowTrackRank or false end,
                                  set=function(v)
                                      db.profile.bagShowTrackRank = v
                                      Repaint()
                                  end },
                            },
                        })
                    end

                    local itemlevelCustomColorGet = function()
                        local c = db.profile.itemlevelCustomColor
                        if c then return c.r, c.g, c.b, 1 end
                        return 1, 1, 1, 1
                    end
                    local itemlevelCustomColorSet = function(r, g, b)
                        EllesmereUI._PickerKeys(db.profile, nil, "itemlevelCustomColor")
                        db.profile.itemlevelCustomColor = { r = r, g = g, b = b }
                        Repaint()
                    end
                    EllesmereUI.PrebuildSwatchCapture(rgn, itemlevelCustomColorGet, itemlevelCustomColorSet)
                    if not EllesmereUI._prebuilding then
                        local swatch, updateSwatch = EllesmereUI.BuildColorSwatch(rgn, rgn:GetFrameLevel() + 5,
                            itemlevelCustomColorGet,
                            itemlevelCustomColorSet, false, EllesmereUI.INLINE_SWATCH_SIZE)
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

                -- Show BoE / Warbound Text (+ inline cog: Text Size) | Item Count Text Size.
                -- WoW Forever has no warbound items
                local bindText = EllesmereUI.IS_FOREVER and "Show BoE Text" or "Show BoE / Warbound Text"
                local bindRow
                bindRow, h = W:DualRow(parent, y,
                    { type="toggle", text=bindText,
                      getValue=function() return db.profile.bagDisplayBindType end,
                      setValue=function(v)
                          db.profile.bagDisplayBindType = v
                          Repaint()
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
                        disabledTooltip = bindText,
                        title = EllesmereUI.IS_FOREVER and "BoE Text Options" or "BoE / Warbound Text Options",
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
                -- bank's slot buttons)
                do
                    local setNameRow
                    setNameRow, h = W:DualRow(parent, y,
                        { type="toggle", text="Show Set Name on Gear",
                          getValue=function() return db.profile.bagShowSetGearName == true end,
                          setValue=function(v)
                              db.profile.bagShowSetGearName = v
                              if _G.EUI_Bags and _G.EUI_Bags.UpdateSetEventRegistration then _G.EUI_Bags.UpdateSetEventRegistration() end
                              Repaint()
                              EllesmereUI:RefreshPage()  -- refresh the cog's disabled state
                          end },
                        -- the pin and add-to-category "+" cells; hidden ones keep their place
                        { type="dropdown", text="Show + Cells",
                          values={ always = "Always", shift = "While Holding Shift", drag = "Only While Dragging", never = "Never" },
                          order={ "always", "shift", "drag", "never" },
                          tooltip="The + cells pin an item or add it to a category.",
                          getValue=function() return db.profile.bagPlusCells or "always" end,
                          setValue=function(v)
                              db.profile.bagPlusCells = v ~= "always" and v or nil
                              local BagsNS = EllesmereUI._ModuleNS and EllesmereUI._ModuleNS["EllesmereUIBags"]
                              if BagsNS and BagsNS.SyncPlusCells then BagsNS.SyncPlusCells() end
                              EllesmereUI:RefreshPage()  -- the cog's disabled state
                          end }
                    ); y = y - h

                    -- Inline cog on Show + Cells: whether a hidden cell gives up its room. Only
                    -- the Grid's cells take one (Compact draws the + over a block's edge)
                    EllesmereUI.BuildInlineCog(setNameRow._rightRegion, {
                        disabled = function()
                            local mode = db.profile.bagPlusCells
                            return (mode ~= "shift" and mode ~= "drag") or not BagsNS.GridShown()
                        end,
                        disabledTooltip = function()
                            if not BagsNS.GridShown() then return "This option requires the Grid display in the bags or the bank" end
                            return "This option requires Show + Cells to be set to While Holding Shift or Only While Dragging"
                        end,
                        title = "+ Cell Options",
                        rows = {
                            { type="toggle", label="Close Up While Hidden",
                              tooltip="A hidden + cell takes no room, and the items move to make room when it shows (Shift, or an item picked up). Off, it stays as an empty slot, so nothing moves.",
                              get=function() return db.profile.bagPlusCellsCollapse == true end,
                              set=function(v)
                                  db.profile.bagPlusCellsCollapse = v and true or nil
                                  Repaint()
                              end },
                        },
                    })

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
                          Repaint()
                      end },
                    { type="slider", text="Right Gap", min=0, max=50, step=1,
                      getValue=function() return db.profile.bagListGapR or 23 end,
                      setValue=function(v)
                          db.profile.bagListGapR = v
                          Repaint()
                      end },
                    { type="slider", text="Row Height", min=16, max=32, step=1,
                      getValue=function() return db.profile.bagListRowHeight or 24 end,
                      setValue=function(v)
                          db.profile.bagListRowHeight = v
                          Repaint()
                      end },
                    -- Also on the Fonts page (List Text Size)
                    { type="slider", text="Text Size", min=8, max=16, step=1,
                      getValue=function() return db.profile.bagListFontSize or 11 end,
                      setValue=function(v)
                          db.profile.bagListFontSize = v
                          Repaint()
                      end },
                    { type="toggle", text="Round Icons",
                      getValue=function() return db.profile.bagListRoundIcons == true end,
                      setValue=function(v)
                          db.profile.bagListRoundIcons = v and true or false
                          Repaint()
                      end },
                }
                listSlots[#listSlots + 1] = { type="toggle", text="Section Gold Value",
                  tooltip="Shows the total vendor sell price of each section.",
                  getValue=function() return db.profile.bagListSectionValue == true end,
                  setValue=function(v)
                      db.profile.bagListSectionValue = v and true or false
                      Repaint()
                  end }
                local splitSlot = #listSlots + 1
                listSlots[splitSlot] = { type="label", text="Split by Type",
                  tooltip="Groups checked kinds under sub-headers. Group By Gear Slot overrides it for gear." }
                listSlots[#listSlots + 1] = { type="toggle", text="Hide Row Stripes",
                  getValue=function() return db.profile.bagListHideStripes == true end,
                  setValue=function(v)
                      db.profile.bagListHideStripes = v and true or false
                      Repaint()
                  end }
                local splitRow, splitLeft
                for i = 1, #listSlots, 2 do
                    local row
                    row, h = W:DualRow(parent, y, listSlots[i], listSlots[i + 1] or EllesmereUI.BlankRowCfg()); y = y - h
                    if splitSlot == i or splitSlot == i + 1 then splitRow, splitLeft = row, splitSlot == i end
                end

                -- Split by Type checkbox dropdown: a view over the three split toggles
                local SPLIT_TYPES = {
                    { key = "bagListSplitArmor",       label = "Armor" },
                    { key = "bagListSplitWeapons",     label = "Weapons" },
                    { key = "bagListSplitProfessions", label = "Professions" },
                }
                local function SplitOn(key) return db.profile[key] == true end
                if splitRow then
                    EllesmereUI.CompareCheckItems(splitLeft and splitRow._leftRegion or splitRow._rightRegion,
                        "Split by Type", SPLIT_TYPES, SplitOn)
                end
                if splitRow and not EllesmereUI._prebuilding then
                    local splitRgn = splitLeft and splitRow._leftRegion or splitRow._rightRegion
                    local splitDD, splitDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                        splitRgn, 210, splitRgn:GetFrameLevel() + 2, SPLIT_TYPES,
                        SplitOn,
                        function(key, v)
                            db.profile[key] = v and true or false
                            Repaint()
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

            -- Bags Customization | Merge Duplicate Items. The panel also holds Gold
            -- Tracking and History (Money), Slot Count Format, Show in Footer and Separate
            -- 5th Bag Slot Counter (Free Slots) and Group Gear by Slot (the All Items row)
            local panelWords = {
                -- the panel's sections and rows
                "Customization", "Top Bar Icons", "Junk Icon", "Protected Items", "Quick Actions Icon", "Lock Item Positions", "Sort to Bottom",
                "Categories", "Add Category", "Import Category", "Share...", "Turned Off Categories", "Hide Empty", "Hide 'Add Category' Tab",
                "Money", "Gold Tracking and History", "Show Coins", "Free Slots", "Slot Count Format", "Show in Footer", "Currencies", "Add Currency",
                -- its menus
                "Group By", "Expansion", "Gear Slot", "Headers", "Position", "Counts", "Icons", "Layout", "Compact Sub-Sections",
                "Fill Rows With Empty Slots", "Change Icon", "Duplicate", "Color", "Sort By", "Hide When Empty", "Show When Empty",
                "Hide on This Character", "Whitelist", "Blacklist", "Rules", "Must Match All", "Match Any Of", "Must Not Match",
                "Equipment Slot", "In an Equipment Set", "Not Collected Yet", "Vendor Price", "Priority",
                "Pinned Items", "Pins per Character", "Recent Items", "New Items Only", "Show Picked-Up Amount", "Show Clear Button", "Hide 'Hide' Button",
                "Split Set Gear by Set", "Separate Sets in Bags", "Categorize Reagent Bag Items",
                -- other names for them
                "Enabled Categories", "Hide Categories with 0 Items", "Enabled Currencies", "Show Pinned Items", "Show Recent Items",
                "Nest by Expansion", "Group by Expansion", "Group by Category", "Group Gear by Slot", "Compact Slot Groups",
                "Category Headers", "Header Counts", "Header Icons", "Protect",
            }
            -- the client's own: WoW Forever has the keyring and the fifth bag counter
            for _, s in ipairs(EllesmereUI.IS_FOREVER and { "Factions", "Separate 5th Bag Slot Counter", "Keyring" }
                or { "Separate Reagent Slots", "Bank Views", "Upgrade Track" }) do
                panelWords[#panelWords + 1] = s
            end
            _, h = W:DualRow(parent, y,
                PanelButton({ type="labeledButton", text="Bags Customization", buttonText="Open", width=90 }, "EXTRAS", panelWords),
                { type="toggle", text="Merge Duplicate Items",
                  tooltip="Shows copies of an item as one icon. Never merges gear or OneBag and MultiBag slots.",
                  getValue=function() return db.profile.bagMergeDuplicates ~= false end,
                  setValue=function(v)
                      db.profile.bagMergeDuplicates = v and true or false
                      Repaint()
                  end }
            ); y = y - h

            -- Reagent Bag Icon (+ inline cog: its size) | Junk Item Visuals
            local badges = BagsNS.BAG_REAGENT_BADGES
            local reagentBadgeValues, reagentBadgeOrder = { none = "None" }, badges.order
            for key, s in pairs(badges.styles) do reagentBadgeValues[key] = s.label end
            reagentBadgeValues._menuOpts = {
                iconAtlas = function(key)
                    local s = badges.styles[key]
                    return s and s.atlas
                end,
            }
            local badgeRow
            badgeRow, h = W:DualRow(parent, y,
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
                  end },
                { type="label", text="Junk Item Visuals" }
            ); y = y - h

            -- Inline cog on Reagent Bag Icon: the size of the badge
            EllesmereUI.BuildInlineCog(badgeRow._leftRegion, {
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

            -- Junk Item Visuals dropdown (right side). The coin badge is drawn
            -- only by the bag window's Grid and Compact displays, so the List
            -- display lists Desaturate alone.
            local JUNK_VISUALS = {
                { key = "bagDesaturateJunkItems", label = "Desaturate" },
            }
            if not bagList then
                JUNK_VISUALS[2] = { key = "bagShowJunkCoin", label = "Show Coin Icon" }
            end
            local function JunkOn(key) return db.profile[key] == true end
            EllesmereUI.CompareCheckItems(badgeRow._rightRegion, "Junk Item Visuals", JUNK_VISUALS, JunkOn)
            if not EllesmereUI._prebuilding then
                local junkRgn = badgeRow._rightRegion
                local junkDD, junkDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                    junkRgn, 210, junkRgn:GetFrameLevel() + 2, JUNK_VISUALS,
                    JunkOn,
                    function(key, v)
                        db.profile[key] = v and true or false
                        Repaint()
                    end, nil, 10, nil, nil, nil, { undo = true })
                PP.Point(junkDD, "RIGHT", junkRgn, "RIGHT", -20, 0)
                junkRgn._control = junkDD
                junkRgn._lastInline = nil
                EllesmereUI.RegisterWidgetRefresh(junkDDRefresh)
            end

            -- Quality Item Border | Icon Zoom
            _, h = W:DualRow(parent, y,
                { type="toggle", text="Quality Item Border",
                  tooltip="Not shown on round list icons.",
                  getValue=function() return db.profile.bagQualityBorder ~= false end,
                  setValue=function(v)
                      db.profile.bagQualityBorder = v and true or false
                      if _G.EUI_BagsWindow and _G.EUI_BagsWindow.RefreshBags then _G.EUI_BagsWindow:RefreshBags() end
                      Repaint()
                  end },
                { type="slider", text="Icon Zoom", min=0, max=0.20, step=0.01,
                  getValue=function() return db.profile.bagItemIconZoom or 0.08 end,
                  setValue=function(v)
                      db.profile.bagItemIconZoom = v
                      if _G.EUI_Bags and _G.EUI_Bags.RefreshIconZoom then _G.EUI_Bags:RefreshIconZoom() end
                      local bank = _G.EUI_BankFrame
                      if bank and bank.RefreshIconZoom then bank:RefreshIconZoom() end
                  end }
            ); y = y - h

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
            local function AutoWindowsDropdown(rgn, setting, label)
                local function On(key) return BagsNS.BagAutoWindowOn(setting, key) end
                -- Compare Profiles reads the boxes here; the dropdown lends its setter.
                EllesmereUI.CompareCheckItems(rgn, label, BagsNS.BAG_AUTO_WINDOWS, On)
                local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                    rgn, 210, rgn:GetFrameLevel() + 2,
                    BagsNS.BAG_AUTO_WINDOWS,
                    On,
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
            AutoWindowsDropdown(autoRow._leftRegion, "bagAutoOpenWindows", "Auto Open Bags")
            AutoWindowsDropdown(autoRow._rightRegion, "bagAutoCloseWindows", "Auto Close Bags")

            -- Hide Unusable Item Tint, in a standalone only: the suite's row for these
            -- per-character marks (EllesmereUI_KnownItems.lua) is on the Quality of
            -- Life page. A checkbox dropdown over the recorded characters, a header
            -- per realm, this one's first.
            if EllesmereUI._IS_STANDALONE then
                local tintRow
                tintRow, h = W:DualRow(parent, y,
                    { type="dropdown", text="Hide Unusable Item Tint",
                      tooltip="Characters whose bags and bank show no red tint on items they cannot use.",
                      values={ __placeholder="..." }, order={ "__placeholder" },
                      getValue=function() return "__placeholder" end, setValue=function() end },
                    EllesmereUI.BlankRowCfg()
                ); y = y - h
                if not EllesmereUI._prebuilding then
                    local function Characters()
                        local list = {}
                        for guid, c in pairs(EllesmereUI.Chars() or {}) do
                            if type(c) == "table" and type(c.name) == "string" then
                                list[#list + 1] = { guid = guid, name = c.name, class = c.class,
                                    realm = c.realm or c.realmKey or "" }
                            end
                        end
                        local own = EllesmereUI.RealmGroupName() or ""
                        table.sort(list, function(a, b)
                            if a.realm ~= b.realm then
                                if a.realm == own then return true end
                                if b.realm == own then return false end
                                return strcmputf8i(a.realm, b.realm) < 0
                            end
                            if a.name ~= b.name then return strcmputf8i(a.name, b.name) < 0 end
                            return a.guid < b.guid
                        end)
                        return list
                    end
                    local function Items()
                        local items, lastRealm = {}, nil
                        for _, e in ipairs(Characters()) do
                            if e.realm ~= lastRealm then
                                lastRealm = e.realm
                                items[#items + 1] = { isHeader = true, label = e.realm }
                            end
                            local c = EllesmereUI.GetClassColor(e.class)
                            items[#items + 1] = { key = e.guid, label = EllesmereUI.HexColor(c.r, c.g, c.b) .. e.name .. "|r" }
                        end
                        return items
                    end
                    local rgn = tintRow._leftRegion
                    if rgn._control then rgn._control:Hide() end
                    -- a long roster gets the search box
                    local dd, refresh = EllesmereUI.BuildVisOptsCBDropdown(rgn, 210, rgn:GetFrameLevel() + 2, Items,
                        EllesmereUI._IsUnusableTintHidden, EllesmereUI._SetUnusableTintHidden, nil, 10,
                        #Characters() > 12, nil, nil, { undo = true, countLabel = true })
                    PP.Point(dd, "RIGHT", rgn, "RIGHT", -20, 0)
                    rgn._control = dd
                    rgn._lastInline = nil
                    EllesmereUI.RegisterWidgetRefresh(refresh)
                end
            end

            ---------------------------------------------------------------------------
            --  CLASS TOOLS (WoW Forever): settable on any class, since a profile can
            --  be shared; each tool acts only on its own class (the tooltips name it)
            ---------------------------------------------------------------------------
            local Reag, Tools, Shards = BagsNS.Reagents, BagsNS.ClassTools, BagsNS.Shards
            if Reag and Tools and Shards then
                _, h = W:SectionHeader(parent, "CLASS TOOLS", y); y = y - h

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
                -- one keep amount per reagent of your class, named by the game. Reag.List()
                -- asks for names not loaded yet; the label is read when the popup is
                -- built at its first open, by when they have arrived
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
            end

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
            local bagsNS = EllesmereUI._ModuleNS and EllesmereUI._ModuleNS["EllesmereUIBags"]
            if p then
                EllesmereUI.BagCategoriesGone(p)
                for k in pairs(p) do p[k] = nil end
                if bdb._profileDefaults then
                    EllesmereUI.Lite.DeepMergeDefaults(p, bdb._profileDefaults)
                end
                -- The login seed's groups, order and hidden categories, written here: its
                -- marks are account-wide, and clearing them would seed other profiles too
                p.bagCategoryState, p.bagCategoryOrder = bagsNS.BagSeedCategories()
                p.bagDisabledCategories = { ["Housing"] = true, ["Quest Items"] = true }
            end
            if _G.EUI_Bags and _G.EUI_Bags.ApplyWindowLayering then
                _G.EUI_Bags:ApplyWindowLayering()
            end
            -- Wipe per-character data from root DB
            if EllesmereUIDB then
                EllesmereUIDB.bagPinnedItems = nil
                EllesmereUIDB.bagPinsSeeded = nil  -- the next open pins the default items again
                EllesmereUI.ClearCharField("bagPinned")
                EllesmereUIDB.bagPinsPerCharacter = nil
                EllesmereUIDB.bagItemAssignments = nil
                EllesmereUIDB.bagJunkPrev = nil
                EllesmereUIDB.bagCategoriesPerCharacter = nil
                EllesmereUI.ClearCharField("bagItemAssign")
                EllesmereUI.ClearCharField("bagCatHidden")  -- Hide on This Character
                local CMgr = _G.EUI_CategoryManager
                if CMgr and CMgr.FilingChanged then CMgr:FilingChanged() end
                -- Legacy gold stores: they stay on disk until a gold module loads and absorbs them.
                EllesmereUIDB.characterGold = nil
                EllesmereUIDB.dataBarsGold = nil
                EllesmereUIDB.warbandGold = nil
                EllesmereUI.ClearCharField("bagCurrency")
                -- syndicator compatibility (bagTooltipCounts: the old tooltip item counts)
                EllesmereUIDB.bagOfflineBank = nil
                EllesmereUIDB.bagOfflineBankWindow = nil
                EllesmereUIDB.bagTooltipCounts = nil
                -- auto deposit/withdraw
                EllesmereUIDB.bagAutoGold = nil
                EllesmereUIDB.bagAutoGoldAmount = nil
                EllesmereUIDB.bagAutoGoldChat = nil
            end
            -- Hide Unusable Item Tint is on this page in a standalone alone
            if EllesmereUI._IS_STANDALONE then EllesmereUI._ClearUnusableTintHidden() end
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
