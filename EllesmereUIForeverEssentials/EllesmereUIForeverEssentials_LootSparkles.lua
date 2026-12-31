if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
-------------------------------------------------------------------------------
--  EllesmereUIForeverEssentials_LootSparkles.lua  (WoW Forever only)
--  Sparkles, on what its cog picks:
--    Quest Items: the game's own loot sparkles (a CVar graphics presets
--      reset, so it is set again after each).
--    Herbs, Ore, Skinnable Corpses, Corpses with Loot: the game's icon over
--      its soft interact target (the object the Interact key would use, one
--      at a time) and stars of ours twinkling all over it, each kind on its
--      own and in its own color. Herbs, ore and skinnable corpses are told by
--      the cursor the game would show (GatherHerbs, Mine, Skin) and need their
--      profession; a corpse in reach that your Skinning is too low for shows
--      grey. Corpses with loot: the game's loot check, minus the corpses
--      looted since (loot window sources, heard only while that kind is on).
--    Longer Interact Reach (off): soft targeting looks up to 60 yards, and
--      while you move out of combat object nameplates show that far too
--      (nameplateGameObjectMaxDistance, EllesmereUIDB.lootSparklesPlateWas).
--  Account-wide soft interact CVars are held through HoldCVar while any of
--  those four is on and can show on this character (herbs, ore and skinnable
--  corpses need their profession; see SOFT_CVARS); EllesmereUIDB.lootSparklesSoftWas
--  (not exported) keeps the values put back. The player's change wins: a soft
--  interact CVar changed by anything but our own write is theirs from then on
--  (EllesmereUIDB.lootSparklesSoftOff, not exported, until the box is toggled
--  again). Under the Gamepad interface style those four stand down:
--  Blizzard_Gamepad sets temporary values on these CVars there, which a hold
--  would keep as the "before" values and put back as the player's own, so
--  nothing writes them while that style is on: the holds stay as they are and
--  go back, or carry on, once it ends.
-------------------------------------------------------------------------------
local _, module = ...

-- Settings live in EllesmereUIDB.lootSparkles; unset keys read these.
local F = module.Feature("lootSparkles", { enabled = false, quest = true, herbs = true, ore = true, skin = false, loot = false, reach = false })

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
--  Herbs, Ore, Corpses
-------------------------------------------------------------------------------
local UNIT = "softinteract"
-- Name, value held. The first one first: the others read whether it is ours.
-- reach = true: held only while Longer Interact Reach is on.
-- The others (target = true) put an icon or a nameplate (the marker hangs on
-- it) on any target: held while the target is one of the kinds on; on
-- any other target, held at "0" when soft interact is on only because of us,
-- else not held.
local SOFT_CVARS = {
    { "SoftTargetInteract", "3" },
    { "SoftTargetInteractRange", "60", reach = true },
    { "SoftTargetInteractOnlyInRange", "0", reach = true },
    { "SoftTargetIconGameObject", "1", target = true },
    { "SoftTargetIconInteract", "1", target = true },
    { "SoftTargetNameplateInteract", "1", target = true },
}
local SOFT_NAME = {}  -- CVAR_UPDATE names, lower case = the name above
for i = 1, #SOFT_CVARS do SOFT_NAME[SOFT_CVARS[i][1]:lower()] = SOFT_CVARS[i][1] end
local SOFT_EVENTS = {
    "PLAYER_SOFT_INTERACT_CHANGED", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "CVAR_UPDATE",
}
-- Corpses with Loot only: the corpses looted since they died.
local LOOT_EVENTS = { "LOOT_OPENED", "LOOT_CLOSED" }
-- Longer Interact Reach only: the object nameplates' distance while moving.
local REACH_EVENTS = {
    "PLAYER_STARTED_MOVING", "PLAYER_STOPPED_MOVING", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
}
local IS_REACH_EVENT = {}
for i = 1, #REACH_EVENTS do IS_REACH_EVENT[REACH_EVENTS[i]] = true end

-- The game's cursor name (the atlas cursor_<name>_<size>, lower case) = what
-- the object is; an object under any other cursor gets nothing.
local CURSOR_KINDS = { gatherherbs = "herbs", mine = "ore", skin = "skin" }
local COLORS = {
    herbs = { 0.3, 1, 0.3 },
    ore = { 1, 0.55, 0.15 },
    skin = { 0.75, 0.5, 0.3 },
    loot = { 1, 0.82, 0.2 },
}
local GREY = { 0.62, 0.62, 0.62 }
-- The gathering professions known, as bits (LINE_BIT summed): nil until read,
-- read again on SKILL_LINES_CHANGED (heard while a kind that needs one is on).
local LINE_BIT = { [182] = 1, [186] = 2, [393] = 4 }  -- Herbalism, Mining, Skinning
local KIND_BIT = { herbs = 1, ore = 2, skin = 4 }
local knownBits

local function Bit(index)
    if not index then return 0 end
    return LINE_BIT[select(7, GetProfessionInfo(index))] or 0
end

-- GetProfessions leaves a nil for an empty slot.
local function ReadKnown()
    local a, b, c, d, e = GetProfessions()
    return Bit(a) + Bit(b) + Bit(c) + Bit(d) + Bit(e)
end

local function KnowsProfession(kind)
    local bit = KIND_BIT[kind]
    if not bit then return true end
    if not knownBits then knownBits = ReadKnown() end
    return knownBits % (bit * 2) >= bit
end

-- Herbs and Ore started as one "gather" box: unset, they follow it when it was set.
local function KindOn(kind)
    local db = F.Read()
    if db[kind] == nil and db.gather ~= nil and (kind == "herbs" or kind == "ore") then return db.gather == true end
    return F.Get(kind) == true
end

local function KindColor(kind)
    local c = F.Read()[kind .. "Color"]
    if c then return c.r, c.g, c.b end
    c = COLORS[kind]
    return c[1], c[2], c[3]
end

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
-- The icon's middle above the nameplate's top (Blizzard_NamePlates.xml: 24 px tall, bottom at -8).
local ICON_Y = 4
local FAR, NEAR = 38, 8.5
local SHAPES = {
    herbs = { 8, 0.6 },
    ore = { 30, 1 },
    skin = { 14, 0.9 },
    loot = { 14, 0.9 },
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
local iconWanted       -- the target last seen was one of the kinds on
local host, paint      -- the marker's frame; its textures, colored by kind
local plateShown, kindShown
local HoldSoft
local writing          -- one of our own CVar writes is running: its CVAR_UPDATE is ours
local changed          -- soft interact CVars something else changed this frame, the verdict waiting: name = true
local heldAt = {}      -- soft interact CVars held now: name = the value held

-- A kind the cog turns on that can show on this character: herbs, ore and
-- skinnable corpses need their profession.
local function KindLive(kind)
    return KindOn(kind) and KnowsProfession(kind)
end

-- What the cog asks for, whether this character can show it or not.
local function SoftAsked()
    return F.Enabled() and (KindOn("herbs") or KindOn("ore") or KindOn("skin") or KindOn("loot"))
end

-- What the cog asks for that can show here, and whether it runs: never under
-- the Gamepad interface style (EllesmereUI.PadGamepadUI), where the game
-- borrows the soft interact CVars itself.
local function SoftWanted()
    return F.Enabled() and (KindLive("herbs") or KindLive("ore") or KindLive("skin") or KindOn("loot"))
end

local function ReachOn()
    return F.Get("reach") == true
end

local function SoftOn()
    return SoftWanted() and not EllesmereUI.PadGamepadUI()
end

-- The cursor name in an atlas ("cursor_unablemine_32"), a file path
-- ("Interface\Cursor\Mine") or the texture the game sets on a soft interact
-- target ("Cursor Crosshair_Mine_64", WoW Forever 1.60.1), without the prefix
-- of a target out of reach.
-- Second value: the "unable" variant (out of reach, or the skill too low).
local function CursorName(s)
    s = s:lower():match("([^\\/ ]+)$") or ""
    s = s:gsub("%.blp$", ""):gsub("^cursor_", ""):gsub("^crosshair_", ""):gsub("_%d+$", "")
    local name, unable = s:gsub("^unable", "")
    return name, unable > 0
end

-- The cursor art as a file ID, for a cursor the game sets by file alone.
local function AddRef(kind, unable)
    local file = probe:GetTexture()
    if type(file) == "number" then refs[file] = { kind, unable } end
end

local function BuildProbe()
    probe = CreateFrame("Frame"):CreateTexture()
    refs = {}
    for cursor, kind in pairs(CURSOR_KINDS) do
        probe:SetAtlas("cursor_" .. cursor .. "_32")
        AddRef(kind, false)
        probe:SetTexture("Interface\\Cursor\\" .. cursor)
        AddRef(kind, false)
        probe:SetTexture("Interface\\Cursor\\Unable" .. cursor)
        AddRef(kind, true)
    end
end

-- What the unit is and whether its cursor is the "unable" one; nil when the
-- game shows no cursor of ours for it.
local function Kind(unit)
    if not probe then BuildProbe() end
    local has = SetUnitCursorTexture(probe, unit, nil, true)
    if IsSecret(has) or not has then return nil end
    local name = PlainString(probe:GetAtlas())
    if not name then
        local file = probe:GetTexture()
        if type(file) == "number" then
            local ref = refs[file]
            if ref then return ref[1], ref[2] end
            return nil
        end
        name = PlainString(file)
    end
    if not name then return nil end
    local base, unable = CursorName(name)
    local kind = CURSOR_KINDS[base]
    if kind then return kind, unable end
end

-- Corpses looted since they died: CanLootUnit still says yes for a moment
-- after the loot window closes. Filled from the loot window's sources.
local looted, lootSources, lootedCount = {}, nil, 0

local function HasLoot(unit)
    local guid = UnitGUID(unit)
    if not guid or IsSecret(guid) or looted[guid] or not CanLootUnit then return false end
    local hasLoot, canLoot = CanLootUnit(guid)
    if IsSecret(hasLoot) or IsSecret(canLoot) then return false end
    return hasLoot == true and canLoot ~= false
end

local function NoteLootSources()
    -- in no client's API docs: a client without it marks nothing looted
    if not GetLootSourceInfo then return end
    lootSources = {}
    for i = 1, GetNumLootItems() do
        local sources = { GetLootSourceInfo(i) }
        for j = 1, #sources, 2 do
            local guid = sources[j]
            if type(guid) == "string" and not IsSecret(guid) then lootSources[guid] = true end
        end
    end
end

local function MarkLooted()
    if not lootSources then return end
    if lootedCount > 200 then
        wipe(looted)
        lootedCount = 0
    end
    for guid in pairs(lootSources) do
        if not looted[guid] then
            looted[guid] = true
            lootedCount = lootedCount + 1
        end
    end
    lootSources = nil
end

-- A dead mob's kind and whether it shows grey, nil for anything else.
local function CorpseKind(unit)
    local dead, player = UnitIsDead(unit), UnitIsPlayer(unit)
    if IsSecret(dead) or IsSecret(player) or not dead or player then return nil end
    if KindOn("loot") and HasLoot(unit) then return "loot", false end
    if KindOn("skin") and KnowsProfession("skin") then
        local kind, unable = Kind(unit)
        if kind == "skin" then
            local near = unable and UnitIsInInteractRange and UnitIsInInteractRange(unit)
            return "skin", near == true
        end
    end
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

-- How far the game's icon hangs below its usual spot over the nameplate's top:
-- Nameplates makes the shared frame taller for its friendly health bars and
-- leaves what Blizzard draws where it was.
local function TopGrowth()
    local np = EllesmereUI._ModuleNS.EllesmereUINameplates
    return np and np._npFrameShift and -2 * np._npFrameShift or 0
end

-- Spreads the stars over the object of that kind for the camera's distance
-- now (read when the target changes: no event tells a zoom).
local laidOut
local function Layout(plate, kind)
    local z = tonumber(GetCameraZoom()) or FAR
    local k = (FAR + NEAR) / (math.max(z, 0) + NEAR)
    k = math.floor(math.min(math.max(k, 0.8), 4) * 10 + 0.5) / 10
    local grown = TopGrowth()
    local key = kind .. k .. "|" .. grown
    if key == laidOut and host:GetParent() == plate then return end
    laidOut = key
    local shape = SHAPES[kind]
    local spread = shape[2] * k
    host:SetParent(plate)
    host:ClearAllPoints()
    host:SetPoint("CENTER", plate, "TOP", 0, ICON_Y - grown - (GAP + shape[1] * k))
    -- The stars grow with the camera as much as their spread: the object
    -- looks the same from near and far.
    for i, p in ipairs(STARS) do
        local star = paint[i]
        star:SetSize(p[3] * k * STAR_SIZE, p[3] * k * STAR_SIZE)
        star:SetPoint("CENTER", host, "CENTER", p[1] * spread, p[2] * spread)
    end
end

-- A herb, an ore vein or a corpse of a kind on: its icon and the marker;
-- anything else: neither; no target keeps the icon of the last.
local function Refresh()
    local want, kind, grey = iconWanted, nil, false
    -- UnitExists is false for a game object (WoW Forever 1.60.1).
    local object = UnitIsGameObject(UNIT)
    if IsSecret(object) then object = nil end
    if object then
        if SoftOn() then kind = Kind(UNIT) end
        if kind == "skin" or (kind and not (KindOn(kind) and KnowsProfession(kind))) then kind = nil end
        want = kind ~= nil
    else
        local unit = UnitExists(UNIT)
        if not IsSecret(unit) and unit then
            if SoftOn() then kind, grey = CorpseKind(UNIT) end
            want = kind ~= nil
        end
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
    -- On the nameplate, not the game's icon frame: that one goes with the
    -- UnitFrame when it is hidden.
    Layout(plate, kind)
    if plateShown ~= plate then
        plateShown = plate
        host:Show()
    end
    local look = grey and "grey" or kind
    if kindShown ~= look then
        kindShown = look
        local r, g, b
        if grey then
            r, g, b = GREY[1], GREY[2], GREY[3]
        else
            r, g, b = KindColor(kind)
        end
        -- The color a third of the way to white: bright, still the kind's.
        for i = 1, #paint do
            paint[i]:SetVertexColor((2 * r + 1) / 3, (2 * g + 1) / 3, (2 * b + 1) / 3)
        end
    end
end

-- A CVar write of this module's: the CVAR_UPDATE it fires runs inside the
-- call, so the flag tells it from the player's own change. Fishing's session
-- holds write through it too: they share the owner and SoftTargetInteract.
local function Write(fn, ...)
    writing = true
    local ok, res = pcall(fn, ...)
    writing = nil
    if not ok then
        geterrorhandler()(res)
        return false
    end
    return res
end
module.OwnCVarWrite = Write

-- The player changed this CVar while we held it, or before we could: it is
-- theirs, and stays so until the box is toggled again. The hold ends with no
-- write, and its saved value is forgotten.
local function Yield(name)
    local db = EllesmereUIDB
    heldAt[name] = nil
    EllesmereUI.DropHold(name, OWNER)
    local was = db.lootSparklesSoftWas
    if was then
        was[name] = nil
        if next(was) == nil then db.lootSparklesSoftWas = nil end
    end
    local off = db.lootSparklesSoftOff
    if not off then
        off = {}
        db.lootSparklesSoftOff = off
    end
    off[name] = true
end

-- True while the game's Interact key option, switched off under Sparkles, keeps the
-- soft kinds from showing (the options page warns on it).
local INTERACT = SOFT_CVARS[1][1]
local function InteractOff()
    local off = EllesmereUIDB and EllesmereUIDB.lootSparklesSoftOff
    return (off and off[INTERACT] and SoftOn()
        and (tonumber(C_CVar.GetCVar(INTERACT)) or 3) < 2) == true  -- 2, 3: on for mouse and keyboard
end

local function InteractOffText()
    return EllesmereUI.Lf("Sparkles requires %s to be on (Options > Controls).", ENABLE_INTERACT_TEXT)
end

-- In chat when the option goes off, never at login: off since an earlier session is
-- the player's choice, and the options page still warns on it.
local told
local function TellInteractOff()
    if not InteractOff() then
        told = nil
    elseif not told then
        if InCombatLockdown() then  -- Print drops lines in some fights
            EllesmereUI.CombatQueue.Defer("LootSparklesTell", TellInteractOff)
            return
        end
        told = true
        EllesmereUI.PrintError(InteractOffText())
    end
end

-- One frame after the change: the Gamepad interface style reads right only
-- then, and its own writes (Blizzard_Gamepad's temporary values) are not the
-- player's. A held CVar still at the value held was not changed.
local function Verdict()
    local names = changed
    changed = nil
    if not (names and EllesmereUIDB and SoftOn()) then return end
    for name in pairs(names) do
        local held = heldAt[name]
        if held == nil or C_CVar.GetCVar(name) ~= held then Yield(name) end
    end
    HoldSoft()
    if names[INTERACT] then
        TellInteractOff()
        EllesmereUI:RefreshPage()  -- the options page's warning
    end
end

-- Holds the soft interact CVars wanted now, and puts back the others it
-- changed. Neither a CVar the player changed nor one whose change awaits its
-- verdict is touched. Our own writes' CVAR_UPDATE is ignored (writing).
function HoldSoft()
    local db = EllesmereUIDB
    local on = SoftOn()
    if not on and not db.lootSparklesSoftWas then return end
    -- Under the Gamepad interface style the game has its own temporary values
    -- on these CVars: nothing is held or put back until the style ends
    -- (ApplySoft keeps watching it while a value waits).
    if EllesmereUI.PadGamepadUI() then return end
    if InCombatLockdown() then
        EllesmereUI.CombatQueue.Defer("LootSparklesSoft", HoldSoft)
        return
    end
    -- A Fishing session holding one of these CVars (another value: the
    -- bobber's reach) owns it until the session ends; its release asks again
    -- (module.SoftHoldsAgain).
    local fishing = db.fishing
    local session = fishing and fishing.held and fishing.held.reel
    for i = 1, #SOFT_CVARS do
        local entry = SOFT_CVARS[i]
        local name, want = entry[1], entry[2]
        local off = db.lootSparklesSoftOff
        if not ((off and off[name]) or (changed and changed[name]) or (session and session[name] ~= nil)) then
            local cur = C_CVar.GetCVar(name)
            local was = db.lootSparklesSoftWas
            if entry.reach and not ReachOn() then
                want = nil
            elseif entry.target and not iconWanted then
                want = was and was[SOFT_CVARS[1][1]] ~= nil and "0" or nil
            end
            if on and want then
                -- a client without the CVar: nothing to write
                if cur and cur ~= want and Write(EllesmereUI.HoldCVar, name, want, OWNER) then
                    was = db.lootSparklesSoftWas
                    if not was then
                        was = {}
                        db.lootSparklesSoftWas = was
                    end
                    if was[name] == nil then was[name] = cur end
                end
                was = db.lootSparklesSoftWas
                heldAt[name] = was and was[name] ~= nil and want or nil
            elseif was and was[name] ~= nil then
                local before = was[name]
                heldAt[name] = nil
                was[name] = nil
                if next(was) == nil then db.lootSparklesSoftWas = nil end
                if cur ~= before then
                    Write(EllesmereUI.ReleaseCVar, name, before, OWNER)
                else
                    EllesmereUI.DropHold(name, OWNER)
                end
            end
        end
    end
end

-- Longer Interact Reach: object nameplates out to the soft target's reach
-- while you move out of combat; standing still or fighting, your own distance
-- is back.
local PLATE_CVAR, PLATE_FAR = "nameplateGameObjectMaxDistance", 60
local PLATE_NAME = PLATE_CVAR:lower()  -- as CVAR_UPDATE may name it

local function PlateReach()
    local db = EllesmereUIDB
    if not db then return end
    local cur = C_CVar.GetCVar(PLATE_CVAR)
    -- InCombatLockdown is still false during PLAYER_REGEN_DISABLED
    local fighting = InCombatLockdown() or UnitAffectingCombat("player")
    if SoftOn() and ReachOn() and IsPlayerMoving() and not fighting then
        if cur and (tonumber(cur) or 0) < PLATE_FAR then
            if db.lootSparklesPlateWas == nil then db.lootSparklesPlateWas = cur end
            Write(EllesmereUI.HoldCVar, PLATE_CVAR, tostring(PLATE_FAR), OWNER)
        end
        return
    end
    local was = db.lootSparklesPlateWas
    if was == nil then return end
    if InCombatLockdown() then
        EllesmereUI.CombatQueue.Defer("LootSparklesPlate", PlateReach)
        return
    end
    db.lootSparklesPlateWas = nil
    if cur ~= was then
        Write(EllesmereUI.ReleaseCVar, PLATE_CVAR, was, OWNER)
    else
        EllesmereUI.DropHold(PLATE_CVAR, OWNER)
    end
end

softEv:SetScript("OnEvent", function(_, event, arg)
    if IS_REACH_EVENT[event] then
        PlateReach()
    elseif event == "LOOT_OPENED" then
        NoteLootSources()
    elseif event == "LOOT_CLOSED" then
        MarkLooted()
        Refresh()
    elseif event == "CVAR_UPDATE" then
        local low = type(arg) == "string" and arg:lower()
        if low == PLATE_NAME then
            -- Your own change while raised is yours: the hold ends with no
            -- write, and the next time you start moving raises from it.
            local db = EllesmereUIDB
            if not writing and db and db.lootSparklesPlateWas ~= nil
                and C_CVar.GetCVar(PLATE_CVAR) ~= tostring(PLATE_FAR) then
                db.lootSparklesPlateWas = nil
                EllesmereUI.DropHold(PLATE_CVAR, OWNER)
            end
            return
        end
        local name = low and SOFT_NAME[low]
        if name and not writing then
            if not changed then
                changed = {}
                C_Timer.After(0, Verdict)
            end
            changed[name] = true
        end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        -- The nameplate is still its unit's during this event.
        if plateShown and C_NamePlate.GetNamePlateForUnit(arg) == plateShown then Stop() end
    elseif event ~= "NAME_PLATE_UNIT_ADDED" or C_NamePlate.GetNamePlateForUnit(UNIT) ~= plateShown then
        -- A nameplate added: only when it is the target's and not the one shown.
        Refresh()
    end
end)

local function Listen(list, on)
    for i = 1, #list do
        if on then softEv:RegisterEvent(list[i]) else softEv:UnregisterEvent(list[i]) end
    end
end

local profEv = CreateFrame("Frame")
local profWatched  -- SKILL_LINES_CHANGED registered
local applied      -- ApplySoft has run: a Fishing session's release may ask for the holds again
local ApplySoft

-- Herbalism, Mining or Skinning learned or dropped: the holds follow. The
-- event also comes on every skill-up, so only a change of the three acts.
profEv:SetScript("OnEvent", function()
    local bits = ReadKnown()
    if bits ~= knownBits then
        knownBits = bits
        ApplySoft()
    end
end)

ApplySoft = function()
    local db = EllesmereUIDB
    if not db then return end
    applied = true
    local profKinds = F.Enabled() and (KindOn("herbs") or KindOn("ore") or KindOn("skin")) or false
    if profKinds ~= (profWatched == true) then
        profWatched = profKinds
        if profKinds then
            knownBits = nil
            profEv:RegisterEvent("SKILL_LINES_CHANGED")
        else
            profEv:UnregisterEvent("SKILL_LINES_CHANGED")
        end
    end
    if SoftOn() then
        Listen(SOFT_EVENTS, true)
        Listen(LOOT_EVENTS, KindOn("loot"))
        Listen(REACH_EVENTS, ReachOn())
        Refresh()
    else
        softEv:UnregisterAllEvents()
        changed = nil
        Stop()
    end
    PlateReach()
    -- Toggled off: what the player changed is no longer kept apart.
    local off = db.lootSparklesSoftOff
    if not SoftAsked() then
        db.lootSparklesSoftOff = nil
    elseif off and not ReachOn() then
        for i = 1, #SOFT_CVARS do
            if SOFT_CVARS[i].reach then off[SOFT_CVARS[i][1]] = nil end
        end
        if next(off) == nil then db.lootSparklesSoftOff = nil end
    end
    HoldSoft()
    -- The interface style changes: stand down, or start again. Also watched
    -- with the box off while a held value waits for the style to end.
    if SoftWanted() or db.lootSparklesSoftWas then
        EllesmereUI.WatchPad("lootSparklesSoft", ApplySoft)
    else
        EllesmereUI.UnwatchPad("lootSparklesSoft")
    end
end

-- A Fishing session's release: the soft interact CVars it held are this
-- file's to hold or put back again.
module.SoftHoldsAgain = function()
    if applied then HoldSoft() end
end

-------------------------------------------------------------------------------
local function Apply()
    ApplyQuest()
    ApplySoft()
    if not InteractOff() then told = nil end  -- held on again: the next switch-off is told
end

-- Uninstall EUI: the recorder puts the CVars back; the kept values go too.
EllesmereUI.OnUninstall(function()
    if EllesmereUIDB then
        EllesmereUIDB.lootSparklesWas = nil
        EllesmereUIDB.lootSparklesSoftWas = nil
        EllesmereUIDB.lootSparklesSoftOff = nil
        EllesmereUIDB.lootSparklesPlateWas = nil
    end
end)

-- The quest sparkle CVar is ours to put back: the game drops it only on restart.
local function QuestHeld()
    local was = EllesmereUIDB and EllesmereUIDB.lootSparklesWas
    return type(was) == "string" and was ~= "1"
end

-- A color picked in the cog: the shown marker takes it at once.
local function Recolor()
    kindShown = nil
    if plateShown then Refresh() end
end

-- kindsV: settings written since Herbs and Ore default on.
local function Cfg()
    local c = F.Cfg()
    c.kindsV = 1
    return c
end

-- Settings from before then: the Gathering Resources box was off unless set.
local function Migrate()
    local db = EllesmereUIDB and EllesmereUIDB.lootSparkles
    if not db or db.kindsV then return end
    if db.gather == nil and db.herbs == nil and db.ore == nil then db.gather = false end
    db.kindsV = 1
end

EllesmereUI._LootSparkles = {
    Get = F.Get,
    Cfg = Cfg,
    Apply = Apply,
    KindOn = KindOn,
    KindColor = KindColor,
    Recolor = Recolor,
    QuestHeld = QuestHeld,
    InteractOff = InteractOff,
    InteractOffText = InteractOffText,
}

F.Start(function()
    Migrate()
    Apply()
    told = InteractOff()
end)
