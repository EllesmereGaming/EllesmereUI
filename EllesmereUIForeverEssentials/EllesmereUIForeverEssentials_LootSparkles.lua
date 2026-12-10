if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
-------------------------------------------------------------------------------
--  EllesmereUIForeverEssentials_LootSparkles.lua  (WoW Forever only)
--  Sparkles, on what its cog picks:
--    Quest Items: the game's own loot sparkles (a CVar graphics presets
--      reset, so it is set again after each).
--    Gathering Resources, Chests, Other Interactable Objects: the game's icon
--      over its soft interact target (the object the Interact key would use,
--      one at a time) and stars of ours twinkling all over that object,
--      while it is of a picked kind, told and colored by the cursor the game
--      would show for it: the herbalism and mining cursors (GatherHerbs, Mine), a plain "use" cursor
--      (a chest, door or lever: no API tells them apart), or a cursor of its
--      own (a mailbox).
--  Account-wide soft interact CVars are held through HoldCVar while one of
--  those three is on (see SOFT_CVARS); EllesmereUIDB.lootSparklesSoftWas
--  (not exported) keeps the values put back.
-------------------------------------------------------------------------------
local _, module = ...

-- Settings live in EllesmereUIDB.lootSparkles; unset keys read these.
local F = module.Feature("lootSparkles", { enabled = false, quest = true, gather = false, chests = false, objects = false })

local OWNER = "EllesmereUIForeverEssentials"

-------------------------------------------------------------------------------
--  Quest Items
-------------------------------------------------------------------------------
local CVAR = "outlineModeShowLootEffectWhenDisabled"
local WATCHED = {
    graphicsquality = true,
    raidgraphicsquality = true,
    [CVAR:lower()] = true,
}

local ev = CreateFrame("Frame")

-- EllesmereUIDB.lootSparklesWas: the CVar before the hold (false: it read nil); not exported.
local function ApplyQuest()
    local db = EllesmereUIDB
    if not db then return end
    local on = F.Enabled() and F.Get("quest")
    if not on and db.lootSparklesWas == nil then
        ev:UnregisterEvent("CVAR_UPDATE")
        return
    end
    if InCombatLockdown() then
        EllesmereUI.CombatQueue.Defer("LootSparkles", ApplyQuest)
        return
    end
    local cur = C_CVar.GetCVar(CVAR)
    if on then
        if db.lootSparklesWas == nil then db.lootSparklesWas = cur or false end
        -- a client without the CVar: nothing to write
        if cur and cur ~= "1" then EllesmereUI.HoldCVar(CVAR, "1", OWNER) end
        ev:RegisterEvent("CVAR_UPDATE")
    else
        ev:UnregisterEvent("CVAR_UPDATE")
        local was = db.lootSparklesWas
        db.lootSparklesWas = nil
        if was and cur ~= was then
            EllesmereUI.ReleaseCVar(CVAR, was, OWNER)
        else
            EllesmereUI.DropHold(CVAR, OWNER)
        end
    end
end

ev:SetScript("OnEvent", function(_, _, name)
    if type(name) == "string" and WATCHED[name:lower()] then ApplyQuest() end
end)

-------------------------------------------------------------------------------
--  Gathering Resources, Chests, Other Interactable Objects
-------------------------------------------------------------------------------
local UNIT = "softinteract"
-- Name, value held. The first one first: the others read whether it is ours.
-- The others (target = true) put an icon or a nameplate (the marker hangs on
-- it) on any target: held while the target is an object of a picked kind; on
-- any other target, held at "0" when soft interact is on only because of us,
-- else not held.
local SOFT_CVARS = {
    { "SoftTargetInteract", "3" },
    { "SoftTargetIconGameObject", "1", target = true },
    { "SoftTargetIconInteract", "1", target = true },
    { "SoftTargetNameplateInteract", "1", target = true },
}
local SOFT_WATCHED = {}  -- CVAR_UPDATE names, lower case
for i = 1, #SOFT_CVARS do SOFT_WATCHED[SOFT_CVARS[i][1]:lower()] = true end
local SOFT_EVENTS = { "PLAYER_SOFT_INTERACT_CHANGED", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "CVAR_UPDATE" }

-- The game's cursor name (the atlas cursor_<name>_<size>, lower case) = what
-- the object is; an object under any other cursor is "objects".
local CURSOR_KINDS = {
    gatherherbs = "herbs", mine = "ore",
    interact = "chests", questinteract = "chests", openhand = "chests", openhandglow = "chests",
    pickup = "chests", lootall = "chests", lock = "chests", picklock = "chests",
}
-- What the object is = its setting.
local SETTINGS = { herbs = "gather", ore = "gather", chests = "chests", objects = "objects" }
local COLORS = {
    herbs = { 0.3, 1, 0.3 },
    ore = { 1, 0.55, 0.15 },
    chests = { 1, 0.82, 0 },
    objects = { 0.55, 0.8, 1 },
}

-- The marker, on the object under the game's icon for it: stars that pop,
-- twinkle and rise all over it. Animation groups only: no Lua runs per frame.
local STAR_TEX = "Interface\\Cooldown\\star4"
-- The object's middle is GAP below the game's icon (the gap from the icon to
-- the object's top, the same at any distance), then half the object's height
-- lower. That half height and the stars' spread are laid out for the camera
-- at its farthest (GetCameraZoom() ~38), per kind (SHAPES: half height,
-- spread). The object the Interact key would use stands by the player, so
-- its size on screen grows as the camera comes in, about as
-- (FAR + NEAR) / (zoom + NEAR) (measured: a vein 60 px under its icon at zoom
-- 38, 130 px at zoom 5).
local GAP = 30
local FAR, NEAR = 38, 8.5
local SHAPES = {
    herbs = { 8, 0.6 },
    ore = { 30, 1 },
    chests = { 16, 0.8 },
    objects = { 18, 0.8 },
}
-- Stars: x, y from the object's middle, size, then the seconds before it
-- shows and after it has gone in each loop: loops of different lengths, so
-- the stars drift apart and twinkle at random.
local STARS = {
    { -24, -10, 20, 0, 0.3 },    { 22, -18, 16, 0.35, 0.5 }, { -10, 18, 14, 0.7, 0.2 },  { 16, 10, 22, 1.05, 0.4 },
    { 2, -30, 14, 0.2, 0.6 },    { -34, 8, 12, 0.55, 0.3 },  { 36, -4, 14, 0.9, 0.5 },   { -4, 2, 18, 1.2, 0.2 },
    { -20, -32, 12, 0.4, 0.4 },  { 26, 24, 12, 0.1, 0.6 },   { -30, 26, 16, 0.8, 0.3 },  { 8, -14, 12, 0.6, 0.5 },
    { 30, -26, 14, 0.15, 0.45 }, { -14, -22, 16, 1, 0.35 },  { 12, 30, 12, 0.5, 0.55 },  { -38, -12, 14, 0.3, 0.25 },
}
local SHOWN = 1.3      -- seconds each star is seen in its loop
local BRIGHT = 0.8     -- a star at its brightest
local STAR_SIZE = 0.75 -- the sizes in STARS, for a discreet glow

local IsSecret, PlainString = EllesmereUI.IsSecret, EllesmereUI.PlainString

local softEv = CreateFrame("Frame")
local probe, refs      -- the texture the game's cursor is read from; cursor file = what the object is
local iconWanted       -- the target last seen was an object of a picked kind
local host, paint      -- the marker's frame; its textures, colored by kind
local plateShown, kindShown
local HoldSoft

local function SoftOn()
    return F.Enabled() and (F.Get("gather") or F.Get("chests") or F.Get("objects"))
end

-- The cursor name in an atlas ("cursor_unablemine_32"), a file path
-- ("Interface\Cursor\Mine") or the texture the game sets on a soft interact
-- target ("Cursor Crosshair_Mine_64", WoW Forever 1.60.1), without the prefix
-- of a target out of reach.
local function CursorName(s)
    s = s:lower():match("([^\\/ ]+)$") or ""
    return (s:gsub("%.blp$", ""):gsub("^cursor_", ""):gsub("^crosshair_", ""):gsub("_%d+$", ""):gsub("^unable", ""))
end

-- The cursor art as a file ID, for a cursor the game sets by file alone.
local function AddRef(kind)
    local file = probe:GetTexture()
    if type(file) == "number" then refs[file] = kind end
end

local function BuildProbe()
    probe = CreateFrame("Frame"):CreateTexture()
    refs = {}
    for cursor, kind in pairs(CURSOR_KINDS) do
        probe:SetAtlas("cursor_" .. cursor .. "_32")
        AddRef(kind)
        probe:SetTexture("Interface\\Cursor\\" .. cursor)
        AddRef(kind)
        probe:SetTexture("Interface\\Cursor\\Unable" .. cursor)
        AddRef(kind)
    end
end

-- What the unit is, nil when the game shows no cursor for it.
local function Kind(unit)
    if not probe then BuildProbe() end
    local has = SetUnitCursorTexture(probe, unit, nil, true)
    if IsSecret(has) or not has then return nil end
    local name = PlainString(probe:GetAtlas())
    if not name then
        local file = probe:GetTexture()
        if type(file) == "number" then return refs[file] or "objects" end
        name = PlainString(file)
    end
    return name and CURSOR_KINDS[CursorName(name)] or "objects"
end

local function Stop()
    if not plateShown then return end
    plateShown, kindShown = nil, nil
    host:Hide()
end

local function Anim(region, looping)
    local ag = region:CreateAnimationGroup()
    ag:SetLooping(looping)
    return ag
end

local function Fade(ag, from, to, delay, duration)
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(from)
    a:SetToAlpha(to)
    a:SetStartDelay(delay)
    a:SetDuration(duration)
end

local function Move(ag, x, y, delay, duration)
    local a = ag:CreateAnimation("Translation")
    a:SetOffset(x, y)
    a:SetStartDelay(delay)
    a:SetDuration(duration)
    a:SetSmoothing("IN_OUT")
end

-- Built once; its animations play while it is shown.
local function BuildMarker()
    host = CreateFrame("Frame")
    host:SetSize(1, 1)
    host:Hide()
    paint = {}
    local groups = {}
    for i, p in ipairs(STARS) do
        local star = host:CreateTexture(nil, "OVERLAY")
        star:SetTexture(STAR_TEX)
        star:SetBlendMode("ADD")
        star:SetDesaturated(true)
        star:SetAlpha(0)
        paint[i] = star
        local ag = Anim(star, "REPEAT")
        local d = p[4]
        Fade(ag, 0, BRIGHT, d, 0.25)
        Fade(ag, BRIGHT, 0, d + 0.8, 0.5)
        Fade(ag, 0, 0, d + SHOWN, p[5])  -- the rest of the loop
        -- a pop, then a twinkle down
        local grow = ag:CreateAnimation("Scale")
        grow:SetScaleFrom(0.3, 0.3)
        grow:SetScaleTo(1.4, 1.4)
        grow:SetStartDelay(d)
        grow:SetDuration(0.3)
        local shrink = ag:CreateAnimation("Scale")
        shrink:SetScaleFrom(1, 1)
        shrink:SetScaleTo(0.5, 0.5)
        shrink:SetStartDelay(d + 0.3)
        shrink:SetDuration(SHOWN - 0.3)
        Move(ag, 0, 10, d, SHOWN)
        groups[i] = ag
    end
    host:SetScript("OnShow", function()
        for i = 1, #groups do groups[i]:Play() end
    end)
    host:SetScript("OnHide", function()
        for i = 1, #groups do groups[i]:Stop() end
    end)
end

-- Spreads the stars over the object of that kind for the camera's distance
-- now (read when the target changes: no event tells a zoom).
local laidOut
local function Layout(icon, kind)
    local z = tonumber(GetCameraZoom()) or FAR
    local k = (FAR + NEAR) / (math.max(z, 0) + NEAR)
    k = math.floor(math.min(math.max(k, 0.8), 4) * 10 + 0.5) / 10
    local key = kind .. k
    if key == laidOut and host:GetParent() == icon then return end
    laidOut = key
    local shape = SHAPES[kind]
    local spread = shape[2] * k
    host:SetParent(icon)
    host:ClearAllPoints()
    host:SetPoint("CENTER", icon, "CENTER", 0, -(GAP + shape[1] * k))
    -- The stars grow with the camera as much as their spread: the object
    -- looks the same from near and far.
    for i, p in ipairs(STARS) do
        local star = paint[i]
        star:SetSize(p[3] * k * STAR_SIZE, p[3] * k * STAR_SIZE)
        star:SetPoint("CENTER", host, "CENTER", p[1] * spread, p[2] * spread)
    end
end

-- An object of a picked kind: its icon and the marker; another object or a
-- character: neither; no target keeps the icon of the last.
local function Refresh()
    local want, kind = iconWanted, nil
    -- UnitExists is false for a game object (WoW Forever 1.60.1).
    local object = UnitIsGameObject(UNIT)
    if IsSecret(object) then object = nil end
    if object then
        kind = Kind(UNIT)
        if kind and not F.Get(SETTINGS[kind]) then kind = nil end
        want = kind ~= nil
    else
        local unit = UnitExists(UNIT)
        if not IsSecret(unit) and unit then want = false end
    end
    if want ~= iconWanted then
        iconWanted = want
        HoldSoft()
    end
    local plate = kind and C_NamePlate.GetNamePlateForUnit(UNIT)
    if not plate then
        Stop()
        return
    end
    if not host then BuildMarker() end
    -- A child of the game's icon frame for the target (the nameplate without
    -- one): shown, faded and scaled with it.
    local uf = plate.UnitFrame
    Layout(uf and uf.SoftTargetFrame or plate, kind)
    if plateShown ~= plate then
        plateShown = plate
        host:Show()
    end
    if kindShown ~= kind then
        kindShown = kind
        local c = COLORS[kind]
        -- The color a third of the way to white: bright, still the kind's.
        for i = 1, #paint do
            paint[i]:SetVertexColor((2 * c[1] + 1) / 3, (2 * c[2] + 1) / 3, (2 * c[3] + 1) / 3)
        end
    end
end

-- Holds the soft interact CVars wanted now, and puts back the others it
-- changed. A write's own CVAR_UPDATE runs this function again: the saved
-- table is read again after each write.
function HoldSoft()
    local db = EllesmereUIDB
    local on = SoftOn()
    if not on and not db.lootSparklesSoftWas then return end
    if InCombatLockdown() then
        EllesmereUI.CombatQueue.Defer("LootSparklesSoft", HoldSoft)
        return
    end
    for i = 1, #SOFT_CVARS do
        local name, want = SOFT_CVARS[i][1], SOFT_CVARS[i][2]
        local cur = C_CVar.GetCVar(name)
        local was = db.lootSparklesSoftWas
        if SOFT_CVARS[i].target and not iconWanted then
            want = was and was[SOFT_CVARS[1][1]] ~= nil and "0" or nil
        end
        if on and want then
            -- a client without the CVar: nothing to write
            if cur and cur ~= want and EllesmereUI.HoldCVar(name, want, OWNER) then
                was = db.lootSparklesSoftWas
                if not was then
                    was = {}
                    db.lootSparklesSoftWas = was
                end
                if was[name] == nil then was[name] = cur end
            end
        elseif was and was[name] ~= nil then
            local before = was[name]
            was[name] = nil
            if next(was) == nil then db.lootSparklesSoftWas = nil end
            if cur ~= before then
                EllesmereUI.ReleaseCVar(name, before, OWNER)
            else
                EllesmereUI.DropHold(name, OWNER)
            end
        end
    end
end

softEv:SetScript("OnEvent", function(_, event, arg)
    if event == "CVAR_UPDATE" then
        if type(arg) == "string" and SOFT_WATCHED[arg:lower()] then HoldSoft() end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        -- The nameplate is still its unit's during this event.
        if plateShown and C_NamePlate.GetNamePlateForUnit(arg) == plateShown then Stop() end
    elseif event ~= "NAME_PLATE_UNIT_ADDED" or C_NamePlate.GetNamePlateForUnit(UNIT) ~= plateShown then
        -- A nameplate added: only when it is the target's and not the one shown.
        Refresh()
    end
end)

local function ApplySoft()
    if not EllesmereUIDB then return end
    if SoftOn() then
        for i = 1, #SOFT_EVENTS do softEv:RegisterEvent(SOFT_EVENTS[i]) end
        Refresh()
    else
        softEv:UnregisterAllEvents()
        Stop()
    end
    HoldSoft()
end

-------------------------------------------------------------------------------
local function Apply()
    ApplyQuest()
    ApplySoft()
end

-- Uninstall EUI: the recorder puts the CVars back; the kept values go too.
EllesmereUI.OnUninstall(function()
    if EllesmereUIDB then
        EllesmereUIDB.lootSparklesWas = nil
        EllesmereUIDB.lootSparklesSoftWas = nil
    end
end)

EllesmereUI._LootSparkles = {
    Get = F.Get,
    Cfg = F.Cfg,
    Apply = Apply,
}

F.Start(Apply)
