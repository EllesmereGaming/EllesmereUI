if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_ActionBars_Range.lua
--
--  Out-of-range icon coloring: per-slot range checks and the icon tint. Loads
--  after the main file and before EUI_ActionBars_Glows.lua, reads the main
--  file through ns only, and hands GetButtonActionSlot to the files after it
--  through ns._internals (bottom of this file). At run time it also reads
--  ns._eabBarDormant and ns._slotBtnMap, which EUI_ActionBars_Events.lua owns.
-------------------------------------------------------------------------------
local _, ns = ...

local ipairs, pairs, pcall = ipairs, pairs, pcall
local hooksecurefunc = hooksecurefunc
local C_Timer_After = C_Timer.After
local EFD = ns.EFD

local EAB, EAB_VTABLE, barButtons = ns.EAB, ns.EAB_VTABLE, ns.barButtons
local I = ns._internals
local BAR_CONFIG, NUM_ACTIONBAR_BUTTONS, BAR_SLOT_OFFSETS = I.BAR_CONFIG, I.NUM_ACTIONBAR_BUTTONS, I.BAR_SLOT_OFFSETS
local barFrames, buttonToBar, _fadeAlpha = I.barFrames, I.buttonToBar, I._fadeAlpha

-------------------------------------------------------------------------------
--  Out-of-Range Icon Coloring: ACTION_RANGE_CHECK_UPDATE tints action button
--  icons when the target is out of range. Each slot opts in via
--  C_ActionBar.EnableActionRangeCheck so the client fires the event only for
--  slots we care about.
-------------------------------------------------------------------------------
local _range = {
    slots = {},           -- [actionSlot] = refcount (bars currently holding range checking on the slot)
    barSlots = {},        -- [barKey] = { [actionSlot] = true } acquisition snapshot
    outOfRange = {},      -- [actionSlot] = true  (currently out of range)
    eventFrame = nil,     -- lazy-created event frame
    slotPending = false,  -- debounce for per-slot range re-enable
    pageBars = {},        -- [barKey] = true: bars whose page moved this frame
    pagePending = false,  -- one deferred re-acquire for all of them
}

-- Resolve a button's action slot without reading btn.action: protected
-- (secret value in Midnight), reading it in combat taints. Uses a lookup
-- table built at setup; a paged bar (MainBar always, bars 2-10 while custom
-- paging conditions are installed) derives the page offset from its frame's
-- actionpage attribute, set by _onstate-page with each button's action
-- (index + (page - 1) * 12, ns._eabBuildPageChildSnippet).
local function GetButtonActionSlot(btn)
    local info = buttonToBar[btn]
    if not info then return nil end
    local offset = BAR_SLOT_OFFSETS[info.barKey]
    if not offset then return nil end
    if info.barKey == "MainBar" then
        -- actionpage is set by the _onstate-page handler in the restricted env
        -- and reflects vehicle/override/form pages, unlike
        -- C_ActionBar.GetActionBarPage() which tracks only the manual page.
        local frame = barFrames["MainBar"]
        local page = frame and tonumber(frame:GetAttribute("actionpage")) or EAB_VTABLE.GetActionBarPage()
        offset = (page - 1) * NUM_ACTIONBAR_BUTTONS
    else
        local frame = barFrames[info.barKey]
        if frame and frame._eabPagingConds then
            local page = tonumber(frame:GetAttribute("actionpage"))
            if page then offset = (page - 1) * NUM_ACTIONBAR_BUTTONS end
        end
    end
    return offset + info.index
end

-- Apply or remove the range tint on a single button
local function ApplyRangeTint(btn, outOfRange, barSettings)
    local ico = btn.icon or btn.Icon
    if not ico then return end
    local rfd = EFD(btn)
    if outOfRange and barSettings.outOfRangeColoring then
        local c = barSettings.outOfRangeColor or { r = 0.7, g = 0.2, b = 0.2 }
        -- Through the Swiftmend hook so Swiftmend shows range color too.
        EllesmereUI._SetIconTintPassSwiftmend(ico, c.r, c.g, c.b)
        rfd.rangeTinted = true
    elseif rfd.rangeTinted then
        rfd.rangeTinted = nil
        -- Let Blizzard's UpdateUsable set the correct color (may be dimmed
        -- for insufficient resources) instead of forcing full white.
        if btn.UpdateUsable then
            btn:UpdateUsable()
        else
            -- A pet button has none: the shade its painter gives the slot.
            local shade = GetPetActionSlotUsable(buttonToBar[btn].index) and 1 or 0.4
            ico:SetVertexColor(shade, shade, shade)
        end
    end
end

-- Slot acquisition is REFCOUNTED: pages duplicate slots across bars, so a plain boolean
-- lets one bar's release kill another bar's live tracking, and resolving slots at
-- release time strands the old page's slots enabled forever when a page flip lands
-- between acquire and release. Each bar releases exactly the snapshot it acquired; the
-- engine call happens only on 0<->1 edges. Dormant bars release entirely so they stop
-- GENERATING ACTION_RANGE_CHECK_UPDATE traffic (otherwise every hidden bar's slots stay
-- range-enabled and each fire walks all bars).

-- Release whatever the bar snapshot holds (no slot resolution: the snapshot
-- IS what was acquired, immune to page drift). On ns, not a local.
ns._eabReleaseRangeSlots = function(barKey)
    local held = _range.barSlots[barKey]
    if not held then return end
    _range.barSlots[barKey] = nil
    for slot in pairs(held) do
        local n = _range.slots[slot]
        if n and n > 1 then
            _range.slots[slot] = n - 1
        else
            _range.slots[slot] = nil
            _range.outOfRange[slot] = nil
            if C_ActionBar and C_ActionBar.EnableActionRangeCheck then
                pcall(C_ActionBar.EnableActionRangeCheck, slot, false)
            end
        end
    end
end

-- Re-evaluate a bar's range state from the live API and repaint it.
-- Acquiring a slot yields NO initial state: EnableActionRangeCheck is silent
-- until the next transition, so a slot whose refcount just went 0->1 has
-- nothing to paint from and the release-wiped cache entry stays wiped. The
-- flip handler's "no change, return" gate then swallows the next report,
-- stranding the last painted tint. On ns, not a local.
ns._eabRangeSweepBar = function(barKey)
    local buttons = barButtons[barKey]
    local s = EAB.db.profile.bars[barKey]
    if not buttons or not s or not s.outOfRangeColoring then return end
    if ns._eabBarDormant[barKey] then return end
    for _, btn in ipairs(buttons) do
        local slot = GetButtonActionSlot(btn)
        if slot and C_ActionBar.HasAction(slot) then
            local isOut = (C_ActionBar.IsActionInRange(slot) == false)
            _range.outOfRange[slot] = isOut or nil
            ApplyRangeTint(btn, isOut, s)
        elseif slot then
            -- Slot lost its action (talent swap, drag): clear stale tint.
            _range.outOfRange[slot] = nil
            ApplyRangeTint(btn, false, s)
        end
    end
end

-- Enable range checking for all active button slots on a bar
local function EnableRangeCheckForBar(barKey)
    local buttons = barButtons[barKey]
    if not buttons then return end
    local s = EAB.db.profile.bars[barKey]
    if not s or not s.outOfRangeColoring then return end
    -- Dormant bars acquire nothing; the show edge re-runs this.
    if ns._eabBarDormant[barKey] then return end
    -- Re-acquire from scratch: releasing the old snapshot first makes this
    -- idempotent under page flips (debounced SLOT_CHANGED re-enable and the
    -- PAGE_CHANGED pass both land here).
    ns._eabReleaseRangeSlots(barKey)
    local held = {}
    _range.barSlots[barKey] = held
    for _, btn in ipairs(buttons) do
        local slot = GetButtonActionSlot(btn)
        if slot and not held[slot] then
            held[slot] = true
            local n = _range.slots[slot]
            if n then
                _range.slots[slot] = n + 1
            else
                _range.slots[slot] = 1
                if C_ActionBar and C_ActionBar.EnableActionRangeCheck then
                    pcall(C_ActionBar.EnableActionRangeCheck, slot, true)
                end
            end
        end
    end
    -- Every acquire path lands here, so post-acquire re-evaluation does too
    -- rather than in each caller. Unconditional: a bar sharing slots another
    -- bar already holds takes no 0->1 edge but still needs its buttons painted.
    ns._eabRangeSweepBar(barKey)
end

-- A bar's page edge: its frame's "state-page" write (the OnAttributeChanged
-- hook in EUI_ActionBars_Bars.lua), which runs after _onstate-page has set the
-- frame's actionpage and its buttons' actions. ACTIONBAR_PAGE_CHANGED cannot
-- drive this: it fires before the state driver applies the page (the driver
-- re-evaluates on its next update), so the bar would re-acquire the page it is
-- leaving. Each bar that paged re-acquires once, a frame later: every bar
-- flipped in one driver pass (a vehicle, a form) shares one flush, and none of
-- it runs inside that secure pass.
local function FlushPageEdges()
    _range.pagePending = false
    for barKey in pairs(_range.pageBars) do
        _range.pageBars[barKey] = nil
        EnableRangeCheckForBar(barKey)
    end
end
-- On ns, not a local: the hook lives in EUI_ActionBars_Bars.lua.
ns._eabRangePageEdge = function(barKey)
    if not _range.anyEnabled then return end
    local s = EAB.db.profile.bars[barKey]
    if not (s and s.outOfRangeColoring) then return end
    _range.pageBars[barKey] = true
    if not _range.pagePending then
        _range.pagePending = true
        C_Timer_After(0, FlushPageEdges)
    end
end

-- Disable range checking for all slots on a bar and clear tints
local function DisableRangeCheckForBar(barKey)
    ns._eabReleaseRangeSlots(barKey)
    local buttons = barButtons[barKey]
    if not buttons then return end
    for _, btn in ipairs(buttons) do
        local rfd = EFD(btn)
        if rfd.rangeTinted then
            rfd.rangeTinted = nil
            if btn.UpdateUsable then
                btn:UpdateUsable()
            else
                local ico = btn.icon or btn.Icon
                if ico then ico:SetVertexColor(1, 1, 1) end
            end
        end
    end
end

-- Dormancy edges for range (via ns: the caller, ns.ApplyBarDormancy, lives in
-- EUI_ActionBars_Events.lua). Hide releases the bar's slots; show re-acquires and the sweep
-- repaints from the LIVE API -- repainting from cache would paint every
-- button in-range, since the hide-time release wiped the bar's entries.
ns._eabRangeBarDormancy = function(barKey, dormant)
    if dormant then
        ns._eabReleaseRangeSlots(barKey)
        return
    end
    EnableRangeCheckForBar(barKey)
end

-------------------------------------------------------------------------------
--  Pet Bar: its actions sit in no action slot and the game announces no range
--  change for them, so they are asked on a timer, as Blizzard's own pet bar
--  does. The timer frame is hidden, and its target event unregistered, unless
--  the option is on for the Pet Bar, the bar is on screen (its alpha above 0)
--  and there is a pet bar; without a target it is hidden too. The edges:
--    option, color, profile: EAB:ApplyRangeColoring
--    bar shown / hidden (its driver: pet, vehicle, pet battle): ns.ApplyBarDormancy
--    alpha (mouseover, fades, Bar Opacity): the SetAlpha post-hook below
--    pet bar gained / lost, buttons repainted: the pet handler's full pass
--    (EUI_ActionBars_Setup.lua, PetBarDeferred)
--    target: PLAYER_TARGET_CHANGED on the timer frame
-------------------------------------------------------------------------------
local PET_RANGE_INTERVAL = 0.2

-- Paints the slots whose answer changed; repaint: every slot out of range, for
-- icons that just got their own color back or a new range color. An answer the
-- game keeps secret counts as in range.
local function PaintPetRange(ask, repaint)
    local s = EAB.db.profile.bars.PetBar
    for i, btn in ipairs(barButtons.PetBar) do
        local out = false
        if ask then
            local _, _, _, _, _, _, _, checksRange, inRange = GetPetActionInfo(i)
            if not (issecretvalue and (issecretvalue(checksRange) or issecretvalue(inRange))) then
                out = (checksRange and not inRange) and true or false
            end
        end
        if repaint or out ~= (EFD(btn).rangeTinted == true) then
            ApplyRangeTint(btn, out, s)
        end
    end
end

-- Every edge but the target's lands here. On ns: the pet handler and the
-- dormancy edges call it.
ns._eabPetRangeSync = function()
    local timer = _range.petTimer
    if not timer then return end
    if not (_range.petOn and _range.petSeen and barFrames.PetBar:IsVisible() and PetHasActionBar()) then
        if timer.live then
            timer.live = nil
            timer:UnregisterEvent("PLAYER_TARGET_CHANGED")
            timer:Hide()
            PaintPetRange(false)
        end
        return
    end
    if not timer.live then
        timer.live = true
        timer:RegisterEvent("PLAYER_TARGET_CHANGED")
    end
    local hasTarget = UnitExists("target")
    PaintPetRange(hasTarget, true)
    timer.wait = PET_RANGE_INTERVAL
    timer:SetShown(hasTarget)
end

local function ApplyPetRange(on)
    _range.petOn = on
    local bar = barFrames.PetBar
    if on and bar and not _range.petTimer then
        local timer = ns.TakeShell()
        timer:Hide()
        timer:SetScript("OnUpdate", function(self, elapsed)
            self.wait = self.wait - elapsed
            if self.wait > 0 then return end
            self.wait = PET_RANGE_INTERVAL
            local hasTarget = UnitExists("target")
            PaintPetRange(hasTarget)
            if not hasTarget then self:Hide() end
        end)
        -- UnitExists can still give the old answer while the event runs: the
        -- next update asks, and hides the timer again without a target.
        timer:SetScript("OnEvent", function(self)
            self.wait = 0
            self:Show()
        end)
        _range.petTimer = timer
        _range.petSeen = (_fadeAlpha[bar] or 1) > 0
        hooksecurefunc(bar, "SetAlpha", function(_, a)
            local seen = (issecretvalue and issecretvalue(a)) or a > 0
            if seen ~= _range.petSeen then
                _range.petSeen = seen
                ns._eabPetRangeSync()
            end
        end)
    end
    ns._eabPetRangeSync()
end

function EAB:ApplyRangeColoring()
    -- Set up the event listener BEFORE enabling range checks so any
    -- immediate ACTION_RANGE_CHECK_UPDATE events are caught.
    if not _range.eventFrame then
        -- No offset snapshot needed: GetButtonActionSlot reads the bar
        -- frame's actionpage attribute dynamically for MainBar.
        _range.eventFrame = ns.TakeShell()
        _range.eventFrame:RegisterEvent("ACTION_RANGE_CHECK_UPDATE")
        _range.eventFrame:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
        _range.eventFrame:RegisterEvent("ACTIONBAR_PAGE_CHANGED")
        _range.eventFrame:RegisterEvent("ACTION_USABLE_CHANGED")
        _range.eventFrame:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
        _range.eventFrame:SetScript("OnEvent", function(_, event, slot, inRange, checksRange)
            if event == "ACTION_RANGE_CHECK_UPDATE" then
                if not _range.slots[slot] then return end
                local wasOut = _range.outOfRange[slot]
                local isOut = checksRange and not inRange
                local changed = false
                if isOut and not wasOut then
                    _range.outOfRange[slot] = true
                    changed = true
                elseif not isOut and wasOut then
                    _range.outOfRange[slot] = nil
                    changed = true
                end
                if not changed then return end
                local bars = EAB.db.profile.bars
                -- Slot->buttons map fast path (dispatcher-maintained) avoids
                -- scanning all bars x all buttons per flip. Belt: re-verify
                -- the live slot per hit so a stale entry can only skip, never
                -- mis-tint; paging edges that stale the map also re-acquire
                -- and re-derive range state, healing anything skipped. Dormant
                -- bars skip (reveal repaints from the outOfRange cache).
                local smap = ns._slotBtnMap
                local mapClean = smap and not ns._slotBtnMapDirty
                local hosts = mapClean and smap[slot] or nil
                if hosts then
                    for i = 1, #hosts do
                        local btn = hosts[i]
                        if GetButtonActionSlot(btn) == slot then
                            local bInfo = buttonToBar[btn]
                            local s = bInfo and bars[bInfo.barKey]
                            if s and s.outOfRangeColoring
                                and not ns._eabBarDormant[bInfo.barKey] then
                                ApplyRangeTint(btn, isOut, s)
                            end
                        end
                    end
                else
                    -- Map absent/dirty, or CLEAN BUT MISSING a slot the engine
                    -- is live-flipping (a paging edge remapped hosting with no
                    -- rebuild edge this map sees; modifier paging fires no
                    -- event here). Dropping the flip strands the tint until
                    -- the slot's NEXT transition, accumulating into
                    -- permanently stale bars, so fail OPEN with the full scan
                    -- and retire the map for the next SLOT_CHANGED to rebuild.
                    if mapClean then
                        ns._slotBtnMapDirty = true
                    end
                    for _, info in ipairs(BAR_CONFIG) do
                        local btns = barButtons[info.key]
                        local s = bars[info.key]
                        if btns and s and s.outOfRangeColoring
                            and not ns._eabBarDormant[info.key] then
                            for _, btn in ipairs(btns) do
                                if GetButtonActionSlot(btn) == slot then
                                    ApplyRangeTint(btn, isOut, s)
                                end
                            end
                        end
                    end
                end
            elseif event == "ACTIONBAR_SLOT_CHANGED" then
                -- When a slot changes (paging, drag, etc.), re-enable range
                -- checking for the new action and clear stale tint
                if slot and _range.slots[slot] then
                    if _range.outOfRange[slot] then
                        _range.outOfRange[slot] = nil
                        local bars2 = EAB.db.profile.bars
                        -- Same map fast path + re-verify belt + clean-miss
                        -- fail-open as the flip walk above: an over-skip here
                        -- strands a RED tint on an in-range button.
                        local smap2 = ns._slotBtnMap
                        local mapClean2 = smap2 and not ns._slotBtnMapDirty
                        local hosts2 = mapClean2 and smap2[slot] or nil
                        if hosts2 then
                            for i = 1, #hosts2 do
                                local btn2 = hosts2[i]
                                if GetButtonActionSlot(btn2) == slot then
                                    local bInfo2 = buttonToBar[btn2]
                                    local s2 = bInfo2 and bars2[bInfo2.barKey]
                                    if s2 then
                                        ApplyRangeTint(btn2, false, s2)
                                    end
                                end
                            end
                        else
                            if mapClean2 then
                                ns._slotBtnMapDirty = true
                            end
                            for _, info2 in ipairs(BAR_CONFIG) do
                                local btns2 = barButtons[info2.key]
                                local s2 = bars2[info2.key]
                                if btns2 and s2 then
                                    for _, btn2 in ipairs(btns2) do
                                        if GetButtonActionSlot(btn2) == slot then
                                            ApplyRangeTint(btn2, false, s2)
                                        end
                                    end
                                end
                            end
                        end
                    end
                    if C_ActionBar and C_ActionBar.EnableActionRangeCheck then
                        pcall(C_ActionBar.EnableActionRangeCheck, slot, true)
                    end
                end
                -- Debounce the full re-enable pass so 12+ per-slot fires
                -- during a bar page swap collapse into one deferred call.
                -- anyEnabled gate: feature fully off = no timer, no walk.
                if _range.anyEnabled and not _range.slotPending then
                    _range.slotPending = true
                    C_Timer_After(0, function()
                        _range.slotPending = false
                        for _, info in ipairs(BAR_CONFIG) do
                            local s = EAB.db.profile.bars[info.key]
                            if s and s.outOfRangeColoring then
                                EnableRangeCheckForBar(info.key)
                            end
                        end
                    end)
                end
            elseif event == "ACTIONBAR_PAGE_CHANGED" then
                -- A page flip remaps MainBar action ids with no per-slot
                -- SLOT_CHANGED, so the filled-slot fast lists must rebuild (the
                -- flag belongs to the cooldown walker). Range checks follow the
                -- bar's own page edge instead (ns._eabRangePageEdge): this
                -- event fires before the new page is applied.
                ns._cdFilledDirty = true
            elseif event == "ACTION_USABLE_CHANGED" then
                -- Blizzard resets icon vertex colors on usability changes;
                -- re-apply range tint on any out-of-range buttons.
                -- Bail fast when nothing is out of range (common case).
                if not next(_range.outOfRange) then return end
                for _, info in ipairs(BAR_CONFIG) do
                    local btns = barButtons[info.key]
                    local s = EAB.db.profile.bars[info.key]
                    if btns and s and s.outOfRangeColoring
                        and not ns._eabBarDormant[info.key] then
                        for _, btn in ipairs(btns) do
                            if EFD(btn).rangeTinted then
                                ApplyRangeTint(btn, true, s)
                            end
                        end
                    end
                end
            elseif event == "UPDATE_SHAPESHIFT_FORM" then
                -- Form shifts can fire ACTION_RANGE_CHECK_UPDATE with stale data
                -- before Blizzard settles, so defer a manual IsActionInRange
                -- poll. anyEnabled gate: feature fully off = no closure, no poll.
                if not _range.anyEnabled then return end
                C_Timer_After(0, function()
                    local bars = EAB.db.profile.bars
                    for _, info in ipairs(BAR_CONFIG) do
                        local s = bars[info.key]
                        if s and s.outOfRangeColoring and not info.isPetBar
                            and not ns._eabBarDormant[info.key] then
                            local btns = barButtons[info.key]
                            if btns then
                                for _, btn in ipairs(btns) do
                                    local sl = GetButtonActionSlot(btn)
                                    if sl and C_ActionBar.HasAction(sl) then
                                        local inRange = C_ActionBar.IsActionInRange(sl)
                                        local isOut = (inRange == false)
                                        _range.outOfRange[sl] = isOut or nil
                                        ApplyRangeTint(btn, isOut, s)
                                    else
                                        if sl then _range.outOfRange[sl] = nil end
                                        ApplyRangeTint(btn, false, s)
                                    end
                                end
                            end
                        end
                    end
                end)
            end
        end)
    end

    local anyEnabled = nil
    for _, info in ipairs(BAR_CONFIG) do
        local key = info.key
        local s = self.db.profile.bars[key]
        if info.isPetBar then
            ApplyPetRange(s and s.outOfRangeColoring)
        elseif s and s.outOfRangeColoring then
            anyEnabled = true
            -- The acquire path sweeps: EnableActionRangeCheck fires no initial
            -- event, so slots already out of range need the live poll.
            EnableRangeCheckForBar(key)
        else
            DisableRangeCheckForBar(key)
        end
    end
    -- Standing flag for the event branches above: with the feature off on every
    -- bar the SLOT_CHANGED debounce and form-shift poll schedule NOTHING.
    -- Recomputed on every settings apply -- the single enable/disable funnel.
    _range.anyEnabled = anyEnabled

    -- Hook Blizzard's usability update so our range tint is re-applied
    -- after Blizzard resets the icon vertex color.
    for _, info in ipairs(BAR_CONFIG) do
        local btns = barButtons[info.key]
        if btns then
            for _, btn in ipairs(btns) do
                if not EFD(btn).rangeHooked and btn.UpdateUsable then
                    EFD(btn).rangeHooked = true
                    hooksecurefunc(btn, "UpdateUsable", function(self)
                        if not EFD(self).rangeTinted then return end
                        local slot = GetButtonActionSlot(self)
                        if slot and _range.outOfRange[slot] then
                            local bInfo = buttonToBar[self]
                            local s = bInfo and EAB.db.profile.bars[bInfo.barKey]
                            if s and s.outOfRangeColoring then
                                ApplyRangeTint(self, true, s)
                            end
                        end
                    end)
                end
            end
        end
    end
end

-- Entry point the files after this one re-import by name.
I.GetButtonActionSlot = GetButtonActionSlot
