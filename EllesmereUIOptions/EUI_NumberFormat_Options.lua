if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_NumberFormat_Options.lua -- the ABBREVIATED NUMBERS and FULL NUMBERS
--  sections of Appearance > Text (EllesmereUI_NumberFormat.lua): Precision
--  and threshold per value type, picked in the section, plus the global Unit
--  Style and Letter Case; then Thousands Separators for the full-number
--  custom text tags. Every value lives in the active profile's
--  numberFormat table; this section only writes it and calls
--  RefreshNumberFormat. The Text tab builds it between the fonts and the
--  module font cards (EUI_Appearance_Options.lua).
--  eui-style: allow comment-budget (file header below the client gate)
-------------------------------------------------------------------------------

-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host are reset and dressed again by the next build instead of made anew;
-- elsewhere this is CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

local PREVIEW_VALUES = { 8765, 45320, 1234567, 2345678901 }
-- The [tag:abr] column: the [hp] example below, under the picked type.
local TAG_ABR_VALUE = 832846
-- The FULL NUMBERS examples: each full tag over its :abr twin, in the value
-- type that twin reads on most frames (boss frames read Boss Health).
local FULL_EXAMPLES = {
    { tag = "[hp]",     v = 832846, abr = "[hp:abr]",     abrType = "health" },
    { tag = "[hp:max]", v = 912437, abr = "[hp:max:abr]", abrType = "maxHealth" },
    { tag = "[absorb]", v = 67154,  abr = "[absorb:abr]", abrType = "absorb", amount = true },
}
-- The section's order: the engine's, with Power right after Health (owner
-- 2026-11-30). The engine's own list keeps its order.
local TYPES = {}
for _, t in ipairs(EllesmereUI.NUMBER_FORMAT_TYPES) do
    if t ~= "power" then
        TYPES[#TYPES + 1] = t
        if t == "health" then TYPES[#TYPES + 1] = "power" end
    end
end
-- A standalone build: the types its module writes (EllesmereUI._Offers,
-- EllesmereUI_Panel.lua; a single one takes no picker), and the custom text
-- tags' parts only in a module that has them.
local IS_STANDALONE = EllesmereUI._IS_STANDALONE
local HAS_TAGS = EllesmereUI._Offers("fullNumbers")
local HAS_ABSORB = EllesmereUI._Offers("numbers", "absorb") or not IS_STANDALONE
if IS_STANDALONE then
    for i = #TYPES, 1, -1 do
        if not EllesmereUI._Offers("numbers", TYPES[i]) then table.remove(TYPES, i) end
    end
    if not HAS_ABSORB then table.remove(FULL_EXAMPLES) end
end

local TYPE_LABELS = {
    health = "Health", maxHealth = "Max Health", absorb = "Absorb",
    bossHealth = "Boss Health", power = "Power", meter = "Damage Meter",
}
-- One label per type, so each search hit restores its own type.
local PRECISION_LABELS = {
    health = "Health Precision", maxHealth = "Max Health Precision",
    absorb = "Absorb Precision", bossHealth = "Boss Health Precision",
    power = "Power Precision", meter = "Damage Meter Precision",
}
local PRECISION_TIPS = {
    health = "Current health values on Unit Frames, Raid Frames, Nameplates and the Resource Bars health bar. Smart shows three digits (1.23M, 12.3M, 123M).",
    maxHealth = "Maximum health values on Unit Frames, Raid Frames, Nameplates and the Resource Bars health bar. Smart shows three digits (1.23M, 12.3M, 123M).",
    absorb = "Absorb and heal absorb values on Unit Frames, Raid Frames and Nameplates. Smart shows three digits (1.23M, 12.3M, 123M).",
    bossHealth = "Current and maximum health on the Unit Frames boss frames. Smart shows three digits (1.23M, 12.3M, 123M).",
    power = "Current and maximum power values on Unit Frames, Raid Frames and the Resource Bars power bar. Smart shows three digits (1.23M, 12.3M, 123M).",
    -- WoW Forever has no Mythic+ run summary; its threat meter takes this type.
    meter = EllesmereUI.IS_FOREVER
        and "Damage Meters and the threat meter. Smart shows three digits (1.23M, 12.3M, 123M)."
        or "Damage Meters and the Mythic+ run summary. Smart shows three digits (1.23M, 12.3M, 123M).",
}
if IS_STANDALONE then
    PRECISION_LABELS.meter = "Precision"
    PRECISION_TIPS = {
        health = "Current health values. Smart shows three digits (1.23M, 12.3M, 123M).",
        maxHealth = "Maximum health values. Smart shows three digits (1.23M, 12.3M, 123M).",
        absorb = "Absorb and heal absorb values. Smart shows three digits (1.23M, 12.3M, 123M).",
        bossHealth = "Current and maximum health on the boss frames. Smart shows three digits (1.23M, 12.3M, 123M).",
        power = "Current and maximum power values. Smart shows three digits (1.23M, 12.3M, 123M).",
        meter = "Smart shows three digits (1.23M, 12.3M, 123M).",
    }
end

-- The type the section shows; also set by a search jump (each type's
-- Precision entry carries its type as selector key).
local selectedType = TYPES[1]
EllesmereUI._setNumberFormatType = function(valueType) selectedType = valueType end

-- Undo: a step keeps the shown type and undo selects it again. Set at the
-- build and on a pick (a pick re-reads the page without building it). No
-- name: the view covers the whole Text page, fonts included.
local function RegisterView()
    local t = selectedType
    EllesmereUI._UndoView("nf:" .. tostring(t), function() selectedType = t end)
end

-------------------------------------------------------------------------------
--  Settings access (the active profile's numberFormat; nil before it exists)
-------------------------------------------------------------------------------

-- Precision and threshold exactly as the engine applies them.
local function Precision(valueType)
    return (EllesmereUI.NumberFormatTypeSettings(valueType))
end

local function Threshold(valueType)
    local _, threshold = EllesmereUI.NumberFormatTypeSettings(valueType)
    return threshold
end

-- Letter Case only reaches Smart and the decimal precisions: Standard and
-- Blizzard keep the client's own units.
local function AllStandard()
    for i = 1, #TYPES do
        local p = Precision(TYPES[i])
        if p ~= "standard" and p ~= "blizzard" then return false end
    end
    return true
end

-- Only a change made on this section flashes the preview values it changed
-- (not a type pick, a cache restore or a profile switch). An undo replays the
-- row's setter, so it flashes too.
local flashArmed = false

-- True when the shown type's override note differs from what the live build
-- laid out (defined with the overrides below): the page is built again then.
local NoteMismatch

-- The preview, the picker and the Precision row repaint through the page's
-- widget refresh.
local function Apply()
    EllesmereUI.RefreshNumberFormat()
    flashArmed = true
    EllesmereUI:RefreshPage(NoteMismatch())
    flashArmed = false
end

-- Writes one field of a value type; "standard" is stored as nil.
local function SetTypeField(valueType, key, v)
    local nf = EllesmereUI.GetNumberFormatDB(true)
    if not nf then return end
    nf.types = nf.types or {}
    local t = nf.types[valueType] or {}
    nf.types[valueType] = t
    if key == "precision" and v == "standard" then v = nil end
    t[key] = v
    Apply()
end

local function SetGlobalField(key, v)
    local nf = EllesmereUI.GetNumberFormatDB(true)
    if not nf then return end
    nf[key] = v
    Apply()
end

local PRECISION_VALUES = { standard = "Standard", smart = "Smart (3 Digits)",
                           [0] = "0 Decimals", [1] = "1 Decimal", [2] = "2 Decimals",
                           blizzard = "Blizzard" }
local PRECISION_ORDER = { "standard", "smart", 0, 1, 2, "blizzard" }
local BLIZZARD_TIP = "Blizzard reads as Blizzard's own unit frames: separators below 100,000 (83,284), then K (832 K)."
local BLIZZARD_THRESHOLD_LOCK = "Blizzard's format sets its own cut at 100,000"
-- Blizzard's own cut: up to five digits stay whole (AbbreviateLargeNumbers).
local BLIZZARD_THRESHOLD = 100000
local THRESHOLD_VALUES = { [1000] = "1,000", [10000] = "10,000", [100000] = "100,000" }
local THRESHOLD_ORDER = { 1000, 10000, 100000 }
local THRESHOLD_TIP = "Numbers below this stay whole."
local THRESHOLD_LOCK = "This option requires a Precision other than Standard"

-------------------------------------------------------------------------------
--  Module overrides: Unit Frames' Show Decimal on Health Text and Damage
--  Meters' Force English Units win over this page on their own module.
-------------------------------------------------------------------------------
local function UFDecimalsOn()
    local uf = EllesmereUI.ModuleNS("EllesmereUIUnitFrames")
    local p = uf and uf.db and uf.db.profile
    return p ~= nil and p.showDecimalOnText == true and p.showDecimalPercentOnly ~= true
end

local function DMForceEnglishOn()
    local d = _G._EDM_DB
    local dm = d and d.profile and d.profile.dm
    -- Only an override while the Unit Style shows the client's own units.
    return dm ~= nil and dm.forceEnglishUnits == true and EllesmereUI.NumberFormatUsesGlyphs()
end

-- valueType -> active, label, module, page, section, highlight of its note
-- (power text has no module override: never shown for it)
local function OverrideNote(valueType)
    if valueType == "power" then
        return false, "", "EllesmereUIUnitFrames", "Main Frames", "DISPLAY", nil
    end
    if valueType == "meter" then
        return DMForceEnglishOn(), "Damage Meters' Force English Units overrides the Unit Style on Damage Meters",
            "EllesmereUIDamageMeters", "Damage Meters", "BAR TEXT", "Force English Units (K/M/B)"
    end
    return UFDecimalsOn(), "Unit Frames' Show Decimal on Health Text overrides this on Unit Frames",
        "EllesmereUIUnitFrames", "Main Frames", "DISPLAY", "Show Decimal on Health Text"
end

-- Whether the live build holds the note row (nil: no live build yet).
local builtNote
NoteMismatch = function()
    if builtNote == nil then return false end
    return ((OverrideNote(selectedType)) and true or false) ~= builtNote
end

-------------------------------------------------------------------------------
--  The section: the value type picker over a live preview, the picked type's
--  Precision and threshold, then the Unit Style and Letter Case every type
--  shares; below, FULL NUMBERS with its examples and the Thousands Separators
--  toggle. Every row reads the picked type live, so a pick only refreshes;
--  the Precision row's label and tooltip follow it from the page's refresh.
-------------------------------------------------------------------------------
local PICK_H = 31          -- the type picker's height
local PREVIEW_COL_W = 130  -- one preview column per value
local PREVIEW_DIV_GAP = 20 -- extra room round the divider before [tag:abr]
local FULL_COL_W = 170     -- one FULL NUMBERS column per example tag

local function PrecisionTip(valueType)
    local L = EllesmereUI.L
    local tip = L(PRECISION_TIPS[valueType]) .. "\n\n" .. EllesmereUI.L("Numbers are cut, not rounded.")
    if valueType == "meter" then return tip end
    return tip .. "\n\n" .. L(BLIZZARD_TIP)
end

-- The texts a header reaches, right on its title line: word, a dot, tag.
local function AddHeaderHint(hdr, word, tag)
    if EllesmereUI._prebuilding or not hdr then return end
    local PP = EllesmereUI.PanelPP
    local a = EllesmereUI.ELLESMERE_GREEN
    local tagFs = EllesmereUI.MakeFont(hdr, 11, nil, a.r, a.g, a.b, 0.6)
    tagFs:SetText(tag)
    PP.Point(tagFs, "BOTTOMRIGHT", hdr, "BOTTOMRIGHT", 0, 8)
    local dot = hdr:CreateTexture(nil, "ARTWORK")
    dot:SetColorTexture(a.r, a.g, a.b, 0.6)
    PP.Size(dot, 2, 2)
    PP.Point(dot, "RIGHT", tagFs, "LEFT", -6, 0)
    local wordFs = EllesmereUI.MakeFont(hdr, 11, nil, a.r, a.g, a.b, 0.6)
    wordFs:SetText(word)
    PP.Point(wordFs, "RIGHT", dot, "LEFT", -6, 0)
end

-- A preview value that flashes when a change on this section rewrites it: a
-- white copy over it, faded out by an Alpha animation that stops by itself.
-- The copy's holder is dressed invisible on every build, so a stop at any
-- point (a pool park or reset, a rebuild) leaves nothing on top. Returns the
-- value's font string and set(text, flash).
local FLASH_TIME = 0.7
local function MakePreviewValue(block, size, r, g, b, a, x, y)
    local PP = EllesmereUI.PanelPP
    local fs = EllesmereUI.MakeFont(block, size, nil, r, g, b, a)
    PP.Point(fs, "TOP", block, "TOP", x, y)
    local holder = CreateFrame("Frame", nil, block)
    holder:SetAllPoints(block)
    holder:SetFrameLevel(block:GetFrameLevel() + 2)
    holder:SetAlpha(0)
    local white = EllesmereUI.MakeFont(holder, size, nil, 1, 1, 1, 1)
    white:SetPoint("CENTER", fs, "CENTER", 0, 0)
    local ag = holder:CreateAnimationGroup()
    local fade = ag:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0)
    fade:SetDuration(FLASH_TIME)
    local function Set(text, flash)
        if fs:GetText() == text then return end
        fs:SetText(text)
        if flash then
            white:SetText(text)
            ag:Stop()
            ag:Play()
        end
    end
    return fs, Set
end

-- Builds the section at y on the Text page and returns the y below it.
function _G._EUI_BuildNumberFormatSection(parent, yOffset)
    local W = EllesmereUI.Widgets
    local PP = EllesmereUI.PanelPP
    local L = EllesmereUI.L
    local y = yOffset
    local _, h
    local vt = selectedType
    RegisterView()

    parent._showRowDivider = true

    -- Two parts: abbreviated texts (text modes, :abr tags)
    -- follow the per-type Precision; the full-number custom text tags follow
    -- Thousands Separators. Each header says which texts it reaches.
    local hdr
    local abrTip = L("Health, power and absorb text modes, and custom text tags ending in :abr.") .. " "
        .. L("Text modes are the ready-made choices of the modules' text dropdowns, every one except Custom.") .. " "
        .. L("For thousands separators here, set Precision to Blizzard.")
    if IS_STANDALONE then
        abrTip = HAS_TAGS and (L("Text modes, and custom text tags ending in :abr.") .. " "
            .. L("Text modes are the ready-made choices of the text dropdowns, every one except Custom.") .. " "
            .. L("For thousands separators here, set Precision to Blizzard.")) or nil
    end
    hdr, h = W:SectionHeader(parent, "ABBREVIATED NUMBERS", y, abrTip);  y = y - h
    if HAS_TAGS then AddHeaderHint(hdr, EllesmereUI.L("Text Modes"), "[tag:abr]") end

    -- Search: the Precision row shows one type at a time, so every type's label
    -- is registered here, before the row, with its type as selector key: a jump
    -- selects the type first. The other rows are global and stay untagged, so a
    -- jump to them keeps the shown type.
    local module, page = EllesmereUI._buildingModule, EllesmereUI._buildingPage
    for i = 1, #TYPES do
        local t = TYPES[i]
        local label = PRECISION_LABELS[t]
        local loc = L(label)
        EllesmereUI._RegisterSearchEntry(label, loc ~= label and loc or nil, PRECISION_TIPS[t],
            module, page, "ABBREVIATED NUMBERS", EllesmereUI._setNumberFormatType, t)
    end

    -- The type picker and the preview: one block of our own frames (the search
    -- prebuild only advances y). The preview shows each value small above its
    -- result under the picked type.
    local pickH = #TYPES > 1 and PICK_H + 18 or 0
    local BLOCK_H = 12 + pickH + 40 + 12
    if not EllesmereUI._prebuilding then
        local block = CreateFrame("Frame", nil, parent)
        PP.Size(block, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, BLOCK_H)
        PP.Point(block, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y)
        block._skipRowDivider = true

        local labels = {}
        for i = 1, #TYPES do labels[TYPES[i]] = TYPE_LABELS[TYPES[i]] end
        local seg, segRefresh, _
        if #TYPES > 1 then
            seg, _, segRefresh = EllesmereUI.BuildSegmentedControl({
                parent     = block,
                keys       = TYPES,
                labels     = labels,
                autoWidth  = true,
                square     = true,
                undo       = false,
                getChecked = function(key) return key == selectedType end,
                onToggle   = function(key)
                    if key == selectedType then return end
                    selectedType = key
                    RegisterView()
                    EllesmereUI:RefreshPage(NoteMismatch())
                end,
            })
            seg:SetFrameLevel(block:GetFrameLevel() + 5)
            PP.Point(seg, "TOP", block, "TOP", 0, -12)
        end

        -- The four values, then after a divider the [tag:abr] column; the row
        -- is centered with the column. No :abr tag reads the Damage Meter type,
        -- so there the column hides and the four stay where they are.
        local accent = EllesmereUI.ELLESMERE_GREEN
        local top = -(12 + pickH)
        local n = #PREVIEW_VALUES
        local shift = HAS_TAGS and (PREVIEW_COL_W + PREVIEW_DIV_GAP) / 2 or 0
        local sets = {}
        for i = 1, n do
            local x = (i - (n + 1) / 2) * PREVIEW_COL_W - shift
            local raw = EllesmereUI.MakeFont(block, 11, nil, 1, 1, 1, 0.4)
            raw:SetText(BreakUpLargeNumbers(PREVIEW_VALUES[i]))
            PP.Point(raw, "TOP", block, "TOP", x, top)
            local _, set = MakePreviewValue(block, 20, accent.r, accent.g, accent.b, 1, x, top - 16)
            sets[i] = set
        end
        local lastX = ((n - 1) / 2) * PREVIEW_COL_W - shift
        local div = block:CreateTexture(nil, "ARTWORK")
        div:SetColorTexture(1, 1, 1, 0.1)
        PP.Size(div, 1, 36)
        PP.Point(div, "TOP", block, "TOP", lastX + shift, top)
        local tagX = lastX + PREVIEW_COL_W + PREVIEW_DIV_GAP
        local tagRaw = EllesmereUI.MakeFont(block, 11, nil, 1, 1, 1, 0.4)
        tagRaw:SetText("[tag:abr]")
        PP.Point(tagRaw, "TOP", block, "TOP", tagX, top)
        local tagRes, tagSet = MakePreviewValue(block, 20, accent.r, accent.g, accent.b, 1, tagX, top - 16)
        local function Repaint(flash)
            local t = selectedType
            for i = 1, n do
                sets[i](EllesmereUI.AbbreviateValue(PREVIEW_VALUES[i], t), flash)
            end
            local tagged = HAS_TAGS and t ~= "meter"
            div:SetShown(tagged)
            tagRaw:SetShown(tagged)
            tagRes:SetShown(tagged)
            if tagged then tagSet(EllesmereUI.AbbreviateValue(TAG_ABR_VALUE, t), flash) end
            if segRefresh then segRefresh() end
        end
        Repaint(false)
        EllesmereUI.RegisterWidgetRefresh(function() Repaint(flashArmed) end)
    end
    y = y - BLOCK_H

    -- The picked type's Precision (its label names the type) and threshold.
    local precCfg = { type = "dropdown", text = PRECISION_LABELS[vt], tooltip = PrecisionTip(vt),
        values = PRECISION_VALUES, order = PRECISION_ORDER,
        getValue = function() return Precision(selectedType) end,
        setValue = function(v) SetTypeField(selectedType, "precision", v) end,
        itemDisabled = function(v) return v == "blizzard" and selectedType == "meter" end,
        itemDisabledTooltip = "This option is not available for Damage Meters" }
    local precRow
    precRow, h = W:DualRow(parent, y, precCfg,
        { type = "dropdown", text = "Start Abbreviating At", tooltip = THRESHOLD_TIP,
          values = THRESHOLD_VALUES, order = THRESHOLD_ORDER,
          getValue = function()
              -- Blizzard's own cut is shown while it applies; nothing is written.
              if Precision(selectedType) == "blizzard" then return BLIZZARD_THRESHOLD end
              return Threshold(selectedType)
          end,
          setValue = function(v) SetTypeField(selectedType, "threshold", v) end,
          disabled = function()
              local p = Precision(selectedType)
              return p == "standard" or p == "blizzard"
          end,
          disabledTooltip = function()
              if Precision(selectedType) == "blizzard" then return BLIZZARD_THRESHOLD_LOCK end
              return THRESHOLD_LOCK
          end,
          rawTooltip = true });  y = y - h
    if not EllesmereUI._prebuilding and precRow then
        local rgn = precRow._leftRegion
        EllesmereUI.RegisterWidgetRefresh(function()
            if not rgn then return end
            local t = selectedType
            -- Read at hover (the label's tip and the dropdown's own).
            precCfg.tooltip = PrecisionTip(t)
            if rgn._label then rgn._label:SetText(L(PRECISION_LABELS[t])) end
            if rgn._control then rgn._control._ttText = precCfg.tooltip end
        end)
    end

    _, h = W:DualRow(parent, y,
        { type = "dropdown", text = "Letter Case",
          tooltip = "Applies when Precision is not Standard or Blizzard.",
          values = { upper = "K M B", lower = "k m b" },
          order = { "upper", "lower" },
          getValue = function()
              local nf = EllesmereUI.GetNumberFormatDB()
              return (nf and nf.case == "lower") and "lower" or "upper"
          end,
          setValue = function(v) SetGlobalField("case", v ~= "upper" and v or nil) end,
          disabled = function() return AllStandard() or EllesmereUI.NumberFormatUsesGlyphs() end,
          disabledTooltip = function()
              if EllesmereUI.NumberFormatUsesGlyphs() then return "Your client's units have no letter case" end
              return "This option requires a value type with a Precision other than Standard or Blizzard"
          end,
          rawTooltip = true },
        { type = "dropdown", text = "Unit Style",
          tooltip = L("Client Language uses your language's own units, like Chinese ten-thousands.") .. " " .. L("Does not apply to Precision Blizzard."),
          values = { auto = "Client Language", western = "Western (K, M, B)" },
          order = { "auto", "western" },
          getValue = function()
              local nf = EllesmereUI.GetNumberFormatDB()
              return (nf and nf.units == "western") and "western" or "auto"
          end,
          setValue = function(v) SetGlobalField("units", v ~= "auto" and v or nil) end,
          disabled = function() return not EllesmereUI.LocaleHasNumberAbbreviation() end,
          disabledTooltip = "Only East Asian clients have their own units",
          rawTooltip = true });  y = y - h

    -- A module toggle overriding the shown type, with a jump to it, inside
    -- the row block. Built only while an override applies, so without one it
    -- takes no room; a change of that state builds the page again (a type
    -- pick or a change here at once, a toggle on the module's own page once
    -- the cache-restore refresh is done). A shown row is aimed in place on
    -- every refresh. The inline search leaves it alone: its clear shows every
    -- row it collected.
    local on, note, nModule, nPage, section, highlight = OverrideNote(vt)
    on = on and true or false
    if not EllesmereUI._prebuilding then builtNote = on end
    local noteRow
    if on then
        y, noteRow = EllesmereUI.BuildLinkRow(parent, y, note, nModule, nPage, section, highlight, { warn = true })
        noteRow._searchIgnore = true
    end
    local rebuildPending = false
    EllesmereUI.RegisterWidgetRefresh(function()
        if NoteMismatch() then
            if rebuildPending then return end
            rebuildPending = true
            C_Timer.After(0, function()
                rebuildPending = false
                if NoteMismatch() and EllesmereUI:GetActiveModule() == module
                   and EllesmereUI:GetActivePage() == page then
                    EllesmereUI:RefreshPage(true)
                end
            end)
            return
        end
        if noteRow then
            local _, n, m, p, s, hl = OverrideNote(selectedType)
            noteRow:Relink(n, m, p, s, hl)
        end
    end)

    _, h = W:Spacer(parent, y, 20);  y = y - h

    if not HAS_TAGS then return y end

    -- FULL NUMBERS: the custom text tags without :abr. Each example tag shows
    -- its full value (what the toggle changes) over its :abr twin (what it
    -- leaves to the Precision above).
    hdr, h = W:SectionHeader(parent, "FULL NUMBERS", y,
        HAS_ABSORB and L("Custom text tags without :abr: [hp], [hp:max], [hp:missing], [pp], [pp:max], [absorb] and [healabsorb].")
        or L("Custom text tags without :abr: [hp], [hp:max], [hp:missing], [pp] and [pp:max]."));  y = y - h
    AddHeaderHint(hdr, EllesmereUI.L("Custom Text"), "[tag]")

    local FULL_H = 12 + 16 + 24 + 6 + 14 + 12
    if not EllesmereUI._prebuilding then
        local block = CreateFrame("Frame", nil, parent)
        PP.Size(block, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, FULL_H)
        PP.Point(block, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y)
        block._skipRowDivider = true
        local accent = EllesmereUI.ELLESMERE_GREEN
        local fullSets, abrSets = {}, {}
        for i = 1, #FULL_EXAMPLES do
            local x = (i - (#FULL_EXAMPLES + 1) / 2) * FULL_COL_W
            local raw = EllesmereUI.MakeFont(block, 11, nil, 1, 1, 1, 0.4)
            raw:SetText(FULL_EXAMPLES[i].tag)
            PP.Point(raw, "TOP", block, "TOP", x, -12)
            local _, fullSet = MakePreviewValue(block, 20, accent.r, accent.g, accent.b, 1, x, -28)
            local _, abrSet = MakePreviewValue(block, 11, 1, 1, 1, 0.3, x, -(28 + 24 + 6))
            fullSets[i], abrSets[i] = fullSet, abrSet
        end
        local function RepaintFull(flash)
            for i = 1, #FULL_EXAMPLES do
                local ex = FULL_EXAMPLES[i]
                local full = ex.amount and EllesmereUI.FormatFullAmount(ex.v) or EllesmereUI.FormatFullValue(ex.v)
                fullSets[i](full, flash)
                abrSets[i](ex.abr .. "  " .. EllesmereUI.AbbreviateValue(ex.v, ex.abrType), flash)
            end
        end
        RepaintFull(false)
        EllesmereUI.RegisterWidgetRefresh(function() RepaintFull(flashArmed) end)
    end
    y = y - FULL_H

    -- Thousands Separators: every value type at once, so a row of its own.
    _, h = W:DualRow(parent, y,
        { type = "toggle", text = "Thousands Separators",
          tooltip = HAS_ABSORB and "Adds thousands separators to the custom text tags [hp], [hp:max], [hp:missing], [pp], [pp:max], [absorb] and [healabsorb]: 832,846 instead of 832846."
              or "Adds thousands separators to the custom text tags [hp], [hp:max], [hp:missing], [pp] and [pp:max]: 832,846 instead of 832846.",
          getValue = function()
              local nf = EllesmereUI.GetNumberFormatDB()
              return nf ~= nil and nf.separators == true
          end,
          setValue = function(v) SetGlobalField("separators", v and true or nil) end },
        EllesmereUI.BlankRowCfg());  y = y - h

    _, h = W:Spacer(parent, y, 20);  y = y - h

    return y
end
