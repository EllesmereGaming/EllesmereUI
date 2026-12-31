if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_CDM_ForeverBandage.lua -- WoW FOREVER ONLY: the cooldown of a bandage
--  icon.
--
--  A bandage has no cooldown the game reports. What holds the next one back is
--  the Recently Bandaged debuff on the player, 60 s from the start of the last
--  bandage, whoever applied it. ns.CdmItemWait hands that wait out as the
--  item's start and duration, to the item icon drain
--  (EUI_CDM_HookPresetCooldowns.lua) and to the cooldown state effects
--  (EllesmereUICdmFakeActive.lua).
--
--  While the game hides auras (combat in an instance) the debuff cannot be
--  read: there the player's own bandage starts the 60 s, unless it went to
--  someone else, and the next readable aura event puts it right.
--
--  Cost: the events are heard only while a bandage icon sits on a bar (the
--  placement pass at the end of every reanchor).
-------------------------------------------------------------------------------
local _, ns = ...
if EllesmereUI.IS_FOREVER ~= true then return end
local I = ns._hookInternals
if not I or I.broken then return end

local DEBUFF, WAIT = 11196, 60  -- Recently Bandaged

-- Every rank's own spell (First Aid), the battleground bandages' included.
local BANDAGE_SPELL = {}
for _, id in ipairs({
    746, 1159, 3267, 3268, 7926, 7927, 10838, 10839, 18608, 18610, 30020, 470345,
    23567, 23568, 23569, 23696, 24412, 24413, 24414, 1290863, 1290865, 1290867,
}) do BANDAGE_SPELL[id] = true end

-- The items of the Bandage entry, so a rank typed as a Custom Item ID waits too.
local BANDAGE = {}
for _, p in ipairs(ns.CDM_ITEM_PRESETS) do
    if p.key == "forever_bandage" then
        for _, id in ipairs(p.displayOrder) do BANDAGE[id] = true end
    end
end

local IsSecret = EllesmereUI.IsSecret
local cdmBarIcons, barDataByKey = ns.cdmBarIcons, ns.barDataByKey
local _pcActive = I._pcActive

local waitStart, waitDur = 0, 0
local waitAura          -- the debuff's instance id, while readable
local listening = false
local blind = false     -- aura events went by unread
local forOther = false  -- the bandage under way went to someone else

local function Readable(t)
    return not IsSecret(t) and type(t) == "table" and (not canaccesstable or canaccesstable(t))
end

local function AuraHidden()
    local hidden = C_Secrets.ShouldSpellAuraBeSecret(DEBUFF)
    return IsSecret(hidden) or hidden ~= false
end

local function SetWait(start, dur)
    if math.abs(start - waitStart) < 0.1 and dur == waitDur then return end
    waitStart, waitDur = start, dur
    local hit = false
    for f in pairs(_pcActive) do
        if f._isItemPresetFrame and BANDAGE[f._presetItemID] then
            f._itemWalkArm = true
            hit = true
        end
    end
    if hit then
        ns._pcLast = 0
        ns._MarkPresetCdDirty()
    end
end

-- An unreadable answer changes nothing: the wait known so far runs on.
local function ReadDebuff()
    local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, DEBUFF)
    if not ok or IsSecret(aura) then return end
    if aura == nil then
        if AuraHidden() then return end
        waitAura = nil
        SetWait(0, 0)
        return
    end
    if not Readable(aura) then return end
    local exp, dur, iid = aura.expirationTime, aura.duration, aura.auraInstanceID
    if IsSecret(iid) then iid = nil end
    waitAura = iid
    if IsSecret(exp) or IsSecret(dur) or type(exp) ~= "number" or type(dur) ~= "number" or dur <= 0 then return end
    SetWait(exp - dur, dur)
end

local function Lists(ids, id)
    if not Readable(ids) then return false end
    for i = 1, #ids do
        local v = ids[i]
        if not IsSecret(v) and v == id then return true end
    end
    return false
end

local function OnAura(info)
    if AuraHidden() then blind = true; return end
    if blind or not Readable(info) or IsSecret(info.isFullUpdate) or info.isFullUpdate then
        blind = false
        ReadDebuff()
        return
    end
    if waitAura and (Lists(info.removedAuraInstanceIDs, waitAura) or Lists(info.updatedAuraInstanceIDs, waitAura)) then
        ReadDebuff()
        return
    end
    local added = info.addedAuras
    if not Readable(added) then return end
    for i = 1, #added do
        local aura = added[i]
        if Readable(aura) then
            local id = aura.spellId
            if not IsSecret(id) and id == DEBUFF then ReadDebuff(); return end
        end
    end
end

-- A target that cannot be read, or none at all (a self cast), is the player.
local function IsOther(target)
    if IsSecret(target) or type(target) ~= "string" or target == "" then return false end
    local me = UnitName("player")
    if IsSecret(me) or type(me) ~= "string" then return false end
    -- First names: the surname or a realm may follow on either side.
    return target:match("^[^%s%-]+") ~= me:match("^[^%s%-]+")
end

local ef = ns.TakeShell()
ef:SetScript("OnEvent", function(_, event, _, a2, a3, a4)
    if event == "UNIT_AURA" then
        OnAura(a2)
    elseif event == "UNIT_SPELLCAST_SENT" then  -- target, cast, spell
        if not IsSecret(a4) and BANDAGE_SPELL[a4] then forOther = IsOther(a2) end
    elseif not IsSecret(a3) and BANDAGE_SPELL[a3] then  -- succeeded, as the channel starts
        if not forOther and AuraHidden() then
            blind = true
            SetWait(GetTime(), WAIT)
        end
        forOther = false
    end
end)

local function Listen(on)
    if on == listening then return end
    listening = on
    if on then
        ef:RegisterUnitEvent("UNIT_AURA", "player")
        ef:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
        ef:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        blind, forOther = AuraHidden(), false
        ReadDebuff()
    else
        ef:UnregisterAllEvents()
    end
end

-- A bandage's wait as start, duration (0, 0 when the next one can go on);
-- nil for every other item. Read live while no icon is placed.
function ns.CdmItemWait(itemID)
    if not BANDAGE[itemID] then return nil end
    if not listening then ReadDebuff() end
    if GetTime() >= waitStart + waitDur then return 0, 0 end
    return waitStart, waitDur
end

-- After every reanchor: is a bandage icon on a bar?
function ns.CDM_BandageSync()
    for barKey, list in pairs(cdmBarIcons) do
        local bd = barDataByKey[barKey]
        if bd and not bd.isGhostBar then
            for i = 1, #list do
                local icon = list[i]
                if icon and icon._isItemPresetFrame and BANDAGE[icon._presetItemID] then
                    Listen(true)
                    return
                end
            end
        end
    end
    Listen(false)
end
