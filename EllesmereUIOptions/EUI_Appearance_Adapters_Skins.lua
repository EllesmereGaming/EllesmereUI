if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Appearance_Adapters_Skins.lua -- the Appearance look adapters of
--  the window and utility modules (EllesmereUI._Looks.Register, one def per
--  Per module row).
--  Blizzard Skins+: tooltips, popups, the Window Skins (the Game Menu
--  with them) (Windows), Timer Bars and the Skyriding bars and pips (Bars).
--  Chat, Quest Tracker and Group Finder (Windows); Data Bars (Bars);
--  AuraBuff Reminders (Icons); Quality of Life: Battle Res / Bloodlust
--  (Icons) and the loot roll bars (Bars); the WoW Forever Threat Meter: its
--  rows (Bars) and its window (Windows).
--  Contract: .tools/appearance-tab/STAGE2_CONTRACT.md. Loads after every
--  module options file (in a standalone build, before the module's own
--  files): register at load, look everything up when a def function runs.
--
--  Every set calls the module's own pick (a Look table its options file
--  fills and its rows call), so a look control writes what the module's own
--  row writes for the same pick. A row the module greys or hides for the
--  instance (a reskin that is off, a shape or style the setting needs) is a
--  skip with its reason, as picking it there is not possible.
--
--  Themes (.tools/appearance-tab/STAGE3_CONTRACT.md 4): each instance names
--  its lasting place in its home (bankPath): a fixed key of the profile, a
--  Data Bar and its blocks by their ids. The account-wide surfaces (tooltips,
--  popups, Window Skins, Timer Bars, the Threat Meter) take
--  no part (theme = false): a profile's theme never writes what every
--  profile shares. A getter that reads through to another table (Bloodlust
--  following Battle Res, the loot rolls' and Group Finder's fallbacks)
--  answers from the copy of its defaults when a theme's Clean reads it over
--  one (inst.tbl is then not the instance's live table, inst.live).
-------------------------------------------------------------------------------
local Looks = EllesmereUI._Looks

local function NOOP() end

local function MNS(folder) return EllesmereUI._ModuleNS[folder] end

-- A module's Lite profile (EllesmereUI.Lite._dbRegistry), read only.
local function LiteProfile(folder)
    local reg = EllesmereUI.Lite._dbRegistry
    for i = 1, #reg do
        local db = reg[i]
        if db and db.folder == folder then return db.profile end
    end
    return nil
end

-- The exact-pixel Border Size a module's own spec shows, and its pick
-- (EllesmereUI.BorderPxSliderCfg over the spec the module's row uses).
local function PxShown(spec) return EllesmereUI.BorderPxSliderCfg(spec).getValue() end
local function PxPick(spec, v) EllesmereUI.BorderPxSliderCfg(spec).setValue(v) end

-- A border Gradient's on / off and direction over t[onKey] / t[dirKey]
-- (the gradient swatch's own key helpers).
local function GradKeys(t, onKey, dirKey)
    return EllesmereUI.GradientPickerKeys(function() return t end, onKey, dirKey, NOOP)
end

-- An unset style draws Solid: the styles a Corner Radius rounds on.
local function StyleRounds(tex)
    return tex == nil or tex == "" or EllesmereUI.RoundedStyleOK(tex)
end

local function Custom(r, g, b, a)
    return { mode = "custom", r = r or 0, g = g or 0, b = b or 0, a = (a == nil) and 1 or a }
end

-- A border Gradient as a color value: its start color, direction, end color
-- table (unset = the swatch's default) and End mode.
local function Gradient(r, g, b, a, dir, c, endMode)
    return { mode = "gradient", r = r or 0, g = g or 0, b = b or 0, a = (a == nil) and 1 or a,
        dir = dir or "HORIZONTAL", er = c and c.r or 0.20, eg = c and c.g or 0.20, eb = c and c.b or 0.80, ea = 1,
        endMode = endMode }
end

-- The border style draws gradients (unset = Solid).
local function Painter(tex) return EllesmereUI.GetBorderGradientPainter(tex or "solid") ~= nil end

-- Bar Texture on a module whose list is the core set (no pattern textures;
-- the SharedMedia ones are listed): its own dropdown's keys.
local coreTextures
local function CoreTexture(inst, v)
    if not coreTextures then coreTextures = select(2, EllesmereUI.BuildBarTextureTables()) end
    return coreTextures[v] ~= nil or (type(v) == "string" and v:find("^sm:") ~= nil)
end

-- Skip reasons (the note names them after the module).
local function NeedsRound() return { note = EllesmereUI.L("needs the Solid, Glow or Shadow style") } end
local function NeedsSolid() return { note = EllesmereUI.L("needs the Solid border style") } end
local function NeedsSize() return { note = EllesmereUI.L("needs a border size above 0") } end
local function NeedsSquareShape() return { note = EllesmereUI.L("needs the None or Cropped shape") } end
local function NeedsGradientStyle() return { note = EllesmereUI.L("needs a style that draws gradients") } end
local function NoClassEnd() return { note = EllesmereUI.L("has no Class end color") } end
local function UpToFour() return { note = EllesmereUI.L("its border size goes up to 4") } end
local function ReskinOff() return { note = EllesmereUI.L("its reskin is off") } end

local function AddAll(add, list)
    for i = 1, #list do add(list[i]) end
end

-------------------------------------------------------------------------------
--  Icons: AuraBuff Reminders (one display table for every reminder icon)
-------------------------------------------------------------------------------
do
    local ABR = "EllesmereUIAuraBuffReminders"
    local function Look() local ns = MNS(ABR); return ns and ns.ABR_Look end
    local function Profile() local db = _G._EABR_AceDB; return db and db.profile end
    local function Masked(d) local ns = MNS(ABR); return ns and ns.IconShapeMasked and ns.IconShapeMasked(d) end
    local function SizeSpec(d) return Look().BorderSizeSpec(function() return d end) end
    local STYLE_KEYS = { "borderTexture", "borderTextureOffset", "borderTextureOffsetY", "borderTextureShiftX",
        "borderTextureShiftY", "borderR", "borderG", "borderB", "borderA", "borderBehind", "borderSize", "borderSizePx" }
    local COLOR_KEYS = { "borderR", "borderG", "borderB", "borderA", "borderGradientEnabled", "borderGradientDir",
        "borderGradientColor" }
    -- The Gradient draws: on, and its swatch not greyed (a border size above
    -- 0, a square shape, a style with a gradient painter).
    local function GradientDrawn(d)
        return (d.borderGradientEnabled and (d.borderSize or 1) > 0 and not Masked(d) and Painter(d.borderTexture))
            and true or false
    end

    Looks.Register({
        tab = "icons", id = "aurabuffreminders", order = 80, folder = ABR,
        label = EllesmereUI.L("AuraBuff Reminders"),
        open = { ABR, "Auras, Buffs & Consumables", "DISPLAY" },
        available = function() return Look() ~= nil and Profile() ~= nil end,
        profile = Profile,
        instances = function(out)
            local p = Profile()
            if p and type(p.display) == "table" then out[1] = { tbl = p.display, bankPath = { "display" } } end
        end,
        refresh = function()
            local ns = MNS(ABR)
            if ns and ns.RefreshIconShapes then ns.RefreshIconShapes() end
        end,
        controls = {
            radius = {
                get = function(inst) return inst.tbl.borderCornerRadius or 0 end,
                keys = function(inst, v, add) add("borderCornerRadius") end,
                set = function(inst, v) Look().Radius(inst.tbl, v) end,
                skip = function(inst)
                    local d = inst.tbl
                    if Masked(d) then return NeedsSquareShape() end
                    if (d.borderSize or 1) <= 0 then return NeedsSize() end
                    if not StyleRounds(d.borderTexture) then return NeedsRound() end
                end,
            },
            crop = {
                get = function(inst) return EllesmereUI.CropPercent(inst.tbl.iconCropPercent) end,
                keys = function(inst, v, add) add("iconCropPercent") end,
                set = function(inst, v) Look().Crop(inst.tbl, v) end,
            },
            shape = {
                get = function(inst) return inst.tbl.iconShape or "none" end,
                keys = function(inst, v, add) add("iconShape") end,
                set = function(inst, v) Look().Shape(inst.tbl, v) end,
                -- A masked shape needs a Solid border (its list greys them otherwise).
                skip = function(inst, v)
                    if v ~= "none" and v ~= "cropped" and (inst.tbl.borderTexture or "solid") ~= "solid" then
                        return NeedsSolid()
                    end
                end,
            },
            borderStyle = {
                get = function(inst) return inst.tbl.borderTexture or "solid" end,
                keys = function(inst, v, add) AddAll(add, STYLE_KEYS) end,
                set = function(inst, v) Look().BorderStyle(inst.tbl, v) end,
                skip = function(inst) if Masked(inst.tbl) then return NeedsSquareShape() end end,
            },
            borderSize = {
                get = function(inst) return PxShown(SizeSpec(inst.tbl)) end,
                keys = function(inst, v, add) add("borderSize"); add("borderSizePx") end,
                -- A masked shape's ring is None or Strong (its own row's two entries).
                set = function(inst, v)
                    local d = inst.tbl
                    if Masked(d) then Look().RingSize(d, v > 0 and "strong" or "none")
                    else PxPick(SizeSpec(d), v) end
                end,
            },
            borderColor = {
                supports = { custom = true, gradient = true },
                get = function(inst)
                    local d = inst.tbl
                    if GradientDrawn(d) then
                        return Gradient(d.borderR, d.borderG, d.borderB, d.borderA, d.borderGradientDir, d.borderGradientColor)
                    end
                    return Custom(d.borderR, d.borderG, d.borderB, d.borderA)
                end,
                keys = function(inst, v, add) AddAll(add, COLOR_KEYS) end,
                skip = function(inst, v)
                    if v.mode ~= "gradient" then return nil end
                    if v.endMode then return NoClassEnd() end
                    local d = inst.tbl
                    if (d.borderSize or 1) <= 0 then return NeedsSize() end
                    if Masked(d) then return NeedsSquareShape() end
                    if not Painter(d.borderTexture) then return NeedsGradientStyle() end
                end,
                -- The Gradient's start is the border color; a plain color turns
                -- a drawn Gradient off, as a click on the color swatch does (a
                -- greyed one stays on, as there).
                set = function(inst, v)
                    local d, L = inst.tbl, Look()
                    local gp = GradKeys(d, "borderGradientEnabled", "borderGradientDir")
                    if v.mode == "gradient" then
                        L.BorderColor(d, v.r, v.g, v.b, v.a)
                        L.GradientColor(d, v.er, v.eg, v.eb)
                        gp.setDir(v.dir or "HORIZONTAL")
                        gp.setEnabled(true)
                    else
                        if GradientDrawn(d) then gp.setEnabled(false) end
                        L.BorderColor(d, v.r, v.g, v.b, v.a)
                    end
                end,
            },
        },
    })
end

-------------------------------------------------------------------------------
--  Icons: Battle Res and Bloodlust (Quality of Life, retail). Bloodlust shows
--  Battle Res' value for every look key it has not set (its section's
--  accessors read through); a set-all writes it only the way its own rows
--  would, and not at all while the Battle Res write already reaches it.
-------------------------------------------------------------------------------
do
    local QOL = "EllesmereUIQoL"
    local function B() local ns = MNS(QOL); return ns and ns.BattleResLook end
    local function Profile()
        local fn = _G._EUI_BattleRes_DB
        local d = fn and fn()
        return d and d.profile
    end
    local KEYS = {
        radius = { "borderCornerRadius" },
        crop = { "iconCropPercent" },
        shape = { "shape" },
        borderStyle = { "borderTexture", "borderColor", "borderBehind", "borderSize" },
        borderSize = { "borderSize" },
        borderColor = { "borderColor", "borderUseClass", "borderGradientEnabled", "borderGradientDir",
            "borderGradientColor", "borderGradientEndMode" },
    }

    -- True for a Bloodlust instance that sets none of ctl's keys while this
    -- pass writes Battle Res (it passed its gates first): Bloodlust then
    -- already shows the new value.
    local function Follows(inst, ctl)
        if inst.which ~= "bl" or not inst.ctx.brPass then return false end
        local list = KEYS[ctl]
        for i = 1, #list do
            if rawget(inst.tbl, list[i]) ~= nil then return false end
        end
        return true
    end

    -- The section's rows hidden (Never) or greyed (Battle Res as text); the
    -- note names the section, as the row covers both.
    local function SectionOff(inst)
        local g = inst.get
        if inst.which == "br" then
            if g("visibility") == "NEVER" then return { note = EllesmereUI.L("Battle Res is turned off") } end
            if B().TextModeOn() then return { note = EllesmereUI.L("Battle Res shows as text") } end
        elseif (g("visibility") or "NEVER") == "NEVER" then
            return { note = EllesmereUI.L("Bloodlust is turned off") }
        end
        return nil
    end

    local function Control(ctl, c)
        c.keys = function(inst, v, add) AddAll(add, KEYS[ctl]) end
        local own, write = c.skip, c.set
        -- Battle Res comes first in the instance list and every gate runs
        -- before any write, so Bloodlust's gate knows whether Battle Res is
        -- written (no path: an override check never follows the skip). A
        -- gate asked again (a theme reads before it writes) answers anew.
        c.skip = function(inst, v)
            inst.follows = nil
            if Follows(inst, ctl) then
                inst.follows = true
                return nil
            end
            local r = SectionOff(inst)
            if r == nil and own then r = own(inst, v) end
            if r == nil and inst.which == "br" then inst.ctx.brPass = true end
            return r
        end
        c.set = function(inst, v)
            if not inst.follows then write(inst, v) end
        end
        return c
    end

    -- Battle Res' defaults (its Lite db's), read only.
    local function BRDefaults()
        local fn = _G._EUI_BattleRes_DB
        local d = fn and fn()
        local pd = d and d._profileDefaults
        return pd and pd.battleRes
    end
    -- The section's value reader: its own (Bloodlust's reads through to
    -- Battle Res). Over a copy of its defaults, that copy; Bloodlust's
    -- defaults hold no look key, so it takes Battle Res' defaults.
    local function Reader(inst)
        if inst.tbl == inst.live then return inst.get end
        local t = inst.tbl
        if inst.which ~= "bl" then return function(k) return t[k] end end
        return function(k)
            local v = t[k]
            if v == nil then
                local d = BRDefaults()
                v = d and d[k]
            end
            return v
        end
    end

    local function CustomShape(inst) return B().IsCustomShape(Reader(inst)) end
    -- The Gradient draws: on, and its swatch not greyed (a custom shape's
    -- outline, or a square icon's style with a gradient painter).
    local function GradientDrawn(inst)
        local g = Reader(inst)
        return (g("borderGradientEnabled") and (CustomShape(inst) or Painter(g("borderTexture")))) and true or false
    end

    Looks.Register({
        tab = "icons", id = "battleres", order = 70, folder = QOL,
        label = EllesmereUI.L("Battle Res & Bloodlust"),
        open = { QOL, "QoL", "BATTLE RES" },
        available = function() return B() ~= nil and not EllesmereUI.IS_FOREVER and Profile() ~= nil end,
        profile = Profile,
        instances = function(out)
            local L = B()
            if not L then return end
            local ctx = {}
            local br, bl = L.P(), L.BL_P()
            if br then
                out[#out + 1] = { tbl = br, live = br, which = "br", get = L.Cfg, set = L.Set, ctx = ctx,
                    bankPath = { "battleRes" } }
            end
            if bl then
                out[#out + 1] = { tbl = bl, live = bl, which = "bl", get = L.BL_Cfg, set = L.BL_Set, ctx = ctx,
                    bankPath = { "bloodlust" } }
            end
        end,
        refresh = function()
            if _G._EUI_BattleRes_Apply then _G._EUI_BattleRes_Apply() end
            if _G._EUI_Bloodlust_Apply then _G._EUI_Bloodlust_Apply() end
        end,
        controls = {
            radius = Control("radius", {
                get = function(inst) return Reader(inst)("borderCornerRadius") or 0 end,
                set = function(inst, v) B().Radius(inst.set, v) end,
                skip = function(inst)
                    if CustomShape(inst) then return NeedsSquareShape() end
                    if not EllesmereUI.RoundedStyleOK(inst.get("borderTexture")) then return NeedsRound() end
                    if (inst.get("borderSize") or "thin") == "none" then return NeedsSize() end
                end,
            }),
            crop = Control("crop", {
                get = function(inst) return EllesmereUI.CropPercent(Reader(inst)("iconCropPercent")) end,
                set = function(inst, v) B().Crop(inst.set, v) end,
            }),
            shape = Control("shape", {
                get = function(inst) return Reader(inst)("shape") or "none" end,
                set = function(inst, v) B().Shape(inst.set, v) end,
            }),
            borderStyle = Control("borderStyle", {
                get = function(inst) return Reader(inst)("borderTexture") or "solid" end,
                set = function(inst, v) B().BorderStyle(inst.set, v) end,
                skip = function(inst) if CustomShape(inst) then return NeedsSquareShape() end end,
            }),
            -- A 0-4 pixel slider over the stored word (none..strong).
            borderSize = Control("borderSize", {
                get = function(inst) return EllesmereUI.BORDER_STEP_OF_LABEL[Reader(inst)("borderSize") or "thin"] or 1 end,
                set = function(inst, v) B().BorderSize(inst.get, inst.set, v) end,
                skip = function(inst, v) if v > 4 then return UpToFour() end end,
            }),
            borderColor = Control("borderColor", {
                supports = { custom = true, class = true, gradient = true },
                get = function(inst)
                    local g = Reader(inst)
                    if GradientDrawn(inst) then
                        local s = g("borderColor")
                        return Gradient(s and s.r, s and s.g, s and s.b, 1, g("borderGradientDir"),
                            g("borderGradientColor"), (g(B().END_MODE_KEY) == "class") and "class" or nil)
                    end
                    if g("borderUseClass") then return { mode = "class" } end
                    local c = g("borderColor")
                    return Custom(c and c.r, c and c.g, c and c.b, 1)
                end,
                skip = function(inst, v)
                    if v.mode == "gradient" and not CustomShape(inst) and not Painter(inst.get("borderTexture")) then
                        return NeedsGradientStyle()
                    end
                end,
                -- As the section's swatches pick: a plain color or Class
                -- Colored turns a drawn Gradient off (a greyed one stays on);
                -- the Gradient's start leaves Class Colored.
                set = function(inst, v)
                    local L, g, s = B(), inst.get, inst.set
                    if v.mode == "gradient" then
                        L.GradientStart(s, v.r, v.g, v.b)
                        L.GradientColor(s, v.er, v.eg, v.eb)
                        L.GradientDir(s, v.dir or "HORIZONTAL")
                        L.GradientOn(s, true)
                        if v.endMode == "class" then L.EndMode(s, inst.which == "bl", "class")
                        elseif g(L.END_MODE_KEY) then L.EndMode(s, inst.which == "bl", nil) end
                        return
                    end
                    if GradientDrawn(inst) then L.GradientOn(s, false) end
                    if v.mode == "class" then
                        L.UseClass(s, true)
                    else
                        L.Color(s, v.r, v.g, v.b)
                        if g("borderUseClass") then L.UseClass(s, false) end
                    end
                end,
            }),
        },
    })
end

-------------------------------------------------------------------------------
--  Bars: Data Bars (every bar, user-made ones included; a Corner Radius also
--  reaches every block background that is on)
-------------------------------------------------------------------------------
do
    local EDB = "EllesmereUIDataBars"
    local function Look() local ns = MNS(EDB); return ns and ns.EDB_Look end
    local function Profile() local ns = MNS(EDB); return ns and ns.GetProfile and ns.GetProfile() end
    -- How many entries of a list carry each id (an id two share names neither).
    local function IdUses(list)
        local uses = {}
        for i = 1, #list do
            local id = type(list[i]) == "table" and list[i].id or nil
            if id ~= nil then uses[id] = (uses[id] or 0) + 1 end
        end
        return uses
    end
    local function Bars(out)
        local p = Profile()
        local bars = p and p.bars
        if type(bars) ~= "table" then return end
        local uses = IdUses(bars)
        for i = 1, #bars do
            -- The path lets the engine skip a key a Spec or Conditional Override
            -- holds; a theme knows the bar by its id (the bars are a list).
            local bar = bars[i]
            if type(bar) == "table" then
                local id = bar.id
                out[#out + 1] = { tbl = bar, kind = "bar", path = { "bars", i },
                    bankPath = (id ~= nil and uses[id] == 1) and { "bars", "#" .. tostring(id) } or nil }
            end
        end
    end
    local function BorderOff(inst) if inst.tbl.hideBorder == true then return "optin" end end

    Looks.Register({
        tab = "bars", id = "databars", order = 90, folder = EDB,
        label = EllesmereUI.L("Data Bars"),
        open = { EDB, "DataBars", "BAR SETTINGS" },
        available = function() return Look() ~= nil and Profile() ~= nil end,
        profile = Profile,
        instances = Bars,
        -- Each bar's whole apply (its theme, blocks and their backgrounds: an
        -- Undo puts any of them back), as the block rows run it.
        refresh = function()
            local ns = MNS(EDB)
            local p = Profile()
            if not (ns and ns.ApplyBar and p and type(p.bars) == "table") then return end
            for i = 1, #p.bars do
                local cfg = p.bars[i]
                if type(cfg) == "table" then ns.ApplyBar(cfg.id) end
            end
        end,
        controls = {
            radius = {
                instances = function(out)
                    Bars(out)
                    for i = #out, 1, -1 do
                        local bar = out[i]
                        local blocks = bar.tbl.blocks
                        if type(blocks) == "table" then
                            local uses = IdUses(blocks)
                            for j = 1, #blocks do
                                local b = blocks[j]
                                if type(b) == "table" and b.bg ~= nil then
                                    -- A block by its id within its bar.
                                    local bank
                                    if bar.bankPath and b.id ~= nil and uses[b.id] == 1 then
                                        bank = { bar.bankPath[1], bar.bankPath[2], "blocks", "#" .. tostring(b.id) }
                                    end
                                    out[#out + 1] = { tbl = b, kind = "block", path = { "bars", bar.path[2], "blocks", j },
                                        bankPath = bank }
                                end
                            end
                        end
                    end
                end,
                get = function(inst)
                    if inst.kind == "block" then return inst.tbl.bgCornerRadius or 0 end
                    return inst.tbl.borderCornerRadius or 0
                end,
                keys = function(inst, v, add) add(inst.kind == "block" and "bgCornerRadius" or "borderCornerRadius") end,
                set = function(inst, v)
                    if inst.kind == "block" then Look().BlockRadius(inst.tbl, v)
                    else Look().Radius(inst.tbl, v) end
                end,
                skip = function(inst)
                    if inst.kind == "bar" and not StyleRounds(Look().RadiusStyle(inst.tbl)) then return NeedsRound() end
                end,
            },
            borderStyle = {
                get = function(inst) return inst.tbl.borderTexture or "solid" end,
                keys = function(inst, v, add) AddAll(add, { "borderTexture", "borderColor", "borderSize", "borderSizePx" }) end,
                set = function(inst, v) Look().BorderStyle(inst.tbl, v) end,
                skip = BorderOff,
            },
            borderSize = {
                get = function(inst) return PxShown(Look().BorderSizeSpec(inst.tbl)) end,
                keys = function(inst, v, add) add("borderSize"); add("borderSizePx") end,
                set = function(inst, v) PxPick(Look().BorderSizeSpec(inst.tbl), v) end,
                skip = BorderOff,
            },
            borderColor = {
                supports = { custom = true },
                get = function(inst)
                    local c = inst.tbl.borderColor
                    if not c then return Custom(0, 0, 0, 0.8) end
                    return Custom(c.r, c.g, c.b, (c.a == nil) and 0.8 or c.a)
                end,
                keys = function(inst, v, add) add("borderColor") end,
                set = function(inst, v) Look().BorderColor(inst.tbl, v.r, v.g, v.b, v.a) end,
                skip = BorderOff,
            },
            -- A Modern background's texture: the EllesmereUI background draws
            -- its own untextured art (its row greys there).
            texture = {
                get = function(inst) return inst.tbl.barTexture or "none" end,
                keys = function(inst, v, add) add("barTexture") end,
                set = function(inst, v) Look().Texture(inst.tbl, v) end,
                skip = function(inst)
                    local theme = inst.tbl.theme
                    if (theme and theme.style) ~= "modern" then
                        return { note = EllesmereUI.L("needs the Modern background style") }
                    end
                end,
            },
        },
    })
end

-------------------------------------------------------------------------------
--  Bars: the loot roll bars (Quality of Life's Loot Roll Frame, listed while
--  it is on)
-------------------------------------------------------------------------------
do
    local QOL = "EllesmereUIQoL"
    local function LR() return EllesmereUI._LootRolls end
    local function Look() local ns = MNS(QOL); return ns and ns.LootRollsLook end
    local function BorderOff() if not LR().Get("barBorder") then return "optin" end end
    -- A setting as the bars read it (the module's read, its defaults behind
    -- the profile); over a copy of the defaults, that copy.
    local function Get(inst, key)
        if inst.tbl ~= inst.live then return inst.tbl[key] end
        return LR().Get(key)
    end
    -- What the Border Size spec reads through: the module, or that copy.
    local function SizeSource(inst)
        if inst.tbl == inst.live then return LR() end
        local t = inst.tbl
        return { Get = function(k) return t[k] end, Cfg = function() return t end }
    end

    Looks.Register({
        tab = "bars", id = "lootrolls", order = 80, folder = QOL,
        label = EllesmereUI.L("Loot Rolls"),
        open = { QOL, "Loot", "DISPLAY" },
        available = function()
            local lr = LR()
            return lr ~= nil and Look() ~= nil and lr.Cfg() ~= nil and lr.Get("enabled") == true
        end,
        profile = function() local lr = LR(); return lr and lr.Cfg() end,
        instances = function(out)
            local p = LR() and LR().Cfg()
            if p then out[1] = { tbl = p, live = p, bankPath = {} } end
        end,
        refresh = function() local lr = LR(); if lr and lr.ApplyStyle then lr.ApplyStyle() end end,
        controls = {
            radius = {
                get = function(inst) return Get(inst, "barCornerRadius") or 0 end,
                keys = function(inst, v, add) add("barCornerRadius") end,
                set = function(inst, v) Look().Radius(inst.tbl, v) end,
                skip = function() if not Look().BarRounds(LR()) then return NeedsRound() end end,
            },
            borderStyle = {
                get = function(inst) return Get(inst, "barBorderStyle") or "solid" end,
                keys = function(inst, v, add) AddAll(add, { "barBorderStyle", "barBorderColor", "barBorderSize", "barBorderSizePx" }) end,
                set = function(inst, v) Look().BorderStyle(inst.tbl, v) end,
                skip = BorderOff,
            },
            borderSize = {
                get = function(inst) return PxShown(Look().BorderSizeSpec(SizeSource(inst))) end,
                keys = function(inst, v, add) add("barBorderSize"); add("barBorderSizePx") end,
                set = function(inst, v) PxPick(Look().BorderSizeSpec(LR()), v) end,
                skip = BorderOff,
            },
            -- Custom or Accent (its Item Quality mode is its own: not counted).
            borderColor = {
                supports = { custom = true, accent = true },
                get = function(inst)
                    local mode = Get(inst, "barBorderColorMode") or "custom"
                    if mode == "accent" then return { mode = "accent" } end
                    if mode ~= "custom" then return nil end
                    local c = Get(inst, "barBorderColor") or { r = 0, g = 0, b = 0 }
                    return Custom(c.r, c.g, c.b, 1)
                end,
                keys = function(inst, v, add) add("barBorderColorMode"); add("barBorderColor") end,
                set = function(inst, v)
                    if v.mode == "custom" then
                        Look().SetColor(inst.tbl, "barBorderColorMode", "barBorderColor", v.r, v.g, v.b)
                    else
                        Look().SetColorMode(inst.tbl, "barBorderColorMode", v.mode)
                    end
                end,
                skip = BorderOff,
            },
            texture = {
                get = function(inst) return Get(inst, "barTexture") or "none" end,
                keys = function(inst, v, add) add("barTexture") end,
                set = function(inst, v) Look().Write(inst.tbl, "barTexture", v) end,
            },
        },
    })
end

-------------------------------------------------------------------------------
--  Blizzard Skins+ (account-wide keys on the EllesmereUIDB root, written
--  where they live; the Skyriding HUD in its own profile)
-------------------------------------------------------------------------------
local BSK = "EllesmereUIBlizzardSkin"
local function BLook() local ns = MNS(BSK); return ns and ns.BSK_Look end
local function Root(out) if EllesmereUIDB then out[1] = { tbl = EllesmereUIDB } end end
local function BSKAvailable() return BLook() ~= nil and EllesmereUIDB ~= nil end

-- A <prefix>Border* surface's shared controls (the rows' AttachBorderControls
-- and Border Style / Size): its style, its exact size, and its Custom /
-- Class / Accent color (a plain color turns a drawn Gradient off, as a click
-- on a mode swatch does). off(inst): the reskin skip. gradient: the row has
-- a Gradient; defaultable: its Border Style has a Default entry (unset), on
-- which no Gradient draws.
local function PrefixBorder(prefix, off, gradient, defaultable)
    local function Off(inst) return off and off(inst) or nil end
    local colorKeys = { prefix .. "BorderColorMode", prefix .. "BorderColor", prefix .. "BorderOpacity" }
    if gradient then colorKeys[#colorKeys + 1] = prefix .. "BorderGradientEnabled" end
    -- The Gradient draws: on, and its swatch not greyed (a border size above
    -- 0, a style with a gradient painter).
    local function GradientDrawn()
        local db = EllesmereUIDB
        if not (gradient and db[prefix .. "BorderGradientEnabled"]) then return false end
        if BLook().BorderStep(prefix) <= 0 then return false end
        local tex = db[prefix .. "BorderTexture"]
        if tex == nil and defaultable then return false end
        return Painter(tex)
    end
    return {
        borderStyle = {
            get = function() return EllesmereUIDB[prefix .. "BorderTexture"] or "solid" end,
            keys = function(inst, v, add)
                AddAll(add, { prefix .. "BorderTexture", prefix .. "BorderOffsetX", prefix .. "BorderOffsetY",
                    prefix .. "BorderBehind", prefix .. "BorderColor", prefix .. "BorderThicknessPx" })
            end,
            set = function(inst, v) BLook().BorderStyle(prefix, v) end,
            skip = Off,
        },
        borderSize = {
            get = function() return PxShown(BLook().BorderSizeSpec(prefix)) end,
            keys = function(inst, v, add) add(prefix .. "BorderThickness"); add(prefix .. "BorderThicknessPx") end,
            set = function(inst, v) PxPick(BLook().BorderSizeSpec(prefix), v) end,
            skip = Off,
        },
        borderColor = {
            supports = { custom = true, class = true, accent = true },
            get = function()
                local db = EllesmereUIDB
                local c = db[prefix .. "BorderColor"] or { r = 1, g = 1, b = 1 }
                if GradientDrawn() then
                    return Gradient(c.r, c.g, c.b, 1, db[prefix .. "BorderGradientDir"], db[prefix .. "BorderGradientColor"],
                        db[prefix .. "BorderGradientEndMode"])
                end
                local mode = db[prefix .. "BorderColorMode"] or "custom"
                if mode == "class" or mode == "accent" then return { mode = mode } end
                if mode ~= "custom" then return nil end
                local a = db[prefix .. "BorderOpacity"]
                if a == nil then a = EllesmereUI.RESKIN.BRD_ALPHA end
                return Custom(c.r, c.g, c.b, a)
            end,
            keys = function(inst, v, add) AddAll(add, colorKeys) end,
            set = function(inst, v)
                local db, L = EllesmereUIDB, BLook()
                if GradientDrawn() then
                    GradKeys(db, prefix .. "BorderGradientEnabled", prefix .. "BorderGradientDir").setEnabled(false)
                end
                if v.mode == "custom" then L.SetBorderColor(prefix, "custom", v.r, v.g, v.b, v.a)
                else L.SetBorderMode(prefix, v.mode) end
            end,
            skip = Off,
        },
    }
end

-- Windows: tooltips (the game's and EllesmereUI's own while Reskin Tooltip is
-- on). Corner Radius is a view over tooltipRoundedCorners written through its
-- own setter, and rounds on the Solid style only.
do
    local function Off() if EllesmereUIDB.customTooltips == false then return ReskinOff() end end
    local c = PrefixBorder("tooltip", Off, false)
    c.radius = {
        get = function()
            if EllesmereUI._tooltipCornerRadius then return EllesmereUI._tooltipCornerRadius() end
            return 0
        end,
        keys = function(inst, v, add) add("tooltipRoundedCorners") end,
        set = function(inst, v) BLook().TooltipRadius(v) end,
        skip = function()
            local r = Off()
            if r then return r end
            if (EllesmereUIDB.tooltipBorderTexture or "solid") ~= "solid" then return NeedsSolid() end
        end,
    }
    Looks.Register({
        tab = "windows", id = "tooltips", order = 10, folder = BSK, theme = false,
        label = EllesmereUI.L("Tooltips"),
        open = { BSK, "Tooltips, Menus & Popups", "BLIZZARD TOOLTIP" },
        available = BSKAvailable,
        instances = Root,
        refresh = function() if EllesmereUI.SyncAuraTooltipSkin then EllesmereUI.SyncAuraTooltipSkin() end end,
        controls = c,
    })
end

-- Windows: Blizzard's popups (they take the look at their next show; the
-- Corner Radius also rounds Blizzard's right-click menus and the popups'
-- buttons). The Game Menu is a window skin (its Pause Menu card), so the
-- Window Skins row reaches it.
do
    local function Off() if EllesmereUIDB.reskinPopupsMenus == false then return ReskinOff() end end
    local c = PrefixBorder("popupMenu", Off, true)
    c.radius = {
        get = function() return tonumber(EllesmereUIDB.popupMenuBorderCornerRadius) or 0 end,
        keys = function(inst, v, add) add("popupMenuBorderCornerRadius") end,
        set = function(inst, v) BLook().PopupRadius(v) end,
        skip = function()
            local r = Off()
            if r then return r end
            if not StyleRounds(EllesmereUIDB.popupMenuBorderTexture) then return NeedsRound() end
        end,
    }
    Looks.Register({
        tab = "windows", id = "popups", order = 20, folder = BSK, theme = false,
        label = EllesmereUI.L("Blizzard Popups"),
        open = { BSK, "Tooltips, Menus & Popups", "BLIZZARD POPUPS & MENUS" },
        available = BSKAvailable,
        instances = Root,
        controls = c,
    })
end

-- Windows: the Window Skins' one Corner Radius (every reskinned window that
-- rounds, and the Quest Details window at its next open).
do
    local WB = PrefixBorder("blizzWin", nil, false, true)
    Looks.Register({
        tab = "windows", id = "windowskins", order = 30, folder = BSK, theme = false,
        label = EllesmereUI.L("Window Skins"),
        sub = EllesmereUI.L("corner radius only"),
        -- The skin's own border for the preview (nil on Default); the look never writes it.
        ownBorder = function()
            if not EllesmereUIDB.blizzWinBorderTexture then return nil end
            return WB.borderStyle.get(), WB.borderSize.get(), WB.borderColor.get()
        end,
        open = { BSK, "Blizzard Window Skins", "GLOBAL SETTINGS" },
        available = BSKAvailable,
        instances = Root,
        refresh = function() if EllesmereUI._WSkinRefreshStyles then EllesmereUI._WSkinRefreshStyles() end end,
        controls = {
            radius = {
                get = function() return tonumber(EllesmereUIDB.blizzWinCornerRadius) or 0 end,
                keys = function(inst, v, add) add("blizzWinCornerRadius") end,
                set = function(inst, v) BLook().WindowRadius(v) end,
                skip = function()
                    if EllesmereUI.BlizzWindowSkinsKilled and EllesmereUI.BlizzWindowSkinsKilled() then
                        return { note = EllesmereUI.L("window skins are off for this profile") }
                    end
                    -- Unset is the EllesmereUI style (the atlas edge), which rounds.
                    local style = EllesmereUIDB.blizzWinBorderTexture
                    if style ~= "default" and not StyleRounds(style) then return NeedsRound() end
                end,
            },
        },
    })
end

-- Bars: Timer Bars (Blizzard's breath, fatigue and feign death bars). Reskin
-- Timer Bars is opt-in: skipped while off. Its border is configured only once
-- a style replaces Default (the 1px edge), so the border controls skip it
-- while it is on Default.
do
    local P = "timerBars"
    local function Off()
        if EllesmereUIDB.reskinTimerBars ~= true then return ReskinOff() end
        return nil
    end
    local function BorderOff()
        local r = Off()
        if r then return r end
        if not EllesmereUIDB[P .. "BorderTexture"] then return "optin" end
    end
    local GRADIENT_KEYS = { P .. "BorderColorMode", P .. "BorderColor", P .. "BorderOpacity", P .. "BorderGradientEnabled",
        P .. "BorderGradientDir", P .. "BorderGradientColor", P .. "BorderGradientEndMode" }
    local c = PrefixBorder(P, BorderOff, true, true)
    -- Nothing counts for the shown values while the border is on Default.
    local function Configured() return EllesmereUIDB[P .. "BorderTexture"] ~= nil end
    local sizeGet = c.borderSize.get
    c.borderSize.get = function(inst) if Configured() then return sizeGet(inst) end end
    c.borderStyle.get = function() return EllesmereUIDB[P .. "BorderTexture"] end
    c.borderStyle.keys = function(inst, v, add)
        AddAll(add, { P .. "BorderTexture", P .. "BorderBehind", P .. "BorderColor", P .. "BorderOpacity",
            P .. "BorderThickness", P .. "BorderOffsetX", P .. "BorderOffsetY", P .. "BorderThicknessPx" })
    end
    c.borderStyle.set = function(inst, v) BLook().DefaultableBorderStyle(P, v) end
    local plainGet, plainSet = c.borderColor.get, c.borderColor.set
    c.borderColor.supports = { custom = true, class = true, accent = true, gradient = true }
    c.borderColor.keys = function(inst, v, add) AddAll(add, GRADIENT_KEYS) end
    c.borderColor.get = function(inst) if Configured() then return plainGet(inst) end end
    c.borderColor.skip = function(inst, v)
        local r = BorderOff()
        if r then return r end
        if v.mode ~= "gradient" then return nil end
        if BLook().BorderStep(P) <= 0 then return NeedsSize() end
        if not Painter(EllesmereUIDB[P .. "BorderTexture"]) then return NeedsGradientStyle() end
    end
    -- The Gradient's start is the Custom color (which selects Custom); its
    -- End chips follow the class or the accent color.
    c.borderColor.set = function(inst, v)
        if v.mode ~= "gradient" then return plainSet(inst, v) end
        local db, L = EllesmereUIDB, BLook()
        local gp = GradKeys(db, P .. "BorderGradientEnabled", P .. "BorderGradientDir")
        L.GradientStart(P, v.r, v.g, v.b)
        L.GradientColor(P, v.er, v.eg, v.eb)
        gp.setDir(v.dir or "HORIZONTAL")
        gp.setEnabled(true)
        local _, setEnd = EllesmereUI.GradientEndModes(function() return db end, P .. "BorderGradientEndMode", NOOP,
            { "accent", "class" })
        if v.endMode then setEnd(v.endMode)
        elseif db[P .. "BorderGradientEndMode"] ~= nil then setEnd(nil) end
    end
    local function RoundSkip()
        local r = BorderOff()
        if r then return r end
        if not EllesmereUI.RoundedStyleOK(EllesmereUIDB[P .. "BorderTexture"]) then return NeedsRound() end
    end
    c.radius = {
        get = function() return EllesmereUIDB.timerBarsCornerRadius or 0 end,
        keys = function(inst, v, add) add("timerBarsCornerRadius") end,
        set = function(inst, v) BLook().TimerBarsRadius(v) end,
        skip = RoundSkip,
    }
    -- Corner Radius Sides (the Corner Radius cog's): the round corners bits.
    c.corners = {
        get = function() return EllesmereUIDB.timerBarsCornerMask or 15 end,
        keys = function(inst, v, add) add("timerBarsCornerMask") end,
        set = function(inst, v) BLook().TimerBarsCorners(v) end,
        skip = RoundSkip,
    }
    c.texture = {
        supports = CoreTexture,
        get = function() return EllesmereUIDB.timerBarsTexture or "none" end,
        keys = function(inst, v, add) add("timerBarsTexture") end,
        set = function(inst, v) BLook().TimerBarsTexture(v) end,
        skip = Off,
    }
    Looks.Register({
        tab = "bars", id = "timerbars", order = 75, folder = BSK, theme = false,
        label = EllesmereUI.L("Timer Bars"),
        open = { BSK, "Tooltips, Menus & Popups", "TIMER BARS" },
        available = function() return BSKAvailable() and EllesmereUI.TIMER_BARS ~= nil end,
        instances = Root,
        refresh = function() if EllesmereUI._TimerBarsRefresh then EllesmereUI._TimerBarsRefresh() end end,
        controls = c,
    })
end

-- Bars: the Skyriding HUD's speed bar, pips and Whirling Surge icon (one border
-- and radius for all; the HUD's own style key, so a stock look keeps its frame art).
do
    local function Profile() local ns = MNS(BSK); return ns and ns.edrDB and ns.edrDB.profile end
    Looks.Register({
        tab = "bars", id = "skyriding", order = 70, folder = BSK, style = "dragonriding",
        label = EllesmereUI.L("Skyriding"),
        open = { BSK, "Dragon Riding", "GENERAL" },
        available = function() return BLook() ~= nil and Profile() ~= nil end,
        profile = Profile,
        instances = function(out) local p = Profile(); if p then out[1] = { tbl = p, bankPath = {} } end end,
        refresh = function() local ns = MNS(BSK); if ns and ns.edrRedraw then ns.edrRedraw() end end,
        controls = {
            radius = {
                get = function(inst) return tonumber(inst.tbl.cornerRadius) or 0 end,
                keys = function(inst, v, add) add("cornerRadius") end,
                set = function(inst, v) BLook().EDR_Radius(inst.tbl, v) end,
            },
            borderSize = {
                get = function(inst) return inst.tbl.borderThickness or 0 end,
                keys = function(inst, v, add) add("borderThickness") end,
                set = function(inst, v) BLook().EDR_BorderSize(inst.tbl, v) end,
                skip = function(inst, v) if v > 4 then return UpToFour() end end,
            },
            borderColor = {
                supports = { custom = true },
                get = function(inst)
                    local c = inst.tbl.borderColor
                    return Custom(c and c.r, c and c.g, c and c.b, c and c.a)
                end,
                keys = function(inst, v, add) add("borderColor") end,
                set = function(inst, v) BLook().EDR_BorderColor(inst.tbl, v.r, v.g, v.b, v.a) end,
                skip = function(inst)
                    if type(inst.tbl.borderColor) ~= "table" then return "unsupported" end
                    if (inst.tbl.borderThickness or 0) == 0 then return NeedsSize() end
                end,
            },
            texture = {
                supports = CoreTexture,
                get = function(inst) return inst.tbl.barTexture or "none" end,
                keys = function(inst, v, add) add("barTexture") end,
                set = function(inst, v) BLook().EDR_Texture(inst.tbl, v) end,
                -- The Style page keeps no per-style texture for the HUD.
                slotKey = function() return false end,
            },
        },
    })
end

-------------------------------------------------------------------------------
--  Windows: Chat (one outline round the whole panel; Spec / Conditional
--  Overrides can hold its keys, so each instance names its path)
-------------------------------------------------------------------------------
do
    local CHAT = "EllesmereUIChat"
    local function Look() local ns = MNS(CHAT); return ns and ns.ECHAT_Look end
    local function Profile() local d = _G._ECHAT_DB; return d and d.profile end
    local function DB() local p = Profile(); return p and p.chat end
    -- The panel border's Gradient draws: on, and its swatch not greyed (a
    -- border size above 0, a style with a gradient painter).
    local function GradientDrawn(t)
        if not t.panelBorderGradientEnabled then return false end
        if (EllesmereUI.BORDER_STEP_OF_LABEL[t.panelBorderThickness or "none"] or 1) <= 0 then return false end
        local tex = t.panelBorderTexture
        return Painter(tex ~= "" and tex or nil)
    end
    Looks.Register({
        tab = "windows", id = "chat", order = 40, folder = CHAT, style = "chat",
        label = EllesmereUI.L("Chat"),
        open = { CHAT, "Chat", "DISPLAY" },
        available = function() return Look() ~= nil and DB() ~= nil end,
        profile = Profile,
        instances = function(out) local t = DB(); if t then out[1] = { tbl = t, path = { "chat" } } end end,
        refresh = function()
            local ns = MNS(CHAT)
            local E = ns and ns.ECHAT
            if E and E.ApplyExtendedBackground then E.ApplyExtendedBackground() end
        end,
        controls = {
            radius = {
                get = function(inst) return inst.tbl.panelCornerRadius or 0 end,
                keys = function(inst, v, add) add("panelCornerRadius") end,
                set = function(inst, v) Look().Radius(inst.tbl, v) end,
                skip = function(inst) if not StyleRounds(inst.tbl.panelBorderTexture) then return NeedsRound() end end,
            },
            borderStyle = {
                get = function(inst) return inst.tbl.panelBorderTexture or "solid" end,
                keys = function(inst, v, add)
                    AddAll(add, { "panelBorderTexture", "panelBorderOffsetX", "panelBorderOffsetY", "panelBorderShiftX",
                        "panelBorderShiftY", "panelBorderColor", "panelBorderThicknessPx", "panelBorderThickness" })
                end,
                set = function(inst, v) Look().BorderStyle(inst.tbl, v) end,
            },
            borderSize = {
                get = function(inst) local t = inst.tbl; return PxShown(Look().BorderSizeSpec(function() return t end)) end,
                keys = function(inst, v, add) add("panelBorderThickness"); add("panelBorderThicknessPx") end,
                set = function(inst, v) local t = inst.tbl; PxPick(Look().BorderSizeSpec(function() return t end), v) end,
            },
            borderColor = {
                supports = { custom = true, class = true, accent = true },
                get = function(inst)
                    local t = inst.tbl
                    local c = t.panelBorderColor or { r = 1, g = 1, b = 1 }
                    if GradientDrawn(t) then
                        return Gradient(c.r, c.g, c.b, 1, t.panelBorderGradientDir, t.panelBorderGradientColor,
                            t.panelBorderGradientEndMode)
                    end
                    local mode = t.panelBorderColorMode or "custom"
                    if mode == "class" or mode == "accent" then return { mode = mode } end
                    local a = t.panelBorderOpacity
                    if a == nil then a = 0.18 end
                    return Custom(c.r, c.g, c.b, a)
                end,
                keys = function(inst, v, add)
                    AddAll(add, { "panelBorderColorMode", "panelBorderColor", "panelBorderOpacity", "panelBorderGradientEnabled" })
                end,
                -- A plain pick turns a drawn Gradient off, as a click on a mode
                -- swatch does (a greyed one stays on, as there).
                set = function(inst, v)
                    local t = inst.tbl
                    if GradientDrawn(t) then
                        GradKeys(t, "panelBorderGradientEnabled", "panelBorderGradientDir").setEnabled(false)
                    end
                    if v.mode == "custom" then Look().SetBorderCustom(t, v.r, v.g, v.b, v.a)
                    else Look().SetBorderMode(t, v.mode) end
                end,
            },
        },
    })
end

-------------------------------------------------------------------------------
--  Windows: Quest Tracker (its background; the border is opt-in: Border Size
--  0 draws none, and the border controls skip it while it is off). The EUI
--  tracker always draws its own look (no style gate then).
-------------------------------------------------------------------------------
do
    local QT = "EllesmereUIQuestTracker"
    local function Look() local ns = MNS(QT); return ns and ns.EQT_Look end
    local function Profile() local d = _G._EQT_DB; return d and d.profile end
    local function DB() local p = Profile(); return p and p.questTracker end
    local function Custom_() local ns = MNS(QT); return ns and ns.UseCustomTracker and ns.UseCustomTracker() or false end
    local function BorderOff(inst) if not Look().BorderOn(inst.tbl) then return "optin" end end
    -- A profile the setup wizard made starts with a border (cleanBorderSize): its
    -- Clean look is the module's defaults with that border. nil: the defaults alone.
    local clean
    local function CleanDefaults(t)
        local size = t.cleanBorderSize
        if not size then return nil end
        if not clean or clean.bgBorderSize ~= size then
            clean = EllesmereUI.Lite.DeepCopy(MNS(QT).QT_DEFAULTS.profile.questTracker)
            clean.bgBorderSize = size
        end
        return clean
    end
    Looks.Register({
        tab = "windows", id = "questtracker", order = 50, folder = QT,
        label = EllesmereUI.L("Quest Tracker"),
        open = function()
            return QT, Custom_() and "EUI Quest Tracker" or "Quest Tracker", "DISPLAY"
        end,
        available = function() return Look() ~= nil and DB() ~= nil end,
        profile = Profile,
        instances = function(out)
            local t = DB()
            if t then
                out[1] = { tbl = t, style = (not Custom_()) and "questtracker" or nil, bankPath = { "questTracker" },
                    defaults = CleanDefaults(t) }
            end
        end,
        refresh = function()
            local ns = MNS(QT)
            local E = ns and ns.EQT
            if E and E.ApplyBackground then E.ApplyBackground() end
        end,
        controls = {
            radius = {
                get = function(inst) return inst.tbl.bgCornerRadius or 0 end,
                keys = function(inst, v, add) add("bgCornerRadius") end,
                set = function(inst, v) Look().Radius(inst.tbl, v) end,
                skip = function(inst) if not StyleRounds(inst.tbl.bgBorderTexture) then return NeedsRound() end end,
            },
            borderStyle = {
                get = function(inst) return inst.tbl.bgBorderTexture or "solid" end,
                keys = function(inst, v, add) AddAll(add, { "bgBorderTexture", "bgBorderColor", "bgBorderSizePx", "bgBorderSize" }) end,
                set = function(inst, v) Look().BorderStyle(inst.tbl, v) end,
                skip = BorderOff,
            },
            borderSize = {
                get = function(inst) local t = inst.tbl; return PxShown(Look().BorderSizeSpec(function() return t end)) end,
                keys = function(inst, v, add) add("bgBorderSize"); add("bgBorderSizePx") end,
                set = function(inst, v) local t = inst.tbl; PxPick(Look().BorderSizeSpec(function() return t end), v) end,
                skip = BorderOff,
            },
            borderColor = {
                supports = { custom = true, class = true, accent = true },
                get = function(inst)
                    local t = inst.tbl
                    local mode = t.bgBorderColorMode or "custom"
                    if mode == "class" or mode == "accent" then return { mode = mode } end
                    local c = t.bgBorderColor
                    local a = c and c.a
                    if a == nil then a = 0.18 end
                    return Custom(c and c.r or 1, c and c.g or 1, c and c.b or 1, a)
                end,
                keys = function(inst, v, add) add("bgBorderColorMode"); add("bgBorderColor") end,
                set = function(inst, v)
                    if v.mode == "custom" then Look().SetBorderCustom(inst.tbl, v.r, v.g, v.b, v.a)
                    else Look().SetBorderMode(inst.tbl, v.mode) end
                end,
                skip = BorderOff,
            },
        },
    })
end

-------------------------------------------------------------------------------
--  Windows: Chat Bubbles (profile.chatBubbles: always the Solid style, so no
--  style control). A profile that never turned the feature on has no table,
--  and none is made for a look: it has no instance until it does.
-------------------------------------------------------------------------------
do
    local function CB() return EllesmereUI.ChatBubbles end
    Looks.Register({
        tab = "windows", id = "chatbubbles", order = 65, folder = BSK,
        label = EllesmereUI.L("Chat Bubbles"),
        open = { BSK, "Chat Bubbles", "APPEARANCE" },
        -- Only while Chat Bubbles is on: the page greys every row while it is off.
        available = function()
            local t = CB() and CB().DB(false)
            return BLook() ~= nil and t ~= nil and t.enabled == true
        end,
        profile = function() return CB() and CB().DB(false) end,
        instances = function(out)
            local t = CB() and CB().DB(false)
            if t then out[1] = { tbl = t, defaults = CB().Defaults(), bankPath = {} } end
        end,
        refresh = function() if CB() then CB().RefreshStyle() end end,
        controls = {
            radius = {
                get = function(inst) return tonumber(inst.tbl.cornerRadius) or 0 end,
                keys = function(inst, v, add) add("cornerRadius") end,
                set = function(inst, v) BLook().CB_Radius(inst.tbl, v) end,
            },
            borderSize = {
                get = function(inst) return inst.tbl.borderSize or 0 end,
                keys = function(inst, v, add) add("borderSize") end,
                set = function(inst, v) BLook().CB_BorderSize(inst.tbl, v) end,
                skip = function(inst, v) if v > 4 then return UpToFour() end end,
            },
            borderColor = {
                supports = { custom = true },
                get = function(inst)
                    local c = inst.tbl.borderColor
                    return Custom(c and c.r, c and c.g, c and c.b, c and c.a)
                end,
                keys = function(inst, v, add) add("borderColor") end,
                set = function(inst, v) BLook().CB_BorderColor(inst.tbl, v.r, v.g, v.b, v.a) end,
                skip = function(inst)
                    if (inst.tbl.borderSize or 0) == 0 then return NeedsSize() end
                end,
            },
        },
    })
end

-------------------------------------------------------------------------------
--  Windows: Group Finder (the border color of its member and specialization
--  icons). Its display table (ownList) is made on its first read, so a read
--  here never goes through the module's getters while it is missing: the
--  instance is then the profile with the key a write makes.
-------------------------------------------------------------------------------
do
    local GF = "EllesmereUIGroupFinder"
    local function Look() local ns = MNS(GF); return ns and ns.EGF_Look end
    local function Profile() return LiteProfile(GF) end
    Looks.Register({
        tab = "windows", id = "groupfinder", order = 70, folder = GF,
        label = EllesmereUI.L("Group Finder"),
        sub = EllesmereUI.L("member and spec icons"),
        open = { GF, "Premade Search", "DISPLAY" },
        available = function() return Look() ~= nil and Profile() ~= nil end,
        profile = Profile,
        -- A theme leaves the display table while it is not made yet (the
        -- module makes it on its first read): going back could not take a
        -- made table away.
        instances = function(out)
            local p = Profile()
            if not p then return end
            local own = rawget(p, "ownList")
            if type(own) == "table" then out[1] = { tbl = own, live = own, bankPath = { "ownList" } }
            else out[1] = { tbl = p, live = p, missing = "ownList" } end
        end,
        -- retail's list refilters; WoW Forever's (no ExtraRefilter there) repaints
        refresh = function()
            local ns = MNS(GF)
            if not ns then return end
            local fn = ns.ExtraRefilter or ns.Redecorate
            if fn then fn() end
        end,
        controls = {
            borderColor = {
                supports = { custom = true, class = true, accent = true },
                get = function(inst)
                    local ns = MNS(GF)
                    local own = (not inst.missing) and inst.tbl or nil
                    local mode = own and own.borderColorMode or "custom"
                    if mode == "class" or mode == "accent" then return { mode = mode } end
                    -- Over a copy of the defaults (none for the table): the
                    -- color an unset border draws.
                    local r, g, b, a = 1, 1, 1, 1
                    if own and inst.tbl == inst.live and ns.OwnListBorderCustomColor then
                        r, g, b, a = ns.OwnListBorderCustomColor()
                    elseif own and type(own.borderColor) == "table" then
                        local c = own.borderColor
                        r, g, b, a = c.r or 1, c.g or 1, c.b or 1, c.a or 1
                    elseif ns.ThemeBorder then
                        r, g, b = ns.ThemeBorder()
                    end
                    return Custom(r, g, b, a)
                end,
                keys = function(inst, v, add)
                    if inst.missing then add(inst.missing) else add("borderColorMode"); add("borderColor") end
                end,
                set = function(inst, v)
                    local L = Look()
                    L.PickMode(v.mode)
                    if v.mode == "custom" then L.SetCustom(v.r, v.g, v.b, v.a) end
                end,
            },
        },
    })
end

-------------------------------------------------------------------------------
--  The WoW Forever Threat Meter (account-wide, EllesmereUIDB.threatMeter):
--  its rows on Bars, its window on Windows. Registered on WoW Forever only.
--  Its writes make appearance[group] on the first one, so while that table
--  is missing an instance is the nearest table above it with the key a
--  write makes.
-------------------------------------------------------------------------------
if EllesmereUI.IS_FOREVER then
    local FE = "EllesmereUIForeverEssentials"
    local function TM() local m = MNS(FE); return m and m.ThreatMeter end
    local function Look() local t = TM(); return t and t.TM_Look end
    local function Chain(group)
        local db = EllesmereUIDB
        if type(db) ~= "table" then return nil end
        local c = rawget(db, "threatMeter")
        if type(c) ~= "table" then return db, "threatMeter" end
        local ap = rawget(c, "appearance")
        if type(ap) ~= "table" then return c, "appearance" end
        local g = rawget(ap, group)
        if type(g) ~= "table" then return ap, group end
        return g, nil
    end
    local function In(group)
        return function(out)
            local t, missing = Chain(group)
            if t then out[1] = { tbl = t, missing = missing } end
        end
    end
    local function Keys(list)
        return function(inst, v, add)
            if inst.missing then add(inst.missing) else AddAll(add, list) end
        end
    end
    local function Style(key) return TM().GetStyleValue("borders", key) end
    local function Available() return Look() ~= nil and TM().Get("enabled") == true end
    local function Refresh() local t = TM(); if t and t.ApplyStyle then t.ApplyStyle() end end
    -- The bars' and the window's border: its style, exact size and color
    -- (Custom only). window: true for the window's.
    local function Border(window)
        local tex = window and "windowBorderTexture" or "borderTexture"
        local step = window and "windowBorderSize" or "borderSize"
        local px = window and "windowBorderSizePx" or "borderSizePx"
        local styleKeys = window and { tex, step, px, "windowBorderColor" }
            or { tex, step, px, "borderR", "borderG", "borderB", "borderTextureOffset", "borderTextureOffsetY",
                "borderTextureShiftX", "borderTextureShiftY" }
        local colorKeys = window and { "windowBorderColor" } or { "borderR", "borderG", "borderB" }
        return {
            borderStyle = {
                instances = In("borders"),
                -- The bars' list leaves Shadow out (they have no layer behind them).
                supports = function(inst, v) return window or v ~= "shadow" end,
                get = function() return Style(tex) end,
                keys = Keys(styleKeys),
                set = function(inst, v) Look().BorderStyle(window, v) end,
            },
            borderSize = {
                instances = In("borders"),
                get = function() return PxShown(Look().BorderSizeSpec(window)) end,
                keys = Keys({ step, px }),
                set = function(inst, v) PxPick(Look().BorderSizeSpec(window), v) end,
            },
            borderColor = {
                instances = In("borders"),
                supports = { custom = true },
                get = function()
                    if window then
                        local c = Style("windowBorderColor")
                        return Custom(c and c.r, c and c.g, c and c.b, 1)
                    end
                    return Custom(Style("borderR"), Style("borderG"), Style("borderB"), 1)
                end,
                keys = Keys(colorKeys),
                set = function(inst, v)
                    if window then Look().WindowBorderColor(v.r, v.g, v.b)
                    else Look().BarBorderColor(v.r, v.g, v.b) end
                end,
                skip = function() if (Style(step) or 0) == 0 then return NeedsSize() end end,
            },
        }
    end

    local bars = Border(false)
    bars.texture = {
        instances = In("bars"),
        get = function() return TM().GetStyleValue("bars", "barTexture") end,
        keys = Keys({ "barTexture" }),
        set = function(inst, v) Look().Texture(v) end,
    }
    Looks.Register({
        tab = "bars", id = "threatmeter", order = 95, folder = FE, style = "threatmeter", theme = false,
        label = EllesmereUI.L("Threat Meter"),
        open = { FE, "Threat", "BARS" },
        available = Available,
        instances = In("borders"),
        refresh = Refresh,
        controls = bars,
    })
    Looks.Register({
        tab = "windows", id = "threatmeter", order = 80, folder = FE, style = "threatmeter", theme = false,
        label = EllesmereUI.L("Threat Meter"),
        open = { FE, "Threat", "WINDOW & BORDERS" },
        available = Available,
        instances = In("borders"),
        refresh = Refresh,
        controls = Border(true),
    })
end
