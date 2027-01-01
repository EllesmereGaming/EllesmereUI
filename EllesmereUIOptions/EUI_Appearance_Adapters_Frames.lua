if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Appearance_Adapters_Frames.lua -- the Appearance look adapters of
--  Unit Frames and Raid & Party Frames.
--  (EllesmereUI._Looks.Register, one def per Per module row). Module lane:
--  Unit Frames: the frame, power and cast bar borders, the cast bars' and the
--  class power pips' corners and the bar textures (Bars), the unit auras and
--  Player Aura Bars (Icons).
--  Raid & Party Frames: the cells (Bars), the base debuff icons, the Debuff
--  Manager tiles and the Buff Manager indicators (Icons).
--  Contract: .tools/appearance-tab/STAGE2_CONTRACT.md. Loads after every
--  module options file (in a standalone build, before the module's own
--  files): register at load, look everything up when a def function runs.
--
--  Every write is the module's own pick: a Border Style or Border Color pick
--  goes through the pick function the module's row calls (ns.UF_Pick*,
--  ns.PAB_Pick*, ns.RFO_Pick*), a Border Size through the shared exact-size
--  slider's pick (EllesmereUI.BorderPxSliderCfg) over the border's own keys,
--  and a radius, crop percent or bar texture is the one key its row writes.
--  A border its module cannot edit right now is skipped and named (an opt-in
--  border that is off, a style that cannot round, a cast bar that is off).
--
--  Themes (.tools/appearance-tab/STAGE3_CONTRACT.md 4): each instance names
--  its lasting place in its home (bankPath). A frame goes by its unit and the
--  part of it a control writes ("#cast", "#power", ...: a part that comes
--  and goes, a detached power bar or a mini frame's own size, never shares a
--  name with the frame, so going back never clears what it did not bank); a
--  Player Aura Bar by its id, a Debuff Manager tile by its id, a Buff
--  Manager indicator by its spec bucket and id (lists whose indexes move). A
--  bar texture on a module whose profile picks another style goes into its
--  EllesmereUI style slot under the Style page's own key (slotKey).
-------------------------------------------------------------------------------
local Looks = EllesmereUI._Looks

local UF_FOLDER, RF_FOLDER = "EllesmereUIUnitFrames", "EllesmereUIRaidFrames"

local function ModNS(folder)
    local m = EllesmereUI._ModuleNS
    return m and m[folder]
end
local function Profile(folder)
    local ns = ModNS(folder)
    local db = ns and ns.db
    return db and db.profile
end
local function UFProfile() return Profile(UF_FOLDER) end
local function RFProfile() return Profile(RF_FOLDER) end

local BLACK = { r = 0, g = 0, b = 0 }
-- Read-only stand-in for a settings table that does not exist yet.
local EMPTY = setmetatable({}, { __newindex = function() end })

local function Round(tex) return EllesmereUI.RoundedStyleOK(tex) end

-- The pixels a border draws: its exact size while it is paired with the
-- step and style, else the step's own.
local function DrawnPx(step, tex, px)
    return EllesmereUI.BorderPx(px, step, tex) or EllesmereUI.BorderLegacyPx(step, tex)
end

-- Border Size through the shared exact-size slider's own pick: the nearest
-- step and the exact size beside it, a cleared exact size as false.
-- spec = { getStep, setStep, getTex, getPx, setPx } over the border's keys.
local function PickPx(spec, px)
    EllesmereUI.BorderPxSliderCfg(spec).setValue(px)
end

-- An Appearance color value of a border kept as <prefix>Color ({ r, g, b })
-- and <prefix>Alpha with its gradient as <prefix>Gradient*. drawn: the
-- gradient can draw (its swatch is not greyed); classKey: the Class Colored
-- key, nil where the border has none; endDefault: the end color while unset.
local function ColorValue(s, prefix, drawn, classKey, endDefault)
    local c = s[prefix .. "Color"] or BLACK
    if drawn and s[prefix .. "GradientEnabled"] then
        local e = s[prefix .. "GradientColor"] or endDefault or BLACK
        return { mode = "gradient", r = c.r or 0, g = c.g or 0, b = c.b or 0, a = s[prefix .. "Alpha"] or 1,
            dir = (s[prefix .. "GradientDir"] == "VERTICAL") and "VERTICAL" or "HORIZONTAL",
            er = e.r or 0, eg = e.g or 0, eb = e.b or 0, ea = 1, endMode = s[prefix .. "GradientEndMode"] }
    end
    if classKey and s[classKey] then return { mode = "class" } end
    return { mode = "custom", r = c.r or 0, g = c.g or 0, b = c.b or 0, a = s[prefix .. "Alpha"] or 1 }
end

-- A color value of a color kept as one { r, g, b, a } table.
local function TableColor(c)
    c = c or BLACK
    return { mode = "custom", r = c.r or 0, g = c.g or 0, b = c.b or 0, a = c.a or 1 }
end

-- The bar textures a module's dropdown lists (its catalogue, the SharedMedia
-- tail included): a texture it does not list is one it has not.
local function HasTexture(ns, v)
    if type(v) ~= "string" then return false end
    if v:sub(1, 3) == "sm:" then return true end
    local names = ns and ns.healthBarTextureNames
    local files = ns and ns.healthBarTextures
    return (names ~= nil and names[v] ~= nil) or (files ~= nil and files[v] ~= nil)
end

local function SortedKeys(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = k end
    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    return out
end

-- Skip notes: why a module's own control is off for this border right now.
local function NoteRound() return { note = EllesmereUI.L("needs the Solid, Glow or Shadow style") } end
local function NoteGradient() return { note = EllesmereUI.L("its border style has no gradient") } end
local function NoteSize() return { note = EllesmereUI.L("needs a Border Size above 0") } end
local function NoteCastOff() return { note = EllesmereUI.L("its cast bar is off") } end
local function NoteModern() return { note = EllesmereUI.L("needs the Modern class resource") } end
local function NoteShape() return { note = EllesmereUI.L("its icons have a custom shape") } end
local function NoteSolid() return { note = EllesmereUI.L("needs the Solid border style") } end
local function NoteHidden() return { note = EllesmereUI.L("its icons are hidden") } end
local function NoteCompact() return { note = EllesmereUI.L("needs Compact Mode off") } end
local function NoteStep() return { note = EllesmereUI.L("a mini frame's own size takes its steps only") } end
local function NoteClassEnd() return { note = EllesmereUI.L("has no Class end color") } end

-- Color modes a border offers (custom always). A gradient whose end follows
-- the class on a border without that End chip is a skip of its own
-- (NoteClassEnd), so the note does not say the border has no gradient.
local function ColorSupports(v, class, gradient)
    local m = v.mode
    if m == "custom" then return true end
    if m == "class" then return class end
    if m == "gradient" then return gradient end
    return false
end

-- The kept module pages build again at their next show after a pick, an
-- Undo or a theme switch reaches the module: the look engine drops them
-- (Looks.StalePages), so the adapters here do not.

-------------------------------------------------------------------------------
--  Unit Frames: frames, cast bars, power bars, class power pips (Bars)
-------------------------------------------------------------------------------
local UF_MAIN = { "player", "target", "focus" }
local UF_CASTS = { "player", "target", "focus", "boss" }
local UF_MINI = { "targettarget", "focustarget", "pet" }
local UF_CAST_MATCH = { "player", "target", "focus" }

local function UFNS() return ModNS(UF_FOLDER) end

-- A unit the module's page can edit: its EllesmereUI frame (a Blizzard or
-- hidden frame shows only the inactive notice there).
local function UFLive(ns, unit)
    return not ns.GetUnitFrameSource or ns.GetUnitFrameSource(unit) == "eui"
end
-- A theme's name for the part: the unit for the frame itself, the unit and
-- the part for every other (they come and go with settings of their own).
local function UFBank(unit, kind)
    if kind == "frame" or kind == "boss" then return nil end
    return { unit, "#" .. kind }
end
local function UFAdd(out, ns, p, unit, kind)
    local s = p[unit]
    if type(s) == "table" and UFLive(ns, unit) then
        out[#out + 1] = { tbl = s, live = s, path = { unit }, unit = unit, kind = kind, bankPath = UFBank(unit, kind) }
    end
end
-- The main frames, then the boss frames' own border (skipped while it
-- follows the main frames).
local function UFFrames(out, ns, p)
    for i = 1, #UF_MAIN do UFAdd(out, ns, p, UF_MAIN[i], "frame") end
    UFAdd(out, ns, p, "boss", "boss")
end
local function UFCasts(out, ns, p, withPet)
    for i = 1, #UF_CASTS do UFAdd(out, ns, p, UF_CASTS[i], "cast") end
    if withPet then UFAdd(out, ns, p, "pet", "cast") end
end
-- Detached power bars: an attached one is part of its frame (drawn Solid,
-- inside the frame's border), so it is not a bar of its own.
local function UFPowers(out, ns, p)
    for i = 1, #UF_MAIN do
        local s = p[UF_MAIN[i]]
        local pos = type(s) == "table" and (s.powerPosition or "below")
        if pos == "detached_top" or pos == "detached_bottom" then UFAdd(out, ns, p, UF_MAIN[i], "power") end
    end
end
local function UFEach(fn)
    return function(out)
        local ns, p = UFNS(), UFProfile()
        if ns and p then fn(out, ns, p) end
    end
end

local function CastOff(unit, s)
    if unit == "player" then return not s.showPlayerCastbar end
    if unit == "pet" then return s.showCastbar ~= true end
    return s.showCastbar == false
end
-- The style the cast bar rounds with: its Custom Border Style, else Solid.
local function CastRoundStyle(s)
    return (s.castBorderCustom == true) and (s.castBorderStyle or "solid") or "solid"
end
-- The class power style the page reads (a WoW Forever druid without Cat Form
-- has none).
local function Modern(ns, s)
    if EllesmereUI.ForeverDruidLacksCat() then return false end
    local v = s.classPowerStyle or "none"
    if ns.UF_ForeverCPStyle then v = ns.UF_ForeverCPStyle(v) end
    return v == "modern"
end
-- The style a detached power bar's border is painted with.
local function PowerStyle(s) return s.powerBorderStyle or "solid" end

-- Per kind: the border's keys, its size spec and its painted style / size.
local UF_FRAME_STYLE_KEYS = { "borderTexture", "borderTextureOffset", "borderTextureOffsetY", "borderTextureShiftX",
    "borderTextureShiftY", "borderColor", "borderAlpha", "borderBehind", "borderSize", "borderSizePx" }
local UF_CAST_STYLE_KEYS = { "castBorderStyle", "castBorderOffsetX", "castBorderOffsetY", "castBorderShiftX",
    "castBorderShiftY", "castBorderColor", "castBorderAlpha", "castBorderBehind", "castBorderSize", "castBorderSizePx" }
local UF_POWER_STYLE_KEYS = { "powerBorderStyle", "powerBorderOffsetX", "powerBorderOffsetY", "powerBorderShiftX",
    "powerBorderShiftY", "powerBorderColor", "powerBorderAlpha", "powerBorderSize", "powerBorderSizePx" }

local function UFSizeSpec(inst)
    local s, kind = inst.tbl, inst.kind
    if kind == "cast" then
        return { getStep = function() return s.castBorderSize or 1 end, setStep = function(st) s.castBorderSize = st end,
            getTex = function() return s.castBorderStyle or "solid" end,
            getPx = function() return s.castBorderSizePx end, setPx = function(x) s.castBorderSizePx = x end }
    elseif kind == "power" then
        return { getStep = function() return s.powerBorderSize or 0 end, setStep = function(st) s.powerBorderSize = st end,
            getTex = function() return PowerStyle(s) end,
            getPx = function() return s.powerBorderSizePx end, setPx = function(x) s.powerBorderSizePx = x end }
    end
    return { getStep = function() return s.borderSize or 1 end, setStep = function(st) s.borderSize = st end,
        getTex = function() return s.borderTexture or "solid" end,
        getPx = function() return s.borderSizePx end, setPx = function(x) s.borderSizePx = x end }
end

-- A mini frame's Border Size override is a step of its donor's border: the
-- step that draws px (the donor's exact size counts at the donor's own step).
local function MiniStepFor(ns, unit, px)
    local donor = ns.GetMiniDonorSettings and ns.GetMiniDonorSettings(unit)
    if not donor then return nil end
    local tex, dStep = donor.borderTexture or "solid", donor.borderSize or 1
    for step = 0, 4 do
        local shown = (step == dStep) and EllesmereUI.BorderPx(donor.borderSizePx, step, tex) or nil
        if (shown or EllesmereUI.BorderLegacyPx(step, tex)) == px then return step end
    end
    return nil
end
local function MiniPx(ns, unit, step)
    local donor = ns.GetMiniDonorSettings and ns.GetMiniDonorSettings(unit)
    if not donor then return nil end
    local tex = donor.borderTexture or "solid"
    local shown = (step == (donor.borderSize or 1)) and EllesmereUI.BorderPx(donor.borderSizePx, step, tex) or nil
    return shown or EllesmereUI.BorderLegacyPx(step, tex)
end

-- The page's own reload (the frames and the kept unit previews).
local function UFReload(ns)
    local env = ns._UFO_OptEnv
    if env and env.ReloadAndUpdate then env.ReloadAndUpdate()
    elseif ns.ReloadFrames then ns.ReloadFrames() end
end

-- The class power pips take their radius when they are built, so a radius
-- change (or an Undo, which may put one back) rebuilds them through the
-- radius cog's own follow-up, frames._toggleClassPower. That call also
-- stores the class power style into player.classPowerStyle and
-- showClassPowerBar; both are put back exactly as they were stored, so the
-- look control changes the radius alone.
local function RebuildPips(ns)
    local rec = Looks.Held()
    if rec and rec.ctl ~= "radius" then return end
    local p = UFProfile()
    local s = p and p.player
    local toggle = ns.frames and ns.frames._toggleClassPower
    if type(s) ~= "table" or not toggle or not Modern(ns, s) then return end
    local style, shown = rawget(s, "classPowerStyle"), rawget(s, "showClassPowerBar")
    toggle()
    rawset(s, "classPowerStyle", style)
    rawset(s, "showClassPowerBar", shown)
end

local function UFBarsRefresh()
    local ns = UFNS()
    if not ns then return end
    UFReload(ns)
    RebuildPips(ns)
    -- The cast bars' size matches read the border's reach.
    for i = 1, #UF_CAST_MATCH do EllesmereUI.ReapplyMatchPads(UF_CAST_MATCH[i] .. "Castbar") end
end

local function UFAuraRefresh()
    local ns = UFNS()
    if ns then UFReload(ns) end
end

Looks.Register({
    tab = "bars", id = "unitframes", order = 10, folder = UF_FOLDER, style = "unitframes",
    label = EllesmereUI.L("Unit Frames"),
    sub = EllesmereUI.L("health, power, cast bars, class pips"),
    open = { UF_FOLDER, "Main Frames", "DISPLAY" },
    profile = UFProfile,
    instances = UFEach(UFFrames),
    refresh = UFBarsRefresh,
    controls = {
        radius = {
            instances = UFEach(function(out, ns, p)
                UFFrames(out, ns, p)
                UFCasts(out, ns, p, true)
                if type(p.player) == "table" and UFLive(ns, "player") then
                    out[#out + 1] = { tbl = p.player, path = { "player" }, unit = "player", kind = "pips",
                        bankPath = UFBank("player", "pips") }
                end
            end),
            get = function(inst)
                local s, kind = inst.tbl, inst.kind
                if kind == "cast" then
                    if CastOff(inst.unit, s) or not Round(CastRoundStyle(s)) then return nil end
                    return s.castbarCornerRadius or 0
                elseif kind == "pips" then
                    if not Modern(UFNS(), s) then return nil end
                    return s.classPowerCornerRadius or 0
                end
                if kind == "boss" and s.borderCustom ~= true then return nil end
                if not Round(s.borderTexture) then return nil end
                return s.cornerRadius or 0
            end,
            keys = function(inst, v, add)
                local kind = inst.kind
                if kind == "cast" then add("castbarCornerRadius")
                elseif kind == "pips" then add("classPowerCornerRadius")
                else add("cornerRadius") end
            end,
            set = function(inst, v)
                local kind = inst.kind
                if kind == "cast" then inst.tbl.castbarCornerRadius = v
                elseif kind == "pips" then inst.tbl.classPowerCornerRadius = v
                else inst.tbl.cornerRadius = v end
            end,
            skip = function(inst)
                local s, kind = inst.tbl, inst.kind
                if kind == "cast" then
                    if CastOff(inst.unit, s) then return NoteCastOff() end
                    if not Round(CastRoundStyle(s)) then return NoteRound() end
                    return nil
                elseif kind == "pips" then
                    if not Modern(UFNS(), s) then return NoteModern() end
                    return nil
                end
                if kind == "boss" and s.borderCustom ~= true then return "optin" end
                if not Round(s.borderTexture) then return NoteRound() end
            end,
        },
        -- Corner Radius Sides (the frames' Corner Radius cogs, the main frames'
        -- and the boss frames'): each frame's round corners bits, written as
        -- its own cog writes them. Cast bars and pips have no sides.
        corners = {
            instances = UFEach(UFFrames),
            get = function(inst)
                local s = inst.tbl
                if inst.kind == "boss" and s.borderCustom ~= true then return nil end
                if not Round(s.borderTexture) then return nil end
                return s.cornerMask or 15
            end,
            keys = function(inst, v, add) add("cornerMask") end,
            set = function(inst, v) inst.tbl.cornerMask = v end,
            skip = function(inst)
                local s = inst.tbl
                if inst.kind == "boss" and s.borderCustom ~= true then return "optin" end
                if not Round(s.borderTexture) then return NoteRound() end
            end,
        },
        borderStyle = {
            instances = UFEach(function(out, ns, p)
                UFFrames(out, ns, p)
                UFCasts(out, ns, p, false)
                UFPowers(out, ns, p)
            end),
            get = function(inst)
                local s, kind = inst.tbl, inst.kind
                if kind == "cast" then
                    if s.castBorderCustom ~= true then return nil end
                    return s.castBorderStyle or "solid"
                elseif kind == "power" then
                    return PowerStyle(s)
                end
                if kind == "boss" and s.borderCustom ~= true then return nil end
                return s.borderTexture or "solid"
            end,
            keys = function(inst, v, add)
                local list = (inst.kind == "cast" and UF_CAST_STYLE_KEYS)
                    or (inst.kind == "power" and UF_POWER_STYLE_KEYS) or UF_FRAME_STYLE_KEYS
                for i = 1, #list do add(list[i]) end
            end,
            set = function(inst, v)
                local ns = UFNS()
                if inst.kind == "cast" then ns.UF_PickCastBorderStyle(inst.tbl, v)
                elseif inst.kind == "power" then ns.UF_PickPowerBorderStyle(inst.tbl, v)
                else ns.UF_PickFrameBorderStyle(inst.tbl, v) end
            end,
            skip = function(inst)
                local s, kind = inst.tbl, inst.kind
                if kind == "cast" and s.castBorderCustom ~= true then return "optin" end
                if kind == "boss" and s.borderCustom ~= true then return "optin" end
            end,
        },
        borderSize = {
            instances = UFEach(function(out, ns, p)
                UFFrames(out, ns, p)
                UFCasts(out, ns, p, false)
                UFPowers(out, ns, p)
                -- A mini frame with its own Border Size; one that follows its
                -- main frame takes that frame's.
                for i = 1, #UF_MINI do
                    local s = p[UF_MINI[i]]
                    if type(s) == "table" and s.borderSizeOverride ~= nil then UFAdd(out, ns, p, UF_MINI[i], "mini") end
                end
            end),
            get = function(inst)
                local s, kind = inst.tbl, inst.kind
                if kind == "mini" then
                    -- Unset only over its defaults (a theme's Clean): it follows
                    -- its main frame, 1 px there.
                    if s.borderSizeOverride == nil then return 1 end
                    return MiniPx(UFNS(), inst.unit, s.borderSizeOverride)
                end
                if kind == "cast" then
                    if s.castBorderCustom ~= true then return nil end
                    return DrawnPx(s.castBorderSize or 1, s.castBorderStyle or "solid", s.castBorderSizePx)
                elseif kind == "power" then
                    return DrawnPx(s.powerBorderSize or 0, PowerStyle(s), s.powerBorderSizePx)
                end
                if kind == "boss" and s.borderCustom ~= true then return nil end
                return DrawnPx(s.borderSize or 1, s.borderTexture or "solid", s.borderSizePx)
            end,
            keys = function(inst, v, add)
                local kind = inst.kind
                if kind == "mini" then add("borderSizeOverride")
                elseif kind == "cast" then add("castBorderSize"); add("castBorderSizePx")
                elseif kind == "power" then add("powerBorderSize"); add("powerBorderSizePx")
                else add("borderSize"); add("borderSizePx") end
            end,
            set = function(inst, v)
                if inst.kind == "mini" then
                    -- The mini frame's Border Size slider writes the step alone
                    -- (read against its main frame as written now).
                    local step = MiniStepFor(UFNS(), inst.unit, v)
                    if step ~= nil then inst.tbl.borderSizeOverride = step end
                    return
                end
                PickPx(UFSizeSpec(inst), v)
            end,
            skip = function(inst, v)
                local s, kind = inst.tbl, inst.kind
                if kind == "cast" and s.castBorderCustom ~= true then return "optin" end
                if kind == "boss" and s.borderCustom ~= true then return "optin" end
                if kind == "mini" and MiniStepFor(UFNS(), inst.unit, v) == nil then return NoteStep() end
            end,
        },
        borderColor = {
            instances = UFEach(function(out, ns, p)
                UFFrames(out, ns, p)
                UFCasts(out, ns, p, false)
                UFPowers(out, ns, p)
                -- A mini frame's own gradient (its color follows its main frame).
                for i = 1, #UF_MINI do
                    local s = p[UF_MINI[i]]
                    if type(s) == "table" and s.borderGradientOverride then UFAdd(out, ns, p, UF_MINI[i], "mini") end
                end
            end),
            get = function(inst)
                local ns, s, kind = UFNS(), inst.tbl, inst.kind
                local def = ns.UF_BorderGradientDefault
                if kind == "cast" then
                    if s.castBorderCustom ~= true then return nil end
                    local size = s.castBorderSize or 1
                    return ColorValue(s, "castBorder",
                        size > 0 and EllesmereUI.GetBorderGradientPainter(s.castBorderStyle or "solid") ~= nil, nil, def)
                elseif kind == "power" then
                    local size = s.powerBorderSize or 0
                    return ColorValue(s, "powerBorder",
                        size > 0 and EllesmereUI.GetBorderGradientPainter(PowerStyle(s)) ~= nil, nil, def)
                elseif kind == "mini" then
                    -- Its own gradient over its main frame's color; off, or
                    -- one its border cannot draw, it draws that frame's color
                    -- (counted there).
                    if not s.borderGradientEnabled then return nil end
                    local donor = ns.GetMiniDonorSettings(inst.unit) or EMPTY
                    if (s.borderSizeOverride or donor.borderSize or 1) <= 0
                       or not ns.UF_BorderGradientPainter(donor) then return nil end
                    local v = ColorValue(donor, "border", false, nil, def)
                    local e = s.borderGradientColor or def or BLACK
                    v.mode, v.dir = "gradient", (s.borderGradientDir == "VERTICAL") and "VERTICAL" or "HORIZONTAL"
                    v.er, v.eg, v.eb, v.ea, v.endMode = e.r or 0, e.g or 0, e.b or 0, 1, s.borderGradientEndMode
                    return v
                elseif kind == "boss" then
                    if s.borderCustom ~= true then return nil end
                    return ColorValue(s, "border", ns.UF_BorderGradientPainter(s) ~= nil, nil, def)
                end
                return ColorValue(s, "border", ns.UF_BorderGradientPainter(s) ~= nil, "borderClassColored", def)
            end,
            keys = function(inst, v, add)
                local kind = inst.kind
                if kind == "cast" or kind == "power" then
                    local pre = (kind == "cast") and "castBorder" or "powerBorder"
                    add(pre .. "Color"); add(pre .. "Alpha")
                    add(pre .. "GradientEnabled"); add(pre .. "GradientDir"); add(pre .. "GradientColor")
                    return
                end
                if kind ~= "mini" then add("borderColor"); add("borderAlpha"); add("borderClassColored") end
                add("borderGradientEnabled"); add("borderGradientDir"); add("borderGradientColor"); add("borderGradientEndMode")
            end,
            supports = function(inst, v)
                local kind = inst.kind
                -- A mini frame's own gradient has the End Class chip; Custom
                -- and Class Colored turn it off (its color is its main frame's).
                if kind == "frame" or kind == "mini" then return ColorSupports(v, true, true) end
                return ColorSupports(v, false, true)
            end,
            set = function(inst, v)
                local ns, s, kind = UFNS(), inst.tbl, inst.kind
                if kind == "cast" then
                    ns.UF_PickBarBorderColor(s, "castBorder", v, s.castBorderStyle or "solid", s.castBorderSize or 1)
                elseif kind == "power" then
                    ns.UF_PickBarBorderColor(s, "powerBorder", v, PowerStyle(s), s.powerBorderSize or 0)
                elseif kind == "mini" then
                    ns.UF_PickMiniBorderGradient(s, v)
                elseif kind == "boss" then
                    ns.UF_PickBossBorderColor(s, v)
                else
                    ns.UF_PickFrameBorderColor(s, v)
                end
            end,
            skip = function(inst, v)
                local ns, s, kind = UFNS(), inst.tbl, inst.kind
                local grad = v.mode == "gradient"
                if kind == "cast" then
                    if s.castBorderCustom ~= true then return "optin" end
                    if (s.castBorderSize or 1) <= 0 then return NoteSize() end
                    if grad and not EllesmereUI.GetBorderGradientPainter(s.castBorderStyle or "solid") then return NoteGradient() end
                elseif kind == "power" then
                    if grad and (s.powerBorderSize or 0) <= 0 then return NoteSize() end
                    if grad and not EllesmereUI.GetBorderGradientPainter(PowerStyle(s)) then return NoteGradient() end
                elseif kind == "mini" then
                    local donor = ns.GetMiniDonorSettings(inst.unit) or EMPTY
                    if grad and (s.borderSizeOverride or donor.borderSize or 1) <= 0 then return NoteSize() end
                    if grad and not ns.UF_BorderGradientPainter(donor) then return NoteGradient() end
                    return nil
                elseif kind == "boss" then
                    if s.borderCustom ~= true then return "optin" end
                    if (s.borderSize or 1) <= 0 then return NoteSize() end
                    if grad and not ns.UF_BorderGradientPainter(s) then return NoteGradient() end
                else
                    if grad and not ns.UF_BorderGradientPainter(s) then return NoteGradient() end
                    return nil
                end
                -- The cast, power and boss borders have no End chip.
                if grad and v.endMode then return NoteClassEnd() end
            end,
        },
        texture = {
            instances = UFEach(function(out, ns, p)
                for i = 1, #UF_MAIN do UFAdd(out, ns, p, UF_MAIN[i], "frame") end
                -- The boss and mini frames' own texture; Inherit follows
                -- their main frame.
                local own = { "boss", UF_MINI[1], UF_MINI[2], UF_MINI[3] }
                for i = 1, #own do
                    local s = p[own[i]]
                    local t = type(s) == "table" and s.healthBarTexture
                    if t and t ~= "inherit" then UFAdd(out, ns, p, own[i], "own") end
                end
            end),
            -- A boss or mini frame read over a copy of its defaults (a theme's
            -- Clean: tbl is then not the live table) draws what the main frames
            -- draw. It is never answered as Inherit: a frame on Inherit is not
            -- listed, so the way back could not reach it.
            get = function(inst)
                local v = inst.tbl.healthBarTexture
                local clean = inst.kind == "own" and inst.tbl ~= inst.live and (v == nil or v == "inherit")
                if (v == nil and inst.kind == "frame") or clean then
                    local p = UFProfile()
                    v = p and p.healthBarTexture
                end
                return v or "none"
            end,
            keys = function(inst, v, add) add("healthBarTexture") end,
            supports = function(inst, v) return HasTexture(UFNS(), v) end,
            set = function(inst, v) inst.tbl.healthBarTexture = v end,
            -- The Style page keeps every frame's own texture per style.
            slotKey = function(inst) return inst.unit .. ".healthBarTexture" end,
        },
    },
})

-------------------------------------------------------------------------------
--  Unit Frames: the buff and debuff icons (Icons)
-------------------------------------------------------------------------------
local UF_AURA_UNITS = { "player", "target", "focus", "boss" }
local UF_AURA_STYLE_KEYS = { "auraBorderTexture", "auraBorderTextureOffset", "auraBorderTextureOffsetY",
    "auraBorderTextureShiftX", "auraBorderTextureShiftY", "auraBorderBehind", "auraBorderBehindUnitFrame",
    "auraBorderR", "auraBorderG", "auraBorderB", "auraBorderA", "auraBorderSize", "auraBorderSizePx" }

local function UFAuraUnits(out, ns, p)
    for i = 1, #UF_AURA_UNITS do UFAdd(out, ns, p, UF_AURA_UNITS[i], "aura") end
end

Looks.Register({
    tab = "icons", id = "ufauras", order = 30, folder = UF_FOLDER, style = "unitframes",
    label = EllesmereUI.L("Unit Frames"),
    sub = EllesmereUI.L("auras"),
    open = { UF_FOLDER, "Main Frames", "BUFFS AND DEBUFFS" },
    profile = UFProfile,
    instances = UFEach(UFAuraUnits),
    refresh = UFAuraRefresh,
    controls = {
        radius = {
            get = function(inst)
                local s = inst.tbl
                if not Round(s.auraBorderTexture or "solid") then return nil end
                return s.auraBorderCornerRadius or 0
            end,
            keys = function(inst, v, add) add("auraBorderCornerRadius") end,
            set = function(inst, v) inst.tbl.auraBorderCornerRadius = v end,
            skip = function(inst)
                if not Round(inst.tbl.auraBorderTexture or "solid") then return NoteRound() end
            end,
        },
        crop = {
            -- Each frame's buffs and debuffs; a mini frame keeps its own crop (its
            -- other aura settings come from the frame it copies auras from).
            instances = UFEach(function(out, ns, p)
                local units = { UF_AURA_UNITS[1], UF_AURA_UNITS[2], UF_AURA_UNITS[3], UF_AURA_UNITS[4],
                    UF_MINI[1], UF_MINI[2], UF_MINI[3] }
                for i = 1, #units do
                    local s = p[units[i]]
                    if type(s) == "table" and UFLive(ns, units[i]) then
                        local bank = UFBank(units[i], "aura")
                        out[#out + 1] = { tbl = s, path = { units[i] }, unit = units[i], key = "buffCropPercent", bankPath = bank }
                        out[#out + 1] = { tbl = s, path = { units[i] }, unit = units[i], key = "debuffCropPercent", bankPath = bank }
                    end
                end
            end),
            get = function(inst) return EllesmereUI.CropPercent(inst.tbl[inst.key]) end,
            keys = function(inst, v, add) add(inst.key) end,
            set = function(inst, v) inst.tbl[inst.key] = v end,
        },
        borderStyle = {
            get = function(inst) return inst.tbl.auraBorderTexture or "solid" end,
            keys = function(inst, v, add)
                for i = 1, #UF_AURA_STYLE_KEYS do add(UF_AURA_STYLE_KEYS[i]) end
            end,
            set = function(inst, v)
                UFNS().UF_PickAuraBorderStyle(inst.tbl, v)
            end,
        },
        borderSize = {
            get = function(inst)
                local s = inst.tbl
                return DrawnPx(s.auraBorderSize or 1, s.auraBorderTexture or "solid", s.auraBorderSizePx)
            end,
            keys = function(inst, v, add) add("auraBorderSize"); add("auraBorderSizePx") end,
            set = function(inst, v)
                local s = inst.tbl
                PickPx({ getStep = function() return s.auraBorderSize or 1 end,
                    setStep = function(st) s.auraBorderSize = st end,
                    getTex = function() return s.auraBorderTexture or "solid" end,
                    getPx = function() return s.auraBorderSizePx end,
                    setPx = function(x) s.auraBorderSizePx = x end }, v)
            end,
        },
        borderColor = {
            supports = { custom = true },
            get = function(inst)
                local s = inst.tbl
                return { mode = "custom", r = s.auraBorderR or 0, g = s.auraBorderG or 0, b = s.auraBorderB or 0,
                    a = s.auraBorderA or 1 }
            end,
            keys = function(inst, v, add)
                add("auraBorderR"); add("auraBorderG"); add("auraBorderB"); add("auraBorderA")
            end,
            -- The swatch's write: the four channels.
            set = function(inst, v)
                local s = inst.tbl
                s.auraBorderR, s.auraBorderG, s.auraBorderB, s.auraBorderA = v.r, v.g, v.b, v.a or 1
            end,
        },
    },
})

-------------------------------------------------------------------------------
--  Player Aura Bars: the default Buffs and Debuffs bars and every custom bar,
--  the spec buckets' included (Icons). Outside Spec Overrides (the whole tab
--  is), so no instance gives a path.
-------------------------------------------------------------------------------
local PAB_STYLE_KEYS = { "borderTexture", "borderTextureOffset", "borderTextureOffsetY", "borderTextureShiftX",
    "borderTextureShiftY", "borderR", "borderG", "borderB", "borderA", "borderBehind", "borderSize", "borderSizePx" }
local PAB_COLOR_KEYS = { "borderR", "borderG", "borderB", "borderA",
    "borderGradientEnabled", "borderGradientDir", "borderGradientColor" }

local function PABInstances(out)
    local ns, p = UFNS(), UFProfile()
    local s = p and p.playerAuraBars
    if not (ns and type(s) == "table") then return end
    -- The default bars' tables are made on their first write: until then
    -- the bar is drawn from its fallbacks and the write that makes the
    -- table is recorded on the bar root (Undo removes the table again). A
    -- theme leaves a bar whose table is not made yet (the module makes it
    -- when it builds the bars): going back could not take the table away.
    local db, dd = rawget(s, "defaultBuffs"), rawget(s, "defaultDebuffs")
    out[#out + 1] = { tbl = db, root = s, rootKey = "defaultBuffs", isBuff = true,
        bankPath = (type(db) == "table") and { "playerAuraBars", "defaultBuffs" } or nil }
    out[#out + 1] = { tbl = dd, root = s, rootKey = "defaultDebuffs", isBuff = false,
        bankPath = (type(dd) == "table") and { "playerAuraBars", "defaultDebuffs" } or nil }
    local first = #out + 1
    local function AddList(list, isBuff)
        if type(list) ~= "table" then return end
        for i = 1, #list do
            if type(list[i]) == "table" then out[#out + 1] = { tbl = list[i], isBuff = isBuff } end
        end
    end
    AddList(ns.PAB_CustomBuffBars and ns.PAB_CustomBuffBars(), true)
    AddList(ns.PAB_CustomDebuffBars and ns.PAB_CustomDebuffBars(), false)
    local st = s.pabSpecBars
    if type(st) == "table" then
        local keys = SortedKeys(st)
        for i = 1, #keys do
            local b = st[keys[i]]
            if type(b) == "table" then
                AddList(b.buffBars, true)
                AddList(b.debuffBars, false)
            end
        end
    end
    -- A custom bar goes by its id (one counter for every list and bucket, never
    -- reused); an id two bars share names neither.
    local uses = {}
    for i = first, #out do
        local id = out[i].tbl.id
        if id ~= nil then uses[id] = (uses[id] or 0) + 1 end
    end
    for i = first, #out do
        local id = out[i].tbl.id
        if (type(id) == "number" or type(id) == "string") and uses[id] == 1 then
            out[i].bankPath = { "playerAuraBars", "#" .. tostring(id) }
        end
    end
end

local function PABCfg(inst) return inst.tbl or EMPTY end
local function PABEnsure(inst)
    if not inst.tbl then
        local ns = UFNS()
        inst.tbl = inst.isBuff and ns.PAB_DefaultBuffsCfg(inst.root) or ns.PAB_DefaultDebuffsCfg(inst.root)
    end
    return inst.tbl
end
-- The keys of a bar, or the bar root's table key while the table is not made.
local function PABKeys(inst, add, list)
    if inst.tbl == nil then
        add(inst.rootKey, inst.root)
        return
    end
    for i = 1, #list do add(list[i]) end
end
local function PABMask(inst) return UFNS().PAB_IsMaskShape(PABCfg(inst).iconShape) end
local function PABSolid(cfg) return (cfg.borderTexture or "solid") == "solid" end

-- The pages' own applies: the default bars' restyle and live config, and
-- every custom bar's reload (the spec buckets' too).
local function PABRefresh()
    local ns = UFNS()
    if not ns then return end
    if ns.PAB_Restyle then ns.PAB_Restyle() end
    if ns.PAB_ApplyLiveConfig then
        ns.PAB_ApplyLiveConfig(true)
        ns.PAB_ApplyLiveConfig(false)
    end
    if ns.PAB_ReloadAllCustomBars then ns.PAB_ReloadAllCustomBars() end
end

Looks.Register({
    tab = "icons", id = "playerauras", order = 50, folder = UF_FOLDER, style = "playerauras",
    label = EllesmereUI.L("Player Aura Bars"),
    open = { UF_FOLDER, "Player Aura Bars" },
    profile = UFProfile,
    instances = PABInstances,
    refresh = PABRefresh,
    controls = {
        radius = {
            get = function(inst)
                local cfg = PABCfg(inst)
                if PABMask(inst) or not Round(cfg.borderTexture) then return nil end
                return cfg.borderCornerRadius or 0
            end,
            keys = function(inst, v, add) PABKeys(inst, add, { "borderCornerRadius" }) end,
            set = function(inst, v) PABEnsure(inst).borderCornerRadius = v end,
            skip = function(inst)
                if PABMask(inst) then return NoteShape() end
                if not Round(PABCfg(inst).borderTexture) then return NoteRound() end
            end,
        },
        crop = {
            get = function(inst) return EllesmereUI.CropPercent(PABCfg(inst).iconCropPercent) end,
            keys = function(inst, v, add) PABKeys(inst, add, { "iconCropPercent" }) end,
            set = function(inst, v) PABEnsure(inst).iconCropPercent = v end,
        },
        borderStyle = {
            get = function(inst)
                if PABMask(inst) then return nil end
                return PABCfg(inst).borderTexture or "solid"
            end,
            keys = function(inst, v, add) PABKeys(inst, add, PAB_STYLE_KEYS) end,
            set = function(inst, v)
                UFNS().PAB_PickBorderStyle(PABEnsure(inst), v)
            end,
            skip = function(inst) if PABMask(inst) then return NoteShape() end end,
        },
        borderSize = {
            get = function(inst)
                if PABMask(inst) then return nil end
                local cfg = PABCfg(inst)
                return DrawnPx(cfg.borderSize or 1, cfg.borderTexture or "solid", cfg.borderSizePx)
            end,
            keys = function(inst, v, add) PABKeys(inst, add, { "borderSize", "borderSizePx" }) end,
            set = function(inst, v)
                local cfg = PABEnsure(inst)
                PickPx({ getStep = function() return cfg.borderSize or 1 end,
                    setStep = function(st) cfg.borderSize = st end,
                    getTex = function() return cfg.borderTexture or "solid" end,
                    getPx = function() return cfg.borderSizePx end,
                    setPx = function(x) cfg.borderSizePx = x end }, v)
            end,
            -- A custom shape's ring is on or off (a None..Strong dropdown).
            skip = function(inst) if PABMask(inst) then return NoteShape() end end,
        },
        borderColor = {
            supports = function(inst, v) return ColorSupports(v, false, true) end,
            get = function(inst)
                local cfg = PABCfg(inst)
                local drawn = PABSolid(cfg) and not PABMask(inst) and (cfg.borderSize or 1) > 0
                if drawn and cfg.borderGradientEnabled then
                    local e = cfg.borderGradientColor
                    return { mode = "gradient", r = cfg.borderR or 0, g = cfg.borderG or 0, b = cfg.borderB or 0,
                        a = cfg.borderA or 1, dir = (cfg.borderGradientDir == "VERTICAL") and "VERTICAL" or "HORIZONTAL",
                        er = e and e.r or 0.20, eg = e and e.g or 0.20, eb = e and e.b or 0.80, ea = 1 }
                end
                return { mode = "custom", r = cfg.borderR or 0, g = cfg.borderG or 0, b = cfg.borderB or 0, a = cfg.borderA or 1 }
            end,
            keys = function(inst, v, add) PABKeys(inst, add, PAB_COLOR_KEYS) end,
            set = function(inst, v) UFNS().PAB_PickBorderColor(PABEnsure(inst), v) end,
            skip = function(inst, v)
                if v.mode ~= "gradient" then return nil end
                local cfg = PABCfg(inst)
                if PABMask(inst) then return NoteShape() end
                if not PABSolid(cfg) then return NoteSolid() end
                if (cfg.borderSize or 1) <= 0 then return NoteSize() end
                -- No End chip on this border.
                if v.endMode then return NoteClassEnd() end
            end,
        },
        shape = {
            get = function(inst) return PABCfg(inst).iconShape or "none" end,
            keys = function(inst, v, add) PABKeys(inst, add, { "iconShape", "borderSize" }) end,
            set = function(inst, v)
                -- A none / custom-shape crossing swaps the bar's Border Size control.
                UFNS().PAB_PickIconShape(PABEnsure(inst), v)
            end,
            -- A custom shape needs the Solid border (the dropdown greys it).
            skip = function(inst, v)
                if UFNS().PAB_IsMaskShape(v) and not PABSolid(PABCfg(inst)) then return NoteSolid() end
            end,
        },
    },
})

-------------------------------------------------------------------------------
--  Raid & Party Frames: the cells (Bars)
--  One settings table serves raid and party; the Party tab writes party_<key>
--  while its section is Custom. A party value of its own is written where one
--  is stored (with its exact-size companion), never made here: elsewhere the
--  party reads the raid value, which the raid row writes. Class Colored and
--  the gradient are the Raid tab's alone. The raid size tiers
--  (raidSizeOverrides) hold layout only, so the base values reach every size.
-------------------------------------------------------------------------------
local function RFNS() return ModNS(RF_FOLDER) end

local function PartyCustom(ns, key)
    local sec = ns._PARTY_KEY_SECTION and ns._PARTY_KEY_SECTION[key]
    return sec ~= nil and ns._IsPartySectionCustom ~= nil and ns._IsPartySectionCustom(sec) == true
end
-- A party value the Party tab holds: stored (a companion while its sibling is).
local function PartyHas(ns, p, key)
    if not PartyCustom(ns, key) then return false end
    local sib = ns._PARTY_PX_SIBLING and ns._PARTY_PX_SIBLING[key]
    if sib then return rawget(p, "party_" .. sib) ~= nil end
    return rawget(p, "party_" .. key) ~= nil
end
-- The party's read of a key (the party proxy's rule).
local function PartyGet(ns, p, key)
    if PartyCustom(ns, key) then
        local sib = ns._PARTY_PX_SIBLING and ns._PARTY_PX_SIBLING[key]
        if sib and rawget(p, "party_" .. sib) ~= nil then return rawget(p, "party_" .. key) end
        local v = rawget(p, "party_" .. key)
        if v ~= nil then return v end
    end
    return p[key]
end
local function PartyWriter(ns, p)
    return function(key, v)
        if PartyHas(ns, p, key) then p["party_" .. key] = v end
    end
end
-- One of the control's keys sits in a party section of its own (Custom),
-- whether or not the party stores a value for it yet.
local function AnyPartySection(ns, list)
    for i = 1, #list do
        if PartyCustom(ns, list[i]) then return true end
    end
    return false
end
-- The raid instance, then the party one while a section of the control is the
-- party's own (a theme's name of its own: it comes and goes with the party's
-- sections, never with a value a pick clears). With no party value stored it
-- reads the raid's and writes nothing.
local function RFCells(list)
    return function(out)
        local ns, p = RFNS(), RFProfile()
        if not (ns and p) then return end
        out[#out + 1] = { tbl = p, path = {} }
        if AnyPartySection(ns, list) then out[#out + 1] = { tbl = p, path = {}, party = true, bankPath = { "#party" } } end
    end
end
-- Read and write through the instance's side.
local function RFRead(inst, key)
    if inst.party then return PartyGet(RFNS(), inst.tbl, key) end
    return inst.tbl[key]
end
local function RFKeys(inst, add, list)
    local pre = inst.party and "party_" or ""
    for i = 1, #list do add(pre .. list[i]) end
end

local RF_STYLE_KEYS = { "borderTexture", "borderTextureOffset", "borderTextureOffsetY", "borderTextureShiftX",
    "borderTextureShiftY", "borderColor", "borderBehind", "borderSize", "borderSizePx" }
local RF_RADIUS_KEYS = { "cornerRadius" }
local RF_CORNER_KEYS = { "cornerMask" }
local RF_SIZE_KEYS = { "borderSize", "borderSizePx" }
local RF_PARTY_COLOR_KEYS = { "borderColor", "borderAlpha" }
local RF_RAID_COLOR_KEYS = { "borderColor", "borderAlpha", "borderClassColored", "borderGradientEnabled",
    "borderGradientDir", "borderGradientColor", "borderGradientEndMode" }
local RF_TEXTURE_KEYS = { "healthBarTexture" }

local function RFEndColor(ns, p)
    local r, g, b = ns.RF_BorderGradientRGB(p)
    return { r = r, g = g, b = b }
end
-- The raid border's color value (Class Colored and the gradient included).
local function RFRaidColor(ns, p)
    return ColorValue(p, "border", ns.RF_BorderGradientPainter(p) ~= nil, "borderClassColored", RFEndColor(ns, p))
end

local function RFRefresh()
    local ns = RFNS()
    if not ns then return end
    if ns._BumpAbsorbGen then ns._BumpAbsorbGen() end
    local env = ns._RFO_OptEnv
    if env and env.ReloadAndUpdate then env.ReloadAndUpdate()
    elseif ns.ReloadFrames then ns.ReloadFrames() end
end

Looks.Register({
    tab = "bars", id = "raidframes", order = 30, folder = RF_FOLDER, style = "raidframes",
    label = EllesmereUI.L("Raid & Party Frames"),
    sub = EllesmereUI.L("cells"),
    open = { RF_FOLDER, "Frames", "FRAME DISPLAY" },
    profile = RFProfile,
    instances = RFCells(RF_STYLE_KEYS),
    refresh = RFRefresh,
    controls = {
        radius = {
            instances = RFCells(RF_RADIUS_KEYS),
            get = function(inst)
                if not Round(RFRead(inst, "borderTexture")) then return nil end
                return RFRead(inst, "cornerRadius") or 0
            end,
            keys = function(inst, v, add) RFKeys(inst, add, RF_RADIUS_KEYS) end,
            set = function(inst, v)
                if inst.party then PartyWriter(RFNS(), inst.tbl)("cornerRadius", v)
                else inst.tbl.cornerRadius = v end
            end,
            skip = function(inst)
                if not Round(RFRead(inst, "borderTexture")) then return NoteRound() end
            end,
        },
        -- Corner Radius Sides (the cells' Corner Radius cog): the round corners
        -- bits, the party's own while its section is Custom, written as the
        -- cog writes them.
        corners = {
            instances = RFCells(RF_CORNER_KEYS),
            get = function(inst)
                if not Round(RFRead(inst, "borderTexture")) then return nil end
                return RFRead(inst, "cornerMask") or 15
            end,
            keys = function(inst, v, add) RFKeys(inst, add, RF_CORNER_KEYS) end,
            set = function(inst, v)
                if inst.party then PartyWriter(RFNS(), inst.tbl)("cornerMask", v)
                else inst.tbl.cornerMask = v end
            end,
            skip = function(inst)
                if not Round(RFRead(inst, "borderTexture")) then return NoteRound() end
            end,
        },
        borderStyle = {
            instances = RFCells(RF_STYLE_KEYS),
            get = function(inst) return RFRead(inst, "borderTexture") or "solid" end,
            keys = function(inst, v, add) RFKeys(inst, add, RF_STYLE_KEYS) end,
            set = function(inst, v)
                local ns, p = RFNS(), inst.tbl
                if inst.party then
                    ns.RFO_PickBorderStyle(PartyWriter(ns, p), function() return PartyGet(ns, p, "borderSizePx") end, v)
                else
                    ns.RFO_PickBorderStyle(function(k, x) p[k] = x end, function() return p.borderSizePx end, v)
                end
            end,
        },
        borderSize = {
            instances = RFCells(RF_SIZE_KEYS),
            get = function(inst)
                return DrawnPx(RFRead(inst, "borderSize") or 1, RFRead(inst, "borderTexture") or "solid",
                    RFRead(inst, "borderSizePx"))
            end,
            keys = function(inst, v, add) RFKeys(inst, add, RF_SIZE_KEYS) end,
            set = function(inst, v)
                local ns, p = RFNS(), inst.tbl
                local write = inst.party and PartyWriter(ns, p) or function(k, x) p[k] = x end
                PickPx({ getStep = function() return RFRead(inst, "borderSize") or 1 end,
                    setStep = function(st) write("borderSize", st) end,
                    getTex = function() return RFRead(inst, "borderTexture") or "solid" end,
                    getPx = function() return RFRead(inst, "borderSizePx") end,
                    setPx = function(x) write("borderSizePx", x) end }, v)
            end,
        },
        borderColor = {
            instances = RFCells(RF_PARTY_COLOR_KEYS),
            supports = function(inst, v) return ColorSupports(v, true, true) end,
            get = function(inst)
                local ns, p = RFNS(), inst.tbl
                local raid = RFRaidColor(ns, p)
                if not inst.party or raid.mode ~= "custom" then return raid end
                -- Under a custom color the party draws its own.
                local c = PartyGet(ns, p, "borderColor") or BLACK
                return { mode = "custom", r = c.r or 0, g = c.g or 0, b = c.b or 0, a = PartyGet(ns, p, "borderAlpha") or 1 }
            end,
            keys = function(inst, v, add) RFKeys(inst, add, inst.party and RF_PARTY_COLOR_KEYS or RF_RAID_COLOR_KEYS) end,
            set = function(inst, v)
                local ns, p = RFNS(), inst.tbl
                if not inst.party then
                    ns.RFO_PickBorderColor(p, v)
                    return
                end
                -- The party's own color under a custom color or a gradient's
                -- Start; Class Colored and the gradient come from the raid.
                if v.mode == "class" then return end
                local write = PartyWriter(ns, p)
                write("borderColor", { r = v.r, g = v.g, b = v.b })
                if v.mode == "custom" then write("borderAlpha", v.a or 1) end
            end,
            skip = function(inst, v)
                local ns, p = RFNS(), inst.tbl
                -- The gradient is the raid border's: where the raid cannot take
                -- it, the party's Start would only flatten its own color.
                if v.mode == "gradient" and not ns.RF_BorderGradientPainter(p) then return NoteGradient() end
                if inst.party then return nil end
                if v.mode == "class" and ns.RF_CompactOn and ns.RF_CompactOn(p, false) then return NoteCompact() end
            end,
        },
        texture = {
            instances = RFCells(RF_TEXTURE_KEYS),
            get = function(inst) return RFRead(inst, "healthBarTexture") or "atrocity" end,
            keys = function(inst, v, add) RFKeys(inst, add, RF_TEXTURE_KEYS) end,
            supports = function(inst, v) return HasTexture(RFNS(), v) end,
            set = function(inst, v)
                if inst.party then PartyWriter(RFNS(), inst.tbl)("healthBarTexture", v)
                else inst.tbl.healthBarTexture = v end
            end,
            -- The Style page keeps both textures per style. The party's is
            -- named for the EllesmereUI look only where that look stores one
            -- (a party value is never made); elsewhere the party follows the
            -- raid's.
            slotKey = function(inst)
                if not inst.party then return "healthBarTexture" end
                local BS = EllesmereUI.BlizzStyle
                if BS.ProfileStyle("raidframes") == "eui" then return "party_healthBarTexture" end
                local slot = BS.EuiSlot("raidframes")
                if slot and rawget(slot, "party_healthBarTexture") ~= nil then return "party_healthBarTexture" end
                return nil
            end,
        },
    },
})

-------------------------------------------------------------------------------
--  Raid & Party Frames: the base debuff icons, the Debuff Manager tiles and
--  the Buff Manager indicators (Icons). Their rows take every style. A tile
--  that keeps the base value (unset) follows the base icons; a tile with a
--  value of its own takes the pick on itself, as its editor writes it. The
--  tiles and indicators live in the managers' override forks: while a fork is
--  live they are skipped (an override holds them).
-------------------------------------------------------------------------------
-- The base debuffs, then each grid tile of every bucket, then each Icon and
-- Square indicator of every spec bucket. own: a tile key that must be set. A
-- theme knows a tile by its id (one counter for every bucket) and an
-- indicator by its spec bucket and id; the base icons and the Buff Manager's
-- shared crop, which sit in the profile root beside the cells, by names of
-- their own.
local function RFAuras(own, cropOnly)
    return function(out)
        local ns, p = RFNS(), RFProfile()
        if not (ns and p) then return end
        out[#out + 1] = { tbl = p, path = {}, kind = "base", pre = "debuffBorder", bankPath = { "#debuffs" } }
        local dm = rawget(p, "dmDebuff")
        if type(dm) == "table" then
            local function AddTiles(list)
                if type(list) ~= "table" then return end
                for i = 1, #list do
                    local t = list[i]
                    if type(t) == "table" and (t.type == "icons" or (t.type == "square" and not cropOnly))
                       and rawget(t, own) ~= nil then
                        local id = t.id
                        out[#out + 1] = { tbl = t, live = t, kind = "tile", pre = "border", tileId = id,
                            bankPath = (type(id) == "number" or type(id) == "string") and { "dmDebuff", "#" .. tostring(id) } or nil }
                    end
                end
            end
            AddTiles(dm.tiles)
            local st = dm.specTiles
            if type(st) == "table" then
                local keys = SortedKeys(st)
                for i = 1, #keys do
                    local b = st[keys[i]]
                    if type(b) == "table" then AddTiles(b.tiles) end
                end
            end
        end
        local bm = rawget(p, "bm2")
        local specs = type(bm) == "table" and bm.specs
        local anyIcon = false
        if type(specs) == "table" then
            local keys = SortedKeys(specs)
            for i = 1, #keys do
                local inds = type(specs[keys[i]]) == "table" and specs[keys[i]].inds
                if type(inds) == "table" then
                    for j = 1, #inds do
                        local ind = inds[j]
                        if type(ind) == "table" and (ind.type == "icon" or ind.type == "square") then
                            if ind.type == "icon" then anyIcon = true end
                            if not cropOnly then
                                local id = ind.id
                                out[#out + 1] = { tbl = ind, kind = "ind", pre = "indBorder", indId = id,
                                    bankPath = (type(id) == "number" or type(id) == "string")
                                        and { "bm2", "specs", tostring(keys[i]), "#" .. tostring(id) } or nil }
                            end
                        end
                    end
                end
            end
        end
        -- The Buff Manager's icons share one profile-wide crop.
        if cropOnly and anyIcon then out[#out + 1] = { tbl = p, path = {}, kind = "bmcrop", bankPath = { "#bmcrop" } } end
        -- An id two tiles (or two indicators of one bucket) share names neither.
        local uses = {}
        for i = 1, #out do
            local b = out[i].bankPath
            if b and (out[i].kind == "tile" or out[i].kind == "ind") then
                local k = table.concat(b, "\30")
                uses[k] = (uses[k] or 0) + 1
            end
        end
        for i = 1, #out do
            local o = out[i]
            if o.bankPath and (o.kind == "tile" or o.kind == "ind") and uses[table.concat(o.bankPath, "\30")] > 1 then
                o.bankPath = nil
            end
        end
    end
end

-- The module's defaults (its Lite db's profile defaults), read only.
local function RFDefaults()
    local ns = RFNS()
    local db = ns and ns.db
    return db and db._profileDefaults
end
-- A value of an aura border by suffix (k = "Texture", "Size", ...): a tile's
-- unset value is the base icons' (its editor shows the same). Read over a
-- copy of its defaults (a theme's Clean: tbl is then not the live tile), a
-- tile takes the base icons' default.
local function AuraVal(inst, k, fallback)
    local v = inst.tbl[inst.pre .. k]
    if v == nil and inst.kind == "tile" then
        if k == "SizePx" and (inst.tbl.borderSize ~= nil or inst.tbl.borderTexture ~= nil) then return false end
        local p
        if inst.tbl ~= inst.live then p = RFDefaults() else p = RFProfile() end
        v = p and p["debuffBorder" .. k]
    end
    if v == nil then return fallback end
    return v
end
local function AuraHidden(inst) return inst.kind == "ind" and inst.tbl.type == "icon" and inst.tbl.hideIcon == true end
-- The tiles and indicators sit in a fork while a manager override is live.
local function ForkLive(inst)
    if inst.kind == "tile" then
        return EllesmereUI.SpecOverrides_DmActiveInfo ~= nil and EllesmereUI.SpecOverrides_DmActiveInfo() ~= nil
    elseif inst.kind == "ind" then
        return EllesmereUI.SpecOverrides_BmActiveInfo ~= nil and EllesmereUI.SpecOverrides_BmActiveInfo() ~= nil
    end
    return false
end
local function AuraSkip(inst)
    if ForkLive(inst) then return "override" end
    if AuraHidden(inst) then return NoteHidden() end
end
local function AuraKeys(inst, add, list)
    for i = 1, #list do add(inst.pre .. list[i]) end
end

local RF_AURA_STYLE = { "Texture", "TextureOffset", "TextureOffsetY", "TextureShiftX", "TextureShiftY",
    "Color", "Size", "SizePx" }

-- The frames' reload, the Debuff Manager preview, then the Buff Manager's
-- own refresh (its spell lookup, its preview, its aura containers) without
-- a second frames reload or a page rebuild.
local function RFAuraRefresh()
    local ns = RFNS()
    if not ns then return end
    RFRefresh()
    if ns.DMP_RefreshPreview then ns.DMP_RefreshPreview() end
    if _G._ERF_BMRefresh then _G._ERF_BMRefresh(true) end
end

Looks.Register({
    tab = "icons", id = "rfauras", order = 40, folder = RF_FOLDER,
    label = EllesmereUI.L("Raid & Party Frames"),
    sub = EllesmereUI.L("auras"),
    open = { RF_FOLDER, "Debuff Manager" },
    profile = RFProfile,
    instances = RFAuras("borderTexture", false),
    refresh = RFAuraRefresh,
    controls = {
        radius = {
            instances = RFAuras("borderCornerRadius", false),
            get = function(inst)
                if AuraHidden(inst) or not Round(AuraVal(inst, "Texture", "solid")) then return nil end
                return AuraVal(inst, "CornerRadius", 0)
            end,
            keys = function(inst, v, add) AuraKeys(inst, add, { "CornerRadius" }) end,
            set = function(inst, v) inst.tbl[inst.pre .. "CornerRadius"] = v end,
            skip = function(inst)
                local r = AuraSkip(inst)
                if r then return r end
                if not Round(AuraVal(inst, "Texture", "solid")) then return NoteRound() end
            end,
        },
        crop = {
            instances = RFAuras("iconCropPercent", true),
            get = function(inst)
                local key = (inst.kind == "base" and "debuffIconCropPercent")
                    or (inst.kind == "bmcrop" and "bmIconCropPercent") or "iconCropPercent"
                return EllesmereUI.CropPercent(inst.tbl[key])
            end,
            keys = function(inst, v, add)
                add((inst.kind == "base" and "debuffIconCropPercent")
                    or (inst.kind == "bmcrop" and "bmIconCropPercent") or "iconCropPercent")
            end,
            set = function(inst, v)
                local key = (inst.kind == "base" and "debuffIconCropPercent")
                    or (inst.kind == "bmcrop" and "bmIconCropPercent") or "iconCropPercent"
                inst.tbl[key] = v
            end,
            skip = function(inst) if ForkLive(inst) then return "override" end end,
        },
        borderStyle = {
            get = function(inst)
                if AuraHidden(inst) then return nil end
                return AuraVal(inst, "Texture", "solid")
            end,
            keys = function(inst, v, add) AuraKeys(inst, add, RF_AURA_STYLE) end,
            set = function(inst, v)
                local t, pre = inst.tbl, inst.pre
                RFNS().RFO_PickAuraBorderStyle(function(k, x) t[pre .. k] = x end, v)
            end,
            skip = AuraSkip,
        },
        borderSize = {
            instances = RFAuras("borderSize", false),
            get = function(inst)
                if AuraHidden(inst) then return nil end
                return DrawnPx(AuraVal(inst, "Size", 1), AuraVal(inst, "Texture", "solid"), AuraVal(inst, "SizePx", nil))
            end,
            keys = function(inst, v, add) AuraKeys(inst, add, { "Size", "SizePx" }) end,
            set = function(inst, v)
                local t, pre = inst.tbl, inst.pre
                PickPx({ getStep = function() return AuraVal(inst, "Size", 1) end,
                    setStep = function(st) t[pre .. "Size"] = st end,
                    getTex = function() return AuraVal(inst, "Texture", "solid") end,
                    getPx = function() return AuraVal(inst, "SizePx", nil) end,
                    setPx = function(x) t[pre .. "SizePx"] = x end }, v)
            end,
            skip = AuraSkip,
        },
        borderColor = {
            instances = RFAuras("borderColor", false),
            supports = { custom = true },
            get = function(inst)
                if AuraHidden(inst) then return nil end
                return TableColor(AuraVal(inst, "Color", nil))
            end,
            keys = function(inst, v, add) AuraKeys(inst, add, { "Color" }) end,
            -- The swatch's write: one color table with its alpha.
            set = function(inst, v) inst.tbl[inst.pre .. "Color"] = { r = v.r, g = v.g, b = v.b, a = v.a or 1 } end,
            skip = AuraSkip,
        },
    },
})
