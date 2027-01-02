if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
------------------------------------------------------------------------------- -- eui-style: allow comment-budget (file header below the client gate)
--  EUI_AuraBuffReminders_TalentsWindow.lua  --  Talent Builds panel
--  A panel docked to the left of the Talents window, toggled by a button
--  beside its search box: this spec's builds grouped by the activities the
--  Loadout Manager's loadouts give them, with a search, a tag filter, Apply
--  and View, and New / Save / Import. Built on the talent tab's first show,
--  as children of Blizzard's loadout dropdown so they hide with it
--  (inspecting); events only while the panel is on screen.
-------------------------------------------------------------------------------
local _, ns = ...
local TB = ns.TalentBuilds
if not TB then return end -- WoW Forever

local E = EllesmereUI
local EMPTY = {}
local W, PAD, ROW_H, HEAD_H, BTN_H, TOP = 280, 10, 24, 26, 26, 34
local LIST_W = W - PAD * 2 - 8 -- room for the scroll bar

local btn, btnText, current, warn, panel, searchRow, search, tagBtn, tagArrow, content, empty, scrollTo
local previewed, warnedLoadout, queued -- the build last previewed; the once-a-session popup shown; a re-read due
local rows, heads = {}, {}
local builds, acts, active, groupsOf, tags = EMPTY, EMPTY, {}, {}, {}
local query, tagFilter, ac = "", nil, ""
local GROUPS -- the group names, read once the locale is active
local Refresh

local function DB() return ns.Loadouts.DB() end

-- Part of the Loadout Manager: shown while it is on and the panel is too.
local function Enabled()
    local db = DB()
    return db.enabled and db.talentsSelector == true
end

local function Sync()
    local on = Enabled()
    local open = on and DB().talentsPanelOpen ~= false
    btn:SetShown(on)
    panel:SetShown(open)
    btnText:SetText(open and EllesmereUI.L("Hide EUI Panel") or EllesmereUI.L("Show EUI Panel"))
end

-- An activity key's group (GROUPS order); 6, Unassigned, is a build with none.
local function GroupOf(key)
    if type(key) ~= "string" then return 5 end
    if key:find("^d:") then return 1 end
    if key:find("^raid") then return 2 end
    if key:find("^e:") then return 3 end
    if key:find("^[ab]:") then return 4 end
    return 5
end

-- The applied build's name under the loadout dropdown (not a preview), in the accent colour.
local function Name(build)
    current:SetTextColor(E.GetAccentColor())
    current:SetText(build and build.name or "")
end

local function IsSlot(configID)
    local info = configID and C_Traits.GetConfigInfo(configID)
    return info and info.name == TB.SLOT_NAME
end

-- Beside Blizzard's Apply while talents are unapplied and its dropdown shows
-- one of your own loadouts, though they are a preview or EllesmereUI is the
-- loadout in use (the dropdown keeps its pick until a reload): that Apply
-- would save them into the loadout the dropdown shows. On EllesmereUI, a
-- preview of another build would save into the build that loadout holds.
local function Warn()
    local activeID = C_ClassTalents.GetActiveConfigID()
    local staged = activeID and C_Traits.ConfigHasStagedChanges(activeID)
    if not staged then previewed = nil end
    local sel = staged and PlayerSpellsFrame.TalentsFrame.LoadSystem:GetSelectionID()
    local info = sel and C_Traits.GetConfigInfo(sel)
    local other
    if info and info.name ~= TB.SLOT_NAME then
        other = (previewed or IsSlot(C_ClassTalents.GetLastSelectedSavedConfigID(TB.CurrentSpecID()))) and info.name
    elseif info and previewed then
        local held = TB.Held(TB.CurrentSpecID())
        other = held and held ~= previewed and held.name
    end
    if other then
        warn.text:SetText(EllesmereUI.Lf("Apply saves into %s", other))
        warn:SetWidth(warn.text:GetStringWidth() + 20)
    end
    warn:SetShown(other and true or false)
end

-- After a talent or build change: the open panel re-reads (and names the
-- build); a closed one leaves the name to read here.
local function Changed()
    queued = false
    Warn()
    if panel:IsVisible() then return Refresh() end
    local activeID = C_ClassTalents.GetActiveConfigID()
    local found
    if not (activeID and C_Traits.ConfigHasStagedChanges(activeID)) then
        for _, b in ipairs(TB.BuildsFor(TB.CurrentSpecID())) do
            if TB.Holds(b) then found = b; break end
        end
    end
    Name(found)
end

-- Talent events come in bursts: one re-read on the next frame.
local function Queue()
    if queued then return end
    queued = true
    C_Timer.After(0, function() if queued then Changed() end end)
end

-- Clicks refuse in combat, as the engine does.
local function Guard(fn)
    return function()
        if InCombatLockdown() then return TB.Print(ERR_NOT_IN_COMBAT) end
        fn()
    end
end

-- The viewer lives in the options addon: loaded on the next frame, outside the click's script budget.
local function WithViewer(fn)
    C_Timer.After(0, function()
        if E.EnsureOptionsLoaded() and E.ShowTalentBuildPopup then fn() end
    end)
end

local function Button(parent, text, w, h, onClick, tip)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    E.MakeStyledButton(b, text, h > 20 and 12 or 11, E.WB_COLOURS, onClick)
    if tip then
        b:HookScript("OnEnter", function(self) E.ShowWidgetTooltip(self, tip) end)
        b:HookScript("OnLeave", function() E.HideWidgetTooltip() end)
    end
    return b
end

local function RowEnter(r)
    r.hl:Show()
    local labels = {}
    for key in pairs(acts[r.build.id] or EMPTY) do labels[#labels + 1] = ns.Loadouts.ActivityLabel(key) end
    table.sort(labels)
    E.ShowWidgetTooltip(r, #labels > 0
        and (EllesmereUI.L("Loadouts use it for:") .. "\n" .. table.concat(labels, "\n"))
        or EllesmereUI.L("No loadout uses this build."))
end

local function RowLeave(r)
    r.hl:Hide()
    E.HideWidgetTooltip()
end

-- Shows a build on the Talents window as unapplied picks: Blizzard's Apply or
-- Undo decides. Asks first only when the unapplied picks are your own.
local function Preview(b)
    local function Show()
        -- Before the rollback below: it would drop an apply's staged picks.
        if TB.Busy() then return TB.Tell(false, EllesmereUI.L("A build is already being applied.")) end
        -- A patch changed its tree: rebuilt from its picks (your own unapplied picks are given up by now).
        if TB.Outdated(b.str) then TB.Rollback() end
        local ok, err, left
        if TB.Heal(b) then
            ok, err, left = TB.Stage(b.str, true)
        else
            err = EllesmereUI.Lf("%s was made before a patch changed this talent tree. Import it again.", b.name)
        end
        previewed = ok and b or nil
        if not ok then TB.Tell(false, err) end
        if ok and left > 0 then
            TB.Print(EllesmereUI.Lf("Previewing %1$s, except %2$d talents this character does not have the points for yet.", b.name, left))
        end
        Changed() -- staging fires no TRAIT_CONFIG_UPDATED
    end
    -- An apply's staged picks would read as your own: refuse, don't ask.
    if TB.Busy() then return Show() end
    local active = C_ClassTalents.GetActiveConfigID()
    local own =active and C_Traits.ConfigHasStagedChanges(active) and not (previewed and TB.Matches(previewed.str))
    -- Blizzard's Apply saves a preview into the loadout its dropdown shows (read only, never set).
    local sel = PlayerSpellsFrame.TalentsFrame.LoadSystem:GetSelectionID()
    local info = sel and C_Traits.GetConfigInfo(sel)
    local other = info and info.name ~= TB.SLOT_NAME and not warnedLoadout and info.name
    if not own and not other then return Show() end
    if other then warnedLoadout = true end
    local lines = {}
    if own then lines[#lines + 1] = EllesmereUI.L("Your unapplied talent changes will be lost.") end
    if other then
        lines[#lines + 1] = EllesmereUI.Lf("Blizzard's Apply button would save this preview into your loadout %s. This panel's Apply puts it in the EllesmereUI loadout instead.", other)
    end
    lines[#lines + 1] = EllesmereUI.Lf("Preview %s?", b.name)
    E:ShowConfirmPopup({
        title = "Talent Builds",
        message = table.concat(lines, "\n\n"),
        confirmText = "Preview",
        onConfirm = Show,
    })
end

-- One pooled build row: its name and tags, Apply and Preview at the right.
local function Row(i)
    local r = CreateFrame("Frame", nil, content)
    r:SetSize(LIST_W, ROW_H)
    r:EnableMouse(true)
    r.hl = E.SolidTex(r, "BACKGROUND", 1, 1, 1, 0.04)
    r.hl:SetAllPoints()
    r.hl:Hide()
    local view = Button(r, EllesmereUI.L("Preview"), 56, 20, Guard(function() Preview(r.build) end))
    view:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    local apply = Button(r, EllesmereUI.L("Apply"), 50, 20, Guard(function() TB.Apply(r.build) end))
    apply:SetPoint("RIGHT", view, "LEFT", -4, 0)
    r.text = E.MakeFont(r, 12, nil, 1, 1, 1, 0.9)
    r.text:SetJustifyH("LEFT")
    r.text:SetWordWrap(false)
    r.text:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.text:SetPoint("RIGHT", apply, "LEFT", -6, 0)
    r:SetScript("OnEnter", RowEnter)
    r:SetScript("OnLeave", RowLeave)
    rows[i] = r
    return r
end

local function Shown(b)
    local hit, tagged = query == "" or b.name:lower():find(query, 1, true), not tagFilter
    for _, t in ipairs(b.tags or EMPTY) do
        if t == tagFilter then tagged = true end
        if not hit and t:lower():find(query, 1, true) then hit = true end
    end
    return hit and tagged
end

local function Layout()
    local y, nr, nh = 0, 0, 0
    for g, label in ipairs(GROUPS) do
        local first = true
        for _, b in ipairs(builds) do
            if groupsOf[b][g] and Shown(b) then
                if first then
                    first, nh = false, nh + 1
                    local h = heads[nh]
                    if not h then
                        local c = E.TEXT_SECTION
                        h = E.MakeFont(content, 11, nil, c.r, c.g, c.b, c.a)
                        heads[nh] = h
                    end
                    h:SetText(label)
                    h:SetPoint("BOTTOMLEFT", content, "TOPLEFT", 4, -y - HEAD_H + 6)
                    h:Show()
                    y = y + HEAD_H
                end
                nr = nr + 1
                local r = rows[nr] or Row(nr)
                r.build = b
                local text = active[b] and (ac .. b.name .. "|r  " .. active[b]) or b.name
                if b.tags and #b.tags > 0 then text = text .. "  |cff808080" .. table.concat(b.tags, ", ") .. "|r" end
                r.text:SetText(text)
                r:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
                r:Show()
                y = y + ROW_H
            end
        end
    end
    for i = nr + 1, #rows do rows[i]:Hide() end
    for i = nh + 1, #heads do heads[i]:Hide() end
    empty:SetText(#builds == 0 and EllesmereUI.L("No talent builds yet") or EllesmereUI.L("No matches"))
    empty:SetShown(nr == 0)
    content:SetHeight(math.max(y, 1))
    if tagFilter then tagArrow:SetVertexColor(E.GetAccentColor()) else tagArrow:SetVertexColor(1, 1, 1, 1) end
end

local function Filter()
    Layout()
    scrollTo(0)
end

-- Re-reads the builds, the active one, their activities and tags.
Refresh = function()
    builds = TB.BuildsFor(TB.CurrentSpecID())
    acts = ns.Loadouts.BuildActivities()
    ac = E.HexColor(E.GetAccentColor())
    wipe(active)
    wipe(groupsOf)
    wipe(tags)
    local seen = {}
    -- Matches counts unapplied picks: a build shown that way is a preview, not active.
    local activeID = C_ClassTalents.GetActiveConfigID()
    local staged = activeID and C_Traits.ConfigHasStagedChanges(activeID)
    local mark = staged and ("|cff808080" .. EllesmereUI.L("Preview") .. "|r")
        or (E.COLOR_CODES.BRAND .. EllesmereUI.L("Active") .. "|r")
    local found
    for _, b in ipairs(builds) do
        active[b] = TB.Holds(b) and mark
        if active[b] and not staged and not found then found = b end
        local gs = {}
        for key in pairs(acts[b.id] or EMPTY) do gs[GroupOf(key)] = true end
        if not next(gs) then gs[6] = true end
        groupsOf[b] = gs
        for _, t in ipairs(b.tags or EMPTY) do
            if not seen[t] then seen[t] = true; tags[#tags + 1] = t end
        end
    end
    Name(found)
    if tagFilter and not seen[tagFilter] then tagFilter = nil end
    tagBtn:SetShown(#tags > 0)
    searchRow:SetPoint("TOPRIGHT", panel, "TOPRIGHT", #tags > 0 and -(PAD + BTN_H + 6) or -PAD, -TOP)
    Layout()
end

-- A dark box with the dropdown look (the search field, the tag button).
local function Box(f)
    local bg = E.SolidTex(f, "BACKGROUND", E.DD_BG_R, E.DD_BG_G, E.DD_BG_B, E.DD_BG_A)
    bg:SetAllPoints()
    E.MakeRoundedBorder(f, 1, 1, 1, E.DD_BRD_A, bg)
end

local function Create(tf)
    GROUPS = { EllesmereUI.L("Dungeons"), EllesmereUI.L("Raids"), EllesmereUI.L("Raid Bosses"),
        EllesmereUI.L("PvP"), EllesmereUI.L("Other"), EllesmereUI.L("Unassigned") }
    local ar, ag, ab = E.GetAccentColor()

    -- The toggle: past the search box and short of the Apply button, at default and skinned layouts.
    btn = CreateFrame("Button", nil, tf.LoadSystem)
    btn:SetHeight(BTN_H)
    btn:SetPoint("LEFT", tf.SearchBox, "RIGHT", 14, 0)
    btn:Hide()
    btnText = select(3, E.MakeStyledButton(btn, "", 13, {
        E.DD_BG_R, E.DD_BG_G, E.DD_BG_B, E.DD_BG_A, E.DD_BG_R, E.DD_BG_G, E.DD_BG_B, E.DD_BG_HA,
        1, 1, 1, E.DD_BRD_A, 1, 1, 1, E.DD_BRD_HA,
        ar, ag, ab, 0.9, ar, ag, ab, 1,
    }, function()
        DB().talentsPanelOpen = not panel:IsShown()
        Sync()
    end))
    -- Wide enough for either label, so the name beside it never shifts.
    btnText:SetText(EllesmereUI.L("Show EUI Panel"))
    local textW = btnText:GetStringWidth()
    btnText:SetText(EllesmereUI.L("Hide EUI Panel"))
    btn:SetWidth(math.max(textW, btnText:GetStringWidth()) + 20)
    btn:HookScript("OnEnter", function(self)
        E.ShowWidgetTooltip(self, EllesmereUI.L("Show or hide the EllesmereUI Talent Builds panel."))
    end)
    btn:HookScript("OnLeave", function() E.HideWidgetTooltip() end)
    current = E.MakeFont(btn, 13, nil, ar, ag, ab, 1)
    -- Under the loadout dropdown (26 units of bar below it), level with its
    -- text (Blizzard's 8-unit inset) and no wider than it.
    current:SetPoint("TOPLEFT", tf.LoadSystem, "BOTTOMLEFT", 8, -5)
    current:SetWidth(tf.LoadSystem:GetWidth() - 8)
    current:SetJustifyH("LEFT")
    current:SetWordWrap(false)
    -- Talent events only while the button is on screen; they keep the name and the panel current.
    btn:HookScript("OnShow", function(self)
        self:RegisterEvent("TRAIT_CONFIG_UPDATED")
        self:RegisterUnitEvent("PLAYER_SPECIALIZATION_CHANGED", "player")
        -- A shown panel re-reads in its own OnShow, in this same show.
        if panel:IsShown() then Warn() else Changed() end
    end)
    btn:HookScript("OnHide", btn.UnregisterAllEvents)
    btn:SetScript("OnEvent", function(_, event, configID)
        -- Only the live tree's updates change what is shown.
        if event == "TRAIT_CONFIG_UPDATED" and not issecretvalue(configID)
            and configID ~= C_ClassTalents.GetActiveConfigID() then return end
        Queue()
    end)
    -- Blizzard refreshes its Apply button on every change to unapplied talents,
    -- Undo included (which fires no TRAIT_CONFIG_UPDATED), but also on every
    -- player aura and combat change: re-read only when unapplied talents come or go.
    local hadChanges
    hooksecurefunc(tf, "UpdateConfigButtonsState", function(self)
        local has = self:HasAnyConfigChanges()
        if has == hadChanges then return end
        hadChanges = has
        if btn:IsVisible() then Queue() end
    end)

    -- Right of Blizzard's Reset/Undo button (anchored to it, never moving it).
    warn = CreateFrame("Frame", nil, btn)
    warn:SetHeight(BTN_H)
    warn:SetPoint("LEFT", tf.ResetButton, "RIGHT", 10, 0)
    warn:Hide()
    warn:EnableMouse(true) -- for its tooltip
    local icon = warn:CreateTexture(nil, "ARTWORK")
    icon:SetTexture([[Interface\DialogFrame\UI-Dialog-Icon-AlertNew]]) -- Blizzard's alert triangle
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT")
    warn.text = E.MakeFont(warn, 12, nil, 1, 0.64, 0.56, 1)
    warn.text:SetPoint("LEFT", icon, "RIGHT", 4, 0)
    warn:SetScript("OnEnter", function(self)
        E.ShowWidgetTooltip(self, EllesmereUI.L("Blizzard's Apply button saves a preview into the loadout its dropdown shows. Apply the build from this panel to put it in the EllesmereUI loadout instead."))
    end)
    warn:SetScript("OnLeave", function() E.HideWidgetTooltip() end)

    -- The raid preview's overlay look, docked to the window's left edge and
    -- ending above its bottom bar. With no room on the left (the window scales to
    -- leave 100 units a side), the clamp slides it over the class tree, clear of
    -- the bar's loadout dropdown, search box and this toggle.
    panel = CreateFrame("Frame", nil, tf.LoadSystem)
    panel:Hide()
    panel:SetWidth(W)
    local bar = tf.BottomBar and tf.BottomBar:GetHeight() or 0
    panel:SetPoint("TOPRIGHT", tf, "TOPLEFT", -8, 0)
    panel:SetPoint("BOTTOMRIGHT", tf, "BOTTOMLEFT", -8, bar)
    panel:SetClampedToScreen(true)
    panel:SetFrameLevel(tf:GetFrameLevel() + 2000) -- above the tree it may overlap
    panel:EnableMouse(true)
    -- The Talents window's own EUI skin when it has one (the mail alts panel's
    -- layers: the shell art under a black wash, or the one Modern colour, and a
    -- top band), else the overlay look.
    local skin = E._ModuleNS and E._ModuleNS.EllesmereUIBlizzardSkin
    local WS = skin and skin.WSkin
    local style = WS and WS.GetStyle("playerspells")
    local skinned = style == "eui" or style == "modern"
    local band
    if skinned then
        -- Level with the window's own top, so the two title bands line up.
        panel:SetPoint("TOPRIGHT", PlayerSpellsFrame, "TOPLEFT", -8, 0)
        local art = panel:CreateTexture(nil, "BACKGROUND", nil, -8)
        art:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png")
        art:SetAllPoints()
        local shade = E.SolidTex(panel, "BACKGROUND", 0, 0, 0, 0.62)
        shade:SetDrawLayer("BACKGROUND", -7)
        shade:SetAllPoints()
        local flat = panel:CreateTexture(nil, "BACKGROUND", nil, -6)
        flat:SetAllPoints()
        band = E.SolidTex(panel, "BACKGROUND", 0, 0, 0, 0.5)
        band:SetDrawLayer("BACKGROUND", -5)
        band:SetPoint("TOPLEFT")
        band:SetPoint("TOPRIGHT")
        band:SetHeight(25)
        WS.AddBorder(panel)
        local function Paint()
            local modern = WS.GetStyle("playerspells") == "modern"
            art:SetAlpha(modern and 0 or 1)
            shade:SetAlpha(modern and 0 or 1)
            if modern then flat:SetColorTexture(WS.GetModernBG()) else flat:SetColorTexture(0, 0, 0, 0) end
        end
        Paint()
        WS.OnStylesChanged(Paint)
    else
        E.SolidTex(panel, "BACKGROUND", 0, 0, 0, 0.9):SetAllPoints()
        E.MakeBorder(panel, 1, 1, 1, 0.1)
    end
    local title = E.MakeFont(panel, 13, nil, 1, 1, 1, 0.9)
    if skinned then
        -- As the skin dresses the window's title: its font, Blizzard's gold, centred on the band.
        title:SetPoint("CENTER", band, "CENTER")
        WS.Font(title, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b)
        title:SetText("EUI " .. EllesmereUI.L("Talent Builds"))
    else
        title:SetPoint("TOP", panel, "TOP", 0, -10)
        title:SetText(E.HexColor(ar, ag, ab) .. "EUI|r " .. EllesmereUI.L("Talent Builds"))
    end
    -- The title band's cog, as on the Mail alts panel: the Loadout Manager's options.
    local cog = CreateFrame("Button", nil, panel)
    cog:SetSize(14, 14)
    cog:SetPoint("RIGHT", panel, "TOPRIGHT", -PAD, skinned and -12 or -16)
    cog:SetNormalTexture(E.COGS_ICON)
    cog:GetNormalTexture():SetAlpha(0.6)
    cog:SetHighlightTexture(E.COGS_ICON, "ADD")
    cog:SetScript("OnClick", function()
        E.HideWidgetTooltip()
        ns.Loadouts.OpenSettings()
    end)
    cog:SetScript("OnEnter", function(self) E.ShowWidgetTooltip(self, EllesmereUI.L("Open the Loadout Manager options.")) end)
    cog:SetScript("OnLeave", function() E.HideWidgetTooltip() end)

    searchRow = CreateFrame("Frame", nil, panel)
    searchRow:SetHeight(BTN_H)
    searchRow:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -TOP)
    Box(searchRow)
    search = CreateFrame("EditBox", nil, searchRow)
    search:SetPoint("TOPLEFT", 10, 0)
    search:SetPoint("BOTTOMRIGHT", -10, 0)
    search:SetFont(E.EXPRESSWAY, 12, "")
    search:SetTextColor(1, 1, 1, 0.9)
    search:SetAutoFocus(false)
    local hint = E.MakeFont(search, 12, nil, 1, 1, 1, 0.3)
    hint:SetPoint("LEFT")
    hint:SetText(EllesmereUI.L("Search..."))
    search:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        hint:SetShown(text == "")
        query = text:lower():match("^%s*(.-)%s*$")
        Filter()
    end)
    search:SetScript("OnEscapePressed", search.ClearFocus)
    search:SetScript("OnEnterPressed", search.ClearFocus)

    tagBtn = CreateFrame("Button", nil, panel)
    tagBtn:SetSize(BTN_H, BTN_H)
    tagBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -TOP)
    Box(tagBtn)
    tagArrow = E.MakeDropdownArrow(tagBtn, 8)
    local function SetTag(t) tagFilter = t; Filter() end
    tagBtn:SetScript("OnClick", function(self)
        local items = { { text = EllesmereUI.L("All Tags"), noLoc = true, isActive = not tagFilter,
            onClick = function() SetTag(nil) end } }
        for _, t in ipairs(tags) do
            items[#items + 1] = { text = t, noLoc = true, isActive = t == tagFilter, onClick = function() SetTag(t) end }
        end
        E.ShowContextMenu(self, items, { below = true })
    end)
    tagBtn:SetScript("OnEnter", function(self) E.ShowWidgetTooltip(self, EllesmereUI.L("Filter by tag")) end)
    tagBtn:SetScript("OnLeave", function() E.HideWidgetTooltip() end)

    local sf = CreateFrame("ScrollFrame", nil, panel)
    sf:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -(TOP + BTN_H + 4))
    sf:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -PAD, PAD + BTN_H + 8)
    content = CreateFrame("Frame", nil, sf)
    content:SetSize(LIST_W, 1)
    sf:SetScrollChild(content)
    scrollTo = select(2, E.AttachSmoothScrollbar(sf, { child = content, step = ROW_H * 3 }))
    empty = E.MakeFont(content, 12, nil, 1, 1, 1, 0.4)
    empty:SetPoint("TOP", content, "TOP", 0, -14)

    local fw = (W - PAD * 2 - 12) / 3
    for i, a in ipairs({
        { EllesmereUI.L("New"), EllesmereUI.L("Make a build on the talent tree."), function()
            WithViewer(function()
                E.ShowTalentBuildPopup({ title = EllesmereUI.L("New Build"),
                    onSave = function(str) TB.SaveAs(str, Changed) end })
            end)
        end },
        { EllesmereUI.L("Save"), EllesmereUI.L("Save your current talents as a build."), function()
            TB.SaveAs(TB.ExportActive(), Changed)
        end },
        { EllesmereUI.L("Import"), EllesmereUI.L("Import a talent build string."), function()
            TB.ImportPrompt(Changed)
        end },
    }) do
        local b = Button(panel, a[1], fw, BTN_H, Guard(a[3]), a[2])
        b:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", PAD + (i - 1) * (fw + 6), PAD)
    end

    panel:SetScript("OnShow", Refresh)
    panel:SetScript("OnHide", function() search:ClearFocus() end)
    Sync()
end

function ns.RefreshTalentsSelector()
    if btn then Sync() end
end

-- A build saved from Blizzard's window (the engine's loadout sync) or edited in the options.
EventRegistry:RegisterCallback("EllesmereUI.TalentBuilds.Changed", function()
    if panel then Queue() end
end, "EUI_TalentsSelector")

-- Each show follows the settings, so switching the Loadout Manager needs no hook.
EventRegistry:RegisterCallback("PlayerSpellsFrame.TalentTab.Show", function()
    if btn then return Sync() end
    if Enabled() then Create(PlayerSpellsFrame.TalentsFrame) end
end, "EUI_TalentsSelector")
