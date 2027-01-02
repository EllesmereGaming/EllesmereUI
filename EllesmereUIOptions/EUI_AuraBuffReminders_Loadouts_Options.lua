if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_AuraBuffReminders_Loadouts_Options.lua  --  The Loadout Manager tab
--
--  A tab of the AuraBuff Reminders page (owner 2026-11-17; it was a module of
--  its own until then), one page of foldable sections. Retail has GENERAL,
--  LOADOUTS and ACTIVITIES. WoW Forever has GENERAL, then an add row and one
--  card per spec, like the Talent Reminders tab.
--
--  It also exports what the Talent Reminders
--  tab shares with it: the Activities checklist (ns.BuildActivityChecklist,
--  ns.ActivityKeys) and the card pieces (ns.CardPulse, CardGlyph, CardRow,
--  CardClassTitle, CardText, SpecIcon and LoadoutGroups).
--  The runtime (EUI_AuraBuffReminders_Loadouts.lua) owns the loadouts and the
--  swaps; this file drives it through ns.Loadouts and builds the tab for the
--  page's buildPage (ns._BuildLoadoutPage).
-------------------------------------------------------------------------------
local ADDON_NAME = "EllesmereUIAuraBuffReminders"
local ns = EllesmereUI._ModuleNS[ADDON_NAME]  -- module namespace (published by the module at its load)
local LM = ns and ns.Loadouts
if not LM then return end  -- module disabled: no tab

local PAGE_NAME = "Loadout Manager"
local FOREVER = EllesmereUI.IS_FOREVER == true
local PP = EllesmereUI.PanelPP
local CreateFrame = EllesmereUI._Pool.CreateFrame

-- The add row's picks and the open cards (WoW Forever), kept for the
-- session.
local pend = { acts = {} }
local cardOpen = {}
-- Which sections are open, kept for the session. Open(key) also rebuilds the
-- page. indexed is set once the search index has GENERAL's rows.
local Sections = { open = { general = false, loadouts = true, activities = false } }
ns.LoadoutSections = Sections
-- The controls the tour points at, filled by each build of the page.
-- "section:<key>" is a section's header.
local tourAnchors = {}
ns.LoadoutTourAnchors = tourAnchors

local function DB() return LM.DB() end
local function Refresh(force) EllesmereUI:RefreshPage(force and true or nil) end
local function NotEnabled() return not DB().enabled end

-- The runtime calls this when its state changes (only while the tab shows).
LM.OnStateChanged = function()
    if EllesmereUI:GetActiveModule() ~= ADDON_NAME or EllesmereUI:GetActivePage() ~= PAGE_NAME then return end
    Refresh()
end

-------------------------------------------------------------------------------
--  Undo. A loadout action is one step over this character's loadouts and
--  place picks. Gear sets are the game's own data, so a step never takes
--  one back, and writing over an existing set ends the history.
-------------------------------------------------------------------------------
local UNDO_FIELDS = FOREVER and { "loadouts" } or { "savedLoadouts", "places" }
local undoRoot = {} -- one table for the session, so a step keeps its identity
local function UndoStores()
    for _, field in ipairs(UNDO_FIELDS) do
        local store = EllesmereUI.CharData(field, true)
        if not store then return nil end
        undoRoot[field] = store
    end
    -- Created up front, so it doesn't come or go inside a step.
    local saved = undoRoot.savedLoadouts
    if saved and type(saved.list) ~= "table" then saved.list = {} end
    return undoRoot
end
local UNDO_KEEP = { nextID = true }
local engineEdited = LM._Edited -- the engine's own, wrapped below

-- undoable false marks a write we can't take back. Off the page there is no
-- history to keep, so fn just runs.
function LM._UndoStep(label, undoable, fn)
    local page = ns._loadoutPageRoot
    if not page or EllesmereUI:GetActiveModule() ~= ADDON_NAME or EllesmereUI:GetActivePage() ~= PAGE_NAME then
        return fn()
    end
    if undoable then
        EllesmereUI._UndoDo(page, label, nil, UndoStores, engineEdited, fn, UNDO_KEEP)
        return
    end
    local snap = EllesmereUI._SOAttribution(page)
    fn()
    EllesmereUI._NotifySettingWrite(page, snap)
end
local UndoStep = LM._UndoStep

-------------------------------------------------------------------------------
--  Text helpers. Widget labels and tooltips are translated where the widgets
--  draw them; the lines this file writes itself go through L / Lf.
-------------------------------------------------------------------------------
local DIM = EllesmereUI.COLOR_CODES.DIM
local BAD = EllesmereUI.COLOR_CODES.BAD
local function Grey(text) return DIM .. tostring(text) .. "|r" end
local function Red(text) return BAD .. tostring(text) .. "|r" end

local ALL_MPLUS = "__allmplus"
local NONE = "__none__"

-- Retail's grouped activities: each group's key prefix, its places and the
-- "All" entry that ticks every one of them (the checklist's label, and the
-- loadout row's text when a loadout holds every place), in the tab's order.
local GROUPS = {
    { all = ALL_MPLUS, prefix = "d:", allLabel = "All Mythic+ Dungeons",
      allText = function() return EllesmereUI.L("All Mythic+ Dungeons") end,
      list = function() return LM.SeasonDungeons() end },
    { all = "__allarenas", prefix = "a:", allLabel = "All Arenas",
      allText = function() return EllesmereUI.L("All Arenas") end,
      list = function() return LM.PvpMaps("arena") end },
    { all = "__allbgs", prefix = "b:", allLabel = "All Battlegrounds",
      allText = function() return EllesmereUI.L("All Battlegrounds") end,
      list = function() return LM.PvpMaps("pvp") end },
}
local GROUP_BY_ALL = {}
for _, g in ipairs(GROUPS) do GROUP_BY_ALL[g.all] = g end
local RAID_KEYS = { "raidm", "raidn", "raidold" }
local OTHER_KEYS = { "tw", "delve", "world" }

-- A loadout's gear and talents ("M+ Gear + AoE Build"); a missing set or
-- loadout reads red.
local function LoadoutName(lo)
    local parts = {}
    if lo.gear then
        local missing = LM.GearMissing(lo.gear)
        parts[#parts + 1] = (missing and Red or tostring)(lo.gear)
            .. (missing and Red(" (" .. EllesmereUI.L("missing") .. ")") or "")
    end
    if lo.talent then
        local name = LM.TalentDisplayName(lo.talent) or "?"
        local missing = LM.TalentMissing(lo.talent)
        parts[#parts + 1] = (missing and Red or tostring)(name)
            .. (missing and Red(" (" .. EllesmereUI.L("missing") .. ")") or "")
    end
    return table.concat(parts, Grey("  +  "))
end

-- One group's part of a loadout's activities: its places by name ("All
-- Arenas" and the like when it holds every one, the places skip(key) answers
-- for left out), then any other place of the group's kind (a dungeon no
-- longer in the season).
local function GroupText(out, acts, g, skip)
    local list, seen, all, any = g.list(), {}, true, false
    for _, e in ipairs(list) do
        local key = g.prefix .. e.id
        if not (skip and skip(key)) then
            any = true
            if not acts[key] then all = false break end
        end
    end
    if all and any then
        out[#out + 1] = g.allText()
        for _, e in ipairs(list) do seen[g.prefix .. e.id] = true end
    else
        for _, e in ipairs(list) do
            local key = g.prefix .. e.id
            if acts[key] then out[#out + 1] = e.name; seen[key] = true end
        end
    end
    local others = {}
    for key in pairs(acts) do
        if not seen[key] and type(key) == "string" and key:sub(1, #g.prefix) == g.prefix then
            others[#others + 1] = LM.ActivityLabel(key)
        end
    end
    table.sort(others)
    for _, name in ipairs(others) do out[#out + 1] = name end
end

-- A loadout's activities in the tab's order: the season's dungeons, the
-- raids, the arenas, the battlegrounds, then the rest. skip works as in
-- GroupText.
local function ActivitiesText(acts, skip)
    local out = {}
    local function Keys(keys)
        for _, key in ipairs(keys) do
            if acts[key] then out[#out + 1] = LM.ActivityLabel(key) end
        end
    end
    if FOREVER then
        Keys(LM.ActivityOrder())
    else
        GroupText(out, acts, GROUPS[1], skip)
        Keys(RAID_KEYS)
        GroupText(out, acts, GROUPS[2], skip)
        GroupText(out, acts, GROUPS[3], skip)
        Keys(OTHER_KEYS)
    end
    return table.concat(out, ", ")
end

-------------------------------------------------------------------------------
--  Pickers. Their value tables are refilled in place when the game's list
--  changes and the cached menu is invalidated, so no rebuild is needed.
-------------------------------------------------------------------------------
local function Noop() end
local gearIcons = {}

local function GearEntries()
    local entries, sig = {}, {}
    for k in pairs(gearIcons) do gearIcons[k] = nil end
    for _, set in ipairs(LM.ListEquipmentSets()) do
        entries[#entries + 1] = { key = set.name, text = set.name }
        gearIcons[set.name] = set.icon
        sig[#sig + 1] = tostring(set.name) .. "=" .. tostring(set.icon)
    end
    return entries, table.concat(sig, "\n")
end

local function TalentEntries()
    local entries, sig = {}, {}
    for _, loadout in ipairs(LM.ListTalentLoadouts()) do
        local key = tostring(loadout.configID)
        entries[#entries + 1] = { key = key, text = loadout.name }
        sig[#sig + 1] = key .. "=" .. tostring(loadout.name)
    end
    return entries, table.concat(sig, "\n")
end

-- Menu options (_menuOpts) and the no-localize flag (_noLoc) ride along in the
-- values table and survive a refill; everything else is replaced.
local function FillValues(values, order, noneText, entries)
    for k in pairs(values) do
        if k ~= "_menuOpts" and k ~= "_noLoc" then values[k] = nil end
    end
    for i = #order, 1, -1 do order[i] = nil end
    values[NONE] = noneText
    order[1] = NONE
    for _, e in ipairs(entries) do
        values[e.key] = e.text
        order[#order + 1] = e.key
    end
end

-- The tables for a picker plus Update (registered as a widget refresh) and
-- Attach (handed the dropdown button once it exists). noneText is translated.
local function LivePicker(noneText, entriesFn, menuOpts)
    -- Set and loadout names are the game's or the player's own: never L().
    local values, order = { _noLoc = true }, {}
    if menuOpts then values._menuOpts = menuOpts end
    if EllesmereUI._prebuilding then return values, order, Noop, Noop end
    local entries, sig = entriesFn()
    FillValues(values, order, noneText, entries)
    local ddBtn
    local function Update()
        local e, s = entriesFn()
        if s == sig then return end
        sig = s
        FillValues(values, order, noneText, e)
        if ddBtn and ddBtn._invalidateMenu then ddBtn._invalidateMenu() end
    end
    local function Attach(btn) ddBtn = btn end
    return values, order, Update, Attach
end

-------------------------------------------------------------------------------
--  Widget helpers
-------------------------------------------------------------------------------
-- One frame, moved into each build of the tab: its show and hide are the
-- tab's, so the runtime registers the events behind the live pickers and
-- cards only while the tab is on screen.
local pageWatch
local function WatchPage(parent)
    if EllesmereUI._prebuilding then return end
    if not pageWatch then
        pageWatch = CreateFrame("Frame")
        pageWatch._searchIgnore = true -- the inline search never hides it
        pageWatch:SetScript("OnShow", function() LM.SetPageShown(true) end)
        pageWatch:SetScript("OnHide", function() LM.SetPageShown(false) end)
    end
    pageWatch:Hide()
    pageWatch:SetParent(parent)
    pageWatch:Show()
end

-------------------------------------------------------------------------------
--  Card pieces, shared with the Talent Reminders tab (ns.Card*): both tabs
--  list one house module card per spec, its rows in the same look.
-------------------------------------------------------------------------------
-- A red outline that pulses on a control the Add button needs filled, rounded
-- like the dropdowns' own: built once per control.
local function CardPulse(target)
    if not target then return end
    local rf = target._cardPulse
    if not rf then
        rf = CreateFrame("Frame", nil, target)
        rf:SetAllPoints()
        rf:SetFrameLevel(target:GetFrameLevel() + 10)
        EllesmereUI.MakeRoundedBorder(rf, 1, 0.2, 0.2, 1)
        target._cardPulse = rf
    end
    rf:Show()
    rf:SetAlpha(1)
    local elapsed = 0
    rf:SetScript("OnUpdate", function(self, dt)
        elapsed = elapsed + dt
        if elapsed < 0.8 then
            self:SetAlpha(0.5 + 0.5 * math.sin(elapsed * 10))
        elseif elapsed < 1.5 then
            self:SetAlpha(math.max(0, 1 - (elapsed - 0.8) / 0.7))
        else
            self:SetScript("OnUpdate", nil)
            self:Hide()
        end
    end)
end

-- A card's icon in a 1px black border: the spec's icon, else the class's cell
-- of the stock class sheet (cropped past its bevel).
local CLASS_ICONS = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
local function CardGlyph(hdr, specIcon, class)
    local coords = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    if not specIcon and not coords then return end
    local box = CreateFrame("Frame", nil, hdr)
    PP.Size(box, 24, 24)
    PP.Point(box, "LEFT", hdr, "LEFT", 14, 0)
    local icon = box:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    if specIcon then
        icon:SetTexture(specIcon)
        icon:SetTexCoord(.08, .92, .08, .92)
    else
        local du, dv = (coords[2] - coords[1]) * 0.1, (coords[4] - coords[3]) * 0.1
        icon:SetTexture(CLASS_ICONS)
        icon:SetTexCoord(coords[1] + du, coords[2] - du, coords[3] + dv, coords[4] - dv)
    end
    EllesmereUI.MakeBorder(box, 0, 0, 0, 1, PP)
end

-- A card's list row, h tall: the alternating shade, and with divider the
-- centre line between two halves.
local function CardRow(parent, cy, h, shade, divider)
    local row = CreateFrame("Frame", nil, parent)
    PP.Size(row, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, h)
    PP.Point(row, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, cy)
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, shade and 0.2 or 0.1)
    if divider then
        local div = row:CreateTexture(nil, "ARTWORK")
        div:SetColorTexture(1, 1, 1, 0.06)
        div:SetWidth(1)
        PP.Point(div, "TOP", row, "TOP", 0, 0)
        PP.Point(div, "BOTTOM", row, "BOTTOM", 0, 0)
    end
    return row
end

-- The card's title (its description line hangs off it) in the class color
-- at full strength.
local function CardClassTitle(tile, class)
    if not (class and tile._descFS) then return end   -- no card in the index pass
    local _, title = tile._descFS:GetPoint(1)
    if title and title.SetTextColor then
        local c = EllesmereUI.GetClassColor(class)
        if c then title:SetTextColor(c.r, c.g, c.b, 1) end
    end
end

local function CardText(parent, size, r, g, b, a)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(EllesmereUI.GetFontPath("auraBuff") or EllesmereUI.EXPRESSWAY, size,
        EllesmereUI.GetFontOutlineFlag("auraBuff"))
    fs:SetTextColor(r, g, b, a)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    fs:SetMaxLines(1)
    return fs
end

local function SpecIcon(specID)
    return specID and GetSpecializationInfoByID and select(4, GetSpecializationInfoByID(specID)) or nil
end

-- A dropdown's icon option, for icons by menu key. The table can be refilled.
function ns.MenuIcons(icons)
    return function(key)
        local icon = icons[key]
        if icon then return icon, 0.08, 0.92, 0.08, 0.92 end
    end
end

ns.CardPulse, ns.CardGlyph, ns.CardRow, ns.CardClassTitle = CardPulse, CardGlyph, CardRow, CardClassTitle
ns.CardText, ns.SpecIcon = CardText, SpecIcon

-------------------------------------------------------------------------------
--  The Activities checklist. The items are read again on every open: which
--  activity another loadout of your spec holds can change between opens.
-------------------------------------------------------------------------------
local ACTIVITY_TIPS = {
    raidm   = "This season's raid on Mythic.",
    raidn   = "This season's raid on Normal, Heroic and Raid Finder.",
    raidold = "Every other raid, on any difficulty.",
    tw      = "Timewalking dungeons and raids.",
    world   = "Applies when you leave an instance.",
    riding  = "Gear only. Worn while mounted in the open world.",
}

-- The keys an "All" entry ticks.
local function GroupKeys(g)
    local keys = {}
    for _, e in ipairs(g.list()) do keys[#keys + 1] = g.prefix .. e.id end
    return keys
end

-- Every activity the checklist lists, in its order.
local function ActivityKeys()
    local keys = {}
    if FOREVER then
        for _, k in ipairs(LM.ActivityOrder()) do keys[#keys + 1] = k end
        return keys
    end
    for _, k in ipairs(GroupKeys(GROUPS[1])) do keys[#keys + 1] = k end
    for _, k in ipairs(RAID_KEYS) do keys[#keys + 1] = k end
    for _, k in ipairs(GroupKeys(GROUPS[2])) do keys[#keys + 1] = k end
    for _, k in ipairs(GroupKeys(GROUPS[3])) do keys[#keys + 1] = k end
    for _, k in ipairs(OTHER_KEYS) do keys[#keys + 1] = k end
    return keys
end

local function True() return true end
-- All start folded, and the open ones keep for the session.
local openSections = {}

-------------------------------------------------------------------------------
--  The Activities checklist, shared by the Loadout Manager's add row and the
--  Talent Reminders tab (its add form, and each reminder's activities and Not
--  Needed activities): the same list, groups and "All" entries everywhere.
--  spec:
--    get(key) -> bool, set(key, on)  one activity; an "All" entry reads and
--      writes its group's rows through them, leaving out its locked rows
--    locked(key) -> bool, lockedTooltip(key)  a row that cannot change
--    groupLocked(keys) -> bool, groupLockedTooltip  a ticked "All" entry that
--      cannot be unticked (keys: its unlocked rows)
--    dim(key) -> bool, dimTooltip(key)  a row resting dimmed, still clickable
--    top = { { label = , onClick = }, ... }  actions above the list
--    mplusTip  the Mythic+ Dungeons header's tooltip
--    maxVisible (14), emptyLabel ("Select Activities")
--    undo (false: a draft nothing saves yet), undoDeep + undoAfter: the
--      checklist's undo (EllesmereUI.BuildVisOptsCBDropdown). Without undoDeep
--      a click is one step over every row ("All" sets its whole group).
--  Returns the dropdown button and its refresh (as BuildVisOptsCBDropdown).
-------------------------------------------------------------------------------
local function BuildActivityChecklist(parent, w, level, spec)
    local function Locked(key) return (spec.locked and spec.locked(key)) and true or false end
    local function Unlocked(g)
        local keys = {}
        for _, k in ipairs(GroupKeys(g)) do
            if not Locked(k) then keys[#keys + 1] = k end
        end
        return keys
    end
    local function Get(key)
        local g = GROUP_BY_ALL[key]
        if not g then return spec.get(key) and true or false end
        local keys = Unlocked(g)
        for _, k in ipairs(keys) do
            if not spec.get(k) then return false end
        end
        return #keys > 0
    end
    local function Set(key, on)
        local g = GROUP_BY_ALL[key]
        if not g then spec.set(key, on) return end
        for _, k in ipairs(Unlocked(g)) do spec.set(k, on) end
    end
    local function Item(key, label, tooltip)
        return {
            key = key, label = label, tooltip = tooltip or ACTIVITY_TIPS[key],
            dimFn = spec.dim and function() return spec.dim(key) end,
            dimTooltip = spec.dimTooltip and function() return spec.dimTooltip(key) end,
            lockedFn = spec.locked and function() return Locked(key) end,
            lockedTooltip = spec.lockedTooltip and function() return spec.lockedTooltip(key) end,
        }
    end
    local function Items()
        local items = {}
        for _, t in ipairs(spec.top or {}) do
            items[#items + 1] = { isTopAction = true, label = t.label, onClick = t.onClick,
                undo = t.undo, undoDeep = t.undoDeep, undoAfter = t.undoAfter }
        end
        if FOREVER then
            for _, key in ipairs(LM.ActivityOrder()) do items[#items + 1] = Item(key, LM.ActivityLabel(key)) end
            return items
        end
        -- A group: its header, its "All" entry, then its places.
        local function Group(g, header, tooltip)
            items[#items + 1] = { isHeader = true, label = header, tooltip = tooltip, collapsible = true }
            items[#items + 1] = { key = g.all, label = g.allLabel, excludeFromSummaryFn = True, keepVisible = true,
                lockedFn = function()
                    local keys = Unlocked(g)
                    if #keys == 0 then return true end
                    return (spec.groupLocked and Get(g.all) and spec.groupLocked(keys)) and true or false
                end,
                lockedTooltip = function()
                    if #Unlocked(g) == 0 then
                        local first = GroupKeys(g)[1]
                        return first and spec.lockedTooltip and spec.lockedTooltip(first) or nil
                    end
                    return spec.groupLockedTooltip
                end }
            for _, e in ipairs(g.list()) do items[#items + 1] = Item(g.prefix .. e.id, e.name) end
        end
        Group(GROUPS[1], "Mythic+ Dungeons", spec.mplusTip or "On Mythic and in keys. Normal and Heroic runs swap nothing.")
        items[#items + 1] = { isHeader = true, label = "Raids" }
        for _, key in ipairs(RAID_KEYS) do items[#items + 1] = Item(key, LM.ActivityLabel(key)) end
        Group(GROUPS[2], "Arenas")
        Group(GROUPS[3], "Battlegrounds")
        items[#items + 1] = { isHeader = true, label = "Other" }
        for _, key in ipairs(OTHER_KEYS) do items[#items + 1] = Item(key, LM.ActivityLabel(key)) end
        return items
    end
    -- The button reads as a loadout row does ("All Arenas, Murder Row").
    local function Summary()
        local set = {}
        for _, k in ipairs(ActivityKeys()) do
            if spec.get(k) then set[k] = true end
        end
        if not next(set) then return nil end
        return ActivitiesText(set, Locked)
    end
    return EllesmereUI.BuildVisOptsCBDropdown(parent, w, level, Items, Get, Set, nil,
        spec.maxVisible or 14, false, false, nil,
        { emptyLabel = spec.emptyLabel or "Select Activities", noAllLabel = true, dimLocked = true,
          summaryFn = Summary, openSections = openSections,
          undo = spec.undo ~= false and "list",
          undoDeep = spec.undoDeep, undoAfter = spec.undoAfter })
end
ns.BuildActivityChecklist = BuildActivityChecklist
ns.ActivityKeys = ActivityKeys

-------------------------------------------------------------------------------
--  The runes cell (retail). Shows the Folio's icon and one icon per saved
--  rune, with a red border where the rune on now differs. fromRight is the
--  distance from the row's right edge.
-------------------------------------------------------------------------------
local FOLIO_ICON, CHIP_ICON, CHIP_GAP, CHIP_MAX = 24, 18, 3, 8 -- the Folio holds 7 runes now
local RUNES_W = FOLIO_ICON + 10 + CHIP_MAX * (CHIP_ICON + CHIP_GAP)
local function BuildRunesCell(row, lo, fromRight)
    local fontPath = EllesmereUI.GetFontPath("auraBuff") or EllesmereUI.EXPRESSWAY
    local outline = EllesmereUI.GetFontOutlineFlag("auraBuff")
    local cell = CreateFrame("Frame", nil, row)
    cell:SetSize(RUNES_W, CHIP_ICON)
    cell:SetPoint("LEFT", row, "RIGHT", -fromRight, 0)
    local function Hover(f)
        f:EnableMouse(true)
        f:SetScript("OnEnter", function(self)
            if self.tip then EllesmereUI.ShowWidgetTooltip(self, self.tip) end
        end)
        f:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
    end
    local folio = CreateFrame("Frame", nil, cell)
    folio:SetSize(FOLIO_ICON, FOLIO_ICON)
    folio:SetPoint("LEFT", cell, "LEFT", 0, 0)
    folio.icon = folio:CreateTexture(nil, "ARTWORK")
    folio.icon:SetAllPoints()
    folio.icon:SetAtlas("midnight-landingbutton-up")
    Hover(folio)
    local emptyFS = cell:CreateFontString(nil, "OVERLAY")
    emptyFS:SetFont(fontPath, 12, outline)
    emptyFS:SetTextColor(0.5, 0.5, 0.5, 1)
    emptyFS:SetPoint("LEFT", folio, "RIGHT", 10, 0)
    local chips = {}
    local function Chip(i)
        if chips[i] then return chips[i] end
        local chip = CreateFrame("Frame", nil, cell)
        chip:SetSize(CHIP_ICON, CHIP_ICON)
        chip:SetPoint("LEFT", folio, "RIGHT", 10 + (i - 1) * (CHIP_ICON + CHIP_GAP), 0)
        chip.border = chip:CreateTexture(nil, "BACKGROUND")
        chip.border:SetPoint("TOPLEFT", -1, 1)
        chip.border:SetPoint("BOTTOMRIGHT", 1, -1)
        chip.icon = chip:CreateTexture(nil, "ARTWORK")
        chip.icon:SetAllPoints()
        chip.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        Hover(chip)
        chips[i] = chip
        return chip
    end
    local function Paint()
        local unlocked = LM.FolioUnlocked()
        local saved = lo.id ~= nil and LM.Saved.Get(lo.id) or lo
        local list = unlocked and ns.Folio.Describe(saved.runes) or {}
        folio.icon:SetDesaturated(not unlocked)
        folio.icon:SetAlpha(unlocked and 1 or 0.4)
        folio.tip = EllesmereUI.L("Omnium Folio") .. "\n"
            .. Grey(unlocked and EllesmereUI.L("Runes saved with this loadout.")
                             or EllesmereUI.L("Omnium Folio not unlocked"))
        emptyFS:SetText((unlocked and #list == 0) and EllesmereUI.L("No runes saved") or "")
        -- The last chip names the runes that don't fit.
        local shown = math.min(#list, CHIP_MAX)
        for i = 1, math.max(shown, #chips) do
            local r = list[i]
            if r and i <= shown then
                local chip = Chip(i)
                chip.icon:SetTexture(r.icon)
                local tip = r.name
                if r.differs then
                    chip.border:SetColorTexture(1, 0.3, 0.3, 1)
                    tip = tip .. "\n" .. Red(EllesmereUI.Lf("Now: %s", r.currentName or "?"))
                else
                    chip.border:SetColorTexture(0, 0, 0, 0.6)
                end
                if i == shown and #list > shown then
                    for j = shown + 1, #list do tip = tip .. "\n" .. list[j].name end
                end
                chip.tip = tip
                chip:Show()
            elseif chips[i] then
                chips[i]:Hide()
            end
        end
    end
    Paint()
    EllesmereUI.RegisterWidgetRefresh(Paint)
    return cell
end

-------------------------------------------------------------------------------
--  LOADOUTS (retail). The saved loadouts under a header per spec, with
--  gear-only ones last. A loadout whose talents or set are gone reads as
--  missing and can't be switched to.
-------------------------------------------------------------------------------
local LoadoutsHeader -- forward, defined below
do
    local ROW_H, SPEC_H, HEAD_H, SIDE_PAD, INDENT, COL_GAP = 40, 30, 24, 20, 20, 14
    local MENU_W, SWITCH_W, GEAR_W, TALENT_W = 26, 70, 150, 160
    -- Measured from the row's right edge.
    local GEAR_X = SIDE_PAD + MENU_W + 8 + SWITCH_W + COL_GAP + GEAR_W
    local RUNES_X = GEAR_X + COL_GAP + RUNES_W
    local TALENT_X = RUNES_X + COL_GAP + TALENT_W
    local ANY = "any"
    local specFolded = {} -- by spec ID or ANY

    -- Rebuilds the page once, next frame. Off the page its cached copy
    -- goes stale instead.
    local queued
    function LM._Redraw()
        if queued then return end
        queued = true
        C_Timer.After(0, function()
            queued = nil
            if EllesmereUI:GetActiveModule() == ADDON_NAME and EllesmereUI:GetActivePage() == PAGE_NAME then
                Refresh(true)
            else
                EllesmereUI:InvalidatePageCache()
            end
        end)
    end
    LM._Edited = function(...)
        engineEdited(...)
        LM._Redraw()
    end

    -- Read once per frame, so a rename in the game shows at the next
    -- repaint.
    local names, namesAt = {}, nil
    local function TalentName(lo)
        if not lo.configID then return nil end
        local now = GetTime()
        if namesAt ~= now then
            namesAt = now
            wipe(names)
            for _, spec in ipairs(LM.GetSpecList()) do
                for _, t in ipairs(LM.ListTalentLoadoutsForSpec(spec.id)) do names[t.configID] = t.name end
            end
        end
        return names[lo.configID] or lo.talentName or tostring(lo.configID)
    end

    local function Missing(lo)
        return (lo.configID and LM.SavedTalentMissing(lo.configID)) and true or false,
            (lo.gear and LM.SavedGearMissing(lo.gear)) and true or false
    end

    local function MissingTip(lo)
        local talents, gear = Missing(lo)
        if talents and gear then return EllesmereUI.L("Its talent loadout and gear set no longer exist.") end
        if talents then return EllesmereUI.Lf("Talent loadout %s no longer exists.", TalentName(lo)) end
        if gear then return EllesmereUI.Lf("Gear set %s no longer exists.", lo.gear) end
    end

    -- Returns the places that fall back to their Default, then the
    -- Default rows, which fall back to nothing.
    local function PlaceNames(id)
        local out, defaults = {}, {}
        local places = EllesmereUI.CharData("places", false)
        if type(places) == "table" then
            for act, placeID in pairs(places) do
                local isDefault = act == "raid" or (type(act) == "string" and act:sub(1, 4) == "def:")
                if placeID == id then
                    local list = isDefault and defaults or out
                    list[#list + 1] = LM.ActivityLabel(act)
                end
            end
        end
        table.sort(out)
        table.sort(defaults)
        return out, defaults
    end

    local function ConfirmDelete(lo)
        local places, defaults = PlaceNames(lo.id)
        local msg = EllesmereUI.Lf("Delete loadout %s?", lo.name)
        if #places > 0 and #places <= 6 then
            msg = msg .. "\n\n" .. EllesmereUI.Lf("These places fall back to Default: %s.", table.concat(places, ", "))
        elseif #places > 6 then
            msg = msg .. "\n\n" .. EllesmereUI.Lf("%d places fall back to Default.", #places)
        end
        if #defaults > 0 then
            msg = msg .. "\n\n" .. EllesmereUI.Lf("%s will pick nothing.", table.concat(defaults, ", "))
        end
        EllesmereUI:ShowConfirmPopup({
            title = "Delete Loadout", message = msg,
            confirmText = "Delete", cancelText = "Cancel",
            undoOwnStep = true,
            onConfirm = function()
                UndoStep("Delete Loadout", true, function() LM.Saved.Delete(lo.id) end)
            end,
        })
    end

    local function Rename(lo)
        EllesmereUI:ShowInputPopup({
            title = "Rename Loadout",
            placeholder = lo.name,
            initialText = lo.name,
            confirmText = "Rename",
            cancelText = "Cancel",
            onConfirm = function(text)
                UndoStep("Rename Loadout", true, function() LM.Saved.Rename(lo.id, text) end)
            end,
        })
    end

    local function OpenMenu(anchor, lo)
        EllesmereUI.ShowPickMenu(anchor, {
            title = lo.name,
            fontPath = EllesmereUI.EXPRESSWAY,
            items = {
                { key = "edit", label = EllesmereUI.L("Edit") },
                { key = "update", label = EllesmereUI.L("Update from what I have on"), disabled = InCombatLockdown() },
                { key = "rename", label = EllesmereUI.L("Rename") },
                { key = "delete", label = EllesmereUI.L("Delete") },
            },
            onPick = function(key)
                local now = LM.Saved.Get(lo.id)
                if not now then return end
                if key == "edit" then
                    if ns.ShowLoadoutDialog then ns.ShowLoadoutDialog(now.id) end
                elseif key == "update" then
                    if LM.UpdateLoadout then LM.UpdateLoadout(now.id) end
                elseif key == "rename" then
                    Rename(now)
                elseif key == "delete" then
                    ConfirmDelete(now)
                end
            end,
        })
    end

    local function Switch(lo)
        local step = LM.SwitchToLoadout(lo.id)
        if step == "spec" then
            LM.Say(EllesmereUI.Lf("Changing specialization, then loading %s.", lo.name), "info")
        elseif step == "combat" then
            LM.Say(EllesmereUI.L("Cannot switch in combat."), "warning")
        elseif step == "failed" then
            LM.Say(EllesmereUI.L("Could not switch to that loadout."), "warning")
        end
        Refresh()
    end

    local function Text(row, size, x, w, r, g, b, a)
        local fs = CardText(row, size, r, g, b, a)
        fs:SetPoint("LEFT", row, "RIGHT", -x, 0)
        if w then fs:SetWidth(w) end
        return fs
    end

    LoadoutsHeader = function(hdr)
        local btn = EllesmereUI.BuildInlineButton(hdr, "+ Add Loadout", function()
            if not ns.ShowLoadoutDialog then return end
            -- Unfolds the new loadout's group so it shows.
            ns.ShowLoadoutDialog(nil, function(id)
                local lo = LM.Saved.Get(id)
                if lo then specFolded[lo.specID or ANY] = nil end
            end)
        end, { width = 120, height = 26, chain = false,
               tip = "A new loadout: talents, runes and a gear set." })
        if not btn then return end
        btn:ClearAllPoints()
        PP.Point(btn, "RIGHT", hdr, "RIGHT", -44, 0)
        tourAnchors.add = btn
        return btn
    end

    local function Row(parent, lo, y, shade, gearIcons, first)
        local id = lo.id
        local row = CardRow(parent, y, ROW_H, shade)
        local menuBtn
        menuBtn = EllesmereUI.BuildInlineButton(row, "...", function() OpenMenu(menuBtn, LM.Saved.Get(id) or lo) end,
            { width = MENU_W, tip = "Edit, Update from what I have on, Rename or Delete." })
        local switchBtn = EllesmereUI.BuildInlineButton(row, "Switch", function()
            local now = LM.Saved.Get(id)
            if now then Switch(now) end
        end, { width = SWITCH_W,
               tip = "Load this loadout's talents, runes and gear (changes specialization first if needed).",
               disabled = function()
                   local now = LM.Saved.Get(id)
                   if not now then return true end
                   local talents, gear = Missing(now)
                   -- An active loadout can still be
                   -- switched to, since that puts its
                   -- gear and runes on.
                   return talents or gear or InCombatLockdown() or (not now.configID and not now.gear)
               end,
               disabledTooltip = function()
                   local now = LM.Saved.Get(id)
                   if not now then return nil end
                   local missing = MissingTip(now)
                   if missing then return missing end
                   if InCombatLockdown() then return "Cannot switch in combat." end
                   return "It has no talents or gear set."
               end,
               rawTooltip = true })

        local nameFS = Text(row, 14, 0, nil, 1, 1, 1, 1)
        nameFS:ClearAllPoints()
        nameFS:SetPoint("LEFT", row, "LEFT", SIDE_PAD + INDENT, 0)
        nameFS:SetPoint("RIGHT", row, "RIGHT", -(TALENT_X + 10), 0)
        local talentFS = Text(row, 13, TALENT_X, TALENT_W, 0.85, 0.85, 0.85, 1)
        BuildRunesCell(row, lo, RUNES_X)

        local gearCell = CreateFrame("Frame", nil, row)
        gearCell:SetSize(GEAR_W, ROW_H)
        gearCell:SetPoint("LEFT", row, "RIGHT", -GEAR_X, 0)
        local gearIcon = gearCell:CreateTexture(nil, "ARTWORK")
        gearIcon:SetSize(20, 20)
        gearIcon:SetPoint("LEFT", gearCell, "LEFT", 0, 0)
        gearIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local gearFS = Text(gearCell, 13, 0, GEAR_W - 26, 0.85, 0.85, 0.85, 1)

        -- Runs on every repaint, because a load or a rename in the
        -- game changes what the row says.
        local function Paint()
            local now = LM.Saved.Get(id)
            if not now then return end
            local talentsGone, gearGone = Missing(now)
            nameFS:SetText(tostring(now.name)
                .. (LM.LoadoutActive(id) and ("  " .. Grey("(" .. EllesmereUI.L("active") .. ")")) or ""))
            local missingTag = " (" .. EllesmereUI.L("missing") .. ")"
            if not now.configID then
                talentFS:SetText(Grey(EllesmereUI.L("None")))
            elseif talentsGone then
                talentFS:SetText(Red(TalentName(now) .. missingTag))
            else
                talentFS:SetText(TalentName(now))
            end
            local showIcon = now.gear ~= nil and not gearGone
            gearIcon:SetShown(showIcon)
            gearFS:ClearAllPoints()
            if showIcon then
                gearIcon:SetTexture(gearIcons[now.gear] or 134400)
                gearFS:SetPoint("LEFT", gearIcon, "RIGHT", 6, 0)
            else
                gearFS:SetPoint("LEFT", gearCell, "LEFT", 0, 0)
            end
            if not now.gear then
                gearFS:SetText(Grey(EllesmereUI.L("None")))
            else
                gearFS:SetText(gearGone and Red(now.gear .. missingTag) or now.gear)
            end
        end
        Paint()
        EllesmereUI.RegisterWidgetRefresh(Paint)

        -- Text that got cut shows whole on hover.
        row:SetScript("OnEnter", function()
            if nameFS:IsTruncated() or talentFS:IsTruncated() or gearFS:IsTruncated() then
                EllesmereUI.ShowWidgetTooltip(row, nameFS:GetText() .. "\n" .. talentFS:GetText() .. "\n" .. gearFS:GetText())
            end
        end)
        row:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

        if first then
            tourAnchors.gearColumn = gearCell
            tourAnchors.switch = switchBtn
            tourAnchors.menu = menuBtn
        end
    end

    -- A header that folds the rows under it. Returns whether the group
    -- is open.
    function ns.FoldHeader(row, folded, key, text, icon)
        local open = not folded[key]
        local btn = CreateFrame("Button", nil, row)
        btn:SetAllPoints(row)
        local fill = btn:CreateTexture(nil, "BACKGROUND")
        fill:SetAllPoints()
        local bar = btn:CreateTexture(nil, "ARTWORK")
        bar:SetWidth(3)
        PP.Point(bar, "TOPLEFT", btn, "TOPLEFT", 0, 0)
        PP.Point(bar, "BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
        local ac = EllesmereUI.ELLESMERE_GREEN
        bar:SetColorTexture(ac.r, ac.g, ac.b, 0.9)
        EllesmereUI.RegAccent({ type = "solid", obj = bar, a = 0.9 })
        local arrow = btn:CreateTexture(nil, "ARTWORK")
        arrow:SetTexture(EllesmereUI.ICONS_PATH .. "eui-arrow.png")
        arrow:SetSize(18, 18)
        arrow:SetPoint("LEFT", btn, "LEFT", SIDE_PAD - 4, 0)
        arrow:SetRotation(open and 0 or math.pi / 2)
        local x = SIDE_PAD + 18
        if icon then
            local tex = btn:CreateTexture(nil, "ARTWORK")
            tex:SetSize(18, 18)
            tex:SetPoint("LEFT", btn, "LEFT", x, 0)
            tex:SetTexture(icon)
            tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            x = x + 26
        end
        local fs = Text(btn, 15, 0, nil, 1, 1, 1, 0.95)
        fs:ClearAllPoints()
        fs:SetPoint("LEFT", btn, "LEFT", x, 0)
        fs:SetText(text)
        local function Hover(on)
            fill:SetColorTexture(1, 1, 1, on and 0.11 or 0.07)
            arrow:SetVertexColor(1, 1, 1, on and 1 or 0.7)
            fs:SetTextColor(1, 1, 1, on and 1 or 0.95)
        end
        Hover(false)
        btn:SetScript("OnEnter", function() Hover(true) end)
        btn:SetScript("OnLeave", function() Hover(false) end)
        btn:SetScript("OnClick", function()
            folded[key] = open and true or nil
            Refresh(true)
        end)
        return open
    end

    -- Returns whether the group is open.
    local function SpecHeader(parent, key, count, y)
        local row = CardRow(parent, y, SPEC_H, false)
        local name = key == ANY and EllesmereUI.L("Any spec") or tostring(LM.SpecName(key) or key)
        return ns.FoldHeader(row, specFolded, key,
            name .. "  " .. Grey(count == 1 and EllesmereUI.L("1 loadout") or EllesmereUI.Lf("%d loadouts", count)),
            key ~= ANY and SpecIcon(key) or nil)
    end

    -- Groups saved loadouts by spec in SL.List's order. Also returns
    -- each gear set's icon by name.
    function ns.LoadoutGroups(list)
        local groups, byKey = {}, {}
        for _, lo in ipairs(list) do
            local key = lo.specID or ANY
            local g = byKey[key]
            if not g then
                g = { key = key, rows = {} }
                byKey[key] = g
                groups[#groups + 1] = g
            end
            g.rows[#g.rows + 1] = lo
        end
        local setIcons = {}
        for _, set in ipairs(LM.ListEquipmentSets()) do setIcons[set.name] = set.icon end
        return groups, setIcons
    end

    function ns._BuildLoadoutList(parent, y)
        if FOREVER or EllesmereUI._prebuilding then return y end
        local list = LM.Saved.List() or {}
        if #list == 0 then
            local row = CardRow(parent, y, ROW_H, false)
            local fs = Text(row, 13, 0, nil, 0.5, 0.5, 0.5, 1)
            fs:ClearAllPoints()
            fs:SetPoint("CENTER")
            fs:SetText(EllesmereUI.L("No loadouts yet. Press + Add Loadout to make one."))
            return y - ROW_H
        end

        local head = CardRow(parent, y, HEAD_H, false)
        local function Caption(text, x)
            local fs = Text(head, 11, x, nil, 0.5, 0.5, 0.5, 1)
            fs:SetText(EllesmereUI.L(text))
            return fs
        end
        local loadoutCap = Caption("Loadout", 0)
        loadoutCap:ClearAllPoints()
        loadoutCap:SetPoint("LEFT", head, "LEFT", SIDE_PAD + INDENT, 0)
        Caption("Talents", TALENT_X)
        Caption("Runes", RUNES_X)
        Caption("Gear Set", GEAR_X)
        y = y - HEAD_H

        local groups, gearIcons = ns.LoadoutGroups(list)
        local first = true
        for _, g in ipairs(groups) do
            local open = SpecHeader(parent, g.key, #g.rows, y)
            y = y - SPEC_H - 4 -- keeps folded headers apart
            for i, lo in ipairs(open and g.rows or {}) do
                Row(parent, lo, y, i % 2 == 0, gearIcons, first)
                first = false
                y = y - ROW_H
            end
        end
        return y
    end
end

-------------------------------------------------------------------------------
--  The tab. The checklist comes first, then GENERAL with the Enable switch
--  in its header. The other sections only show while the manager is on or
--  the tour runs.
-------------------------------------------------------------------------------
-- Why the Add button refused, shown on it.
local REFUSALS = {
    nospec     = "Choose a specialization first.",
    nochar     = "Your character's data is not ready yet. Try again in a moment.",
    ridinggear = "Riding needs a gear set.",
}

local ENABLE_TIP = "Swaps gear and talents as you change content."

function Sections.Open(key)
    if Sections.open[key] == nil or Sections.open[key] then return end
    Sections.open[key] = true
    if EllesmereUI:GetActiveModule() == ADDON_NAME and EllesmereUI:GetActivePage() == PAGE_NAME then
        Refresh(true)
    else
        -- The cached page would come back with it folded.
        EllesmereUI:InvalidatePageCache()
    end
end

local function TourRunning()
    local tour = ns.LoadoutTour
    return (tour and tour.Running and tour.Running()) and true or false
end

-- Shown while GENERAL is folded.
local function GeneralSummary()
    if NotEnabled() then return EllesmereUI.L("Off") end
    local mode = LM.GetSwapMode()
    local text = (mode == "gear" and EllesmereUI.L("Gear only")) or (mode == "talent" and EllesmereUI.L("Talents only"))
        or (mode == "both" and EllesmereUI.L("Gear and talents")) or EllesmereUI.L("Ask first")
    text = EllesmereUI.Lf("Auto-Swap: %s", text)
    if not FOREVER and DB().gearFollowsTalents then
        text = text .. "  \194\183  " .. EllesmereUI.L("Gear follows talents")
    end
    return text
end

-- forIndex builds the rows off the page for the search index, so the tour
-- keeps the page's own controls.
local function BuildGeneralRows(parent, y, forIndex)
    local W = EllesmereUI.Widgets
    local _
    local swapRow, h = W:DualRow(parent, y,
        -- What swaps on its own: a view over gearEnabled, talentEnabled and
        -- askBeforeSwap (LM.GetSwapMode / LM.SetSwapMode).
        { type = "dropdown", text = "Auto-Swap",
          values = {
              ask    = "Ask Before Swap",
              gear   = "Auto-Swap Gear",
              talent = "Auto-Swap Talents",
              both   = "Auto-Swap Both",
          },
          order = { "ask", "gear", "talent", "both" },
          getValue = function() return LM.GetSwapMode() end,
          setValue = function(v) LM.SetSwapMode(v) Refresh() end,
          disabled = NotEnabled, disabledTooltip = "Loadout Manager" },
        { type = "dropdown", text = "Chat Messages",
          tooltip = "What the Loadout Manager prints in chat. Warnings shows only problems, such as a missing gear set.",
          values = { all = "All", warnings = "Warnings Only", off = "Off" },
          order = { "all", "warnings", "off" },
          getValue = function() return LM.GetChatLevel() end,
          setValue = function(v) LM.SetChatLevel(v) end,
          disabled = NotEnabled, disabledTooltip = "Loadout Manager" }
    ); y = y - h

    EllesmereUI.BuildInlineCog(swapRow._leftRegion, {
        title = "Auto-Swap",
        rows = {
            { type = "toggle", label = "Queue In Combat",
              get = function() return DB().queueInCombat and true or false end,
              set = function(v) LM.SetQueueInCombat(v) end },
            { type = "toggle", label = "Re-Swap On Spec Change",
              tooltip = "Swap again on a spec change in an instance.",
              get = function() return DB().specSwap and true or false end,
              set = function(v) DB().specSwap = v and true or false end },
        },
        disabled = NotEnabled, disabledTooltip = "Loadout Manager",
    })

    local warning = { type = "toggle", text = "Talent-Change Warning",
        tooltip = "Show DON'T MOVE while talents change.",
        getValue = function() return DB().specWarning and true or false end,
        setValue = function(v) LM.SetSpecWarning(v) end,
        disabled = NotEnabled, disabledTooltip = "Loadout Manager" }
    if FOREVER then
        _, h = W:DualRow(parent, y, warning, EllesmereUI.BlankRowCfg()); y = y - h
        return y
    end
    local gearRow, runesRow
    gearRow, h = W:DualRow(parent, y, warning,
        { type = "toggle", text = "Gear Follows Talents",
          tooltip = "Equip a talent loadout's linked gear set when it becomes active.",
          getValue = function() return DB().gearFollowsTalents and true or false end,
          setValue = function(v) LM.SetGearFollowsTalents(v) Refresh() end,
          disabled = NotEnabled, disabledTooltip = "Loadout Manager" }
    ); y = y - h
    runesRow, h = W:DualRow(parent, y,
        { type = "toggle", text = "Runes Follow Talents",
          tooltip = "Put a talent loadout's saved Omnium Folio runes back when it becomes active, and save rune changes you make to it.",
          getValue = function() return DB().runesFollowTalents and true or false end,
          setValue = function(v) LM.SetRunesFollowTalents(v) end,
          disabled = NotEnabled, disabledTooltip = "Loadout Manager" },
        { type = "toggle", text = "Save Loadout Button",
          tooltip = "Show a button on the talent screen that saves what you have on as a loadout, or updates it.",
          getValue = function() return DB().saveButton and true or false end,
          setValue = function(v) LM.SetSaveButton(v) end,
          disabled = NotEnabled, disabledTooltip = "Loadout Manager" }
    ); y = y - h
    if not forIndex then
        tourAnchors.gearFollows, tourAnchors.runesFollow = gearRow._rightRegion, runesRow._leftRegion
    end
    return y
end

-- A folded section builds no rows, so the search index gets GENERAL's from
-- here. A live build does this once a session.
local function IndexGeneral(parent, y)
    local W = EllesmereUI.Widgets
    local _, h = W:SectionHeader(parent, "GENERAL", y); y = y - h
    _, h = W:DualRow(parent, y,
        { type = "toggle", text = "Enable Loadout Manager", tooltip = ENABLE_TIP,
          getValue = function() return DB().enabled end,
          setValue = function(v) LM.SetEnabled(v) Refresh(true) end },
        EllesmereUI.BlankRowCfg()); y = y - h
    return BuildGeneralRows(parent, y, true)
end

-- The other sections come and go with this, so it rebuilds the page.
local function EnableSwitch(hdr)
    local toggle, _, snap = EllesmereUI.BuildToggleControl(hdr, hdr:GetFrameLevel() + 2,
        function() return DB().enabled and true or false end,
        function(v) LM.SetEnabled(v) Refresh(true) end)
    PP.Point(toggle, "RIGHT", hdr, "RIGHT", -44, 0)
    toggle:HookScript("OnEnter", function(self) EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L(ENABLE_TIP)) end)
    toggle:HookScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
    local label = EllesmereUI.MakeFont(hdr, 13, nil, 1, 1, 1, 0.9)
    PP.Point(label, "RIGHT", toggle, "LEFT", -10, 0)
    label:SetText(EllesmereUI.L("Enable Loadout Manager"))
    EllesmereUI.RegisterWidgetRefresh(snap)
    tourAnchors.enable = toggle
    return toggle
end

-- Lets a search jump land on this section and counts its rows to it.
local function MarkSection(hdr, name)
    hdr._isSectionHeader, hdr._sectionName = true, name
    local loc = EllesmereUI.L(name)
    hdr._sectionNameLoc = (loc ~= name) and loc or nil
end

-- body(parent, y) builds the content and returns y. Returns y and the card's
-- tile.
local function SectionCard(parent, y, W, key, name, desc, body, headerDD)
    local tile = { key = key, display = name, desc = desc }
    tile.buildContent = function(p, cy)
        MarkSection(tile._hdr, name)
        p._currentSection = tile._hdr
        EllesmereUI._rowCounters[p] = 0
        return body(p, cy)
    end
    y = EllesmereUI.BuildModuleCard(parent, y, W, tile, {
        enabled = true, expanded = Sections.open, descW = 440, noSearch = true,
        glyph = Noop, headerDD = headerDD })
    MarkSection(tile._hdr, name)
    -- The tour points here when a step's control isn't on the page.
    tourAnchors["section:" .. key] = tile._hdr
    parent._currentSection = nil
    local _, title = tile._descFS:GetPoint(1)
    if title and title.ClearAllPoints then
        title:ClearAllPoints()
        PP.Point(title, "TOPLEFT", tile._hdr, "TOPLEFT", 20, -12)
    end
    return y, tile
end

local function LoadoutsBody(parent, y)
    if ns._BuildLoadoutList then return ns._BuildLoadoutList(parent, y) end
    return y
end
local function ActivitiesBody(parent, y)
    if ns._BuildLoadoutCategory then return ns._BuildLoadoutCategory(parent, y) end
    return y
end

-------------------------------------------------------------------------------
--  A search result or a patch note's link can point into a folded section.
--  We open it first, so its rows exist when the jump looks for them.
-------------------------------------------------------------------------------
do
    local SECTION_KEYS = { GENERAL = "general", LOADOUTS = "loadouts", ACTIVITIES = "activities" }
    local origNav = EllesmereUI.NavigateToElementSettings
    function EllesmereUI:NavigateToElementSettings(moduleName, pageName, sectionName, preSelectFn, highlightText)
        -- The original refuses in combat, so we leave the page alone
        -- then too.
        if not InCombatLockdown() and moduleName == ADDON_NAME and pageName == PAGE_NAME
           and type(sectionName) == "string" then
            local key
            for name, k in pairs(SECTION_KEYS) do
                if sectionName == name or sectionName == EllesmereUI.L(name) then key = k end
            end
            local changed = false
            local function Open(k)
                if not Sections.open[k] then Sections.open[k], changed = true, true end
            end
            if key then
                Open(key)
            else
                Open("loadouts")
                Open("activities")
            end
            if changed then EllesmereUI:InvalidatePageCache() end
        end
        return origNav(self, moduleName, pageName, sectionName, preSelectFn, highlightText)
    end
end

function ns._BuildLoadoutPage(_, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h

    parent._showRowDivider = true
    EllesmereUI:ClearContentHeader()
    -- The tour points into sections that are gone while the manager is
    -- off, so they stay while it runs.
    local showAll = DB().enabled or TourRunning()

    -- The search index needs every section open. WoW Forever's add row
    -- and cards stay out of it.
    if EllesmereUI._prebuilding then
        if ns._BuildLoadoutChecklist then y = ns._BuildLoadoutChecklist(parent, y) end
        y = IndexGeneral(parent, y)
        if showAll and not FOREVER then
            _, h = W:SectionHeader(parent, "LOADOUTS", y); y = y - h
            y = LoadoutsBody(parent, y)
            _, h = W:SectionHeader(parent, "ACTIVITIES", y); y = y - h
            y = ActivitiesBody(parent, y)
        end
        parent:SetHeight(math.abs(y - yOffset))
        return math.abs(y)
    end

    ns._loadoutPageRoot = parent
    WatchPage(parent)
    wipe(tourAnchors)
    if ns._BuildLoadoutChecklist then y = ns._BuildLoadoutChecklist(parent, y) end

    if not Sections.indexed and EllesmereUI._QueueIndexBuild then
        Sections.indexed = true
        EllesmereUI._QueueIndexBuild(IndexGeneral, y)
    end

    local general
    y, general = SectionCard(parent, y, W, "general", "GENERAL", GeneralSummary(), BuildGeneralRows, EnableSwitch)
    -- The summary follows its settings without a rebuild.
    EllesmereUI.RegisterWidgetRefresh(function() general._descFS:SetText(GeneralSummary()) end)

    if not showAll then
        _, h = W:Spacer(parent, y, 20); y = y - h
        parent:SetHeight(math.abs(y - yOffset))
        return math.abs(y)
    end

    if FOREVER then
        local ROW_H, SIDE_PAD = 50, 20
        local current = LM.BucketKey()
        local _, playerClass = UnitClass("player")

        ---------------------------------------------------------------------------
        --  The add row, in the Talent Reminders tab's layout
        ---------------------------------------------------------------------------
        local CONTENT_PAD = 45
        local DD_H, DD_GAP = 38, 12
        y = y - 30
        local addRow = CreateFrame("Frame", nil, parent)
        tourAnchors.addRow = addRow
        local rowW = parent:GetWidth() - CONTENT_PAD * 2
        PP.Size(addRow, rowW, DD_H + 12)
        PP.Point(addRow, "TOPLEFT", parent, "TOPLEFT", CONTENT_PAD, y)
        -- Narrower when the row can't hold three.
        local DD_W = math.min(260, math.floor((rowW - DD_GAP * 2) / 3))
        local startX = math.floor((rowW - (DD_W * 3 + DD_GAP * 2)) / 2)
        local level = addRow:GetFrameLevel() + 2

        local actDD = BuildActivityChecklist(addRow, DD_W, level, {
            get = function(key) return pend.acts[key] == true end,
            set = function(key, on) pend.acts[key] = on or nil end,
            -- Only Add saves these picks, so they are no undo
            -- step.
            undo = false,
            -- Dimmed when another loadout holds it where this
            -- one would land. Adding moves it.
            dim = function(key) return LM.HolderOf(key, pend.talentKey) ~= nil end,
            dimTooltip = function(key)
                local lo = LM.HolderOf(key, pend.talentKey)
                if not lo then return nil end
                return EllesmereUI.Lf("Used by %s. Adding moves it to the new loadout.", LoadoutName(lo))
            end,
        })
        PP.Size(actDD, DD_W, DD_H)
        PP.Point(actDD, "TOPLEFT", addRow, "TOPLEFT", startX, 0)
        actDD._ttText = "Each activity holds one loadout per spec."

        local gearValues, gearOrder, gearUpdate, gearAttach = LivePicker(
            DIM .. EllesmereUI.L("No Gear Set") .. "|r", GearEntries,
            { icon = ns.MenuIcons(gearIcons) })
        local talentValues, talentOrder, talentUpdate, talentAttach = LivePicker(
            DIM .. EllesmereUI.L("No Talent Loadout") .. "|r", TalentEntries)
        EllesmereUI.RegisterWidgetRefresh(gearUpdate)
        EllesmereUI.RegisterWidgetRefresh(talentUpdate)
        -- A set or loadout that was renamed, deleted or belongs to
        -- another spec reads as no pick.
        local function GearPick()
            if pend.gear ~= nil and gearValues[pend.gear] ~= nil then return pend.gear end
        end
        local function TalentPickKey()
            if pend.talentKey ~= nil and talentValues[pend.talentKey] ~= nil then return pend.talentKey end
        end

        local gearDD = EllesmereUI.BuildDropdownControl(addRow, DD_W, level, gearValues, gearOrder,
            function() return GearPick() or NONE end,
            function(v) pend.gear = (v ~= NONE) and v or nil end)
        PP.Size(gearDD, DD_W, DD_H)
        PP.Point(gearDD, "TOPLEFT", addRow, "TOPLEFT", startX + DD_W + DD_GAP, 0)
        gearDD._ttText = "The Equipment Manager set this loadout equips."
        gearDD._undoView = true -- a draft pick is no undo step
        gearAttach(gearDD)

        local talentDD = EllesmereUI.BuildDropdownControl(addRow, DD_W, level, talentValues, talentOrder,
            function() return TalentPickKey() or NONE end,
            function(v) pend.talentKey = (v ~= NONE) and v or nil end)
        PP.Size(talentDD, DD_W, DD_H)
        PP.Point(talentDD, "TOPLEFT", addRow, "TOPLEFT", startX + (DD_W + DD_GAP) * 2, 0)
        talentDD._ttText = "The spec (Primary or Secondary) this loadout switches to."
        talentDD._undoView = true
        talentAttach(talentDD)
        -- The lists refill before this runs, so a pick that is gone
        -- reads as none.
        EllesmereUI.RegisterWidgetRefresh(function()
            gearDD._refreshLabel()
            talentDD._refreshLabel()
        end)

        y = y - (DD_H + 12)
        _, h = W:Spacer(parent, y, 10); y = y - h

        local addFrame = CreateFrame("Frame", nil, parent)
        PP.Size(addFrame, parent:GetWidth() or 400, 38)
        PP.Point(addFrame, "TOPLEFT", parent, "TOPLEFT", 0, y)
        local eg = EllesmereUI.ELLESMERE_GREEN
        -- MakeActionButton's look on a pooled button.
        local addBtn = CreateFrame("Button", nil, addFrame)
        addBtn:SetFrameLevel(addFrame:GetFrameLevel() + 2)
        PP.Size(addBtn, 160, 38)
        PP.Point(addBtn, "CENTER", addFrame, "CENTER", 0, 0)
        EllesmereUI.MakeStyledButton(addBtn, EllesmereUI.L("Add Loadout"), 15, {
            0.077, 0.068, 0.058, 0.92,  0.077, 0.068, 0.058, 0.92,
            eg.r, eg.g, eg.b, 0.9,  eg.r, eg.g, eg.b, 1,
            eg.r, eg.g, eg.b, 0.9,  eg.r, eg.g, eg.b, 1,
        }, function()
            local talent
            local key = TalentPickKey()
            if key then
                for _, loadout in ipairs(LM.ListTalentLoadouts()) do
                    if tostring(loadout.configID) == key then talent = LM.StoreTalentLoadout(loadout) break end
                end
            end
            local acts = {}
            for k in pairs(pend.acts) do acts[k] = true end
            local ok, why, bucket
            UndoStep("Add Loadout", true, function()
                ok, why, bucket = LM.AddLoadout(GearPick(), talent, acts)
            end)
            if not ok then
                if why == "noacts" then
                    CardPulse(actDD)
                elseif why == "empty" then
                    CardPulse(gearDD)
                    CardPulse(talentDD)
                else
                    if why == "ridinggear" then CardPulse(gearDD) end
                    EllesmereUI.ShowWidgetTooltip(addBtn, EllesmereUI.L(REFUSALS[why] or "Could not add the loadout."))
                end
                return
            end
            wipe(pend.acts)
            pend.gear, pend.talentKey = nil, nil
            if bucket ~= nil then cardOpen[bucket] = true end
            Refresh(true)
        end)
        local onLeave = addBtn:GetScript("OnLeave")
        addBtn:SetScript("OnLeave", function(self) onLeave(self) EllesmereUI.HideWidgetTooltip() end)
        y = y - 38

        ---------------------------------------------------------------------------
        --  One card per spec group, and one for what both groups
        --  share
        ---------------------------------------------------------------------------
        _, h = W:Spacer(parent, y, 15); y = y - h
        tourAnchors.cards, h = W:SectionHeader(parent, "LOADOUTS", y); y = y - h

        local function BuildLoadoutRow(bucket, index, lo, cy, shade)
            local row = CardRow(parent, cy, ROW_H, shade)
            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(26, 26)
            icon:SetPoint("LEFT", row, "LEFT", SIDE_PAD, 0)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            icon:SetTexture((lo.gear and gearIcons[lo.gear]) or 134400)

            local del = EllesmereUI.BuildInlineButton(row, "Delete", function()
                UndoStep("Delete Loadout", true, function() LM.DeleteLoadout(bucket, index) end)
                Refresh(true)
            end, { width = 70, tip = "Delete this loadout." })

            local nameFS = CardText(row, 14, 1, 1, 1, 1)
            nameFS:SetPoint("BOTTOMLEFT", row, "LEFT", SIDE_PAD + 26 + 10, 1)
            nameFS:SetPoint("RIGHT", del, "LEFT", -12, 0)
            nameFS:SetText(LoadoutName(lo))

            local actFS = CardText(row, 12, 0.6, 0.6, 0.6, 1)
            actFS:SetPoint("TOPLEFT", row, "LEFT", SIDE_PAD + 26 + 10, -3)
            actFS:SetPoint("RIGHT", del, "LEFT", -12, 0)
            actFS:SetText(ActivitiesText(type(lo.acts) == "table" and lo.acts or {}))

            -- Text that got cut shows whole on hover.
            row:SetScript("OnEnter", function()
                if actFS:IsTruncated() or nameFS:IsTruncated() then
                    EllesmereUI.ShowWidgetTooltip(row, nameFS:GetText() .. "\n" .. actFS:GetText())
                end
            end)
            row:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            return ROW_H
        end

        local buckets = LM.Buckets()
        local ordered, taken = {}, {}
        local function Take(key)
            local list = key ~= nil and buckets[key]
            if type(list) == "table" and #list > 0 and not taken[key] then
                taken[key] = true
                ordered[#ordered + 1] = key
            end
        end
        -- Primary stays above Secondary, whichever is active.
        for _, spec in ipairs(LM.GetSpecList()) do Take(spec.id) end
        for key in pairs(buckets) do Take(key) end

        if #ordered == 0 then
            local row = CardRow(parent, y, ROW_H, false)
            local emptyFS = CardText(row, 13, 0.5, 0.5, 0.5, 1)
            emptyFS:SetPoint("CENTER")
            emptyFS:SetText(EllesmereUI.L("No loadouts yet"))
            y = y - ROW_H
        end

        -- Only your spec group's card starts open, or the shared one
        -- if yours is empty.
        local openKey = current
        if not taken[current] and taken[0] then openKey = 0 end
        if openKey ~= nil and cardOpen[openKey] == nil then cardOpen[openKey] = true end

        for _, key in ipairs(ordered) do
            local list = buckets[key]
            -- A spec group's card carries its name; the shared card the class.
            local display = key ~= 0 and LM.SpecName(key)
                or LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[playerClass] or tostring(playerClass)
            local tile = { key = key, display = display,
                desc = EllesmereUI.L("Loadouts") .. ": " .. #list,
                buildContent = function(_, cy)
                    for i, lo in ipairs(list) do
                        cy = cy - BuildLoadoutRow(key, i, lo, cy, i % 2 == 0)
                    end
                    return cy
                end }
            y = EllesmereUI.BuildModuleCard(parent, y, W, tile, {
                enabled = true, expanded = cardOpen, descW = 440, noSearch = true,
                glyph = function(hdr) CardGlyph(hdr, nil, playerClass) end,
                deleteTip = "Delete all of this card's loadouts.",
                onDelete = function()
                    EllesmereUI:ShowConfirmPopup({
                        title = "Delete Loadouts",
                        message = EllesmereUI.Lf("Delete all %1$d loadouts for %2$s?", #list, display),
                        confirmText = "Delete",
                        cancelText = "Cancel",
                        undoOwnStep = true,
                        onConfirm = function()
                            UndoStep("Delete Loadouts", true, function() LM.ClearBucket(key) end)
                            cardOpen[key] = nil
                            Refresh(true)
                        end,
                    })
                end })
            CardClassTitle(tile, playerClass)
        end
    else
        y = SectionCard(parent, y, W, "loadouts", "LOADOUTS",
            EllesmereUI.L("Your saved talents, runes and gear sets."), LoadoutsBody, LoadoutsHeader)
        y = SectionCard(parent, y, W, "activities", "ACTIVITIES",
            EllesmereUI.L("The loadout each dungeon, raid and PvP activity uses."), ActivitiesBody)
    end

    _, h = W:Spacer(parent, y, 20); y = y - h
    parent:SetHeight(math.abs(y - yOffset))
    return math.abs(y)
end
