if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_SharedHelpers.lua
--  Frame data store, third-party skin registry, Edit Mode-safe anchoring and
--  frame placers, Blizzard cast bar ownership and suppression, and small
--  shared helpers (Swiftmend, level colors, faction art, split-module guard
--  tables). Loads right after EllesmereUI_VisibilityRules.lua.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
local _, EUI_NS = ...
EUI_NS = EUI_NS.__euiCoreNS or EUI_NS  -- standalone builds: the core's own table (EllesmereUI.lua)

-------------------------------------------------------------------------------
--  External weak-keyed lookup table for frame state (prevents tainting Blizzard
--  frames). NewFrameData returns a fresh table and its getter; each file keeps
--  its own, so two files never share fields on one frame. The core's pair is
--  stored on EllesmereUI to avoid the 200-local cap in EllesmereUI.lua.
-------------------------------------------------------------------------------
function EllesmereUI.NewFrameData()
    local FFD = setmetatable({}, { __mode = "k" })
    return FFD, function(frame)
        local d = FFD[frame]
        if not d then d = {}; FFD[frame] = d end
        return d
    end
end
if not EllesmereUI._FFD then
    EllesmereUI._FFD, EllesmereUI._GetFFD = EllesmereUI.NewFrameData()
end

-- Stock styles, enable-time catch-up seeds: a profile already on a stock
-- style from before the per-style slots (the Style page did not switch it,
-- so nothing saved the EllesmereUI look's values) keeps those values in its
-- EllesmereUI slot before a seed writes over them, so switching back
-- restores them. `keys` = the module's slot keys (dotted paths one level
-- deep into `p`, as the Style page's SLOT_KEYS). Callers bank only while
-- none of the module's seed stamps is set; an existing slot is never touched.
function EllesmereUI.BankEuiStyleSlot(p, keys)
    if type(p) ~= "table" then return end
    local slots = p._styleSlots
    if type(slots) == "table" and type(slots.eui) == "table" then return end
    if type(slots) ~= "table" then slots = {}; p._styleSlots = slots end
    local out = {}
    for i = 1, #keys do
        local path = keys[i]
        local a, b = path:match("^([^.]+)%.(.+)$")
        if a then
            local s = p[a]
            if type(s) == "table" then out[path] = s[b] end
        else
            out[path] = p[path]
        end
    end
    slots.eui = out
end

-------------------------------------------------------------------------------
--  Third-Party Skin Registration (public API) -- other addons call
--  EllesmereUI.RegisterSkin("TheirAddon", function(S) ... end) to have their frames painted in
--  the EUI house style. This stub only queues: the Blizz UI Enhanced child addon drains the
--  queue at PLAYER_LOGIN (or immediately for late/LoD registrations) and passes the skinning
--  facade S. Queuing keeps registration order-independent -- third-party addons may load before
--  or after the child -- and the API stays callable (a silent no-op) when the child addon is
--  disabled. Developer guide: SKINNING_API.md. Stored on EllesmereUI to avoid the 200-local cap in EllesmereUI.lua.
-------------------------------------------------------------------------------
EllesmereUI._skinRegistry = EllesmereUI._skinRegistry or {}
function EllesmereUI.RegisterSkin(name, applyFn)
    if type(name) ~= "string" or name == "" or type(applyFn) ~= "function" then return end
    local reg = EllesmereUI._skinRegistry
    for i = 1, #reg do
        if reg[i].name == name then return end
    end
    local entry = { name = name, apply = applyFn }
    reg[#reg + 1] = entry
    if EllesmereUI._DispatchSkinRegistration then
        EllesmereUI._DispatchSkinRegistration(entry)
    end
    return true
end

-------------------------------------------------------------------------------
--  Alpha-Zero Visibility Helper
--  For anchor-participating container frames: use alpha 0 + EnableMouse(false)
--  instead of :Hide() so the frame stays in the layout engine with valid bounds.
--  Sub-widgets (icons, text, glows) inside these frames still use :Hide()/:Show().
-------------------------------------------------------------------------------
function EllesmereUI.SetElementVisibility(frame, visible)
    if not frame then return end
    -- A frame turned protected (something secure anchored to it) cannot
    -- toggle its mouse in combat; the alpha still applies.
    local mouseOK = not (InCombatLockdown() and frame:IsProtected())
    if visible then
        frame:SetAlpha(EllesmereUI._GetFFD(frame).restoreAlpha or 1)
        if mouseOK then frame:EnableMouse(EllesmereUI._GetFFD(frame).restoreMouse or false) end
    else
        local a = frame:GetAlpha()
        if not issecretvalue(a) and a > 0 then
            EllesmereUI._GetFFD(frame).restoreAlpha = a
        end
        EllesmereUI._GetFFD(frame).restoreMouse = frame:IsMouseEnabled()
        frame:SetAlpha(0)
        if mouseOK then frame:EnableMouse(false) end
    end
end

-------------------------------------------------------------------------------
--  An Edit Mode system's own child (its Selection box, a resize button) made
--  inert in place while a module of ours owns that frame's spot or size, so
--  Edit Mode cannot pick it up: alpha and mouse only, never reparented (a
--  region its owner still writes stays in its tree). inert = false turns it
--  back on; a caller does that only for a child it turned off itself.
--  GetAlpha can read secret on some widgets in lockdown; a secret skips the
--  compare and re-asserts.
-------------------------------------------------------------------------------
function EllesmereUI.SetEditModeChildInert(f, inert)
    if not f then return end
    local alpha = inert and 0 or 1
    local a = f:GetAlpha()
    if issecretvalue(a) or a ~= alpha then f:SetAlpha(alpha) end
    if f.SetMouseClickEnabled then
        local on = not inert
        if f:IsMouseClickEnabled() ~= on then f:SetMouseClickEnabled(on) end
        if f:IsMouseMotionEnabled() ~= on then f:SetMouseMotionEnabled(on) end
    end
end

-------------------------------------------------------------------------------
--  Anchoring a frame that may be a Blizzard Edit Mode system (ChatFrame1, the
--  action bars, the quest tracker, ...). Edit Mode replaces those frames'
--  SetPoint and ClearAllPoints with Lua overrides that, called from our code,
--  mark Edit Mode's anchor sweep and the frame's snap state as written by us.
--  These call the saved C methods instead; any other frame uses its own.
-------------------------------------------------------------------------------
function EllesmereUI.ClearFramePoints(frame)
    local clear = frame.ClearAllPointsBase or frame.ClearAllPoints
    clear(frame)
end

function EllesmereUI.SetFramePoint(frame, point, relativeTo, relativePoint, x, y)
    local setPoint = frame.SetPointBase or frame.SetPoint
    setPoint(frame, point, relativeTo, relativePoint, x, y)
end

-- Edit Mode's SetScale override, called from our code, re-anchors the system
-- through its SetPoint override and re-runs the managed frame layout; the
-- saved C method only scales, leaving the anchor offsets as they are.
-- keepPosition: an Edit Mode system's offsets are rescaled as the override
-- does it, so the system keeps its spot (Edit Mode's save reads a moved
-- system's anchor back from its geometry times its scale).
function EllesmereUI.SetFrameScale(frame, scale, keepPosition)
    local setScale = frame.SetScaleBase
    if not setScale then
        frame:SetScale(scale)
        return
    end
    local old = keepPosition and frame:GetScale()
    setScale(frame, scale)
    if not old then return end
    local new = frame:GetScale()
    if issecretvalue(old) or issecretvalue(new) or new == old or new <= 0 then return end
    local k = old / new
    for i = 1, frame:GetNumPoints() do
        local p, rel, rp, x, y = frame:GetPoint(i)
        if not (issecretvalue(p) or issecretvalue(rel) or issecretvalue(rp)
                or issecretvalue(x) or issecretvalue(y)) then
            EllesmereUI.SetFramePoint(frame, p, rel, rp, x * k, y * k)
        end
    end
end

-- Edit Mode's Hide override on a system sized to its children (a layout
-- frame: the party, raid and boss frame containers), called from our code,
-- first breaks the snap of every system snapped to it, re-anchoring each one
-- and writing it into the active layout under our taint. This hides through
-- the saved C method instead, so those stay snapped (Edit Mode's own save
-- still breaks snaps to party, raid and boss frames); any other frame uses
-- its own Hide. A protected frame still hides only out of combat. Show has
-- no such override (a plain Show undoes this), except on Blizzard's action
-- bars, whose overrides keep their own shown state, which this leaves as it
-- was.
function EllesmereUI.HideFrame(frame)
    local hide = frame.HideBase or frame.Hide
    hide(frame)
end

-------------------------------------------------------------------------------
--  Frame placers: keep an unprotected Blizzard frame that Blizzard keeps
--  re-anchoring (a bottom managed column frame such as GroupLootContainer) at
--  a spot of ours, with nothing written onto the frame.
--
--  EllesmereUI.SetFramePlacer(frame, owner, fn): owners are tried in the fixed
--  order of PLACER_RANKS, "shifter" (the player's saved spot) before "cdm" (an
--  automatic spot); a new owner adds its rank there. fn(frame, point,
--  relativeTo, relativePoint, x, y) gets the anchor Blizzard last set (an
--  anchor to the parent comes with the parent) and returns the anchor to use,
--  nil to pass to the next owner, or false to pass and be asked again when
--  combat ends (an input it reads is secret); nil from every owner keeps
--  Blizzard's anchor. fn = nil removes the owner, and the last owner leaving
--  puts Blizzard's anchor back. Returns false, registering nothing, for an
--  unknown owner, a value that is not a frame, an fn that is not a function,
--  or a protected, forbidden or anchoring-restricted frame (a secret answer
--  counts as yes).
--  EllesmereUI.RequestFramePlacement(frame): place it again after a saved
--  spot or another input of an owner changed.
--
--  Post-hooks installed at the frame's first registration watch writes from
--  anyone but us. A SetPoint or SetAllPoints marks the frame and a
--  ClearAllPoints does not (Blizzard re-anchors through SetPoint when it
--  shows the frame again). A frame in a managed column (its layoutParent)
--  is placed as the column's Layout returns, whatever ran it, so Blizzard's
--  anchor is never drawn: one post-hook per column, which costs one check
--  while nothing is marked. One hidden frame of ours places every frame
--  still marked from its OnUpdate (the same frame when Blizzard re-anchors
--  from an event, one frame later when it does so from a timer, an
--  animation or another OnUpdate). The anchor such a write leaves is
--  Blizzard's new one, unless the frame then has more than one point: those
--  anchors stay, except that a point a SetPoint adds beside ours (no clear
--  first) puts ours back on alone. A placement or hand-back that cannot run
--  (the frame refused at that moment, or Blizzard's anchor secret) runs
--  again when combat ends. Placer frames are unprotected, so placements run
--  in combat too: the refusal check before every write stands in for a
--  combat gate. An owner fn must not register or remove placers.
-------------------------------------------------------------------------------
do
    local PLACER_RANKS = { shifter = 1, cdm = 2 }
    local NUM_PLACER_RANKS = 0
    for _, rank in pairs(PLACER_RANKS) do
        if rank > NUM_PLACER_RANKS then NUM_PLACER_RANKS = rank end
    end
    local placerStates = setmetatable({}, { __mode = "k" })
    local PlacerRetry

    local function PlacerRefused(frame)
        local v = frame:IsForbidden()
        if issecretvalue(v) or v then return true end
        v = frame:IsProtected()
        if issecretvalue(v) or v then return true end
        if frame.IsAnchoringRestricted then
            v = frame:IsAnchoringRestricted()
            if issecretvalue(v) or v then return true end
        end
        return false
    end

    local function PlacerSet(frame, point, relativeTo, relativePoint, x, y)
        EllesmereUI.ClearFramePoints(frame)
        EllesmereUI.SetFramePoint(frame, point, relativeTo, relativePoint, x, y)
    end

    -- False when SetPoint refused the anchor (an anchor loop): the frame was
    -- left with no points, and the error goes to the error handler. Either
    -- way no point of anyone else is left on the frame.
    local function PlacerApply(frame, st, point, relativeTo, relativePoint, x, y)
        st.applying = true
        local ok, err = pcall(PlacerSet, frame, point, relativeTo, relativePoint, x, y)
        st.applying, st.over = false, false
        if not ok then geterrorhandler()(err) end
        return ok
    end

    -- Runs the state again when combat ends (one keyed entry in the core's
    -- combat queue, however many states wait).
    local function PlacerOwe(st)
        st.owed = true
        EllesmereUI.CombatQueue.Defer("FramePlacerRetry", PlacerRetry)
    end

    local function PlacerResolve(frame, st)
        st.owed = false
        if st.count == 0 and not st.placed then return end
        if PlacerRefused(frame) then
            PlacerOwe(st)
            return
        end
        if st.count == 0 then
            -- A hand-back refused earlier: our anchor is still on the frame.
            st.placed = false
            PlacerApply(frame, st, st.bp, st.br, st.brp, st.bx, st.by)
            return
        end
        if not st.placed then
            -- The frame holds Blizzard's anchor: kept for the owners and the hand-back.
            if frame:GetNumPoints() ~= 1 then return end
            local p, r, rp, x, y = frame:GetPoint(1)
            if issecretvalue(p) or issecretvalue(r) or issecretvalue(rp)
               or issecretvalue(x) or issecretvalue(y) then
                PlacerOwe(st)
                return
            end
            if r == nil then
                -- An anchor to the parent can read back with no relative
                -- frame; an explicit nil would anchor to the screen instead.
                r = frame:GetParent()
                if issecretvalue(r) then
                    PlacerOwe(st)
                    return
                end
            end
            st.bp, st.br, st.brp, st.bx, st.by = p, r, rp, x, y
        end
        local fns = st.fns
        local later = false
        local ok, p, r, rp, x, y
        for rank = 1, NUM_PLACER_RANKS do
            local fn = fns[rank]
            if fn then
                -- An owner that errors passes, so it never stops the others.
                ok, p, r, rp, x, y = pcall(fn, frame, st.bp, st.br, st.brp, st.bx, st.by)
                if not ok then
                    geterrorhandler()(p)
                    p = nil
                elseif p == false then
                    later = true
                end
                if p then break end
            end
        end
        if later then PlacerOwe(st) end
        if p then
            if st.placed and not st.over and p == st.ap and r == st.ar
               and rp == st.arp and x == st.ax and y == st.ay then
                return
            end
            if PlacerApply(frame, st, p, r, rp, x, y) then
                st.placed = true
                st.ap, st.ar, st.arp, st.ax, st.ay = p, r, rp, x, y
                return
            end
        elseif later or not st.placed then
            -- Nothing placed yet, or an owner decides after combat: the
            -- anchor on the frame stays.
            return
        end
        -- No owner wants a spot, or the owner's anchor was refused.
        st.placed = false
        PlacerApply(frame, st, st.bp, st.br, st.brp, st.bx, st.by)
    end

    -- Shown exactly while a state is marked, so its OnUpdate runs only in a
    -- frame where one was.
    local placerDriver = CreateFrame("Frame")
    placerDriver:Hide()

    local function PlacerFlush()
        placerDriver:Hide()
        for frame, st in pairs(placerStates) do
            if st.dirty then
                st.dirty = false
                PlacerResolve(frame, st)
            end
        end
    end
    placerDriver:SetScript("OnUpdate", PlacerFlush)

    -- Post-hook of a managed column's Layout. Whatever runs the layout (an
    -- event, a timer, an animation that ends, the column's own OnUpdate), the
    -- frames it re-anchored are placed as it returns, before anything draws.
    local function PlacerSettle()
        if placerDriver:IsShown() then PlacerFlush() end
    end
    local placerColumns = {}

    local function PlacerMark(st)
        st.dirty = true
        placerDriver:Show()
    end

    PlacerRetry = function()
        for _, st in pairs(placerStates) do
            if st.owed then PlacerMark(st) end
        end
    end

    local function PlacerNewState(frame)
        local st = { fns = {}, count = 0 }
        placerStates[frame] = st
        -- A write from anyone but us (ours run with st.applying set) that
        -- replaces or clears our anchor drops it, owners or not, so a waiting
        -- hand-back has nothing left to do; a SetPoint or SetAllPoints also
        -- asks for a placement while there are owners. A SetPoint on another
        -- point than ours leaves our anchor on the frame beside it (st.over):
        -- it stays ours, and the next placement or hand-back leaves one point.
        hooksecurefunc(frame, "SetPoint", function(_, point)
            if st.applying then return end
            if st.placed and point ~= st.ap then
                st.over = true
            else
                st.placed, st.over = false, false
            end
            if st.count > 0 then PlacerMark(st) end
        end)
        hooksecurefunc(frame, "SetAllPoints", function()
            if st.applying then return end
            st.placed, st.over = false, false
            if st.count > 0 then PlacerMark(st) end
        end)
        hooksecurefunc(frame, "ClearAllPoints", function()
            if not st.applying then st.placed, st.over = false, false end
        end)
        local column = frame.layoutParent
        if type(column) == "table" and type(column.Layout) == "function"
           and not placerColumns[column] then
            placerColumns[column] = true
            hooksecurefunc(column, "Layout", PlacerSettle)
        end
        return st
    end

    function EllesmereUI.SetFramePlacer(frame, owner, fn)
        local rank = PLACER_RANKS[owner]
        if not rank or type(frame) ~= "table" or not frame.IsForbidden
           or (fn ~= nil and type(fn) ~= "function") then
            return false
        end
        local st = placerStates[frame]
        if fn then
            if st and st.fns[rank] == fn then return true end
            if PlacerRefused(frame) then return false end
            st = st or PlacerNewState(frame)
            if not st.fns[rank] then st.count = st.count + 1 end
            st.fns[rank] = fn
            PlacerMark(st)
            return true
        end
        if not (st and st.fns[rank]) then return true end
        st.fns[rank] = nil
        st.count = st.count - 1
        if st.count > 0 then
            PlacerMark(st)
        elseif st.placed then
            -- placed still means the frame holds our anchor (a write that
            -- replaces or clears it drops placed), so Blizzard's recorded
            -- anchor is current. A frame refused right now keeps our anchor,
            -- still marked as ours, until the hand-back can run.
            if PlacerRefused(frame) then
                PlacerOwe(st)
            else
                st.placed = false
                PlacerApply(frame, st, st.bp, st.br, st.brp, st.bx, st.by)
            end
        end
        return true
    end

    function EllesmereUI.RequestFramePlacement(frame)
        local st = placerStates[frame]
        if st and st.count > 0 then PlacerMark(st) end
    end
end

-------------------------------------------------------------------------------
--  The seat of the stock (Blizzard Style) cast bar art on our own cast bars,
--  shared by Unit Frames and Resource Bars, live bars and options previews.
--  Returns: the frame art's reach past the bar on the left, on the right and
--  on top; the spell name's Y nudge in the text box; the timer's on the bar;
--  the spark's extra height, Y nudge and width.
--  forever: the bar wears the WoW Forever art. Its thicker rim, drawn 2px
--  out, would cover the bar's top edge and the border of an icon set flush
--  against the bar, so it sits flush on top and on that side (iconSide:
--  "left" | "right" | nil for no flush icon); the name sits 2px lower to
--  centre in the text box under that rim, the timer 1px lower to centre on
--  the fill the rim leaves; the pip art is tall and thin, so the spark stands
--  4px taller than the bar, 1px lower and 5px wide.
-------------------------------------------------------------------------------
function EllesmereUI.CastChromeGeom(forever, iconSide)
    if not forever then return 2, 2, 2, 0, 0, 0, 0, 8 end
    return iconSide == "left" and 0 or 2, iconSide == "right" and 0 or 2, 0, -2, -1, 4, -1, 5
end

-------------------------------------------------------------------------------
--  Icon crop (a Cropped icon shape): the icon is (1 - 2 x Crop %) of its width
--  tall, and only its top and bottom are cut, so the art keeps its
--  proportions. Crop % is per side, 5..25; unset (or not a number) reads as
--  10, the 80% tall icon every module draws without Adjust Crop. v is the
--  stored setting as saved (nil while unset).
--  EllesmereUI.CropPercent(v): the setting clamped, unset = 10.
--  EllesmereUI.CropFactor(v): the icon's height as a share of its width.
--  EllesmereUI.CropHeight(w, v): that height for width w, rounded to a whole
--  unit (floor(w x factor + 0.5)).
--  EllesmereUI.CropTexCoords(zoom, v): left, right, top, bottom for
--  SetTexCoord: both axes trimmed by the zoom (nil = 0), then the vertical
--  span scaled by the factor. At 10%: z, 1 - z, 0.1 + 0.8z, 0.9 - 0.8z.
--  EllesmereUI.CropRow(get, set, disabled, disabledTooltip): the Adjust Crop
--  slider as a cog row (as EllesmereUI.AuraRadiusRow); get returns the stored
--  value (nil while unset; the row shows it clamped), set takes the slider's.
-------------------------------------------------------------------------------
do
    local CROP_DEFAULT, CROP_MIN, CROP_MAX = 10, 5, 25
    local function CropPercent(v)
        local pct = tonumber(v) or CROP_DEFAULT
        if pct < CROP_MIN then pct = CROP_MIN elseif pct > CROP_MAX then pct = CROP_MAX end
        return pct
    end
    local function CropFactor(v)
        return 1 - 2 * (CropPercent(v) / 100)
    end
    EllesmereUI.CropPercent = CropPercent
    EllesmereUI.CropFactor = CropFactor
    function EllesmereUI.CropHeight(w, v)
        return math.floor(w * CropFactor(v) + 0.5)
    end
    function EllesmereUI.CropTexCoords(zoom, v)
        local z = zoom or 0
        local half = (1 - 2 * z) * CropFactor(v) / 2
        return z, 1 - z, 0.5 - half, 0.5 + half
    end
    function EllesmereUI.CropRow(get, set, disabled, disabledTooltip)
        return { type = "slider", label = "Adjust Crop", min = CROP_MIN, max = CROP_MAX, step = 1,
            tooltip = "How much is trimmed from the icon's top and bottom, as a percentage per side. 10% is the classic cropped look.",
            get = function() return CropPercent(get()) end, set = set,
            disabled = disabled, disabledTooltip = disabledTooltip }
    end
end

-------------------------------------------------------------------------------
--  Blizzard Cast Bar Event Ownership -- standalone cast bar addons claim Blizzard's
--  player/pet cast bars by unregistering their events. oUF's Castbar element writes the same
--  state -- it silences those frames when it enables on the player frame and re-arms them when
--  it disables -- so EUI can hand a user's cast bar back to Blizzard on top of the addon they
--  replaced it with. EUI hides Blizzard's bar by re-parenting it (see SetPlayerCastBarSuppressed),
--  so it never needs the event state changed: wrap anything that flips it in Capture/Restore and only ever undo EUI's own writes.
-------------------------------------------------------------------------------
function EllesmereUI._BlizzCastBars()
    local bars = EllesmereUI._blizzCastBarList
    if bars then return bars end

    bars = {}
    if PlayerCastingBarFrame then bars[#bars + 1] = { frame = PlayerCastingBarFrame, unit = "player" } end
    if PetCastingBarFrame then bars[#bars + 1] = { frame = PetCastingBarFrame, unit = "pet" } end
    EllesmereUI._blizzCastBarList = bars

    for i = 1, #bars do
        local bar = bars[i]
        -- An UnregisterAllEvents outside one of our own Capture/Restore windows is another
        -- addon claiming the frame: EUI drops its claim and records the claim as foreign.
        -- "Foreign" is tracked separately from "not ours" because those are very different states -- see RestoreBlizzCastBarEvents.
        hooksecurefunc(bar.frame, "UnregisterAllEvents", function()
            if not EllesmereUI._blizzCastBarSnapshot then
                bar.owned = false
                bar.foreign = true
            end
        end)
    end
    return bars
end

function EllesmereUI.CaptureBlizzCastBarEvents()
    local bars = EllesmereUI._BlizzCastBars()
    local snapshot = {}
    for i = 1, #bars do
        snapshot[i] = bars[i].frame:IsEventRegistered("UNIT_SPELLCAST_START") and true or false
    end
    EllesmereUI._blizzCastBarSnapshot = snapshot
end

function EllesmereUI.RestoreBlizzCastBarEvents()
    local snapshot = EllesmereUI._blizzCastBarSnapshot
    if not snapshot then return end
    EllesmereUI._blizzCastBarSnapshot = nil

    local bars = EllesmereUI._blizzCastBarList
    for i = 1, #bars do
        local bar = bars[i]
        local live = bar.frame:IsEventRegistered("UNIT_SPELLCAST_START") and true or false
        if live ~= snapshot[i] then
            if not live then
                bar.owned = true
            elseif bar.owned then
                bar.owned = false
            elseif bar.foreign then
                -- Another addon silenced this frame and we just re-registered it
                -- on the way past; put it back the way we found it instead of
                -- resurrecting Blizzard's cast bar next to theirs.
                bar.frame:UnregisterAllEvents()
                bar.frame:Hide()
            else
                -- Registered inside our own window with nobody claiming it.
                -- That is EUI's own bookkeeping having lost track (a silence
                -- that produced no transition to observe), NOT another addon,
                -- so re-silencing here would kill Blizzard's cast bar for the
                -- session with no way back short of a reload. Leave it armed:
                -- a visible Blizzard bar is something the user can turn off, a
                -- dead one is not.
            end
        end
    end
end

-- The cast events Blizzard's bars listen on, registered per unit. Mirrors the set oUF's
-- Castbar element restores when it disables, which is the only path that has ever successfully re-armed these frames.
--
-- SetUnit is deliberately NOT used to re-arm: its body is guarded on `self.unit ~= unit`, and
-- the frame still holds the unit Blizzard assigned at load, so passing that same unit registers
-- nothing at all. Forcing the guard open is worse -- SetUnit runs StopAnims -> StopFinishAnims,
-- which iterates a table that cannot be accessed while tainted, so from addon execution it throws
-- outright ("attempted to iterate a table that cannot be accessed while tainted") and takes down
-- whatever called it. Registering the events directly is what oUF does, is taint-clean, and touches no Blizzard code at all.
local BLIZZ_CAST_EVENTS = {
    "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_EMPOWER_START",
    "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_EMPOWER_STOP",
    "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_EMPOWER_UPDATE",
    "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED",
    "UNIT_SPELLCAST_INTERRUPTIBLE", "UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
}

-- Give Blizzard's cast bars their event wiring back, unless another addon has claimed them.
-- Covers the pet bar too: oUF silences both and only re-arms them from its Castbar element's
-- Disable, so any release path that does not run that (the element was never enabled to begin with) leaves both dead.
function EllesmereUI.RearmBlizzCastBars()
    local bars = EllesmereUI._blizzCastBarList
    if not bars then return end
    for i = 1, #bars do
        local bar = bars[i]
        if not bar.foreign and not bar.frame:IsEventRegistered("UNIT_SPELLCAST_START") then
            bar.owned = false
            for j = 1, #BLIZZ_CAST_EVENTS do
                bar.frame:RegisterUnitEvent(BLIZZ_CAST_EVENTS[j], bar.unit)
            end
            bar.frame:RegisterEvent("PLAYER_ENTERING_WORLD")
            if bar.unit == "pet" then bar.frame:RegisterEvent("UNIT_PET") end
        end
    end
end

-- Arm the ownership hooks at load rather than on first capture. Rearm's only shield against
-- resurrecting a bar a standalone cast bar addon silenced is the foreign flag, and that flag can
-- only be set once the UnregisterAllEvents hooks exist -- a lazy first capture at PLAYER_LOGIN
-- leaves every earlier silence unattributed. File scope runs during the ADDON_LOADED sequence,
-- before any addon's PLAYER_LOGIN handler, so this closes the window to everything except
-- file-scope silences in addons that load before EUI. Guarded on BOTH frames: the list is cached on first build, so building it while either frame is missing would drop that bar for the whole session.
-- A standalone build hooks them only where its module draws a cast bar of its own.
if PlayerCastingBarFrame and PetCastingBarFrame then
    local host = ...
    if type(host) ~= "string" or not host:find("Standalone")
       or host == "EllesmereUIUnitFrames" or host == "EllesmereUIResourceBars" then
        EllesmereUI._BlizzCastBars()
    end
end

-------------------------------------------------------------------------------
--  Shared Player Cast Bar Suppression -- multiple EUI modules can temporarily suppress
--  Blizzard's player cast bar while they render their own. Centralized here so modules cooperate
--  with each other and leave third-party visibility control alone once no EUI module is actively using a replacement bar.
-------------------------------------------------------------------------------
function EllesmereUI.SetPlayerCastBarSuppressed(owner, suppressed)
    if not owner or owner == "" then return end

    local owners = EllesmereUI._playerCastBarSuppressors
    if not owners then
        owners = {}
        EllesmereUI._playerCastBarSuppressors = owners
    end

    if suppressed then
        owners[owner] = true
    else
        owners[owner] = nil
    end

    local blizzBar = PlayerCastingBarFrame
    if not blizzBar then return end

    local shouldSuppress = next(owners) ~= nil
    local hiddenParent = EllesmereUI._playerCastBarHiddenParent

    if shouldSuppress then
        if not hiddenParent then
            hiddenParent = CreateFrame("Frame")
            hiddenParent:Hide()
            EllesmereUI._playerCastBarHiddenParent = hiddenParent
        end

        if blizzBar:GetParent() ~= hiddenParent then
            EllesmereUI._GetFFD(blizzBar).origParent = blizzBar:GetParent()
        end
        EllesmereUI._GetFFD(blizzBar).castBarSuppressed = true

        -- Skip the re-parent while Edit Mode is open: SetParent fires Blizzard's synchronous
        -- layout handlers in this execution, and the UnitFrames Edit-Mode-close hook re-applies this state afterwards.
        if blizzBar:GetParent() ~= hiddenParent
            and not (EditModeManagerFrame and EditModeManagerFrame:IsShown()) then
            blizzBar:SetParent(hiddenParent)
        end

        -- Edit Mode re-anchors the cast bar on every layout apply (spec changes, and every
        -- level-up on WoW Forever); keep re-applying our hidden parent while any EUI owner
        -- suppresses it. The re-park runs in the SAME frame from a one-shot OnUpdate on a
        -- frame of ours (after this frame's handlers, before it renders; a timer showed
        -- Blizzard's bar for a frame), so no addon code runs inside Blizzard's call. In
        -- combat it waits for PLAYER_REGEN_ENABLED instead of being dropped: leaving the
        -- managed layout must not run from addon code in combat, and a dropped re-park
        -- left Blizzard's bar on screen for the rest of the session.
        if not EllesmereUI._GetFFD(blizzBar).setParentHooked then
            EllesmereUI._GetFFD(blizzBar).setParentHooked = true
            local repark = CreateFrame("Frame")
            repark:Hide()
            local function Repark()
                -- Never re-parent while Edit Mode is open: SetParent fires Blizzard's
                -- synchronous layout handlers under addon taint and poisons the manager's state for its next pass (the Edit Mode close hook in UnitFrames re-applies suppression).
                if EllesmereUI._GetFFD(blizzBar).castBarSuppressed
                   and not (EditModeManagerFrame and EditModeManagerFrame:IsShown())
                   and blizzBar:GetParent() ~= EllesmereUI._playerCastBarHiddenParent
                then
                    blizzBar:SetParent(EllesmereUI._playerCastBarHiddenParent)
                end
            end
            repark:SetScript("OnUpdate", function(self)
                self:Hide()
                if InCombatLockdown() then
                    self:RegisterEvent("PLAYER_REGEN_ENABLED")
                else
                    Repark()
                end
            end)
            repark:SetScript("OnEvent", function(self)
                self:UnregisterEvent("PLAYER_REGEN_ENABLED")
                Repark()
            end)
            hooksecurefunc(blizzBar, "SetParent", function(self, newParent)
                if EllesmereUI._GetFFD(self).castBarSuppressed and newParent ~= EllesmereUI._playerCastBarHiddenParent then
                    repark:Show()
                end
            end)
        end

        local selection = blizzBar.Selection
        if selection then
            if not EllesmereUI._GetFFD(selection).suppressed then
                EllesmereUI._GetFFD(selection).restoreAlpha = selection:GetAlpha()
                EllesmereUI._GetFFD(selection).restoreMouse = selection:IsMouseEnabled()
            end
            EllesmereUI._GetFFD(selection).suppressed = true
            selection:SetAlpha(0)
            selection:EnableMouse(false)

            if not EllesmereUI._GetFFD(selection).showHooked then
                EllesmereUI._GetFFD(selection).showHooked = true
                hooksecurefunc(selection, "Show", function(self)
                    -- Deferred: Show fires inside Edit Mode's secure ShowSystemSelections pass; write nothing there.
                    C_Timer.After(0, function()
                        if PlayerCastingBarFrame and EllesmereUI._GetFFD(PlayerCastingBarFrame).castBarSuppressed then
                            self:SetAlpha(0)
                            self:EnableMouse(false)
                        end
                    end)
                end)
            end
        end

        return
    end

    EllesmereUI._GetFFD(blizzBar).castBarSuppressed = false

    -- Hand the bar back to the parent EUI took it from -- but never to one that is itself hidden.
    -- Blizzard parents this bar under PlayerFrame, and Edit Mode re-parents it into a layout frame
    -- that gets hidden on exit, while EUI hides PlayerFrame whenever it renders its own player
    -- frame. Restoring there leaves Blizzard's cast bar fully armed but permanently invisible,
    -- which reads exactly like the suppression never lifted. UIParent is where Edit Mode positions the bar from anyway, and SetParent keeps the existing anchors, so the bar still lands where the user had it.
    local origParent = EllesmereUI._GetFFD(blizzBar).origParent
    local currentParent = blizzBar:GetParent()
    local restoreParent = origParent
    if not restoreParent or not restoreParent.IsVisible or not restoreParent:IsVisible() then
        restoreParent = UIParent
    end

    -- Only ever un-park a bar EUI itself parked: either it is still sitting in our hidden parent,
    -- or an earlier release handed it back to the captured parent and that parent is itself
    -- hidden. Matching the captured parent exactly is what separates "Blizzard's own parent
    -- happens to be hidden" from "another addon parked this bar under its own hidden frame" -- the latter is left alone, since resurrecting it is the bug this whole ownership dance exists to prevent.
    local parkedByUs = (hiddenParent and currentParent == hiddenParent)
        or (origParent and currentParent == origParent
            and currentParent.IsVisible and not currentParent:IsVisible())

    -- The Edit Mode gate can skip this; ApplyBlizzCastbarState re-runs the release on
    -- PLAYER_ENTERING_WORLD and on Edit Mode close, so a bar left parked by a skipped pass is healed as soon as re-parenting is legal.
    if parkedByUs and currentParent ~= restoreParent
        and not (EditModeManagerFrame and EditModeManagerFrame:IsShown()) then
        blizzBar:SetParent(restoreParent)
    end

    local selection = blizzBar.Selection
    if selection and EllesmereUI._GetFFD(selection).suppressed then
        EllesmereUI._GetFFD(selection).suppressed = false
        selection:SetAlpha(EllesmereUI._GetFFD(selection).restoreAlpha or 1)
        selection:EnableMouse(EllesmereUI._GetFFD(selection).restoreMouse or false)
    end

    -- Let Blizzard rebuild its normal event wiring without forcing visibility back on, so profile
    -- switches and UnitFrames/oUF teardown stay compatible with Blizzard's own cast bar logic.
    -- Only when EUI silenced the frame in the first place: a standalone cast bar addon silences
    -- the same frame, and re-registering its events is what pops Blizzard's cast bar back on screen next to theirs once EUI's own cast bar is switched off.
    EllesmereUI.RearmBlizzCastBars()
end

-------------------------------------------------------------------------------
--  Swiftmend Brightness Fix (shared hook utility) -- Blizzard dims Swiftmend's
--  icon via SetVertexColor. Child addons hook every icon that can show it; the
--  hooks keep Swiftmend white and leave other spells' tints alone. Tint args are
--  only stored and passed back, never compared (they can be secret).
-------------------------------------------------------------------------------
do
    local state = {}            -- [tex] = { r, g, b, a, has=, whitened=, passed= }
    local vcGuard, passTint = false, false
    local function isEnabled()
        return not EllesmereUIDB or EllesmereUIDB.brightenSwiftmend ~= false
    end
    local function showsSwiftmend(tex)
        local t = tex:GetTexture()
        return not issecretvalue(t) and t == EllesmereUI._SWIFTMEND_ICON
    end
    local function paint(tex, r, g, b, a)
        vcGuard = true
        tex:SetVertexColor(r, g, b, a or 1)
        vcGuard = false
    end
    local function restore(tex, s)
        s.whitened = false
        if s.has then paint(tex, s[1], s[2], s[3], s[4]) end
    end
    local function onVertexColor(tex, r, g, b, a)
        if vcGuard or not isEnabled() then return end
        local s = state[tex]
        s[1], s[2], s[3], s[4] = r, g, b, a
        s.has, s.whitened, s.passed = true, false, passTint
        if not passTint and showsSwiftmend(tex) then
            paint(tex, 1, 1, 1)
            s.whitened = true
        end
    end
    -- Blizzard tints before it swaps the texture on a page change, so decide
    -- again once the new texture lands.
    local function onTexture(tex)
        if not isEnabled() then return end
        local s = state[tex]
        if showsSwiftmend(tex) then
            if not s.passed then
                paint(tex, 1, 1, 1)
                s.whitened = true
            end
        elseif s.whitened then
            restore(tex, s)
        end
    end
    function EllesmereUI._HookSwiftmendIcon(tex)
        if not tex then return end
        if not state[tex] then
            state[tex] = {}
            hooksecurefunc(tex, "SetVertexColor", onVertexColor)
            hooksecurefunc(tex, "SetTexture", onTexture)
        end
        onTexture(tex)
    end
    -- Option turned off: give whitened icons back the tint last asked for.
    function EllesmereUI._RestoreSwiftmendIcons()
        for tex, s in pairs(state) do
            if s.whitened then restore(tex, s) end
        end
    end
    -- Tints that should show on Swiftmend too (Out of Range coloring).
    function EllesmereUI._SetIconTintPassSwiftmend(tex, r, g, b)
        passTint = true
        tex:SetVertexColor(r, g, b)
        passTint = false
    end
    EllesmereUI._SwiftmendEnabled = isEnabled
    EllesmereUI._SWIFTMEND_SPELL = 18562
    EllesmereUI._SWIFTMEND_ICON  = 134914
end

-- The level to display: the effective one, except on WoW Forever, where it reads
-- -1 for units 10+ above you while UnitLevel still has the real level.
if EllesmereUI.IS_FOREVER then
    function EllesmereUI.UnitShownLevel(unit)
        local lvl = UnitEffectiveLevel(unit)
        if issecretvalue(lvl) or not lvl or lvl >= 0 then return lvl end
        local base = UnitLevel(unit)
        if issecretvalue(base) or not base or base <= 0 then return lvl end
        return base
    end
else
    EllesmereUI.UnitShownLevel = UnitEffectiveLevel
end

-------------------------------------------------------------------------------
--  Level difficulty colors (unit frame and nameplate level text), Blizzard's
--  rule: "??" (level <= 0) red, a unit you cannot attack gold, otherwise the
--  color for its level against yours.
-------------------------------------------------------------------------------
function EllesmereUI.GetLevelDifficultyColor(level, attackable)
    if level <= 0 then return 1, 0.1, 0.1 end
    if not attackable then
        local c = UNIT_LEVEL_NON_ATTACKABLE
        if c then return c.r, c.g, c.b end
        return 1, 0.82, 0
    end
    local mine = UnitEffectiveLevel("player")
    if issecretvalue and issecretvalue(mine) then return nil end
    if EllesmereUI.IS_FOREVER then
        -- WoW Forever's own nameplate rule (the vanilla one): grey past the
        -- trivial range, green 3+ below, yellow within 2, orange 3-4 above, red 5+.
        local diff = level - mine
        local fc
        if diff < -C_QuestLog.GetTrivialRange() then fc = TRIVIAL_DIFFICULTY_COLOR
        elseif diff <= -3 then fc = EASY_DIFFICULTY_COLOR
        elseif diff <= 2 then fc = FAIR_DIFFICULTY_COLOR
        elseif diff <= 4 then fc = DIFFICULT_DIFFICULTY_COLOR
        else fc = IMPOSSIBLE_DIFFICULTY_COLOR end
        if fc then return fc.r, fc.g, fc.b end
        return nil
    end
    local c = (GetRelativeDifficultyColor and GetRelativeDifficultyColor(mine, level))
        or (GetQuestDifficultyColor and GetQuestDifficultyColor(level))
    if c then return c.r, c.g, c.b end
end
-- For a unit; nil when the level or attackability cannot be read (secret).
-- includeFriendly: friendly units get their difficulty color too, not gold.
function EllesmereUI.GetLevelColor(unit, level, includeFriendly)
    local sv = issecretvalue
    if level == nil or (sv and sv(level)) then return nil end
    if includeFriendly then return EllesmereUI.GetLevelDifficultyColor(level, true) end
    local attackable = UnitCanAttack("player", unit)
    if sv and sv(attackable) then return nil end
    return EllesmereUI.GetLevelDifficultyColor(level, attackable)
end
function EllesmereUI.ColorText(text, r, g, b)
    if not r then return text end
    return ("|cff%02x%02x%02x%s|r"):format(math.floor(r * 255 + 0.5),
        math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5), text)
end

-------------------------------------------------------------------------------
--  Faction badge art, shared by the unit frame and nameplate faction indicators
--  and their options previews. Each style is a Horde/Alliance pair, an atlas or a
--  file; "%s" takes the faction ("lower" = lowercased, "num" = 1 Horde / 2 Alliance).
--  "coords" crops a file whose art does not fill it (the Classic banner sits in the
--  top-left 42 of 64 pixels).
--  Unknown styles fall back to "pvp", the default.
--  Proportions: a caller's square is a box (EllesmereUI.FitFactionArt), and the art
--  sits centred inside it at its own width and height: an atlas's, read from the game
--  (the PvP Emblem's Alliance art is 28 x 41, the crest 82 x 92 / 88 x 101); the file
--  styles are square (game icons, and the Classic banner's square crop).
-------------------------------------------------------------------------------
EllesmereUI.FACTION_ART = {
    crest     = { atlas = "talenttree-%s-cornerlogo", lower = true },
    pvp       = { atlas = "UI-HUD-UnitFrame-Player-PVP-%sIcon" },
    honor     = { atlas = "honorsystem-portrait-%s", lower = true, badge = true },
    poi       = { atlas = "poi-%s", lower = true },
    classic   = { file = "Interface\\TargetingFrame\\UI-PVP-%s", coords = { 0, 0.65625, 0, 0.65625 } },
    banner    = { file = "Interface\\Icons\\INV_BannerPVP_0%s", num = true },
    honoricon = { file = "Interface\\Icons\\PVPCurrency-Honor-%s" },
    friends   = { file = "Interface\\FriendsFrame\\PlusManz-%s" },
}
EllesmereUI.FACTION_ART_ORDER = { "crest", "pvp", "honor", "poi", "classic", "banner", "honoricon", "friends" }
EllesmereUI.FACTION_ART_LABELS = {
    crest = "Faction Crest", pvp = "PvP Emblem", honor = "Honor Portrait", poi = "Map Flag", classic = "Classic Banner",
    banner = "Banner Icon", honoricon = "Honor Icon", friends = "Friends Crest",
}
-- Honor Portrait is an empty hexagon; the unit's honor badge is drawn on top (30 on 50).
-- Returns that badge's file id, or nil. Callers pass it to SetFactionArt and memoize it.
local HONOR_BADGE_RATIO = 30 / 50
local honorBadgeFiles = {}
function EllesmereUI.FactionBadgeFor(style, unit)
    local art = EllesmereUI.FACTION_ART[style]
    if not (art and art.badge and unit) then return nil end
    local level = UnitHonorLevel and UnitHonorLevel(unit)
    if issecretvalue(level) or not level or level <= 0 then return nil end
    local file = honorBadgeFiles[level]
    if file == nil then
        local info = C_PvP and C_PvP.GetHonorRewardInfo and C_PvP.GetHonorRewardInfo(level)
        file = (info and info.badgeFileDataID) or false
        honorBadgeFiles[level] = file
    end
    return file or nil
end

-- The badge sits on a frame that follows the faction texture (textures cannot be parents);
-- the texture's Show/Hide/alpha/desaturation are mirrored onto it.
local function GetBadgeHost(tex)
    local host = tex._honorBadgeHost
    if host then return host end
    local par = tex:GetParent()
    host = CreateFrame("Frame", nil, par)
    host:SetAllPoints(tex)
    host:SetFrameLevel(par:GetFrameLevel() + 1)
    host:Hide()
    host:SetAlpha(tex:GetAlpha())
    local icon = host:CreateTexture(nil, "OVERLAY")
    icon:SetPoint("CENTER")
    icon:SetDesaturated(tex:IsDesaturated())
    host.icon = icon
    host:SetScript("OnSizeChanged", function(_, w)
        local s = w * HONOR_BADGE_RATIO
        icon:SetSize(s, s)
    end)
    hooksecurefunc(tex, "Hide", function() host:Hide() end)
    hooksecurefunc(tex, "Show", function() if host.wanted then host:Show() end end)
    hooksecurefunc(tex, "SetAlpha", function(_, a) host:SetAlpha(a) end)
    hooksecurefunc(tex, "SetDesaturated", function(_, d) icon:SetDesaturated(d) end)
    tex._honorBadgeHost = host
    return host
end

local function SetBadge(tex, file)
    local host = tex._honorBadgeHost
    if not file then
        if host then host.wanted = false; host:Hide() end
        return
    end
    host = host or GetBadgeHost(tex)
    host.icon:SetTexture(file)
    local w = tex:GetWidth()
    if w and w > 0 then
        local s = w * HONOR_BADGE_RATIO
        host.icon:SetSize(s, s)
    end
    host.wanted = true
    if tex:IsShown() then host:Show() end
end

-- width / height of an atlas, read once per name (1 for a name the client lacks).
local atlasAspect = {}
local function AtlasAspect(name)
    local a = atlasAspect[name]
    if a == nil then
        local info = C_Texture.GetAtlasInfo(name)
        local w, h = info and info.width, info and info.height
        a = (w and h and w > 0 and h > 0) and (w / h) or 1
        atlasAspect[name] = a
    end
    return a
end

-- The art's size inside its box: the longer side fills it.
local function FitArt(tex)
    local box = tex._facBox
    if not box then return end
    local a = tex._facAspect or 1
    if a >= 1 then tex:SetSize(box, box / a) else tex:SetSize(box * a, box) end
end

-- Sizes a faction texture for an sz x sz box. The caller anchors the texture by its
-- CENTER on the box's centre (EllesmereUI.FactionBoxCenter for a box placed by a
-- corner or an edge), so art narrower or shorter than the box stays centred in it.
function EllesmereUI.FitFactionArt(tex, sz)
    tex._facBox = sz
    FitArt(tex)
end

-- The offset from a box's anchor point to its centre, for an sz x sz box anchored
-- by `point` ("TOPLEFT", "RIGHT", "CENTER", ...).
function EllesmereUI.FactionBoxCenter(point, sz)
    local half = sz / 2
    local dx = point:find("LEFT", 1, true) and half or (point:find("RIGHT", 1, true) and -half) or 0
    local dy = point:find("TOP", 1, true) and -half or (point:find("BOTTOM", 1, true) and half) or 0
    return dx, dy
end

function EllesmereUI.SetFactionArt(tex, style, faction, badgeFile)
    SetBadge(tex, badgeFile)
    local art = EllesmereUI.FACTION_ART[style] or EllesmereUI.FACTION_ART.pvp
    -- The resolved atlas or file name is built once per style and faction and kept
    -- on the style's entry (art.Horde / art.Alliance).
    local name = art[faction]
    if not name then
        local key = faction
        if art.lower then
            key = faction:lower()
        elseif art.num then
            key = (faction == "Horde") and "1" or "2"
        end
        name = (art.atlas or art.file):format(key)
        art[faction] = name
    end
    if art.atlas then
        -- SetAtlas keeps an earlier SetTexCoord (e.g. the Classic banner's crop)
        -- unless told to reset it, so clear it first and ask for the reset too.
        tex:SetTexCoord(0, 1, 0, 1)
        tex:SetAtlas(name, false, nil, true)
        tex._facAspect = AtlasAspect(name)
    else
        tex:SetTexture(name)
        local c = art.coords
        if c then tex:SetTexCoord(c[1], c[2], c[3], c[4]) else tex:SetTexCoord(0, 1, 0, 1) end
        tex._facAspect = 1
    end
    FitArt(tex)
end

-------------------------------------------------------------------------------
--  Secret values (12.1): the one test every module uses, and the string reader
--  that gives back a readable, non-empty string or nil. Hot paths import both
--  as locals; no module keeps a copy.
-------------------------------------------------------------------------------
local issecretvalue = issecretvalue or function() return false end
function EllesmereUI.IsSecret(v)
    return v ~= nil and issecretvalue(v)
end
function EllesmereUI.PlainString(v)
    -- The secrecy test comes first: comparing a secret string raises.
    if type(v) == "string" and not issecretvalue(v) and v ~= "" then return v end
    return nil
end

-------------------------------------------------------------------------------
--  EllesmereUI.BuildWindowShell(frame, opts): the EllesmereUI window look on a
--  window of ours, as Blizzard Skins+' window shell draws a skinned window at
--  its EllesmereUI style, whatever that module's settings say (it need not be
--  loaded): the stone backdrop cover-fit under a 62% black wash, a black title
--  bar at 50%, and the window border atlas over the content (a 1 px gray line
--  on a client without the atlas). Build once per frame: the backdrop refits
--  on the frame's own size changes.
--    opts.topBar   the title bar's height (25), false for none
--    opts.border   false for no edge (a backdrop alone, for an area inside a
--                  window)
--    opts.onClose  a close button in the bar's right end (the house close
--                  glyph), calling onClose on a click
--  Returns { bg, wash, topBar, border, close }; border is the frame over the
--  content that carries the edge (frame level + 6, no mouse), nil with
--  border = false.
-------------------------------------------------------------------------------
local SHELL_ART = "Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png"
local SHELL_ASPECT = 561 / 433      -- the art's part the shell shows
local SHELL_L, SHELL_R, SHELL_T, SHELL_B = 0.25, 1, 0, 0.75
local SHELL_EDGE = "AdventureMap_TopBorder"
local SHELL_CLOSE = "uitools-icon-close"

local function AtlasExists(name)
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

local function FitShellArt(tex, w, h)
    if not (w and h) or issecretvalue(w) or issecretvalue(h) or w <= 0 or h <= 0 then return end
    local l, r, t, b = SHELL_L, SHELL_R, SHELL_T, SHELL_B
    local ratio = w / h
    if ratio > SHELL_ASPECT then
        local trim = (b - t) * (1 - SHELL_ASPECT / ratio) / 2
        t, b = t + trim, b - trim
    else
        local trim = (r - l) * (1 - ratio / SHELL_ASPECT) / 2
        l, r = l + trim, r - trim
    end
    tex:SetTexCoord(l, r, t, b)
end

function EllesmereUI.BuildWindowShell(frame, opts)
    local shell = {}
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetTexture(SHELL_ART)
    bg:SetAllPoints(frame)
    shell.bg = bg
    local wash = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    wash:SetColorTexture(0, 0, 0, 0.62)
    wash:SetAllPoints(frame)
    shell.wash = wash
    local barH = opts and opts.topBar
    if barH ~= false then
        barH = type(barH) == "number" and barH or 25
        local bar = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
        bar:SetColorTexture(0, 0, 0, 0.5)
        bar:SetPoint("TOPLEFT")
        bar:SetPoint("TOPRIGHT")
        bar:SetHeight(barH)
        shell.topBar = bar
    end

    if not (opts and opts.border == false) then
        local border = CreateFrame("Frame", nil, frame)
        border:SetAllPoints(frame)
        border:SetFrameLevel(frame:GetFrameLevel() + 6)
        if AtlasExists(SHELL_EDGE) then
            local edge = border:CreateTexture(nil, "OVERLAY", nil, 7)
            edge:SetAtlas(SHELL_EDGE)
            edge:SetAllPoints(border)
        else
            EllesmereUI.MakeBorder(border, 0.2, 0.2, 0.2, 1, EllesmereUI.PanelPP)
        end
        shell.border = border
    end

    local onClose = opts and opts.onClose
    if onClose then
        local h = shell.topBar and barH or 25
        local close = CreateFrame("Button", nil, frame)
        close:SetSize(h, h)
        close:SetPoint("CENTER", frame, "TOPRIGHT", -13, -h / 2)
        local glyph = close:CreateTexture(nil, "OVERLAY")
        if AtlasExists(SHELL_CLOSE) then
            glyph:SetAtlas(SHELL_CLOSE)
        else
            glyph:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png")
        end
        glyph:SetSize(14, 14)
        glyph:SetPoint("CENTER")
        glyph:SetVertexColor(1, 1, 1, 0.75)
        close:SetScript("OnEnter", function() glyph:SetVertexColor(1, 1, 1, 1) end)
        close:SetScript("OnLeave", function() glyph:SetVertexColor(1, 1, 1, 0.75) end)
        close:SetScript("OnClick", function() onClose() end)
        shell.close = close
    end

    frame:HookScript("OnSizeChanged", function(_, w, h) FitShellArt(bg, w, h) end)
    FitShellArt(bg, frame:GetSize())
    return shell
end

-- Paints tex with the shell's art as a w x h window shows it (its TexCoord fitted).
function EllesmereUI.PaintShellArt(tex, w, h)
    tex:SetTexture(SHELL_ART)
    FitShellArt(tex, w, h)
end

-------------------------------------------------------------------------------
--  EllesmereUI.Gradient: the one painter of a two-color gradient on a texture
--  of ours (a bar fill, a background), for every module.
--    Paint(tex, dir, sr, sg, sb, sa, er, eg, eb, ea, setVC) -> true when shown
--      dir "HORIZONTAL" (start left) or "VERTICAL" (start bottom). Paints only
--      when the direction or a color changed since this texture's last Paint or
--      Flat. Texture:SetGradient refuses secret colors from addon code
--      (AllowedWhenUntainted), so a secret input paints the start color flat
--      instead and returns false. setVC(tex, r, g, b, a): the writer of the
--      texture's flat color (the white written first, and that fallback) when
--      the owner wraps SetVertexColor or the fill is a status bar's color;
--      default tex:SetVertexColor.
--    Repaint(...): Paint, for an owner whose other code may have written the
--      texture's color since (its own flat pass right before), so it always paints.
--    Flat(tex, r, g, b, a, setVC): a flat color through the same memo.
--    Forget(tex): the texture's color was written some other way; the next
--      Paint or Flat paints.
--  Never on a Blizzard texture or for text (no color gradient exists for a
--  font string). The memo is weak-keyed: nothing is written on the texture.
--  Each texture's memo table is made once and kept: Repaint, a secret write and
--  Forget only mark it stale (m.ok false), so painting allocates nothing after
--  a texture's first paint (bars repaint on health and power events).
-------------------------------------------------------------------------------
do
    local G = {}
    EllesmereUI.Gradient = G
    local memo = setmetatable({}, { __mode = "k" })
    local colorA, colorB = CreateColor(1, 1, 1, 1), CreateColor(1, 1, 1, 1)

    -- The texture's color may no longer be what its memo says.
    local function Stale(tex)
        local m = memo[tex]
        if m then m.ok = false end
    end

    local function Write(tex, setVC, r, g, b, a)
        if setVC then setVC(tex, r, g, b, a) else tex:SetVertexColor(r, g, b, a) end
    end

    function G.Paint(tex, dir, sr, sg, sb, sa, er, eg, eb, ea, setVC)
        sa, ea = sa or 1, ea or 1
        if issecretvalue(sr) or issecretvalue(sg) or issecretvalue(sb) or issecretvalue(sa)
            or issecretvalue(er) or issecretvalue(eg) or issecretvalue(eb) or issecretvalue(ea) then
            Stale(tex)
            Write(tex, setVC, sr, sg, sb, sa)
            return false
        end
        dir = dir == "VERTICAL" and "VERTICAL" or "HORIZONTAL"
        local m = memo[tex]
        if m and m.ok and m.grad and m.dir == dir and m[1] == sr and m[2] == sg and m[3] == sb and m[4] == sa
            and m[5] == er and m[6] == eg and m[7] == eb and m[8] == ea then
            return true
        end
        if not m then
            m = {}
            memo[tex] = m
        end
        m.ok, m.grad, m.dir = true, true, dir
        m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8] = sr, sg, sb, sa, er, eg, eb, ea
        Write(tex, setVC, 1, 1, 1, 1)
        colorA:SetRGBA(sr, sg, sb, sa)
        colorB:SetRGBA(er, eg, eb, ea)
        tex:SetGradient(dir, colorA, colorB)
        return true
    end

    function G.Repaint(tex, ...)
        Stale(tex)
        return G.Paint(tex, ...)
    end

    function G.Flat(tex, r, g, b, a, setVC)
        a = a or 1
        if issecretvalue(r) or issecretvalue(g) or issecretvalue(b) or issecretvalue(a) then
            Stale(tex)
            Write(tex, setVC, r, g, b, a)
            return
        end
        local m = memo[tex]
        if m and m.ok and not m.grad and m[1] == r and m[2] == g and m[3] == b and m[4] == a then return end
        if not m then
            m = {}
            memo[tex] = m
        end
        m.ok, m.grad, m.dir = true, false, nil
        m[1], m[2], m[3], m[4] = r, g, b, a
        Write(tex, setVC, r, g, b, a)
    end

    function G.Forget(tex)
        Stale(tex)
    end

    -- Solid(tex, dir, sr, sg, sb, sa, er, eg, eb, ea): a solid-color texture
    -- (SetColorTexture: a bar or panel background). With dir, the Gradient over
    -- a white texture color; with dir nil, the flat start color, and the vertex
    -- color put back to white only on a texture a Gradient tinted (any other
    -- texture takes exactly the one SetColorTexture it took before). Every
    -- writer of such a texture's color goes through Solid.
    local tinted = setmetatable({}, { __mode = "k" })
    function G.Solid(tex, dir, sr, sg, sb, sa, er, eg, eb, ea)
        if dir then
            tinted[tex] = true
            tex:SetColorTexture(1, 1, 1, 1)
            return G.Repaint(tex, dir, sr, sg, sb, sa, er, eg, eb, ea)
        end
        -- White first, then the color: an owner that turns SetColorTexture into
        -- a vertex tint (a textured background) keeps its tint.
        if tinted[tex] then
            tinted[tex] = nil
            Stale(tex)
            tex:SetVertexColor(1, 1, 1, 1)
        end
        tex:SetColorTexture(sr, sg, sb, sa or 1)
        return false
    end

    -- Ramp(t, sr, sg, sb, sa, er, eg, eb, ea) -> r, g, b, a: the color at t
    -- (0 = start, 1 = end) of a gradient across a row of pieces (pips, runes,
    -- segments), each piece then painted flat by its owner. A secret input
    -- answers the start color as given.
    function G.Ramp(t, sr, sg, sb, sa, er, eg, eb, ea)
        sa, ea = sa or 1, ea or 1
        if issecretvalue(sr) or issecretvalue(sg) or issecretvalue(sb) or issecretvalue(sa)
            or issecretvalue(er) or issecretvalue(eg) or issecretvalue(eb) or issecretvalue(ea) then
            return sr, sg, sb, sa
        end
        if t <= 0 then return sr, sg, sb, sa end
        if t >= 1 then return er, eg, eb, ea end
        return sr + (er - sr) * t, sg + (eg - sg) * t, sb + (eb - sb) * t, sa + (ea - sa) * t
    end
end

-------------------------------------------------------------------------------
--  EllesmereUI.GradientEndColor(mode, classToken, powerToken, r, g, b, a)
--    -> r, g, b, a
--  The end color a gradient paints, from its End mode (<x>GradientEndMode) and
--  its picked end color r, g, b, a. mode nil: the picked color unchanged (one
--  compare, today's paint). "class": the class color of classToken (nil: the
--  player's; false: none); "power": the power color of powerToken, a token such
--  as "MANA" (nil: the player's; false: none); "accent": the accent color. A
--  unit element passes its unit's token, or false for a unit without one (nil
--  would read the player's). The picked alpha a is
--  kept. A secret or missing token, an unknown mode or no color found answers
--  the picked color (Texture:SetGradient refuses a secret color). A module
--  reads the mode where it materializes its settings, never per event.
-------------------------------------------------------------------------------
function EllesmereUI.GradientEndColor(mode, classToken, powerToken, r, g, b, a)
    if mode == nil then return r, g, b, a end
    local c
    if mode == "class" then
        if issecretvalue(classToken) then return r, g, b, a end
        if classToken == nil then classToken = EllesmereUI._playerClass end
        if classToken == nil or issecretvalue(classToken) then return r, g, b, a end
        c = EllesmereUI.GetClassColor(classToken)
        -- An unknown token reads the shared white: no color found.
        if c == EllesmereUI._COLOR_WHITE then return r, g, b, a end
    elseif mode == "power" then
        if issecretvalue(powerToken) then return r, g, b, a end
        if powerToken == nil then
            local _
            _, powerToken = UnitPowerType("player")
        end
        if powerToken == nil or issecretvalue(powerToken) then return r, g, b, a end
        c = EllesmereUI.GetPowerColor(powerToken)
    elseif mode == "accent" then
        local ar, ag, ab = EllesmereUI.GetAccentColor()
        if ar == nil then return r, g, b, a end
        return ar, ag, ab, a
    else
        return r, g, b, a
    end
    if not c then return r, g, b, a end
    return c.r, c.g, c.b, a
end

-------------------------------------------------------------------------------
--  Power text formats ("smart", "curpp", "perpp", ...): WoW Forever offers no
--  Smart Text, which chooses percent or value by spec, and Forever has no
--  specs. There a saved "smart" reads as the value (Power Value, "curpp"; the
--  Unit Frames smart rule, EllesmereUI.IsSmartPowerPercent, answers no there),
--  and every format list leaves it out. Stored values moved once
--  (forever_power_text_value_v1, EllesmereUI_Migration.lua).
-------------------------------------------------------------------------------
function EllesmereUI.PowerTextFormat(fmt)
    if fmt == "smart" and EllesmereUI.IS_FOREVER then return "curpp" end
    return fmt
end
-- A format dropdown's order list for this client: the same table, or on WoW
-- Forever a copy without "smart".
function EllesmereUI.PowerTextFormatOrder(order)
    if not EllesmereUI.IS_FOREVER then return order end
    local out = {}
    for i = 1, #order do
        if order[i] ~= "smart" then out[#out + 1] = order[i] end
    end
    return out
end

-------------------------------------------------------------------------------
--  Guard table of a split module: the main file's names that its part files
--  re-import. setters maps Set<Name> to a list in t; Set<Name>(v) hands v to
--  every function in that list, and a function added to the list after a
--  Set<Name> call gets the last value at once (registered as
--  list[#list + 1] = fn: table.insert sets raw and skips that). broken starts
--  false (a file chain that guards on t.last ignores it). Reading a name the
--  table lacks raises at the reader; label names the owner in that message
--  (default "ns"). The parent's own chain calls the private copy on EUI_NS, so
--  the parent's namespace never passes through a public slot.
-------------------------------------------------------------------------------
do
    local function NewFanOut(list)
        local has, cur = false, nil
        setmetatable(list, { __newindex = function(l, i, fn)
            rawset(l, i, fn)
            if has then fn(cur) end
        end })
        return function(v)
            has, cur = true, v
            for i = 1, #list do list[i](v) end
        end
    end

    local function NewInternals(ns, field, t, setters, label)
        local name = (label or "ns") .. "." .. field
        if setters then
            for setter, listName in pairs(setters) do
                local list = t[listName]
                if type(list) ~= "table" then
                    error(name .. ": " .. setter .. " has no list " .. tostring(listName), 2)
                end
                t[setter] = NewFanOut(list)
            end
        end
        t.broken = false
        ns[field] = setmetatable(t, { __index = function(_, k)
            error(name .. " has no entry " .. tostring(k), 2)
        end })
        return ns[field]
    end
    EUI_NS.NewInternals = NewInternals
    EllesmereUI.NewInternals = NewInternals
end

-------------------------------------------------------------------------------
--  Detached portrait click buttons (Unit Frames and Party Frames)
--  A detached portrait floats outside its unit button, so clicks on it fall
--  through to the world. While a module's Clickable Portrait is on, a second
--  secure unit button for the same unit covers the portrait, set up like the
--  owner's own: target on left-click, the secure menu on right-click, and
--  handed to click-casting, so Blizzard's native click casting, EUI's engine
--  and click-cast addons bind it as they bind the owner. Hover replays the
--  owner's own hover work through the module's callbacks.
--  The overlay is parented to the owner and anchored to it by measured
--  offsets, never to the backdrop: a protected frame anchored to the backdrop
--  would lock the backdrop's anchors in combat. Built on the first wanted
--  sync; out of combat only (in combat it re-runs at combat end).
--    owner : the unit button the portrait belongs to
--    cfg   : one static table per module:
--      wanted(owner)   -> true while the overlay should cover the portrait
--      backdrop(owner) -> the portrait backdrop frame
--      onEnter(owner), onLeave(owner) -> the owner's own hover work
--      register(btn)   -> hands the overlay to click-casting
--      parentUnit      -> true: the unit resolves through the owner (header
--                         buttons, whose unit moves in combat); else the
--                         owner's unit attribute is copied once
--  Returns true while the owner wants the overlay (placed, or waiting for a
--  rect); nil when it does not, and in combat.
-------------------------------------------------------------------------------
do
    local overlays = setmetatable({}, { __mode = "k" })  -- owner -> overlay
    local pending = setmetatable({}, { __mode = "k" })   -- owner -> cfg, awaiting a rect
    local placed = setmetatable({}, { __mode = "k" })    -- overlay -> its last offsets and size

    local function OverlayEnter(self)
        local cfg = self._euiPtCfg
        if cfg and cfg.onEnter then cfg.onEnter(self:GetParent()) end
    end
    local function OverlayLeave(self)
        local cfg = self._euiPtCfg
        if cfg and cfg.onLeave then cfg.onLeave(self:GetParent()) end
    end

    local Sync
    Sync = function(owner, cfg)
        local btn = overlays[owner]
        if not btn and not cfg.wanted(owner) then return end
        if InCombatLockdown() then
            EllesmereUI.CombatQueue.Defer(owner, function() Sync(owner, cfg) end)
            return
        end
        if not cfg.wanted(owner) then
            pending[owner] = nil
            btn:Hide()
            return
        end
        if not btn then
            local name = owner:GetName()
            btn = CreateFrame("Button", name and (name .. "PortraitClick"), owner, "SecureUnitButtonTemplate")
            if cfg.parentUnit then
                btn:SetAttribute("useparent-unit", true)
            else
                btn:SetAttribute("unit", owner:GetAttribute("unit"))
            end
            -- Only the unit and raid frames modules come here; a standalone build of
            -- another module leaves EllesmereUI_Kick.lua, which defines these two, out.
            if EllesmereUI.SetLeftClickTarget then EllesmereUI.SetLeftClickTarget(btn) end
            btn:SetAttribute("toggleForVehicle", true)
            btn:RegisterForClicks("AnyUp")
            if EllesmereUI.AttachSecureUnitMenu then EllesmereUI.AttachSecureUnitMenu(btn) end
            btn._euiPtCfg = cfg
            btn:HookScript("OnEnter", OverlayEnter)
            btn:HookScript("OnLeave", OverlayLeave)
            overlays[owner] = btn
            if cfg.register then cfg.register(btn) end
            -- An owner never shown yet has no rect to measure: measure on its first show.
            owner:HookScript("OnShow", function(o)
                local c = pending[o]
                if c then Sync(o, c) end
            end)
        end
        local bd = cfg.backdrop(owner)
        local fl, ft = owner:GetLeft(), owner:GetTop()
        local bl, bt = bd:GetLeft(), bd:GetTop()
        if not (fl and ft and bl and bt) then
            pending[owner] = cfg
            btn:Hide()
            return true
        end
        pending[owner] = nil
        -- Placed again only when the portrait moved or resized against the owner.
        local k = bd:GetEffectiveScale() / owner:GetEffectiveScale()
        local x, y = bl * k - fl, bt * k - ft
        local w, h = bd:GetWidth() * k, bd:GetHeight() * k
        local r = placed[btn]
        if not r then r = {}; placed[btn] = r end
        if r.x ~= x or r.y ~= y or r.w ~= w or r.h ~= h then
            r.x, r.y, r.w, r.h = x, y, w, h
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", owner, "TOPLEFT", x, y)
            btn:SetSize(w, h)
        end
        -- The layer is read back from the overlay: a strata change on the owner moves it too.
        local strata = bd:GetFrameStrata()
        if btn:GetFrameStrata() ~= strata then btn:SetFrameStrata(strata) end
        local level = bd:GetFrameLevel() + 1
        if btn:GetFrameLevel() ~= level then btn:SetFrameLevel(level) end
        btn:Show()
        return true
    end
    EllesmereUI.SyncPortraitClick = Sync
end

-- 3D models ignore parent alpha, UIParent's too: UIScaledAlpha applies a UIParent
-- fade to a model's mirrored alpha; OnUIAlphaChanged hooks UIParent:SetAlpha lazily.
do
    local listeners, lastAlpha
    local function Notify()
        -- The listeners' one input is UIParent's alpha: a SetAlpha that repeats the last
        -- one moves nothing. A secret alpha cannot be compared, so it always notifies.
        local ui = UIParent:GetAlpha()
        if issecretvalue(ui) then
            lastAlpha = nil
        elseif ui == lastAlpha then
            return
        else
            lastAlpha = ui
        end
        for i = 1, #listeners do listeners[i]() end
    end
    function EllesmereUI.UIScaledAlpha(a)
        local ui = UIParent:GetAlpha()
        if issecretvalue(ui) or ui >= 1 then return a end
        if issecretvalue(a) then return ui <= 0 and 0 or a end
        return a * ui
    end
    function EllesmereUI.OnUIAlphaChanged(fn)
        if not listeners then
            listeners = {}
            hooksecurefunc(UIParent, "SetAlpha", Notify)
        end
        for i = 1, #listeners do
            if listeners[i] == fn then return end
        end
        listeners[#listeners + 1] = fn
    end
end

-- Health Bar Overlay portraits (Unit Frames, Raid & Party Frames): the Fill Opacity fA
-- split between the veil drawn over the 3D model and the fill under it, so the two
-- together give exactly fA at any Overlay Opacity: veil v = (1 - overlay) * fA, fill f
-- with v + f * (1 - v) = fA. Returns the veil's alpha and the fill region's alpha
-- (divided by fA when baked: the fill's color already carries fA).
function EllesmereUI.PortraitVeilSplit(fA, overlay, baked)
    local v = (1 - overlay) * fA
    local f = (v < 1) and (1 - (1 - fA) / (1 - v)) or 1
    if baked then f = (fA > 0) and f / fA or 0 end
    return v, f
end

-------------------------------------------------------------------------------
--  Full Craft Time (player cast bars). A repeat craft queues the rest of the
--  batch behind the current cast. SetCraftBatch fills f._craftExtra (seconds
--  queued after this cast), the batch total and the " (n/N)" name suffix, or
--  clears them when on is false or the cast is not part of a batch. Done
--  counts finished casts so the total stays fixed; a re-read of the same cast
--  (settings refresh mid-cast) keeps the batch as is.
-------------------------------------------------------------------------------
do
    local floor, format = math.floor, string.format

    -- A stopped batch (cancel, movement) drops its count, so the next batch is
    -- not read as the rest of it. Watched only while a batch is tracked.
    local tracked, watch = {}, nil
    local function WatchBatchStop(f)
        if not watch then
            watch = CreateFrame("Frame")
            watch:SetScript("OnEvent", function(self)
                if UnitCastingInfo("player") then return end
                for bar in pairs(tracked) do bar._craftLeft = nil end
                wipe(tracked)
                self:UnregisterAllEvents()
            end)
        end
        tracked[f] = true
        watch:RegisterEvent("UPDATE_TRADESKILL_CAST_STOPPED")
    end

    function EllesmereUI.SetCraftBatch(f, on, spellID, castID, castDur)
        local getLeft = C_TradeSkillUI and C_TradeSkillUI.GetRemainingRecasts
        if not (on and getLeft) then
            f._craftExtra, f._craftLeft = nil, nil
            -- Nothing left to drop for this bar: the stop watch lets go with
            -- the last tracked bar.
            if tracked[f] then
                tracked[f] = nil
                if not next(tracked) then watch:UnregisterAllEvents() end
            end
            return
        end
        local left = getLeft() or 0
        if castID and castID == f._craftCast then
            left = f._craftLeft or left
        elseif f._craftLeft and spellID == f._craftSpell and left == f._craftLeft - 1 then
            f._craftDone = f._craftDone + 1
        else
            f._craftDone = 0
        end
        f._craftLeft, f._craftSpell, f._craftCast = left, spellID, castID
        if left == 0 and f._craftDone == 0 then
            f._craftExtra = nil
            return
        end
        WatchBatchStop(f)
        local done = f._craftDone
        local total = floor((done + 1 + left) * castDur)
        f._craftExtra = left * castDur
        f._craftTotal = total
        f._craftTotalSuffix = format(" / %d:%02d", floor(total / 60), total % 60)
        f._craftCountSuffix = format(" (%d/%d)", done + 1, done + 1 + left)
        f._craftSecs = nil
    end

    -- Whole batch left (or elapsed / total), repainted once per second.
    function EllesmereUI.SetCraftTimerText(f, fs, remaining, totalMode)
        local left = (remaining > 0 and remaining or 0) + f._craftExtra
        local secs = floor(totalMode and (f._craftTotal - left) or left)
        if secs < 0 then secs = 0 end
        if secs ~= f._craftSecs then
            f._craftSecs = secs
            fs:SetText(format("%d:%02d", floor(secs / 60), secs % 60)
                .. (totalMode and f._craftTotalSuffix or ""))
        end
    end
end

-------------------------------------------------------------------------------
--  Cast names: the client names the quest-object cast "Opening - No Text";
--  cast bars show the plain "Opening". A secret or non-string name is returned
--  as it is.
-------------------------------------------------------------------------------
function EllesmereUI.CleanCastName(name)
    if issecretvalue(name) or type(name) ~= "string" then return name end
    local clean = name:gsub("%s*%-%s*No Text$", "")
    return clean ~= "" and clean or name
end

-------------------------------------------------------------------------------
--  Show Full Spell Name (cast bars). Shrinks the spell name's font just enough
--  for the whole name to fit the FontString's set width, and puts it back at
--  baseSize for names that already fit. Measured on a private FontString that
--  only ever holds clean text, so the cast text's own (possibly secret) metrics
--  are never read. A secret name stays at baseSize and truncates as before.
--  A name on one of our font families (EllesmereUI.SetFontFamily: it may hold a
--  target's name) keeps a family at every size and is measured on one, so a
--  Cyrillic, Korean or Chinese name is measured in the face that draws it.
-------------------------------------------------------------------------------
do
    local floor = math.floor
    local MIN_SIZE = 6
    local measure, measureFam

    -- fs's face, size and flags. A string on one of our families gives its roman
    -- member's (the chosen font, whatever script the text holds), true, and
    -- whether the family carries a shadow; any other string its own GetFont.
    local function FontOf(fs)
        local fo = fs:GetFontObject()
        local set = EllesmereUI._fontFamilySet
        if fo and set and set[fo] and fo.GetFontObjectForAlphabet then
            local roman = fo:GetFontObjectForAlphabet("roman")
            local face, size, flags
            if roman then face, size, flags = roman:GetFont() end
            if face then
                local _, _, _, sa = fo:GetShadowColor()
                return face, size, flags, true, (sa or 0) > 0
            end
        end
        local face, size, flags = fs:GetFont()
        return face, size, flags, false, false
    end

    -- Two measuring strings: a plain SetFont pins a string's face, so the one that
    -- takes families never takes a plain font.
    local function MeasureString(fam)
        local m
        if fam then m = measureFam else m = measure end
        if not m then
            m = UIParent:CreateFontString(nil, "BACKGROUND")
            m:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 100, -100)
            m:SetAlpha(0)
            if fam then measureFam = m else measure = m end
        end
        return m
    end

    -- Width of a clean string in fs's font face (at size, or fs's own size).
    local function Measure(fs, str, size)
        local font, cur, flags, isFam, shadow = FontOf(fs)
        if not font then return 0 end
        local fam = isFam and EllesmereUI.GetFontFamily(font, size or cur, flags, shadow)
        local m = MeasureString(fam)
        if fam then
            m:SetFontObject(fam)
        else
            m:SetFont(font, size or cur, flags)
        end
        m:SetText(str)
        return m:GetUnboundedStringWidth() or 0
    end
    EllesmereUI.MeasureCastText = Measure

    function EllesmereUI.FitCastName(fs, str, baseSize)
        local font, cur, flags, isFam, shadow = FontOf(fs)
        if not font then return end
        local size = baseSize
        local room = fs:GetWidth()
        if str and not issecretvalue(str) and str ~= ""
           and room and not issecretvalue(room) and room > 1 then
            local w = Measure(fs, str, baseSize)
            -- 1px slack: glyph hinting can round a scaled string up a pixel.
            if w and w > room - 1 then
                size = floor(baseSize * (room - 1) / w * 2) / 2
                if size < MIN_SIZE then size = MIN_SIZE end
            end
        end
        if cur ~= size then
            if isFam then
                EllesmereUI.SetFontFamily(fs, font, size, flags, shadow)
            else
                fs:SetFont(font, size, flags)
            end
        end
    end
end

-------------------------------------------------------------------------------
--  Blizzard's animated rest icon (PlayerFrame.xml PlayerRestLoop) on `tex`:
--  the flipbook atlas, a 6 x 7 grid of 42 frames, looping while `frame` is
--  shown. MUST use SetAtlas: a raw SetTexture slices the sheet's padding into
--  the FlipBook. `duration` is one loop in seconds (Blizzard: 1.5). Build once
--  per frame of ours: it sets the frame's OnShow and OnHide scripts.
-------------------------------------------------------------------------------
function EllesmereUI.AddRestFlipbook(frame, tex, duration)
    tex:SetAtlas("UI-HUD-UnitFrame-Player-Rest-Flipbook")
    local anim = frame:CreateAnimationGroup()
    anim:SetLooping("REPEAT")
    if anim.SetToFinalAlpha then anim:SetToFinalAlpha(true) end
    local flip = anim:CreateAnimation("FlipBook")
    flip:SetTarget(tex)
    flip:SetDuration(duration or 1.5)
    flip:SetOrder(1)
    if flip.SetSmoothing then flip:SetSmoothing("NONE") end
    flip:SetFlipBookRows(7)
    flip:SetFlipBookColumns(6)
    flip:SetFlipBookFrames(42)
    flip:SetFlipBookFrameWidth(0)
    flip:SetFlipBookFrameHeight(0)
    frame:SetScript("OnShow", function() anim:Play() end)
    frame:SetScript("OnHide", function() anim:Stop() end)
    return anim
end

-------------------------------------------------------------------------------
--  WoW Forever talent trees, read by Forever Essentials' Classic Talents
--  window and the Talent Conditions picker (EllesmereUI.ShowTalentConditionsPopup).
--  The active config's one trait tree holds the class's three vanilla trees
--  as trait groups.
-------------------------------------------------------------------------------
do
    local function ByOrder(a, b) return a.orderIndex < b.orderIndex end

    -- The config ID (the active one unless another is given: a dual spec group's build)
    -- and tree ID, and the trees in their order, each
    -- { groupID, name, nodes = { nodeID, ... } } with its visible talents
    -- (name: the game's own). The list is nil while there is no tree.
    -- namesOnly: the node lists stay empty (no walk of the tree).
    function EllesmereUI.ForeverTalentTrees(configID, namesOnly)
        configID = configID or C_ClassTalents.GetActiveConfigID()
        local config = configID and C_Traits.GetConfigInfo(configID)
        local treeID = config and config.treeIDs[1]
        if not treeID then return configID, nil, nil end
        local groups = C_Traits.GetGroupDisplayInfoByTreeID(treeID)
        table.sort(groups, ByOrder)
        local trees, byGroup = {}, {}
        for i, g in ipairs(groups) do
            trees[i] = { groupID = g.groupID, name = g.displayName, nodes = {} }
            byGroup[g.groupID] = trees[i]
        end
        if namesOnly then return configID, treeID, trees end
        for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID)) do
            local info = C_Traits.GetNodeInfo(configID, nodeID)
            if info and info.isVisible and info.entryIDs[1] then
                for _, groupID in ipairs(info.groupIDs) do
                    local t = byGroup[groupID]
                    if t then
                        t.nodes[#t.nodes + 1] = nodeID
                        break
                    end
                end
            end
        end
        return configID, treeID, trees
    end

    -- A dual spec group's talents: the trees of that group's own build in their
    -- order, each { name, spent } (the points spent in it), and lead, the index
    -- of the tree with the most points (the leftmost on a tie, nil with none
    -- spent), and tied when another tree has as many. nil while the group has no
    -- readable build; a read the game refuses counts as none. Readers: the Data
    -- Bars Dual Spec block, the Loadout Manager's spec group names (both list it
    -- in their stale-parent guards) and AuraBuff Reminders' class buff tree filter.
    local NO_GROUPS = {}
    local function ReadSpecGroup(group)
        local configID = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(group)
        if not configID then return nil end
        local _, _, list = EllesmereUI.ForeverTalentTrees(configID, true)
        if not list or #list == 0 then return nil end
        local ids = {}
        for i = 1, #list do ids[i] = list[i].groupID end
        local spent = {}
        for _, g in ipairs(C_Traits.GetGroupCurrencyInfo(configID, ids) or NO_GROUPS) do
            local c = g.currencyInfos and g.currencyInfos[1]
            if c then spent[g.traitNodeGroupID] = c.spent end
        end
        local trees, lead, best, tied = {}, nil, 0, false
        for i = 1, #list do
            local n = spent[list[i].groupID] or 0
            trees[i] = { name = list[i].name, spent = n }
            if n > best then lead, best, tied = i, n, false
            elseif n == best and n > 0 then tied = true end
        end
        return { trees = trees, lead = lead, tied = tied }
    end
    function EllesmereUI.ForeverSpecGroupTalents(group)
        local ok, build = pcall(ReadSpecGroup, group)
        return ok and build or nil
    end

    -- One axis of a tree's grid from its node positions: the first line, the
    -- step, and the last line before any position far beyond the rest. The step
    -- is the smallest gap between neighbouring positions above a quarter of the
    -- median gap: some nodes sit a few units off their line (the hunter's,
    -- paladin's and warlock's trees), and a gap that small is the same line, never
    -- a step of its own (taken as one, it spread a tree over hundreds of rows).
    local gaps = {}
    local function GridAxis(values)
        table.sort(values)
        local n = 0
        for i = 2, #values do
            local d = values[i] - values[i - 1]
            if d > 0 then n = n + 1; gaps[n] = d end
        end
        for i = #gaps, n + 1, -1 do gaps[i] = nil end
        local first = values[1] or 0
        if n == 0 then return first, 1, first end
        table.sort(gaps)
        local least = gaps[math.floor(n / 2) + 1] / 4
        local step
        for i = 1, n do
            if gaps[i] > least then step = gaps[i]; break end
        end
        -- Lines follow each other a few steps apart at most; past a bigger jump
        -- the rest lie off the grid (see Line).
        local last = first
        for i = 2, #values do
            if values[i] - values[i - 1] > 4 * step then break end
            last = values[i]
        end
        return first, step, last
    end

    -- A position's line (from 0) on one axis. A node far beyond the others whose
    -- tenth falls on the grid is read there: an extra zero in the game's data
    -- (the hunter's and priest's trees have such nodes).
    local function Line(v, first, step, last)
        if v > last + 4 * step then
            local t = v / 10
            local k = (t - first) / step
            local r = math.floor(k + 0.5)
            if r >= 0 and t <= last + step / 4 and math.abs(k - r) < 0.25 then v = t end
        end
        return math.floor((v - first) / step + 0.5)
    end

    -- Each talent's column and row (from 0) in its tree, from the node
    -- positions: cells[nodeID] = { col, row, info } and the row count.
    function EllesmereUI.TalentTreeGrid(configID, nodes)
        local xs, ys, infos = {}, {}, {}
        for i, nodeID in ipairs(nodes) do
            local info = C_Traits.GetNodeInfo(configID, nodeID)
            infos[nodeID] = info
            xs[i], ys[i] = info.posX, info.posY
        end
        local x0, dx, xLast = GridAxis(xs)
        local y0, dy, yLast = GridAxis(ys)
        local cells, rows = {}, 0
        for _, nodeID in ipairs(nodes) do
            local info = infos[nodeID]
            local col = Line(info.posX, x0, dx, xLast)
            local row = Line(info.posY, y0, dy, yLast)
            cells[nodeID] = { col = col, row = row, info = info }
            rows = math.max(rows, row)
        end
        return cells, rows + 1
    end
end

-------------------------------------------------------------------------------
--  Talent Conditions: a list of { nodeID, entryID, spellID, taken } holds
--  while every talent it names is taken (a committed rank) or not taken, as
--  each entry asks. entryID only for a choice node (which side must be
--  picked); spellID is for display only. Read by the Cooldown Manager's
--  per-icon conditions and the WoW Forever swing timer; the picker is
--  EllesmereUI.ShowTalentConditionsPopup (EllesmereUIOptions).
--
--  Node states are cached per node for the active talent config (a new config
--  ID starts the cache over). Each reader wipes it on its own talent events
--  through EllesmereUI.TalentCondInvalidate, so nothing here listens.
-------------------------------------------------------------------------------
do
    -- nodeID -> the node's committed entryID when taken (true if the client
    -- reports a rank but no entry), false when not taken or not in the tree.
    local nodeState, nodeConfig = {}, nil

    function EllesmereUI.TalentCondInvalidate()
        wipe(nodeState)
        nodeConfig = nil
    end

    local function NodeState(nodeID, configID)
        if configID ~= nodeConfig then
            wipe(nodeState)
            nodeConfig = configID
        end
        local st = nodeState[nodeID]
        if st == nil then
            st = false
            -- Guarded: a saved nodeID can outlive a talent-tree rework in a patch.
            -- Runs on a cache miss only (once per node per talent change).
            local ok, info
            if configID then ok, info = pcall(C_Traits.GetNodeInfo, configID, nodeID) end
            if ok and info then
                -- Committed state only: activeRank/activeEntry also count picks staged
                -- in the talent UI and never applied. A granted rank (activeRank above
                -- ranksPurchased) cannot be staged, so it counts as taken as well.
                local committed = info.entryIDsWithCommittedRanks
                if committed and #committed > 0 then
                    st = committed[1]
                elseif (info.activeRank or 0) > (info.ranksPurchased or 0) then
                    st = (info.activeEntry and info.activeEntry.entryID) or true
                end
            end
            nodeState[nodeID] = st
        end
        return st
    end

    local function IsTaken(nodeID, entryID, configID)
        local st = NodeState(nodeID, configID)
        if st == false then return false end
        return entryID == nil or st == entryID
    end

    -- True when the node (or, for a choice node, that side of it) is taken now.
    function EllesmereUI.TalentCondIsTaken(nodeID, entryID)
        return IsTaken(nodeID, entryID, C_ClassTalents.GetActiveConfigID())
    end

    -- True when every condition in the list holds (an empty or missing list
    -- holds). A node that is not in the active tree reads as not taken.
    -- configID: the config a caller already read for a whole pass (false =
    -- none); nil reads the active one.
    function EllesmereUI.TalentConditionsHold(conds, configID)
        if type(conds) ~= "table" then return true end
        if configID == nil then configID = C_ClassTalents.GetActiveConfigID() end
        for i = 1, #conds do
            local c = conds[i]
            if type(c) == "table" and c.nodeID then
                if IsTaken(c.nodeID, c.entryID, configID or nil) ~= (c.taken ~= false) then
                    return false
                end
            end
        end
        return true
    end
end

-- Spell and macro usability for this character.
do
    -- Player or pet book.
    local function KnownForm(sid)
        if not sid or sid <= 0 then return false end
        if C_SpellBook.IsSpellKnown(sid) then return true end
        local inBook = C_SpellBook.IsSpellKnownOrInSpellBook
        if not inBook then return false end
        if inBook(sid) then return true end
        local pet = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
        return pet ~= nil and inBook(sid, pet) or false
    end

    -- Errs toward yes (any stored/override/base form; bad id): hiding a castable entry is worse than showing a dead one.
    local function SpellKnownHere(id)
        if type(id) ~= "number" or id <= 0 then return true end
        if KnownForm(id) then return true end
        local ovr = C_SpellBook and C_SpellBook.FindSpellOverrideByID
            and C_SpellBook.FindSpellOverrideByID(id)
        if ovr ~= id and KnownForm(ovr) then return true end
        local base = C_Spell.GetBaseSpell and C_Spell.GetBaseSpell(id)
        return base ~= id and KnownForm(base)
    end
    EllesmereUI.SpellKnownHere = SpellKnownHere

    local function MountCollected(sid)
        local journal = C_MountJournal
        local mountID = journal and journal.GetMountFromSpell and journal.GetMountFromSpell(sid)
        if not mountID then return false end
        local isCollected = select(11, journal.GetMountInfoByID(mountID))
        return isCollected or false
    end

    -- Only the list commands take comma-separated entries; spell names can contain commas.
    local SLASH_KINDS = {
        CAST         = { use = false, list = false },
        CASTSEQUENCE = { use = false, list = true },
        CASTRANDOM   = { use = false, list = true },
        USE          = { use = true,  list = false },
        USERANDOM    = { use = true,  list = true },
    }
    local slashKinds
    local function SlashKinds()
        if slashKinds then return slashKinds end
        slashKinds = {}
        for key, kind in pairs(SLASH_KINDS) do
            for i = 1, 20 do
                local cmd = _G["SLASH_" .. key .. i]
                if not cmd then break end
                slashKinds[strlower(cmd)] = kind
            end
        end
        return slashKinds
    end

    -- Forever ranks are part of the name ("Create Soulstone (Minor)"), so the full name goes first.
    local function SpellIDByName(name)
        local info = C_Spell.GetSpellInfo(name)
        if not info then
            local unranked = name:gsub("%s*%(.-%)$", "")
            if unranked ~= name then info = C_Spell.GetSpellInfo(unranked) end
        end
        return info and info.spellID
    end

    -- true: usable here; false: a spell this character lacks; nil: cannot tell.
    local function TokenVerdict(token, isUse)
        token = strtrim(token):gsub("^!%s*", "")
        if token == "" or token:find("^%d+$") then return nil end
        local itemID = tonumber(token:match("^item:(%d+)"))
            or (C_Item.GetItemInfoInstant and C_Item.GetItemInfoInstant(token))
        if itemID then return nil end
        local sid = SpellIDByName(token)
        if sid and (SpellKnownHere(sid) or MountCollected(sid)) then return true end
        if isUse and not sid then return nil end
        return false
    end

    -- Hidden only when the macro casts spells and this character knows none of them; items count neither way.
    function EllesmereUI.MacroUsableHere(nameOrIndex)
        local idx = nameOrIndex
        if type(idx) ~= "number" then idx = idx and GetMacroIndexByName(idx) end
        if not idx or idx <= 0 then return false end
        local body = GetMacroBody(idx)
        if not body then return false end
        local sid = GetMacroSpell(idx)
        if sid and SpellKnownHere(sid) then return true end
        local kinds, sawUnknown = SlashKinds(), false
        for line in body:gmatch("[^\r\n]+") do
            local cmd, args = line:match("^%s*(/%S+)%s*(.*)$")
            local kind = cmd and kinds[strlower(cmd)]
            if kind then
                args = args:gsub("%b[]", ""):gsub("reset=%S+", "")
                for token in args:gmatch(kind.list and "[^;,]+" or "[^;]+") do
                    local verdict = TokenVerdict(token, kind.use)
                    if verdict then return true end
                    if verdict == false then sawUnknown = true end
                end
            end
        end
        return not sawUnknown
    end
end
