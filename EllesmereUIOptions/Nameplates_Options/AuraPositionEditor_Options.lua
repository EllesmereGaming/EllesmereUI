if EUI_CLIENT_BLOCKED then return end

local ns = EllesmereUI._ModuleNS["EllesmereUINameplates"]
if not ns then return end

local EUI = EllesmereUI
local Elements = ns.NP_ElementPositions
local EditorTx = {}
ns.NPO_EditorTx = EditorTx
local AURA_KINDS = { "debuffs", "buffs", "cc" }
local CATEGORIES = {
    { title = "HEALTH & TEXT", kinds = { "healthBar", "healthText", "nameText", "levelBox", "nameRaidMarker", "textSlots" } },
    { title = "AURAS", kinds = { "debuffs", "buffs", "cc", "auraStacks" } },
    { title = "CAST", kinds = { "castBar", "castIcon", "castText", "castTime", "castTarget" } },
    { title = "INDICATORS & EXTRAS", kinds = { "raidMarker", "rareIndicator", "questIndicator", "questText", "factionIndicator", "classPower", "arrows", "kick" } },
}
-- The Level Box exists only on WoW Forever's plates, and the Kick Tracker's Mythic+ Tools
-- never loads there: each client lists only the elements it can draw. A standalone has no
-- Mythic+ Tools on either client.
do
    local hidden = EUI.IS_FOREVER == true and { kick = true } or { levelBox = true }
    if EUI._IS_STANDALONE then hidden.kick = true end
    for _, cat in ipairs(CATEGORIES) do
        for i = #cat.kinds, 1, -1 do
            if hidden[cat.kinds[i]] then table.remove(cat.kinds, i) end
        end
    end
end
local KINDS = {}
for _, cat in ipairs(CATEGORIES) do
    for _, k in ipairs(cat.kinds) do KINDS[#KINDS + 1] = k end
end

local ROWS = { debuffs = "_debuffs", buffs = "_buffs", cc = "_ccs" }
local NON_DRAG = { healthBar = true, nameRaidMarker = true, textSlots = true, auraStacks = true }
local SETTINGS_ONLY = { nameRaidMarker = true, textSlots = true, auraStacks = true }
local LABELS = {
    debuffs = "Debuffs", buffs = "Buffs", cc = "Crowd Control", auraStacks = "Shared Aura Stacks",
    healthBar = "Health Bar", healthText = "Health Text", nameText = "Name Text",
    levelBox = "Level Box", nameRaidMarker = "Name Raid Marker", textSlots = "Text Slots",
    castBar = "Cast Bar", castIcon = "Spell Icon",
    castText = "Spell Name", castTime = "Cast Timer", castTarget = "Spell Target",
    raidMarker = "Raid Marker", rareIndicator = "Elite / Rare Indicator",
    questIndicator = "Quest Indicator", questText = "Quest Objective Text",
    factionIndicator = "Faction Indicator", classPower = "Class Resources",
    arrows = "Target Arrows", kick = "Kick Tracker",
}
local RESET = {
    debuffs = "Reset Debuffs", buffs = "Reset Buffs", cc = "Reset Crowd Control",
    healthText = "Reset Health Text", nameText = "Reset Name Text", levelBox = "Reset Level Box",
    castBar = "Reset Cast Bar", castIcon = "Reset Spell Icon",
    castText = "Reset Spell Name", castTime = "Reset Cast Timer", castTarget = "Reset Spell Target",
    raidMarker = "Reset Raid Marker", rareIndicator = "Reset Elite / Rare",
    questIndicator = "Reset Quest Indicator", questText = "Reset Quest Objective Text",
    factionIndicator = "Reset Faction Indicator", classPower = "Reset Class Resources",
    arrows = "Reset Target Arrows", kick = "Reset Kick Tracker",
}
local CAST_SIZE = { castText = "castNameSize", castTime = "castTimerSize", castTarget = "castTargetSize" }
local UI = {
    CANVAS_WIDTH = 640, LIMIT = 500, PAD = 12,
    -- The sidebar (e.side) is drawn at the options window's scale, so its
    -- widgets and text match the settings panel's; every size below from
    -- PANEL_W on is in its units. In the window's units: VIEWPORT_GAP, the
    -- editing area's gap to the sidebar; FOOT, Cancel and Apply's bottom;
    -- VIEW_BOTTOM, the editing area's and the list's bottom; WINDOW_H, the
    -- window's height on a screen with room; HINT_UP, the hint over the editing
    -- area's bottom edge.
    VIEWPORT_GAP = 18, FOOT = 8, VIEW_BOTTOM = 40, WINDOW_H = 670, HINT_UP = 10,
    -- The column (search, list content, Cancel / Apply) runs from
    -- COLUMN_RIGHT + PANEL_W to COLUMN_RIGHT in from the sidebar's right edge;
    -- the list's scroll bar sits in the margin beside it (SCROLL_W = PANEL_W +
    -- LIST_BAR_GAP + LIST_BAR_W, its right edge PAD in). LIST_FADE: the list's
    -- bottom fade while more of it is below. BTN_W: Cancel and Apply, filling
    -- the column. SEARCH_H / SEARCH_GAP: the search bar (the settings window's,
    -- 28 tall) at the column's top, the list that far under it.
    PANEL_W = 360, SCROLL_W = 370,
    SEARCH_H = 28, SEARCH_GAP = 10,
    COLUMN_RIGHT = 22, LIST_BAR_W = 4, LIST_BAR_GAP = 6, LIST_FADE = 40, BTN_W = 177,
    -- The list's rows (an element's header, the combine row, a category
    -- title) and an open element's setting rows, with the settings panel's
    -- widgets. CHEVRON_X / CHEVRON: a header's expand arrow; ROW_IN: the
    -- element's name, and its setting rows' labels under it; ROW_OUT: the
    -- controls' right inset; SLIDER_W / VALUE_W: a slider's track and value
    -- box; DD_H: a dropdown's height; LABEL_SIZE / CAT_SIZE / BTN_SIZE /
    -- INPUT_SIZE: the rows', category titles', buttons' and text boxes' text;
    -- HELP_H: an element's note, at least.
    HEADER_H = 40, HEADER_STEP = 40,
    CAT_H = 32, CAT_TOP = 12,
    ROW_STEP = 40, INPUT_H = 26, DD_H = 30, BTN_H = 28,
    HEADER_DD_W = 120, SECTION_DD_W = 170,
    COMBINE_H = 40, COMBINE_STEP = 40,
    HELP_H = 44,
    CHEVRON_X = 8, CHEVRON = 14, ROW_IN = 30, ROW_OUT = 10, SLIDER_W = 110, VALUE_W = 40,
    LABEL_SIZE = 14, CAT_SIZE = 14, BTN_SIZE = 13, INPUT_SIZE = 13,
    -- The window's title bar, and where its body starts (the toolbar row).
    TOP_BAR_H = 25, BODY_TOP = 33,
    -- Toolbar groups: height, row step when they wrap, gap between groups;
    -- the canvas and the list start under them (BODY_TOP + TOOL_H + 8).
    TOOL_H = 30, TOOL_STEP = 36, TOOL_GAP = 8, CONTENT_TOP = 71,
}
-- A toolbar group's items: inset from the group's edge, gap between items, a
-- text item's side padding, an icon's size, and a divider's margin.
local TOOL = { INSET = 3, GAP = 2, TEXT_PAD = 10, ICON = 14, ICON_GAP = 5, SEP_PAD = 4 }

-- Sizes a toolbar group from its items' labels and lays the items out in a
-- row (dividers between them in a group that has them); the group takes the
-- width they need.
local function LayoutToolGroup(g)
    local x = TOOL.INSET
    for i, b in ipairs(g.items) do
        if i > 1 then
            local sep = g.seps and g.seps[i - 1]
            if sep then
                x = x + TOOL.SEP_PAD
                sep:ClearAllPoints()
                sep:SetPoint("LEFT", g, "LEFT", x, 0)
                x = x + 1 + TOOL.SEP_PAD
            else
                x = x + TOOL.GAP
            end
        end
        local w
        if b.label then
            local lbl = b.label
            local tw = (lbl.GetUnboundedStringWidth and lbl:GetUnboundedStringWidth())
                or lbl:GetStringWidth() or 0
            local iw = b.icon and (b.icon:GetWidth() + TOOL.ICON_GAP) or 0
            if b.icon then
                b.icon:ClearAllPoints()
                b.icon:SetPoint("LEFT", b, "LEFT", TOOL.TEXT_PAD, 0)
            end
            lbl:ClearAllPoints()
            lbl:SetPoint("LEFT", b, "LEFT", TOOL.TEXT_PAD + iw, 0)
            w = math.ceil(tw) + iw + 2 * TOOL.TEXT_PAD
        else
            b.icon:ClearAllPoints()
            b.icon:SetPoint("CENTER")
            w = b:GetHeight()
        end
        b:SetWidth(w)
        b:ClearAllPoints()
        b:SetPoint("LEFT", g, "LEFT", x, 0)
        x = x + w
    end
    g:SetWidth(x + TOOL.INSET)
end
local OPTS = {
    COLOR_MODE_ORDER = { "custom", "class", "level" },
    COLOR_MODE_LABEL = { custom = "Custom", class = "Hostility / Class", level = "Level Difficulty" },
    NAME_FORMAT_ORDER = { "full", "first", "last", "abbr" },
    NAME_FORMAT_LABEL = { full = "Full Name", first = "First Name", last = "Last Name", abbr = "Abbreviated" },
    TIMER_ORDER = { "none", "topleft", "topright", "bottomleft", "bottomright", "center" },
    TIMER_LABEL = { none = "None", topleft = "Top Left", topright = "Top Right",
        bottomleft = "Bottom Left", bottomright = "Bottom Right", center = "Center" },
    ABSORB_ORDER = { "blizzard", "striped", "striped-v2", "striped-wide-v2", "stripes-medium",
        "stripes-small-close", "stripes-small-spread", "striped-tiny",
        "clean", "pixelsShield", "pixelsShieldEdge", "pixelsShieldFill" },
    ABSORB_LABEL = { blizzard = "Blizzard", striped = "Striped", ["striped-v2"] = "Stripes",
        ["striped-wide-v2"] = "Wide Stripes", ["stripes-medium"] = "Medium Stripes",
        ["stripes-small-close"] = "Small Dense Stripes", ["stripes-small-spread"] = "Small Spread Stripes",
        ["striped-tiny"] = "Tiny Stripes", clean = "Clean (Flat)",
        pixelsShield = "Pixels Shield", pixelsShieldEdge = "Pixels Shield Edge",
        pixelsShieldFill = "Pixels Shield Fill" },
    ABSORB_EDGE_ORDER = { "overlay", "overlayReverse", "right", "left" },
    ABSORB_EDGE_LABEL = { overlay = "Overlay", overlayReverse = "Overlay Reverse",
        right = "From Right Edge", left = "From Left Edge" },
    GROW_ORDER = { "left", "right", "up" },
    GROW_LABEL = { left = "Left", right = "Right", up = "Up" },
    PVP_ORDER = { "dim", "only", "ignore" },
    PVP_LABEL = { dim = "Dim Unflagged", only = "Flagged Only", ignore = "Ignore" },
    CP_POS_ORDER = { "top", "bottom" },
    CP_POS_LABEL = { top = "Top", bottom = "Bottom" },
    CP_SHAPE_ORDER = { "rectangle", "square", "circle", "diamond", "hexagon", "shield",
        "rune", "holypower", "shard", "combo", "chi", "arcane", "essence" },
    CP_SHAPE_LABEL = { rectangle = "Rectangle", square = "Square", circle = "Circle",
        diamond = "Diamond", hexagon = "Hexagon", shield = "Shield",
        rune = "Rune", holypower = "Holy Power", shard = "Soul Shard",
        combo = "Combo Points", chi = "Chi", arcane = "Arcane Charges", essence = "Essence" },
    ARROW_MODE_ORDER = { "auto", "healthBar", "independent" },
    ARROW_MODE_LABEL = { auto = "Automatic", healthBar = "Health Bar", independent = "Independent" },
    TEXT_EL_ORDER = { "none", "enemyName", "levelName", "nameLevel", "level", "targetOfTarget",
        "healthPercent", "healthPercentNoSign", "healthNumber", "healthPctNum", "healthNumPct",
        "healthPctNumDash", "healthNumPctDash", "healthNumMax" },
    TEXT_EL_LABEL = {
        none = "None", enemyName = "Enemy Name", levelName = "Level | Name", nameLevel = "Name | Level",
        level = "Level", targetOfTarget = "Target of Target",
        healthPercent = "Health %", healthPercentNoSign = "Health % (No Sign)",
        healthNumber = "Health #", healthPctNum = "Health % | #", healthNumPct = "Health # | %",
        healthPctNumDash = "Health % - #", healthNumPctDash = "Health # - %",
        healthNumMax = "Health # / Max #", custom = "Custom",
    },
    TEXT_SLOTS = {
        { key = "textSlotTop", label = "Top" },
        { key = "textSlotRight", label = "Right" },
        { key = "textSlotLeft", label = "Left" },
        { key = "textSlotCenter", label = "Center" },
        { key = "textSlotTopLeft", label = "Top Left" },
        { key = "textSlotTopRight", label = "Top Right" },
        { key = "textSlotBottomLeft", label = "Bottom Left" },
        { key = "textSlotBottomRight", label = "Bottom Right" },
    },
}

local editor
-- Open Editor transition (filled in after OpenEditor). inPlace: the editor
-- sits in the options window's place, over it.
local Launch = { gen = 0 }
local pendingMigration, migrationEvents

local NATIVE = {
    debuffs = { spacing = "debuffSpacing", crop = "debuffCropIcons", cropPct = "debuffCropPercent",
        border = "hideDebuffIconBorder", timer = "debuffTimerPosition", duration = "debuff" },
    buffs = { spacing = "buffSpacing", crop = "buffCropIcons", cropPct = "buffCropPercent",
        border = "hideBuffIconBorder", timer = "buffTimerPosition", duration = "buff" },
    cc = { spacing = "ccSpacing", crop = "ccCropIcons", cropPct = "ccCropPercent",
        border = "hideCCIconBorder", timer = "ccTimerPosition", duration = "cc" },
}
local NUMERIC = { spacing = { -5, 20 }, cropPct = { 5, 25 },
    textSize = { 6, 20 }, textX = { -50, 50 }, textY = { -50, 50 } }
local SUFFIX = { textSize = "Size", textX = "X", textY = "Y", textColor = "Color" }

local Visibility = {}
ns.NPO_Visibility = Visibility
local VIS_KEYS = {
    combine = { "castCombineNameTarget" },
    castIcon = { "showCastIcon" },
    levelBox = { "foreverHideLevelBox" },
    nameRaidMarker = { "nameRaidMarkerEnabled" },
    castTime = { "showCastTimer", "castTimerSide" },
    castText = { "castNameSide", "castTargetSide" },
    castTarget = { "castNameSide", "castTargetSide" },
    buffs = { "buffSlot", "_lastSlot" },
    debuffs = { "debuffSlot", "_lastSlot" },
    cc = { "ccSlot", "_lastSlot" },
    raidMarker = { "raidMarkerPos", "_lastSlot" },
    rareIndicator = { "classificationSlot", "classificationHideRare", "classificationHideQuest",
        "classificationIncludeFaction", "factionSlot", "questTextSlot", "_lastSlot" },
    questIndicator = { "classificationSlot", "classificationHideRare", "classificationHideQuest",
        "classificationIncludeFaction", "factionSlot", "questTextSlot", "_lastSlot" },
    questText = { "questTextSlot", "classificationHideQuest", "_lastSlot" },
    factionIndicator = { "factionSlot", "classificationIncludeFaction", "_lastSlot" },
    classPower = { "showClassPower" },
    arrows = { "showTargetArrows" },
}
local VIS_TOGGLES = {
    castIcon = true, levelBox = true, arrows = true, combine = true,
    classPower = true, nameRaidMarker = true,
    debuffs = true, buffs = true, cc = true,
    raidMarker = true, rareIndicator = true, questIndicator = true,
    questText = true, factionIndicator = true,
}
local VIS_SLOT_KINDS = {
    debuffs = true, buffs = true, cc = true,
    raidMarker = true, rareIndicator = true, questIndicator = true,
    questText = true, factionIndicator = true,
}
local DEFAULT_CORE_SLOT = {
    debuffs = "top", buffs = "left", cc = "right",
    raidMarker = "topright", rareIndicator = "topleft", questIndicator = "topleft",
    questText = "topright", factionIndicator = "topleft",
}
local VALID_LAST_SLOTS = {
    top = true, bottom = true, left = true, right = true,
    topleft = true, topright = true,
}
local VIS_SIDES = { none = "None", left = "Left", right = "Right", center = "Center" }
local VIS_SLOTS = { none = "None", top = "Top", bottom = "Bottom", left = "Left", right = "Right",
    topleft = "Top Left", topright = "Top Right" }
local VIS_UNSET = "__unset"

function Visibility.Value(db, key)
    if db and db[key] ~= nil then return db[key] end
    return ns._NPO_OptEnv.defaults[key]
end

function Visibility.Snapshot(db, kind)
    local values = {}
    for _, key in ipairs(VIS_KEYS[kind] or {}) do
        if key == "_lastSlot" then
            local ls = type(db.independentLastSlots) == "table" and db.independentLastSlots[kind] or nil
            values._lastSlot = ls == nil and VIS_UNSET or ls
        elseif db[key] == nil then
            values[key] = VIS_UNSET
        else
            values[key] = db[key]
        end
    end
    return values
end

local function LegacyQuestView(db)
    if ns.NP_LegacyQuestText then return ns.NP_LegacyQuestText(db) == true end
    if db and db.questTextSlot ~= nil then return false end
    local r = Visibility.Value(db, "replaceQuestIconWithObjective")
    if r ~= true then return false end
    local cs = Visibility.Value(db, "classificationSlot") or "none"
    if cs == "none" then return false end
    return Visibility.Value(db, "classificationHideQuest") ~= true
end

function Visibility.Allowed(db, kind)
    if not db then return false end
    if (kind == "debuffs" or kind == "cc") and Visibility.Value(db, "debuffIncludeCC") == true then return false end
    if kind == "levelBox" then
        return EUI.BlizzStyle and EUI.BlizzStyle.Forever and EUI.BlizzStyle.Forever("nameplates") == true
            and ns.NP_BLIZZ and ns.NP_AtlasOK and ns.NP_AtlasOK(ns.NP_BLIZZ.lvlBg) == true
    end
    if kind == "nameRaidMarker" then
        return ns.FindNameSlot and ns.FindNameSlot(db) ~= nil
    end
    if kind == "castTarget" and Visibility.Value(db, "castCombineNameTarget") == true then return false end
    return VIS_KEYS[kind] ~= nil
end

function Visibility.SlotOf(db, kind)
    if ROWS[kind] then return Visibility.Value(db, kind == "cc" and "ccSlot" or kind == "debuffs" and "debuffSlot" or "buffSlot") or "none" end
    if kind == "raidMarker" then return Visibility.Value(db, "raidMarkerPos") or "none" end
    if kind == "rareIndicator" then
        if Visibility.Value(db, "classificationHideRare") == true then return "none" end
        return Visibility.Value(db, "classificationSlot") or "none"
    end
    if kind == "questIndicator" then
        if ns.NP_QuestIconOn then
            if not ns.NP_QuestIconOn(db) then return "none" end
            return Visibility.Value(db, "classificationSlot") or "none"
        end
        if Visibility.Value(db, "classificationHideQuest") == true or LegacyQuestView(db) then return "none" end
        return Visibility.Value(db, "classificationSlot") or "none"
    end
    if kind == "questText" then
        if ns.NP_GetQuestTextSlot then return ns.NP_GetQuestTextSlot(db) or "none" end
        if db and db.questTextSlot ~= nil then return db.questTextSlot end
        if LegacyQuestView(db) then return Visibility.Value(db, "classificationSlot") or "none" end
        return "none"
    end
    if kind == "factionIndicator" then
        if Visibility.Value(db, "classificationIncludeFaction") == true then
            return Visibility.Value(db, "classificationSlot") or "none"
        end
        return Visibility.Value(db, "factionSlot") or "none"
    end
    return "none"
end

function Visibility.Read(db, kind)
    if kind == "combine" then return Visibility.Value(db, "castCombineNameTarget") == true end
    if kind == "levelBox" then return not Visibility.Value(db, "foreverHideLevelBox") end
    if kind == "castIcon" then return Visibility.Value(db, "showCastIcon") == true end
    if kind == "arrows" then return Visibility.Value(db, "showTargetArrows") == true end
    if kind == "classPower" then return Visibility.Value(db, "showClassPower") == true end
    if kind == "nameRaidMarker" then return Visibility.Value(db, "nameRaidMarkerEnabled") == true end
    if kind == "castTime" then
        if Visibility.Value(db, "showCastTimer") ~= true then return "none" end
        return Visibility.Value(db, "castTimerSide")
    end
    if VIS_SLOT_KINDS[kind] then
        return Visibility.SlotOf(db, kind) ~= "none"
    end
    return Visibility.Value(db, kind == "castText" and "castNameSide" or "castTargetSide")
end

function Visibility.Plan(db, kind, value)
    if not Visibility.Allowed(db, kind) then return end
    local values = Visibility.Snapshot(db, kind)
    if VIS_SLOT_KINDS[kind] then
        local targetSlot
        if type(value) == "boolean" then
            if value then
                local cur = Visibility.SlotOf(db, kind)
                if cur ~= "none" then
                    targetSlot = cur
                else
                    local remembered = type(db.independentLastSlots) == "table" and db.independentLastSlots[kind]
                    targetSlot = (remembered and VALID_LAST_SLOTS[remembered]) and remembered or DEFAULT_CORE_SLOT[kind]
                end
            else
                local cur = Visibility.SlotOf(db, kind)
                if cur and VALID_LAST_SLOTS[cur] then
                    values._lastSlot = cur
                end
                targetSlot = "none"
            end
        elseif VIS_SLOTS[value] then
            if value == "none" then
                local cur = Visibility.SlotOf(db, kind)
                if cur and VALID_LAST_SLOTS[cur] then values._lastSlot = cur end
            else
                values._lastSlot = value
            end
            targetSlot = value
        else
            return
        end
        if ROWS[kind] then
            values[kind == "cc" and "ccSlot" or kind == "debuffs" and "debuffSlot" or "buffSlot"] = targetSlot
        elseif kind == "raidMarker" then
            values.raidMarkerPos = targetSlot
        elseif kind == "rareIndicator" or kind == "questIndicator" then
            -- Materialize legacy replaceQuestIconWithObjective into the planned snapshot
            -- so Undo restores the exact pre-materialization keys including nil.
            if db.questTextSlot == nil then
                local legacy = LegacyQuestView(db)
                local cs = Visibility.Value(db, "classificationSlot") or "none"
                values.questTextSlot = legacy and cs or "none"
                if legacy then values.classificationHideQuest = true end
            end
            local hideKey = kind == "rareIndicator" and "classificationHideRare" or "classificationHideQuest"
            local otherKey = kind == "rareIndicator" and "classificationHideQuest" or "classificationHideRare"
            local otherHidden = values[otherKey] == VIS_UNSET and (Visibility.Value(db, otherKey) == true) or (values[otherKey] == true)
            local oldSlot = Visibility.Value(db, "classificationSlot") or "none"
            local incFac = Visibility.Value(db, "classificationIncludeFaction") == true
            if targetSlot == "none" then
                if otherHidden or oldSlot == "none" then
                    if incFac then
                        values.classificationIncludeFaction = false
                        if oldSlot ~= "none" then values.factionSlot = oldSlot end
                    end
                    values.classificationSlot = "none"
                    values.classificationHideRare = false
                    values.classificationHideQuest = false
                else
                    values[hideKey] = true
                end
            else
                if oldSlot == "none" then
                    if incFac then
                        values.classificationIncludeFaction = false
                    end
                    values[otherKey] = true
                    values.classificationSlot = targetSlot
                elseif type(value) ~= "boolean" and oldSlot ~= targetSlot then
                    if incFac then
                        values.classificationIncludeFaction = false
                        values.factionSlot = oldSlot
                    end
                    values.classificationSlot = targetSlot
                end
                values[hideKey] = false
            end
        elseif kind == "questText" then
            if db.questTextSlot == nil and LegacyQuestView(db) then
                values.classificationHideQuest = true
            end
            values.questTextSlot = targetSlot
        elseif kind == "factionIndicator" then
            values.classificationIncludeFaction = false
            values.factionSlot = targetSlot
        end
    elseif VIS_TOGGLES[kind] then
        if type(value) ~= "boolean" then return end
        if kind == "levelBox" then values.foreverHideLevelBox = value and VIS_UNSET or true
        elseif kind == "combine" then values.castCombineNameTarget = value
        elseif kind == "castIcon" then values.showCastIcon = value
        elseif kind == "classPower" then values.showClassPower = value
        elseif kind == "nameRaidMarker" then values.nameRaidMarkerEnabled = value
        else values.showTargetArrows = value end
    elseif kind == "castTime" then
        if value ~= "none" and value ~= "left" and value ~= "right" then return end
        values.showCastTimer = value ~= "none"
        if value ~= "none" then values.castTimerSide = value end
    else
        if not VIS_SIDES[value] then return end
        local key = kind == "castText" and "castNameSide" or "castTargetSide"
        local other = kind == "castText" and "castTargetSide" or "castNameSide"
        values[key] = value
        if value ~= "none" and Visibility.Value(db, other) == value then
            if kind ~= "castText" or Visibility.Value(db, "castCombineNameTarget") ~= true then
                return nil, "conflict"
            end
            values.castTargetSide = "none"
        end
    end
    return values
end

local VIS_BOOL_KEYS = {
    showCastIcon = true, foreverHideLevelBox = true, showCastTimer = true,
    showTargetArrows = true, castCombineNameTarget = true, showClassPower = true,
    nameRaidMarkerEnabled = true, classificationHideRare = true,
    classificationHideQuest = true, classificationIncludeFaction = true,
}
local VIS_SLOT_KEYS = {
    buffSlot = true, debuffSlot = true, ccSlot = true, raidMarkerPos = true,
    classificationSlot = true, factionSlot = true, questTextSlot = true,
}

function Visibility.Write(db, kind, values)
    if not Visibility.Allowed(db, kind) or type(values) ~= "table" then return false end
    local keys = VIS_KEYS[kind]
    for key in pairs(values) do
        local found
        for _, expected in ipairs(keys) do if expected == key then found = true end end
        if not found then return false end
    end
    for _, key in ipairs(keys) do
        local value = values[key]
        if value == nil then return false end
        if value ~= VIS_UNSET then
            if key == "_lastSlot" then
                if not VALID_LAST_SLOTS[value] then return false end
            elseif VIS_BOOL_KEYS[key] then
                if type(value) ~= "boolean" then return false end
            elseif VIS_SLOT_KEYS[key] then
                if not VIS_SLOTS[value] then return false end
            elseif not VIS_SIDES[value] or (key == "castTimerSide" and value ~= "left" and value ~= "right") then
                return false
            end
        end
    end
    for _, key in ipairs(keys) do
        if key == "_lastSlot" then
            if values._lastSlot == VIS_UNSET then
                if type(db.independentLastSlots) == "table" then
                    db.independentLastSlots[kind] = nil
                    if next(db.independentLastSlots) == nil then db.independentLastSlots = nil end
                end
            else
                if type(db.independentLastSlots) ~= "table" then db.independentLastSlots = {} end
                db.independentLastSlots[kind] = values._lastSlot
            end
        elseif values[key] == VIS_UNSET then
            db[key] = nil
        else
            db[key] = values[key]
        end
    end
    return true
end

local function NativeKey(kind, field)
    local cfg = NATIVE[kind]
    if SUFFIX[field] then return cfg.duration .. "DurationText" .. SUFFIX[field] end
    return cfg[field]
end

local function NativeValue(db, kind, field)
    local key = NativeKey(kind, field)
    if db[key] ~= nil then return db[key] end
    local defaults = ns._NPO_OptEnv.defaults
    if SUFFIX[field] then
        key = "auraDurationText" .. SUFFIX[field]
        if db[key] ~= nil then return db[key] end
    elseif field == "timer" then
        return db.auraTextPosition or defaults.auraTextPosition
    end
    return defaults[key]
end

local function ValidNative(field, value)
    local range = NUMERIC[field]
    if range then return type(value) == "number" and value >= range[1] and value <= range[2]
        and value == math.floor(value) end
    if field == "textColor" then
        return type(value) == "table"
            and type(value.r) == "number" and value.r >= 0 and value.r <= 1
            and type(value.g) == "number" and value.g >= 0 and value.g <= 1
            and type(value.b) == "number" and value.b >= 0 and value.b <= 1
    end
    if field == "crop" or field == "border" then return type(value) == "boolean" end
    return field == "timer" and OPTS.TIMER_LABEL[value] ~= nil
end

local function Targets(pv, kind)
    if ROWS[kind] then return pv[ROWS[kind]] end
    return Elements.Targets(pv, kind)
end

local function Position(db, kind)
    if Elements and Elements.Anchors then
        local a = Elements.Anchors.Get(db, kind)
        if a then return a.x, a.y end
    end
    if Elements and Elements.ElementOffset then return Elements.ElementOffset(db, kind) end
    if Elements and Elements.Supports(kind) then return Elements.Offset(db, kind) end
    return ns.NP_AuraPosition(db, kind)
end

local function PositionStore(db, kind)
    if Elements and Elements.Supports(kind) then return db.elementPositionOffsets end
    return db.auraPositionOffsets
end

local function RowBounds(pv, kind)
    if SETTINGS_ONLY[kind] then return nil end
    local left, right, bottom, top
    for _, icon in ipairs(Targets(pv, kind)) do
        if icon:IsShown() then
            local l, r, b, t = icon:GetLeft(), icon:GetRight(), icon:GetBottom(), icon:GetTop()
            if l and r and b and t then
                left = left and math.min(left, l) or l
                right = right and math.max(right, r) or r
                bottom = bottom and math.min(bottom, b) or b
                top = top and math.max(top, t) or t
            end
        end
    end
    return left, right, bottom, top
end

local function OffsetFrame(frame, offsets)
    if not frame or not frame:IsShown() or frame:GetNumPoints() ~= 1 then return end
    local own = offsets[frame]
    local point, relative, relPoint, x, y = frame:GetPoint()
    local previous = offsets[relative]
    if not own and not previous then return end
    frame:ClearAllPoints()
    frame:SetPoint(point, relative, relPoint,
        x + (own and own.x or 0) - (previous and previous.x or 0),
        y + (own and own.y or 0) - (previous and previous.y or 0))
end

-- Preview only: its mock icons and their anchor offsets are ordinary Lua data.
function ns.NPO_OffsetPreviewAuras(pv, db, ...)
    if db.auraPositionSchema == 2 then return end
    local offsets
    for _, kind in ipairs(AURA_KINDS) do
        local x, y = Position(db, kind)
        if x ~= 0 or y ~= 0 then
            offsets = offsets or {}
            local offset = { x = x, y = y }
            for _, icon in ipairs(pv[ROWS[kind]]) do offsets[icon] = offset end
        end
    end
    if not offsets then return end
    for _, kind in ipairs(AURA_KINDS) do
        for _, icon in ipairs(pv[ROWS[kind]]) do OffsetFrame(icon, offsets) end
    end
    for i = 1, select("#", ...) do OffsetFrame((select(i, ...)), offsets) end
end

function ns.NPO_PlaceIndependentPreview(f, health, db, kind, slot, index, count, w, h, pitch)
    local x, y = Position(db, kind)
    local i = index - 1
    local p, rp
    local explicitGrowth = Elements and Elements.HasExplicitGrowth and Elements.HasExplicitGrowth(db, kind)
    local growth = (Elements and Elements.ElementGrowth)
        and Elements.ElementGrowth(db, kind, slot)
        or (db[slot .. "SlotGrowth"] or (slot == "topleft" and "left" or "right"))
    if slot == "top" then
        p, rp = "BOTTOM", "TOP"
        if not explicitGrowth then x = x + (index - (count + 1) / 2) * pitch end
    elseif slot == "bottom" then
        p, rp = "TOP", "BOTTOM"
        if not explicitGrowth then x = x + (index - (count + 1) / 2) * pitch end
    elseif slot == "left" then
        p, rp = "BOTTOMRIGHT", "BOTTOMLEFT"
        if not explicitGrowth then x = x - i * pitch end
    elseif slot == "right" then
        p, rp = "BOTTOMLEFT", "BOTTOMRIGHT"
        if not explicitGrowth then x = x + i * pitch end
    elseif slot == "topleft" or slot == "topright" then
        local left = slot == "topleft"
        p, rp = left and "BOTTOMLEFT" or "BOTTOMRIGHT", left and "TOPLEFT" or "TOPRIGHT"
        if growth == "up" then y = y + i * (pitch - w + h)
        else x = x + (growth == "left" and -1 or 1) * i * pitch end
    else return end
    if explicitGrowth and slot ~= "topleft" and slot ~= "topright" then
        if growth == "up" then y = y + i * (pitch - w + h)
        else
            -- The game centers the whole row and starts at its left end, whichever way it grows.
            if slot == "top" or slot == "bottom" then x = x - (count - 1) / 2 * pitch end
            x = x + (growth == "left" and -1 or 1) * i * pitch
        end
    end
    f:ClearAllPoints()
    f:SetPoint(p, health, rp, x, y)
end

-- The preview's side icon sizes (its own frames: measuring them is fine).
local PREVIEW_ARROW_ICONS = {
    raidMarker = "_raidFrame", rareIndicator = "_classIcon", questIndicator = "_questIcon",
    questText = "_questTextFrame", factionIndicator = "_factionIcon",
}
local function PreviewArrowIconSize(pv, kind)
    local f = pv and pv[PREVIEW_ARROW_ICONS[kind]]
    if f and f:IsShown() then return f:GetWidth(), f:GetHeight() end
end

-- The live Automatic arrow's side row (ns.NPC_ArrowSideRow), on the preview's sample rows:
-- the first row in that side's slot beside the bar meeting the arrow's span, and how far
-- its outer edge sits past the bar's edge (the live arrow hugs the engine-sized row there).
local function PreviewArrowRowReach(pv, db, health, side, a0, a1)
    local hl, hr, hb = health:GetLeft(), health:GetRight(), health:GetBottom()
    if not (hl and hr and hb) then return nil end
    for _, kind in ipairs(AURA_KINDS) do
        local l, r, b, t = RowBounds(pv, kind)
        if l and Elements.ArrowRowMeets(db, kind, side, a0, a1, t - b) then
            return side == "left" and (hl - l) or (r - hr)
        end
    end
end

-- The live Automatic arrow's side guest (the Kick Tracker's icons), on the editor preview's
-- kick sample: on the arrow's side (the Kick Tracker's Anchor, LEFT unless RIGHT / TOP /
-- BOTTOM) and meeting its span by the live provider's rule (centre over the bar's centre
-- within half the two heights), how far its outer edge sits past the bar's edge.
local function PreviewArrowKickReach(pv, health, side, ah)
    local kf = pv and pv._kickFrame
    if not (kf and kf:IsShown()) then return nil end
    local ks = kf._side
    if ks ~= "RIGHT" and ks ~= "TOP" and ks ~= "BOTTOM" then ks = "LEFT" end
    if ks ~= (side == "left" and "LEFT" or "RIGHT") then return nil end
    local hl, hr, hb, ht = health:GetLeft(), health:GetRight(), health:GetBottom(), health:GetTop()
    local l, r, b, t = kf:GetLeft(), kf:GetRight(), kf:GetBottom(), kf:GetTop()
    if not (hl and hr and hb and ht and l and r and b and t) then return nil end
    if math.abs((b + t) / 2 - (hb + ht) / 2) >= ((t - b) + ah) / 2 then return nil end
    return side == "left" and (hl - l) or (r - hr)
end

function ns.NPO_IndependentPreviewArrows(health, arrows, aw, ah, leftPush, rightPush, db, pv)
    local dx, offsetY = ns.NP_AuraPosition(db, "arrows")
    local auto = Elements and Elements.ArrowRowMeets and Elements.ArrowAnchorMode(db) == "auto"
    local spacing = auto and Elements.ArrowSpacing(db) or 0
    local barH = health:GetHeight()
    for _, side in ipairs({ "left", "right" }) do
        local push
        if Elements and Elements.ArrowSidePush then
            push = Elements.ArrowSidePush(db, pv, side, offsetY, ah, true)
            -- The Target, Focus & Hover plate (pv._mode) draws no cast bar, so no cast icon.
            if pv and pv._mode then
                push = push - Elements.CastIconArrowReserve(db, pv, side, offsetY, ah, true)
            end
        else
            push = side == "left" and leftPush or rightPush
        end
        local x = 8 + aw / 2 + push
        if auto then
            local rowReach = PreviewArrowRowReach(pv, db, health, side, (barH - ah) / 2 + offsetY, (barH + ah) / 2 + offsetY)
            if rowReach then
                x = 8 + aw / 2 + spacing - (db.sideAuraXOffset or 2) + rowReach
            else
                local reach = Elements.ArrowIconReach(db, side, offsetY, ah, PreviewArrowIconSize, pv)
                if reach > push - spacing then x = 8 + aw / 2 + reach + spacing end
            end
            -- The kick sample does not step past a side row as the live icons do, so the
            -- arrow clears whichever reaches farther (live, the kick icons always do).
            local kickReach = PreviewArrowKickReach(pv, health, side, ah)
            if kickReach then x = math.max(x, 8 + aw / 2 + spacing + kickReach) end
        end
        if side == "left" then x = -x end
        local edge = side == "left" and "LEFT" or "RIGHT"
        local dy = (ah - health:GetHeight()) / 2
        local f = arrows[side]
        f:ClearAllPoints()
        f:SetPoint("TOP", health, "TOP" .. edge, EUI.PP.Scale(x) + dx, EUI.PP.Scale(dy) + offsetY)
        f:SetPoint("BOTTOM", health, "BOTTOM" .. edge, EUI.PP.Scale(x) + dx, EUI.PP.Scale(-dy) + offsetY)
        f:SetWidth(aw)
    end
end

local function RoundWithinRange(v)
    if v >= -UI.LIMIT and v <= UI.LIMIT then return math.floor(v + 0.5) end
    return v
end

local function MigrationBounds(frame)
    if not frame or not frame:IsShown() then return end
    local l, r, b, t = frame:GetLeft(), frame:GetRight(), frame:GetBottom(), frame:GetTop()
    if l and r and b and t and l > -math.huge and r < math.huge
        and b > -math.huge and t < math.huge and r > l and t > b then
        return l, r, b, t
    end
end

local function MigrationPositions(pv, db, native)
    local slots
    if not native then
        local ds, bs, cs = ns.GetAuraSlots()
        slots = { debuffs = ds, buffs = bs, cc = cs }
    end
    local hl, hr, hb, ht = MigrationBounds(pv._health)
    if not hl then return nil end
    local positions = {}
    for _, kind in ipairs(AURA_KINDS) do
        local old
        if type(db.auraPositionOffsets) == "table" then old = db.auraPositionOffsets[kind] end
        if old ~= nil and (type(old) ~= "table" or type(old.x) ~= "number" or type(old.y) ~= "number") then return nil end
        local x, y = old and old.x or 0, old and old.y or 0
        local slot
        if native then slot = Visibility.SlotOf(db, kind) else slot = slots[kind] end
        if not VIS_SLOTS[slot] then return nil end
        if slot ~= "none" then
            if native then x, y = 0, 0 end
            local icons = Targets(pv, kind)
            if not icons or #icons == 0 then return nil end
            for _, icon in ipairs(icons) do
                if not MigrationBounds(icon) then return nil end
            end
            local l, r, b, t = RowBounds(pv, kind)
            if native and (slot == "topleft" or slot == "topright") then
                -- A shared leftward chain can lay out its icons in reverse order.
                -- Recover the starting edge from the bounds and the growth direction.
                local firstLeft, firstRight = MigrationBounds(icons[1])
                local width = firstRight - firstLeft
                local growth = Visibility.Value(db, slot .. "SlotGrowth")
                if slot == "topleft" and (not growth or growth == "left") then l = r - width
                elseif slot == "topright" and (not growth or growth == "right") then r = l + width end
            end
            if slot == "top" then x, y = x + (l + r - hl - hr) / 2, y + b - ht
            elseif slot == "bottom" then x, y = x + (l + r - hl - hr) / 2, y + t - hb
            elseif slot == "left" then x, y = x + r - hl, y + b - hb
            elseif slot == "right" then x, y = x + l - hr, y + b - hb
            elseif slot == "topleft" then x, y = x + l - hl, y + b - ht
            elseif slot == "topright" then x, y = x + r - hr, y + b - ht end
        end
        positions[kind] = { x = RoundWithinRange(x), y = RoundWithinRange(y) }
    end
    return positions
end

local function Notify(message)
    local handle = EUI:ShowConfirmPopup({
        title = EllesmereUI.L("Independent Element Positions"), message = message,
        confirmText = EllesmereUI.L("Close"), hideCancel = true,
    })
    if editor and editor:IsShown() then editor.confirmHandle = handle end
end

local function CancelMigration()
    local request = pendingMigration
    pendingMigration = nil
    if migrationEvents then migrationEvents:UnregisterAllEvents() end
    if request then EUI:CloseConfirmPopup(request.handle) end
end

local function SelectIndependent(db, repaint)
    local M = ns.NPO_PositionMigration
    -- A profile with no native deviations switches at once. Its new position tables replay
    -- only through a transaction, which takes over the dropdown's own step: one Undo puts
    -- the profile back on Slot Based, and the steps before it stay.
    if M.CanInitializeFresh(db) then
        local function Refresh()
            ns.NP_RefreshAuraPositions()
            repaint()
        end
        local name0, spec0, cond0 = M.ContextToken()
        local ok, status = EUI._UndoCommitTransaction(
            EditorTx.undoAnchorFrame, EllesmereUI.L("Element Positions"), false, ns.NP_GetProfile,
            Refresh, function()
                if not M.InitializeFresh(db) then error("Stale Independent switch", 0) end
            end, {
                validateSide = function(_, root)
                    local name, spec, condition = M.ContextToken()
                    return root == db and name == name0 and spec == spec0
                        and condition == cond0 and not M.IsContextBlocked()
                end,
            })
        -- Not recording (no undo history to join): switch without a step, as before.
        if not ok and status == "not_recording" then ok = M.InitializeFresh(db) end
        if ok then
            Refresh()
            EUI:RefreshPage()
            return
        end
    end
    local pv = ns._NPO_OptEnv.optState.activePreview
    if not (pv and pv:IsVisible()) then
        Notify(EllesmereUI.L("Invalid position data"))
        return
    end
    local native = M.HasNativePositions(db) and db.independentAuraPositions ~= true
    local measured, positions = pcall(function()
        if native then
            if not pv.Update then return end
            pv:Update()
        end
        if ns.NP_GetProfile() ~= db or ns._NPO_OptEnv.optState.activePreview ~= pv or not pv:IsVisible() then return end
        return MigrationPositions(pv, db, native)
    end)
    if not measured or not positions then Notify(EllesmereUI.L("Invalid position data")); return end
    local tx = M.Stage(db, positions)
    if not tx then Notify(EllesmereUI.L("Invalid profile. No data was changed.")); return end
    local valid, reason = M.ValidatePositions(tx.profile.auraPositionOffsets)
    if not valid then
        local over = {}
        for _, kind in ipairs({ "debuffs", "buffs", "cc", "kick", "arrows" }) do
            local v = tx.profile.auraPositionOffsets[kind]
            if math.abs(v.x) > UI.LIMIT or math.abs(v.y) > UI.LIMIT then
                over[#over + 1] = EllesmereUI.L(LABELS[kind])
            end
        end
        if over[1] then reason = reason .. ": " .. table.concat(over, ", ") end
        Notify(reason)
        return
    end
    local text = EllesmereUI.L("Conversion is approximate. Groups may overlap. Use Open Editor to adjust positions. Switch to Slot Based to use Core Positions again.")
    local request = {}
    pendingMigration = request
    if not migrationEvents then
        migrationEvents = CreateFrame("Frame")
        migrationEvents:SetScript("OnEvent", CancelMigration)
    end
    migrationEvents:RegisterEvent("PLAYER_REGEN_DISABLED")
    request.handle = EUI:ShowConfirmPopup({ title = EllesmereUI.L("Independent Element Positions"), message = text,
        confirmText = EllesmereUI.L("Accept"), cancelText = EllesmereUI.L("Cancel"),
        undoOwnStep = true,
        onDismiss = function()
            if pendingMigration == request then CancelMigration() end
        end,
        onCancel = function()
            if pendingMigration ~= request then return end
            CancelMigration()
            EUI:RefreshPage()
        end,
        onConfirm = function()
            if pendingMigration ~= request then return end
            CancelMigration()
            local function Refresh()
                ns.NP_RefreshAuraPositions()
                repaint()
            end
            local ok = ns._NPO_OptEnv.optState.activePreview == pv and pv:IsVisible()
                and EUI._UndoCommitTransaction(
                    EditorTx.undoAnchorFrame, EllesmereUI.L("Element Positions"), false, ns.NP_GetProfile,
                    Refresh, function()
                        if not M.Commit(tx) then error("Stale Independent migration", 0) end
                    end, {
                        validateSide = function(_, root)
                            local name, spec, condition = M.ContextToken()
                            return root == db and name == tx.profileName and spec == tx.spec
                                and condition == tx.condition and not M.IsContextBlocked()
                        end,
                    })
            if not ok then
                Notify(EllesmereUI.L("Invalid profile. No data was changed."))
                EUI:RefreshPage()
                return
            end
            Refresh()
            EUI:RefreshPage()
        end })
end

local function CloseEditorMenu(e)
    e.pickProfile = nil
    if e.menuCatcher then e.menuCatcher:Hide() end
    if e.pickMenu then e.pickMenu:Hide() end
end

local function SeatEditorMenu(e, button, menu)
    menu:SetFrameStrata(e:GetFrameStrata())
    menu:SetFrameLevel(e:GetFrameLevel() + 90)
    local scale = button:GetEffectiveScale()
    local screen = UIParent:GetHeight() * UIParent:GetEffectiveScale() / scale
    local below = button:GetBottom()
    local above = screen - button:GetTop()
    menu:ClearAllPoints()
    if below < menu:GetHeight() * menu:GetEffectiveScale() / scale + 2 and above > below then
        menu:SetPoint("BOTTOMRIGHT", button, "TOPRIGHT", 0, 2)
    else
        menu:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -2)
    end
end

local FinishResize, FinishNudge, Commit, TravelHistory
local Nudge = {}
ns.NPO_Nudge = Nudge

local function StopGesture(e)
    local g = e.gesture
    if e.snapFrame then e.snapFrame:SetScript("OnUpdate", nil) end
    if e.snapXGuide then e.snapXGuide:Hide(); e.snapYGuide:Hide() end
    if not g then return end
    e.gesture = nil
    e.ghost:StopMovingOrSizing()
    e.ghost:Hide()
    e.dragLabel:Hide()
    e.dragBorder:Hide()
    for _, saved in ipairs(g.icons) do
        local icon = saved.icon
        icon:ClearAllPoints()
        icon:SetParent(saved.parent)
        if saved.level then icon:SetFrameLevel(saved.level) end
        for _, point in ipairs(saved.points) do icon:SetPoint(unpack(point)) end
    end
    if e.decorate then e.decorate() end
end

local Clamp = Clamp

local function PanAxis(value, low, high, half)
    if high - low <= 2 * half then return (low + high) * 0.5 end
    return Clamp(value, low + half, high - half)
end

local function UpdateHitTargets(e, halfW, halfH)
    for _, kind in ipairs(KINDS) do
        local handle, box = e.handles[kind], e.bounds[kind]
        if handle and box then
            local left = math.max(box.left or math.huge, e.panX - halfW)
            local right = math.min(box.right or -math.huge, e.panX + halfW)
            local top = math.max(box.top or math.huge, e.panY - halfH)
            local bottom = math.min(box.bottom or -math.huge, e.panY + halfH)
            handle:ClearAllPoints()
            if left < right and top < bottom then
                handle:SetPoint("TOPLEFT", e.canvas, "TOPLEFT", left, -top)
                handle:SetSize(right - left, bottom - top)
                handle:Show()
            else
                handle:Hide()
            end
        end
    end
end

-- Canvas coordinates are in the renderer's units, with Y increasing down.
-- Panning changes an anchor only. It never changes the preview's scale.
local function Pan(e, x, y)
    if e.gesture or e.moving or not e.left then return end
    if FinishResize and not e.applying then FinishResize(e) end
    if FinishNudge and not e.applying then FinishNudge(e) end
    local view, canvas = e.viewport, e.canvas
    local ratio = view:GetEffectiveScale() / canvas:GetEffectiveScale()
    local halfW, halfH = view:GetWidth() * ratio * 0.5, view:GetHeight() * ratio * 0.5
    if e.lockView then
        local hx, hy = e.preview._health:GetCenter()
        if not (hx and hy) then return end
        local scale = e.preview:GetEffectiveScale() / canvas:GetEffectiveScale()
        x, y = hx * scale - canvas:GetLeft(), canvas:GetTop() - hy * scale
        e.panX, e.panY = x, y
    else
        e.panX = PanAxis(x, e.left, e.right, halfW)
        e.panY = PanAxis(y, e.top, e.bottom, halfH)
    end
    canvas:ClearAllPoints()
    canvas:SetPoint("TOPLEFT", view, "CENTER", -e.panX, e.panY)
    UpdateHitTargets(e, halfW, halfH)
    if e.decorate then e.decorate() end
end

local function CanvasPoint(e, x, y)
    local canvas = e.canvas
    local left, top = canvas:GetLeft(), canvas:GetTop()
    if not (left and top and x and y) then return end
    local ratio = e.preview:GetEffectiveScale() / canvas:GetEffectiveScale()
    return x * ratio - left, top - y * ratio
end

local function InViewport(view, x, y)
    local l, r, b, t = view:GetLeft(), view:GetRight(), view:GetBottom(), view:GetTop()
    if not (l and r and b and t) then return false end
    local scale = view:GetEffectiveScale()
    return x >= l * scale and x <= r * scale and y >= b * scale and y <= t * scale
end

local function CurrentProfile()
    return ns.NP_GetProfile()
end

local function ClearHistory(e)
    e.resizeGesture = nil
    if Nudge.StopRepeat then Nudge.StopRepeat(e, false) end
    e.nudgeGesture = nil
    Nudge.zHeld = false
    Nudge.heldShortcutKey = nil
    e.undo, e.redo = {}, {}
    if e.undoButton then e.undoButton:SetEnabled(false); e.redoButton:SetEnabled(false) end
end

local CopyPosition = EllesmereUI.Lite.DeepCopy

local function SameValue(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for key, value in pairs(a) do if not SameValue(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end

local function ElementVisible(e, kind)
    if not e.profile then return false end
    if SETTINGS_ONLY[kind] then return true end
    if CAST_SIZE[kind] then return Elements.CastAvailable(e.profile, kind) and RowBounds(e.preview, kind) ~= nil end
    if kind == "castIcon" then return Elements.CastIconAvailable(e.profile) and RowBounds(e.preview, kind) ~= nil end
    if kind == "arrows" then
        return Visibility.Value(e.profile, "showTargetArrows") == true
    elseif kind == "kick" then
        local db = _G._EMT_AceDB
        local cfg = db and db.profile and db.profile.kickTracker
        return cfg and cfg.enabled == true and cfg.showPlates ~= false
    elseif kind == "classPower" then
        return Visibility.Value(e.profile, "showClassPower") == true
    elseif kind == "raidMarker" or kind == "rareIndicator" or kind == "questIndicator"
        or kind == "questText" or kind == "factionIndicator" then
        return Elements.ActiveCoreSlot(e.profile, kind) ~= nil
    end
    return RowBounds(e.preview, kind) ~= nil
end

local function ReadValue(e, kind, field)
    if field == "visibility" then return Visibility.Snapshot(e.profile, kind) end
    if field == "absorbStylePair" then
        return {
            absorbStyle = e.profile.absorbStyle == nil and VIS_UNSET or e.profile.absorbStyle,
            absorbAlpha = e.profile.absorbAlpha == nil and VIS_UNSET or e.profile.absorbAlpha,
        }
    end
    local tsSlot = field:match("^textSlot:(.+)$")
    if tsSlot then return Elements.SnapshotTextSlot(e.profile, tsSlot) end
    if field == "nativeSizes" then
        local values = {}
        for _, slot in ipairs(CAST_SIZE[kind] and { CAST_SIZE[kind]:sub(1, -5) } or ns.textSlotKeys) do
            local key = slot .. "Size"
            if Elements.NativeEnabled(e.profile, kind, key) then
                if e.profile[key] == nil then values[key] = false else values[key] = e.profile[key] end
            end
        end
        return values
    end
    local native = field:match("^native:(.+)$")
    if native then
        if native == "bgAlpha" then
            if e.profile.bgAlpha == nil then return nil end
            return math.floor(e.profile.bgAlpha * 100 + 0.5)
        end
        return CopyPosition(e.profile[native])
    end
    if field == "elementStrata" then
        local ov = e.profile.elementStrataOverrides
        if type(ov) == "table" then return ov[kind] end
        return nil
    end
    if field == "elementGrowth" then
        local ov = e.profile.elementGrowthOverrides
        return type(ov) == "table" and ov[kind] or nil
    end
    if field == "anchorOffset" then
        local map = e.profile.elementAnchors
        return CopyPosition(type(map) == "table" and map[kind] or nil)
    end
    if field == "anchorPair" then
        local map = e.profile.elementAnchors
        local store = PositionStore(e.profile, kind)
        return {
            anchor = (type(map) == "table" and map[kind] ~= nil) and CopyPosition(map[kind]) or VIS_UNSET,
            offset = (type(store) == "table" and store[kind] ~= nil) and CopyPosition(store[kind]) or VIS_UNSET,
        }
    end
    if field == "size" then
        return e.profile[ns.NP_CORE_SIZE_KEY[kind == "cc" and "ccs" or kind]]
    end
    if field ~= "position" then return e.profile[NativeKey(kind, field)] end
    local positions = PositionStore(e.profile, kind)
    return CopyPosition(type(positions) == "table" and positions[kind] or nil)
end

function ns.NPO_SetAuraElementSize(db, elem, value)
    if db.independentAuraPositions == true and db.auraPositionSchema == 2
        and InCombatLockdown() then return false end
    if elem ~= "debuffs" and elem ~= "buffs" and elem ~= "ccs" then return false end
    if value ~= nil and (type(value) ~= "number" or not (value >= 10 and value <= 50)
        or value ~= math.floor(value)) then return false end
    db[ns.NP_CORE_SIZE_KEY[elem]] = value
    return true
end

-- The applied conditional's id while it holds a Nameplates setting (the rows the
-- normal page marks Override Active), else nil. It walks the conditional store, so
-- the editor keeps the answer in e.appliedCondition (read by CanEdit) and asks again
-- only at an open, a refresh and a conditional change.
function EditorTx.AppliedCondition()
    return EUI.Conditions_AppliedHolding("EllesmereUINameplates")
end

function EditorTx.ConditionMessage(gid)
    local group = EUI.Conditions_GroupById(gid)
    return string.format(EUI.L("Override Active: %s"), group and group.name or "?")
end

function EditorTx.CanKeepSession(e)
    if not (e and e:IsShown() and not InCombatLockdown()) then return false end
    if EUI._clickToEditActive or EUI._unlockModeSessionActive then return false end
    local M = ns.NPO_PositionMigration
    if M.IsContextBlocked() then return false end
    local name, spec = M.ContextToken()
    if name ~= e.sessionProfileName or spec ~= e.sessionSpec then return false end
    local src = e.sourceProfile
    if not src or CurrentProfile() ~= src then return false end
    if src.independentAuraPositions ~= true or src.auraPositionSchema ~= 2 then return false end
    return e.profile ~= nil and e.profile.independentAuraPositions == true and e.profile.auraPositionSchema == 2
end

local function CanEdit(e)
    return not EUI._prebuilding and EditorTx.CanKeepSession(e) and e:IsVisible()
        and not e.appliedCondition
end

-- Transactional working-copy diff, conflict check, atomic commit and runtime refresh.
do
    local OFFSET_STORES = {
        auraPositionOffsets = true,
        elementPositionOffsets = true,
        independentLastSlots = true,
        elementStrataOverrides = true,
        elementGrowthOverrides = true,
        elementAnchors = true,
    }

    local DeepCopy = CopyPosition
    EditorTx.DeepCopy = DeepCopy
    local DeepEqual = SameValue
    EditorTx.DeepEqual = DeepEqual

    function EditorTx.ComputeDiff(baseline, draft)
        local diff = {}
        if type(baseline) ~= "table" or type(draft) ~= "table" then return diff end
        local seen = {}
        local function checkKey(k)
            if seen[k] then return end
            seen[k] = true
            local bv, dv = rawget(baseline, k), rawget(draft, k)
            if OFFSET_STORES[k] then
                if DeepEqual(bv, dv) then return end
                local bt = type(bv) == "table" and bv or nil
                local dt = type(dv) == "table" and dv or nil
                local subSeen = {}
                local function checkSub(sk)
                    if subSeen[sk] then return end
                    subSeen[sk] = true
                    local bsv, dsv
                    if bt then bsv = rawget(bt, sk) end
                    if dt then dsv = rawget(dt, sk) end
                    if not DeepEqual(bsv, dsv) then
                        diff[#diff + 1] = {
                            store = k, kind = sk,
                            hadStoreOld = bt ~= nil,
                            hasStoreNew = dt ~= nil,
                            hadOld = bsv ~= nil, old = DeepCopy(bsv),
                            hasNew = dsv ~= nil, new = DeepCopy(dsv),
                        }
                    end
                end
                if bt then for sk in pairs(bt) do checkSub(sk) end end
                if dt then for sk in pairs(dt) do checkSub(sk) end end
            elseif not DeepEqual(bv, dv) then
                diff[#diff + 1] = {
                    key = k,
                    hadOld = bv ~= nil, old = DeepCopy(bv),
                    hasNew = dv ~= nil, new = DeepCopy(dv),
                }
            end
        end
        for k in pairs(baseline) do checkKey(k) end
        for k in pairs(draft) do checkKey(k) end
        return diff
    end

    function EditorTx.HasChanges(baseline, draft)
        return #EditorTx.ComputeDiff(baseline, draft) > 0
    end

    function EditorTx.ValidateSide(diff, side, root)
        if type(root) ~= "table" or type(diff) ~= "table" then return false end
        local isNew = (side == "new")
        for i = 1, #diff do
            local d = diff[i]
            local expectedHas, expectedVal
            if isNew then
                expectedHas, expectedVal = d.hasNew, d.new
            else
                expectedHas, expectedVal = d.hadOld, d.old
            end
            if d.store then
                local st = rawget(root, d.store)
                local cur
                if type(st) == "table" then cur = rawget(st, d.kind) end
                if expectedHas then
                    if cur == nil or not DeepEqual(cur, expectedVal) then return false end
                else
                    if cur ~= nil then return false end
                end
            else
                local cur = rawget(root, d.key)
                if expectedHas then
                    if cur == nil or not DeepEqual(cur, expectedVal) then return false end
                else
                    if cur ~= nil then return false end
                end
            end
        end
        return true
    end

    function EditorTx.HasExternalConflict(source, baseline, diff)
        if type(source) ~= "table" or type(baseline) ~= "table" then return true end
        return not EditorTx.ValidateSide(diff, "old", source)
    end

    function EditorTx.ApplyDiffToProfile(source, diff)
        for i = 1, #diff do
            local d = diff[i]
            if d.store then
                if d.hasNew then
                    local st = rawget(source, d.store)
                    if type(st) ~= "table" then
                        st = {}
                        source[d.store] = st
                    end
                    st[d.kind] = DeepCopy(d.new)
                else
                    local st = rawget(source, d.store)
                    if type(st) == "table" then
                        st[d.kind] = nil
                        if not d.hasStoreNew and next(st) == nil then
                            source[d.store] = nil
                        end
                    end
                end
            else
                if d.hasNew then
                    source[d.key] = DeepCopy(d.new)
                else
                    source[d.key] = nil
                end
            end
        end
    end

    function EditorTx.UpdateDirtyState(e)
        if not e then return end
        local dirty = e.baseline ~= nil and e.profile ~= nil and EditorTx.HasChanges(e.baseline, e.profile)
        e.dirty = dirty
        if e.applyButton then e.applyButton:SetEnabled(dirty and CanEdit(e)) end
    end

    local refreshingRuntime = false
    function EditorTx.RefreshRuntime(repaintFn)
        if refreshingRuntime then return end
        refreshingRuntime = true
        local ok, err = pcall(function()
            ns.NP_RefreshAuraPositions()
            Elements.Refresh()
            ns.RefreshAllSettings()
            -- The editor writes the Elite/Rare, Quest and Quest Objective Text settings: a
            -- unit cached before them never gets its objective text without this (as every
            -- Core Positions writer of those settings does).
            ns.RefreshQuestObjective()
            if repaintFn then repaintFn() end
        end)
        refreshingRuntime = false
        if not ok then error(err, 0) end
    end

    -- Every close hides the editor at once (owner 2026-12-15: no closing animation); in
    -- place, its OnHide puts the options window back (Launch.Return).
    function EditorTx.Discard(e)
        if not e then return end
        e.dirty = false
        if e.applyButton then e.applyButton:SetEnabled(false) end
        if e:IsShown() then e:Hide() end
    end

    function EditorTx.Commit(e)
        if not e then return false, "no_editor" end
        if e.colorTx then e.colorTx.cancel(true) end
        CloseEditorMenu(e)
        FinishResize(e)
        FinishNudge(e)
        StopGesture(e)
        if not CanEdit(e) then
            local gid = EditorTx.AppliedCondition()
            Notify(gid and EditorTx.ConditionMessage(gid) or EllesmereUI.L("Session context changed or editing is blocked. No data was changed."))
            return false, "invalid_context"
        end
        local M = ns.NPO_PositionMigration
        if not M.ValidateProfile(e.profile) then
            Notify(EllesmereUI.L("Invalid position data"))
            return false, "invalid_data"
        end
        local diff = EditorTx.ComputeDiff(e.baseline, e.profile)
        if #diff == 0 then
            EditorTx.Discard(e)
            return true, "noop"
        end
        if EditorTx.HasExternalConflict(e.sourceProfile, e.baseline, diff) then
            Notify(EllesmereUI.L("Affected settings were modified externally since this session opened. Apply aborted without partial writes."))
            return false, "conflict"
        end
        local anchorFrame = e.undoAnchorFrame or EUI._panelBody or EUI._mainFrame
        local repaintFn = e.repaint
        local name, spec, condition = M.ContextToken()
        local expectedSource = e.sourceProfile
        local ok, status, stepOrErr = EUI._UndoCommitTransaction(
            anchorFrame,
            EllesmereUI.L("Nameplate Element Editor Session"),
            false,
            function() return ns.NP_GetProfile() end,
            function()
                EditorTx.RefreshRuntime(repaintFn)
            end,
            function(root)
                if root ~= expectedSource or not CanEdit(e) then error("Editor context changed during Apply", 0) end
                EditorTx.ApplyDiffToProfile(root, diff)
            end,
            {
                validateSide = function(side, root)
                    local currentName, currentSpec, currentCondition = M.ContextToken()
                    if root ~= expectedSource or currentName ~= name or currentSpec ~= spec
                        or currentCondition ~= condition or M.IsContextBlocked() then return false end
                    return EditorTx.ValidateSide(diff, side, root)
                end,
            }
        )
        if not ok then
            if status == "not_recording" then
                Notify(EllesmereUI.L("Apply needs the options panel open and no override being edited. Your changes are kept."))
            elseif status == "blocked" or status == "registration_failed" then
                Notify(EllesmereUI.L("Apply could not be added to Undo, so nothing was saved. Your changes are kept."))
            else
                Notify(EllesmereUI.L("Apply failed and was rolled back without partial writes."))
            end
            return false, status, stepOrErr
        end
        if status == "noop" then
            EditorTx.Discard(e)
            return true, "noop"
        end
        -- Committed with its Undo step: update the live nameplates once.
        local okRepaint, repaintErr = pcall(EditorTx.RefreshRuntime, repaintFn)
        EditorTx.Discard(e)
        -- A full rebuild: Apply can change which rows the page shows.
        pcall(EUI.RefreshPage, EUI, true)
        if not okRepaint then
            Notify(EllesmereUI.L("Changes were saved, but live nameplate refresh encountered an error."))
            return true, "committed_repaint_error", repaintErr
        end
        return true, "committed", stepOrErr
    end

    function EditorTx.RequestClose(e)
        if not e or not e:IsShown() then return end
        if e.colorTx then e.colorTx.cancel(true) end
        CloseEditorMenu(e)
        FinishResize(e)
        FinishNudge(e)
        StopGesture(e)
        local panelShown = EUI._mainFrame and EUI._mainFrame:IsShown()
        local gid = e.appliedCondition
        local session = e.session
        local handle
        if e.dirty and panelShown and gid and EditorTx.CanKeepSession(e) then
            -- Paused: Apply is blocked, so closing can only discard the draft.
            handle = EUI:ShowConfirmPopup({
                title = EditorTx.ConditionMessage(gid),
                message = EllesmereUI.L("Discard your unapplied editor changes, or press Escape to keep them until the override ends."),
                confirmText = EllesmereUI.L("Discard"),
                cancelText = EllesmereUI.L("Keep"),
                onConfirm = function()
                    if e.confirmHandle ~= handle then return end
                    e.confirmHandle = nil
                    if e:IsVisible() and e.session == session then EditorTx.Discard(e) end
                end,
                onCancel = function()
                    if e.confirmHandle == handle then e.confirmHandle = nil end
                end,
                onDismiss = function()
                    if e.confirmHandle == handle then e.confirmHandle = nil end
                end,
            })
            e.confirmHandle = handle
            return
        end
        if not e.dirty or InCombatLockdown() or not panelShown or not CanEdit(e) then
            EditorTx.Discard(e)
            return
        end
        handle = EUI:ShowConfirmPopup({
            title = EllesmereUI.L("Unapplied Editor Changes"),
            message = EllesmereUI.L("Apply your changes to the profile, Discard them, or press Escape to stay in the editor."),
            confirmText = EllesmereUI.L("Apply"),
            cancelText = EllesmereUI.L("Discard"),
            undoOwnStep = true,
            onConfirm = function()
                if e.confirmHandle ~= handle then return end
                e.confirmHandle = nil
                if e:IsVisible() and e.session == session then EditorTx.Commit(e) end
            end,
            onCancel = function()
                if e.confirmHandle ~= handle then return end
                e.confirmHandle = nil
                if e:IsVisible() and e.session == session then EditorTx.Discard(e) end
            end,
            onDismiss = function()
                if e.confirmHandle == handle then e.confirmHandle = nil end
            end,
        })
        e.confirmHandle = handle
    end
end

local function ApplyValue(e, kind, field, value)
    if not CanEdit(e) or e.applying then return false end
    StopGesture(e)
    local native = field:match("^native:(.+)$")
    local tsSlot = field:match("^textSlot:(.+)$")
    if field == "visibility" then
        if not Visibility.Write(e.profile, kind, value) then return false end
    elseif field == "absorbStylePair" then
        if type(value) ~= "table" then return false end
        local st, al = value.absorbStyle, value.absorbAlpha
        if st == VIS_UNSET then st = nil end
        if al == VIS_UNSET then al = nil end
        if not Elements.WriteNative(e.profile, "healthBar", "absorbStyle", st) then return false end
        e.profile.absorbAlpha = al
    elseif tsSlot then
        if not Elements.WriteTextSlot(e.profile, tsSlot, value) then return false end
    elseif field == "nativeSizes" then
        if type(value) ~= "table" then return false end
        for key, size in pairs(value) do
            local range = Elements.NativeRange(key)
            if not range or not Elements.NativeEnabled(e.profile, kind, key) then return false end
            if size ~= false and (type(size) ~= "number" or not (size >= range[1] and size <= range[2])
                or size ~= math.floor(size)) then return false end
        end
        for key, size in pairs(value) do
            if size == false then e.profile[key] = nil else e.profile[key] = size end
        end
    elseif native then
        if not Elements.WriteNative(e.profile, kind, native, value) then return false end
    elseif field == "elementStrata" then
        if not Elements.WriteStrataOverride(e.profile, kind, value) then return false end
    elseif field == "elementGrowth" then
        if not Elements.WriteGrowthOverride(e.profile, kind, value) then return false end
    elseif field == "anchorOffset" then
        if not (Elements.Anchors and Elements.Anchors.Write(e.profile, kind, value)) then return false end
    elseif field == "anchorPair" then
        if type(value) ~= "table" or not Elements.Anchors then return false end
        local anchVal = value.anchor
        if anchVal == VIS_UNSET then anchVal = nil end
        local offVal = value.offset
        if offVal == VIS_UNSET then offVal = nil end
        if anchVal ~= nil then
            local okA = Elements.Anchors.ValidateEntry(kind, anchVal)
            if not okA or Elements.Anchors.WouldCycle(e.profile.elementAnchors, kind, anchVal.parent) then return false end
        end
        if offVal ~= nil and not Elements.ValidPosition(offVal) then return false end
        if not Elements.Anchors.Write(e.profile, kind, anchVal) then return false end
        if Elements.Supports(kind) then
            if not Elements.Write(e.profile, kind, offVal) then return false end
        else
            if offVal == nil then
                if type(e.profile.auraPositionOffsets) == "table" then e.profile.auraPositionOffsets[kind] = nil end
            else
                if type(e.profile.auraPositionOffsets) ~= "table" then e.profile.auraPositionOffsets = {} end
                local merged = CopyPosition(e.profile.auraPositionOffsets[kind])
                if type(merged) == "table" then
                    for k, v in pairs(offVal) do merged[k] = v end
                    e.profile.auraPositionOffsets[kind] = merged
                else
                    e.profile.auraPositionOffsets[kind] = CopyPosition(offVal)
                end
            end
        end
    elseif field == "size" then
        if not ns.NPO_SetAuraElementSize(e.profile, kind == "cc" and "ccs" or kind, value) then return false end
    elseif field ~= "position" then
        if value ~= nil and not ValidNative(field, value) then return false end
        e.profile[NativeKey(kind, field)] = CopyPosition(value)
    elseif Elements.Supports(kind) then
        if not Elements.Write(e.profile, kind, value) then return false end
    else
        if type(e.profile.auraPositionOffsets) ~= "table" then e.profile.auraPositionOffsets = {} end
        local merged = type(value) == "table" and CopyPosition(e.profile.auraPositionOffsets[kind])
        if type(merged) == "table" then
            for k, v in pairs(value) do merged[k] = v end
            e.profile.auraPositionOffsets[kind] = merged
        else e.profile.auraPositionOffsets[kind] = CopyPosition(value) end
    end
    local writtenOpacity = native == "bgAlpha" and e.profile.bgAlpha
    local profile, session = e.profile, e.session
    -- Draft-only update: mutate isolated working copy & repaint editor preview only.
    -- Live nameplates and global Undo are updated exclusively on explicit Apply.
    e.applying = true
    e.refreshed = nil
    if not CanEdit(e) or e.profile ~= profile or e.session ~= session then
        e.applying, e.refreshed = nil, nil
        return false
    end
    if not e.refreshed and e.refresh then e.refresh() end
    EditorTx.UpdateDirtyState(e)
    e.applying, e.refreshed = nil, nil
    return true, writtenOpacity
end

local function ReadStorage(e, key)
    local store, kind = key:match("^([%a]+)%.(.+)$")
    if not store then return e.profile[key] end
    local tbl = e.profile[store]
    if type(tbl) == "table" then return tbl[kind] end
    return nil
end

-- History belongs to the editor's active profile. Compare the storage keys
-- so controls and multi-field operations that share a setting agree.
local function CaptureStorage(e, kind, field, composite)
    local values = {}
    if field == "visibility" or field == "absorbStylePair" or field == "nativeSizes" or field:sub(1, 9) == "textSlot:" then
        for key in pairs(composite) do
            if key == "_lastSlot" then
                local sk = "independentLastSlots." .. kind
                values[sk] = { value = CopyPosition(ReadStorage(e, sk)) }
            else
                values[key] = { value = CopyPosition(e.profile[key]) }
            end
        end
    elseif field == "anchorPair" then
        local ak = "elementAnchors." .. kind
        local ok = (Elements.Supports(kind) and "elementPositionOffsets." or "auraPositionOffsets.") .. kind
        values[ak] = { value = CopyPosition(ReadStorage(e, ak)) }
        values[ok] = { value = CopyPosition(ReadStorage(e, ok)) }
    else
        local key
        if field == "position" then
            key = (Elements.Supports(kind) and "elementPositionOffsets." or "auraPositionOffsets.") .. kind
        elseif field == "anchorOffset" then
            key = "elementAnchors." .. kind
        elseif field == "elementStrata" then
            key = "elementStrataOverrides." .. kind
        elseif field == "elementGrowth" then
            key = "elementGrowthOverrides." .. kind
        elseif field == "size" then
            key = ns.NP_CORE_SIZE_KEY[kind == "cc" and "ccs" or kind]
        else
            key = field:match("^native:(.+)$") or NativeKey(kind, field)
        end
        values[key] = { value = CopyPosition(ReadStorage(e, key)) }
    end
    return values
end

local function ReconcileHistory(e)
    local seen = {}
    for _, stack in ipairs({ e.undo, e.redo }) do
        for i = #stack, 1, -1 do
            local op = stack[i]
            local expected = stack == e.undo and op.storageAfter or op.storageBefore
            for key, snapshot in pairs(expected) do
                if not seen[key] then
                    seen[key] = true
                    if not SameValue(ReadStorage(e, key), snapshot.value) then
                        ClearHistory(e)
                        return false
                    end
                end
            end
        end
    end
    return true
end

local function HistoryButtons(e)
    e.undoButton:SetEnabled(#e.undo > 0)
    e.redoButton:SetEnabled(#e.redo > 0)
end

FinishResize = function(e)
    local g = e.resizeGesture
    if not g or e.applying then return end
    e.resizeGesture = nil
    if not CanEdit(e) or e.profile ~= g.profile or SameValue(g.before, g.after) then return end
    e.undo[#e.undo + 1] = { kind = g.kind, field = g.field or "size", before = g.before, after = g.after,
        storageBefore = g.storageBefore, storageAfter = g.storageAfter }
    if #e.undo > 50 then table.remove(e.undo, 1) end
    e.redo = {}
    HistoryButtons(e)
end

FinishNudge = function(e)
    if Nudge.StopRepeat then Nudge.StopRepeat(e, false) end
    local g = e and e.nudgeGesture
    if not g or e.applying then return end
    e.nudgeGesture = nil
    if not CanEdit(e) or e.profile ~= g.profile or SameValue(g.before, g.after) then
        if e.undoButton then HistoryButtons(e) end
        return
    end
    e.undo[#e.undo + 1] = {
        kind = g.kind, field = g.field or "position",
        before = g.before, after = g.after,
        storageBefore = g.storageBefore, storageAfter = g.storageAfter,
    }
    if #e.undo > 50 then table.remove(e.undo, 1) end
    e.redo = {}
    HistoryButtons(e)
end

-- Keyboard positioning: arrow nudges, the held-key repeat and the editor's own Undo / Redo keys.
-- Snap Policy: keyboard positioning ALWAYS bypasses Snap so arrow adjustments
-- remain exact after mouse drag-snap; mouse Snap.Begin/Sample/Update is untouched.
-- Real WoW Frame:OnKeyDown fires once per physical press (no OS repeat on Frames).
-- A temporary OnUpdate on e.nudgeRepeatFrame runs ONLY while an eligible arrow key is held,
-- with zero permanent polling/tickers and guaranteed cleanup on every release/interruption.
do
    local ARROW_DELTAS = {
        LEFT = { -1, 0 },
        RIGHT = { 1, 0 },
        UP = { 0, 1 },
        DOWN = { 0, -1 },
    }
    Nudge.ARROW_DELTAS = ARROW_DELTAS
    Nudge.zHeld = false
    Nudge.heldShortcutKey = nil
    Nudge.SNAP_POLICY = "bypass"
    Nudge.REPEAT_DELAY = 0.35
    Nudge.REPEAT_INTERVAL = 0.05
    Nudge.REPEAT_MAX_STEPS_PER_TICK = 4
    Nudge.REPEAT_MAX_DURATION = 15.0
    Nudge.heldKeys = {}
    Nudge.activeKey = nil
    Nudge.activeKind = nil
    Nudge.activeProfile = nil
    Nudge.repeatActive = false
    Nudge.repeatPhase = nil
    Nudge.repeatTimer = 0
    Nudge.repeatElapsed = 0

    local function PushHeldKey(k)
        local list = Nudge.heldKeys
        for i = #list, 1, -1 do
            if list[i] == k then table.remove(list, i) end
        end
        list[#list + 1] = k
    end

    local function RemoveHeldKey(k)
        local list = Nudge.heldKeys
        for i = #list, 1, -1 do
            if list[i] == k then table.remove(list, i) end
        end
    end

    local function ClearHeldKeys()
        local list = Nudge.heldKeys
        for i = #list, 1, -1 do list[i] = nil end
    end

    local function IsHeldKey(k)
        local list = Nudge.heldKeys
        for i = 1, #list do
            if list[i] == k then return true end
        end
        return false
    end

    -- Combines all currently held arrow keys into a single (dx, dy) step vector.
    -- Perpendicular keys combine for diagonal movement; opposing keys on the same
    -- axis follow deterministic last-input-wins order and restore on release.
    local function ResolveHeldDelta()
        local dx, dy = 0, 0
        local list = Nudge.heldKeys
        for i = 1, #list do
            local k = list[i]
            if k == "LEFT" then dx = -1
            elseif k == "RIGHT" then dx = 1
            elseif k == "UP" then dy = 1
            elseif k == "DOWN" then dy = -1
            end
        end
        return dx, dy
    end
    Nudge.ResolveHeldDelta = ResolveHeldDelta

    function Nudge.HasTextFocus()
        return _G.GetCurrentKeyBoardFocus ~= nil and _G.GetCurrentKeyBoardFocus() ~= nil
    end

    function Nudge.ClearEditorTextFocus(e)
        local focus = _G.GetCurrentKeyBoardFocus and _G.GetCurrentKeyBoardFocus()
        if focus and e and e.editorEditBoxes and e.editorEditBoxes[focus] then
            if focus.ClearFocus then focus:ClearFocus() end
        end
    end

    function Nudge.HasBlockingOverlay(e)
        if EUI.PopupShowing and EUI.PopupShowing() then return true end
        if _G.EUIConfirmDimmer and _G.EUIConfirmDimmer:IsShown() then return true end
        if _G.EUIInputDimmer and _G.EUIInputDimmer:IsShown() then return true end
        if _G.EUIInfoDimmer and _G.EUIInfoDimmer:IsShown() then return true end
        if EUI._colorPickerPopup and EUI._colorPickerPopup:IsShown() then return true end
        if EUI._openDropdownMenu and EUI._openDropdownMenu:IsShown() then return true end
        if e and e.colorTx then return true end
        if e and e.pickMenu and e.pickMenu:IsShown() then return true end
        return false
    end

    function Nudge.CanMoveKind(e, kind)
        if not (e and kind and CanEdit(e)) then return false end
        if e.gesture or e.moving or e.applying then return false end
        if NON_DRAG[kind] or SETTINGS_ONLY[kind] then return false end
        return ElementVisible(e, kind)
    end

    function Nudge.StopRepeat(e, finishGesture)
        ClearHeldKeys()
        Nudge.activeKey = nil
        Nudge.activeKind = nil
        Nudge.activeProfile = nil
        Nudge.repeatActive = false
        Nudge.repeatPhase = nil
        Nudge.repeatTimer = 0
        Nudge.repeatElapsed = 0
        local rf = e and e.nudgeRepeatFrame
        if rf then
            rf:SetScript("OnUpdate", nil)
            rf:Hide()
        end
        if finishGesture and e then FinishNudge(e) end
    end

    -- Unified logical movement primitive (used by keyboard nudging and anchors).
    -- Always mutates the isolated editor working copy (e.profile), never live DB.
    function Nudge.MoveElement(e, kind, dx, dy, commitImmediate)
        if not Nudge.CanMoveKind(e, kind) then return false end
        dx, dy = tonumber(dx) or 0, tonumber(dy) or 0
        if dx == 0 and dy == 0 then return false end
        FinishResize(e)
        local cx, cy = Position(e.profile, kind)
        local nx = Clamp(math.floor(cx + dx + 0.5), -UI.LIMIT, UI.LIMIT)
        local ny = Clamp(math.floor(cy + dy + 0.5), -UI.LIMIT, UI.LIMIT)
        if nx == cx and ny == cy then return false end

        local anchored = Elements and Elements.Anchors and Elements.Anchors.Get(e.profile, kind)
        local field = anchored and "anchorOffset" or "position"
        local nextVal = anchored
            and { parent = anchored.parent, point = anchored.point, relPoint = anchored.relPoint, x = nx, y = ny }
            or { x = nx, y = ny }
        if commitImmediate then
            FinishNudge(e)
            Commit(e, kind, field, nextVal)
            return true
        end

        local g = e.nudgeGesture
        if g and (g.kind ~= kind or g.field ~= field or g.profile ~= e.profile) then
            FinishNudge(e)
            g = nil
        end
        if not g then
            local before = ReadValue(e, kind, field)
            local storageBefore = CaptureStorage(e, kind, field, before)
            g = {
                kind = kind, field = field, profile = e.profile,
                before = CopyPosition(before), after = CopyPosition(before),
                initialX = cx, initialY = cy,
                storageBefore = storageBefore, storageAfter = storageBefore,
            }
            e.nudgeGesture = g
        end
        -- Restore exact pre-gesture representation (including nil) on net-zero move.
        local applyVal = nextVal
        if nx == g.initialX and ny == g.initialY then
            applyVal = CopyPosition(g.before)
        end
        if ApplyValue(e, kind, field, applyVal) then
            local after = ReadValue(e, kind, field)
            g.after = CopyPosition(after)
            g.storageAfter = CaptureStorage(e, kind, field, after)
            if e.undoButton then
                e.undoButton:SetEnabled(#e.undo > 0 or not SameValue(g.before, g.after))
            end
            return true
        else
            FinishNudge(e)
            return false
        end
    end

    local function RepeatUpdate(rf, elapsed)
        local e = rf and rf._editor
        if not (e and e:IsShown()) or not Nudge.repeatActive or #Nudge.heldKeys == 0 then
            Nudge.StopRepeat(e, true)
            return
        end
        if InCombatLockdown()
            or (IsControlKeyDown and IsControlKeyDown())
            or (IsAltKeyDown and IsAltKeyDown())
            or e.selected ~= Nudge.activeKind
            or e.profile ~= Nudge.activeProfile
            or Nudge.HasTextFocus()
            or Nudge.HasBlockingOverlay(e)
            or not Nudge.CanMoveKind(e, e.selected) then
            Nudge.StopRepeat(e, true)
            return
        end
        local dt = tonumber(elapsed) or 0
        if dt <= 0 then return end
        Nudge.repeatElapsed = Nudge.repeatElapsed + dt
        if Nudge.repeatElapsed > Nudge.REPEAT_MAX_DURATION then
            Nudge.StopRepeat(e, true)
            return
        end
        local dx, dy = ResolveHeldDelta()
        if dx == 0 and dy == 0 then
            Nudge.StopRepeat(e, true)
            return
        end
        Nudge.repeatTimer = Nudge.repeatTimer + dt
        if Nudge.repeatPhase == "delay" then
            if Nudge.repeatTimer < Nudge.REPEAT_DELAY then return end
            Nudge.repeatTimer = Nudge.repeatTimer - Nudge.REPEAT_DELAY
            Nudge.repeatPhase = "repeat"
            local step = (IsShiftKeyDown and IsShiftKeyDown()) and 5 or 1
            if not Nudge.MoveElement(e, e.selected, dx * step, dy * step, false) then
                Nudge.repeatTimer = 0
                return
            end
        end
        if Nudge.repeatPhase == "repeat" then
            local steps = 0
            while Nudge.repeatTimer >= Nudge.REPEAT_INTERVAL and steps < Nudge.REPEAT_MAX_STEPS_PER_TICK do
                Nudge.repeatTimer = Nudge.repeatTimer - Nudge.REPEAT_INTERVAL
                steps = steps + 1
                local step = (IsShiftKeyDown and IsShiftKeyDown()) and 5 or 1
                if not Nudge.MoveElement(e, e.selected, dx * step, dy * step, false) then
                    Nudge.repeatTimer = 0
                    break
                end
            end
        end
    end
    Nudge.RepeatUpdate = RepeatUpdate

    local function StartRepeat(e, key)
        if not e then return end
        local rf = e.nudgeRepeatFrame
        if not rf then
            rf = CreateFrame("Frame", nil, e)
            rf._editor = e
            rf:Hide()
            e.nudgeRepeatFrame = rf
        end
        Nudge.activeKey = key
        Nudge.activeKind = e.selected
        Nudge.activeProfile = e.profile
        Nudge.repeatActive = true
        Nudge.repeatPhase = "delay"
        Nudge.repeatTimer = 0
        Nudge.repeatElapsed = 0
        rf:Show()
        rf:SetScript("OnUpdate", RepeatUpdate)
    end

    function Nudge.HandleUndoShortcut(e, key, shift)
        if not (e and e:IsShown()) or InCombatLockdown() then return false end
        local upperKey = type(key) == "string" and key:upper() or key
        local isUndo = (upperKey == "Z" and not shift)
        local isRedo = (upperKey == "Y" and not shift) or (upperKey == "Z" and shift)
        if not (isUndo or isRedo) then return false end
        if not (EUI.OptionsShortcutOn and EUI.OptionsShortcutOn("undo")) then return false end
        if not (CanEdit(e) and not e.gesture and not e.moving and not e.applying
            and not Nudge.HasTextFocus() and not Nudge.HasBlockingOverlay(e)) then
            return false
        end
        Nudge.StopRepeat(e, true)
        if not Nudge.zHeld or Nudge.heldShortcutKey ~= upperKey then
            Nudge.zHeld = true
            Nudge.heldShortcutKey = upperKey
            TravelHistory(e, isUndo)
        end
        return true
    end

    function Nudge.OnKeyDown(self, key)
        if InCombatLockdown() then
            Nudge.StopRepeat(self, true)
            return
        end
        local upperKey = type(key) == "string" and key:upper() or key
        if upperKey ~= "Z" and upperKey ~= "Y" then
            Nudge.zHeld = false
            Nudge.heldShortcutKey = nil
        end
        local ctrl = IsControlKeyDown and IsControlKeyDown() or false
        local alt = IsAltKeyDown and IsAltKeyDown() or false
        local shift = IsShiftKeyDown and IsShiftKeyDown() or false

        -- Local Ctrl+Z (Undo), Ctrl+Y (primary Redo), and Ctrl+Shift+Z (alternative Redo)
        -- while the Undo shortcut is on (never the panel's own Undo / Redo).
        if ((upperKey == "Z") or (upperKey == "Y" and not shift))
            and ctrl and not alt and EUI.OptionsShortcutOn and EUI.OptionsShortcutOn("undo") then
            local consumed = Nudge.HandleUndoShortcut(self, upperKey, shift)
            if not consumed then Nudge.StopRepeat(self, true) end
            self:SetPropagateKeyboardInput(not consumed)
            return
        end

        -- Shift modifier press while holding an arrow key seamlessly switches step size (+/-1 <-> +/-5).
        if upperKey == "LSHIFT" or upperKey == "RSHIFT" then
            self:SetPropagateKeyboardInput(true)
            return
        end

        local delta = ARROW_DELTAS[upperKey]
        if not delta or ctrl or alt then
            if Nudge.repeatActive then Nudge.StopRepeat(self, true) end
            self:SetPropagateKeyboardInput(true)
            return
        end
        if Nudge.HasTextFocus() or Nudge.HasBlockingOverlay(self) or not Nudge.CanMoveKind(self, self.selected) then
            Nudge.StopRepeat(self, true)
            self:SetPropagateKeyboardInput(true)
            return
        end
        self:SetPropagateKeyboardInput(false)
        local sameGesture = Nudge.repeatActive
            and Nudge.activeKind == self.selected
            and Nudge.activeProfile == self.profile
        local alreadyHeld = sameGesture and IsHeldKey(upperKey)
        PushHeldKey(upperKey)
        local step = shift and 5 or 1
        if alreadyHeld then
            -- If a synthetic/OS repeated OnKeyDown arrives, step along the full held vector
            -- and reset interval timer so we never double-step.
            local dx, dy = ResolveHeldDelta()
            Nudge.MoveElement(self, self.selected, dx * step, dy * step, false)
            Nudge.activeKey = upperKey
            Nudge.repeatPhase = "repeat"
            Nudge.repeatTimer = 0
            Nudge.repeatElapsed = 0
        elseif sameGesture then
            -- Additional held arrow key (diagonal or axis override): apply immediate step
            -- for the new key and preserve ongoing repeat phase/timer without stalling.
            Nudge.MoveElement(self, self.selected, delta[1] * step, delta[2] * step, false)
            Nudge.activeKey = upperKey
            Nudge.repeatElapsed = 0
        else
            Nudge.MoveElement(self, self.selected, delta[1] * step, delta[2] * step, false)
            StartRepeat(self, upperKey)
        end
    end

    function Nudge.OnKeyUp(self, key)
        local upperKey = type(key) == "string" and key:upper() or key
        if upperKey == "Z" or upperKey == "Y" or upperKey == "LCTRL" or upperKey == "RCTRL" then
            Nudge.zHeld = false
            Nudge.heldShortcutKey = nil
        end
        if InCombatLockdown() then
            Nudge.StopRepeat(self, true)
            return
        end
        if ARROW_DELTAS[upperKey] then
            RemoveHeldKey(upperKey)
            local nextKey = Nudge.heldKeys[#Nudge.heldKeys]
            if nextKey and Nudge.repeatActive and CanEdit(self)
                and self.selected == Nudge.activeKind
                and self.profile == Nudge.activeProfile
                and not Nudge.HasTextFocus() and not Nudge.HasBlockingOverlay(self)
                and not (IsControlKeyDown and IsControlKeyDown())
                and not (IsAltKeyDown and IsAltKeyDown()) then
                Nudge.activeKey = nextKey
                Nudge.repeatElapsed = 0
            else
                Nudge.StopRepeat(self, true)
            end
        end
        self:SetPropagateKeyboardInput(true)
    end

    function Nudge.Finish(e) FinishNudge(e) end
end

-- Anchor editor helpers: attach, detach (preserving visual position
-- when reliable preview bounds exist), reparent, and point editing within EditorTx.
local AnchorUI = {}
ns.NPO_AnchorUI = AnchorUI
do
    function AnchorUI.PointCoords(l, r, b, t, pt)
        local cx, cy = (l + r) * 0.5, (b + t) * 0.5
        if pt == "TOPLEFT" then return l, t
        elseif pt == "TOP" then return cx, t
        elseif pt == "TOPRIGHT" then return r, t
        elseif pt == "LEFT" then return l, cy
        elseif pt == "RIGHT" then return r, cy
        elseif pt == "BOTTOMLEFT" then return l, b
        elseif pt == "BOTTOM" then return cx, b
        elseif pt == "BOTTOMRIGHT" then return r, b
        end
        return cx, cy
    end

    local function RawOffsetSnap(db, kind)
        local st = PositionStore(db, kind)
        local v = type(st) == "table" and st[kind] or nil
        return v ~= nil and CopyPosition(v) or VIS_UNSET
    end

    function AnchorUI.ComputeAttach(e, kind, newParent, point, relPoint, preserveVisual)
        local A = Elements and Elements.Anchors
        if not (A and e and e.profile and A.CanBeChild(kind) and A.CanBeParent(newParent)) then return nil, "invalid" end
        if newParent == "healthBar" then
            return AnchorUI.ComputeDetach(e, kind, preserveVisual)
        end
        if A.WouldCycle(e.profile.elementAnchors, kind, newParent) then return nil, "cycle" end
        point = (point and A.POINTS[point]) and point or "TOP"
        relPoint = (relPoint and A.POINTS[relPoint]) and relPoint or "BOTTOM"
        local dx, dy = 0, (point == "TOP" and relPoint == "BOTTOM") and -2 or 0
        if preserveVisual ~= false and e.preview then
            local cl, cr, cb, ct = RowBounds(e.preview, kind)
            local pl, pr, pb, pt = RowBounds(e.preview, newParent)
            if cl and pl then
                local rowX, rowY = 0, 0
                if ROWS[kind] then
                    -- An aura row anchors by its live container: read that from the first icon.
                    local icons = e.preview[ROWS[kind]]
                    local first = icons[1]
                    cl, cr, cb, ct = first:GetLeft(), first:GetRight(), first:GetBottom(), first:GetTop()
                    rowX, rowY = A.PreviewRowLayout(e.profile, kind, icons, point)
                end
                local cx, cy = AnchorUI.PointCoords(cl, cr, cb, ct, point)
                cx, cy = cx - rowX, cy - rowY
                local px, py = AnchorUI.PointCoords(pl, pr, pb, pt, relPoint)
                dx = Clamp(math.floor(cx - px + 0.5), -UI.LIMIT, UI.LIMIT)
                dy = Clamp(math.floor(cy - py + 0.5), -UI.LIMIT, UI.LIMIT)
            end
        end
        return {
            anchor = { parent = newParent, point = point, relPoint = relPoint, x = dx, y = dy },
            offset = RawOffsetSnap(e.profile, kind),
        }
    end

    function AnchorUI.ComputeDetach(e, kind, preserveVisual)
        local A = Elements and Elements.Anchors
        if not (A and e and e.profile) then return nil, "invalid" end
        local cur = A.Get(e.profile, kind)
        if not cur then return nil, "not_anchored" end
        local fx, fy = Elements.ElementOffset(e.profile, kind)
        local nx, ny = fx, fy
        if preserveVisual ~= false and e.preview then
            local cl, cr, cb, ct = RowBounds(e.preview, kind)
            if cl then
                local curCX, curCY = (cl + cr) * 0.5, (cb + ct) * 0.5
                -- Probe unanchored bounds without mutating e.profile or live DB.
                -- The probe keeps its own map even when empty: a nil one reads e.profile's anchors.
                local savedAnchors = e.profile.elementAnchors
                local probeAnchors = {}
                for k, v in pairs(savedAnchors or {}) do
                    if k ~= kind then probeAnchors[k] = v end
                end
                local savedPreview = e.colorPreview
                local probe = setmetatable({ elementAnchors = probeAnchors }, { __index = e.profile })
                e.colorPreview = probe
                local ok = pcall(function()
                    if e.preview.Update then e.preview:Update() end
                end)
                local bl, br, bb, bt
                if ok then bl, br, bb, bt = RowBounds(e.preview, kind) end
                e.colorPreview = savedPreview
                pcall(function() if e.preview.Update then e.preview:Update() end end)
                if bl and br and bb and bt then
                    local baseCX, baseCY = (bl + br) * 0.5, (bb + bt) * 0.5
                    -- Attach rounds to whole units, so the last half unit measured here is its rounding,
                    -- not a move: halves round toward the kept offset, with room for float noise.
                    local movedX, movedY = curCX - baseCX, curCY - baseCY
                    nx = Clamp(math.floor(fx + movedX + (movedX > 0 and 0.499 or 0.501)), -UI.LIMIT, UI.LIMIT)
                    ny = Clamp(math.floor(fy + movedY + (movedY > 0 and 0.499 or 0.501)), -UI.LIMIT, UI.LIMIT)
                end
            end
        end
        return {
            anchor = VIS_UNSET,
            offset = { x = nx, y = ny },
        }
    end

    function AnchorUI.Attach(e, kind, newParent, point, relPoint, preserveVisual)
        if not CanEdit(e) or e.gesture or e.applying then return false, "blocked" end
        FinishResize(e); FinishNudge(e)
        local pair, reason = AnchorUI.ComputeAttach(e, kind, newParent, point, relPoint, preserveVisual)
        if not pair then
            if reason == "cycle" then
                Notify(EllesmereUI.L("Cannot anchor to this element because it would create a cyclic anchor dependency."))
            end
            return false, reason
        end
        if SameValue(ReadValue(e, kind, "anchorPair"), pair) then return true, "noop" end
        Commit(e, kind, "anchorPair", pair)
        return true
    end

    function AnchorUI.Detach(e, kind, preserveVisual)
        if not CanEdit(e) or e.gesture or e.applying then return false, "blocked" end
        FinishResize(e); FinishNudge(e)
        local pair, reason = AnchorUI.ComputeDetach(e, kind, preserveVisual)
        if not pair then return false, reason end
        if SameValue(ReadValue(e, kind, "anchorPair"), pair) then return true, "noop" end
        Commit(e, kind, "anchorPair", pair)
        return true
    end

    function AnchorUI.SetPoint(e, kind, which, pt)
        local A = Elements and Elements.Anchors
        if not (A and CanEdit(e) and not e.gesture and not e.applying and A.POINTS[pt]) then return false end
        local cur = A.Get(e.profile, kind)
        if not cur then return false end
        local nextEntry = {
            parent = cur.parent,
            point = which == "point" and pt or cur.point,
            relPoint = which == "relPoint" and pt or cur.relPoint,
            x = cur.x,
            y = cur.y,
        }
        if SameValue(cur, nextEntry) then return true end
        Commit(e, kind, "anchorOffset", nextEntry)
        return true
    end
end

Commit = function(e, kind, field, value)
    FinishResize(e)
    FinishNudge(e)
    if not CanEdit(e) then return end
    local old = ReadValue(e, kind, field)
    if field ~= "position" and SameValue(old, value) then return end
    local storageBefore = CaptureStorage(e, kind, field, old)
    if not ApplyValue(e, kind, field, value) then return end
    local after = ReadValue(e, kind, field)
    e.undo[#e.undo + 1] = { kind = kind, field = field, before = CopyPosition(old), after = CopyPosition(after),
        storageBefore = storageBefore, storageAfter = CaptureStorage(e, kind, field, after) }
    if #e.undo > 50 then table.remove(e.undo, 1) end
    e.redo = {}
    HistoryButtons(e)
end

TravelHistory = function(e, backwards)
    FinishResize(e)
    FinishNudge(e)
    if not CanEdit(e) or e.gesture then return end
    local from, to = backwards and e.undo or e.redo, backwards and e.redo or e.undo
    local op = from[#from]
    if not op or not ReconcileHistory(e) then return end
    local value
    if backwards then value = op.before else value = op.after end
    local applied, writtenOpacity = ApplyValue(e, op.kind, op.field, value)
    if not applied then return end
    if backwards and op.field == "native:bgAlpha" then
        -- Undo writes the displayed percent. Use its actual stored fraction.
        op.storageBefore.bgAlpha.value = writtenOpacity
    end
    table.remove(from)
    to[#to + 1] = op
    HistoryButtons(e)
end

local function OpenEditorMenu(e, button, menu)
    FinishNudge(e)
    e.pickMenu = menu
    if not menu._editorSeated then
        menu._editorSeated = true
        menu:HookScript("OnShow", function(m)
            m:SetScript("OnUpdate", nil)
            SeatEditorMenu(e, button, m)
        end)
        menu:HookScript("OnHide", function()
            if e.menuCatcher then e.menuCatcher:Hide() end
        end)
    end
    -- Use event-driven dismissal in this editor instead of native menu polling.
    menu:SetScript("OnUpdate", nil)
    SeatEditorMenu(e, button, menu)
    if not e.menuCatcher then
        local catcher = CreateFrame("Button", nil, e)
        e.menuCatcher = catcher
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata(e:GetFrameStrata())
        catcher:SetFrameLevel(e:GetFrameLevel() + 80)
        catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        catcher:EnableMouseWheel(true)
        catcher:SetScript("OnClick", function() CloseEditorMenu(e) end)
        catcher:SetScript("OnMouseWheel", function() CloseEditorMenu(e) end)
    end
    e.menuCatcher:Show()
end

-- The list writes the picked row's text on its button after the setter returns,
-- also for a pick the editor refused: sync paints the draft's value over it.
local function SyncAfterPick(e, sync)
    C_Timer.After(0, function()
        if e.profile then sync() end
    end)
end

local function FitHeaderDropdown(button, label, values, order)
    -- Native label starts at 12; 26px chevron centered 17px from right, plus 5px gap.
    local widest, saved = 0, label:GetText()
    for _, key in ipairs(order) do
        label:SetText(EllesmereUI.L(values[key]))
        widest = math.max(widest, label:GetStringWidth())
    end
    label:SetText(saved)
    button:SetWidth(math.min(160, math.max(UI.HEADER_DD_W, math.ceil(widest) + 47)))
end

local function BuildVisibility(e, kind, header)
    if not VIS_KEYS[kind] then return end
    local function Set(value)
        if not CanEdit(e) or e.applying then return end
        FinishResize(e)
        FinishNudge(e)
        StopGesture(e)
        local plan, reason = Visibility.Plan(e.profile, kind, value)
        if not plan then
            if reason == "conflict" then
                Notify(EllesmereUI.L("This side is used by the other spell text. Choose another side or explicitly set the other text to None first."))
            end
            return
        end
        Commit(e, kind, "visibility", plan)
    end
    local control, label, snap
    if VIS_TOGGLES[kind] then
        control, label, snap = EUI.BuildToggleControl(header, header:GetFrameLevel() + 2,
            function() return e.profile and Visibility.Read(e.profile, kind) == true end, Set, { noAnim = true })
    else
        local values, order
        if VIS_SLOT_KINDS[kind] then values, order = VIS_SLOTS, { "none", "top", "bottom", "left", "right", "topleft", "topright" }
        elseif kind == "castTime" then values, order = VIS_SIDES, { "none", "right", "left" }
        else values, order = VIS_SIDES, { "none", "left", "right", "center" } end
        local choices = { _menuOpts = { parent = e.side } }
        for _, key in ipairs(order) do choices[key] = values[key] end
        control, label = EUI.BuildDropdownControl(header, UI.HEADER_DD_W, header:GetFrameLevel() + 2, choices, order,
            function() return e.profile and Visibility.Read(e.profile, kind) or "none" end,
            function(value)
                SyncAfterPick(e, e.visibilitySync[kind])
                if e.pickProfile ~= e.profile then return end
                e.pickProfile = nil
                Set(value)
            end)
        control:SetHeight(UI.DD_H)
        FitHeaderDropdown(control, label, values, order)
        local click = control:GetScript("OnClick")
        control:SetScript("OnClick", function(self, ...)
            if not CanEdit(e) or not Visibility.Allowed(e.profile, kind) then return end
            FinishResize(e)
            FinishNudge(e)
            StopGesture(e)
            local wasOpen = self._ddMenu and self._ddMenu:IsShown()
            CloseEditorMenu(e)
            if wasOpen then return end
            e.pickProfile = e.profile
            click(self, ...)
            if self._ddMenu then
                OpenEditorMenu(e, control, self._ddMenu)
            end
        end)
    end
    control:SetPoint("RIGHT", header, "RIGHT", -UI.ROW_OUT, 0)
    e.visibilityControls[kind] = control
    e.visibilitySync[kind] = function()
        local enabled = Visibility.Allowed(e.profile, kind) == true
        control:SetEnabled(enabled)
        control:EnableMouse(enabled)
        if snap then snap()
        elseif label then
            local current = Visibility.Read(e.profile, kind)
            label:SetText(EllesmereUI.L(VIS_SLOTS[current] or VIS_SIDES[current] or "None"))
        end
        if control.SetAlpha then control:SetAlpha(enabled and 1 or 0.3) end
    end
    control:SetScript("OnEnter", function(self)
        if kind == "combine" then
            EUI.ShowWidgetTooltip(self, EllesmereUI.L("Combine Spell Name and Target"))
            return
        end
        if VIS_SLOT_KINDS[kind] then
            EUI.ShowWidgetTooltip(self, EllesmereUI.L("Hiding this element keeps its position, strata, growth and slot."))
            return
        end
        EUI.ShowWidgetTooltip(self, EllesmereUI.L("None hides this element and keeps its look and position."))
    end)
    control:SetScript("OnLeave", EUI.HideWidgetTooltip)
end

-- An element's row in the list: its arrow points down while its settings
-- show and right otherwise; the selected element's row takes a faint band, an
-- edge mark in the canvas selection's color and a full white label.
local function PaintHeader(header, selected, open)
    local state = (selected and 2 or 0) + (open and 1 or 0)
    if header.paintState == state then return end
    header.paintState = state
    header.chevron:SetRotation(open and 0 or math.pi / 2)
    header.chevron:SetAlpha(open and 0.9 or 0.6)
    header.band:SetShown(selected)
    header.mark:SetShown(selected)
    header.text:SetTextColor(1, 1, 1, (selected or open) and 1 or 0.78)
end

-- pin: a row of the list was clicked, and that element's row stays where it
-- is on screen (the list never scrolls for a click). What closed above it
-- comes off the scroll; room is held above the list when less of it was
-- scrolled past than closed, and below it when the list became too short for
-- the scroll. The room below goes as the list scrolls up (TrimListHold), the
-- room above at the next layout once scrolled past. reveal (a pick on the
-- canvas): the selected element's settings scroll into view.
local function LayoutSections(e, reveal, pin)
    local listScroll = e.listScroll
    local cur = listScroll:GetVerticalScroll()
    local lead = e.listLead or 0
    local pinAt = pin and e.sectionTop[pin] and (lead + e.sectionTop[pin] - cur)
    local anchor = e.listTop
    local y, count = 0, 0
    e.sectionTop = {}
    local query = e.searchQuery or ""
    for cIdx, cat in ipairs(CATEGORIES) do
        local matches, categoryMatch = {}, false
        for _, kind in ipairs(cat.kinds) do
            matches[kind] = query == "" or (e.searchText[kind] or ""):find(query, 1, true) ~= nil
            categoryMatch = categoryMatch or matches[kind]
        end
        local ch = e.categoryHeaders and e.categoryHeaders[cIdx]
        if ch then ch:SetShown(categoryMatch) end
        if ch and categoryMatch then
            if y > 0 then y = y + UI.CAT_TOP end
            ch:ClearAllPoints()
            ch:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, -y)
            ch:SetSize(UI.PANEL_W, UI.CAT_H)
            y = y + UI.CAT_H + 2
        end
        for _, kind in ipairs(cat.kinds) do
            local header, section = e.selectors[kind], e.sections[kind]
            header:SetShown(matches[kind])
            if not matches[kind] then section:Hide() end
            if kind == "castText" and e.combineRow then e.combineRow:SetShown(matches[kind]) end
            if matches[kind] then
            count = count + 1
            local sh = section.contentHeight or 64
            header:ClearAllPoints()
            header:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, -y)
            header:SetSize(UI.PANEL_W, UI.HEADER_H)
            e.sectionTop[kind] = y
            y = y + UI.HEADER_STEP
            if kind == "castText" and e.combineRow then
                e.combineRow:ClearAllPoints()
                e.combineRow:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, -y)
                e.combineRow:SetSize(UI.PANEL_W, UI.COMBINE_H)
                y = y + UI.COMBINE_STEP
            end
            section:ClearAllPoints()
            section:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, -y)
            section:SetSize(UI.PANEL_W, sh)
            local open = e.selected == kind and not e.collapsed and ElementVisible(e, kind)
            section:SetShown(open)
            PaintHeader(header, e.selected == kind, open)
            if open then y = y + sh end
            end
        end
    end
    if e.noResults then e.noResults:SetShown(count == 0) end
    local base = math.max(1, y)
    local viewH = listScroll:GetHeight()
    local scroll
    if pinAt and e.sectionTop[pin] then
        scroll, lead = e.sectionTop[pin] - pinAt, 0
        if scroll < 0 then scroll, lead = 0, -scroll end
    else
        -- Room held above that is scrolled past goes (nothing on screen moves).
        local give = math.min(lead, cur)
        lead, scroll = lead - give, cur - give
        if reveal and e.selected and e.sectionTop[e.selected] then
            local sh = e.sections[e.selected].contentHeight or 64
            local top = lead + e.sectionTop[e.selected]
            local bottom = top + UI.HEADER_STEP + (e.selected == "castText" and UI.COMBINE_STEP or 0) + (e.collapsed and 0 or sh)
            if top < scroll then scroll = top
            elseif bottom > scroll + viewH then
                scroll = math.max(scroll, math.min(top, bottom - viewH, lead + base - viewH))
            end
        end
    end
    scroll = math.max(0, scroll)
    local hold = math.max(0, math.ceil(scroll + viewH - lead - base))
    e.listLead, e.listHold, e.listBase = lead, hold, base
    anchor:SetPoint("TOPLEFT", e.listContent, "TOPLEFT", 0, -lead)
    e.listContent:SetHeight(lead + base + hold)
    if scroll ~= cur then
        if e.listScrollTo then e.listScrollTo(scroll) else e.listScroll:SetVerticalScroll(scroll) end
    end
    if e.listScrollChanged then e.listScrollChanged() end
end

-- Selecting never moves the view (Center and a drag on the editing area do).
local function SelectGroup(e, kind, pin)
    Nudge.ClearEditorTextFocus(e)
    FinishResize(e)
    FinishNudge(e)
    if e.selected ~= kind then e.collapsed = false end
    CloseEditorMenu(e)
    StopGesture(e)
    e.selected = kind
    for _, k in ipairs(KINDS) do
        if e.handles[k] then
            e.handles[k]:SetFrameLevel(e.preview:GetFrameLevel() + (k == kind and 70 or 60))
        end
    end
    if pin then LayoutSections(e, false, kind) else LayoutSections(e, true) end
    e.decorate()
end

local WHEEL_FIELDS = {
    healthBar = "native:healthBarHeight",
    castBar = "native:castBarHeight",
    castIcon = "native:castIconScale",
    raidMarker = "native:raidMarkerCoreSize",
    rareIndicator = "native:rareCoreSize",
    questIndicator = "native:questCoreSize",
    questText = "native:questObjectiveTextSize",
    factionIndicator = "native:factionCoreSize",
    classPower = "native:classPowerScale",
    arrows = "native:targetArrowScale",
}

-- Scroll over the selected element sizes it. A run of scrolls on one element is one
-- Undo step, closed by the next other action (FinishResize).
local function NativeGroupWheel(button, delta)
    local e, kind = editor, button.kind
    if delta == 0 or not CanEdit(e) or e.gesture or not ElementVisible(e, kind)
        or e.selected ~= kind or kind == "levelBox"
        or kind == "kick" or SETTINGS_ONLY[kind] or e.applying then return end
    local field = WHEEL_FIELDS[kind] or "nativeSizes"
    local current, initial, value = ReadValue(e, kind, field), {}, {}
    local step = delta > 0 and 1 or -1
    if field == "nativeSizes" then
        for key in pairs(current) do
            initial[key] = Elements.NativeValue(e.profile, key)
            local range = Elements.NativeRange(key)
            value[key] = Clamp(initial[key] + step, range[1], range[2])
        end
        if not next(value) or SameValue(initial, value) then return end
    else
        local nativeKey = field:sub(8)
        if not Elements.NativeEnabled(e.profile, kind, nativeKey) then return end
        local range = Elements.NativeRange(nativeKey)
        local inc = (range[3] or 1) * step
        initial = Elements.NativeValue(e.profile, nativeKey)
        value = Clamp(initial + inc, range[1], range[2])
        if range[3] then value = math.floor(value / range[3] + 0.5) * range[3] end
        if value == initial then return end
    end
    local g = e.resizeGesture
    if g and (g.kind ~= kind or g.profile ~= e.profile) then FinishResize(e); g = nil end
    if not g then
        g = { kind = kind, field = field, profile = e.profile, before = current, initial = initial,
            storageBefore = CaptureStorage(e, kind, field, current) }
        e.resizeGesture = g
    end
    if SameValue(value, g.initial) then value = g.before end
    if ApplyValue(e, kind, field, value) then
        g.after = ReadValue(e, kind, field)
        g.storageAfter = CaptureStorage(e, kind, field, g.after)
        e.undoButton:SetEnabled(#e.undo > 0 or not SameValue(g.before, g.after))
    else FinishResize(e) end
end

local function GroupWheel(button, delta)
    if not ROWS[button.kind] then NativeGroupWheel(button, delta); return end
    local e = editor
    if delta == 0 or not CanEdit(e) or not ElementVisible(e, button.kind) or e.selected ~= button.kind or e.gesture then return end
    local elem = button.kind == "cc" and "ccs" or button.kind
    local size = ns.NP_ElementSize(elem, e.profile)
    local value = Clamp(size + (delta > 0 and 1 or -1), 10, 50)
    local g = e.resizeGesture
    if g and (g.kind ~= button.kind or g.profile ~= e.profile) then FinishResize(e); g = nil end
    if value == size or e.applying then return end
    if not g then
        local before = ReadValue(e, button.kind, "size")
        g = { kind = button.kind, profile = e.profile, before = before, initial = size,
            storageBefore = CaptureStorage(e, button.kind, "size", before) }
        e.resizeGesture = g
    end
    -- Restore inheritance as well as the effective size on a net-zero gesture.
    if value == g.initial then value = g.before end
    if ApplyValue(e, button.kind, "size", value) then
        g.after = ReadValue(e, button.kind, "size")
        g.storageAfter = CaptureStorage(e, button.kind, "size", g.after)
        e.undoButton:SetEnabled(#e.undo > 0 or g.before ~= g.after)
    else FinishResize(e) end
end

local FinishDrag
local Snap = {}

function Snap.Bounds(pv, kind)
    local l, r, b, t
    for _, icon in ipairs(Targets(pv, kind)) do
        if icon:IsVisible() then
            local x1, x2, y1, y2 = icon:GetLeft(), icon:GetRight(), icon:GetBottom(), icon:GetTop()
            local scale = icon:GetEffectiveScale()
            if x1 and x2 and y1 and y2 and scale and scale > 0 and scale < math.huge
                and x1 > -math.huge and x2 < math.huge and y1 > -math.huge and y2 < math.huge
                and x2 > x1 and y2 > y1 then
                x1, x2, y1, y2 = x1 * scale, x2 * scale, y1 * scale, y2 * scale
                l, r = l and math.min(l, x1) or x1, r and math.max(r, x2) or x2
                b, t = b and math.min(b, y1) or y1, t and math.max(t, y2) or y2
            end
        end
    end
    return l, r, b, t
end

function Snap.Axis(lines, count, center, half, locked, edge)
    if locked then
        local delta = locked - (center + edge * half)
        if math.abs(delta) <= 11 then return delta, locked, edge end
    end
    local best, line, side = math.huge
    for i = 1, count do
        for k = -1, 1 do
            local delta = lines[i] - (center + k * half)
            if math.abs(delta) <= 8 and math.abs(delta) < best then best, line, side = math.abs(delta), lines[i], k end
        end
    end
    if line then return line - (center + side * half), line, side end
    return 0
end

function Snap.Guide(e, texture, vertical, value)
    if not value then texture:Hide(); return end
    local scale = e:GetEffectiveScale()
    local view, vs = e.viewport, e.viewport:GetEffectiveScale()
    local l, b = view:GetLeft() * vs / scale, view:GetBottom() * vs / scale
    texture:ClearAllPoints()
    if vertical then
        texture:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", value / scale, b)
        texture:SetSize(1 / scale, view:GetHeight() * vs / scale)
    else
        texture:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, value / scale)
        texture:SetSize(view:GetWidth() * vs / scale, 1 / scale)
    end
    texture:Show()
end

function Snap.Sample(e, dropping)
    local g = e.gesture
    if not g or not g.snap then StopGesture(e); return end
    if not e.snapEnabled or not CanEdit(e) or not e:IsVisible() or InCombatLockdown()
        or CurrentProfile() ~= e.sourceProfile or e.selected ~= g.kind
        or e.preview:GetEffectiveScale() ~= g.scale
        or EUI:GetMainFrame():GetEffectiveScale() ~= g.panelScale then StopGesture(e); return end
    local hx, hy = e.preview._health:GetCenter()
    if not hx or not hy or math.abs(hx * g.scale - g.hx) > .01
        or math.abs(hy * g.scale - g.hy) > .01 then StopGesture(e); return end
    local cx, cy = GetCursorPosition()
    if cx ~= g.lastX or cy ~= g.lastY then
        g.lastX, g.lastY = cx, cy
        local x, y = g.gx + cx - g.cursorX, g.gy + cy - g.cursorY
        local dx, dy
        dx, g.lockX, g.edgeX = Snap.Axis(g.linesX, g.count, x, g.halfW, g.lockX, g.edgeX)
        dy, g.lockY, g.edgeY = Snap.Axis(g.linesY, g.count, y, g.halfH, g.lockY, g.edgeY)
        local scale = e.ghost:GetEffectiveScale()
        e.ghost:ClearAllPoints()
        e.ghost:SetPoint("CENTER", UIParent, "BOTTOMLEFT", (x + dx) / scale, (y + dy) / scale)
        Snap.Guide(e, e.snapXGuide, true, g.lockX)
        Snap.Guide(e, e.snapYGuide, false, g.lockY)
    end
    -- OnDragStop can be lost when the native input frame changes parent.
    if not dropping and not IsMouseButtonDown("LeftButton") then FinishDrag() end
end

function Snap.Update(frame)
    local e = editor
    local ok, err = pcall(Snap.Sample, e)
    if not ok then
        StopGesture(e)
        if geterrorhandler then geterrorhandler()(err) end
    end
end

function Snap.Begin(e, g)
    if not e.snapFrame then
        e.snapFrame = CreateFrame("Frame", nil, e)
        e.snapXGuide = e:CreateTexture(nil, "OVERLAY")
        e.snapYGuide = e:CreateTexture(nil, "OVERLAY")
        e.snapXGuide:SetColorTexture(1, .45, .1, .9)
        e.snapYGuide:SetColorTexture(1, .45, .1, .9)
        e.snapXGuide:Hide(); e.snapYGuide:Hide()
    end
    local xs, ys = e.snapLinesX or {}, e.snapLinesY or {}
    e.snapLinesX, e.snapLinesY = xs, ys
    local own = {}
    for _, icon in ipairs(Targets(e.preview, g.kind)) do own[icon] = true end
    local count = 0
    for _, kind in ipairs(KINDS) do
        local shared = kind == g.kind
        for _, icon in ipairs(Targets(e.preview, kind)) do
            if own[icon] then shared = true end
        end
        if not shared and ElementVisible(e, kind) then
            local l, r, b, t = Snap.Bounds(e.preview, kind)
            if l then
                xs[count + 1], xs[count + 2], xs[count + 3] = l, r, (l + r) / 2
                ys[count + 1], ys[count + 2], ys[count + 3] = b, t, (b + t) / 2
                count = count + 3
            end
        end
    end
    g.snap, g.linesX, g.linesY, g.count = true, xs, ys, count
    g.halfW, g.halfH = e.ghost:GetWidth() * g.scale / 2, e.ghost:GetHeight() * g.scale / 2
    g.cursorX, g.cursorY = GetCursorPosition()
    g.lastX, g.lastY = g.cursorX, g.cursorY
    -- Runs only during a Snap drag (StopGesture clears it).
    e.snapFrame:SetScript("OnUpdate", Snap.Update)
end

local function StartDrag(button)
    if button.kind == "healthBar" then return end
    if SETTINGS_ONLY[button.kind] then return end
    local e = editor
    FinishResize(e)
    FinishNudge(e)
    if e.gesture or e.moving or not e:IsVisible() or InCombatLockdown() or CurrentProfile() ~= e.sourceProfile then return end
    if not CanEdit(e) or not ElementVisible(e, button.kind) or e.selected ~= button.kind or not button.dragAllowed then return end
    local preview, ghost = e.preview, e.ghost
    local l, r, b, t = RowBounds(preview, button.kind)
    if e.snapEnabled then
        local sl, sr, sb, st = Snap.Bounds(preview, button.kind)
        local scale = preview:GetEffectiveScale()
        if sl then l, r, b, t = sl / scale, sr / scale, sb / scale, st / scale else return end
    end
    local hx, hy = preview._health:GetCenter()
    if not (hx and hy and l) then return end
    local scale = preview:GetEffectiveScale()
    local gx, gy = (l + r) * scale * 0.5, (b + t) * scale * 0.5
    if not InViewport(e.viewport, gx, gy) then return end
    local rootScale = UIParent:GetEffectiveScale()
    local x, y = Position(e.profile, button.kind)
    ghost:ClearAllPoints()
    ghost:SetScale(scale / rootScale)
    ghost:SetSize(r - l, t - b)
    ghost:SetPoint("CENTER", UIParent, "BOTTOMLEFT", gx / scale, gy / scale)
    e.gesture = { kind = button.kind, x = x, y = y, gx = gx, gy = gy,
        hx = hx * scale, hy = hy * scale, scale = scale, panelScale = EUI:GetMainFrame():GetEffectiveScale(), icons = {} }
    local g = e.gesture
    button.suppressClick = true
    for _, icon in ipairs(Targets(preview, button.kind)) do
        if icon:IsShown() then
            local ix, iy = icon:GetCenter()
            local saved = { icon = icon, parent = icon:GetParent(), level = icon.GetFrameLevel and icon:GetFrameLevel(), points = {} }
            for i = 1, icon:GetNumPoints() do saved.points[i] = { icon:GetPoint(i) } end
            g.icons[#g.icons + 1] = saved
            icon:ClearAllPoints()
            icon:SetParent(ghost)
            if icon.SetFrameLevel then icon:SetFrameLevel(ghost:GetFrameLevel() + 5) end
            icon:SetPoint("CENTER", ghost, "CENTER", ix - (l + r) / 2, iy - (b + t) / 2)
        end
    end
    if e.showElementNames ~= false then
        e.dragLabelText:SetText(EllesmereUI.L(LABELS[button.kind]))
        e.dragLabel:SetWidth(e.dragLabelText:GetStringWidth() + 8)
        e.dragLabel:Show()
    else
        e.dragLabel:Hide()
    end
    e.dragBorder:Show()
    e.decorate()
    ghost:Show()
    if e.snapEnabled then
        local ok, err = pcall(Snap.Begin, e, g)
        if not ok then StopGesture(e); error(err) end
    else ghost:StartMoving() end
end

FinishDrag = function()
    local e = editor
    local g = e.gesture
    if not g then return end
    if g.snap then
        local ok, err = pcall(Snap.Sample, e, true)
        if not ok then StopGesture(e); error(err) end
        if e.gesture ~= g then return end
    end
    local x, y = e.ghost:GetCenter()
    local ghostScale = e.ghost:GetEffectiveScale()
    StopGesture(e)
    local db = e.profile
    if not (x and y and CanEdit(e) and db.independentAuraPositions == true
        and not InCombatLockdown() and EUI:GetMainFrame():GetEffectiveScale() == g.panelScale) then return end
    x, y = x * ghostScale, y * ghostScale
    if not InViewport(e.viewport, x, y) then return end
    local health = e.preview._health
    local hx, hy = health:GetCenter()
    local scale = e.preview:GetEffectiveScale()
    if not (hx and hy and scale == g.scale) then return end
    if math.abs(hx * scale - g.hx) > 0.01 or math.abs(hy * scale - g.hy) > 0.01 then return end
    local dx = Clamp(math.floor(g.x + (x - g.gx) / scale + 0.5), -UI.LIMIT, UI.LIMIT)
    local dy = Clamp(math.floor(g.y + (y - g.gy) / scale + 0.5), -UI.LIMIT, UI.LIMIT)
    if dx == g.x and dy == g.y then return end
    local anchored = Elements and Elements.Anchors and Elements.Anchors.Get(db, g.kind)
    if anchored then
        Commit(e, g.kind, "anchorOffset", {
            parent = anchored.parent, point = anchored.point, relPoint = anchored.relPoint,
            x = dx, y = dy,
        })
    else
        Commit(e, g.kind, "position", { x = dx, y = dy })
    end
end

local function PlaceControls(e)
    e:SetScale(UIParent:GetEffectiveScale())
    local w = math.max(1, math.min(1000, UIParent:GetWidth() - 28))
    local h = math.max(1, math.min(UI.WINDOW_H, UIParent:GetHeight() - 28))
    if Launch.inPlace then
        local cx, cy
        cx, cy, w, h = Launch.Target()
        e:ClearAllPoints()
        e:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx, cy)
    end
    e:SetSize(w, h)
    local x, row = 0, 0
    for _, group in ipairs(e.toolGroups) do
        LayoutToolGroup(group)
        local width = group:GetWidth()
        if x > 0 and x + width > w - 2 * UI.PAD then x, row = 0, row + 1 end
        group:ClearAllPoints()
        group:SetPoint("TOPLEFT", UI.PAD + x, -UI.BODY_TOP - row * UI.TOOL_STEP)
        x = x + width + UI.TOOL_GAP
    end
    local top = UI.CONTENT_TOP + row * UI.TOOL_STEP
    -- The sidebar takes the options window's scale (its Window Scale over the
    -- pixel grid); k turns the window's units into the sidebar's. The editing
    -- area ends VIEWPORT_GAP left of it; the list ends and the buttons sit
    -- where they do in the window's units (VIEW_BOTTOM and FOOT up), the list
    -- at least a gap above the buttons.
    local main = EUI:GetMainFrame()
    local k = main and main:GetEffectiveScale() / e:GetEffectiveScale() or 1
    local side = e.side
    side:SetScale(k)
    side:ClearAllPoints()
    side:SetPoint("TOPRIGHT", e, "TOPRIGHT", 0, -top / k)
    side:SetPoint("BOTTOMRIGHT", e, "BOTTOMRIGHT", 0, 0)
    side:SetWidth(UI.PAD + UI.SCROLL_W)
    e.viewport:ClearAllPoints()
    e.viewport:SetPoint("TOPLEFT", UI.PAD, -top)
    e.viewport:SetPoint("BOTTOMRIGHT", side, "BOTTOMLEFT", -UI.VIEWPORT_GAP, UI.VIEW_BOTTOM)
    local buttonsAt = UI.FOOT / k
    e.listScroll:ClearAllPoints()
    e.searchFrame:ClearAllPoints()
    e.searchFrame:SetPoint("TOPRIGHT", side, "TOPRIGHT", -UI.COLUMN_RIGHT, 0)
    e.listScroll:SetPoint("TOPRIGHT", side, "TOPRIGHT", -UI.PAD, -(UI.SEARCH_H + UI.SEARCH_GAP))
    e.listScroll:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -UI.PAD, math.max(UI.VIEW_BOTTOM / k, buttonsAt + UI.BTN_H + 8))
    e.listScroll:SetWidth(UI.SCROLL_W)
    e.cancelButton:ClearAllPoints()
    e.cancelButton:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -UI.COLUMN_RIGHT - UI.BTN_W - 6, buttonsAt)
    e.applyButton:ClearAllPoints()
    e.applyButton:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -UI.COLUMN_RIGHT, buttonsAt)
    LayoutSections(e, true)
end


local function RefreshEditor()
    local e = editor
    local db = e.profile
    if EUI._prebuilding then return end
    if not EditorTx.CanKeepSession(e) then
        EditorTx.Discard(e)
        return
    end
    -- Settle a gesture first, while CanEdit still answers for the state it began in,
    -- so a nudge or resize cut short by a pause keeps its local Undo entry.
    StopGesture(e)
    if not e.applying then FinishResize(e); FinishNudge(e) end
    local gid = EditorTx.AppliedCondition()
    e.appliedCondition = gid
    e.viewport:SetAlpha(gid and 0.4 or 1)
    e.listScroll:SetAlpha(gid and 0.4 or 1)
    if e.listBar then e.listBar:SetAlpha(gid and 0.4 or 1) end
    if gid then
        CloseEditorMenu(e)
        if e.colorTx then e.colorTx.cancel(true) end
        e.hint:SetText(EditorTx.ConditionMessage(gid))
        EditorTx.UpdateDirtyState(e)
        return
    end
    e.hint:SetText(EllesmereUI.L("Select, then drag or use Arrow keys. Scroll: size. Drag empty space: move the whole preview."))
    EditorTx.UpdateDirtyState(e)
    e.refreshed = true
    if not e.applying then ReconcileHistory(e) end
    CloseEditorMenu(e)
    local pv = e.preview
    pv:Update()
    e.canvas:SetSize(UI.CANVAS_WIDTH, pv:GetHeight())
    e.left, e.right, e.top, e.bottom = 0, UI.CANVAS_WIDTH, 0, pv:GetHeight()
    for _, kind in ipairs(KINDS) do
        local l, r, b, t = RowBounds(pv, kind)
        local cl, ct = CanvasPoint(e, l, t)
        local cr, cb = CanvasPoint(e, r, b)
        local box = e.bounds[kind]
        if box then box.left, box.right, box.top, box.bottom = cl, cr, ct, cb end
        e.selectors[kind]:SetEnabled(true)
        local vis = ElementVisible(e, kind)
        if e.selectors[kind].SetAlpha then e.selectors[kind]:SetAlpha((cl and cr or SETTINGS_ONLY[kind] or vis) and 1 or 0.45) end
        if e.visibilitySync and e.visibilitySync[kind] then e.visibilitySync[kind]() end
        if cl and cr then
            local x, y = Position(db, kind)
            e.left = math.min(e.left, cl - x - UI.LIMIT - UI.PAD)
            e.right = math.max(e.right, cr - x + UI.LIMIT + UI.PAD)
            e.top = math.min(e.top, ct + y - UI.LIMIT - UI.PAD)
            e.bottom = math.max(e.bottom, cb + y + UI.LIMIT + UI.PAD)
        end
        if e.syncControls then e.syncControls(kind) end
        if e.resets[kind] then
            local positions = PositionStore(db, kind)
            local anchored = Elements and Elements.Anchors and Elements.Anchors.Get(db, kind) ~= nil
            e.resets[kind]:SetEnabled(anchored or (type(positions) == "table" and positions[kind] ~= nil))
        end
    end
    if e.auxSync then for _, sync in ipairs(e.auxSync) do sync() end end
    LayoutSections(e, false)
    local hx, hy = pv._health:GetCenter()
    local x, y = CanvasPoint(e, hx, hy)
    Pan(e, e.panX or x or UI.CANVAS_WIDTH / 2, e.panY or y or pv:GetHeight() / 2)
end

-- Registered with the parent's applied-conditional listeners while the editor shows.
-- A transition refreshes the modules before it publishes the new applied conditional,
-- so the refresh that ran inside it may have read the old one: read it again here.
local function AppliedConditionChanged()
    local e = editor
    if not (e and e:IsVisible()) then return end
    if EditorTx.AppliedCondition() == e.appliedCondition then return end
    RefreshEditor()
end


local function ResetPosition(e, kind)
    FinishResize(e)
    FinishNudge(e)
    if InCombatLockdown() or not CanEdit(e) then return end
    if not e.profile or e.profile.independentAuraPositions ~= true then return end
    local anchored = Elements and Elements.Anchors and Elements.Anchors.Get(e.profile, kind)
    local positions = PositionStore(e.profile, kind)
    local hasPos = type(positions) == "table" and positions[kind] ~= nil
    if not anchored and not hasPos then return end
    StopGesture(e)
    if anchored then
        Commit(e, kind, "anchorPair", { anchor = VIS_UNSET, offset = VIS_UNSET })
    else
        Commit(e, kind, "position", nil)
    end
end

local function ListenForDrag(button, kind)
    button.kind = kind
    button:EnableMouseWheel(true)
    button:SetScript("OnMouseWheel", GroupWheel)
    button:SetScript("OnMouseDown", function(self, mouse)
        if mouse ~= "LeftButton" then return end
        Nudge.ClearEditorTextFocus(editor)
        self.suppressClick = nil
        self.headerWasSelected = editor.selected == kind
        self.dragAllowed = editor.selected == kind
        if not self.dragAllowed then SelectGroup(editor, kind, self.listRow) end
    end)
    button:SetScript("OnMouseUp", function(self, mouse)
        self.dragAllowed = nil
        if mouse ~= "LeftButton" then return end
        if editor.gesture and editor.gesture.snap then Snap.Update(editor.snapFrame); FinishDrag() end
    end)
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnDragStart", StartDrag)
    button:SetScript("OnDragStop", FinishDrag)
end

local function WindowScaleChanged()
    FinishResize(editor)
    FinishNudge(editor)
    StopGesture(editor)
    if editor:IsShown() then PlaceControls(editor) end
end

-- Local shell only; shared EUI controls keep their native widget contract.
local function ValidRGB(r, g, b)
    return type(r) == "number" and type(g) == "number" and type(b) == "number"
        and r == r and g == g and b == b
        and r >= 0 and r <= 1 and g >= 0 and g <= 1 and b >= 0 and b <= 1
end

local function ActiveAccentColor(r, g, b)
    if ValidRGB(r, g, b) then
        return r, g, b
    end
    if type(EUI.ResolveActiveAccent) == "function" then
        local ar, ag, ab = EUI.ResolveActiveAccent()
        if ValidRGB(ar, ag, ab) then return ar, ag, ab end
    end
    if type(EUI.GetAccentColor) == "function" then
        local ar, ag, ab = EUI.GetAccentColor()
        if ValidRGB(ar, ag, ab) then return ar, ag, ab end
    end
    local accent = EUI.ELLESMERE_GREEN
    if type(accent) == "table" and ValidRGB(accent.r, accent.g, accent.b) then
        return accent.r, accent.g, accent.b
    end
    if type(EUI.ResolveThemeColor) == "function" and type(EUI.GetActiveTheme) == "function" then
        local ar, ag, ab = EUI.ResolveThemeColor(EUI.GetActiveTheme())
        if ValidRGB(ar, ag, ab) then return ar, ag, ab end
    end
    if ValidRGB(EUI.DEFAULT_ACCENT_R, EUI.DEFAULT_ACCENT_G, EUI.DEFAULT_ACCENT_B) then
        return EUI.DEFAULT_ACCENT_R, EUI.DEFAULT_ACCENT_G, EUI.DEFAULT_ACCENT_B
    end
    return 0.05, 0.82, 0.62
end

-- Graphical theme color for category headings/separators, independent of configurable accent.
local function ActiveThemeColor()
    if type(EUI.ResolveThemeColor) == "function" then
        local theme = (type(EUI.GetActiveTheme) == "function" and EUI.GetActiveTheme())
            or (EllesmereUIDB and EllesmereUIDB.activeTheme)
            or EUI.DEFAULT_THEME
        local tr, tg, tb = EUI.ResolveThemeColor(theme)
        if ValidRGB(tr, tg, tb) then
            return tr, tg, tb
        end
    end
    if ValidRGB(EUI.DEFAULT_ACCENT_R, EUI.DEFAULT_ACCENT_G, EUI.DEFAULT_ACCENT_B) then
        return EUI.DEFAULT_ACCENT_R, EUI.DEFAULT_ACCENT_G, EUI.DEFAULT_ACCENT_B
    end
    return 0.05, 0.82, 0.62
end

local function ApplyCategoryTheme(e)
    if not e or not e.categoryHeaders then return end
    local tr, tg, tb = ActiveThemeColor()
    for _, ch in ipairs(e.categoryHeaders) do
        if ch._label and ch._label.SetTextColor then
            ch._label:SetTextColor(tr, tg, tb, 1)
        end
        if ch._divider and ch._divider.SetColorTexture then
            ch._divider:SetColorTexture(tr, tg, tb, 0.35)
        end
    end
end

local function TextureList()
    local env = ns._NPO_OptEnv
    local order, labels = {}, {}
    if env and type(env.hbtOrder) == "table" and type(env.hbtValues) == "table" then
        for _, k in ipairs(env.hbtOrder) do
            if k ~= "---" and env.hbtValues[k] ~= nil then
                order[#order + 1] = k
                labels[k] = env.hbtValues[k]
            end
        end
    end
    if #order == 0 then
        order[1] = "none"
        labels.none = "Default"
    end
    return order, labels
end

local function AbsorbStyleList()
    local order, labels = {}, {}
    for _, k in ipairs(OPTS.ABSORB_ORDER) do
        order[#order + 1] = k
        labels[k] = OPTS.ABSORB_LABEL[k]
    end
    local env = ns._NPO_OptEnv
    if env and type(env.hbtOrder) == "table" and type(env.hbtValues) == "table" then
        for _, k in ipairs(env.hbtOrder) do
            if k ~= "---" and type(k) == "string" and k:find("^sm:") and env.hbtValues[k] ~= nil then
                order[#order + 1] = k
                labels[k] = env.hbtValues[k]
            end
        end
    end
    return order, labels
end

local function FactionStyleList()
    local order, labels = {}, {}
    if type(EUI.FACTION_ART_ORDER) == "table" and type(EUI.FACTION_ART_LABELS) == "table" then
        for _, k in ipairs(EUI.FACTION_ART_ORDER) do
            order[#order + 1] = k
            labels[k] = EUI.FACTION_ART_LABELS[k]
        end
    end
    if #order == 0 then
        order[1] = "forever"
        labels.forever = "WoW Forever"
    end
    return order, labels
end

local function ArrowStyleList()
    local order, labels = {}, {}
    if type(ns.TARGET_ARROW_ORDER) == "table" and type(ns.TARGET_ARROW_STYLES) == "table" then
        for _, k in ipairs(ns.TARGET_ARROW_ORDER) do
            if ns.TARGET_ARROW_STYLES[k] then
                order[#order + 1] = k
                labels[k] = ns.TARGET_ARROW_STYLES[k].label or k
            end
        end
    end
    if #order == 0 then
        order = { "simple", "double" }
        labels = { simple = "Simple", double = "Double" }
    end
    return order, labels
end

-- A slider's drag is one Undo step: each step applies at once, and the
-- release (or anything that finishes a gesture first) closes the step.
local function SlideCommit(e, kind, field, value, dragging)
    local g = e.resizeGesture
    if g and not (g.slider and g.kind == kind and g.field == field and g.profile == e.profile) then
        FinishResize(e)
        g = nil
    end
    if not g and not dragging then
        Commit(e, kind, field, value)
        return
    end
    FinishNudge(e)
    if not CanEdit(e) then return end
    if not g then
        local before = CopyPosition(ReadValue(e, kind, field))
        g = { kind = kind, field = field, profile = e.profile, slider = true, before = before, after = before,
            storageBefore = CaptureStorage(e, kind, field, before) }
        e.resizeGesture = g
    end
    if ApplyValue(e, kind, field, value) then
        g.after = CopyPosition(ReadValue(e, kind, field))
        g.storageAfter = CaptureStorage(e, kind, field, g.after)
        e.undoButton:SetEnabled(#e.undo > 0 or not SameValue(g.before, g.after))
    end
    if not dragging then FinishResize(e) end
end

local function BuildSectionControls(e, kind, section, resetColours)
    local y = 0
    e.inputs = e.inputs or {}
    e.inputs[kind] = {}
    local function ResolveField(field)
        if type(field) == "function" then return field() end
        return field
    end
    local function FieldEnabled(resolved)
        if not resolved or not ElementVisible(e, kind) then return false end
        if resolved == "absorbStylePair" then return true end
        if resolved == "elementStrata" then return Elements.SupportsStrataOverride(kind) end
        if resolved == "elementGrowth" then return Elements.SupportsGrowthOverride(kind) end
        if resolved == "anchorParent" then return Elements.Anchors and Elements.Anchors.CanBeChild(kind) or false end
        if resolved == "anchorPoint" or resolved == "anchorRelPoint" then
            return Elements.Anchors and Elements.Anchors.Get(e.profile, kind) ~= nil or false
        end
        if resolved:sub(1, 9) == "textSlot:" then return true end
        local native = resolved:match("^native:(.+)$")
        if not native then return true end
        return Elements.NativeEnabled(e.profile, kind, native)
    end
    -- A setting row: its band (the options window's alternating rows) and its
    -- label, centered in the row (two lines at most); controlW: the control at
    -- the row's right.
    local band = 0
    local function Row(text, controlW)
        band = band + 1
        local bg = section:CreateTexture(nil, "BACKGROUND")
        bg:SetPoint("TOPLEFT", section, "TOPLEFT", 0, -y)
        bg:SetPoint("TOPRIGHT", section, "TOPRIGHT", 0, -y)
        bg:SetHeight(UI.ROW_STEP)
        bg:SetColorTexture(0, 0, 0, band % 2 == 0 and EUI.ROW_BG_EVEN or EUI.ROW_BG_ODD)
        if not text then return end
        e.searchText[kind] = e.searchText[kind] .. " " .. text:lower()
        local label = EUI.MakeFont(section, UI.LABEL_SIZE, nil, 1, 1, 1, 1)
        label:SetPoint("LEFT", section, "TOPLEFT", UI.ROW_IN, -y - UI.ROW_STEP / 2)
        label:SetWidth(UI.PANEL_W - UI.ROW_IN - UI.ROW_OUT - controlW - 8)
        label:SetJustifyH("LEFT")
        label:SetWordWrap(true)
        label:SetMaxLines(2)
        label:SetText(text)
        return label
    end
    -- A slider's writes go through SlideCommit (Put), the rest through Commit.
    local sliding = false
    local function Put(f, value)
        if sliding then SlideCommit(e, kind, f, value, EllesmereUI._sliderDragging)
        else Commit(e, kind, f, value) end
    end
    local function Read(field)
        local resolved = ResolveField(field)
        if not resolved then return nil end
        if resolved == "absorbStylePair" then
            return Elements.NativeValue(e.profile, "absorbStyle")
        end
        local tsSlot = resolved:match("^textSlot:(.+)$")
        if tsSlot then
            return Visibility.Value(e.profile, tsSlot) or "none"
        end
        local native = resolved:match("^native:(.+)$")
        if native then
            local value = Elements.NativeValue(e.profile, native)
            return native == "healthBarWidth" and value + 150 or value
        end
        if resolved == "x" or resolved == "y" then
            local x, yy = Position(e.profile, kind)
            return resolved == "x" and x or yy
        elseif resolved == "elementStrata" then
            return Elements.ElementRaiseStrata(e.profile, kind)
        elseif resolved == "elementGrowth" then
            return Elements.ElementGrowth(e.profile, kind)
        elseif resolved == "anchorParent" then
            local a = Elements.Anchors and Elements.Anchors.Get(e.profile, kind)
            return a and a.parent or "healthBar"
        elseif resolved == "anchorPoint" then
            local a = Elements.Anchors and Elements.Anchors.Get(e.profile, kind)
            return a and a.point or "TOP"
        elseif resolved == "anchorRelPoint" then
            local a = Elements.Anchors and Elements.Anchors.Get(e.profile, kind)
            return a and a.relPoint or "BOTTOM"
        elseif resolved == "size" then
            return ns.NP_ElementSize(kind == "cc" and "ccs" or kind, e.profile)
        end
        return NativeValue(e.profile, kind, resolved)
    end
    local function Write(field, value)
        local resolved = ResolveField(field)
        if not resolved then return end
        if resolved == "native:healthBarWidth" then value = value - 150 end
        if not ((kind == "arrows" or kind == "kick") and (resolved == "x" or resolved == "y")) then
            if not CanEdit(e) or not ElementVisible(e, kind) or e.gesture or e.selected ~= kind then return end
        elseif not CanEdit(e) or not ElementVisible(e, kind) or e.gesture then
            return
        end
        if resolved == "absorbStylePair" then
            local nextPair = { absorbStyle = value, absorbAlpha = Elements.AbsorbDefaultAlpha(value) }
            if SameValue(ReadValue(e, kind, "absorbStylePair"), nextPair) then return end
            Commit(e, kind, "absorbStylePair", nextPair)
            return
        end
        local tsSlot = resolved:match("^textSlot:(.+)$")
        if tsSlot then
            local plan, reason, ownerLabel = Elements.PlanTextSlot(e.profile, tsSlot, value)
            if not plan then
                if reason == "conflict" then
                    Notify(EllesmereUI.L("Already assigned to another slot. Set that slot to None first to avoid silent content loss.")
                        .. (ownerLabel and (" (" .. EllesmereUI.L(ownerLabel) .. ")") or ""))
                elseif reason == "combo_center" then
                    Notify(EllesmereUI.L("Disabled when the Name/Level text is centered on the health bar due to overlapping text"))
                end
                return
            end
            if SameValue(ReadValue(e, kind, resolved), plan) then return end
            Commit(e, kind, resolved, plan)
            return
        end
        if resolved == "x" or resolved == "y" then
            local x, yy = Position(e.profile, kind)
            if (resolved == "x" and value == x) or (resolved == "y" and value == yy) then return end
            local nx, ny = resolved == "x" and value or x, resolved == "y" and value or yy
            local anchored = Elements and Elements.Anchors and Elements.Anchors.Get(e.profile, kind)
            if anchored then
                Put("anchorOffset", {
                    parent = anchored.parent, point = anchored.point, relPoint = anchored.relPoint,
                    x = nx, y = ny,
                })
            else
                Put("position", { x = nx, y = ny })
            end
        elseif resolved == "anchorParent" then
            local cur = Elements and Elements.Anchors and Elements.Anchors.Get(e.profile, kind)
            AnchorUI.Attach(e, kind, value, cur and cur.point or "TOP", cur and cur.relPoint or "BOTTOM", true)
        elseif resolved == "anchorPoint" then
            AnchorUI.SetPoint(e, kind, "point", value)
        elseif resolved == "anchorRelPoint" then
            AnchorUI.SetPoint(e, kind, "relPoint", value)
        else
            if not FieldEnabled(resolved) then return end
            if SameValue(ReadValue(e, kind, resolved), value) then return end
            Put(resolved, value)
        end
    end
    -- The options window's slider with its value box (type a value and press
    -- Enter). A drag is one Undo step (SlideCommit); the slider repaints with
    -- the editor's controls (e.inputs), not with the options page under it.
    -- The gap of the class resources shows whole screen pixels, its range
    -- taken at build.
    local function Number(field, text, lo, hi, step, labelFn)
        local pixel = field == "native:classPowerGap" and EUI.PP
        if not (pixel and pixel.ToPixels and pixel.FromPixels) then pixel = nil end
        if pixel then lo, hi = pixel.ToPixels(lo), pixel.ToPixels(hi) end
        local function Display(v)
            if pixel and type(v) == "number" and v == v and v > -math.huge and v < math.huge then
                return pixel.ToPixels(v)
            end
            return v
        end
        local label = Row(text, UI.SLIDER_W + 12 + UI.VALUE_W)
        local function Get()
            local resolved = e.profile and ResolveField(field)
            local v = resolved and Display(Read(resolved))
            if type(v) ~= "number" or v ~= v then return lo end
            return v
        end
        local function Set(value)
            local resolved = ResolveField(field)
            if not (resolved and FieldEnabled(resolved)) then return end
            -- The release repeats the shown pixel value: nothing to write, but it
            -- still closes the drag's Undo step.
            if not pixel or value ~= Display(Read(resolved)) then
                sliding = true
                Write(resolved, pixel and pixel.FromPixels(value) or value)
                sliding = false
            end
            if not EllesmereUI._sliderDragging then FinishResize(e) end
        end
        local track, valBox, refresh, thumb = EUI.BuildSliderCore(section, UI.SLIDER_W, 4, 14,
            UI.VALUE_W, UI.INPUT_H, UI.INPUT_SIZE, EUI.SL_INPUT_A, lo, hi, step or 1, Get, Set, true, nil, nil, true)
        valBox:SetPoint("RIGHT", section, "TOPRIGHT", -UI.ROW_OUT, -y - UI.ROW_STEP / 2)
        track:SetPoint("RIGHT", valBox, "LEFT", -12, 0)
        if e.editorEditBoxes then e.editorEditBoxes[valBox] = true end
        valBox:HookScript("OnEditFocusGained", function() FinishResize(e); FinishNudge(e) end)
        valBox:HookScript("OnHide", function(self) self:ClearFocus() end)
        e.inputs[kind][#e.inputs[kind] + 1] = function()
            if labelFn then label:SetText(labelFn()) end
            local on = FieldEnabled(ResolveField(field))
            thumb._sliderDisabled = not on
            track:SetAlpha(on and 1 or 0.3)
            valBox:EnableMouse(on)
            valBox:SetAlpha(on and 1 or 0.3)
            label:SetAlpha(on and 1 or 0.3)
            if not on and valBox:HasFocus() then valBox:ClearFocus() end
            refresh()
        end
        y = y + UI.ROW_STEP
        return valBox
    end
    local function Toggle(field, text, labelFn)
        local label = Row(text, 40)
        local toggle, _, snap = EUI.BuildToggleControl(section, section:GetFrameLevel() + 2,
            function()
                local resolved = ResolveField(field)
                return resolved and Read(resolved) == true or false
            end, function(v)
                local resolved = ResolveField(field)
                if CanEdit(e) and not e.gesture and FieldEnabled(resolved) then Write(resolved, v) end
            end, { noAnim = true })
        toggle:SetPoint("RIGHT", section, "TOPRIGHT", -UI.ROW_OUT, -y - UI.ROW_STEP / 2)
        e.inputs[kind][#e.inputs[kind] + 1] = function()
            if labelFn then label:SetText(labelFn()) end
            local on = FieldEnabled(ResolveField(field))
            toggle:SetEnabled(on)
            toggle:EnableMouse(on)
            if toggle.SetAlpha then toggle:SetAlpha(on and 1 or 0.3) end
            label:SetAlpha(on and 1 or 0.3)
            snap()
        end
        y = y + UI.ROW_STEP
        return toggle
    end
    local function Pick(field, text, values, labels, labelFn)
        local label = Row(text, UI.SECTION_DD_W)
        local choices = { _menuOpts = { parent = e.side } }
        for _, value in ipairs(values) do choices[value] = labels[value] end
        local Sync
        local button, valueLabel = EUI.BuildDropdownControl(section, UI.SECTION_DD_W,
            section:GetFrameLevel() + 2, choices, values,
            function()
                local resolved = ResolveField(field)
                return resolved and Read(resolved) or values[1]
            end, function(v)
                SyncAfterPick(e, Sync)
                local resolved = ResolveField(field)
                if e.pickProfile == e.profile and e.selected == kind
                    and CanEdit(e) and not e.gesture and FieldEnabled(resolved) then
                    e.pickProfile = nil
                    Write(resolved, v)
                end
            end)
        button:SetHeight(UI.DD_H)
        button:SetPoint("RIGHT", section, "TOPRIGHT", -UI.ROW_OUT, -y - UI.ROW_STEP / 2)
        local click = button:GetScript("OnClick")
        button:SetScript("OnClick", function(self, ...)
            if not CanEdit(e) or e.gesture or not FieldEnabled(ResolveField(field)) then return end
            FinishResize(e)
            FinishNudge(e)
            local wasOpen = self._ddMenu and self._ddMenu:IsShown()
            CloseEditorMenu(e)
            if wasOpen then return end
            e.pickProfile = e.profile
            click(self, ...)
            local menu = self._ddMenu
            if not menu then return end
            OpenEditorMenu(e, button, menu)
        end)
        Sync = function()
            if labelFn then label:SetText(labelFn()) end
            local resolved = ResolveField(field)
            local on = FieldEnabled(resolved)
            button:SetEnabled(on)
            button:EnableMouse(on)
            if button.SetAlpha then button:SetAlpha(on and 1 or 0.3) end
            label:SetAlpha(on and 1 or 0.3)
            local cur = resolved and Read(resolved)
            local display = cur ~= nil and (labels[cur] or (type(cur) == "number" and EllesmereUI.Lf("%1$d Characters", cur) or tostring(cur))) or "None"
            valueLabel:SetText(EllesmereUI.L(display))
        end
        e.inputs[kind][#e.inputs[kind] + 1] = Sync
        y = y + UI.ROW_STEP
        return button
    end
    local function Swatch(field, text, labelFn)
        if not EUI.BuildColorSwatch then return end
        local label = Row(text, 24)
        local hasAlpha = field == "native:classPowerBgColor"
        local function Color()
            local resolved = ResolveField(field)
            local c = resolved and Read(resolved)
            if e.colorTx and e.colorTx.field == resolved and e.colorTx.kind == kind then c = e.colorTx.value or c end
            if type(c) == "table" then return c.r or 1, c.g or 1, c.b or 1, c.a or 1 end
            return 1, 1, 1, 1
        end
        local swatch, updateSwatch = EUI.BuildColorSwatch(section, section:GetFrameLevel() + 2,
            Color, function(r, g, b, a)
                local resolved = ResolveField(field)
                if CanEdit(e) and not e.gesture and FieldEnabled(resolved) then
                    Write(resolved, { r = r, g = g, b = b, a = hasAlpha and a or (resolved == "native:classPowerBorderColor" and 1 or nil) })
                end
            end, hasAlpha)
        swatch:SetScript("OnClick", function()
            FinishNudge(e)
            if not CanEdit(e) or e.gesture or not FieldEnabled(ResolveField(field)) then return end
            if e.colorTx then e.colorTx.cancel(true) end
            local resolved, profile, session = ResolveField(field), e.profile, e.session
            local tx = { field = resolved, kind = kind }
            local popup
            local function Owned()
                return e.colorTx == tx
            end
            local function Valid()
                return Owned() and CanEdit(e) and e.profile == profile and e.session == session
                    and ResolveField(field) == resolved and FieldEnabled(resolved)
            end
            local function Release()
                if not Owned() then return end
                e.colorTx, e.colorPreview = nil, nil
                if updateSwatch then updateSwatch() end
                if CanEdit(e) and e.preview and e.preview.Update then e.preview:Update() end
            end
            tx.cancel = function(close)
                if not Owned() then return end
                Release()
                if close and popup:IsShown() then popup:Hide() end
            end
            local function Preview()
                if not Valid() then return end
                local r, g, b = popup:GetColorRGB()
                local c = { r = r, g = g, b = b, a = hasAlpha and popup:GetColorAlpha() or (resolved == "native:classPowerBorderColor" and 1 or nil) }
                tx.value = c
                local copy = setmetatable({}, { __index = profile })
                local key = resolved:match("^native:(.+)$") or NativeKey(kind, resolved)
                copy[key] = c
                e.colorPreview = copy
                if updateSwatch then updateSwatch() end
                if e.preview and e.preview.Update then e.preview:Update() end
            end
            local r, g, b, a = Color()
            EUI:ShowColorPicker({ r = r, g = g, b = b, opacity = a, hasOpacity = hasAlpha,
                swatchFunc = Preview, opacityFunc = Preview, cancelFunc = function() tx.cancel(false) end }, swatch)
            popup = EUI._colorPickerPopup
            if not popup then return end
            e.colorTx = tx
            tx.accept = function()
                local value = Valid() and tx.value
                if value and math.abs(value.r - r) < 1e-6 and math.abs(value.g - g) < 1e-6
                    and math.abs(value.b - b) < 1e-6 and (not hasAlpha or math.abs(value.a - a) < 1e-6) then value = nil end
                Release()
                if value then Write(resolved, value) end
            end
            if e.colorPicker ~= popup then
                e.colorPicker = popup
                -- Native cancel/replacement clears the draft before OnHide hooks run.
                popup:HookScript("OnHide", function(self)
                    if e.colorPicker == self and e.colorTx then e.colorTx.accept() end
                end)
            end
        end)
        swatch:SetPoint("RIGHT", section, "TOPRIGHT", -UI.ROW_OUT, -y - UI.ROW_STEP / 2)
        e.inputs[kind][#e.inputs[kind] + 1] = function()
            if labelFn then label:SetText(labelFn()) end
            local on = FieldEnabled(ResolveField(field))
            swatch:EnableMouse(on)
            if swatch.SetAlpha then swatch:SetAlpha(on and 1 or 0.3) end
            label:SetAlpha(on and 1 or 0.3)
            if updateSwatch then updateSwatch() end
        end
        y = y + UI.ROW_STEP
        return swatch
    end

    if not NON_DRAG[kind] then
        local bx = Number("x", EllesmereUI.L("X Offset"), -UI.LIMIT, UI.LIMIT)
        local by = Number("y", EllesmereUI.L("Y Offset"), -UI.LIMIT, UI.LIMIT)
        if kind == "kick" or kind == "arrows" then
            e.auxBoxes[kind .. "x"] = bx
            e.auxBoxes[kind .. "y"] = by
        end
        if Elements and Elements.Anchors and Elements.Anchors.CanBeChild(kind) then
            local A = Elements.Anchors
            local parentVals, parentLbls = {}, {}
            for _, pk in ipairs(A.PARENT_ORDER) do
                if pk ~= kind and (pk ~= "levelBox" or (EUI.IS_FOREVER == true)) then
                    parentVals[#parentVals + 1] = pk
                    parentLbls[pk] = pk == "healthBar" and "Health Bar (Root)" or (LABELS[pk] or pk)
                end
            end
            Pick("anchorParent", EllesmereUI.L("Anchor To"), parentVals, parentLbls)
            Pick("anchorPoint", EllesmereUI.L("My Point"), A.POINT_ORDER, A.POINT_LABELS)
            Pick("anchorRelPoint", EllesmereUI.L("Parent Point"), A.POINT_ORDER, A.POINT_LABELS)
            Row()
            local detachBtn = CreateFrame("Button", nil, section)
            detachBtn:SetPoint("LEFT", section, "TOPLEFT", UI.ROW_IN, -y - UI.ROW_STEP / 2)
            detachBtn:SetSize(UI.PANEL_W - UI.ROW_IN - UI.ROW_OUT, UI.BTN_H)
            EUI.MakeStyledButton(detachBtn, EllesmereUI.L("Detach Anchor"), UI.BTN_SIZE, EUI.RB_COLOURS, function()
                AnchorUI.Detach(e, kind, true)
            end)
            e.inputs[kind][#e.inputs[kind] + 1] = function()
                local on = ElementVisible(e, kind) and A.Get(e.profile, kind) ~= nil
                detachBtn:SetEnabled(on)
                detachBtn:EnableMouse(on)
                if detachBtn.SetAlpha then detachBtn:SetAlpha(on and 1 or 0.35) end
            end
            y = y + UI.ROW_STEP
        end
    end

    if ROWS[kind] then
        Number("size", EllesmereUI.L("Icon Size"), 10, 50)
        Number("spacing", EllesmereUI.L("Spacing"), -5, 20)
        Toggle("crop", EllesmereUI.L("Cropped Icons"))
        Number("cropPct", EllesmereUI.L("Adjust Crop"), 5, 25)
        Pick("timer", EllesmereUI.L("Duration"), OPTS.TIMER_ORDER, OPTS.TIMER_LABEL)
        Number("textSize", EllesmereUI.L("Duration Text Size"), 6, 20)
        Number("textX", EllesmereUI.L("Duration Text X"), -50, 50)
        Number("textY", EllesmereUI.L("Duration Text Y"), -50, 50)
        Swatch("textColor", EllesmereUI.L("Duration Text Color"))
        Pick("elementGrowth", EllesmereUI.L("Grow Direction"), OPTS.GROW_ORDER, OPTS.GROW_LABEL)
        Toggle("elementStrata", EllesmereUI.L("Raise Strata"))
    elseif kind == "auraStacks" then
        Pick("native:auraStackTextPosition", EllesmereUI.L("Position"), OPTS.TIMER_ORDER, OPTS.TIMER_LABEL)
        Number("native:auraStackTextSize", EllesmereUI.L("Size"), 6, 20)
        Number("native:auraStackTextX", EllesmereUI.L("X Offset"), -50, 50)
        Number("native:auraStackTextY", EllesmereUI.L("Y Offset"), -50, 50)
        Swatch("native:auraStackTextColor", EllesmereUI.L("Color"))
    elseif kind == "healthBar" then
        local texOrder, texLabels = TextureList()
        local absOrder, absLabels = AbsorbStyleList()
        Number("native:healthBarWidth", EllesmereUI.L("Health Bar Width"), 100, 250)
        Number("native:healthBarHeight", EllesmereUI.L("Health Bar Height"), 6, 50)
        Pick("native:healthBarTexture", EllesmereUI.L("Bar Texture"), texOrder, texLabels)
        Toggle("native:healthTextureBg", EllesmereUI.L("Textured Background"))
        Number("native:bgAlpha", EllesmereUI.L("Background Opacity"), 0, 100)
        Swatch("native:bgColor", EllesmereUI.L("Background Color"))
        Pick("absorbStylePair", EllesmereUI.L("Absorb Style"), absOrder, absLabels)
        Number("native:absorbAlpha", EllesmereUI.L("Absorb Opacity"), 5, 100)
        Pick("native:absorbEdgeMode", EllesmereUI.L("Absorb Placement"), OPTS.ABSORB_EDGE_ORDER, OPTS.ABSORB_EDGE_LABEL)
        Swatch("native:absorbColor", EllesmereUI.L("Absorb Color"))
    elseif kind == "nameRaidMarker" then
        Number("native:nameRaidMarkerSize", EllesmereUI.L("Name Raid Marker Size"), 6, 32)
    elseif kind == "textSlots" then
        for _, slot in ipairs(OPTS.TEXT_SLOTS) do
            Pick("textSlot:" .. slot.key, EllesmereUI.L(slot.label), OPTS.TEXT_EL_ORDER, OPTS.TEXT_EL_LABEL)
        end
    elseif kind == "castBar" then
        local texOrder, texLabels = TextureList()
        Number("native:castBarHeight", EllesmereUI.L("Cast Bar Height"), 10, 40)
        Pick("native:castBarTexture", EllesmereUI.L("Cast Bar Texture"), texOrder, texLabels)
        Toggle("native:castTextureBg", EllesmereUI.L("Textured Background"))
        Toggle("native:castBarSparkEnabled", EllesmereUI.L("Show Spark"))
        Number("native:castBorderSize", EllesmereUI.L("Cast Bar Border"), 0, 4)
        Swatch("native:castBar", EllesmereUI.L("Interruptible Cast"))
        Swatch("native:castBarUninterruptible", EllesmereUI.L("Uninterruptible Cast"))
        Swatch("native:castBarImportant", EllesmereUI.L("Important Cast"))
        Swatch("native:castBorderColor", EllesmereUI.L("Cast Border Color"))
    elseif kind == "castIcon" then
        Number("native:castIconScale", EllesmereUI.L("Scale"), 0.5, 2, 0.1)
        Toggle("native:castIconOnRight", EllesmereUI.L("Icon on Right"))
        Toggle("native:castIconFullSize", EllesmereUI.L("Full Sized"))
        Toggle("native:castbarIconInWidth", EllesmereUI.L("Icon Part of Bar"))
        Toggle("native:hideCastIconBorder", EllesmereUI.L("Hide Border"))
        Toggle("native:castIconTargetBorder", EllesmereUI.L("Use Target Border Color"))
    elseif CAST_SIZE[kind] then
        Number("native:" .. CAST_SIZE[kind], EllesmereUI.L("Text Size"), 6, 20)
        if kind == "castText" then
            Number("native:castNameWidthPct", EllesmereUI.L("Width %"), 10, 150)
            Number("native:castCombinedWidthPct", EllesmereUI.L("Combined Width %"), 10, 150)
            Toggle("native:castNameWrap", EllesmereUI.L("Wrap"))
            Swatch("native:castNameColor", EllesmereUI.L("Text Color"))
        elseif kind == "castTime" then
            Swatch("native:castTimerColor", EllesmereUI.L("Text Color"))
        elseif kind == "castTarget" then
            Number("native:castTargetWidthPct", EllesmereUI.L("Width %"), 10, 150)
            Toggle("native:castTargetWrap", EllesmereUI.L("Wrap"))
            Toggle("native:castTargetClassColor", EllesmereUI.L("Class Color"))
            Swatch("native:castTargetColor", EllesmereUI.L("Text Color"))
        end
    elseif kind == "healthText" then
        local names = { "Top", "Right", "Left", "Center", "Bottom Left", "Bottom Right", "Top Left", "Top Right" }
        for index, key in ipairs(ns.textSlotKeys) do
            Number("native:" .. key .. "Size", EllesmereUI.L(names[index]) .. " / " .. EllesmereUI.L("Text Size"), 6, 30)
        end
        for _, which in ipairs({ "hpText", "hpNumber" }) do
            local tag = which == "hpText" and "HP %" or "HP #"
            local function SlotKey(suffix)
                return function()
                    local s = Elements.ActiveHealthSlot(e.profile, which)
                    return s and ("native:" .. s .. suffix) or nil
                end
            end
            local function SlotLabel(suffix)
                return function()
                    local _, lbl = Elements.ActiveHealthSlot(e.profile, which)
                    return (lbl and EllesmereUI.L(lbl) or tag) .. " / " .. EllesmereUI.L(suffix)
                end
            end
            Number(SlotKey("WidthPct"), tag .. " / " .. EllesmereUI.L("Width %"), 10, 150, nil, SlotLabel("Width %"))
            Toggle(SlotKey("Wrap"), tag .. " / " .. EllesmereUI.L("Wrap"), SlotLabel("Wrap"))
            if which == "hpText" then
                Toggle(SlotKey("PctDecimal"), tag .. " / " .. EllesmereUI.L("Show % Decimal"), SlotLabel("Show % Decimal"))
            end
            Pick(SlotKey("ColorMode"), tag .. " / " .. EllesmereUI.L("Color Mode"), OPTS.COLOR_MODE_ORDER, OPTS.COLOR_MODE_LABEL, SlotLabel("Color Mode"))
            Swatch(SlotKey("Color"), tag .. " / " .. EllesmereUI.L("Text Color"), SlotLabel("Text Color"))
        end
    elseif kind == "nameText" then
        local names = { "Top", "Right", "Left", "Center", "Bottom Left", "Bottom Right", "Top Left", "Top Right" }
        for index, key in ipairs(ns.textSlotKeys) do
            Number("native:" .. key .. "Size", EllesmereUI.L(names[index]) .. " / " .. EllesmereUI.L("Text Size"), 6, 30)
        end
        Number("native:enemyNameWidthPct", EllesmereUI.L("Width % (Shared)"), 10, 150)
        Toggle("native:enemyNameWrap", EllesmereUI.L("Wrap (Shared)"))
        local function NameKey(suffix)
            return function()
                local s = Elements.ActiveNameSlot(e.profile)
                return s and ("native:" .. s .. suffix) or nil
            end
        end
        local function NameLabel(suffix)
            return function()
                local _, lbl = Elements.ActiveNameSlot(e.profile)
                return (lbl and EllesmereUI.L(lbl) or EllesmereUI.L("Name")) .. " / " .. EllesmereUI.L(suffix)
            end
        end
        Pick(NameKey("NameFormat"), EllesmereUI.L("Name Format"), OPTS.NAME_FORMAT_ORDER, OPTS.NAME_FORMAT_LABEL, NameLabel("Name Format"))
        Pick(NameKey("ColorMode"), EllesmereUI.L("Color Mode"), OPTS.COLOR_MODE_ORDER, OPTS.COLOR_MODE_LABEL, NameLabel("Color Mode"))
        Swatch(NameKey("Color"), EllesmereUI.L("Text Color"), NameLabel("Text Color"))
    elseif kind == "raidMarker" then
        Number("native:raidMarkerCoreSize", EllesmereUI.L("Size"), 10, 50)
        Toggle("elementStrata", EllesmereUI.L("Raise Strata"))
    elseif kind == "rareIndicator" then
        Number("native:rareCoreSize", EllesmereUI.L("Size"), 10, 50)
        Toggle("elementStrata", EllesmereUI.L("Raise Strata"))
    elseif kind == "questIndicator" then
        Number("native:questCoreSize", EllesmereUI.L("Size"), 10, 50)
        Toggle("elementStrata", EllesmereUI.L("Raise Strata"))
    elseif kind == "questText" then
        Number("native:questObjectiveTextSize", EllesmereUI.L("Text Size"), 6, 24)
        Toggle("native:showQuestObjectiveTypeIcon", EllesmereUI.L("Objective Type Icon"))
        Number("native:questObjectiveTypeIconScale", EllesmereUI.L("Icon Scale"), 50, 200, 5)
        Toggle("elementStrata", EllesmereUI.L("Raise Strata"))
    elseif kind == "factionIndicator" then
        local facOrder, facLabels = FactionStyleList()
        Number("native:factionCoreSize", EllesmereUI.L("Size"), 10, 50)
        Pick("native:factionStyle", EllesmereUI.L("Icon Style"), facOrder, facLabels)
        Pick("native:factionPvP", EllesmereUI.L("PvP Flag"), OPTS.PVP_ORDER, OPTS.PVP_LABEL)
        Toggle("elementStrata", EllesmereUI.L("Raise Strata"))
    elseif kind == "classPower" then
        Pick("native:classPowerPos", EllesmereUI.L("Position"), OPTS.CP_POS_ORDER, OPTS.CP_POS_LABEL)
        Number("native:classPowerScale", EllesmereUI.L("Size"), 0.5, 4, 0.1)
        Number("native:classPowerGap", EllesmereUI.L("Bar Spacing"), -5, 10)
        Toggle("native:classPowerClassColors", EllesmereUI.L("Class Color"))
        Swatch("native:classPowerCustomColor", EllesmereUI.L("Fill Color"))
        Swatch("native:classPowerBgColor", EllesmereUI.L("Background Color"))
        Pick("native:classPowerShape", EllesmereUI.L("Shape"), OPTS.CP_SHAPE_ORDER, OPTS.CP_SHAPE_LABEL)
        Toggle("native:classPowerBorder", EllesmereUI.L("Border"))
        Number("native:classPowerBorderSize", EllesmereUI.L("Border Size"), 1, 4)
        Swatch("native:classPowerBorderColor", EllesmereUI.L("Border Color"))
    elseif kind == "arrows" then
        local arrOrder, arrLabels = ArrowStyleList()
        Pick("native:independentArrowMode", EllesmereUI.L("Anchor Mode"), OPTS.ARROW_MODE_ORDER, OPTS.ARROW_MODE_LABEL)
        Number("native:independentArrowSpacing", EllesmereUI.L("Spacing"), -100, 250)
        Pick("native:targetArrowStyle", EllesmereUI.L("Style"), arrOrder, arrLabels)
        Number("native:targetArrowScale", EllesmereUI.L("Scale"), 0.5, 3, 0.1)
        Toggle("native:targetArrowClassColor", EllesmereUI.L("Class Color"))
        Swatch("native:targetArrowColor", EllesmereUI.L("Arrow Color"))
    end

    local HELP_MAP = {
        healthBar = "Fixed reference. Resizing changes reference geometry. Background respects Blizzard Style gate.",
        healthText = "Per-slot controls follow active Health Text slots. Assign slot content in Text Slots.",
        nameText = "Width % and Wrap are shared across Name family. Name Raid Marker is in its own row below.",
        levelBox = "Native style owns size, level, color and visibility.",
        nameRaidMarker = "Attaches to Name Text and reserves width across all eight text slots. Requires an active Name slot.",
        textSlots = "Assigns native text content per slot. Duplicate assignments are blocked to prevent silent content loss.",
        auraStacks = "Shared native Aura Stacks settings applied across Debuffs, Buffs and Crowd Control.",
        castBar = "Independent anchor from Health Bar. Preserves native cast progress, channeling, empowered casts and lockout.",
        castIcon = "All variants anchor to Health Bar. Full Sized translates both anchors while keeping Health+Cast height.",
        raidMarker = "Core Raid Marker anchored to Health Bar. Independent of Name Raid Marker.",
        rareIndicator = "Shares native classificationSlot with Quest Indicator. Show In Instances remains in main settings.",
        questIndicator = "Shares native classificationSlot with Elite / Rare. Preserves Quest Objective Text compatibility.",
        questText = "Independent Quest Objective Text. Preserves legacy materialization; Show In Instances stays in main settings.",
        factionIndicator = "Independent Faction Indicator. Opposite Faction Only and Players Only remain in main settings.",
        classPower = "Native client/spec rules preserved. Top anchors directly to Health Bar; Bottom keeps cast avoidance.",
        arrows = "Automatic reserves attached Level Box/Spell Icon. Health Bar centers symmetrically. Independent uses manual X/Y and spacing.",
        kick = "Owned by MythicTimer. Drag or enter X/Y; native module settings and rail layout remain intact.",
    }
    local helpText = EllesmereUI.L(HELP_MAP[kind]
        or (CAST_SIZE[kind] and "Independent of Cast Bar and timer reserve. Separate Spell Target requires native Combine off."
            or "Grow applies to Top Left / Top Right slots. Element Spacing applies only in Slot Based chaining."))
    local help = EUI.MakeFont(section, 12, nil, 1, 1, 1, 0.55)
    help:SetPoint("TOPLEFT", section, "TOPLEFT", UI.ROW_IN, -y - 10)
    help:SetWidth(UI.PANEL_W - UI.ROW_IN - UI.ROW_OUT)
    help:SetJustifyH("LEFT")
    help:SetJustifyV("TOP")
    help:SetWordWrap(true)
    help:SetText(helpText)
    local helpH = math.max(UI.HELP_H, math.ceil(help:GetStringHeight() or 0))
    help:SetHeight(helpH)
    y = y + 10 + helpH + 8

    if not NON_DRAG[kind] then
        local reset = CreateFrame("Button", nil, section)
        reset:SetPoint("TOPLEFT", section, "TOPLEFT", UI.ROW_IN, -y)
        reset:SetSize(UI.PANEL_W - UI.ROW_IN - UI.ROW_OUT, UI.BTN_H)
        EUI.MakeStyledButton(reset, RESET[kind] or "Reset", UI.BTN_SIZE, resetColours, function() ResetPosition(e, kind) end)
        e.resets[kind] = reset
        y = y + UI.BTN_H
    end
    section.contentHeight = math.max(UI.ROW_STEP, y + 14)
end

local function BuildEditor(profile, building)
    local e = CreateFrame("Frame", nil, EUI._panelBody)
    e._noUndo = true
    e._undoView = true
    building.frame = e
    e:Hide()
    e.profile = profile
    e:SetIgnoreParentScale(true)
    e:SetScale(UIParent:GetEffectiveScale())
    e:SetPoint("CENTER", UIParent)
    e:SetFrameStrata("DIALOG")
    e:SetToplevel(true)
    e:SetMovable(true)
    e:SetClampedToScreen(true)
    e:EnableMouse(true)

    -- The EllesmereUI window look, whatever the Window Skins settings say.
    e.shell = EUI.BuildWindowShell(e, {
        topBar = UI.TOP_BAR_H,
        onClose = function() EditorTx.RequestClose(e) end,
    })

    local header = CreateFrame("Frame", nil, e)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT", -UI.TOP_BAR_H, 0)
    header:SetHeight(UI.TOP_BAR_H)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function()
        FinishResize(e)
        -- In place it covers the faded window; moving it would bare that window.
        if e.gesture or Launch.inPlace then return end
        CloseEditorMenu(e)
        e.moving = true
        e:StartMoving()
    end)
    header:SetScript("OnDragStop", function()
        if not e.moving then return end
        e.moving = nil
        e:StopMovingOrSizing()
        e:SetUserPlaced(false)
    end)
    local initR, initG, initB = ActiveAccentColor()
    local title = EUI.MakeFont(header, 13, nil, 1, 1, 1, 0.95)
    title:SetPoint("CENTER", e.shell.topBar, "CENTER", 0, 0)
    title:SetWordWrap(false)
    title:SetText(EllesmereUI.L("Nameplate Element Editor"))

    local viewport = CreateFrame("Frame", nil, e)
    e.viewport = viewport
    viewport:SetPoint("TOPLEFT", UI.PAD, -UI.CONTENT_TOP)
    viewport:SetPoint("BOTTOMRIGHT", -UI.PAD, UI.VIEW_BOTTOM)
    viewport:EnableMouse(true)
    -- A click on the editing area (not on an element) clears the selection; a
    -- drag there moves the whole view with the cursor (Pan keeps its limits;
    -- Lock holds the view). panDriver runs only while that drag lasts.
    local panDriver = CreateFrame("Frame", nil, viewport)
    panDriver:Hide()
    e.panDriver = panDriver
    panDriver:SetScript("OnUpdate", function(self)
        local g = e.panGesture
        if not g or not IsMouseButtonDown("LeftButton") then
            e.panGesture = nil
            self:Hide()
            return
        end
        local x, y = GetCursorPosition()
        if x == g.lastX and y == g.lastY then return end
        g.lastX, g.lastY = x, y
        local s = e.canvas:GetEffectiveScale()
        Pan(e, g.panX - (x - g.x) / s, g.panY + (y - g.y) / s)
    end)
    viewport:RegisterForDrag("LeftButton")
    viewport:SetScript("OnMouseDown", function(_, mouse)
        if mouse ~= "LeftButton" then return end
        Nudge.ClearEditorTextFocus(e)
        e.panMoved = nil
    end)
    viewport:SetScript("OnMouseUp", function(_, mouse)
        if mouse ~= "LeftButton" then return end
        if not e.panMoved then SelectGroup(e, nil) end
        e.panMoved = nil
    end)
    viewport:SetScript("OnDragStart", function()
        e.panMoved = true
        if e.gesture or e.moving or e.lockView or not e.panX then return end
        CloseEditorMenu(e)
        local x, y = GetCursorPosition()
        e.panGesture = { x = x, y = y, lastX = x, lastY = y, panX = e.panX, panY = e.panY }
        panDriver:Show()
    end)
    viewport:SetScript("OnDragStop", function()
        e.panGesture = nil
        panDriver:Hide()
    end)
    viewport:SetClipsChildren(true)
    -- The wheel on empty space does nothing; taken here, so it never scrolls the
    -- settings page behind the window.
    viewport:EnableMouseWheel(true)
    viewport:SetScript("OnMouseWheel", function() end)
    -- The editing area's own backdrop: the window's art and wash, cropped to
    -- the area itself, lifted by a 3% white.
    viewport.shell = EUI.BuildWindowShell(viewport, { topBar = false, border = false })
    local field = viewport:CreateTexture(nil, "BACKGROUND")
    field:SetAllPoints()
    field:SetColorTexture(1, 1, 1, 0.03)

    local canvas = CreateFrame("Frame", nil, viewport)
    e.canvas = canvas
    canvas:SetSize(UI.CANVAS_WIDTH, 1)
    canvas:SetPoint("TOPLEFT", viewport, "CENTER", -UI.CANVAS_WIDTH / 2, 0)
    local _, preview = ns.NPO_BuildNameplatePreview(canvas, UI.CANVAS_WIDTH, nil, true, function() return e.colorPreview or e.profile or CurrentProfile() end)
    e.preview = preview

    -- The hint sits over the editing area's bottom edge, above the preview and
    -- its handles (preview + 70 at most) and under the menus' click catcher and
    -- the menus (window + 80 / + 90), taking no mouse. Its host is the window's
    -- child, so a pause, which dims the editing area, leaves its message whole.
    local hintHost = CreateFrame("Frame", nil, e)
    e.hintHost = hintHost
    hintHost:SetAllPoints(viewport)
    hintHost:SetFrameLevel(preview:GetFrameLevel() + 75)
    hintHost:EnableMouse(false)
    local hint = EUI.MakeFont(hintHost, 11, nil, 1, 1, 1, 0.75)
    hint:SetPoint("BOTTOMLEFT", viewport, "BOTTOMLEFT", UI.PAD, UI.HINT_UP)
    hint:SetPoint("BOTTOMRIGHT", viewport, "BOTTOMRIGHT", -UI.PAD, UI.HINT_UP)
    e.hint = hint
    hint:SetHeight(11)
    hint:SetWordWrap(false)
    hint:SetText(EllesmereUI.L("Select, then drag or use Arrow keys. Scroll: size. Drag empty space: move the whole preview."))

    local ghost = CreateFrame("Frame", nil, UIParent)
    e.ghost = ghost
    ghost:SetMovable(true)
    ghost:SetFrameStrata("TOOLTIP")
    ghost:EnableMouse(false)
    local dragBorder = CreateFrame("Frame", nil, ghost)
    dragBorder:SetPoint("TOPLEFT", ghost, "TOPLEFT", -2, 2)
    dragBorder:SetPoint("BOTTOMRIGHT", ghost, "BOTTOMRIGHT", 2, -2)
    EUI.MakeRoundedBorder(dragBorder, 139 / 255, 210 / 255, 1, 1)
    dragBorder:EnableMouse(false)
    e.dragBorder = dragBorder
    local dragLabel = CreateFrame("Frame", nil, ghost)
    dragLabel:SetPoint("BOTTOM", ghost, "TOP", 0, 6)
    dragLabel:SetHeight(18)
    dragLabel:EnableMouse(false)
    local dlBg = dragLabel:CreateTexture(nil, "BACKGROUND")
    dlBg:SetAllPoints()
    dlBg:SetColorTexture(0.077, 0.068, 0.058, 0.95)
    e.dragLabelText = EUI.MakeFont(dragLabel, 12, nil, 139 / 255, 210 / 255, 1)
    e.dragLabelText:SetPoint("CENTER")
    e.dragLabelText:SetWordWrap(false)
    e.dragLabel = dragLabel
    ghost:Hide()

    -- The sidebar: the column at the options window's scale (PlaceControls).
    local side = CreateFrame("Frame", nil, e)
    e.side = side
    side:SetWidth(UI.PAD + UI.SCROLL_W)
    local listScroll = CreateFrame("ScrollFrame", nil, side)
    e.listScroll = listScroll
    listScroll:SetClipsChildren(true)
    local listContent = CreateFrame("Frame", nil, listScroll)
    listContent:SetSize(UI.PANEL_W, 1)
    listScroll:SetScrollChild(listContent)
    e.listContent, e.sections, e.sectionTop = listContent, {}, {}
    -- The rows hang from listTop, which sits below the content's top by the
    -- room LayoutSections holds above the list (e.listLead).
    local listTop = CreateFrame("Frame", nil, listContent)
    listTop:SetSize(1, 1)
    listTop:SetPoint("TOPLEFT", listContent, "TOPLEFT", 0, 0)
    e.listTop = listTop
    -- The room held below the list's end (LayoutSections) goes as the list
    -- scrolls up past it.
    local function TrimListHold()
        local hold = e.listHold or 0
        if hold <= 0 then return end
        local lead, base = e.listLead or 0, e.listBase or 1
        local keep = math.max(0, math.ceil(listScroll:GetVerticalScroll() + listScroll:GetHeight() - lead - base))
        if keep >= hold then return end
        e.listHold = keep
        listContent:SetHeight(lead + base + keep)
    end
    -- Smooth wheel scroll and a thin bar (shown while the list overflows). The
    -- bar sits on a frame of ours over the list's rect, so the bottom fade the
    -- list takes (an alpha gradient on the scroll frame, its children with it)
    -- leaves the bar whole. The fade shows while more of the list is below and
    -- shortens over the last LIST_FADE units.
    local listBar = CreateFrame("Frame", nil, side)
    listBar:SetAllPoints(listScroll)
    e.listBar = listBar
    local fadeVec, fadeLen = CreateVector2D(0, 0), -1
    local function ListFade()
        local maxScroll = math.max(0, listContent:GetHeight() - listScroll:GetHeight())
        local len = 0
        if maxScroll > 0 then
            local left = maxScroll - listScroll:GetVerticalScroll()
            len = math.floor(UI.LIST_FADE * Clamp(left / UI.LIST_FADE, 0, 1) + 0.5)
        end
        if len == fadeLen then return end
        fadeLen = len
        fadeVec:SetXY(0, len)
        listScroll:SetAlphaGradient(1, fadeVec)
    end
    local function ListScrolled()
        TrimListHold()
        ListFade()
    end
    local updateListThumb, listScrollTo = EUI.AttachSmoothScrollbar(listScroll, {
        child = listContent, trackParent = listBar, width = UI.LIST_BAR_W,
        rightInset = 0, topInset = 0, bottomInset = 0, onScroll = ListScrolled,
    })
    e.listScrollTo = listScrollTo
    e.listScrollChanged = function() updateListThumb(); ListFade() end
    listScroll:HookScript("OnScrollRangeChanged", ListFade)
    listScroll:HookScript("OnSizeChanged", e.listScrollChanged)
    local listWheel = listScroll:GetScript("OnMouseWheel")
    local function ScrollList(delta)
        FinishResize(e)
        CloseEditorMenu(e)
        listWheel(listScroll, delta)
    end
    listScroll:SetScript("OnMouseWheel", function(_, delta) ScrollList(delta) end)
    do
        local cancelBtn = CreateFrame("Button", nil, side)
        cancelBtn:SetSize(UI.BTN_W, UI.BTN_H)
        EUI.MakeStyledButton(cancelBtn, EllesmereUI.L("Cancel"), UI.BTN_SIZE, EUI.RB_COLOURS, function()
            FinishResize(e)
            EditorTx.Discard(e)
        end)
        e.cancelButton = cancelBtn

        -- Apply wears the settings window's Close button: the dark fill, the accent
        -- border and label at 70%, full on hover (followed live). With nothing to
        -- apply it is greyed: the neutral border and label, 30%, no hover. The
        -- styled button reads this table at every paint, so a hover or its fade on
        -- a disabled Apply paints the greyed colors too.
        local applyColours = {}
        local function ApplyPalette(on, r, g, b)
            local c, D, R = applyColours, EUI.DARK_BG, EUI.RB_COLOURS
            if not r then
                local EG = EUI.ELLESMERE_GREEN
                r, g, b = EG.r, EG.g, EG.b
            end
            c[1], c[2], c[3], c[4] = D.r, D.g, D.b, 0.92
            c[5], c[6], c[7], c[8] = D.r, D.g, D.b, 0.92
            if on then
                c[9], c[10], c[11], c[12] = r, g, b, 0.7
                c[13], c[14], c[15], c[16] = r, g, b, 1
                c[17], c[18], c[19], c[20] = r, g, b, 0.7
                c[21], c[22], c[23], c[24] = r, g, b, 1
            else
                for i = 9, 12 do c[i] = R[i]; c[i + 4] = R[i] end
                for i = 17, 20 do c[i] = R[i]; c[i + 4] = R[i] end
            end
        end
        ApplyPalette(false)
        local applyBtn = CreateFrame("Button", nil, side)
        applyBtn:SetSize(UI.BTN_W, UI.BTN_H)
        local applyBg, applyBrd, applyLbl = EUI.MakeStyledButton(applyBtn, EllesmereUI.L("Apply"), UI.BTN_SIZE, applyColours, function()
            FinishResize(e)
            EditorTx.Commit(e)
        end)
        local function PaintApply(r, g, b)
            local on = applyBtn:IsEnabled()
            ApplyPalette(on, r, g, b)
            local c, o = applyColours, (on and applyBtn:IsMouseOver()) and 4 or 0
            applyBg:SetColorTexture(c[1 + o], c[2 + o], c[3 + o], c[4 + o])
            applyBrd:SetColor(c[9 + o], c[10 + o], c[11 + o], c[12 + o])
            applyLbl:SetTextColor(c[17 + o], c[18 + o], c[19 + o], c[20 + o])
            applyBtn:SetAlpha(on and 1 or 0.3)
        end
        applyBtn:SetScript("OnEnable", function() PaintApply() end)
        applyBtn:SetScript("OnDisable", function() PaintApply() end)
        EUI.RegAccent({ type = "callback", fn = function(r, g, b) PaintApply(r, g, b) end })
        applyBtn:SetEnabled(false)
        PaintApply()
        e.applyButton = applyBtn
    end

    local resetColours = {}
    for i, value in ipairs(EUI.RB_COLOURS) do resetColours[i] = value end
    for _, i in ipairs({ 9, 13, 17, 21 }) do
        resetColours[i], resetColours[i + 1], resetColours[i + 2] = 0.85, 0.65, 0.38
    end
    e.handles, e.selectors, e.resets, e.bounds = {}, {}, {}, {}
    e.visibilitySync, e.visibilityControls = {}, {}
    e.auxBoxes = {}
    e.categoryHeaders = {}
    e.editorEditBoxes = setmetatable({}, { __mode = "k" })

    local tr, tg, tb = ActiveThemeColor()
    for cIdx, cat in ipairs(CATEGORIES) do
        local ch = CreateFrame("Frame", nil, listContent)
        local line = ch:CreateTexture(nil, "ARTWORK")
        line:SetPoint("BOTTOMLEFT", ch, "BOTTOMLEFT", 0, 0)
        line:SetPoint("BOTTOMRIGHT", ch, "BOTTOMRIGHT", 0, 0)
        line:SetHeight(1)
        line:SetColorTexture(tr, tg, tb, 0.35)
        local cText = EUI.MakeFont(ch, UI.CAT_SIZE, "OUTLINE", tr, tg, tb, 1)
        cText:SetPoint("BOTTOMLEFT", ch, "BOTTOMLEFT", 0, 7)
        cText:SetWidth(UI.PANEL_W)
        cText:SetJustifyH("LEFT")
        cText:SetWordWrap(false)
        cText:SetText(EllesmereUI.L(cat.title))
        cText:SetTextColor(tr, tg, tb, 1)
        ch._label = cText
        ch._divider = line
        e.categoryHeaders[cIdx] = ch
    end
    if type(hooksecurefunc) == "function" and not e._themeHooked then
        e._themeHooked = true
        if type(EUI.SetActiveTheme) == "function" then
            hooksecurefunc(EUI, "SetActiveTheme", function()
                if e:IsShown() then ApplyCategoryTheme(e) end
            end)
        end
        if type(EUI._applyBgTint) == "function" then
            hooksecurefunc(EUI, "_applyBgTint", function()
                if e:IsShown() then ApplyCategoryTheme(e) end
            end)
        end
    end

    e.searchText = {}
    for _, kind in ipairs(KINDS) do
        e.searchText[kind] = EllesmereUI.L(LABELS[kind]):lower()
        if kind == "castText" then
            e.searchText[kind] = e.searchText[kind] .. " " .. EllesmereUI.L("Combine Spell Name and Target"):lower()
        end
        if not SETTINGS_ONLY[kind] then
            local handle = CreateFrame("Button", nil, canvas)
            handle:EnableMouse(true)
            e.bounds[kind] = {}
            handle:SetFrameLevel(preview:GetFrameLevel() + 60)
            local highlight = handle:CreateTexture(nil, "HIGHLIGHT")
            highlight:SetAllPoints()
            highlight:SetColorTexture(initR, initG, initB, 0.22)
            ListenForDrag(handle, kind)
            e.handles[kind] = handle
        end

        -- The element's row: an arrow (down while its settings show), its name,
        -- a hover band and a hairline under it; PaintHeader marks the selected
        -- one. A click selects the element, or folds its settings when it is
        -- already selected; either way the row stays where it is (pin).
        local selector = CreateFrame("Button", nil, listContent)
        selector:RegisterForClicks("LeftButtonUp")
        selector.listRow = true
        local hover = selector:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.03)
        local band = selector:CreateTexture(nil, "BACKGROUND")
        band:SetAllPoints()
        band:SetColorTexture(1, 1, 1, 0.045)
        band:Hide()
        local mark = selector:CreateTexture(nil, "ARTWORK")
        mark:SetPoint("TOPLEFT", selector, "TOPLEFT", 0, 0)
        mark:SetPoint("BOTTOMLEFT", selector, "BOTTOMLEFT", 0, 0)
        mark:SetWidth(2)
        mark:SetColorTexture(139 / 255, 210 / 255, 1, 0.9)
        mark:Hide()
        local rule = selector:CreateTexture(nil, "BORDER")
        rule:SetPoint("BOTTOMLEFT", selector, "BOTTOMLEFT", 0, 0)
        rule:SetPoint("BOTTOMRIGHT", selector, "BOTTOMRIGHT", 0, 0)
        rule:SetHeight(1)
        rule:SetColorTexture(1, 1, 1, 0.05)
        local chevron = selector:CreateTexture(nil, "ARTWORK")
        chevron:SetTexture(EUI.MEDIA_PATH .. "icons/eui-arrow-down3.png")
        chevron:SetSize(UI.CHEVRON, UI.CHEVRON)
        chevron:SetPoint("LEFT", selector, "LEFT", UI.CHEVRON_X, 0)
        local selectorLabel = EUI.MakeFont(selector, UI.LABEL_SIZE, nil, 1, 1, 1, 0.78)
        selectorLabel:SetJustifyH("LEFT")
        selectorLabel:SetWordWrap(false)
        selectorLabel:SetText(EllesmereUI.L(LABELS[kind]))
        selector.chevron, selector.band, selector.mark, selector.text = chevron, band, mark, selectorLabel
        selector:SetScript("OnClick", function(self)
            if self.suppressClick then self.suppressClick = nil; return end
            local wasSelected = e.selected == kind and self.headerWasSelected ~= false
            self.headerWasSelected = nil
            if wasSelected then
                FinishResize(e)
                StopGesture(e)
                e.collapsed = not e.collapsed
                LayoutSections(e, false, kind)
            else SelectGroup(e, kind, true) end
        end)
        ListenForDrag(selector, kind)
        selector:SetScript("OnMouseWheel", function(_, delta) ScrollList(delta) end)
        e.selectors[kind] = selector
        BuildVisibility(e, kind, selector)
        if kind == "castText" then
            local row = CreateFrame("Frame", nil, listContent)
            e.combineRow = row
            local crule = row:CreateTexture(nil, "BORDER")
            crule:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
            crule:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
            crule:SetHeight(1)
            crule:SetColorTexture(1, 1, 1, 0.05)
            local clabel = EUI.MakeFont(row, UI.LABEL_SIZE, nil, 1, 1, 1, 0.78)
            clabel:SetPoint("LEFT", row, "LEFT", UI.ROW_IN, 0)
            clabel:SetJustifyH("LEFT")
            clabel:SetWordWrap(false)
            clabel:SetText(EllesmereUI.L("Combine Spell Name and Target"))
            BuildVisibility(e, "combine", row)
            local ctl = e.visibilityControls.combine
            clabel:SetPoint("RIGHT", ctl or row, ctl and "LEFT" or "RIGHT", -8, 0)
            row:SetScript("OnEnter", function(self)
                EUI.ShowWidgetTooltip(self, EllesmereUI.L("Combine Spell Name and Target"))
            end)
            row:SetScript("OnLeave", EUI.HideWidgetTooltip)
        end
        selectorLabel:SetPoint("LEFT", selector, "LEFT", UI.ROW_IN, 0)
        if VIS_KEYS[kind] and e.visibilityControls[kind] then
            selectorLabel:SetPoint("RIGHT", e.visibilityControls[kind], "LEFT", -8, 0)
        else
            selectorLabel:SetPoint("RIGHT", selector, "RIGHT", -UI.ROW_OUT, 0)
        end
        selector:SetScript("OnEnter", function(self)
            local message
            if kind == "healthBar" then message = EllesmereUI.L("Every element is placed from the health bar, so it does not move or hide here.")
            elseif kind == "healthText" or kind == "nameText" then message = EllesmereUI.L("Each text slot shows or hides on its own: set them under Text Slots or Core Positions.")
            elseif kind == "castTarget" and Visibility.Value(e.profile, "castCombineNameTarget") == true then message = EllesmereUI.L("Combined with Spell Name")
            elseif kind == "castBar" then message = EllesmereUI.L("The cast bar shows while the unit casts.")
            elseif kind == "debuffs" or kind == "cc" then message = EllesmereUI.L("With Debuffs + CC on, these two share one row: change it in Core Positions.")
            elseif kind == "levelBox" then message = EllesmereUI.L("Show Level Box requires the WoW Forever nameplate style and its level box atlas.")
            elseif kind == "kick" then message = EllesmereUI.L("The Kick Tracker's settings are in Mythic+ Tools.") end
            EUI.ShowWidgetTooltip(self, message or EllesmereUI.L(LABELS[kind]))
        end)
        selector:SetScript("OnLeave", EUI.HideWidgetTooltip)

        local section = CreateFrame("Frame", nil, listContent)
        e.sections[kind] = section
        BuildSectionControls(e, kind, section, resetColours)
    end

    e.auxSync = { e.visibilitySync.combine }
    e.syncControls = function(kind)
        for _, sync in ipairs(e.inputs[kind]) do sync() end
    end

    -- The search bar: the settings window's own (its fill, border, placeholder and
    -- the "x" that clears it while it holds text), the column's width.
    local ST = EUI._STYLE
    local searchFrame = CreateFrame("Frame", nil, side)
    e.searchFrame = searchFrame
    searchFrame:SetSize(UI.PANEL_W, UI.SEARCH_H)
    local searchBg = searchFrame:CreateTexture(nil, "BACKGROUND")
    searchBg:SetAllPoints()
    searchBg:SetColorTexture(ST.SL_INPUT_R, ST.SL_INPUT_G, ST.SL_INPUT_B, ST.SL_INPUT_A + 0.10)
    local searchBrd = EUI.MakeRoundedBorder(searchFrame, ST.BORDER_R, ST.BORDER_G, ST.BORDER_B, 0.10, searchBg)
    local search = CreateFrame("EditBox", nil, searchFrame)
    e.searchBox = search
    if e.editorEditBoxes then e.editorEditBoxes[search] = true end
    search:SetAllPoints()
    search:SetAutoFocus(false)
    search:SetFont(EUI.EXPRESSWAY, 13, "")
    search:SetTextColor(ST.TEXT_WHITE_R, ST.TEXT_WHITE_G, ST.TEXT_WHITE_B, 1)
    search:SetTextInsets(10, 24, 0, 0)
    search:SetMaxLetters(40)
    local placeholder = EUI.MakeFont(searchFrame, 12, nil, ST.TEXT_DIM_R, ST.TEXT_DIM_G, ST.TEXT_DIM_B, 0.3)
    placeholder:SetPoint("LEFT", searchFrame, "LEFT", 10, 0)
    placeholder:SetText(EllesmereUI.L("Search Elements..."))
    local clear = CreateFrame("Button", nil, searchFrame)
    e.searchClear = clear
    clear:SetSize(20, 20)
    clear:SetPoint("RIGHT", searchFrame, "RIGHT", -4, 0)
    clear:SetFrameLevel(search:GetFrameLevel() + 2)
    clear:Hide()
    local clearLabel = EUI.MakeFont(clear, 15, nil, ST.TEXT_DIM_R, ST.TEXT_DIM_G, ST.TEXT_DIM_B, 0.35)
    clearLabel:SetPoint("CENTER")
    clearLabel:SetText("x")
    clear:SetScript("OnEnter", function() clearLabel:SetTextColor(1, 1, 1, 1) end)
    clear:SetScript("OnLeave", function() clearLabel:SetTextColor(ST.TEXT_DIM_R, ST.TEXT_DIM_G, ST.TEXT_DIM_B, 0.35) end)
    clear:SetScript("OnClick", function() search:SetText(""); search:ClearFocus() end)
    searchFrame:SetScript("OnEnter", function() searchBrd:SetColor(ST.BORDER_R, ST.BORDER_G, ST.BORDER_B, 0.15) end)
    searchFrame:SetScript("OnLeave", function() searchBrd:SetColor(ST.BORDER_R, ST.BORDER_G, ST.BORDER_B, 0.10) end)
    search:SetScript("OnEditFocusGained", function() searchBrd:SetColor(ST.BORDER_R, ST.BORDER_G, ST.BORDER_B, 0.15) end)
    search:SetScript("OnEditFocusLost", function() searchBrd:SetColor(ST.BORDER_R, ST.BORDER_G, ST.BORDER_B, 0.10) end)
    local noResults = EUI.MakeFont(e.listContent, UI.LABEL_SIZE, nil, 1, 1, 1, 0.7)
    noResults:SetPoint("TOPLEFT", e.listContent, "TOPLEFT", 8, -10)
    noResults:SetText(EllesmereUI.L("No matching elements"))
    noResults:Hide()
    e.noResults = noResults
    search:SetScript("OnTextChanged", function(self)
        local query = self:GetText():lower()
        placeholder:SetShown(query == "")
        clear:SetShown(query ~= "")
        if not e.profile or not e:IsShown() then return end
        if query == (e.searchQuery or "") then return end
        if (e.searchQuery or "") == "" then
            e.searchRestore = { scroll = e.listScroll:GetVerticalScroll(), selected = e.selected }
        end
        e.searchQuery = query
        e.listLead = 0
        CloseEditorMenu(e)
        LayoutSections(e, false)
        if query == "" then
            local saved = e.searchRestore
            if saved and saved.selected == e.selected then
                e.listScrollTo(saved.scroll)
            end
            e.searchRestore = nil
        else e.listScrollTo(0) end
    end)
    search:SetScript("OnEscapePressed", function(self)
        if e.gesture then StopGesture(e)
        elseif self:GetText() ~= "" then self:SetText("")
        else self:ClearFocus() end
    end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    search:SetScript("OnHide", function(self) self:ClearFocus() end)
    -- The toolbar: rounded groups of controls (history, display, view). A
    -- toggle lights its fill and text while on, an item brightens on hover,
    -- and an icon button dims while it cannot act. PlaceControls lays the
    -- groups out (LayoutToolGroup) and wraps them to the window's width.
    local ICONS = EUI.MEDIA_PATH .. "icons/"
    local function ToolGroup(separated)
        local g = CreateFrame("Frame", nil, e)
        g:SetHeight(UI.TOOL_H)
        local fill = g:CreateTexture(nil, "BACKGROUND")
        fill:SetAllPoints()
        fill:SetColorTexture(0, 0, 0, 0.3)
        EUI.MakeRoundedBorder(g, 1, 1, 1, 0.08, fill, 6)
        g.items, g.separated = {}, separated
        return g
    end
    local function PaintTool(b)
        local enabled = b:IsEnabled()
        local lit = b.active == true
        b.fill:SetColorTexture(1, 1, 1, lit and 0.1 or (b.over and enabled) and 0.05 or 0)
        local a = (not enabled and 0.25) or ((lit or b.over) and 1) or 0.6
        if b.label then b.label:SetTextColor(1, 1, 1, a) end
        if b.icon then
            if b.iconOn then b.icon:SetTexture(lit and b.iconOn or b.iconOff) end
            b.icon:SetVertexColor(1, 1, 1, a)
        end
    end
    -- text: a label (nil for an icon button); icon: a file under media/icons;
    -- opts.mirror flips the icon, opts.iconOn is the icon while lit, and
    -- opts.iconW / iconH size an icon that is not square.
    local function ToolItem(group, text, icon, click, opts)
        local b = CreateFrame("Button", nil, group)
        b:SetHeight(UI.TOOL_H - 2 * TOOL.INSET)
        local fill = b:CreateTexture(nil, "BACKGROUND")
        fill:SetAllPoints()
        fill:SetColorTexture(1, 1, 1, 0)
        EUI.RoundBody(b, fill, 4)
        b.fill = fill
        if icon then
            local t = b:CreateTexture(nil, "ARTWORK")
            t:SetTexture(ICONS .. icon)
            t:SetSize(opts and opts.iconW or TOOL.ICON, opts and opts.iconH or TOOL.ICON)
            if opts and opts.mirror then t:SetTexCoord(1, 0, 0, 1) end
            b.icon = t
            if opts and opts.iconOn then b.iconOn, b.iconOff = ICONS .. opts.iconOn, ICONS .. icon end
        end
        if text then
            local lbl = EUI.MakeFont(b, 12, nil, 1, 1, 1)
            lbl:SetWordWrap(false)
            lbl:SetText(text)
            b.label = lbl
        end
        b:SetScript("OnEnter", function(self) self.over = true; PaintTool(self) end)
        b:SetScript("OnLeave", function(self) self.over = nil; PaintTool(self) end)
        b:SetScript("OnEnable", PaintTool)
        b:SetScript("OnDisable", PaintTool)
        b:SetScript("OnClick", function(...)
            FinishResize(e)
            FinishNudge(e)
            click(...)
        end)
        b.SetActive = function(self, on)
            self.active = on and true or nil
            PaintTool(self)
        end
        local items = group.items
        items[#items + 1] = b
        if group.separated and #items > 1 then
            group.seps = group.seps or {}
            local sep = group:CreateTexture(nil, "ARTWORK")
            sep:SetSize(1, 14)
            sep:SetColorTexture(1, 1, 1, 0.1)
            group.seps[#items - 1] = sep
        end
        PaintTool(b)
        return b
    end

    local history = ToolGroup()
    e.undoButton = ToolItem(history, nil, "undo.png", function() TravelHistory(e, true) end)
    e.undoButton:HookScript("OnEnter", function(self)
        if not EUI.ShowWidgetTooltip then return end
        local tip = (EUI.OptionsShortcutOn and EUI.OptionsShortcutOn("undo"))
            and (EllesmereUI.L("Undo") .. " (Ctrl+Z)")
            or EllesmereUI.L("Undo")
        EUI.ShowWidgetTooltip(self, tip)
    end)
    e.undoButton:HookScript("OnLeave", function()
        if EUI.HideWidgetTooltip then EUI.HideWidgetTooltip() end
    end)
    e.redoButton = ToolItem(history, nil, "undo.png", function() TravelHistory(e, false) end, { mirror = true })
    e.redoButton:HookScript("OnEnter", function(self)
        if not EUI.ShowWidgetTooltip then return end
        local tip = (EUI.OptionsShortcutOn and EUI.OptionsShortcutOn("undo"))
            and (EllesmereUI.L("Redo") .. " (Ctrl+Y / Ctrl+Shift+Z)")
            or EllesmereUI.L("Redo")
        EUI.ShowWidgetTooltip(self, tip)
    end)
    e.redoButton:HookScript("OnLeave", function()
        if EUI.HideWidgetTooltip then EUI.HideWidgetTooltip() end
    end)

    local display = ToolGroup()
    local gridButton, guidesButton, namesButton
    gridButton = ToolItem(display, EllesmereUI.L("Show Grid"), nil, function()
        e.showGrid = not e.showGrid
        gridButton:SetActive(e.showGrid)
        e.decorate()
    end)
    guidesButton = ToolItem(display, EllesmereUI.L("Show Guides"), nil, function()
        e.showGuides = not e.showGuides
        guidesButton:SetActive(e.showGuides)
        e.decorate()
    end)
    e.showElementNames = true
    namesButton = ToolItem(display, EllesmereUI.L("Show Element Names"), nil, function()
        e.showElementNames = not e.showElementNames
        namesButton:SetActive(e.showElementNames)
        if e.dragLabel then
            if e.showElementNames and e.gesture then
                e.dragLabelText:SetText(EllesmereUI.L(LABELS[e.gesture.kind]))
                e.dragLabel:SetWidth(e.dragLabelText:GetStringWidth() + 8)
                e.dragLabel:Show()
            else
                e.dragLabel:Hide()
            end
        end
        e.decorate()
    end)
    e.namesButton = namesButton
    namesButton:SetActive(e.showElementNames)

    local view = ToolGroup(true)
    ToolItem(view, EllesmereUI.L("Center"), "unlock-center.png", function()
        local x, y = e.preview._health:GetCenter()
        x, y = CanvasPoint(e, x, y)
        if x then Pan(e, x, y) end
    end)
    local lockButton
    lockButton = ToolItem(view, EllesmereUI.L("Lock"), "eui-lock-unlocked.png", function()
        StopGesture(e)
        e.lockView = not e.lockView
        lockButton:SetActive(e.lockView)
        if e.panX then Pan(e, e.panX, e.panY) end
    end, { iconOn = "eui-lock-locked.png", iconW = 11, iconH = 15 })
    e.lockButton = lockButton
    local snapButton
    snapButton = ToolItem(view, EllesmereUI.L("Snap"), "magnet.png", function()
        StopGesture(e)
        e.snapEnabled = not e.snapEnabled
        snapButton:SetActive(e.snapEnabled)
    end)
    e.snapButton = snapButton
    e.toolGroups = { history, display, view }

    local grid = CreateFrame("Frame", nil, canvas)
    grid:SetAllPoints(canvas)
    grid:SetFrameLevel(canvas:GetFrameLevel())
    grid:EnableMouse(false)
    local outline = CreateFrame("Frame", nil, canvas)
    outline:SetAllPoints(canvas)
    outline:SetFrameLevel(preview:GetFrameLevel() + 90)
    outline:EnableMouse(false)
    local label = CreateFrame("Frame", nil, outline)
    label:SetHeight(18)
    label:EnableMouse(false)
    local labelBg = label:CreateTexture(nil, "BACKGROUND")
    labelBg:SetAllPoints()
    labelBg:SetColorTexture(0.077, 0.068, 0.058, 0.95)
    local labelText = EUI.MakeFont(label, 12, nil, 139 / 255, 210 / 255, 1)
    labelText:SetPoint("CENTER")
    labelText:SetWordWrap(false)
    e.selectedLabel = label
    local gridLines, dashes, guides, anchorDots = {}, {}, {}, {}
    local function Pool(parent, pool, count, alpha)
        for i = 1, count do
            local t = parent:CreateTexture(nil, "OVERLAY")
            t:SetColorTexture(139 / 255, 210 / 255, 1, alpha)
            t:Hide()
            pool[i] = t
        end
    end
    Pool(grid, gridLines, 128, 0.066)
    Pool(outline, dashes, 256, 1)
    Pool(outline, guides, 4, 0.5)
    Pool(outline, anchorDots, 12, 0.85)
    for i = 1, #anchorDots do anchorDots[i]:SetColorTexture(1, 0.78, 0.25, 0.9) end
    local function Line(t, x, y, w, h)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", canvas, "TOPLEFT", x, -y)
        t:SetSize(math.max(1, w), math.max(1, h))
        t:Show()
    end
    e.decorate = function()
        label:Hide()
        for _, t in ipairs(gridLines) do t:Hide() end
        for _, t in ipairs(dashes) do t:Hide() end
        for _, t in ipairs(guides) do t:Hide() end
        for _, t in ipairs(anchorDots) do t:Hide() end
        if not e.panX then return end
        local ratio = viewport:GetEffectiveScale() / canvas:GetEffectiveScale()
        local w, h = viewport:GetWidth() * ratio, viewport:GetHeight() * ratio
        local left, top = e.panX - w / 2, e.panY - h / 2
        local hx, hy = preview._health:GetCenter()
        hx, hy = CanvasPoint(e, hx, hy)
        if not hx then return end
        if e.showGrid then
            local n = 0
            for x = hx + math.ceil((left - hx) / 20) * 20, left + w, 20 do
                n = n + 1
                if gridLines[n] then Line(gridLines[n], x, top, 1, h) end
            end
            for y = hy + math.ceil((top - hy) / 20) * 20, top + h, 20 do
                n = n + 1
                if gridLines[n] then Line(gridLines[n], left, y, w, 1) end
            end
        end
        if e.showGuides then
            Line(guides[1], hx, top, 1, h)
            Line(guides[2], left, hy, w, 1)
        end
        if e.gesture then return end
        local box = e.selected and e.bounds[e.selected]
        if not (box and box.left and box.right) then return end
        if e.showElementNames ~= false and box.top - 24 >= top and box.left < left + w and box.right > left then
            label:ClearAllPoints()
            labelText:SetText(EllesmereUI.L(LABELS[e.selected]))
            label:SetWidth(labelText:GetStringWidth() + 8)
            label:SetPoint("BOTTOM", canvas, "TOPLEFT", (box.left + box.right) / 2, -box.top + 6)
            label:Show()
        end
        local bw, bh = box.right - box.left + 4, box.bottom - box.top + 4
        local x, y, n = box.left - 2, box.top - 2, 0
        for side = 1, 4 do
            local horizontal = side <= 2
            local length = horizontal and bw or bh
            local count = math.min(64, math.max(1, math.ceil(length / 10)))
            local step = length / count
            for i = 0, count - 1 do
                n = n + 1
                Line(dashes[n], x + (horizontal and i * step or (side == 4 and bw or 0)),
                    y + (horizontal and (side == 2 and bh or 0) or i * step),
                    horizontal and math.max(1, step * 0.6) or 1,
                    horizontal and 1 or math.max(1, step * 0.6))
            end
        end
        if e.showGuides then
            Line(guides[3], (box.left + box.right) / 2, top, 1, h)
            Line(guides[4], left, (box.top + box.bottom) / 2, w, 1)
        end
        if Elements and Elements.Anchors and e.profile then
            local anch = Elements.Anchors.Get(e.profile, e.selected)
            local pBox = anch and e.bounds[anch.parent]
            if anch and pBox and pBox.left and pBox.right then
                local cx, cy = AnchorUI.PointCoords(box.left, box.right, box.bottom, box.top, anch.point)
                local px, py = AnchorUI.PointCoords(pBox.left, pBox.right, pBox.bottom, pBox.top, anch.relPoint)
                local dots = #anchorDots
                for i = 1, dots do
                    local f = (i - 1) / math.max(1, dots - 1)
                    Line(anchorDots[i], cx + (px - cx) * f - 1, cy + (py - cy) * f - 1, 3, 3)
                end
            end
        end
    end

    -- Page/header rebuilds do not own the editor session. Forced parent panel hide discards draft without silent Apply.
    local owner = CreateFrame("Frame", nil, UIParent)
    owner:Hide()
    owner:SetScript("OnHide", function() EditorTx.Discard(e) end)
    e.owner = owner
    e:SetScript("OnHide", function(self)
        EUI._optionsEditorOpen = nil
        Nudge.zHeld = false
        Nudge.heldShortcutKey = nil
        Nudge.StopRepeat(self, false)
        if not InCombatLockdown() and self.EnableKeyboard then
            self:EnableKeyboard(false)
            if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(true) end
        end
        EUI._ApplyOptionsShortcuts()
        if self.colorTx then self.colorTx.cancel(true) end
        local closeHandle = self.confirmHandle
        self.confirmHandle = nil
        if closeHandle and EUI.CloseConfirmPopup then EUI:CloseConfirmPopup(closeHandle) end
        CloseEditorMenu(self)
        FinishResize(self)
        FinishNudge(self)
        self:UnregisterAllEvents()
        if self.moving then header:GetScript("OnDragStop")() end
        StopGesture(self)
        self.panGesture, self.panMoved = nil, nil
        self.panDriver:Hide()
        ns.NPO_RefreshOpenAuraEditor = nil
        local list = EUI._onScaleChanged
        if list then
            for i = #list, 1, -1 do
                if list[i] == WindowScaleChanged then table.remove(list, i); break end
            end
        end
        self.searchBox:ClearFocus()
        self.searchQuery, self.searchRestore = nil, nil
        self.searchBox:SetText("")
        ClearHistory(self)
        SelectGroup(self, nil)
        self.dirty = false
        if self.applyButton then self.applyButton:SetEnabled(false) end
        self.sourceProfile, self.profile, self.baseline = nil, nil, nil
        self.sessionProfileName, self.sessionSpec = nil, nil
        self.appliedCondition = nil
        EUI.Conditions_ListenApplied(AppliedConditionChanged, false)
        self.repaint, self.panX, self.panY = nil, nil, nil
        if self:IsShown() then self:Hide() end
        owner:Hide()
        owner:SetParent(UIParent)
        EUI.HideWidgetTooltip()
        Launch.Return()
    end)
    e:SetScript("OnEvent", function(self, event, unit)
        if event == "PLAYER_SPECIALIZATION_CHANGED" then
            if unit == "player" then EditorTx.Discard(self) end
            return
        end
        FinishResize(self)
        FinishNudge(self)
        if event == "PLAYER_REGEN_DISABLED" then
            Nudge.zHeld = false
            Nudge.heldShortcutKey = nil
            EditorTx.Discard(self)
            return
        end
        StopGesture(self)
        if self.moving then header:GetScript("OnDragStop")() end
        PlaceControls(self)
        RefreshEditor()
    end)
    e:SetScript("OnKeyDown", Nudge.OnKeyDown)
    e:SetScript("OnKeyUp", Nudge.OnKeyUp)
    if EUI.PopupTakeKeys then
        EUI.PopupTakeKeys(e, e)
        if not e:IsShown() and not InCombatLockdown() and e.EnableKeyboard then
            e:EnableKeyboard(false)
        end
    end
    EUI.RegisterEscapeClose(e, { onEscape = function(self)
        FinishResize(self)
        FinishNudge(self)
        if self.gesture then
            -- Escape during active drag cancels ONLY that gesture (keeps editor & prior steps).
            StopGesture(self)
        elseif self.searchBox:HasFocus() then
            self.searchBox:GetScript("OnEscapePressed")(self.searchBox)
        elseif self.pickMenu and self.pickMenu:IsShown() then
            CloseEditorMenu(self)
        else
            EditorTx.RequestClose(self)
        end
    end })
    return e
end

-- True (after any notice) when the editor cannot open for db now.
local function EditorBlocked(db)
    if InCombatLockdown() or not db then return true end
    if EUI._clickToEditActive or EUI._unlockModeSessionActive then return true end
    local M = ns.NPO_PositionMigration
    if M and M.IsContextBlocked and M.IsContextBlocked() then
        Notify(EllesmereUI.L("Finish editing the override before editing element positions."))
        return true
    end
    local gid = EditorTx.AppliedCondition()
    if gid then Notify(EditorTx.ConditionMessage(gid)); return true end
    if db.auraPositionSchema ~= 2 or db.independentAuraPositions ~= true then return true end
    local pv = ns._NPO_OptEnv.optState.activePreview
    return not (pv and pv:IsVisible())
end

local function OpenEditor(db, repaint)
    if EditorBlocked(db) then return end
    local M = ns.NPO_PositionMigration
    local pv = ns._NPO_OptEnv.optState.activePreview
    if editor and editor:IsShown() then
        ApplyCategoryTheme(editor)
        editor:Raise()
        EUI._optionsEditorOpen = true
        EUI._ApplyOptionsShortcuts()
        if not InCombatLockdown() and editor.EnableKeyboard then
            editor:EnableKeyboard(true)
            if editor.SetPropagateKeyboardInput then editor:SetPropagateKeyboardInput(true) end
        end
        return
    end
    local draft = EditorTx.DeepCopy(db)
    local baseline = EditorTx.DeepCopy(db)
    if not editor then
        local building = {}
        local ok, result = pcall(BuildEditor, draft, building)
        if not ok then
            if building.frame then
                building.frame:SetScript("OnHide", nil)
                building.frame:UnregisterAllEvents()
                building.frame:Hide()
                building.frame.profile = nil
            end
            error(result, 0)
        end
        editor = result
    end
    editor.appliedCondition = nil
    editor.searchQuery, editor.searchRestore = nil, nil
    editor.searchBox:SetText("")
    editor.collapsed = false
    editor.lockView = false
    editor.lockButton:SetActive(false)
    editor.listLead = 0
    editor.listScrollTo(0)
    editor.session = (editor.session or 0) + 1
    editor.sourceProfile = db
    editor.profile = draft
    editor.baseline = baseline
    editor.dirty = false

    editor.sessionProfileName, editor.sessionSpec = M.ContextToken()
    editor.undoAnchorFrame = EditorTx.undoAnchorFrame
    editor.repaint = repaint
    if editor.applyButton then editor.applyButton:SetEnabled(false) end
    editor.refresh = RefreshEditor
    ClearHistory(editor)
    PlaceControls(editor)
    ApplyCategoryTheme(editor)
    -- The editor takes its own keys (Nudge.OnKeyDown): the panel's shortcut layer and
    -- its Undo and Redo stand down while this flag is set.
    EUI._optionsEditorOpen = true
    EUI._ApplyOptionsShortcuts()
    editor:Show()
    if editor.Raise then editor:Raise() end
    if not InCombatLockdown() and editor.EnableKeyboard then
        editor:EnableKeyboard(true)
        if editor.SetPropagateKeyboardInput then editor:SetPropagateKeyboardInput(true) end
    end
    editor.owner:SetParent(EUI._mainFrame or pv)
    editor.owner:Show()
    editor:RegisterEvent("PLAYER_REGEN_DISABLED")
    editor:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
    editor:RegisterEvent("UI_SCALE_CHANGED")
    editor:RegisterEvent("DISPLAY_SIZE_CHANGED")
    EUI.Conditions_ListenApplied(AppliedConditionChanged, true)
    local list = EUI._onScaleChanged
    if list then list[#list + 1] = WindowScaleChanged end
    ns.NPO_RefreshOpenAuraEditor = RefreshEditor
    RefreshEditor()
end

-- Open Editor: the editor fades in over the options window as a wave of its art's
-- slices drops in and dissolves between the two windows. Closing has no animation
-- (owner 2026-12-15).
do
    local COLS, ROWS = 12, 8
    -- A block: drops in (DROP, at PEAK alpha after SOLID), holds HOLD, dissolves over MELT.
    -- Owner 2026-12-15: twice the PR's pace (the crossfade about 0.7 s).
    local LEAD, STEP, DROP, SOLID, HOLD, MELT = 0.09, 0.0265, 0.135, 0.04, 0.03, 0.125
    -- Owner 2026-12-15: subtler than the PR's (0.55 alpha, 30% drop, from 85% size).
    local PEAK, LIFT, SHRUNK = 0.35, 0.15, 0.92
    local LAST = COLS + ROWS - 2
    local SPAN = LEAD + LAST * STEP + DROP   -- the windows' crossfade
    local stage, shield, probe, blocks
    local glides = {}

    -- Editor rect in UIParent units: the options window's own rect.
    function Launch.Target()
        local maxW, maxH = UIParent:GetWidth() - 28, UIParent:GetHeight() - 28
        local w = math.max(1, math.min(1000, maxW))
        local h = math.max(1, math.min(UI.WINDOW_H, maxH))
        local win = EUI._clickArea
        local cx, cy = UIParent:GetCenter()
        if win and win:GetCenter() then
            local s = win:GetEffectiveScale() / UIParent:GetEffectiveScale()
            cx, cy = win:GetCenter()
            cx, cy = cx * s, cy * s
            w = math.max(1, math.min(win:GetWidth() * s, maxW))
            h = math.max(1, math.min(win:GetHeight() * s, maxH))
        end
        return cx, cy, w, h
    end

    local function Anim(ag, kind, order, dur, smooth)
        local a = ag:CreateAnimation(kind)
        a:SetOrder(order)
        a:SetDuration(dur)
        if smooth then a:SetSmoothing(smooth) end
        return a
    end

    -- Fades frame f from its alpha now to `to` over dur (after delay), kept at the end.
    local function Glide(f, to, dur, delay)
        local g = glides[f]
        if not g then
            g = { ag = f:CreateAnimationGroup() }
            g.ag:SetToFinalAlpha(true)
            g.a = Anim(g.ag, "Alpha", 1, dur)
            g.ag:SetScript("OnFinished", function() f:SetAlpha(g.a:GetToAlpha()) end)
            glides[f] = g
        end
        g.ag:Stop()
        g.a:SetFromAlpha(f:GetAlpha())
        g.a:SetToAlpha(to)
        g.a:SetDuration(dur)
        g.a:SetStartDelay(delay or 0)
        g.ag:Play()
    end

    local function StopGlide(f)
        local g = f and glides[f]
        if g then g.ag:Stop() end
    end

    -- The editor's bright parts (preview, toggles, tools, hint) would read before its
    -- dark window art over the crossfade: they come in last and go first.
    local function Content(e, fn, ...)
        fn(e.canvas, ...)
        fn(e.side, ...)
        fn(e.hintHost, ...)
        for _, group in ipairs(e.toolGroups) do fn(group, ...) end
    end
    local function Hide0(f) f:SetAlpha(0) end
    local function Show1(f) StopGlide(f); f:SetAlpha(1) end

    local function BlockDone()
        Launch.pending = Launch.pending - 1
        if Launch.pending == 0 then Launch.Finish(Launch.gen) end
    end

    local function Build()
        -- The wave plays between the two windows (owner 2026-12-15): the stage is in their
        -- strata, raised over the options window, and the editor is raised over the stage.
        stage = CreateFrame("Frame", nil, UIParent)
        stage:SetFrameStrata("DIALOG")
        stage:Hide()
        -- Swallows clicks and the wheel over the window while the transition plays.
        shield = CreateFrame("Frame", nil, UIParent)
        shield:SetFrameStrata("FULLSCREEN_DIALOG")
        shield:SetAllPoints(stage)
        shield:EnableMouse(true)
        shield:EnableMouseWheel(true)
        shield:SetScript("OnMouseWheel", function() end)
        shield:Hide()
        probe = stage:CreateTexture()
        probe:Hide()
        -- The blocks start lifted over their places, so the top row would draw above the
        -- window's top edge (owner 2026-12-15): they live on a child the stage clips.
        stage:SetClipsChildren(true)
        local field = CreateFrame("Frame", nil, stage)
        field:SetAllPoints()
        blocks = {}
        for i = 1, COLS * ROWS do
            local t = field:CreateTexture(nil, "ARTWORK")
            local ag = t:CreateAnimationGroup()
            ag:SetToFinalAlpha(true)
            t.lift = Anim(ag, "Translation", 1, 0)
            t.fall = Anim(ag, "Translation", 2, DROP, "OUT")
            local show = Anim(ag, "Alpha", 2, SOLID)
            show:SetFromAlpha(0)
            show:SetToAlpha(PEAK)
            local grow = Anim(ag, "Scale", 2, DROP, "OUT")
            grow:SetScaleFrom(SHRUNK, SHRUNK)
            grow:SetScaleTo(1, 1)
            local melt = Anim(ag, "Alpha", 3, MELT)
            melt:SetStartDelay(HOLD)
            melt:SetFromAlpha(PEAK)
            melt:SetToAlpha(0)
            ag:SetScript("OnFinished", BlockDone)
            t.ag = ag
            blocks[i] = t
        end

    end

    local function StopStage()
        if not stage then return end
        for _, t in ipairs(blocks) do t.ag:Stop() end
        stage:Hide()
        shield:Hide()
    end

    -- Plays the wave over the editor's rect from its top left; each block carries its
    -- slice of the editor's art.
    local function Wave()
        if not stage then Build() end
        StopStage()
        local cx, cy, w, h = Launch.Target()
        stage:ClearAllPoints()
        stage:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx, cy)
        stage:SetSize(w, h)
        stage:SetAlpha(1)
        -- Over the options window; Launch.Open raises the editor over the stage after.
        stage:Raise()
        EUI.PaintShellArt(probe, w, h)
        local l, t0, _, _, _, _, r, b = probe:GetTexCoord()
        local bw, bh = w / COLS, h / ROWS
        Launch.pending = #blocks
        for i, t in ipairs(blocks) do
            local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", stage, "TOPLEFT", col * bw, -row * bh)
            t:SetSize(bw, bh)
            EUI.PaintShellArt(t, w, h)
            t:SetTexCoord(l + (r - l) * col / COLS, l + (r - l) * (col + 1) / COLS,
                t0 + (b - t0) * row / ROWS, t0 + (b - t0) * (row + 1) / ROWS)
            t:SetVertexColor(0.5, 0.5, 0.5, 1)
            t:SetAlpha(0)
            t.lift:SetOffset(0, bh * LIFT)
            t.lift:SetStartDelay(LEAD + (col + row) * STEP)
            t.fall:SetOffset(0, -bh * LIFT)
            t.ag:Play()
        end
        stage:Show()
        shield:Show()
    end

    function Launch.Open(db, repaint)
        if editor and editor:IsShown() then OpenEditor(db, repaint); return end
        if (stage and stage:IsShown()) or EditorBlocked(db) then return end
        Launch.gen = Launch.gen + 1
        Launch.inPlace = true
        OpenEditor(db, repaint)
        local e = editor
        if not (e and e:IsShown()) then Launch.inPlace = false; return end
        -- The editor comes up over the window as the window goes; it keeps the Window Opacity.
        e:SetIgnoreParentAlpha(true)
        e:SetAlpha(0)
        Wave()
        -- Over the wave, which plays over the options window: nothing draws over the editor.
        e:Raise()
        local main = EUI._mainFrame
        Glide(e, main and main:GetAlpha() or 1, SPAN)
        Content(e, Hide0)
        Content(e, Glide, 1, SPAN * 0.4, SPAN * 0.6)
        if EUI._panelBody then Glide(EUI._panelBody, 0, SPAN) end
    end

    function Launch.Finish(gen)
        if gen ~= Launch.gen or not (stage and stage:IsShown()) then return end
        shield:Hide()
        stage:Hide()
    end

    -- Editor hidden: everything back as it was, at once (an opening wave still playing stops).
    function Launch.Return()
        Launch.inPlace = false
        local body, e = EUI._panelBody, editor
        StopGlide(body)
        StopGlide(e)
        if body then body:SetAlpha(1) end
        if e then
            Content(e, Show1)
            e:SetIgnoreParentAlpha(false)
            e:SetAlpha(1)
            e:ClearAllPoints()
            e:SetPoint("CENTER", UIParent)
        end
        Launch.gen = Launch.gen + 1
        StopStage()
    end
end

-- Independent mode: the preview and an Open Editor button side by side, centred
-- as a pair. Called by the header build and on page refresh.
do
    local HAMMER = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-hammer.png"
    local BTN_W, BTN_H, GAP = 200, 38, 40
    local host, hostTop, button, tip, veil, veilIn

    -- What the preview draws left and right of its centre, in header units.
    local function Extent(pv)
        local k = pv:GetEffectiveScale() / host:GetEffectiveScale()
        -- The preview frame itself spans the header: only its drawn elements count.
        local cx = pv:GetCenter()
        local left, right
        if cx then
            for _, kind in ipairs(KINDS) do
                local l, r = RowBounds(pv, kind)
                if l and r then
                    left = math.max(left or 0, cx - l)
                    right = math.max(right or 0, r - cx)
                end
            end
        end
        return (left or 150) * k, (right or 150) * k
    end

    -- While the tip shows: a dark veil over the options window (taking its clicks), the
    -- button lifted above it but inert, so the tip's Okay is the one click there is.
    local function Spotlight(on)
        if on and not veil then
            veil = CreateFrame("Frame", nil, EUI._panelBody)
            veil:SetFrameStrata("FULLSCREEN_DIALOG")
            veil:SetFrameLevel(100)
            veil:SetAllPoints(EUI._clickArea)
            veil:EnableMouse(true)
            veil:EnableMouseWheel(true)
            veil:SetScript("OnMouseWheel", function() end)
            -- Modal: Escape and controller Back do nothing while it shows; Okay is the way out.
            EUI.RegisterEscapeClose(veil, { modal = true, notOwned = true })
            local shade = veil:CreateTexture(nil, "BACKGROUND")
            shade:SetAllPoints()
            shade:SetColorTexture(0, 0, 0, 0.65)
            veilIn = veil:CreateAnimationGroup()
            local a = veilIn:CreateAnimation("Alpha")
            a:SetFromAlpha(0)
            a:SetToAlpha(1)
            a:SetDuration(0.3)
            veil:Hide()
        end
        if not button then return end
        button:EnableMouse(not on)
        -- Lit: its hover look while spotlit, its rest look after.
        button:GetScript(on and "OnEnter" or "OnLeave")(button)
        if on then
            button:SetFrameStrata("FULLSCREEN_DIALOG")
            button:SetFrameLevel(veil:GetFrameLevel() + 50)
            if not veil:IsShown() then
                veil:Show()
                veilIn:Play()
            end
        else
            if veil then veil:Hide() end
            if host then
                button:SetFrameStrata(host:GetFrameStrata())
                local pv = ns._NPO_OptEnv.optState.activePreview
                if pv then button:SetFrameLevel(pv:GetFrameLevel() + 50) end
            end
        end
    end

    -- Until its Okay (an account-wide flag): a one-time tip points at the button, spotlit.
    local Introduce
    function Introduce(on)
        local db = EllesmereUIDB
        if not (on and not (db and db.npElementEditorTipSeen)) then
            if tip then tip:Hide() end
            Spotlight(false)
            return
        end
        if not tip then
            -- On the panel body: the header clips its children. It follows the button's visibility.
            tip = EUI.BuildTipCallout(EUI._panelBody, {
                width = 320, arrow = false,
                text = EllesmereUI.L("This is the Nameplate Element Editor.\nOpen it to place each element on its own."),
                onOkay = function()
                    if EllesmereUIDB then EllesmereUIDB.npElementEditorTipSeen = true end
                    Spotlight(false)
                end,
            })
            tip:SetPoint("BOTTOM", button, "TOP", 0, 34)
            -- An accent chevron bobbing between the tip and the button.
            local cr, cg, cb = ActiveAccentColor()
            local chevron = tip:CreateTexture(nil, "OVERLAY")
            chevron:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-down3.png")
            chevron:SetSize(22, 22)
            chevron:SetVertexColor(cr, cg, cb, 1)
            chevron:SetPoint("TOP", button, "TOP", 0, 26)
            local bob = chevron:CreateAnimationGroup()
            bob:SetLooping("BOUNCE")
            local drop = bob:CreateAnimation("Translation")
            drop:SetOffset(0, -5)
            drop:SetDuration(0.5)
            drop:SetSmoothing("IN_OUT")
            tip:HookScript("OnShow", function() bob:Play() end)
            tip:HookScript("OnHide", function() bob:Stop() end)
            button:HookScript("OnHide", function()
                tip:Hide()
                Spotlight(false)
            end)
            button:HookScript("OnShow", function()
                Introduce(true)
            end)
        end
        Spotlight(true)
        if not tip:IsShown() then EUI.ShowTipCallout(tip) end
    end

    function ns.NPO_PlaceEditorLaunch(headerParent, headerW, top)
        if headerParent then host, hostTop = headerParent, top end
        local pv = ns._NPO_OptEnv.optState.activePreview
        if not (host and pv) then return end
        local db = ns.NP_GetProfile()
        local on = db and db.auraPositionSchema == 2 and db.independentAuraPositions == true
        local correction = UIParent:GetEffectiveScale() / host:GetEffectiveScale()
        local pvX, btnX = 0, 0
        if on then
            local left, right = Extent(pv)
            local start = -(left + right + GAP + BTN_W) / 2
            pvX = start + left
            btnX = start + left + right + GAP + BTN_W / 2
        end
        pv:ClearAllPoints()
        pv:SetPoint("TOP", host, "TOP", pvX / correction, -hostTop / correction)
        if not on then
            if button then button:Hide() end
            Introduce(false)
            return
        end
        if not button then
            button = CreateFrame("Button", nil, host)
            local _, _, lbl = EUI.MakeStyledButton(button, EllesmereUI.L("Open Editor"), 14, EUI.WB_COLOURS, function()
                local d = ns.NP_GetProfile()
                if d then Launch.Open(d, Launch.repaintFn) end
            end)
            lbl:ClearAllPoints()
            lbl:SetPoint("CENTER", button, "CENTER", 11, 0)
            local icon = button:CreateTexture(nil, "ARTWORK")
            icon:SetTexture(HAMMER)
            icon:SetSize(16, 16)
            icon:SetPoint("RIGHT", lbl, "LEFT", -6, 0)
            button.icon = icon
        end
        -- On the header (not the preview, which dims); set again each build, as the header is rebuilt.
        button:SetParent(host)
        button:SetFrameLevel(pv:GetFrameLevel() + 50)
        EUI.PanelPP.Size(button, BTN_W, BTN_H)
        button:ClearAllPoints()
        button:SetPoint("CENTER", host, "CENTER", btnX, 0)
        button:Show()
        Introduce(true)
    end
end

function ns.NPO_CancelAuraPositionEdit(force)
    CancelMigration()
    local e = editor
    if not e or not e:IsShown() then return end
    if force or not EditorTx.CanKeepSession(e) then EditorTx.Discard(e); return end
    -- ConfigureAuraProfile also runs for ordinary native setting changes.
    StopGesture(e)
    if not e.applying then FinishResize(e); FinishNudge(e) end
    RefreshEditor()
end

function ns.NPO_BuildAuraPositionControls(parent, y, W, DB, repaint)
    local row, h = W:DualRow(parent, y,
        { type = "dropdown", text = EllesmereUI.L("Element Positions"),
          values = { slot = EllesmereUI.L("Slot Based"), independent = EllesmereUI.L("Independent") },
          order = { "slot", "independent" },
          undoDeep = ns.NP_GetProfile,
          tooltip = EllesmereUI.L("Independent places each element on its own in the Nameplate Element Editor; Slot Based uses Core Positions. Independent positions are not overridden per spec: use Spec-Linked Profiles for that."),
          getValue = function()
              local db = DB()
              return db and db.independentAuraPositions == true and db.auraPositionSchema == 2 and "independent" or "slot"
          end,
          -- Compare Profiles: the first switch asks, or commits a step of its own
          cmpAsks = function(v)
              local db = DB()
              return v == "independent" and not (db and db.auraPositionSchema == 2)
          end,
          setValue = function(v)
              local db = DB()
              if not db or InCombatLockdown() or (v ~= "slot" and v ~= "independent") then return end
              local M = ns.NPO_PositionMigration
              if M and M.IsContextBlocked and M.IsContextBlocked() then
                  Notify(EllesmereUI.L("Finish editing the override before changing Element Positions."))
                  EUI:RefreshPage()
                  return
              end
              ns.NPO_CancelAuraPositionEdit(true)
              if v == "independent" and db.auraPositionSchema ~= 2 then
                  SelectIndependent(db, repaint)
                  return
              end
              db.independentAuraPositions = v == "independent"
              ns.NP_RefreshAuraPositions()
              repaint()
              EUI:RefreshPage()
          end },
        EllesmereUI.BlankRowCfg())
    if EUI._prebuilding then return y - h end
    EditorTx.undoAnchorFrame = row
    if editor then editor.undoAnchorFrame = row end
    Launch.repaintFn = repaint
    -- A mode change (or its Undo) moves the preview and shows or hides Open Editor.
    EUI.RegisterWidgetRefresh(function() ns.NPO_PlaceEditorLaunch() end)
    return y - h
end
