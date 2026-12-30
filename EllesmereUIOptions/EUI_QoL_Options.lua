if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_QoL_Options.lua
--  Registers the Quality of Life sidebar addon with its two tabs:
--    * Quality of Life -- general QoL features (built by parent general options)
--    * Cursor          -- cursor skin (built by EUI_QoL_Cursor_Options.lua)
-------------------------------------------------------------------------------
-- Page names are DEEP-LINK IDENTIFIERS, not just tab labels: every
-- NavigateToElementSettings tuple (_ELEMENT_SETTINGS_MAP, What's New nav)
-- and every GetActivePage() comparison carries them as strings and fails
-- SILENTLY on a mismatch. Renaming one means updating every consumer.
if not EllesmereUI._ModuleNS["EllesmereUIQoL"] then return end  -- module disabled: no options page

-- Page reuse: frames this file builds go through the options frame pool
-- (EllesmereUI_FramePool.lua), which hands a kept page its previous build's
-- frames back reset to new; on any other parent it is the plain CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

local PAGE_QOL      = "QoL"
local PAGE_CURSOR   = "Cursor"
local PAGE_UPGCALC  = "Upgrader"
local PAGE_SHIFTER  = "Shifter"
local PAGE_MOVEMENT = "MoveAlert"
local PAGE_RAIDTOOLS = "Raid Tools"
local PAGE_LOOT     = "Loot"

-- The Low Durability Warning preview (its eye, the Y-Offset slider) ends when
-- the window closes; onModuleLeave below ends it on a module switch.
EllesmereUI:RegisterOnHide(EllesmereUI._durWarnHidePreview)

-------------------------------------------------------------------------------
--  Hide Item Transforms picker popup
--  Item checklist styled after the spec-assign popup: dimmed backdrop, one
--  column per category, Check/Uncheck All links and a green Apply button.
--  Edits are staged and only written on Apply; clicking outside or pressing
--  Escape discards them. Item data comes from EllesmereUI.HideTransformsData
--  (owned by the runtime in EllesmereUIQoL.lua).
-------------------------------------------------------------------------------
local transformsPopup
local transformsStaged = {}

-- rgn: the row slot whose cog opened the popup; Apply's undo step sits on it.
local function ShowTransformsPopup(rgn)
    local data = EllesmereUI.HideTransformsData
    if not data then return end

    if not transformsPopup then
        local FONT = EllesmereUI._font or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
        local EG = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }
        local PP = EllesmereUI.PanelPP
        local COL_W, COL_GAP = 190, 12
        local CONTENT_LEFT, CONTENT_RIGHT, CONTENT_TOP = 41, 36, 118
        local HDR_H, ROW_H = 30, 26
        local numCols = #data.order

        -- Group items per category; the tallest column drives the popup height.
        local catItems = {}
        for _, item in ipairs(data.items) do
            catItems[item.cat] = catItems[item.cat] or {}
            catItems[item.cat][#catItems[item.cat] + 1] = item
        end
        local maxRows = 0
        for _, cat in ipairs(data.order) do
            local n = catItems[cat] and #catItems[cat] or 0
            if n > maxRows then maxRows = n end
        end

        local POPUP_W = CONTENT_LEFT + CONTENT_RIGHT + numCols * COL_W + (numCols - 1) * COL_GAP
        local POPUP_H = CONTENT_TOP + HDR_H + 4 + maxRows * ROW_H + 24 + 39 + 38
        local ppScale = EllesmereUI.GetPopupScale() or 1

        local dimmer = CreateFrame("Frame", nil, UIParent)
        dimmer:SetFrameStrata("FULLSCREEN_DIALOG")
        dimmer:SetAllPoints(UIParent)
        dimmer:EnableMouse(true)
        dimmer:EnableMouseWheel(true)
        dimmer:SetScript("OnMouseWheel", function() end)
        dimmer:Hide()
        dimmer:SetScale(ppScale)
        local dimTex = dimmer:CreateTexture(nil, "BACKGROUND")
        dimTex:SetAllPoints()
        dimTex:SetColorTexture(0, 0, 0, 0.25)

        local popup = CreateFrame("Frame", nil, dimmer)
        popup:SetScale(EllesmereUI.PopupBump(1))
        popup:SetFrameStrata("FULLSCREEN_DIALOG")
        popup:SetFrameLevel(dimmer:GetFrameLevel() + 10)
        popup:SetSize(POPUP_W, POPUP_H)
        popup:SetPoint("CENTER", EllesmereUI._mainFrame or UIParent, "CENTER", 0, 0)
        popup:EnableMouse(true)
        local pf = EllesmereUI._popupFrames
        if pf then pf[#pf + 1] = { popup = popup, dimmer = dimmer } end

        local bg = popup:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.077, 0.068, 0.058, 1)
        EllesmereUI.MakeRoundedBorder(popup, 1, 1, 1, 0.15, bg)

        local title = popup:CreateFontString(nil, "OVERLAY")
        title:SetFont(FONT, 22, "")
        title:SetTextColor(1, 1, 1, 1)
        title:SetPoint("TOP", popup, "TOP", 0, -32)
        title:SetText(EllesmereUI.L("Hide Item Transforms"))

        local sub = popup:CreateFontString(nil, "OVERLAY")
        sub:SetFont(FONT, 14, "")
        sub:SetTextColor(1, 1, 1, 0.45)
        sub:SetPoint("TOP", title, "BOTTOM", 0, -8)
        sub:SetText(EllesmereUI.L("Checked transforms are removed automatically when applied to you."))

        local rows = {}
        local function RefreshRows()
            for _, row in ipairs(rows) do
                if transformsStaged[row._key] then
                    row._check:Show()
                    row._boxBorder:SetColor(EG.r, EG.g, EG.b, 0.8)
                else
                    row._check:Hide()
                    row._boxBorder:SetColor(0.4, 0.4, 0.4, 0.6)
                end
            end
        end
        popup._refreshRows = RefreshRows

        -- Check All / Uncheck All links
        local function SetAll(v)
            for _, item in ipairs(data.items) do transformsStaged[item.key] = v end
            RefreshRows()
        end
        local checkAllBtn = CreateFrame("Button", nil, popup)
        checkAllBtn:SetFrameLevel(popup:GetFrameLevel() + 2)
        local checkAllLbl = checkAllBtn:CreateFontString(nil, "OVERLAY")
        checkAllLbl:SetFont(FONT, 14, "")
        checkAllLbl:SetText(EllesmereUI.L("Check All"))
        checkAllLbl:SetTextColor(1, 1, 1, 0.45)
        checkAllLbl:SetPoint("CENTER")
        checkAllBtn:SetSize(checkAllLbl:GetStringWidth() + 4, 20)
        checkAllBtn:SetPoint("TOPLEFT", popup, "TOPLEFT", CONTENT_LEFT, -(CONTENT_TOP - 22))
        checkAllBtn:SetScript("OnEnter", function() checkAllLbl:SetTextColor(1, 1, 1, 0.80) end)
        checkAllBtn:SetScript("OnLeave", function() checkAllLbl:SetTextColor(1, 1, 1, 0.45) end)
        checkAllBtn:SetScript("OnClick", function() SetAll(true) end)

        local linkDivider = popup:CreateTexture(nil, "OVERLAY", nil, 7)
        linkDivider:SetColorTexture(1, 1, 1, 0.18)
        if linkDivider.SetSnapToPixelGrid then linkDivider:SetSnapToPixelGrid(false); linkDivider:SetTexelSnappingBias(0) end
        linkDivider:SetPoint("LEFT", checkAllBtn, "RIGHT", 10, 0)
        linkDivider:SetWidth(1)
        linkDivider:SetHeight(12)

        local uncheckAllBtn = CreateFrame("Button", nil, popup)
        uncheckAllBtn:SetFrameLevel(popup:GetFrameLevel() + 2)
        local uncheckAllLbl = uncheckAllBtn:CreateFontString(nil, "OVERLAY")
        uncheckAllLbl:SetFont(FONT, 14, "")
        uncheckAllLbl:SetText(EllesmereUI.L("Uncheck All"))
        uncheckAllLbl:SetTextColor(1, 1, 1, 0.45)
        uncheckAllLbl:SetPoint("CENTER")
        uncheckAllBtn:SetSize(uncheckAllLbl:GetStringWidth() + 4, 20)
        uncheckAllBtn:SetPoint("LEFT", checkAllBtn, "RIGHT", 20, 0)
        uncheckAllBtn:SetScript("OnEnter", function() uncheckAllLbl:SetTextColor(1, 1, 1, 0.80) end)
        uncheckAllBtn:SetScript("OnLeave", function() uncheckAllLbl:SetTextColor(1, 1, 1, 0.45) end)
        uncheckAllBtn:SetScript("OnClick", function() SetAll(false) end)

        -- Category columns
        for colIdx, cat in ipairs(data.order) do
            local colX = CONTENT_LEFT + (colIdx - 1) * (COL_W + COL_GAP)
            local hdr = popup:CreateFontString(nil, "OVERLAY")
            hdr:SetFont(FONT, 17, "")
            hdr:SetTextColor(1, 1, 1, 0.7)
            hdr:SetPoint("TOPLEFT", popup, "TOPLEFT", colX + 4, -(CONTENT_TOP + 8))
            hdr:SetText(EllesmereUI.L(data.labels[cat] or cat))

            local items = catItems[cat] or {}
            for i, item in ipairs(items) do
                local row = CreateFrame("Button", nil, popup)
                row:SetSize(COL_W, ROW_H)
                row:SetPoint("TOPLEFT", popup, "TOPLEFT", colX, -(CONTENT_TOP + HDR_H + 4 + (i - 1) * ROW_H))
                row._key = item.key

                local box = CreateFrame("Frame", nil, row)
                box:SetSize(18, 18)
                box:SetPoint("LEFT", row, "LEFT", 4, 0)
                box:SetFrameLevel(row:GetFrameLevel() + 1)
                local boxBg = box:CreateTexture(nil, "BACKGROUND")
                boxBg:SetAllPoints()
                boxBg:SetColorTexture(0.114, 0.106, 0.099, 1)
                row._boxBorder = EllesmereUI.MakeRoundedBorder(box, 0.4, 0.4, 0.4, 0.6, boxBg)
                local check = box:CreateTexture(nil, "ARTWORK")
                check:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
                check:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
                check:SetColorTexture(EG.r, EG.g, EG.b, 1)
                EllesmereUI.RoundBody(box, check, 1)
                row._check = check

                local lbl = row:CreateFontString(nil, "OVERLAY")
                lbl:SetFont(FONT, 13, "")
                lbl:SetPoint("LEFT", box, "RIGHT", 8, 0)
                lbl:SetPoint("RIGHT", row, "RIGHT", -2, 0)
                lbl:SetJustifyH("LEFT")
                lbl:SetWordWrap(false)
                lbl:SetTextColor(1, 1, 1, 0.65)
                lbl:SetText(EllesmereUI.L(item.label))

                row:SetScript("OnEnter", function() lbl:SetTextColor(1, 1, 1, 0.95) end)
                row:SetScript("OnLeave", function() lbl:SetTextColor(1, 1, 1, 0.65) end)
                row:SetScript("OnClick", function()
                    transformsStaged[item.key] = not transformsStaged[item.key]
                    RefreshRows()
                end)
                rows[#rows + 1] = row
            end
        end

        -- Apply button (green, spec-popup style)
        local applyBtn = CreateFrame("Button", nil, popup)
        applyBtn:SetFrameLevel(popup:GetFrameLevel() + 2)
        applyBtn:SetSize(200, 39)
        applyBtn:SetPoint("BOTTOM", popup, "BOTTOM", 0, 38)
        local applyBg = applyBtn:CreateTexture(nil, "BACKGROUND")
        applyBg:SetAllPoints()
        applyBg:SetColorTexture(0.077, 0.068, 0.058, 0.92)
        local applyBrd = EllesmereUI.MakeRoundedBorder(applyBtn, EG.r, EG.g, EG.b, 0.9, applyBg)
        local applyLbl = applyBtn:CreateFontString(nil, "OVERLAY")
        applyLbl:SetFont(FONT, 16, "")
        applyLbl:SetPoint("CENTER")
        applyLbl:SetText(EllesmereUI.L("Apply"))
        applyLbl:SetTextColor(EG.r, EG.g, EG.b, 0.9)
        applyBtn:SetScript("OnEnter", function()
            applyLbl:SetTextColor(EG.r, EG.g, EG.b, 1)
            applyBrd:SetColor(EG.r, EG.g, EG.b, 1)
        end)
        applyBtn:SetScript("OnLeave", function()
            applyLbl:SetTextColor(EG.r, EG.g, EG.b, 0.9)
            applyBrd:SetColor(EG.r, EG.g, EG.b, 0.9)
        end)
        applyBtn:SetScript("OnClick", function()
            if not EllesmereUIDB then EllesmereUIDB = {} end
            EllesmereUIDB.hideTransformItems = EllesmereUIDB.hideTransformItems or {}
            local t = EllesmereUIDB.hideTransformItems
            local u = EllesmereUI._UndoDoBegin(popup._optionRgn, nil, nil,
                function() return EllesmereUIDB.hideTransformItems end, EllesmereUI._applyHideTransforms)
            for _, item in ipairs(data.items) do
                local staged = transformsStaged[item.key] and true or false
                if staged == (not item.defaultOff) then
                    t[item.key] = nil       -- matches the per-key default
                else
                    t[item.key] = staged    -- stored deviations only
                end
            end
            EllesmereUI._UndoEnd(u)
            if EllesmereUI._applyHideTransforms then EllesmereUI._applyHideTransforms() end
            dimmer:Hide()
        end)

        -- Click outside or Escape discards staged edits
        dimmer:SetScript("OnMouseDown", function(self)
            if not popup:IsMouseOver() then self:Hide() end
        end)
        -- It sits on UIParent, so it closes with the panel, dropping staged edits.
        -- Alt-Z or a cinematic only hides both; a panel closed meanwhile fires no
        -- OnHide, so the popup checks again as it comes back.
        local function CloseWithPanel()
            if not EllesmereUI._mainFrame:IsShown() then dimmer:Hide() end
        end
        EllesmereUI:RegisterOnHide(CloseWithPanel)
        dimmer:SetScript("OnShow", CloseWithPanel)
        EllesmereUI.PopupTakeKeys(popup, dimmer)
        popup:SetScript("OnKeyDown", function(self, key)
            if InCombatLockdown() then return end
            if key == "ESCAPE" then
                self:SetPropagateKeyboardInput(false)
                dimmer:Hide()
            else
                self:SetPropagateKeyboardInput(true)
            end
        end)

        popup._dimmer = dimmer
        transformsPopup = popup
    end

    -- Seed the staged state from the saved settings, then show
    for _, item in ipairs(data.items) do
        transformsStaged[item.key] = EllesmereUI.GetHideTransformItem(item.key) and true or false
    end
    transformsPopup._optionRgn = rgn
    transformsPopup._refreshRows()
    transformsPopup._dimmer:Show()
end

-------------------------------------------------------------------------------
--  SELF COMBAT TEXT section of the QoL page (runtime:
--  EllesmereUIQoL_SelfCombatText.lua, settings through its SCT_Get/SCT_Set)
-------------------------------------------------------------------------------
local function BuildSelfCombatTextSection(parent, y)
    local W = EllesmereUI.Widgets
    local qns = EllesmereUI._ModuleNS["EllesmereUIQoL"]
    local SCTGet, SCTSet = qns.SCT_Get, qns.SCT_Set
    local _, h, hdr

    hdr, h = W:SectionHeader(parent, "SELF COMBAT TEXT", y);  y = y - h

    local function sctOff() return not SCTGet("enabled") end
    EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EUI_SelfCombatText", disabled = sctOff, disabledTooltip = "Self Combat Text" })
    local function sctToggle(text, key)
        return { type="toggle", text=text,
          disabled=sctOff, disabledTooltip="Self Combat Text",
          getValue=function() return SCTGet(key) end,
          setValue=function(v) SCTSet(key, v); EllesmereUI:RefreshPage() end }
    end
    local function sctDropdown(text, key, values, order)
        return { type="dropdown", text=text, values=values, order=order,
          disabled=sctOff, disabledTooltip="Self Combat Text",
          getValue=function() return SCTGet(key) end,
          setValue=function(v) SCTSet(key, v) end }
    end
    -- A category toggle's color, locked while the feature or that category is off
    local function sctSwatch(rgn, key, colorKey, label)
        if EllesmereUI._prebuilding and not EllesmereUI._comparePrebuild then return end
        EllesmereUI.BuildInlineSwatches(rgn, { {
            disabled = function() return sctOff() or not SCTGet(key) end,
            disabledTooltip = function() return sctOff() and "Self Combat Text" or label end,
            getValue = function() local c = SCTGet(colorKey); return c.r, c.g, c.b end,
            setValue = function(r, g, b) SCTSet(colorKey, { r = r, g = g, b = b }) end,
        } })
    end

    local sctRow
    sctRow, h = W:DualRow(parent, y,
        { type="toggle", text="Self Combat Text",
          tooltip="Blizzard's own combat text is hidden while this is on.",
          getValue=function() return not sctOff() end,
          setValue=EllesmereUI.SectionToggleSetValue(function(v) SCTSet("enabled", v) end) },
        { type="slider", text="Combat Text Size", min=10, max=48, step=1,
          disabled=sctOff, disabledTooltip="Self Combat Text",
          getValue=function() return SCTGet("size") end,
          setValue=function(v) SCTSet("size", v) end });  y = y - h
    do
        EllesmereUI.BuildInlineCog(sctRow._leftRegion, { disabled = sctOff, disabledTooltip = "Self Combat Text",
            title = "Self Combat Text",
            rows = {
                { type="slider", label="Scroll Distance", min=20, max=300, step=5,
                  get=function() return SCTGet("rise") end,
                  set=function(v) SCTSet("rise", v) end },
                { type="slider", label="Scroll Duration", min=0.5, max=4, step=0.1,
                  get=function() return SCTGet("duration") end,
                  set=function(v) SCTSet("duration", v) end },
                { type="slider", label="Crit Scale", min=1, max=3, step=0.1,
                  get=function() return SCTGet("critScale") end,
                  set=function(v) SCTSet("critScale", v) end },
                { type="toggle", label="Stagger Hits",
                  get=function() return SCTGet("stagger") end,
                  set=function(v) SCTSet("stagger", v) end },
            },
        })
    end

    -- Section gate: the rows below exist only while Self Combat Text is on (the
    -- toggle's SectionToggleSetValue rebuilds the page).
    if sctOff() then return y end

    _, h = W:DualRow(parent, y,
        sctDropdown("Animation", "anim",
            { straight = "Straight", fountain = "Fountain", static = "Static" },
            { "straight", "fountain", "static" }),
        sctDropdown("Scroll Direction", "direction",
            { up = "Up", down = "Down" }, { "up", "down" }));  y = y - h

    local fontValues, fontOrder = EllesmereUI.BuildFontDropdownData()
    fontValues["__combat"] = { text = "Combat Text Font" }
    table.insert(fontOrder, 1, "__combat")
    _, h = W:DualRow(parent, y,
        sctDropdown("Font", "font", fontValues, fontOrder),
        sctDropdown("Outline", "outline",
            { NONE = "None", OUTLINE = "Outline", THICKOUTLINE = "Thick Outline" },
            { "NONE", "OUTLINE", "THICKOUTLINE" }));  y = y - h

    _, h = W:DualRow(parent, y,
        sctToggle("Text Shadow", "shadow"),
        sctToggle("Abbreviate Numbers", "abbreviate"));  y = y - h

    local sctRow2
    sctRow2, h = W:DualRow(parent, y,
        sctToggle("Show Damage Taken", "damage"),
        sctToggle("Show Healing Received", "heal"));  y = y - h
    sctSwatch(sctRow2._leftRegion, "damage", "damageColor", "Show Damage Taken")
    sctSwatch(sctRow2._rightRegion, "heal", "healColor", "Show Healing Received")

    local sctRow3
    sctRow3, h = W:DualRow(parent, y,
        sctToggle("Show Avoidance", "avoid"),
        sctToggle("Show Combat Enter/Leave", "combat"));  y = y - h
    sctSwatch(sctRow3._leftRegion, "avoid", "avoidColor", "Show Avoidance")
    sctSwatch(sctRow3._rightRegion, "combat", "combatColor", "Show Combat Enter/Leave")

    local sctRow4
    sctRow4, h = W:DualRow(parent, y,
        sctToggle("Show Power Gains", "power"),
        sctToggle("Show Spell Alerts", "alert"));  y = y - h
    sctSwatch(sctRow4._leftRegion, "power", "powerColor", "Show Power Gains")
    sctSwatch(sctRow4._rightRegion, "alert", "alertColor", "Show Spell Alerts")

    return y
end

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    if not EllesmereUI or not EllesmereUI.RegisterModule then return end

    ---------------------------------------------------------------------------
    --  QoL Features page
    ---------------------------------------------------------------------------
    -- The Macro Factory card: open or closed for the session (closed at its
    -- start), the section name its header carries in search (set by each
    -- build), and its glyph, the Potion macro's icon.
    local macroFactoryOpen = {}
    local macroFactorySection
    local function MacroFactoryGlyph(hdr)
        local PP = EllesmereUI.PanelPP
        local icon = hdr:CreateTexture(nil, "ARTWORK")
        PP.Size(icon, 22, 22)
        PP.Point(icon, "LEFT", hdr, "LEFT", 17, 0)
        icon:SetTexture("Interface\\Icons\\inv_potion_54")
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    -- Deep-link pre-hook: a jump to the card's own search entry opens the card
    -- first, so the jump lands on the open factory (a jump to any other row of
    -- the page leaves the card as it is).
    do
        local origNav = EllesmereUI.NavigateToElementSettings
        function EllesmereUI:NavigateToElementSettings(moduleName, pageName, sectionName, preSelectFn, highlightText)
            -- The original refuses in combat: no page state changes then.
            if InCombatLockdown() then
                return origNav(self, moduleName, pageName, sectionName, preSelectFn, highlightText)
            end
            if moduleName == "EllesmereUIQoL" and pageName == PAGE_QOL and sectionName ~= nil
               and sectionName == macroFactorySection and not macroFactoryOpen.macroFactory then
                macroFactoryOpen.macroFactory = true
                EllesmereUI:InvalidatePageCache()
            end
            return origNav(self, moduleName, pageName, sectionName, preSelectFn, highlightText)
        end
    end

    local function BuildQoLPage(pageName, parent, yOffset)
        local W = EllesmereUI.Widgets
        local y = yOffset
        local _, h, hdr
        local PP = EllesmereUI.PanelPP

        parent._showRowDivider = true

        _, h = W:Spacer(parent, y, 20);  y = y - h

        -- The Macro Factory sits in an expandable card (the patch notes' card),
        -- closed at the start of every session: its section is built only while
        -- the card is open, and a closed card parks the section an earlier build
        -- left. The card's header is a search entry (a jump to it opens the card,
        -- see the pre-hook below), but the factory's own rows stay out of the
        -- index, and the hidden search pre-build builds the header only: it never
        -- builds the section and never parks the one on screen. WoW Forever's
        -- factory has its own item macros, plus Warlock and Mage sets instead of spec sets.
        if EllesmereUI.BuildMacroFactory then
            local prebuilding = EllesmereUI._prebuilding
            local mfDesc = EllesmereUI.IS_FOREVER
                and EllesmereUI.L("Ready-made macros for food, drink, healthstones, potions and trinkets, plus Warlock stones and Mage gems")
                or EllesmereUI.L("Ready-made macros for potions, food, trinkets and focus, plus a set for your spec")
            local mfTile = { key = "macroFactory", display = "Macro Factory",
                desc = mfDesc,
                buildContent = function(_, cy)
                    if prebuilding then return cy end
                    EllesmereUI._searchIndexSuppress = true
                    local mfH = EllesmereUI.BuildMacroFactory(parent, cy, PP)
                    EllesmereUI._searchIndexSuppress = nil
                    return cy - mfH
                end }
            macroFactorySection = mfTile.display .. " " .. mfTile.desc
            y = EllesmereUI.BuildModuleCard(parent, y, W, mfTile, {
                enabled = true, expanded = macroFactoryOpen, descW = 560,
                glyph = MacroFactoryGlyph })
            if not macroFactoryOpen.macroFactory and not prebuilding then
                EllesmereUI.ParkMacroFactory()
            end
        end

        ---------------------------------------------------------------------------
        --  GENERAL
        ---------------------------------------------------------------------------
        _, h = W:SectionHeader(parent, "GENERAL", y);  y = y - h

        -- Row 1: Hide Blizzard Elements (checklist + Loot Rolls Window cog) |
        -- Skip Cinematics (+ cog). Each checklist row reads and writes its own
        -- saved key, as its toggle did. Party Panel is the same key and apply
        -- as the Raid Frames toggle (EllesmereUI_BlizzardParty.lua). The talking
        -- head, banner and toast rows are retail only: their runtime blocks do
        -- not exist on WoW Forever.
        do
            local HBE_LABEL = "Hide Blizzard Elements"
            local function QDB()
                if not EllesmereUIDB then EllesmereUIDB = {} end
                return EllesmereUIDB
            end
            -- The toast rows share the hideAlertToasts switch: a kind hides while
            -- the switch is on and its own key allows it (Loot unset = on, the
            -- others unset = off), the runtime's KindHidden rule.
            local TOAST_KEYS = { "hideAlertToastsLoot", "hideAlertToastsAchievements", "hideAlertToastsHousing" }
            local function ToastHidden(key)
                local db = EllesmereUIDB
                if not (db and db.hideAlertToasts) then return false end
                local v = db[key]
                if v == nil then return key == "hideAlertToastsLoot" end
                return v
            end
            local function SetToast(key, v)
                local db = QDB()
                if v and not db.hideAlertToasts then
                    -- The switch goes on for this kind alone.
                    db.hideAlertToasts = true
                    for i = 1, #TOAST_KEYS do db[TOAST_KEYS[i]] = false end
                end
                db[key] = v and true or false
                if not v then
                    local any = false
                    for i = 1, #TOAST_KEYS do
                        if ToastHidden(TOAST_KEYS[i]) then any = true end
                    end
                    if not any then db.hideAlertToasts = false end
                end
                if EllesmereUI._applyHideAlertToasts then EllesmereUI._applyHideAlertToasts() end
            end
            local function Toast(key, label, alias)
                return { key = key, label = label, alias = alias,
                    read = function() return ToastHidden(key) end,
                    write = function(v) SetToast(key, v) end }
            end

            -- alias: the row's old label, kept as search text.
            local RETAIL = not EllesmereUI.IS_FOREVER
            local items = {}
            items[#items + 1] = { key = "hideBlizzardPartyFrame", label = "Party Panel (Sidebar)",
                alias = "Hide Blizzard Party Panel",
                read = function() return EllesmereUIDB and EllesmereUIDB.hideBlizzardPartyFrame or false end,
                write = function(v)
                    QDB().hideBlizzardPartyFrame = v
                    EllesmereUI._applyHideBlizzardPartyFrame()
                end }
            if RETAIL then
                items[#items + 1] = { key = "hideTalkingHead", label = "Talking Head",
                    alias = "Hide Talking Head",
                    read = function() return EllesmereUIDB and EllesmereUIDB.hideTalkingHead or false end,
                    write = function(v)
                        QDB().hideTalkingHead = v
                        EllesmereUI._applyHideTalkingHead()
                    end }
                items[#items + 1] = { key = "muteTalkingHead", label = "Talking Head Audio",
                    alias = "Mute Talking Head",
                    read = function() return EllesmereUIDB and EllesmereUIDB.muteTalkingHead == true end,
                    write = function(v)
                        QDB().muteTalkingHead = v
                        EllesmereUI._applyHideTalkingHead()
                    end }
            end
            items[#items + 1] = { key = "hideTutorials", label = "Tutorial Popups",
                alias = "Hide Tutorial Pop-ups",
                read = function() return EllesmereUIDB and EllesmereUIDB.hideTutorials or false end,
                write = function(v)
                    QDB().hideTutorials = v
                    if EllesmereUI._applyHideTutorials then EllesmereUI._applyHideTutorials() end
                end }
            items[#items + 1] = { key = "hideErrorMessages", label = "Error Messages",
                alias = "Hide Error Messages",
                tooltip = "Important errors, like a full bag, still show.",
                read = function() return EllesmereUIDB and EllesmereUIDB.hideErrorMessages or false end,
                write = function(v)
                    QDB().hideErrorMessages = v
                    -- Turning it off takes effect at the next reload; the apply
                    -- returns true while one is due.
                    if EllesmereUI._applyHideErrorMessages and EllesmereUI._applyHideErrorMessages() then
                        EllesmereUI:ShowConfirmPopup({
                            title       = "Reload Required",
                            message     = "Hidden error messages come back after a UI reload.",
                            confirmText = "Reload Now",
                            cancelText  = "Later",
                            reload      = true,
                            -- The list's own step holds the one-key write; the
                            -- prompt only offers the reload (no row flag here).
                            undoOwnStep = true,
                        })
                    end
                end }
            items[#items + 1] = { key = "hideLootHistory", label = "Group Loot Rolls Window",
                alias = "Hide Loot Rolls Window",
                tooltip = "Hides the list of who rolled what, not the roll popups.",
                read = function() return EllesmereUIDB and EllesmereUIDB.hideLootHistory or false end,
                write = function(v)
                    QDB().hideLootHistory = v
                    if EllesmereUI._applyHideLootHistory then EllesmereUI._applyHideLootHistory() end
                    EllesmereUI:RefreshPage()  -- the Loot Rolls Window cog follows
                end }
            if RETAIL then
                items[#items + 1] = { key = "hideBanners", label = "Top Screen Banners",
                    alias = "Hide Banners",
                    read = function() return EllesmereUIDB and EllesmereUIDB.hideBanners or false end,
                    write = function(v)
                        QDB().hideBanners = v
                        if EllesmereUI._applyHideBanners then EllesmereUI._applyHideBanners() end
                    end }
            end
            -- The same EllesmereUIDB.suppressErrors key and scriptErrors CVar as
            -- Global Settings > Developer, whose file sets the CVar again while this
            -- is on, at the first panel open of a session.
            items[#items + 1] = { key = "suppressErrors", label = "Lua Errors",
                alias = "Suppress Lua Errors",
                tooltip = "Same setting as Global Settings > Developer.",
                read = function() return not (EllesmereUIDB and EllesmereUIDB.suppressErrors == false) end,
                write = function(v)
                    QDB().suppressErrors = v
                    if not InCombatLockdown() then EllesmereUI.SetCVar("scriptErrors", v and "0" or "1") end
                end }
            if RETAIL then
                items[#items + 1] = Toast("hideAlertToastsLoot", "Loot Toasts", "Hide Alert Toasts")
                items[#items + 1] = Toast("hideAlertToastsAchievements", "Achievement Toasts")
                items[#items + 1] = Toast("hideAlertToastsHousing", "Housing Toasts")
            end

            -- Global search sees row labels and tooltips only, so this row's
            -- entry, registered before the row (the index keeps the first one),
            -- carries the checklist's names as search text; it is never shown.
            if EllesmereUI._RegisterSearchEntry then
                local words = {}
                local function Word(s)
                    if not s then return end
                    words[#words + 1] = s
                    local loc = EllesmereUI.L(s)
                    if loc ~= s then words[#words + 1] = loc end
                end
                for i = 1, #items do
                    Word(items[i].label)
                    Word(items[i].alias)
                end
                local labelLoc = EllesmereUI.L(HBE_LABEL)
                EllesmereUI._RegisterSearchEntry(HBE_LABEL, labelLoc ~= HBE_LABEL and labelLoc or nil,
                    table.concat(words, " "), EllesmereUI._buildingModule, EllesmereUI._buildingPage,
                    EllesmereUI._SearchSection(parent))
            end

            local row1
            row1, h = W:DualRow(parent, y,
                { type="label", text=HBE_LABEL },
                { type="toggle", text="Skip Cinematics",
                  getValue=function()
                      return EllesmereUIDB and EllesmereUIDB.skipCinematics or false
                  end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.skipCinematics = v
                      EllesmereUI:RefreshPage()
                  end }
            );  y = y - h

            do
                local leftRgn = row1._leftRegion
                if not EllesmereUI._prebuilding then
                    local byKey = {}
                    for i = 1, #items do byKey[items[i].key] = items[i] end
                    local hbeDD, hbeDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                        leftRgn, 210, leftRgn:GetFrameLevel() + 2, items,
                        function(key) return byKey[key].read() end,
                        function(key, v) byKey[key].write(v) end, nil, nil, nil, nil, nil, { undo = true })
                    PP.Point(hbeDD, "RIGHT", leftRgn, "RIGHT", -20, 0)
                    leftRgn._control = hbeDD
                    leftRgn._lastInline = nil
                    EllesmereUI.RegisterWidgetRefresh(hbeDDRefresh)
                end

                -- Loot Rolls Window cog (mode + auto-close delay), left of the list
                local function lootHistOff()
                    return not (EllesmereUIDB and EllesmereUIDB.hideLootHistory)
                end
                -- The delay only means anything in auto-close mode.
                local function delayOff()
                    return lootHistOff()
                        or (EllesmereUIDB and EllesmereUIDB.lootHistoryMode) ~= "autoclose"
                end
                EllesmereUI.BuildInlineCog(leftRgn, {
                    title = "Loot Rolls Window Settings",
                    minWidth = 300,
                    rows = {
                        { type="dropdown", label="Mode",
                          values={ hide = "Hide Completely", autoclose = "Close After Delay" },
                          order={ "hide", "autoclose" },
                          get=function() return (EllesmereUIDB and EllesmereUIDB.lootHistoryMode) or "hide" end,
                          set=function(v)
                            QDB().lootHistoryMode = v
                            if EllesmereUI._applyHideLootHistory then EllesmereUI._applyHideLootHistory() end
                          end },
                        { type="slider", label="Close After (sec)",
                          min=1, max=30, step=1,
                          disabled=delayOff,
                          get=function()
                            return (EllesmereUIDB and EllesmereUIDB.lootHistoryDelay) or 5
                          end,
                          set=function(v)
                            QDB().lootHistoryDelay = v
                            if EllesmereUI._applyHideLootHistory then EllesmereUI._applyHideLootHistory() end
                          end },
                    },
                    gap = 9, disabled = lootHistOff, disabledTooltip = "Group Loot Rolls Window",
                })

                -- Cog on Skip Cinematics (right region)
                local function cinematicsOff()
                    return not (EllesmereUIDB and EllesmereUIDB.skipCinematics)
                end
                EllesmereUI.BuildInlineCog(row1._rightRegion, {
                    title = "Cinematic Settings",
                    rows = {
                        { type="toggle", label="Automatically Skip If Possible",
                          get=function()
                              return EllesmereUIDB and EllesmereUIDB.skipCinematicsAuto or false
                          end,
                          set=function(v)
                              if not EllesmereUIDB then EllesmereUIDB = {} end
                              EllesmereUIDB.skipCinematicsAuto = v
                          end },
                    },
                    gap = 9, disabled = cinematicsOff, disabledTooltip = "Skip Cinematics",
                })
            end
        end

        local row2
        row2, h = W:DualRow(parent, y,
            { type="toggle", text="Quick Loot",
              tooltip="Hold Shift while looting to show the loot window.",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.quickLoot or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.quickLoot = v
                  if EllesmereUI._applyQuickLoot then EllesmereUI._applyQuickLoot() end
              end },
            { type="toggle", text="Auto-Fill Delete Confirmation",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.autoFillDelete or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.autoFillDelete = v
                  EllesmereUI:RefreshPage()
              end }
        );  y = y - h

        -- Auto Repair | Auto Sell Junk
        local repairRow
        repairRow, h = W:DualRow(parent, y,
            { type="toggle", text="Auto Repair",
              getValue=function()
                  if not EllesmereUIDB then return true end
                  return EllesmereUIDB.autoRepair ~= false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.autoRepair = v
                  EllesmereUI:RefreshPage()
              end },
            { type="toggle", text="Auto Sell Junk",
              getValue=function()
                  if not EllesmereUIDB then return true end
                  return EllesmereUIDB.autoSellJunk ~= false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.autoSellJunk = v
              end }
        );  y = y - h

        -- Cog on Auto Repair (left region)
        do
            local leftRgn = repairRow._leftRegion
            local function repairOff()
                return not (EllesmereUIDB and EllesmereUIDB.autoRepair ~= false)
            end

            EllesmereUI.BuildInlineCog(leftRgn, {
                title = "Auto Repair Settings",
                rows = {
                    { type="toggle", label="Use Guild Bank Funds",
                      get=function()
                          if not EllesmereUIDB then return true end
                          return EllesmereUIDB.autoRepairGuild ~= false
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.autoRepairGuild = v
                      end },
                    -- Off (default) = short text "12o 34a"; on = coin icons.
                    { type="toggle", label="Coin Icons",
                      get=function()
                          return EllesmereUIDB and EllesmereUIDB.repairCoinIcons == true
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.repairCoinIcons = v
                      end },
                },
                gap = 9, disabled = repairOff, disabledTooltip = "Auto Repair",
            })
        end

        -- Hide Item Transforms (+ picker cog) | Auto Select Single Gossip (+ cog)
        local transformRow
        transformRow, h = W:DualRow(parent, y,
            { type="toggle", text="Hide Item Transforms (ex: Chef's Hat)",
              tooltip="Transforms applied in combat are removed afterward.",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.hideTransforms or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.hideTransforms = v
                  if EllesmereUI._applyHideTransforms then
                      EllesmereUI._applyHideTransforms()
                  end
                  EllesmereUI:RefreshPage()  -- update the picker cog disabled state
              end },
            { type="toggle", text="Auto Select Single Gossip",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.autoGossip or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.autoGossip = v
                  if EllesmereUI._applyAutoGossip then EllesmereUI._applyAutoGossip() end
                  EllesmereUI:RefreshPage()
              end }
        );  y = y - h

        -- Inline picker cog on Hide Item Transforms (left slot): opens the item
        -- checklist popup. Dimmed and inert while the toggle is off, mirroring
        -- the resource-bar spec-picker button.
        do
            local rgn = transformRow._leftRegion
            local function hitOff()
                return not (EllesmereUIDB and EllesmereUIDB.hideTransforms)
            end
            EllesmereUI.BuildInlineCog(rgn, {
                gap = 9, tip = EllesmereUI.L("Choose which transforms are removed"),
                disabled = hitOff, disabledTooltip = "Hide Item Transforms",
                show = function() ShowTransformsPopup(rgn) end,
            })
        end

        -- Cog on Auto Select Single Gossip (right slot)
        do
            local rightRgn = transformRow._rightRegion
            local function gossipOff()
                return not (EllesmereUIDB and EllesmereUIDB.autoGossip)
            end

            EllesmereUI.BuildInlineCog(rightRgn, {
                title = "Auto Gossip Settings",
                rows = {
                    { type="toggle", label="Hold Shift to Skip",
                      get=function()
                          if not EllesmereUIDB then return true end
                          return EllesmereUIDB.autoGossipShiftSkip ~= false
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.autoGossipShiftSkip = v
                      end },
                    { type="toggle", label="Disable in Instances",
                      get=function()
                          if not EllesmereUIDB then return true end
                          return EllesmereUIDB.autoGossipDisableInstance ~= false
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.autoGossipDisableInstance = v
                      end },
                    { type="toggle", label="Ignore Low Level Quests",
                      get=function()
                          return EllesmereUIDB and EllesmereUIDB.autoGossipIgnoreTrivial or false
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.autoGossipIgnoreTrivial = v
                      end },
                },
                gap = 9, disabled = gossipOff, disabledTooltip = "Auto Select Single Gossip",
            })
        end

        -- Dialog Keys | Dialog Key keybind (EllesmereUIQoL_DialogKeys.lua),
        -- retail and WoW Forever.
        do
            local dialogKeysRow
            dialogKeysRow, h = W:DualRow(parent, y,
                { type="toggle", text="Dialog Keys",
                  tooltip="Answers NPC windows with your keyboard. Off in combat.",
                  getValue=function()
                      return EllesmereUIDB and EllesmereUIDB.dialogKeys or false
                  end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.dialogKeys = v
                      if EllesmereUI._applyDialogKeys then EllesmereUI._applyDialogKeys() end
                      EllesmereUI:RefreshPage()  -- update the key picker's disabled state
                  end },
                { type="label", text="Dialog Key" }
            );  y = y - h

            -- Cog on Dialog Keys (left slot): Number Keys (on by default),
            -- Confirm Popups checklist, Death & Resurrect Popups, and Profession
            -- Crafting (all off by default). Key picker in the label's slot:
            -- never set = Space; right-click unbinds it (false), leaving only
            -- the number keys. The cog is built in the search pre-build too, so
            -- Global Search finds its rows; the key picker is not.
            local function dialogKeysOff()
                return not (EllesmereUIDB and EllesmereUIDB.dialogKeys)
            end
            local ALL_DIALOG_POPUPS_KEY = "_all"
            local DIALOG_POPUP_ENTRIES = {
                { key = "abandonQuest",   label = "Abandon Quest" },
                { key = "bindOnPickup",   label = "Bind on Pickup" },
                { key = "bindOnEquip",    label = "Bind on Equip",
                  tooltip = "Also items that bind to you when used." },
                { key = "boundTradeable", label = "End Trade Timer",
                  tooltip = "Equipping, changing or selling an item you can still trade." },
                { key = "replaceEnchant", label = "Replace Enchant",
                  tooltip = "Also enchanting an item that binds it to you." },
            }
            local function GetDialogPopupOpt(key)
                if not EllesmereUIDB then return false end
                if key == "abandonQuest" then
                    return EllesmereUIDB.dialogKeysPopups == true
                end
                local t = EllesmereUIDB.dialogKeysPopupTypes
                return t ~= nil and t[key] == true
            end
            local function AllDialogPopupsOn()
                for i = 1, #DIALOG_POPUP_ENTRIES do
                    if not GetDialogPopupOpt(DIALOG_POPUP_ENTRIES[i].key) then
                        return false
                    end
                end
                return true
            end
            local function ApplyDialogKeysPopups()
                if EllesmereUI._applyDialogKeys then EllesmereUI._applyDialogKeys() end
            end
            local function SetDialogPopupOpt(key, v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                if key == ALL_DIALOG_POPUPS_KEY then
                    local target = not AllDialogPopupsOn()
                    for i = 1, #DIALOG_POPUP_ENTRIES do
                        SetDialogPopupOpt(DIALOG_POPUP_ENTRIES[i].key, target)
                    end
                    ApplyDialogKeysPopups()
                    return
                end
                if key == "abandonQuest" then
                    EllesmereUIDB.dialogKeysPopups = v and true or false
                else
                    if not EllesmereUIDB.dialogKeysPopupTypes then
                        EllesmereUIDB.dialogKeysPopupTypes = {}
                    end
                    EllesmereUIDB.dialogKeysPopupTypes[key] = v and true or nil
                end
            end
            local DIALOG_POPUP_ITEMS = {
                {
                    key = ALL_DIALOG_POPUPS_KEY,
                    label = "Check All",
                    isAction = true,
                    labelFn = function() return AllDialogPopupsOn() and "Uncheck All" or "Check All" end,
                    excludeFromSummaryFn = function() return true end,
                },
            }
            for i = 1, #DIALOG_POPUP_ENTRIES do
                DIALOG_POPUP_ITEMS[#DIALOG_POPUP_ITEMS + 1] = DIALOG_POPUP_ENTRIES[i]
            end
            EllesmereUI.BuildInlineCog(dialogKeysRow._leftRegion, {
                title = "Dialog Keys Settings",
                rows = {
                    { type="toggle", label="Number Keys",
                      tooltip="Turn off to leave 1-9 and 0 to your action bars.",
                      get=function()
                          return not (EllesmereUIDB and EllesmereUIDB.dialogKeysNumbers == false)
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.dialogKeysNumbers = v
                          if EllesmereUI._applyDialogKeys then EllesmereUI._applyDialogKeys() end
                      end },
                    { type="checkdropdown", label="Confirm Popups", ddWidth=150, undo=true,
                      tooltip="Choose which confirmation popups the Dialog Key may accept.",
                      items=DIALOG_POPUP_ITEMS,
                      get=GetDialogPopupOpt,
                      set=SetDialogPopupOpt,
                      onChanged=ApplyDialogKeysPopups },
                    { type="toggle", label="Death & Resurrect Popups",
                      tooltip="Lets the Dialog Key accept Resurrect, Recover Corpse, Spirit Healer, and self-resurrect (Soulstone or Reincarnation) popups. Never releases spirit.",
                      get=function()
                          return EllesmereUIDB and EllesmereUIDB.dialogKeysDeathPopups == true
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.dialogKeysDeathPopups = v
                          if EllesmereUI._applyDialogKeys then EllesmereUI._applyDialogKeys() end
                      end },
                    { type="toggle", label="Profession Crafting",
                      tooltip="Lets the Dialog Key press the Craft or Enchant button while a profession window is open.",
                      get=function()
                          return EllesmereUIDB and EllesmereUIDB.dialogKeysCraft == true
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.dialogKeysCraft = v
                          if EllesmereUI._applyDialogKeys then EllesmereUI._applyDialogKeys() end
                      end },
                },
                gap = 9, disabled = dialogKeysOff, disabledTooltip = "Dialog Keys",
            })

            if not EllesmereUI._prebuilding then
                local rgn = dialogKeysRow._rightRegion
                local kbBtn, refresh = EllesmereUI.BuildKeybindButton(rgn, {
                    w = 140, h = 30, font = 13,
                    get = function()
                        local k = EllesmereUIDB and EllesmereUIDB.dialogKeysKey
                        if k == nil then return "SPACE" end
                        return k or nil
                    end,
                    set = function(fullKey)
                        if not EllesmereUIDB then EllesmereUIDB = {} end
                        EllesmereUIDB.dialogKeysKey = fullKey or false
                        if EllesmereUI._applyDialogKeys then EllesmereUI._applyDialogKeys() end
                    end,
                    disabled = dialogKeysOff,
                    disabledTip = "Dialog Keys",
                })
                PP.Point(kbBtn, "RIGHT", rgn, "RIGHT", -20, 0)
                EllesmereUI.RegisterWidgetRefresh(refresh)
            end
        end

        -- Level Up Toast (EllesmereUIQoL_LevelUp.lua): ticking it plays a
        -- preview. On WoW Forever it takes the /cd row's right half, which the
        -- AH filter leaves empty there; on retail it opens a row of its own. A
        -- standalone has no /cd slot (nothing there reads the switch): it follows
        -- the AH filter on retail and stands alone on WoW Forever.
        local levelUpCfg = { type="toggle", text="Level Up Toast",
            tooltip="Replaces Blizzard's level-up banner.",
            -- On by default: unset reads on, only Off is saved (false).
            getValue=function()
                return not (EllesmereUIDB and EllesmereUIDB.levelUpToast == false)
            end,
            setValue=function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                if v then EllesmereUIDB.levelUpToast = nil else EllesmereUIDB.levelUpToast = false end
                if EllesmereUI._applyLevelUpToast then EllesmereUI._applyLevelUpToast() end
                if v and EllesmereUI._previewLevelUpToast then EllesmereUI._previewLevelUpToast() end
            end }

        -- Type /cd to open Blizzard CDM | AH Current Expansion Only (retail) or
        -- the Level Up Toast (WoW Forever, where the AH filter's runtime block
        -- does not exist).
        local ahFilterCfg = not EllesmereUI.IS_FOREVER and
            { type="toggle", text="AH Current Expansion Only",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.ahCurrentExpansion or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.ahCurrentExpansion = v
              end }
        if EllesmereUI._IS_STANDALONE then
            _, h = W:DualRow(parent, y, ahFilterCfg or levelUpCfg,
                ahFilterCfg and levelUpCfg or EllesmereUI.BlankRowCfg());  y = y - h
        else
        _, h = W:DualRow(parent, y,
            -- Cooldown Manager registers /cd at load from this key, so a change reloads
            { type="toggle", text="Type /cd to open Blizzard CDM", undoReload=true,
              disabled=function() return not EllesmereUI._ModuleNS["EllesmereUICooldownManager"] end,
              disabledTooltip="Cooldown Manager",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.blizzCDMSlash == true
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.blizzCDMSlash = v and true or nil
                  EllesmereUI:ShowConfirmPopup({
                      title       = "Reload Required",
                      message     = "The /cd change applies after a UI reload.",
                      confirmText = "Reload Now",
                      cancelText  = "Later",
                      reload      = true,
                  })
              end },
            ahFilterCfg or levelUpCfg
        );  y = y - h

        if not EllesmereUI.IS_FOREVER then
            _, h = W:DualRow(parent, y, levelUpCfg, EllesmereUI.BlankRowCfg());  y = y - h
        end
        end -- not _IS_STANDALONE

        _, h = W:Spacer(parent, y, 20);  y = y - h

        ---------------------------------------------------------------------------
        --  EXTRAS
        ---------------------------------------------------------------------------
        hdr, h = W:SectionHeader(parent, "EXTRAS", y);  y = y - h
        -- The FPS Counter is the section's first mover, so the header's button
        -- takes it; the button explains itself while the counter is off.
        EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EUI_FPS",
            disabled = function() return not EllesmereUI.QoLExtrasGet("showFPS") end,
            disabledTooltip = "Show FPS Counter" })

        -- Row 1: Show FPS Counter (left, with cog+swatch) | FPS Toggle Keybind (right)
        local fpsRow
        fpsRow, h = W:DualRow(parent, y,
            { type="toggle", text="Show FPS Counter",
              getValue=function()
                return EllesmereUI.QoLExtrasGet("showFPS") or false
              end,
              setValue=function(v)
                EllesmereUI.QoLExtrasSet("showFPS", v)
                if EllesmereUI._applyFPSDisplay then EllesmereUI._applyFPSDisplay() end
                EllesmereUI:RefreshPage()
              end },
            { type="label", text="FPS Toggle Keybind" }
        );  y = y - h

        -- Inline cog + color swatches on the FPS toggle (left region)
        do
            local leftRgn = fpsRow._leftRegion
            local function fpsOff()
                return not EllesmereUI.QoLExtrasGet("showFPS")
            end

            -- Inline class + custom color swatches, the same convention as the
            -- Secondary Stats row: the active mode renders at full alpha, the
            -- other dimmed, each with a naming tooltip.
            local function fpsMode()
                -- No mode saved: custom -- the look before the mode existed,
                -- which is white until a color is actually picked.
                return EllesmereUI.QoLExtrasGet("fpsColorMode") or "custom"
            end
            local function fpsSetMode(v)
                EllesmereUI.QoLExtrasSet("fpsColorMode", v)
                if EllesmereUI._applyFPSDisplay then EllesmereUI._applyFPSDisplay() end
                EllesmereUI:RefreshPage()
            end

            local fpsSwGet = function()
                local c = EllesmereUI.QoLExtrasGet("fpsColor")
                if c then return c.r, c.g, c.b, c.a end
                return 1, 1, 1, 1
            end
            local fpsSwSet = function(r, g, b, a)
                EllesmereUI.QoLExtrasSet("fpsColor", { r = r, g = g, b = b, a = a })
                EllesmereUI.QoLExtrasSet("fpsColorMode", "custom")
                if EllesmereUI._applyFPSDisplay then EllesmereUI._applyFPSDisplay() end
            end

            EllesmereUI.BuildInlineCog(leftRgn, {
                title = "FPS Counter Settings",
                rows = {
                    { type="toggle", label="Attach to Secondary Stats",
                      disabled=function()
                        return not EllesmereUI.QoLExtrasGet("showSecondaryStats")
                      end,
                      disabledTooltip="Secondary Stat Display",
                      get=function()
                        return EllesmereUI.QoLExtrasGet("fpsAttachToStats") or false
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("fpsAttachToStats", v)
                        if EllesmereUI._applyFPSDisplay then EllesmereUI._applyFPSDisplay() end
                      end },
                    -- Attached rows take the Secondary Stats font size, so this
                    -- has nothing to drive while the readout lives over there.
                    { type="slider", label="Text Size",
                      min=8, max=30, step=1,
                      disabled=function()
                        return EllesmereUI._fpsAttachedToStats
                            and EllesmereUI._fpsAttachedToStats() or false
                      end,
                      disabledTooltip="Attach to Secondary Stats",
                      requireState="disabled",
                      get=function()
                        return EllesmereUI.QoLExtrasGet("fpsTextSize") or 12
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("fpsTextSize", v)
                        if EllesmereUI._applyFPSDisplay then EllesmereUI._applyFPSDisplay() end
                      end },
                    { type="toggle", label="Show Local MS",
                      get=function()
                        local sl = EllesmereUI.QoLExtrasGet("fpsShowLocalMS")
                        if sl == nil then return true end
                        return sl
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("fpsShowLocalMS", v)
                        if EllesmereUI._applyFPSDisplay then EllesmereUI._applyFPSDisplay() end
                      end },
                    { type="toggle", label="Show World MS",
                      get=function()
                        return EllesmereUI.QoLExtrasGet("fpsShowWorldMS") or false
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("fpsShowWorldMS", v)
                        if EllesmereUI._applyFPSDisplay then EllesmereUI._applyFPSDisplay() end
                      end },
                    { type="toggle", label="Hide Local/World Label",
                      get=function()
                        return EllesmereUI.QoLExtrasGet("fpsHideLabel") or false
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("fpsHideLabel", v)
                        if EllesmereUI._applyFPSDisplay then EllesmereUI._applyFPSDisplay() end
                      end },
                    { type="slider", label="Update Interval", min=1, max=5, step=1,
                      get=function()
                        return EllesmereUI.QoLExtrasGet("fpsUpdateInterval") or 3
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("fpsUpdateInterval", v)
                        if EllesmereUI._applyFPSDisplay then EllesmereUI._applyFPSDisplay() end
                      end },
                },
                gap = 9, disabled = fpsOff, disabledTooltip = "Show FPS Counter",
            })

            -- Custom swatch (nearest the cog): a click switches to custom mode
            -- first; a second click opens the picker. Left of it the class
            -- color. While the counter is off both dim flat and block clicks.
            EllesmereUI.BuildInlineSwatches(leftRgn, {
                { tooltip = "Class Color",
                  getValue = function()
                      local cc = EllesmereUI.GetClassColor(select(2, UnitClass("player")))
                      if cc then return cc.r, cc.g, cc.b end
                      return 1, 1, 1
                  end,
                  setValue = function() end,
                  onClick = function() fpsSetMode("class") end,
                  refreshAlpha = function() return fpsMode() == "class" and 1 or 0.3 end },
                { tooltip = "Custom Color", hasAlpha = true,
                  getValue = fpsSwGet, setValue = fpsSwSet,
                  onClick = function(self)
                      if fpsMode() ~= "custom" then fpsSetMode("custom") return end
                      if self._eabOrigClick then self._eabOrigClick(self) end
                  end,
                  refreshAlpha = function() return fpsMode() == "custom" and 1 or 0.3 end },
            }, { disabled = fpsOff, disabledTooltip = "Show FPS Counter" })
        end

        -- FPS Toggle Keybind (built into right region of fpsRow)
        if not EllesmereUI._prebuilding then
            local rightRgn = fpsRow._rightRegion
            local kbBtn, refresh = EllesmereUI.BuildKeybindButton(rightRgn, {
                w = 140, h = 30, font = 13,
                get = function() return EllesmereUIDB and EllesmereUIDB.fpsToggleKey end,
                set = function(fullKey)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    local bindBtn = _G["EUI_FPSBindBtn"]
                    if not fullKey then
                        if EllesmereUIDB.fpsToggleKey and bindBtn then ClearOverrideBindings(bindBtn) end
                    elseif bindBtn then
                        -- Binding refused in combat: keep the old key.
                        if InCombatLockdown() then return end
                        ClearOverrideBindings(bindBtn)
                        SetOverrideBindingClick(bindBtn, true, fullKey, "EUI_FPSBindBtn")
                    end
                    EllesmereUIDB.fpsToggleKey = fullKey
                end,
            })
            PP.Point(kbBtn, "RIGHT", rightRgn, "RIGHT", -20, 0)
            EllesmereUI.RegisterWidgetRefresh(refresh)
        end

        -- Row 2: Low Durability Warning (left, with cog+eye+swatch) | Disable Right Click Targeting (right)
        local durWarnRow
        durWarnRow, h = W:DualRow(parent, y,
            { type="toggle", text="Low Durability Warning",
              tooltip="Only warns out of combat.",
              getValue=function()
                return EllesmereUI.QoLExtrasGet("repairWarning") ~= false
              end,
              setValue=function(v)
                EllesmereUI.QoLExtrasSet("repairWarning", v)
                if EllesmereUI._syncDurWarnEvents then EllesmereUI._syncDurWarnEvents() end
                if not v and EllesmereUI._durWarnHidePreview then
                    EllesmereUI._durWarnHidePreview()
                end
                EllesmereUI:RefreshPage()
              end },
            { type="dropdown", text="Disable Right Click",
              tooltip="Left+Right click movement fails while the cursor is over a blocked unit.",
              values={ ["_placeholder"]="..." }, order={ "_placeholder" },
              getValue=function() return "_placeholder" end,
              setValue=function() end }
        );  y = y - h

        -- Right slot: multi-select dropdown (Enemies / Allies In Combat).
        -- The backend stays two independent booleans; the dropdown is purely a
        -- front-end grouping, so existing disableRightClickTarget users are kept
        -- exactly as-is and Allies is additive (defaults off).
        if not EllesmereUI._prebuilding then
            local rcRgn = durWarnRow._rightRegion
            if rcRgn._control then rcRgn._control:Hide() end
            local rcItems = {
                { key = "enemy", label = "Enemies" },
                { key = "ally",  label = "Allies In Combat" },
            }
            local rcCB, rcCBRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                rcRgn, 200, rcRgn:GetFrameLevel() + 2,
                rcItems,
                function(k)
                    if not EllesmereUIDB then return false end
                    if k == "enemy" then return EllesmereUIDB.disableRightClickTarget or false end
                    return EllesmereUIDB.disableRightClickTargetAllyCombat or false
                end,
                function(k, v)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    if k == "enemy" then
                        EllesmereUIDB.disableRightClickTarget = v
                    else
                        EllesmereUIDB.disableRightClickTargetAllyCombat = v
                    end
                    if EllesmereUI._applyRightClickTarget then EllesmereUI._applyRightClickTarget() end
                end, nil, nil, nil, nil, nil, { undo = true })
            PP.Point(rcCB, "RIGHT", rcRgn, "RIGHT", -20, 0)
            rcRgn._control = rcCB
            rcRgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(rcCBRefresh)
        end

        -- Inline: eyeball | color swatch | cog on the durability warning toggle
        do
            local leftRgn = durWarnRow._leftRegion
            local function durOff()
                return EllesmereUI.QoLExtrasGet("repairWarning") == false
            end

            -- Cog popup for durability settings (rightmost inline, closest to toggle)
            EllesmereUI.BuildInlineCog(leftRgn, {
                title = "Durability Settings",
                rows = {
                    { type="slider", label="Text Size",
                      min=10, max=50, step=1,
                      get=function()
                        return EllesmereUI.QoLExtrasGet("durWarnTextSize") or 30
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("durWarnTextSize", v)
                        if EllesmereUI._durWarnApplySettings then EllesmereUI._durWarnApplySettings() end
                      end },
                    { type="slider", label="Y-Offset",
                      min=-600, max=600, step=1,
                      get=function()
                        return EllesmereUI.QoLExtrasGet("durWarnYOffset") or 250
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("durWarnYOffset", v)
                        EllesmereUI.QoLExtrasSet("durWarnPos", false)  -- clear custom pos so slider always takes effect
                        -- A drag or a typed value cut short by the window closing is written after it.
                        if EllesmereUI:IsShown() then
                            EllesmereUI._durWarnPreview()
                        else
                            EllesmereUI._durWarnApplySettings()
                        end
                      end },
                    { type="slider", label="Repair %",
                      min=5, max=100, step=1,
                      get=function()
                        return EllesmereUI.QoLExtrasGet("durWarnThreshold") or 40
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("durWarnThreshold", v)
                        -- The preview stays up while it shows: its end checks the gear.
                        if not EllesmereUI._durWarnPreviewShown() then EllesmereUI._syncDurWarnEvents() end
                      end },
                    EllesmereUI.IS_FOREVER and { type="toggle", label="Ignore Thrown Weapons",
                      tooltip="Thrown weapons lose durability with every throw.",
                      get=function()
                        return EllesmereUI.QoLExtrasGet("durWarnIgnoreThrown") ~= false
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("durWarnIgnoreThrown", v)
                        if EllesmereUI._syncDurWarnEvents then EllesmereUI._syncDurWarnEvents() end
                      end } or nil,
                },
                gap = 9, disabled = durOff, disabledTooltip = "Low Durability Warning",
            })

            local durSwGet = function()
                local c = EllesmereUI.QoLExtrasGet("durWarnColor")
                if c then return c.r, c.g, c.b end
                return 1, 0.27, 0.27
            end
            local durSwSet = function(r, g, b)
                EllesmereUI.QoLExtrasSet("durWarnColor", { r = r, g = g, b = b })
                if EllesmereUI._applyDurWarn then EllesmereUI._applyDurWarn() end
            end
            EllesmereUI.PrebuildSwatchCapture(leftRgn, durSwGet, durSwSet)
            if not EllesmereUI._prebuilding then
                -- Color swatch (left of the cog)
                local durSwatch, durUpdateSwatch = EllesmereUI.BuildColorSwatch(leftRgn, leftRgn:GetFrameLevel() + 5, durSwGet, durSwSet, nil, EllesmereUI.INLINE_SWATCH_SIZE)
                PP.Point(durSwatch, "RIGHT", leftRgn._lastInline or leftRgn._control, "LEFT", -8, 0)
                leftRgn._lastInline = durSwatch

                -- Disabled overlay for swatch when durability warning is off
                local durSwBlock = CreateFrame("Frame", nil, durSwatch)
                durSwBlock:SetAllPoints()
                durSwBlock:SetFrameLevel(durSwatch:GetFrameLevel() + 10)
                durSwBlock:EnableMouse(true)
                durSwBlock:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(durSwatch, EllesmereUI.DisabledTooltip("Low Durability Warning"))
                end)
                durSwBlock:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

                EllesmereUI.RegisterWidgetRefresh(function()
                    local off = durOff()
                    if off then
                        durSwatch:SetAlpha(0.3)
                        durSwBlock:Show()
                    else
                        durSwatch:SetAlpha(1)
                        durSwBlock:Hide()
                    end
                    durUpdateSwatch()
                end)
                local durInitOff = durOff()
                durSwatch:SetAlpha(durInitOff and 0.3 or 1)
                if durInitOff then durSwBlock:Show() else durSwBlock:Hide() end

                -- Eye icon to toggle durability warning preview (left of swatch)
                local EYE_VISIBLE   = EllesmereUI.EYE_VISIBLE_ICON
                local EYE_INVISIBLE = EllesmereUI.EYE_INVISIBLE_ICON
                local eyeBtn = CreateFrame("Button", nil, leftRgn)
                eyeBtn:SetSize(26, 26)
                eyeBtn:SetPoint("RIGHT", leftRgn._lastInline or leftRgn._control, "LEFT", -8, 0)
                leftRgn._lastInline = eyeBtn
                eyeBtn:SetFrameLevel(leftRgn:GetFrameLevel() + 5)
                EllesmereUI.SetGlyphAlpha(eyeBtn, durOff() and 0.15 or 0.4)
                local eyeTex = eyeBtn:CreateTexture(nil, "OVERLAY")
                eyeTex:SetAllPoints()
                local function RefreshDurEye()
                    if EllesmereUI._durWarnPreviewShown() then
                        eyeTex:SetTexture(EYE_INVISIBLE)
                    else
                        eyeTex:SetTexture(EYE_VISIBLE)
                    end
                end
                RefreshDurEye()
                eyeBtn:SetScript("OnShow", RefreshDurEye)
                eyeBtn:SetScript("OnEnter", function(self)
                    EllesmereUI.SetGlyphAlpha(self, 0.7)
                    EllesmereUI.ShowWidgetTooltip(self, "Preview durability warning")
                end)
                eyeBtn:SetScript("OnLeave", function(self)
                    EllesmereUI.HideWidgetTooltip()
                    EllesmereUI.SetGlyphAlpha(self, 0.4)
                end)
                eyeBtn:SetScript("OnClick", function(self)
                    if not EllesmereUI._durWarnPreviewShown() then
                        if EllesmereUI._applyDurWarn then EllesmereUI._applyDurWarn() end
                        if EllesmereUI._durWarnPreview then
                            EllesmereUI._durWarnPreview()
                        end
                    else
                        if EllesmereUI._durWarnHidePreview then
                            EllesmereUI._durWarnHidePreview()
                        end
                    end
                    RefreshDurEye()
                end)

                -- Blocking overlay for eye when durability warning is off
                local eyeBlock = CreateFrame("Frame", nil, eyeBtn)
                eyeBlock:SetAllPoints()
                eyeBlock:SetFrameLevel(eyeBtn:GetFrameLevel() + 10)
                eyeBlock:EnableMouse(true)
                eyeBlock:SetScript("OnEnter", function()
                    EllesmereUI.ShowWidgetTooltip(eyeBtn, EllesmereUI.DisabledTooltip("Low Durability Warning"))
                end)
                eyeBlock:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

                EllesmereUI.RegisterWidgetRefresh(function()
                    local off = durOff()
                    RefreshDurEye()
                    if off then
                        EllesmereUI.SetGlyphAlpha(eyeBtn, 0.15)
                        eyeBlock:Show()
                    else
                        EllesmereUI.SetGlyphAlpha(eyeBtn, 0.4)
                        eyeBlock:Hide()
                    end
                end)
                local eyeInitOff = durOff()
                EllesmereUI.SetGlyphAlpha(eyeBtn, eyeInitOff and 0.15 or 0.4)
                if eyeInitOff then eyeBlock:Show() else eyeBlock:Hide() end
            end
        end

        -- Row 3: Secondary Stat Display (left, with cog+swatches) | Guild Chat Privacy (right)
        local row4
        row4, h = W:DualRow(parent, y,
            { type="toggle", text="Secondary Stat Display",
              getValue=function()
                return EllesmereUI.QoLExtrasGet("showSecondaryStats") or false
              end,
              setValue=function(v)
                EllesmereUI.QoLExtrasSet("showSecondaryStats", v)
                -- Turning the block off has to release an attached FPS readout
                -- back to its own frame, so route through the shared apply.
                if EllesmereUI._applyFPSDisplay then
                    EllesmereUI._applyFPSDisplay()
                elseif EllesmereUI._applySecondaryStats then
                    EllesmereUI._applySecondaryStats()
                end
                EllesmereUI:RefreshPage()
              end },
            { type="toggle", text="Guild Chat Privacy Cover",
              tooltip="Covers guild chat in Communities until you click it.",
              getValue=function()
                return EllesmereUIDB and EllesmereUIDB.guildChatPrivacy or false
              end,
              setValue=function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.guildChatPrivacy = v
                if EllesmereUI._applyGuildChatPrivacy then EllesmereUI._applyGuildChatPrivacy() end
              end }
        );  y = y - h

        -- Inline cog + color swatches on Secondary Stat Display (left region)
        do
            local leftRgn = row4._leftRegion
            local function statsOff()
                return not EllesmereUI.QoLExtrasGet("showSecondaryStats")
            end

            -- Cog popup: stat visibility/order + tertiary swatch pair + Scale
            local function tsMode()
                local m = EllesmereUI.QoLExtrasGet("tertiaryStatsColorMode")
                if m then return m end
                -- No mode saved: an old profile with a stored color was using it.
                return EllesmereUI.QoLExtrasGet("tertiaryStatsColor") and "custom" or "class"
            end
            local function tsSetMode(v)
                EllesmereUI.QoLExtrasSet("tertiaryStatsColorMode", v)
                if EllesmereUI._applySecondaryStats then EllesmereUI._applySecondaryStats() end
            end
            local STAT_LABELS = {
                crit = "Crit", haste = "Haste", mastery = "Mastery", vers = "Versatility",
                leech = "Leech", avoidance = "Avoidance", speed = "Speed",
            }
            local TERTIARY_STATS = { leech = true, avoidance = true, speed = true }
            local DEFAULT_STAT_ORDER = {
                "crit", "haste", "mastery", "vers", "leech", "avoidance", "speed",
            }
            local function StatItems()
                local order = EllesmereUI._secondaryStatsOrder
                    and EllesmereUI._secondaryStatsOrder() or DEFAULT_STAT_ORDER
                local items = {}
                for _, key in ipairs(order) do
                    items[#items + 1] = { key = key, label = STAT_LABELS[key] }
                end
                return items
            end
            -- Key stays `coloredPercentages`: it is the shipped setting
            -- name, and renaming it would drop everyone's saved choice.
            local coloredRow = { type = "toggle", label = "Colored Values",
                get = function()
                    return EllesmereUI.QoLExtrasGet("coloredPercentages") or false
                end,
                set = function(v)
                    EllesmereUI.QoLExtrasSet("coloredPercentages", v)
                    if EllesmereUI._applySecondaryStats then EllesmereUI._applySecondaryStats() end
                end }
            local abbreviateRow = { type = "toggle", label = "Abbreviate Stat Labels",
                get = function()
                    return EllesmereUI.QoLExtrasGet("secondaryStatsAbbreviateLabels") or false
                end,
                set = function(v)
                    EllesmereUI.QoLExtrasSet("secondaryStatsAbbreviateLabels", v)
                    if EllesmereUI._applySecondaryStats then EllesmereUI._applySecondaryStats() end
                end }
            local scaleRow = { type = "slider", label = "Scale", min = 50, max = 200, step = 5,
                get = function()
                    local pos = EllesmereUI.QoLExtrasGet("secondaryStatsPos")
                    return math.floor(((pos and pos.scale) or 1.0) * 100 + 0.5)
                end,
                set = function(v)
                    -- Shallow-copy so we never mutate the shared account-wide
                    -- fallback table in place; the write lands per-profile.
                    local prev = EllesmereUI.QoLExtrasGet("secondaryStatsPos")
                    local newPos = {}
                    if prev then for pk, pv in pairs(prev) do newPos[pk] = pv end end
                    newPos.scale = v / 100
                    EllesmereUI.QoLExtrasSet("secondaryStatsPos", newPos)
                    if EllesmereUI._applySecondaryStats then EllesmereUI._applySecondaryStats() end
                end }
            local cogRows, cogBtn, cogShow
            if EllesmereUI.IS_FOREVER then
                -- WoW Forever has no ratings or tertiaries: its stat catalog is
                -- picked in the grouped Choose Stats window
                -- (EUI_QoL_StatPicker.lua) and the shown stats ordered here.
                local FV_STAT = EllesmereUI._ModuleNS["EllesmereUIQoL"].FvStats.byKey
                cogRows = {
                    coloredRow,
                    abbreviateRow,
                    { type = "button", label = "Choose Stats...",
                      action = function()
                          -- The window takes the cog popup's place under the cog.
                          cogShow._popupFrame:Hide()
                          EllesmereUI._ShowStatPicker(cogBtn)
                      end },
                    { type = "reorder", label = "Reorder Shown Stats", maxVisible = 12,
                      items = function()
                          local hidden = EllesmereUI.QoLExtrasGet("secondaryStatsHidden")
                          local items = {}
                          for _, key in ipairs(EllesmereUI._secondaryStatsOrder()) do
                              if not (type(hidden) == "table" and hidden[key]) then
                                  items[#items + 1] = { key = key, label = EllesmereUI.L(FV_STAT[key].label) }
                              end
                          end
                          return items
                      end,
                      -- The hidden stats follow the shown ones, in their saved order.
                      set = function(keys)
                          local order, seen = {}, {}
                          for _, key in ipairs(keys) do
                              order[#order + 1] = key
                              seen[key] = true
                          end
                          for _, key in ipairs(EllesmereUI._secondaryStatsOrder()) do
                              if not seen[key] then order[#order + 1] = key end
                          end
                          EllesmereUI.QoLExtrasSet("secondaryStatsOrder", order)
                          EllesmereUI._applySecondaryStats()
                      end },
                    scaleRow,
                }
            else
                cogRows = {
                    coloredRow,
                    abbreviateRow,
                    { type = "toggle", label = "Show Raw Rating",
                      get = function()
                          return EllesmereUI.QoLExtrasGet("showSecondaryStatsRaw") or false
                      end,
                      set = function(v)
                          EllesmereUI.QoLExtrasSet("showSecondaryStatsRaw", v)
                          if v then EllesmereUI.QoLExtrasSet("showSecondaryStatsBoth", false) end
                          if EllesmereUI._applySecondaryStats then EllesmereUI._applySecondaryStats() end
                      end },
                    { type = "toggle", label = "Show % and Raw",
                      get = function()
                          return EllesmereUI.QoLExtrasGet("showSecondaryStatsBoth") or false
                      end,
                      set = function(v)
                          EllesmereUI.QoLExtrasSet("showSecondaryStatsBoth", v)
                          if v then EllesmereUI.QoLExtrasSet("showSecondaryStatsRaw", false) end
                          if EllesmereUI._applySecondaryStats then EllesmereUI._applySecondaryStats() end
                      end },
                    { type = "reordercheck", label = "Stats to Show",
                      items = StatItems,
                      cmpOrder = function() return {} end,  -- Compare Profiles: StatItems is in the saved order
                      -- A click replaces the hidden set, a drop the order:
                      -- one step over the profile.
                      undoDeep = true,
                      undoAfter = function()
                          if EllesmereUI._applySecondaryStats then EllesmereUI._applySecondaryStats() end
                      end,
                      hint = "Drag to Reorder",
                      get = function(key)
                          local hidden = EllesmereUI.QoLExtrasGet("secondaryStatsHidden")
                          return not (type(hidden) == "table" and hidden[key])
                      end,
                      set = function(key, shown)
                          local old = EllesmereUI.QoLExtrasGet("secondaryStatsHidden")
                          local hidden = {}
                          if type(old) == "table" then
                              for k, v in pairs(old) do hidden[k] = v end
                          end
                          if shown then
                              -- Tertiaries default off, so false is the explicit
                              -- per-profile override that keeps one checked.
                              if TERTIARY_STATS[key] then
                                  hidden[key] = false
                              else
                                  hidden[key] = nil
                              end
                          else
                              hidden[key] = true
                          end
                          EllesmereUI.QoLExtrasSet("secondaryStatsHidden", hidden)
                          if EllesmereUI._applySecondaryStats then EllesmereUI._applySecondaryStats() end
                      end,
                      setOrder = function(keys)
                          local order = {}
                          for i, key in ipairs(keys) do order[i] = key end
                          EllesmereUI.QoLExtrasSet("secondaryStatsOrder", order)
                          if EllesmereUI._applySecondaryStats then EllesmereUI._applySecondaryStats() end
                      end },
                    -- Class / custom swatch pair, the same convention as the
                    -- minimap border row: the active mode at full alpha, a
                    -- naming tooltip on each swatch.
                    { type = "multiswatch", label = "Tertiary Label Color",
                      disabled = function()
                          local hidden = EllesmereUI.QoLExtrasGet("secondaryStatsHidden")
                          return type(hidden) == "table"
                              and hidden.leech and hidden.avoidance and hidden.speed
                      end,
                      disabledTooltip = "a tertiary stat in Stats to Show",
                      swatches = {
                          { tooltip = "Class Color",
                            getValue = function()
                                local cc = EllesmereUI.GetClassColor(select(2, UnitClass("player")))
                                if cc then return cc.r, cc.g, cc.b end
                                return 1, 1, 1
                            end,
                            onClick = function() tsSetMode("class") end,
                            refreshAlpha = function() return tsMode() == "class" and 1 or 0.3 end },
                          { tooltip = "Custom Color",
                            getValue = function()
                                local c = EllesmereUI.QoLExtrasGet("tertiaryStatsColor")
                                if c then return c.r, c.g, c.b end
                                return 1, 1, 1
                            end,
                            setValue = function(r, g, b)
                                EllesmereUI.QoLExtrasSet("tertiaryStatsColor", { r = r, g = g, b = b }, EllesmereUI._applySecondaryStats)
                                EllesmereUI.QoLExtrasSet("tertiaryStatsColorMode", "custom")
                                if EllesmereUI._applySecondaryStats then EllesmereUI._applySecondaryStats() end
                            end,
                            -- First click switches to custom; a second opens the picker.
                            onClick = function(self, ...)
                                if tsMode() ~= "custom" then tsSetMode("custom") return end
                                if self._eabOrigClick then self._eabOrigClick(self, ...) end
                            end,
                            refreshAlpha = function() return tsMode() == "custom" and 1 or 0.3 end },
                      } },
                    scaleRow,
                }
            end
            cogBtn, cogShow = EllesmereUI.BuildInlineCog(leftRgn, {
                title = "Secondary Stats Settings",
                rows = cogRows,
                disabled = statsOff, disabledTooltip = "Secondary Stat Display",
            })

            -- Inline default + class + custom color swatches, following the
            -- minimap border's swatch-row convention: the active mode renders
            -- at full alpha, the others dimmed, each with a naming tooltip.
            -- While Secondary Stat Display is off every swatch dims flat and
            -- blocks its click.
            do
                local function ssMode()
                    local m = EllesmereUI.QoLExtrasGet("secondaryStatsColorMode")
                    if m then return m end
                    -- No mode saved: a stored color was in use, otherwise class
                    -- color -- the pre-mode default look.
                    return EllesmereUI.QoLExtrasGet("secondaryStatsColor") and "custom" or "class"
                end
                local function ssSetMode(v)
                    EllesmereUI.QoLExtrasSet("secondaryStatsColorMode", v)
                    if EllesmereUI._applySecondaryStats then EllesmereUI._applySecondaryStats() end
                    EllesmereUI:RefreshPage()
                end
                local function ModeAlpha(mode)
                    return function() return ssMode() == mode and 1 or 0.3 end
                end
                EllesmereUI.BuildInlineSwatches(leftRgn, {
                    -- Multicolored swatch (outermost): the per-stat palette, previewed
                    -- by its first hue (crit gold).
                    { tooltip = "Multicolored",
                      getValue = function() return 1, 209 / 255, 0 end,
                      setValue = function() end,
                      onClick = function() ssSetMode("palette") end,
                      refreshAlpha = ModeAlpha("palette") },
                    -- Class-color swatch: live player class color.
                    { tooltip = "Class Color",
                      getValue = function()
                          local cc = EllesmereUI.GetClassColor(select(2, UnitClass("player")))
                          if cc then return cc.r, cc.g, cc.b end
                          return 1, 1, 1
                      end,
                      setValue = function() end,
                      onClick = function() ssSetMode("class") end,
                      refreshAlpha = ModeAlpha("class") },
                    -- Custom swatch (nearest the cog): stored custom color. A
                    -- click switches to custom mode first; a second click opens the
                    -- picker (same two-step as the minimap border swatches).
                    { tooltip = "Custom Color",
                      getValue = function()
                          local c = EllesmereUI.QoLExtrasGet("secondaryStatsColor")
                          if c then return c.r, c.g, c.b end
                          return 1, 1, 1
                      end,
                      setValue = function(r, g, b)
                          EllesmereUI.QoLExtrasSet("secondaryStatsColor", { r = r, g = g, b = b }, EllesmereUI._applySecondaryStats)
                          EllesmereUI.QoLExtrasSet("secondaryStatsColorMode", "custom")
                          if EllesmereUI._applySecondaryStats then EllesmereUI._applySecondaryStats() end
                      end,
                      onClick = function(self)
                          if ssMode() ~= "custom" then ssSetMode("custom") return end
                          if self._eabOrigClick then self._eabOrigClick(self) end
                      end,
                      refreshAlpha = ModeAlpha("custom") },
                }, { disabled = statsOff, disabledTooltip = "Secondary Stat Display" })
            end
        end

        -- Auto-Accept Resurrection: right of Row 6, or its own row on WoW Forever, or in Row 4
        -- in a standalone.
        local resCfg = { type="toggle", text="Auto-Accept Resurrection",
            tooltip="Only from players out of combat. The cog adds combat resurrections.",
            getValue=function()
                return EllesmereUIDB and EllesmereUIDB.autoAcceptRes or false
            end,
            setValue=function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.autoAcceptRes = v
                if EllesmereUI._applyAutoAcceptRes then EllesmereUI._applyAutoAcceptRes() end
                EllesmereUI:RefreshPage()
            end }
        local function BuildResCog(rgn)
            EllesmereUI.BuildInlineCog(rgn, {
                title = "Auto-Accept Resurrection",
                rows = {
                    { type="toggle", label="Accept Combat Resurrections",
                      get=function()
                          return EllesmereUIDB and EllesmereUIDB.autoAcceptResCombat or false
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.autoAcceptResCombat = v
                      end },
                },
                gap = 9,
                disabled = function() return not (EllesmereUIDB and EllesmereUIDB.autoAcceptRes) end,
                disabledTooltip = "Auto-Accept Resurrection",
            })
        end

        -- Row 4: Rested Indicator (left; mirrored in the Unit Frames player
        -- EXTRAS, EllesmereUI.RestedIndicatorCfg) | Target Distance. The indicator is
        -- drawn by Unit Frames, which a standalone does not have: the section's last
        -- slot, Auto-Accept Resurrection, stands there instead.
        local restedShown = not EllesmereUI._IS_STANDALONE
        local restedRow
        restedRow, h = W:DualRow(parent, y,
            restedShown and EllesmereUI.RestedIndicatorCfg() or resCfg,
            { type="toggle", text="Target Distance (Range) Text",
              getValue=function()
                  return EllesmereUI.QoLExtrasGet("targetDistanceEnabled") or false
              end,
              setValue=function(v)
                  EllesmereUI.QoLExtrasSet("targetDistanceEnabled", v)
                  if EllesmereUI._applyTargetDistance then EllesmereUI._applyTargetDistance() end
                  EllesmereUI:RefreshPage()
              end }
        );  y = y - h

        -- Inline cog on Rested Indicator (left region): Anchor, Animated, Size, X/Y offsets
        if restedShown then EllesmereUI.BuildRestedIndicatorCog(restedRow._leftRegion)
        else BuildResCog(restedRow._leftRegion) end

        -- Target Distance settings cog (right slot of the Rested row)
        do
            local rgn = restedRow._rightRegion
            local function tdOff()
                return not EllesmereUI.QoLExtrasGet("targetDistanceEnabled")
            end

            local tdFormatValues = {
                range = "Range (30-35)",
                plus  = "Lower Bound (30+)",
                min   = "Minimum (30)",
            }
            local tdFormatOrder = { "range", "plus", "min" }
            local tdAlignValues = {
                LEFT   = "Left",
                CENTER = "Center",
                RIGHT  = "Right",
            }
            local tdAlignOrder = { "LEFT", "CENTER", "RIGHT" }

            EllesmereUI.BuildInlineCog(rgn, {
                title = "Target Distance Settings",
                minWidth = 280,
                rows = {
                    { type="dropdown", label="Format",
                      values=tdFormatValues, order=tdFormatOrder,
                      get=function()
                        local f = EllesmereUI.QoLExtrasGet("targetDistanceFormat")
                        if f == "plus" or f == "min" or f == "range" then return f end
                        return "range"
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("targetDistanceFormat", v)
                        if EllesmereUI._applyTargetDistanceFrame then EllesmereUI._applyTargetDistanceFrame() end
                      end },
                    { type="dropdown", label="Text Align",
                      values=tdAlignValues, order=tdAlignOrder,
                      get=function()
                        local a = EllesmereUI.QoLExtrasGet("targetDistanceAlign")
                        if a == "LEFT" or a == "CENTER" or a == "RIGHT" then return a end
                        return "CENTER"
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("targetDistanceAlign", v)
                        if EllesmereUI._applyTargetDistanceFrame then EllesmereUI._applyTargetDistanceFrame() end
                      end },
                    { type="slider", label="Text Size",
                      min=10, max=48, step=1,
                      get=function()
                        return EllesmereUI.QoLExtrasGet("targetDistanceTextSize") or 18
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("targetDistanceTextSize", v)
                        if EllesmereUI._applyTargetDistanceFrame then EllesmereUI._applyTargetDistanceFrame() end
                      end },
                    { type="dropdown", label="Frame Strata",
                      tooltip="Higher shows above other elements.",
                      values = EllesmereUI.FRAME_STRATA_LABELS,
                      order = EllesmereUI.FRAME_STRATA_ORDER_BASE,
                      get=function()
                        return EllesmereUI.QoLExtrasGet("targetDistanceStrata") or "HIGH"
                      end,
                      set=function(v)
                        EllesmereUI.QoLExtrasSet("targetDistanceStrata", v)
                        if EllesmereUI._applyTargetDistanceFrame then EllesmereUI._applyTargetDistanceFrame() end
                      end },
                },
                footer = { unlockKey = "EUI_TargetDistance" },
                gap = 9, disabled = tdOff, disabledTooltip = "Target Distance (Range) Text",
            })
        end

        -- Row 5: Environment Ping keybind (left) | Show Coordinates on Map (+ cog)
        local pingRow
        pingRow, h = W:DualRow(parent, y,
            { type="label", text="Environment Ping" },
            { type="toggle", text="Show Coordinates on Map",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.mapCoords or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.mapCoords = v
                  if EllesmereUI._applyMapCoords then EllesmereUI._applyMapCoords() end
                  EllesmereUI:RefreshPage()
              end }
        );  y = y - h
        -- Cog on Show Coordinates on Map (right region)
        do
            local function coordsOff()
                return not (EllesmereUIDB and EllesmereUIDB.mapCoords)
            end
            EllesmereUI.BuildInlineCog(pingRow._rightRegion, {
                title = "Map Coordinates Settings",
                rows = {
                    { type = "slider", label = "Text Size", min = 8, max = 24, step = 1,
                      get = function()
                          return (EllesmereUIDB and EllesmereUIDB.mapCoordsTextSize) or 12
                      end,
                      set = function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.mapCoordsTextSize = v
                          if EllesmereUI._applyMapCoords then EllesmereUI._applyMapCoords() end
                      end },
                },
                gap = 9, disabled = coordsOff, disabledTooltip = "Show Coordinates on Map",
            })
        end
        if not EllesmereUI._prebuilding then
            local rgn = pingRow._leftRegion
            local kbBtn, refresh = EllesmereUI.BuildKeybindButton(rgn, {
                w = 140, h = 30, font = 13, mouse = true,
                get = function() return EllesmereUIDB.envPingKey end,
                set = function(v)
                    -- The hold key cannot be the button it claims.
                    local base = v and v:match("[^%-]+$")
                    if base == "BUTTON1" or base == "BUTTON2" then return end
                    EllesmereUIDB.envPingKey = v
                    if EllesmereUI._applyEnvPing then EllesmereUI._applyEnvPing() end
                end,
                tooltip = "While held, left-click pings the environment only.", hint = true,
            })
            PP.Point(kbBtn, "RIGHT", rgn, "RIGHT", -20, 0)
            EllesmereUI.RegisterWidgetRefresh(refresh)
        end


        -- Row 6: Transparent World Map Sidebars (left) | Auto-Accept Resurrection. Not offered
        -- on WoW Forever: Forever Essentials has its own map background option there.
        if not EllesmereUI.IS_FOREVER then
            local sidebarsRow
            sidebarsRow, h = W:DualRow(parent, y,
                { type="toggle", text="Transparent World Map Sidebars",
                  getValue=function()
                      return EllesmereUIDB and EllesmereUIDB.mapSidebarsClear or false
                  end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.mapSidebarsClear = v
                      if EllesmereUI._applyMapSidebars then EllesmereUI._applyMapSidebars() end
                      EllesmereUI:RefreshPage()
                  end },
                restedShown and resCfg or EllesmereUI.BlankRowCfg()
            );  y = y - h
            if restedShown then BuildResCog(sidebarsRow._rightRegion) end
            -- Cog on Transparent World Map Sidebars (left region)
            do
                local function sidebarsOff()
                    return not (EllesmereUIDB and EllesmereUIDB.mapSidebarsClear)
                end
                EllesmereUI.BuildInlineCog(sidebarsRow._leftRegion, {
                    title = "World Map Sidebars Settings",
                    rows = {
                        { type = "slider", label = "Opacity", min = 0, max = 100, step = 5,
                          get = function()
                              return (EllesmereUIDB and EllesmereUIDB.mapSidebarsOpacity) or 0
                          end,
                          set = function(v)
                              if not EllesmereUIDB then EllesmereUIDB = {} end
                              EllesmereUIDB.mapSidebarsOpacity = v
                              if EllesmereUI._applyMapSidebars then EllesmereUI._applyMapSidebars() end
                          end },
                        { type = "toggle", label = "Click Through",
                          get = function()
                              return not (EllesmereUIDB and EllesmereUIDB.mapSidebarsClickThrough == false)
                          end,
                          set = function(v)
                              if not EllesmereUIDB then EllesmereUIDB = {} end
                              -- Stored only when off: unset reads as on.
                              if v then
                                  EllesmereUIDB.mapSidebarsClickThrough = nil
                              else
                                  EllesmereUIDB.mapSidebarsClickThrough = false
                              end
                              if EllesmereUI._applyMapSidebars then EllesmereUI._applyMapSidebars() end
                          end },
                    },
                    gap = 9, disabled = sidebarsOff, disabledTooltip = "Transparent World Map Sidebars",
                })
            end
        end

        -- Release Spirit Key | Auto Release in Battlegrounds (EllesmereUIQoL_ReleaseKey.lua).
        -- On WoW Forever the key stands right of Auto-Accept Resurrection, and
        -- Auto Release on a row of its own.
        do
            local function ApplyReleaseKey()
                if EllesmereUI._applyReleaseKey then EllesmereUI._applyReleaseKey() end
            end
            local releaseCfg = { type="dropdown", text="Release Spirit Key",
                tooltip="Release Spirit can only be clicked while you hold this key.",
                values={ NONE = "None", SHIFT = "Shift", CTRL = "Ctrl", ALT = "Alt" },
                order={ "NONE", "SHIFT", "CTRL", "ALT" },
                getValue=function() return EllesmereUIDB and EllesmereUIDB.releaseKey or "NONE" end,
                setValue=function(v)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    EllesmereUIDB.releaseKey = v ~= "NONE" and v or nil
                    ApplyReleaseKey()
                    EllesmereUI:RefreshPage()
                end }
            local autoCfg = { type="toggle", text="Auto Release in Battlegrounds",
                tooltip="Not while you can resurrect yourself, such as with a Soulstone.",
                getValue=function() return EllesmereUIDB and EllesmereUIDB.autoReleaseBG or false end,
                setValue=function(v)
                    if not EllesmereUIDB then EllesmereUIDB = {} end
                    EllesmereUIDB.autoReleaseBG = v
                    if EllesmereUI._applyAutoRelease then EllesmereUI._applyAutoRelease() end
                end }
            local ownRow = not (EllesmereUI.IS_FOREVER and restedShown)
            local releaseRow
            releaseRow, h = W:DualRow(parent, y, ownRow and releaseCfg or resCfg,
                ownRow and autoCfg or releaseCfg);  y = y - h
            if not ownRow then
                BuildResCog(releaseRow._leftRegion)
                _, h = W:DualRow(parent, y, autoCfg, EllesmereUI.BlankRowCfg());  y = y - h
            end
            local function Where(label, key, default, tooltip)
                return { type="toggle", label=label, tooltip=tooltip,
                    get=function()
                        local v = EllesmereUIDB and EllesmereUIDB[key]
                        if v == nil then return default end
                        return v
                    end,
                    set=function(v)
                        if not EllesmereUIDB then EllesmereUIDB = {} end
                        EllesmereUIDB[key] = v
                        ApplyReleaseKey()
                    end }
            end
            local releaseRgn = ownRow and releaseRow._leftRegion or releaseRow._rightRegion
            local function releaseOff() return not (EllesmereUIDB and EllesmereUIDB.releaseKey) end
            EllesmereUI.BuildInlineCog(releaseRgn, {
                title = "Release Spirit Key",
                rows = {
                    Where("In Raids", "releaseKeyRaid", true),
                    Where("In Dungeons", "releaseKeyDungeon", true),
                    Where("Everywhere Else", "releaseKeyElsewhere", false, "Never in arenas and battlegrounds."),
                },
                gap = 9,
                disabled = releaseOff,
                disabledTooltip = "Release Spirit Key",
            })
            EllesmereUI.BuildInlineSwatches(releaseRgn, { {
                tooltip = "Button Color",
                disabled = releaseOff,
                disabledTooltip = "Release Spirit Key",
                getValue = function() return EllesmereUI._releaseKeyColor() end,
                setValue = function(r, g, b)
                    EllesmereUIDB.releaseKeyColor = { r = r, g = g, b = b }
                    ApplyReleaseKey()
                end,
            } })
        end

        _, h = W:Spacer(parent, y, 20);  y = y - h

        ---------------------------------------------------------------------------
        --  CROSSHAIR
        ---------------------------------------------------------------------------
        _, h = W:SectionHeader(parent, "CROSSHAIR", y);  y = y - h

        -- Crosshair: per-profile live in the QoL DB (_ECL_AceDB.profile),
        -- with the account-wide EllesmereUIDB root as the inherited default.
        local function cdb() return _G._ECL_AceDB and _G._ECL_AceDB.profile end
        local function cget(k)
            local p = cdb()
            if p and p[k] ~= nil then return p[k] end
            return EllesmereUIDB and EllesmereUIDB[k]
        end
        local function cset(k, v)
            local p = cdb()
            if p then EllesmereUI._PickerKeys(p, nil, k); p[k] = v end
        end
        local function crosshairOff()
            return (cget("crosshairSize") or "None") == "None"
        end

        -- True when the effective thickness is custom (would display as
        -- "Custom" if enabled) -- i.e. H/V widths differ or don't match a preset.
        -- Checked regardless of None so a saved custom config can be restored.
        local function crosshairIsCustom()
            local P = EllesmereUI.CROSSHAIR_PRESETS
            local s = cget("crosshairSize")
            local sizeForBase = (s and s ~= "None" and s) or "Normal"
            local base = (P and (P[sizeForBase] or P.Normal)) or { width = 2 }
            local hw = cget("crosshairHWidth") or base.width
            local vw = cget("crosshairVWidth") or base.width
            if hw ~= vw then return true end
            if P then
                for _, p in pairs(P) do if p.width == hw then return false end end
            end
            return true
        end

        -- Row 1: Character Crosshair (left: dropdown + cog + swatch) | Visibility
        local crosshairRow
        crosshairRow, h = W:DualRow(parent, y,
            { type="dropdown", text="Character Crosshair",
              -- undoDeep: a preset pick also writes both widths. undoAfter: "Custom"
              -- replays before the size is put back, and the size sets an unset width.
              undoDeep=cdb, undoAfter=EllesmereUI._applyCrosshair,
              undoCogShallow=true, undoColorShallow=true,
              -- "Custom" is only selectable when a custom thickness is
              -- stored (re-evaluated each time the menu opens); otherwise it's
              -- greyed, since picking it would just produce a preset look.
              itemDisabled=function(v) return v == "custom" and not crosshairIsCustom() end,
			  itemDisabledTooltip=function(v)
				if v == "custom" then return "This option requires a custom thickness to be set." end
      		  end,
              -- The shown value is derived from the actual thickness: a preset name
              -- when the width matches one, otherwise "Custom". "Custom" is also
              -- selectable -- picking it re-enables using the user's stored values
              values={ ["None"]="None", ["Thin"]="Thin", ["Normal"]="Normal", ["Thick"]="Thick", ["custom"]="Custom" },
              order={ "None", "Thin", "Normal", "Thick", "custom" },
              getValue=function()
                local size = cget("crosshairSize") or "None"
                if size == "None" then return "None" end
                local P = EllesmereUI.CROSSHAIR_PRESETS
                local base = (P and (P[size] or P.Normal)) or { width = 2 }
                local hw = cget("crosshairHWidth") or base.width
                local vw = cget("crosshairVWidth") or base.width
                if hw == vw and P then
                    for name, p in pairs(P) do
                        if p.width == hw then return name end
                    end
                end
                return "custom"
              end,
              setValue=function(v)
                local p = cdb()
                if not p then return end
                p.crosshairSize = v
                -- Presets exist mainly for backwards compatibility. They stamp
                -- only the thickness baseline so Thin/Normal/Thick stay distinct
                -- and the cog reflects them. Length is not touched: it defaults
                -- to the preset length (40) only while unset, and once a user
                -- customises it, it persists across preset changes.
                local preset = EllesmereUI.CROSSHAIR_PRESETS and EllesmereUI.CROSSHAIR_PRESETS[v]
                if preset then
                    p.crosshairHWidth = preset.width
                    p.crosshairVWidth = preset.width
                end
                if EllesmereUI._applyCrosshair then EllesmereUI._applyCrosshair() end
                EllesmereUI:RefreshPage()
              end },
            { type="dropdown", text="Visibility",
              disabled=function() return crosshairOff() end,
              disabledTooltip="Enable the crosshair to set its visibility.", rawTooltip=true,
              -- Real control is a multi-select checkbox dropdown injected below;
              -- this placeholder just provides the labelled right-region slot.
              values={ ["_placeholder"]="..." }, order={ "_placeholder" },
              getValue=function() return "_placeholder" end,
              setValue=function() end }
        );  y = y - h

        -- Visibility: multi-select checkbox dropdown (Always / Combat / Instances),
        -- backed by the single crosshairVisibility string for backwards compat:
        --   always | combat | instances | instances_combat
        -- "Always" is the base state. Picking it
        -- clears the others; clearing both reverts to it.
        local function curVis() return cget("crosshairVisibility") or "always" end
        -- Compare Profiles: the one stored value, not three boxes that depend
        -- on each other (hidden build included).
        if EllesmereUI._comparePrebuild or not EllesmereUI._prebuilding then
            rawset(crosshairRow._rightRegion, "_cmpCfg", function() return { type = "dropdown", text = "Visibility",
                values = { always = "Always", combat = "Combat", instances = "Instances",
                    instances_combat = EllesmereUI.L("Instances") .. " + " .. EllesmereUI.L("Combat") },
                order = { "always", "combat", "instances", "instances_combat" },
                getValue = curVis,
                setValue = function(v)
                    cset("crosshairVisibility", v)
                    if EllesmereUI._applyCrosshair then EllesmereUI._applyCrosshair() end
                    EllesmereUI:RefreshPage()
                end } end)
        end
        if not EllesmereUI._prebuilding then
            local visRgn = crosshairRow._rightRegion
            if visRgn._control then visRgn._control:Hide() end

            local visItems = {
                { key = "always",    label = "Always" },
                { key = "combat",    label = "Combat",
                  tooltip = "Combine with Instances for instanced combat only." },
                { key = "instances", label = "Instances",
                  tooltip = "Combine with Combat for instanced combat only." },
            }
            local visCB, visCBRefresh = EllesmereUI.BuildVisOptsCBDropdown(
                visRgn, 200, visRgn:GetFrameLevel() + 2,
                visItems,
                function(k)
                    local v = curVis()
                    if k == "always"    then return v == "always" end
                    if k == "combat"    then return v == "combat" or v == "instances_combat" end
                    return v == "instances" or v == "instances_combat"
                end,
                function(k, on)
                    local v = curVis()
                    local combat    = (v == "combat" or v == "instances_combat")
                    local instances = (v == "instances" or v == "instances_combat")
                    if k == "always" then
                        if not on then return end  -- can't un-pick the base state directly
                        combat, instances = false, false
                    elseif k == "combat" then
                        combat = on
                    else
                        instances = on
                    end
                    local nv = "always"
                    if combat and instances then nv = "instances_combat"
                    elseif combat then nv = "combat"
                    elseif instances then nv = "instances" end
                    cset("crosshairVisibility", nv)
                    if EllesmereUI._applyCrosshair then EllesmereUI._applyCrosshair() end
                end, nil, nil, nil, nil, nil, { undo = true })
            PP.Point(visCB, "RIGHT", visRgn, "RIGHT", -20, 0)
            visRgn._control = visCB
            visRgn._lastInline = nil

            -- Disabled overlay: grey + block when the crosshair is off, matching
            -- the placeholder's disabled state.
            local visBlock = CreateFrame("Frame", nil, visCB)
            visBlock:SetAllPoints()
            visBlock:SetFrameLevel(visCB:GetFrameLevel() + 20)
            visBlock:EnableMouse(true)
            visBlock:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(visCB, "Enable the crosshair to set its visibility.")
            end)
            visBlock:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            local function visUpdateDisabled()
                if crosshairOff() then
                    visCB:SetAlpha(0.4); visBlock:Show()
                else
                    visCB:SetAlpha(1); visBlock:Hide()
                end
            end
            EllesmereUI.RegisterWidgetRefresh(visCBRefresh)
            EllesmereUI.RegisterWidgetRefresh(visUpdateDisabled)
            visUpdateDisabled()
        end

        -- Inline cog on the crosshair dropdown (left region) for expanded options
        do
            local leftRgn = crosshairRow._leftRegion
            local function chCogOff() return crosshairOff() end
            local function presetThick()
                local s = cget("crosshairSize")
                local P = EllesmereUI.CROSSHAIR_PRESETS
                local p = P and (P[s] or P.Normal)
                return (p and p.width) or 2
            end
            local function applyCH()
                if EllesmereUI._applyCrosshair then EllesmereUI._applyCrosshair() end
            end
            local function dbset(k, v)
                cset(k, v)
                applyCH()
            end
            -- Re-resolve the size dropdown's label so it shows "Custom" (or snaps
            -- back to a preset) live when the thickness is changed in this cog.
            local function refreshSizeLabel()
                local ctrl = crosshairRow._leftRegion and crosshairRow._leftRegion._control
                if ctrl and ctrl._refreshLabel then ctrl._refreshLabel() end
            end

            local chCogRows = {
                    { type="slider", label="H Length", min=1, max=500, step=1,
                      get=function() return cget("crosshairHLength") or 40 end,
                      set=function(v) dbset("crosshairHLength", v) end },
                    { type="slider", label="H Width", min=1, max=20, step=1,
                      get=function() return cget("crosshairHWidth") or presetThick() end,
                      set=function(v) dbset("crosshairHWidth", v); refreshSizeLabel() end },
                    { type="slider", label="V Length", min=1, max=500, step=1,
                      get=function() return cget("crosshairVLength") or 40 end,
                      set=function(v) dbset("crosshairVLength", v) end },
                    { type="slider", label="V Width", min=1, max=20, step=1,
                      get=function() return cget("crosshairVWidth") or presetThick() end,
                      set=function(v) dbset("crosshairVWidth", v); refreshSizeLabel() end },
                    { type="slider", label="Border", min=0, max=5, step=1,
                      get=function() return cget("crosshairBorderSize") or 0 end,
                      set=function(v) dbset("crosshairBorderSize", v) end },
                    { type="colorpicker", label="Border Color", hasAlpha=true,
                      get=function()
                          local bc = cget("crosshairBorderColor")
                          if bc then return bc.r, bc.g, bc.b, bc.a end
                          return 0, 0, 0, 1
                      end,
                      set=function(r, g, b, a)
                          cset("crosshairBorderColor", { r = r, g = g, b = b, a = a or 1 })
                          applyCH()
                      end },
                    { type="slider", label="X Offset", min=-200, max=200, step=1,
                      get=function() return cget("crosshairXOffset") or 0 end,
                      set=function(v) dbset("crosshairXOffset", v) end },
                    { type="slider", label="Y Offset", min=-200, max=200, step=1,
                      get=function() return cget("crosshairYOffset") or 0 end,
                      set=function(v) dbset("crosshairYOffset", v) end },
                    { type="dropdown", label="Frame Strata",
                      tooltip="Higher shows above other elements.",
                      values = EllesmereUI.FRAME_STRATA_LABELS,
                      order = EllesmereUI.FRAME_STRATA_ORDER_BASE,
                      get=function() return cget("crosshairStrata") or "MEDIUM" end,
                      set=function(v) dbset("crosshairStrata", v) end },
            }
            -- Holy Paladin uses a 40yd out-of-range cutoff by default; let
            -- paladins opt into a melee (5yd) cutoff. Shown only for Paladins.
            if select(2, UnitClass("player")) == "PALADIN" then
                chCogRows[#chCogRows + 1] = {
                    type="toggle", label="Show Melee Range for Hpal",
                    get=function() return cget("crosshairHpalMelee") == true end,
                    set=function(v)
                        cset("crosshairHpalMelee", v)
                        if EllesmereUI._RefreshCrosshairCutoffRange then EllesmereUI._RefreshCrosshairCutoffRange() end
                        applyCH()
                    end,
                }
            end

            EllesmereUI.BuildInlineCog(leftRgn, {
                title = "Crosshair Options",
                rows = chCogRows,
                gap = 9, disabled = chCogOff, disabledTooltip = "Character Crosshair",
            })
        end

        -- Inline color swatch on the crosshair dropdown (left region)
        local chSwGet = function()
            local c = cget("crosshairColor")
            if c then return c.r, c.g, c.b, c.a end
            return 1, 1, 1, 0.75
        end
        local chSwSet = function(r, g, b, a)
            cset("crosshairColor", { r = r, g = g, b = b, a = a or 1 })
            if EllesmereUI._applyCrosshair then EllesmereUI._applyCrosshair() end
        end
        EllesmereUI.PrebuildSwatchCapture(crosshairRow._leftRegion, chSwGet, chSwSet, true)
        if not EllesmereUI._prebuilding then
            local leftRgn = crosshairRow._leftRegion

            local chSwatch, chUpdateSwatch = EllesmereUI.BuildColorSwatch(leftRgn, leftRgn:GetFrameLevel() + 5, chSwGet, chSwSet, true, EllesmereUI.INLINE_SWATCH_SIZE)
            PP.Point(chSwatch, "RIGHT", leftRgn._lastInline or leftRgn._control, "LEFT", -8, 0)
            leftRgn._lastInline = chSwatch

            local chSwBlock = CreateFrame("Frame", nil, chSwatch)
            chSwBlock:SetAllPoints()
            chSwBlock:SetFrameLevel(chSwatch:GetFrameLevel() + 10)
            chSwBlock:EnableMouse(true)
            chSwBlock:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(chSwatch, EllesmereUI.DisabledTooltip("Character Crosshair"))
            end)
            chSwBlock:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

            EllesmereUI.RegisterWidgetRefresh(function()
                local off = crosshairOff()
                if off then
                    chSwatch:SetAlpha(0.3)
                    chSwBlock:Show()
                else
                    chSwatch:SetAlpha(1)
                    chSwBlock:Hide()
                end
                chUpdateSwatch()
            end)
            local chInitOff = crosshairOff()
            chSwatch:SetAlpha(chInitOff and 0.3 or 1)
            if chInitOff then chSwBlock:Show() else chSwBlock:Hide() end
        end

        -- Color Out of Range (toggle + inline color picker)
        local meleeRow
        meleeRow, h = W:DualRow(parent, y,
            { type="toggle", text="Color Out of Range",
              -- The label says what it does; the tip names the range in use.
              tooltip=function()
                  if EllesmereUI._getCrosshairCutoffRange then
                      local range = EllesmereUI._getCrosshairCutoffRange()
                      return EllesmereUI.Lf("Currently active range cutoff: %1$syd.", range)
                  end
                  local s = EllesmereUI.L("Changes the crosshair color when your current target is out of range.")
                  return s
              end,
              disabled=function() return crosshairOff() end,
              disabledTooltip="Enable the crosshair to use this option.", rawTooltip=true,
              getValue=function() return cget("crosshairMeleeColorEnabled") == true end,
              setValue=function(v)
                cset("crosshairMeleeColorEnabled", v)
                if EllesmereUI._applyCrosshair then EllesmereUI._applyCrosshair() end
                EllesmereUI:RefreshPage()
              end },
            { type="label", text="" }
        );  y = y - h
        -- Inline color swatch (disabled when toggle is off or crosshair is None)
        local mcGet = function()
            local c = cget("crosshairMeleeColor")
            if c then return c.r, c.g, c.b, c.a end
            return 1, 0, 0, 1
        end
        local mcSet = function(r, g, b, a)
            cset("crosshairMeleeColor", { r = r, g = g, b = b, a = a or 1 })
            if EllesmereUI._applyCrosshair then EllesmereUI._applyCrosshair() end
        end
        EllesmereUI.PrebuildSwatchCapture(meleeRow._leftRegion, mcGet, mcSet, true)
        if not EllesmereUI._prebuilding then
            local leftRgn = meleeRow._leftRegion
            local function meleeOff()
                return crosshairOff() or cget("crosshairMeleeColorEnabled") ~= true
            end
            local mcSwatch, mcUpdate = EllesmereUI.BuildColorSwatch(leftRgn, leftRgn:GetFrameLevel() + 5, mcGet, mcSet, true, EllesmereUI.INLINE_SWATCH_SIZE)
            PP.Point(mcSwatch, "RIGHT", leftRgn._control, "LEFT", -12, 0)
            leftRgn._lastInline = mcSwatch

            local mcBlock = CreateFrame("Frame", nil, mcSwatch)
            mcBlock:SetAllPoints()
            mcBlock:SetFrameLevel(mcSwatch:GetFrameLevel() + 10)
            mcBlock:EnableMouse(true)
            mcBlock:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(mcSwatch, EllesmereUI.DisabledTooltip("Color Out of Range"))
            end)
            mcBlock:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            EllesmereUI.RegisterWidgetRefresh(function()
                local off = meleeOff()
                mcSwatch:SetAlpha(off and 0.3 or 1)
                if off then mcBlock:Show() else mcBlock:Hide() end
                mcUpdate()
            end)
            local mcInitOff = meleeOff()
            mcSwatch:SetAlpha(mcInitOff and 0.3 or 1)
            if mcInitOff then mcBlock:Show() else mcBlock:Hide() end
        end

        _, h = W:Spacer(parent, y, 20);  y = y - h

        y = BuildSelfCombatTextSection(parent, y)
        _, h = W:Spacer(parent, y, 20);  y = y - h

        ---------------------------------------------------------------------------
        --  GROUP FINDER (INSTANCES on WoW Forever)
        ---------------------------------------------------------------------------
        _, h = W:SectionHeader(parent, EllesmereUI.IS_FOREVER and "INSTANCES" or "GROUP FINDER", y);  y = y - h

        -- Auto Insert Keystone | Announce Instance Reset, then Quick Signup |
        -- Persistent Signup Note, which Group Finder's settings page mirrors (the
        -- same account-wide switches). WoW Forever has no keystones and no premade
        -- group list, so only Announce Instance Reset is built there.
        local autoKeyCfg = { type="toggle", text="Auto Insert Keystone",
              getValue=function()
                  if not EllesmereUIDB then return true end
                  return EllesmereUIDB.autoInsertKeystone ~= false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.autoInsertKeystone = v
              end }
        local announceCfg = { type="toggle", text="Announce Instance Reset",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.instanceResetAnnounce or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.instanceResetAnnounce = v
                  if EllesmereUI._applyInstanceResetAnnounce then
                      EllesmereUI._applyInstanceResetAnnounce()
                  end
              end }
        local quickCfg = { type="toggle", text="Quick Signup",
              tooltip="Double-click a listing to sign up. Hold Shift to keep the dialog open.",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.quickSignup or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.quickSignup = v
                  EllesmereUI._applyQuickSignup()
              end }
        local persistCfg = { type="toggle", text="Persistent Signup Note",
              tooltip="Keeps a note you can copy into the Sign Up dialog.",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.persistSignupNote or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.persistSignupNote = v
                  EllesmereUI._applyPersistSignupNote()
                  EllesmereUI:RefreshPage()
              end }
        local noteRow
        if EllesmereUI.IS_FOREVER then
            _, h = W:DualRow(parent, y, announceCfg, EllesmereUI.BlankRowCfg());  y = y - h
        else
            _, h = W:DualRow(parent, y, autoKeyCfg, announceCfg);  y = y - h
            noteRow, h = W:DualRow(parent, y, quickCfg, persistCfg);  y = y - h
            _, h = W:DualRow(parent, y,
                { type="toggle", text="Keystone Window Buttons",
                  tooltip="Adds Ready Check and 10-second Countdown buttons to the keystone window.",
                  getValue=function()
                      return EllesmereUIDB and EllesmereUIDB.keystoneGroupButtons or false
                  end,
                  setValue=function(v)
                      if not EllesmereUIDB then EllesmereUIDB = {} end
                      EllesmereUIDB.keystoneGroupButtons = v
                      if EllesmereUI._applyKeystoneGroupButtons then
                          EllesmereUI._applyKeystoneGroupButtons()
                      end
                  end },
                EllesmereUI.BlankRowCfg());  y = y - h
        end

        if noteRow then
            local rightRgn = noteRow._rightRegion
            local function persistOff()
                return not (EllesmereUIDB and EllesmereUIDB.persistSignupNote)
            end

            EllesmereUI.BuildInlineCog(rightRgn, {
                gap = 9, tip = "Edit the saved signup note.",
                disabled = persistOff, disabledTooltip = "Persistent Signup Note",
                show = function()
                    EllesmereUI:ShowInputPopup({
                        title="Signup Note",
                        message="Saved between reloads and relogs. In Group Finder, choose Copy, press Ctrl+C, then Ctrl+V.",
                        placeholder="Enter signup note...",
                        initialText=EllesmereUI.GetPersistentSignupNote(),
                        maxLetters=63,
                        inputHeight=70,
                        multiline=true,
                        showCount=true,
                        allowEmpty=true,
                        confirmText="Save",
                        onConfirm=function(note)
                            EllesmereUI.SetPersistentSignupNote(note or "")
                        end,
                    })
                end,
            })
        end

        _, h = W:Spacer(parent, y, 20);  y = y - h

        ---------------------------------------------------------------------------
        --  UI
        ---------------------------------------------------------------------------
        _, h = W:SectionHeader(parent, "UI", y);  y = y - h

        _, h = W:DualRow(parent, y,
            { type="toggle", text="Hide Screenshot Status",
              getValue=function()
                  if not EllesmereUIDB then return true end
                  return EllesmereUIDB.hideScreenshotStatus ~= false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.hideScreenshotStatus = v
                  if EllesmereUI._applyScreenshotStatus then
                      EllesmereUI._applyScreenshotStatus()
                  end
              end },
            { type="toggle", text="Train All Button",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.trainAllButton or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.trainAllButton = v
                  if EllesmereUI._applyTrainAllButton then
                      EllesmereUI._applyTrainAllButton()
                  end
              end }
        );  y = y - h

        -- Auto Unwrap Collections | Auto Open Containers
        local autoOpenContainerRow
        autoOpenContainerRow, h = W:DualRow(parent, y,
            { type="toggle", text="Auto Unwrap Collections",
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.autoUnwrapCollections or false
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.autoUnwrapCollections = v
                  if EllesmereUI._applyAutoUnwrap then
                      EllesmereUI._applyAutoUnwrap()
                  end
              end },
            { type="toggle", text="Auto Open Containers",
              tooltip="Containers from the mailbox open after you close it.",
              getValue=function()
                  if not EllesmereUIDB then return false end
                  return EllesmereUIDB.autoOpenContainers == true
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.autoOpenContainers = v
                  if EllesmereUI._applyAutoOpenContainers then
                      EllesmereUI._applyAutoOpenContainers()
                  end
                  EllesmereUI:RefreshPage()
              end }
        );  y = y - h

        -- Cog on Auto Open Containers (right region)
        do
            local rightRgn = autoOpenContainerRow._rightRegion
            local function autoOpenContainerOff()
                return not (EllesmereUIDB and EllesmereUIDB.autoOpenContainers == true)
            end

            EllesmereUI.BuildInlineCog(rightRgn, {
                title = "Auto Open Containers Settings",
                rows = {
                    { type="toggle", label="Exclude Warbound Containers",
                      get=function()
                          if not EllesmereUIDB then return true end
                          return EllesmereUIDB.autoOpenContainersExcludeWarbound ~= false
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.autoOpenContainersExcludeWarbound = v
                      end },
                    { type="toggle", label="Hold Capped Artisan Payouts",
                      tooltip="Keeps Payouts closed while Shard of Dundun is capped.",
                      get=function()
                          return EllesmereUIDB
                              and EllesmereUIDB.autoOpenContainersHoldCappedArtisanPayouts == true
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.autoOpenContainersHoldCappedArtisanPayouts = v
                          if EllesmereUI._applyAutoOpenContainers then
                              EllesmereUI._applyAutoOpenContainers()
                          end
                      end },
                },
                gap = 9, disabled = autoOpenContainerOff, disabledTooltip = "Auto Open Containers",
            })
        end

        local function knownItemsOff()
            return not (EllesmereUIDB and EllesmereUIDB.tintKnownItems == true)
        end
        local knownItemsCfg = {
            type="toggle", text="Tint Known Items",
            tooltip="Colors recipes, mounts, toys, cosmetics and pets you already know or own, in bags, banks, vendors and the auction house.",
            getValue=function()
                return EllesmereUIDB and EllesmereUIDB.tintKnownItems == true
            end,
            setValue=function(v)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.tintKnownItems = v
                if EllesmereUI._applyTintKnownItems then EllesmereUI._applyTintKnownItems() end
                EllesmereUI:RefreshPage()
            end,
        }
        local knownItemsSwatch = { {
            tooltip = "Known Item Tint Color",
            disabled = knownItemsOff,
            disabledTooltip = "Tint Known Items",
            getValue = function() return EllesmereUI._GetKnownItemsColor() end,
            setValue = function(r, g, b)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.tintKnownItemsColor = { r = r, g = g, b = b }
                if EllesmereUI._applyTintKnownItemsColor then
                    EllesmereUI._applyTintKnownItemsColor()
                end
            end,
        } }

        -- Hide Unusable Item Tint: a checkbox dropdown over every recorded
        -- character (the parent's roster, as the Mail Alt List's Shown
        -- Characters: a header per realm, this one first). A checked
        -- character's bags and bank draw no red tint on items it cannot use
        -- (EllesmereUI_KnownItems.lua; Bags asks it). Greyed without Bags; a
        -- standalone of this module has no Bags, so the slot is not built there.
        local function bagsOff()
            return not (EllesmereUI._ModuleNS and EllesmereUI._ModuleNS.EllesmereUIBags)
        end
        local hideTintCfg = {
            type="dropdown", text="Hide Unusable Item Tint",
            tooltip="Characters whose bags and bank show no red tint on items they cannot use.",
            disabled=bagsOff, disabledTooltip="Bags",
            values={ __placeholder="..." }, order={ "__placeholder" },
            getValue=function() return "__placeholder" end, setValue=function() end,
        }
        local function hideTintChars()
            local list = {}
            for guid, c in pairs(EllesmereUI.Chars() or {}) do
                if type(c) == "table" and type(c.name) == "string" then
                    list[#list + 1] = { guid = guid, name = c.name, realm = c.realm or c.realmKey or "", class = c.class }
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
        local function hideTintItems()
            local items, lastRealm = {}, nil
            for _, e in ipairs(hideTintChars()) do
                if e.realm ~= lastRealm then
                    lastRealm = e.realm
                    items[#items + 1] = { isHeader = true, label = e.realm }
                end
                local c = EllesmereUI.GetClassColor(e.class)
                items[#items + 1] = { key = e.guid, label = EllesmereUI.HexColor(c.r, c.g, c.b) .. e.name .. "|r" }
            end
            return items
        end
        -- The checkbox dropdown in place of the row's placeholder; a long
        -- roster gets the search box.
        local function buildHideTintDropdown(rgn)
            if EllesmereUI._prebuilding then return end
            if rgn._control then rgn._control:Hide() end
            local dd, refresh = EllesmereUI.BuildVisOptsCBDropdown(rgn, 210, rgn:GetFrameLevel() + 2, hideTintItems,
                EllesmereUI._IsUnusableTintHidden, EllesmereUI._SetUnusableTintHidden, nil, 10,
                #hideTintChars() > 12, nil, nil,
                { undo = true, countLabel = true, disabled = bagsOff, disabledTooltip = "Bags" })
            EllesmereUI.PanelPP.Point(dd, "RIGHT", rgn, "RIGHT", -20, 0)
            rgn._control = dd
            rgn._lastInline = nil
            EllesmereUI.RegisterWidgetRefresh(refresh)
        end

        -- Bonus Roll Confirmation. Not offered on WoW Forever: no bonus rolls
        -- there, so the row is not built and the runtime block does not exist.
        if not EllesmereUI.IS_FOREVER then
        local bonusRollRow
        local function bonusRollConflict()
            return C_AddOns.IsAddOnLoaded("BonusRollConfirm")
        end
        bonusRollRow, h = W:DualRow(parent, y,
            { type="toggle", text=EllesmereUI.L("Bonus Roll Confirmation"),
              tooltip=EllesmereUI.L("Shows your loot specialization when confirming. The cog adds Pass."),
              disabled=bonusRollConflict,
              disabledTooltip=EllesmereUI.L("BonusRollConfirm is loaded and handles confirmation. Disable that addon and reload to use this feature."),
              rawTooltip=true,
              getValue=function()
                  return EllesmereUIDB and EllesmereUIDB.bonusRollConfirmation == true
              end,
              setValue=function(v)
                  if not EllesmereUIDB then EllesmereUIDB = {} end
                  EllesmereUIDB.bonusRollConfirmation = v
                  if EllesmereUI._applyBonusRollConfirmation then EllesmereUI._applyBonusRollConfirmation() end
                  EllesmereUI:RefreshPage()
              end },
            knownItemsCfg
        );  y = y - h
        do
            EllesmereUI.BuildInlineCog(bonusRollRow._leftRegion, {
                title = EllesmereUI.L("Bonus Roll Settings"),
                rows = {
                    { type="toggle", label=EllesmereUI.L("Only Confirm Roll"),
                      get=function()
                          return not EllesmereUIDB or EllesmereUIDB.bonusRollOnly ~= false
                      end,
                      set=function(v)
                          if not EllesmereUIDB then EllesmereUIDB = {} end
                          EllesmereUIDB.bonusRollOnly = v
                          if EllesmereUI._applyBonusRollConfirmation then EllesmereUI._applyBonusRollConfirmation() end
                      end },
                },
                gap = 9,
                disabled = function()
                    return bonusRollConflict() or not (EllesmereUIDB and EllesmereUIDB.bonusRollConfirmation)
                end,
                disabledTooltip = EllesmereUI.L("Bonus Roll Confirmation"),
            })
            EllesmereUI.BuildInlineSwatches(bonusRollRow._rightRegion, knownItemsSwatch)
        end
        if not EllesmereUI._IS_STANDALONE then
            local hideTintRow
            hideTintRow, h = W:DualRow(parent, y, hideTintCfg, EllesmereUI.BlankRowCfg());  y = y - h
            buildHideTintDropdown(hideTintRow._leftRegion)
        end
        else
            local hideTint = not EllesmereUI._IS_STANDALONE
            local knownItemsRow
            knownItemsRow, h = W:DualRow(parent, y, knownItemsCfg,
                hideTint and hideTintCfg or EllesmereUI.BlankRowCfg());  y = y - h
            EllesmereUI.BuildInlineSwatches(knownItemsRow._leftRegion, knownItemsSwatch)
            if hideTint then buildHideTintDropdown(knownItemsRow._rightRegion) end
        end -- not IS_FOREVER

        -- Keys, Logs & Brez sections live at the bottom of this page (the
        -- separate tab was retired to keep the tab bar at five pages).
        if _G._EUI_BuildAutoLoggingPage then
            _, h = W:Spacer(parent, y, 16);  y = y - h
            local alH = _G._EUI_BuildAutoLoggingPage(pageName, parent, y)
            if alH then y = y - alH end
        end

        return math.abs(y)
    end

    local pages = { PAGE_QOL, PAGE_RAIDTOOLS, PAGE_LOOT, PAGE_CURSOR, PAGE_SHIFTER, PAGE_MOVEMENT }
    -- No item upgrade system on WoW Forever: the Upgrader tab is not offered there
    -- (its resident file returns at load, so the page builder never exists either).
    if not EllesmereUI.IS_FOREVER then
        pages[#pages + 1] = PAGE_UPGCALC
    end
    local searchTerms = { "brez", "bres", "battle res", "combat res", "cursor", "macro", "fps", "logging", "combat log", "warcraft logs", "upgrade", "ilvl", "item level", "crest", "upgrade calculator", "upgrade tooltips", "tooltip", "shifter", "move", "drag", "position", "demodal", "drift", "combat alert", "enter combat", "leave combat", "in combat", "combat text", "combat notification", "transform", "transforms", "costume", "disguise", "chef's hat", "noggenfogger", "target distance", "distance to target", "range text", "yard", "yards", "movement", "mobility", "gap closer", "blink", "gateway", "warlock gateway", "control shard", "time spiral", "free movement", "raid tools", "raid", "pull timer", "pull", "ready check", "role check", "raid marker", "target marker", "world marker", "flare", "disband", "convert to raid", "countdown", "red tint", "unusable" }
    -- Terms for features WoW Forever does not have (the Battle Res indicator)
    -- are dropped there, so a sidebar search for them does not list this
    -- module; retail keeps the full list.
    if EllesmereUI.IS_FOREVER then
        local foreverDrop = { ["brez"] = true, ["bres"] = true, ["battle res"] = true, ["combat res"] = true }
        for i = #searchTerms, 1, -1 do
            if foreverDrop[searchTerms[i]] then table.remove(searchTerms, i) end
        end
        -- The Unspent Legacy Points alert exists only there.
        searchTerms[#searchTerms + 1] = "legacy"
        searchTerms[#searchTerms + 1] = "legacy points"
    else
        -- Transmog rolls are retail only.
        searchTerms[#searchTerms + 1] = "transmog"
    end
    -- The two terms of Hide Unusable Item Tint, a slot of the suite's page alone.
    if EllesmereUI._IS_STANDALONE then
        for i = #searchTerms, 1, -1 do
            if searchTerms[i] == "red tint" or searchTerms[i] == "unusable" then table.remove(searchTerms, i) end
        end
    end
    for _, term in ipairs({ "loot", "loot roll", "roll", "need", "greed", "item level", "item quality", "timer", "bop", "boe", "pass", "winner", "roll count" }) do
        searchTerms[#searchTerms + 1] = term
    end
    -- Compare Profiles' peek repaints the Loot Rolls header sample under the
    -- other profile (it skips itself while hidden). Never the on-screen samples.
    EllesmereUI._comparePreview = EllesmereUI._comparePreview or {}
    EllesmereUI._comparePreview.EllesmereUIQoL = function()
        local lr = EllesmereUI._LootRolls
        if lr and lr.RefreshPreview then lr.RefreshPreview() end
    end
    EllesmereUI:RegisterModule("EllesmereUIQoL", {
        title       = "Quality of Life",
        description = "Quality of life features and custom cursor.",
        pages       = pages,
        searchTerms = searchTerms,
        buildPage   = function(pageName, parent, yOffset)
            -- The Raid Tools settings preview ends when any OTHER QoL page
            -- builds (the CDM tracking-bars placeholder arrangement); window
            -- close and module switches are handled in the Raid Tools options
            -- file. Global Search's hidden pre-build never touches it.
            if pageName ~= PAGE_RAIDTOOLS and not EllesmereUI._prebuilding
               and _G._EUI_RaidTools_Preview then
                _G._EUI_RaidTools_Preview(false)
            end
            -- Likewise the Loot page's on-screen preview (its eye button).
            local lootRolls = EllesmereUI._LootRolls
            if pageName ~= PAGE_LOOT and not EllesmereUI._prebuilding
               and lootRolls and lootRolls.SamplesShown() then
                lootRolls.ShowSamples(false)
            end
            if pageName == PAGE_QOL then
                return BuildQoLPage(pageName, parent, yOffset)
            end
            if pageName == PAGE_CURSOR and _G._EBS_BuildCursorPage then
                return _G._EBS_BuildCursorPage(pageName, parent, yOffset)
            end
            if pageName == PAGE_UPGCALC and _G._EUI_BuildUpgradeCalcPage then
                return _G._EUI_BuildUpgradeCalcPage(pageName, parent, yOffset)
            end
            if pageName == PAGE_SHIFTER and _G._EUI_BuildShifterPage then
                return _G._EUI_BuildShifterPage(pageName, parent, yOffset)
            end
            if pageName == PAGE_MOVEMENT and _G._EUI_BuildMovementAlertPage then
                return _G._EUI_BuildMovementAlertPage(pageName, parent, yOffset)
            end
            if pageName == PAGE_RAIDTOOLS and _G._EUI_BuildRaidToolsPage then
                return _G._EUI_BuildRaidToolsPage(pageName, parent, yOffset)
            end
            if pageName == PAGE_LOOT and _G._EUI_BuildLootPage then
                return _G._EUI_BuildLootPage(pageName, parent, yOffset)
            end
        end,
        -- The Loot page's preview lives in the content header; declaring its
        -- builder makes a cached page whose header was dropped rebuild with it.
        getHeaderBuilder = function(pageName)
            if pageName == PAGE_LOOT then return _G._EUI_LootRollsHeaderBuilder end
        end,
        -- Cached pages are restored WITHOUT a rebuild, so buildPage never runs
        -- on the warm path -- reopening the window onto Raid Tools would leave
        -- its settings preview off without this (the CDM tracking-bars
        -- arrangement: mirror the flag on BOTH paths).
        onPageCacheRestore = function(pageName)
            if EllesmereUI._prebuilding then return end
            local lootRolls = EllesmereUI._LootRolls
            if pageName ~= PAGE_LOOT and lootRolls and lootRolls.SamplesShown() then
                lootRolls.ShowSamples(false)
            end
            if _G._EUI_RaidTools_Preview then
                _G._EUI_RaidTools_Preview(pageName == PAGE_RAIDTOOLS)
            end
        end,
        resetScope = "account",
        resetDisclaimer = EllesmereUI.IS_FOREVER and "The cursor, Movement Alert, Raid Tools and Loot Roll Frame are reset only in your current profile. On-screen displays such as the FPS Counter and Combat Alert are also reset in your other profiles, except for settings saved there. All other settings are shared by every profile and are reset for all of them."
            or "The cursor, Movement Alert, Raid Tools, Loot Roll Frame and Upgrader are reset only in your current profile. On-screen displays such as the FPS Counter and Combat Alert are also reset in your other profiles, except for settings saved there. All other settings are shared by every profile and are reset for all of them. This character's Upgrader queue is cleared too.",
        onReset = function()
            if EllesmereUIDB then
                EllesmereUIDB.hideBlizzardPartyFrame = false
                EllesmereUIDB.quickLoot = false
                EllesmereUIDB.autoGossip = false
                EllesmereUIDB.autoGossipShiftSkip = nil
                EllesmereUIDB.autoGossipDisableInstance = nil
                EllesmereUIDB.autoGossipIgnoreTrivial = nil
                EllesmereUIDB.dialogKeys = false
                EllesmereUIDB.dialogKeysKey = nil
                EllesmereUIDB.dialogKeysNumbers = nil
                EllesmereUIDB.dialogKeysPopups = nil
                EllesmereUIDB.dialogKeysPopupTypes = nil
                EllesmereUIDB.dialogKeysDeathPopups = nil
                EllesmereUIDB.dialogKeysCraft = nil
                EllesmereUIDB.releaseKey = nil
                EllesmereUIDB.releaseKeyRaid = nil
                EllesmereUIDB.releaseKeyDungeon = nil
                EllesmereUIDB.releaseKeyElsewhere = nil
                EllesmereUIDB.releaseKeyColor = nil
                EllesmereUIDB.autoReleaseBG = nil
                EllesmereUIDB.skipCinematics = false
                EllesmereUIDB.skipCinematicsAuto = false
                EllesmereUIDB.autoFillDelete = false
                EllesmereUIDB.autoInsertKeystone = nil
                EllesmereUIDB.keystoneGroupButtons = false
                EllesmereUIDB.instanceResetAnnounce = false
                EllesmereUIDB.instanceResetAnnounceMsg = ""
                EllesmereUIDB.quickSignup = false
                EllesmereUIDB.persistSignupNote = false
                EllesmereUIDB.signupNote = nil
                EllesmereUIDB.ahCurrentExpansion = false
                EllesmereUIDB.hideTalkingHead = false
                EllesmereUIDB.muteTalkingHead = nil
                EllesmereUIDB.hideScreenshotStatus = nil
                EllesmereUIDB.trainAllButton = false
                EllesmereUIDB.autoUnwrapCollections = false
                EllesmereUIDB.autoOpenContainers = false
                EllesmereUIDB.bonusRollConfirmation = false
                EllesmereUIDB.bonusRollOnly = true
                EllesmereUIDB.tintKnownItems = false
                EllesmereUIDB.tintKnownItemsColor = nil
                EllesmereUI._ClearUnusableTintHidden()
                EllesmereUIDB.autoOpenContainersExcludeWarbound = true
                EllesmereUIDB.autoOpenContainersHoldCappedArtisanPayouts = false
                EllesmereUIDB.autoRepairGuild = nil
                EllesmereUIDB.autoRepair = nil
                EllesmereUIDB.repairCoinIcons = nil
                EllesmereUIDB.autoSellJunk = nil
                EllesmereUIDB.blizzCDMSlash = nil
                EllesmereUIDB.fpsToggleKey = nil
                EllesmereUIDB.envPingKey = nil
                EllesmereUIDB.disableRightClickTarget = nil
                EllesmereUIDB.disableRightClickTargetAllyCombat = nil
                EllesmereUIDB.guildChatPrivacy = nil
                EllesmereUIDB.mapCoords = nil
                EllesmereUIDB.mapCoordsTextSize = nil
                -- Low Durability Warning
                EllesmereUIDB.repairWarning = nil
                EllesmereUIDB.durWarnThreshold = nil
                EllesmereUIDB.durWarnTextSize = nil
                EllesmereUIDB.durWarnColor = nil
                EllesmereUIDB.durWarnYOffset = nil
                EllesmereUIDB.durWarnPos = nil
                EllesmereUIDB.durWarnIgnoreThrown = nil
                EllesmereUIDB.shifterEnabled = false
                EllesmereUIDB.shifterNoShift = nil
                EllesmereUIDB.shifterLootUnlock = nil
                EllesmereUIDB.shifterLootHideOverlays = nil
                EllesmereUIDB.shifterTopBarUnlock = nil
                EllesmereUIDB.shifterTopBarHideOverlay = nil
                EllesmereUIDB.shifterBattlegroundUnlock = nil
                EllesmereUIDB.shifterBattlegroundHideOverlays = nil
                -- Every saved spot and zoom, once the switches above are off.
                EllesmereUI._ResetShifterPositions()
                EllesmereUIDB.hideErrorMessages = false
                EllesmereUIDB.hideTutorials = false
                -- Hands the tutorial CVars back before the reset's reload.
                if EllesmereUI._applyHideTutorials then EllesmereUI._applyHideTutorials() end
                EllesmereUIDB.hideLootHistory = false
                EllesmereUIDB.lootHistoryMode = nil
                EllesmereUIDB.lootHistoryDelay = nil
                if EllesmereUI._applyHideLootHistory then EllesmereUI._applyHideLootHistory() end
                -- Talking Head does not exist on WoW Forever.
                if EllesmereUI._applyHideTalkingHead then EllesmereUI._applyHideTalkingHead() end
                EllesmereUIDB.hideBanners = false
                EllesmereUIDB.hideAlertToasts = false
                EllesmereUIDB.hideAlertToastsLoot = nil
                EllesmereUIDB.hideAlertToastsAchievements = nil
                EllesmereUIDB.hideAlertToastsHousing = nil
                EllesmereUIDB.levelUpToast = nil
                if EllesmereUI._applyLevelUpToast then EllesmereUI._applyLevelUpToast() end
                EllesmereUIDB.announceGroupDeaths = false
                EllesmereUIDB.groupDeathTextSize = nil
                EllesmereUIDB.groupDeathRoleIcon = nil
                EllesmereUIDB.groupDeathAlertPos = nil
                EllesmereUIDB.groupDeathSound = nil      -- legacy boolean (pre-dropdown)
                EllesmereUIDB.groupDeathSoundKey = nil
                EllesmereUIDB.combatAlertEnabled = false
                EllesmereUIDB.combatAlertMode = nil
                EllesmereUIDB.combatAlertTextSize = nil
                EllesmereUIDB.combatAlertPos = nil
                EllesmereUIDB.combatAlertEnterText = nil
                EllesmereUIDB.combatAlertLeaveText = nil
                EllesmereUIDB.combatAlertEnterColor = nil
                EllesmereUIDB.combatAlertLeaveColor = nil
                EllesmereUIDB.combatAlertEnterUseClassColor = nil
                EllesmereUIDB.combatAlertLeaveUseClassColor = nil
                EllesmereUIDB.alertsPos = nil
                EllesmereUIDB.potionAlertEnabled = false
                EllesmereUIDB.potionAlertText = nil
                EllesmereUIDB.potionAlertTextSize = nil
                EllesmereUIDB.potionAlertColor = nil
                EllesmereUIDB.potionAlertUseClassColor = nil
                EllesmereUIDB.talentAlertEnabled = false
                EllesmereUIDB.talentAlertText = nil
                EllesmereUIDB.talentAlertTextSize = nil
                EllesmereUIDB.talentAlertColor = nil
                EllesmereUIDB.talentAlertUseClassColor = nil
                EllesmereUIDB.legacyAlertEnabled = false
                EllesmereUIDB.legacyAlertText = nil
                EllesmereUIDB.legacyAlertTextSize = nil
                EllesmereUIDB.legacyAlertColor = nil
                EllesmereUIDB.legacyAlertUseClassColor = nil
                EllesmereUIDB.targetDistanceEnabled = false
                EllesmereUIDB.targetDistanceFormat = nil
                EllesmereUIDB.targetDistanceAlign = nil
                EllesmereUIDB.targetDistanceAttach = nil
                EllesmereUIDB.targetDistanceOffsetX = nil
                EllesmereUIDB.targetDistanceOffsetY = nil
                EllesmereUIDB.targetDistanceTextSize = nil
                EllesmereUIDB.targetDistanceStrata = nil
                EllesmereUIDB.targetDistancePos = nil
                -- The on-screen elements follow profiles: this profile's own values go too,
                -- so it reads the cleared account-wide ones.
                for _, k in ipairs({
                    "targetDistanceEnabled", "targetDistanceFormat", "targetDistanceAlign",
                    "targetDistanceTextSize", "targetDistanceStrata", "targetDistancePos",
                    "announceGroupDeaths", "groupDeathTextSize", "groupDeathRoleIcon", "groupDeathAlertPos", "groupDeathSound",
                    "groupDeathSoundKey",
                    "combatAlertEnabled", "combatAlertMode", "combatAlertTextSize", "combatAlertPos",
                    "combatAlertEnterText", "combatAlertLeaveText", "combatAlertEnterColor", "combatAlertLeaveColor",
                    "combatAlertEnterUseClassColor", "combatAlertLeaveUseClassColor", "alertsPos",
                    "potionAlertEnabled", "potionAlertText", "potionAlertTextSize", "potionAlertColor",
                    "potionAlertUseClassColor",
                    "talentAlertEnabled", "talentAlertText", "talentAlertTextSize", "talentAlertColor",
                    "talentAlertUseClassColor",
                    "legacyAlertEnabled", "legacyAlertText", "legacyAlertTextSize", "legacyAlertColor",
                    "legacyAlertUseClassColor",
                    "repairWarning", "durWarnThreshold", "durWarnTextSize", "durWarnColor", "durWarnYOffset",
                    "durWarnPos", "durWarnIgnoreThrown",
                    "waypointArrow",
                }) do
                    EllesmereUI.QoLExtrasSet(k, nil)
                end
                -- FPS counter and Secondary Stats: this profile's values and the old
                -- account-wide ones it would fall back to.
                for _, k in ipairs({
                    "showFPS", "fpsTextSize", "fpsColorMode", "fpsColor", "fpsShowWorldMS", "fpsShowLocalMS",
                    "fpsHideLabel", "fpsAttachToStats", "fpsUpdateInterval", "fpsPos",
                    "showSecondaryStats", "coloredPercentages", "secondaryStatsAbbreviateLabels",
                    "showSecondaryStatsRaw", "showSecondaryStatsBoth", "secondaryStatsColorMode",
                    "secondaryStatsColor", "tertiaryStatsColorMode", "tertiaryStatsColor",
                    "secondaryStatsOrder", "secondaryStatsHidden", "secondaryStatsPos",
                }) do
                    EllesmereUIDB[k] = nil
                    EllesmereUI.QoLExtrasSet(k, nil)
                end
                -- Character Crosshair: the profile's values go with the cursor's below,
                -- these are the old account-wide ones it would fall back to.
                for k in pairs(EllesmereUIDB) do
                    if type(k) == "string" and k:find("^crosshair") then EllesmereUIDB[k] = nil end
                end
                -- Rested Indicator, the same way; Unit Frames' profile holds it.
                for _, k in ipairs({ "showRestedIndicator", "restedIndicatorAnchor", "restedIndicatorAnimated",
                    "restedIndicatorAnimatedSize", "restedIndicatorXOffset", "restedIndicatorYOffset" }) do
                    EllesmereUIDB[k] = nil
                    if EllesmereUI.RestedSet then EllesmereUI.RestedSet(k, nil) end
                end
                -- Lua Errors, in the Hide Blizzard Elements list
                EllesmereUIDB.suppressErrors = nil
                EllesmereUI.SyncScriptErrors()
                EllesmereUIDB.mapSidebarsClear = nil
                EllesmereUIDB.mapSidebarsOpacity = nil
                EllesmereUIDB.mapSidebarsClickThrough = nil
                EllesmereUIDB.autoAcceptRes = nil
                EllesmereUIDB.autoAcceptResCombat = nil
                if EllesmereUIDB.unlockAnchors then
                    EllesmereUIDB.unlockAnchors.EUI_TargetDistance = nil
                    EllesmereUIDB.unlockAnchors.EUI_CombatAlert = nil
                    EllesmereUIDB.unlockAnchors.EUI_BattleRes = nil
                    EllesmereUIDB.unlockAnchors.EUI_Bloodlust = nil
                    EllesmereUIDB.unlockAnchors.EUI_LootRolls = nil
                    EllesmereUIDB.unlockAnchors.EUI_WaypointArrow = nil
                    EllesmereUIDB.unlockAnchors.EUI_FPS = nil
                    EllesmereUIDB.unlockAnchors.EUI_SecondaryStats = nil
                    EllesmereUIDB.unlockAnchors.EUI_MovementAlert = nil
                    EllesmereUIDB.unlockAnchors.EUI_TimeSpiralAlert = nil
                    EllesmereUIDB.unlockAnchors.EUI_GatewayShardAlert = nil
                    EllesmereUIDB.unlockAnchors.EUI_RaidTools_Group = nil
                    EllesmereUIDB.unlockAnchors.EUI_RaidTools_Markers = nil
                    EllesmereUIDB.unlockAnchors.EUI_RaidTools_Compact = nil
                end
                EllesmereUIDB.hideTransforms = false
                EllesmereUIDB.hideTransformItems = nil
                -- The /keys popup, LFG Reminder, /way, /euipaste and Waypoint Arrow sections (the reset reloads).
                EllesmereUIDB.keystonePopup = nil
                EllesmereUIDB.teleportPrompt = nil
                EllesmereUIDB.waypointCmd = nil
                EllesmereUIDB.pasteCommands = nil
                EllesmereUIDB.waypointArrow = nil
            end
            EllesmereUIDB.autoLogging = nil
            if _G._EUI_ResetUpgradeCalc then _G._EUI_ResetUpgradeCalc() end
            if _G._EBS_ResetCursor then _G._EBS_ResetCursor() end
            -- Battle Res and Bloodlust do not exist on WoW Forever.
            if _G._EUI_BattleRes_Reset then _G._EUI_BattleRes_Reset() end
            -- The Loot Roll Frame, on both clients.
            if _G._EUI_LootRolls_Reset then _G._EUI_LootRolls_Reset() end
            EllesmereUI._ResetMovementAlert()
            _G._EUI_RaidTools_Reset()
            EllesmereUI._applyHideBlizzardPartyFrame()
            if EllesmereUI._applyBonusRollConfirmation then EllesmereUI._applyBonusRollConfirmation() end
            if EllesmereUI._applyTintKnownItems then EllesmereUI._applyTintKnownItems() end
            if EllesmereUI._applyHideErrorMessages then EllesmereUI._applyHideErrorMessages() end
            if EllesmereUI._applyAnnounceGroupDeaths then EllesmereUI._applyAnnounceGroupDeaths() end
            if EllesmereUI._applyCombatAlert then EllesmereUI._applyCombatAlert() end
            if EllesmereUI._applyPotionAlert then EllesmereUI._applyPotionAlert() end
            if EllesmereUI._applyTalentAlert then EllesmereUI._applyTalentAlert() end
            if EllesmereUI._applyLegacyAlert then EllesmereUI._applyLegacyAlert() end
            if EllesmereUI._applyTargetDistance then EllesmereUI._applyTargetDistance() end
            if EllesmereUI._applyHideTransforms then EllesmereUI._applyHideTransforms() end
            if EllesmereUI._applyQuickSignup then EllesmereUI._applyQuickSignup() end
            if EllesmereUI._applyPersistSignupNote then EllesmereUI._applyPersistSignupNote() end
            if EllesmereUI._applyQuickLoot then EllesmereUI._applyQuickLoot() end
            if EllesmereUI._applyAutoGossip then EllesmereUI._applyAutoGossip() end
            if EllesmereUI._applyDialogKeys then EllesmereUI._applyDialogKeys() end
            if EllesmereUI._applyReleaseKey then EllesmereUI._applyReleaseKey() end
            if EllesmereUI._applyAutoRelease then EllesmereUI._applyAutoRelease() end
            if EllesmereUI._applyInstanceResetAnnounce then EllesmereUI._applyInstanceResetAnnounce() end
            if EllesmereUI._applyKeystoneGroupButtons then EllesmereUI._applyKeystoneGroupButtons() end
            if EllesmereUI._applyAutoOpenContainers then EllesmereUI._applyAutoOpenContainers() end
            if EllesmereUI._ShutdownShifter then EllesmereUI._ShutdownShifter() end
            if _G._EUI_AutoLogging_Check then _G._EUI_AutoLogging_Check() end
            EllesmereUI._ModuleNS["EllesmereUIQoL"].SCT_Reset()
            EllesmereUI:InvalidatePageCache()
        end,
        -- Tears down Duration Warning, Raid Tools, Movement Alert, and Loot
        -- Roll previews on module switch (Movement Alert also stops its ticker).
        onModuleLeave = function()
            if EllesmereUI._durWarnHidePreview then EllesmereUI._durWarnHidePreview() end
            if _G._EUI_RaidTools_Preview then _G._EUI_RaidTools_Preview(false) end
            if EllesmereUI._MovementAlertPreview then EllesmereUI._MovementAlertPreview(false) end
            if EllesmereUI._LootRolls then EllesmereUI._LootRolls.ShowSamples(false) end
        end,
    })

    SLASH_EQOL1 = "/qol"
    SlashCmdList.EQOL = function()
        if InCombatLockdown and InCombatLockdown() then return end
        EllesmereUI:ShowModule("EllesmereUIQoL")
    end
end)
-- LoadOnDemand: this addon loads after PLAYER_LOGIN, so the event above will never fire; run the init now.
if IsLoggedIn() then initFrame:GetScript("OnEvent")(initFrame) end
