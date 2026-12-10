if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
-------------------------------------------------------------------------------
--  EllesmereUIForeverEssentials_LootSparkles.lua  (WoW Forever only)
--  Sparkles, on what its cog picks:
--    Quest Items: the game's own loot sparkles (a CVar graphics presets
--      reset, so it is set again after each).
--    Gathering Resources, Chests, Other Interactable Objects: the game's own
--      sparkles on its soft interact target (the object the Interact key
--      would use, one at a time), with its icon above while that object is
--      of a picked kind, told by the cursor the game would show for it: the
--      herbalism and mining cursors (GatherHerbs, Mine), a plain "use" cursor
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
-- The others (target = true) put an icon on any target: held while the target
-- is an object of a picked kind; on any other target, held at "0" when soft
-- interact is on only because of us, else not held.
local SOFT_CVARS = {
    { "SoftTargetInteract", "3" },
    { "SoftTargetIconGameObject", "1", target = true },
    { "SoftTargetIconInteract", "1", target = true },
}
local SOFT_WATCHED = {}  -- CVAR_UPDATE names, lower case
for i = 1, #SOFT_CVARS do SOFT_WATCHED[SOFT_CVARS[i][1]:lower()] = true end
local SOFT_EVENTS = { "PLAYER_SOFT_INTERACT_CHANGED", "CVAR_UPDATE" }

-- The game's cursor name (the atlas cursor_<name>_<size>, lower case) = what
-- the object is; an object under any other cursor is "objects".
local CURSOR_KINDS = {
    gatherherbs = "gather", mine = "gather",
    interact = "chests", questinteract = "chests", openhand = "chests", openhandglow = "chests",
    pickup = "chests", lootall = "chests", lock = "chests", picklock = "chests",
}

local IsSecret, PlainString = EllesmereUI.IsSecret, EllesmereUI.PlainString

local softEv = CreateFrame("Frame")
local probe, refs      -- the texture the game's cursor is read from; cursor file = what the object is
local iconWanted       -- the target last seen was an object of a picked kind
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

-- The setting of what the unit is, nil when the game shows no cursor for it.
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

-- An object of a picked kind: its icon; another object or a character: none;
-- no target keeps the last.
local function Refresh()
    local want = iconWanted
    -- UnitExists is false for a game object (WoW Forever 1.60.1).
    local object = UnitIsGameObject(UNIT)
    if IsSecret(object) then object = nil end
    if object then
        local kind = Kind(UNIT)
        want = kind ~= nil and F.Get(kind) and true or false
    else
        local unit = UnitExists(UNIT)
        if not IsSecret(unit) and unit then want = false end
    end
    if want ~= iconWanted then
        iconWanted = want
        HoldSoft()
    end
end

-- Puts back a value kept for a CVar no longer held.
local function PutBack(name, before)
    if C_CVar.GetCVar(name) ~= before then
        EllesmereUI.ReleaseCVar(name, before, OWNER)
    else
        EllesmereUI.DropHold(name, OWNER)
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
            PutBack(name, before)
        end
    end
    -- A CVar an earlier version held (the soft interact nameplate): put back.
    local was = db.lootSparklesSoftWas
    if not was then return end
    local stale = {}
    for name in pairs(was) do
        if not SOFT_WATCHED[name:lower()] then stale[#stale + 1] = name end
    end
    for i = 1, #stale do
        local before = was[stale[i]]
        was[stale[i]] = nil
        PutBack(stale[i], before)
    end
    if next(was) == nil then db.lootSparklesSoftWas = nil end
end

softEv:SetScript("OnEvent", function(_, event, arg)
    if event == "CVAR_UPDATE" then
        if type(arg) == "string" and SOFT_WATCHED[arg:lower()] then HoldSoft() end
    else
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
