if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_AuraBuffReminders_LoadoutPages_Options.lua  --  The Loadout Manager's
--  ACTIVITIES section (retail)
--
--  Shows one category at a time, with its Default row first and then a row
--  per place. Each row picks a saved loadout or falls back to the Default.
-------------------------------------------------------------------------------
local ADDON_NAME = "EllesmereUIAuraBuffReminders"
local ns = EllesmereUI._ModuleNS[ADDON_NAME]
local LM = ns and ns.Loadouts
if not LM or EllesmereUI.IS_FOREVER == true then return end

local CreateFrame = EllesmereUI._Pool.CreateFrame
local PP = EllesmereUI.PanelPP
local DIM = EllesmereUI.COLOR_CODES.DIM

-- A loadout's own key is "lo:<id>".
local DEFAULT, NONE, NEW = "__default__", "__none__", "__new__"
local ANY = "any" -- the group of gear-only loadouts

-- Both keep for the session.
local pageFilter = "all"
local pageCategory = "dungeons"
local CATEGORIES = { "dungeons", "raids", "pvp", "other" }
-- Keyed by instance ID, and a missing one is open. Kept for the session.
local raidFolded = {}
local Rules = ns.LoadoutRules

local function Refresh(force) EllesmereUI:RefreshPage(force and true or nil) end

local ROW_H, HEAD_H, SUB_H, CTRL_H, SIDE_PAD, INDENT = 40, 22, 34, 46, 20, 40
local GROUP_GAP = 10 -- above each raid
local PICK_W, SHOW_W, SEG_W, SEG_H = 300, 180, 110, 26

local Text, SpecIcon = ns.CardText, ns.SpecIcon

-------------------------------------------------------------------------------
--  The loadouts the pickers offer, read once per frame
-------------------------------------------------------------------------------
local choices, choicesAt
local function Choices()
    local now = GetTime()
    if choices and choicesAt == now then return choices end
    choicesAt = now
    local groups, setIcons = ns.LoadoutGroups(LM.Saved.List() or {})
    choices = { groups = groups, setIcons = setIcons }
    return choices
end

-- A gear-only loadout uses its set's icon.
local function LoadoutIcon(lo, c)
    if not lo then return nil end
    return SpecIcon(lo.specID) or (lo.gear and c.setIcons[lo.gear]) or nil
end

-------------------------------------------------------------------------------
--  One place's row. opts.isDefault marks a category's Default row, indent a
--  raid's boss, shade every other row, and first the row the tour points
--  at. Returns y below the row.
--
--  Places without a Default, in Other and the older raids, offer None
--  instead.
-------------------------------------------------------------------------------
local function PlaceRow(parent, y, act, label, opts)
    opts = opts or {}
    local SL = LM.Saved
    local c = Choices()
    local isDefault = opts.isDefault and true or false
    local defKey = not isDefault and LM.DefaultKeyOf(act) or nil
    local row = ns.CardRow(parent, y, ROW_H, opts.shade)
    local eg = EllesmereUI.ELLESMERE_GREEN

    if isDefault then
        local bar = row:CreateTexture(nil, "ARTWORK")
        bar:SetColorTexture(eg.r, eg.g, eg.b, 0.9)
        bar:SetWidth(3)
        PP.Point(bar, "TOPLEFT", row, "TOPLEFT", 0, 0)
        PP.Point(bar, "BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    end

    local x = SIDE_PAD + (opts.indent and INDENT or 0)
    local nameFS = Text(row, opts.indent and 13 or 14, 1, 1, 1, 1)
    if isDefault then nameFS:SetTextColor(eg.r, eg.g, eg.b, 1) end
    nameFS:SetPoint("LEFT", row, "LEFT", x, 0)
    nameFS:SetText(label)
    local maxW = row:GetWidth() - x - SIDE_PAD - PICK_W - 16
    if maxW > 0 and nameFS:GetStringWidth() > maxW then nameFS:SetWidth(maxW) end
    -- Picks that other specs keep here from the old per-spec loadouts.
    local others = SL.OtherPicks(act)
    if #others > 0 then
        local parts = {}
        for i, p in ipairs(others) do
            parts[i] = (p.specID and LM.SpecName(p.specID) .. ": " or "") .. tostring(p.lo.name)
        end
        nameFS:SetPoint("LEFT", row, "LEFT", x, 7)
        local otherFS = Text(row, 11, 0.5, 0.5, 0.5, 1)
        otherFS:SetPoint("LEFT", row, "LEFT", x, -9)
        otherFS:SetText(table.concat(parts, ", "))
        if maxW > 0 and otherFS:GetStringWidth() > maxW then
            otherFS:SetWidth(maxW)
            otherFS:SetWordWrap(false)
        end
    end

    local function DefaultName()
        local d = SL.Get(SL.PlaceFor(defKey))
        return d and d.name or EllesmereUI.L("None")
    end
    local values, order, icons = { _noLoc = true }, {}, {}
    if defKey then
        values[DEFAULT] = EllesmereUI.Lf("Default (%s)", DefaultName())
        order[1] = DEFAULT
    else
        values[NONE] = EllesmereUI.L("None")
        order[1] = NONE
    end
    local divider = 0
    for _, g in ipairs(c.groups) do
        if pageFilter == "all" or g.key == ANY or g.key == pageFilter then
            divider = divider + 1
            order[#order + 1] = "---" .. divider
            for _, lo in ipairs(g.rows) do
                local key = "lo:" .. lo.id
                values[key] = tostring(lo.name)
                icons[key] = LoadoutIcon(lo, c)
                order[#order + 1] = key
            end
        end
    end
    order[#order + 1] = "---new"
    values[NEW] = { text = EllesmereUI.L("+ New loadout..."), action = function()
        if not ns.ShowLoadoutDialog then return end
        ns.ShowLoadoutDialog(nil, function(id)
            if id then LM.Saved.SetPlace(act, id) end
        end)
    end }
    order[#order + 1] = NEW
    values._menuOpts = { icon = ns.MenuIcons(icons) }

    local function Cur()
        local id = SL.PlaceFor(act)
        if id then return "lo:" .. id end
        return defKey and DEFAULT or NONE
    end
    -- A pick clears the specs' own picks here, and the dropdown's undo would
    -- only bring back the one it shows. A step of our own brings back all.
    local function SetPick(id)
        LM._UndoStep("Loadout", true, function() SL.SetPlace(act, id) end)
    end
    -- Every write through SL builds the page again.
    local dd, ddLbl = EllesmereUI.BuildDropdownControl(row, PICK_W, row:GetFrameLevel() + 2, values, order,
        Cur, function(v)
            if v == DEFAULT or v == NONE then
                SetPick(nil)
            else
                local id = tonumber(tostring(v):match("^lo:(%d+)$"))
                -- Picking the same one again must not clear
                -- the other specs' picks.
                if id and id ~= SL.PlaceFor(act) then SetPick(id) end
            end
        end)
    PP.Size(dd, PICK_W, 28)
    PP.Point(dd, "RIGHT", row, "RIGHT", -SIDE_PAD, 0)
    dd._ttText = isDefault and "The loadout for every place here without its own pick."
        or "The loadout that loads here. Default uses the Default row's."
    if #others > 0 then
        dd._ttText = "Your spec's loadout here. The specs in grey keep their own until you pick one here: it then counts for every spec."
    end
    local ddIcon = dd:CreateTexture(nil, "OVERLAY")
    ddIcon:SetSize(16, 16)
    ddIcon:SetPoint("LEFT", dd, "LEFT", 10, 0)
    ddIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local function Paint()
        local own = SL.Get(SL.PlaceFor(act))
        local icon = own and LoadoutIcon(own, Choices())
        ddIcon:SetShown(icon ~= nil)
        if icon then ddIcon:SetTexture(icon) end
        ddLbl:SetPoint("LEFT", dd, "LEFT", icon and 32 or 12, 0)
        if own then
            ddLbl:SetText(tostring(own.name))
        elseif defKey then
            ddLbl:SetText(DIM .. EllesmereUI.Lf("Default: %s", DefaultName()) .. "|r")
        else
            ddLbl:SetText(DIM .. EllesmereUI.L("None") .. "|r")
        end
    end
    Paint()
    EllesmereUI.RegisterWidgetRefresh(Paint)

    if opts.first and ns.LoadoutTourAnchors then ns.LoadoutTourAnchors.table = row end
    return y - ROW_H
end

-------------------------------------------------------------------------------
--  Counts for the category buttons. The Default rows don't count.
-------------------------------------------------------------------------------
local function CategoryActs(category)
    local acts = {}
    if category == "dungeons" then
        for _, d in ipairs(LM.SeasonDungeons()) do acts[#acts + 1] = "d:" .. d.id end
    elseif category == "raids" then
        for _, raid in ipairs(LM.SeasonRaids()) do
            for _, b in ipairs(LM.RaidBosses(raid.id)) do acts[#acts + 1] = LM.BossAct(raid.id, b.encounterID) end
        end
        acts[#acts + 1] = "raidold"
    elseif category == "pvp" then
        for _, m in ipairs(LM.PvpMaps("arena")) do acts[#acts + 1] = "a:" .. m.id end
        for _, m in ipairs(LM.PvpMaps("pvp")) do acts[#acts + 1] = "b:" .. m.id end
    else
        acts[1], acts[2], acts[3] = "tw", "delve", "world"
    end
    return acts
end

local function BuildControls(parent, y)
    local row = CreateFrame("Frame", nil, parent)
    PP.Size(row, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, CTRL_H)
    PP.Point(row, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y)

    local values, order, icons = { _noLoc = true, all = EllesmereUI.L("All specs") }, { "all" }, {}
    for _, s in ipairs(LM.GetSpecList()) do
        values[s.id] = tostring(LM.SpecName(s.id) or s.name)
        icons[s.id] = SpecIcon(s.id)
        order[#order + 1] = s.id
    end
    if not values[pageFilter] then pageFilter = "all" end
    values._menuOpts = { icon = ns.MenuIcons(icons) }

    local showFS = Text(row, 13, 1, 1, 1, 0.9)
    showFS:SetPoint("LEFT", row, "LEFT", SIDE_PAD, 0)
    showFS:SetText(EllesmereUI.L("Show"))
    local showDD = EllesmereUI.BuildDropdownControl(row, SHOW_W, row:GetFrameLevel() + 2, values, order,
        function() return pageFilter end,
        function(v)
            if v == pageFilter then return end
            pageFilter = v
            Refresh(true)
        end)
    PP.Size(showDD, SHOW_W, 28)
    PP.Point(showDD, "LEFT", showFS, "RIGHT", 10, 0)
    showDD._ttText = "Lists one spec's loadouts in the pickers (gear-only loadouts always show)."
    showDD._undoView = true -- a view switch, not a setting
    if ns.LoadoutTourAnchors then ns.LoadoutTourAnchors.filter = showDD end

    local names = {
        dungeons = EllesmereUI.L("Dungeons"), raids = EllesmereUI.L("Raids"),
        pvp = EllesmereUI.L("PvP"), other = EllesmereUI.L("Other"),
    }
    local labels = {}
    for _, key in ipairs(CATEGORIES) do
        local n = LM.Saved.PlaceCount(CategoryActs(key)) or 0
        labels[key] = n > 0 and (names[key] .. "  " .. DIM .. n .. "|r") or names[key]
    end
    local seg = EllesmereUI.BuildSegmentedControl({
        parent = row, keys = CATEGORIES, labels = labels,
        width = SEG_W * #CATEGORIES, square = true, height = SEG_H, undo = false,
        getChecked = function(key) return pageCategory == key end,
        onToggle = function(key)
            if pageCategory == key then return end
            pageCategory = key
            Refresh(true)
        end,
    })
    seg:SetPoint("LEFT", showDD, "RIGHT", 24, 0)
    return y - CTRL_H
end

-------------------------------------------------------------------------------
--  The ACTIVITIES section's body. The search index skips it, because these
--  rows are the player's picks and not settings.
-------------------------------------------------------------------------------
function ns._BuildLoadoutCategory(parent, y)
    if EllesmereUI._prebuilding then return y end
    local W = EllesmereUI.Widgets
    local CardRow = ns.CardRow
    local _, h

    y = BuildControls(parent, y)
    local category = pageCategory

    local shade, first = false, true
    local function Section(title)
        _, h = W:SectionHeader(parent, title, y); y = y - h
        local head = CardRow(parent, y, HEAD_H, false)
        local placeFS = Text(head, 11, 0.5, 0.5, 0.5, 1)
        placeFS:SetPoint("LEFT", head, "LEFT", SIDE_PAD, 0)
        placeFS:SetText(EllesmereUI.L("Activity"))
        local pickFS = Text(head, 11, 0.5, 0.5, 0.5, 1)
        pickFS:SetPoint("LEFT", head, "RIGHT", -(SIDE_PAD + PICK_W), 0)
        pickFS:SetText(EllesmereUI.L("Loadout"))
        y = y - HEAD_H
        shade = false
    end

    local function RaidHeader(raid)
        y = y - GROUP_GAP
        local row = CardRow(parent, y, SUB_H, false)
        local open = ns.FoldHeader(row, raidFolded, raid.id, raid.name)
        y = y - SUB_H
        shade = false
        return open
    end

    local function Note(text)
        shade = not shade
        local row = CardRow(parent, y, SUB_H, shade)
        local fs = Text(row, 12, 0.5, 0.5, 0.5, 1)
        fs:SetPoint("LEFT", row, "LEFT", SIDE_PAD + INDENT, 0)
        fs:SetText(text)
        y = y - SUB_H
    end

    local function Row(label, act, isDefault, indent)
        shade = not shade
        y = PlaceRow(parent, y, act, label,
            { isDefault = isDefault, indent = indent, shade = shade, first = first })
        first = false
    end

    local function Label(act) return EllesmereUI.L(LM.ActivityLabel(act)) end

    if category == "dungeons" then
        Section("MYTHIC+ DUNGEONS")
        Row(EllesmereUI.L("Default"), "def:d", true)
        for _, d in ipairs(LM.SeasonDungeons()) do Row(d.name, "d:" .. d.id) end
    elseif category == "raids" then
        Section("RAIDS")
        Row(EllesmereUI.L("Default") .. " " .. DIM .. "(" .. Label("raid") .. ")|r", "raid", true)
        local raids, counts, bossesOf = LM.SeasonRaids(), {}, {}
        for _, raid in ipairs(raids) do
            bossesOf[raid.id] = LM.RaidBosses(raid.id)
            counts[raid.id] = #bossesOf[raid.id]
        end
        for _, raid in ipairs(Rules.MainRaidFirst(raids, counts)) do
            local bosses = bossesOf[raid.id]
            local open = RaidHeader(raid)
            if open then
                if #bosses == 0 then Note(EllesmereUI.L("The bosses have not loaded yet.")) end
                for _, b in ipairs(bosses) do Row(b.name, LM.BossAct(raid.id, b.encounterID), false, true) end
            end
        end
        Section("OTHER RAIDS")
        Row(Label("raidold"), "raidold")
    elseif category == "pvp" then
        Section("ARENAS")
        Row(EllesmereUI.L("Default"), "def:a", true)
        for _, m in ipairs(LM.PvpMaps("arena")) do Row(m.name, "a:" .. m.id) end
        Section("BATTLEGROUNDS")
        Row(EllesmereUI.L("Default"), "def:b", true)
        for _, m in ipairs(LM.PvpMaps("pvp")) do Row(m.name, "b:" .. m.id) end
    else
        Section("OTHER")
        Row(Label("tw"), "tw")
        Row(Label("delve"), "delve")
        Row(Label("world"), "world")
    end

    if category ~= "other" then
        local holder = CreateFrame("Frame", nil, parent)
        PP.Size(holder, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, 30)
        PP.Point(holder, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y)
        local hint = Text(holder, 12, 0.5, 0.5, 0.5, 1)
        hint:SetPoint("LEFT", holder, "LEFT", SIDE_PAD, 0)
        hint:SetText(EllesmereUI.L("Grey picks come from Default."))
        y = y - 30
    end

    _, h = W:Spacer(parent, y, 20); y = y - h
    return y
end
