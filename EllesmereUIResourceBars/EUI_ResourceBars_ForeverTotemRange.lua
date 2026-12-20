if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_ResourceBars_ForeverTotemRange.lua
--
--  WOW FOREVER ONLY, Shamans: Red When Out of Range on the Active Totem Bar
--  (totemBar.rangeTint, unset = on). A totem whose buff the player has lost
--  tints its icon red; one whose buff is on the player shows as usual.
--
--  The game gives no totem position, so the buff is the only signal. Only the
--  totems in FAMILIES (those that buff the player) are watched; another
--  Shaman's same totem counts as in range. Which totem stands in a slot comes
--  from GetTotemInfo while that reads plain and from the player's own cast
--  while it is secret; a slot that cannot be told stays untinted.
--
--  Out of combat the buff is read (C_UnitAuras.GetPlayerAuraBySpellID), and a
--  totem turns red only once its buff has been seen since it went down (its
--  first pulse lands a moment after the cast). In combat the game hides the
--  buffs from addon code (every rank reads secret:
--  C_Secrets.ShouldSpellAuraBeSecret), but Blizzard's own aura display still
--  matches a helpful buff on the player by spell ID. So each watched family
--  gets a one-buff aura container (built once, on first need), whose button
--  the engine shows only while the buff is on the player and which holds a
--  plain copy of the totem's icon. While a family cannot be read, its
--  container sits over Blizzard's icon, which is painted red, under the
--  cooldown swipe and timer: in range the copy covers the red, out of range
--  the red shows. No addon code reads anything there: the engine draws it.
--
--  The Active Totem Bar (EUI_ResourceBars_Totem.lua) hands over its shown
--  buttons through ns.TR_Paint after every layout and its settings through
--  ns.TR_Sync on every apply; its RestoreTotemButtons puts the icon color back
--  when it hands TotemFrame back. Nothing runs while the setting or the bar is
--  off: the events are registered only while both are on, UNIT_AURA only while
--  a watched totem stands, and a container not in use is parked (hidden: it
--  watches nothing).
-------------------------------------------------------------------------------
local _, ns = ...
local EllesmereUI = _G.EllesmereUI
if not (EllesmereUI and EllesmereUI.IS_FOREVER == true) then return end
local _, playerClass = UnitClass("player")
if playerClass ~= "SHAMAN" then return end

local GetTime, GetTotemInfo = GetTime, GetTotemInfo
local GetPlayerAuraBySpellID = C_UnitAuras.GetPlayerAuraBySpellID
local ShouldSpellAuraBeSecret = C_Secrets and C_Secrets.ShouldSpellAuraBeSecret
local issecretvalue = issecretvalue

-- Totem slots: Blizzard's FIRE / EARTH / WATER / AIR_TOTEM_SLOT.
local FIRE, EARTH, WATER, AIR = 1, 2, 3, 4

-- The totems that buff the player: every rank of the totem spell and every
-- rank of the aura it puts on the party (WoW Forever 1.60 spell data).
local FAMILIES = {
    { slot = EARTH, totems = { 8075, 8160, 8161, 10442, 25361 },        buffs = { 8076, 8162, 8163, 10441, 25362 } },        -- Strength of Earth
    { slot = EARTH, totems = { 8071, 8154, 8155, 10406, 10407, 10408 }, buffs = { 8072, 8156, 8157, 10403, 10404, 10405 } }, -- Stoneskin
    { slot = FIRE,  totems = { 8181, 10478, 10479 },                    buffs = { 8182, 10476, 10477 } },                    -- Frost Resistance
    { slot = FIRE,  totems = { 8227, 8249, 10526, 16387 },              buffs = { 8230, 8250, 10521, 15036 } },              -- Flametongue
    { slot = WATER, totems = { 8184, 10537, 10538 },                    buffs = { 8185, 10534, 10535 } },                    -- Fire Resistance
    { slot = WATER, totems = { 5394, 6375, 6377, 10462, 10463 },        buffs = { 5672, 6371, 6372, 10460, 10461 } },        -- Healing Stream
    { slot = WATER, totems = { 5675, 10495, 10496, 10497 },             buffs = { 5677, 10491, 10493, 10494 } },             -- Mana Spring
    { slot = AIR,   totems = { 8512, 10613, 10614 },                    buffs = { 8515, 10609, 10612 } },                    -- Windfury
    { slot = AIR,   totems = { 8835, 10627, 25359 },                    buffs = { 8836, 10626, 25360 } },                    -- Grace of Air
    { slot = AIR,   totems = { 8177 },                                  buffs = { 8178 } },                                  -- Grounding
    { slot = AIR,   totems = { 10595, 10600, 10601 },                   buffs = { 10596, 10598, 10599 } },                   -- Nature Resistance
    { slot = AIR,   totems = { 15107, 15111, 15112 },                   buffs = { 15108, 15109, 15110 } },                   -- Windwall
}
local FAMILY_OF = {}   -- totem spell ID -> its family
for _, f in ipairs(FAMILIES) do
    for _, id in ipairs(f.totems) do FAMILY_OF[id] = f end
end

-- The action button's out-of-range red.
local RED_R, RED_G, RED_B = 0.8, 0.1, 0.1
-- A totem's update can land a moment after its cast.
local CAST_WINDOW = 0.5
-- The bar's icon crop (EUI_ResourceBars_Totem.lua's zoom): the copy matches it.
local ZOOM = 0.055
local STYLE = "rb:totemrange"
-- Blizzard's cooldown rises at most this far over its icon: the bar's border
-- overlay sits at the button's level + 8 (EUI_ResourceBars_Totem.lua).
local LIFT_MAX = 7

local slotFamily = {}  -- slot -> the watched family standing in it
local seen = {}        -- slot -> its buff has been on the player since the totem went down
local castAt = {}      -- slot -> GetTime() of the player's last cast of a watched totem for it
local layers = {}      -- family -> { proxy, container, built, queued, btn, depth, peak }: the combat display
local lifted = {}      -- Blizzard cooldown -> its own level over its icon, while a layer sits under it
local followed = {}    -- lifted cooldown -> true when it followed its icon's level (its template's useParentLevel)
local buttons          -- the Active Totem Bar's shown buttons (its layout's own list)
local on = false       -- events registered: the bar is on for Shamans and so is the setting
local auraArmed = false
local pending = false
local ev
local RequestPaint     -- below

-- Whether every rank of the family's buff reads non-secret right now. A
-- lookup finds only a non-secret aura, so while one is secret an empty answer
-- means nothing. Asked again each frame, and cleared at combat's edges.
local function Readable(f)
    local now = GetTime()
    if f.readAt == now then return f.readable end
    f.readAt = now
    local ok = true
    if ShouldSpellAuraBeSecret then
        local ids = f.buffs
        for i = 1, #ids do
            local good, secret = pcall(ShouldSpellAuraBeSecret, ids[i])
            if not good or issecretvalue(secret) or secret ~= false then
                ok = false
                break
            end
        end
    end
    f.readable = ok
    return ok
end

-- True while one of the family's auras is on the player, false while none is,
-- nil while the answer cannot be read. The rank found last is asked first.
local function BuffUp(f)
    if not Readable(f) then return nil end
    local ids, last = f.buffs, f.hit
    if last then
        local a = GetPlayerAuraBySpellID(ids[last])
        if issecretvalue(a) then return nil end
        if a then return true end
    end
    for i = 1, #ids do
        if i ~= last then
            local a = GetPlayerAuraBySpellID(ids[i])
            if issecretvalue(a) then return nil end
            if a then
                f.hit = i
                return true
            end
        end
    end
    return false
end

-------------------------------------------------------------------------------
--  The combat display: one aura container per family, built through the
--  AuraKit worker (combat-legal), its slot drawn by the engine alone. Everything
--  in the slot is set in its creation window (afterwards addon code may not
--  touch it); it is moved only through our proxy frame.
-------------------------------------------------------------------------------
local function BuildLayer(f, L)
    local AK = EllesmereUI.AuraKit
    if L.built or not (AK and AK.CreateContainerShell) then return end
    AK.styles[STYLE] = AK.styles[STYLE] or { width = 1, height = 1, noRegions = true, noTooltips = true }
    local proxy = CreateFrame("Frame", nil, UIParent)
    proxy:Hide()
    L.proxy = proxy
    local include = {}
    for i = 1, #f.buffs do include[f.buffs[i]] = true end
    local icon = C_Spell.GetSpellTexture(f.totems[1])
    local container = AK.CreateContainerShell(proxy, { point = { "CENTER" } })
    AK.AddSlotToContainer(container, {
        key = "totem",
        filter = { "HELPFUL" },
        -- A helpful buff on the player matches by spell ID whatever its secrecy.
        candidateFilters = { includeSpellIDs = include },
        style = STYLE,
        extraInit = function(button)
            -- An error here would abort the engine's whole frame batch.
            local ok, err = pcall(function()
                -- How far over the container the engine puts the button: read
                -- now, as nothing of the button can be read later in combat.
                local depth = button:GetFrameLevel() - container:GetFrameLevel()
                if depth < 1 then depth = 1 elseif depth > LIFT_MAX - 3 then depth = LIFT_MAX - 3 end
                L.depth = depth
                button:SetAllPoints(proxy)
                if button.SetMouseMotionEnabled then button:SetMouseMotionEnabled(false) end
                local tex = button:CreateTexture(nil, "ARTWORK")
                tex:SetAllPoints(button)
                tex:SetTexture(icon)
                tex:SetTexCoord(ZOOM, 1 - ZOOM, ZOOM, 1 - ZOOM)
            end)
            if not ok and geterrorhandler then geterrorhandler()(err) end
        end,
    })
    AK.FinishContainer(container, "player")
    L.container = container
    L.built = true
end

-- Builds the family's display on the worker the first time a totem of it stands.
local function EnsureLayer(f)
    local L = layers[f]
    if not L then
        L = {}
        layers[f] = L
    end
    if L.built or L.queued then return end
    local AK = EllesmereUI.AuraKit
    if not (AK and AK.QueueBuildJob) then return end
    L.queued = true
    AK.QueueBuildJob(function()
        L.queued = nil
        if not on then return end
        BuildLayer(f, L)
        RequestPaint()
    end, "rb:totemrange")
end

-- Gives a lifted cooldown its own level over its icon back (or lets it
-- follow its icon again, as its template has it).
local function DropCooldown(icon)
    local cd = icon and icon.Cooldown
    local off = cd and lifted[cd]
    if off then
        lifted[cd] = nil
        if followed[cd] then
            followed[cd] = nil
            cd:SetUsingParentLevel(true)
        else
            cd:SetFrameLevel(icon:GetFrameLevel() + off)
        end
    end
end

-- Blizzard's cooldown, its swipe and timer, over the engine's button and
-- under the bar's border; checked on every paint (the bar's own layout can
-- move it). The container is never lowered (a frame's children need not
-- follow it down), so the button sits at most depth over the highest level
-- the container has had. A cooldown that follows its icon's level ignores
-- its own until that is switched off.
local function SeatLayer(L, icon)
    local li = icon:GetFrameLevel()
    local cl = L.container:GetFrameLevel()
    if not L.peak or cl > L.peak then L.peak = cl end
    local cd = icon.Cooldown
    if not cd then return end
    if lifted[cd] == nil then
        lifted[cd] = cd:GetFrameLevel() - li
        followed[cd] = cd.IsUsingParentLevel and cd:IsUsingParentLevel() or nil
    end
    if followed[cd] and cd:IsUsingParentLevel() then cd:SetUsingParentLevel(false) end
    local want = L.peak + (L.depth or 1) + 1
    if want < li + 2 then want = li + 2 end
    if want > li + LIFT_MAX then want = li + LIFT_MAX end
    if cd:GetFrameLevel() ~= want then cd:SetFrameLevel(want) end
end

-- The family's display over this button's icon, under its cooldown. False
-- while the display is not built yet.
local function ShowLayer(f, btn)
    local L = layers[f]
    if not (L and L.built) then return false end
    local icon = btn.Icon
    if L.btn ~= btn or not L.proxy:IsShown() then
        local old = L.btn
        if old and old ~= btn then DropCooldown(old.Icon) end
        L.btn = btn
        local proxy = L.proxy
        proxy:SetParent(icon)
        proxy:SetFrameStrata(icon:GetFrameStrata())
        proxy:ClearAllPoints()
        proxy:SetAllPoints(icon)
        SeatLayer(L, icon)
        proxy:Show()
        -- Hidden, the container watched nothing: it reads the buffs again.
        L.container:UpdateAllAuras()
    else
        SeatLayer(L, icon)
    end
    return true
end

-- Parks the family's display (hidden: it watches nothing) and gives its
-- button's cooldown its own level back.
local function ParkLayer(L)
    if not (L.proxy and L.proxy:IsShown()) then return end
    L.proxy:Hide()
    L.proxy:SetParent(UIParent)
    local btn = L.btn
    L.btn = nil
    if btn then DropCooldown(btn.Icon) end
end

-- Every shown button: out of combat red for a watched totem whose buff was
-- seen and is gone; in combat, while the buff cannot be read, red under the
-- family's display (which covers it while the buff is on). Else the icon's
-- own color.
local used = {}
local function Paint()
    pending = false
    local list = buttons
    if not (on and list) then return end
    wipe(used)
    for i = 1, #list do
        local btn = list[i]
        local tex = btn.Icon and btn.Icon.Texture
        if tex then
            local red = false
            local slot = btn.slot
            local f = type(slot) == "number" and not issecretvalue(slot) and slotFamily[slot]
            if f then
                local up = BuffUp(f)
                if up then
                    seen[slot] = true
                elseif up == false then
                    red = seen[slot] == true
                elseif not used[f] and ShowLayer(f, btn) then
                    used[f] = true
                    red = true
                end
            end
            if red then
                tex:SetVertexColor(RED_R, RED_G, RED_B)
            else
                tex:SetVertexColor(1, 1, 1)
            end
        end
    end
    for f, L in pairs(layers) do
        if not used[f] then ParkLayer(L) end
    end
end

-- One paint a frame for a burst of aura or totem events.
RequestPaint = function()
    if pending then return end
    pending = true
    C_Timer.After(0, Paint)
end

-- The watched family in slot, read from the slot's own totem: false for an
-- empty slot or an unwatched totem, nil while the slot reads secret. A slot
-- can read as had with nothing standing: a plain duration of 0 is empty, as
-- Blizzard's totem button treats it.
local function ReadSlot(slot)
    local have, _, _, dur, _, _, sid = GetTotemInfo(slot)
    if issecretvalue(have) or issecretvalue(sid) then return nil end
    if not have then return false end
    if not issecretvalue(dur) and type(dur) == "number" and dur <= 0 then return false end
    return FAMILY_OF[sid] or false
end

local function SetSlot(slot, f)
    f = f or nil
    if f ~= slotFamily[slot] then seen[slot] = nil end
    slotFamily[slot] = f
    if f then EnsureLayer(f) end
end

-- A totem update for slot. While the slot reads secret, the family the
-- player's cast just put there stands; anything else (expired, destroyed,
-- replaced by an unwatched totem) cannot be told and clears it.
local function UpdateSlot(slot)
    local f = ReadSlot(slot)
    if f == nil then
        if GetTime() - (castAt[slot] or 0) <= CAST_WINDOW then return end
        f = false
    end
    SetSlot(slot, f)
end

-- Every slot re-read where it reads plain (a loading screen, combat's end).
local function Reseed()
    for slot = 1, 4 do
        local f = ReadSlot(slot)
        if f ~= nil then SetSlot(slot, f) end
    end
end

-- UNIT_AURA only while a watched totem stands.
local function Arm()
    local want = on and next(slotFamily) ~= nil
    if want == auraArmed then return end
    auraArmed = want
    if want then
        ev:RegisterUnitEvent("UNIT_AURA", "player")
    else
        ev:UnregisterEvent("UNIT_AURA")
    end
end

local function OnEvent(_, event, arg1, _, spellID)
    if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
        -- The readability answers never cross a combat edge.
        for i = 1, #FAMILIES do FAMILIES[i].readAt = nil end
    end
    if event == "UNIT_AURA" or event == "PLAYER_REGEN_DISABLED" then
        -- Combat's start can hide the buffs: repaint without waiting for an aura.
        RequestPaint()
        return
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if type(spellID) ~= "number" or issecretvalue(spellID) then return end
        local f = FAMILY_OF[spellID]
        if not f then return end
        local slot = f.slot
        slotFamily[slot] = f
        seen[slot] = nil
        castAt[slot] = GetTime()
        EnsureLayer(f)
    elseif event == "PLAYER_TOTEM_UPDATE" then
        if type(arg1) ~= "number" or issecretvalue(arg1) or arg1 < 1 or arg1 > 4 then return end
        UpdateSlot(arg1)
    else
        -- PLAYER_ENTERING_WORLD, PLAYER_REGEN_ENABLED
        Reseed()
    end
    Arm()
    RequestPaint()
end

-- Back to the icons' own color on every Blizzard totem button, shown or not
-- (a pooled button keeps its color while released).
local function WhiteAll()
    local frame = _G.TotemFrame
    if not frame then return end
    for _, child in ipairs({ frame:GetChildren() }) do
        local tex = child.Icon and child.Icon.Texture
        if tex then tex:SetVertexColor(1, 1, 1) end
    end
end

-- From BuildTotemBar on every apply: active = the bar is on for this class.
function ns.TR_Sync(tb, active)
    local want = (active and tb and tb.rangeTint ~= false) and true or false
    if want == on then return end
    on = want
    if want then
        if not ev then
            ev = CreateFrame("Frame")
            ev:SetScript("OnEvent", OnEvent)
        end
        ev:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        ev:RegisterEvent("PLAYER_TOTEM_UPDATE")
        ev:RegisterEvent("PLAYER_ENTERING_WORLD")
        ev:RegisterEvent("PLAYER_REGEN_DISABLED")
        ev:RegisterEvent("PLAYER_REGEN_ENABLED")
        Reseed()
        Arm()
        Paint()
    else
        if ev then ev:UnregisterAllEvents() end
        auraArmed = false
        pending = false
        wipe(slotFamily)
        wipe(seen)
        wipe(castAt)
        for _, L in pairs(layers) do ParkLayer(L) end
        WhiteAll()
    end
end

-- From LayoutTotemBar after every layout: list is its shown buttons (one
-- table it refills), whose slots Blizzard may just have dealt anew.
function ns.TR_Paint(list)
    buttons = list
    if on then Paint() end
end
