if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_CDM_ForeverFireNova.lua -- WoW FOREVER SHAMANS ONLY: Fire Nova needs a
--  Fire totem.
--
--  Fire Nova (any rank) deals its damage around the player's Fire totem and
--  does nothing with none down, yet the game reads it usable, so its icon
--  looked ready. Here it counts as unusable while the Fire totem slot is empty
--  (ns.CdmTotemBlocked, asked by ns.CdmIsSpellUsable in
--  EUI_CDM_HookIconWatch.lua): Blizzard's grey tint on its icon, Hidden Until
--  Usable, the usable-gated ready glows, a custom Fire Nova's own tint and Bar
--  Glows' Glow When Usable all follow it. On for every WoW Forever Shaman.
--
--  Only a plain "no totem" blocks: while the game hides the slot (restricted
--  combat) and its timer does not say either, the spell reads as the game
--  reads it (the icon looks ready, as without this file). GetTotemInfo's first
--  return can read true with nothing standing: like Blizzard's totem button, a
--  slot counts as filled only while its duration is above 0.
--
--  Cost: PLAYER_TOTEM_UPDATE is heard only while a Fire Nova icon sits on a
--  cooldown or utility bar (the placement pass at the end of every reanchor).
--  An update that flips the answer repaints those icons and asks the usable
--  passes once. With none placed, a question reads the slot live.
-------------------------------------------------------------------------------
local _, ns = ...
if EllesmereUI.IS_FOREVER ~= true then return end
local _, playerClass = UnitClass("player")
if playerClass ~= "SHAMAN" then return end
-- The tint pair lives in EUI_CDM_HookIconWatch.lua (hook chain): absent if that chain stood down.
if not ns.CdmTotemTintHook then return end

-- Fire Nova's castable ranks (game data, SkillLineAbility).
local FIRE_NOVA = { [408341] = true, [408342] = true, [408343] = true, [408344] = true, [408345] = true }
local FIRE_SLOT = FIRE_TOTEM_SLOT or 1

local IsSecret = EllesmereUI.IsSecret
local cdmBarIcons, barDataByKey, _ecmeFC = ns.cdmBarIcons, ns.barDataByKey, ns._ecmeFC

local listening = false
local empty = false   -- the slot's last answer while listening
-- Blizzard icons of Fire Nova the last pass placed (their tint is ours to fix)
local placed = setmetatable({}, { __mode = "k" })
local fresh, nFresh = {}, 0  -- pass scratch: icons hooked this pass
local anyCustom = false  -- the last pass placed a Fire Nova added by ID

local function TimerIsZero(timer) return timer:IsZero() end

-- True only when the game says plainly that no Fire totem stands. Each value
-- is probed for secrecy before any test.
local function SlotEmpty()
    local ok, have, _, _, dur = pcall(GetTotemInfo, FIRE_SLOT)
    if ok and not IsSecret(have) and have ~= nil then
        if have ~= true then return true end
        -- Had with a plain duration: empty unless the duration runs.
        if not IsSecret(dur) and type(dur) == "number" then return dur <= 0 end
    end
    -- Hidden (or nothing returned): the slot's timer, none or zero when empty.
    local okT, timer = pcall(GetTotemDuration, FIRE_SLOT)
    if not okT or IsSecret(timer) then return false end
    if timer == nil then return true end
    local okZ, zero = pcall(TimerIsZero, timer)
    if not okZ or IsSecret(zero) then return false end
    return zero == true
end

function ns.CdmTotemGated(sid)
    return not IsSecret(sid) and FIRE_NOVA[sid] == true
end

function ns.CdmTotemBlocked(sid)
    if IsSecret(sid) or not FIRE_NOVA[sid] then return false end
    if listening then return empty end
    return SlotEmpty()
end

local ef = ns.TakeShell()
ef:SetScript("OnEvent", function()
    local now = SlotEmpty()
    if now == empty then return end
    empty = now
    for icon in pairs(placed) do ns.CdmTotemTintPaint(icon) end
    if anyCustom then ns.CdmCustomUsableEdge() end
    ns.CdmUsableEdge()
    ns.FakeActive_QueueCdStateEval()
    if ns.BarGlowUsableEdge then ns.BarGlowUsableEdge() end
end)

local function Listen(on)
    if on == listening then return end
    if on then
        empty = SlotEmpty()
        ef:RegisterEvent("PLAYER_TOTEM_UPDATE")
    else
        ef:UnregisterEvent("PLAYER_TOTEM_UPDATE")
    end
    listening = on
end

-- After every reanchor: the Fire Nova icons on the cooldown and utility bars.
-- A Blizzard icon gets the tint hook once and is painted as it gets it (later
-- writes run through the hook); our own frames paint their own tint.
function ns.CDM_FireNovaSync()
    wipe(placed)
    anyCustom = false
    nFresh = 0
    for barKey, list in pairs(cdmBarIcons) do
        local bd = barDataByKey[barKey]
        if bd and not bd.isGhostBar and not ns.IsBarBuffFamily(bd) then
            for i = 1, #list do
                local icon = list[i]
                local fc = icon and _ecmeFC[icon]
                local sid = fc and fc.spellID
                if sid and FIRE_NOVA[sid] then
                    if ns.CdmIsInjectedFrame(icon) then
                        anyCustom = true
                    else
                        placed[icon] = true
                        if ns.CdmTotemTintHook(icon) then
                            nFresh = nFresh + 1
                            fresh[nFresh] = icon
                        end
                    end
                end
            end
        end
    end
    Listen(anyCustom or next(placed) ~= nil)
    for i = 1, nFresh do
        ns.CdmTotemTintPaint(fresh[i])
        fresh[i] = nil
    end
end
