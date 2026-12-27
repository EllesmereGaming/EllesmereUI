if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_CDM_ForeverFrigidPower.lua -- WoW FOREVER MAGES ONLY: Frigid Power Glow.
--
--  Ice Barrier (any rank) grants Frigid Power for 60 s from the latest cast,
--  a buff no aura display can read. Per spell (frigidGlow, off by default)
--  the Ice Barrier icon glows while the buff is down: until the first cast
--  after login, then once 60 s have passed since the last cast. Modes:
--  "always", "instance" (in a dungeon or raid), "combat". Style:
--  frigidGlowStyle (CDM glow numbering, nil = Action Button Glow); color: the
--  icon's Glow Effect Color. Sound: frigidSoundKey, played only when the buff
--  expires and the glow lights on that edge.
--
--  Cost: nothing until some saved spell has the setting (ns._cdmAnyFrigidPower,
--  set once by ns.RescanFrigidPowerFlag at setup or by the menu). Events are
--  registered only while a placed Ice Barrier icon of a known spell has a
--  mode; each cast arms one cancellable timer for the buff's end.
-------------------------------------------------------------------------------
local _, ns = ...
if EllesmereUI.IS_FOREVER ~= true then return end
local _, playerClass = UnitClass("player")
if playerClass ~= "MAGE" then return end

local ICE_BARRIER = { [11426] = true, [13031] = true, [13032] = true, [13033] = true }
local FRIGID_DURATION = 60
local DEFAULT_STYLE = 3 -- Action Button Glow

local IsSecret = EllesmereUI.IsSecret
local cdmBarIcons, barDataByKey, _ecmeFC = ns.cdmBarIcons, ns.barDataByKey, ns._ecmeFC
local hookFrameData = ns._hookFrameData

local modeOf = setmetatable({}, { __mode = "k" })     -- [icon] = its mode
local settingsOf = setmetatable({}, { __mode = "k" }) -- [icon] = its resolved settings
local seen = {}
local buffUp = false
local timer
local inCombat, inInstance = false, false
local listening, combatOn, zoneOn = false, false, false

-- The menu shows its rows for these spells only.
function ns.CDM_IsFrigidPowerSpell(sid)
    return ICE_BARRIER[sid] == true
end

local function Known()
    for sid in pairs(ICE_BARRIER) do
        if C_SpellBook.IsSpellKnown(sid) then return true end
    end
    return false
end

local function InGroupInstance()
    local inside, kind = IsInInstance()
    return (inside and (kind == "party" or kind == "raid")) and true or false
end

local function Unglow(fd)
    if fd and fd._frigidGlowOn then
        ns.StopNativeGlow(fd.frigidGlowOverlay)
        fd._frigidGlowOn = false
    end
end

-- Returns true when this call lit a glow that was off.
local function Paint(icon)
    local fd = hookFrameData[icon]
    if not fd then return end
    local mode = modeOf[icon]
    local want = mode and not buffUp and (mode == "always"
        or (mode == "instance" and inInstance) or (mode == "combat" and inCombat))
    if not want then return Unglow(fd) end
    local s = settingsOf[icon]
    local style = s.frigidGlowStyle or DEFAULT_STYLE
    local r, g, b = ns.ResolveGlowColor(s)
    if fd._frigidGlowOn and fd._fpStyle == style and fd._fpR == r
       and fd._fpG == g and fd._fpB == b then
        return
    end
    -- Own overlay, made on first glow: never fights the icon's other glows.
    local o = fd.frigidGlowOverlay
    if not o then
        o = CreateFrame("Frame", nil, icon)
        o:SetAllPoints(icon)
        o:SetAlpha(0)
        o:EnableMouse(false)
        fd.frigidGlowOverlay = o
    end
    o:SetFrameLevel(icon:GetFrameLevel() + 16)
    local was = fd._frigidGlowOn
    ns.StartNativeGlow(o, style, r, g, b)
    fd._frigidGlowOn = true
    fd._fpStyle, fd._fpR, fd._fpG, fd._fpB = style, r, g, b
    return not was
end

local function PaintAll()
    for icon in pairs(modeOf) do Paint(icon) end
end

-- The buff fell off: the only edge that plays the sound, once for all icons,
-- and only for an icon whose glow it lit (its mode's condition holds). Not
-- while Show Glows Only in Combat holds that glow back out of combat.
local function OnExpire()
    timer = nil
    buffUp = false
    local key
    for icon in pairs(modeOf) do
        if Paint(icon) then
            local k = settingsOf[icon].frigidSoundKey
            if k and k ~= "none" then key = k end
        end
    end
    if ns._cdmGlowOOCGate and not ns.CDMInCombat() then key = nil end
    if key and not (ns._cdmSoundSuppressed and ns._cdmSoundSuppressed()) then
        local path = ns.FOCUSKICK_SOUND_PATHS and ns.FOCUSKICK_SOUND_PATHS[key]
        if path then PlaySoundFile(path, "Master") end
    end
end

local ef = ns.TakeShell()
ef:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- A cast's spellID is never secret; probed anyway before the lookup.
        if IsSecret(spellID) or not ICE_BARRIER[spellID] then return end
        buffUp = true
        if timer then timer:Cancel() end
        timer = C_Timer.NewTimer(FRIGID_DURATION, OnExpire)
    elseif event == "PLAYER_REGEN_DISABLED" then
        inCombat = true
    elseif event == "PLAYER_REGEN_ENABLED" then
        inCombat = false
    elseif event == "PLAYER_ENTERING_WORLD" then
        inInstance = InGroupInstance()
    end
    PaintAll()
end)

-- Casts are heard while an icon has a mode; combat and zone edges only while
-- an icon's mode reads them.
local function Listen(active, wantCombat, wantZone)
    if active ~= listening then
        listening = active
        if active then
            ef:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
        else
            ef:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
        end
    end
    if wantCombat ~= combatOn then
        combatOn = wantCombat
        if wantCombat then
            inCombat = UnitAffectingCombat("player") and true or false
            ef:RegisterEvent("PLAYER_REGEN_DISABLED")
            ef:RegisterEvent("PLAYER_REGEN_ENABLED")
        else
            ef:UnregisterEvent("PLAYER_REGEN_DISABLED")
            ef:UnregisterEvent("PLAYER_REGEN_ENABLED")
        end
    end
    if wantZone ~= zoneOn then
        zoneOn = wantZone
        if wantZone then
            inInstance = InGroupInstance()
            ef:RegisterEvent("PLAYER_ENTERING_WORLD")
        else
            ef:UnregisterEvent("PLAYER_ENTERING_WORLD")
        end
    end
end

-- After every reanchor and every settings refresh: the Ice Barrier icons
-- with a mode now.
function ns.CDM_FrigidPowerSync()
    if not ns._cdmAnyFrigidPower then return end
    wipe(seen)
    local wantCombat, wantZone = false, false
    if Known() then
        for barKey, list in pairs(cdmBarIcons) do
            local bd = barDataByKey[barKey]
            if bd and not bd.isGhostBar and not ns.IsBarBuffFamily(bd) then
                for i = 1, #list do
                    local icon = list[i]
                    local fc = icon and _ecmeFC[icon]
                    local sid = fc and fc.spellID
                    if sid and (ICE_BARRIER[sid] or ICE_BARRIER[fc.baseSpellID])
                       and not ns.CdmIsInjectedFrame(icon) then
                        local s = ns.ResolveSpellSettings(icon, sid, false, ns.CdmSettingsBar(icon, barKey))
                        local mode = s and s.frigidGlow
                        if mode == "always" or mode == "instance" or mode == "combat" then
                            seen[icon] = true
                            modeOf[icon], settingsOf[icon] = mode, s
                            if mode == "combat" then
                                wantCombat = true
                            elseif mode == "instance" then
                                wantZone = true
                            end
                        end
                    end
                end
            end
        end
    end
    for icon in pairs(modeOf) do
        if not seen[icon] then
            modeOf[icon], settingsOf[icon] = nil, nil
            Unglow(hookFrameData[icon])
        end
    end
    Listen(next(modeOf) ~= nil, wantCombat, wantZone)
    PaintAll()
end

-- Frigid Power Glow gate: set ns._cdmAnyFrigidPower once if any saved spell
-- (any spec) has the setting. Monotonic, scanned once, as the Swing Timer gate.
function ns.RescanFrigidPowerFlag()
    if ns._cdmAnyFrigidPower or ns._frigidPowerFlagScanned then return end
    if not EllesmereUIDB then return end
    ns._frigidPowerFlagScanned = true
    ns.ForEachSavedSettingsBlock(function(ss)
        if rawget(ss, "frigidGlow") then
            ns._cdmAnyFrigidPower = true
            return true
        end
    end)
end
