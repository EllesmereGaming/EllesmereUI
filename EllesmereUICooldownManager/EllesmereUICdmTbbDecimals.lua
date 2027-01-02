if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
--------------------------------------------------------------------------------
--  EllesmereUICdmTbbDecimals.lua
--  12.1-only engine-driven decimal duration text for Tracking Bars.
--
--  The main TBB tick mirrors Blizzard's duration FontString verbatim because
--  the remaining time is a secret value in combat -- Lua cannot format it.
--  This module renders tenths anyway through the engine: a bar with Decimals
--  on gets a TIMER TWIN, a one-slot aura container of its own whose
--  SetDurationText formatter is evaluated ENGINE-side against the (possibly
--  secret) remaining duration, so the text is identical in and out of combat.
--
--  ENGINE RULES: a FontString registered with SetDurationText must be a
--  DESCENDANT of the aura button ("must inherit all forbidden parent aspects
--  from owner"), and while auras are restricted the button's whole subtree
--  refuses every call from our code (GetText and IsShown included), so its
--  string can never be read or copied onto the bar. The engine FS therefore
--  IS the bar's visible timer: drawn where the bar's own timer sits, in its
--  font and color, from the bar's proxy (below: placed by number on UIParent,
--  never inside the bar's frame tree or anchor family, which an engine subtree
--  would lock in combat). A bar whose aura lands on another unit (the entry's
--  selfAura false) gets no timer twin: the slot reads the player's auras.
--
--  Contract with the tick (EUI_CDM_BuffBarTick.lua):
--    * bar._tbbEngineFS = the engine FS of a bound timer twin (set/cleared
--      ONLY here, set once its decimal binding took). While set and the tick
--      mirrors Blizzard's frame, MirrorEngineTimer holds bar._timerText at
--      alpha 0 and turns the twin on (ns.TBBTimerTwin_Set); every other branch
--      turns it off and puts the alpha back (ns.TBBEngineTimerOff).
--    * ns.TBBDecimals_Sync() runs at the end of every BuildTrackedBuffBars.
--
--  Cost model: nothing exists until a bar enables Decimals (no container, no
--  events, no tick work -- the tick's only overhead is one nil field read).
--  Enabled, the engine writes the text C-side and the tick drops its per-tick
--  passthrough for that bar. A twin is (re)built only when its bar's ids
--  change (signature check), never per tick. Container creation is
--  combat-illegal, so a mid-combat change releases first (the tick falls back
--  to the whole-second mirror, still accurate) and the build runs at regen.
--
--  ENGINE MODE (game-drawn bars). A bar whose aura NO Blizzard bar frame
--  draws (a custom buff ID, or a spell Blizzard's bar viewer does not hold)
--  would fall back to GetPlayerAuraBySpellID, which is RequiresNonSecretAura:
--  in M+/raid combat it answers nil for a flagged spell (no bar at all) or
--  secret numbers (a full bar with no timer). Such a bar gets a TWIN instead:
--  a one-slot aura container of its own whose slot button IS the bar's active
--  look, drawn by the engine end to end (fill via SetDurationBar, timer via
--  SetDurationText, stacks via SetApplicationCount), placed by number over
--  the bar on a UIParent proxy that takes the bar's scale (so the twin is cut
--  in the bar's own units, at the bar's drawn size). The button shows only
--  while the aura is up.
--  NOTHING is ever read back from the slot: while auras are restricted the
--  button refuses every call from our code (IsShown included), and frames
--  anchored to it have restricted geometry. So the twin's regions are our own
--  frames inside the button, built in its creation window, hung off one root
--  of an explicit size centered on the button (its only anchor to the
--  button), and styled from the bar's settings (restyled in place whenever
--  auras are not restricted, else at the lift). The bar itself shows only its
--  idle look under the twin (an empty bar, or nothing under Hide When
--  Inactive), so Lua never learns whether the aura is up: an engine bar keeps
--  its slot in a group and plays no gain or loss sound (a custom-ID bar gives
--  it up while auras are not restricted: see Classify). Contract (set and
--  cleared ONLY here): bar._tbbEngineMode; the tick calls ns.TBBTwin_Set(bar,
--  on) and keeps bar._tbbIdleHidden / _tbbIdleSet for the idle look.
--
--  STACK FILL (Stack Based Bar: the fill is the stack count over Max Stacks).
--  In restricted content Lua sees the count stale, secret or not at all, so the
--  game writes it: the twin's fill is registered with SetApplicationBar (the
--  button's own code sets the bar from the aura's applications on every apply,
--  update and clear). An engine bar's twin always fills this way. A bar Blizzard
--  draws gets a STACK TWIN only where a count can hide (an instance, or
--  /euidev: CountsMayHide), so the open world keeps the plain read and pays for
--  no container: the fill, spark and stack count over the bar (the bar keeps its
--  look, name, icon, timer and group slot; a Decimals timer rides along, since a
--  bar has one twin). Its Stack Threshold colors ride along too, a slot each in
--  the same container (PaintThreshold: a copy of the fill gated by the slot's
--  count text), up to TWIN_THRESHOLDS of them (a bar with more, or a client that
--  refuses the gate's formatter, keeps the plain read); the bar's own overlays
--  are fed 0 meanwhile. The gate (GateFormatter, BuildGate, PlaceGate), the
--  count-hide edge (ns.CdmHideWatch) and the id expansion are shared with the
--  Glow at Stacks twins (EUI_CDM_StackGlowTwin.lua). Blizzard's bar reads the
--  player, then the target: a stack twin whose entry can sit on another unit
--  (ns.EntryOnOtherUnit: Shatter's harmful linked Freezing) gets a second slot
--  set on the target, HARMFUL|PLAYER, on the same proxy (want.alt, "|a" in its
--  signature); a plain player-buff stack bar gets none, and no target watcher.
--  Contract: bar._tbbStackTwin (set and cleared ONLY here) while the fill is
--  bound; the tick then holds the bar's own fill empty, hides its spark and
--  stack text, and calls ns.TBBTwin_Set(bar, on); a stack bar the last sync
--  passed over asks for one more through ns.TBBStackTwin_Ask(bar).
--
--  TIME FILL (12.2 only). A time-based bar Blizzard draws mirrors Blizzard's
--  fill; on 12.2 its values carry no capability while auras are secret, and a
--  bar of ours refuses them. Where they can be secret (CountsMayHide),
--  such a bar gets a TIME TWIN, the stack twin's shape with a time fill: the
--  fill (SetDurationBar), the spark and the timer over the bar, which keeps
--  its look, name, icon, stack text, ticks, glow and group slot. Its slot
--  reads the unit the entry's aura lands on: the player (selfAura true), or
--  the TARGET for an aura on another unit (selfAura false: the player's own
--  debuff there, or own buff for a helpful-only spell; TargetFilter), as
--  Blizzard's bar does. Its Stack Threshold colors are the stack twin's, each
--  copy of the fill moving with the time. Contract: bar._tbbTimeTwin (set and cleared ONLY here)
--  while the fill is bound; the tick then holds the bar's own fill empty,
--  hides its spark, and calls ns.TBBTwin_Set(bar, on).
--
--  THRESHOLD COLORS alone (live 12.1 and WoW Forever: the game gives the time
--  fill away, but where a count can hide it can hide the count). There a
--  time-based bar Blizzard draws with a Stack Threshold gets a COLOR TWIN: a
--  time twin's threshold slots and nothing else, over the bar's own fill and
--  under its spark, beside a Decimals timer twin if the bar has one. It reads
--  the unit ns.CdmAuraUnit names; an entry it names none for keeps the plain
--  read, and so does a bar whose fill runs against another length
--  (ns.CDM_RecastBarFull). Contract: bar._tbbColorTwin = its record (set and
--  cleared ONLY here); the tick turns it on (ns.TBBColorTwin_Set) in the passes
--  in which the bar mirrors the aura's time and its count cannot be read.
--------------------------------------------------------------------------------

local _, ns = ...

local AK -- EllesmereUI.AuraKit, resolved at first sync

-- Per-bar decimal threshold (Duration Text cog slider, 1-120, default 5):
-- tenths render below it. Integer-keyed cache (one engine formatter per
-- distinct threshold; bounded by the slider range, so no eviction needed).
-- Floor 1, never 0: a 0 threshold would collide with the tenths breakpoint
-- at threshold = 0 in GetDecimalFormatter's table.
local function ClampThr(v)
    v = tonumber(v) or 5
    if v < 1 then v = 1 elseif v > 120 then v = 120 end
    return math.floor(v + 0.5)
end
ns.TBBDecimalThreshold = ClampThr

local formatterByThr = {}
local function GetDecimalFormatter(thr)
    thr = ClampThr(thr)
    local cached = formatterByThr[thr]
    if cached ~= nil then
        if cached then return cached end
        return nil -- false sentinel: this threshold's table was rejected
    end
    if not (C_StringUtil and C_StringUtil.CreateNumericRuleFormatter
        and Enum.NumericRuleFormatRounding) then
        formatterByThr[thr] = false
        return nil
    end
    local Nearest = Enum.NumericRuleFormatRounding.Nearest
    local Up      = Enum.NumericRuleFormatRounding.Up
    local f = C_StringUtil.CreateNumericRuleFormatter()
    -- Shape of the field-proven threshold-text formatter: tenths Nearest below the
    -- threshold, whole seconds Up to the minute, then m:ss/h/d with boundaries offset
    -- just above the unit edge so UP-rounded input never flashes "60". step/rounding
    -- live at the BREAKPOINT level; components carry only the divisor. Off-shape tables
    -- get silently rejected or default-rounded by the validator -- do not restyle.
    local points = {
        { threshold = 0, format = "%.1f", rounding = Nearest },
    }
    if thr <= 59 then
        points[#points + 1] = { threshold = thr, format = "%d", rounding = Up, step = 1 }
        points[#points + 1] = { threshold = 59.0001, format = "%d:%02d", rounding = Up, step = 1,
            components = { { div = 60 }, { mod = 60 } } }
    else
        -- Threshold past the minute boundary: tenths run right up to it,
        -- then hand off straight to m:ss (no whole-second band).
        points[#points + 1] = { threshold = thr + 0.0001, format = "%d:%02d", rounding = Up, step = 1,
            components = { { div = 60 }, { mod = 60 } } }
    end
    points[#points + 1] = { threshold = 3599.0001, format = "%dh", rounding = Up, step = 1,
        components = { { div = 3600 } } }
    points[#points + 1] = { threshold = 86399.0001, format = "%dd", rounding = Up, step = 1,
        components = { { div = 86400 } } }
    local ok = pcall(f.SetBreakpoints, f, points)
    if not ok then
        formatterByThr[thr] = false
        return nil
    end
    formatterByThr[thr] = f
    return f
end

local function WriteRemaining(fs, durObj, fmt)
    fs:SetText(durObj:FormatRemainingDuration(fmt))
end
-- What is left on a duration object, written by the game (hidden or not): tenths
-- below thr seconds, then as GetDecimalFormatter. False: this client cannot.
function ns.TBBWriteRemaining(fs, durObj, thr)
    local fmt = durObj.FormatRemainingDuration and GetDecimalFormatter(thr)
    if not fmt then return false end
    return (pcall(WriteRemaining, fs, durObj, fmt))
end

-- An engine bar without Decimals reads as the tick's FormatTime does
-- (EllesmereUICdmBuffBars.lua): tenths under 10 s, whole seconds rounded up,
-- then whole minutes and hours rounded down. Built once; false = rejected.
local plainFormatter
local function GetPlainFormatter()
    if plainFormatter ~= nil then return plainFormatter or nil end
    plainFormatter = false
    if not (C_StringUtil and C_StringUtil.CreateNumericRuleFormatter
        and Enum.NumericRuleFormatRounding) then
        return nil
    end
    local R = Enum.NumericRuleFormatRounding
    local f = C_StringUtil.CreateNumericRuleFormatter()
    local ok = pcall(f.SetBreakpoints, f, {
        { threshold = 0,    format = "%.1f", rounding = R.Nearest },
        { threshold = 10,   format = "%d",   rounding = R.Up,   step = 1 },
        { threshold = 60,   format = "%dm",  rounding = R.Down, step = 1, components = { { div = 60 } } },
        { threshold = 3600, format = "%dh",  rounding = R.Down, step = 1, components = { { div = 3600 } } },
    })
    if ok then plainFormatter = f end
    return plainFormatter or nil
end

-- A Stack Based Bar's count reads 1 at one stack, as the tick writes it: given
-- no formatter, the game leaves it blank there. Built once; false = rejected.
local stackFormatter
local function GetStackFormatter()
    if stackFormatter ~= nil then return stackFormatter or nil end
    stackFormatter = false
    local SU, R = C_StringUtil, Enum.NumericRuleFormatRounding
    if not (SU and SU.CreateNumericRuleFormatter and R) then return nil end
    local f = SU.CreateNumericRuleFormatter()
    if pcall(f.SetBreakpoints, f, {
        { threshold = 0, format = "1",  rounding = R.Down },
        { threshold = 2, format = "%d", rounding = R.Down, step = 1 },
    }) then stackFormatter = f end
    return stackFormatter or nil
end

-- Variant expansion for one stored spell id: the live aura can come up under
-- the talent override (or base) form of the id the config captured.
local function AddVariants(include, sid)
    if type(sid) ~= "number" or sid <= 0 then return end
    include[sid] = true
    if C_Spell then
        if C_Spell.GetOverrideSpell then
            local o = C_Spell.GetOverrideSpell(sid)
            if type(o) == "number" and o > 0 then include[o] = true end
        end
        if C_Spell.GetBaseSpell then
            local b = C_Spell.GetBaseSpell(sid)
            if type(b) == "number" and b > 0 then include[b] = true end
        end
    end
end

-- Secret-guarded AddVariants for ids read off live frames/cooldownInfo (an
-- active frame's ids can be SECRET; a secret table key would blow up the
-- filter). issecretvalue FIRST, arithmetic after.
local function AddCleanID(include, id)
    if issecretvalue and issecretvalue(id) then return end
    if type(id) ~= "number" or id <= 0 then return end
    AddVariants(include, id)
end
ns.CdmAddAuraID = AddCleanID

-- Reconcile a config's include set against Blizzard's cooldown info -- the SAME source
-- of truth the tick's frame matching trusts (MatchesSID). The aura that actually
-- appears often carries an id that exists ONLY in linkedSpellIDs (variant chains:
-- rituals, Eclipse-style pairs), never in the stored config ids, and without it the
-- slot filter can never match. Sync-time only (rebuilds), never per tick. Returns the
-- entry's selfAura (the API copy's; nil while unknown): false = an aura a slot reading
-- the player's helpful auras can never draw (on another unit, or WoW Forever's
-- debuff on the caster that Blizzard's bar finds through its linked lookup).
-- The last two returns: the entry's info and its cooldown ID.
local function AddCooldownInfoIDs(include, cfg)
    local frame = ns.FindTBBChild and ns.FindTBBChild(cfg)
    if not frame then return nil end
    if ns.CDM_LinkedAuraBarFull and ns.CDM_LinkedAuraBarFull(frame) then return false end
    -- The frame's canonical id resolves GetSpellID/GetAuraSpellID (the actual
    -- aura variant) with its own secret handling.
    if ns.GetCanonicalSpellIDForFrame then
        AddCleanID(include, ns.GetCanonicalSpellIDForFrame(frame))
    end
    local cdID = frame.cooldownID
    if issecretvalue and issecretvalue(cdID) then return nil end
    local gci = C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo
    local info = cdID and gci and gci(cdID)
    if not info then return nil end
    AddCleanID(include, info.spellID)
    AddCleanID(include, info.overrideSpellID)
    AddCleanID(include, info.overrideTooltipSpellID)
    if info.linkedSpellIDs then
        for k = 1, #info.linkedSpellIDs do
            AddCleanID(include, info.linkedSpellIDs[k])
        end
    end
    local selfAura = info.selfAura
    if issecretvalue and issecretvalue(selfAura) then return nil end
    -- Second return: the entry tracks an aura at all (a totem's or a
    -- guardian's timer does not; nil while that cannot be read).
    local hasAura = info.hasAura
    if issecretvalue and issecretvalue(hasAura) then hasAura = nil end
    -- Third return: the aura can sit on another unit (Shatter's Freezing on the
    -- target), the Bar Glows test (EllesmereUICdmBarGlows.lua, loaded first).
    local other = ns.EntryOnOtherUnit(info, C_Spell and C_Spell.IsSpellHarmful)
    return selfAura, hasAura, other, info, cdID
end

local pendingRegen      -- true while a combat-deferred rebuild is queued

local function SyncAfterCombat()
    if pendingRegen then
        pendingRegen = nil
        ns.TBBDecimals_Sync()
    end
end

-- Smooth fills on (Tracking Bars smoothing): the twin's fill interpolates.
local function TwinSmooth()
    local sm = ns.GetTBBSmoothSettings and ns.GetTBBSmoothSettings()
    return (not sm) or sm.buffs ~= false
end

-- Stack Based Bar, as the tick reads it: the fill is the stack count over Max Stacks.
local function StackFill(cfg)
    return (cfg.stackBasedBar and cfg.trackType ~= "cooldown"
        and cfg.stackThresholdMaxEnabled) and true or false
end

-- Player slots also see the auras the game keeps off the buff frames, as
-- Blizzard's item does (WoW Forever's Arcane Blast).
local PLAYER_HELP = { "HELPFUL", "INCLUDE_NAME_PLATE_ONLY" }

-- A time twin that reads the target (an entry whose aura lands on another
-- unit): the player's own debuff there, or the player's own buff when the
-- bar's spell is a helpful one only. Returns the slot filter and its mark in
-- the twin's signature.
local TARGET_HARM, TARGET_HELP = { "HARMFUL", "PLAYER" }, { "HELPFUL", "PLAYER" }
local function HelpfulOnly(sid)
    return sid and sid > 0 and C_Spell.IsSpellHelpful and C_Spell.IsSpellHelpful(sid)
        and not (C_Spell.IsSpellHarmful and C_Spell.IsSpellHarmful(sid))
end
local function TargetFilter(cfg)
    if HelpfulOnly(cfg.spellID) then return TARGET_HELP, "h" end
    return TARGET_HARM, "d"
end

-- Where a slot that reads one unit alone finds an entry's aura (a Glow at Stacks
-- twin, a Bar Glows At Stacks gate): the unit and the slot's filter.
--   the player: an aura of the player's own (selfAura true), a damage spell
--     among its linked ones or not;
--   the target: a debuff on another unit (selfAura false), or the one a passive
--     talent's entry tracks there (Shatter: its linked spells are all harmful).
-- nil: no aura (a totem's or a guardian's timer), one that cannot be told, WoW
-- Forever's debuff on the caster, or a buff that can be on others too (selfAura
-- false): the icon shows the player's own before the target's. Those glows keep
-- the plain read.
function ns.CdmAuraUnit(info, cdID)
    local selfAura = info.selfAura
    if issecretvalue(selfAura) then return nil end
    if ns.CDM_IsLinkedEntry and ns.CDM_IsLinkedEntry(cdID) then return nil end
    if selfAura == false then
        local hasAura = info.hasAura
        if issecretvalue(hasAura) or hasAura ~= true then return nil end
        -- An entry without a spell of its own (a trinket's buff) goes by its linked one.
        local sid = info.spellID or (info.linkedSpellIDs and info.linkedSpellIDs[1])
        if issecretvalue(sid) or HelpfulOnly(sid) then return nil end
        return "target", TARGET_HARM
    end
    if selfAura ~= true then return nil end
    local harmful = C_Spell.IsSpellHarmful
    if not (ns.EntryOnOtherUnit and ns.EntryOnOtherUnit(info, harmful)) then
        return "player", PLAYER_HELP
    end
    local linked = info.linkedSpellIDs
    for i = 1, #linked do
        local id = linked[i]
        if issecretvalue(id) or not harmful(id) then return "player", PLAYER_HELP end
    end
    if info.spellID and C_Spell.IsSpellPassive(info.spellID) then return "target", TARGET_HARM end
    return "player", PLAYER_HELP
end

local function StackMax(cfg)
    local m = tonumber(cfg.stackThresholdMax) or 10
    if m < 1 then m = 1 end
    return math.floor(m + 0.5)
end

-- A twin draws at most this many Stack Threshold colors (PaintThreshold: one
-- frame level each between the bar's background and its ticks). A stack bar with
-- more keeps the plain read; a time twin of one draws none.
local TWIN_THRESHOLDS = 2

-- The bar's Stack Threshold colors as SetupTBBThresholdOverlay reads them
-- (EUI_CDM_BuffBarFrames.lua): the multi list (ascending, at most five) or the
-- single threshold; nil while off. Sync and paint time only.
local function ThresholdList(cfg)
    if not cfg.stackThresholdEnabled then return nil end
    local list = cfg.stackThresholdMulti and cfg.stackThresholds
    local out = {}
    if list and #list > 0 then
        for i = 1, #list do
            local t = list[i]
            out[i] = { value = t.value or 5, r = t.r or 0.8, g = t.g or 0.1, b = t.b or 0.1, a = t.a or 1 }
        end
    else
        out[1] = { value = cfg.stackThreshold or 5, r = cfg.stackThresholdR or 0.8,
            g = cfg.stackThresholdG or 0.1, b = cfg.stackThresholdB or 0.1, a = cfg.stackThresholdA or 1 }
    end
    return out
end

-- The threshold colors a twin draws (nil: none): their values go to what its
-- slots are built from, and into its signature (colors restyle in place).
local function ThresholdSlots(want, thrs)
    if not thrs then return "" end
    local vals = {}
    for k = 1, #thrs do vals[k] = thrs[k].value end
    want.thrValues = vals
    return "|h" .. table.concat(vals, ",")
end

-- A count gate (a Stack Threshold color, InitThreshold; a Glow at Stacks twin,
-- EUI_CDM_StackGlowTwin.lua): a slot's count text, which the game writes from the
-- count through the gate's formatter: GATE_OPEN while the count is in the gate's
-- range [lo, hi), one narrow character outside it. A mask from GATE_PAD left of
-- the gated area to the text's right edge then covers the area only while the
-- text is the long one. At GATE_SIZE the narrow character is far narrower than
-- GATE_PAD and GATE_OPEN far wider than the widest bar (800) plus GATE_PAD.
local GATE_SIZE = 32
local GATE_PAD = 48
local GATE_OPEN = string.rep("W", 80)
local gateFormatters = {}   -- range -> formatter, false when the client refused it
-- hi nil: open from lo on. The memo key is a number (asked on every appearance
-- pass of a Glow at Stacks icon): lo alone, or negative for a bounded range.
local function GateFormatter(lo, hi)
    if lo < 0 then lo = 0 end
    if hi and hi <= lo then return nil end
    local key = hi and -(lo * 65536 + hi) or lo
    local f = gateFormatters[key]
    if f ~= nil then return f or nil end
    gateFormatters[key] = false
    local SU, R = C_StringUtil, Enum.NumericRuleFormatRounding
    if not (SU and SU.CreateNumericRuleFormatter and R) then return nil end
    f = SU.CreateNumericRuleFormatter()
    local points = {}
    if lo > 0 then points[1] = { threshold = 0, format = ".", rounding = R.Nearest } end
    points[#points + 1] = { threshold = lo, format = GATE_OPEN, rounding = R.Nearest }
    if hi then points[#points + 1] = { threshold = hi, format = ".", rounding = R.Nearest } end
    if pcall(f.SetBreakpoints, f, points) then gateFormatters[key] = f end
    return gateFormatters[key] or nil
end
ns.CdmGateFormatter = GateFormatter

-- The gate's anchors: the text's top-left corner sits GATE_PAD left of area
-- (widened by pad on every side), and the mask runs from the text's top-right
-- corner to the area's bottom-left, just left of the text. Two corners each: a
-- mask placed by one corner and the middle of an edge takes its texture's own
-- height (8) from that corner instead (it then gated an 8 pixel strip). The mask
-- reaches GATE_EDGE past the area's top and bottom: the text snaps to whole
-- pixels, so a mask ending at its top stopped up to a pixel short of the area's
-- (a thin line of the colors under a Stack Threshold color along the bar's top).
local GATE_EDGE = 8
local function PlaceGate(gate, mask, area, pad)
    gate:ClearAllPoints()
    gate:SetPoint("TOPLEFT", area, "TOPLEFT", -pad - GATE_PAD, pad)
    mask:ClearAllPoints()
    mask:SetPoint("TOPRIGHT", gate, "TOPRIGHT", 0, GATE_EDGE)
    mask:SetPoint("BOTTOMLEFT", area, "BOTTOMLEFT", -pad - GATE_PAD - 8, -pad - GATE_EDGE)
end
ns.CdmPlaceGate = PlaceGate

-- The gate's regions on owner, a frame of ours inside a slot button, built in
-- its creation window: the count text (never drawn) and the mask. The caller
-- registers the text with SetApplicationCount and the gate's formatter.
-- NEAREST: the 8 x 8 white stretched over the open mask (the long text, some
-- 2400 wide) would blend its edge texel with the black border across the outer
-- 1/16 of each side, about 150 units, which reaches past GATE_PAD into the area:
-- a Stack Threshold color faded toward the bar's left end over the fill below.
local function BuildGate(owner, area, pad)
    local mask = owner:CreateMaskTexture()
    mask:SetTexture("Interface\\Buttons\\WHITE8x8", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "NEAREST")
    local gate = owner:CreateFontString(nil, "OVERLAY")
    gate:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", GATE_SIZE, "")
    gate:SetWordWrap(false)
    gate:SetJustifyH("LEFT")
    gate:SetAlpha(0)
    PlaceGate(gate, mask, area, pad or 0)
    return gate, mask
end
ns.CdmBuildGate = BuildGate

-- The open text's width in its own units (a gate spanning the screen scales its
-- proxy by it): measured on a string of ours, never drawn, kept once read.
local gateReach, reachFS
function ns.CdmGateReach()
    if gateReach then return gateReach end
    if not reachFS then
        reachFS = UIParent:CreateFontString(nil, "OVERLAY")
        reachFS:SetAlpha(0)
        reachFS:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", GATE_SIZE, "")
        reachFS:SetWordWrap(false)
    end
    reachFS:SetText(GATE_OPEN)
    local w = reachFS:GetStringWidth()
    reachFS:SetText("")
    if type(w) == "number" and w > 200 then gateReach = w end
    -- Unread (no font yet): a floor the text always passes.
    return gateReach or #GATE_OPEN * GATE_SIZE * 0.6
end

-- Every threshold of the list has its gate (sync time only).
local function GatesReady(thrs)
    for k = 1, #thrs do
        if not GateFormatter(thrs[k].value) then return false end
    end
    return true
end

-- Where Lua can be denied an aura's count or time: an instance, or /euidev's
-- forced restrictions; on 12.2 anywhere. Only there do the twins that draw a
-- hidden count or time stand ready (the stack and time twins here, the Glow at
-- Stacks twins).
local function CountsMayHide()
    -- 12.2 CHANGE [aura secrecy in open-world combat]: on the 12.2 PTR aura
    -- times and counts turn secret in open-world combat too (PTR reports
    -- 2026-12-10: buff durations gone as soon as combat starts outside an
    -- instance), so the twins stand ready everywhere. A twin draws only what
    -- the plain path cannot, so out of combat nothing changes.
    if EllesmereUI.IS_122 == true then return true end
    if IsInInstance() then return true end
    return EllesmereUI.IsDevModeActive() and true or false
end
ns.CdmCountsMayHide = CountsMayHide

local stackInUse        -- the last collect saw a bar whose count a stack or color twin could draw
local hideState         -- CountsMayHide() as the last collect read it
local hideGen = 0       -- counts hideState's changes (ns.TBBStackTwin_Ask)

-- Whether "no Blizzard bar frame draws it" can be told yet: Blizzard's data is
-- loaded and its bar viewer holds its frames (one per tracked bar, active or
-- not), or it tracks no bar at all. Before that every bar would read as one no
-- frame draws. Kept for the frame (GetTime): the tick asks it once per bar, and
-- the category set it may read is a new table per call.
local readyAt, readyVal
local function ViewerReady()
    if not ns._cdmDataLoaded then return false end
    local now = GetTime()
    if readyAt == now then return readyVal end
    readyAt = now
    local viewer = _G.BuffBarCooldownViewer
    local pool = viewer and viewer.itemFramePool
    if pool and pool.GetNumActive and pool:GetNumActive() > 0 then
        readyVal = true
    else
        local cat = Enum.CooldownViewerCategory and Enum.CooldownViewerCategory.TrackedBar
        local get = C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCategorySet
        local set = cat and get and get(cat)
        readyVal = type(set) == "table" and #set == 0
    end
    return readyVal
end

-- What a bar with no Blizzard frame is, from Blizzard's catalogue (never secret,
-- changes only with spells): built once per spell change or rebuild, never per tick.
local catIndex           -- nil = not built, false = every category read empty
local classOf = setmetatable({}, { __mode = "k" })  -- cfg -> class (false = judge nothing)
local owedSync           -- a spell change wants the twins decided again
local tbbInUse           -- the last collect saw an enabled aura bar
local undecided          -- the last collect left an engine bar unjudged

local function ClearClasses()
    catIndex = nil
    wipe(classOf)
end

local function PushEntry(map, key, e)
    if key == nil or (issecretvalue and issecretvalue(key)) then return end
    if type(key) == "number" and key <= 0 then return end
    local l = map[key]
    if not l then l = {}; map[key] = l end
    l[#l + 1] = e
end

-- The whole catalogue, unlearned included (every category, whatever viewer shows
-- it), plus the cdIDs Blizzard arranges as Tracked Bars (nil while unbuilt).
local function CatIndex()
    if catIndex ~= nil then return catIndex end
    local cv, evc = C_CooldownViewer, Enum.CooldownViewerCategory
    local get = cv and cv.GetCooldownViewerCategorySet
    local gci = cv and cv.GetCooldownViewerCooldownInfo
    if not (get and gci and evc) then return false end
    local rankOf = EllesmereUI.IS_FOREVER and ns.CDMRankName
    local direct, linked, rank, any = {}, {}, {}, false
    for _, cat in pairs(evc) do
        local ok, set = pcall(get, cat, true)
        -- Reconcile's rule: an empty set is never evidence.
        if ok and type(set) == "table" and #set > 0 then
            any = true
            for k = 1, #set do
                local cd = set[k]
                local info = not (issecretvalue and issecretvalue(cd)) and gci(cd)
                if info then
                    local known = info.isKnown
                    -- Unreadable reads as learned: only a clear false may hide a bar.
                    if issecretvalue and issecretvalue(known) then known = true end
                    local e = { cdID = cd, known = known ~= false }
                    PushEntry(direct, info.spellID, e)
                    PushEntry(direct, info.overrideSpellID, e)
                    if rankOf then
                        local sid = info.spellID
                        if not (issecretvalue and issecretvalue(sid)) then PushEntry(rank, rankOf(sid), e) end
                    end
                    local ls = info.linkedSpellIDs
                    if type(ls) == "table" then
                        for j = 1, #ls do PushEntry(linked, ls[j], e) end
                    end
                end
            end
        end
    end
    if not any then return false end
    local arranged
    local bar = ns.EnumerateCDMSettingsCatalog and evc.TrackedBar
        and ns.EnumerateCDMSettingsCatalog({ [evc.TrackedBar] = true })
    -- An empty list is read too: no Tracked Bars arranged (the default on both
    -- clients). Only nil (Blizzard's data not built yet) means unread.
    if bar then
        arranged = {}
        for _, ce in ipairs(bar) do arranged[ce.cdID] = true end
    end
    local built = { direct = direct, linked = linked, rank = rankOf and rank or nil, arranged = arranged }
    -- Kept only once the arrangement is read; until then each pass reads again.
    if arranged then catIndex = built end
    return built
end

local function Collect(hits, map, key)
    local l = key ~= nil and map[key]
    if l then
        for k = 1, #l do hits[#hits + 1] = l[k] end
    end
end

-- unlearned = every hit unknown; wait = learned, arranged as a Tracked Bar; custom =
-- no hit or learned elsewhere; false = arrangement unread. Steps stop at a hit.
local function Classify(cfg, index, idx, claims)
    local saved = {}
    if cfg.spellIDs then
        for k = 1, #cfg.spellIDs do saved[#saved + 1] = cfg.spellIDs[k] end
    end
    saved[#saved + 1] = cfg.spellID
    local hits = {}
    for _, id in ipairs(saved) do Collect(hits, idx.direct, id) end
    if #hits == 0 then
        Collect(hits, idx.direct, cfg.baseSpellID)
        if C_Spell and C_Spell.GetBaseSpell then
            for _, id in ipairs(saved) do
                local b = C_Spell.GetBaseSpell(id)
                if type(b) == "number" and b ~= id then Collect(hits, idx.direct, b) end
            end
        end
    end
    if #hits == 0 and idx.rank then
        for _, id in ipairs(saved) do Collect(hits, idx.rank, ns.CDMRankName(id)) end
    end
    if #hits == 0 then
        -- Linked last, and never an id another bar's saved config claims.
        for _, id in ipairs(saved) do
            local owner = claims[id]
            if owner == nil or owner == index then Collect(hits, idx.linked, id) end
        end
    end
    if #hits == 0 then return "custom" end
    local known, arranged = false, false
    for _, e in ipairs(hits) do
        if e.known then
            known = true
            if idx.arranged and idx.arranged[e.cdID] then arranged = true end
        end
    end
    if not known then return "unlearned" end
    if arranged then return "wait" end
    if not idx.arranged then return false end
    return "custom"
end

-- The twins wanted: one per enabled, aura-driven bar in engine mode (the whole
-- bar, Decimals or not), a stack twin (partial: the header's STACK FILL) or
-- with Decimals on (the timer alone, timerOnly), each in a container of its
-- own, so two bars sharing an id never race for one aura.
-- Self-timed presets (lust/potions/Time Spiral) are excluded -- they already
-- render tenths from their own clean, never-secret countdown. nil when none.
--
-- Pass 0 finds the bars that want one: with none (the common case) that one walk
-- is the whole cost. Pass 1 collects every enabled aura bar's SAVED identity
-- (stored ids + override/base variants), twin or not, and claims those ids for
-- that bar. Pass 2 adds the cooldownInfo enrichment, but an id claimed by a
-- DIFFERENT bar's saved config never leaks in: spell families share one
-- cooldownInfo (ritual + art chains list each other in linkedSpellIDs), and a
-- borrowed id another bar tracks let the engine draw that bar's aura in this
-- slot (the wrong time).
local function CollectDesired()
    local tbb = ns.GetTrackedBuffBars and ns.GetTrackedBuffBars()
    local bars = tbb and tbb.bars
    if not bars then return nil end

    local work, claims, idx, mayHide
    local timeBar = false
    local ready = ViewerReady()
    tbbInUse, undecided, stackInUse = nil, nil, nil
    for i, cfg in ipairs(bars) do
        local f = ns.GetTBBFrame and ns.GetTBBFrame(i)
        local cls
        if cfg.enabled ~= false and not cfg.popularKey and cfg.trackType ~= "cooldown" then
            tbbInUse = true
            -- Engine mode: an aura bar no Blizzard bar frame draws; a frame that
            -- pairs later takes it back in the tick. Unlearned ones get no twin.
            local engine = ready and ((cfg.spellID and cfg.spellID > 0) or cfg.spellIDs)
                and not (ns.FindTBBChild and ns.FindTBBChild(cfg)) and true or false
            if engine then
                cls = classOf[cfg]
                if cls == nil then
                    if idx == nil then idx = CatIndex() end
                    if idx then
                        if not claims then
                            claims = {}
                            for j, c in ipairs(bars) do
                                if c.enabled ~= false and c.trackType ~= "cooldown" then
                                    local inc = {}
                                    AddVariants(inc, c.spellID)
                                    AddVariants(inc, c.baseSpellID)
                                    for k = 1, #(c.spellIDs or {}) do AddVariants(inc, c.spellIDs[k]) end
                                    for id in pairs(inc) do
                                        if claims[id] == nil then claims[id] = j end
                                    end
                                end
                            end
                        end
                        cls = Classify(cfg, i, idx, claims)
                        if cls then classOf[cfg] = cls end
                    end
                    if not cls then undecided = true end
                end
                if cls == "unlearned" then engine = false end
            end
            -- A stack twin: a Stack Based Bar Blizzard draws, where a count can hide.
            -- The answer is read for every such bar, paired or not yet, so the
            -- watcher and the tick's ask (a frame that pairs later) see it.
            local partial = false
            local thrs = ThresholdList(cfg)
            local thrsFit = not thrs or (#thrs <= TWIN_THRESHOLDS and GatesReady(thrs))
            if StackFill(cfg) and thrsFit then
                stackInUse = true
                if mayHide == nil then mayHide = CountsMayHide() end
                partial = mayHide and not engine and ready
                    and ns.FindTBBChild and ns.FindTBBChild(cfg) and true or false
            end
            -- 12.2 UNTAGGED [Blizzard buff bar GetValue]: a time-based bar
            -- Blizzard draws cannot mirror Blizzard's fill while auras are
            -- secret. Where they can be, it gets a time twin (header: TIME
            -- FILL); the answer is read for every such bar, as a stack bar's is.
            -- A totem's time has no aura for a twin: any such bar turns the
            -- totem slots' listening on (below).
            local timeFill = false
            if EllesmereUI.IS_122 == true and not StackFill(cfg) then
                timeBar = true
                stackInUse = true
                if mayHide == nil then mayHide = CountsMayHide() end
                timeFill = mayHide and not engine and ready
                    and ns.FindTBBChild and ns.FindTBBChild(cfg) and true or false
            elseif thrs and thrsFit and not StackFill(cfg) then
                -- A color twin (header: THRESHOLD COLORS), an entry of its own beside
                -- a Decimals one; the answer is read for every such bar, as above.
                stackInUse = true
                if mayHide == nil then mayHide = CountsMayHide() end
                local child = mayHide and not engine and ready
                    and ns.FindTBBChild and ns.FindTBBChild(cfg)
                local recast = ns.CDM_RecastBarFull
                if child and not (recast and recast(child)) then
                    work = work or {}
                    work[#work + 1] = { index = i, cfg = cfg, colors = true, thrs = thrs }
                end
            end
            if engine or cfg.timerDecimals or partial or timeFill then
                work = work or {}
                work[#work + 1] = { index = i, cfg = cfg, engine = engine, partial = partial,
                    timeFill = timeFill, thrs = thrsFit and thrs or nil }
            end
        end
        if f then
            f._tbbUnlearned = cls == "unlearned" or nil
            if cls ~= "custom" then f._tbbSlotUp, f._tbbSlotGen = nil, nil end
            f._tbbCustom = cls == "custom" or nil
        end
    end
    if mayHide ~= nil and mayHide ~= hideState then
        hideState = mayHide
        hideGen = hideGen + 1
    end
    -- 12.2 UNTAGGED [Blizzard buff bar GetValue]: which slot a totem's bar
    -- draws (TotemBarFill, EUI_CDM_BuffBarTick.lua).
    if EllesmereUI.IS_122 == true then ns.TotemSlotsWatch(timeBar) end
    if not work then return nil end

    local claimed, own = {}, {}
    for i, cfg in ipairs(bars) do
        if cfg.enabled ~= false and cfg.trackType ~= "cooldown" then
            local include = {}
            AddVariants(include, cfg.spellID)
            AddVariants(include, cfg.baseSpellID)
            if cfg.spellIDs then
                for k = 1, #cfg.spellIDs do AddVariants(include, cfg.spellIDs[k]) end
            end
            own[i] = include
            for id in pairs(include) do
                if claimed[id] == nil then claimed[id] = i end
            end
        end
    end

    local list
    local extra = {}
    for n = 1, #work do
        local w = work[n]
        local include = own[w.index]
        if next(include) then
            wipe(extra)
            local selfAura, hasAura, otherUnit, info, cdID = AddCooldownInfoIDs(extra, w.cfg)
            -- A timer twin reads the player's auras: an entry whose aura lands on
            -- another unit keeps the tick's whole-second passthrough.
            -- A time twin only for an entry whose unit is known: the player's
            -- own aura, or (selfAura false) the player's aura on the target. An
            -- entry with no aura (a totem's or a guardian's timer) gets none: a
            -- slot has nothing to show for it, and the bar's fill would stand empty.
            local onTarget = w.timeFill and selfAura == false and hasAura == true
            local timeFill = w.timeFill and (selfAura == true or onTarget)
            local part = w.partial or timeFill
            local wanted, unit, filter
            if w.colors then
                if info then unit, filter = ns.CdmAuraUnit(info, cdID) end
                wanted = unit
            else
                wanted = (w.engine or selfAura ~= false or onTarget)
                    and (w.engine or part or w.cfg.timerDecimals)
            end
            if wanted then
                for id in pairs(extra) do
                    local owner = claimed[id]
                    if owner == nil or owner == w.index then
                        include[id] = true
                    end
                end
                local ids = {}
                for id in pairs(include) do ids[#ids + 1] = id end
                table.sort(ids)
                local stack = (w.engine or part) and StackFill(w.cfg)
                -- key: the bar's index, negative for its color twin (SyncTwins).
                local want = { index = w.index, key = w.colors and -w.index or w.index,
                    include = include, ids = ids,
                    thr = ClampThr(w.cfg.timerDecimalThreshold),
                    decimals = w.cfg.timerDecimals and true or false,
                    timerOnly = not (w.engine or part or w.colors),
                    partial = part or nil,
                    colors = w.colors,
                    timeFill = timeFill or w.colors or nil,
                    unit = unit or (onTarget and "target") or nil, filter = filter,
                    stack = stack or nil,
                    maxApps = stack and StackMax(w.cfg) or nil }
                -- A twin is built again only when what its slot is built with
                -- changes: the ids, its kind, smoothing (the fill's
                -- interpolation), a stack fill's Max Stacks and (a stack twin)
                -- Decimals, which decides whether it binds a timer. Its look
                -- restyles in place, and the timer's formatter (Decimals and its
                -- threshold) is registered again in place (SyncTwins).
                local kind
                if w.colors then
                    kind = "|c" .. (TwinSmooth() and "s" or "") .. unit .. ThresholdSlots(want, w.thrs)
                elseif w.engine then
                    kind = (TwinSmooth() and "|s" or "|") .. (stack and ("k" .. want.maxApps) or "")
                elseif timeFill then
                    kind = "|q" .. (TwinSmooth() and "s" or "") .. (want.decimals and "d" or "")
                    if onTarget then
                        local mark
                        want.filter, mark = TargetFilter(w.cfg)
                        kind = kind .. "|T" .. mark
                    end
                    kind = kind .. ThresholdSlots(want, w.thrs)
                elseif w.partial then
                    kind = "|p" .. want.maxApps .. (TwinSmooth() and "s" or "")
                        .. (want.decimals and "d" or "")
                    -- Target slots only for an entry whose aura can be on another unit.
                    if otherUnit then
                        want.alt = true
                        kind = kind .. "|a"
                    end
                    kind = kind .. ThresholdSlots(want, w.thrs)
                else
                    kind = "|t"
                end
                want.tsig = table.concat(ids, ",") .. kind
                list = list or {}
                list[#list + 1] = want
            end
        end
    end
    return list
end

-------------------------------------------------------------------------------
--  Game-drawn bars (engine mode). The twin is the bar's active look inside a
--  one-slot container of its own (see the header). Nothing here ever reads the
--  slot button or anything inside it; the only call on the button outside its
--  creation window is the timer formatter's re-registration (SetDurationTextSafe,
--  refused while auras are restricted and retried by a later sync).
-------------------------------------------------------------------------------
local IsSecret = EllesmereUI.IsSecret
local twins = {}         -- bar index (negative: its color twin) -> twin record
local proxies = {}       -- the same key -> its proxy (built once, reused by each twin)
local twinOf = setmetatable({}, { __mode = "k" })      -- bar -> its twin record
local twinHooked = setmetatable({}, { __mode = "k" })  -- bars whose moves we follow
local twinWant = {}      -- scratch: the same key -> wanted entry
local twinDue = {}       -- records to place on the next frame
local twinWaitLift       -- true while a twin's restyle waits for the restriction to lift
local TWIN_STYLE = "tbbTwin"
-- The fill color of Blizzard's own tracked bar (CooldownViewer.xml: BarTexture).
local BLIZZ_BAR_R, BLIZZ_BAR_G, BLIZZ_BAR_B = 1.0, 0.5, 0.25
local SPARK_TEX = "Interface\\AddOns\\EllesmereUI\\media\\cast_spark.tga"

local function Ident(v) return v end

-- A twin's setup, or a restyle while auras are not restricted, that fails is a
-- bug that would leave its bar empty: the first one of the session goes to the
-- error handler a frame later, outside the engine's frame batch (an error inside
-- it ends the batch and the slot).
local twinErrShown
local function ReportTwinError(err)
    if twinErrShown then return end
    twinErrShown = true
    C_Timer.After(0, function() geterrorhandler()(err) end)
end
ns.CdmReportTwinError = ReportTwinError

-- A bar text's spot, as ApplyTrackedBuffBarSettings places it (relative to the
-- fill). outside: a vertical bar's left and right sit outside the bar (the
-- timer's rule).
local function PlaceBarText(fs, pos, sb, x, y, isVert, outside)
    fs:ClearAllPoints()
    if pos == "center" then
        fs:SetPoint("CENTER", sb, "CENTER", x, y)
        fs:SetJustifyH("CENTER")
    elseif pos == "top" then
        fs:SetPoint("BOTTOM", sb, "TOP", x, 5 + y)
        fs:SetJustifyH("CENTER")
    elseif pos == "bottom" then
        fs:SetPoint("TOP", sb, "BOTTOM", x, -5 + y)
        fs:SetJustifyH("CENTER")
    elseif pos == "left" then
        if isVert and outside then
            fs:SetPoint("RIGHT", sb, "LEFT", -5 + x, y)
            fs:SetJustifyH("RIGHT")
        else
            fs:SetPoint("LEFT", sb, "LEFT", 5 + x, y)
            fs:SetJustifyH("LEFT")
        end
    elseif isVert and outside then
        fs:SetPoint("LEFT", sb, "RIGHT", 5 + x, y)
        fs:SetJustifyH("LEFT")
    else
        fs:SetPoint("RIGHT", sb, "RIGHT", -5 + x, y)
        fs:SetJustifyH("RIGHT")
    end
end

local function PlainTexture(tex)
    local f = tex and tex:GetTexture()
    if IsSecret(f) then return nil end
    return f
end

local function PlainText(fs)
    local t = fs and fs:GetText()
    if IsSecret(t) then return nil end
    return t
end

-- The bar as drawn, in its own units (the proxy takes the bar's scale:
-- TwinPlace), so a size set on the frame alone counts too; the saved size
-- stands in while the bar has none. Also the icon square and the fill area
-- (the footprint less the icon: the bar's status bar, which its texts hang from).
local function TwinFootprint(cfg, bar)
    local PPt = EllesmereUI.PP
    local snap = (PPt and PPt.Snap) or Ident
    local w, h = bar:GetSize()
    if not (type(w) == "number" and type(h) == "number" and not IsSecret(w)
       and not IsSecret(h) and w > 0 and h > 0) then
        w, h = snap(cfg.width or 270), snap(cfg.height or 24)
    end
    local isVert = cfg.verticalOrientation and true or false
    local iconMode = cfg.iconDisplay or "none"
    local hasIcon = iconMode ~= "none"
    local iSize = isVert and w or h
    if hasIcon then
        local long = isVert and h or w
        if iSize > long - 1 then iSize = math.max(1, long - 1) end
    end
    local fw, fh, ox, oy = w, h, 0, 0
    if hasIcon then
        if isVert then
            fh = h - iSize
            if iconMode == "left" then oy = -iSize end
        else
            fw = w - iSize
            if iconMode == "left" then ox = iSize end
        end
    end
    return w, h, isVert, iconMode, hasIcon, iSize, fw, fh, ox, oy
end

-- One Stack Threshold color on a stack or time twin (InitThreshold): a copy of
-- the twin's fill in the threshold's color. Its slot's bar is registered as the
-- fill is (0..Max Stacks, or the time) with the same easing, so it never hides while the aura is
-- up and its edge is the fill's (and the spark's) at every frame; a bar the game
-- hides draws its previous state on the frame it shows again (field 2026-12-03),
-- so no bar here is ever hidden by its value. The slot's count text is the gate
-- (GateFormatter, the mask set up by InitThreshold): the color shows from the
-- value on, the whole fill recolored, as on the bar itself. Each threshold has a
-- level of its own, ascending over the twin's fill (+3, +4: two unrelated frames
-- at one level have no set order, and the bar's ticks are at +5), so the highest
-- reached draws on top; hence at most TWIN_THRESHOLDS of them. A color twin's
-- colors end at +3, the level of the bar's own: its spark is at +4. Writes only,
-- on our own frames.
local function PaintThreshold(rec, th, i, cfg, bar)
    local I = ns._buffBarInternals
    local w, h, isVert, _, _, _, fw, fh, ox, oy = TwinFootprint(cfg, bar)
    local base = bar:GetFrameLevel()
    local stock = ns.CdmBlizzBars() and not ns.CdmClassicBars()
    local root, tb = th.root, th.tb
    root:SetSize(w, h)
    root:SetFrameLevel(base + 2)
    tb:ClearAllPoints()
    tb:SetPoint("TOPLEFT", root, "TOPLEFT", ox, oy)
    tb:SetSize(fw, fh)
    tb:SetFrameLevel(base + (rec.colors and 3 - rec.nThr or 2) + i)
    tb:SetOrientation(isVert and "VERTICAL" or "HORIZONTAL")
    tb:SetReverseFill(cfg.reverseFill and true or false)
    local texPath = stock and "Interface\\Buttons\\WHITE8x8"
        or EllesmereUI.ResolveTexturePath(I.TBB_TEXTURES, cfg.texture or "none", "Interface\\Buttons\\WHITE8x8")
    if th.texPath ~= texPath or th.stock ~= stock or not th.fill then
        th.texPath, th.stock = texPath, stock
        tb:SetStatusBarTexture(texPath)
        local fill = tb:GetStatusBarTexture()
        if stock then fill:SetAtlas("UI-HUD-CoolDownManager-Bar") end
        if fill ~= th.fill then
            fill:AddMaskTexture(th.mask)
            th.fill = fill
        end
    end
    local list = ThresholdList(cfg)
    local c = list and list[i]
    if c then th.fill:SetVertexColor(c.r, c.g, c.b, c.a) end
end

-- A color twin's paint. With two colors the lower sits at +2, the level of the
-- bar's gradient, which goes down to the level of the fill it hangs from: a
-- child draws over its parent there.
local function PaintColors(rec, cfg, bar)
    local base = bar:GetFrameLevel()
    rec.proxy:SetFrameLevel(base)
    rec.container:SetFrameLevel(base + 1)
    if rec.nThr > 1 and bar._gradClip then bar._gradClip:SetFrameLevel(base + 1) end
    for i = 1, rec.nThr do
        local th = rec.thrs[i]
        if th then PaintThreshold(rec, th, i, cfg, bar) end
    end
end

-- Style the twin from the bar's settings: the geometry, fill, background,
-- spark, icon, border and texts of ApplyTrackedBuffBarSettings, each region
-- hung off the root (never off the button). full (Hide When Inactive): the twin
-- is the whole bar; else the bar shows its idle look under it and the twin
-- draws only the fill, spark, timer and stacks. A stack twin is never full,
-- and draws a timer only under Decimals. Writes only, on our own frames.
-- Not drawn: Classic WoW UI's frame art, corner radius, threshold colors,
-- the pandemic glow; tick marks only on the whole bar (else the idle bar's).
local function PaintTwin(rec, cfg, bar)
    local I = ns._buffBarInternals
    local w, h, isVert, iconMode, hasIcon, iSize, fw, fh, ox, oy = TwinFootprint(cfg, bar)
    local full = not rec.partial and cfg.hideWhenInactive ~= false
    local blizzBar = ns.CdmBlizzBars()
    local classicBar = ns.CdmClassicBars()
    local stock = blizzBar and not classicBar

    -- Levels on the bar's own ladder (EUI_CDM_BuffBarFrames.lua: fill and
    -- background +1, ticks +5, border +6, text +9): the twin's fill over the
    -- idle bar's empty fill and under its ticks and border, the twin's text over
    -- the idle bar's. A stack twin keeps +3 and +4 for its threshold colors:
    -- its fill sits at +2 with the gradient clip, a child, at the same level (a
    -- child draws over its parent at one level; two unrelated frames at one
    -- level have no set order).
    local base = bar:GetFrameLevel()
    local fillLvl = base + (rec.partial and 2 or 3)
    rec.proxy:SetFrameLevel(base)
    if rec.container then rec.container:SetFrameLevel(base + 1) end
    local root, sb = rec.root, rec.sb
    root:SetSize(w, h)
    root:SetFrameLevel(base + 2)

    -- The fill area (TwinFootprint).
    sb:ClearAllPoints()
    sb:SetPoint("TOPLEFT", root, "TOPLEFT", ox, oy)
    sb:SetSize(fw, fh)
    sb:SetFrameLevel(fillLvl)
    sb:SetOrientation(isVert and "VERTICAL" or "HORIZONTAL")
    sb:SetReverseFill(cfg.reverseFill and true or false)
    local texPath = stock and "Interface\\Buttons\\WHITE8x8"
        or EllesmereUI.ResolveTexturePath(I.TBB_TEXTURES, cfg.texture or "none", "Interface\\Buttons\\WHITE8x8")
    if rec.texPath ~= texPath or rec.stock ~= stock or not rec.fillTex then
        rec.texPath, rec.stock = texPath, stock
        sb:SetStatusBarTexture(texPath)
        rec.fillTex = sb:GetStatusBarTexture()
        if stock then rec.fillTex:SetAtlas("UI-HUD-CoolDownManager-Bar") end
    end
    local fillTex = rec.fillTex
    local fR, fG, fB, fA = cfg.fillR or I._classR, cfg.fillG or I._classG, cfg.fillB or I._classB, cfg.fillA or 1
    -- A time twin under the automatic fill color: Blizzard's bar color.
    if rec.timeFill and (cfg.fillColorMode or "auto") == "auto" then
        fR, fG, fB, fA = BLIZZ_BAR_R, BLIZZ_BAR_G, BLIZZ_BAR_B, 1
    end
    local grad = cfg.gradientEnabled and not blizzBar
    local clip = rec.gradClip
    if grad then
        fillTex:SetVertexColor(1, 1, 1, 0)
        clip:ClearAllPoints()
        clip:SetAllPoints(fillTex)
        clip:SetFrameLevel(rec.partial and fillLvl or (base + 4))
        local gt = rec.gradTex
        gt:SetTexture(texPath)
        EllesmereUI.Gradient.Repaint(gt, cfg.gradientDir or "HORIZONTAL", fR, fG, fB, fA,
            cfg.gradientR or 0.20, cfg.gradientG or 0.20, cfg.gradientB or 0.80, cfg.gradientA or 1)
        clip:Show()
    else
        clip:Hide()
        fillTex:SetVertexColor(fR, fG, fB, fA)
    end

    -- Background (the whole bar only): the bar's own painter, so its Gradient
    -- and Textured Background draw here too (EUI_CDM_BuffBarFrames.lua).
    local bg, bbg = rec.bg, rec.blizzBg
    if full and not stock then
        bg:ClearAllPoints()
        bg:SetAllPoints(sb)
        ns.PaintTBBBackground(bg, cfg, blizzBar)
        bg:Show()
    else
        bg:Hide()
    end
    if full and stock then
        bbg:SetAtlas("UI-HUD-CoolDownManager-Bar-BG")
        bbg:ClearAllPoints()
        bbg:SetPoint("TOPLEFT", sb, "TOPLEFT", -2, 2)
        bbg:SetPoint("BOTTOMRIGHT", sb, "BOTTOMRIGHT", 6, -7)
        bbg:Show()
    else
        bbg:Hide()
    end

    -- Spark on the fill's moving edge (AnchorTBBSparkState's sizes and offsets).
    local spark, sh = rec.spark, rec.sparkHost
    if cfg.showSpark then
        sh:SetFrameLevel(base + 5)
        sh:SetClipsChildren(not classicBar)
        if stock then
            spark:SetAtlas("UI-HUD-CoolDownManager-Bar-Pip")
            spark:SetBlendMode("BLEND")
        else
            spark:SetTexture(classicBar and ns.CDM_CLASSIC_BAR_SPARK or SPARK_TEX)
            spark:SetBlendMode("ADD")
        end
        local classicSz = classicBar and ((isVert and fw or fh) * (32 / 13))
        if isVert then
            if classicSz then spark:SetSize(classicSz, classicSz) else spark:SetSize(fw, 8) end
            if not stock then spark:SetTexCoord(0, 1, 1, 1, 0, 0, 1, 0) end
        else
            if classicSz then spark:SetSize(classicSz, classicSz) else spark:SetSize(8, fh) end
            if not stock then spark:SetTexCoord(0, 0, 0, 1, 1, 0, 1, 1) end
        end
        local anchor = grad and clip or fillTex
        local rev = cfg.reverseFill and true or false
        spark:ClearAllPoints()
        if isVert then
            spark:SetPoint("CENTER", anchor, rev and "BOTTOM" or "TOP", 0, 0)
        else
            spark:SetPoint("CENTER", anchor, rev and "LEFT" or "RIGHT", rev and 1 or -1, 0)
        end
        spark:Show()
    else
        spark:Hide()
    end

    -- Tick marks (the whole bar only): the bar's own, at its tick level, sized
    -- by number (the twin's geometry is restricted in combat).
    local ticks = rec.ticks
    if full then
        rec.tickHost:SetFrameLevel(base + 6)
        ns.ApplyTBBTickMarks(sb, cfg, ticks, isVert, rec.tickHost, fw, fh)
    else
        for i = 1, #ticks do ticks[i]:Hide() end
    end

    -- Icon (the whole bar only): the art the bar's own icon shows.
    local icon = rec.icon
    rec.iconFile = PlainTexture(bar._icon and bar._icon._tex)
    if full and hasIcon then
        icon:SetSize(iSize, iSize)
        icon:ClearAllPoints()
        local pt = isVert and (iconMode == "left" and "TOPLEFT" or "BOTTOMLEFT")
            or (iconMode == "left" and "TOPLEFT" or "TOPRIGHT")
        icon:SetPoint(pt, root, pt, 0, 0)
        icon:SetFrameLevel(base + 5)
        if rec.iconFile then rec.iconTex:SetTexture(rec.iconFile) end
        icon:Show()
    else
        icon:Hide()
    end

    -- Border (the whole bar only): the secret-safe style on a host of an
    -- explicit size, as AuraKit borders its own buttons.
    local bh = rec.borderHost
    local bSz = (full and not blizzBar) and (cfg.borderSize or 0) or 0
    bh:ClearAllPoints()
    bh:SetPoint("CENTER", root, "CENTER", 0, 0)
    bh:SetSize(w, h)
    bh:SetFrameLevel(cfg.borderBehind and (base + 1) or (base + 7))
    if bSz > 0 then
        local textureKey = cfg.borderTexture or "solid"
        -- The bar's border color mode (ns.TBBBorderRGB); the eight-slice set
        -- draws no Gradient, so a twin keeps the Gradient's start color.
        local bR, bG, bB = ns.TBBBorderRGB(cfg)
        EllesmereUI.ApplySecretSafeBorderStyle(bh, rec, bSz,
            bR, bG, bB, 1,
            textureKey, cfg.borderTextureOffset, cfg.borderTextureOffsetY,
            cfg.borderTextureShiftX, cfg.borderTextureShiftY,
            "resourcebars", bSz, nil, EllesmereUI.BorderPx(cfg.borderSizePx, bSz, textureKey))
        rec.borderMade = true
        bh:Show()
    else
        if rec.borderMade then
            EllesmereUI.ApplySecretSafeBorderStyle(bh, rec, 0, 0, 0, 0, 0, "solid")
            rec.borderMade = nil
        end
        bh:Hide()
    end

    -- Show Icon Divider (the whole bar only): the bar's own line, under the texts.
    local divider = rec.divider
    if cfg.showIconDivider and hasIcon and bSz > 0 then
        if not divider then
            divider = rec.textHost:CreateTexture(nil, "BACKGROUND")
            divider._icon, divider._twinBar = icon, bar
            rec.divider = divider
        end
        divider._cfg = cfg
        ns.LayoutTBBIconDivider(divider)
    elseif divider then
        divider:Hide()
    end

    -- Texts.
    local th = rec.textHost
    th:ClearAllPoints()
    th:SetPoint("CENTER", root, "CENTER", 0, 0)
    th:SetSize(w, h)
    th:SetFrameLevel(base + 10)
    local nfs = rec.nameFS
    rec.nameText = PlainText(bar._nameText)
    local namePos = cfg.namePosition or ((cfg.showName ~= false) and "left" or "none")
    if full and namePos ~= "none" and not isVert then
        I.SetFont(nfs, cfg.nameSize or 11)
        I.SetTBBTextColor(nfs, cfg, "name")
        PlaceBarText(nfs, namePos, sb, cfg.nameX or 0, cfg.nameY or 0, false, false)
        if cfg.nameWrap then
            nfs:SetWordWrap(true)
            nfs:SetMaxLines(2)
            nfs:SetWidth(fw - 12 - (cfg.showTimer and 50 or 0))
        else
            nfs:SetWordWrap(false)
            nfs:SetMaxLines(1)
            nfs:SetWidth(fw * 0.85)
        end
        nfs:SetText(rec.nameText or "")
        nfs:Show()
    else
        nfs:Hide()
    end
    local tfs = rec.timerFS
    local timerPos = cfg.timerPosition or (cfg.showTimer and "right" or "none")
    if cfg.showTimer and timerPos ~= "none" and (rec.decimals or rec.timeFill or not rec.partial) then
        I.SetFont(tfs, cfg.timerSize or 11)
        I.SetTBBTextColor(tfs, cfg, "timer")
        PlaceBarText(tfs, timerPos, sb, cfg.timerX or 0, cfg.timerY or 0, isVert, true)
        tfs:Show()
    else
        tfs:Hide()
    end
    local sfs = rec.stacksFS
    local sPos = cfg.stacksPosition or "center"
    if sPos ~= "none" and not rec.timeFill then
        I.SetFont(sfs, cfg.stacksSize or 11)
        I.SetTBBTextColor(sfs, cfg, "stacks")
        PlaceBarText(sfs, sPos, sb, cfg.stacksX or 0, cfg.stacksY or 0, isVert, false)
        sfs:Show()
    else
        sfs:Hide()
    end

    -- The Stack Threshold colors (their own slots: InitThreshold).
    local thrs = rec.thrs
    if thrs then
        for i = 1, rec.nThr do
            local th = thrs[i]
            if th then PaintThreshold(rec, th, i, cfg, bar) end
        end
    end
end

-- The twin timer's registration options: the decimal formatter under Decimals
-- (tenths below its threshold), else the plain one; with neither (a client that
-- rejects them) the engine's own text.
local function TwinTimerOpts(decimals, thr)
    local fmt = decimals and GetDecimalFormatter(thr) or GetPlainFormatter()
    if not fmt then return {} end
    return AK.BuildDurationTextOpts(fmt, nil, decimals and 0.05 or 0.1)
end

-- The creation window: every region of the twin, the first paint, and the
-- engine bindings (the only moment the button takes our calls whatever the
-- aura restriction says). Armored by its caller.
local function InitTwin(rec, button, cfg, bar)
    local root = CreateFrame("Frame", nil, button)
    root:SetPoint("CENTER", button, "CENTER", 0, 0)
    root:SetSize(1, 1)
    rec.root = root
    rec.bg = root:CreateTexture(nil, "BACKGROUND")
    rec.blizzBg = root:CreateTexture(nil, "BACKGROUND")
    local sb = CreateFrame("StatusBar", nil, root)
    sb:SetMinMaxValues(0, 1)
    rec.sb = sb
    local clip = CreateFrame("Frame", nil, sb)
    clip:SetClipsChildren(true)
    clip:Hide()
    local gt = clip:CreateTexture(nil, "ARTWORK", nil, 1)
    gt:SetPoint("TOPLEFT", sb, "TOPLEFT", 0, 0)
    gt:SetPoint("BOTTOMRIGHT", sb, "BOTTOMRIGHT", 0, 0)
    rec.gradClip, rec.gradTex = clip, gt
    local sh = CreateFrame("Frame", nil, sb)
    sh:SetAllPoints(sb)
    local spark = sh:CreateTexture(nil, "OVERLAY", nil, 7)
    spark:SetSnapToPixelGrid(false)
    spark:SetTexelSnappingBias(0)
    rec.sparkHost, rec.spark = sh, spark
    -- Tick host: a level of its own above the spark host (base+6, the border
    -- at base+7): cousins at one level have no reliable draw order.
    local tk = CreateFrame("Frame", nil, root)
    tk:SetAllPoints(sb)
    rec.tickHost, rec.ticks = tk, {}
    local icon = CreateFrame("Frame", nil, root)
    local it = icon:CreateTexture(nil, "ARTWORK")
    it:SetAllPoints(icon)
    it:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    rec.icon, rec.iconTex = icon, it
    rec.borderHost = CreateFrame("Frame", nil, root)
    local th = CreateFrame("Frame", nil, root)
    rec.textHost = th
    rec.nameFS = th:CreateFontString(nil, "OVERLAY")
    rec.timerFS = th:CreateFontString(nil, "OVERLAY")
    rec.stacksFS = th:CreateFontString(nil, "OVERLAY")
    -- Fonted before registration: the engine writes every bound string.
    local SetFont = ns._buffBarInternals.SetFont
    SetFont(rec.nameFS, 11)
    SetFont(rec.timerFS, 11)
    SetFont(rec.stacksFS, 11)
    PaintTwin(rec, cfg, bar)

    local opts = {}
    if Enum.StatusBarInterpolation then
        opts.interpolation = TwinSmooth() and Enum.StatusBarInterpolation.ExponentialEaseOut
            or Enum.StatusBarInterpolation.Immediate
    end
    if rec.stack then
        -- Stack Based Bar: the game sets the fill from the aura's applications
        -- over 0..Max Stacks (header: STACK FILL).
        opts.minApplications, opts.maxApplications = 0, rec.maxApps
        local ok, err = pcall(button.SetApplicationBar, button, sb, opts)
        if ok then rec.stackBound = true else ReportTwinError(err) end
    else
        if Enum.StatusBarTimerDirection then opts.direction = Enum.StatusBarTimerDirection.RemainingTime end
        local ok, err = pcall(button.SetDurationBar, button, sb, opts)
        if rec.timeFill then
            if ok then rec.timeBound = true else ReportTwinError(err) end
        end
    end
    if not rec.partial then
        AK.SetDurationTextSafe(button, rec.timerFS, TwinTimerOpts(rec.decimals, rec.thr))
    elseif rec.timeFill then
        -- A time twin always draws the timer: Blizzard's text cannot be mirrored.
        if AK.SetDurationTextSafe(button, rec.timerFS, TwinTimerOpts(rec.decimals, rec.thr)) then
            rec.bound = true
        end
    elseif rec.decimals then
        -- A stack twin draws the timer only under Decimals (as a timer twin
        -- would); otherwise the bar keeps its own.
        local fmt = GetDecimalFormatter(rec.thr)
        if fmt and AK.SetDurationTextSafe(button, rec.timerFS, AK.BuildDurationTextOpts(fmt, nil, 0.05)) then
            rec.bound = true
        end
    end
    local countFmt = rec.stack and GetStackFormatter()
    if not (countFmt and pcall(button.SetApplicationCount, button, rec.stacksFS, { formatter = countFmt })) then
        -- 12.2 CHANGE [aura application count] (AK.SetApplicationCountSafe)
        if EllesmereUI.IS_122 == true then pcall(AK.SetApplicationCountSafe, button, rec.stacksFS)
        else pcall(button.SetApplicationCount, button, rec.stacksFS, {}) end
    end
    rec.button = button
    if rec.partial and twinOf[bar] == rec then
        if rec.bound then bar._tbbEngineFS = rec.timerFS end
        bar._tbbStackTwin = rec.stackBound
        bar._tbbTimeTwin = rec.timeBound
    end
end

-- A Stack Threshold slot's creation window (PaintThreshold): its bar, the gate
-- (the count text, never drawn, and the mask from left of the fill area to the
-- text's right edge: below the value the text is one narrow character and the
-- mask ends left of the area; from the value on it is GATE_OPEN and the mask
-- covers it), the first paint and the bindings. A bar whose binding is refused
-- draws nothing, and a refused gate leaves its text empty (the mask stays
-- closed). Armored by its caller.
local function InitThreshold(rec, i, button, cfg, bar)
    local fmt = GateFormatter(rec.thrValues[i])
    if not fmt then return end
    local root = CreateFrame("Frame", nil, button)
    root:SetPoint("CENTER", button, "CENTER", 0, 0)
    root:SetSize(1, 1)
    local tb = CreateFrame("StatusBar", nil, root)
    tb:SetMinMaxValues(0, 1)
    -- The mask spans the bar's height (PlaceGate).
    local gate, mask = BuildGate(tb, tb, 0)
    local th ={ root = root, tb = tb, mask = mask, gate = gate }
    PaintThreshold(rec, th, i, cfg, bar)
    -- The copy moves as the twin's own fill does (InitTwin).
    local opts, bind = {}, button.SetApplicationBar
    if rec.timeFill then
        opts.direction, bind = Enum.StatusBarTimerDirection.RemainingTime, button.SetDurationBar
    else
        opts.minApplications, opts.maxApplications = 0, rec.maxApps
    end
    if Enum.StatusBarInterpolation then
        opts.interpolation = TwinSmooth() and Enum.StatusBarInterpolation.ExponentialEaseOut
            or Enum.StatusBarInterpolation.Immediate
    end
    local ok, err = pcall(bind, button, tb, opts)
    if not ok then
        tb:Hide()
        ReportTwinError(err)
        return
    end
    ok, err = pcall(button.SetApplicationCount, button, gate, { formatter = fmt })
    if not ok then
        th.fill:SetAlpha(0)
        ReportTwinError(err)
        return
    end
    rec.thrs[i] = th
end

-- A timer twin (a bar Blizzard draws, Decimals on): the timer alone, where the
-- bar's own timer sits (PlaceBarText on the fill area), in its font and color,
-- over the bar's text (+9). Writes only, on our own frames.
local function PaintTimerTwin(rec, cfg, bar)
    local I = ns._buffBarInternals
    local w, h, isVert, _, _, _, fw, fh, ox, oy = TwinFootprint(cfg, bar)
    local base = bar:GetFrameLevel()
    rec.proxy:SetFrameLevel(base)
    if rec.container then rec.container:SetFrameLevel(base + 1) end
    local root, area = rec.root, rec.sb
    root:SetSize(w, h)
    root:SetFrameLevel(base + 2)
    area:ClearAllPoints()
    area:SetPoint("TOPLEFT", root, "TOPLEFT", ox, oy)
    area:SetSize(fw, fh)
    local th = rec.textHost
    th:ClearAllPoints()
    th:SetPoint("CENTER", root, "CENTER", 0, 0)
    th:SetSize(w, h)
    th:SetFrameLevel(base + 10)
    local tfs = rec.timerFS
    local timerPos = cfg.timerPosition or (cfg.showTimer and "right" or "none")
    if cfg.showTimer and timerPos ~= "none" then
        I.SetFont(tfs, cfg.timerSize or 11)
        I.SetTBBTextColor(tfs, cfg, "timer")
        PlaceBarText(tfs, timerPos, area, cfg.timerX or 0, cfg.timerY or 0, isVert, true)
        tfs:Show()
    else
        tfs:Hide()
    end
end

-- A timer twin's creation window: the engine FS, fonted before registration,
-- and its decimal binding (rec.bound). The window can run inside the container's
-- creation, before SyncTwins makes the twin its bar's, so bar._tbbEngineFS is set
-- here only for a twin that already is, else by SyncTwins: a bar whose binding
-- failed keeps the tick's whole-second passthrough. Armored by its caller.
local function InitTimerTwin(rec, button, cfg, bar)
    local fmt = GetDecimalFormatter(rec.thr)
    if not fmt then return end
    local root = CreateFrame("Frame", nil, button)
    root:SetPoint("CENTER", button, "CENTER", 0, 0)
    root:SetSize(1, 1)
    rec.root = root
    rec.sb = CreateFrame("Frame", nil, root)
    local th = CreateFrame("Frame", nil, root)
    rec.textHost = th
    rec.timerFS = th:CreateFontString(nil, "OVERLAY")
    ns._buffBarInternals.SetFont(rec.timerFS, 11)
    PaintTimerTwin(rec, cfg, bar)
    rec.button = button
    if AK.SetDurationTextSafe(button, rec.timerFS, AK.BuildDurationTextOpts(fmt, nil, 0.05)) then
        rec.bound = true
        if twinOf[bar] == rec then bar._tbbEngineFS = rec.timerFS end
    end
end

-- Place a twin over its bar (by number, on UIParent: an engine subtree never
-- joins the bar's frame tree or anchor family), restyle it when due, and give
-- it the bar's opacity while the tick has it on and the bar shows, else 0.
-- The proxy never shows or hides here (a frame that parents an engine
-- container cannot, in combat): alpha does it.
local function TwinPlace(rec)
    local bar, proxy = rec.bar, rec.proxy
    if not rec.container then return end
    local strata = bar:GetFrameStrata()
    if rec.strata ~= strata then
        rec.strata = strata
        proxy:SetFrameStrata(strata)
        -- A strata change collapses the child levels the paint sets.
        rec.needPaint = true
    end
    if rec.needPaint then
        rec.needPaint = nil
        local tbb = ns.GetTrackedBuffBars and ns.GetTrackedBuffBars()
        local cfg = tbb and tbb.bars and tbb.bars[rec.index]
        if cfg and (rec.root or rec.colors) then
            local ok, err = pcall(rec.colors and PaintColors or rec.timerOnly and PaintTimerTwin
                or PaintTwin, rec, cfg, bar)
            -- A stack twin's target slots wear the same look.
            if ok and rec.alt and rec.alt.root then
                ok, err = pcall(PaintTwin, rec.alt, cfg, bar)
            end
            if not ok then
                if AK.AurasRestricted and AK.AurasRestricted() then
                    rec.needPaint = true
                    twinWaitLift = true
                else
                    ReportTwinError(err)
                end
            end
        end
    end
    local a = 0
    if rec.on and bar:IsVisible() then
        local ok, l, b, w, h = pcall(bar.GetRect, bar)
        if ok and not (IsSecret(l) or IsSecret(b) or IsSecret(w) or IsSecret(h))
           and type(l) == "number" and type(b) == "number"
           and type(w) == "number" and type(h) == "number" and w > 0 then
            -- The holder takes the bar's scale, so the twin draws in the bar's
            -- own units (PaintTwin sizes it by the bar). It changes only out of
            -- combat (the holder parents an engine container); until then the
            -- placement converts for the scale it has.
            local s = bar:GetEffectiveScale() / UIParent:GetEffectiveScale()
            if proxy._k ~= s and not InCombatLockdown() then
                proxy._k = s
                proxy:SetScale(s)
                rec.pl = nil
            end
            local f = s / (proxy._k or 1)
            l, b, w, h = l * f, b * f, w * f, h * f
            if rec.pl ~= l or rec.pb ~= b or rec.pw ~= w or rec.ph ~= h then
                rec.pl, rec.pb, rec.pw, rec.ph = l, b, w, h
                proxy:ClearAllPoints()
                proxy:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, b)
                proxy:SetSize(w, h)
            end
            local p = bar:GetParent()
            a = (bar._opacityTarget or 1) * (p and p:GetEffectiveAlpha() or 1)
        end
    end
    if rec.a ~= a then
        rec.a = a
        proxy:SetAlpha(a)
    end
end

local twinFollow = CreateFrame("Frame")
twinFollow:Hide()
twinFollow:SetScript("OnUpdate", function(self)
    self:Hide()
    for rec in pairs(twinDue) do
        twinDue[rec] = nil
        TwinPlace(rec)
    end
end)

local function Due(rec)
    twinDue[rec] = true
    twinFollow:Show()
end

-- Any bar moved, showed or hid: every twin is placed again a frame later (a
-- bar in a group hangs from the one before it, which moves it with no call of
-- its own).
local function OnTwinBarMoved()
    for _, rec in pairs(twins) do Due(rec) end
end

-- A bar's size changed: its twin is cut for the new size (and the bars after
-- it may have moved).
local function OnTwinBarSized(self)
    local rec, colors = twinOf[self], self._tbbColorTwin
    if rec then rec.needPaint = true end
    if colors then colors.needPaint = true end
    OnTwinBarMoved()
end

-- Hooks on our own bar frames, once per frame: the twins follow their moves,
-- size and visibility one coalesced frame later.
local function Follow(bar)
    if twinHooked[bar] then return end
    twinHooked[bar] = true
    hooksecurefunc(bar, "SetPoint", OnTwinBarMoved)
    bar:HookScript("OnSizeChanged", OnTwinBarSized)
    bar:HookScript("OnShow", OnTwinBarMoved)
    bar:HookScript("OnHide", OnTwinBarMoved)
end

do
    local AKL = EllesmereUI.AuraKit
    if AKL and AKL.OnRestrictionLift then
        AKL.OnRestrictionLift(function()
            if not twinWaitLift then return end
            twinWaitLift = nil
            for _, rec in pairs(twins) do
                if rec.needPaint then Due(rec) end
            end
        end)
    end
end

local function BuildTwin(e, bar, cfg)
    local proxy = proxies[e.key]
    if not proxy then
        proxy = CreateFrame("Frame", nil, UIParent)
        proxy:SetSize(1, 1)
        proxy:EnableMouse(false)
        proxies[e.key] = proxy
    end
    proxy:SetAlpha(0)
    proxy:Show()
    local rec = { index = e.index, sig = e.tsig, ids = e.ids, proxy = proxy, bar = bar,
        thr = e.thr, decimals = e.decimals, timerOnly = e.timerOnly, partial = e.partial,
        timeFill = e.timeFill, unit = e.unit, stack = e.stack, maxApps = e.maxApps,
        colors = e.colors, on = false, a = 0 }
    local init = e.timerOnly and InitTimerTwin or InitTwin
    AK.styles[TWIN_STYLE] = AK.styles[TWIN_STYLE] or { width = 1, height = 1, noRegions = true }
    -- Every slot of the twin sits on the proxy, display-only (never a click or
    -- tooltip target). An uncaught error in a setup aborts the engine's frame
    -- batch and kills the slot: caught, and reported after the batch.
    local function Slot(key, filter, setup)
        return {
            key = key,
            filter = { filter[1], filter[2] },
            candidateFilters = { includeSpellIDs = e.include },
            style = TWIN_STYLE,
            extraInit = function(button)
                if button.SetMouseClickEnabled then button:SetMouseClickEnabled(false) end
                if button.SetMouseMotionEnabled then button:SetMouseMotionEnabled(false) end
                button:SetAllPoints(proxy)
                local ok, err = pcall(setup, button)
                if not ok then ReportTwinError(err) end
            end,
        }
    end
    local vals = (e.partial or e.colors) and e.thrValues
    local function Fill(r, unit, filter)
        local slots = {}
        if not e.colors then
            slots[1] = Slot("twin", filter, function(button) init(r, button, cfg, bar) end)
        end
        -- The Stack Threshold colors: a slot each, made after the twin's
        -- own, in ascending order (PaintThreshold: the draw order).
        if vals then
            r.thrValues, r.thrs, r.nThr = vals, {}, #vals
            for i = 1, #vals do
                slots[#slots + 1] = Slot("thr" .. i, filter,
                    function(button) InitThreshold(r, i, button, cfg, bar) end)
            end
        end
        r.container = AK.CreateContainer(proxy, unit, {
            point = { "CENTER", proxy, "CENTER", 0, 0 },
            slots = slots,
        })
    end
    -- Strata before any slot: a later strata change flattens the twin's levels,
    -- and only its creation takes our calls (SyncTwins rebuilds on a change).
    local strata = bar:GetFrameStrata()
    proxy:SetFrameStrata(strata)
    rec.strata, rec.buildStrata = strata, strata
    Fill(rec, e.unit or "player", e.filter or PLAYER_HELP)
    -- Blizzard's bar reads the player, then the target: a stack twin whose aura can
    -- be on another unit (Shatter: Freezing) gets a second set of slots there.
    if e.alt and e.partial and e.stack and not e.timeFill and not e.unit then
        local alt = { index = e.index, ids = e.ids, proxy = proxy, bar = bar,
            thr = e.thr, decimals = e.decimals, partial = true,
            stack = true, maxApps = e.maxApps }
        rec.alt = alt
        Fill(alt, "target", TARGET_HARM)
    end
    return rec
end

local function ReleaseTwin(rec)
    if rec.container then
        AK.ReleaseContainer(rec.container)
        rec.container = nil
    end
    if rec.alt then
        if rec.alt.container then AK.ReleaseContainer(rec.alt.container) end
        rec.alt = nil
    end
    rec.a = 0
    rec.proxy:SetAlpha(0)
    if not InCombatLockdown() then rec.proxy:Hide() end
    twinDue[rec] = nil
    local bar = rec.bar
    if bar and bar._tbbColorTwin == rec then
        bar._tbbColorTwin = nil
        -- The bar's own colors take over: the tick reads the count again at once.
        bar._cChild = nil
    end
    if bar and twinOf[bar] == rec then
        twinOf[bar] = nil
        if rec.timerOnly or rec.partial then
            -- The bar's own timer takes over: never a stuck alpha-0 FS.
            if bar._tbbEngineFS == rec.timerFS then bar._tbbEngineFS = nil end
            if bar._tbbAlphaGated then
                if bar._timerText then bar._timerText:SetAlpha(1) end
                bar._tbbAlphaGated = nil
            end
            -- The bar's own fill, spark and stack text are drawn again by the tick.
            bar._tbbStackTwin = nil
            bar._tbbTimeTwin = nil
        else
            bar._tbbEngineMode = nil
            bar._tbbIdleHidden = nil
            bar._tbbIdleSet = nil
        end
    end
end

-- Twins reading the target (a stack twin's alt, a target time twin) re-parse on a
-- new target: a container follows UNIT_AURA for its own unit alone, so it would
-- keep the old target's auras. Registered only while one exists.
local function TargetContainers(rec)
    local alt = rec.alt and rec.alt.container
    local own = rec.unit == "target" and rec.container
    return alt, own
end
local function Reparse(c)
    if not c then return end
    local ok, err = pcall(c.UpdateAllAuras, c)
    if not ok then ReportTwinError(err) end
end
local targetWatch
local targetMore = {}  -- the glow twins' and gates' containers (ns.CdmTargetContainer)
local function OnTwinTargetChanged()
    for _, rec in pairs(twins) do
        local a, b = TargetContainers(rec)
        Reparse(a); Reparse(b)
    end
    for c in pairs(targetMore) do Reparse(c) end
end
local function WatchTarget()
    local any = next(targetMore) ~= nil
    for _, rec in pairs(twins) do
        local a, b = TargetContainers(rec)
        if a or b then any = true; break end
    end
    if any and not targetWatch then
        targetWatch = CreateFrame("Frame")
        targetWatch:SetScript("OnEvent", OnTwinTargetChanged)
    end
    if not targetWatch then return end
    if any then
        targetWatch:RegisterEvent("PLAYER_TARGET_CHANGED")
    else
        targetWatch:UnregisterEvent("PLAYER_TARGET_CHANGED")
    end
end

-- A container outside the bars that reads the target: re-parsed with them while on.
function ns.CdmTargetContainer(container, on)
    targetMore[container] = on or nil
    WatchTarget()
end

-- One twin per wanted bar (CollectDesired): built again only when its signature
-- (ids, kind, smoothing) or its bar frame changes, restyled on every sync (the
-- settings may have changed), its timer formatter registered again when
-- Decimals or its threshold changed. True when a build had to wait for combat's
-- end (the bar keeps the tick's fallback until then).
local function SyncTwins(list)
    local tbb = ns.GetTrackedBuffBars and ns.GetTrackedBuffBars()
    local bars = tbb and tbb.bars
    wipe(twinWant)
    if list then
        for n = 1, #list do twinWant[list[n].key] = list[n] end
        -- Every bar's moves place the twins again (a twin's bar can hang from
        -- another bar): hooked once, from the first twin wanted.
        if bars then
            for i = 1, #bars do
                local f = ns.GetTBBFrame and ns.GetTBBFrame(i)
                if f then Follow(f) end
            end
        end
    end
    for key, rec in pairs(twins) do
        local e = twinWant[key]
        local bar = ns.GetTBBFrame and ns.GetTBBFrame(rec.index)
        if not e or e.tsig ~= rec.sig or bar ~= rec.bar
           or (bar and not InCombatLockdown() and bar:GetFrameStrata() ~= rec.buildStrata) then
            ReleaseTwin(rec)
            twins[key] = nil
        end
    end
    local deferred = false
    for key, e in pairs(twinWant) do
        local bar = ns.GetTBBFrame and ns.GetTBBFrame(e.index)
        local cfg = bars and bars[e.index]
        if bar and cfg then
            local rec = twins[key]
            if not rec then
                if InCombatLockdown() then
                    deferred = true
                else
                    rec = BuildTwin(e, bar, cfg)
                    twins[key] = rec
                end
            end
            if rec and rec.colors then
                bar._tbbColorTwin = rec
                rec.needPaint = true
                Due(rec)
            elseif rec then
                twinOf[bar] = rec
                if rec.timerOnly or rec.partial then
                    if rec.bound then bar._tbbEngineFS = rec.timerFS end
                    if rec.partial then
                        bar._tbbStackTwin = rec.stackBound
                        bar._tbbTimeTwin = rec.timeBound
                        -- The twin draws the count; the tick's next stack pass keeps ours down.
                        if rec.stackBound and bar._stacksText then bar._stacksText:Hide() end
                    end
                else
                    bar._tbbEngineMode = true
                    bar._tbbIdleSet = nil
                end
                if not rec.button then
                    -- Not set up yet: its setup registers what is wanted now.
                    rec.decimals, rec.thr = e.decimals, e.thr
                elseif rec.decimals ~= e.decimals or (e.decimals and rec.thr ~= e.thr) then
                    -- Stamped on success only: refused while auras are
                    -- restricted, retried by a later sync.
                    local alt = rec.alt
                    if alt and alt.button then
                        AK.SetDurationTextSafe(alt.button, alt.timerFS, TwinTimerOpts(e.decimals, e.thr))
                    end
                    if AK.SetDurationTextSafe(rec.button, rec.timerFS,
                        TwinTimerOpts(e.decimals, e.thr)) then
                        rec.decimals, rec.thr = e.decimals, e.thr
                        if rec.timerOnly or rec.partial then
                            rec.bound = true
                            bar._tbbEngineFS = rec.timerFS
                        end
                    end
                end
                rec.needPaint = true
                Due(rec)
            end
        end
    end
    WatchTarget()
    return deferred
end

-- The tick (EUI_CDM_BuffBarTick.lua): on = the bar is in its engine branch
-- (no Blizzard frame draws it, no target debuff fallback, no options preview),
-- or, for a stack twin, in its stack fill (off in the options preview). The
-- twin then shows over the bar whenever the engine has the aura up. A changed
-- name or icon on the bar restyles an engine twin (a stack twin draws neither).
function ns.TBBTwin_Set(bar, on)
    local rec = twinOf[bar]
    if not rec or rec.timerOnly then return end
    on = on and true or false
    if rec.partial then
        if rec.on ~= on then
            rec.on = on
            Due(rec)
        end
        return
    end
    if on and (PlainText(bar._nameText) ~= rec.nameText
        or PlainTexture(bar._icon and bar._icon._tex) ~= rec.iconFile) then
        rec.needPaint = true
    end
    if rec.on ~= on or rec.needPaint then
        rec.on = on
        Due(rec)
    end
end

-- The tick's switch for a color twin, asked on every pass while the bar has one.
-- atOnce: placed in this pass, in which the bar's own colors come or go too; a
-- bar that shows in this pass can still be moved by its group's reflow.
function ns.TBBColorTwin_Set(bar, on, atOnce)
    local rec = bar._tbbColorTwin
    if rec.on == on then return end
    rec.on = on
    if atOnce then TwinPlace(rec) else Due(rec) end
end

-- A bar restyled outside the tick (an Accent Colored border after an accent
-- change): its engine twin paints again, border included.
function ns.TBBTwin_Restyle(bar)
    local rec = twinOf[bar]
    if not rec or rec.timerOnly then return end
    rec.needPaint = true
    Due(rec)
end

-- The tick's timer switch for a timer twin (MirrorEngineTimer, ns.TBBEngineTimerOff
-- in EUI_CDM_BuffBarPresets.lua): on while it mirrors Blizzard's frame with the
-- timer shown, so the engine timer shows over the bar whenever the slot has the
-- aura; off in every other branch.
function ns.TBBTimerTwin_Set(bar, on)
    local rec = twinOf[bar]
    if not rec or not rec.timerOnly then return end
    on = on and true or false
    if rec.on ~= on then
        rec.on = on
        Due(rec)
    end
end

-- The tick asks for one more sync when an aura bar shows no Blizzard frame and
-- has no twin (Blizzard's frames, or its data, came after the last rebuild):
-- once per bar per rebuild, out of combat, a frame later.
local syncGen = 0
local asked = setmetatable({}, { __mode = "k" })  -- bar -> the rebuild it asked in
local requestQueued
local function RunRequestedSync()
    requestQueued = nil
    ns.TBBDecimals_Sync(true)
end
function ns.TBBDecimals_RequestSync(bar)
    -- Counted as asked only once the answer can be told (ViewerReady), so an
    -- ask made before Blizzard's frames exist comes back on a later pass.
    if asked[bar] == syncGen or InCombatLockdown() or not ViewerReady() then return end
    asked[bar] = syncGen
    if requestQueued then return end
    requestQueued = true
    C_Timer.After(0, RunRequestedSync)
end

-- A bar Blizzard draws whose count needs a twin it does not have (a Stack Based
-- Bar, or Stack Threshold colors on a time-based one), from the tick: where a
-- count can hide, one more sync, once per change of that answer, out of combat
-- (Blizzard's frame can pair after the sync that read the answer).
local stackAsked = setmetatable({}, { __mode = "k" })  -- bar -> the hideGen it asked in
function ns.TBBStackTwin_Ask(bar)
    if not hideState or stackAsked[bar] == hideGen or InCombatLockdown() then return end
    stackAsked[bar] = hideGen
    if requestQueued then return end
    requestQueued = true
    C_Timer.After(0, RunRequestedSync)
end

-- Loading screens and /euidev change whether a count can hide (CountsMayHide), and
-- with it which bars want a stack twin: one requested sync a frame later when the
-- answer changed. Other twins that hang on the answer (the Glow at Stacks twins)
-- are told at the same edge (ns.CdmHideWatch). Registered only while a stack twin
-- could be wanted or another twin listens.
local hideFrame, hideQueued
local hideUsers = {}    -- key -> fn(now)
local function HideEdge()
    hideQueued = nil
    local now = CountsMayHide()
    if stackInUse and now ~= hideState then ns.TBBDecimals_Sync(true) end
    for _, fn in pairs(hideUsers) do fn(now) end
end
local function WatchHide()
    if stackInUse or next(hideUsers) then
        if not hideFrame then
            hideFrame = CreateFrame("Frame")
            hideFrame:SetScript("OnEvent", function(_, event, name)
                if event == "CVAR_UPDATE" and not (type(name) == "string"
                    and name:find("RestrictionsForced", 1, true)) then
                    return
                end
                if hideQueued then return end
                hideQueued = true
                C_Timer.After(0, HideEdge)
            end)
        end
        hideFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
        hideFrame:RegisterEvent("CVAR_UPDATE")
    elseif hideFrame then
        hideFrame:UnregisterAllEvents()
    end
end

-- Another twin starts (fn) or stops (nil) listening for the edge above.
function ns.CdmHideWatch(key, fn)
    if hideUsers[key] == fn then return end
    hideUsers[key] = fn
    WatchHide()
end

-- Restriction edges for custom-ID bars: one wake a frame later (the probe reads the
-- settled state there), their aura reads go stale, the tick re-reads.
local edgeFrame, edgeQueued, liftHooked, watching
local CHAT_RESTRICTION = Enum.AddOnRestrictionType and Enum.AddOnRestrictionType.Chat
local function EdgeWake()
    edgeQueued = nil
    local any
    for bar in pairs(twinOf) do
        if bar._tbbCustom then
            bar._tbbSlotGen = nil
            any = true
        end
    end
    if any and ns.WakeTBBTick then ns.WakeTBBTick() end
end
local function QueueEdge()
    if edgeQueued or not watching then return end
    edgeQueued = true
    C_Timer.After(0, EdgeWake)
end
local function WatchRestriction()
    local any
    for bar in pairs(twinOf) do
        if bar._tbbCustom then any = true; break end
    end
    if any == watching then return end
    watching = any
    if any then
        if not edgeFrame then
            edgeFrame = CreateFrame("Frame")
            edgeFrame:SetScript("OnEvent", function(_, _, rtype)
                if rtype ~= CHAT_RESTRICTION then QueueEdge() end
            end)
        end
        edgeFrame:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
        -- A lift can come with no event above; both paths share one queued wake.
        if not liftHooked and AK.OnRestrictionLift then
            liftHooked = true
            AK.OnRestrictionLift(QueueEdge)
        end
    elseif edgeFrame then
        edgeFrame:UnregisterAllEvents()
    end
end

-- requested: the tick's extra sync (above), which does not count as a rebuild.
function ns.TBBDecimals_Sync(requested)
    AK = AK or (EllesmereUI and EllesmereUI.AuraKit)
    if not AK then return end
    if not requested then
        syncGen = syncGen + 1
        -- A rebuild may have changed a bar's saved ids: decide every bar again.
        ClearClasses()
    end

    -- Every bar that wants one gets a twin of its own: the whole bar (engine
    -- mode) or its timer (Decimals on a bar Blizzard draws). A build combat
    -- held back runs at regen.
    if SyncTwins(CollectDesired()) and not pendingRegen then
        pendingRegen = true
        ns.CombatQueue.Defer("TBBDecimalsSync", SyncAfterCombat)
    end
    -- An unjudged bar (catalogue not answering yet) is decided on a later pass.
    owedSync = undecided
    WatchRestriction()
    WatchHide()
end

-- Talent, spec or level change (MarkCDMSpellCacheDirty): only marks the debt;
-- the catalogue may still be rebuilding, so the settled reanchor pays it.
function ns.TBBDecimals_SpellsChanged()
    if not tbbInUse then return end
    ClearClasses()
    owedSync = true
end

local function PayOwed()
    if not owedSync then return end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("TBBDecimalsOwed", PayOwed)
        return
    end
    if not ViewerReady() or not CatIndex() then return end
    owedSync = nil
    ns.TBBDecimals_Sync(true)
end
ns.TBBDecimals_PayOwed = PayOwed

-- Custom-ID bars (the tick, while auras are not restricted): whether the twin's
-- own ids are up on the player. nil = no twin yet, which keeps the slot.
function ns.TBBTwin_AuraUp(bar)
    local rec = twinOf[bar]
    local ids = rec and not rec.timerOnly and rec.ids
    if not ids then return nil end
    local get = C_UnitAuras.GetPlayerAuraBySpellID
    for k = 1, #ids do
        if get(ids[k]) then return true end
    end
    return false
end
