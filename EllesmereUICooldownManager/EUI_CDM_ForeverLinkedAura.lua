if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_CDM_ForeverLinkedAura.lua
--
--  WoW Forever, Warriors: the swipe, countdown and stack count of the Death
--  Wish and Reckless Swings buff icons, which Blizzard's Cooldown Manager
--  draws as plain icons there, with or without addons. Each aura sits
--  on the caster as a debuff, so the item's own aura scan (helpful auras
--  only on the player) never returns it: each RefreshData clears the swipe
--  and the count, and only the activity check at its end finds the aura
--  again, through the entry's linked spells. The icon shows, holding aura
--  data nothing draws.
--
--  After each such refresh the two skipped steps are done here from that aura
--  data, as Blizzard's RefreshCooldownInfo and RefreshApplications do them, on
--  the item's own cooldown and stack text: the bar's look and the per-spell
--  settings apply as on any buff icon. A secret count goes straight to the
--  text. Secret times (aura restrictions, i.e. combat) cannot arm a cooldown
--  from addon code, so then the swipe runs from the cast that applied the
--  aura (a recast while it is up adds a stack, its duration runs on), for the
--  aura's full duration.
--
--  Tracked bars (TBB) mirror the entry's bar item instead, whose OnUpdate
--  keeps the countdown right but runs the fill against the aura's duration,
--  which a recast refreshes to the time left (a full bar on every recast),
--  and whose stack text was blanked as the icon's. TBB asks
--  CDM_LinkedAuraBarFull on its content edges and then fills against the full
--  duration and reads the count from the aura data. Its Decimals come from
--  CDM_LinkedAuraLeft: the time left from the aura data while it reads, else
--  from the cast that applied it, kept by hooking the bar's item as an icon's.
--  (No engine timer twin: an aura slot refuses spell ID filters on harmful
--  auras of the player, so it never admits this one.)
--
--  Hand-over to Blizzard: a refresh in which Blizzard armed the cooldown
--  itself (its fix landed) is left alone. To retire it for good, drop this
--  file, its TOC line, the call at the end of CollectAndReanchor
--  (EUI_CDM_HookReanchor.lua) and the _linkedFull lanes in
--  EUI_CDM_BuffBarTick.lua and UpdateStacks (EUI_CDM_BuffBarPresets.lua).
--
--  Mages: Blizzard finds the Arcane Blast aura itself; only the bar's full
--  duration is kept here (CDM_RecastBarFull, read into bar._fillFull by
--  EUI_CDM_BuffBarTick.lua). Dropping this file drops that too.
-------------------------------------------------------------------------------
local _, ns = ...
if EllesmereUI.IS_FOREVER ~= true then return end
local _, playerClass = UnitClass("player")

if playerClass == "MAGE" then
    -- A recast refreshes Arcane Blast with its time left as its duration, so
    -- Blizzard's bar reads full on every cast: its bar fills against 18 s.
    local ARCANE_BLAST, FULL = 400573, 18
    local fullOf = {}   -- cooldownID -> FULL, or false
    function ns.CDM_RecastBarFull(blzChild)
        local cdID = blzChild.cooldownID
        if type(cdID) ~= "number" or EllesmereUI.IsSecret(cdID) then return nil end
        local full = fullOf[cdID]
        if full == nil then
            local info = C_CooldownViewer.GetCooldownViewerCooldownInfo(cdID)
            if not info then return nil end
            full = info.spellID == ARCANE_BLAST and FULL or false
            fullOf[cdID] = full
        end
        return full or nil
    end
    return
end
if playerClass ~= "WARRIOR" then return end

-- Blizzard's buff entries drawn here: entry spell -> the aura's full duration
-- (game data; a refreshed aura reads its time left as its duration).
-- Death Wish 30 s and Reckless Swings 8 s.
local ENTRIES = { [12328] = 30, [1329555] = 8 }
-- The casts that apply an entry's aura -> the entry.
local CASTS = { [12328] = 12328, [1329555] = 1329555 }

local IsSecret = EllesmereUI.IsSecret
local GetTime = GetTime

local entryOf = {}     -- cooldownID -> its ENTRIES spell, or false
local appliedAt = {}   -- entry spell -> GetTime() its aura was applied
local seen = {}        -- entry spell -> its aura was found since appliedAt was set
local listening = false
local hooked = setmetatable({}, { __mode = "k" })
-- [item] = its cooldown was armed since its last refresh
local armed = setmetatable({}, { __mode = "k" })

-- The item's ENTRIES spell, or nil. Blizzard's API copy of an entry's info
-- is never secret.
local function EntryOf(cdID)
    if type(cdID) ~= "number" or IsSecret(cdID) then return nil end
    local e = entryOf[cdID]
    if e == nil then
        local gci = C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo
        local info = gci and gci(cdID)
        if not info then return nil end
        e = (ENTRIES[info.spellID] and info.spellID)
            or (ENTRIES[info.overrideSpellID] and info.overrideSpellID) or false
        entryOf[cdID] = e
    end
    return e or nil
end

-- Whether an entry is one of ENTRIES: its debuff sits on the player, where no
-- slot can be told to look for it (above).
function ns.CDM_IsLinkedEntry(cdID)
    return EntryOf(cdID) ~= nil
end

local function Arm(frame, cd, start, dur, rate)
    -- Blizzard's color: our SetSwipeColor hook repaints it per the bar.
    local c = frame.GetCooldownSwipeColor and frame:GetCooldownSwipeColor()
    if c then cd:SetSwipeColor(c.r, c.g, c.b, c.a) end
    cd:SetCooldown(start, dur, rate)
    armed[frame] = nil
end

-- The aura an item holds, noted per entry: its start from the aura data while
-- that reads, else from the cast that applied it. Returns the timing to draw
-- (start, length, rate), or nil. The cached aura can be a secret table, and
-- any of its values secret: probed before every other test.
local function Note(spell, ad, now)
    if IsSecret(ad) then
        -- Hidden whole (aura restrictions): it is held, nothing of it can be read.
        seen[spell] = true
        return nil
    end
    if not ad then
        -- Gone (consumed or expired): the next cast applies it anew. An aura
        -- that was never found may still follow a cast of the last second.
        local t = appliedAt[spell]
        if t and (seen[spell] or now - t > 1) then appliedAt[spell], seen[spell] = nil, nil end
        return nil
    end
    seen[spell] = true
    local exp, dur, rate = ad.expirationTime, ad.duration, ad.timeMod
    if not IsSecret(exp) and not IsSecret(dur) then
        if type(exp) == "number" and type(dur) == "number" and dur > 0 and exp > now then
            if IsSecret(rate) or type(rate) ~= "number" or rate <= 0 then rate = 1 end
            -- Against the full duration: a refreshed aura's is its time left.
            local full = ENTRIES[spell]
            if full < dur then full = dur end
            appliedAt[spell] = exp - full
            return exp - full, full, rate
        end
        return nil
    end
    -- Restricted: time it from the cast that applied the aura. Re-armed with
    -- the same start after each refresh (Blizzard clears it), so the swipe
    -- does not jump.
    local t, d = appliedAt[spell], ENTRIES[spell]
    if t and t + d > now then return t, d, 1 end
    return nil
end

-- The aura the item holds, drawn on its own widgets.
local function Draw(frame, spell)
    local ad = frame.auraDataCached
    local start, len, rate = Note(spell, ad, GetTime())
    if IsSecret(ad) or not ad then return end
    local cd = frame.Cooldown
    if cd and start then Arm(frame, cd, start, len, rate) end
    local fs = frame.Applications and frame.Applications.Applications
    local apps = ad.applications
    if fs and (IsSecret(apps) or type(apps) == "number") then
        if not IsSecret(apps) and apps < 2 then apps = "" end
        fs:SetText(apps)
    end
end

-- A refresh in which Blizzard armed the cooldown drew the aura itself.
local function AfterRefresh(frame)
    local native = armed[frame]
    armed[frame] = nil
    if native then return end
    local spell = EntryOf(frame.cooldownID)
    if spell then Draw(frame, spell) end
end

-- A cast while the aura is down applies it: its spellID is never secret.
-- Drawn at once too, as the aura's own refresh may already have run. A recast
-- while it is up keeps the first start.
local function OnCast(_, _, _, _, spellID)
    local entry = not IsSecret(spellID) and CASTS[spellID]
    if not entry then return end
    local now = GetTime()
    local t, d = appliedAt[entry], ENTRIES[entry]
    if t and t + d > now then return end
    appliedAt[entry], seen[entry] = now, nil
    for frame in pairs(hooked) do
        if frame:IsShown() and EntryOf(frame.cooldownID) == entry then Draw(frame, entry) end
    end
end

local castFrame = ns.TakeShell()
castFrame:SetScript("OnEvent", OnCast)

-- The player's casts are heard only while an entry's icon or bar item is tracked.
local function Listen(on)
    if on == listening then return end
    listening = on
    if on then
        castFrame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    else
        castFrame:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
    end
end

-- [bar item] = hooked: a tracked bar's Blizzard item keeps the entry's timing
-- (Note) for its Decimals, as an icon does. Items are pooled: one bound to
-- another entry later returns at EntryOf.
local hookedBars = setmetatable({}, { __mode = "k" })

local function AfterBarRefresh(frame)
    local spell = EntryOf(frame.cooldownID)
    if spell then Note(spell, frame.auraDataCached, GetTime()) end
end

-- A tracked bar's Blizzard item: the entry's full aura duration, or nil for a
-- bar that is no entry's. Asked on the bar's content edges, which hook the item.
function ns.CDM_LinkedAuraBarFull(blzChild)
    local spell = blzChild and EntryOf(blzChild.cooldownID)
    if not spell then return nil end
    if not hookedBars[blzChild] and blzChild.RefreshData then
        hookedBars[blzChild] = true
        hooksecurefunc(blzChild, "RefreshData", AfterBarRefresh)
        Note(spell, blzChild.auraDataCached, GetTime())
    end
    Listen(true)
    return ENTRIES[spell]
end

-- A tracked bar's Blizzard item while it shows its aura: the seconds left, as
-- its own timer counts them (from the aura data while it reads, else from the
-- cast that applied it), or nil while unknown or for a bar that is no entry's.
function ns.CDM_LinkedAuraLeft(blzChild, now)
    local spell = blzChild and EntryOf(blzChild.cooldownID)
    if not spell then return nil end
    local ad = blzChild.auraDataCached
    if not IsSecret(ad) and ad then
        local exp = ad.expirationTime
        if not IsSecret(exp) and type(exp) == "number" and exp > 0 then
            return exp > now and exp - now or nil
        end
    end
    local t = appliedAt[spell]
    local left = t and t + ENTRIES[spell] - now
    return left and left > 0 and left or nil
end

-- After every reanchor: hook the buff icon items bound to an entry. Items are
-- pooled, so a hooked one bound to another entry later returns at EntryOf.
-- A hooked bar item still bound to an entry keeps the casts heard too.
function ns.CDM_LinkedAuraPlaced()
    local viewer = _G.BuffIconCooldownViewer
    local pool = viewer and viewer.itemFramePool
    if not pool then return end
    local tracked = false
    for frame in pool:EnumerateActive() do
        local spell = frame.RefreshData and frame.Cooldown and EntryOf(frame.cooldownID)
        if spell then
            tracked = true
            if not hooked[frame] then
                hooked[frame] = true
                hooksecurefunc(frame, "RefreshData", AfterRefresh)
                hooksecurefunc(frame.Cooldown, "SetCooldown", function() armed[frame] = true end)
                Draw(frame, spell)
            end
        end
    end
    if not tracked then
        for frame in pairs(hookedBars) do
            if EntryOf(frame.cooldownID) then tracked = true break end
        end
    end
    Listen(tracked)
end
