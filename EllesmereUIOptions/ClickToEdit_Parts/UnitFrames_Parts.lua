if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/UnitFrames_Parts.lua
--  Click to Edit Anything: the elements, links and parts of Unit Frames and
--  Player Aura Bars (the engine: EllesmereUIOptions/EUI_ClickToEdit.lua).
--  Only the def table is built at load; every function in it runs while the
--  mode is on and reads only.
--
--  Elements. Every unit frame, the class resource on its own mover and every
--  cast bar is an Unlock Mode element (player, target, focus, pet,
--  targettarget, focustarget, boss = boss1, classPower, <unit>Castbar); the
--  links below give each its settings row with its unit selected. Registered
--  here: boss frames 2 to 5 (only boss1 carries the Boss Frames mover), and per
--  unit frame the frames it carries outside its own rect (the engine tests the
--  parts of the element under the cursor only): its buff and debuff
--  containers, its power bar, a detached portrait, the Text Bar, the class
--  resource locked to the player frame, the WoW Forever druid's Form Power
--  Bar, the pet's happiness icon and a boss frame's cast bar. Each is labeled with its unit's Unlock Mode label and
--  links to the section of the piece it is.
--
--  Parts: every piece of the UI Builder's close-up the game draws, named as
--  the builder names it, each with its own settings row (page, section, row
--  label, the unit the page selects). A unit part resolves its region through
--  the unit frame and is offered over any of the unit's frames (detached =
--  true).
--
--  A text that has held a secret value (a health or power percent always
--  has) reads secret on every rect call, so the health bar slots, the Text
--  Bar texts and the power text are then placed from the module's own layout
--  (SlotSpan); the other texts (cast, level, threat %) are not offered while
--  they read secret.
--
--  Aura icons, the unit frames' buffs and debuffs and every Player Aura Bars
--  bar's (2026-11-30, tester feedback): each icon by itself, found from the
--  mouse focus (the engine's focus entries: AuraFocus below), never by a rect
--  (the containers and their buttons read secret). A Player Aura Bars bar is
--  also offered whole (owner 2026-12-03), by its mover box: the full icon grid,
--  since the shown count is secret; its icons sit above it, Alt + click steps
--  down. Blizzard's own buff and debuff frames are offered while they show
--  (Player Aura Bars off or on Use Blizzard Buffs), linking to the page.
--  Not offered (nothing a click could take somewhere honest): the aura icons'
--  duration and stack texts and the Dispel Overlay's type icon (engine aura
--  buttons and containers, secret), the absorb and heal absorb fills (drawn
--  inside a clip frame, so their measured rect is not what shows).
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIUnitFrames"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local ns = EllesmereUI._ModuleNS[FOLDER]
local type, select, unpack, pcall, max = type, select, unpack, pcall, math.max
local IsSecret = EllesmereUI.IsSecret
local Extent = CTE.TextExtent

local PAGE_MAIN, PAGE_MINI, PAGE_BOSS = "Main Frames", "Mini Frames", "Boss Frames"

-- A text part's piece (span): the drawn text, not its font string's box (a
-- slot's width is the room it may take, Width %); any other region whole.
local function TextSpan(region)
    if Extent and region:GetObjectType() == "FontString" then return Extent(region) end
    return region:GetRect()
end

-- The frames a unit frame carries outside its own rect, one registered
-- element per unit frame: its key in ns.frames, its Unlock Mode label, the
-- settings unit, the page, and which pieces it carries.
local OUT = {
    { id = "uf.out.player", frame = "player", label = "Player", unit = "player", page = PAGE_MAIN,
      power = true, portrait = true, btb = true, auras = true, classPower = true, form = true },
    { id = "uf.out.target", frame = "target", label = "Target", unit = "target", page = PAGE_MAIN,
      power = true, portrait = true, btb = true, auras = true },
    { id = "uf.out.focus", frame = "focus", label = "Focus", unit = "focus", page = PAGE_MAIN,
      power = true, portrait = true, btb = true, auras = true },
    { id = "uf.out.pet", frame = "pet", label = "Pet", unit = "pet", page = PAGE_MINI, power = true, auras = true, happy = true },
    { id = "uf.out.targettarget", frame = "targettarget", label = "Target of Target", unit = "targettarget",
      page = PAGE_MINI, power = true, auras = true },
    { id = "uf.out.focustarget", frame = "focustarget", label = "Focus Target", unit = "focustarget",
      page = PAGE_MINI, power = true, auras = true },
}
for i = 1, 5 do
    OUT[#OUT + 1] = { id = "uf.out.boss" .. i, frame = "boss" .. i, label = "Boss Frames", unit = "boss",
        page = PAGE_BOSS, power = true, auras = true, cast = true }
end

-- Element key -> the unit's settings table in the profile.
local UNIT_OF = {
    player = "player", target = "target", focus = "focus",
    pet = "pet", targettarget = "targettarget", focustarget = "focustarget",
    boss = "boss", ["uf.boss"] = "boss", classPower = "player",
    playerCastbar = "player", targetCastbar = "target", focusCastbar = "focus", petCastbar = "pet",
}
-- Element key -> the options page its settings live on.
local PAGE_OF = {
    player = PAGE_MAIN, target = PAGE_MAIN, focus = PAGE_MAIN, classPower = PAGE_MAIN,
    playerCastbar = PAGE_MAIN, targetCastbar = PAGE_MAIN, focusCastbar = PAGE_MAIN,
    pet = PAGE_MINI, targettarget = PAGE_MINI, focustarget = PAGE_MINI, petCastbar = PAGE_MINI,
    boss = PAGE_BOSS, ["uf.boss"] = PAGE_BOSS,
}
-- Element key -> the Unlock Mode settings map entry whose preSelectFn picks
-- the page's unit (the boss page has no unit to pick).
local PRE_OF = {
    player = "player", target = "target", focus = "focus", classPower = "classPower",
    pet = "pet", targettarget = "targettarget", focustarget = "focustarget",
    playerCastbar = "playerCastbar", targetCastbar = "targetCastbar", focusCastbar = "focusCastbar",
    petCastbar = "petCastbar",
}
-- An outside element's unit frame (its key in ns.frames).
local FRAME_OF = {}
for i = 1, #OUT do
    local o = OUT[i]
    UNIT_OF[o.id], PAGE_OF[o.id], FRAME_OF[o.id] = o.unit, o.page, o.frame
    if o.unit ~= "boss" then PRE_OF[o.id] = o.unit end
end

-- The element lists of the parts: unit elements, then their outside elements.
local function List(...)
    local t = {}
    for i = 1, select("#", ...) do t[i] = select(i, ...) end
    return t
end
local OUT_BOSS = { "uf.out.boss1", "uf.out.boss2", "uf.out.boss3", "uf.out.boss4", "uf.out.boss5" }
local MAIN = { "player", "target", "focus", "uf.out.player", "uf.out.target", "uf.out.focus" }
local BOSS = List("boss", "uf.boss", unpack(OUT_BOSS))
local SMALL = List("pet", "targettarget", "focustarget", "uf.out.pet", "uf.out.targettarget", "uf.out.focustarget",
    "boss", "uf.boss", unpack(OUT_BOSS))
local MAIN_BOSS = List("player", "target", "focus", "uf.out.player", "uf.out.target", "uf.out.focus",
    "boss", "uf.boss", unpack(OUT_BOSS))
local ALL_UNITS = List("player", "target", "focus", "uf.out.player", "uf.out.target", "uf.out.focus",
    "pet", "targettarget", "focustarget", "uf.out.pet", "uf.out.targettarget", "uf.out.focustarget",
    "boss", "uf.boss", unpack(OUT_BOSS))
local PLAYER = { "player", "uf.out.player" }
local TARGET = { "target", "uf.out.target" }
local PLAYER_TARGET = { "player", "target", "uf.out.player", "uf.out.target" }
local TARGET_FOCUS = { "target", "focus", "uf.out.target", "uf.out.focus" }
local PET = { "pet", "uf.out.pet" }
local MINI = { "pet", "targettarget", "focustarget", "uf.out.pet", "uf.out.targettarget", "uf.out.focustarget" }
local CLASS_RESOURCE = { "player", "classPower", "uf.out.player" }
local CASTS = { "playerCastbar", "targetCastbar", "focusCastbar" }
local BOSS_EXTRA = { "boss2", "boss3", "boss4", "boss5" }
local bossList = {}

-------------------------------------------------------------------------------
--  Shared pieces
-------------------------------------------------------------------------------
local function Profile()
    local db = ns.db
    return db and db.profile
end

-- The unit's settings table (nil before the module's database exists).
local function Settings(ctx)
    local p = Profile()
    local k = UNIT_OF[ctx.key]
    if not (p and k) then return nil end
    return p[k]
end

-- The unit frame of an element: the element frame, or for an outside
-- element the unit frame it belongs to.
local function UF(frame, ctx)
    local fk = FRAME_OF[ctx.key]
    if fk then
        local fr = ns.frames
        return fr and fr[fk]
    end
    return frame
end

local function Stock() return ns.UF_Blizz() == true end
local function NotStock() return not ns.UF_Blizz() end
local function IsMain(ctx) return PAGE_OF[ctx.key] == PAGE_MAIN end

local function Pre(ctx)
    local k = PRE_OF[ctx.key]
    local map = k and EllesmereUI._ELEMENT_SETTINGS_MAP
    local m = map and map[k]
    return m and m.preSelectFn or nil
end

-- A settings link: the element's page, the section, and the row label (a
-- string or a function of ctx), with the page's unit selected.
local function Nav(section, highlight)
    return function(ctx)
        local h = highlight
        if type(h) == "function" then h = h(ctx) end
        return FOLDER, PAGE_OF[ctx.key], section, h, Pre(ctx)
    end
end

-- The health bar's row: Frame Scale under a stock style (the art's size),
-- else Health Bar Height (Main, Mini and Boss pages alike).
local function HealthRow() return Stock() and "Frame Scale" or "Health Bar Height" end

-- find helpers: a field of the unit frame, or a field of one of its fields.
local function Field(name)
    return function(frame, ctx)
        local uf = UF(frame, ctx)
        return uf and uf[name]
    end
end
local function Sub(a, b)
    return function(frame, ctx)
        local uf = UF(frame, ctx)
        local t = uf and uf[a]
        return t and t[b]
    end
end
-- The same, under the EllesmereUI look only (a stock style draws its own art).
local function EuiOnly(find)
    return function(frame, ctx)
        if Stock() then return nil end
        return find(frame, ctx)
    end
end

-------------------------------------------------------------------------------
--  Texts whose rect reads secret
-------------------------------------------------------------------------------
-- A font string that has held a secret value (a health or power percent
-- always is one; a name or a number inside an instance) reads secret on
-- every rect and anchor call from then on, so it cannot be measured. Such a
-- text is placed from the module's own layout instead, read only: its box
-- hangs by `point` from the same point of `rel` at (x, y), boxW wide (nil:
-- as wide as its text) and one line of its font high, and the text sits in
-- the box by its justification at its content's estimated width (Unit
-- Frames' own estimate, ns.UF_EstimateTextWidth, scaled to the font size;
-- the whole box for a name, which has no estimate).
local FX = { LEFT = 0, CENTER = 0.5, RIGHT = 1, TOP = 0.5, BOTTOM = 0.5,
    TOPLEFT = 0, TOPRIGHT = 1, BOTTOMLEFT = 0, BOTTOMRIGHT = 1 }
local FY = { LEFT = 0.5, CENTER = 0.5, RIGHT = 0.5, TOP = 1, BOTTOM = 0,
    TOPLEFT = 1, TOPRIGHT = 1, BOTTOMLEFT = 0, BOTTOMRIGHT = 0 }
local PAD = 10   -- the padding the estimate adds (UF_TEXT_PADDING)

local function Num(v) return type(v) == "number" and not IsSecret(v) end

-- The estimate as the layout reads it (its padding included), 0 when none.
local function Used(content, fmt, isRight)
    local est = ns.UF_EstimateTextWidth
    if not (est and content and content ~= "none") then return 0 end
    local ok, w = pcall(est, content, fmt, isRight)
    if not ok or not Num(w) then return 0 end
    return w
end
-- A content's drawn width at a font size, 0 when it has no estimate.
local function TextWidth(content, fmt, size)
    local w = Used(content, fmt, true) - PAD
    if w <= 0 then return 0 end
    return w * size / 12
end

local function PlacedText(fs, rel, point, x, y, boxW, content, fmt)
    if not rel then return nil end
    local fx, fy = FX[point], FY[point]
    if not fx then return nil end
    local l, b, w, h = rel:GetRect()
    if not (Num(l) and Num(b) and Num(w) and Num(h)) then return nil end
    local _, size = fs:GetFont()
    if not Num(size) or size <= 0 then size = 12 end
    local tw = TextWidth(content, fmt, size)
    if not Num(boxW) or boxW <= 0 then boxW = (tw > 0) and tw or w * 0.5 end
    if tw <= 0 or tw > boxW then tw = boxW end
    local bl = l + w * fx + x - boxW * fx
    local bb = b + h * fy + y - size * fy
    local jh = fs:GetJustifyH()
    if jh == "RIGHT" then
        bl = bl + boxW - tw
    elseif jh == "CENTER" then
        bl = bl + (boxW - tw) / 2
    end
    return bl, bb, tw, size
end

-- A slot text's span: the drawn text while its rect reads plain, else the
-- text placed by place(fs, ctx) -> rel, point, x, y, boxW, content, fmt.
local function SlotSpan(place)
    return function(fs, ctx)
        if fs:GetObjectType() ~= "FontString" then return fs:GetRect() end
        local l, b, w, h = fs:GetRect()
        if not (IsSecret(l) or IsSecret(b) or IsSecret(w) or IsSecret(h)) then return Extent(fs) end
        -- A secret text counts as shown; a plain one only while it holds one.
        local t = fs:GetText()
        if not IsSecret(t) and (type(t) ~= "string" or t == "") then return nil end
        return PlacedText(fs, place(fs, ctx))
    end
end

-- The health bar text slots (Builders' ApplyFrameTextPositions): Left,
-- Right and Center on the text overlay's own side, Extra Text by its
-- alignment; under a stock style the Left Text sits on the stock name strip
-- (StockStyles' UF_BlizzTextPass). RIGHT_DEFAULT: the builders' Right Text
-- content when none is saved.
local RIGHT_DEFAULT = { player = "both", target = "both", focus = "perhp", boss = "perhp" }
local SLOT_POINT = { left = "LEFT", right = "RIGHT", center = "CENTER" }
local SLOT_X = { left = 5, right = -5, center = 0 }
local function HealthPlace(prefix)
    return function(_, ctx)
        local s = Settings(ctx)
        local uf = UF(ctx.frame, ctx)
        local ovr = uf and uf._textOverlay
        if not (s and ovr) then return nil end
        local lc = s.leftTextContent or "name"
        local rc = s.rightTextContent or RIGHT_DEFAULT[UNIT_OF[ctx.key]] or "none"
        local content = (prefix == "leftText" and lc) or (prefix == "rightText" and rc)
            or s[prefix .. "Content"] or "none"
        local fmt = s[prefix .. "CustomFormat"]
        local ox, oy = s[prefix .. "X"] or 0, s[prefix .. "Y"] or 0
        if prefix == "leftText" and Stock() then
            local G = ns.UF_BlizzGeom and ns.UF_BlizzGeom(uf)
            local N = G and G.name
            if N then
                local point, gx = N.point, N.x
                if uf._blizzMirror then
                    point = ns._ufMirrorPoint[point] or point
                    gx = -gx
                end
                return uf, point, gx + ox, N.y + oy, N.w, content, fmt
            end
        end
        local barW = ovr:GetWidth()
        if not Num(barW) then return nil end
        local mul = (s[prefix .. "WidthPct"] or 100) / 100
        local side, boxW
        if prefix == "leftText" then
            side = "left"
            boxW = (rc ~= "none") and max(barW - Used(rc, s.rightTextCustomFormat, true) - 10, 20) or barW * 0.9
        elseif prefix == "rightText" then
            side = "right"
            boxW = (lc ~= "none") and max(barW - Used(lc, s.leftTextCustomFormat) - 10, 20) or barW * 0.9
        elseif prefix == "centerText" then
            side, boxW = "center", barW * 0.9
        else
            side, boxW = s.extraTextAlign or "left", barW * 0.95
        end
        local point = SLOT_POINT[side] or "LEFT"
        return ovr, point, (SLOT_X[side] or 5) + ox, oy, boxW * mul, content, fmt
    end
end

-- The Text Bar's texts (Layout's ApplyBTBTextPositions): on its overlay's
-- own side, Width % of 90% of the bar.
local BTB_SLOT = { LeftText = { "btbLeft", "left" }, RightText = { "btbRight", "right" },
    CenterText = { "btbCenter", "center" } }
local function BtbPlace(field)
    local p, side = BTB_SLOT[field][1], BTB_SLOT[field][2]
    return function(_, ctx)
        local s = Settings(ctx)
        local uf = UF(ctx.frame, ctx)
        local btb = uf and uf.BottomTextBar
        local ovr = btb and btb._textOverlay
        if not (s and ovr) then return nil end
        local w = ovr:GetWidth()
        if not Num(w) then return nil end
        return ovr, SLOT_POINT[side], SLOT_X[side] + (s[p .. "X"] or 0), s[p .. "Y"] or 0,
            w * 0.9 * (s[p .. "WidthPct"] or 100) / 100, s[p .. "Content"] or "none", s[p .. "CustomFormat"]
    end
end

-- The power text (Power's ApplyPowerPercentText): on its overlay's side by
-- its position, as wide as its text.
local POWER_SIDE = { left = "left", right = "right" }
local POWER_X = { left = 2, right = -2, center = 0 }
local function PowerPlace(_, ctx)
    local s = Settings(ctx)
    local uf = UF(ctx.frame, ctx)
    local power = uf and uf.Power
    local ovr = power and power._ppTextOvr
    if not (s and ovr) then return nil end
    local side = POWER_SIDE[s.powerPercentText] or "center"
    local f = s.powerTextFormat or "perpp"
    local content = (f == "smart") and "curpp" or f
    return ovr, SLOT_POINT[side], POWER_X[side] + (s.powerPercentX or 0), s.powerPercentY or 0, nil,
        content, (f == "custom") and s.powerTextCustomFormat or nil
end

-------------------------------------------------------------------------------
--  Tests and finders of single parts
-------------------------------------------------------------------------------
-- A detached portrait (Portrait Mode Detached; never under a stock style).
local function PortraitDetached(s)
    local p = Profile()
    return NotStock() and (s.portraitStyle or (p and p.portraitStyle) or "attached") == "detached"
end

local function DragonToggleRow(ctx)
    return UNIT_OF[ctx.key] == "player" and "Enable Player Frame Dragon" or "Enable Elite Enemy Dragon"
end

-- The class resource on the player frame: never while it is the Class
-- Resource mover's frame (registered at login while unlocked).
local function ClassPowerBar()
    local reg = EllesmereUI._unlockRegisteredElements
    if reg and reg.classPower then return nil end
    local fr = ns.frames
    return fr and fr._classPowerBar
end

local function AuraOf(uf, field)
    local reg = ns.UF_AuraRegistry
    local e = uf and reg and reg[uf._euiBaseUnit]
    return e and e[field]
end
local function Aura(field)
    return function(frame, ctx) return AuraOf(UF(frame, ctx), field) end
end
-- Boss: a side shows either its Simple display or its Location lanes, each
-- with rows of its own.
local function BossSimple(isBuff)
    return function(s)
        local mode = isBuff and ns.GetBossSimpleBuffMode(s) or ns.GetBossSimpleDebuffMode(s)
        return mode ~= "none"
    end
end
local function BossAura(field, isBuff, simple)
    local test = BossSimple(isBuff)
    return function(frame, ctx)
        local s = Settings(ctx)
        if not s or test(s) ~= simple then return nil end
        return AuraOf(UF(frame, ctx), field)
    end
end

-- Cast bars: the unit frame's own cast bar (its holder is the element).
local function CastUnit(ctx) return UNIT_OF[ctx.key] end
local function CastBar(ctx)
    local fr = ns.frames
    local uf = fr and fr[CastUnit(ctx)]
    return uf and uf.Castbar
end
local function CastRegion(field)
    return function(_, ctx)
        local cb = CastBar(ctx)
        return cb and cb[field]
    end
end
-- The unit frame's cast icon while Show Icon on Portrait puts it on the
-- portrait (it is drawn over the unit frame then).
local function CastIconOnPortrait(frame, ctx)
    local s = Settings(ctx)
    if not s or ns.UF_CastIconOnPortrait(UNIT_OF[ctx.key], s) ~= true then return nil end
    local uf = UF(frame, ctx)
    local cb = uf and uf.Castbar
    return cb and cb._iconFrame
end

-- Blizzard Style level number, on the plain or the mirrored art.
local function LevelText(mirrored)
    return function(frame, ctx)
        local uf = UF(frame, ctx)
        if not uf or (uf._blizzMirror and true or false) ~= mirrored then return nil end
        return uf._blizzLevel
    end
end

-- The Form Power Bar of a WoW Forever druid (Power Type Mana + Form Power),
-- while it shows, and its text.
local function FormBar()
    local f = ns.UF_ForeverFormBarShown
    return f and f() or nil
end

local function RestMirrored(pf, anim)
    if not (anim and pf._blizzMirror) then return false end
    local kit = ns.UF_BLIZZ
    return ns.UF_Forever() == true and kit ~= nil and pf._blizzGeom == kit.player
end
local function RestFind(mirrored)
    return function(frame, ctx)
        local pf = UF(frame, ctx)
        if not pf then return nil end
        local a = pf._restAnim
        if not (a and a:IsShown()) then a = nil end
        if RestMirrored(pf, a) ~= mirrored then return nil end
        return a or pf._restText
    end
end

-- An absorb strip bar's fill (its frame spans the whole health bar whatever
-- the value): the drawn part only.
local function StripFill(field)
    return function(frame, ctx)
        local uf = UF(frame, ctx)
        local hp = uf and uf.HealthPrediction
        local ab = hp and hp.damageAbsorb
        local bar = ab and ab[field]
        if not (bar and bar.GetStatusBarTexture) then return nil end
        return bar:GetStatusBarTexture()
    end
end

-------------------------------------------------------------------------------
--  Element frames (each list reused; no allocation per call)
-------------------------------------------------------------------------------
-- Boss frames 2 to 5 (boss1 is the Boss Frames mover's frame).
local function BossFrames()
    local fr = ns.frames
    local n = 0
    if fr then
        for i = 1, #BOSS_EXTRA do
            local f = fr[BOSS_EXTRA[i]]
            if f then
                n = n + 1
                bossList[n] = f
            end
        end
    end
    for i = #bossList, n + 1, -1 do bossList[i] = nil end
    return bossList
end

-- A boss frame's cast bar (part of the boss frame, hung under it): its holder.
local function BossCastHolder(uf)
    local cb = uf and uf.Castbar
    return cb and cb:GetParent()
end

-- A unit frame's outside frames.
local function OutFrames(o)
    local list = {}
    return function()
        local n = 0
        local fr = ns.frames
        local uf = fr and fr[o.frame]
        if uf then
            local f
            if o.auras then
                f = AuraOf(uf, "buffs")
                if f then n = n + 1; list[n] = f end
                f = AuraOf(uf, "debuffs")
                if f then n = n + 1; list[n] = f end
            end
            if o.power then
                f = uf.Power
                if f then n = n + 1; list[n] = f end
            end
            if o.btb then
                f = uf.BottomTextBar
                if f then n = n + 1; list[n] = f end
            end
            if o.portrait then
                local p = Profile()
                local s = p and p[o.unit]
                f = uf.Portrait and uf.Portrait.backdrop
                if f and s and PortraitDetached(s) then n = n + 1; list[n] = f end
            end
            if o.classPower then
                f = ClassPowerBar()
                if f then n = n + 1; list[n] = f end
            end
            if o.happy then
                f = uf._petHappy
                if f then n = n + 1; list[n] = f end
            end
            if o.form then
                f = FormBar()
                if f then n = n + 1; list[n] = f end
            end
            if o.cast then
                f = BossCastHolder(uf)
                if f then n = n + 1; list[n] = f end
            end
        end
        for i = #list, n + 1, -1 do list[i] = nil end
        return list
    end
end

-- An outside frame's link: the section of the piece the frame is.
local function OutNav(o)
    local main = o.page == PAGE_MAIN
    return function(ctx)
        local fr = ns.frames
        local uf = fr and fr[o.frame]
        local f = ctx.frame
        local pre = Pre(ctx)
        if not (uf and f) then return nil end
        if f == uf.Power then
            local row = (main and Stock()) and "Hide Power Bar" or "Power Bar Height"
            return FOLDER, o.page, "POWER BAR", row, pre
        elseif f == uf.BottomTextBar then
            return FOLDER, o.page, "TEXT BAR", "Enable Text Bar", pre
        elseif uf.Portrait and f == uf.Portrait.backdrop then
            return FOLDER, o.page, "PORTRAIT", "Portrait Mode", pre
        elseif o.classPower and f == ClassPowerBar() then
            return FOLDER, o.page, "CLASS RESOURCE", "Enable Class Resource", pre
        elseif o.form and f == FormBar() then
            return FOLDER, o.page, "POWER BAR", "Power Type", pre
        elseif o.happy and f == uf._petHappy then
            return FOLDER, o.page, "PET HAPPINESS", "Show Happiness", pre
        elseif o.cast and f == BossCastHolder(uf) then
            return FOLDER, o.page, "CAST BAR", "Cast Bar Height", pre
        elseif o.auras then
            local isBuff = f == AuraOf(uf, "buffs")
            if main then
                return FOLDER, o.page, "BUFFS AND DEBUFFS", isBuff and "Buff Display" or "Debuff Display", pre
            end
            return FOLDER, o.page, "BUFFS AND DEBUFFS", isBuff and "Buffs Location" or "Debuffs Location", pre
        end
        return nil
    end
end

local ELEMENTS = {
    { id = "uf.boss", label = "Boss Frames", frames = BossFrames,
      nav = function(ctx) return FOLDER, PAGE_BOSS, "HEALTH BAR", HealthRow(), nil end },
}
for i = 1, #OUT do
    local o = OUT[i]
    ELEMENTS[#ELEMENTS + 1] = { id = o.id, label = o.label, frames = OutFrames(o), nav = OutNav(o) }
end

-- Blizzard's own buff and debuff frames while they are the ones showing
-- (Player Aura Bars off, or on with Use Blizzard Buffs; read only, as Unlock
-- Mode's Blizzard frame boxes read them): the click opens Player Aura Bars at
-- its Enable button, or at its Use Blizzard Buffs row.
local function PabNativeState()
    local p = Profile()
    local s = p and p.playerAuraBars
    if not (s and s.enabled == true) then return "off" end
    if s.useBlizzardBuffs == true then return "blizzard" end
    return nil
end
local function NativeAuraFrames(global)
    local out = {}
    return function()
        out[1] = PabNativeState() and _G[global] or nil
        return out
    end
end
local function NativeAuraNav()
    local state = PabNativeState()
    if state == "off" then return FOLDER, "Player Aura Bars", nil, "Enable Player Aura Bars", nil end
    if state == "blizzard" then return FOLDER, "Player Aura Bars", nil, "Use Blizzard Buffs", nil end
    return nil
end
ELEMENTS[#ELEMENTS + 1] = { id = "pab.nativeBuffs", label = "Buffs", frames = NativeAuraFrames("BuffFrame"),
    nav = NativeAuraNav }
ELEMENTS[#ELEMENTS + 1] = { id = "pab.nativeDebuffs", label = "Debuffs", frames = NativeAuraFrames("DebuffFrame"),
    nav = NativeAuraNav }

-- The Unlock Mode elements' links: each frame's health bar row, the class
-- resource and cast bar rows, each with its unit selected.
local function UnitLink(key, section, row)
    return { key = key, nav = function(ctx)
        local h = row
        if type(h) == "function" then h = h(ctx) end
        return FOLDER, PAGE_OF[key], section, h, Pre(ctx)
    end }
end
local LINKS = {
    UnitLink("player", "HEALTH BAR", HealthRow),
    UnitLink("target", "HEALTH BAR", HealthRow),
    UnitLink("focus", "HEALTH BAR", HealthRow),
    UnitLink("pet", "HEALTH BAR", HealthRow),
    UnitLink("targettarget", "HEALTH BAR", HealthRow),
    UnitLink("focustarget", "HEALTH BAR", HealthRow),
    UnitLink("boss", "HEALTH BAR", HealthRow),
    UnitLink("classPower", "CLASS RESOURCE", "Enable Class Resource"),
    UnitLink("playerCastbar", "CAST BAR", "Show Cast Bar"),
    UnitLink("targetCastbar", "CAST BAR", "Show Cast Bar"),
    UnitLink("focusCastbar", "CAST BAR", "Show Cast Bar"),
    UnitLink("petCastbar", "CAST BAR", "Cast Bar Width"),
    -- A Player Aura Bars bar as a whole (PAB_Buffs, PAB_Debuffs, PAB_Custom*):
    -- its mover box, the bar's full icon grid; the bar's CORE section with the
    -- bar selected. Its icons stay offered one by one above it (AuraFocus).
    { prefix = "PAB_", nav = function(ctx)
        local map = EllesmereUI._ELEMENT_SETTINGS_MAP
        local m = map and ctx.unlockKey and map[ctx.unlockKey]
        return FOLDER, "Player Aura Bars", "CORE", nil, m and m.preSelectFn or nil
    end },
}

-------------------------------------------------------------------------------
--  Part builders
-------------------------------------------------------------------------------
-- A unit part: its region through the unit frame, offered over any of the
-- unit's frames.
local function Part(t)
    t.detached = true
    return t
end

-- A health bar text slot (CORE TEXT POSITIONS; its row label is the slot's).
local SLOT_PREFIX = { LeftText = "leftText", RightText = "rightText", CenterText = "centerText",
    ExtraText = "extraText" }
local function TextPart(id, field, label, elements)
    return Part({ id = id, label = label, element = elements, find = Field(field),
        span = SlotSpan(HealthPlace(SLOT_PREFIX[field])),
        nav = Nav("CORE TEXT POSITIONS", label) })
end

-- A Text Bar text (TEXT BAR) on the main frames; label is the builder's
-- (the Text Bar's name first), row the section's row label.
local function BtbPart(id, field, label, row)
    return Part({ id = id, label = label, element = MAIN, find = Sub("BottomTextBar", field),
        span = BTB_SLOT[field] and SlotSpan(BtbPlace(field)) or TextSpan,
        nav = Nav("TEXT BAR", row) })
end

local function LevelPart(id, mirrored)
    return Part({ id = id, label = "Level", element = MAIN_BOSS, find = LevelText(mirrored), span = TextSpan,
        nav = Nav("HEALTH BAR", "Show Level") })
end

local function RestPart(id, mirrored)
    return Part({ id = id, label = "Rested Indicator", element = PLAYER, find = RestFind(mirrored), span = TextSpan,
        nav = Nav("EXTRAS", "Rested Indicator") })
end

-------------------------------------------------------------------------------
--  Registration
-------------------------------------------------------------------------------
-------------------------------------------------------------------------------
--  Aura icons (the engine's focus entries)
-------------------------------------------------------------------------------
-- An aura icon's button reads secret on every rect, so the engine finds it
-- from the mouse focus (its button takes the mouse for its tooltip; an icon
-- with tooltips off takes none and is not offered) and asks here which
-- container holds it: a unit frame's buff or debuff container, or a Player
-- Aura Bars bar. Each answer is built once per unit and side (per bar for
-- Player Aura Bars, its name read again each time) and kept.
local AURA_UNIT_LABEL = { player = "Player", target = "Target", focus = "Focus", pet = "Pet",
    targettarget = "Target of Target", focustarget = "Focus Target" }
local auraInfo = {}

local function UnitAuraInfo(unit, isBuff)
    local side = isBuff and "buffs" or "debuffs"
    local byUnit = auraInfo[unit]
    if not byUnit then
        byUnit = {}
        auraInfo[unit] = byUnit
    end
    local info = byUnit[side]
    if info then return info end
    local boss = unit:find("^boss") ~= nil
    local label = boss and "Boss Frames" or AURA_UNIT_LABEL[unit]
    if not label then return nil end
    local page = boss and PAGE_BOSS or PAGE_OF[unit]
    info = { label = label, part = isBuff and "Buffs" or "Debuffs" }
    info.nav = function()
        local row
        if boss then
            -- A boss side shows its Simple display or its Location lanes.
            local p = Profile()
            local s = p and p.boss
            local simple = s and (isBuff and ns.GetBossSimpleBuffMode(s) or ns.GetBossSimpleDebuffMode(s)) ~= "none"
            if simple then
                row = isBuff and "Simple Buff Display" or "Simple Debuff Display"
            else
                row = isBuff and "Buffs Location" or "Debuffs Location"
            end
            return FOLDER, page, "BUFFS AND DEBUFFS", row, nil
        end
        if page == PAGE_MAIN then
            row = isBuff and "Buff Display" or "Debuff Display"
        else
            row = isBuff and "Buffs Location" or "Debuffs Location"
        end
        local map = EllesmereUI._ELEMENT_SETTINGS_MAP
        local m = map and map[unit]
        return FOLDER, page, "BUFFS AND DEBUFFS", row, m and m.preSelectFn or nil
    end
    byUnit[side] = info
    return info
end

-- A Player Aura Bars bar: its CORE section's Icon Size with the bar selected
-- (the Unlock Mode settings map's selector for the bar's key).
local pabInfo = {}
local function PabAuraInfo(key, isBuff)
    local info = pabInfo[key]
    if not info then
        info = { label = "Player Aura Bars" }
        info.nav = function()
            local map = EllesmereUI._ELEMENT_SETTINGS_MAP
            local m = map and map[key]
            return FOLDER, "Player Aura Bars", "CORE", "Icon Size", m and m.preSelectFn or nil
        end
        pabInfo[key] = info
    end
    -- The bar's own name, as its mover shows it (a bar can be renamed).
    local reg = EllesmereUI._unlockRegisteredElements
    local el = reg and reg[key]
    info.part = (el and el.label) or (isBuff and "Buffs" or "Debuffs")
    return info
end

local function AuraFocus(container)
    local reg = ns.UF_AuraRegistry
    if reg then
        for unit, e in pairs(reg) do
            if e.buffs == container then return UnitAuraInfo(unit, true) end
            if e.debuffs == container then return UnitAuraInfo(unit, false) end
        end
    end
    local bar = ns.PAB_ContainerBar
    if bar then
        local key, isBuff = bar(container)
        if key then return PabAuraInfo(key, isBuff) end
    end
    return nil
end

CTE.Register(FOLDER, {
    elements = ELEMENTS,
    links = LINKS,
    focus = { { match = AuraFocus } },
    parts = {
        -- The health bar (every frame): its size row.
        Part({ id = "uf.health", label = "Health Bar", element = ALL_UNITS, find = Field("Health"),
          nav = Nav("HEALTH BAR", HealthRow) }),

        -- Health bar text slots: Main Frames (-300..300), the small frames
        -- (Mini Frames and Boss Frames: -100..100 by -60..60, Extra -300..300).
        TextPart("uf.leftText", "LeftText", "Left Text", MAIN),
        TextPart("uf.rightText", "RightText", "Right Text", MAIN),
        TextPart("uf.centerText", "CenterText", "Center Text", MAIN),
        TextPart("uf.extraText", "ExtraText", "Extra Text (full length)", MAIN_BOSS),
        TextPart("uf.small.leftText", "LeftText", "Left Text", SMALL),
        TextPart("uf.small.rightText", "RightText", "Right Text", SMALL),
        TextPart("uf.small.centerText", "CenterText", "Center Text", SMALL),

        -- Blizzard Style level number (main frames and boss frames).
        LevelPart("uf.levelText", false),
        LevelPart("uf.levelText.mirrored", true),

        -- Power bar: its height row (Main Frames, and the Mini Frames' Target
        -- of Target and Focus Target); a stock style's Hide Power Bar instead
        -- on the main frames (the small frames keep the stock bar, no rows).
        Part({ id = "uf.powerBar", label = "Power Bar", element = ALL_UNITS, find = EuiOnly(Field("Power")),
          nav = Nav("POWER BAR", "Power Bar Height") }),
        Part({ id = "uf.powerBar.stock", label = "Power Bar", element = MAIN,
          find = function(frame, ctx)
              if not Stock() then return nil end
              local uf = UF(frame, ctx)
              return uf and uf.Power
          end,
          nav = Nav("POWER BAR", "Hide Power Bar") }),
        -- Power text (every frame with one): Power Text on Main Frames, Text
        -- Position on the Mini and Boss pages.
        Part({ id = "uf.powerText", label = "Power Text", element = ALL_UNITS, find = Sub("Power", "_ppFS"),
          span = SlotSpan(PowerPlace),
          nav = Nav("POWER BAR", function(ctx) return IsMain(ctx) and "Power Text" or "Text Position" end) }),

        -- Portrait: Portrait Mode on Main Frames; Show Portrait on the Mini and
        -- Boss pages (EllesmereUI look).
        Part({ id = "uf.portrait", label = "Portrait", element = MAIN, find = Sub("Portrait", "backdrop"),
          nav = Nav("PORTRAIT", "Portrait Mode") }),
        Part({ id = "uf.small.portrait", label = "Portrait", element = SMALL, find = EuiOnly(Sub("Portrait", "backdrop")),
          nav = Nav("DISPLAY", "Show Portrait") }),
        -- The Outer Ring round a detached round portrait (Shape Border cog).
        Part({ id = "uf.portraitRing", label = "Outer Ring", element = MAIN,
          find = EuiOnly(function(frame, ctx)
              local uf = UF(frame, ctx)
              local bd = uf and uf.Portrait and uf.Portrait.backdrop
              return bd and bd._outerRing
          end),
          nav = Nav("PORTRAIT", "Shape Border") }),
        -- The Portrait Dragon (its toggle).
        Part({ id = "uf.dragon", label = "Dragon", element = MAIN,
          find = EuiOnly(function(frame, ctx)
              local uf = UF(frame, ctx)
              local bd = uf and uf.Portrait and uf.Portrait.backdrop
              return bd and bd._winglessDragon
          end),
          nav = Nav("PORTRAIT", DragonToggleRow) }),
        -- The cast bar's icon while Show Icon on Portrait sets it there.
        Part({ id = "uf.castIconPortrait", label = "Cast Icon on Portrait", element = MAIN, find = CastIconOnPortrait,
          nav = Nav("CAST BAR", "Show Icon") }),

        -- Text Bar (main frames): the bar, its texts and its class icon.
        Part({ id = "uf.textBar", label = "Text Bar", element = MAIN, find = Field("BottomTextBar"),
          nav = Nav("TEXT BAR", "Enable Text Bar") }),
        BtbPart("uf.btb.leftText", "LeftText", "Text Bar Left Text", "Left Text"),
        BtbPart("uf.btb.rightText", "RightText", "Text Bar Right Text", "Right Text"),
        BtbPart("uf.btb.centerText", "CenterText", "Text Bar Center Text", "Center Text"),
        BtbPart("uf.btb.classIcon", "ClassIcon", "Text Bar Class Icon", "Class Icon"),

        -- Class resource: on the player frame, or its own mover when unlocked.
        Part({ id = "uf.classResource", label = "Class Resource", element = CLASS_RESOURCE,
          find = function(frame, ctx)
              if ctx.key == "classPower" then return frame end
              return ClassPowerBar()
          end,
          nav = Nav("CLASS RESOURCE", "Enable Class Resource") }),

        -- Buffs and debuffs: the frame's aura containers.
        Part({ id = "uf.buffs", label = "Buffs", element = MAIN, find = Aura("buffs"),
          nav = Nav("BUFFS AND DEBUFFS", "Buff Display") }),
        Part({ id = "uf.debuffs", label = "Debuffs", element = MAIN, find = Aura("debuffs"),
          nav = Nav("BUFFS AND DEBUFFS", "Debuff Display") }),
        Part({ id = "uf.boss.buffs", label = "Buffs", element = BOSS, find = BossAura("buffs", true, false),
          nav = Nav("BUFFS AND DEBUFFS", "Buffs Location") }),
        Part({ id = "uf.boss.debuffs", label = "Debuffs", element = BOSS, find = BossAura("debuffs", false, false),
          nav = Nav("BUFFS AND DEBUFFS", "Debuffs Location") }),
        Part({ id = "uf.boss.simpleBuffs", label = "Simple Buff Display", element = BOSS, find = BossAura("buffs", true, true),
          nav = Nav("BUFFS AND DEBUFFS", "Simple Buff Display") }),
        Part({ id = "uf.boss.simpleDebuffs", label = "Simple Debuff Display", element = BOSS,
          find = BossAura("debuffs", false, true),
          nav = Nav("BUFFS AND DEBUFFS", "Simple Debuff Display") }),
        Part({ id = "uf.mini.buffs", label = "Buffs", element = MINI, find = Aura("buffs"),
          nav = Nav("BUFFS AND DEBUFFS", "Buffs Location") }),
        Part({ id = "uf.mini.debuffs", label = "Debuffs", element = MINI, find = Aura("debuffs"),
          nav = Nav("BUFFS AND DEBUFFS", "Debuffs Location") }),

        -- The Absorb Bar and Heal Absorb Bar strips: their drawn fill.
        Part({ id = "uf.absorbBar", label = "Absorb Bar", element = MAIN, find = StripFill("_topBar"),
          nav = Nav("ABSORBS AND HEALS", "Absorb Bar") }),
        Part({ id = "uf.healAbsorbBar", label = "Heal Absorb Bar", element = MAIN, find = StripFill("_healTopBar"),
          nav = Nav("ABSORBS AND HEALS", "Heal Absorb Bar") }),

        -- WoW Forever druid: the Form Power Bar and its text (Power Type cog,
        -- Form Text Position cog).
        Part({ id = "uf.formBar", label = "Form Power Bar", element = PLAYER, find = FormBar,
          nav = Nav("POWER BAR", "Power Type") }),
        Part({ id = "uf.formText", label = "Form Power Text", element = PLAYER,
          find = function()
              local bar = FormBar()
              return bar and bar.text
          end, span = TextSpan,
          nav = Nav("POWER BAR", "Form Power Text") }),

        -- WoW Forever threat % (target, focus).
        Part({ id = "uf.threatPct", label = "Threat %", element = TARGET_FOCUS, find = Field("_threatPctText"), span = TextSpan,
          nav = Nav("DISPLAY", "Show Threat % on Target") }),

        -- Indicators (EXTRAS on Main Frames, INDICATORS on Boss Frames).
        Part({ id = "uf.combat", label = "Combat Indicator", element = PLAYER_TARGET, find = Field("_combatIndicator"),
          nav = Nav("EXTRAS", "Combat Indicator") }),
        Part({ id = "uf.raidMarker", label = "Raid Marker", element = MAIN, find = Field("_raidMarkerIcon"),
          nav = Nav("EXTRAS", "Raid Marker") }),
        Part({ id = "uf.boss.raidMarker", label = "Raid Marker", element = BOSS, find = Field("_raidMarkerIcon"),
          nav = Nav("INDICATORS", "Show Raid Marker") }),
        Part({ id = "uf.leader", label = "Leader Indicator", element = PLAYER_TARGET, find = Field("_leaderIndicator"),
          nav = Nav("EXTRAS", "Leader Indicator") }),
        Part({ id = "uf.elite", label = "Elite/Rare Indicator", element = TARGET, find = Field("_eliteIndicator"),
          nav = Nav("EXTRAS", "Elite/Rare Indicator") }),
        Part({ id = "uf.faction", label = "Faction/PvP Indicator", element = PLAYER_TARGET, find = Field("_factionIndicator"),
          nav = Nav("EXTRAS", "Faction/PvP Indicator") }),
        Part({ id = "uf.pvpTimer", label = "PvP Flagged Timer", element = PLAYER, find = Field("_pvpTimerText"), span = TextSpan,
          nav = Nav("EXTRAS", "PvP Flagged Timer") }),
        RestPart("uf.rested", false),
        RestPart("uf.rested.mirrored", true),
        Part({ id = "uf.happiness", label = "Pet Happiness", element = PET, find = Field("_petHappy"),
          nav = Nav("PET HAPPINESS", "Show Happiness") }),

        -- Cast bars of the main frames (CAST BAR on Main Frames): parts of the
        -- cast bar elements, in their holders' trees.
        { id = "uf.cast.bar", label = "Cast Bar", element = CASTS, find = function(_, ctx) return CastBar(ctx) end,
          nav = Nav("CAST BAR", "Show Cast Bar") },
        { id = "uf.cast.name", label = "Spell Name", element = CASTS, find = CastRegion("Text"), span = TextSpan,
          nav = Nav("CAST BAR", "Spell Name") },
        { id = "uf.cast.duration", label = "Duration", element = CASTS, find = CastRegion("Time"), span = TextSpan,
          nav = Nav("CAST BAR", "Duration") },
        { id = "uf.cast.target", label = "Spell Target", element = CASTS, find = CastRegion("Target"), span = TextSpan,
          nav = Nav("CAST BAR", "Spell Target") },
        { id = "uf.cast.icon", label = "Cast Icon", element = CASTS, find = CastRegion("_iconFrame"),
          nav = Nav("CAST BAR", "Show Icon") },
        -- The pet's cast bar (Mini Frames' CAST BAR: its width and height).
        { id = "uf.pet.cast.bar", label = "Cast Bar", element = "petCastbar", find = function(_, ctx) return CastBar(ctx) end,
          nav = Nav("CAST BAR", "Cast Bar Width") },

        -- Boss frames' cast bars (part of the boss frame, hung under it).
        Part({ id = "uf.boss.cast.bar", label = "Cast Bar", element = BOSS,
          find = function(frame, ctx) return BossCastHolder(UF(frame, ctx)) end,
          nav = Nav("CAST BAR", "Cast Bar Height") }),
        Part({ id = "uf.boss.cast.icon", label = "Cast Icon", element = BOSS, find = Sub("Castbar", "_iconFrame"),
          nav = Nav("CAST BAR", "Show Cast Icon") }),
        Part({ id = "uf.boss.cast.name", label = "Spell Name", element = BOSS, find = Sub("Castbar", "Text"), span = TextSpan,
          nav = Nav("CAST BAR", "Spell Name") }),
        Part({ id = "uf.boss.cast.duration", label = "Duration", element = BOSS, find = Sub("Castbar", "Time"), span = TextSpan,
          nav = Nav("CAST BAR", "Duration") }),
        Part({ id = "uf.boss.cast.target", label = "Spell Target", element = BOSS, find = Sub("Castbar", "Target"), span = TextSpan,
          nav = Nav("INDICATORS", "Spell Target") }),
    },
})
