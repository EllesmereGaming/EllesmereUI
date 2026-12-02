if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_Motion.lua
--  Relaxed Animations: the account-wide picks (Global Settings > General, a
--  checkbox dropdown of the animation categories below, saved in the fewest
--  keys: EllesmereUIDB.relaxedAnimations, true or unset, is the side most
--  categories are on, and relaxedAnimationsExcept the few on the other side)
--  and the engine behind them.
--
--  While every category is off nothing here exists but these function
--  definitions and a few tables (EllesmereUI.Motion, its setters list, the
--  category list): no frame, event, animation group or texture, until the
--  level-up toast first shows (Motion.Toast: the toast's motion is the
--  feature's own and plays whatever the picks). While any is
--  on, a start of a category that is off is refused like any blocked start
--  (its caller lands the end state itself). A file that animates keeps one
--  file-local M, nil while every category is off, fed by one setter it
--  appends at load (and fed again, the same M, when a category changes):
--
--      local M
--      EllesmereUI.Motion.setters[#EllesmereUI.Motion.setters + 1] = function(v) M = v end
--      ...
--      if M then M.Arrive(frame, "element") end
--
--  Append with list[#list + 1] = fn, never table.insert: while on, a setter
--  appended later (the LoadOnDemand options files) gets M at once through the
--  list's metatable, and table.insert sets raw and skips that.
--
--  M (the same table for every setter, built at the first turn on or the
--  level-up toast's first show):
--    M.Arrive(host, kind)         fade a shown frame of ours in, from a lower
--                                 alpha to the alpha it has now
--    M.ArriveShared(target, kind) the same with a group the engine owns, for
--                                 pooled frames that must not own one
--    M.Depart(host, kind, done)   fade a shown frame of ours out, then call
--                                 done(host), the caller's own hide, and put
--                                 its alpha back; false = hide it now yourself
--    M.Stay(host)                 call a departure off (the host stays up);
--                                 true when one was playing
--    M.Departing(host)            true while a departure plays on host
--    M.Fold(host, fromH, toH, done[, snap])  glide host's height from fromH
--                                 to toH, then call done(host); snap = true
--                                 puts every height on the way on a whole
--                                 physical pixel; false = the caller applies
--                                 it all itself now
--    M.FoldTo(host, h)            true = a fold or an unroll glides host and
--                                 now ends on h; false = none does (write h
--                                 yourself)
--    M.Folding(host)              true while a fold or an unroll glides host
--    M.Unroll(host)               a shown menu of ours, laid out at its final
--                                 height and hung from TOP points only, opens
--                                 by its bottom edge gliding down from a
--                                 border's height, its children clipped
--                                 meanwhile; false = play the fade instead
--    M.UnrollShared(host)         the same through the engine's one record,
--                                 for pooled lists (one unrolls at a time)
--    M.Count(owner, from, to, write[, lead])  an eased count from from to
--                                 to, up or down: write(owner, v) each frame,
--                                 write(owner, to) last; false = write to
--                                 yourself now; lead = the level-up toast's
--                                 count: played whatever the picks, never
--                                 refused by the quiet window or the storm
--                                 cap, 1 s long whatever the Animation Speed
--    M.Counting(owner)            true while a count runs on owner
--    M.Sweep(owner, from, to, apply)  a progress fill eased from from to to
--                                 (the Bar Fill category): apply(owner, v)
--                                 each frame, apply(owner, to) last; false =
--                                 apply to yourself now
--    M.On(cat)                    true while that category is picked (a seam
--                                 with motion of its own, outside the starts)
--    M.Blend(owner, channel, from, to, apply)  an eased mix from from to to:
--                                 apply(owner, v) each frame, apply(owner, to)
--                                 last; false = apply to yourself now
--    M.ArriveBlizzard(frame)      a shown Blizzard window fades in (the Blizzard
--                                 Windows category; Blizzard Skins+'s windows)
--    M.Reveal(host, keep)         a shown window of ours opens behind a clip edge
--                                 that travels away from its kept edge ("LEFT"
--                                 or "RIGHT"); its text and art stay still
--                                 (the Windows category); false = nothing plays
--    M.Conceal(host, keep, done)  the reveal backwards as a shown window of ours
--                                 closes: the clip edge travels back to keep,
--                                 then done(host), the caller's hide; counts as
--                                 a departure (M.Departing, M.Stay); false =
--                                 hide it yourself now
--    M.Turn(tex, from, to)        a texture's rotation eased from from to to
--                                 (radians; a fold's arrow, so the Collapse &
--                                 Expand category); false = SetRotation(to)
--                                 yourself
--    M.Pop(tex)                   a shown, text-free texture of ours pops in
--                                 (scale and alpha) on the engine's one group
--    M.Draw(tex)                  a shown, text-free texture of ours (a toast's
--                                 accent line) draws out from its centre to its
--                                 width, its alpha rising, on the engine's one
--                                 draw group (a toast's start: whatever the
--                                 picks); false = nothing plays (it stands
--                                 drawn)
--    M.Cascade(frames, n, delayOf)  frames[1..n] fade in as a wave, frame i
--                                 after delayOf(i) s; each ends (or stops) on
--                                 the alpha it had at the start, written back;
--                                 a waved frame found at 0 gets it back too
--    M.Out(p)                     the cubic ease-out of 0..1
--    M.KNOB_DUR                   seconds of a switch knob's glide (nil while
--                                 the Settings Window category is off)
--    M.Flash(host, kind)          a short soft flash on an overlay the engine
--                                 owns over host
--    M.Settle(host)               end any animation of ours on host now, at
--                                 its true alpha (before a recycle or before
--                                 the module writes the alpha itself); a
--                                 departure is called off, host stays shown;
--                                 a fold lands on its height and runs its done;
--                                 an unroll lands on its height; a tween of
--                                 host's ends on its end value; a pop on host
--                                 stops; a wave's fade on host lands on its
--                                 alpha
--    M.Quiet(seconds)             nothing animates for that long (0.25 s)
--    M.ease                       the status bar interpolation for bars (nil
--                                 while the Bar Fill category is off: a
--                                 bar seam tests M.ease, never M alone)
--
--  The categories (Motion.CATEGORIES, the dropdown's order) and what each
--  gates: windows (window arrivals and departures), menus (menu arrivals,
--  unrolls), tooltips (tooltip fades, the game tooltip's fade-in), settings
--  (the settings page change, blends, turns, pops, the knob), bars (M.ease,
--  sweeps), counts (counts), folds (folds), effects (element arrivals,
--  flashes), cascade (the bag wave).
--
--  An Alpha group that plays owns its host's alpha: a SetAlpha by anyone else
--  while it plays is lost when it ends, so a host has no other alpha writer or
--  its module calls M.Settle(host) right before its own write. A window's
--  arrival and the wave are no groups (the frame a group starts in pays for
--  everything its host holds, website bug #575): the tween driver writes their
--  alpha every frame, and the same rule holds (another writer's alpha is
--  replaced the next frame). Never a texture
--  or font string, a Blizzard frame, a protected frame, an aura button or a
--  frame that parents an aura container, a frame whose alpha is secret or set
--  from a boolean, a frame holding a 3D model, or a frame whose alpha other
--  code reads back. The one Blizzard exception is the engine's own: the game
--  tooltip's fade-in (the tooltip block below, owner 2026-11-27).
--
--  Nothing slides (owner 2026-11-27, after seeing round 2's movement in game):
--  a Translation moves the drawing by fractions of a pixel while the game
--  draws text on whole pixels, so text shook against its own window on every
--  frame of a slide. Never add a Translation (or any other render offset) to
--  an arrival, a departure or the game tooltip's fade. A render offset exists
--  only on a text-free texture of ours: a pop's scale and a turn's rotation;
--  both refuse a font string and a frame. Layout movement (a fold's or an
--  unroll's height) lands on whole physical pixels. In combat an arrival
--  takes the element profile, a toast's excepted. A toast's starts (its
--  arrival, departure and draw, and the count it asks with lead) belong to no
--  category: they play whatever the picks and the Animation Speed, and are
--  never refused by the quiet window or the storm cap.
--
--  The engine never shows, hides, anchors, moves or scales a host, and sizes
--  one only through a fold or an unroll: its
--  height, on a host its module handed over with M.Fold or M.Unroll,
--  ending on exactly the height asked for (a departure's hide is the caller's
--  done). Nothing of ours reaches a protected host in combat: a departure or a
--  fold refuses one, an unroll refuses any protected host and a wave runs
--  only out of combat, and one still playing when combat starts lands right
--  before the lockdown (PLAYER_REGEN_DISABLED). Every group on a host is
--  created on the host inside the module's own call, so its animation time is
--  billed to that module. The tweens (counts, blends, turns, window arrivals
--  and waves) run on one frame of the engine's, shown only while a tween runs.
-------------------------------------------------------------------------------
local EUI = EllesmereUI
if EUI.Motion then return end

local Motion = { setters = {} }
EUI.Motion = Motion
local setters = Motion.setters

local GetTime, InCombatLockdown, CreateFrame = GetTime, InCombatLockdown, CreateFrame
local pairs, rawset, setmetatable, type = pairs, rawset, setmetatable, type
local pcall, geterrorhandler = pcall, geterrorhandler
local floor, abs, HUGE = math.floor, math.abs, math.huge

local STORM_CAP = 8          -- arrivals, departures, folds, unrolls, tweens, pops, waves and flashes started in one frame
local WORLD_QUIET = 2        -- seconds of quiet after a loading screen
local TIP_HANDOFF = 0.25     -- a game tooltip back within this of its hide does not fade again
local FOLD_OPEN = 0.24       -- seconds of a fold that opens (the height grows)
local FOLD_CLOSE = 0.20      -- seconds of a fold that closes
local UNROLL_DUR = 0.20      -- seconds of an unroll's height glide
local UNROLL_FADE = 0.12     -- seconds of its alpha rise, from its start
local UNROLL_FROM = 0.35     -- the alpha an unroll starts at, times the host's own
local UNROLL_START = 2       -- physical pixels an unroll starts at (its two border lines)
local UNROLL_MIN = 8         -- a host shorter than this does not unroll
local COUNT_DUR = 0.7        -- seconds of a count
-- Seconds of a lead count (the level-up toast's): it starts with the toast's
-- 0.90 s fade from nothing, so at 0.7 s most of it passed unread (owner
-- 2026-11-29: "increase to 1s").
local LEAD_COUNT_DUR = 1.0
local SWEEP_DUR = 0.45       -- seconds of a sweep
local BLEND_DUR = 0.16       -- seconds of a blend
local TURN_DUR = 0.20        -- seconds of a turn
local REVEAL_DUR = 0.28      -- seconds of a reveal's clip edge travelling
local CONCEAL_DUR = 0.24     -- seconds of a conceal's clip edge travelling back
local BWIN_DUR = 0.32        -- seconds of a Blizzard window's fade in
local POP_DUR = 0.16         -- seconds of a pop
local POP_FROM = 0.6         -- the scale a pop starts at
local DRAW_DUR = 1.0         -- seconds of a draw's width growing
local DRAW_FADE = 0.35       -- seconds of its alpha rise, from its start
local DRAW_FROM = 0.02       -- the width a draw starts at, times its own
local WAVE_FADE = 0.22       -- seconds of each frame's fade in a wave
local WAVE_SPREAD = 0.30     -- no frame of a wave starts later than this
local WAVE_CAP = 1024        -- frames one wave reads at most
local KNOB_DUR = 0.18        -- seconds of a switch knob's glide (the switch's own OnUpdate)
-- Animation Speed (owner 2026-11-30, the dev's feedback): one factor on
-- every duration above and every kind's but the level-up toast's (its
-- arrival, departure, draw and count keep their own pace), read as each
-- animation starts, so a change is live. EllesmereUIDB.relaxedAnimationsSpeed holds the key (unset =
-- Normal). The bars' easing is the game's own and keeps its pace.
local SPEEDS = { slower = 1.5, faster = 0.65 }
local SPEED = 1

local on = false             -- the engine is on: at least one category is
local booted = false
local loading = false        -- a loading screen is up
local quietUntil = 0
local stormAt, stormN = -1, 0

-- The categories the player picks, in the dropdown's order (label and tooltip
-- are locale keys). A category this build adds takes the side most of the
-- saved ones are on, with nothing written (ReadSaved).
local CATEGORIES = {
    { key = "windows",  label = "Windows",
      tooltip = "Windows fade in when they open and fade out when they close." },
    { key = "blizzwindows", label = "Blizzard Windows",
      tooltip = "Blizzard windows that Blizzard Skins+ skins fade in as they open, and their tabs and buttons bounce when clicked." },
    { key = "menus",    label = "Menus & Popups",
      tooltip = "Dropdowns and right-click menus unroll, and popups fade in." },
    { key = "tooltips", label = "Tooltips",
      tooltip = "Tooltips fade in and out." },
    { key = "settings", label = "Settings Window",
      tooltip = "In the settings window, pages fade in, and hover colors, switches and checkboxes move smoothly." },
    { key = "bars",     label = "Bar Fill",
      tooltip = "Health, power, experience and other bars glide to their new value, as do quest progress rings." },
    { key = "counts",   label = "Counting Numbers",
      tooltip = "Gold, currencies, experience and item level count up or down to their new value." },
    { key = "folds",    label = "Collapse & Expand",
      tooltip = "Sections such as the quest tracker's fold open and closed smoothly." },
    { key = "effects",  label = "Bar & Icon Effects",
      tooltip = "Cast bars, class resources, highlights and icons fade in, and resource bars flash on gains and spends." },
    { key = "cascade",  label = "Bag Cascade",
      tooltip = "Bag items fade in as a wave when a bag window opens." },
}
Motion.CATEGORIES = CATEGORIES
local catOn = {}             -- category key -> true / false (every known key)
local catRead = false        -- the saved picks were read into catOn
-- The category an arrival or departure kind belongs to (a toast's is none: it
-- always plays, Motion.Toast).
local CAT_OF_KIND = { window = "windows", panel = "settings", menu = "menus", tooltip = "tooltips", element = "effects" }

-- Built at the first turn on (or the toast's first show), then kept for the session.
local M                      -- the table every setter receives
local EASE                   -- the status bar interpolation M.ease hands out while Bar Fill is on
local KINDS, FLASHES         -- arrival and flash profiles
local DEPARTS                -- kind -> departure profile
local TOPS                   -- the points an unroll may hang from
local rec                    -- host -> { group, anim, final }
local depRec                 -- host -> { group, anim, final, done }
local shared                 -- kind -> { group, anim, target, final }
local sharedOwner            -- the frame that owns the shared groups
local flashRec               -- host -> { frame, tex, group, up, down }
local foldRec                -- host -> { group, anim, base, to, p0, cur, done, prot, px }
local unrollRec              -- host -> { group, anim, alpha, host, base, to, p0, cur, px, final, clipped }
local unrollSh               -- the shared unroll record (its host changes with each use)
local tweenRec               -- owner -> { [channel] = tween }
local tweenRun               -- the running tweens, 1 .. tweenN
local tweenN = 0
local driver                 -- the one frame whose OnUpdate runs the tweens
local CH_COUNT, CH_TURN, CH_SWEEP, CH_REVEAL  -- the channels of counts, turns, sweeps and reveals (keys no module can pass)
local revealRec              -- the one reveal or conceal: { holder, host, parent, level, from, to, w, px, conceal, done }
local ConcealOff             -- calls a conceal on host off (set with the reveals); true when one ran
local bwinRec                -- Blizzard window -> { last, off } while its fade runs
local CH_BWIN, CH_WIN        -- the channels of a Blizzard window's fade and of a window's arrival
local WinOn, WinArrive, WinTake  -- a window's arrival on the tween driver (set with the Blizzard windows)
local popRec                 -- the shared pop: { group, scale, alpha, region, final }
local drawRec                -- the shared draw: { group, scale, alpha, region, final }
local waveRec                -- frame -> { final, w, i }: the alpha a wave fades it to, the wave fading it now and its place there
local wavePool, CH_WAVE      -- the wave records (reused) and their tween channel
local tipRec                 -- game tooltip -> { group, anim, final }
local tipHid                 -- game tooltip -> GetTime() of its last hide
local landList               -- reused by the combat-start landing
local tipHooked = false
local eventFrame
local lateMeta               -- the setters list's metatable while on
local IsSecret

-- True when nothing may start now (cat: the start's category, refused while
-- it is off). lead: a start of the level-up toast (its arrival, departure,
-- draw and count), which plays whatever the picks, with every category off
-- too (owner 2026-12-01: "that's just the feature itself, it's supposed to
-- animate"), and which the quiet window and the storm cap never refuse: a
-- level-up comes in a burst that opens both (module rebuilds, the XP bar's
-- count, a new spell; owner 2026-11-29: the real toast snapped in while the
-- preview played). Counts nothing: a start counts itself.
local function Blocked(cat, lead)
    if lead then return loading or EUI._unlockActive end
    if not on or loading or EUI._unlockActive then return true end
    if cat and not catOn[cat] then return true end
    local now = GetTime()
    if now < quietUntil then return true end
    if now ~= stormAt then stormAt, stormN = now, 0 end
    return stormN >= STORM_CAP
end

local function Quiet(seconds)
    local u = GetTime() + (seconds or 0.25)
    if u > quietUntil then quietUntil = u end
end

-- A plain, finite number: never a secret (tested first: comparing one raises).
local function Plain(v)
    return type(v) == "number" and not IsSecret(v) and v == v and v ~= HUGE and v ~= -HUGE
end

-- True for a shown region or frame whose parents are shown.
local function Visible(o)
    if type(o) ~= "table" then return false end
    local fn = o.IsVisible
    return fn ~= nil and fn(o) == true
end

-- One physical pixel in host's own units (PP.SnapForES's grid), or nil.
local function PxOf(host)
    local pp = EUI.PP
    local perfect = pp and pp.perfect
    local es = host:GetEffectiveScale()
    if not (Plain(perfect) and perfect > 0 and Plain(es) and es > 0) then return nil end
    return perfect / es
end

-- h on whole physical pixels, kept between a and b (either order).
local function OnGrid(h, px, a, b)
    h = floor(h / px + 0.5) * px
    if a > b then a, b = b, a end
    if h < a then return a elseif h > b then return b end
    return h
end

local function Owner()
    if not sharedOwner then
        sharedOwner = CreateFrame("Frame", nil, UIParent)
        sharedOwner:EnableMouse(false)
    end
    return sharedOwner
end

-- From alpha and duration of an arrival; nil for an unknown kind. In combat
-- every arrival takes the element profile.
local function Profile(kind, final)
    local k = KINDS[kind]
    if not k then return nil end
    -- A toast keeps its own pace, in combat (a level-up mostly ends a fight,
    -- owner 2026-11-29) and whatever the Animation Speed: its motion is the
    -- feature's own, not a Relaxed Animations pick.
    if kind == "toast" then return final * k.from, k.dur end
    if InCombatLockdown() then k = KINDS.element end
    return final * k.from, k.dur * SPEED
end

-- The shared record playing on target, if any.
local function SharedOn(target)
    for _, s in pairs(shared) do
        if s.target == target and s.group:IsPlaying() then return s end
    end
end

local function StopShared(s)
    if s.group:IsPlaying() then
        s.group:Stop()
        if s.target then s.target:SetAlpha(s.final) end
    end
    s.target = nil
end

-- A departure still playing on host is called off, its alpha put back: a host
-- hidden directly in the middle of its fade and shown again before the fade
-- ended reads the fade's animated alpha, which no arrival may take as final.
local function CallOff(host)
    local d = depRec[host]
    if d and d.group:IsPlaying() then
        d.done = nil
        d.group:Stop()
        host:SetAlpha(d.final)
        return true
    end
    return false
end

-- The unroll playing on host, if any (its own record or the shared one).
local function UnrollOn(host)
    local u = unrollRec[host]
    if u and u.group:IsPlaying() then return u end
    u = unrollSh
    if u and u.host == host and u.group:IsPlaying() then return u end
    return nil
end

-- An unroll lands: its end height written exactly, the clip as it was before,
-- the host's own alpha back. A height the module wrote itself since the last
-- step is the end (as UnrollStep takes it): a list laid out again in the frame
-- it is settled keeps its new height. Never a height of ours on a protected
-- host in combat (landing: the combat-start landing, as for FoldLand).
local function UnrollLand(u, landing)
    local host = u.host
    if not host then return end
    local now = host:GetHeight()
    if Plain(now) and u.cur and abs(now - u.cur) > 0.01 then u.to = now end
    if landing or not (InCombatLockdown() and host:IsProtected()) then host:SetHeight(u.to) end
    u.cur = u.to
    if u.clipped then
        u.clipped = false
        host:SetClipsChildren(false)
    end
    host:SetAlpha(u.final)
    if u.shared then u.host = nil end
end

local function UnrollStop(u)
    u.group:Stop()
    UnrollLand(u)
end

local function Arrive(host, kind)
    CallOff(host)
    if Blocked(CAT_OF_KIND[kind], kind == "toast") or not host:IsShown() then return end
    local r = rec[host]
    if (r and r.group:IsPlaying()) or SharedOn(host) or UnrollOn(host) or WinOn(host) then return end
    local final = host:GetAlpha()
    if IsSecret(final) then return end
    local from, dur = Profile(kind, final)
    if not from or final <= from then return end
    if kind == "window" then
        WinArrive(host, from, final, dur)
        return
    end
    if not r then
        local g = host:CreateAnimationGroup()
        local a = g:CreateAnimation("Alpha")
        a:SetSmoothing("OUT")
        g:SetToFinalAlpha(true)
        r = { group = g, anim = a }
        rec[host] = r
    end
    r.final = final
    host:SetAlpha(from)
    local a = r.anim
    a:SetFromAlpha(from)
    a:SetToAlpha(final)
    a:SetDuration(dur)
    stormN = stormN + 1
    r.group:Play()
end

local function BuildShared(kind)
    local g = Owner():CreateAnimationGroup()
    local a = g:CreateAnimation("Alpha")
    a:SetSmoothing("OUT")
    local s = { group = g, anim = a }
    g:SetScript("OnFinished", function()
        if s.target then
            s.target:SetAlpha(s.final)
            s.target = nil
        end
    end)
    shared[kind] = s
    return s
end

local function ArriveShared(target, kind)
    CallOff(target)
    if Blocked(CAT_OF_KIND[kind]) or not target:IsShown() then return end
    local r = rec[target]
    if (r and r.group:IsPlaying()) or SharedOn(target) or UnrollOn(target) or WinOn(target) then return end
    local final = target:GetAlpha()
    if IsSecret(final) then return end
    local from, dur = Profile(kind, final)
    if not from or final <= from then return end
    local s = shared[kind] or BuildShared(kind)
    StopShared(s)
    if not s.anim:SetTarget(target) then return end
    s.target, s.final = target, final
    target:SetAlpha(from)
    s.anim:SetFromAlpha(from)
    s.anim:SetToAlpha(final)
    s.anim:SetDuration(dur)
    stormN = stormN + 1
    s.group:Play()
end

-- Hands host to the caller's hide, then puts its alpha back for the next show.
-- A hide that raises is reported after the alpha is back (the host stays shown).
-- A hide never reaches a protected host in combat: it stays up. landing: the
-- combat-start landing, where InCombatLockdown() already reads true but
-- protected calls stay legal until the event handler returns.
local function DepartDone(host, d, landing)
    local fn = d.done
    d.done = nil
    if fn and not landing and InCombatLockdown() and host:IsProtected() then fn = nil end
    local ok, err = true, nil
    if fn then ok, err = pcall(fn, host) end
    host:SetAlpha(d.final)
    if not ok then geterrorhandler()(err) end
end

-- Fades a shown frame of ours out over its kind's time, then calls
-- done(host), the caller's own hide. True when the fade started (the caller
-- hides nothing itself), false when the caller must hide now: blocked,
-- hidden, a protected host in combat, a secret or zero alpha, or an unknown
-- kind. A departure already playing keeps playing and takes the newest done.
-- An arrival still playing is stopped where it is and the departure starts
-- from there; the alpha put back after the hide is the arrival's own. An
-- unroll still playing lands first (its height, clip and alpha).
local function Depart(host, kind, done)
    local dk = DEPARTS[kind]
    if not dk or Blocked(CAT_OF_KIND[kind], kind == "toast") or not host:IsShown() then return false end
    if InCombatLockdown() and host:IsProtected() then return false end
    local d = depRec[host]
    if d and d.group:IsPlaying() then
        d.done = done
        return true
    end
    local u = UnrollOn(host)
    if u then UnrollStop(u) end
    -- GetAlpha reads the animated value while an arrival plays; Stop then puts
    -- back the alpha of its Play, so the arrival's own alpha is kept aside.
    local start = host:GetAlpha()
    local final, stopped = start, false
    local r = rec[host]
    if r and r.group:IsPlaying() then
        final, stopped = r.final, true
        r.group:Stop()
    else
        local wf = WinTake(host)
        if wf then
            final, stopped = wf, true
        else
            local s = SharedOn(host)
            if s then
                final, stopped = s.final, true
                s.group:Stop()
                s.target = nil
            end
        end
    end
    if IsSecret(start) or start <= 0 then
        if stopped then host:SetAlpha(final) end
        return false
    end
    if stopped then host:SetAlpha(start) end
    if not d then
        local g = host:CreateAnimationGroup()
        local a = g:CreateAnimation("Alpha")
        a:SetSmoothing("IN")
        a:SetToAlpha(0)
        g:SetToFinalAlpha(true)
        d = { group = g, anim = a }
        g:SetScript("OnFinished", function() DepartDone(host, d) end)
        depRec[host] = d
    end
    d.final, d.done = final, done
    d.anim:SetFromAlpha(start)
    d.anim:SetDuration(kind == "toast" and dk.dur or dk.dur * SPEED)
    stormN = stormN + 1
    d.group:Play()
    return true
end

-- A departure called off (the cursor came back, the window shown again): the
-- host stays shown at its alpha. An arrival still playing goes on.
local function Stay(host)
    if host and ConcealOff and ConcealOff(host) then return true end
    if not (depRec and host) then return false end
    return CallOff(host)
end

-- A conceal counts as a departure (M.Conceal).
local function Departing(host)
    local rv = revealRec
    if rv and rv.conceal and host and rv.host == host then return true end
    local d = depRec and host and depRec[host]
    return d ~= nil and d.group:IsPlaying()
end

-------------------------------------------------------------------------------
--  Folds: a host's height glides from one value to another (a collapse rolls
--  up, an expand rolls down). One group per host, built on the host inside
--  the module's first Fold, holding one plain Animation that only times it:
--  its one OnUpdate (set once, the way Blizzard's PointsOffsetAnimationTemplate
--  drives a layout value) reads the smooth progress and writes the height, and
--  the group's one OnFinished writes the end height and runs done. Nothing
--  runs while no fold plays.
-------------------------------------------------------------------------------
-- Writes a fold's end height (never on a protected host in combat), then
-- runs its done: the module's own pass that applies its current final state.
-- A done that raises is reported after the height is written. landing: as for
-- DepartDone (the combat-start landing may still write).
local function FoldLand(host, f, landing)
    local fn = f.done
    f.done = nil
    if landing or not (InCombatLockdown() and host:IsProtected()) then host:SetHeight(f.to) end
    f.cur = f.to
    if fn then
        local ok, err = pcall(fn, host)
        if not ok then geterrorhandler()(err) end
    end
end

local function FoldStep(host, f, anim)
    -- A protected host never takes a height of ours in combat: it lands.
    if f.prot and InCombatLockdown() then
        f.group:Stop()
        FoldLand(host, f)
        return
    end
    local p = anim:GetSmoothProgress()
    local p0 = f.p0
    if p0 ~= 0 then
        -- The end moved part way (FoldTo): the rest of the glide runs from
        -- the height it stood at then.
        local span = 1 - p0
        p = span > 0.001 and (p - p0) / span or 1
        if p < 0 then p = 0 elseif p > 1 then p = 1 end
    end
    local h = f.base + (f.to - f.base) * p
    if f.px then
        -- A snapped fold: whole physical pixels, written only when they change.
        h = OnGrid(h, f.px, f.base, f.to)
        if h == f.cur then return end
    end
    f.cur = h
    host:SetHeight(h)
end

-- Glides host's height from fromH to toH. Opening (toH > fromH): the module
-- has already written its final state; the start height is written at once.
-- Closing: the module has not; done(host) applies its current final state
-- right after the last height. A fold already gliding host goes on from the
-- height it stands at; the new done replaces the old one, which never runs.
-- snap = true: every height on the way lands on a whole physical pixel of the
-- host's effective scale (the last one is toH exactly, as always).
-- False starts nothing (and ends a fold gliding host, unwritten: the caller
-- writes it all now): blocked, hidden, a height that is not a plain number,
-- secret or equal to the other, or a protected host in combat. An unroll
-- gliding host lands first.
local function Fold(host, fromH, toH, done, snap)
    local u = UnrollOn(host)
    if u then UnrollStop(u) end
    local f = foldRec[host]
    local gliding = f and f.group:IsPlaying()
    if Blocked("folds") or not host:IsShown() or type(fromH) ~= "number" or type(toH) ~= "number"
        or IsSecret(fromH) or IsSecret(toH) or fromH == toH
        or (InCombatLockdown() and host:IsProtected()) then
        if gliding then f.done = nil; f.group:Stop() end
        return false
    end
    local start = gliding and f.cur or fromH
    if start == toH then
        f.done = nil
        f.group:Stop()
        return false
    end
    if not f then
        local g = host:CreateAnimationGroup()
        local a = g:CreateAnimation("Animation")
        f = { group = g, anim = a }
        a:SetScript("OnUpdate", function(anim) FoldStep(host, f, anim) end)
        g:SetScript("OnFinished", function() FoldLand(host, f) end)
        foldRec[host] = f
    elseif gliding then
        f.group:Stop()
    end
    f.base, f.to, f.p0, f.cur, f.done = start, toH, 0, start, done
    f.prot = host:IsProtected() and true or false
    f.px = snap and PxOf(host) or nil
    host:SetHeight(start)
    local opening = toH > start
    f.anim:SetDuration((opening and FOLD_OPEN or FOLD_CLOSE) * SPEED)
    f.anim:SetSmoothing(opening and "OUT" or "IN_OUT")
    stormN = stormN + 1
    f.group:Play()
    return true
end

-- Moves the end of a fold or an unroll gliding host to h, keeping a fold's
-- done: a module's own height writes go through it while one may run. A
-- value that is not a plain number lands the glide first and returns false.
local function FoldTo(host, h)
    local u = unrollRec and host and UnrollOn(host)
    if u then
        if not Plain(h) then
            UnrollStop(u)
            return false
        end
        if h ~= u.to then
            u.base, u.p0, u.to = u.cur, u.anim:GetSmoothProgress(), h
        end
        return true
    end
    local f = foldRec and host and foldRec[host]
    if not (f and f.group:IsPlaying()) then return false end
    if type(h) ~= "number" or IsSecret(h) then
        f.group:Stop()
        FoldLand(host, f)
        return false
    end
    if h ~= f.to then
        f.base, f.p0, f.to = f.cur, f.anim:GetSmoothProgress(), h
    end
    return true
end

local function Folding(host)
    if not (foldRec and host) then return false end
    local f = foldRec[host]
    if f ~= nil and f.group:IsPlaying() then return true end
    return UnrollOn(host) ~= nil
end

-------------------------------------------------------------------------------
--  Unrolls: a menu of ours opens by its bottom edge travelling down over rows
--  that stay where they sit, instead of a plain fade. The fold machinery with
--  a start of a border's height: one plain Animation times the glide (its one
--  OnUpdate writes the height on whole physical pixels, only when it changes),
--  one Alpha animation in the same group lifts the host from UNROLL_FROM of
--  its alpha over the first UNROLL_FADE, and the host clips its children only
--  while it glides. The end height is written exactly; the module's own
--  height writes go through M.FoldTo while it glides (and one written directly
--  is taken as the new end). M.Unroll builds the group on the host inside the
--  module's call; M.UnrollShared points the engine's one record at the host,
--  for pooled lists that must not own a group.
-------------------------------------------------------------------------------
local function UnrollStep(u, anim)
    local host = u.host
    if not host then return end
    -- An unroll starts only on an unprotected host; one that turned protected
    -- never takes a height of ours in combat: it lands (its height left).
    if InCombatLockdown() and host:IsProtected() then
        u.group:Stop()
        UnrollLand(u)
        return
    end
    local p = anim:GetSmoothProgress()
    local moved = false
    local now = host:GetHeight()
    if Plain(now) and abs(now - u.cur) > 0.01 then
        -- The module wrote a height itself: the glide goes on from where it
        -- stood to that height.
        u.base, u.p0, u.to = u.cur, p, now
        moved = true
    end
    local p0 = u.p0
    if p0 ~= 0 then
        local span = 1 - p0
        p = span > 0.001 and (p - p0) / span or 1
        if p < 0 then p = 0 elseif p > 1 then p = 1 end
    end
    local h = u.base + (u.to - u.base) * p
    if u.px then h = OnGrid(h, u.px, u.base, u.to) end
    if moved or h ~= u.cur then
        u.cur = h
        host:SetHeight(h)
    end
end

local function BuildUnroll(host)
    local g = (host or Owner()):CreateAnimationGroup()
    local a = g:CreateAnimation("Animation")
    a:SetDuration(UNROLL_DUR)
    a:SetSmoothing("OUT")
    local al = g:CreateAnimation("Alpha")
    al:SetDuration(UNROLL_FADE)
    al:SetSmoothing("OUT")
    g:SetToFinalAlpha(true)
    local u = { group = g, anim = a, alpha = al, host = host, shared = host == nil }
    a:SetScript("OnUpdate", function(anim) UnrollStep(u, anim) end)
    g:SetScript("OnFinished", function() UnrollLand(u) end)
    if host then unrollRec[host] = u else unrollSh = u end
    return u
end

-- True when the unroll runs (the caller fades nothing). False starts nothing:
-- blocked, hidden, protected, an arrival or a fold of ours playing on it (a
-- departure is called off first, as an arrival does), a point that is not
-- TOP, TOPLEFT or TOPRIGHT, a height that is not a plain number, is under
-- UNROLL_MIN or not above the start, a secret or zero alpha. A host already
-- unrolling goes on (no restart): its end moves to the height the module
-- just laid out, and the glide's own height is written back at once.
local function UnrollStart(host, useShared)
    CallOff(host)
    local u = UnrollOn(host)
    if u then
        local h = host:GetHeight()
        if Plain(h) and abs(h - u.cur) > 0.01 then
            u.base, u.p0, u.to = u.cur, u.anim:GetSmoothProgress(), h
            if not (InCombatLockdown() and host:IsProtected()) then host:SetHeight(u.cur) end
        end
        return true
    end
    if Blocked("menus") or not host:IsShown() or host:IsProtected() then return false end
    local f = foldRec[host]
    if f and f.group:IsPlaying() then return false end
    local r = rec[host]
    if (r and r.group:IsPlaying()) or SharedOn(host) then return false end
    local np = host:GetNumPoints()
    if type(np) ~= "number" or np < 1 then return false end
    for i = 1, np do
        if not TOPS[(host:GetPoint(i))] then return false end
    end
    local h = host:GetHeight()
    if not Plain(h) or h < UNROLL_MIN then return false end
    local final = host:GetAlpha()
    if not Plain(final) or final <= 0 then return false end
    local px = PxOf(host)
    local start = px and UNROLL_START * px or UNROLL_START
    if start >= h then return false end
    if useShared then
        u = unrollSh or BuildUnroll(nil)
        -- One list unrolls at a time: the playing one lands first.
        if u.group:IsPlaying() then UnrollStop(u) end
        u.host = nil
        if not u.alpha:SetTarget(host) then return false end
        u.host = host
    else
        u = unrollRec[host] or BuildUnroll(host)
    end
    u.px, u.base, u.to, u.p0, u.cur, u.final = px, start, h, 0, start, final
    u.clipped = not host:DoesClipChildren()
    if u.clipped then host:SetClipsChildren(true) end
    host:SetHeight(start)
    local from = final * UNROLL_FROM
    u.alpha:SetFromAlpha(from)
    u.alpha:SetToAlpha(final)
    u.anim:SetDuration(UNROLL_DUR * SPEED)
    u.alpha:SetDuration(UNROLL_FADE * SPEED)
    -- The from alpha before Play, or the first frame shows the final one.
    host:SetAlpha(from)
    stormN = stormN + 1
    u.group:Play()
    return true
end

local function Unroll(host) return UnrollStart(host, false) end
local function UnrollShared(host) return UnrollStart(host, true) end

-------------------------------------------------------------------------------
--  The tween driver: counts, blends and turns. One frame of the engine's,
--  built at the first tween, whose one OnUpdate walks only the running tweens
--  with no allocation, and which is shown only while one runs: its own body
--  hides it when the last one ends. One record per owner and channel, kept
--  for reuse; a tween started on an owner already tweening that channel goes
--  on from the value it stands at. Every tween that ends hands its exact end
--  value to its function; a refused call drops a running one unwritten (the
--  module writes its value now). A function that raises is reported once and
--  its tween dropped.
-------------------------------------------------------------------------------
local function Out(p)
    if p <= 0 then return 0 elseif p >= 1 then return 1 end
    local q = 1 - p
    return 1 - q * q * q
end

local function TweenOf(owner, ch)
    local t = owner ~= nil and tweenRec[owner]
    return t and t[ch] or nil
end

local function TweenDrop(r)
    local i = r.slot
    if i == 0 then return end
    local last = tweenRun[tweenN]
    tweenRun[i] = last
    last.slot = i
    tweenRun[tweenN] = nil
    tweenN = tweenN - 1
    r.slot, r.owner = 0, nil
    if tweenN == 0 and driver and driver:IsShown() then driver:Hide() end
end

local function TweenCall(fn, owner, v)
    local ok, err = pcall(fn, owner, v)
    if not ok then geterrorhandler()(err) end
    return ok
end

-- Ends a running tween on its end value.
local function TweenEnd(r)
    local owner, fn, to = r.owner, r.fn, r.to
    r.cur = to
    TweenDrop(r)
    TweenCall(fn, owner, to)
end

-- Walks the running tweens from the last, so a tween that ends (and is
-- swapped out) never skips one; a function that ends or starts others while
-- the walk runs is safe (a new one waits for the next frame).
local function TweenTick(self)
    local now = GetTime()
    local i = tweenN
    while i > 0 do
        local r = tweenRun[i]
        if r then
            local p = (now - r.start) / r.dur
            if p >= 1 then
                TweenEnd(r)
            else
                local v = r.from + (r.to - r.from) * Out(p)
                r.cur = v
                if not TweenCall(r.fn, r.owner, v) then TweenDrop(r) end
            end
        end
        i = i - 1
        if i > tweenN then i = tweenN end
    end
    -- The last one's end hid it already (TweenDrop); this only catches a walk
    -- that found none.
    if tweenN == 0 and self:IsShown() then self:Hide() end
end

local function TweenAdd(r)
    tweenN = tweenN + 1
    tweenRun[tweenN] = r
    r.slot = tweenN
    if not driver then
        driver = CreateFrame("Frame")
        driver:SetScript("OnUpdate", TweenTick)
    end
    if not driver:IsShown() then driver:Show() end
end

-- Starts owner's tween on channel ch, or lets a running one go on from where
-- it stands (one already heading for to keeps its course). False when there
-- is nothing to tween (it stands at to): the caller writes to. dur is scaled
-- by the Animation Speed unless fixed (the level-up toast's count).
local function TweenStart(owner, ch, r, from, to, dur, fn, fixed)
    if r and r.slot > 0 then
        r.fn = fn
        if r.to == to then return true end
        if r.cur == to then
            TweenDrop(r)
            return false
        end
        r.from, r.to, r.start = r.cur, to, GetTime()
        return true
    end
    if from == to then return false end
    if not r then
        local t = tweenRec[owner]
        if not t then
            t = {}
            tweenRec[owner] = t
        end
        r = { slot = 0 }
        t[ch] = r
    end
    r.owner, r.fn, r.from, r.to, r.cur, r.dur, r.start = owner, fn, from, to, from, fixed and dur or dur * SPEED, GetTime()
    TweenAdd(r)
    stormN = stormN + 1
    return true
end

-- Counts from from to to, up or down (a gain or a loss, owner 2026-11-28),
-- write(owner, v) each frame and write(owner, to) last; a count running on
-- owner goes on from where it stands. False (the module writes to now; a
-- count running on owner is dropped): blocked, owner hidden, a value that is
-- not a plain number, or nothing to count (to where the count stands). lead:
-- the level-up toast's count, played whatever the picks, at its own pace
-- (Blocked).
local function Count(owner, from, to, write, lead)
    local r = TweenOf(owner, CH_COUNT)
    local running = r ~= nil and r.slot > 0
    if Blocked("counts", lead) or type(write) ~= "function" or not Visible(owner)
        or not Plain(from) or not Plain(to) then
        if running then TweenDrop(r) end
        return false
    end
    return TweenStart(owner, CH_COUNT, r, from, to, lead and LEAD_COUNT_DUR or COUNT_DUR, write, lead)
end

-- A progress fill (a quest's ring) eased from from to to, apply(owner, v)
-- each frame and apply(owner, to) last; one running goes on from where it
-- stands. False (the module applies to now; a sweep running on owner is
-- dropped): blocked (Smooth Bars off), owner hidden, a value that is not a
-- plain number, or nothing to sweep.
local function Sweep(owner, from, to, apply)
    local r = TweenOf(owner, CH_SWEEP)
    if Blocked("bars") or type(apply) ~= "function" or not Visible(owner)
        or not Plain(from) or not Plain(to) then
        if r and r.slot > 0 then TweenDrop(r) end
        return false
    end
    return TweenStart(owner, CH_SWEEP, r, from, to, SWEEP_DUR, apply)
end

local function Counting(owner)
    local r = TweenOf(owner, CH_COUNT)
    return r ~= nil and r.slot > 0
end

-- An eased mix from from to to on owner's channel (any key the module picks),
-- apply(owner, v) each frame and apply(owner, to) last. False (the module
-- applies to now; a blend running on that channel is dropped): blocked,
-- owner hidden, no channel, a value that is not a plain number, or nothing
-- to blend.
local function Blend(owner, channel, from, to, apply)
    local r = channel ~= nil and TweenOf(owner, channel) or nil
    if channel == nil or type(apply) ~= "function" or Blocked("settings") or not Visible(owner)
        or not Plain(from) or not Plain(to) then
        if r and r.slot > 0 then TweenDrop(r) end
        return false
    end
    return TweenStart(owner, channel, r, from, to, BLEND_DUR, apply)
end

local function TurnApply(tex, v)
    tex:SetRotation(v)
end

local function IsTexture(o)
    return type(o) == "table" and o.GetObjectType ~= nil and o:GetObjectType() == "Texture"
end

-- A texture's rotation (radians) eased from from to to through SetRotation:
-- a fold's arrow turning with it (the settings sections' show more and less
-- links, a quest's collapse arrow), so Collapse & Expand gates it. False (the
-- module sets to now; a turn running on tex is dropped): not a texture (a font
-- string, a frame), hidden, blocked, a value that is not a plain number, or
-- nothing to turn.
local function Turn(tex, from, to)
    local isTex = IsTexture(tex)
    local r = isTex and TweenOf(tex, CH_TURN) or nil
    if not isTex or Blocked("folds") or not Visible(tex) or not Plain(from) or not Plain(to) then
        if r and r.slot > 0 then TweenDrop(r) end
        return false
    end
    return TweenStart(tex, CH_TURN, r, from, to, TURN_DUR, TurnApply)
end

-------------------------------------------------------------------------------
--  Reveals: a window of ours opens behind a clip edge that travels away from
--  the edge it keeps (Quest Details: away from the quest tracker). Nothing on
--  the window moves or resizes, so its text never re-wraps or shifts a pixel:
--  for the glide the window goes under a clip frame of the engine's (its own
--  parent's child, its strata, one level under it, over its rect), whose width
--  grows from the kept edge on whole physical pixels through the tween driver;
--  at the end the window goes back to its parent at its own level and the clip
--  frame hides. One reveal at a time (a second lands the first). A window under
--  a clipping frame takes no mouse, so the glide is short. Refused in combat.
--  A conceal is a reveal run backwards as the window closes (M.Conceal): the
--  clip edge travels back to the kept edge, then the caller's done(host) hides
--  it and it goes back to its parent. It counts as a departure (M.Departing);
--  a show while it runs (M.Stay) or M.Settle calls it off: the window stays,
--  whole, on its parent. A reveal or conceal started meanwhile finishes it
--  (its done runs).
-------------------------------------------------------------------------------
-- finished: the glide reached its end (a conceal's done runs, before the
-- window goes back to its parent, so it never shows whole there).
local function RevealLand(rv, finished)
    local host = rv.host
    if not host then return end
    rv.host = nil
    local done = finished and rv.conceal and rv.done or nil
    rv.conceal, rv.done = nil, nil
    if done then
        local ok, err = pcall(done, host)
        if not ok then geterrorhandler()(err) end
    end
    rv.holder:SetClipsChildren(false)
    host:SetParent(rv.parent)
    host:SetFrameLevel(rv.level)
    rv.holder:Hide()
end

local function RevealApply(holder, w)
    local rv = revealRec
    if not (rv and rv.host) then return end
    if (rv.conceal and w <= rv.to) or (not rv.conceal and w >= rv.to) then
        RevealLand(rv, true)
        return
    end
    if rv.px then w = OnGrid(w, rv.px, rv.from, rv.to) end
    if w ~= rv.w then
        rv.w = w
        holder:SetWidth(w)
    end
end

-- Ends the glide playing, if one is, as a new reveal or conceal starts: a
-- reveal lands open, a conceal finishes (its window hides).
local function RevealFinish()
    local rv = revealRec
    if not (rv and rv.host) then return end
    local r = TweenOf(rv.holder, CH_REVEAL)
    if r and r.slot > 0 then TweenEnd(r) else RevealLand(rv, true) end
end

-- M.Settle on host: a reveal lands open; a conceal is called off (the window
-- stays, whole, on its parent).
local function RevealSettle(host)
    local rv = revealRec
    if not (rv and rv.host and rv.host == host) then return end
    local r = TweenOf(rv.holder, CH_REVEAL)
    if rv.conceal then
        if r and r.slot > 0 then TweenDrop(r) end
        RevealLand(rv, false)
    elseif r and r.slot > 0 then
        TweenEnd(r)
    else
        RevealLand(rv, true)
    end
end

ConcealOff = function(host)
    local rv = revealRec
    if not (rv and rv.conceal and rv.host == host) then return false end
    RevealSettle(host)
    return true
end

-- Puts host under the clip frame, hung from its kept edge over its rect, the
-- clip frame width-less until the caller sets it. Returns the record and the
-- window's full width in the clip frame's units, nil for an unusable rect.
local function RevealHold(host, keep)
    local l, r, t, b = host:GetLeft(), host:GetRight(), host:GetTop(), host:GetBottom()
    if not (Plain(l) and Plain(r) and Plain(t) and Plain(b)) or r - l < 8 or t - b < 8 then return nil end
    RevealFinish()
    local rv = revealRec
    if not rv then
        rv = { holder = CreateFrame("Frame") }
        rv.holder:Hide()
        revealRec = rv
    end
    local holder = rv.holder
    local parent = host:GetParent()
    local level = host:GetFrameLevel()
    holder:SetParent(parent)
    holder:SetFrameStrata(host:GetFrameStrata())
    holder:SetFrameLevel(level > 0 and level - 1 or 0)
    -- Over the host's rect, in the clip frame's own units, hung from the kept
    -- edge (screen coordinates from UIParent's bottom left).
    local k = host:GetEffectiveScale() / holder:GetEffectiveScale()
    local w = (r - l) * k
    holder:ClearAllPoints()
    if keep == "LEFT" then
        holder:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l * k, t * k)
    else
        holder:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", r * k, t * k)
    end
    holder:SetHeight((t - b) * k)
    rv.host, rv.parent, rv.level, rv.px = host, parent, level, PxOf(holder)
    rv.conceal, rv.done = nil, nil
    return rv, w
end

-- The clip frame's narrowest width: two physical pixels.
local function RevealEdge(rv)
    return rv.px and 2 * rv.px or 2
end

local function Reveal(host, keep)
    if Blocked("windows") or InCombatLockdown() or (keep ~= "LEFT" and keep ~= "RIGHT")
        or not Visible(host) or host:IsProtected() then
        return false
    end
    local rv, w = RevealHold(host, keep)
    if not rv then return false end
    local holder = rv.holder
    local from = RevealEdge(rv)
    rv.from, rv.to, rv.w = from, w, from
    holder:SetWidth(from)
    holder:SetClipsChildren(true)
    holder:Show()
    host:SetParent(holder)
    host:SetFrameLevel(rv.level)
    if not TweenStart(holder, CH_REVEAL, TweenOf(holder, CH_REVEAL), from, w, REVEAL_DUR, RevealApply) then
        RevealLand(rv, true)
        return false
    end
    return true
end

-- A shown window of ours closes behind the clip edge travelling back to keep
-- ("LEFT" or "RIGHT"), then done(host) hides it; a window still revealing
-- turns back from where its edge stands. False = nothing plays (blocked, in
-- combat, hidden, protected, no usable rect): the caller closes it itself.
local function Conceal(host, keep, done)
    if Blocked("windows") or InCombatLockdown() or (keep ~= "LEFT" and keep ~= "RIGHT")
        or type(done) ~= "function" or not Visible(host) or host:IsProtected() then
        return false
    end
    local rv, from = revealRec, nil
    if rv and rv.host == host and rv.conceal then
        -- Already closing (a second click): it goes on, with the newest done.
        rv.done = done
        return true
    end
    if rv and rv.host == host and not rv.conceal then
        -- Still revealing: the same clip frame, its edge turning back.
        local r = TweenOf(rv.holder, CH_REVEAL)
        if r and r.slot > 0 then TweenDrop(r) end
        from = rv.w
    else
        rv, from = RevealHold(host, keep)
        if not rv then return false end
        local holder = rv.holder
        holder:SetWidth(from)
        holder:SetClipsChildren(true)
        holder:Show()
        host:SetParent(holder)
        host:SetFrameLevel(rv.level)
    end
    local to = RevealEdge(rv)
    rv.conceal, rv.done = true, done
    rv.from, rv.to, rv.w = from, to, from
    if from <= to or not TweenStart(rv.holder, CH_REVEAL, TweenOf(rv.holder, CH_REVEAL), from, to, CONCEAL_DUR, RevealApply) then
        RevealLand(rv, false)
        return false
    end
    return true
end

-------------------------------------------------------------------------------
--  Blizzard windows (the Blizzard Windows category): a window Blizzard Skins+
--  skins fades in as it shows (its skin engine's show hook calls this). Not an
--  animation group: Blizzard's code goes on writing a window's children (text
--  colors, button states) for a few frames after a show, and an alpha written
--  under a fading ancestor's group does not take (PARENT.md, Relaxed
--  Animations > Dropdown lists and arrows). So the tween driver writes the
--  window's own alpha, which leaves its children's values alone. Nothing is
--  written on the window but its alpha, and the record lives in the engine's
--  weak table. A window whose alpha anything else changes while it fades keeps
--  that alpha (the fade stops writing); never inside a protected instance
--  (EllesmereUI.InProtectedInstance, as for the game tooltip), never a
--  forbidden window, a secret or zero alpha. Shown again while it fades, it
--  goes on from where it stands.
-------------------------------------------------------------------------------
local function BWinApply(frame, v)
    local st = bwinRec[frame]
    if not st or st.off then return end
    local cur = frame:GetAlpha()
    if IsSecret(cur) or abs(cur - st.last) > 0.01 then
        st.off = true
        return
    end
    frame:SetAlpha(v)
    st.last = v
end

local function ArriveBlizzard(frame)
    if Blocked("blizzwindows") or type(frame) ~= "table" or frame:IsForbidden() or not Visible(frame)
        or EUI.InProtectedInstance() then
        return false
    end
    local r = TweenOf(frame, CH_BWIN)
    if r and r.slot > 0 then return true end
    local final = frame:GetAlpha()
    if not Plain(final) or final <= 0 then return false end
    local st = bwinRec[frame]
    if not st then
        st = {}
        bwinRec[frame] = st
    end
    st.off, st.last = false, 0
    -- The start alpha now, or the window's first frame shows it whole.
    frame:SetAlpha(0)
    if not TweenStart(frame, CH_BWIN, r, 0, final, BWIN_DUR, BWinApply) then
        frame:SetAlpha(final)
        return false
    end
    return true
end

-------------------------------------------------------------------------------
--  A window of ours arriving (M.Arrive with the window kind): the tween
--  driver writes the window's own alpha, eased from its from alpha to the
--  alpha it had, as for a Blizzard window. Never an animation group: the
--  frame a group starts on a window in pays for everything the window holds
--  (website bug #575, the owner's timing of the bag window 2026-12-01: its
--  group added 34 ms to the opening frame, the same fade written by hand 3 ms;
--  the frames during either fade cost the same). A group's rule holds: a
--  module that writes the window's alpha while it fades calls M.Settle first,
--  or its write is replaced the next frame.
-------------------------------------------------------------------------------
local function WinApply(host, v)
    host:SetAlpha(v)
end

WinOn = function(host)
    local r = TweenOf(host, CH_WIN)
    return r ~= nil and r.slot > 0
end

-- host's fade from from to final over dur seconds (already scaled by the
-- Animation Speed); from is written now, or the window's first frame shows it
-- whole.
WinArrive = function(host, from, final, dur)
    host:SetAlpha(from)
    if not TweenStart(host, CH_WIN, TweenOf(host, CH_WIN), from, final, dur, WinApply, true) then
        host:SetAlpha(final)
    end
end

-- A departure takes the window's fade over: it stops where it stands and its
-- end alpha is handed back (nil while none runs).
WinTake = function(host)
    local r = TweenOf(host, CH_WIN)
    if not (r and r.slot > 0) then return nil end
    local final = r.to
    TweenDrop(r)
    return final
end

-- Ends owner's running tweens on their end values. A function may start
-- another tween on owner, so the walk starts again after each end (capped).
local function SettleTweens(owner)
    local t = tweenRec[owner]
    if not t then return end
    for _ = 1, 16 do
        local hit
        for _, r in pairs(t) do
            if r.slot > 0 then
                hit = r
                break
            end
        end
        if not hit then return end
        TweenEnd(hit)
    end
end

-------------------------------------------------------------------------------
--  The pop: a shown, text-free texture of ours scales up from POP_FROM and
--  fades in from 0 to its own alpha, centred on itself, on one group the
--  engine owns (SetTarget), one pop at a time. Its alpha 0 is written before
--  Play (PROBE-RESULTS 1: the first frame would show it whole); the group
--  ends on its own alpha, and a pop cut short puts that alpha back. Never a
--  font string or a frame.
-------------------------------------------------------------------------------
local function StopPop()
    local p = popRec
    if p.group:IsPlaying() then
        p.group:Stop()
        if p.region then p.region:SetAlpha(p.final) end
    end
    p.region = nil
end

local function BuildPop()
    local g = Owner():CreateAnimationGroup()
    local s = g:CreateAnimation("Scale")
    s:SetScaleFrom(POP_FROM, POP_FROM)
    s:SetScaleTo(1, 1)
    s:SetOrigin("CENTER", 0, 0)
    s:SetDuration(POP_DUR)
    s:SetSmoothing("OUT")
    local a = g:CreateAnimation("Alpha")
    a:SetFromAlpha(0)
    a:SetDuration(POP_DUR)
    a:SetSmoothing("OUT")
    g:SetToFinalAlpha(true)
    local p = { group = g, scale = s, alpha = a }
    g:SetScript("OnFinished", function()
        if p.region then p.region:SetAlpha(p.final) end
        p.region = nil
    end)
    popRec = p
    return p
end

-- True when the pop plays. False: blocked, not a texture, hidden, a secret or
-- zero alpha. A pop playing (on this texture or another) lands first.
local function Pop(region)
    if Blocked("settings") or not IsTexture(region) or not Visible(region) then return false end
    if popRec then StopPop() end
    local final = region:GetAlpha()
    if not Plain(final) or final <= 0 then return false end
    local p = popRec or BuildPop()
    if not (p.scale:SetTarget(region) and p.alpha:SetTarget(region)) then return false end
    p.region, p.final = region, final
    p.scale:SetDuration(POP_DUR * SPEED)
    p.alpha:SetDuration(POP_DUR * SPEED)
    p.alpha:SetToAlpha(final)
    region:SetAlpha(0)
    stormN = stormN + 1
    p.group:Play()
    return true
end

-------------------------------------------------------------------------------
--  The draw: a shown, text-free texture of ours (a toast's accent line) draws
--  out from its centre to the width it has, its alpha rising from 0 over the
--  first DRAW_FADE s, on one group the engine owns (SetTarget), one draw at a
--  time. A horizontal scale only, never the texture's size or anchors. Its
--  alpha 0 is written before Play (PROBE-RESULTS 1); the group ends on its own
--  alpha, and a draw cut short puts that alpha back. Never a font string or a
--  frame.
-------------------------------------------------------------------------------
local function StopDraw()
    local p = drawRec
    if p.group:IsPlaying() then
        p.group:Stop()
        if p.region then p.region:SetAlpha(p.final) end
    end
    p.region = nil
end

local function BuildDraw()
    local g = Owner():CreateAnimationGroup()
    local s = g:CreateAnimation("Scale")
    s:SetScaleFrom(DRAW_FROM, 1)
    s:SetScaleTo(1, 1)
    s:SetOrigin("CENTER", 0, 0)
    s:SetDuration(DRAW_DUR)
    s:SetSmoothing("OUT")
    local a = g:CreateAnimation("Alpha")
    a:SetFromAlpha(0)
    a:SetDuration(DRAW_FADE)
    a:SetSmoothing("OUT")
    g:SetToFinalAlpha(true)
    local p = { group = g, scale = s, alpha = a }
    g:SetScript("OnFinished", function()
        if p.region then p.region:SetAlpha(p.final) end
        p.region = nil
    end)
    drawRec = p
    return p
end

-- True when the draw plays. False: blocked (a loading screen, Unlock Mode),
-- not a texture, hidden, a secret or zero alpha. A draw playing (on this
-- texture or another) lands first. A toast's start: it plays whatever the
-- picks, at its own pace.
local function Draw(region)
    if Blocked(nil, true) or not IsTexture(region) or not Visible(region) then return false end
    if drawRec then StopDraw() end
    local final = region:GetAlpha()
    if not Plain(final) or final <= 0 then return false end
    local p = drawRec or BuildDraw()
    if not (p.scale:SetTarget(region) and p.alpha:SetTarget(region)) then return false end
    p.region, p.final = region, final
    p.scale:SetDuration(DRAW_DUR)
    p.alpha:SetDuration(DRAW_FADE)
    p.alpha:SetToAlpha(final)
    region:SetAlpha(0)
    stormN = stormN + 1
    p.group:Play()
    return true
end

-------------------------------------------------------------------------------
--  The wave (a bag window's slots arriving): each of the first n frames fades
--  from 0 to the alpha it has, after its own delay. The tween driver writes
--  the alphas, one record per wave (its frames and delays, copied from the
--  caller's lists at the start, so a caller may reuse them): never a group
--  per frame, whose Play costs the window's opening frame what each frame
--  holds (website bug #575, the owner's timing 2026-12-01: 132 slots' groups
--  added 48 ms to the opening frame, the same wave written by hand nothing to
--  measure; the frames during either cost the same). Every waved frame is at
--  0 from the call on (written there, so its first frame never shows it
--  whole), a frame still waiting for its delay is not written again, and each
--  lands on the alpha it had, also when its window hides mid-wave (the driver
--  is the engine's, so the wave runs on: a slot left at 0 never recovers).
--  A module alpha write on a slot during its fade is replaced the next frame:
--  the module calls M.Settle(slot) before such a write, which lands that slot
--  alone. Never in combat.
-------------------------------------------------------------------------------
-- Writes a wave's frames for the time since its start. v = 1 is its end (the
-- driver's last call, Settle and off; a tween's eased value stays below 1
-- until then): every frame still in it lands.
local function WaveStep(w, v)
    local t = GetTime() - w.start
    local fade, last = w.fade, v >= 1
    local wf, wd = w.f, w.d
    for i = 1, w.n do
        local f = wf[i]
        if f then
            local c = waveRec[f]
            local p = last and 1 or (t - wd[i]) / fade
            if p >= 1 then
                wf[i] = nil
                c.w = nil
                f:SetAlpha(c.final)
            elseif p > 0 then
                f:SetAlpha(c.final * Out(p))
            end
        end
    end
end

-- f lands on its alpha now and leaves its wave (Settle).
local function WaveSettle(f)
    local c = waveRec[f]
    local w = c and c.w
    if not w then return end
    w.f[c.i] = nil
    c.w = nil
    f:SetAlpha(c.final)
end

-- True when at least one frame's fade started; the whole wave is ONE start
-- against the storm cap. False: combat, blocked, n not at least 1, or no
-- frame to fade. A frame that is hidden, has a secret or zero alpha, or
-- already fades (a wave or an arrival of ours) is skipped, except that a
-- frame an earlier wave faded and that now reads 0 with no fade running gets
-- that wave's alpha back first (a slot left at 0 never recovers otherwise:
-- a zero alpha is skipped), so a module never hides a waved frame by alpha 0.
-- delayOf(i) gives frame i's delay in seconds, kept between 0 and
-- WAVE_SPREAD.
local function Cascade(frames, n, delayOf)
    if Blocked("cascade") or InCombatLockdown() or type(frames) ~= "table" or not Plain(n) or n < 1 then return false end
    if n > WAVE_CAP then n = WAVE_CAP end
    local delayFn = type(delayOf) == "function" and delayOf or nil
    -- A record whose wave ended, else a new one (two bag windows can wave at once).
    local w
    for k = 1, #wavePool do
        local x = wavePool[k]
        local r = TweenOf(x, CH_WAVE)
        if not (r and r.slot > 0) then
            w = x
            break
        end
    end
    if not w then
        w = { f = {}, d = {}, n = 0 }
        wavePool[#wavePool + 1] = w
    end
    local wf, wd = w.f, w.d
    local played, longest = 0, 0
    for i = 1, n do
        local f = frames[i]
        if Visible(f) then
            local c = waveRec[f]
            local r = rec[f]
            if not ((c and c.w) or (r and r.group:IsPlaying())) then
                local a = f:GetAlpha()
                if c and Plain(a) and a == 0 and Plain(c.final) and c.final > 0 then
                    f:SetAlpha(c.final)
                    a = f:GetAlpha()
                end
                if Plain(a) and a > 0 then
                    if not c then
                        c = {}
                        waveRec[f] = c
                    end
                    local d = delayFn and delayFn(i) or 0
                    if not Plain(d) or d < 0 then d = 0 elseif d > WAVE_SPREAD then d = WAVE_SPREAD end
                    d = d * SPEED
                    if d > longest then longest = d end
                    played = played + 1
                    wf[played], wd[played] = f, d
                    c.final, c.w, c.i = a, w, played
                    f:SetAlpha(0)
                end
            end
        end
    end
    for i = played + 1, w.n do wf[i], wd[i] = nil, nil end
    w.n = played
    if played == 0 then return false end
    w.start, w.fade = GetTime(), WAVE_FADE * SPEED
    -- The start counts against the storm cap (TweenStart).
    TweenStart(w, CH_WAVE, TweenOf(w, CH_WAVE), 0, 1, longest + w.fade, WaveStep, true)
    return true
end

local function Flash(host, kind)
    if Blocked("effects") or not host:IsShown() then return end
    local fk = FLASHES[kind]
    if not fk then return end
    local f = flashRec[host]
    if f and f.group:IsPlaying() then return end
    if not f then
        local ov = CreateFrame("Frame", nil, host)
        ov:SetAllPoints(host)
        ov:EnableMouse(false)
        ov:SetAlpha(0)
        local tex = ov:CreateTexture(nil, "OVERLAY")
        tex:SetAllPoints(ov)
        tex:SetTexture("Interface\\Buttons\\WHITE8X8")
        tex:SetBlendMode("ADD")
        local g = ov:CreateAnimationGroup()
        local up = g:CreateAnimation("Alpha")
        up:SetOrder(1)
        up:SetFromAlpha(0)
        up:SetDuration(0.06)
        up:SetSmoothing("OUT")
        local down = g:CreateAnimation("Alpha")
        down:SetOrder(2)
        down:SetToAlpha(0)
        down:SetDuration(0.24)
        down:SetSmoothing("OUT")
        f = { frame = ov, tex = tex, group = g, up = up, down = down }
        flashRec[host] = f
    end
    local ov = f.frame
    local level = host:GetFrameLevel() + 3
    if level > 10000 then level = 10000 end
    if ov:GetFrameLevel() ~= level then ov:SetFrameLevel(level) end
    if not ov:IsShown() then ov:Show() end
    f.tex:SetVertexColor(fk.r, fk.g, fk.b, 1)
    f.up:SetToAlpha(fk.peak)
    f.down:SetFromAlpha(fk.peak)
    f.up:SetDuration(0.06 * SPEED)
    f.down:SetDuration(0.24 * SPEED)
    stormN = stormN + 1
    f.group:Play()
end

-- True while a tween, the pop or the draw runs on o: all the engine animates on
-- a texture or font string, so a caller about to reset many regions (the
-- options pool) settles only the ones this names, not every one.
local function Busy(o)
    local t = tweenRec and tweenRec[o]
    if t then
        for _, r in pairs(t) do
            if r.slot > 0 then return true end
        end
    end
    return (popRec ~= nil and popRec.region == o) or (drawRec ~= nil and drawRec.region == o)
end

local function Settle(host)
    if not host or not rec then return end
    local r = rec[host]
    if r and r.group:IsPlaying() then
        r.group:Stop()
        host:SetAlpha(r.final)
    end
    -- A departure called off: the host stays shown, at its alpha.
    local d = depRec[host]
    if d and d.group:IsPlaying() then
        d.done = nil
        d.group:Stop()
        host:SetAlpha(d.final)
    end
    for _, s in pairs(shared) do
        if s.target == host then StopShared(s) end
    end
    local f = flashRec[host]
    if f and f.group:IsPlaying() then f.group:Stop() end
    -- A reveal lands: the window back on its parent at its level.
    RevealSettle(host)
    -- A fold lands where it was going, its done run.
    local fo = foldRec[host]
    if fo and fo.group:IsPlaying() then
        fo.group:Stop()
        FoldLand(host, fo)
    end
    -- An unroll lands on its height, its clip and alpha back.
    local u = UnrollOn(host)
    if u then UnrollStop(u) end
    -- A tween ends on its end value; a pop or a draw stops; a wave's fade on
    -- host lands on its alpha.
    SettleTweens(host)
    if popRec and popRec.region == host then StopPop() end
    if drawRec and drawRec.region == host then StopDraw() end
    WaveSettle(host)
end

local function SettleAll()
    for host, r in pairs(rec) do
        if r.group:IsPlaying() then
            r.group:Stop()
            host:SetAlpha(r.final)
        end
    end
    -- A departure lands where it was going: its host hidden, its alpha back.
    for host, d in pairs(depRec) do
        if d.group:IsPlaying() then
            d.group:Stop()
            DepartDone(host, d)
        end
    end
    for _, s in pairs(shared) do StopShared(s) end
    for _, f in pairs(flashRec) do
        if f.group:IsPlaying() then f.group:Stop() end
        f.frame:Hide()
    end
    for tt, t in pairs(tipRec) do
        if t.group:IsPlaying() then
            pcall(t.group.Stop, t.group)
            pcall(tt.SetAlpha, tt, t.final)
        end
    end
    -- A fold lands on its height, its done run.
    for host, f in pairs(foldRec) do
        if f.group:IsPlaying() then
            f.group:Stop()
            FoldLand(host, f)
        end
    end
    -- An unroll lands on its height, its clip and alpha back.
    for _, u in pairs(unrollRec) do
        if u.group:IsPlaying() then UnrollStop(u) end
    end
    if unrollSh and unrollSh.group:IsPlaying() then UnrollStop(unrollSh) end
    -- Every tween ends on its end value (nothing new starts while off), the
    -- driver hidden with the last: every window arrival and every wave lands
    -- with them. The pop and the draw stop.
    while tweenN > 0 do TweenEnd(tweenRun[tweenN]) end
    if popRec then StopPop() end
    if drawRec then StopDraw() end
end

-- Right before combat lockdown starts (PLAYER_REGEN_DISABLED, while protected
-- calls are still allowed): a departure, a fold or an unroll still playing on
-- a protected host lands now, so no hide or height of ours reaches one in
-- combat. The hosts are listed first: a done may start another animation.
local function LandProtected()
    local n = 0
    for host, d in pairs(depRec) do
        if d.group:IsPlaying() and host:IsProtected() then n = n + 1; landList[n] = host end
    end
    for i = 1, n do
        local host = landList[i]
        landList[i] = nil
        local d = depRec[host]
        if d and d.group:IsPlaying() then
            d.group:Stop()
            DepartDone(host, d, true)
        end
    end
    n = 0
    for host, f in pairs(foldRec) do
        if f.group:IsPlaying() and host:IsProtected() then n = n + 1; landList[n] = host end
    end
    for i = 1, n do
        local host = landList[i]
        landList[i] = nil
        local f = foldRec[host]
        if f and f.group:IsPlaying() then
            f.group:Stop()
            FoldLand(host, f, true)
        end
    end
    -- An unroll refuses a protected host, so only one whose host turned
    -- protected while it glided lands here.
    n = 0
    for host, u in pairs(unrollRec) do
        if u.group:IsPlaying() and host:IsProtected() then n = n + 1; landList[n] = host end
    end
    for i = 1, n do
        local host = landList[i]
        landList[i] = nil
        local u = unrollRec[host]
        if u and u.group:IsPlaying() then
            u.group:Stop()
            UnrollLand(u, true)
        end
    end
    local s = unrollSh
    if s and s.host and s.group:IsPlaying() and s.host:IsProtected() then
        s.group:Stop()
        UnrollLand(s, true)
    end
end

-------------------------------------------------------------------------------
--  The game tooltip's fade-in (owner 2026-11-27). The game tooltip and its two
--  item comparison tooltips fade in as they come up: the only Blizzard frames
--  the engine animates, by the owner's call. Their hooks are installed at the
--  first turn on and return at once while off; the records live in the
--  engine's own tables, and nothing is written on a tooltip but its alpha.
--  Never inside a protected instance (Mythic+,
--  raid or PvP combat, dev mode: EllesmereUI.InProtectedInstance; owner: no
--  taint risk there), never on a forbidden tooltip or one whose alpha is
--  secret, never on one back within TIP_HANDOFF of its hide (sweeping across
--  a bar of buttons keeps it up), and no fade-out: Blizzard hides the tooltip
--  itself (its own world-unit fade stays as it is). Every widget call is
--  pcall'd: a tooltip under a restricted anchor refuses them, and the pass is
--  skipped.
-------------------------------------------------------------------------------
local function TipPlay(tt)
    local final = tt:GetAlpha()
    if IsSecret(final) then return end
    local t = tipRec[tt]
    -- A fade of ours cut short can leave its start alpha behind: below the
    -- alpha our last fade landed on, with none of ours playing, the tooltip's
    -- own alpha is that one, never the leftover.
    if t and t.final and final < t.final and not t.group:IsPlaying() then final = t.final end
    local from, dur = Profile("tooltip", final)
    if final <= from then return end
    if not t then
        local g = tt:CreateAnimationGroup()
        local a = g:CreateAnimation("Alpha")
        a:SetSmoothing("OUT")
        g:SetToFinalAlpha(true)
        t = { group = g, anim = a }
        tipRec[tt] = t
    end
    if t.group:IsPlaying() then return end
    t.final = final
    t.anim:SetFromAlpha(from)
    t.anim:SetToAlpha(final)
    t.anim:SetDuration(dur)
    -- The from alpha before Play, or the first frame shows the final one.
    tt:SetAlpha(from)
    stormN = stormN + 1
    t.group:Play()
    -- For TipReshown: the frame this fade started in, and its start alpha.
    t.at, t.from = GetTime(), from
end

-- A tooltip shown again in the frame its fade started: the game puts a
-- tooltip's alpha back to full on every Show, and the fade's animation draws
-- only from the next frame, so that frame drew the tooltip whole before the
-- fade (owner's debug trace 2026-11-30: the Spell ID lines' post-call shows
-- the tooltip again inside SetSpellByID; the Item ID, Max Stack and item
-- level lines do the same). The start alpha goes back after each such Show.
-- A post-hook on the tooltip's Show, installed with the others.
local function TipReshown(tt)
    if not on then return end
    local t = tipRec[tt]
    if not (t and t.at == GetTime() and t.group:IsPlaying()) then return end
    pcall(tt.SetAlpha, tt, t.from)
end

-- A hand-off (the tooltip back within TIP_HANDOFF of its hide) never fades: it
-- lands at once on the alpha our last fade was going to. Measured on the WoW
-- Forever custom quest tracker (the
-- owner's debug logs, 2026-11-27): a quest row shows the tooltip and starts
-- the fade, and its secure overlay's hide and show come in the same frame; a
-- fade playing through that hide, and one stopped and played again inside
-- that show, both held their start alpha (0) until their end time and only
-- then landed, so the tooltip stayed invisible and popped in. A fade cut
-- short by a hide lands the same way.
local function TipLand(tt, t)
    if t.group:IsPlaying() then t.group:Stop() end
    local a = tt:GetAlpha()
    if IsSecret(a) or a >= t.final then return end
    tt:SetAlpha(t.final)
end

local function TipShown(tt)
    if not on then return end
    local hid = tipHid[tt]
    if hid and GetTime() - hid < TIP_HANDOFF then
        local t = tipRec[tt]
        if t and t.final and not pcall(TipLand, tt, t) then
            -- Refused part way: never leave the tooltip below its alpha.
            pcall(tt.SetAlpha, tt, t.final)
        end
        return
    end
    if Blocked("tooltips") or tt:IsForbidden() or EUI.InProtectedInstance() then return end
    if not pcall(TipPlay, tt) then
        -- Refused part way: never leave the tooltip at its from alpha.
        local t = tipRec[tt]
        if t and t.final and not t.group:IsPlaying() then pcall(tt.SetAlpha, tt, t.final) end
    end
end

local function TipHidden(tt)
    if on then tipHid[tt] = GetTime() end
end

local function HookTips()
    if tipHooked then return end
    tipHooked = true
    local names = { "GameTooltip", "ShoppingTooltip1", "ShoppingTooltip2" }
    for i = 1, #names do
        local tt = _G[names[i]]
        if tt and tt.HookScript then
            tt:HookScript("OnShow", TipShown)
            tt:HookScript("OnHide", TipHidden)
            hooksecurefunc(tt, "Show", TipReshown)
        end
    end
end

-- Hands v to one setter. A setter that raises is reported and the rest are
-- still fed, so no file is left holding the other state.
local function Feed(fn, v)
    if type(fn) ~= "function" then return end
    local ok, err = pcall(fn, v)
    if not ok then geterrorhandler()(err) end
end

local function OnEngineEvent(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        LandProtected()
    elseif event == "LOADING_SCREEN_ENABLED" then
        loading = true
    else
        loading = false
        Quiet(WORLD_QUIET)
    end
end

-- The table every setter receives, made once by Build (its own function: Lua
-- 5.1 allows a function 60 upvalues, and Build is near them).
local function NewM()
    return {
        Arrive = Arrive,
        ArriveShared = ArriveShared,
        Depart = Depart,
        Stay = Stay,
        Departing = Departing,
        Fold = Fold,
        FoldTo = FoldTo,
        Folding = Folding,
        Unroll = Unroll,
        UnrollShared = UnrollShared,
        Count = Count,
        Counting = Counting,
        Sweep = Sweep,
        Reveal = Reveal,
        Conceal = Conceal,
        ArriveBlizzard = ArriveBlizzard,
        Blend = Blend,
        Turn = Turn,
        Pop = Pop,
        Draw = Draw,
        Cascade = Cascade,
        Out = Out,
        Flash = Flash,
        Settle = Settle,
        Busy = Busy,
        Quiet = Quiet,
        On = function(cat) return catOn[cat] == true end,
        -- KNOB_DUR and ease: set by the categories (CatFields)
    }
end

local function Build()
    if M then return end
    IsSecret = EUI.IsSecret
    -- from: the alpha an arrival starts at, times the host's own; dur: seconds.
    KINDS = {
        panel   = { from = 0, dur = 0.18 },
        menu    = { from = 0, dur = 0.16 },
        window  = { from = 0, dur = 0.35 },
        tooltip = { from = 0, dur = 0.22 },
        element = { from = 0, dur = 0.20 },
        toast   = { from = 0, dur = 0.90 },
    }
    -- Departures are shorter than arrivals: a close the player asked for. A
    -- toast's is longer: it leaves by itself after its hold, nobody waits on it.
    DEPARTS = {
        menu    = { dur = 0.14 },
        window  = { dur = 0.22 },
        tooltip = { dur = 0.20 },
        toast   = { dur = 1.20 },
    }
    FLASHES = {
        gain    = { r = 1, g = 1,    b = 1,    peak = 0.35 },
        spend   = { r = 1, g = 1,    b = 1,    peak = 0.22 },
        success = { r = 1, g = 1,    b = 1,    peak = 0.30 },
        fail    = { r = 1, g = 0.32, b = 0.32, peak = 0.35 },
    }
    TOPS = { TOP = true, TOPLEFT = true, TOPRIGHT = true }
    rec = setmetatable({}, { __mode = "k" })
    depRec = setmetatable({}, { __mode = "k" })
    flashRec = setmetatable({}, { __mode = "k" })
    foldRec = setmetatable({}, { __mode = "k" })
    unrollRec = setmetatable({}, { __mode = "k" })
    tweenRec = setmetatable({}, { __mode = "k" })
    bwinRec = setmetatable({}, { __mode = "k" })
    CH_BWIN, CH_WIN, CH_WAVE = {}, {}, {}
    waveRec = setmetatable({}, { __mode = "k" })
    wavePool = {}
    tipRec = setmetatable({}, { __mode = "k" })
    tipHid = setmetatable({}, { __mode = "k" })
    shared = {}
    landList = {}
    tweenRun = {}
    CH_COUNT, CH_TURN, CH_SWEEP, CH_REVEAL = {}, {}, {}, {}
    eventFrame = CreateFrame("Frame")
    eventFrame:SetScript("OnEvent", OnEngineEvent)
    lateMeta = { __newindex = function(list, i, fn)
        rawset(list, i, fn)
        if on then Feed(fn, M) end
    end }
    local SBI = Enum and Enum.StatusBarInterpolation
    EASE = SBI and SBI.ExponentialEaseOut or nil
    M = NewM()
end

-------------------------------------------------------------------------------
--  The picks. The saved form is the fewest keys: relaxedAnimations (true or
--  unset) is the side most categories are on, a tie counting as on, and
--  relaxedAnimationsExcept ({ key = true }, unset when empty) the categories
--  on the other side. So a category a later build adds takes the side most
--  are on with nothing written, and nothing is saved for a player who never
--  turned one on.
-------------------------------------------------------------------------------
local function ReadSaved()
    catRead = true
    local db = EllesmereUIDB
    SPEED = SPEEDS[db and db.relaxedAnimationsSpeed] or 1
    local base = db ~= nil and db.relaxedAnimations == true
    local ex = db and db.relaxedAnimationsExcept
    if type(ex) ~= "table" then ex = nil end
    for i = 1, #CATEGORIES do
        local k = CATEGORIES[i].key
        catOn[k] = base ~= (ex ~= nil and ex[k] == true)
    end
end

local function EnsureRead()
    if not catRead then ReadSaved() end
end

local function WriteSaved()
    local db = EllesmereUIDB
    if not db then return end
    local n, nOn = #CATEGORIES, 0
    for i = 1, n do
        if catOn[CATEGORIES[i].key] then nOn = nOn + 1 end
    end
    local base = nOn > 0 and nOn * 2 >= n
    local ex
    for i = 1, n do
        local k = CATEGORIES[i].key
        if catOn[k] ~= base then
            ex = ex or {}
            ex[k] = true
        end
    end
    db.relaxedAnimations = base or nil
    db.relaxedAnimationsExcept = ex
end

-- The fields of M a category decides.
local function CatFields()
    M.ease = catOn.bars and EASE or nil
    M.KNOB_DUR = catOn.settings and KNOB_DUR * SPEED or nil
end

-- Puts the engine in line with catOn: on while any category is, off (every
-- animation landed, every setter fed nil) when none is. While on, a category
-- turned off lands every animation first (dropped: whatever it played lands at
-- its end), and every setter is fed again, the same M, so a file whose own
-- choice follows a category (a bar's easing) decides again.
local function Apply(turnedOff)
    local any = false
    for i = 1, #CATEGORIES do
        if catOn[CATEGORIES[i].key] then any = true; break end
    end
    if any then
        if not on then
            Build()
            HookTips()
            on = true
            eventFrame:RegisterEvent("LOADING_SCREEN_ENABLED")
            eventFrame:RegisterEvent("LOADING_SCREEN_DISABLED")
            eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
            eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
            setmetatable(setters, lateMeta)
        elseif turnedOff then
            SettleAll()
        end
        CatFields()
        for i = 1, #setters do Feed(setters[i], M) end
    elseif on then
        on = false
        SettleAll()
        eventFrame:UnregisterAllEvents()
        loading, quietUntil = false, 0
        setmetatable(setters, nil)
        for i = 1, #setters do Feed(setters[i], nil) end
    end
end

-- One category on or off. Live, no reload.
function Motion.SetCategory(key, want)
    EnsureRead()
    if catOn[key] == nil then return end
    want = want and true or false
    if catOn[key] == want then return end
    catOn[key] = want
    WriteSaved()
    Apply(not want)
end

-- Every category on or off (the dropdown's Check All / Uncheck All, the
-- Global Settings reset). Live, no reload.
function Motion.SetAll(want)
    EnsureRead()
    want = want and true or false
    local changed = false
    for i = 1, #CATEGORIES do
        local k = CATEGORIES[i].key
        if catOn[k] ~= want then
            catOn[k] = want
            changed = true
        end
    end
    WriteSaved()
    if changed then Apply(not want) end
end
Motion.SetEnabled = Motion.SetAll

-- With no key: whether the engine is on (any category). With a key: whether
-- that category is picked.
function Motion.IsOn(key)
    if key == nil then return on end
    EnsureRead()
    return catOn[key] == true
end

-- Animation Speed: "slower", "normal" or "faster". Live, no reload; Normal
-- saves nothing.
function Motion.Speed()
    EnsureRead()
    local db = EllesmereUIDB
    local k = db and db.relaxedAnimationsSpeed
    return SPEEDS[k] and k or "normal"
end
function Motion.SetSpeed(key)
    EnsureRead()
    if not SPEEDS[key] then key = nil end
    local db = EllesmereUIDB
    if db then db.relaxedAnimationsSpeed = key end
    SPEED = SPEEDS[key] or 1
    if on then CatFields() end
end

-- True while every category is picked.
function Motion.AllOn()
    EnsureRead()
    for i = 1, #CATEGORIES do
        if not catOn[CATEGORIES[i].key] then return false end
    end
    return true
end

-- The engine for the level-up toast (Quality of Life), whatever the picks:
-- its starts (Arrive and Depart of the "toast" kind, Draw, Count with lead)
-- play with every category off, at their own pace; every other start through
-- this M is refused while the engine is off, as through a setter's. Built at
-- the toast's first show, so nothing exists before one; it registers no
-- event (a loading screen is known only while a category is on).
function Motion.Toast()
    Build()
    return M
end

-- Once, from the parent's login: reads the picks, turns the engine on when
-- any is on, and keeps the login loading screen quiet. With none on it does
-- nothing.
function Motion.Boot()
    if booted then return end
    booted = true
    ReadSaved()
    Apply(false)
    if on then Quiet(WORLD_QUIET) end
end
