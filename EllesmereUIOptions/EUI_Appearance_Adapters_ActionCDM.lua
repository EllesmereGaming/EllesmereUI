if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Appearance_Adapters_ActionCDM.lua -- the Appearance look adapters of
--  Action Bars and Cooldown Manager.
--  (EllesmereUI._Looks.Register, one def per Per module row). Module lane:
--  Action Bars: the action buttons (Icons) and the XP, Reputation and House
--  Favor data bars (Bars).
--  Cooldown Manager: the icon bars, custom and hosted aura icons (Icons) and
--  the Tracking Bars, every spec bucket of the current profile (Bars).
--  Contract: .tools/appearance-tab/STAGE2_CONTRACT.md. Loads after every
--  module options file (in a standalone build, before the module's own
--  files): register at load, look everything up when a def function runs.
--
--  Every set calls the module's own pick function, the one its options row
--  calls (BarAppearance_Options.lua, MenuBagsRepPage_Options.lua,
--  BarsPage_Options.lua, BuffBarsPage_Options.lua), and every keys names
--  that pick's key list, which sits beside it in the same file. A get reads
--  only, and answers nil where the control does not reach the instance (the
--  same test its skip makes), so the shown value and the Per module line
--  count only what the look can change.
--
--  Themes (.tools/appearance-tab/STAGE3_CONTRACT.md 4): each instance names
--  its lasting place in its home. The action buttons and data bars sit at a
--  fixed key of the profile (their path); a Cooldown Manager bar goes by its
--  own key; a Tracking Bar, inside its spec bucket (its home), goes by what it
--  tracks, the way the module tells two bars apart (bars have no id of their
--  own and are kept in a list); one that tracks nothing yet, or the same as
--  another bar of its bucket, takes no part.
-------------------------------------------------------------------------------
local Looks = EllesmereUI._Looks
if not Looks then return end

local AB, CDM = "EllesmereUIActionBars", "EllesmereUICooldownManager"

local function ModNS(folder)
    local m = EllesmereUI._ModuleNS
    return m and m[folder]
end

-- The reason a control skips an instance, as the note shows it (code: one
-- of the short names the tests below answer).
local function Note(code)
    if code == "round" then return { note = EllesmereUI.L("needs the Solid, Glow or Shadow style") } end
    if code == "shape" then return { note = EllesmereUI.L("needs a None or Cropped shape") } end
    if code == "solid" then return { note = EllesmereUI.L("needs the Solid border style") } end
    if code == "size" then return { note = EllesmereUI.L("needs a Border Size above 0") } end
    if code == "gradstyle" then return { note = EllesmereUI.L("its border style has no gradient") } end
    if code == "blizzbars" then return { note = EllesmereUI.L("uses Blizzard's bars") } end
    if code == "xpart" then return { note = EllesmereUI.L("needs the EllesmereUI XP Bar Style") } end
    if code == "repart" then return { note = EllesmereUI.L("needs the EllesmereUI Rep Bar Style") } end
    if code == "classend" then return { note = EllesmereUI.L("its gradient has no class colored end") } end
    if code == "crop" then return { note = EllesmereUI.L("needs the Cropped shape") } end
    if code == "alpha" then return { note = EllesmereUI.L("has no border opacity") } end
    return code
end

local function IsCustomShape(shape)
    return shape ~= nil and shape ~= "none" and shape ~= "cropped"
end

-- A Custom or Gradient color below full opacity (the engine compares
-- colors at 3 decimals): a border with no opacity setting keeps its own.
local function Translucent(v)
    local a = v.a
    return (v.mode == "custom" or v.mode == "gradient") and a ~= nil and math.floor(a * 1000 + 0.5) < 1000
end

-- keys(inst, value, add) over a pick's key list: list(ctl) answers it.
local function KeysOf(list, ctl)
    return function(inst, value, add)
        local t = list()
        local keys = t and t[ctl]
        if not keys then return end
        for i = 1, #keys do add(keys[i]) end
    end
end

-- A control's get and skip from one test: test(inst) answers a Note code or
-- nil; get answers nil (not counted) where the test skips.
local function Gated(test, read)
    return function(inst)
        if test(inst) then return nil end
        return read(inst)
    end
end
local function SkipBy(test)
    return function(inst)
        local code = test(inst)
        if code then return Note(code) end
    end
end

-- The color value of a border kept as a color table or flat keys, a color
-- mode and the border Gradient keys (EUI_Appearance_Looks.lua). r, g, b, a:
-- the stored custom color (the Gradient's start, drawn at the same opacity);
-- mode: "class", "accent" or nil (Custom); drawn: the Gradient draws (the
-- module's own test: a greyed Gradient left on draws the flat color).
local function ColorValue(r, g, b, a, mode, s, drawn)
    if drawn and s.borderGradientEnabled then
        local e = s.borderGradientColor
        return { mode = "gradient", r = r, g = g, b = b, a = a or 1, dir = s.borderGradientDir or "HORIZONTAL",
            er = e and e.r or 0.20, eg = e and e.g or 0.20, eb = e and e.b or 0.80, ea = 1,
            endMode = s.borderGradientEndMode }
    end
    if mode == "class" or mode == "accent" then return { mode = mode } end
    return { mode = "custom", r = r, g = g, b = b, a = a or 1 }
end

-------------------------------------------------------------------------------
--  Action Bars
-------------------------------------------------------------------------------
local function ABNS() return ModNS(AB) end
local function ABProfile()
    local ns = ABNS()
    local EAB = ns and ns.EAB
    return EAB and EAB.db and EAB.db.profile
end
local function ABPickKeys()
    local ns = ABNS()
    return ns and ns.ABO_PICK_KEYS
end
local function ABDataPickKeys()
    local ns = ABNS()
    return ns and ns.ABO_DATA_BAR_PICK_KEYS
end
-- The action bars every Apply to all Bars link reaches (Bars 1 to 10, Stance,
-- Pet): the options file's own list.
local function ABBarKeys()
    local ns = ABNS()
    local env = ns and ns._ABO_OptEnv
    return env and env.GROUP_BAR_ORDER
end

-- The per-bar applies a refresh owes, by control: the ones each setting's
-- own row runs. A refresh with none owed (an Undo) runs them all on every bar.
local AB_NEEDS = {
    radius = { borders = true },
    crop = { shapes = true, glows = true },
    shape = { shapes = true, padding = true, borders = true, fonts = true, iconBg = true, glows = true },
    borderStyle = { borders = true, shapes = true },
    borderSize = { borders = true, shapes = true },
    borderColor = { borders = true, shapes = true },
}
local abOwed, abDue = {}, false   -- [barKey] = { [apply] = true } (kept, cleared after each refresh)
local function ABOwe(key, ctl)
    local t = abOwed[key]
    if not t then
        t = {}
        abOwed[key] = t
    end
    for k in pairs(AB_NEEDS[ctl]) do t[k] = true end
    abDue = true
end
local function ABRefresh()
    local ns = ABNS()
    local EAB = ns and ns.EAB
    local keys = ABBarKeys()
    if not (EAB and keys) then return end
    local all, glows = not abDue, false
    for i = 1, #keys do
        local k = keys[i]
        local t = all and AB_NEEDS.shape or abOwed[k]
        if t then
            if t.shapes then EAB:ApplyShapesForBar(k) end
            if t.padding then EAB:ApplyPaddingForBar(k) end
            if t.borders then EAB:ApplyBordersForBar(k) end
            if t.fonts then EAB:ApplyFontsForBar(k) end
            if t.iconBg then EAB:ApplyIconBackgroundForBar(k) end
            if t.glows then glows = true end
            if not all then
                for x in pairs(t) do t[x] = nil end
            end
        end
    end
    abDue = false
    if glows then EAB:RefreshProcGlows() end
end

-- The tests a button control skips a bar by (a Note code, or nil).
local function ABRadiusTest(inst)
    local s = inst.tbl
    if IsCustomShape(s.buttonShape) then return "shape" end
    if not EllesmereUI.RoundedStyleOK(s.borderTexture or "solid") then return "round" end
    if ABNS().ResolveBorderThickness(s) <= 0 then return "size" end
end
local function ABSquareTest(inst)
    if IsCustomShape(inst.tbl.buttonShape) then return "shape" end
end
local function ABCropTest(inst)
    if (inst.tbl.buttonShape or "none") ~= "cropped" then return "crop" end
end

Looks.Register({
    tab = "icons", id = "actionbars", order = 10, folder = AB, style = "actionbars",
    label = EllesmereUI.L("Action Bars"), sub = EllesmereUI.L("buttons"),
    open = { AB, "Bar Display", "APPEARANCE" },
    available = function()
        local ns = ABNS()
        return ns ~= nil and ns.ABO_PickBorderStyle ~= nil and ABProfile() ~= nil and ABBarKeys() ~= nil
    end,
    profile = ABProfile,
    instances = function(out)
        local p, keys = ABProfile(), ABBarKeys()
        if not (p and p.bars and keys) then return end
        for i = 1, #keys do
            local s = p.bars[keys[i]]
            if type(s) == "table" then out[#out + 1] = { tbl = s, path = { "bars", keys[i] }, key = keys[i] } end
        end
    end,
    refresh = ABRefresh,
    controls = {
        radius = {
            get = Gated(ABRadiusTest, function(inst) return inst.tbl.borderCornerRadius or 0 end),
            keys = KeysOf(ABPickKeys, "radius"),
            skip = SkipBy(ABRadiusTest),
            set = function(inst, v)
                ABNS().ABO_PickCornerRadius(inst.tbl, v)
                ABOwe(inst.key, "radius")
            end,
        },
        -- The percent only, the shape kept: a bar that is not Cropped is
        -- skipped, as its Adjust Crop cog is greyed there.
        crop = {
            get = Gated(ABCropTest, function(inst) return EllesmereUI.CropPercent(inst.tbl.iconCropPercent) end),
            keys = KeysOf(ABPickKeys, "crop"),
            skip = SkipBy(ABCropTest),
            set = function(inst, v)
                ABNS().ABO_PickCropPercent(inst.tbl, v)
                ABOwe(inst.key, "crop")
            end,
        },
        shape = {
            get = function(inst) return inst.tbl.buttonShape or "none" end,
            keys = KeysOf(ABPickKeys, "shape"),
            -- A custom shape takes the Solid border style only.
            skip = function(inst, v)
                if IsCustomShape(v) and (inst.tbl.borderTexture or "solid") ~= "solid" then return Note("solid") end
            end,
            set = function(inst, v)
                ABNS().ABO_PickButtonShape(inst.tbl, v)
                ABOwe(inst.key, "shape")
            end,
        },
        borderStyle = {
            get = Gated(ABSquareTest, function(inst) return inst.tbl.borderTexture or "solid" end),
            keys = KeysOf(ABPickKeys, "borderStyle"),
            skip = SkipBy(ABSquareTest),
            set = function(inst, v)
                ABNS().ABO_PickBorderStyle(inst.tbl, v)
                ABOwe(inst.key, "borderStyle")
            end,
        },
        borderSize = {
            get = Gated(ABSquareTest, function(inst) return ABNS().ABO_BorderSizePx(inst.tbl) end),
            keys = KeysOf(ABPickKeys, "borderSize"),
            skip = SkipBy(ABSquareTest),
            set = function(inst, v)
                ABNS().ABO_PickBorderSize(inst.tbl, v)
                ABOwe(inst.key, "borderSize")
            end,
        },
        -- No Accent Colored mode and no opacity on the buttons.
        borderColor = {
            supports = { custom = true, class = true, gradient = true },
            get = function(inst)
                local s = inst.tbl
                local c = s.borderColor
                return ColorValue(c and c.r or 0, c and c.g or 0, c and c.b or 0, c and c.a, s.borderClassColor and "class" or nil, s,
                    ABNS().ABO_BorderGradientDrawn(s))
            end,
            keys = KeysOf(ABPickKeys, "borderColor"),
            -- A Custom Color needs a border (its picker does not open at
            -- None); the Gradient a None or Cropped shape, a border above 0
            -- and a style the border gradient engine paints.
            skip = function(inst, v)
                if Translucent(v) then return Note("alpha") end
                local s = inst.tbl
                if v.mode == "custom" and (s.borderThickness or "thin") == "none" then return Note("size") end
                if v.mode ~= "gradient" then return nil end
                if IsCustomShape(s.buttonShape) then return Note("shape") end
                if ABNS().ResolveBorderThickness(s) <= 0 then return Note("size") end
                if not EllesmereUI.GetBorderGradientPainter(s.borderTexture or "solid") then return Note("gradstyle") end
            end,
            set = function(inst, v)
                ABNS().ABO_PickBorderColor(inst.tbl, v)
                ABOwe(inst.key, "borderColor")
            end,
        },
    },
})

-------------------------------------------------------------------------------
--  Action Bars data bars (XP, Reputation, House Favor)
-------------------------------------------------------------------------------
local dataOwed, dataDue = {}, false   -- [barKey] = true while its layout is owed
local function DataOwe(key)
    dataOwed[key] = true
    dataDue = true
end
local function DataRefresh()
    local ns = ABNS()
    local keys = ns and ns.ABO_DATA_BAR_KEYS
    if not (ns and keys and ns.ApplyDataBarLayout) then return end
    for i = 1, #keys do
        local k = keys[i]
        if not dataDue or dataOwed[k] then ns.ApplyDataBarLayout(k) end
        dataOwed[k] = nil
    end
    dataDue = false
end

-- Blizzard's own XP and reputation bars in place of ours: no row of the
-- page reaches them.
local function DataBlizzTest()
    local p = ABProfile()
    if p and p.useBlizzardDataBars then return "blizzbars" end
end
-- The Custom Border rows (style, size, color) draw only while the bar's
-- Custom Border is on (the opt-in; the XP bar's turns on with its first edit
-- on its page): off is skipped.
local function DataBorderTest(inst)
    local code = DataBlizzTest()
    if code then return code end
    if inst.tbl.customBorder ~= true then return "optin" end
end
-- The whole Border Color list greys at Border Size 0 too.
local function DataColorTest(inst)
    local code = DataBorderTest(inst)
    if code then return code end
    if ABNS().ResolveBorderThickness(inst.tbl) <= 0 then return "size" end
end
local function DataRadiusTest(inst)
    local code = DataBlizzTest()
    if code then return code end
    local s = inst.tbl
    if s.customBorder and not EllesmereUI.RoundedStyleOK(s.borderTexture or "solid") then return "round" end
    if inst.key == "XPBar" and ABNS().XPArtFit and ABNS().XPArtFit(s) then return "xpart" end
    if inst.key == "RepBar" and ABNS().RepBarArt and ABNS().XPArtFit(s, ABNS().RepBarArt(s) or false) then
        return "repart"
    end
end

Looks.Register({
    tab = "bars", id = "actionbars-data", order = 80, folder = AB,
    label = EllesmereUI.L("Action Bars"), sub = EllesmereUI.L("XP and reputation bars"),
    open = { AB, "Menu, Bags & Rep Bars", "REPUTATION BAR" },
    available = function()
        local ns = ABNS()
        return ns ~= nil and ns.ABO_PickDataBarBorderStyle ~= nil and ns.ABO_DATA_BAR_KEYS ~= nil and ABProfile() ~= nil
    end,
    profile = ABProfile,
    instances = function(out)
        local p, ns = ABProfile(), ABNS()
        local keys = ns and ns.ABO_DATA_BAR_KEYS
        if not (p and p.bars and keys) then return end
        for i = 1, #keys do
            local s = p.bars[keys[i]]
            if type(s) == "table" then out[#out + 1] = { tbl = s, path = { "bars", keys[i] }, key = keys[i] } end
        end
    end,
    refresh = DataRefresh,
    controls = {
        radius = {
            get = Gated(DataRadiusTest, function(inst) return inst.tbl.borderCornerRadius or 0 end),
            keys = KeysOf(ABDataPickKeys, "radius"),
            skip = SkipBy(DataRadiusTest),
            set = function(inst, v)
                ABNS().ABO_PickDataBarRadius(inst.tbl, v)
                DataOwe(inst.key)
            end,
        },
        borderStyle = {
            get = Gated(DataBorderTest, function(inst) return inst.tbl.borderTexture or "solid" end),
            keys = KeysOf(ABDataPickKeys, "borderStyle"),
            skip = SkipBy(DataBorderTest),
            set = function(inst, v)
                ABNS().ABO_PickDataBarBorderStyle(inst.tbl, v)
                DataOwe(inst.key)
            end,
        },
        borderSize = {
            get = Gated(DataBorderTest, function(inst) return ABNS().ABO_DataBarBorderSizePx(inst.tbl) end),
            keys = KeysOf(ABDataPickKeys, "borderSize"),
            skip = SkipBy(DataBorderTest),
            set = function(inst, v)
                ABNS().ABO_PickDataBarBorderSize(inst.tbl, v)
                DataOwe(inst.key)
            end,
        },
        -- Custom (with alpha) and the Gradient, whose end is a color only.
        borderColor = {
            supports = { custom = true, gradient = true },
            get = Gated(DataColorTest, function(inst)
                local s = inst.tbl
                local c = s.borderColor
                return ColorValue(c and c.r or 0, c and c.g or 0, c and c.b or 0, c and c.a, nil, s, ABNS().ABO_DataBarGradientDrawn(s))
            end),
            keys = KeysOf(ABDataPickKeys, "borderColor"),
            skip = function(inst, v)
                local code = DataColorTest(inst)
                if code then return Note(code) end
                local s = inst.tbl
                if v.mode == "gradient" then
                    if v.endMode then return Note("classend") end
                    if not EllesmereUI.GetBorderGradientPainter(s.borderTexture or "solid") then return Note("gradstyle") end
                end
            end,
            set = function(inst, v)
                ABNS().ABO_PickDataBarBorderColor(inst.tbl, v)
                DataOwe(inst.key)
            end,
        },
        texture = {
            get = Gated(DataBlizzTest, function(inst) return inst.tbl.barTexture or "none" end),
            keys = KeysOf(ABDataPickKeys, "texture"),
            skip = SkipBy(DataBlizzTest),
            set = function(inst, v)
                ABNS().ABO_PickDataBarTexture(inst.tbl, v)
                DataOwe(inst.key)
            end,
        },
    },
})

-------------------------------------------------------------------------------
--  Cooldown Manager icon bars (their custom and hosted aura icons read the
--  same bar keys)
-------------------------------------------------------------------------------
local function CDMNS() return ModNS(CDM) end
local function CDMProfile()
    local db = _G._ECME_AceDB
    return db and db.profile
end
local function CDMPickKeys()
    local ns = CDMNS()
    return ns and ns.CDMO_PICK_KEYS
end
local function CDMTBBPickKeys()
    local ns = CDMNS()
    return ns and ns.CDMO_TBB_PICK_KEYS
end
-- The module's own live apply, as each setting's row runs it: Corner Radius
-- restyles its bars' icons (and WoW Forever's swing sweep, which copies an
-- icon's swipe shape), Border Color restyles them and applies; every other
-- control rebuilds the bars and applies. A refresh with nothing owed (an
-- Undo, whatever it put back) rebuilds, applies and resyncs the sweep.
local CDM_NEEDS = {
    radius = { look = true, sweep = true },
    borderColor = { look = true, apply = true },
}
local CDM_BUILD = { build = true, apply = true }
local CDM_ALL = { build = true, apply = true, sweep = true }
local cdmOwed, cdmLook, cdmDue = {}, {}, false   -- kept, cleared after each refresh
local function CDMOwe(inst, ctl)
    for k in pairs(CDM_NEEDS[ctl] or CDM_BUILD) do cdmOwed[k] = true end
    if inst.key ~= nil then cdmLook[inst.key] = true end
    cdmDue = true
end
local function CDMRefresh()
    local ns = CDMNS()
    if not ns then return end
    local owed = cdmDue and cdmOwed or CDM_ALL
    if owed.build then
        if ns.BuildAllCDMBars then ns.BuildAllCDMBars() end
    elseif owed.look and ns.RefreshCDMIconAppearance then
        for key in pairs(cdmLook) do ns.RefreshCDMIconAppearance(key) end
    end
    if owed.apply and _G._ECME_Apply then _G._ECME_Apply() end
    if owed.sweep and ns.CDM_SwingSweepSync then ns.CDM_SwingSweepSync() end
    for k in pairs(cdmOwed) do cdmOwed[k] = nil end
    for k in pairs(cdmLook) do cdmLook[k] = nil end
    cdmDue = false
end

local function CDMRadiusTest(inst)
    local bd = inst.tbl
    if IsCustomShape(bd.iconShape) then return "shape" end
    if not EllesmereUI.RoundedStyleOK(bd.borderTexture or "solid") then return "round" end
end
local function CDMSquareTest(inst)
    if IsCustomShape(inst.tbl.iconShape) then return "shape" end
end
local function CDMCropTest(inst)
    if (inst.tbl.iconShape or "none") ~= "cropped" then return "crop" end
end

Looks.Register({
    tab = "icons", id = "cdm", order = 20, folder = CDM, style = "cdmicons",
    label = EllesmereUI.L("Cooldown Manager"), sub = EllesmereUI.L("icon bars"),
    open = { CDM, "CDM Bars", "ICON DISPLAY" },
    available = function()
        local ns = CDMNS()
        return ns ~= nil and ns.CDMO_PickBorderStyle ~= nil and CDMProfile() ~= nil
    end,
    profile = CDMProfile,
    -- Every bar an Apply to all Bars link reaches: the three default bars
    -- and every bar the player added (not Hidden CDs, not FocusKick). A
    -- theme knows a bar by its key (its index moves when a bar is deleted);
    -- a key two bars share names neither.
    instances = function(out)
        local p, ns = CDMProfile(), CDMNS()
        local bars = p and p.cdmBars and p.cdmBars.bars
        if not (bars and ns and ns.CDMO_IsSyncBar) then return end
        local uses = {}
        for i = 1, #bars do
            local key = type(bars[i]) == "table" and bars[i].key
            if type(key) == "string" and key ~= "" then uses[key] = (uses[key] or 0) + 1 end
        end
        for i = 1, #bars do
            local b = bars[i]
            if type(b) == "table" and ns.CDMO_IsSyncBar(b) then
                local key = b.key
                local bank = (uses[key] == 1) and { "cdmBars", "bars", "#" .. key } or nil
                out[#out + 1] = { tbl = b, path = { "cdmBars", "bars", i }, key = key, bankPath = bank }
            end
        end
    end,
    refresh = CDMRefresh,
    controls = {
        radius = {
            get = Gated(CDMRadiusTest, function(inst) return inst.tbl.borderCornerRadius or 0 end),
            keys = KeysOf(CDMPickKeys, "radius"),
            skip = SkipBy(CDMRadiusTest),
            set = function(inst, v)
                CDMNS().CDMO_PickCornerRadius(inst.tbl, v)
                CDMOwe(inst, "radius")
            end,
        },
        -- The percent only, the shape kept: a bar that is not Cropped is
        -- skipped, as its Adjust Crop cog is greyed there.
        crop = {
            get = Gated(CDMCropTest, function(inst) return EllesmereUI.CropPercent(inst.tbl.iconCropPercent) end),
            keys = KeysOf(CDMPickKeys, "crop"),
            skip = SkipBy(CDMCropTest),
            set = function(inst, v)
                CDMNS().CDMO_PickCropPercent(inst.tbl, v)
                CDMOwe(inst, "crop")
            end,
        },
        shape = {
            get = function(inst) return inst.tbl.iconShape or "none" end,
            keys = KeysOf(CDMPickKeys, "shape"),
            skip = function(inst, v)
                if IsCustomShape(v) and (inst.tbl.borderTexture or "solid") ~= "solid" then return Note("solid") end
            end,
            set = function(inst, v)
                CDMNS().CDMO_PickIconShape(inst.tbl, v)
                CDMOwe(inst, "shape")
            end,
        },
        borderStyle = {
            get = Gated(CDMSquareTest, function(inst) return inst.tbl.borderTexture or "solid" end),
            keys = KeysOf(CDMPickKeys, "borderStyle"),
            skip = SkipBy(CDMSquareTest),
            set = function(inst, v)
                CDMNS().CDMO_PickBorderStyle(inst.tbl, v)
                CDMOwe(inst, "borderStyle")
            end,
        },
        borderSize = {
            get = Gated(CDMSquareTest, function(inst) return CDMNS().CDMO_BorderSizePx(inst.tbl) end),
            keys = KeysOf(CDMPickKeys, "borderSize"),
            skip = SkipBy(CDMSquareTest),
            set = function(inst, v)
                CDMNS().CDMO_PickBorderSize(inst.tbl, v)
                CDMOwe(inst, "borderSize")
            end,
        },
        -- No Accent Colored mode and no opacity setting on the icons; a
        -- per-spell border color override stays the spell's own.
        borderColor = {
            supports = { custom = true, class = true, gradient = true },
            get = function(inst)
                local bd = inst.tbl
                return ColorValue(bd.borderR or 0, bd.borderG or 0, bd.borderB or 0, bd.borderA, bd.borderClassColor and "class" or nil, bd,
                    CDMNS().CDMO_BorderGradientDrawn(bd))
            end,
            keys = KeysOf(CDMPickKeys, "borderColor"),
            -- A Custom Color needs a border (its picker does not open at
            -- None); the Gradient a Solid square border above None.
            skip = function(inst, v)
                if Translucent(v) then return Note("alpha") end
                local bd = inst.tbl
                if v.mode == "custom" and (bd.borderThickness or "thin") == "none" then return Note("size") end
                if v.mode ~= "gradient" then return nil end
                if IsCustomShape(bd.iconShape) then return Note("shape") end
                if (bd.borderThickness or "thin") == "none" then return Note("size") end
                if (bd.borderTexture or "solid") ~= "solid" then return Note("solid") end
            end,
            set = function(inst, v)
                CDMNS().CDMO_PickBorderColor(inst.tbl, v)
                CDMOwe(inst, "borderColor")
            end,
        },
    },
})

-------------------------------------------------------------------------------
--  Cooldown Manager Tracking Bars: every spec bucket of the current profile
--  (EllesmereUIDB.spellAssignments, outside the profile: no Spec or
--  Conditional Override holds them). Read raw: nothing is created.
-------------------------------------------------------------------------------
local function TBBStore()
    local ns = CDMNS()
    local sa = EllesmereUIDB and EllesmereUIDB.spellAssignments
    local name = ns and ns.GetActiveProfileName and ns.GetActiveProfileName()
    local profs = sa and sa.profiles
    return name and type(profs) == "table" and profs[name] or nil
end
local function TBBRefresh()
    local ns = CDMNS()
    if not ns then return end
    if _G._ECME_Apply then _G._ECME_Apply() end
    if ns.BuildTrackedBuffBars then ns.BuildTrackedBuffBars() end
end
local function TBBRadiusTest(inst)
    if not EllesmereUI.RoundedStyleOK(inst.tbl.borderTexture or "solid") then return "round" end
end
-- Blizzard Style draws the game's own fill (the page greys Bar Texture
-- there; Classic WoW UI keeps it).
local function TBBTextureStock()
    return EllesmereUI.BlizzStyle.Active("cdmbars") == "blizzard"
end

local function SpecOrder(a, b) return tostring(a) < tostring(b) end

-- Each bar's lasting name in its spec bucket, by bar index: its track type
-- and its preset key, else its spell (the module's own test for the same
-- bar). A bar that tracks nothing yet, or what another bar of the bucket
-- tracks, has none.
local function TBBIds(bars)
    local ids, uses = {}, {}
    for j = 1, #bars do
        local b = bars[j]
        if type(b) == "table" then
            local pk, sid = b.popularKey, tonumber(b.spellID)
            local what
            if type(pk) == "string" and pk ~= "" then what = "p" .. pk
            elseif sid and sid > 0 then what = "s" .. sid end
            if what then
                local id = tostring(b.trackType or "buff") .. ":" .. what
                ids[j] = id
                uses[id] = (uses[id] or 0) + 1
            end
        end
    end
    for j, id in pairs(ids) do
        if uses[id] > 1 then ids[j] = nil end
    end
    return ids
end

Looks.Register({
    tab = "bars", id = "cdm-tbb", order = 40, folder = CDM, style = "cdmbars",
    label = EllesmereUI.L("Tracking Bars"),
    open = { CDM, "Tracking Bars", "DISPLAY" },
    available = function()
        local ns = CDMNS()
        return ns ~= nil and ns.CDMO_PickTBBBorderStyle ~= nil and CDMProfile() ~= nil
    end,
    profile = TBBStore,
    -- The active spec's bars first, then every other spec's, in key order. A
    -- theme's backup sits in the bucket's trackedBuffBars table, so it
    -- follows the spell store.
    instances = function(out)
        local store, ns = TBBStore(), CDMNS()
        local sp = store and store.specProfiles
        if type(sp) ~= "table" then return end
        local active = ns and ns.GetActiveSpecKey and ns.GetActiveSpecKey()
        local order = {}
        for k, v in pairs(sp) do
            if type(v) == "table" and k ~= active then order[#order + 1] = k end
        end
        table.sort(order, SpecOrder)
        if active ~= nil and type(sp[active]) == "table" then table.insert(order, 1, active) end
        for i = 1, #order do
            local tbb = sp[order[i]].trackedBuffBars
            local bars = type(tbb) == "table" and tbb.bars
            if type(bars) == "table" then
                local ids = TBBIds(bars)
                for j = 1, #bars do
                    if type(bars[j]) == "table" then
                        out[#out + 1] = { tbl = bars[j], spec = order[i], index = j,
                            bankHome = tbb, bankPath = ids[j] and { "bars", "#" .. ids[j] } or nil }
                    end
                end
            end
        end
    end,
    refresh = TBBRefresh,
    controls = {
        radius = {
            get = Gated(TBBRadiusTest, function(inst) return inst.tbl.borderCornerRadius or 0 end),
            keys = KeysOf(CDMTBBPickKeys, "radius"),
            skip = SkipBy(TBBRadiusTest),
            set = function(inst, v) CDMNS().CDMO_PickTBBRadius(inst.tbl, v) end,
        },
        borderStyle = {
            get = function(inst) return inst.tbl.borderTexture or "solid" end,
            keys = KeysOf(CDMTBBPickKeys, "borderStyle"),
            set = function(inst, v) CDMNS().CDMO_PickTBBBorderStyle(inst.tbl, v) end,
        },
        borderSize = {
            get = function(inst) return CDMNS().CDMO_TBBBorderSizePx(inst.tbl) end,
            keys = KeysOf(CDMTBBPickKeys, "borderSize"),
            set = function(inst, v) CDMNS().CDMO_PickTBBBorderSize(inst.tbl, v) end,
        },
        borderColor = {
            get = function(inst)
                local bd = inst.tbl
                return ColorValue(bd.borderR or 0, bd.borderG or 0, bd.borderB or 0, 1, bd.borderColorMode, bd,
                    CDMNS().CDMO_TBBBorderGradientDrawn(bd))
            end,
            keys = KeysOf(CDMTBBPickKeys, "borderColor"),
            -- No opacity setting on the border; the Gradient needs a border
            -- above 0 and a style the border gradient engine paints.
            skip = function(inst, v)
                if Translucent(v) then return Note("alpha") end
                if v.mode ~= "gradient" then return nil end
                local bd = inst.tbl
                if (bd.borderSize or 0) <= 0 then return Note("size") end
                if not EllesmereUI.GetBorderGradientPainter(bd.borderTexture or "solid") then return Note("gradstyle") end
            end,
            set = function(inst, v) CDMNS().CDMO_PickTBBBorderColor(inst.tbl, v) end,
        },
        texture = {
            get = function(inst)
                if TBBTextureStock() then return nil end
                return inst.tbl.texture or "none"
            end,
            keys = KeysOf(CDMTBBPickKeys, "texture"),
            -- Named as the style gate names a module on another style.
            skip = function()
                if TBBTextureStock() then
                    return { note = Looks.ReasonText("style", EllesmereUI.L(EllesmereUI.BlizzStyle.Label("cdmbars"))) }
                end
            end,
            set = function(inst, v) CDMNS().CDMO_PickTBBTexture(inst.tbl, v) end,
            -- The Style page keeps no per-style texture for the bars: a theme
            -- writes it live under every style.
            slotKey = function() return false end,
        },
    },
})
