if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Appearance_Adapters_Plates.lua -- the Appearance look adapters of
--  Nameplates, Resource & Cast Bars, Damage Meters and Mythic+ Tools.
--  (EllesmereUI._Looks.Register, one def per Per module row). Module lane:
--  Nameplates: the plate and cast bar borders, Corner Radius and textures
--  (Bars) and each aura kind's own icon border, Corner Radius and crop (Icons).
--  Resource & Cast Bars: the health, power, class resource, cast and GCD bars
--  and the WoW Forever Swing Timer (Bars) and the totem bars (Icons).
--  Damage Meters: the meter, breakdown and history rows (Bars) and the
--  windows (Windows).
--  Mythic+ Tools: the timer and forces bars, the Targeted Spell Bars, the
--  Target and Focus Cast Bars and the Kick Tracker bars (Bars).
--  Contract: .tools/appearance-tab/STAGE2_CONTRACT.md. Loads after every
--  module options file (in a standalone build, before the module's own
--  files): register at load, look everything up when a def function runs.
--  Every set is the module's own pick (the ns.NPO_ / ns.ERB_ / ns.DMO_ /
--  ns.MTO_ functions its options files write through); a refresh repaints
--  only what the sets since the last one changed, or everything after an Undo.
--
--  Themes (.tools/appearance-tab/STAGE3_CONTRACT.md 4): each instance names
--  its lasting place in its home (bankPath): a bar by its key, the Damage
--  Meters table by its own; parts that share one settings table (the plate
--  and its cast bar, each aura kind, the meter rows and windows) by names of
--  their own. A bar texture on a module whose profile picks another style
--  goes into its EllesmereUI style slot under the Style page's key (slotKey;
--  false for a texture the Style page does not keep per style).
-------------------------------------------------------------------------------
local Looks = EllesmereUI._Looks

local NP, RB, DM, MT = "EllesmereUINameplates", "EllesmereUIResourceBars", "EllesmereUIDamageMeters", "EllesmereUIMythicTimer"

local function NS(folder) return EllesmereUI._ModuleNS and EllesmereUI._ModuleNS[folder] end

local function Custom(r, g, b, a)
    return { mode = "custom", r = r or 0, g = g or 0, b = b or 0, a = a == nil and 1 or a }
end
local function Note(text) return { note = text } end
local function StyleNote() return Note(EllesmereUI.L("needs the Solid, Glow or Shadow style")) end
local function RangeNote(lo, hi) return Note(EllesmereUI.Lf("takes %1$d to %2$d pixels", lo, hi)) end

-- An exact size's slider (EllesmereUI.BorderPxSliderCfg over a module's spec):
-- the pixels it shows, and a pick of v pixels.
local function PxGet(spec) return EllesmereUI.BorderPxSliderCfg(spec).getValue() end
local function PxSet(spec, v) EllesmereUI.BorderPxSliderCfg(spec).setValue(v) end

-- A getter that answers nil (the instance does not count for the shown value
-- or its Per module row) while test(inst), the value-independent half of the
-- control's skip, names a reason the setting draws nothing there.
local function Gated(test, get)
    return function(inst)
        if test(inst) ~= nil then return nil end
        return get(inst)
    end
end

-- The flat border keys of a Border Style pick (Resource Bars, the Damage
-- Meters rows, the Mythic+ bars): the style, its offsets and shifts, the
-- color, the size and its exact size; behind: Show Behind too.
local function FlatColorKeys(add) add("borderR"); add("borderG"); add("borderB"); add("borderA") end
local function FlatStyleKeys(add, behind)
    add("borderTexture"); add("borderTextureOffset"); add("borderTextureOffsetY")
    add("borderTextureShiftX"); add("borderTextureShiftY")
    FlatColorKeys(add)
    add("borderSize"); add("borderSizePx")
    if behind then add("borderBehind") end
end

-- What a refresh repaints: the parts the sets marked since the last refresh;
-- none marked (an Undo) repaints them all. A set that writes nothing marks
-- "none", so its refresh repaints nothing.
local function Mark(dirty, part) dirty[part] = true end
local function Due(dirty, part) return dirty._all or dirty[part] end
local function BeginRefresh(dirty) if next(dirty) == nil then dirty._all = true end end

-------------------------------------------------------------------------------
--  Nameplates
-------------------------------------------------------------------------------
local function NPProfile()
    local ns = NS(NP)
    return ns and ns.db and ns.db.profile
end
local function NPAvailable()
    local ns = NS(NP)
    return ns ~= nil and ns.NPO_PickPlateRadius ~= nil and NPProfile() ~= nil
end
-- A setting as the rows read it: the profile's, else its default.
local function NPVal(db, k)
    local v = db[k]
    if v == nil then
        local ns = NS(NP)
        v = ns and ns.defaults and ns.defaults[k]
    end
    return v
end
-- The plate's border: "custom", "basic" or "none" (the Border dropdown).
local function NPBorder(db)
    if NPVal(db, "customBorderEnabled") then return "custom" end
    if NPVal(db, "showBorder") then return "basic" end
    return "none"
end

local npBarsDirty = {}
local function NPPlate(out)
    local db = NPProfile()
    if db then out[#out + 1] = { tbl = db, path = {}, part = "plate" } end
end
local function NPPlateAndCast(out)
    local db = NPProfile()
    if not db then return end
    out[#out + 1] = { tbl = db, path = {}, part = "plate" }
    out[#out + 1] = { tbl = db, path = {}, part = "cast", bankPath = { "#cast" } }
end
local function NPCustomSpec(db)
    return NS(NP).NPO_CustomBorderSizeSpec(function() return db end)
end
-- The plate stays square while Wrap Around Castbar is on or its Custom border
-- style cannot round.
local function NPRadiusSkip(inst)
    local db = inst.tbl
    if NPVal(db, "wrapBorderCastbar") == true then return Note(EllesmereUI.L("needs Wrap Around Castbar off")) end
    if NPBorder(db) == "custom" and not EllesmereUI.RoundedStyleOK(NPVal(db, "customBorderTexture")) then
        return StyleNote()
    end
end

Looks.Register({
    tab = "bars", id = "nameplates", order = 50, folder = NP, style = "nameplates",
    label = EllesmereUI.L("Nameplates"),
    sub = EllesmereUI.L("health and cast bars"),
    open = { NP, "Display", "STYLE" },
    available = NPAvailable,
    profile = NPProfile,
    instances = NPPlateAndCast,
    refresh = function()
        local ns = NS(NP)
        if not ns then return end
        local d = npBarsDirty
        BeginRefresh(d)
        if Due(d, "border") then ns.RefreshBorder() end
        -- The plate's Corner Radius rounds the cast bar too.
        if Due(d, "border") or Due(d, "cast") then ns.RefreshCastBorder() end
        if Due(d, "color") then ns.RefreshBorderColor() end
        if Due(d, "castColor") then ns.RefreshCastBorderColor() end
        if Due(d, "tex") then
            local env = ns._NPO_OptEnv
            if env and env.RefreshAllTextures then env.RefreshAllTextures() end
        end
        wipe(d)
    end,
    controls = {
        radius = {
            instances = NPPlate,
            get = Gated(NPRadiusSkip, function(inst) return inst.tbl.cornerRadius or 0 end),
            keys = function(inst, v, add) add("cornerRadius") end,
            skip = NPRadiusSkip,
            set = function(inst, v)
                NS(NP).NPO_PickPlateRadius(inst.tbl, v)
                Mark(npBarsDirty, "border")
            end,
        },
        -- Corner Radius Sides (the Corner Radius cog's): the plate's round
        -- corners bits, written as the plate's own cog writes them.
        corners = {
            instances = NPPlate,
            get = Gated(NPRadiusSkip, function(inst) return NPVal(inst.tbl, "cornerMask") or 15 end),
            keys = function(inst, v, add) add("cornerMask") end,
            skip = NPRadiusSkip,
            set = function(inst, v)
                inst.tbl.cornerMask = v
                Mark(npBarsDirty, "border")
            end,
        },
        borderStyle = {
            instances = NPPlate,
            get = function(inst)
                local b = NPBorder(inst.tbl)
                if b == "custom" then return NPVal(inst.tbl, "customBorderTexture") end
                if b == "basic" then return "solid" end
            end,
            keys = function(inst, v, add)
                add("customBorderTexture"); add("customBorderOffset"); add("customBorderOffsetY")
                add("customBorderShiftX"); add("customBorderShiftY"); add("customBorderColor")
                add("customBorderAlpha"); add("customBorderBehind"); add("customBorderSize")
                add("customBorderSizePx")
            end,
            -- The Basic border is a Solid border with no style of its own.
            skip = function(inst, v)
                local b = NPBorder(inst.tbl)
                if b == "none" then return "optin" end
                if b == "basic" and v ~= "solid" then return Note(EllesmereUI.L("its Border is Basic")) end
            end,
            set = function(inst, v)
                if NPBorder(inst.tbl) == "custom" then
                    NS(NP).NPO_PickCustomBorderStyle(inst.tbl, v)
                    Mark(npBarsDirty, "border")
                else
                    Mark(npBarsDirty, "none")
                end
            end,
        },
        borderSize = {
            instances = NPPlateAndCast,
            get = function(inst)
                local db = inst.tbl
                if inst.part == "cast" then return NPVal(db, "castBorderSize") or 0 end
                local b = NPBorder(db)
                if b == "custom" then return PxGet(NPCustomSpec(db)) end
                if b == "basic" then return NPVal(db, "borderSize") end
            end,
            keys = function(inst, v, add)
                if inst.part == "cast" then add("castBorderSize"); return end
                add("borderSize"); add("customBorderSize"); add("customBorderSizePx")
            end,
            skip = function(inst, v)
                if inst.part == "cast" then
                    if v > 4 then return RangeNote(0, 4) end
                    return nil
                end
                local b = NPBorder(inst.tbl)
                if b == "none" then return "optin" end
                if b == "basic" and (v < 1 or v > 4) then return RangeNote(1, 4) end
            end,
            set = function(inst, v)
                local ns, db = NS(NP), inst.tbl
                if inst.part == "cast" then
                    ns.NPO_PickCastBorderSize(db, v)
                    Mark(npBarsDirty, "cast")
                elseif NPBorder(db) == "custom" then
                    PxSet(NPCustomSpec(db), v)
                    Mark(npBarsDirty, "border")
                else
                    ns.NPO_PickBasicBorderSize(db, v)
                    Mark(npBarsDirty, "border")
                end
            end,
        },
        borderColor = {
            instances = NPPlateAndCast,
            -- The plate's border has Custom Color and Class Colored; the cast
            -- bar's border one color.
            supports = function(inst, v)
                if inst.part == "cast" then return v.mode == "custom" end
                return v.mode == "custom" or v.mode == "class"
            end,
            get = function(inst)
                local db = inst.tbl
                if inst.part == "cast" then
                    local c = NPVal(db, "castBorderColor") or {}
                    return Custom(c.r, c.g, c.b, c.a)
                end
                local b = NPBorder(db)
                if b == "none" then return nil end
                if db.borderClassColored == true then return { mode = "class" } end
                if b == "custom" then
                    local c = NPVal(db, "customBorderColor") or {}
                    return Custom(c.r, c.g, c.b, NPVal(db, "customBorderAlpha") or 1)
                end
                local c = NPVal(db, "borderColor") or {}
                return Custom(c.r, c.g, c.b, c.a)
            end,
            keys = function(inst, v, add)
                if inst.part == "cast" then add("castBorderColor"); return end
                add("borderClassColored"); add("borderColor"); add("customBorderColor"); add("customBorderAlpha")
            end,
            skip = function(inst)
                if inst.part ~= "cast" and NPBorder(inst.tbl) == "none" then return "optin" end
            end,
            set = function(inst, v)
                local ns = NS(NP)
                if inst.part == "cast" then
                    ns.NPO_PickCastBorderColor(inst.tbl, v.r, v.g, v.b, v.a)
                    Mark(npBarsDirty, "castColor")
                else
                    ns.NPO_PickBaseBorderColor(inst.tbl, v)
                    Mark(npBarsDirty, "color")
                end
            end,
        },
        texture = {
            instances = function(out)
                local db = NPProfile()
                if not db then return end
                out[#out + 1] = { tbl = db, path = {}, key = "healthBarTexture" }
                out[#out + 1] = { tbl = db, path = {}, key = "castBarTexture" }
            end,
            get = function(inst) return NPVal(inst.tbl, inst.key) or "none" end,
            keys = function(inst, v, add) add(inst.key) end,
            set = function(inst, v)
                NS(NP).NPO_PickBarTexture(inst.tbl, inst.key, v)
                Mark(npBarsDirty, "tex")
            end,
            -- The Style page keeps both textures per style, under these keys.
            slotKey = function(inst) return inst.key end,
        },
    },
})

-- The aura kinds (each with its own icon border, Corner Radius and crop).
local NP_KINDS = { "debuffs", "buffs", "ccs" }
local function NPAuraKeys(kind) return NS(NP).NPO_AURA_KEYS[kind] end
local function NPAuraHidden(inst) return NPVal(inst.tbl, NPAuraKeys(inst.kind).border) == true end
local function NPAuraDefault(inst) return NPVal(inst.tbl, NPAuraKeys(inst.kind).bTex) == nil end
local function NPAuraSpec(inst)
    local ns, db, kind = NS(NP), inst.tbl, inst.kind
    return ns.NPO_AuraSizeSpec(function() return db end, function() return kind end,
        function(field, v) ns.NPO_AuraWrite(db, kind, field, v) end)
end
-- Size and Color are the kind's own Border Style's: Default draws the plate's.
local function NPAuraOwnSkip(inst)
    if NPAuraHidden(inst) then return "optin" end
    if NPAuraDefault(inst) then return Note(EllesmereUI.L("its Border Style is Default")) end
end
-- Read over a copy of the defaults (a theme's Clean: tbl is then not the live
-- profile), a kind is on Default, which draws a default plate's plain 1px
-- black edge, square. NPAuraLiveOwn: the kind has a Border Style of its own
-- in the live profile (only then do Clean's size and color reach it).
local function NPAuraClean(inst) return inst.tbl ~= inst.live end
local function NPAuraLiveOwn(inst) return NPVal(inst.live, NPAuraKeys(inst.kind).bTex) ~= nil end
-- The kind's icons stay square under Hide Border or a drawn style that cannot round.
local function NPAuraRadiusSkip(inst)
    if NPAuraHidden(inst) then return "optin" end
    local tex
    if NPAuraClean(inst) then tex = NPVal(inst.tbl, NPAuraKeys(inst.kind).bTex)
    else tex = NS(NP).NP_AuraIconBorder(inst.kind) end
    if tex and not EllesmereUI.RoundedStyleOK(tex) then return StyleNote() end
end
-- The percent crops only while the kind's Cropped Icons is on.
local function NPAuraCropSkip(inst)
    if NPVal(inst.tbl, NPAuraKeys(inst.kind).crop) ~= true then
        return Note(EllesmereUI.L("needs Cropped Icons on"))
    end
end

Looks.Register({
    tab = "icons", id = "nameplates", order = 60, folder = NP, style = "nameplates",
    label = EllesmereUI.L("Nameplates"),
    sub = EllesmereUI.L("auras"),
    open = { NP, "Display", "CORE POSITIONS" },
    available = function() return NPAvailable() and NS(NP).NPO_AURA_KEYS ~= nil end,
    profile = NPProfile,
    instances = function(out)
        local db = NPProfile()
        if not db then return end
        for i = 1, #NP_KINDS do
            out[#out + 1] = { tbl = db, live = db, path = {}, kind = NP_KINDS[i], bankPath = { "#" .. NP_KINDS[i] } }
        end
    end,
    refresh = function()
        local ns = NS(NP)
        local env = ns and ns._NPO_OptEnv
        if env and env.RefreshSlotsLive then env.RefreshSlotsLive() end
    end,
    controls = {
        radius = {
            get = Gated(NPAuraRadiusSkip, function(inst)
                local v = NPVal(inst.tbl, NPAuraKeys(inst.kind).radius)
                if v == nil then
                    if NPAuraClean(inst) then return 0 end
                    v = NS(NP).NP_AuraIconRadius(inst.kind) or 0
                end
                return v
            end),
            keys = function(inst, v, add) add(NPAuraKeys(inst.kind).radius) end,
            skip = NPAuraRadiusSkip,
            set = function(inst, v) NS(NP).NPO_PickAuraRadius(inst.tbl, inst.kind, v) end,
        },
        crop = {
            get = Gated(NPAuraCropSkip, function(inst)
                return EllesmereUI.CropPercent(NPVal(inst.tbl, NPAuraKeys(inst.kind).cropPct))
            end),
            keys = function(inst, v, add) add(NPAuraKeys(inst.kind).cropPct) end,
            -- The percent only: Cropped Icons stays the kind's own.
            skip = NPAuraCropSkip,
            set = function(inst, v) NS(NP).NPO_AuraWrite(inst.tbl, inst.kind, "cropPct", v) end,
        },
        borderStyle = {
            get = function(inst)
                if NPAuraHidden(inst) then return nil end
                local own = NPVal(inst.tbl, NPAuraKeys(inst.kind).bTex)
                if own ~= nil then return own end
                if NPAuraClean(inst) then return "solid" end
                return NS(NP).NP_AuraIconBorder(inst.kind) or "solid"
            end,
            keys = function(inst, v, add)
                local a = NPAuraKeys(inst.kind)
                add(a.bTex); add(a.bSize); add(a.bPx); add(a.bColor)
            end,
            skip = function(inst) if NPAuraHidden(inst) then return "optin" end end,
            set = function(inst, v) NS(NP).NPO_PickAuraStyle(inst.tbl, inst.kind, v) end,
        },
        borderSize = {
            get = function(inst)
                if NPAuraClean(inst) then
                    if NPAuraLiveOwn(inst) then return 1 end
                    return nil
                end
                if NPAuraOwnSkip(inst) ~= nil then return nil end
                return PxGet(NPAuraSpec(inst))
            end,
            keys = function(inst, v, add)
                local a = NPAuraKeys(inst.kind)
                add(a.bSize); add(a.bPx)
            end,
            skip = NPAuraOwnSkip,
            set = function(inst, v) PxSet(NPAuraSpec(inst), v) end,
        },
        borderColor = {
            supports = { custom = true },
            -- A kind with its own Border Style: its color, else the style's own.
            get = function(inst)
                if NPAuraClean(inst) then
                    if NPAuraLiveOwn(inst) then return Custom(0, 0, 0, 1) end
                    return nil
                end
                if NPAuraOwnSkip(inst) ~= nil then return nil end
                local c = NPVal(inst.tbl, NPAuraKeys(inst.kind).bColor)
                if c then return Custom(c.r, c.g, c.b, c.a) end
                local tex, _, _, r, g, b, a = NS(NP).NP_AuraIconBorder(inst.kind)
                if tex then return Custom(r, g, b, a) end
                return Custom(0, 0, 0, 1)
            end,
            keys = function(inst, v, add) add(NPAuraKeys(inst.kind).bColor) end,
            skip = NPAuraOwnSkip,
            set = function(inst, v) NS(NP).NPO_PickAuraColor(inst.tbl, inst.kind, v.r, v.g, v.b, v.a or 1) end,
        },
    },
})

-------------------------------------------------------------------------------
--  Resource & Cast Bars
-------------------------------------------------------------------------------
local function RBProfile()
    local d = _G._ERB_AceDB
    return d and d.profile
end
local function RBAvailable()
    local ns = NS(RB)
    return ns ~= nil and ns.ERB_PickBorderStyle ~= nil and RBProfile() ~= nil
end
-- The bars, their style key (nil: the bar keeps its border under every
-- look), an unset Border Size's reading and their Unlock Mode element.
local RB_BARS = {
    { key = "health",     style = "resourcebars", def = 1 },
    { key = "primary",    style = "resourcebars", def = 1 },
    { key = "secondary",  style = "resourcebars", def = 1 },
    { key = "castBar",    style = "castbar",      def = 0, unlock = "ERB_CastBar" },
    { key = "gcdBar",                             def = 0, unlock = "ERB_GCDBar" },
    -- WoW Forever (C_SwingTimer): one border color, no mode or Gradient.
    { key = "swingTimer", style = "resourcebars", def = 0, unlock = "ERB_SwingTimer", swing = true },
}
local RB_TOTEMS = {
    { key = "totemBar",     unlock = "ERB_TotemBar", radius = true },
    { key = "callTotemBar", unlock = "ERB_CallTotemBar", call = true },
}
-- The written bars' Unlock Mode elements (resized after the apply); a written
-- bar with no element of its own marks RB_NO_ELEMENT.
local rbResized = {}
local RB_NO_ELEMENT = "_bars"

local function RBInst(p, b)
    return { tbl = p[b.key], path = { b.key }, style = b.style, def = b.def, unlock = b.unlock, swing = b.swing }
end
local function RBBars(out)
    local p = RBProfile()
    if not p then return end
    for i = 1, #RB_BARS do
        local b = RB_BARS[i]
        if p[b.key] and (not b.swing or C_SwingTimer) then out[#out + 1] = RBInst(p, b) end
    end
end
local function RBTotems(out, radiusOnly)
    local p, ns = RBProfile(), NS(RB)
    if not (p and ns) then return end
    for i = 1, #RB_TOTEMS do
        local b = RB_TOTEMS[i]
        local on = p[b.key] and (not b.call or (ns.ERB_HasCallTotemSection and ns.ERB_HasCallTotemSection()))
        if on and (b.radius or not radiusOnly) then
            out[#out + 1] = { tbl = p[b.key], path = { b.key }, def = 0, unlock = b.unlock }
        end
    end
end
local function RBMark(inst)
    rbResized[inst.unlock or RB_NO_ELEMENT] = true
end
local function RBRefresh(defaults)
    return function()
        if _G._ERB_Apply then _G._ERB_Apply() end
        if EllesmereUI.NotifyElementResized then
            if next(rbResized) == nil then
                for i = 1, #defaults do rbResized[defaults[i]] = true end
            end
            for key in pairs(rbResized) do
                if key ~= RB_NO_ELEMENT then EllesmereUI.NotifyElementResized(key) end
            end
        end
        wipe(rbResized)
    end
end
local function RBSizeSpec(inst)
    local c = inst.tbl
    return NS(RB).ERB_BorderSizeSpec(function() return c end, inst.def)
end
local function RBStyleKeys(inst, v, add) FlatStyleKeys(add, true) end
local function RBNoBorder(inst) return (inst.tbl.borderSize or inst.def) == 0 end
-- The swatches lock at Border Size 0 (the color draws nothing there).
local function RBNoBorderSkip(inst)
    if RBNoBorder(inst) then return Note(EllesmereUI.L("needs a Border Size above 0")) end
end
local function RBRoundSkip(skipAtZero)
    return function(inst)
        if skipAtZero and RBNoBorder(inst) then return Note(EllesmereUI.L("needs a Border Size above 0")) end
        if not EllesmereUI.RoundedStyleOK(inst.tbl.borderTexture) then return StyleNote() end
    end
end
-- Corner Radius Sides (each bar's Corner Radius cog): its round corners bits,
-- written as the bar's own cog writes them.
local function RBCorners()
    local skip = RBRoundSkip(false)
    return {
        get = Gated(skip, function(inst) return inst.tbl.cornerMask or 15 end),
        keys = function(inst, v, add) add("cornerMask") end,
        skip = skip,
        set = function(inst, v) inst.tbl.cornerMask = v; RBMark(inst) end,
    }
end
local function RBRadius(skipAtZero)
    local skip = RBRoundSkip(skipAtZero)
    return {
        get = Gated(skip, function(inst) return inst.tbl.cornerRadius or 0 end),
        keys = function(inst, v, add) add("cornerRadius") end,
        skip = skip,
        set = function(inst, v) NS(RB).ERB_PickCornerRadius(inst.tbl, v); RBMark(inst) end,
    }
end
local function RBStyle()
    return {
        get = function(inst) return inst.tbl.borderTexture or "solid" end,
        keys = RBStyleKeys,
        set = function(inst, v) NS(RB).ERB_PickBorderStyle(inst.tbl, v); RBMark(inst) end,
    }
end
local function RBSize()
    return {
        get = function(inst) return PxGet(RBSizeSpec(inst)) end,
        keys = function(inst, v, add) add("borderSize"); add("borderSizePx") end,
        set = function(inst, v) PxSet(RBSizeSpec(inst), v); RBMark(inst) end,
    }
end

Looks.Register({
    tab = "bars", id = "resourcebars", order = 20, folder = RB,
    label = EllesmereUI.L("Resource & Cast Bars"),
    sub = function()
        if C_SwingTimer then return EllesmereUI.L("health, power, class resource, cast, GCD, swing timer") end
        return EllesmereUI.L("health, power, class resource, cast, GCD")
    end,
    open = { RB, "Class, Power and Health Bars" },
    available = RBAvailable,
    profile = RBProfile,
    instances = RBBars,
    refresh = RBRefresh({ "ERB_CastBar", "ERB_GCDBar", "ERB_SwingTimer" }),
    controls = {
        radius = RBRadius(false),
        corners = RBCorners(),
        borderStyle = RBStyle(),
        borderSize = RBSize(),
        borderColor = {
            -- Every bar has Gradient, Custom Color, Class and Accent Colored but
            -- the Swing Timer, which has one color.
            supports = function(inst, v) return not inst.swing or v.mode == "custom" end,
            get = Gated(RBNoBorderSkip, function(inst)
                local c = inst.tbl
                local tex = c.borderTexture
                if not inst.swing and c.borderGradientEnabled
                   and EllesmereUI.GetBorderGradientPainter((tex and tex ~= "") and tex or "solid") then
                    local e = c.borderGradientColor or {}
                    return { mode = "gradient", r = c.borderR or 0, g = c.borderG or 0, b = c.borderB or 0, a = c.borderA or 1,
                        dir = c.borderGradientDir or "HORIZONTAL", er = e.r or 0.20, eg = e.g or 0.20, eb = e.b or 0.80, ea = 1,
                        endMode = (c.borderGradientEndMode == "class") and "class" or nil }
                end
                local m = not inst.swing and c.borderColorMode
                if m == "class" or m == "accent" then return { mode = m } end
                return Custom(c.borderR, c.borderG, c.borderB, c.borderA)
            end),
            keys = function(inst, v, add)
                FlatColorKeys(add)
                if inst.swing then return end
                add("borderColorMode"); add("borderGradientEnabled"); add("borderGradientDir")
                add("borderGradientColor"); add("borderGradientEndMode")
            end,
            -- The swatches lock at Border Size 0; a style with no painter draws no Gradient.
            skip = function(inst, v)
                local why = RBNoBorderSkip(inst)
                if why then return why end
                if v.mode == "gradient" then
                    local tex = inst.tbl.borderTexture
                    if not EllesmereUI.GetBorderGradientPainter((tex and tex ~= "") and tex or "solid") then
                        return Note(EllesmereUI.L("its border style draws no gradient"))
                    end
                end
            end,
            set = function(inst, v)
                local ns = NS(RB)
                if inst.swing then ns.ERB_SetBorderCustom(inst.tbl, v.r, v.g, v.b, v.a or 1)
                else ns.ERB_PickBorderColor(inst.tbl, v) end
                RBMark(inst)
            end,
        },
        texture = {
            -- The health, power and class resource bars' main texture, the health
            -- and power bars' own while one is set, the cast, GCD and swing bars'.
            -- style / slot: the Style page row that keeps the texture per style
            -- and its key there (the GCD bar has none: every style draws it).
            instances = function(out)
                local p, ns = RBProfile(), NS(RB)
                if not (p and ns) then return end
                if p.general then
                    out[#out + 1] = { tbl = p.general, path = { "general" }, key = "barTexture",
                        style = "resourcebars", slot = "general.barTexture" }
                end
                for _, k in ipairs({ "health", "primary" }) do
                    if p[k] and ns.ERB_BarTexture(p, k) then
                        out[#out + 1] = { tbl = p[k], path = { k }, key = "barTexture", own = k, p = p,
                            style = "resourcebars", slot = k .. ".barTexture" }
                    end
                end
                if p.castBar then
                    out[#out + 1] = { tbl = p.castBar, path = { "castBar" }, key = "texture", unlock = "ERB_CastBar",
                        style = "castbar", slot = "texture" }
                end
                if p.gcdBar then out[#out + 1] = { tbl = p.gcdBar, path = { "gcdBar" }, key = "texture", unlock = "ERB_GCDBar" } end
                if C_SwingTimer and p.swingTimer then
                    out[#out + 1] = { tbl = p.swingTimer, path = { "swingTimer" }, key = "texture", unlock = "ERB_SwingTimer",
                        style = "resourcebars", slot = "swingTimer.texture" }
                end
            end,
            get = function(inst) return inst.tbl[inst.key] or "none" end,
            keys = function(inst, v, add)
                add(inst.key)
                if inst.own then
                    local p = inst.p
                    add("barTexture", p.health, { "health" }); add("barTexture", p.primary, { "primary" })
                    add("splitTex", p, {})
                end
            end,
            set = function(inst, v)
                local ns = NS(RB)
                if inst.own then ns.ERB_SetBarTexture(inst.p, inst.own, v)
                else ns.ERB_PickBarTexture(inst.tbl, inst.key, v) end
                RBMark(inst)
            end,
            slotKey = function(inst) return inst.slot or false end,
        },
    },
})

Looks.Register({
    tab = "icons", id = "resourcebars", order = 80, folder = RB,
    label = EllesmereUI.L("Resource & Cast Bars"),
    sub = EllesmereUI.L("totem bar"),
    open = { RB, "Totem Bar" },
    available = RBAvailable,
    profile = RBProfile,
    instances = function(out) RBTotems(out, false) end,
    refresh = RBRefresh({ "ERB_TotemBar", "ERB_CallTotemBar" }),
    controls = {
        -- The active totem bar's buttons round inside their border.
        radius = (function()
            local c = RBRadius(true)
            c.instances = function(out) RBTotems(out, true) end
            return c
        end)(),
        borderStyle = RBStyle(),
        borderSize = RBSize(),
        borderColor = {
            supports = { custom = true },
            get = Gated(RBNoBorderSkip, function(inst)
                local c = inst.tbl
                return Custom(c.borderR, c.borderG, c.borderB, c.borderA)
            end),
            keys = function(inst, v, add) FlatColorKeys(add) end,
            skip = RBNoBorderSkip,
            set = function(inst, v) NS(RB).ERB_SetBorderCustom(inst.tbl, v.r, v.g, v.b, v.a or 1); RBMark(inst) end,
        },
    },
})

-------------------------------------------------------------------------------
--  Damage Meters (one settings table, profile.dm, for every window)
-------------------------------------------------------------------------------
local function DMProfile()
    local d = _G._EDM_DB
    return d and d.profile
end
local function DMTable()
    local p = DMProfile()
    return p and p.dm
end
local function DMAvailable()
    local ns = NS(DM)
    return ns ~= nil and ns.DMO_PickRowBorderStyle ~= nil and DMTable() ~= nil
end
local dmDirty = {}
local function DMRefresh()
    local ns = NS(DM)
    if not ns then return end
    local d = dmDirty
    BeginRefresh(d)
    if Due(d, "rows") and ns.ApplyBorder then ns.ApplyBorder() end
    if Due(d, "window") and ns.ApplyWindowBorder then ns.ApplyWindowBorder() end
    if Due(d, "tex") then
        if ns.RefreshMeter then ns.RefreshMeter() end
        if ns.ApplySpellHistory then ns.ApplySpellHistory() end
    end
    wipe(d)
end
-- The rows' and the windows' keys share profile.dm: a theme names each part.
local function DMRows(out)
    local dm = DMTable()
    if dm then out[#out + 1] = { tbl = dm, bankPath = { "dm" } } end
end
local function DMWindows(out)
    local dm = DMTable()
    if dm then out[#out + 1] = { tbl = dm, bankPath = { "dm", "#win" } } end
end
-- A breakdown or history texture that follows the rows' ("match").
local function DMOnMatch(t, key)
    local v = t[key]
    return v == nil or v == "match"
end
local function DMRowSpec(inst)
    local dm = inst.tbl
    return NS(DM).DMO_RowBorderSizeSpec(function() return dm end)
end
local function DMWinSpec(inst)
    local dm = inst.tbl
    return NS(DM).DMO_WindowBorderSizeSpec(function() return dm end)
end
-- Why the rows' and the window's Corner Radius draw square (the rows' and the
-- window's greyed cogs).
local function DMRowRadiusSkip(inst)
    local why = NS(DM).DMO_RowRadiusBlock(inst.tbl)
    if why == "Bar Separators" then return Note(EllesmereUI.L("Bar Separators is on")) end
    if why == "Border Follows Bar" then return Note(EllesmereUI.L("Border Follows Bar is on")) end
    if why then return StyleNote() end
end
local function DMWinRadiusSkip(inst)
    local why = NS(DM).DMO_WinRadiusBlock(inst.tbl)
    if why == "Include Headerbar" then return Note(EllesmereUI.L("needs Include Headerbar on")) end
    if why then return StyleNote() end
end

Looks.Register({
    tab = "bars", id = "damagemeters", order = 60, folder = DM, style = "damagemeters",
    label = EllesmereUI.L("Damage Meters"),
    sub = EllesmereUI.L("rows and breakdown rows"),
    open = { DM, "Damage Meters", "BARS" },
    available = DMAvailable,
    profile = DMProfile,
    instances = DMRows,
    refresh = DMRefresh,
    controls = {
        radius = {
            get = Gated(DMRowRadiusSkip, function(inst) return inst.tbl.barCornerRadius or 0 end),
            keys = function(inst, v, add) add("barCornerRadius") end,
            skip = DMRowRadiusSkip,
            set = function(inst, v) NS(DM).DMO_PickRowRadius(inst.tbl, v); Mark(dmDirty, "rows") end,
        },
        borderStyle = {
            -- The meter rows have no Shadow style.
            supports = function(inst, v) return v ~= "shadow" end,
            get = function(inst) return inst.tbl.borderTexture or "solid" end,
            keys = function(inst, v, add) FlatStyleKeys(add) end,
            set = function(inst, v) NS(DM).DMO_PickRowBorderStyle(inst.tbl, v); Mark(dmDirty, "rows") end,
        },
        borderSize = {
            get = function(inst) return PxGet(DMRowSpec(inst)) end,
            keys = function(inst, v, add) add("borderSize"); add("borderSizePx") end,
            set = function(inst, v) PxSet(DMRowSpec(inst), v); Mark(dmDirty, "rows") end,
        },
        borderColor = {
            supports = { custom = true },
            get = function(inst)
                local dm = inst.tbl
                return Custom(dm.borderR, dm.borderG, dm.borderB, dm.borderA)
            end,
            keys = function(inst, v, add) FlatColorKeys(add) end,
            set = function(inst, v) NS(DM).DMO_PickRowBorderColor(inst.tbl, v.r, v.g, v.b, v.a or 1); Mark(dmDirty, "rows") end,
        },
        texture = {
            -- The meter rows' texture; the breakdown and history bars' own
            -- (while one follows the rows, "match", it takes theirs).
            instances = function(out)
                local dm = DMTable()
                if not dm then return end
                out[#out + 1] = { tbl = dm, key = "barTexture", bankPath = { "dm" } }
                out[#out + 1] = { tbl = dm, live = dm, key = "breakdownBarTexture", follows = true, rows = dm, bankPath = { "dm" } }
                local sh = rawget(dm, "spellHistory")
                if type(sh) == "table" then
                    out[#out + 1] = { tbl = sh, live = sh, key = "spellHistoryBarTexture", follows = true, rows = dm,
                        bankPath = { "dm", "spellHistory" } }
                end
            end,
            -- One on Match draws the rows' texture. Over a copy of its defaults
            -- (a theme's Clean: tbl is then not the live table) one with a
            -- texture of its own answers Match, which puts it back on the
            -- rows'; one already on Match answers what it draws.
            get = function(inst)
                if inst.follows and DMOnMatch(inst.tbl, inst.key) then
                    if inst.tbl ~= inst.live and not DMOnMatch(inst.live, inst.key) then return "match" end
                    return inst.rows.barTexture or "none"
                end
                return inst.tbl[inst.key] or "none"
            end,
            keys = function(inst, v, add) add(inst.key) end,
            set = function(inst, v)
                if inst.follows and DMOnMatch(inst.tbl, inst.key) then return end
                NS(DM).DMO_PickBarTexture(inst.tbl, inst.key, v)
                Mark(dmDirty, "tex")
            end,
            -- The Style page keeps the rows' texture per style; a breakdown or
            -- history texture of its own is the same under every style. One on
            -- Match names no key: it is the rows' texture, so a theme leaves it
            -- while the rows' goes to their slot.
            slotKey = function(inst)
                if inst.key == "barTexture" then return "barTexture" end
                if DMOnMatch(inst.tbl, inst.key) then return nil end
                return false
            end,
        },
    },
})

Looks.Register({
    tab = "windows", id = "damagemeters", order = 60, folder = DM, style = "damagemeters",
    label = EllesmereUI.L("Damage Meters"),
    sub = EllesmereUI.L("windows"),
    open = { DM, "Damage Meters", "DISPLAY" },
    available = DMAvailable,
    profile = DMProfile,
    instances = DMWindows,
    refresh = DMRefresh,
    controls = {
        radius = {
            get = Gated(DMWinRadiusSkip, function(inst) return inst.tbl.windowCornerRadius or 0 end),
            keys = function(inst, v, add) add("windowCornerRadius") end,
            skip = DMWinRadiusSkip,
            set = function(inst, v) NS(DM).DMO_PickWindowRadius(inst.tbl, v); Mark(dmDirty, "window") end,
        },
        borderStyle = {
            get = function(inst) return inst.tbl.windowBorderTexture or "solid" end,
            keys = function(inst, v, add)
                add("windowBorderTexture"); add("windowBorderOffsetX"); add("windowBorderOffsetY")
                add("windowBorderColor"); add("windowBorderBehind"); add("windowBorderSize"); add("windowBorderSizePx")
            end,
            set = function(inst, v) NS(DM).DMO_PickWindowBorderStyle(inst.tbl, v); Mark(dmDirty, "window") end,
        },
        borderSize = {
            get = function(inst) return PxGet(DMWinSpec(inst)) end,
            keys = function(inst, v, add) add("windowBorderSize"); add("windowBorderSizePx") end,
            set = function(inst, v) PxSet(DMWinSpec(inst), v); Mark(dmDirty, "window") end,
        },
        borderColor = {
            supports = { custom = true, class = true, accent = true },
            get = function(inst)
                local dm = inst.tbl
                local c = dm.windowBorderColor or {}
                if dm.windowBorderGradientEnabled and NS(DM).DMO_WindowGradientBlocked(dm) == nil then
                    local e = dm.windowBorderGradientColor or {}
                    return { mode = "gradient", r = c.r or 0, g = c.g or 0, b = c.b or 0, a = c.a or 1,
                        dir = dm.windowBorderGradientDir or "HORIZONTAL", er = e.r or 0.20, eg = e.g or 0.20, eb = e.b or 0.80, ea = 1,
                        endMode = (dm.windowBorderGradientEndMode == "class") and "class" or nil }
                end
                local m = dm.windowBorderColorMode
                if m == "class" or m == "accent" then return { mode = m } end
                return Custom(c.r, c.g, c.b, c.a)
            end,
            keys = function(inst, v, add)
                add("windowBorderColorMode"); add("windowBorderColor"); add("windowBorderGradientEnabled")
            end,
            set = function(inst, v) NS(DM).DMO_PickWindowBorderColor(inst.tbl, v); Mark(dmDirty, "window") end,
        },
    },
})

-------------------------------------------------------------------------------
--  Mythic+ Tools (retail only; no style)
-------------------------------------------------------------------------------
local function MTProfile()
    local d = _G._EMT_AceDB
    return d and d.profile
end
local function MTAvailable()
    local ns = NS(MT)
    return ns ~= nil and ns.MTO_PickBorderStyle ~= nil and MTProfile() ~= nil
end
local mtDirty = {}
-- The Targeted Spell Bars' Border Size slider reaches 5 coordinate units.
local TSB_MAX_UNITS = 5
local function TsbMaxPx()
    local PP = EllesmereUI.PP
    return (PP and PP.ToPixels) and PP.ToPixels(TSB_MAX_UNITS) or TSB_MAX_UNITS
end
local function MTBarsSpec(inst)
    local p = inst.tbl
    return NS(MT).MTO_BorderSizeSpec(function() return p end)
end
-- The timer and forces bars' own border: rows only while Custom Border Style is on.
local function MTOptIn(inst) if not inst.tbl.customBorderStyle then return "optin" end end
-- The timer and forces bars stay square under a drawn custom border that cannot round.
local function MTRadiusSkip(inst)
    if inst.part ~= "timer" then return nil end
    local style = NS(MT).MTO_BarsBorderStyle(inst.tbl)
    if style and not EllesmereUI.RoundedStyleOK(style) then return StyleNote() end
end
-- Each part sits at a fixed key of the profile (a theme's name for it).
local function MTCast(out, p, withKick)
    local tfb = p.tfb
    if p.tsb then out[#out + 1] = { tbl = p.tsb, part = "tsb", bankPath = { "tsb" } } end
    if tfb and tfb.target then out[#out + 1] = { tbl = tfb.target, part = "tfb", bankPath = { "tfb", "target" } } end
    if tfb and tfb.focus then out[#out + 1] = { tbl = tfb.focus, part = "tfb", bankPath = { "tfb", "focus" } } end
    if withKick and p.kickTracker then out[#out + 1] = { tbl = p.kickTracker, part = "kt", bankPath = { "kickTracker" } } end
end

Looks.Register({
    tab = "bars", id = "mythicplus", order = 70, folder = MT,
    label = EllesmereUI.L("Mythic+ Tools"),
    sub = EllesmereUI.L("timer, forces and cast bars"),
    open = { MT, "Mythic+ Timer", "DISPLAY" },
    available = MTAvailable,
    profile = MTProfile,
    instances = function(out)
        local p = MTProfile()
        if not p then return end
        out[#out + 1] = { tbl = p, part = "timer", bankPath = {} }
        MTCast(out, p, false)
    end,
    refresh = function()
        local ns = NS(MT)
        if not ns then return end
        local d = mtDirty
        BeginRefresh(d)
        if Due(d, "timer") and _G._EMT_ApplyTimer then _G._EMT_ApplyTimer() end
        if Due(d, "border") and ns.ApplyBorder then ns.ApplyBorder() end
        if Due(d, "tsb") and ns.TSB_Refresh then ns.TSB_Refresh() end
        if Due(d, "tfb") and ns.TFB_Refresh then ns.TFB_Refresh() end
        if Due(d, "kt") and ns.KT_Refresh then ns.KT_Refresh() end
        wipe(d)
    end,
    controls = {
        radius = {
            get = Gated(MTRadiusSkip, function(inst)
                return inst.tbl[(inst.part == "timer") and "barCornerRadius" or "cornerRadius"] or 0
            end),
            keys = function(inst, v, add) add((inst.part == "timer") and "barCornerRadius" or "cornerRadius") end,
            skip = MTRadiusSkip,
            set = function(inst, v)
                local ns = NS(MT)
                if inst.part == "timer" then ns.MTO_PickBarRadius(inst.tbl, v) else ns.MTO_PickCastRadius(inst.tbl, v) end
                Mark(mtDirty, inst.part)
            end,
        },
        borderStyle = {
            instances = function(out)
                local p = MTProfile()
                if p then out[#out + 1] = { tbl = p, part = "timer", bankPath = {} } end
            end,
            -- The timer and forces bars have no Shadow style.
            supports = function(inst, v) return v ~= "shadow" end,
            get = function(inst)
                if not inst.tbl.customBorderStyle then return nil end
                return inst.tbl.borderTexture or "solid"
            end,
            keys = function(inst, v, add) FlatStyleKeys(add) end,
            skip = MTOptIn,
            set = function(inst, v) NS(MT).MTO_PickBorderStyle(inst.tbl, v); Mark(mtDirty, "border") end,
        },
        borderSize = {
            instances = function(out)
                local p = MTProfile()
                if not p then return end
                out[#out + 1] = { tbl = p, part = "timer", bankPath = {} }
                if p.tsb then out[#out + 1] = { tbl = p.tsb, part = "tsb", bankPath = { "tsb" } } end
            end,
            get = function(inst)
                if inst.part == "tsb" then
                    local v = inst.tbl.borderSize
                    if v == nil then v = 1 end
                    local PP = EllesmereUI.PP
                    return (PP and PP.ToPixels) and PP.ToPixels(v) or v
                end
                if not inst.tbl.customBorderStyle then return nil end
                return PxGet(MTBarsSpec(inst))
            end,
            keys = function(inst, v, add)
                add("borderSize")
                if inst.part ~= "tsb" then add("borderSizePx") end
            end,
            skip = function(inst, v)
                if inst.part == "tsb" then
                    local max = TsbMaxPx()
                    if v > max then return RangeNote(0, max) end
                    return nil
                end
                return MTOptIn(inst)
            end,
            set = function(inst, v)
                if inst.part == "tsb" then
                    local PP = EllesmereUI.PP
                    NS(MT).MTO_PickTsbBorderSize(inst.tbl, (PP and PP.FromPixels) and PP.FromPixels(v) or v)
                    Mark(mtDirty, "tsb")
                else
                    PxSet(MTBarsSpec(inst), v)
                    Mark(mtDirty, "border")
                end
            end,
        },
        borderColor = {
            instances = function(out)
                local p = MTProfile()
                if p then out[#out + 1] = { tbl = p, part = "timer", bankPath = {} } end
            end,
            supports = { custom = true },
            get = function(inst)
                local p = inst.tbl
                if not p.customBorderStyle then return nil end
                return Custom(p.borderR, p.borderG, p.borderB, p.borderA)
            end,
            keys = function(inst, v, add) FlatColorKeys(add) end,
            skip = MTOptIn,
            set = function(inst, v) NS(MT).MTO_PickBorderColor(inst.tbl, v.r, v.g, v.b, v.a or 1); Mark(mtDirty, "border") end,
        },
        texture = {
            -- The timer and forces fills, the cast bars and the Kick Tracker bars.
            instances = function(out)
                local p = MTProfile()
                if not p then return end
                out[#out + 1] = { tbl = p, part = "timer", key = "barTexture", bankPath = {} }
                out[#out + 1] = { tbl = p, part = "timer", key = "enemyBarTexture", bankPath = {} }
                local cast = {}
                MTCast(cast, p, true)
                for i = 1, #cast do
                    cast[i].key = "texture"
                    out[#out + 1] = cast[i]
                end
            end,
            get = function(inst) return inst.tbl[inst.key] or "none" end,
            keys = function(inst, v, add) add(inst.key) end,
            set = function(inst, v) NS(MT).MTO_PickBarTexture(inst.tbl, inst.key, v); Mark(mtDirty, inst.part) end,
        },
    },
})
