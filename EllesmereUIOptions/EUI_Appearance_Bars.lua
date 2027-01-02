if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Appearance_Bars.lua -- Appearance > Bars. It registers nothing: the
--  Appearance module (EUI_Appearance_Options.lua) dispatches its builder.
--  The look engine (EUI_Appearance_Looks.lua, EllesmereUI._Looks) draws the
--  style banner, the BAR LOOK rows with their note, the Bar Texture control
--  and the Per module line; this page orders them, owns its preview
--  (Looks.RegisterPreview, the kit in EUI_Appearance_Icons.lua), the FILL row
--  (Bar Texture | Dark Mode, Dark Mode's cog holding the shared palette:
--  the same keys, providers, override lock and refresh Dark Mode always had)
--  and puts two notes and the bar texture cards (EUI_Textures_Options.lua)
--  inside the Per module line. Contract: .tools/appearance-tab/STAGE2_CONTRACT.md.
-------------------------------------------------------------------------------
local TAB = "bars"
local Looks = EllesmereUI._Looks
local PK = Looks.PreviewKit

-- Options page pool (EllesmereUI_FramePool.lua). The preview host is a plain
-- frame of the engine's, so the samples made on it are plain frames, made
-- once a session.
local CreateFrame = EllesmereUI._Pool.CreateFrame

-- The Textures cards this tab shows (Chat and Minimap are on Windows).
local BAR_TEXTURE_CARDS = {
    EllesmereUIActionBars      = true,
    EllesmereUINameplates      = true,
    EllesmereUIUnitFrames      = true,
    EllesmereUIRaidFrames      = true,
    EllesmereUICooldownManager = true,
    EllesmereUIResourceBars    = true,
    EllesmereUIQoL             = true,
    EllesmereUIBlizzardSkin    = true,
    EllesmereUIMythicTimer     = true,
    EllesmereUIDamageMeters    = true,
    EllesmereUIDataBars        = true,
}

-- Sections outside the Per module card: a deep link to one leaves it closed.
Looks.TopSection(TAB, "FILL")

-- The preview's repaint after a Dark Mode palette edit (set with the preview
-- below): the cog's rows write no page refresh of their own.
local RepaintPreview

-------------------------------------------------------------------------------
--  Dark Mode (per-profile, never subject to "Apply to All Profiles"). One
--  palette drives Unit Frames, Raid Frames and Resource Bars (RB ignores the
--  opacity sliders). The darken amounts blacken class / power / class
--  resource colors inside the color getters, reaching every module with no
--  extra wiring.
-------------------------------------------------------------------------------
-- Dark Mode belongs to three modules: a standalone build of another one has no
-- half for it (what it darkens stands on the Colors tab there), and Resource
-- Bars' own no opacities (EllesmereUI._Offers, EllesmereUI_Panel.lua).
local HAS_DARK = EllesmereUI._Offers("dark")
local HAS_OPACITY = EllesmereUI._Offers("dark", "opacity")
-- The active profile's Dark Mode table, read only: the preview kit's reader
-- (a read never makes one). Defaults per field.
local DMRead = PK.DarkPalette

local DM_ITEMS = {
    { key = "unitFrames",   label = "Unit Frames" },
    { key = "raidFrames",   label = "Raid & Party Frames" },
    { key = "resourceBars", label = "Class Resource Bar" },
}
local function DMProvider(id)
    for _, p in ipairs(EllesmereUI._darkModeToggles) do
        if p.id == id then return p end
    end
end
local function DMOn(id)
    local p = DMProvider(id)
    if not p then return false end
    local ok, on = pcall(p.isOn)
    return (ok and on) and true or false
end
local function CondEditLocked()
    return EllesmereUI.SpecOverrides_DarkCondEditActive ~= nil
        and EllesmereUI.SpecOverrides_DarkCondEditActive() or false
end

-- The cog's rows: each opacity with its color, then the four darken amounts
-- (the same keys and ranges the Dark Mode rows always had).
local function DMCogSections()
    local DM_DEF = EllesmereUI.DEFAULT_DARK_MODE
    local function Opacity(key, label, tip)
        return { type = "slider", label = label, tooltip = tip, min = 0, max = 100, step = 5,
            get = function() return math.floor((DMRead()[key] or DM_DEF[key]) * 100 + 0.5) end,
            set = function(v)
                EllesmereUI.GetDarkModeDB()[key] = v / 100
                EllesmereUI.RefreshDarkMode()
                RepaintPreview()
            end }
    end
    local function Color(p, label)
        local kr, kg, kb = p .. "R", p .. "G", p .. "B"
        return { type = "colorpicker", label = label,
            get = function()
                local d = DMRead()
                return d[kr] or DM_DEF[kr], d[kg] or DM_DEF[kg], d[kb] or DM_DEF[kb], 1
            end,
            set = function(r, g, b)
                local d = EllesmereUI.GetDarkModeDB()
                d[kr], d[kg], d[kb] = r, g, b
                EllesmereUI.RefreshDarkMode()
                RepaintPreview()
            end }
    end
    local function Darken(key, label, tip)
        return { type = "slider", label = label, tooltip = tip, min = 0, max = 100, step = 5,
            get = function() return DMRead()[key] or 0 end,
            set = function(v)
                EllesmereUI.GetDarkModeDB()[key] = v
                EllesmereUI.RefreshDarkMode()
            end }
    end
    local sections = {
        { title = "Dark Mode Fill", rows = {
            Opacity("fillA", "Fill Opacity"),
            Color("fill", "Fill Color") } },
        { title = "Background", rows = {
            Opacity("bgA", "Background Opacity"),
            Color("bg", "Background Color") } },
        { title = "Color Darkening", rows = {
            Darken("classDarken", "Class"),
            Darken("resourceDarken", "Resource", "Darkens class resource colors."),
            Darken("powerDarken", "Power"),
            Darken("powerBgDarken", "BG Power", "Darkens power-colored bar backgrounds.") } },
    }
    if not HAS_OPACITY then
        table.remove(sections[1].rows, 1)
        table.remove(sections[2].rows, 1)
        table.remove(sections[3].rows)       -- power-colored backgrounds are the frames' own
    elseif not EllesmereUI._Offers("resource") then
        table.remove(sections[3].rows, 2)
    end
    return sections
end

-- The FILL row's Dark Mode half (rgn): one checkbox dropdown with each
-- module's own Dark Mode, a pure view over the registered per-module
-- providers (no stored key). A tick writes through SetDarkModeAll with a
-- one-provider filter, so its tail rechecks the override condition. The Dark
-- Mode override condition reads "every provider but the class resource bar
-- on" (DarkModeMasterOn); those providers are its inputs, so they lock while
-- a Dark Mode override is edited (an override must not capture a change that
-- flips its own condition); the class resource bar never does. Its cog holds
-- the shared palette.
-- Undo: a tick keeps its own record (_undoRecord): the Dark Mode keys of the
-- ticked module alone (Themes.DARK). Undo writes those back and rechecks the
-- override condition, so a Dark Mode override comes and goes the way a tick
-- by hand switches it. Never a diff of the profile: the flip's own writes
-- would be in it, and the recheck would bank them for the wrong owner.
local DMUndoRecord
local dmUndoOpen   -- the record of the tick being written
do
    -- The live table of entry e, its path walked anew (an override apply can
    -- put another table there), or nil.
    local function Slot(u, e)
        local reg, t = EllesmereUI.Lite._dbRegistry, nil
        for i = 1, #reg do
            if reg[i].folder == u.m.folder then t = reg[i].profile break end
        end
        if t and e.path then t = rawget(t, e.path[1]) end
        return type(t) == "table" and t or nil
    end
    local function Value(u, e)
        local t = Slot(u, e)
        return t and rawget(t, e.key)
    end
    -- What the override condition reads (the providers' isOn): undo writes it
    -- before the recheck, whoever holds it.
    local function IsInput(e)
        return e.key == "darkTheme" or (e.key == "healthColorMode" and not e.path)
    end
    local function Write(u, side, heldOnes)
        for i = 1, #u do
            local e = u[i]
            local t = Slot(u, e)
            if t and (e.held or false) == heldOnes then t[e.key] = e[side] end
        end
        local ok, err = pcall(EllesmereUI.RunModuleRefresh, u.m.folder)
        if not ok then geterrorhandler()(err) end
    end
    DMUndoRecord = {
        new = function() return { gid = {} } end,
        open = function(u) dmUndoOpen = u end,
        -- The tick's setter names the module, before it writes.
        take = function(u, id)
            u.m = EllesmereUI._Themes.DARK[id]
            u.gid.old = EllesmereUI.Conditions_AppliedGid()
            local reg = EllesmereUI.Lite._dbRegistry
            for i = 1, #reg do
                if reg[i].folder == u.m.folder then
                    u.m.keys(reg[i].profile, function(t, path, key)
                        u[#u + 1] = { path = path, key = key, old = rawget(t, key) }
                    end)
                    break
                end
            end
        end,
        close = function(u)
            if dmUndoOpen == u then dmUndoOpen = nil end
            if not u.m then return false end
            u.gid.new = EllesmereUI.Conditions_AppliedGid()
            -- The tick switched the override: a key an override holds (the
            -- party target or pet Fill Color) has another owner on each side.
            local cap = u.gid.old ~= u.gid.new and Looks.BuildCaptured()
            local changed = false
            for i = 1, #u do
                local e = u[i]
                e.new = Value(u, e)
                if e.old ~= e.new then changed = true end
                if cap and not IsInput(e) and Looks.IsCaptured(u.m.folder, e.path, e.key, cap) then
                    e.held, u.held = true, true
                end
            end
            return changed
        end,
        holds = function(u, side)
            if u.held and EllesmereUI.Conditions_AppliedGid() ~= u.gid[side] then return false end
            for i = 1, #u do
                if Value(u, u[i]) ~= u[i][side] then return false end
            end
            return true
        end,
        -- Not the held ones: holds compares their owner.
        writes = function(u, tbl, key)
            for i = 1, #u do
                local e = u[i]
                if e.key == key and not e.held and Slot(u, e) == tbl then return true end
            end
            return false
        end,
        apply = function(u, side)
            Write(u, side, false)
            EllesmereUI.RefreshDarkMode()
            EllesmereUI.Conditions_Recheck()
            -- After the switch: each value lands with the owner it had. Another
            -- override in effect by now (the group changed since) owns none of them.
            if u.held and EllesmereUI.Conditions_AppliedGid() == u.gid[side] then Write(u, side, true) end
        end,
    }
end

local function BuildDarkModeHalf(rgn)
    if not EllesmereUI._prebuilding then
        local PP = EllesmereUI.PanelPP
        local items = {}
        for _, it in ipairs(DM_ITEMS) do
            -- A module that is off registers no provider: no row for it.
            if DMProvider(it.key) then
                local item = { key = it.key, label = it.label }
                if it.key ~= "resourceBars" then
                    item.lockedFn = CondEditLocked
                    item.lockedTooltip = "Dark Mode drives a Dark Mode override condition and can't be changed while editing an override"
                end
                items[#items + 1] = item
            end
        end
        if rgn._control then rgn._control:Hide() end
        local cbDD, cbDDRefresh = EllesmereUI.BuildVisOptsCBDropdown(
            rgn, 210, rgn:GetFrameLevel() + 2, items,
            function(id) return DMOn(id) end,
            function(id, v)
                if dmUndoOpen then DMUndoRecord.take(dmUndoOpen, id) end
                EllesmereUI.SetDarkModeAll(v, function(p) return p.id == id end)
                EllesmereUI:RefreshPage()
            end, nil, nil, nil, nil, nil,
            { undoDeep = true })   -- a step; what it keeps is the record's
        cbDD._undoRecord = DMUndoRecord
        PP.Point(cbDD, "RIGHT", rgn, "RIGHT", -20, 0)
        rgn._control = cbDD
        rgn._lastInline = nil
        EllesmereUI.RegisterWidgetRefresh(cbDDRefresh)
    end
    -- Outside the prebuild guard: the search pass indexes the cog's rows.
    EllesmereUI.BuildInlineCog(rgn, { title = "Dark Mode", sections = DMCogSections() })
end

-------------------------------------------------------------------------------
--  The Bars preview: Unit Frames (health, power, cast), Raid & Party cells,
--  a nameplate, Resource & Cast Bars (pips, power, cast), Damage Meters rows.
--  Each bar: a status bar on its background with a border frame, rounded as
--  the modules round their bars; Unit Frames and Raid & Party cells take the
--  Dark Mode palette while their Dark Mode is on.
-------------------------------------------------------------------------------
local BAR_CTLS = { "radius", "borderStyle", "borderSize", "borderColor", "texture" }
local pvBars = { groups = {} }
local DM_GROUP = { EllesmereUIUnitFrames = "unitFrames", EllesmereUIRaidFrames = "raidFrames" }
local NO_ROOTS = {}

local function ClassRGB(token)
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if c then return c.r, c.g, c.b end
    return 0.6, 0.6, 0.6
end
local function ClassName(token)
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or token
end
-- The player's name as the frames write it (with the surname on WoW Forever).
local function PlayerName()
    return EllesmereUI.WithSurname(UnitName("player")) or ""
end

-- One bar of a group at (x, y) from the samples' top left, w x h; fill
-- (0..1) in r, g, b. Texts: left / right / center strings (or nil).
local function NewBar(grp, x, y, w, h, fill, r, g, b, left, right, center)
    local PP = EllesmereUI.PanelPP
    local bar = CreateFrame("StatusBar", nil, grp.frame)
    bar:SetFrameLevel(grp.frame:GetFrameLevel() + 1)
    PP.Size(bar, w, h)
    PP.Point(bar, "TOPLEFT", grp.frame, "TOPLEFT", x, -PK.LABEL_H - y)
    bar:SetStatusBarTexture(PK.WHITE)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(fill)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(bar)
    bg:SetColorTexture(0.063, 0.063, 0.063, 1)
    local bdr = CreateFrame("Frame", nil, bar)
    bdr:SetAllPoints(bar)
    bdr:SetFrameLevel(bar:GetFrameLevel() + 2)
    local size = h >= 20 and 11 or 9
    local function Text(s, point, ox)
        if not s then return end
        local fs = EllesmereUI.MakeFont(bdr, size, "OUTLINE", 1, 1, 1, 0.95)
        fs:SetPoint(point, bar, point, ox, 0)
        fs:SetText(s)
    end
    Text(left, "LEFT", 5)
    Text(right, "RIGHT", -5)
    Text(center, "CENTER", 0)
    local piece = { bar = bar, bg = bg, bdr = bdr, r = r, g = g, b = b, textures = { bg } }
    grp.bars[#grp.bars + 1] = piece
    return piece
end

local function BuildBars(host)
    pvBars.empty = PK.Host(host)
    local function G(text, folders, w, h)
        local grp = PK.Group(host, text, folders)
        grp.bars, grp.w, grp.h = {}, w, PK.LABEL_H + h
        pvBars.groups[#pvBars.groups + 1] = grp
        return grp
    end
    local pr, pg, pb = ClassRGB(EllesmereUI._playerClass or select(2, UnitClass("player")))
    local spell = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(19750)) or EllesmereUI.L("Cast Bar")
    local heal = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(635)) or EllesmereUI.L("Cast Bar")

    local uf = G(EllesmereUI.L("Unit Frames"), { EllesmereUIUnitFrames = true }, 180, 54)
    NewBar(uf, 0, 0, 180, 24, 0.82, pr, pg, pb, PlayerName(), "82%")
    NewBar(uf, 0, 28, 180, 7, 0.64, 0.25, 0.5, 0.88)
    NewBar(uf, 0, 41, 180, 13, 0.58, 0.9, 0.73, 0.25, nil, nil, spell .. " 0.8")

    local rf = G(EllesmereUI.L("Raid & Party Frames"), { EllesmereUIRaidFrames = true }, 146, 54)
    local CELLS = { { "MAGE", 1 }, { "HUNTER", 0.9 }, { "DEATHKNIGHT", 0.48 },
                    { "DRUID", 1 }, { "PALADIN", 0.76 }, { "WARLOCK", 1 } }
    for i, c in ipairs(CELLS) do
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        local r, g, b = ClassRGB(c[1])
        NewBar(rf, col * 50, row * 29, 46, 25, c[2], r, g, b)
    end

    local np = G(EllesmereUI.L("Nameplates"), { EllesmereUINameplates = true }, 140, 13)
    NewBar(np, 0, 0, 140, 13, 0.71, 0.78, 0.25, 0.18, nil, nil, "71%")

    -- Two styles in one module: each sample carries its own part's style key.
    local rb = G(EllesmereUI.L("Resource & Cast Bars"), { EllesmereUIResourceBars = true }, 162, 44)
    for i = 1, 5 do
        local on = i <= 3
        NewBar(rb, (i - 1) * 33, 0, 30, 8, on and 1 or 0, 0.95, 0.9, 0.6).style = "resourcebars"
    end
    NewBar(rb, 0, 13, 162, 5, 0.4, 0.85, 0.85, 0.85).style = "resourcebars"
    NewBar(rb, 0, 23, 162, 13, 0.58, 0.9, 0.73, 0.25, nil, nil, heal .. " 1.4").style = "castbar"

    local dm = G(EllesmereUI.L("Damage Meters"), { EllesmereUIDamageMeters = true }, 156, 59)
    local ROWS = { { "PALADIN", 1, "1. " .. PlayerName(), "412K" },
                   { "MAGE", 0.81, "2. " .. ClassName("MAGE"), "334K" },
                   { "HUNTER", 0.62, "3. " .. ClassName("HUNTER"), "255K" } }
    for i, d in ipairs(ROWS) do
        local r, g, b = ClassRGB(d[1])
        NewBar(dm, 0, (i - 1) * 21, 156, 17, d[2], r, g, b, d[3], d[4])
    end

    -- The status bar textures join each piece's body (rounded with it).
    for _, grp in ipairs(pvBars.groups) do
        for _, piece in ipairs(grp.bars) do
            piece.textures[2] = piece.bar:GetStatusBarTexture()
        end
    end
end

local function PaintBarGroup(grp, r, v, stock)
    local dark = DM_GROUP[r.def.folder] and DMOn(DM_GROUP[r.def.folder])
    local d = dark and DMRead()
    local DM_DEF = EllesmereUI.DEFAULT_DARK_MODE
    local tex = PK.TexturePath(v.texture)
    for _, piece in ipairs(grp.bars) do
        local bar = piece.bar
        local plain = stock or (piece.style and Looks.StockLabel(r.def, piece))
        local style = plain and "solid" or (v.borderStyle or "solid")
        local radius = plain and PK.STOCK_RADIUS or (tonumber(v.radius) or 0)
        bar:SetStatusBarTexture(tex)
        if dark then
            -- The palette at its own opacities, as the frames draw it.
            bar:SetStatusBarColor(d.fillR or DM_DEF.fillR, d.fillG or DM_DEF.fillG, d.fillB or DM_DEF.fillB,
                d.fillA or DM_DEF.fillA)
            piece.bg:SetColorTexture(d.bgR or DM_DEF.bgR, d.bgG or DM_DEF.bgG, d.bgB or DM_DEF.bgB,
                d.bgA or DM_DEF.bgA)
        else
            bar:SetStatusBarColor(piece.r, piece.g, piece.b, 1)
            piece.bg:SetColorTexture(0.063, 0.063, 0.063, 1)
        end
        piece.textures[2] = bar:GetStatusBarTexture()
        if plain then PK.StockBorder(piece.bdr) else PK.Border(piece.bdr, v.borderStyle, v.borderSize, v.borderColor) end
        EllesmereUI.RoundCorners(bar, radius, { style = style, border = piece.bdr,
            roots = NO_ROOTS, textures = piece.textures })
    end
end

-- The Dark Mode state of a group is part of what it shows.
local function BarExtraKey(grp, r)
    local id = DM_GROUP[r.def.folder]
    if not (id and DMOn(id)) then return "" end
    return PK.DarkKey()
end

local function PaintBars(host)
    pvBars.host = host
    PK.PaintAll(host, pvBars, TAB, BAR_CTLS, PaintBarGroup, BarExtraKey)
end

-- Only while the preview shows (the engine's own host, never a pooled frame):
-- the groups whose palette key moved repaint.
RepaintPreview = function()
    local host = pvBars.host
    if host and host:IsVisible() then PaintBars(host) end
end

Looks.RegisterPreview(TAB, {
    height = 100,
    build = BuildBars,
    paint = PaintBars,
})

-------------------------------------------------------------------------------
--  The Per module line's own part: two notes on how the rows above read, then
--  each module's own texture cards.
-------------------------------------------------------------------------------
local function PerModuleExtra(parent, y, W)
    if EllesmereUI.ModuleNS("EllesmereUIDamageMeters") then
        y = EllesmereUI.BuildNoteRow(parent, y, EllesmereUI.L("Damage Meters rows stay square while Bar Separators is on."))
    end
    -- Only while a module renders another style (latched for the session).
    if Looks.BannerText(TAB) then
        y = EllesmereUI.BuildNoteRow(parent, y, EllesmereUI._IS_STANDALONE
            and EllesmereUI.L("Blizzard Style starts from the game's own bar fill, and a cast bar on that style keeps it.")
            or EllesmereUI.L("A module on Blizzard Style starts from the game's own bar fill, and every cast bar on that style keeps it."))
    end
    if not EllesmereUI._Offers("cards", TAB) then return y end
    local _, h = W:SectionHeader(parent, EllesmereUI._IS_STANDALONE and "OWN TEXTURES" or "EACH MODULE'S OWN TEXTURES", y);  y = y - h
    return _G._EUI_BuildTextureCards(parent, y, BAR_TEXTURE_CARDS)
end

function _G._EUI_BuildAppearanceBarsPage(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h

    parent._showRowDivider = true

    y = Looks.BuildStyleBanner(parent, y, TAB, HAS_DARK
        and EllesmereUI.L("Bar textures and Dark Mode reach every style.")
        or EllesmereUI.L("Bar textures reach every style."))
    y = Looks.BuildPreview(parent, y, TAB)
    y = Looks.BuildLookRows(parent, y, TAB)

    -- FILL: Bar Texture | Dark Mode, both on every style.
    _, h = W:SectionHeader(parent, "FILL", y);  y = y - h
    local fillRow
    fillRow, h = W:DualRow(parent, y, Looks.ControlCfg(TAB, "texture"),
        HAS_DARK and { type = "dropdown", text = "Dark Mode",
          values = { ["_placeholder"] = "..." }, order = { "_placeholder" },
          getValue = function() return "_placeholder" end,
          setValue = function() end } or EllesmereUI.BlankRowCfg());  y = y - h
    -- Bar Texture's options undo steps keep each module's own texture, as
    -- the look rows do (Dark Mode keeps its own record).
    if fillRow then fillRow._leftRegion._undoRecord = Looks.UndoRecord end
    if HAS_DARK then BuildDarkModeHalf(fillRow._rightRegion) end
    y = Looks.BuildNoteSlot(parent, y, TAB, { "texture" })

    y = Looks.BuildPerModule(parent, y, W, TAB, PerModuleExtra)
    -- The active theme (EUI_Appearance_Theme.lua).
    y = Looks.BuildThemeFooter(parent, y)

    -- Framework contract: return the positive total content height.
    return math.abs(y)
end
