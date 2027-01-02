if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_CDM_HookIconWatch.lua
--
--  Per-spell icon watchers: ready sound, charge text, cooldown state effects,
--  Swiftmend brightness, custom icons and icon-art suppression.
--  Reads the earlier hook files through ns and ns._hookInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._hookInternals
-- EllesmereUICdmHooks.lua or an earlier hook file failed to load.
if not I or I.broken then return end
I.broken = true

local barDataByKey = ns.barDataByKey
local _ecmeFC = ns._ecmeFC
local GetTime = GetTime

local _isDruid, GetViewerFrame, hookFrameData = I._isDruid, I.GetViewerFrame, I.hookFrameData
local IsCDMSettingsOpen, ResolveFrameSpellID = I.IsCDMSettingsOpen, I.ResolveFrameSpellID
local ResolveSpellSettings, CdmChargeInfoFor = I.ResolveSpellSettings, I.CdmChargeInfoFor

-------------------------------------------------------------------------------
--  Audio Effect on CD Ready -- per-spell (CD/utility bars only)
--  Plays a sound the moment a spell becomes ready. Edge-detected with an arm
--  flag (armed only while NOT ready, played + disarmed on the ready edge), so it
--  never fires on login (already ready -> never armed), on a GCD end, or per
--  render tick. The client sends NO event when a cooldown runs out, so the expiry
--  edge comes from Blizzard's TriggerAvailableAlert where the item has a Blizzard
--  alert (HookCdReadyAvailableAlert) and from a Cooldown widget of ours fed the
--  spell's own duration (PushCdReadyExpiry). Cooldown/charge events drive arming/readiness/resets via the
--  WatchCdReadySoundIfEnabled set -- NEVER the SetDesaturated visual hook, which
--  fires at repaint moments unrelated to the real cooldown where GetSpellCooldown
--  can report a transient isActive=true/isOnGCD=false race that false-armed
--  spells never on cooldown during button spam; reading isActive+isOnGCD AT the
--  event (state settled) avoids that. Charge readiness = GetSpellCharges()
--  .isActive == false (at max, same signal Max Stacks Glow uses); non-charge
--  readiness = not (GetSpellCooldown().isActive and not isOnGCD). No
--  duration/magnitude math (secret in protected instances) -- clean bools only.
-------------------------------------------------------------------------------
ns._cdReadySoundWatch = ns._cdReadySoundWatch or setmetatable({}, { __mode = "k" })

-- Loading-screen / login-settle gate shared by every CDM notification sound (CD-ready,
-- buff gain/loss, preset buff gain). Zone changes, flights and login re-render icons
-- and re-fire aura/charge alerts while the cooldown/charge/aura APIs report transient
-- states across the boundary, false-firing edges on spells/buffs that were mid-cooldown
-- or still present. Cheap: one boolean + one timestamp compare, consulted only on a
-- sound edge (never per tick). Edges landing while suppressed are dropped silently.
do
    local loadingActive = true   -- suppressed until the first PLAYER_ENTERING_WORLD
    local settleUntil = 0
    local SETTLE_SECONDS = 2      -- brief window after a load for re-renders to settle

    function ns._cdmSoundSuppressed()
        return loadingActive or GetTime() < settleUntil
    end

    -- Full CDM rebuilds (spec/talent swaps, settings changes) re-render every
    -- icon while the cooldown/charge APIs are transient, so callers open the same
    -- settle window and the re-prime cannot false-arm a batch. Longest wins.
    function ns._cdmBumpSoundSettle(sec)
        local u = GetTime() + (sec or SETTLE_SECONDS)
        if u > settleUntil then settleUntil = u end
    end

    local gate = ns.TakeShell()
    gate:RegisterEvent("LOADING_SCREEN_ENABLED")
    gate:RegisterEvent("LOADING_SCREEN_DISABLED")
    gate:RegisterEvent("PLAYER_ENTERING_WORLD")
    gate:SetScript("OnEvent", function(_, event)
        if event == "LOADING_SCREEN_ENABLED" then
            loadingActive = true
        else
            -- World up: clear the flag, settle so the re-render cannot false-fire.
            loadingActive = false
            settleUntil = GetTime() + SETTLE_SECONDS
        end
    end)
end


-- Reject armed->ready spans shorter than this: a real cooldown arms the moment
-- the spell is used, so a sub-GCD arm can only be a transient misread (GCD tail
-- / charge race). Costs the sound on real cooldowns under ~1.6s (rare in CDM).
local CD_READY_MIN_ARM = 1.6

-- One play per cooldown per spell: several frames can show one spell, and the
-- alert/event drivers can land a GCD apart. Cleared by a new cooldown (cap: safety).
local CD_READY_SOUND_GAP = 5
local _cdReadyPlayedAt = {}

-- Is the spell READY now? Charge spells: only at MAX charges (recharge not
-- running). Non-charge: not on a real (non-GCD) cooldown. liveSid = resolved
-- override. strict: the GCD does NOT count as ready. ARMING wants the loose read
-- (a GCD must never arm a spell that was never on cooldown); FIRING must be
-- strict, because a CAST-TIME spell raises its cooldown only on cast SUCCESS and
-- until then GetSpellCooldown reports the GCD alone (isActive + isOnGCD) --
-- "ready" under the loose test, firing the armed sound at the moment of cast.
local function CdReadyIsReady(liveSid, strict)
    local ci = C_Spell.GetSpellCharges and C_Spell.GetSpellCharges(liveSid)
    if ci ~= nil and (ci.maxCharges or 0) > 1 then
        return not ci.isActive
    end
    local cd = C_Spell.GetSpellCooldown(liveSid)
    if not cd then return true end
    if strict then
        -- Not ready while a REAL (non-GCD) cooldown runs. A filler GCD alone
        -- must NOT block the edge: the old "any active cooldown" strict test
        -- deferred the ready sound through continuous GCD spam until the
        -- player stopped casting entirely.
        if cd.isActive and not cd.isOnGCD then return false end
        -- The one GCD-only state that is NOT ready: this spell's own hard cast
        -- in flight (a cast-time spell raises its cooldown only on cast
        -- SUCCESS). Exact identity check; a secret cast id fails toward
        -- suppress -- the armed state survives and the next event retries.
        if UnitCastingInfo then
            local castSid = select(9, UnitCastingInfo("player"))
            if castSid and ((issecretvalue and issecretvalue(castSid)) or castSid == liveSid) then
                return false
            end
        end
        return true
    end
    return not (cd.isActive and not cd.isOnGCD)
end

-- Charge spells keep their own ready edge (refill to MAX, off
-- SPELL_UPDATE_CHARGES). Blizzard's available alert fires when the FIRST
-- charge returns -- a different edge -- so the alert driver skips them.
local function CdReadyIsChargeSpell(liveSid)
    local ci = C_Spell.GetSpellCharges and C_Spell.GetSpellCharges(liveSid)
    return ci ~= nil and (ci.maxCharges or 0) > 1
end

-- Single play point for both drivers: throttled, always disarms.
local function PlayCdReadySound(fd, key, liveSid, sid, bk, src)
    fd._cdReadyArmed = false
    local now = GetTime()
    local last = _cdReadyPlayedAt[sid]
    if last and (now - last) < CD_READY_SOUND_GAP then return end
    _cdReadyPlayedAt[sid] = now
    local path = ns.FOCUSKICK_SOUND_PATHS and ns.FOCUSKICK_SOUND_PATHS[key]
    if path then PlaySoundFile(path, "Master") end
end

-- Expiry edge of our own: Blizzard runs TriggerAvailableAlert only for items with a
-- Blizzard alert set. A Cooldown widget of ours at alpha 0 (shown, so it ticks), built
-- once per icon by each user: the ready sound (below) and Hide Active State's grey
-- (ArmHideActiveExpiry in HookDecorate). Charge spells keep the SPELL_UPDATE_CHARGES edge.
local function NewCdExpiryWidget(onDone)
    local w = CreateFrame("Cooldown", nil, UIParent)
    w:SetSize(1, 1)
    w:SetPoint("TOPLEFT")
    w:SetAlpha(0)
    w:EnableMouse(false)
    w:SetDrawSwipe(false)
    w:SetDrawEdge(false)
    w:SetDrawBling(false)
    w:SetHideCountdownNumbers(true)
    w:SetScript("OnCooldownDone", onDone)
    return w
end

-- The CD Ready sound this watch plays for an icon: its spell's or its bar's; nil for
-- none. An icon with an entry of its own (typed spells, racials, items) goes by the
-- choice in there: its sound plays from EllesmereUICdmFakeActive.lua, false is None.
local function CdReadySoundOf(frame, sid, bk)
    local ss = ResolveSpellSettings(frame, sid, ns.GetBarSpellData(bk))
    local key = ss and ss.cdReadySoundKey
    if not key or key == "none" then return nil end
    if (ns.CdmIsInjectedFrame and ns.CdmIsInjectedFrame(frame))
       or (ns._myRacialsSet and ns._myRacialsSet[sid]) then
        local own = ns.GetEffectiveCustomActiveState(sid)
        if own and own.cdReadySoundKey ~= nil then return nil end
    end
    return key
end

local EvalCdReadySound
local function PushCdReadyExpiry(frame, fd, liveSid, isCharge)
    if not C_Spell.GetSpellCooldownDuration or isCharge then return end
    local w = fd._cdReadyExpiry
    if not w then
        w = NewCdExpiryWidget(function() EvalCdReadySound(frame, fd) end)
        fd._cdReadyExpiry = w
    end
    -- The spell's own cooldown, GCD left out: a widget fed the GCD could end at a GCD's
    -- end, where the cooldown read is not to be trusted outside SPELL_UPDATE_COOLDOWN (a
    -- GCD tail reads active and not on GCD). A reset is heard at its own
    -- SPELL_UPDATE_COOLDOWN (the ready branch), and a zero duration clears the widget.
    local dur = C_Spell.GetSpellCooldownDuration(liveSid, true)
    if dur then w:SetCooldownFromDurationObject(dur, true) end
end

-- Shared evaluator (SPELL_UPDATE_COOLDOWN + SPELL_UPDATE_CHARGES via the
-- WatchCdReadySoundIfEnabled set). Arms while not ready, plays + disarms on the
-- ready edge, deferred one frame and re-confirmed so a charge/GCD-tail race
-- cannot false-fire. Zero-cost on the feature flag. primeOnly: arm state only.
function EvalCdReadySound(frame, fd, primeOnly)
    if not ns._cdmAnyCdReadySound then return end
    if not fd then return end
    if fd._isProcessingOverride then return end
    -- Buff-family frames never play (see WatchCdReadySoundIfEnabled); held here too so
    -- a frame watched before its decoration flagged it stays silent.
    if fd._isBuffViewerFrame or frame._isCustomBuffFrame or frame._isPlaceholderFrame then
        fd._cdReadyArmed = false
        return
    end
    local fc2 = _ecmeFC[frame]
    -- Hidden by its Talent Conditions (TalentCondFilterPass): stays silent.
    if fc2 and fc2.tcHidden then fd._cdReadyArmed = false; return end
    local sid2 = fc2 and fc2.spellID
    local bk2 = fc2 and fc2.barKey
    if not sid2 or not bk2 then return end
    if bk2 == ns.FOCUSKICK_BAR_KEY then return end
    if bk2:sub(1, 7) == "__ghost" then return end
    if not CdReadySoundOf(frame, sid2, bk2) then fd._cdReadyArmed = false; return end
    if ns._cdmSoundSuppressed() then
        -- Settle window: cooldown reads are transient, so gate the ARM (not just
        -- the fire) and clear stale arms. A spell genuinely on cooldown re-arms
        -- on the next SPELL_UPDATE_COOLDOWN after the window: no edge lost.
        fd._cdReadyArmed = false
        return
    end
    local liveSid = sid2
    if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
        liveSid = C_SpellBook.FindSpellOverrideByID(sid2) or sid2
    end
    if not CdReadyIsReady(liveSid) then
        -- On cooldown (or a charge spell below max): arm.
        local same = fd._cdReadyArmed and fd._cdReadyArmedSid == sid2
        if not fd._cdReadyArmed then fd._cdReadyArmedAt = GetTime() end
        fd._cdReadyArmed = true
        fd._cdReadyArmedSid = sid2
        -- A cooldown runs (the read above: active and not the GCD alone, or a charge
        -- spell below max): the next ready edge may play. Cleared on every arm, never on
        -- a second read of isOnGCD, which the docs allow to be nil.
        _cdReadyPlayedAt[sid2] = nil
        -- A prime (the appearance restyle, up to five a second in combat) pushes only an
        -- icon it arms now; SPELL_UPDATE_COOLDOWN re-pushes a running one.
        if not (primeOnly and same) then
            PushCdReadyExpiry(frame, fd, liveSid, CdReadyIsChargeSpell(liveSid))
        end
    elseif fd._cdReadyArmed and not primeOnly and CdReadyIsReady(liveSid, true) then
        if fd._cdReadyArmedSid ~= sid2 then
            -- Spell on this frame changed since arming (spec/talent swap); stale arm.
            fd._cdReadyArmed = false
            return
        end
        -- Became ready. Confirm one frame later (let the API settle) before playing.
        if not fd._cdReadyPending then
            fd._cdReadyPending = CreateFrame("Frame")
            fd._cdReadyPending:Hide()
            fd._cdReadyPending:SetScript("OnUpdate", function(self)
                self:Hide()
                if not fd._cdReadyArmed then return end
                local fcp = _ecmeFC[frame]
                local sidp = fcp and fcp.spellID
                local bkp = fcp and fcp.barKey
                if not sidp or not bkp then return end
                if fd._cdReadyArmedSid ~= sidp then fd._cdReadyArmed = false; return end
                local kp = CdReadySoundOf(frame, sidp, bkp)
                if not kp then fd._cdReadyArmed = false; return end
                local livep = sidp
                if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
                    livep = C_SpellBook.FindSpellOverrideByID(sidp) or sidp
                end
                if not CdReadyIsReady(livep, true) then return end  -- not ready (race/GCD) -> stay armed
                if ns._cdmSoundSuppressed() then fd._cdReadyArmed = false; return end  -- a load began mid-defer
                -- Sub-GCD arm span = transient misread, not a real cooldown ending.
                local armedAt = fd._cdReadyArmedAt
                if not armedAt or (GetTime() - armedAt) < CD_READY_MIN_ARM then
                    fd._cdReadyArmed = false
                    return
                end
                PlayCdReadySound(fd, kp, livep, sidp, bkp, "event")
            end)
        end
        fd._cdReadyPending:Show()
    end
end

-- Expiry driver for non-charge spells whose item has a Blizzard alert set: Blizzard's
-- "cooldown just became available" edge. The client dispatches NO event on cooldown
-- expiry; TriggerAvailableAlert simulates the final SPELL_UPDATE_COOLDOWN from the
-- viewer's OnUpdate against the real endTime (riding SPELL_UPDATE_COOLDOWN alone
-- never sees the expiry). Without a Blizzard alert the item never runs it, and our
-- own widget (PushCdReadyExpiry) gives the edge. Post-hooking the alert is the same taint-safe idiom as
-- EnsureBuffSoundHook on TriggerAuraAppliedAlert: no secret duration read, lands
-- on the exact frame. Charge spells stay with the SPELL_UPDATE_CHARGES watcher:
-- this alert fires on the FIRST charge, but CDM readiness means back at MAX.
local _cdReadyAlertHooked = setmetatable({}, { __mode = "k" })
local function HookCdReadyAvailableAlert(frame, fd)
    if _cdReadyAlertHooked[frame] then return end
    if type(frame.TriggerAvailableAlert) ~= "function" then
        _cdReadyAlertHooked[frame] = true   -- own placeholder / injected frame: no alert
        return
    end
    _cdReadyAlertHooked[frame] = true
    hooksecurefunc(frame, "TriggerAvailableAlert", function(f)
        if not ns._cdmAnyCdReadySound then return end
        if fd._isProcessingOverride then return end
        -- A buff frame's alert fires on AURA gain, not readiness (see the watch below).
        if fd._isBuffViewerFrame or f._isCustomBuffFrame or f._isPlaceholderFrame then return end
        local fca = _ecmeFC[f]
        local sida = fca and fca.spellID
        local bka = fca and fca.barKey
        if not sida or not bka then return end
        if fca.tcHidden then return end  -- hidden by its Talent Conditions
        if bka == ns.FOCUSKICK_BAR_KEY then return end
        if bka:sub(1, 7) == "__ghost" then return end
        local keya = CdReadySoundOf(f, sida, bka)
        if not keya then return end
        if ns._cdmSoundSuppressed() then fd._cdReadyArmed = false; return end
        local livea = sida
        if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
            livea = C_SpellBook.FindSpellOverrideByID(sida) or sida
        end
        if CdReadyIsChargeSpell(livea) then return end
        PlayCdReadySound(fd, keya, livea, sida, bka, "alert")
    end)
end

-- Register a spell with a CD-ready sound into the event-driven watch set,
-- evaluated on SPELL_UPDATE_COOLDOWN + SPELL_UPDATE_CHARGES (refill to max),
-- reading isActive/isOnGCD once state settles: covers arming, charge readiness
-- and cooldown RESETS. The expiry edge belongs to the available-alert hook above
-- and the widget of PushCdReadyExpiry (this pass backs them up between GCDs);
-- there is NO SetDesaturated driver.
function ns.WatchCdReadySoundIfEnabled(frame)
    if not frame then return end
    local fd = hookFrameData[frame]
    if not fd then return end
    -- Buff-family frames never watch: a hosted or custom buff frame resolves the
    -- ABILITY's per-spell entry through the linked-id union, and its
    -- TriggerAvailableAlert fires on aura gain (no readiness check in the hook), so
    -- the cd-ready cue played at buff gain. Same exclusion as the charge hooks.
    if fd._isBuffViewerFrame or frame._isCustomBuffFrame or frame._isPlaceholderFrame then
        if ns._cdReadySoundWatch[frame] then ns._cdReadySoundWatch[frame] = nil end
        return
    end
    local fcw = _ecmeFC[frame]
    local sidw = fcw and fcw.spellID
    local bkw = fcw and fcw.barKey
    if not (sidw and bkw) then return end
    if CdReadySoundOf(frame, sidw, bkw) then
        ns._cdmAnyCdReadySound = true
        ns._cdReadySoundWatch[frame] = fd
        if not ns._cdReadySoundEventFrame then
            local ef = ns.TakeShell()
            ef:RegisterEvent("SPELL_UPDATE_COOLDOWN")
            ef:RegisterEvent("SPELL_UPDATE_CHARGES")
            ef:SetScript("OnEvent", function()
                for f, d in pairs(ns._cdReadySoundWatch) do
                    EvalCdReadySound(f, d)
                end
            end)
            ns._cdReadySoundEventFrame = ef
        end
        HookCdReadyAvailableAlert(frame, fd)
        EvalCdReadySound(frame, fd, true)  -- prime the arm state only; never plays here
    elseif ns._cdReadySoundWatch[frame] then
        ns._cdReadySoundWatch[frame] = nil
    end
end

-------------------------------------------------------------------------------
--  Hide CD Text (Charges) -- per-spell (CD/utility bars only)
--  While a CHARGE spell has a usable charge in hand, hide the recharge countdown
--  numbers; they return once every charge is spent (0 charges == on a real
--  cooldown), so the full countdown shows when unavailable. "charges > 0"
--  derives from CLEAN GetSpellCooldown() flags: charge in hand <=> not
--  (isActive and not isOnGCD) -- isActive alone is wrong (true during the GCD
--  right after a cast even with a charge left). Charge-spell test:
--  GetSpellCharges().maxCharges > 1 (stable through the GCD), never
--  HasVisualDataSource_Charges (flips false during a GCD swipe); neither reads
--  the secret currentCharges. Driven by SPELL_UPDATE_CHARGES (same as Max Stacks
--  Glow), catching the topping-off edge the cooldown-widget hooks miss. Gated on
--  ns._cdmAnyChargeHideCdText (~0 cost when unused).
-------------------------------------------------------------------------------

-- Per-spell Duration Text layered onto a bar-derived hide flag, for the paths that hold only
-- barData: the reanchor assign loop and the Only Show Numbers restore tail. The appearance
-- pass does not call this -- it resolves ssb itself, and re-resolving there would replace a
-- correct value with a worse one. Keyed on the DISPLAYED id, never fc.spellID: for a buff
-- whose base is a shared spec spell the base misses the entry and lets one icon's setting
-- shadow another's, the same rule the appearance pass documents at its own resolve.
-- ~= nil, not truthiness: a per-spell ON must beat a bar that is OFF.
function ns.CdmDurationHideFor(frame, barKey, baseHide)
    if not ns._cdmAnySpellDurationText then return baseHide end
    local fcd = _ecmeFC[frame]
    local sidD = (ns.GetCanonicalSpellIDForFrame and ns.GetCanonicalSpellIDForFrame(frame))
        or (fcd and fcd.spellID)
    if not (sidD and barKey and ns.ResolveBuffSettings) then return baseHide end
    local ssD = ns.ResolveBuffSettings(frame, sidD, ns.GetBarSpellData(barKey), barKey)
    if ssD and ssD.showCooldownText ~= nil then return not ssD.showCooldownText end
    return baseHide
end

-- Effective SetHideCountdownNumbers value: layers the per-spell "Hide CD Text
-- (Charges)" toggle on the caller's baseHide (numbers already hidden by the bar
-- / per-icon showCooldownText). Returns baseHide unchanged for anything that is
-- not an enabled charge spell, so callers can wrap unconditionally.
function ns.CdmShouldHideCountdown(frame, baseHide)
    -- Charges/Stacks Only (No Icon) hides the duration outright (the counter is the
    -- whole display). Checked AHEAD of the feature gate so it holds for every caller --
    -- the appearance pass, reanchor loop and SPELL_UPDATE_CHARGES watcher all route
    -- countdown writes through here, so no per-site force is needed. (Only Show Numbers
    -- never sets the flag: there the number IS the display.)
    local fdc = hookFrameData[frame]
    if fdc and fdc._osnHideText then return true end
    if not ns._cdmAnyChargeHideCdText then return baseHide end
    if baseHide then return true end  -- already hidden by the bar/per-icon setting
    local ss = ns._ResolveCdmSS(frame)
    if not (ss and ss.chargeHideCdText) then return baseHide end
    local fc = _ecmeFC[frame]
    local sid = fc and fc.spellID
    if not sid then return baseHide end
    local liveSid = sid
    if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
        liveSid = C_SpellBook.FindSpellOverrideByID(sid) or sid
    end
    -- Charge-spell test via static charge data (stable through the GCD).
    local ci = C_Spell.GetSpellCharges and C_Spell.GetSpellCharges(liveSid)
    if not (ci and (ci.maxCharges or 0) > 1) then return baseHide end
    -- "charges > 0" <=> NOT on a real (non-GCD) cooldown; the isOnGCD term is
    -- required (isActive alone is true through every post-cast GCD). Both flags
    -- clean; the secret currentCharges is never read.
    local cdInfo = C_Spell.GetSpellCooldown and C_Spell.GetSpellCooldown(liveSid)
    if not cdInfo then return baseHide end
    local onRealCd = cdInfo.isActive and not cdInfo.isOnGCD
    if not onRealCd then return true end  -- at least one charge -> hide duration
    return baseHide
end

-- Only icons with the toggle enabled live in this set, so each SPELL_UPDATE_CHARGES
-- iterates a tiny table; the event frame is created lazily on first watch.
ns._chargeCdTextWatch = ns._chargeCdTextWatch or setmetatable({}, { __mode = "k" })

-- Re-apply the countdown-number visibility for one watched charge frame from the
-- current charge state. Self-unwatches when the setting is off or the frame lost
-- its spell, so the set drains itself (mirrors EvalMaxStacksFrame).
local function EvalChargeCdTextFrame(frame, fd)
    local fcw = _ecmeFC[frame]
    local sidw = fcw and fcw.spellID
    local bkw = fcw and fcw.barKey
    local cd = (fd and fd.cooldown) or frame.Cooldown
    if not sidw or not bkw or not cd or not cd.SetHideCountdownNumbers then
        ns._chargeCdTextWatch[frame] = nil
        return
    end
    local bd = barDataByKey and barDataByKey[bkw]
    local baseHide = not ns.CdmDurationTextOn(bd)
    local ssw = ResolveSpellSettings(frame, sidw, ns.GetBarSpellData(bkw))
    if not (ssw and ssw.chargeHideCdText) then
        -- Setting off: restore the bar's showCooldownText result and unwatch
        -- (per-icon showCooldownText exists only on buff bars, which never
        -- enable this charge toggle, so the bar value is right).
        ns._chargeCdTextWatch[frame] = nil
        -- Through the resolver, not raw: returns baseHide unchanged but still
        -- honours Charges/Stacks Only, so no duration flash on a no-icon bar.
        cd:SetHideCountdownNumbers(ns.CdmShouldHideCountdown(frame, baseHide))
        return
    end
    cd:SetHideCountdownNumbers(ns.CdmShouldHideCountdown(frame, baseHide))
end

local function WatchChargeCdTextFrame(frame, fd)
    ns._chargeCdTextWatch[frame] = fd
    if not ns._chargeCdTextEventFrame then
        local ef = ns.TakeShell()
        ef:RegisterEvent("SPELL_UPDATE_CHARGES")
        ef:SetScript("OnEvent", function()
            for f, d in pairs(ns._chargeCdTextWatch) do
                EvalChargeCdTextFrame(f, d)
            end
        end)
        ns._chargeCdTextEventFrame = ef
    end
end

-- Called from RefreshCDMIconAppearance (login + settings changes) so a charge
-- spell at max (no recharge text, never fires the swipe hook) still gets watched
-- for the moment it dips below max. Early-outs on non-charge icons; once watched
-- SPELL_UPDATE_CHARGES keeps it current. Self-cleans when the setting is off.
function ns.WatchChargeCdTextIfEnabled(frame)
    if not frame then return end
    local fd = hookFrameData[frame]
    if not fd then return end
    local fcw = _ecmeFC[frame]
    local sidw = fcw and fcw.spellID
    local bkw = fcw and fcw.barKey
    if not (sidw and bkw) then return end
    local liveSid = sidw
    if C_SpellBook and C_SpellBook.FindSpellOverrideByID then liveSid = C_SpellBook.FindSpellOverrideByID(sidw) or sidw end
    local ci = C_Spell.GetSpellCharges and C_Spell.GetSpellCharges(liveSid)
    local isCharge = ci ~= nil and (ci.maxCharges or 0) > 1
    local ssw = isCharge and ResolveSpellSettings(frame, sidw, ns.GetBarSpellData(bkw)) or nil
    if ssw and ssw.chargeHideCdText then
        ns._cdmAnyChargeHideCdText = true
        WatchChargeCdTextFrame(frame, fd)
        EvalChargeCdTextFrame(frame, fd)
    elseif ns._chargeCdTextWatch[frame] then
        ns._chargeCdTextWatch[frame] = nil
        EvalChargeCdTextFrame(frame, fd)
    end
end

-------------------------------------------------------------------------------
--  "Hide Text at 0 Stacks" (bar-level, cd/utility bars): hide the charge counter
--  (frame.ChargeCount.Current) while a charge spell is genuinely OUT of charges
--  instead of showing a 0. The count IS the alpha: SetAlpha clamps to [0,1]
--  engine-side, so alpha := currentCharges hides at exactly 0 and shows at 1+
--  with no comparison, and SetAlpha accepts secret numbers (SecretArguments
--  AllowedWhenTainted), so the same write runs in and out of instanced combat
--  (secret count written through, memo dirtied, never stored/compared). The
--  clean-flag inference "real non-GCD cooldown = zero charges" is NOT universal
--  -- Roll-class wiring and talent-granted charges on cooldown spells like Feint
--  / Survival of the Fittest keep the main cooldown record active while charges
--  are banked -- so it's unused here; CdmShouldHideCountdown still uses it,
--  harmlessly showing the duration where it could hide it. Driven by the same
--  SPELL_UPDATE_CHARGES edge as the other charge features (lazy shell, self-
--  draining watch set, zero cost for non-users). Alpha not Hide: the engine
--  rewrites the counter's TEXT on charge changes but never its alpha.
-------------------------------------------------------------------------------
ns._zeroChargeTextWatch = ns._zeroChargeTextWatch or setmetatable({}, { __mode = "k" })

-- Paint-the-delta memo: SetAlpha only on a real change. The engine rewrites the
-- counter's TEXT but never its alpha, so the stamp stays truthful.
local function ZctSetAlpha(fd, fs, a)
    if fd._zctAlpha ~= a then
        fd._zctAlpha = a
        fs:SetAlpha(a)
    end
end

-- Reagent spells (Vanish/Flash Powder): Blizzard puts the reagent count on this
-- counter, so the bar's Show Item Count (Never / Out of Combat) hides it here.
-- Only for a spell without charges: Blizzard shows a charge spell's charges on
-- the counter instead, which stay (and the zero-charge watch, which handles only
-- charge spells, never asks this). The cheap consumable test runs first.
local _zctInCombat = false
do
    local CI = ns._internals
    CI.inCombatSetters[#CI.inCombatSetters + 1] = function(v) _zctInCombat = v end
end
local function ReagentCountHidden(sid, bd)
    if not bd or (bd.showItemCount ~= false and not (bd.itemCountOOC and _zctInCombat)) then
        return false
    end
    if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
        sid = C_SpellBook.FindSpellOverrideByID(sid) or sid
    end
    if not (C_Spell.IsConsumableSpell and C_Spell.IsConsumableSpell(sid)) then return false end
    local ci = C_Spell.GetSpellCharges and C_Spell.GetSpellCharges(sid)
    return not (ci and (ci.maxCharges or 0) > 1)
end

local function EvalZeroChargeTextFrame(frame, fd)
    local fs = frame.ChargeCount and frame.ChargeCount.Current
    local fcz = _ecmeFC[frame]
    local sidz = fcz and fcz.spellID
    local bkz = fcz and fcz.barKey
    if not fs or not sidz or not bkz then
        ns._zeroChargeTextWatch[frame] = nil
        if fs then ZctSetAlpha(fd, fs, 1) end
        return
    end
    -- Per-spell "Hide Charge Text" (cd-state menu): a STATIC hide riding this
    -- feature's alpha channel and memo, so the two can never fight over the
    -- counter. It outranks the zero-charge logic; charge events land here and
    -- simply keep the 0.
    local sss = ns._ResolveCdmSS and ns._ResolveCdmSS(frame)
    if sss and sss.hideChargeText then
        ZctSetAlpha(fd, fs, 0)
        return
    end
    local bd = barDataByKey and barDataByKey[bkz]
    if not (bd and bd.hideZeroChargeText) then
        ns._zeroChargeTextWatch[frame] = nil
        ZctSetAlpha(fd, fs, 1)
        return
    end
    local liveSid = sidz
    if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
        liveSid = C_SpellBook.FindSpellOverrideByID(sidz) or sidz
    end
    local ci = C_Spell.GetSpellCharges and C_Spell.GetSpellCharges(liveSid)
    if not (ci and (ci.maxCharges or 0) > 1) then
        -- Not a charge spell (talent changed since enrollment): restore and
        -- unwatch; the appearance pass re-enrolls if charge-ness returns, which
        -- keeps the per-event set charge-spells-only.
        ns._zeroChargeTextWatch[frame] = nil
        ZctSetAlpha(fd, fs, 1)
        return
    end
    -- Alpha := currentCharges (see header). Secret count: same write, memo dirtied.
    local cc = ci.currentCharges
    -- issecretvalue FIRST, and type() rather than == nil for the missing case.
    -- currentCharges is secret whenever cooldowns are restricted (combat,
    -- encounter, challenge mode, PvP match), and comparing a secret to nil is
    -- the exact operation this addon's own secret rules forbid. Ordering the
    -- nil "belt" ahead of the guard made the belt the hazard: a throw here
    -- aborts the eval with the alpha still 0, so the counter stays HIDDEN until
    -- the next SPELL_UPDATE_CHARGES -- which for a charge spell that just
    -- refilled is a whole recharge away. That is the reported "0 -> 1 hides the
    -- stack count temporarily". The throw also kills the pairs() loop in the
    -- event handler, so every other watched icon stops updating with it.
    if issecretvalue and issecretvalue(cc) then
        fd._zctAlpha = nil
        -- 12.2 CHANGE [SetAlpha asks for the Color capability]: the count itself
        -- is refused there.
        if EllesmereUI.IS_122 == true then
            fs:SetAlpha(EllesmereUI.CountAlpha(cc))
        else
            fs:SetAlpha(cc)
        end
    elseif type(cc) ~= "number" then
        ZctSetAlpha(fd, fs, 1)
    else
        ZctSetAlpha(fd, fs, cc > 1 and 1 or cc)
    end
end

function ns.WatchZeroChargeTextIfEnabled(frame)
    if not frame then return end
    local fd = hookFrameData[frame]
    if not fd then return end
    local fcz = _ecmeFC[frame]
    local sidz = fcz and fcz.spellID
    local bkz = fcz and fcz.barKey
    -- Per-spell "Hide Charge Text": static, so this appearance-pass call is
    -- its whole driver -- no event watch needed. A frame the bar feature has
    -- watched keeps its enrollment; the eval's own short-circuit holds the 0.
    if sidz and bkz then
        local sss = ns._ResolveCdmSS and ns._ResolveCdmSS(frame)
        if sss and sss.hideChargeText then
            local fsh = frame.ChargeCount and frame.ChargeCount.Current
            if fsh then ZctSetAlpha(fd, fsh, 0) end
            return
        end
    end
    local bd = bkz and barDataByKey and barDataByKey[bkz]
    if sidz and ReagentCountHidden(sidz, bd) then
        local fsh = frame.ChargeCount and frame.ChargeCount.Current
        if fsh then ZctSetAlpha(fd, fsh, 0) end
        return
    end
    if bd and bd.hideZeroChargeText and sidz then
        -- Enroll CHARGE SPELLS ONLY: non-charge icons would be pure identity
        -- work per event. Talent swaps re-run this via the appearance pass; the
        -- eval self-unwatches the other direction.
        local liveSid = sidz
        if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
            liveSid = C_SpellBook.FindSpellOverrideByID(sidz) or sidz
        end
        local ci = C_Spell.GetSpellCharges and C_Spell.GetSpellCharges(liveSid)
        if not (ci and (ci.maxCharges or 0) > 1) then
            if ns._zeroChargeTextWatch[frame] then
                EvalZeroChargeTextFrame(frame, fd)
            else
                -- Not watched: undo a reagent / Hide Charge Text zero (memoized).
                local fsn = frame.ChargeCount and frame.ChargeCount.Current
                if fsn then ZctSetAlpha(fd, fsn, 1) end
            end
            return
        end
        if not ns._zeroChargeTextEventFrame then
            local ef = ns.TakeShell()
            ef:RegisterEvent("SPELL_UPDATE_CHARGES")
            ef:SetScript("OnEvent", function()
                for f, d in pairs(ns._zeroChargeTextWatch) do
                    EvalZeroChargeTextFrame(f, d)
                end
            end)
            ns._zeroChargeTextEventFrame = ef
        end
        ns._zeroChargeTextWatch[frame] = fd
        EvalZeroChargeTextFrame(frame, fd)
    elseif ns._zeroChargeTextWatch[frame] then
        -- Setting off: the eval's off-branch unwatches + restores alpha.
        EvalZeroChargeTextFrame(frame, fd)
    else
        -- Hide Charge Text just turned off with no watch left to restore for
        -- it: put the counter back. Memoized, so a neither-feature icon pays
        -- one SetAlpha(1) ever.
        local fsr = frame.ChargeCount and frame.ChargeCount.Current
        if fsr then ZctSetAlpha(fd, fsr, 1) end
    end
end

-------------------------------------------------------------------------------
--  Charge counter on SPELL_UPDATE_CHARGES. Blizzard_CooldownViewer does not
--  register the event, so a proc that hands charges to a chargeless spell
--  reaches the icon only at its next RefreshData, seconds later. Mirrors
--  RefreshSpellChargeInfo's charge branch (maxCharges > 1, NeverSecret) from
--  the frame's own GetSpellChargeInfo; SetText takes a secret count. Not
--  routed through RefreshSpellChargeInfo: SetCachedChargeValues compares
--  currentCharges, secret while cooldowns are restricted. Show() is
--  unconditional because the counter's shown aspect is secret once Blizzard
--  set it from a secret cast count. Frames this wrote are hidden again when
--  maxCharges drops back; the rest stays with Blizzard. No payload.
-------------------------------------------------------------------------------
do
    local wrote = setmetatable({}, { __mode = "k" })

    local function WriteChargeCount(frame)
        local cc = frame.ChargeCount
        local fs = cc and cc.Current
        if not fs then return end
        local ci = CdmChargeInfoFor(frame, nil)
        if ci and (ci.maxCharges or 0) > 1 then
            fs:SetText(ci.currentCharges)
            cc:Show()
            wrote[frame] = true
        elseif wrote[frame] then
            wrote[frame] = nil
            cc:Hide()
        end
    end

    local ef = ns.TakeShell()
    ef:RegisterEvent("SPELL_UPDATE_CHARGES")
    ef:SetScript("OnEvent", function()
        if IsCDMSettingsOpen() then return end
        for vi = 1, 2 do
            local viewer = GetViewerFrame(vi)
            local pool = viewer and viewer.itemFramePool
            if pool and pool.EnumerateActive then
                for frame in pool:EnumerateActive() do
                    WriteChargeCount(frame)
                end
            end
        end
    end)
end

-------------------------------------------------------------------------------
--  Cooldown State Effect -- charge-aware readiness for Hidden (CD Ready)
--  For a CHARGE spell "CD Ready" must mean AT MAX CHARGES, not "a charge in
--  hand": GetSpellCooldown().isActive is false with a charge left, so a plain
--  read calls a recharging spell "ready" and the icon vanishes mid-recharge --
--  exactly the countdown this mode exists to watch. Read the recharge flag
--  instead (GetSpellCharges().isActive: true from the first spent charge until
--  the last refills, the clean Max Stacks Glow signal); maxCharges > 1 is the
--  charge-spell test (stable through the GCD, unlike HasVisualDataSource_Charges);
--  non-charge spells keep the caller's cooldown read. Secret currentCharges
--  never read. Per-spell "+ Stay Hidden While Charges Remain"
--  (ss.chargeHideUntilSpent) opts back into "hidden only once fully spent".
--  Deliberately NOT used by other cd-state effects: those answer "can I press
--  this?" (Hidden/Lower Alpha On CD suppress the uncastable, ready-glows
--  highlight the castable) and a charge spell down one stack IS castable --
--  Hidden (CD Ready) is the only mode tracking the countdown.
-------------------------------------------------------------------------------
-- Real cooldown (not the global cooldown) from a GetSpellCooldown read taken
-- outside the SPELL_UPDATE_COOLDOWN response, where Blizzard's API notes say
-- the GCD flag cannot be trusted: as a GCD swipe ends, Blizzard's
-- OnCooldownDone repaints the icon while the lockout can still read active
-- with that flag already clear. Blizzard's viewer keeps the GCD flag it read
-- at its last refresh on the item (frame.isOnGCD, copied from the same
-- never-secret field), and OnCooldownDone only repaints, so a GCD it saw stays
-- a GCD here. The flag counts only while frame.wasSetFromCooldown says the
-- spell's cooldown drew the item: Blizzard skips the write otherwise (charges,
-- suppressed cooldown categories) and leaves an old value behind. Our own
-- frames carry neither field, so the live read alone decides there.
function ns.CdmOnRealCD(frame, info)
    if not (info and info.isActive) or info.isOnGCD then return false end
    return not (frame and frame.wasSetFromCooldown == true and frame.isOnGCD == true)
end

function ns.CdmCdStateReady(liveSid, onCD, hideUntilSpent)
    if hideUntilSpent then return not onCD end
    local ci = C_Spell.GetSpellCharges and C_Spell.GetSpellCharges(liveSid)
    if ci and (ci.maxCharges or 0) > 1 then return not ci.isActive end
    return not onCD
end

-- Hidden Until Usable: the spell counts as unavailable while it cannot be used
-- for any reason but missing power, so a reactive spell (Overpower, Victory
-- Rush, Execute) shows once its proc or condition is up, tinted by Blizzard
-- while rage / energy / mana is short, and power ticks never flip the answer.
-- IsSpellUsable returns plain booleans on every client. requirePower (a Bar
-- Glow's Require Resource) counts missing power as unavailable too.
--
-- ns.CdmIsSpellUsable is the game's answer, except for a spell the game reads
-- usable while it can do nothing: WoW Forever's Fire Nova with no Fire totem
-- down (EUI_CDM_ForeverFireNova.lua defines ns.CdmTotemBlocked; nil on every
-- other client and class). The module's usability reads of a cooldown spell
-- go through it.
function ns.CdmIsSpellUsable(liveSid)
    local blocked = ns.CdmTotemBlocked
    if blocked and blocked(liveSid) then return false, false end
    return C_Spell.IsSpellUsable(liveSid)
end

function ns.CdmSpellNotUsable(liveSid, requirePower)
    local usable, noPower = ns.CdmIsSpellUsable(liveSid)
    if requirePower then return not usable end
    return not (usable or noPower)
end

-- Hidden Until Castable: missing power counts as unusable too.
function ns.CdmSpellNotCastable(liveSid)
    return ns.CdmSpellNotUsable(liveSid, true)
end

-- Hidden Outside Form/Stance: the spell's form requirement line, which Blizzard
-- draws red while the current form or stance does not meet it. That answer
-- changes only with the form, so it is kept per spell and form ID: once a pair
-- is read, a form change costs a table lookup. A spell whose tooltip names no
-- form is outside its form while shapeshifted when the game says it cannot be
-- cast now for a reason other than power, asked live, provided it could be
-- cast when last seen in caster form: a warrior (never in caster form) and a
-- spell waiting on a proc never hide this way. A druid caster spell reads
-- usable in a form, since casting it drops the form, so a rule per spell
-- (CasterRule) decides it instead: the forms it cannot be cast in, and the
-- talents and auras that permit it there. A pair whose tooltip cannot be
-- read (not loaded yet, or secret in combat) is decided by the spell's rule,
-- or shows its icon when there is none, and is read again only at the next
-- form change or combat end (ns.CdmRetryUnreadForms), never per evaluation;
-- a talent change clears the table (ScheduleTalentRebuild).
do
    local outside = {}   -- [spellID][formID] -> true (red form line), false (met), NO_LINE or UNREAD
    local casterOK = {}  -- [spellID] -> castable (power aside) when last seen in caster form
    local procSeen = {}  -- [spellID] -> its rule's answer when last evaluated in a form the rule covers
    local UNREAD, NO_LINE = "unread", "noline"
    local unreadN = 0
    -- Read nil-safe: a client without these enums falls back to the text path
    local LINE_TYPES = Enum.TooltipDataLineType or {}
    local REQ_TYPES = Enum.TooltipDataUsageRequirementType or {}
    local LINE_REQ, LINE_NONE, REQ_FORM = LINE_TYPES.UsageRequirement, LINE_TYPES.None, REQ_TYPES.ShapeshiftForm
    local TEMPLATES = { SPELL_REQUIRED_FORM, SPELL_REQUIRED_FORM_NOSPACE }
    local formNames, formCount  -- the player's form names, read when the count changes
    local casterRules, procAuras  -- built on a druid's first ask (CasterRule)
    local known, exists = {}, {}  -- [spellID] -> IsSpellKnown / DoesSpellExist answer, or UNREAD
    local auraState = {}  -- [aura] -> on the player; read once per change (ProcActive)
    -- [auraInstanceID] -> exception aura, recorded when one is seen on the
    -- player. Kept past its removal (instance IDs are not reused) until the
    -- next form change or combat end, so every caller probing that UNIT_AURA
    -- sees the removal.
    local procIIDs = {}
    local blindBy = {}  -- [caller] -> its icons already show the answer for unreadable auras

    -- Tooltip data can come back as secret tables, and indexing one throws
    local function Readable(t)
        return not issecretvalue(t) and type(t) == "table" and (not canaccesstable or canaccesstable(t))
    end

    -- A druid caster spell's rule (nil for other spells and classes). forms:
    -- the forms it cannot be cast in. talents / formTalents[form]: known
    -- spells that permit it in all of them / in that form. procs: [aura] =
    -- the talent that grants the aura, or false for an item or set bonus
    -- (counted while the client has the aura); while one is up the spell is
    -- permitted. Each client lists its own spell IDs.
    local function CasterRule(sid)
        if not _isDruid then return nil end
        if not casterRules then
            local function Forms(...)
                local set = {}
                for i = 1, select("#", ...) do set[select(i, ...)] = true end
                return set
            end
            local function Add(rule, ids)
                for i = 1, #ids do casterRules[ids[i]] = rule end
            end
            -- Form IDs (GetShapeshiftFormID): Dire Bear is WoW Forever's, and
            -- Moonkin Form is 31 for Balance, 35 from the class talents.
            local CAT, TRAVEL, AQUATIC, BEAR, DIRE_BEAR = 1, 3, 4, 5, 8
            local SWIFT_FLIGHT, FLIGHT, MOONKIN, MOONKIN_CLASS = 27, 29, 31, 35
            local beasts = Forms(CAT, TRAVEL, AQUATIC, BEAR, DIRE_BEAR, SWIFT_FLIGHT, FLIGHT)
            local heal = { forms = Forms(CAT, TRAVEL, AQUATIC, BEAR, DIRE_BEAR, SWIFT_FLIGHT, FLIGHT,
                MOONKIN, MOONKIN_CLASS) }
            local caster = { forms = beasts }  -- castable in Moonkin Form
            casterRules = {}
            if EllesmereUI.IS_FOREVER == true then
                -- No talent permits these in a form; set bonuses and an item do
                Add(heal, { 740, 8918, 9862, 9863 })  -- Tranquility
                Add(heal, { 774, 1058, 1430, 2090, 2091, 3627, 8910, 9839, 9840, 9841, 25299 })  -- Rejuvenation
                Add(heal, { 8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858 })  -- Regrowth
                Add(heal, { 5185, 5186, 5187, 5188, 5189, 6778, 8903, 9758, 9888, 9889, 25297 })  -- Healing Touch
                Add(heal, { 18562, 17116, 408124, 408247 })  -- Swiftmend, Nature's Swiftness, Lifebloom, Nourish
                Add(caster, { 339, 1062, 5195, 5196, 9852, 9853 })  -- Entangling Roots
                Add(caster, { 8921, 8924, 8925, 8926, 8927, 8928, 8929, 9833, 9834, 9835 })  -- Moonfire
                Add(caster, { 5570, 24974, 24975, 24976, 24977 })  -- Insect Swarm
                Add(caster, { 437138, 1237948, 1237949, 1237950, 1237951 })  -- Revive
                Add(caster, { 2782, 2893, 8946 })  -- Remove Curse, Abolish Poison, Cure Poison
                Add(caster, { 18960, 417148 })  -- Teleport: Moonglade, Efflorescence
                local mark = EllesmereUI.FOREVER_BUFF_FAMILIES.mark
                Add(caster, mark.single)  -- Mark of the Wild
                Add(caster, mark.group)   -- Gift of the Wild
                -- 456325 T1 Guardian 2P, 1232896 Staff of the Glade, 1301005 T1
                -- Guardian 3P, 467206 T2 Restoration 6P (in Moonkin Form)
                casterRules[29166] = { forms = beasts, procs = { [456325] = false, [1232896] = false } }  -- Innervate
                Add({ forms = beasts, procs = { [456325] = false, [1232896] = false, [1301005] = false } },
                    { 20484, 20739, 20742, 20747, 20748 })  -- Rebirth
                Add({ forms = heal.forms, procs = { [467206] = false } }, { 408120, 1238214, 1238215 })  -- Wild Growth
            else
                -- Spec passives: Feline Adept (Feral) in Cat, Ursine Adept (Guardian) in Bear
                local FELINE_ADEPT, URSINE_ADEPT = 300349, 300346
                local SWIFTNESS = 132158  -- Nature's Swiftness: the talent and its aura
                Add(heal, { 740, 774, 18562, 33763, 48438 })  -- Tranquility, Rejuvenation, Swiftmend, Lifebloom, Wild Growth
                Add(heal, { 145205, 102342 })  -- Efflorescence, Ironbark
                Add(caster, { 18960, 193753, 473909, 474750 })  -- Teleport: Moonglade, Dreamwalk, Ancient of Lore, Symbiotic Relationship
                Add({ forms = Forms(CAT, TRAVEL, AQUATIC, BEAR, SWIFT_FLIGHT, FLIGHT, MOONKIN) },
                    { 50769, 212040 })  -- Revive, Revitalize
                Add({ forms = beasts, formTalents = { [CAT] = { FELINE_ADEPT }, [BEAR] = { URSINE_ADEPT } } },
                    { 2782, 440015, 88423, 29166 })  -- Remove Corruption (both), Nature's Cure, Innervate
                -- 69369 Predatory Swiftness (talent 16974), 372152 Dream of Cenarius (talent 372119).
                -- overlay: Predatory Swiftness lights the spell, so while the auras
                -- cannot be read (combat) its proc highlight decides (CasterOutside).
                casterRules[8936] = { forms = beasts, overlay = true,
                    procs = { [SWIFTNESS] = SWIFTNESS, [69369] = 16974, [372152] = 372119 } }  -- Regrowth
                casterRules[339] = { forms = beasts, talents = { 202226 }, overlay = true,
                    procs = { [SWIFTNESS] = SWIFTNESS, [69369] = 16974 } }  -- Entangling Roots; 202226 Entangling Claws
                -- Lunar Inspiration (Feral) in Cat; Celestial Guardian (Balance PvP talent) in Bear
                Add({ forms = beasts, formTalents = { [CAT] = { 155580 }, [BEAR] = { URSINE_ADEPT, 233754 } } },
                    { 8921, 155625 })  -- Moonfire
                casterRules[20484] = { forms = beasts, formTalents = { [BEAR] = { URSINE_ADEPT } },
                    procs = { [SWIFTNESS] = SWIFTNESS } }  -- Rebirth
            end
            procAuras = {}
            for _, rule in pairs(casterRules) do
                if rule.procs then
                    for aura in pairs(rule.procs) do procAuras[aura] = true end
                end
            end
        end
        return casterRules[sid]
    end

    -- IsSpellKnown, kept until a talent change (ns.CdmWipeFormCache)
    local function Knows(id)
        local v = known[id]
        if v == nil then
            v = C_SpellBook.IsSpellKnown(id)
            if issecretvalue(v) or type(v) ~= "boolean" then v = UNREAD end
            known[id] = v
        end
        return v
    end

    -- Whether this player can gain an exception aura: its talent is known, or
    -- for an item or set bonus (no talent) the client has the aura at all.
    local function CanProc(aura, talent)
        if talent then return Knows(talent) end
        local v = exists[aura]
        if v == nil then
            v = C_Spell.DoesSpellExist(aura)
            if issecretvalue(v) or type(v) ~= "boolean" then v = UNREAD end
            exists[aura] = v
        end
        return v
    end

    -- Whether an exception aura is on the player: nil while auras are secret
    -- (not kept, so it is asked again once they read); otherwise read once,
    -- then again after the UNIT_AURA probe (ns.CdmFormAuraEdge) drops it.
    local function ProcActive(aura)
        local v = auraState[aura]
        if v == nil then
            local allSecret, spellSecret = C_Secrets.ShouldAurasBeSecret(), C_Secrets.ShouldSpellAuraBeSecret(aura)
            if issecretvalue(allSecret) or issecretvalue(spellSecret) or allSecret ~= false or spellSecret ~= false then
                return nil
            end
            v = UNREAD
            local ok, data = pcall(C_UnitAuras.GetPlayerAuraBySpellID, aura)
            if ok and not issecretvalue(data) then
                if data == nil then
                    v = false
                elseif Readable(data) then
                    v = true
                    -- Recorded so the probe sees it go
                    local iid = data.auraInstanceID
                    if iid ~= nil and not issecretvalue(iid) then procIIDs[iid] = aura end
                end
            end
            auraState[aura] = v
        end
        if v ~= UNREAD then return v end
    end

    -- Whether a spell's answer can change within a form: its rule has an
    -- exception aura this player can gain.
    function ns.CdmFormNeedsAura(sid)
        if not _isDruid or issecretvalue(sid) or type(sid) ~= "number" or sid <= 0 then return false end
        local override = C_SpellBook.FindSpellOverrideByID(sid)
        if issecretvalue(override) then return false end
        if type(override) == "number" and override > 0 then sid = override end
        local rule = CasterRule(sid)
        if rule and rule.procs then
            for aura, talent in pairs(rule.procs) do
                if CanProc(aura, talent) ~= false then return true end
            end
        end
        return false
    end

    local function InvalidateFormAuras()
        wipe(auraState)
        wipe(procIIDs)
        wipe(blindBy)
    end

    -- A player UNIT_AURA in an unchanged form, for a caller (who) with icons
    -- whose rules hang on exception auras: true when one came or went (its
    -- answer is read again at the next evaluation) or the payload cannot
    -- tell. While auras are secret a caller gets one true, so its icons take
    -- the answer for unreadable auras (shown), and one more once they read.
    function ns.CdmFormAuraEdge(updateInfo, who)
        if not procAuras then return false end
        local s = C_Secrets.ShouldAurasBeSecret()
        if issecretvalue(s) or s ~= false then
            if next(auraState) ~= nil then wipe(auraState) end
            if blindBy[who] then return false end
            blindBy[who] = true
            return true
        end
        if blindBy[who] then
            blindBy[who] = nil
            return true
        end
        if not Readable(updateInfo) then
            wipe(auraState)
            return true
        end
        local full = updateInfo.isFullUpdate
        if issecretvalue(full) or full then
            wipe(auraState)
            wipe(procIIDs)
            return true
        end
        local hit = false
        local added = updateInfo.addedAuras
        if Readable(added) then
            for i = 1, #added do
                local aura = added[i]
                if Readable(aura) then
                    local id = aura.spellId
                    if not issecretvalue(id) and procAuras[id] then
                        auraState[id] = nil
                        local iid = aura.auraInstanceID
                        if iid ~= nil and not issecretvalue(iid) then procIIDs[iid] = id end
                        hit = true
                    end
                end
            end
        end
        local removed = updateInfo.removedAuraInstanceIDs
        if Readable(removed) then
            for i = 1, #removed do
                local iid = removed[i]
                local id = not issecretvalue(iid) and procIIDs[iid]
                if id then
                    auraState[id] = nil
                    hit = true
                end
            end
        end
        return hit
    end

    function ns.CdmCurrentFormID()
        local form = GetShapeshiftFormID()
        if issecretvalue(form) then return nil end
        -- Empty: the shared read finds a WoW Forever druid's Cat Form (never
        -- handed a secret ID, which it could not test).
        if form == nil then form = EllesmereUI.ShapeshiftFormID() end
        if form == nil then return 0 end
        if type(form) == "number" then return form end
    end

    -- Any of these spells known (one that cannot be read counts)
    local function Permits(spells)
        if spells then
            for i = 1, #spells do
                if Knows(spells[i]) ~= false then return true end
            end
        end
        return false
    end

    -- The rule's answer for this form: true when the spell cannot be cast
    -- here now. An exception that cannot be read permits it, except on a rule
    -- whose proc lights the spell (rule.overlay): there the spell's proc
    -- highlight, readable in combat too, decides.
    local function CasterOutside(rule, form, sid)
        if not rule.forms[form] then return false end
        if Permits(rule.talents) or (rule.formTalents and Permits(rule.formTalents[form])) then return false end
        local uncertain = false
        if rule.procs then
            for aura, talent in pairs(rule.procs) do
                local can = CanProc(aura, talent)
                if can == UNREAD then uncertain = true
                elseif can then
                    local active = ProcActive(aura)
                    if active then return false end
                    if active == nil then uncertain = true end
                end
            end
        end
        if uncertain and rule.overlay then
            local lit = C_SpellActivationOverlay.IsSpellOverlayed(sid)
            if not issecretvalue(lit) and type(lit) == "boolean" then return not lit end
        end
        return not uncertain
    end

    -- The player's forms changed: a line that named none of the old ones may
    -- name a new one
    local function DropNoLine()
        for _, row in pairs(outside) do
            for form, v in pairs(row) do
                if v == NO_LINE then row[form] = nil end
            end
        end
    end

    -- Text test for a line not typed as a shapeshift requirement: it names one
    -- of the player's forms (an untyped line must also read as the localized
    -- "Requires %s").
    local function NamesForm(text, typed)
        if not typed then
            local fits = false
            for i = 1, 2 do
                local tpl = TEMPLATES[i]
                local at = type(tpl) == "string" and tpl:find("%s", 1, true)
                if at then
                    local pre, suf = tpl:sub(1, at - 1), tpl:sub(at + 2)
                    if text:sub(1, #pre) == pre and text:sub(#text - #suf + 1) == suf then fits = true end
                end
            end
            if not fits then return false end
        end
        local n = GetNumShapeshiftForms()
        if issecretvalue(n) or type(n) ~= "number" then return nil end
        if n ~= formCount then
            local names = {}
            for i = 1, n do
                local _, _, _, formSid = GetShapeshiftFormInfo(i)
                if issecretvalue(formSid) or type(formSid) ~= "number" or formSid <= 0 then return nil end
                local name = C_Spell.GetSpellName(formSid)
                if issecretvalue(name) or type(name) ~= "string" or name == "" then return nil end
                names[#names + 1] = name
            end
            if formCount then DropNoLine() end
            formNames, formCount = names, n
        end
        for i = 1, #formNames do
            if text:find(formNames[i], 1, true) then return true end
        end
        return false
    end

    -- true / false from the form line, NO_LINE when no line names a form, or
    -- nil when the answer cannot be read. A form line is typed as a shapeshift
    -- requirement or, whatever its type, names one of the player's forms (an
    -- untyped one as "Requires %s"). A line that cannot be read is skipped, so
    -- the form line further down still decides; only when no line decides and
    -- one was unreadable is the answer unknown.
    local function Read(sid)
        local data = C_TooltipInfo.GetSpellByID(sid)
        if not Readable(data) then return nil end
        local lines = data.lines
        if not Readable(lines) or #lines == 0 then return nil end
        local unread = false
        for i = 1, #lines do
            local line = lines[i]
            local ok, t, req = Readable(line)
            if ok then t, req = line.type, line.requirementType end
            if not ok or issecretvalue(t) or issecretvalue(req) then
                unread = true
            else
                local isForm = req ~= nil and req == REQ_FORM
                if not isForm and (t == LINE_REQ or t == LINE_NONE or t == nil) then
                    local text = line.leftText
                    if issecretvalue(text) then
                        unread = true
                    elseif type(text) == "string" then
                        isForm = NamesForm(text, LINE_REQ ~= nil and t == LINE_REQ)
                        if isForm == nil then unread = true end
                    end
                end
                if isForm then
                    local c = line.leftColor
                    if not Readable(c) then return nil end
                    local r, g, b = c.r, c.g, c.b
                    if issecretvalue(r) or issecretvalue(g) or issecretvalue(b)
                        or type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return nil end
                    return r >= 0.9 and g <= 0.2 and b <= 0.2
                end
            end
        end
        if unread then return nil end
        return NO_LINE
    end

    function ns.CdmSpellOutsideForm(sid)
        if issecretvalue(sid) or type(sid) ~= "number" or sid <= 0 then return false end
        local form = ns.CdmCurrentFormID()
        if form == nil then return false end
        local rule = CasterRule(sid)
        local casterOutside = rule and CasterOutside(rule, form, sid)
        if rule and rule.procs and rule.forms[form] and procSeen[sid] ~= casterOutside then
            -- An exception aura coming or going can recolor the form line
            procSeen[sid] = casterOutside
            local row = outside[sid]
            if row then
                for key, v in pairs(row) do
                    if v == true or v == false then row[key] = nil end
                end
            end
        end
        local row = outside[sid]
        local v = row and row[form]
        if v == nil then
            if not row then row = {}; outside[sid] = row end
            v = Read(sid)
            if v == nil then
                v = UNREAD
                unreadN = unreadN + 1
            end
            row[form] = v
        end
        if v ~= NO_LINE and v ~= UNREAD then return v == true end
        if rule then return casterOutside end
        if v == UNREAD then return false end
        if form == 0 then
            casterOK[sid] = not ns.CdmSpellNotUsable(sid)
            return false
        end
        return casterOK[sid] == true and ns.CdmSpellNotUsable(sid)
    end

    -- A form change or combat end: answers that could not be read are read again
    function ns.CdmRetryUnreadForms()
        InvalidateFormAuras()
        for id, v in pairs(known) do if v == UNREAD then known[id] = nil end end
        for id, v in pairs(exists) do if v == UNREAD then exists[id] = nil end end
        local n = GetNumShapeshiftForms()
        if formCount and not issecretvalue(n) and n ~= formCount then
            formCount = nil  -- the names are read again
            DropNoLine()
        end
        if unreadN == 0 then return end
        unreadN = 0
        for _, row in pairs(outside) do
            for form, v in pairs(row) do
                if v == UNREAD then row[form] = nil end
            end
        end
    end

    function ns.CdmWipeFormCache()
        wipe(outside)
        wipe(casterOK)
        wipe(procSeen)
        wipe(known)
        wipe(exists)
        InvalidateFormAuras()
        unreadN, formCount = 0, nil
        -- A talent can teach or drop an exception: who needs auras is decided again
        ns.CdmFormWatchStale()
        if ns.FakeActive_SyncFormAuraRules then ns.FakeActive_SyncFormAuraRules() end
    end
end

-- Deferred cd-state evaluator for the hide / lower-alpha modes, shared by the
-- SetDesaturated hook (every cooldown transition) and the charge watch below.
-- Deferred one frame because SetDesaturated fires inside Blizzard's secure CDM
-- chain where GetSpellCooldown can briefly disagree with Blizzard's own
-- evaluation (charge spells report isActive with charges left, GCD tail races).
-- The OnUpdate script is installed ONCE per frame object: the hook fires per
-- repaint, so per-arm work stays plain field writes, never closure creation.
local function ArmCdStateEval(frame, fd, cse, cseShift, lowAlpha, hideUntilSpent, usable, form, stance, stanceOnly, power)
    local pending = fd._cdStatePending
    if not pending then
        pending = CreateFrame("Frame")
        pending:Hide()
        fd._cdStatePending = pending
        pending:SetScript("OnUpdate", function(self)
            self:Hide()
            local fc3 = _ecmeFC[frame]
            local sid3 = fc3 and fc3.spellID
            local bk3 = fc3 and fc3.barKey
            if not sid3 or not bk3 then return end
            -- Stance Bar: hidden on (or off) a stance bar page whatever the
            -- cooldown, with its own Shift Icons choice.
            if self.stance then
                local sHide, sShift = ns.CdmStanceBarHidden(self.stance)
                if sHide or self.stanceOnly then
                    frame:SetAlpha(sHide and 0 or ns.IconShownAlpha(fc3))
                    fc3._cdStateHidden = sHide
                    if ns.SetCdStateShiftHidden then
                        ns.SetCdStateShiftHidden(fc3, sHide and sShift)
                    end
                    return
                end
            end
            local liveSid = sid3
            if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
                liveSid = C_SpellBook.FindSpellOverrideByID(sid3) or sid3
            end
            local onCD
            -- Hidden Outside Form/Stance arrives as Hidden (On CD) with the form
            -- flag: only the form decides, so the cooldown is never read. Hidden
            -- Until Usable arrives with the usable flag: an unusable spell hides
            -- whatever its cooldown, so that read is skipped.
            if self.form then
                onCD = ns.CdmSpellOutsideForm(liveSid)
            elseif self.usable and ns.CdmSpellNotUsable(liveSid, self.power) then
                onCD = true
            else
                onCD = ns.CdmOnRealCD(frame, C_Spell.GetSpellCooldown(liveSid))
            end
            local myCse = self.cse
            -- No record handed in: an overflow icon follows the bar it is drawn on.
            local baseA = ns.IconShownAlpha(fc3)
            if myCse == "lowerAlphaOnCD" then
                -- Lowered (not hidden): reuse _cdStateHidden as the "cd-state
                -- owns this alpha" flag so the opacity appliers leave the lowered
                -- value alone. A visibility-hidden bar (baseA 0) stays 0 either way.
                frame:SetAlpha(baseA == 0 and 0
                    or (onCD and (self.lowAlpha or 0.5) or baseA))
                if fc3 then
                    fc3._cdStateHidden = onCD or false
                    if ns.SetCdStateShiftHidden then
                        ns.SetCdStateShiftHidden(fc3, false)
                    end
                end
            else
                local hide
                if myCse == "hiddenOnCD" then
                    hide = onCD
                else
                    -- Hidden (CD Ready): on a charge spell "ready" is max
                    -- charges, so the icon keeps tracking the recharge.
                    hide = ns.CdmCdStateReady(liveSid, onCD, self.hideUntilSpent)
                end
                frame:SetAlpha(hide and 0 or baseA)
                if fc3 then
                    fc3._cdStateHidden = hide or false
                    if ns.SetCdStateShiftHidden then
                        ns.SetCdStateShiftHidden(fc3, self.shift and hide or false)
                    end
                end
            end
        end)
    end
    -- All captured at arm time (settings, not volatile state); only
    -- lowerAlphaOnCD reads lowAlpha, only the CD-Ready modes read hideUntilSpent.
    pending.cse = cse
    pending.lowAlpha = lowAlpha
    pending.shift = cseShift
    pending.hideUntilSpent = hideUntilSpent
    pending.usable = usable
    pending.power = power
    pending.form = form
    pending.stance = stance
    pending.stanceOnly = stanceOnly
    pending:Show()
end

-------------------------------------------------------------------------------
--  Hidden (CD Ready) on charge spells: refill-edge coverage
--  The mode's SetDesaturated driver fires when a charge is SPENT but NOT when
--  the last charge REFILLS to max -- the gap SPELL_UPDATE_CHARGES closes (both
--  charge transitions, nothing else, far cheaper than SPELL_UPDATE_COOLDOWN).
--  Without it a topped-off charge spell stays visible forever: at max charges
--  nothing repaints the icon. Only icons running the mode on a charge spell
--  enter the set, and it self-drains (eval unwatches dead effects/spells).
-------------------------------------------------------------------------------
ns._cdStateChargeWatch = ns._cdStateChargeWatch or setmetatable({}, { __mode = "k" })

local function EvalCdStateChargeFrame(frame, fd)
    local fcw = _ecmeFC[frame]
    local sidw = fcw and fcw.spellID
    local bkw = fcw and fcw.barKey
    if not sidw or not bkw then
        ns._cdStateChargeWatch[frame] = nil
        return
    end
    local ssw = ResolveSpellSettings(frame, sidw, ns.GetBarSpellData(bkw))
    local csew = ns.CdStateHideOf(ssw, frame)
    if csew ~= "hiddenReady" and csew ~= "hiddenReadyShift" then
        -- Effect changed or cleared: the desat hook owns every other mode.
        ns._cdStateChargeWatch[frame] = nil
        return
    end
    ArmCdStateEval(frame, fd, "hiddenReady", csew == "hiddenReadyShift",
        nil, ssw.chargeHideUntilSpent, nil, nil, ns.CdmStanceBarOf(ssw, frame))
end

-- Register an icon whose resolved effect is Hidden (CD Ready) (callers check)
-- when its spell has charges; non-charge spells never enter the set, their real
-- CD-end edge fires the desat hook. Called from that hook (on spell rebinding)
-- and RefreshCDMIconAppearance.
function ns.WatchCdStateChargeIfEnabled(frame)
    local fd = hookFrameData[frame]
    if not fd then return end
    local fcw = _ecmeFC[frame]
    local sidw = fcw and fcw.spellID
    if not sidw then return end
    local liveSid = sidw
    if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
        liveSid = C_SpellBook.FindSpellOverrideByID(sidw) or sidw
    end
    -- Charge-spell test via static charge data (stable through the GCD).
    local ci = C_Spell.GetSpellCharges and C_Spell.GetSpellCharges(liveSid)
    if not (ci and (ci.maxCharges or 0) > 1) then
        ns._cdStateChargeWatch[frame] = nil
        return
    end
    ns._cdStateChargeWatch[frame] = fd
    if not ns._cdStateChargeEventFrame then
        local ef = ns.TakeShell()
        ef:RegisterEvent("SPELL_UPDATE_CHARGES")
        ef:SetScript("OnEvent", function()
            for f, d in pairs(ns._cdStateChargeWatch) do
                EvalCdStateChargeFrame(f, d)
            end
        end)
        ns._cdStateChargeEventFrame = ef
    end
end

-------------------------------------------------------------------------------
--  Hidden Until Usable and Hidden Outside Form/Stance: their edges
--  Both run as Hidden (On CD) with a flag (ns.CD_STATE_HIDE), so their
--  cooldown edges ride the SetDesaturated hook like every hidden mode. A proc
--  (Overpower after a dodge, Victory Rush after a kill) changes only
--  usability, which Blizzard's own icons follow through SPELL_UPDATE_USABLE;
--  a form or stance change fires UPDATE_SHAPESHIFT_FORM (with combat end,
--  which retries form answers that were secret). A druid exception aura
--  (Predatory Swiftness, Nature's Swiftness) changes an answer within a form:
--  the player's UNIT_AURA payload shows one coming or going, and only then
--  do the icons whose rules hang on it re-evaluate (a proc highlight coming
--  or going too, which decides while auras are secret). Each event is registered
--  only while an icon runs its mode; a burst folds into one pass on the next
--  frame, which re-resolves each watched icon (an icon whose mode, spell or
--  owner changed leaves the set) and re-arms the shared evaluator. The set
--  drains itself, and an event unregisters once no icon needs it.
--  Hidden Until Castable also hangs on the player's power, which moves on
--  every frame while a resource regenerates or decays: its events only ask the
--  castable icons, once a frame, and the pass re-arms the ones whose answer
--  flipped.
-------------------------------------------------------------------------------
do
    local watch = setmetatable({}, { __mode = "k" })  -- icon frame -> the spell ID it was watched with
    local eventFrame, flushFrame
    local usableOn, formOn, auraOn, stanceOn, unitAuraOn, shapeshiftOn = false, false, false, false, false, false
    -- Hidden Until Castable: icon frame -> its last "cannot cast" answer, and
    -- the icons whose answer flipped since the last pass.
    local powerWatch = setmetatable({}, { __mode = "k" })
    local powerDue = setmetatable({}, { __mode = "k" })
    local powerOn = false
    local flushedForm  -- the form ID the last full or aura pass evaluated

    -- Whether the icon's live spell cannot be cast now, power included (nil: no spell).
    local function NotCastable(frame)
        local fc = _ecmeFC[frame]
        local sid = fc and fc.spellID
        if not sid then return nil end
        if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
            sid = C_SpellBook.FindSpellOverrideByID(sid) or sid
        end
        return ns.CdmSpellNotCastable(sid)
    end

    local function SyncEvents(usable, form, aura, stance, power)
        power = power == true
        if power ~= powerOn then
            powerOn = power
            -- Every power type (rage, energy, mana, runic power, combo points...);
            -- a Death Knight's runes come back through RUNE_POWER_UPDATE.
            if power then
                eventFrame:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
                eventFrame:RegisterEvent("RUNE_POWER_UPDATE")
            else
                eventFrame:UnregisterEvent("UNIT_POWER_FREQUENT")
                eventFrame:UnregisterEvent("RUNE_POWER_UPDATE")
            end
        end
        stance = stance == true
        if stance ~= stanceOn then
            stanceOn = stance
            -- A stance bar page change; Prowl pages on stealth within Cat Form.
            if stance then
                eventFrame:RegisterEvent("UPDATE_BONUS_ACTIONBAR")
                eventFrame:RegisterEvent("UPDATE_STEALTH")
            else
                eventFrame:UnregisterEvent("UPDATE_BONUS_ACTIONBAR")
                eventFrame:UnregisterEvent("UPDATE_STEALTH")
            end
        end
        aura = aura == true
        if aura ~= auraOn then
            -- A proc highlight coming or going decides an overlay rule while
            -- its auras cannot be read (CasterOutside).
            if aura then
                eventFrame:RegisterEvent("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW")
                eventFrame:RegisterEvent("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE")
            else
                eventFrame:UnregisterEvent("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW")
                eventFrame:UnregisterEvent("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE")
            end
        end
        auraOn = aura
        if usable ~= usableOn then
            usableOn = usable
            if usable then eventFrame:RegisterEvent("SPELL_UPDATE_USABLE")
            else eventFrame:UnregisterEvent("SPELL_UPDATE_USABLE") end
        end
        if form ~= formOn then
            formOn = form
            -- Combat end too: it retries form answers that were secret in combat.
            -- And the player's auras: a powershift (re-entering the form you are
            -- in) fires the form event as the form drops but none as it comes
            -- back, the same gap that leaves Blizzard's action bar on its caster
            -- page; the form's own aura returning still fires UNIT_AURA. In an
            -- unchanged form only an exception aura counts, while auraOn.
            if form then
                eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
            else
                eventFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
            end
        end
        -- A form change: Hidden Outside Form/Stance, and the stance bar (a
        -- druid's Humanoid Form, and forms with no page, turn no page).
        local shapeshift = form or stanceOn
        if shapeshift ~= shapeshiftOn then
            shapeshiftOn = shapeshift
            if shapeshift then eventFrame:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
            else eventFrame:UnregisterEvent("UPDATE_SHAPESHIFT_FORM") end
        end
        -- The stance bar too, for a WoW Forever druid (ns.CdmStanceBarFormAura).
        local unitAura = form or (stanceOn and ns.CdmStanceBarFormAura == true)
        if unitAura ~= unitAuraOn then
            unitAuraOn = unitAura
            if unitAura then eventFrame:RegisterUnitEvent("UNIT_AURA", "player")
            else eventFrame:UnregisterEvent("UNIT_AURA") end
        end
    end

    -- What was queued decides who is re-armed: a form, usability or stance bar
    -- edge (full) every icon, an exception aura edge (aura) the icons whose
    -- rules hang on one, a power event (power) the icons whose answer flipped.
    local function Flush(self)
        self:Hide()
        local full, auraQ, powerQ = self.full, self.aura, self.power
        self.full, self.aura, self.power = nil, nil, nil
        if not (full or auraQ or powerQ) then full = true end
        if powerQ then
            -- One probe a frame, however many power events came.
            local flipped
            for f, was in pairs(powerWatch) do
                local now = NotCastable(f)
                if now ~= nil and now ~= was then
                    powerWatch[f] = now
                    powerDue[f] = true
                    flipped = true
                end
            end
            if not (full or auraQ or flipped) then return end
        end
        if full or auraQ then flushedForm = ns.CdmCurrentFormID() end
        local usable, form, aura, stanceAny, power = false, false, false, false, false
        for frame in pairs(watch) do
            local fd = hookFrameData[frame]
            local fc = _ecmeFC[frame]
            local sid = fc and fc.spellID
            local bk = fc and fc.barKey
            local m, ss, cse, stance
            -- Same ownership guards as the SetDesaturated hook.
            if fd and sid and bk and bk:sub(1, 7) ~= "__ghost" and bk ~= ns.FOCUSKICK_BAR_KEY
               and not (ns.PresetHasCdState and ns.PresetHasCdState(frame)) then
                ss = ResolveSpellSettings(frame, sid, false)
                cse = ns.CdStateHideOf(ss, frame)
                m = cse and ns.CD_STATE_HIDE[cse]
                stance = ns.CdmStanceBarOf(ss, frame)
            end
            if (m and (m.usable or m.form)) or stance then
                watch[frame] = sid
                local needsAura
                if m and m.power then
                    power = true
                    -- a power pass asked it above
                    if not powerQ or powerWatch[frame] == nil then
                        powerWatch[frame] = NotCastable(frame)
                    end
                else
                    powerWatch[frame] = nil
                end
                if m then
                    usable = usable or m.usable == true
                    form = form or m.form == true
                    needsAura = m.form and ns.CdmFormNeedsAura(sid)
                    aura = aura or needsAura == true
                end
                stanceAny = stanceAny or stance ~= nil
                if full or (auraQ and needsAura) or powerDue[frame] then
                    if stance then
                        -- The icon's whole hide: its own mode beside the stance bar
                        -- (Hidden (On CD) with the cooldown never read when alone).
                        local base, shift, us, fo, only = "hiddenOnCD", nil, nil, nil, true
                        if m then
                            base, shift, us, fo, only = m.base, m.shift, m.usable, m.form, false
                        elseif cse == "lowerAlphaOnCD" then
                            base, only = cse, false
                        end
                        ArmCdStateEval(frame, fd, base, shift, (ss and ss.cdStateLowerAlpha) or 0.5,
                            ss and ss.chargeHideUntilSpent, us, fo, stance, only, m and m.power)
                    else
                        ArmCdStateEval(frame, fd, m.base, m.shift, nil, nil, m.usable, m.form, nil, nil, m.power)
                    end
                end
            else
                watch[frame] = nil
                powerWatch[frame] = nil
            end
        end
        if powerQ then wipe(powerDue) end
        SyncEvents(usable, form, aura, stanceAny, power)
    end

    -- Called wherever the mode is resolved for an icon (SetDesaturated hook,
    -- RefreshCDMIconAppearance); form = the icon runs Hidden Outside
    -- Form/Stance. Table reads only, once the icon is watched with its spell.
    function ns.WatchCdUsable(frame, form, stance, usable, power)
        local fc = _ecmeFC[frame]
        local sid = fc and fc.spellID
        local was = watch[frame]
        -- usable: the icon also runs Hidden Until Usable (implied by a plain call)
        local needUsable = usable or (not form and not stance)
        if was ~= nil and was == sid and (not form or formOn) and (not stance or stanceOn)
            and (not needUsable or usableOn) and (not power or powerWatch[frame] ~= nil) then return end
        watch[frame] = sid or true
        if power then powerWatch[frame] = NotCastable(frame) or false end
        if not eventFrame then
            flushFrame = ns.TakeShell()
            flushFrame:Hide()
            flushFrame:SetScript("OnUpdate", Flush)
            eventFrame = ns.TakeShell()
            eventFrame:SetScript("OnEvent", function(_, event, _, updateInfo)
                if event == "UNIT_POWER_FREQUENT" or event == "RUNE_POWER_UPDATE" then
                    -- Hidden Until Castable: its icons are asked on the next frame (Flush).
                    flushFrame.power = true
                    flushFrame:Show()
                    return
                end
                local overlay = event == "SPELL_ACTIVATION_OVERLAY_GLOW_SHOW"
                    or event == "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE"
                local auraOnly = overlay or (event == "UNIT_AURA" and ns.CdmCurrentFormID() == flushedForm)
                if overlay then
                    -- Only the icons whose rules hang on exception auras re-read
                elseif auraOnly then
                    -- Same form: only an exception aura coming or going counts
                    if not (auraOn and ns.CdmFormAuraEdge(updateInfo, "watch")) then return end
                elseif event ~= "SPELL_UPDATE_USABLE" and event ~= "UPDATE_BONUS_ACTIONBAR"
                    and event ~= "UPDATE_STEALTH" then
                    ns.CdmRetryUnreadForms()
                end
                -- A queued form/usability edge keeps its full pass.
                if auraOnly then flushFrame.aura = true else flushFrame.full = true end
                flushFrame:Show()
            end)
        end
        local needsAura = form and ns.CdmFormNeedsAura(sid)
        SyncEvents(usableOn or needUsable == true, formOn or form == true, auraOn or needsAura == true,
            stanceOn or stance == true, powerOn or power == true)
    end

    -- A talent change can teach or drop an exception: each watched icon
    -- decides its aura need again on its next pass (ns.CdmWipeFormCache).
    function ns.CdmFormWatchStale()
        for frame in pairs(watch) do watch[frame] = true end
    end

    -- A usability edge the game sends no event for (WoW Forever's Fire Nova as
    -- its Fire totem comes or goes, EUI_CDM_ForeverFireNova.lua): one full
    -- pass, as SPELL_UPDATE_USABLE queues, while an icon runs a usable mode,
    -- and one pass of the watched Resource Aware ready glows.
    function ns.CdmUsableEdge()
        if ns.QueueCDGlowResourceCheck then ns.QueueCDGlowResourceCheck() end
        if not (flushFrame and usableOn) then return end
        flushFrame.full = true
        flushFrame:Show()
    end
end

-------------------------------------------------------------------------------
--  Swiftmend brightness: Blizzard dims the icon via SetVertexColor when
--  Efflorescence / HoTs drop. Hook the icon texture once to force bright.
--  Recursion guard only -- never compare incoming args (secret values).
--  Retried on EVERY DecorateFrame call: spell-ID resolution can miss on a
--  frame's first pass (cooldownID not yet assigned) and a decorated-flag early
--  return would make that permanent. Free: non-Druids skip on the cached class
--  check, a frame still on its Swiftmend cooldown on one compare.
--  Pooled items move to other spells and the hook stays, so fd._smCdID keeps the
--  cooldownID that was Swiftmend and every write compares it with the frame's own:
--  a plain field, readable while the spell is not. It is kept when the frame moves
--  on: Blizzard can hand the cooldown back without a DecorateFrame pass.
-------------------------------------------------------------------------------
local SWIFTMEND_SID = 18562
local _smHookedFrames = {}
local function SwiftmendEnabled()
    return not EllesmereUIDB or EllesmereUIDB.brightenSwiftmend ~= false
end
local function TryHookSwiftmend(frame, fd)
    if not _isDruid then return end
    local cdID = frame.cooldownID
    if not cdID or fd._smCdID == cdID then return end
    local iconWidget = fd.tex
    if not iconWidget then return end
    local dispSID, baseSID = ResolveFrameSpellID(frame)
    if dispSID and issecretvalue(dispSID) then dispSID = nil end
    if baseSID and issecretvalue(baseSID) then baseSID = nil end
    if baseSID ~= SWIFTMEND_SID and dispSID ~= SWIFTMEND_SID then return end
    fd._smCdID = cdID
    if not fd._smVCHooked then
        fd._smVCHooked = true
        _smHookedFrames[#_smHookedFrames + 1] = frame
        local smGuard = false
        hooksecurefunc(iconWidget, "SetVertexColor", function()
            if smGuard or frame.cooldownID ~= fd._smCdID then return end
            if not SwiftmendEnabled() then return end
            smGuard = true
            iconWidget:SetVertexColor(1, 1, 1)
            smGuard = false
        end)
    end
    if SwiftmendEnabled() then iconWidget:SetVertexColor(1, 1, 1) end
end

-------------------------------------------------------------------------------
--  Ignore Resource Cost (per spell, cd/utility icons): Blizzard tints a viewer
--  icon through SetVertexColor on every usability change -- blue while the
--  spell is short on its resource, grey while unusable for another reason, red
--  out of range. With the setting on only the resource tint goes: a post-hook
--  on the icon texture repaints full color whenever IsSpellUsable reports
--  insufficient power (a plain boolean on every client), through
--  SetVertexColorFromBoolean on Blizzard's own out-of-range flag, so red still
--  wins and a secret range answer in instanced content needs no Lua test.
--  Nothing is hooked or read until some spell uses the setting
--  (ns._cdmAnyNoResourceTint), and an icon is hooked only on a pass that finds
--  its own spell using it: DecorateFrame on every (re)claim, the appearance
--  refresh after a settings change and the swipe hook's gate run this again
--  for an icon that gets such a spell later. Turning it off repaints
--  Blizzard's tint once from the reads its RefreshIconColor makes, never by
--  calling that insecurely.
-------------------------------------------------------------------------------
local RES_WHITE = CreateColor(1, 1, 1, 1)
local resRed, resPower, resGrey
local function ResColors()
    if not resRed then
        local C = CooldownViewerConstants
        resRed = (C and C.ITEM_NOT_IN_RANGE_COLOR) or CreateColor(0.64, 0.15, 0.15, 1)
        resPower = (C and C.ITEM_NOT_ENOUGH_MANA_COLOR) or CreateColor(0.5, 0.5, 1, 1)
        resGrey = (C and C.ITEM_NOT_USABLE_COLOR) or CreateColor(0.4, 0.4, 0.4, 1)
    end
    return resRed, resPower, resGrey
end

-- Paints `base`, or Blizzard's red while its out-of-range flag is set.
local function PaintIconTint(frame, fd, tex, base)
    local red = ResColors()
    local oor = frame.spellOutOfRange
    fd._resTintBusy = true
    if type(oor) == "boolean" and tex.SetVertexColorFromBoolean then
        tex:SetVertexColorFromBoolean(oor, red, base)
    else
        tex:SetVertexColor(base:GetRGBA())
    end
    fd._resTintBusy = false
end

local function ApplyResourceTint(frame, fd, fromBlizzard)
    if not ns._cdmAnyNoResourceTint then return end
    fd = fd or hookFrameData[frame]
    local tex = fd and fd.tex
    if not tex or fd._isBuffViewerFrame then return end
    -- Our own frames paint their tint themselves (ns.PaintCustomSpellTint).
    if ns.CdmIsInjectedFrame and ns.CdmIsInjectedFrame(frame) then return end
    local fc = _ecmeFC[frame]
    local sid = fc and fc.spellID
    if not sid or not (fc and fc.barKey) then return end
    local ss = ResolveSpellSettings(frame, sid, false)
    local want = ss and ss.noResourceTint
    if not want and not fd._resTintOn then return end
    -- Hooked only once the icon's own spell uses the setting (a lit tint
    -- means the hook is already in).
    if not fd._resTintHooked then
        fd._resTintHooked = true
        hooksecurefunc(tex, "SetVertexColor", function()
            if fd._resTintBusy then return end
            ApplyResourceTint(frame, fd, true)
        end)
    end
    local liveSid = sid
    if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
        liveSid = C_SpellBook.FindSpellOverrideByID(sid) or sid
    end
    local usable, noPower = ns.CdmIsSpellUsable(liveSid)
    if issecretvalue and (issecretvalue(usable) or issecretvalue(noPower)) then return end
    if want then
        if noPower then
            PaintIconTint(frame, fd, tex, RES_WHITE)
            fd._resTintOn = true
        else
            -- Not short on power: Blizzard's own tint stands.
            fd._resTintOn = nil
        end
    elseif fd._resTintOn then
        fd._resTintOn = nil
        -- A Blizzard write that just landed already holds its own tint.
        if fromBlizzard then return end
        local _, power, grey = ResColors()
        PaintIconTint(frame, fd, tex, usable and RES_WHITE or (noPower and power or grey))
    end
end
ns.CdmApplyResourceTint = ApplyResourceTint

-------------------------------------------------------------------------------
--  A spell the game reads usable while it can do nothing (ns.CdmTotemBlocked:
--  WoW Forever's Fire Nova with no Fire totem down). Blizzard's tint
--  (RefreshIconColor) asks the game alone and draws the icon ready, so the
--  icon texture gets a post-hook (ns.CdmTotemTintHook, once per icon, from
--  EUI_CDM_ForeverFireNova.lua's placement pass) that paints Blizzard's grey
--  over every write while the spell is blocked, Blizzard's red still winning
--  out of range. ns.CdmTotemTintPaint paints the icon again when the answer
--  flips: grey, or Blizzard's own rule (then Ignore Resource Cost's). WoW
--  Forever only, so never on 12.2's refusing items. Our own frames paint
--  theirs (ns.PaintCustomSpellTint, through ns.CdmIsSpellUsable).
-------------------------------------------------------------------------------
local function TotemTintSid(frame)
    local fc = _ecmeFC[frame]
    local sid = fc and fc.spellID
    if not sid then return nil end
    if C_SpellBook and C_SpellBook.FindSpellOverrideByID then
        sid = C_SpellBook.FindSpellOverrideByID(sid) or sid
    end
    return sid
end

local function PaintTotemTint(frame, fd, tex, base)
    fd._totemTintBusy = true
    PaintIconTint(frame, fd, tex, base)
    fd._totemTintBusy = false
end

-- Returns true when this call installed the hook (the caller paints once).
function ns.CdmTotemTintHook(frame)
    local fd = hookFrameData[frame]
    local tex = fd and fd.tex
    if not tex or fd._totemTintHooked or fd._isBuffViewerFrame then return false end
    fd._totemTintHooked = true
    -- Pooled items move to other spells: the spell is read at every write.
    hooksecurefunc(tex, "SetVertexColor", function()
        if fd._totemTintBusy then return end
        local blocked, sid = ns.CdmTotemBlocked, TotemTintSid(frame)
        if blocked and sid and blocked(sid) then
            local _, _, grey = ResColors()
            PaintTotemTint(frame, fd, tex, grey)
        end
    end)
    return true
end

-- ns.CdmTotemGated(spellID): the spell is one the rule can block (same file).
function ns.CdmTotemTintPaint(frame)
    local fd = hookFrameData[frame]
    local tex = fd and fd.tex
    local blocked, gated, sid = ns.CdmTotemBlocked, ns.CdmTotemGated, TotemTintSid(frame)
    if not (tex and fd._totemTintHooked and blocked and gated and sid and gated(sid)) then return end
    local _, power, grey = ResColors()
    if blocked(sid) then
        PaintTotemTint(frame, fd, tex, grey)
        return
    end
    local usable, noPower = C_Spell.IsSpellUsable(sid)
    if issecretvalue and (issecretvalue(usable) or issecretvalue(noPower)) then return end
    PaintTotemTint(frame, fd, tex, usable and RES_WHITE or (noPower and power or grey))
    ApplyResourceTint(frame, fd)
end


-------------------------------------------------------------------------------
--  Per-spell Custom Icon
--  Stamp the configured replacement icon (texture fileID) over the icon texture,
--  from DecorateFrame on every (re)claim and from a per-frame
--  RefreshSpellTexture post-hook (installed on first gated visit), so it
--  survives every Blizzard repaint AND spell transforms: RefreshSpellTexture is
--  the ONLY writer of a viewer item's icon texture (every item type's
--  RefreshData + SPELL_UPDATE_ICON), and the settings resolver matches the
--  stored key against the frame's full identity set. Purely per-spell, never
--  written to bar tiers. Gated on ns._cdmAnyCustomIcon (one boolean, no hooks
--  installed for non-users). Clear/restore: when the setting is removed the last
--  stamped frame (fd._customIconOn) restores its real icon once via
--  C_Spell.GetSpellTexture (base id; API resolves live overrides, next
--  RefreshData corrects aura/link nuance). NEVER call the frame's own
--  RefreshSpellTexture for this -- running Blizzard mixin code from insecure
--  context can write tainted values into the frame's table.
-------------------------------------------------------------------------------
local function ApplyCustomIcon(frame, fd)
    if not ns._cdmAnyCustomIcon then return end
    fd = fd or hookFrameData[frame]
    local tex = fd and fd.tex
    if not tex then return end
    -- Per-frame re-assert hook. Must hook the frame INSTANCE: leaf-mixin functions are
    -- COPIED onto each item frame at creation, so a hooksecurefunc on the mixin table
    -- never fires for frames that predate the install (the custom icon then reverts on
    -- every cast, RefreshData repainting the real icon). Same per-frame pattern as the
    -- SetDesaturated hooks. Injected/own frames have no RefreshSpellTexture and skip it
    -- (nothing Blizzard-side repaints them; the claim-path stamps suffice).
    if not fd._ciHooked and frame.RefreshSpellTexture then
        fd._ciHooked = true
        hooksecurefunc(frame, "RefreshSpellTexture", ApplyCustomIcon)
    end
    local ss = ns._ResolveCdmSS(frame)
    local ci = ss and ss.customIcon
    if type(ci) == "number" and ci > 0 then
        tex:SetTexture(ci)
        fd._customIconOn = true
    elseif fd._customIconOn then
        -- Restore ONLY with a resolvable identity: a nil sid means the identity
        -- cache is transiently empty (bar-rebuild mid-login), not that the user
        -- cleared the setting, so keep the flag armed for the next pass.
        local fc = _ecmeFC[frame]
        local sid = fc and (fc.resolvedSid or fc.spellID)
        if type(sid) == "number" and not (issecretvalue and issecretvalue(sid))
           and sid > 0 and C_Spell and C_Spell.GetSpellTexture then
            fd._customIconOn = nil
            local real = C_Spell.GetSpellTexture(sid)
            if real then tex:SetTexture(real) end
        end
    end
end
ns.ApplyCustomIcon = ApplyCustomIcon

-------------------------------------------------------------------------------
--  Icon-art suppression (two bar settings, one machine)
--    buff-family bars: "Only Show Numbers"            -> barData.onlyShowNumbers
--    cd/utility bars:  "Charges/Stacks Only (No Icon)" -> barData.chargesOnly
--  Both hide icon texture, background, square border, shape ring, Blizzard
--  debuff border, swipe and recharge edge; they differ only in the countdown:
--  Only Show Numbers leaves it to the normal Duration Text settings (bar toggle
--  + per-icon overrides; off = stacks-only), Charges/Stacks Only forces it OFF.
--  Swipe, edge and countdown have writers that re-assert between our passes, so
--  each is gated at its own choke point: the SetDrawSwipe hook and
--  ApplyCdmChargeStyle (owner of ApplyCdmEdge) read _osnOn; the resolver every
--  countdown writer funnels through, ns.CdmShouldHideCountdown, reads
--  _osnHideText. Every hide is REGION-level, never frame alpha: frame.ChargeCount
--  / frame.Applications are siblings of the icon (on container-Icon frames the
--  stack text is at Icon.Applications), so frame:SetAlpha(0)/Icon:SetAlpha(0)
--  would take the counters with it; fd.tex is already resolved to the leaf
--  texture by DecorateFrame's GetTexture descent. Applied from DecorateFrame on
--  every (re)claim and re-asserted at the end of RefreshCDMIconAppearance's
--  per-icon pass (which re-applies borders/shapes and would otherwise undo the
--  hides). Hides are alpha/shown/flag based with regions staying live, so
--  turning the setting off restores one-shot via fd._osnOn (pooled frames
--  moving to a bar without the setting restore the same way); normal style
--  passes re-assert the rest. Cost when off: one field read per call.
-------------------------------------------------------------------------------
local function ApplyOnlyNumbers(frame, fd, barData)
    if not barData then return end
    fd = fd or hookFrameData[frame]
    local osn = barData.onlyShowNumbers
    if osn or barData.chargesOnly then
        -- Set BEFORE the swipe/edge writes: the per-frame SetDrawSwipe/
        -- SetDrawEdge hooks force defaults for non-charge frames and read _osnOn
        -- to stand down (buff frames early-out on _isBuffViewerFrame and never
        -- reach that hook, which is why cd/utility needed the gate).
        -- _osnHideText tells ns.CdmShouldHideCountdown the duration is
        -- suppressed; every countdown writer resolves through it.
        if fd then
            fd._osnOn = true
            fd._osnHideText = (not osn) or nil
        end
        local tex = (fd and fd.tex) or frame._tex
        if tex then
            tex:SetAlpha(0)
            -- Hide() too, load-bearing on cd/utility: Texture SetAlpha and
            -- SetVertexColor share ONE alpha slot on this client, and the
            -- resource-dim pass writes a 3-arg SetVertexColor on injected
            -- custom-spell icons, resetting alpha to 1 and popping the art back.
            -- Shown-state is an independent channel no color writer can touch,
            -- and nothing in the addon Shows an icon texture.
            tex:Hide()
        end
        local bg = (fd and fd.bg) or frame._bg
        if bg then bg:SetAlpha(0) end
        if fd and fd.borderFrame then
            EllesmereUI.PP.HideBorder(fd.borderFrame)
            local bdFrame = EllesmereUI._bdBorderData and EllesmereUI._bdBorderData[fd.borderFrame]
            if bdFrame then bdFrame:Hide() end
        end
        local ifc = _ecmeFC[frame]
        if ifc and ifc.shapeBorder then ifc.shapeBorder:SetAlpha(0) end
        -- Blizzard Style ring goes with the art (the custom-aura buttons hide theirs too).
        if ifc and ifc.blizzHost then ifc.blizzHost:Hide() end
        if frame.DebuffBorder then frame.DebuffBorder:SetAlpha(0) end
        local cd = (fd and fd.cooldown) or frame.Cooldown or frame._cooldown
        if cd then
            if cd.SetDrawSwipe then cd:SetDrawSwipe(false) end
            -- No icon means no recharge edge either.
            if cd.SetDrawEdge then cd:SetDrawEdge(false) end
            -- Charges/Stacks Only forces the countdown OFF. The buff variant does
            -- NOT touch it: the duration follows the normal Duration Text
            -- settings, applied by the appearance pass before this re-hide tail.
            if (not osn) and cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
        end
    elseif fd and fd._osnOn then
        fd._osnOn = nil
        fd._osnHideText = nil
        local tex = fd.tex or frame._tex
        if tex then tex:SetAlpha(1); tex:Show() end
        local bg = fd.bg or frame._bg
        if bg then bg:SetAlpha(1) end
        local ifc = _ecmeFC[frame]
        if ifc and ifc.shapeBorder then ifc.shapeBorder:SetAlpha(1) end
        if ifc and ifc.blizzHost then ifc.blizzHost:Show() end
        if frame.DebuffBorder then frame.DebuffBorder:SetAlpha(1) end
        local cd = fd.cooldown or frame.Cooldown or frame._cooldown
        if cd then
            if cd.SetDrawSwipe then cd:SetDrawSwipe(true) end
            if cd.SetHideCountdownNumbers then
                cd:SetHideCountdownNumbers(
                    ns.CdmDurationHideFor(frame, ns.CdmSettingsBar(frame, barData.key), not ns.CdmDurationTextOn(barData)))
            end
        end
        -- Square border / shape ring re-apply on the next style pass
        -- (DecorateFrame / RefreshCDMIconAppearance via BuildAllCDMBars).
    end
end
ns.ApplyOnlyNumbers = ApplyOnlyNumbers

I._smHookedFrames, I.ApplyCustomIcon = _smHookedFrames, ApplyCustomIcon
I.ApplyOnlyNumbers, I.ArmCdStateEval = ApplyOnlyNumbers, ArmCdStateEval
I.SwiftmendEnabled, I.TryHookSwiftmend = SwiftmendEnabled, TryHookSwiftmend
I.ApplyResourceTint, I.NewCdExpiryWidget = ApplyResourceTint, NewCdExpiryWidget
I.broken = false
