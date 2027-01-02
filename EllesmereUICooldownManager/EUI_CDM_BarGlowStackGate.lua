if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_CDM_BarGlowStackGate.lua
--
--  Bar Glows At Stacks counted by the game. An At Stacks glow compares the
--  count Lua reads off Blizzard's buff item (UpdateOverlayVisuals in
--  EllesmereUICdmBarGlows.lua), which in restricted content is stale, secret or
--  missing: there the glow showed whenever the buff was up. Where a count can
--  hide (an instance, or /euidev: ns.CdmCountsMayHide), each spell and
--  comparison an At Stacks glow uses gets a GATE instead: a one-slot aura
--  container of its own, whose count text the game writes through a rule
--  formatter (ns.CdmGateFormatter: a long string while the count meets the
--  comparison, one narrow character otherwise; the slot hides while the aura is
--  gone). The mask to that text's right edge (ns.CdmBuildGate) bounds the glows
--  themselves, our own textures on the action buttons and icons, so they show
--  exactly while the comparison holds and no Lua compares anything.
--
--  One gate serves every glow of its spell and comparison, wherever they sit:
--  its area is SPAN screens wide and tall around the screen's center (the proxy
--  fills UIParent, scaled so the open text runs past the area's right edge), so
--  the closed mask lies far left of the screen and the open one covers all of
--  it, through UI scale and resolution changes. Nothing follows the buttons and
--  nothing moves in combat. The slot button stays one pixel at the center with
--  its mouse off and no tooltip: stretched over the screen it would catch the
--  mouse if the engine ever turned it back on.
--
--  Contract: SetupOverlays hands over the At Stacks entries
--  (ns.BarGlowStackGate_Set); UpdateOverlayVisuals asks
--  ns.BarGlowStackGateMask(spell, operator, threshold) on every pass and, given
--  a mask, binds it to the glow (StartNativeGlow's maskWith4) and keeps its own
--  gate open. The mask lives under the slot button, which refuses every call
--  from our code while auras are restricted, the mask handed to AddMaskTexture
--  included: the glows bind it (and take it off) only while
--  ns.BarGlowStackGateCanBind() holds, ahead of need, and are painted again after
--  every build and at the restriction's lift for that. A gate is built, changed
--  and released only out of combat (in combat it stays as built; a new one waits
--  with the plain read meanwhile). It reads the unit the spell's aura sits on
--  (the player, or the target for a debuff there: ns.CdmAuraUnit); of entries on
--  both, the spell's own one decides, then the target's for a harmful spell and
--  the player's for any other. A spell whose unit cannot be told and a refused
--  formatter or binding keep the plain read.
--
--  Cost: nothing exists until an At Stacks glow is set inside an instance or
--  under /euidev; then one container per spell and comparison, released when
--  the answer turns (a loading screen, /euidev off).
-------------------------------------------------------------------------------
local _, ns = ...

local max = math.max

local STYLE = "cdmBarGlowStackGate"
-- The gated area, in screen lengths on each side, centered on the screen.
local SPAN = 3

local AK                    -- EllesmereUI.AuraKit, resolved at first build
local wants = {}            -- [gkey] = { sid, op, n }: the At Stacks entries of the last bind
local gates = {}            -- [gkey] = gate record (proxy, container, mask, ids, lo, hi)
local live = {}             -- [sid][op][n] = the mask of a bound gate (read every pass)
local spare = {}            -- proxies of gates no entry wants any more
local idsMemo = {}          -- [sid] = { gen, ids, include }
local idsGen = 0            -- bumped when spells change (overrides, ranks)
local watching              -- the hide edge listener is registered
local nextFrame             -- one pass on the next frame: judgeOwed and / or paintOwed
local judgeOwed, paintOwed
local liftHooked            -- the restriction lift repaints the glows (never removed)
local CATS                  -- the buff categories, resolved at first use

local function Report(err)
    if ns.CdmReportTwinError then ns.CdmReportTwinError(err) end
end

-- Whether a Cooldown Manager entry is the spell's own (its spell or override).
local function Owns(info, sid)
    return info.spellID == sid or info.overrideSpellID == sid or info.overrideTooltipSpellID == sid
end

-- Whether a Cooldown Manager entry names the spell (its own or a linked spell).
local function Names(info, sid)
    if Owns(info, sid) then return true end
    local linked = info.linkedSpellIDs
    if type(linked) == "table" then
        for i = 1, #linked do
            if linked[i] == sid then return true end
        end
    end
    return false
end

-- The aura ids of the spell's Cooldown Manager buff entries (Blizzard's copy of
-- each entry, never secret), with their override and base forms, and the unit
-- they sit on with its filter. Kept until spells change. nil: no gate can draw it.
local function IdsOf(sid)
    local m = idsMemo[sid]
    if m and m.gen == idsGen then return m.ids, m.include, m.unit, m.filter end
    if not m then m = {}; idsMemo[sid] = m end
    m.gen, m.ids, m.include, m.unit, m.filter = idsGen, nil, nil, nil, nil
    local CV, add = C_CooldownViewer, ns.CdmAddAuraID
    local E = Enum and Enum.CooldownViewerCategory
    if not (CV and E and add and CV.GetCooldownViewerCategorySet and CV.GetCooldownViewerCooldownInfo) then
        return nil
    end
    CATS = CATS or { E.TrackedBuff, E.TrackedBar }
    local found = {}  -- [unit] = { ids, filter, own }: the entries of each unit
    local untold      -- an entry of the spell's own has no unit that can be told
    for c = 1, #CATS do
        local ok, cdIDs = pcall(CV.GetCooldownViewerCategorySet, CATS[c], true)
        if ok and type(cdIDs) == "table" then
            for _, cdID in ipairs(cdIDs) do
                local info = CV.GetCooldownViewerCooldownInfo(cdID)
                if type(info) == "table" and Names(info, sid) then
                    local u, uf = ns.CdmAuraUnit(info, cdID)
                    local own = Owns(info, sid)
                    if not u then
                        untold = untold or own
                    else
                        local f = found[u]
                        if not f then
                            f = { ids = {}, filter = uf }
                            found[u] = f
                        end
                        f.own = f.own or own
                        local include = f.ids
                        add(include, info.spellID)
                        add(include, info.overrideSpellID)
                        add(include, info.overrideTooltipSpellID)
                        local linked = info.linkedSpellIDs
                        if type(linked) == "table" then
                            for k = 1, #linked do add(include, linked[k]) end
                        end
                    end
                end
            end
        end
    end
    -- One gate reads one unit: a debuff's own entry on the target goes before a
    -- buff's entry that only links it, else the player's goes first. A debuff's
    -- entry that only links a spell counts for a harmful one alone.
    local p, t = found.player, found.target
    local debuff = t and (t.own or (C_Spell.IsSpellHarmful and C_Spell.IsSpellHarmful(sid)))
    if untold and not debuff then t = nil end
    local unit = (t and (not p or debuff and not p.own)) and "target" or "player"
    local f = found[unit]
    if not f then return nil end
    local include, filter = f.ids, f.filter
    add(include, sid)
    local list = {}
    for id in pairs(include) do list[#list + 1] = id end
    table.sort(list)
    -- The unit is part of what the gate is built from.
    m.ids, m.include = unit .. ":" .. table.concat(list, ","), include
    m.unit, m.filter = unit, filter
    return m.ids, include, unit, filter
end

-- What an entry's gate wants now: its ids, include set, range, formatter, and
-- the unit and filter its slot reads (nil = none).
local function Want(w)
    if not (ns.CdmCountsMayHide and ns.CdmCountsMayHide()) then return nil end
    local ids, include, unit, filter = IdsOf(w.sid)
    if not ids then return nil end
    local lo, hi = ns.CdmGateRange(w.op, w.n)
    local fmt = ns.CdmGateFormatter and ns.CdmGateFormatter(lo, hi)
    if not fmt then return nil end
    return ids, include, lo, hi, fmt, unit, filter
end

local function NewProxy()
    local p = CreateFrame("Frame", nil, UIParent)
    p:EnableMouse(false)
    p:SetFrameStrata("BACKGROUND")
    p:SetAllPoints(UIParent)
    return p
end

-- The slot's creation window: the button one pixel at the center, mouse off;
-- the gate's area (rw x rh, our own frame, no mouse) centered on it; the gate
-- and its binding. A refused binding leaves the gate maskless, so its glows
-- keep the plain read. Armored by its caller.
local function InitSlot(g, button, rw, rh, fmt)
    if button.SetMouseClickEnabled then button:SetMouseClickEnabled(false) end
    if button.SetMouseMotionEnabled then button:SetMouseMotionEnabled(false) end
    button:ClearAllPoints()
    button:SetPoint("CENTER", g.proxy, "CENTER", 0, 0)
    local root = CreateFrame("Frame", nil, button)
    root:SetPoint("CENTER", button, "CENTER", 0, 0)
    root:SetSize(rw, rh)
    root:EnableMouse(false)
    local gf = CreateFrame("Frame", nil, root)
    gf:SetAllPoints(root)
    local text, mask = ns.CdmBuildGate(gf, root, 0)
    local ok, err = pcall(button.SetApplicationCount, button, text, { formatter = fmt })
    if not ok then
        Report(err)
        return
    end
    g.mask = mask
end

local function Build(g, include, fmt, unit, filter)
    local proxy = g.proxy
    if not proxy then
        proxy = table.remove(spare) or NewProxy()
        g.proxy = proxy
    end
    -- Proxy units: the area is SPAN screens on each side, and the open text
    -- (the reach, less the text's start left of the area) runs past its right.
    local uw, uh = UIParent:GetSize()
    local k = (SPAN * uw + 200) / max(ns.CdmGateReach() - 100, 100)
    if k < 1 then k = 1 end
    proxy:SetScale(k)
    proxy:Show()
    local rw, rh = SPAN * uw / k, SPAN * uh / k
    AK.styles[STYLE] = AK.styles[STYLE] or { width = 1, height = 1, noRegions = true, noTooltips = true }
    -- An uncaught error in the creation window aborts the engine's frame batch:
    -- caught and reported.
    g.container = AK.CreateContainer(proxy, unit, {
        point = { "CENTER", proxy, "CENTER", 0, 0 },
        slots = { {
            key = "gate",
            filter = { filter[1], filter[2] },
            candidateFilters = { includeSpellIDs = include },
            style = STYLE,
            extraInit = function(button)
                local ok, err = pcall(InitSlot, g, button, rw, rh, fmt)
                if not ok then Report(err) end
            end,
        } },
    })
    g.unit = unit
    if unit == "target" then ns.CdmTargetContainer(g.container, true) end
end

-- Out of combat only (Judge): the empty proxy is left for the next build.
local function Release(g)
    if not g.container then return end
    if g.unit == "target" then ns.CdmTargetContainer(g.container, false) end
    AK.ReleaseContainer(g.container)
    g.container, g.mask, g.ids, g.lo, g.hi, g.unit = nil, nil, nil, nil, nil, nil
    g.proxy:Hide()
end

local JudgeAll  -- below (Judge defers to it)

-- The restriction's lift: the glows bind the masks they could not bind meanwhile.
local function OnLift()
    if next(live) and ns.UpdateOverlayVisuals then ns.UpdateOverlayVisuals() end
end

-- Build, keep or release a gate for what its entry wants now; true when
-- anything changed. Only out of combat: in combat a gate stays as built (its
-- glows' textures carry its mask, which cannot come off them meanwhile) and
-- the change waits for combat's end.
local function Judge(gkey)
    local w, g = wants[gkey], gates[gkey]
    local ids, include, lo, hi, fmt, unit, filter
    if w then ids, include, lo, hi, fmt, unit, filter = Want(w) end
    if g and g.container and ids == g.ids and lo == g.lo and hi == g.hi then return false end
    if InCombatLockdown() then
        if ids or (g and g.container) then ns.CombatQueue.Defer("CDMBarGlowStackGates", JudgeAll) end
        return false
    end
    local changed = false
    if g and g.container then
        Release(g)
        changed = true
    end
    if not ids then
        if g and not w then
            spare[#spare + 1] = g.proxy
            gates[gkey] = nil
        end
        return changed
    end
    AK = AK or EllesmereUI.AuraKit
    if not liftHooked then
        liftHooked = true
        AK.OnRestrictionLift(OnLift)
    end
    if not g then
        g = {}
        gates[gkey] = g
    end
    g.sid, g.op, g.n = w.sid, w.op, w.n
    g.ids, g.lo, g.hi = ids, lo, hi
    Build(g, include, fmt, unit, filter)
    return true
end

local function OnNextFrame(self)
    self:Hide()
    local judge, paint = judgeOwed, paintOwed
    judgeOwed, paintOwed = nil, nil
    if judge then JudgeAll() end
    if paint and ns.UpdateOverlayVisuals then ns.UpdateOverlayVisuals() end
end

-- judge: a judge pass on the next frame, else a paint of the glows.
local function NextFrame(judge)
    if judge then judgeOwed = true else paintOwed = true end
    if not nextFrame then
        nextFrame = CreateFrame("Frame")
        nextFrame:Hide()
        nextFrame:SetScript("OnUpdate", OnNextFrame)
    end
    nextFrame:Show()
end

-- quiet: the glows are painted on the next frame instead of now (SetupOverlays,
-- whose own paint may not follow: a new gate's mask must reach the glows while
-- it can be bound).
JudgeAll = function(quiet)
    local changed = false
    for gkey in pairs(gates) do
        if not wants[gkey] and Judge(gkey) then changed = true end
    end
    for gkey in pairs(wants) do
        if Judge(gkey) then changed = true end
    end
    if not changed then return end
    wipe(live)
    for _, g in pairs(gates) do
        if g.container and g.mask then
            local byOp = live[g.sid]
            if not byOp then byOp = {}; live[g.sid] = byOp end
            local byN = byOp[g.op]
            if not byN then byN = {}; byOp[g.op] = byN end
            byN[g.n] = g.mask
        end
    end
    if quiet then
        NextFrame(false)
    elseif ns.UpdateOverlayVisuals then
        ns.UpdateOverlayVisuals()
    end
end

-- A loading screen or /euidev changed whether a count can hide.
local function OnHideEdge()
    JudgeAll()
end

local function Watch(on)
    on = on and true or nil
    if watching == on then return end
    watching = on
    if ns.CdmHideWatch then ns.CdmHideWatch("barGlowStackGate", on and OnHideEdge or nil) end
end

-- SetupOverlays (and with nil while Bar Glows is off) and the rebind after a bar
-- change: the bound At Stacks entries (entry.spellID, stackOperator,
-- stackThreshold, read as UpdateOverlayVisuals reads them). keep (the rebind): an
-- entry not in the list stays wanted.
function ns.BarGlowStackGate_Set(list, keep)
    local n = list and #list or 0
    if n == 0 and not next(wants) and not next(gates) then return end
    for i = 1, n do
        local e = list[i]
        local sid = tonumber(e.spellID)
        if sid and sid > 0 then
            local th = tonumber(e.stackThreshold) or 2
            local op = e.stackOperator or "gte"
            local gkey = sid .. ":" .. op .. ":" .. th
            local w = wants[gkey]
            if not w then
                w = {}
                wants[gkey] = w
            end
            w.sid, w.op, w.n, w.seen = sid, op, th, true
        end
    end
    for gkey, w in pairs(wants) do
        if w.seen then w.seen = nil elseif not keep then wants[gkey] = nil end
    end
    Watch(next(wants) ~= nil)
    JudgeAll(true)
end

-- UpdateOverlayVisuals, on every pass of an At Stacks glow: the mask of the
-- game's gate for this spell and comparison, or nil (the plain read).
function ns.BarGlowStackGateMask(sid, op, n)
    local byOp = live[sid]
    if not byOp then return nil end
    local byN = byOp[op]
    return byN and byN[n] or nil
end

-- Whether a gate's mask may go on or come off textures now (UpdateOverlayVisuals,
-- once per pass with a gate): not while auras are restricted.
function ns.BarGlowStackGateCanBind()
    return AK ~= nil and not AK.AurasRestricted()
end

-- ns.MarkCDMSpellCacheDirty (talents, spec, a learned spell): every gate's ids
-- are read again, once, on the next frame.
function ns.BarGlowStackGate_SpellsChanged()
    if not next(wants) then return end
    idsGen = idsGen + 1
    NextFrame(true)
end
