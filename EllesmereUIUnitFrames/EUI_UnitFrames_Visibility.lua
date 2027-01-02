if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_UnitFrames_Visibility.lua
--
--  Frame alpha and visibility helpers (fade out of combat, resting alpha,
--  show on missing health) and the frame hover handlers, published as
--  I.UnitFrame_OnEnter / I.UnitFrame_OnLeave for EUI_UnitFrames_Init.lua.
--  Reads the main file through ns and ns._internals; db via I.dbSetters.
-------------------------------------------------------------------------------
local _, ns = ...

local I = ns._internals
local frames = I.frames
local db
I.dbSetters[#I.dbSetters + 1] = function(v) db = v end

-- Mini frames (pet, Target of Target, Focus Target) have no visibility
-- settings of their own: each follows its owner's whole visibility, mouseover
-- reveals included. The one map of that pairing, both ways, for the visibility
-- pass (EUI_UnitFrames_Init.lua), the hover handlers below and the movers
-- (EUI_UnitFrames_Unlock.lua).
ns.UF_MINI_OF = { player = "pet", target = "targettarget", focus = "focustarget" }
ns.UF_MINI_OWNER = { pet = "player", targettarget = "target", focustarget = "focus" }

-- Always Show Pet Frame: the pet opts out of inheriting the player's visibility.
function ns.UF_PetAlwaysShown()
    local p = db.profile.pet
    return (p and p.alwaysShow) and true or false
end

-- The mini frame that mirrors owner unitKey's alpha, or nil (none, or the pet
-- under Always Show Pet Frame, which is already visible and must not pick up
-- the player's fade alpha).
local function FollowingMini(unitKey)
    local miniKey = ns.UF_MINI_OF[unitKey]
    if not miniKey or (miniKey == "pet" and ns.UF_PetAlwaysShown()) then return nil end
    return frames[miniKey]
end

-- Effective whole-frame alpha for a unit frame. When "Fade Out of Combat" is enabled
-- and the player is out of combat, shows at oocAlpha; otherwise full opacity (off by
-- default, existing setups unchanged). Every "shown" SetAlpha site (visibility loop +
-- mouseover hover) routes through this so a combat transition or hover can't clobber
-- the fade. Combat state comes from the caller (the visibility loop's event-tracked
-- _ufInCombat, which leads InCombatLockdown() on regen events). On ns: the pass calls it.
function ns.ResolveFrameAlpha(s, inCombat)
    if s and s.oocFadeEnabled and not inCombat then
        return s.oocAlpha or 0.5
    end
    return 1
end

-- The alpha a unit frame RESTS at while the cursor is not on it, plus whether that resting
-- state is a hover gate (an alpha 0 a hover may legitimately lift). Single source of truth:
-- the visibility pass and both hover handlers derive from it, so a mouse leave cannot land
-- on a different verdict than the pass would. On ns: the pass calls it. hiddenByOpts
-- leads because it did in the pass too (it re-forced 0 at the end of the chain); returning
-- hoverGated false with it stops a hover from revealing what an option lane has hidden.
function ns.ResolveVisResting(s, frame, ext, hiddenByOpts, inCombat)
    if hiddenByOpts then return 0, false end
    local shownAlpha = ns.ResolveFrameAlpha(s, inCombat)
    if ext == "mouseover" then return 0, true end
    if ext ~= nil then
        -- Driver registered: it owns hiding, so alpha only carries the ooc fade.
        if frame and frame._euiVisDriver then return shownAlpha, false end
        return ext and shownAlpha or 0, false
    end
    local vis = s.barVisibility or "always"
    -- Never rides the alpha too, not just the Show/Hide bucket: that bucket is
    -- lockdown-gated, so a Never picked in combat would otherwise leave the frame at
    -- full alpha until PLAYER_REGEN_ENABLED. An override reaches the ext block above.
    if vis == "never" then return 0, false end
    if vis == "in_combat" then return inCombat and shownAlpha or 0, false end
    if vis == "out_of_combat" then return (not inCombat) and shownAlpha or 0, false end
    if s.showWhenHealthMissing then
        if vis == "in_raid" then return IsInRaid() and shownAlpha or 0, false end
        if vis == "in_party" then return (IsInGroup() and not IsInRaid()) and shownAlpha or 0, false end
        if vis == "solo" then return (not IsInGroup()) and shownAlpha or 0, false end
    end
    if vis == "mouseover" then
        -- Legacy single mouseover: a configured "Hide if" override that is NOT currently
        -- triggering counts as a positive show, so the frame does not require hover
        -- (fixes "dismount in combat keeps frame hidden" / "hide if no target inverted").
        local hasAnyHideOpt = EllesmereUI.VisHasAnyOption(s)
        if hasAnyHideOpt then return shownAlpha, false end
        return 0, true
    end
    return shownAlpha, false
end

-- Same verdict for callers outside the visibility pass (the hover handlers): derives the
-- two inputs the pass would have handed over. State is left nil so the shared engine fills
-- it from its own combat/group tracking.
function ns.ResolveVisRestingLive(s, frame)
    local hiddenByOpts = EllesmereUI.CheckVisibilityOptions(s)
    local ext = EllesmereUI.EvalVisibilityExtended(s, "barVisibility", nil, EllesmereUI.VIS_CAPS_DEFAULT)
    local alpha, hoverGated = ns.ResolveVisResting(s, frame, ext, hiddenByOpts, InCombatLockdown())
    return alpha, hoverGated, hiddenByOpts
end

--- Is the hover mechanism wired for this frame at all? The cheap static prefilter both
--- handlers use, kept static on purpose (a live verdict here would write alpha on every
--- mouse leave of every frame). An applied Visibility override answers it too: it holds
--- the hover state itself, and without this the frame would rest at alpha 0 with no
--- handler willing to reveal it again.
function ns.VisMouseoverWired(s)
    if not s then return false end
    if (s.barVisibility or "always") == "mouseover" then return true end
    return (EllesmereUI.VisOverrideValue(s)) == "mouseover"
end

-- Health visibility is a display-only reveal. The curve result is always secret
-- (UnitHealthPercent returns secrets): hand it directly to alpha setters, never
-- use it as a Lua condition. Those frames' GetAlpha then reads secret too.
function ns.HealthVisibilityEnabled(s, frame)
    if not s or not s.showWhenHealthMissing or not frame then return false end
    local unit = frame._euiUnit
    if unit ~= "player" and unit ~= "target" and unit ~= "focus" then return false end
    if ns.VisUnitDisabled(db.profile, unit) then return false end
    local override = EllesmereUI.VisOverrideValue(s)
    return (override or s.barVisibility or "always") ~= "never"
end

-- 12.2 CHANGE [SetAlpha asks for the Color capability]: the reveal's curve is a
-- color curve there, read with the plain percent, and its alpha is the answer.
local IS_122 = EllesmereUI.IS_122 == true
local function CurvePoint(a) return IS_122 and CreateColor(1, 1, 1, a) or a end
-- Predicted health, as the frame's bar: the plain value trails it, and no event follows.
local function CurveAlpha(frame, unit)
    if IS_122 then return frame._healthVisCurve:Evaluate(UnitHealthPercent(unit, true)).a end
    return UnitHealthPercent(unit, true, frame._healthVisCurve)
end
-- The reveal's alpha right now, nil while it does not apply.
function ns.UF_HealthVisNow(frame)
    if frame._healthVisLive and frame._healthVisCurve then return CurveAlpha(frame, frame._euiUnit) end
end

-- Every writer of the reveal (the visibility pass, both hover handlers) goes
-- through here, so the curve always maps full health to the base alpha last
-- painted, and _healthVisLive says whether the reveal currently applies.
function ns.HealthVisibilityAlpha(s, frame, baseAlpha, hoverGated, inCombat)
    if not ns.HealthVisibilityEnabled(s, frame) then
        if frame then frame._healthVisLive = nil end
        return baseAlpha
    end
    frame._healthVisLive = true
    -- A visibility refresh must preserve an active mouseover reveal. Keep
    -- this decision on clean UI state, before evaluating the health curve.
    if hoverGated and frame._healthVisHovered then
        baseAlpha = ns.ResolveFrameAlpha(s, inCombat)
    end
    if not frame._healthVisCurve then
        -- 12.2 CHANGE [SetAlpha asks for the Color capability]
        frame._healthVisCurve = IS_122 and C_CurveUtil.CreateColorCurve() or C_CurveUtil.CreateCurve()
        frame._healthVisCurve:SetType(Enum.LuaCurveType.Step)
    end
    if frame._healthVisCurveAlpha ~= baseAlpha then
        frame._healthVisCurve:ClearPoints()
        frame._healthVisCurve:AddPoint(0, CurvePoint(1))
        frame._healthVisCurve:AddPoint(1, CurvePoint(baseAlpha))
        frame._healthVisCurveAlpha = baseAlpha
    end
    return CurveAlpha(frame, frame._euiUnit)
end

-- A health event moves only the curve's input: the base alpha and whether the
-- reveal applies change on visibility events and hover, which repaint through
-- HealthVisibilityAlpha above. So a health tick re-evaluates the stamped curve
-- and re-derives nothing (this runs on every UNIT_HEALTH in combat).
function ns.UpdateHealthVisibilityUnit(unit)
    local frame = frames[unit]
    if not (frame and frame._healthVisLive and frame._healthVisCurve) then return end
    local alpha = CurveAlpha(frame, unit)
    ;(frame._visWrap or frame):SetAlpha(alpha)
    local model = frame.Portrait and frame.Portrait.backdrop and frame.Portrait.backdrop._3d
    if model then ns.UF_SetModelAlpha(model, alpha) end
    local mini = FollowingMini(unit)
    if mini then mini:SetAlpha(alpha) end
end

function ns.SyncHealthVisibilityEvents()
    local player = ns.HealthVisibilityEnabled(db.profile.player, frames.player)
    local target = ns.HealthVisibilityEnabled(db.profile.target, frames.target)
    local focus = ns.HealthVisibilityEnabled(db.profile.focus, frames.focus)
    local mask = (player and 1 or 0) + (target and 2 or 0) + (focus and 4 or 0)
    local eventFrame = ns.healthVisibilityEvents
    if not eventFrame then
        if mask == 0 then return end
        eventFrame = CreateFrame("Frame")
        eventFrame:SetScript("OnEvent", function(_, event, unit)
            if event == "PLAYER_FOCUS_CHANGED" then unit = "focus" end
            ns.UpdateHealthVisibilityUnit(unit)
        end)
        ns.healthVisibilityEvents = eventFrame
    end
    if eventFrame.mask == mask then return end
    eventFrame.mask = mask
    eventFrame:UnregisterAllEvents()
    if mask ~= 0 then
        local units = eventFrame.units or {}
        eventFrame.units = units
        wipe(units)
        if player then units[#units + 1] = "player" end
        if target then units[#units + 1] = "target" end
        if focus then units[#units + 1] = "focus" end
        eventFrame:RegisterUnitEvent("UNIT_HEALTH", unpack(units))
        eventFrame:RegisterUnitEvent("UNIT_MAXHEALTH", unpack(units))
        if focus then eventFrame:RegisterEvent("PLAYER_FOCUS_CHANGED") end
    end
end

-- The settings key a hover on frame reads: its spawn unit (a boss slot reads
-- "boss"), never the live one, which a vehicle swaps (toggleForVehicle: the
-- player frame then shows "vehicle" and the pet frame "player").
local function HoverKey(frame)
    local base = frame._euiBaseUnit
    if not base then return nil end
    return base:match("^boss%d$") and "boss" or base
end

-- The frame whose visibility settings a hover on frame drives, and its key, or
-- nil: a mini frame's owner while the owner is shown, else the frame itself.
local function HoverOwner(frame, unitKey)
    local ownerKey = ns.UF_MINI_OWNER[unitKey]
    if not ownerKey then return frame, unitKey end
    if ownerKey == "player" and ns.UF_PetAlwaysShown() then return nil end
    local owner = frames[ownerKey]
    if owner and owner:IsShown() then return owner, ownerKey end
    return nil
end

-- True while the cursor rests on frame or on the mini that follows it, so the
-- visibility pass keeps what the hover revealed. A mini counts only while its
-- owner is shown, as in HoverOwner.
function ns.UF_HoverHeld(unitKey, frame)
    if not frame:IsShown() then return false end
    if frame._visHovered then return true end
    local mini = FollowingMini(unitKey)
    return (mini and mini._visHovered) or false
end

-- OnHide: a frame hidden under the cursor may get no OnLeave, and must not come
-- back revealed for a cursor that has moved on.
local heldFrame  -- the frame whose reveal outlives its OnLeave (HoldReveal)
function ns.UF_HoverClear(frame)
    frame._visHovered = nil
    if heldFrame == frame then heldFrame = nil end
end

-- Hover reveal for frame (the unit button under the cursor, or a child that
-- stands for it: the pet happiness icon). Lifts the owner's Mouseover rest and
-- the mini that follows it, and returns frame's own settings (its tooltip
-- reads them), nil for a frame with none.
local function HoverReveal(frame)
    local unitKey = HoverKey(frame)
    local tipS = unitKey and db and db.profile and db.profile[unitKey]
    if not tipS then return nil end
    frame._visHovered = true
    local owner, ownerKey = HoverOwner(frame, unitKey)
    local s = ownerKey and db.profile[ownerKey]
    if not s then return tipS end
    if s.showWhenHealthMissing then owner._healthVisHovered = true end
    if not ns.VisMouseoverWired(s) then return tipS end
    -- Reveal only what is actually hover-gated right now. Under Any the frame may
    -- already be shown on another passing disjunct, in which case there is nothing to
    -- reveal and the leave must not undo anything either -- both read the same
    -- resting verdict so they cannot disagree.
    local _, hoverGated = ns.ResolveVisRestingLive(s, owner)
    if hoverGated then
        local a = ns.ResolveFrameAlpha(s, InCombatLockdown())
        if s.showWhenHealthMissing then a = ns.HealthVisibilityAlpha(s, owner, a) end
        ;(owner._visWrap or owner):SetAlpha(a)
        -- 3D models don't inherit parent alpha: reveal the portrait too
        local bd3d = owner.Portrait and owner.Portrait.backdrop and owner.Portrait.backdrop._3d
        if bd3d then ns.UF_SetModelAlpha(bd3d, a) end
        -- Mini-frame inheritance: the companion frame reveals with its owner.
        local mini = FollowingMini(ownerKey)
        if mini then mini:SetAlpha(a) end
    end
    return tipS
end

-- The leave's counterpart of HoverReveal.
local function HoverRestore(frame)
    frame._visHovered = nil
    frame._healthVisHovered = nil
    local unitKey = HoverKey(frame)
    if not (unitKey and db and db.profile and db.profile[unitKey]) then return end
    local owner, ownerKey = HoverOwner(frame, unitKey)
    if not owner then return end
    owner._healthVisHovered = nil
    local s = db.profile[ownerKey]
    if not ns.VisMouseoverWired(s) then return end
    -- Return to the resting alpha the visibility pass would paint, never a hardcoded
    -- 0: under Any a passing disjunct keeps the frame visible with no hover involved,
    -- and hiding it here would leave it wrong until the next visibility event fires.
    local leaveAlpha, _, hiddenByOpts = ns.ResolveVisRestingLive(s, owner)
    if s.showWhenHealthMissing and not hiddenByOpts then
        leaveAlpha = ns.HealthVisibilityAlpha(s, owner, leaveAlpha)
    else
        owner._healthVisLive = nil
    end
    ;(owner._visWrap or owner):SetAlpha(leaveAlpha)
    -- 3D models don't inherit parent alpha: hide/dim the portrait too
    local bd3d = owner.Portrait and owner.Portrait.backdrop and owner.Portrait.backdrop._3d
    if bd3d then ns.UF_SetModelAlpha(bd3d, leaveAlpha) end
    -- Mini-frame inheritance: the companion frame hides/dims with its owner.
    local mini = FollowingMini(ownerKey)
    if mini then mini:SetAlpha(leaveAlpha) end
end
ns.UF_HoverReveal, ns.UF_HoverRestore = HoverReveal, HoverRestore

-- Whether the cursor is on something that hangs from frame: its aura icons lie over it or
-- beside it and take the mouse. Asked of the focus, since the containers' own edges can be
-- secret values.
local function OverOwnChild(frame)
    local f = GetMouseFoci()[1]
    while f and not f:IsForbidden() do
        if f == frame then return true end
        f = f:GetParent()
    end
    return false
end

-- Leaving a frame on Mouseover: its reveal stays one beat (the gap between the frame and
-- its icons), then for as long as the cursor is on one of them. One timer at a time, and
-- only while a reveal is held.
local HOLD_BEAT = 0.1
local holdRunning = false
local function HoldTick()
    holdRunning = false
    local frame = heldFrame
    if not frame then return end
    if OverOwnChild(frame) then
        holdRunning = true
        C_Timer.After(HOLD_BEAT, HoldTick)
        return
    end
    heldFrame = nil
    HoverRestore(frame)
end
local function HoldReveal(frame)
    local unitKey = HoverKey(frame)
    local owner, ownerKey
    if unitKey and db and db.profile then owner, ownerKey = HoverOwner(frame, unitKey) end
    local s = ownerKey and db.profile[ownerKey]
    if not (s and ns.VisMouseoverWired(s)) then return false end
    heldFrame = frame
    if not holdRunning then
        holdRunning = true
        C_Timer.After(HOLD_BEAT, HoldTick)
    end
    return true
end

local function UnitFrame_OnEnter(self)
    local unit = self._euiUnit
    if not unit then return end
    -- Back on the held frame, or on another one: the held one goes to rest at once.
    local held = heldFrame
    heldFrame = nil
    if held and held ~= self then HoverRestore(held) end
    local tipS = HoverReveal(self)
    if GameTooltip and GameTooltip_SetDefaultAnchor then
        local showTooltip = not tipS or tipS.showUnitTooltip ~= false
        if showTooltip then
            GameTooltip_SetDefaultAnchor(GameTooltip, self)
            if GameTooltip:SetUnit(unit) then
                GameTooltip:Show()
            end
            if self._tooltipTicker then self._tooltipTicker:Cancel() end
            self._tooltipTicker = C_Timer.NewTicker(0.5, function()
                if not self:IsMouseOver() then
                    if self._tooltipTicker then self._tooltipTicker:Cancel(); self._tooltipTicker = nil end
                    return
                end
                GameTooltip_SetDefaultAnchor(GameTooltip, self)
                if GameTooltip:SetUnit(self._euiUnit) then
                    GameTooltip:Show()
                end
            end)
        end
    end
end

local function UnitFrame_OnLeave(self)
    if not self._euiUnit then
        self._visHovered = nil
        self._healthVisHovered = nil
        return
    end
    if not HoldReveal(self) then HoverRestore(self) end
    if self._tooltipTicker then self._tooltipTicker:Cancel(); self._tooltipTicker = nil end
    if GameTooltip and GameTooltip:IsOwned(self) then
        GameTooltip:Hide()
    end
end

I.UnitFrame_OnEnter = UnitFrame_OnEnter
I.UnitFrame_OnLeave = UnitFrame_OnLeave
