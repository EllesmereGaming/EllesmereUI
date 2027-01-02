if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_QoL_MovementAlert_Options.lua
--  Options page for Movement Alert (registered as a page under the
--  EllesmereUIQoL module by EUI_QoL_Options.lua). Builds four sections:
--    MOVEMENT COOLDOWN ALERT, TRACKED SPELLS, TIME SPIRAL, GATEWAY SHARD.
--  Position/size for all three on-screen trackers is controlled entirely
--  through EUI's Unlock Mode (registered in EllesmereUIQoL_MovementAlert.lua)
--  rather than in-page sliders, matching how Combat Alert/BattleRes work.
-------------------------------------------------------------------------------

if not EllesmereUI._ModuleNS["EllesmereUIQoL"] then return end  -- module disabled: no options page

-- Page reuse: frames this file builds go through the options frame pool
-- (EllesmereUI_FramePool.lua), which hands a kept page its previous build's
-- frames back reset to new; on any other parent it is the plain CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

local function DB()
    local fn = _G._EUI_MovementAlert_DB
    return fn and fn() or nil
end

local function MA()
    local d = DB()
    return d and d.profile and d.profile.movementAlert
end

local function Refresh()
    if EllesmereUI._applyMovementAlert then EllesmereUI._applyMovementAlert() end
    if EllesmereUI._applyTimeSpiral then EllesmereUI._applyTimeSpiral() end
    if EllesmereUI._applyGateway then EllesmereUI._applyGateway() end
    if EllesmereUI._UpdateMovementAlertEvents then EllesmereUI._UpdateMovementAlertEvents() end
    if EllesmereUI._CheckMovementCooldown then EllesmereUI._CheckMovementCooldown() end
    if EllesmereUI._CheckGatewayUsable then EllesmereUI._CheckGatewayUsable() end
end

-- The legacy stored "text" value displays and renders as text_dn (its old
-- duration-first default format) -- no migration, the getter maps it.
local DISPLAY_MODE_VALUES = {
    text_nd = "Text: Name Duration",
    text_dn = "Text: Duration Name",
    text_d  = "Text: Duration",
    icon    = "Icon",
    bar     = "Bar",
}
local DISPLAY_MODE_ORDER  = { "text_nd", "text_dn", "text_d", "icon", "bar" }

-- One-shot guard: the options-close hook that kills the movement preview is
-- registered on first page build, never per rebuild.
local _previewOnHideRegistered = false

local CLASS_ORDER = {
    "DEATHKNIGHT", "DEMONHUNTER", "DRUID", "EVOKER", "HUNTER",
    "MAGE", "MONK", "PALADIN", "PRIEST", "ROGUE",
    "SHAMAN", "WARLOCK", "WARRIOR",
}

-- Preset tracked spells for the checkbox grid: the castable mobility ids the tracker
-- (EllesmereUIQoL_MovementAlert.lua MOVEMENT_ABILITIES) actually polls, across ALL
-- classes/specs, curated against the raid-frame Buff Manager movement filter
-- (EllesmereUIRaidFrames\EUI_RaidFrames_BuffManager2.lua,
-- DEFAULT_FILTER_SPELLS.movement) for class coverage and alternate ids -- keep the
-- three tables in sync when mobility spells change. ids[1] is the primary (label +
-- checkbox state source); the rest are CASTABLE variant ids the tracker also polls
-- (talent replacements, form casts) whose override state follows the primary's checkbox
-- -- never aura-only ids, which the tracker cannot poll. Ids are never displayed; names
-- resolve live via GetSpellInfo.
local MOVEMENT_PRESETS = {
    { class = "DEATHKNIGHT", ids = { 48265 } },            -- Death's Advance
    { class = "DEATHKNIGHT", ids = { 212552 } },           -- Wraith Walk
    { class = "DEATHKNIGHT", ids = { 444347, 444010 } },   -- Death Charge (both ids share the name)
    { class = "DEMONHUNTER", ids = { 195072 } },           -- Fel Rush
    { class = "DEMONHUNTER", ids = { 189110 } },           -- Infernal Strike
    { class = "DEMONHUNTER", ids = { 1234796 } },
    { class = "DRUID", ids = { 102401, 102417 } },         -- Wild Charge
    { class = "DRUID", ids = { 1850 } },                   -- Dash
    { class = "DRUID", ids = { 252216 } },                 -- Tiger Dash
    { class = "DRUID", ids = { 106898, 77761, 77764 } },   -- Stampeding Roar (base + bear/cat form casts)
    { class = "EVOKER", ids = { 358267 } },                -- Hover
    { class = "HUNTER", ids = { 186257 } },                -- Aspect of the Cheetah
    { class = "HUNTER", ids = { 781 } },                   -- Disengage
    { class = "MAGE", ids = { 1953, 212653 } },            -- Blink / Shimmer
    { class = "MONK", ids = { 109132, 115008 } },          -- Roll / Chi Torpedo
    { class = "MONK", ids = { 119085 } },
    { class = "MONK", ids = { 361138 } },
    { class = "MONK", ids = { 101545 } },                  -- Flying Serpent Kick
    { class = "PALADIN", ids = { 190784 } },               -- Divine Steed
    { class = "PRIEST", ids = { 121536 } },                -- Angelic Feather
    { class = "PRIEST", ids = { 73325 } },                 -- Leap of Faith
    { class = "ROGUE", ids = { 2983 } },                   -- Sprint
    { class = "ROGUE", ids = { 36554 } },                  -- Shadowstep
    { class = "ROGUE", ids = { 195457 } },                 -- Grappling Hook
    { class = "SHAMAN", ids = { 79206 } },                 -- Spiritwalker's Grace
    { class = "SHAMAN", ids = { 192063 } },                -- Gust of Wind
    { class = "SHAMAN", ids = { 58875, 90328 } },          -- Spirit Walk
    { class = "WARLOCK", ids = { 48020 } },                -- Demonic Circle: Teleport
    { class = "WARLOCK", ids = { 111400 } },               -- Burning Rush (buff-active, ships unchecked)
    { class = "WARRIOR", ids = { 6544 } },                 -- Heroic Leap
}

-- Set of every preset id (all variants): any other id in ma.spellOverrides
-- is a user-added custom spell and gets its own deletable grid cell.
local MOVEMENT_PRESET_IDS = {}
for _, e in ipairs(MOVEMENT_PRESETS) do
    for _, id in ipairs(e.ids) do MOVEMENT_PRESET_IDS[id] = true end
end

-- Presets that default to unchecked (backend-owned set, shared so the grid
-- and the tracker read the same truth).
local MOVEMENT_DEFAULT_OFF = EllesmereUI._MovementDefaultOff or {}

-- Voices are enumerated live from C_VoiceChat rather than a static list --
-- availability varies by client/OS. Falls back to a single "Default" entry
-- (voiceID 0) if the API or voice list isn't available.
local function TTSVoiceDropdownValues()
    local values, order = { [0] = "Default" }, { 0 }
    if C_VoiceChat and C_VoiceChat.GetTtsVoices then
        local ok, voices = pcall(C_VoiceChat.GetTtsVoices)
        if ok and voices then
            for _, voice in ipairs(voices) do
                if voice.voiceID and voice.voiceID ~= 0 and voice.name then
                    values[voice.voiceID] = voice.name
                    order[#order + 1] = voice.voiceID
                end
            end
        end
    end
    values._menuOpts = {
        itemHeight = 26,
        maxTextWidthPct = 0.8,
        iconAtlas = function() return EllesmereUI.SOUND_ICON_ATLAS end,
        iconPressedAtlas = function() return EllesmereUI.SOUND_ICON_PRESSED_ATLAS end,
        iconOnClick = function(key)
            if C_VoiceChat and C_VoiceChat.SpeakText then
                pcall(C_VoiceChat.SpeakText, key, "This is a voice preview", 1, 100, true)
            end
        end,
        iconTooltip = function() return "Preview Voice" end,
    }
    return values, order
end

-------------------------------------------------------------------------------
--  "Add Spell" popup -- small modal for adding a custom tracked spell by ID,
--  styled after the CDM "Custom Buff ID" popup
--  (EllesmereUICooldownManager\EUI_CooldownManager_Options.lua).
-------------------------------------------------------------------------------
local addSpellPopup
local function ShowAddSpellPopup(onAdded)
    local PP = EllesmereUI.PanelPP
    local FONT = EllesmereUI._font or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"

    if not addSpellPopup then
        local dimmer = CreateFrame("Frame", nil, UIParent)
        dimmer:SetFrameStrata("FULLSCREEN_DIALOG")
        dimmer:SetAllPoints(UIParent)
        dimmer:EnableMouse(true)
        dimmer:Hide()
        local dimTex = dimmer:CreateTexture(nil, "BACKGROUND")
        dimTex:SetAllPoints(); dimTex:SetColorTexture(0, 0, 0, 0.25)

        local popup = CreateFrame("Frame", nil, dimmer)
        popup:SetSize(240, 150)
        popup:SetPoint("CENTER", EllesmereUI._mainFrame or UIParent, "CENTER", 0, 60)
        popup:SetFrameStrata("FULLSCREEN_DIALOG")
        popup:SetFrameLevel(dimmer:GetFrameLevel() + 10)
        popup:EnableMouse(true)
        local bg = popup:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(); bg:SetColorTexture(0.077, 0.068, 0.058, 1)
        EllesmereUI.MakeRoundedBorder(popup, 1, 1, 1, 0.15, bg)

        local title = popup:CreateFontString(nil, "OVERLAY")
        title:SetFont(FONT, 14, "")
        title:SetPoint("TOP", popup, "TOP", 0, -18)
        title:SetTextColor(1, 1, 1, 1)
        title:SetText(EllesmereUI.L("Add Spell"))

        local sidLbl = popup:CreateFontString(nil, "OVERLAY")
        sidLbl:SetFont(FONT, 11, "")
        sidLbl:SetPoint("TOPLEFT", popup, "TOPLEFT", 24, -52)
        sidLbl:SetTextColor(0.7, 0.7, 0.7, 1)
        sidLbl:SetText(EllesmereUI.L("Spell ID"))

        local sidBox = CreateFrame("EditBox", nil, popup)
        sidBox:SetSize(192, 28)
        sidBox:SetPoint("TOPLEFT", sidLbl, "BOTTOMLEFT", 0, -4)
        sidBox:SetAutoFocus(false)
        sidBox:SetNumeric(true)
        sidBox:SetMaxLetters(7)
        sidBox:SetFont(FONT, 13, "")
        sidBox:SetTextColor(1, 1, 1, 0.9)
        sidBox:SetJustifyH("LEFT")
        sidBox:SetTextInsets(6, 6, 0, 0)
        local sidBg = sidBox:CreateTexture(nil, "BACKGROUND")
        sidBg:SetAllPoints(); sidBg:SetColorTexture(0.060, 0.049, 0.037, 1)
        EllesmereUI.MakeRoundedBorder(sidBox, 1, 1, 1, 0.12, sidBg)
        popup._sidBox = sidBox

        local status = popup:CreateFontString(nil, "OVERLAY")
        status:SetFont(FONT, 11, "")
        status:SetPoint("TOP", sidBox, "BOTTOM", 0, -8)
        status:SetTextColor(1, 0.3, 0.3, 1)
        popup._status = status

        local ar, ag, ab = EllesmereUI.GetAccentColor()
        local addBtn = CreateFrame("Button", nil, popup)
        addBtn:SetSize(80, 26)
        addBtn:SetPoint("BOTTOM", popup, "BOTTOM", 0, 16)
        local addBg = addBtn:CreateTexture(nil, "BACKGROUND")
        addBg:SetAllPoints(); addBg:SetColorTexture(ar, ag, ab, 0.15)
        EllesmereUI.MakeRoundedBorder(addBtn, ar, ag, ab, 0.4, addBg)
        local addLbl = addBtn:CreateFontString(nil, "OVERLAY")
        addLbl:SetFont(FONT, 12, "")
        addLbl:SetPoint("CENTER")
        addLbl:SetTextColor(ar, ag, ab, 1)
        addLbl:SetText(EllesmereUI.L("Add"))

        local function TryAdd()
            local id = tonumber(sidBox:GetText())
            if not id or id <= 0 then
                popup._status:SetText(EllesmereUI.L("Enter a valid spell ID"))
                return
            end
            sidBox:SetText("")
            dimmer:Hide()
            if popup._onAdded then popup._onAdded(id) end
        end
        addBtn:SetScript("OnClick", TryAdd)
        sidBox:SetScript("OnEnterPressed", TryAdd)
        sidBox:SetScript("OnEscapePressed", function() dimmer:Hide() end)

        dimmer:SetScript("OnMouseDown", function(self)
            if not popup:IsMouseOver() then self:Hide() end
        end)

        EllesmereUI._ModalPopup(dimmer)
        popup._dimmer = dimmer
        addSpellPopup = popup
    end

    addSpellPopup._status:SetText("")
    addSpellPopup._sidBox:SetText("")
    addSpellPopup._onAdded = onAdded
    EllesmereUI._MarkPanelPrompt(addSpellPopup._dimmer)
    addSpellPopup._dimmer:Show()
    addSpellPopup._sidBox:SetFocus()
end

-------------------------------------------------------------------------------
--  "Custom Text" popup -- right-click on a tracked-spell grid cell. Sets the
--  text the Movement Cooldown Alert shows for that spell instead of the
--  ability name; empty text restores the ability name. Same styling as the
--  Add Spell popup above.
-------------------------------------------------------------------------------
local customTextPopup
local function ShowCustomTextPopup(titleText, initial, onSave)
    local PP = EllesmereUI.PanelPP
    local FONT = EllesmereUI._font or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"

    if not customTextPopup then
        local dimmer = CreateFrame("Frame", nil, UIParent)
        dimmer:SetFrameStrata("FULLSCREEN_DIALOG")
        dimmer:SetAllPoints(UIParent)
        dimmer:EnableMouse(true)
        dimmer:Hide()
        local dimTex = dimmer:CreateTexture(nil, "BACKGROUND")
        dimTex:SetAllPoints(); dimTex:SetColorTexture(0, 0, 0, 0.25)

        local popup = CreateFrame("Frame", nil, dimmer)
        popup:SetSize(260, 150)
        popup:SetPoint("CENTER", EllesmereUI._mainFrame or UIParent, "CENTER", 0, 60)
        popup:SetFrameStrata("FULLSCREEN_DIALOG")
        popup:SetFrameLevel(dimmer:GetFrameLevel() + 10)
        popup:EnableMouse(true)
        local bg = popup:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(); bg:SetColorTexture(0.077, 0.068, 0.058, 1)
        EllesmereUI.MakeRoundedBorder(popup, 1, 1, 1, 0.15, bg)

        local title = popup:CreateFontString(nil, "OVERLAY")
        title:SetFont(FONT, 14, "")
        title:SetPoint("TOP", popup, "TOP", 0, -18)
        title:SetTextColor(1, 1, 1, 1)
        popup._title = title

        local lbl = popup:CreateFontString(nil, "OVERLAY")
        lbl:SetFont(FONT, 11, "")
        lbl:SetPoint("TOPLEFT", popup, "TOPLEFT", 24, -52)
        lbl:SetTextColor(0.7, 0.7, 0.7, 1)
        lbl:SetText(EllesmereUI.L("Custom Alert Text (empty = ability name)"))

        local box = CreateFrame("EditBox", nil, popup)
        box:SetSize(212, 28)
        box:SetPoint("TOPLEFT", lbl, "BOTTOMLEFT", 0, -4)
        box:SetAutoFocus(false)
        box:SetMaxLetters(40)
        box:SetFont(FONT, 13, "")
        box:SetTextColor(1, 1, 1, 0.9)
        box:SetJustifyH("LEFT")
        box:SetTextInsets(6, 6, 0, 0)
        local boxBg = box:CreateTexture(nil, "BACKGROUND")
        boxBg:SetAllPoints(); boxBg:SetColorTexture(0.060, 0.049, 0.037, 1)
        EllesmereUI.MakeRoundedBorder(box, 1, 1, 1, 0.12, boxBg)
        popup._box = box

        local ar, ag, ab = EllesmereUI.GetAccentColor()
        local saveBtn = CreateFrame("Button", nil, popup)
        saveBtn:SetSize(80, 26)
        saveBtn:SetPoint("BOTTOM", popup, "BOTTOM", 0, 16)
        local saveBg = saveBtn:CreateTexture(nil, "BACKGROUND")
        saveBg:SetAllPoints(); saveBg:SetColorTexture(ar, ag, ab, 0.15)
        EllesmereUI.MakeRoundedBorder(saveBtn, ar, ag, ab, 0.4, saveBg)
        local saveLbl = saveBtn:CreateFontString(nil, "OVERLAY")
        saveLbl:SetFont(FONT, 12, "")
        saveLbl:SetPoint("CENTER")
        saveLbl:SetTextColor(ar, ag, ab, 1)
        saveLbl:SetText(EllesmereUI.L("Save"))

        local function Commit()
            dimmer:Hide()
            if popup._onSave then popup._onSave(popup._box:GetText() or "") end
        end
        saveBtn:SetScript("OnClick", Commit)
        box:SetScript("OnEnterPressed", Commit)
        box:SetScript("OnEscapePressed", function() dimmer:Hide() end)

        dimmer:SetScript("OnMouseDown", function(self)
            if not popup:IsMouseOver() then self:Hide() end
        end)

        EllesmereUI._ModalPopup(dimmer)
        popup._dimmer = dimmer
        customTextPopup = popup
    end

    customTextPopup._title:SetText(titleText or "")
    customTextPopup._box:SetText(initial or "")
    customTextPopup._onSave = onSave
    EllesmereUI._MarkPanelPrompt(customTextPopup._dimmer)
    customTextPopup._dimmer:Show()
    customTextPopup._box:SetFocus()
end

-------------------------------------------------------------------------------
--  Page builder
-------------------------------------------------------------------------------
local function BuildMovementAlertPage(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local FONT = EllesmereUI._font or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
    local EG = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }
    local ma = MA()
    if not ma then return 0 end
    -- Compare Profiles: the getters below read the other profile while it shows.
    EllesmereUI.CompareRebind(function() ma = MA() or ma end)
    local y = yOffset
    local _, h, hdr

    parent._showRowDivider = true

    _, h = W:Spacer(parent, y, 12);  y = y - h

    -- Activate / Deactivate Movement Preview -- centered wide button matching
    -- the Boss Frames preview button. Loops a fake cooldown through the real
    -- display path using all current settings; the backend self-terminates it
    -- on window close or page/module change (plus the OnHide hook below).
    local previewBtnLbl
    local function PreviewLabel()
        return (EllesmereUI._MovementAlertPreviewActive and EllesmereUI._MovementAlertPreviewActive())
            and EllesmereUI.L("Deactivate Movement Preview")
            or EllesmereUI.L("Activate Movement Preview")
    end
    local previewBtnFrame
    previewBtnFrame, h = W:WideButton(parent, PreviewLabel(), y, function()
        if not EllesmereUI._MovementAlertPreview then return end
        EllesmereUI._MovementAlertPreview(not EllesmereUI._MovementAlertPreviewActive())
        if previewBtnLbl then previewBtnLbl:SetText(PreviewLabel()) end
    end);  y = y - h
    if not EllesmereUI._prebuilding then
        -- The button the row was built with and its label, the SHOWN ones: a
        -- pooled row also holds the hidden children and regions an earlier
        -- dress left there, so the first child is not necessarily the button.
        local btn
        for _, c in ipairs({ previewBtnFrame:GetChildren() }) do
            if c:IsShown() and c:IsObjectType("Button") then btn = c; break end
        end
        if btn then
            for _, rgn in ipairs({ btn:GetRegions() }) do
                if rgn:IsShown() and rgn:IsObjectType("FontString") and rgn:GetText() then
                    previewBtnLbl = rgn; break
                end
            end
        end
        -- Keep the label truthful if the preview self-terminated meanwhile.
        EllesmereUI.RegisterWidgetRefresh(function()
            if previewBtnLbl then previewBtnLbl:SetText(PreviewLabel()) end
        end)
    end
    if not _previewOnHideRegistered and EllesmereUI.RegisterOnHide then
        _previewOnHideRegistered = true
        EllesmereUI:RegisterOnHide(function()
            if EllesmereUI._MovementAlertPreview and EllesmereUI._MovementAlertPreviewActive
                and EllesmereUI._MovementAlertPreviewActive() then
                EllesmereUI._MovementAlertPreview(false)
            end
        end)
    end

    _, h = W:Spacer(parent, y, 8);  y = y - h

    -------------------------------------------------------------------------
    --  MOVEMENT COOLDOWN ALERT
    -------------------------------------------------------------------------
    hdr, h = W:SectionHeader(parent, "MOVEMENT COOLDOWN ALERT", y);  y = y - h

    -- Off = no class checked at all (enabledClasses nil), the Totem Bar
    -- convention -- the page stays configurable while ANY class is checked;
    -- the backend additionally gates runtime on the player's own class.
    local function maOff() return not ma.enabledClasses end
    EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EUI_MovementAlert", disabled = maOff, disabledTooltip = "Select a class above", rawTooltip = true })

    local enableRow
    enableRow, h = W:DualRow(parent, y,
        { type="label", text="Enable Movement Alerts",
          tooltip="Nothing checked turns the feature off." },
        { type="toggle", text="Combat Only",
          disabled=maOff, disabledTooltip="Select a class above", rawTooltip=true,
          getValue=function() return ma.combatOnly == true end,
          setValue=function(v) ma.combatOnly = v; Refresh() end }
    );  y = y - h

    -- Enabled-classes checkbox dropdown (same widget/storage convention as
    -- the Resource Bars Totem Bar): nothing checked = zero-cost disabled.
    local classItems = {}
    for _, cf in ipairs(CLASS_ORDER) do
        -- WoW Forever lists only the classes it has.
        if not EllesmereUI.IS_FOREVER or EllesmereUI.FOREVER_CLASS_SPEC[cf] then
            local color = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cf]
            local name = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cf])
                or (cf:sub(1, 1):upper() .. cf:sub(2):lower())
            local hex = color and color.colorStr or "ffffffff"
            classItems[#classItems + 1] = { key = cf, label = "|c" .. hex .. name .. "|r" }
        end
    end
    local function ClassOn(key)
        return ma.enabledClasses and ma.enabledClasses[key] or false
    end
    -- Compare Profiles reads the boxes, hidden build included.
    EllesmereUI.CompareCheckItems(enableRow._leftRegion, "Enable Movement Alerts", classItems, ClassOn)
    if not EllesmereUI._prebuilding then
        local leftRgn = enableRow._leftRegion
        local cbDD, cbDDRefresh
        cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            leftRgn, 210, leftRgn:GetFrameLevel() + 2,
            classItems,
            ClassOn,
            function(key, v)
                -- Zero classes checked collapses the set back to nil, which is THE
                -- disabled state: the backend's MovementEnabled() gate drops every
                -- event/cache/poll, same as the old master toggle being off.
                if not ma.enabledClasses then ma.enabledClasses = {} end
                ma.enabledClasses[key] = v or nil
                if not next(ma.enabledClasses) then ma.enabledClasses = nil end
                local ddMenu = cbDD._ddMenu
                if ddMenu then
                    for _, sf in ipairs({ ddMenu:GetChildren() }) do
                        local sc = sf.GetScrollChild and sf:GetScrollChild()
                        if sc then
                            for _, row in ipairs({ sc:GetChildren() }) do
                                if row._updateCheck then row._updateCheck() end
                            end
                        end
                    end
                end
                if EllesmereUI._UpdateMovementAlertEvents then EllesmereUI._UpdateMovementAlertEvents() end
                Refresh()
                EllesmereUI:RefreshPage()
            end, nil, 8, false, nil, nil, { undo = true })
        PP.Point(cbDD, "RIGHT", leftRgn, "RIGHT", -20, 0)
        leftRgn._control = cbDD
        EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
    end

    -- Display/alert settings as page rows (moved out of the old cog popup):
    -- every slot keeps the exact profile keys and side-effects the popup rows had;
    -- RefreshPage() is added only where a value gates another widget's disabled state.
    local sndValues, sndOrder = EllesmereUI.BuildSoundDropdownValues()
    local ttsValues, ttsOrder = TTSVoiceDropdownValues()

    -- Bar texture dropdown: identical catalog + SharedMedia merge +
    -- texture-preview rows as the CDM Tracking Bars "Bar Texture" dropdown.
    local barTexValues, barTexOrder = {}, {}
    do
        local mt = EllesmereUI._MovementBarTextures
        if mt then
            EllesmereUI.AppendSharedMediaTextures(mt.names, mt.order, nil, mt.lookup)
            for _, key in ipairs(mt.order) do
                if key ~= "---" then barTexValues[key] = mt.names[key] or key end
                barTexOrder[#barTexOrder + 1] = key
            end
            barTexValues._menuOpts = {
                itemHeight = 28,
                background = function(key) return mt.lookup[key] end,
            }
        end
    end
    -- Movement's voice dropdown doubles as the TTS enable: prepend "None"
    -- (the default) to this section's copy of the voice list and skip the
    -- preview icon for it. (Time Spiral/Gateway build their own copies.)
    ttsValues.NONE = "None"
    table.insert(ttsOrder, 1, "NONE")
    do
        local mo = ttsValues._menuOpts
        local origAtlas, origPressed, origClick = mo.iconAtlas, mo.iconPressedAtlas, mo.iconOnClick
        mo.iconAtlas = function(key)
            if key == "NONE" then return nil end
            return origAtlas and origAtlas(key)
        end
        mo.iconPressedAtlas = function(key)
            if key == "NONE" then return nil end
            return origPressed and origPressed(key)
        end
        mo.iconOnClick = function(key)
            if key == "NONE" then return end
            if origClick then origClick(key) end
        end
    end

    -- Text modes come in three fixed arrangements (the old free-form Text
    -- Format input is gone); the legacy stored "text" value maps to the
    -- duration-first arrangement it used to render.
    local function DMIsText()
        local v = ma.displayMode or "text"
        return v == "text" or v == "text_nd" or v == "text_dn" or v == "text_d"
    end
    local function DMSwatchesDisabled()
        return maOff() or ma.displayMode == "icon"
    end

    local dmRow
    dmRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Display Mode", values=DISPLAY_MODE_VALUES, order=DISPLAY_MODE_ORDER,
          disabled=maOff, disabledTooltip="Select a class above", rawTooltip=true,
          undoDeep=function() return ma end, undoCogShallow=true, undoColorShallow=true, undoAfter=Refresh,
          getValue=function()
              local v = ma.displayMode or "text"
              if v == "text" then v = "text_dn" end
              return v
          end,
          setValue=function(v)
              local wasText = DMIsText()
              ma.displayMode = v
              -- Crossing the text <-> bar/icon boundary re-seeds Text Size
              -- to that family's default (text 24, bar/icon 12).
              local isText = (v == "text_nd" or v == "text_dn" or v == "text_d")
              if wasText ~= isText then ma.textSize = isText and 24 or 12 end
              Refresh(); EllesmereUI:RefreshPage()
          end },
        { type="dropdown", text="Bar Texture", values=barTexValues, order=barTexOrder,
          disabled=function() return maOff() or ma.displayMode ~= "bar" end,
          disabledTooltip="Requires Bar display mode", rawTooltip=true,
          getValue=function() return ma.barTexture or "none" end,
          setValue=function(v) ma.barTexture = v; Refresh() end }
    );  y = y - h

    -- Bar settings cog on the Bar Texture slot: Show Icon on Bar lives here.
    do
        local rgn = dmRow._rightRegion
        local function BarCogOff() return maOff() or ma.displayMode ~= "bar" end
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Bar Settings",
            rows = {
                { type="toggle", label="Show Icon on Bar",
                  get=function() return ma.barShowIcon ~= false end,
                  set=function(v) ma.barShowIcon = v; Refresh() end },
                { type="toggle", label="Show Duration Text",
                  get=function() return ma.barShowDuration ~= false end,
                  set=function(v) ma.barShowDuration = v; Refresh() end },
            },
            gap = 9, disabled = BarCogOff, disabledTooltip = "Requires Bar display mode", rawTooltip = true,
        })
    end

    -- Inline controls on the Display Mode slot, mirroring the Unit Frames
    -- Health Bar Left/Right Text rows: dropdown at the right, then the
    -- resize cog, then the Custom + Class color swatch pair. The swatches
    -- (the Use Class Color replacement) only apply to Text and Bar modes.
    do
        local leftRgn = dmRow._leftRegion

        -- Resize cog (nearest the control): Text Size / Icon Size, each gated to its mode.
        EllesmereUI.BuildInlineCog(leftRgn, {
            title = "Display Size",
            rows = {
                -- Never disabled: sizes the free text, the bar's number, and
                -- the icon's countdown numbers alike. Re-seeded on text <->
                -- bar/icon display mode switches (24 / 12).
                { type="slider", label="Text Size", min=8, max=72, step=1,
                  get=function() return ma.textSize or 24 end,
                  set=function(v) ma.textSize = v; Refresh() end },
                { type="slider", label="Icon Size", min=16, max=128, step=1,
                  disabled=function() return ma.displayMode ~= "icon" end,
                  disabledTooltip="Requires the Icon display mode", rawTooltip=true,
                  get=function() return ma.iconSize or 40 end,
                  set=function(v) ma.iconSize = v; Refresh() end },
                -- View over the old numeric precision key: on = 1 decimal,
                -- off = whole seconds.
                { type="toggle", label="Show Decimal",
                  disabled=function() return ma.displayMode == "icon" end,
                  disabledTooltip="Not used in Icon display mode", rawTooltip=true,
                  -- tonumber guard: an older numeric-input build could store
                  -- precision as a string ("1"), and `"1" > 0` is a hard error
                  -- in Lua 5.1 -- it would throw here before set could run, so
                  -- the toggle silently did nothing until a value was written.
                  get=function() return (tonumber(ma.precision) or 1) > 0 end,
                  set=function(v) ma.precision = v and 1 or 0; Refresh() end },
            },
            gap = 9, disabled = maOff, disabledTooltip = "Select an Enabled Class", rawTooltip = true,
        })

        -- Custom Colored (left) opens the picker; clicking it while class color is
        -- active switches back to custom first. Class Colored sits nearest the cog.
        EllesmereUI.BuildInlineSwatches(leftRgn, {
            { tooltip = "Custom Colored",
              getValue = function() return ma.textColorR or 1, ma.textColorG or 1, ma.textColorB or 1 end,
              setValue = function(r, g, b) ma.textColorR, ma.textColorG, ma.textColorB = r, g, b; Refresh() end,
              onClick = function(self)
                  if DMSwatchesDisabled() then return end
                  if ma.textColorUseClass then
                      ma.textColorUseClass = false; Refresh(); EllesmereUI:RefreshPage(); return
                  end
                  if self._eabOrigClick then self._eabOrigClick(self) end
              end,
              refreshAlpha = function()
                  return (DMSwatchesDisabled() or ma.textColorUseClass == true) and 0.3 or 1
              end },
            { tooltip = "Class Colored",
              getValue = function()
                  local _, classFile = UnitClass("player")
                  local cc = classFile and EllesmereUI.GetClassColor(classFile)
                  if cc then return cc.r, cc.g, cc.b end
                  return 1, 1, 1
              end,
              setValue = function() end,
              onClick = function()
                  if DMSwatchesDisabled() then return end
                  ma.textColorUseClass = true; Refresh(); EllesmereUI:RefreshPage()
              end,
              refreshAlpha = function()
                  return (ma.textColorUseClass == true and not DMSwatchesDisabled()) and 1 or 0.3
              end },
        })
    end

    -- TTS Voice doubles as the TTS enable ("None" = off, the default) -- a
    -- view over the old maTtsEnabled/maTtsVoiceID keys. It speaks the
    -- ability name (or its per-spell Custom Text); volume lives in the cog.
    local ttsRow
    ttsRow, h = W:DualRow(parent, y,
        { type="dropdown", text="Sound", values=sndValues, order=sndOrder,
          disabled=function() return maOff() or ma.maTtsEnabled == true end,
          disabledTooltip="Text-to-Speech is enabled and takes priority over Sound.", rawTooltip=true,
          getValue=function() return ma.maSoundKey or "none" end,
          setValue=function(v) ma.maSoundKey = v end },
        { type="dropdown", text="TTS Voice", values=ttsValues, order=ttsOrder,
          tooltip="Speaks the ability name once when it comes off cooldown.",
          disabled=maOff, disabledTooltip="Select a class above", rawTooltip=true,
          getValue=function()
              if not ma.maTtsEnabled then return "NONE" end
              return ma.maTtsVoiceID or 0
          end,
          setValue=function(v)
              if v == "NONE" then
                  ma.maTtsEnabled = false
              else
                  ma.maTtsEnabled = true
                  ma.maTtsVoiceID = v
              end
              EllesmereUI:RefreshPage()
          end }
    );  y = y - h

    do
        local leftRgn = ttsRow._rightRegion
        local function TtsCogOff() return maOff() or not ma.maTtsEnabled end
        EllesmereUI.BuildInlineCog(leftRgn, {
            title = "Text-to-Speech Settings",
            rows = {
                { type="slider", label="TTS Volume", min=0, max=100, step=5,
                  get=function() return ma.maTtsVolume or 100 end,
                  set=function(v) ma.maTtsVolume = v end },
            },
            gap = 9, disabled = TtsCogOff, disabledTooltip = "Select a TTS Voice", rawTooltip = true,
        })
    end

    _, h = W:Spacer(parent, y, 16);  y = y - h

    -------------------------------------------------------------------------
    --  TRACKED SPELLS
    -------------------------------------------------------------------------
    _, h = W:SectionHeader(parent, "TRACKED SPELLS", y);  y = y - h
    y = y - 6

    -- 4-column checkbox grid (same visual system as the AuraBuffReminders Auras
    -- section): class-colored spell name left, checkbox right, no ids. Lists every
    -- class's mobility spells (not just the player's), then any user-added spells
    -- (deletable via the X icon), then the + Add Spell button in the next free slot.
    -- Adds/removes rebuild the page so cells always re-flow sequentially with no gaps.
    do
        local GRID_COLS     = 4
        local GRID_ROW_H    = 50
        local GRID_BOX_SZ   = 18
        local GRID_PAD      = EllesmereUI.CONTENT_PAD or 16
        local GRID_SIDE_PAD = 20
        local playerClass = select(2, UnitClass("player"))
        if not ma.spellOverrides then ma.spellOverrides = {} end
        -- (Compare Profiles reads a profile that may hold no list yet)
        local function OverrideOf(id) return ma.spellOverrides and ma.spellOverrides[id] end

        local function GridChanged()
            if EllesmereUI._RebuildMovementSpellLookup then EllesmereUI._RebuildMovementSpellLookup() end
            if EllesmereUI._CacheMovementSpells then EllesmereUI._CacheMovementSpells() end
            Refresh()
        end

        -- One grid edit (fn writes only the saved spells) as one undo step
        -- named label; the tracker re-reads them after an undo or redo.
        local function SpellStep(label, fn)
            EllesmereUI._UndoDo(parent, label, nil, MA, GridChanged, fn)
        end

        -- Cell list: presets (all classes), then customs, then the add cell.
        local items = {}
        local byClassName = {}
        for _, preset in ipairs(MOVEMENT_PRESETS) do
            local primary = preset.ids[1]
            local info = C_Spell and C_Spell.GetSpellInfo(primary)
            -- WoW Forever: 781 is vanilla's threat drop, not a movement spell, and
            -- the tracker skips it there; it stays a preset id so a saved override
            -- is never shown as a custom cell. Classes Forever does not have list
            -- no presets there.
            local fvSkip = EllesmereUI.IS_FOREVER
                and (primary == 781 or not EllesmereUI.FOREVER_CLASS_SPEC[preset.class])
            if info and info.name and not fvSkip then
                local dupKey = preset.class .. ":" .. info.name
                local existing = byClassName[dupKey]
                if existing then
                    -- Same display name within a class (Blizzard splits some
                    -- abilities across ids): fold into the earlier cell so
                    -- one checkbox governs every id and no name lists twice.
                    for i = 1, #preset.ids do
                        existing.ids[#existing.ids + 1] = preset.ids[i]
                    end
                else
                    -- Copy the id list: folded duplicates append to it, and
                    -- the shared preset table must never be mutated.
                    local cellIds = {}
                    for i = 1, #preset.ids do cellIds[i] = preset.ids[i] end
                    local item = {
                        label = info.name,
                        classToken = preset.class,
                        spellId = primary,
                        ids = cellIds,
                        getVal = function()
                            local o = OverrideOf(primary)
                            if o and o.enabled ~= nil then return o.enabled ~= false end
                            return not MOVEMENT_DEFAULT_OFF[primary]
                        end,
                        setVal = function(v)
                            for i = 1, #cellIds do
                                local id = cellIds[i]
                                ma.spellOverrides[id] = ma.spellOverrides[id] or {}
                                ma.spellOverrides[id].enabled = v
                            end
                        end,
                    }
                    byClassName[dupKey] = item
                    items[#items + 1] = item
                end
            end
        end
        local presetCount = #items
        local function CustomIds()
            local ids = {}
            for spellId in pairs(ma.spellOverrides or {}) do
                if type(spellId) == "number" and not MOVEMENT_PRESET_IDS[spellId] then
                    ids[#ids + 1] = spellId
                end
            end
            table.sort(ids)
            return ids
        end
        local function CustomName(spellId)
            local info = C_Spell and C_Spell.GetSpellInfo(spellId)
            return (info and info.name) or EllesmereUI.L("Unknown Spell")
        end
        for _, spellId in ipairs(CustomIds()) do
            local o = ma.spellOverrides[spellId]
            items[#items + 1] = {
                label = CustomName(spellId),
                classToken = o.class,
                spellId = spellId,
                ids = { spellId },
                custom = true,
                getVal = function()
                    local ov = ma.spellOverrides[spellId]
                    return ov ~= nil and ov.enabled ~= false
                end,
                setVal = function(v)
                    local ov = ma.spellOverrides[spellId]
                    if ov then ov.enabled = v end
                end,
            }
        end
        items[#items + 1] = { addButton = true }

        local totalRows = math.ceil(#items / GRID_COLS)
        local totalW = parent:GetWidth() - GRID_PAD * 2
        local colW = math.floor(totalW / GRID_COLS)
        -- Compare Profiles: each box is a slot of its own, on its cell: a preset
        -- with its alert text ("" = none, on every id of the cell), an added
        -- spell as an element, which a profile has or lacks. The ones without
        -- a cell here (only the other profile has them) sit on + Add Spell.
        local hasCell = {}
        for i = presetCount + 1, #items - 1 do hasCell[items[i].spellId] = true end
        local function CompareCell(cell, item)
            if not (item.custom or item.addButton) then
                EllesmereUI.CompareGridCell(cell, item.label, item.getVal, function(v) item.setVal(v); GridChanged() end,
                    { type = "dropdown", cmpPre = item.label, text = "Custom Text", values = { [""] = "None" }, order = {},
                      getValue = function() local o = OverrideOf(item.spellId); return o and o.customText or "" end,
                      setValue = function(txt)
                          ma.spellOverrides = ma.spellOverrides or {}
                          for _, id in ipairs(item.ids) do
                              if txt ~= "" then ma.spellOverrides[id] = ma.spellOverrides[id] or {} end
                              if ma.spellOverrides[id] then ma.spellOverrides[id].customText = txt ~= "" and txt or nil end
                          end
                          GridChanged()
                      end })
                return
            end
            rawset(cell, "_cmpCell", true)
            rawset(cell, "_labelText", item.label or "TRACKED SPELLS")
            EllesmereUI.CompareItems(cell, item.label or "TRACKED SPELLS", function()
                local out = {}
                for _, id in ipairs(CustomIds()) do
                    if id == item.spellId or (item.addButton and not hasCell[id]) then
                        local o = ma.spellOverrides[id]
                        local on, txt = o.enabled ~= false, o.customText ~= "" and o.customText or nil
                        local chip = EllesmereUI.L(on and "On" or "Off")
                        out[#out + 1] = { key = id, text = CustomName(id), value = { on, txt }, copy = o,
                            chip = txt and (chip .. ", " .. txt) or chip }
                    end
                end
                return out
            end, function(id, o)
                ma.spellOverrides = ma.spellOverrides or {}
                ma.spellOverrides[id] = o
                GridChanged()
            end, nil, nil, GridChanged)
        end
        -- The spell cells hold nothing the search indexes: none in the index
        -- pass, Compare's pass reads its cells from bare tables.
        local builtRows = totalRows
        if EllesmereUI._prebuilding then
            for i = 1, #items do CompareCell({}, items[i]) end
            builtRows = 0
        end

        for row = 0, builtRows - 1 do
            local rowFrame = CreateFrame("Frame", nil, parent)
            PP.Size(rowFrame, totalW, GRID_ROW_H)
            PP.Point(rowFrame, "TOPLEFT", parent, "TOPLEFT", GRID_PAD, y - row * GRID_ROW_H)
            rowFrame._skipRowDivider = true
            rowFrame._isOptionRow, rowFrame._sectionHeader = true, parent._currentSection
            EllesmereUI.RowBg(rowFrame, parent)

            for d = 1, GRID_COLS - 1 do
                local div = rowFrame:CreateTexture(nil, "ARTWORK")
                div:SetColorTexture(1, 1, 1, 0.06)
                if div.SetSnapToPixelGrid then div:SetSnapToPixelGrid(false); div:SetTexelSnappingBias(0) end
                div:SetWidth(1)
                local xPos = d * colW
                PP.Point(div, "TOP", rowFrame, "TOPLEFT", xPos, 0)
                PP.Point(div, "BOTTOM", rowFrame, "BOTTOMLEFT", xPos, 0)
            end

            for col = 0, GRID_COLS - 1 do
                local idx = row * GRID_COLS + col + 1
                local item = items[idx]
                if not item then break end

                local cell = CreateFrame("Frame", nil, rowFrame)
                cell:SetSize(colW, GRID_ROW_H)
                cell:SetPoint("TOPLEFT", rowFrame, "TOPLEFT", col * colW, 0)
                CompareCell(cell, item)

                if item.addButton then
                    -- Keybind-button style (dropdown-look bg/border with the
                    -- hover brighten), centered in its grid slot.
                    local addBtn = CreateFrame("Button", nil, cell)
                    PP.Size(addBtn, 126, 29)
                    addBtn:SetPoint("CENTER", cell, "CENTER", 0, 0)
                    addBtn:SetFrameLevel(cell:GetFrameLevel() + 2)
                    local addBg = EllesmereUI.SolidTex(addBtn, "BACKGROUND",
                        EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_A)
                    addBg:SetAllPoints()
                    local addBrd = EllesmereUI.MakeRoundedBorder(addBtn, 1, 1, 1, EllesmereUI.DD_BRD_A, addBg)
                    local addLbl = EllesmereUI.MakeFont(addBtn, 12, nil, 1, 1, 1)
                    addLbl:SetAlpha(EllesmereUI.DD_TXT_A)
                    addLbl:SetPoint("CENTER")
                    addLbl:SetText(EllesmereUI.L("+ Add Spell"))
                    addBtn:SetScript("OnEnter", function()
                        addBg:SetColorTexture(EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_HA)
                        if addBrd and addBrd.SetColor then addBrd:SetColor(1, 1, 1, 0.3) end
                    end)
                    addBtn:SetScript("OnLeave", function()
                        addBg:SetColorTexture(EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_A)
                        if addBrd and addBrd.SetColor then addBrd:SetColor(1, 1, 1, EllesmereUI.DD_BRD_A) end
                    end)
                    addBtn:SetScript("OnClick", function()
                        ShowAddSpellPopup(function(spellId)
                            SpellStep("Add Spell", function()
                                ma.spellOverrides[spellId] = ma.spellOverrides[spellId] or { enabled = true, class = playerClass }
                            end)
                            GridChanged()
                            EllesmereUI:RefreshPage(true)
                        end)
                    end)
                else
                    local cr, cg, cb = 1, 1, 1
                    if item.classToken then
                        local cc = RAID_CLASS_COLORS and RAID_CLASS_COLORS[item.classToken]
                        if cc then cr, cg, cb = cc.r, cc.g, cc.b end
                    end

                    local label = EllesmereUI.MakeFont(cell, 13, nil, cr, cg, cb)
                    label:SetPoint("LEFT", cell, "LEFT", GRID_SIDE_PAD, 0)
                    label:SetWidth(colW - GRID_SIDE_PAD * 2 - GRID_BOX_SZ - 6)
                    label:SetJustifyH("LEFT")
                    label:SetMaxLines(2)
                    label:SetText(item.label)

                    local box = CreateFrame("Frame", nil, cell)
                    box:SetSize(GRID_BOX_SZ, GRID_BOX_SZ)
                    box:SetPoint("RIGHT", cell, "RIGHT", -GRID_SIDE_PAD, 0)
                    local boxBg = box:CreateTexture(nil, "BACKGROUND")
                    boxBg:SetAllPoints()
                    boxBg:SetColorTexture(0.114, 0.106, 0.099, 1)
                    if boxBg.SetSnapToPixelGrid then boxBg:SetSnapToPixelGrid(false); boxBg:SetTexelSnappingBias(0) end
                    local boxBrd = EllesmereUI.MakeRoundedBorder(box, 0.224, 0.215, 0.207, 0.6, boxBg)
                    local check = box:CreateTexture(nil, "ARTWORK")
                    check:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
                    check:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
                    check:SetColorTexture(EG.r, EG.g, EG.b, 1)
                    EllesmereUI.RoundBody(box, check, 1)
                    if check.SetSnapToPixelGrid then check:SetSnapToPixelGrid(false); check:SetTexelSnappingBias(0) end

                    local btn = CreateFrame("Button", nil, cell)
                    btn:SetAllPoints(cell)
                    btn:SetFrameLevel(cell:GetFrameLevel() + 2)
                    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

                    -- A cell is disabled while its class is unchecked in the
                    -- Enable Movement Alerts dropdown (tracking can never
                    -- fire for it). The X delete on custom cells stays live
                    -- so stale entries can still be cleaned up.
                    local function CellDisabled()
                        local ec = ma.enabledClasses
                        if not ec then return true end
                        if item.classToken then return not ec[item.classToken] end
                        return false
                    end

                    local function ApplyVisual()
                        local dis = CellDisabled()
                        local on = item.getVal()
                        if on then
                            check:Show()
                            boxBrd:SetColor(EG.r, EG.g, EG.b, 0.15)
                        else
                            check:Hide()
                            boxBrd:SetColor(0.224, 0.215, 0.207, 0.6)
                        end
                        if dis then
                            label:SetAlpha(0.3)
                            box:SetAlpha(0.4)
                        else
                            label:SetAlpha(on and 1 or 0.5)
                            box:SetAlpha(1)
                        end
                    end
                    ApplyVisual()

                    btn:SetScript("OnClick", function(_, mouseButton)
                        if CellDisabled() then return end
                        if mouseButton == "RightButton" then
                            local ov = ma.spellOverrides[item.spellId]
                            ShowCustomTextPopup(item.label, ov and ov.customText or "", function(txt)
                                SpellStep(item.label, function()
                                    for i = 1, #item.ids do
                                        local id = item.ids[i]
                                        -- No text for a spell with nothing saved: nothing to write.
                                        if txt ~= "" or ma.spellOverrides[id] then
                                            ma.spellOverrides[id] = ma.spellOverrides[id] or {}
                                            ma.spellOverrides[id].customText = (txt ~= "") and txt or nil
                                        end
                                    end
                                end)
                                if EllesmereUI._CacheMovementSpells then EllesmereUI._CacheMovementSpells() end
                                Refresh()
                            end)
                            return
                        end
                        SpellStep(item.label, function() item.setVal(not item.getVal()) end)
                        ApplyVisual()
                        GridChanged()
                    end)
                    btn:SetScript("OnEnter", function()
                        if CellDisabled() then
                            EllesmereUI.ShowWidgetTooltip(cell, EllesmereUI.L("Enable this class above"))
                            return
                        end
                        if not item.getVal() then label:SetAlpha(0.8) end
                        EllesmereUI.ShowWidgetTooltip(cell, EllesmereUI.L("Right-Click to set custom alert text."))
                    end)
                    btn:SetScript("OnLeave", function()
                        ApplyVisual()
                        EllesmereUI.HideWidgetTooltip()
                    end)

                    EllesmereUI.RegisterWidgetRefresh(ApplyVisual)

                    if item.custom then
                        local delBtn = CreateFrame("Button", nil, cell)
                        delBtn:SetSize(12, 12)
                        delBtn:SetPoint("TOPRIGHT", cell, "TOPRIGHT", -4, -4)
                        delBtn:SetFrameLevel(btn:GetFrameLevel() + 2)
                        local delIcon = delBtn:CreateTexture(nil, "OVERLAY")
                        delIcon:SetAllPoints()
                        delIcon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png")
                        delIcon:SetAlpha(0.4)
                        delBtn:SetScript("OnEnter", function() delIcon:SetAlpha(0.9) end)
                        delBtn:SetScript("OnLeave", function() delIcon:SetAlpha(0.4) end)
                        delBtn:SetScript("OnClick", function()
                            SpellStep(item.label, function() ma.spellOverrides[item.spellId] = nil end)
                            GridChanged()
                            EllesmereUI:RefreshPage(true)
                        end)
                    end
                end
            end
        end
        y = y - totalRows * GRID_ROW_H
    end

    _, h = W:Spacer(parent, y, 16);  y = y - h

    -------------------------------------------------------------------------
    --  EXTRA TRACKING
    -------------------------------------------------------------------------
    hdr, h = W:SectionHeader(parent, "EXTRA TRACKING", y);  y = y - h

    -- The two sibling trackers' master toggles, each carrying its full settings cog.
    local function tsOff() return not ma.tsEnabled end
    local function gwOff() return not ma.gwEnabled end
    -- Time Spiral is the section's first mover, so the header's button takes
    -- it; the Gateway Shard mover stays reachable through its cog's footer.
    EllesmereUI.BuildSectionUnlockJump(hdr, { key = "EUI_TimeSpiralAlert", disabled = tsOff, disabledTooltip = "Enable Time Spiral Tracker" })

    local extraRow
    extraRow, h = W:DualRow(parent, y,
        { type="toggle", text="Enable Time Spiral Tracker",
          tooltip="Flashes a banner when a mobility spell's cooldown is reset.",
          getValue=function() return ma.tsEnabled == true end,
          setValue=function(v)
              ma.tsEnabled = v
              if EllesmereUI._UpdateMovementAlertEvents then EllesmereUI._UpdateMovementAlertEvents() end
              Refresh()
              EllesmereUI:RefreshPage()
          end },
        { type="toggle", text="Enable Gateway Shard Alert",
          tooltip="Warlock only.",
          getValue=function() return ma.gwEnabled == true end,
          setValue=function(v)
              ma.gwEnabled = v
              if EllesmereUI._UpdateMovementAlertEvents then EllesmereUI._UpdateMovementAlertEvents() end
              Refresh()
              EllesmereUI:RefreshPage()
          end }
    );  y = y - h

    -- Time Spiral settings cog (left slot)
    do
        local leftRgn = extraRow._leftRegion
        local sndValues2, sndOrder2 = EllesmereUI.BuildSoundDropdownValues()
        local ttsValues2, ttsOrder2 = TTSVoiceDropdownValues()
        EllesmereUI.BuildInlineCog(leftRgn, {
            title = "Time Spiral Settings",
            minWidth = 300,
            rows = {
                { type="input", label="Text Format",
                  get=function() return ma.tsTextFormat or "FREE MOVEMENT\\n%.1f" end,
                  set=function(v) ma.tsTextFormat = v; Refresh() end },
                { type="colorpicker", label="Color",
                  disabled=function() return ma.tsColorUseClass end,
                  cmpUsed=function() return not ma.tsColorUseClass end,
                  disabledTooltip="Disable Class Color to pick a custom color.", rawTooltip=true,
                  get=function() return ma.tsColorR or 0.53, ma.tsColorG or 1, ma.tsColorB or 0 end,
                  set=function(r, g, b) ma.tsColorR, ma.tsColorG, ma.tsColorB = r, g, b; Refresh() end },
                { type="toggle", label="Use Class Color",
                  get=function() return ma.tsColorUseClass == true end,
                  set=function(v) ma.tsColorUseClass = v; Refresh() end },
                { type="dropdown", label="Sound", values=sndValues2, order=sndOrder2,
                  disabled=function() return ma.tsTtsEnabled == true end,
                  disabledTooltip="Text-to-Speech is enabled below and takes priority over Sound.", rawTooltip=true,
                  get=function() return ma.tsSoundKey or "none" end,
                  set=function(v) ma.tsSoundKey = v end },
                { type="toggle", label="Use Text-to-Speech",
                  get=function() return ma.tsTtsEnabled == true end,
                  set=function(v) ma.tsTtsEnabled = v end },
                { type="dropdown", label="TTS Voice", values=ttsValues2, order=ttsOrder2,
                  disabled=function() return not ma.tsTtsEnabled end,
                  disabledTooltip="Enable Text-to-Speech first", rawTooltip=true,
                  get=function() return ma.tsTtsVoiceID or 0 end,
                  set=function(v) ma.tsTtsVoiceID = v end },
                { type="input", label="TTS Message",
                  disabled=function() return not ma.tsTtsEnabled end,
                  disabledTooltip="Enable Text-to-Speech first", rawTooltip=true,
                  get=function() return ma.tsTtsMessage or "Free movement" end,
                  set=function(v) ma.tsTtsMessage = v end },
                { type="slider", label="TTS Volume", min=0, max=100, step=5,
                  disabled=function() return not ma.tsTtsEnabled end,
                  get=function() return ma.tsTtsVolume or 100 end,
                  set=function(v) ma.tsTtsVolume = v end },
            },
            footer = { unlockKey = "EUI_TimeSpiralAlert" },
            gap = 9, disabled = tsOff, disabledTooltip = "Enable Time Spiral Tracker",
        })
    end

    -- Gateway Shard settings cog (right slot); Combat Only lives in here.
    do
        local rgn = extraRow._rightRegion
        local sndValues2, sndOrder2 = EllesmereUI.BuildSoundDropdownValues()
        local ttsValues2, ttsOrder2 = TTSVoiceDropdownValues()
        EllesmereUI.BuildInlineCog(rgn, {
            title = "Gateway Shard Settings",
            minWidth = 300,
            rows = {
                { type="toggle", label="Combat Only",
                  get=function() return ma.gwCombatOnly == true end,
                  set=function(v) ma.gwCombatOnly = v; Refresh() end },
                { type="input", label="Text",
                  get=function() return ma.gwText or "GATEWAY READY" end,
                  set=function(v) ma.gwText = v; Refresh() end },
                { type="colorpicker", label="Color",
                  disabled=function() return ma.gwColorUseClass end,
                  cmpUsed=function() return not ma.gwColorUseClass end,
                  disabledTooltip="Disable Class Color to pick a custom color.", rawTooltip=true,
                  get=function() return ma.gwColorR or 0.7, ma.gwColorG or 0, ma.gwColorB or 1 end,
                  set=function(r, g, b) ma.gwColorR, ma.gwColorG, ma.gwColorB = r, g, b; Refresh() end },
                { type="toggle", label="Use Class Color",
                  get=function() return ma.gwColorUseClass == true end,
                  set=function(v) ma.gwColorUseClass = v; Refresh() end },
                { type="dropdown", label="Sound", values=sndValues2, order=sndOrder2,
                  disabled=function() return ma.gwTtsEnabled == true end,
                  disabledTooltip="Text-to-Speech is enabled below and takes priority over Sound.", rawTooltip=true,
                  get=function() return ma.gwSoundKey or "none" end,
                  set=function(v) ma.gwSoundKey = v end },
                { type="toggle", label="Use Text-to-Speech",
                  get=function() return ma.gwTtsEnabled == true end,
                  set=function(v) ma.gwTtsEnabled = v end },
                { type="dropdown", label="TTS Voice", values=ttsValues2, order=ttsOrder2,
                  disabled=function() return not ma.gwTtsEnabled end,
                  disabledTooltip="Enable Text-to-Speech first", rawTooltip=true,
                  get=function() return ma.gwTtsVoiceID or 0 end,
                  set=function(v) ma.gwTtsVoiceID = v end },
                { type="input", label="TTS Message",
                  disabled=function() return not ma.gwTtsEnabled end,
                  disabledTooltip="Enable Text-to-Speech first", rawTooltip=true,
                  get=function() return ma.gwTtsMessage or "Gateway ready" end,
                  set=function(v) ma.gwTtsMessage = v end },
                { type="slider", label="TTS Volume", min=0, max=100, step=5,
                  disabled=function() return not ma.gwTtsEnabled end,
                  get=function() return ma.gwTtsVolume or 100 end,
                  set=function(v) ma.gwTtsVolume = v end },
            },
            footer = { unlockKey = "EUI_GatewayShardAlert" },
            gap = 9, disabled = gwOff, disabledTooltip = "Enable Gateway Shard Alert",
        })
    end

    _, h = W:Spacer(parent, y, 20);  y = y - h

    return math.abs(y)
end

_G._EUI_BuildMovementAlertPage = BuildMovementAlertPage
