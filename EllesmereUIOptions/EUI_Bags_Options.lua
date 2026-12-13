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

local BagsNS = EllesmereUI._ModuleNS["EllesmereUIBags"]
local Sections = EllesmereUI._BagsSections

local function RefreshBank()
    local bank = _G.EUI_BankFrame
    if bank and bank.RefreshBank then bank:RefreshBank() end
end

local function BagsCtx()
    return {
        win = "bags",
        get = function(k) return db.profile[k] end,
        set = function(k, v) db.profile[k] = v end,
        refresh = function()
            if _G.EUI_Bags and _G.EUI_Bags.RefreshInventory then _G.EUI_Bags:RefreshInventory() end
        end,
        profile = function() return db.profile end,
    }
end

local bankProfile = setmetatable({}, {
    __index = function(_, k) return BagsNS.BankGet(k) end,
    __newindex = function(_, k, v) BagsNS.BankPageSet(k, v) end,
})
local function BankCtx()
    return {
        win = "bank",
        get = function(k) return BagsNS.BankGet(k) end,
        set = function(k, v) BagsNS.BankPageSet(k, v) end,
        refresh = RefreshBank,
        profile = function() return bankProfile end,
    }
end

local SECTION_LABEL, SECTION_OF_HEADER = {}, {}
for _, s in ipairs(BagsNS.SYNC_SECTIONS) do SECTION_LABEL[s.key] = s.label end
for key, name in pairs(Sections.HEADERS) do SECTION_OF_HEADER[name] = key end

local bankOverlays = {}

local function ApplyBankWindow(oldScale)
    if oldScale then BagsNS.RescaleBank(oldScale) else BagsNS.ReapplyBankSpot() end
    local bank = _G.EUI_BankFrame
    if bank then
        BagsNS.ApplyWindowBackground(bank._bg, bank._bgOverlay, bank._win)
        if bank.SyncHeaderIcons then bank:SyncHeaderIcons() end
    end
    BagsNS.WindowCornerChanged()
    RefreshBank()
end

local function SetBankSynced(section, on)
    local oldScale = BagsNS.BankScale()
    BagsNS.SetBankSynced(section, on)
    ApplyBankWindow(oldScale)
end

local function RebuildBagsPages()
    EllesmereUI:InvalidateModulePageCache("EllesmereUIBags")
    EllesmereUI:RefreshPage(true)
end

local function BankSearchExclude(sectionName)
    local key = SECTION_OF_HEADER[sectionName]
    return key ~= nil and BagsNS.IsBankSynced(key)
end

-- Overlays hide while a search runs (their sections are left out of it).
local function BankSearchOverlays(query)
    local searching = query and query ~= ""
    for key, ov in pairs(bankOverlays) do
        if not searching and BagsNS.IsBankSynced(key) then ov:Show() else ov:Hide() end
    end
end

local function SettleBankSearch(...)
    if EllesmereUI:GetActiveModule() == "EllesmereUIBags" and EllesmereUI:GetActivePage() == "Bank" then
        EllesmereUI._searchExcludeSection = BankSearchExclude
        EllesmereUI._onInlineSearch = BankSearchOverlays
        BankSearchOverlays("")
    else
        if EllesmereUI._searchExcludeSection == BankSearchExclude then EllesmereUI._searchExcludeSection = nil end
        if EllesmereUI._onInlineSearch == BankSearchOverlays then EllesmereUI._onInlineSearch = nil end
    end
    return ...
end

local function SyncOverlay(parent, section, topY, endY)
    if EllesmereUI._prebuilding then return end
    local CPAD = EllesmereUI.CONTENT_PAD or 10
    local ov = CreateFrame("Frame", nil, parent)
    ov._searchIgnore = true
    ov:SetPoint("TOPLEFT", parent, "TOPLEFT", CPAD, topY)
    ov:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -CPAD, topY)
    ov:SetHeight(math.abs(endY - topY))
    ov:SetFrameLevel(parent:GetFrameLevel() + 50)
    ov:EnableMouse(true)
    local bg = ov:CreateTexture(nil, "OVERLAY")
    bg:SetAllPoints()
    bg:SetColorTexture(17/255, 15/255, 12/255, 0.98)
    local label = ov:CreateFontString(nil, "OVERLAY")
    label:SetFont((EllesmereUI.GetFontPath("bags")) or "Fonts\\FRIZQT__.TTF", 13, "")
    label:SetPoint("CENTER", ov, "CENTER", 0, 0)
    label:SetTextColor(1, 1, 1, 0.56)
    label:SetText(EllesmereUI.L("Synced with Bags"))
    ov:SetScript("OnEnter", function()
        local eg = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.83, b = 0.62 }
        label:SetTextColor(eg.r, eg.g, eg.b, 1)
    end)
    ov:SetScript("OnLeave", function() label:SetTextColor(1, 1, 1, 0.56) end)
    ov:SetScript("OnMouseUp", function(_, button)
        if button ~= "LeftButton" then return end
        SetBankSynced(section, false)
        RebuildBagsPages()
    end)
    bankOverlays[section] = ov
    if not BagsNS.IsBankSynced(section) then ov:Hide() end
end

local function BuildBankPage(parent, yOffset)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local y = yOffset
    local h, _
    wipe(bankOverlays)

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
        line2:SetText(EllesmereUI.L("Sections checked in Use Bag Settings For follow the Bags page."))
        y = y - 50
    end

    -- Use Bag Settings For: one checkbox per section, checked = synced
    local syncRow
    syncRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Use Bag Settings For",
          values={ _placeholder = "..." }, order={ "_placeholder" },
          getValue=function() return "_placeholder" end,
          setValue=function() end },
        EllesmereUI.BlankRowCfg()
    ); y = y - h
    if not EllesmereUI._prebuilding then
        local rgn = syncRow._leftRegion
        if rgn._control then rgn._control:Hide() end
        local syncDD
        -- The menu stays open across clicks: the page rebuilds once it closes.
        local rebuildPending = false
        local function Apply(k, v)
            SetBankSynced(k, v)
            local ov = bankOverlays[k]
            if ov then
                if v then ov:Show() else ov:Hide() end
            end
        end
        local cbDD = EllesmereUI.BuildVisOptsCBDropdown(
            rgn, 210, rgn:GetFrameLevel() + 2, BagsNS.SYNC_SECTIONS,
            function(k) return BagsNS.IsBankSynced(k) end,
            function(k, v)
                if v and BagsNS.BankOverridesInSection(k) then
                    if syncDD and syncDD._ddMenu then syncDD._ddMenu:Hide() end
                    EllesmereUI:ShowConfirmPopup({
                        title = "Re-sync with Bags",
                        message = EllesmereUI.Lf("Re-sync %1$s? This discards your custom bank settings in it.",
                            EllesmereUI.L(SECTION_LABEL[k] or k)),
                        confirmText = "Re-sync",
                        cancelText = "Cancel",
                        -- the confirm drops the section's bank values: one undo step over the profile
                        undoOwnStep = true,
                        onConfirm = function()
                            local u = EllesmereUI._UndoInputBegin(nil, syncDD, nil, function()
                                ApplyBankWindow()
                                RebuildBagsPages()
                            end, "diff", nil, true)
                            Apply(k, true)
                            EllesmereUI._UndoInputEnd(u)
                            RebuildBagsPages()
                        end,
                    })
                    return
                end
                Apply(k, v)
                rebuildPending = true
            end, nil, nil, nil, nil,
            function()
                if not rebuildPending then return end
                rebuildPending = false
                RebuildBagsPages()
            end, { undo = true })
        PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
        rgn._control = cbDD
        rgn._lastInline = nil
        syncDD = cbDD
    end

    local ctx = BankCtx()
    for _, s in ipairs(BagsNS.SYNC_SECTIONS) do
        local startY = y
        local topY
        y, topY = Sections.Build(s.key, parent, y, ctx)
        if y ~= startY then SyncOverlay(parent, s.key, topY, y) end
    end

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
              return BagsNS.BankGet("bagDisplayMode") == "list"
                  or not (BagsNS.BankGet("bagNestByExpansion") or db.profile.bankGroupByCategory)
          end,
          disabledTooltip = function()
              if BagsNS.BankGet("bagDisplayMode") == "list" then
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

    _, h = W:SectionHeader(parent, "DEFAULT BANK VIEW", y); y = y - h

    _, h = W:DualRow(parent, y,
        { type="dropdown", text="Default Bank View",
          values = { all="All Items", one="OneBank", tabs="All Bank Tabs" },
          order  = { "all", "one", "tabs" },
          getValue=function() return BagsNS.BankDefaultViewGet() end,
          setValue=function(v)
              BagsNS.BankDefaultViewSet(v)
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

    -- Account-wide, so a shared profile never moves anyone's gold; no warband bank on WoW Forever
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
                local okB, resB = pcall(BuildBankPage, parent, yOffset)
                if not okB then print("|cffff0000[Bank Options ERROR]|r " .. tostring(resB)) end
                return okB and resB or 0
            end

            if pageName ~= "Bags" then return end

            local ok, result = pcall(function()
            local W = EllesmereUI.Widgets
            local y = yOffset
            local h, _
            local ctx = BagsCtx()
            for _, s in ipairs(BagsNS.SYNC_SECTIONS) do
                y = Sections.Build(s.key, parent, y, ctx)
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

    local origSelectPage = EllesmereUI.SelectPage
    EllesmereUI.SelectPage = function(self, pageName, ...)
        return SettleBankSearch(origSelectPage(self, pageName, ...))
    end
end)
-- LoadOnDemand: this addon loads after PLAYER_LOGIN, so the event above will never fire; run the init now.
if IsLoggedIn() then initFrame:GetScript("OnEvent")(initFrame) end
