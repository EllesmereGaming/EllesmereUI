if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_UnitFrames_Engine.lua
--
--  The unit-frame update engine: event routing and repaint scheduling for the
--  single-unit frames (player/target/focus/pet/tot/fot/boss1-5). Owns NOTHING
--  visual -- painters live in the other EUI_UnitFrames_*.lua files and are
--  registered per channel; this file decides only WHO gets painted and WHEN.
--
--  Design rules:
--  - One tracker frame per unit token, created once, events registered via
--    RegisterUnitEvent so the client filters delivery C-side. Tokens are fixed
--    for the session; nothing re-registers except an opt-in channel
--    (Engine.SetChannelOn), whose events exist only while a setting wants it.
--  - Vehicle handling is done at REGISTRATION, not remap time: the player
--    frame's tracker registers every unit event for BOTH "player" and
--    "vehicle", the pet frame's for both "pet" and "player". Painters read
--    frame._euiUnit (the live token) at paint time, so a vehicle swap needs no
--    event surgery at all. TrackerOnEvent lets only the live token's events
--    through: the other one's would repaint the frame for nothing, and their
--    paint stamp would eat the frame's own event of the same moment.
--  - targettarget/focustarget have no unit events of their own; ONE shared
--    0.5s ticker repaints them (value channels every tick, identity channels
--    only when the GUID actually changed), and the parent unit's UNIT_TARGET
--    (the target's or focus's own target changing: a mob turning on someone
--    else, a tank swap) repaints them at once, so the occupant never waits
--    out a tick. The ticker frame is hidden -- and therefore completely idle
--    -- whenever neither frame is shown.
--  - Same-frame dedupe: each (frame, channel) paint is stamped with a global
--    generation + GetTime pair; stacked triggers inside one frame collapse to
--    one paint (heal prediction adds one trailing next-frame paint for a
--    deduped repeat, see predFlush). The player's power value channel is
--    never stamped: its events only mark the frame, and one flush pass
--    paints it (see valFlush). The text channel is not stamped either: its
--    painter collapses per zone (PaintText in EUI_UnitFrames_Text.lua).
-------------------------------------------------------------------------------

local ADDON_NAME, ns = ...
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end

local issecretvalue = _G.issecretvalue
local UnitExists, UnitGUID, GetTime = UnitExists, UnitGUID, GetTime
local CreateFrame = CreateFrame

local Engine = {}
ns.Engine = Engine

-------------------------------------------------------------------------------
--  Painter registry: channel -> fn(frame, unit, event). Registered once by the
--  owning file. A channel with no painter is simply never scheduled.
-------------------------------------------------------------------------------
local painters = {}

function Engine.SetPainter(channel, fn)
    painters[channel] = fn
end

-------------------------------------------------------------------------------
--  Channel -> unit events. This mirrors the exact event set the old element
--  wiring listened to, so update timing is indistinguishable to the user.
--  (health carries connection/faction; text rides health+power+name/level;
--  absorb covers both absorb kinds; incoming heals are the opt-in healpred
--  channel, OPTIN_EVENTS below.)
-------------------------------------------------------------------------------
local CHANNEL_EVENTS = {
    -- UNIT_MAX_HEALTH_MODIFIERS_CHANGED rides health/text: modifier changes can
    -- move the value and effective max with no UNIT_HEALTH/UNIT_MAXHEALTH behind
    -- them (Blizzard's own unit frames repaint health from this event).
    health   = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_CONNECTION", "UNIT_FACTION",
                 "UNIT_MAX_HEALTH_MODIFIERS_CHANGED" },
    power    = { "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER", "UNIT_POWER_BAR_SHOW", "UNIT_POWER_BAR_HIDE", "UNIT_CONNECTION" },
    -- UNIT_AURA deliberately absent here too: absorb VALUE changes already
    -- ride the two absorb events below, so the long-form Absorb / Heal Absorb
    -- text zones only go stale on the no-event timer-expiry class -- and the
    -- armed belt's disarm edge (ns.UF_AbDisarm) recomposes text once at
    -- exactly that moment. (The "Short" variants ride the Override's
    -- _absGate lockstep instead, which the absorb channel already covers.)
    -- UNIT_TARGET: the unit's OWN target changing -- only trigger for
    -- "Name > Target" content, otherwise relies on an unrelated event
    -- (health/power tick) to happen to fire around the same time.
    text     = { "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_UPDATE", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
                 "UNIT_NAME_UPDATE", "UNIT_LEVEL", "UNIT_CONNECTION", "UNIT_FACTION",
                 "UNIT_ABSORB_AMOUNT_CHANGED", "UNIT_HEAL_ABSORB_AMOUNT_CHANGED",
                 "UNIT_MAX_HEALTH_MODIFIERS_CHANGED", "UNIT_TARGET" },
    -- (UNIT_HEAL_PREDICTION deliberately absent: the absorb painter never
    -- renders incoming heals; they are the opt-in healpred channel, whose
    -- events are registered only while a frame shows them.)
    -- UNIT_AURA deliberately absent (Blizzard parity): the timer-expiry
    -- shield with no event at all (VDH Infernal Strike field class) is
    -- covered by the armed-frames belt in the main file (ns.UF_AbArm), not
    -- by riding the chattiest event in the game. Raid Frames uses the same
    -- belt design. UNIT_HEALTH deliberately absent too: the absorb painter
    -- reads amounts/max/sizes but never current health -- the overlays are
    -- clip-anchored to the health texture edge, which the client moves for
    -- free (Blizzard's CUF needs health-driven prediction repaints only
    -- because its bars compute widths in Lua). Max range changes still ride
    -- UNIT_MAXHEALTH; the event-less shield clear rides the belt.
    absorb   = { "UNIT_MAXHEALTH",
                 "UNIT_ABSORB_AMOUNT_CHANGED", "UNIT_HEAL_ABSORB_AMOUNT_CHANGED",
                 "UNIT_MAX_HEALTH_MODIFIERS_CHANGED" },
    portrait = { "UNIT_PORTRAIT_UPDATE", "UNIT_MODEL_CHANGED", "UNIT_CONNECTION" },
}

-- Opt-in channels (Engine.SetChannelOn): not attached with the frame, routed
-- only while a setting turns them on. healpred = incoming heals: its own
-- event plus the range and heal-absorb edges that change what it draws. The
-- calculator clamps to maximum health, so current health is not an input.
-- absglow = the Blizzard Glow Line's overshield flip: whether the shield
-- exceeds missing health moves with current health too, so while a frame
-- draws the line in a placement that reads it, health changes repaint the flip.
-- powerval = the player's power value: UNIT_POWER_FREQUENT fires on every
-- power change (UNIT_POWER_UPDATE is throttled), and moves only the bar value
-- and the power text through the value flush below; the power channel keeps
-- the full paint on its own events.
local BORDER_COLOR_EVENTS = { "UNIT_FACTION", "UNIT_FLAGS", "UNIT_NAME_UPDATE", "UNIT_PORTRAIT_UPDATE", "UNIT_MODEL_CHANGED" }
local OPTIN_EVENTS = {
    healpred = { "UNIT_HEAL_PREDICTION", "UNIT_MAXHEALTH",
                 "UNIT_HEAL_ABSORB_AMOUNT_CHANGED", "UNIT_MAX_HEALTH_MODIFIERS_CHANGED" },
    absglow  = { "UNIT_HEALTH" },
    maxhp    = { "UNIT_MAX_HEALTH_MODIFIERS_CHANGED", "UNIT_MAXHEALTH" },
    powerval = { "UNIT_POWER_FREQUENT" },
    bordercolor = BORDER_COLOR_EVENTS,
    borderclassification = { "UNIT_CLASSIFICATION_CHANGED", unpack(BORDER_COLOR_EVENTS) },
    textclassification = { "UNIT_CLASSIFICATION_CHANGED" },
}

-- Events consumed by the castbar channel; routed raw (event identity matters
-- to the painter), never deduped -- a STOP and a START in one frame are both
-- real.
local CASTBAR_EVENTS = {
    "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_STOP",
    "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_INTERRUPTIBLE",
    "UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
    "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_CHANNEL_STOP",
    "UNIT_SPELLCAST_EMPOWER_START", "UNIT_SPELLCAST_EMPOWER_UPDATE", "UNIT_SPELLCAST_EMPOWER_STOP",
}

-------------------------------------------------------------------------------
--  Castbar driver. Owns the cast state machine for frame.Castbar and calls
--  the bar's Post* hooks with the same shapes the old element wiring used, so
--  every existing hook runs unchanged. The bar itself stays hidden while
--  idle, and its OnUpdate only exists to serve the time text and the
--  post-interrupt hold -- the fill animation is engine-driven through
--  SetTimerDuration (secret-safe by construction; Lua never reads the clock).
--
--  Event payload note: 12.1 delivers the cast identifier used for
--  cross-checking at the FOURTH event argument (and interrupt/empower stops
--  carry their extras before it); the positional reads below mirror the
--  field-proven live behavior exactly.
-------------------------------------------------------------------------------
do
    local UnitCastingInfo, UnitChannelInfo = UnitCastingInfo, UnitChannelInfo
    local FALLBACK_ICON = 136243

    local function ResetCastState(element)
        element.casting, element.channeling, element.empowering = nil, nil, nil
        element.notInterruptible, element.spellID, element.castID = nil, nil, nil
        element.spellName = nil
        element._craftExtra = nil
        -- Empower stage pips outlive the cast otherwise (the old element
        -- wiring hid them in its reset).
        if element.Pips then
            for _, pip in next, element.Pips do pip:Hide() end
        end
    end

    -- The time text shows tenths, so it repaints only when the shown tenth
    -- can have changed, not every frame. A readable remaining time waits
    -- exactly until its shown value rounds down to the next tenth; a secret
    -- one (another unit's cast in instanced combat) cannot be read, so it
    -- repaints on a fixed 0.05 s grid, two passes per tenth, so no tenth is
    -- skipped. _euiTimeWait is the time left until the next repaint;
    -- StartCast and UpdateCast zero it so a new or changed cast paints on
    -- its next frame.
    local floor = math.floor
    local SECRET_TIME_STEP = 0.05

    local function CastOnUpdate(self, elapsed)
        if self.casting or self.channeling or self.empowering then
            local wait = (self._euiTimeWait or 0) - elapsed
            if wait > 0 then
                self._euiTimeWait = wait
                return
            end
            -- Stay on the grid (a late frame shortens the next wait); start
            -- over after a hitch longer than one step.
            wait = wait + SECRET_TIME_STEP
            if wait <= 0 then wait = SECRET_TIME_STEP end
            if self.Time then
                local durationObject = self:GetTimerDuration()
                if durationObject then
                    local rem = durationObject:GetRemainingDuration()
                    if (self.delay or 0) ~= 0 then
                        if self.CustomDelayText then
                            self:CustomDelayText(durationObject)
                        else
                            self.Time:SetFormattedText("%.1f|cffff0000%s%.2f|r",
                                rem, self.channeling and "-" or "+", self.delay)
                        end
                    elseif self.CustomTimeText then
                        self:CustomTimeText(durationObject)
                    else
                        self.Time:SetFormattedText("%.1f", rem)
                    end
                    if not issecretvalue(rem) then
                        wait = rem - (floor(rem * 10 + 0.5) - 0.5) / 10
                    end
                end
            end
            self._euiTimeWait = wait
        elseif (self.holdTime or 0) > 0 then
            self.holdTime = self.holdTime - elapsed
        else
            ResetCastState(self)
            self:Hide()
        end
    end

    -- Full (re)derivation of the current cast: real cast-start events and
    -- every identity repaint (target swap, show, force) land here, matching
    -- the old full-update behavior on those paths.
    local function StartCast(frame, element, unit, event)
        local direction = Enum.StatusBarTimerDirection.ElapsedTime
        local duration
        local name, text, texture, startTime, endTime, isTradeSkill, _, notInterruptible, spellID, castID =
            UnitCastingInfo(unit)
        if name then
            element.casting = true
            element.channeling, element.empowering = nil, nil
            duration = UnitCastingDuration(unit)
        else
            local isEmpowered
            name, text, texture, startTime, endTime, isTradeSkill, notInterruptible, spellID, isEmpowered, _, castID =
                UnitChannelInfo(unit)
            if isEmpowered then
                element.empowering = true
                element.casting, element.channeling = nil, nil
                duration = UnitEmpoweredChannelDuration(unit)
            else
                element.channeling = true
                element.casting, element.empowering = nil, nil
                duration = UnitChannelDuration(unit)
                direction = Enum.StatusBarTimerDirection.RemainingTime
            end
        end

        if not name or (isTradeSkill and element.hideTradeSkills) then
            -- A target swap during the post-interrupt hold keeps the hold on
            -- screen; anything else clears the bar outright.
            if not (event == "PLAYER_TARGET_CHANGED" and (element.holdTime or 0) > 0) then
                ResetCastState(element)
                element:Hide()
            end
            return
        end

        -- WoW Forever reports the generic "Channeling" as a channel's display
        -- text; the spell name is the first return.
        if element.channeling and EllesmereUI.IS_FOREVER then text = name end
        text = EllesmereUI.CleanCastName(text)

        element.delay = 0
        element.holdTime = 0
        element._euiTimeWait = 0
        element.notInterruptible = notInterruptible
        element.castID = castID
        element.spellID = spellID
        element.spellName = text

        if unit == "player" then
            -- Cast clock endpoints are only readable for the player.
            element.startTime = startTime / 1000
            if element.empowering then
                element.endTime = (endTime + GetUnitEmpowerHoldAtMaxTime(unit)) / 1000
            else
                element.endTime = endTime / 1000
            end
        end

        element:SetTimerDuration(duration, element.smoothing, direction)

        if element.Icon then
            element.Icon:SetTexture(texture or FALLBACK_ICON)
        end
        if element.Spark then element.Spark:Show() end
        -- Full Craft Time (player only): batch countdown and " (n/N)" count.
        if unit == "player" and (element._fullCraft or element._craftExtra) then
            EllesmereUI.SetCraftBatch(element, element._fullCraft and element.casting and isTradeSkill,
                spellID, castID, (endTime - startTime) / 1000)
        end
        if element.Text then
            element.Text:SetText(element._craftExtra and (text .. element._craftCountSuffix) or text)
        end
        if element.Time then element.Time:SetText() end

        local safeZone = element.SafeZone
        if safeZone and unit == "player" then
            local isHoriz = element:GetOrientation() == "HORIZONTAL"
            safeZone:ClearAllPoints()
            safeZone:SetPoint(isHoriz and "TOP" or "LEFT")
            safeZone:SetPoint(isHoriz and "BOTTOM" or "RIGHT")
            if element.channeling then
                safeZone:SetPoint(element:GetReverseFill() and (isHoriz and "RIGHT" or "TOP")
                    or (isHoriz and "LEFT" or "BOTTOM"))
            else
                safeZone:SetPoint(element:GetReverseFill() and (isHoriz and "LEFT" or "BOTTOM")
                    or (isHoriz and "RIGHT" or "TOP"))
            end
            local zoneEnd = endTime
            if element.empowering then zoneEnd = zoneEnd + GetUnitEmpowerHoldAtMaxTime(unit) end
            local ratio = (select(4, GetNetStats())) / (zoneEnd - startTime)
            if ratio > 1 then ratio = 1 end
            safeZone[isHoriz and "SetWidth" or "SetHeight"](safeZone,
                element[isHoriz and "GetWidth" or "GetHeight"](element) * ratio)
        end

        -- A direct switch between two casting units gets here without a reset:
        -- the stage marks of the last one's empowered cast go first.
        for _, pip in next, element.Pips do pip:Hide() end
        if element.empowering and element.UpdatePips then
            element:UpdatePips(UnitEmpoweredStagePercentages(unit))
        end

        if element.PostCastStart then element:PostCastStart(unit) end
        element:Show()
    end

    local function UpdateCast(frame, element, unit, event, castID)
        if not element:IsShown() or not castID or element.castID ~= castID then return end
        local direction = Enum.StatusBarTimerDirection.ElapsedTime
        local duration, name, startTime, _
        if event == "UNIT_SPELLCAST_DELAYED" then
            name, _, _, startTime = UnitCastingInfo(unit)
            duration = UnitCastingDuration(unit)
        else
            name, _, _, startTime = UnitChannelInfo(unit)
            if event == "UNIT_SPELLCAST_EMPOWER_UPDATE" then
                duration = UnitEmpoweredChannelDuration(unit)
            else
                duration = UnitChannelDuration(unit)
                direction = Enum.StatusBarTimerDirection.RemainingTime
            end
        end
        if not name then return end
        if unit == "player" then
            -- Delay accumulates only for the player (readable clock).
            startTime = startTime / 1000
            local delta
            if element.channeling then
                delta = element.startTime - startTime
            else
                delta = startTime - element.startTime
            end
            if delta < 0 then delta = 0 end
            element.delay = (element.delay or 0) + delta
            -- The next pushback is measured from this one's start, so each
            -- adds only its own delay.
            element.startTime = startTime
        end
        element._euiTimeWait = 0
        element:SetTimerDuration(duration, element.smoothing, direction)
        if element.PostCastUpdate then element:PostCastUpdate(unit) end
    end

    local function StopCast(frame, element, unit, event, a, b, c)
        local castID, interruptedBy, empowerComplete
        if event == "UNIT_SPELLCAST_STOP" then
            castID = a
        elseif event == "UNIT_SPELLCAST_EMPOWER_STOP" then
            empowerComplete, interruptedBy, castID = a, b, c
        else -- UNIT_SPELLCAST_CHANNEL_STOP
            interruptedBy, castID = a, b
        end
        if not element:IsShown() or not castID or element.castID ~= castID then return end
        if element.Spark then element.Spark:Hide() end
        if interruptedBy then
            if element.Text then element.Text:SetText(INTERRUPTED) end
            element.holdTime = element.timeToHold or 0
            element:SetMinMaxValues(0, 1)
            element:SetValue(1)
            if element.PostCastInterrupted then element:PostCastInterrupted(unit, interruptedBy) end
        else
            if element.PostCastStop then element:PostCastStop(unit, empowerComplete) end
        end
        ResetCastState(element)
    end

    local function FailCast(frame, element, unit, event, a, b)
        local castID, interruptedBy
        if event == "UNIT_SPELLCAST_INTERRUPTED" then
            interruptedBy, castID = a, b
        else -- UNIT_SPELLCAST_FAILED
            castID = a
        end
        if not element:IsShown() or not castID or element.castID ~= castID then return end
        if element.Text then
            element.Text:SetText(event == "UNIT_SPELLCAST_FAILED" and FAILED or INTERRUPTED)
        end
        if element.Spark then element.Spark:Hide() end
        element.holdTime = element.timeToHold or 0
        element:SetMinMaxValues(0, 1)
        element:SetValue(1)
        if interruptedBy then
            if element.PostCastInterrupted then element:PostCastInterrupted(unit, interruptedBy) end
        else
            if element.PostCastFail then element:PostCastFail(unit) end
        end
        ResetCastState(element)
    end

    -- The castbar channel painter. Real events arrive as
    -- (frame, unit, event, eventUnit, e2, e3, e4, e5, e6): the cast
    -- identifier the handlers cross-check sits at event argument FOUR, with
    -- the interrupt/empower extras leading it -- the positions the live
    -- behavior is proven against. Identity repaints arrive with pseudo-event
    -- names and re-derive the current cast in full.
    local function CastbarPainter(frame, unit, event, _, e2, e3, e4, e5, e6)
        local element = frame.Castbar
        if not element then return end
        if not Engine.ElementOn(frame, "Castbar") then return end
        if not element._euiCastDriver then
            element._euiCastDriver = true
            -- One-time per-element state the old wiring seeded on enable:
            -- the pip registry (the module's UpdatePips indexes it, and an
            -- empower cast crashed StartCast before PostCastStart without
            -- it -- taking the icon/text/target updates down with it).
            element.Pips = element.Pips or {}
            element:SetScript("OnUpdate", CastOnUpdate)
        end
        if event == "UNIT_SPELLCAST_START"
            or event == "UNIT_SPELLCAST_CHANNEL_START"
            or event == "UNIT_SPELLCAST_EMPOWER_START" then
            StartCast(frame, element, unit, event)
        elseif event == "UNIT_SPELLCAST_DELAYED"
            or event == "UNIT_SPELLCAST_CHANNEL_UPDATE"
            or event == "UNIT_SPELLCAST_EMPOWER_UPDATE" then
            UpdateCast(frame, element, unit, event, e4)
        elseif event == "UNIT_SPELLCAST_STOP"
            or event == "UNIT_SPELLCAST_CHANNEL_STOP"
            or event == "UNIT_SPELLCAST_EMPOWER_STOP" then
            StopCast(frame, element, unit, event, e4, e5, e6)
        elseif event == "UNIT_SPELLCAST_FAILED"
            or event == "UNIT_SPELLCAST_INTERRUPTED" then
            FailCast(frame, element, unit, event, e4, e5)
        elseif event == "UNIT_SPELLCAST_INTERRUPTIBLE"
            or event == "UNIT_SPELLCAST_NOT_INTERRUPTIBLE" then
            if not element:IsShown() then return end
            element.notInterruptible = event == "UNIT_SPELLCAST_NOT_INTERRUPTIBLE"
            if element.PostCastInterruptible then element:PostCastInterruptible(unit) end
        else
            -- Pseudo-event (Show/ForceUpdate/target swap): full re-derive.
            StartCast(frame, element, unit, event)
        end
    end
    Engine.SetPainter("castbar", CastbarPainter)
end

-------------------------------------------------------------------------------
--  Attached frames + trackers
-------------------------------------------------------------------------------
local attached = {}      -- frame -> { unit = token, channels = { name, ... } }
local trackers = {}      -- primary token -> tracker frame
local unitFrames = {}    -- primary token -> frame (1:1 for our layout)

-- Which secondary token shares a frame's events (vehicle design, see header).
local SECONDARY_TOKEN = { player = "vehicle", pet = "player" }

-- Paint stamping: one generation per hardware frame is enough to collapse
-- stacked same-frame triggers without ever suppressing a later real change.
local paintGen = 0
local lastGenTime = 0

local function Bump()
    local now = GetTime()
    if now ~= lastGenTime then
        paintGen = paintGen + 1
        lastGenTime = now
    end
    return paintGen
end

-- Identity edges are never eaten by a same-frame value paint: painters may
-- skip identity-only work (the text painter's name/level zones) on value
-- events, so an identity event landing after a value paint in the same
-- hardware frame must still reach the painter (RepaintAll wipes the stamps
-- for the same reason).
local IDENTITY_EVENTS = {
    UNIT_NAME_UPDATE = true, UNIT_LEVEL = true, UNIT_CONNECTION = true, UNIT_FACTION = true,
    UNIT_CLASSIFICATION_CHANGED = true,
}

-- Heal prediction's trailing flush: a same-frame repeat can carry state the
-- first paint could not see (a heal landing and another cast starting, or a
-- cast and a heal absorb in one frame), so a deduped repeat marks the frame
-- and ONE next-frame pass repaints it from settled values. Idle while hidden.
local predPending = {}   -- frame -> true
local predFlush = CreateFrame("Frame")
predFlush:Hide()
predFlush:SetScript("OnUpdate", function(self)
    self:Hide()
    local fn = painters.healpred
    for frame in pairs(predPending) do
        predPending[frame] = nil
        if fn and frame:IsShown() then fn(frame, frame._euiUnit, "Flush") end
    end
end)

-- Power value flush (the powerval channel): a matching UNIT_POWER_FREQUENT
-- only marks its frame, and ONE pass after the frame's events have landed
-- paints each marked frame from the live value, so a burst costs one value
-- paint per rendered frame and the last change always reaches the bar. Its
-- painter has its own slot (Engine.SetValuePainter), so the stamped repaints
-- (RepaintAll) skip the channel: the full power and text paints cover it
-- there. Idle while hidden.
local valuePainter
local valPending = {}    -- frame -> true
local valFlush = CreateFrame("Frame")
valFlush:Hide()
valFlush:SetScript("OnUpdate", function(self)
    self:Hide()
    local fn = valuePainter
    for frame in pairs(valPending) do
        valPending[frame] = nil
        if fn and frame:IsShown() then fn(frame, frame._euiUnit) end
    end
end)

function Engine.SetValuePainter(fn)
    valuePainter = fn
end

local function Paint(frame, channel, event)
    local fn = painters[channel]
    if not fn then return end
    local gen = Bump()
    local stamps = frame._euiPaintStamps
    if not stamps then stamps = {}; frame._euiPaintStamps = stamps end
    -- Castbar events are never deduped: each event name is a distinct edge.
    -- The text painter collapses per zone instead (a value event repaints only
    -- the zones reading that value, so a channel stamp would eat the others).
    if channel ~= "castbar" and channel ~= "text" and not IDENTITY_EVENTS[event] then
        local key = stamps[channel]
        if key == gen then
            if channel == "healpred" then
                predPending[frame] = true
                predFlush:Show()
            end
            return
        end
        stamps[channel] = gen
        -- A painter that returns false leaves the channel open for the rest of
        -- this hardware frame: a later event of the frame still reaches it (the
        -- 2D portrait, whose art comes with UNIT_PORTRAIT_UPDATE, which can land
        -- after UNIT_MODEL_CHANGED in one frame: a shapeshift sends both).
        if fn(frame, frame._euiUnit, event) == false then stamps[channel] = key end
        return
    end
    fn(frame, frame._euiUnit, event)
end

-- Full repaint of every attached channel on one frame (identity changes:
-- target swap, vehicle flip, PEW, explicit refresh from settings code).
function Engine.RepaintAll(frame, event)
    local info = attached[frame]
    if not info then return end
    -- Clear stamps first: an identity repaint must never be eaten by a
    -- value paint that happened earlier in this same hardware frame.
    if frame._euiPaintStamps then wipe(frame._euiPaintStamps) end
    for i = 1, #info.channels do
        Paint(frame, info.channels[i], event or "ForceUpdate")
    end
end

-- Suite-wide repaint (colors changed, profile switched). Replaces the old
-- library-object walk. Exported for the parent's color chokepoint.
function Engine.ForceAll(event)
    for frame in pairs(attached) do
        Engine.RepaintAll(frame, event or "ForceUpdate")
    end
end
EllesmereUI._UFEngineForceAll = Engine.ForceAll

-------------------------------------------------------------------------------
--  Event routing
-------------------------------------------------------------------------------
-- A max-health change lands in two steps: the max moves first, the value
-- follows. A paint driven by UNIT_MAXHEALTH runs between them and renders the
-- new max against the pre-change value, same-frame dedupe drops the correcting
-- UNIT_HEALTH, and at full health nothing else fires afterwards (druid form
-- stamina talents). One next-frame repaint reads settled values.
local RESETTLE_EVENTS = {
    UNIT_MAXHEALTH = true,
    UNIT_MAX_HEALTH_MODIFIERS_CHANGED = true,
}

-- tracker.channelsByEvent: event -> { channelName, ... } for its frame.
local function TrackerOnEvent(self, event, unitToken, ...)
    local frame = self._euiFrame
    if not frame or not frame:IsShown() then return end
    local chans = self._euiChannelsByEvent[event]
    if not chans then return end
    if self._euiShared and not issecretvalue(unitToken) and unitToken ~= frame._euiUnit then return end
    -- Boss slots re-sort mid-encounter (a new add takes boss2, the old one
    -- moves to boss3) and no event promises to name the move: the unit
    -- events of the new occupant kept painting health and casts under the
    -- old occupant's name. A GUID change on any event is the repaint edge.
    -- An unreadable GUID skips the probe (the engage repaint still runs).
    if self._euiGuidGuard then
        local guid = UnitGUID(frame._euiUnit)
        if guid ~= nil and not issecretvalue(guid) then
            local old = self._euiGuid
            self._euiGuid = guid
            if old ~= nil and old ~= guid then
                Engine.RepaintAll(frame, "UnitChanged")
                ns.UF_RefreshUnitAuras(frame._euiUnit)
                return
            end
        end
    end
    for i = 1, #chans do
        local ch = chans[i]
        if ch == "castbar" then
            -- Raw route: event identity and payload both matter (cast edges),
            -- and consecutive same-frame events each carry distinct data --
            -- never deduped.
            local fn = painters[ch]
            if fn then fn(frame, frame._euiUnit, event, unitToken, ...) end
        elseif ch == "powerval" then
            -- Value route, filtered like Blizzard's resource display: only a
            -- change of the power type the bar shows (the payload token
            -- against the token the full power paint stashed; none stashed =
            -- no filter) marks the frame for the value flush. The token is a
            -- plain string per the API docs; a secret one passes uncompared.
            local power = frame.Power
            local want = power and power._euiPTok
            local pt = ...
            if want == nil or issecretvalue(pt) or pt == want then
                valPending[frame] = true
                valFlush:Show()
            end
        else
            Paint(frame, ch, event)
        end
    end

    if RESETTLE_EVENTS[event] and not self._euiResettle then
        self._euiResettle = true
        C_Timer.After(0, function()
            self._euiResettle = nil
            local f = self._euiFrame
            if not f or not f:IsShown() then return end
            for i = 1, #chans do Paint(f, chans[i], "Resettle") end
        end)
    end
end

local function EnsureTracker(token)
    local t = trackers[token]
    if t then return t end
    t = CreateFrame("Frame")
    t:SetScript("OnEvent", TrackerOnEvent)
    t._euiChannelsByEvent = {}
    trackers[token] = t
    return t
end

--- Attaches a frame to the engine. channels = array of channel names; the
--- exact set drives which events get registered, so a frame with no castbar
--- never hears a spellcast event.
function Engine.Attach(frame, unit, channels)
    local t = EnsureTracker(unit)
    t._euiFrame = frame
    attached[frame] = { unit = unit, channels = channels }
    unitFrames[unit] = frame
    t._euiGuidGuard = unit:match("^boss%d$") and true or nil
    -- A boss frame: the slot takeover event is listened to from here on.
    if t._euiGuidGuard then Engine.WatchBossSlots() end
    -- Unit-watch shows happen while events were being dropped (hidden frames
    -- skip dispatch), so a freshly shown frame repaints in full.
    if not frame._euiEngineShowHook then
        frame._euiEngineShowHook = true
        frame:HookScript("OnShow", function(f) Engine.RepaintAll(f, "Show") end)
    end
    local secondary = SECONDARY_TOKEN[unit]
    t._euiShared = secondary ~= nil
    local byEvent = t._euiChannelsByEvent
    for i = 1, #channels do
        local ch = channels[i]
        local events = (ch == "castbar") and CASTBAR_EVENTS or CHANNEL_EVENTS[ch]
        if events then
            for j = 1, #events do
                local ev = events[j]
                local list = byEvent[ev]
                if not list then
                    list = {}
                    byEvent[ev] = list
                    if secondary then
                        t:RegisterUnitEvent(ev, unit, secondary)
                    else
                        t:RegisterUnitEvent(ev, unit)
                    end
                end
                local seen = false
                for k = 1, #list do if list[k] == ch then seen = true break end end
                if not seen then list[#list + 1] = ch end
            end
        end
    end
end

--- Turns an opt-in channel on or off for one attached frame. On: the channel
--- joins the frame's repaint list and its events' routes; an event no other
--- channel uses is registered for the unit (plus its secondary token). Off:
--- the channel leaves every route, and an event left with no channel is
--- unregistered, so a channel that is off costs nothing. Idempotent; called
--- from settings code, never from a paint.
function Engine.SetChannelOn(frame, channel, on)
    local info = attached[frame]
    local events = OPTIN_EVENTS[channel]
    if not (info and events) then return end
    local chans = info.channels
    local idx
    for i = 1, #chans do
        if chans[i] == channel then idx = i break end
    end
    if on and not idx then
        chans[#chans + 1] = channel
    elseif not on and idx then
        table.remove(chans, idx)
    end
    local unit = info.unit
    local t = trackers[unit]
    if not t then return end
    local byEvent = t._euiChannelsByEvent
    local secondary = SECONDARY_TOKEN[unit]
    for i = 1, #events do
        local ev = events[i]
        local list = byEvent[ev]
        if on then
            if not list then
                list = {}
                byEvent[ev] = list
                if secondary then
                    t:RegisterUnitEvent(ev, unit, secondary)
                else
                    t:RegisterUnitEvent(ev, unit)
                end
            end
            local seen = false
            for k = 1, #list do if list[k] == channel then seen = true break end end
            if not seen then list[#list + 1] = channel end
        elseif list then
            for k = #list, 1, -1 do
                if list[k] == channel then table.remove(list, k) end
            end
            if #list == 0 then
                byEvent[ev] = nil
                t:UnregisterEvent(ev)
            end
        end
    end
end

-------------------------------------------------------------------------------
--  Eventless units: targettarget/focustarget. One shared ticker, 0.5s (the
--  cadence users already know), alive only while at least one of the two
--  frames is shown. Value channels repaint every tick; identity channels
--  (portrait, full text) only when the GUID actually changed --
--  compared through a secret-safe equality that treats an unreadable GUID as
--  "changed" so restricted content fails open to a repaint, never to staleness.
-------------------------------------------------------------------------------
local pollFrames = {}    -- frame -> true (tot/fot)
local pollTicker = CreateFrame("Frame")
pollTicker:Hide()
local pollAccum = 0
local POLL_INTERVAL = 0.5

local function GuidChanged(frame)
    local unit = frame._euiUnit
    local guid = UnitExists(unit) and UnitGUID(unit) or nil
    local old = frame._euiLastGuid
    if issecretvalue and (issecretvalue(guid) or issecretvalue(old)) then
        frame._euiLastGuid = guid
        return true
    end
    if guid ~= old then
        frame._euiLastGuid = guid
        return true
    end
    return false
end

pollTicker:SetScript("OnUpdate", function(self, elapsed)
    pollAccum = pollAccum + elapsed
    if pollAccum < POLL_INTERVAL then return end
    pollAccum = 0
    for frame in pairs(pollFrames) do
        if frame:IsShown() and UnitExists(frame._euiUnit) then
            if GuidChanged(frame) then
                Engine.RepaintAll(frame, "PollIdentity")
                -- An unreadable GUID counts as changed every tick; the events below cover those.
                if not (issecretvalue and issecretvalue(frame._euiLastGuid)) then
                    ns.UF_RefreshUnitAuras(frame._euiUnit)
                end
            else
                Paint(frame, "health", "Poll")
                Paint(frame, "power", "Poll")
                Paint(frame, "text", "Poll")
                Paint(frame, "absorb", "Poll")
                -- Painted while the unit was out of sight or offline, the portrait
                -- shows the question mark: a unit back in view keeps its GUID.
                local unit, portrait = frame._euiUnit, frame.Portrait
                if portrait and portrait.state == false and UnitIsConnected(unit) and UnitIsVisible(unit) then
                    Paint(frame, "portrait", "Poll")
                end
            end
        end
    end
end)

local function PollVisibilityChanged()
    for frame in pairs(pollFrames) do
        if frame:IsShown() then pollTicker:Show(); return end
    end
    pollTicker:Hide()
end

--- Attaches an eventless frame (tot/fot): no tracker, ticker-driven. The
--- OnShow repaint keeps the first visible paint instant instead of waiting
--- out a poll interval.
function Engine.AttachPolled(frame, unit, channels)
    attached[frame] = { unit = unit, channels = channels }
    unitFrames[unit] = frame
    pollFrames[frame] = true
    -- The polled-frame marker settings code checks (portrait art heal, text
    -- class-color reapply).
    frame.__eventless = true
    frame:HookScript("OnShow", function(f)
        f._euiLastGuid = nil
        Engine.RepaintAll(f, "Show")
        PollVisibilityChanged()
    end)
    frame:HookScript("OnHide", PollVisibilityChanged)
    PollVisibilityChanged()
end

-------------------------------------------------------------------------------
--  Secure layer: frame spawning, unit watching, vehicle resolution, and
--  default-frame suppression. All original code on the raw Blizzard secure
--  APIs; the click/menu surface uses the suite's own macro-proxy menu
--  (AttachSecureUnitMenu), the proven path around the 12.1 togglemenu bug.
-------------------------------------------------------------------------------

-- Everything we spawn parents here: one state driver hides the whole set
-- during pet battles.
local petBattleHider = CreateFrame("Frame", "EllesmereUIUnitFrames_Hider", UIParent, "SecureHandlerStateTemplate")
petBattleHider:SetAllPoints(UIParent)
RegisterStateDriver(petBattleHider, "visibility", "[petbattle] hide; show")

-- The live unit a secure button is presenting: the modified unit with the
-- pet-vs-vehicle distinction resolved (a pet button whose real unit is not
-- the pet is standing in for the vehicle).
local function ResolveActiveUnit(frame)
    local real = SecureButton_GetUnit(frame)
    local mod = SecureButton_GetModifiedUnit(frame)
    if real == "playerpet" then real = "pet" end
    if mod == "playerpet" then mod = "pet" end
    if mod == "playertarget" then mod = "target" end
    if mod == "pet" and real ~= "pet" then mod = "vehicle" end
    return mod or real or frame._euiBaseUnit
end

local function EvalActiveUnit(frame)
    if not frame then return end
    local resolved = ResolveActiveUnit(frame)
    if resolved and resolved ~= frame._euiUnit then
        -- Never adopt a unit that does not exist yet. Vehicle entry resolves
        -- "vehicle" at transition START, before the unit is queryable: adopting
        -- then paints empty text (UnitName nil renders ""), and every later
        -- vehicle edge no-ops on resolved == frame._euiUnit, so an idle vehicle
        -- stays blank for the whole ride. Holding the OLD unit keeps this
        -- re-firing on each transition edge until the resolved unit is real,
        -- and THAT swap's RepaintAll paints with live data -- the same guard
        -- the oUF-era swap had. The base unit is exempt: it must always be
        -- adoptable (nonexistent target/focus frames hide via unit-watch, and
        -- refusing the base would strand a stale token instead).
        if resolved ~= frame._euiBaseUnit and not UnitExists(resolved) then return end
        frame._euiUnit = resolved
        Engine.RepaintAll(frame, "UnitChanged")
    end
end
Engine.EvalActiveUnit = EvalActiveUnit

-------------------------------------------------------------------------------
--  Element compatibility surface: the settings code toggles rendering per
--  element (portrait off, castbar off...) through the same three methods it
--  always called. "Disabled" = the matching painter skips it; the widgets and
--  their fields stay untouched.
-------------------------------------------------------------------------------
local ELEMENT_CHANNEL = {
    Health = "health", Power = "power", Castbar = "castbar",
    Portrait = "portrait", HealthPrediction = "absorb",
    RaidTargetIndicator = "raidicon",
}

--- True when a painter would render this element right now.
function Engine.ElementOn(frame, elementName)
    local off = frame._euiElementsOff
    return not (off and off[elementName])
end

local function Frame_IsElementEnabled(self, elementName)
    return self[elementName] ~= nil and Engine.ElementOn(self, elementName)
end

local function Frame_EnableElement(self, elementName)
    local off = self._euiElementsOff
    local wasOff = off and off[elementName]
    if off then off[elementName] = nil end
    -- Match the old enable semantics: an immediate refresh of that element.
    local channel = ELEMENT_CHANNEL[elementName]
    if channel == "castbar" then
        local fn = painters[channel]
        if fn then fn(self, self._euiUnit, "ForceUpdate") end
    elseif channel then
        -- A channel with no unit events (the raid marker) is attached only
        -- when its element existed at spawn: one turned on later joins the
        -- frame's repaint list here, so a target or focus swap, a show and
        -- every other full repaint paint it too.
        local info = attached[self]
        if info and not CHANNEL_EVENTS[channel] then
            local chans = info.channels
            local listed = false
            for i = 1, #chans do
                if chans[i] == channel then listed = true break end
            end
            if not listed then chans[#chans + 1] = channel end
        end
        -- A paint earlier in this frame (the settings reload repaints every
        -- frame first) skipped the element while it was off: its stamp must
        -- not eat this one.
        local stamps = self._euiPaintStamps
        if wasOff and stamps then stamps[channel] = nil end
        Paint(self, channel, "ForceUpdate")
    end
    -- The player's power value channel follows the Power element.
    if elementName == "Power" then ns.UF_PowerValSync(self) end
end

local function Frame_DisableElement(self, elementName)
    local off = self._euiElementsOff
    if not off then off = {}; self._euiElementsOff = off end
    off[elementName] = true
    if elementName == "Power" then ns.UF_PowerValSync(self) end
end

-- Player frame pings match Blizzard's PlayerFrame: off the portrait they
-- call out the player's health instead of just the name. A Health Bar Overlay
-- portrait lies over the health bar itself (bd._isBarOverlay): no portrait spot.
local function Player_OverPortrait(self)
    local pt = self.Portrait and self.Portrait.backdrop
    return pt and not pt._isBarOverlay and pt:IsVisible() and pt:IsMouseOver()
end

-- Self Ping Only (player.pingSelfOnly) pings the whole frame like the portrait.
local function Player_HealthPing(self)
    if self._euiUnit ~= "player" or Player_OverPortrait(self) then return false end
    local s = ns.db and ns.db.profile.player
    return not (s and s.pingSelfOnly)
end

local function Player_GetAllowRadialWheel(self)
    return not Player_HealthPing(self)
end

local function Player_GetTargetInfo(self)
    return {
        guid = UnitGUID("player"),
        isPlayerResource = Player_HealthPing(self),
    }
end

--- Spawns one secure unit button. The caller styles it and attaches engine
--- channels afterward; RegisterUnitWatch owns show/hide from here on.
function Engine.SpawnUnitFrame(unit, name)
    -- Contextual pings: TEMPLATE-PURE, and the button must NEVER carry a
    -- `.unit` FIELD. Blizzard's ping mixin reads `self.unit or
    -- self:GetAttribute("unit")` inside PingManager's secure gather, and an
    -- addon-written field is a tainted read that turns a secret GUID
    -- "inaccessible" to the securecopy at the secure boundary (hard error +
    -- wedged listener); the attribute is the sanctioned channel and keeps
    -- the whole chain secure, so secrets pass and enemy pings work exactly
    -- like the default frames (field-proven 2026-08-20). Hence the live
    -- token lives in `_euiUnit`, and GetIsPingable/GetTargetInfo are never
    -- overridden for a unit that can be secret (raw override = securecopy
    -- error, secrecy-guarded override = pings dead in all restricted
    -- content; both field-failed). The player frame is the one exception:
    -- it only reads the player's own GUID, which is never secret.
    local frame = CreateFrame("Button", name, petBattleHider,
        "SecureUnitButtonTemplate, PingableUnitFrameTemplate")
    frame._euiBaseUnit = unit
    frame._euiUnit = unit
    frame.IsElementEnabled = Frame_IsElementEnabled
    frame.EnableElement = Frame_EnableElement
    frame.DisableElement = Frame_DisableElement
    if unit == "player" then
        frame.GetAllowRadialWheel = Player_GetAllowRadialWheel
        frame.GetTargetInfo = Player_GetTargetInfo
    end
    frame:SetAttribute("unit", unit)
    EllesmereUI.SetLeftClickTarget(frame)
    frame:SetAttribute("toggleForVehicle", true)
    EllesmereUI.AttachSecureUnitMenu(frame)
    -- The secure environment rewrites the unit attribute on vehicle and pet
    -- transitions; re-resolve whenever it moves.
    frame:HookScript("OnAttributeChanged", function(self, attr)
        if attr == "unit" or attr == "toggleForVehicle" then
            EvalActiveUnit(self)
        end
    end)
    RegisterUnitWatch(frame)
    return frame
end

-------------------------------------------------------------------------------
--  Default Blizzard unit frame suppression: the module's battle-tested
--  ns.UF_HideBlizzard owns the mechanics (alt-power-bar taint handling, the
--  boss-container-no-reparent rule); the engine just routes to it.
-------------------------------------------------------------------------------
function Engine.HideBlizzardUnitFrame(unit)
    if ns.UF_HideBlizzard then ns.UF_HideBlizzard(unit) end
end

-- Vehicle/pet transitions for the player and pet frames: the dual-token
-- event registration means nothing re-registers here -- these just move
-- frame._euiUnit and trigger the full repaint.
local vehicleWatch = CreateFrame("Frame")
vehicleWatch:RegisterUnitEvent("UNIT_ENTERED_VEHICLE", "player")
vehicleWatch:RegisterUnitEvent("UNIT_EXITED_VEHICLE", "player")
vehicleWatch:RegisterUnitEvent("UNIT_PET", "player")
vehicleWatch:SetScript("OnEvent", function(_, event)
    EvalActiveUnit(unitFrames.player)
    local pet = unitFrames.pet
    if event == "UNIT_PET" and pet and pet._euiUnit == "pet" and UnitExists("pet") then
        -- Pet SWAP: the token stays "pet", so EvalActiveUnit sees no change and
        -- nothing repaints the identity zones (name is static on value ticks,
        -- and no UNIT_NAME_UPDATE follows a swap) -- the old pet's name stuck
        -- until the next summon from empty. Blizzard's PetFrame full-updates on
        -- every UNIT_PET; one repaint per swap is the same shape.
        Engine.RepaintAll(pet, "UnitChanged")
        return
    end
    EvalActiveUnit(pet)
end)

-------------------------------------------------------------------------------
--  Global (non-unit) triggers
-------------------------------------------------------------------------------
local globalFrame = CreateFrame("Frame")
globalFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
globalFrame:RegisterEvent("PLAYER_FOCUS_CHANGED")
globalFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
globalFrame:RegisterEvent("RAID_TARGET_UPDATE")
globalFrame:RegisterEvent("INSTANCE_ENCOUNTER_ENGAGE_UNIT")
-- A unit turning targetable can take a boss slot with no engage event (an add becoming
-- boss 2; Blizzard's own boss frames update on this event too). Listened to once a boss
-- frame is attached (Engine.Attach), and not on WoW Forever.
function Engine.WatchBossSlots()
    if EllesmereUI.IS_FOREVER then return end
    globalFrame:RegisterEvent("UNIT_TARGETABLE_CHANGED")
end
-- One identity repaint of the boss frames on screen, on the next frame, however many
-- events asked for it in this one.
local BOSS_TOKENS = { "boss1", "boss2", "boss3", "boss4", "boss5" }
local bossSettlePending = false
local function BossSettleRun()
    bossSettlePending = false
    for i = 1, 5 do
        local f = unitFrames[BOSS_TOKENS[i]]
        if f and f:IsShown() then
            Engine.RepaintAll(f, "UnitChanged")
            ns.UF_RefreshUnitAuras(BOSS_TOKENS[i])
        end
    end
end
local function BossSettle()
    if bossSettlePending then return end
    bossSettlePending = true
    C_Timer.After(0, BossSettleRun)
end
-- 2D portrait art streams in AFTER the paint that asked for it (loading
-- screens, vehicle transitions); this unitless event is the only trigger
-- that follows, so it fans the portrait painter out to every shown frame
-- (rare event, bounded fan-out -- the old element wiring registered it
-- unconditionally on every portrait frame).
globalFrame:RegisterEvent("PORTRAITS_UPDATED")
-- The target's and the focus's own target changing: their small frames
-- repaint on the event instead of waiting out the poll tick. (A cast they
-- begin is no trigger: the unit's target field changes a moment after the
-- cast starts, or not at all, so a repaint at the cast would paint the old
-- occupant.)
globalFrame:RegisterUnitEvent("UNIT_TARGET", "target", "focus")
globalFrame:SetScript("OnEvent", function(self, event, unit)
    if event == "PLAYER_TARGET_CHANGED" then
        local f = unitFrames.target
        if f then Engine.RepaintAll(f, event) end
        local tot = unitFrames.targettarget
        if tot then tot._euiLastGuid = nil; pollAccum = POLL_INTERVAL; ns.UF_RefreshUnitAuras("targettarget") end
    elseif event == "PLAYER_FOCUS_CHANGED" then
        local f = unitFrames.focus
        if f then Engine.RepaintAll(f, event) end
        local fot = unitFrames.focustarget
        if fot then fot._euiLastGuid = nil; pollAccum = POLL_INTERVAL; ns.UF_RefreshUnitAuras("focustarget") end
    elseif event == "UNIT_TARGET" then
        local f = (unit == "target" and unitFrames.targettarget) or (unit == "focus" and unitFrames.focustarget) or nil
        if f and f:IsShown() and UnitExists(f._euiUnit) then
            -- The whole occupant changed, so the repaint is an identity one
            -- (the text painter paints only its target zones for the event
            -- name itself, which would leave the old name under the new
            -- color). The poll's GUID memo takes the new occupant, so its
            -- next tick does not repeat this paint.
            f._euiLastGuid = UnitGUID(f._euiUnit)
            Engine.RepaintAll(f, "UnitChanged")
            ns.UF_RefreshUnitAuras(f._euiUnit)
        end
    elseif event == "INSTANCE_ENCOUNTER_ENGAGE_UNIT" then
        for i = 1, 5 do
            local f = unitFrames[BOSS_TOKENS[i]]
            if f and f:IsShown() then Engine.RepaintAll(f, event) end
        end
        -- The slots can still be settling when the event lands (one occupant
        -- moves down while the new one moves in): one next-frame pass reads
        -- the final order.
        BossSettle()
    elseif event == "UNIT_TARGETABLE_CHANGED" then
        -- A targetable flip can re-sort the boss slots, and the trackers' GUID probe
        -- is blind where the game hides unit identity. Whatever token reports the
        -- flip (the slot itself, the unit's nameplate, the target), the boss frames
        -- on screen take the one next-frame repaint; with none on screen nothing is
        -- asked for. No other frame is touched.
        if not bossSettlePending then
            for i = 1, 5 do
                local f = unitFrames[BOSS_TOKENS[i]]
                if f and f:IsShown() then
                    BossSettle()
                    break
                end
            end
        end
    elseif event == "RAID_TARGET_UPDATE" then
        local fn = painters.raidicon
        if fn then
            for frame, info in pairs(attached) do
                if frame:IsShown() then fn(frame, frame._euiUnit, event) end
            end
        end
    elseif event == "PORTRAITS_UPDATED" then
        local fn = painters.portrait
        if fn then
            for frame in pairs(attached) do
                if frame:IsShown() then fn(frame, frame._euiUnit, event) end
            end
        end
    else -- PLAYER_ENTERING_WORLD: the world changed under every frame.
        -- Loading screens can land mid-vehicle-transition; re-resolve the
        -- swappable frames before repainting so the repaint reads the right
        -- unit.
        EvalActiveUnit(unitFrames.player)
        EvalActiveUnit(unitFrames.pet)
        for frame in pairs(attached) do
            if frame:IsShown() then Engine.RepaintAll(frame, event) end
        end
    end
end)
