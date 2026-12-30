if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Profiles_Compare_Map.lua
--
--  Compare Profiles: where the elements of both profiles sit, in Edit
--  Layout.
--  Loads after EUI_Profiles_Compare_Import.lua; reads ns._compareInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._compareInternals
-- EUI_Profiles_Compare.lua or an earlier part of it failed to load.
if not I or I.broken then return end
I.broken = true

local L = EllesmereUI.L
local CMP_B, CMP_G, CMP_HEX, CMP_R = I.CMP_B, I.CMP_G, I.CMP_HEX, I.CMP_R
local LiveProfileOf, S, SamePixels, UnderB = I.LiveProfileOf, I.S, I.SamePixels, I.UnderB
local Ghosts, ShortName = I.Ghosts, I.ShortName

-------------------------------------------------------------------------------
--  Unlock Mode while two profiles are compared: a map of the layout with a
--  list of what differs (moved, another size, only in one profile), instead of
--  labels on the live screen. Read only: B's place of every element is worked
--  out from stored data, never by moving a frame.
-------------------------------------------------------------------------------
-- A function of its own for its locals (Ghosts: EUI_Profiles_Compare_Marks.lua)
function Ghosts.Init()
    local bT              -- { a, b = the two models, live = Unlock Mode shows them }
    local ticker, rebuildQueued = nil, false
    local DASH, GAP = 6, 4
    local PIN_TYPES = { mouse = true, partyframe = true, playerframe = true }

    local function Flat(p)
        if type(p) ~= "table" or not p.point then return nil end
        return { point = p.point, relPoint = p.relPoint or p.point,
                 x = tonumber(p.x) or 0, y = tonumber(p.y) or 0 }
    end

    -- Elements a spec layer neither banks nor restores (LayerSkipsKey in
    -- EUI_SpecOverrides_Layers.lua; CDM and Action Bars come from cdmPos/abPos).
    local function LayerSkips(key, elem)
        return key:sub(1, 4) == "TBB_" or key:sub(1, 5) == "TBBG_"
            or (elem and elem.noSpecLayout) and true or false
    end

    -- The stored position of one element: CDM and Action Bars from their raw
    -- position stores, the rest from the element's own load function (its
    -- raw form where it has one, as the layer harvest banks it). layer/base:
    -- the layer that would apply, with the baseline as fallback (nil = the
    -- module stores are live).
    local function PosFor(key, elem, cdm, ab, layer, base)
        local sub, store, bk
        if key:sub(1, 4) == "CDM_" then
            sub, bk = "cdmPos", key:sub(5)
            store = cdm and cdm.cdmBarPositions
        elseif EllesmereUI._abBarKeys and EllesmereUI._abBarKeys[key] then
            sub, bk = "abPos", key
            store = ab and ab.barPositions
        end
        if sub then
            local lp = layer and layer[sub]
            local bp = base and base[sub]
            return Flat((lp and lp[bk]) or (bp and bp[bk]) or (store and store[bk]))
        end
        if layer and not LayerSkips(key, elem) then
            local e = (layer.elems and layer.elems[key]) or (base and base.elems and base.elems[key])
            if e then return Flat(e) end
        end
        local fn = elem and (elem.loadRawPosition or elem.loadPosition)
        if not fn then return nil end
        local ok, p = pcall(fn, key)
        return ok and Flat(p) or nil
    end

    local function CdmBar(prof, bk)
        local bars = prof and prof.cdmBars and prof.cdmBars.bars
        for _, bar in ipairs(bars or {}) do
            if bar.key == bk then return bar end
        end
    end

    -- An Unlock Mode key as B stores it -> as B's copies number it now
    -- (AlignCopy). nil: a bar B no longer has, its number may be another's.
    local function Renumbered(key)
        for _, copy in pairs(S.copies) do
            local r = S.renum[copy]
            for _, pre in ipairs(r and r.prefixes or {}) do
                local id = type(key) == "string" and key:sub(1, #pre) == pre and tonumber(key:sub(#pre + 1))
                if id then return r.map[id] and pre .. r.map[id] end
            end
        end
        return key
    end

    -- A keyed table of B's (links, a layer's elements) under those keys: a
    -- new table, B's own is never written.
    local function Rekey(t, isLinks)
        if type(t) ~= "table" then return t end
        local out = {}
        for key, v in pairs(t) do
            local k = Renumbered(key)
            if k and isLinks and type(v) == "table" and v.target then
                -- the whole link: points, second edge and growth pin too
                local target, copy = Renumbered(v.target), {}
                for f, x in pairs(v) do copy[f] = x end
                copy.target = target
                v = target and copy
            elseif k and isLinks and type(v) == "string" then
                v = Renumbered(v)   -- a width or height match: child -> target
            end
            if k and v then out[k] = v end
        end
        return out
    end

    local function RekeyLayer(layer)
        if type(layer) ~= "table" then return layer end
        local out = {}
        for k, v in pairs(layer) do out[k] = v end
        out.elems, out.anchors = Rekey(layer.elems), Rekey(layer.anchors, true)
        for _, f in ipairs({ "widthMatch", "heightMatch", "widthMatchExtra", "heightMatchExtra" }) do
            out[f] = Rekey(layer[f], true)
        end
        return out
    end

    -- The layout a switch to B would apply: its layer, the base layout, the
    -- links and the size matches, all under the numbers of B's copies.
    -- Fifth: true when that layout is a spec's or condition's own.
    function Ghosts.BLayout()
        local bRoot = S.bRoot
        local Eff = EllesmereUI.SpecOverrides_EffectiveUnlockLayer
        local layer, base
        if Eff then layer, base = Eff(bRoot, S.bGid) end
        local own = layer ~= nil
        if not own then
            -- B was left with a layer live: its module stores hold that layer,
            -- the baseline is what a switch to B would apply now.
            local s = bRoot.specUnlockOverrides
            if s and s.active and type(s.baselineLayout) == "table" then layer = s.baselineLayout end
        end
        -- Links: the layer's, else B's snapshot. No snapshot: a switch would
        -- stamp A's links onto B, so there is nothing to compare (nil).
        layer, base = RekeyLayer(layer), RekeyLayer(base)
        local from = layer and layer.anchors and layer
        if not from and type(bRoot.unlockLayout) == "table" then from = RekeyLayer(bRoot.unlockLayout) end
        if not from then return layer, base end
        return layer, base, from.anchors, { w = from.widthMatch or {}, h = from.heightMatch or {},
            wx = from.widthMatchExtra or {}, hx = from.heightMatchExtra or {} }, own
    end
    function Ghosts.BLinked(bk)
        local _, _, links = Ghosts.BLayout()
        return type(links) == "table" and links["CDM_" .. bk] ~= nil
    end
    -- The stored place of one of B's CDM bars (cdm: B's module profile). From
    -- a layout, third value true, its grow direction comes from there too: a
    -- place is stored at the grow edge.
    function Ghosts.BPos(bk, cdm)
        local layer, base = Ghosts.BLayout()
        local lp, bp = layer and layer.cdmPos, base and base.cdmPos
        local pos = PosFor("CDM_" .. bk, nil, cdm, nil, layer, base)
        if not (lp and lp[bk] or bp and bp[bk]) then return pos end
        local g = layer and layer.cdmPos and layer.cdmGrow and layer.cdmGrow[bk]
        if g == nil and bp and base.cdmGrow then g = base.cdmGrow[bk] end
        return pos, g, true
    end

    ---------------------------------------------------------------------------
    --  The model: where every element sits in one profile, solved from stored
    --  data alone (sizes, places, link chains), the same way for A and for B.
    --  Only the two models are compared, so what neither knows cancels out.
    ---------------------------------------------------------------------------
    local TOL = 5            -- an edge or centre within this has not moved
    local POINTS = { TOPLEFT = { 0, 1 }, TOP = { 0.5, 1 }, TOPRIGHT = { 1, 1 },
        LEFT = { 0, 0.5 }, CENTER = { 0.5, 0.5 }, RIGHT = { 1, 0.5 },
        BOTTOMLEFT = { 0, 0 }, BOTTOM = { 0.5, 0 }, BOTTOMRIGHT = { 1, 0 } }
    -- getSize reads the live frame: under B it still tells A's size.
    local LIVE_SIZE = { EMT_MythicTimer = true, EQT_Tracker = true, RF_HealerMana = true, RF_PlayerGroup = true,
        ECHAT_BNToast = true, ECHAT_MainChat = true, EDM_CombatTimer = true, classPower = true,
        EUI_BattleRes = true, EUI_FPS = true, EUI_SecondaryStats = true, EABR_RaidBuffOverview = true, EUI_ThreatMeter = true }

    local function Num(v)
        return not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v == v
    end

    -- An element's frame rect on screen, UIParent units, inside its insets;
    -- nil while it has none or it cannot be read. Second value: its scale.
    local function RealRect(key, elem)
        local ok, f = pcall(elem.getFrame or tostring, key)
        if not (ok and type(f) == "table" and f.GetLeft) then return nil end
        local ok2, l, b, w, h, s = pcall(function()
            return f:GetLeft(), f:GetBottom(), f:GetWidth(), f:GetHeight(), f:GetEffectiveScale()
        end)
        if not (ok2 and Num(s) and s > 0) then return nil end
        local r = s / UIParent:GetEffectiveScale()
        if not (Num(l) and Num(b) and Num(w) and Num(h)) or w < 2 or h < 2 then return nil, r end
        if elem.getInsets then
            local ok3, il, ir, it, ib = pcall(elem.getInsets, key)
            if ok3 and Num(il) then
                il, ir, it, ib = il, ir or 0, it or 0, ib or 0
                l, b, w, h = l + il, b + ib, w - il - ir, h - it - ib
            end
        end
        return { l = l * r, b = b * r, w = w * r, h = h * r }, r
    end

    -- B's tracking bar links: per spec, beside the bars (tbbUnlockLinks); the
    -- layout's own entries for them are leftovers of another spec. The layout
    -- holds the links other elements have TO a tracking bar as every spec shares
    -- them; this spec's own ends (tbbLinkEnds: another bar, or released) replace
    -- them as TakeEnds does (EUI_CDM_BuffBarStore.lua), unless a layout of its
    -- own applies (own). A released element stands at the baseline layout's place.
    local function LinkEnds(t, spec, own)
        local s = S.bRoot.specUnlockOverrides
        local elems = type(s) == "table" and s.baselineLayout and Rekey(s.baselineLayout.elems) or {}
        for child, e in pairs(not own and spec.tbbLinkEnds or {}) do
            local key = Renumbered(child)
            local link = key and t.anchors[key]
            if link and e.link and link.target == e.link.target then
                local copy = {}
                for f, x in pairs(link) do copy[f] = x end
                copy.target = e.own
                t.anchors[key] = e.own and copy or nil
                if not e.own then t.free[key] = Flat(elems[key]) end
            end
        end
    end
    local function TbbLinks(t, ownLayout)
        local ns = EllesmereUI._ModuleNS and EllesmereUI._ModuleNS["EllesmereUICooldownManager"]
        local sk = I.SpecKeyB(ns)
        local spec = sk and S.spellB and S.spellB[sk]
        if type(spec) ~= "table" then return end
        local own = spec.tbbUnlockLinks
        for field, src in pairs(type(own) == "table" and { anchors = "anchors", w = "wm", h = "hm", wx = "wmx", hx = "hmx" } or {}) do
            local out = {}
            for k, v in pairs(t[field]) do
                if not tostring(k):find("^TBB_%d+$") then out[k] = v end
            end
            for slot, v in pairs(own[src] or {}) do out["TBB_" .. slot] = v end
            t[field] = out
        end
        LinkEnds(t, spec, ownLayout)
    end

    -- Whether model b, kept from before, still fits a, read now: an estimate
    -- was measured against the frame A had then, and the game sizes that one
    -- (a buff bar by its buffs).
    local function StillFits(b, a)
        for key, size in pairs(b.size) do
            if size and size.est then
                local was, is = b.ref.real[key], a.real[key]
                if (was == nil) ~= (is == nil) then return false end
                if was and (math.abs(was.w - is.w) > 1 or math.abs(was.h - is.h) > 1) then return false end
            end
        end
        return true
    end

    -- The width or height (axis "w" / "h") of an element in model t: its own,
    -- or its match target's with both borders' reach and the extra pixels.
    local function SizeOf(t, key, axis, busy)
        local own = t.size[key]
        if own == nil then
            local elem = t.elems[key]
            own = false
            if elem and elem.getSize and not t.away[key] then
                local ok, w, h = pcall(elem.getSize, key)
                local r = t.scale[key] or t.ratio[key] or 1
                if ok and Num(w) and Num(h) and w > 0 and h > 0 then
                    own = { w = w * r, h = h * r, est = LIVE_SIZE[key] }
                end
            end
            t.size[key] = own
        end
        local target, other = t[axis][key], axis == "w" and "h" or "w"
        -- Square icons: a match on one side sizes the other with it.
        if not target and own and own[other] > 0 and t[other][key] and t.elems[key] and t.elems[key].linkedDimensions then
            local v, est = SizeOf(t, key, other, busy)
            return own[axis] * v / own[other], est
        end
        if not target or (busy and busy[key]) then return own and own[axis], own and own.est end
        busy = busy or {}
        busy[key] = true
        local v, est = SizeOf(t, target, axis, busy)
        busy[key] = nil
        if not v then return own and own[axis], own and own.est end
        local function Pad(k)
            local e = t.elems[k]
            if not (e and e.getMatchPad) then return 0 end
            local ok, pw, ph = pcall(e.getMatchPad, k)
            local p = axis == "w" and pw or ph
            return ok and Num(p) and p > 0 and p or 0
        end
        local px = EllesmereUI.PP and EllesmereUI.PP.mult or 1
        return math.max(1, v + Pad(target) - Pad(key) + (tonumber(t[axis .. "x"][key]) or 0) * px), est
    end

    -- The growth direction a pin was stored for (GetBarGrowDirActual).
    local function GrowOf(t, key)
        if key:sub(1, 4) == "CDM_" then
            local bar = CdmBar(t.cdm, key:sub(5))
            return bar and bar.growDirection
        end
        local s = EllesmereUI._abBarKeys and EllesmereUI._abBarKeys[key] and t.ab and t.ab.bars and t.ab.bars[key]
        return s and (s.growDirection or "up"):upper()
    end

    -- True for a tracking bar this spec lacks (it has no size then) and a group
    -- without a bar here, unless Shift Elements If No Bars keeps its place. One
    -- whose mover its group hides still has its frame.
    local function NoTracking(key, elem, hidden)
        if key:find("^TBB_") then
            local ok, w = pcall(elem.getSize or tostring, key)
            return not (ok and Num(w) and w > 0) or nil
        end
        local ns = EllesmereUI._ModuleNS and EllesmereUI._ModuleNS["EllesmereUICooldownManager"]
        local ok, e = pcall(ns and ns.TBBGlobalGroup or type, key:sub(6))
        local shift = ok and type(e) == "table" and e.shiftNoBar
        return hidden and shift ~= "Up" and shift ~= "Down" or nil
    end

    -- Elements that hand out no frame, so nothing hangs on them: one its module
    -- says is off, a tracking bar or group this spec lacks, a Cooldown Manager
    -- bar at the cursor, on the party frame or on the player frame.
    local function NoFrame(t, key)
        if t.off[key] or t.away[key] then return true end
        return not (t.elems[key] or t.listed[key] or key:find("^SCREEN_"))
    end

    -- The Override Anchors that hold for the spec in profile root (ActiveGidFor,
    -- EUI_UnlockMode_Positions.lua): the first group with the spec and one for the
    -- element. None under a layout of the group's own. name: a stored key as the
    -- profile's copies number it now.
    local function OverAnchors(root, name)
        local out, groups = {}, root and root.specOverrideGroups or {}
        local id = EllesmereUI.SpecOverrides_CurrentSpecID and EllesmereUI.SpecOverrides_CurrentSpecID()
        local function In(sid, list)
            for _, g in ipairs(list) do
                for _, s in ipairs(g.specs or {}) do if s == sid then return g end end
            end
        end
        if EllesmereUI.IS_FOREVER then id = EllesmereUI.SpecFor(EllesmereUI._specID, In, groups) or id end
        for key, byGroup in pairs(root and root.unlockOverrideAnchors or {}) do
            local has = {}
            for _, g in ipairs(groups) do if byGroup[g.id] then has[#has + 1] = g end end
            local g = In(id, has)
            local o = g and byGroup[g.id]
            local target = type(o) == "table" and o.target and name(o.target)
            if target then out[key] = { target = target, side = o.side, offsetX = o.offsetX, offsetY = o.offsetY } end
        end
        return out
    end

    -- An element's rect in model t: { l, b, w, h, est, over }, UIParent units from
    -- its bottom left. over: an Override Anchor holds it or what it hangs on.
    -- nil, why: "default" (no stored place), "unknown" (its
    -- link leads nowhere or round in a circle). The steps and their order are
    -- UM.ApplyAnchorPosition's (EUI_UnlockMode_Positions.lua), PA.Center's and
    -- _TryFallbackAnchor's: a change there belongs here too.
    -- The rect is what shows; an element with insets is placed by its frame's
    -- box round it, and only the linked side of such a target is what shows.
    local function Solve(t, key, busy)
        if t.rect[key] ~= nil then return t.rect[key] or nil, t.why[key] end
        local uw, uh = UIParent:GetWidth(), UIParent:GetHeight()
        if key == "SCREEN_LEFT" then return { l = -1, b = 0, w = 1, h = uh }
        elseif key == "SCREEN_RIGHT" then return { l = uw, b = 0, w = 1, h = uh }
        elseif key == "SCREEN_TOP" then return { l = 0, b = uh, w = uw, h = 1 }
        elseif key == "SCREEN_BOTTOM" then return { l = 0, b = -1, w = uw, h = 1 } end
        local none = { 0, 0, 0, 0 }
        busy = busy or {}
        if busy[key] then return nil, "unknown" end
        local elem = t.elems[key]
        local function Done(rect, why)
            t.rect[key], t.why[key] = rect or false, why
            return rect, why
        end
        if not elem and not t.listed[key] then return nil, "unknown" end
        local w, e1 = SizeOf(t, key, "w")
        local h, e2 = SizeOf(t, key, "h")
        local est = e1 or e2 or nil
        if not (w and h) then w, h, est = 100, 30, true end
        local il, ir, it, ib = unpack(t.ins[key] or none)
        w, h = w + il + ir, h + it + ib
        local over = t.over[key]
        if over and NoFrame(t, over.target) then over, t.over[key] = nil, nil end
        local held = over ~= nil or nil
        local function Shown(l, b)
            return Done({ l = l + il, b = b + ib, w = w - il - ir, h = h - it - ib, est = est, over = held })
        end
        local link = not (elem and elem.ownsPosition) and t.anchors[key]
        -- The fallback link takes over from a target this spec does not have. With
        -- no frame there either, or none at a target without one, the element
        -- stands at its own place (UnlockAnchorPlaces, EUI_UnlockMode.lua).
        local fb = link and link.fallback
        fb = fb and fb.target and link.target and (NoFrame(t, link.target)
            or not t.shown[link.target] and not link.target:find("^TBB")) and EllesmereUI.EligibleFallbackTarget
            and EllesmereUI.EligibleFallbackTarget(link.target) and fb or nil
        -- An Override Anchor takes the place of both, by the fallback's own rules.
        if over then link, fb = over, over end
        if not (link and link.target) or NoFrame(t, (fb or link).target) then
            local p = t.free[key] or t.pos[key]
            if not p then return Done(nil, "default") end
            local a, r = POINTS[p.point] or POINTS.CENTER, POINTS[p.relPoint] or POINTS.CENTER
            return Shown(r[1] * uw + p.x - a[1] * w, r[2] * uh + p.y - a[2] * h)
        end
        local target, side, ox, oy = link.target, link.side, tonumber(link.offsetX) or 0, tonumber(link.offsetY) or 0
        if fb then target, side, ox, oy = fb.target, fb.side, tonumber(fb.offsetX) or 0, tonumber(fb.offsetY) or 0 end
        busy[key] = true
        local tr = Solve(t, target, busy)
        busy[key] = nil
        -- Inside a circle: every member is told by its own walk.
        if not tr then return nil, "unknown" end
        est, held = est or tr.est, held or tr.over
        local ti = t.ins[target] or none
        local tL, tR, tT, tB = tr.l - ti[1], tr.l + tr.w + ti[2], tr.b + tr.h + ti[3], tr.b - ti[4]
        local tCX, tCY = (tL + tR) / 2, (tT + tB) / 2
        if over then -- flush with the target's frame
        elseif side == "LEFT" then tL = tr.l elseif side == "RIGHT" then tR = tr.l + tr.w
        elseif side == "TOP" then tT = tr.b + tr.h elseif side == "BOTTOM" then tB = tr.b end
        local cx, cy = tCX + ox, tCY + oy
        if link.mode == "POINT" and not fb then
            local sp, tp = POINTS[link.sourcePoint], POINTS[link.targetPoint]
            if not (sp and tp) then return Done(nil, "unknown") end
            -- What hangs below a frame counts here (the boss cast bars); below
            -- a target with insets it does not: its edge is the art's.
            local down, low = t.extra[key] or 0, not t.ins[target] and t.extra[target] or 0
            cx = tr.l + tr.w * tp[1] + ox - (-w / 2 + il + (w - il - ir) * sp[1])
            cy = tr.b - low + (tr.h + low) * tp[2] + oy - (-h / 2 + ib - down + (h - it - ib + down) * sp[2])
        elseif side == "LEFT" then cx = tL + ox - w / 2
        elseif side == "RIGHT" then cx = tR + ox + w / 2
        elseif side == "TOP" then cy = tT + oy + h / 2
        elseif side == "BOTTOM" then cy = tB + oy - h / 2 end
        if fb then
            -- A bar that grows from an edge keeps that edge, not its centre.
            local grow, free = GrowOf(t, key), side ~= "LEFT" and side ~= "RIGHT"
            if free and (grow == "RIGHT" or grow == "LEFT") then cx = cx + (grow == "RIGHT" and w or -w) / 2
            elseif side ~= "TOP" and side ~= "BOTTOM" and (grow == "UP" or grow == "DOWN") then cy = cy + (grow == "UP" and h or -h) / 2 end
            return Shown(cx - w / 2, cy - h / 2)
        end
        -- The growth-edge pin: that edge keeps its distance to the target's.
        local gd = link.refFor
        if gd and gd ~= "CENTER" and link.mode ~= "POINT" and link.offsetX and link.offsetY and GrowOf(t, key) == gd then
            if gd == "LEFT" or gd == "RIGHT" then
                local ref = link.refX == "LEFT" and tL or link.refX == "RIGHT" and tR or tCX
                cx = ref + (link.edgeOffX or 0) + (gd == "RIGHT" and w / 2 or -w / 2)
            else
                local ref = link.refY == "TOP" and tT or link.refY == "BOTTOM" and tB or tCY
                cy = ref + (link.edgeOffY or 0) + (gd == "UP" and h / 2 or -h / 2)
            end
        end
        -- The second anchor: a screen edge that holds one axis.
        local edge = link.edge
        local er = type(edge) == "table" and edge.key and tostring(edge.key):find("^SCREEN_") and Solve(t, edge.key)
        if er then
            local off = edge.offset or 0
            if edge.key == "SCREEN_LEFT" or edge.key == "SCREEN_RIGHT" then
                cx = edge.side == "RIGHT" and er.l + er.w + off + w / 2 or er.l + off - w / 2
            else
                cy = edge.side == "TOP" and er.b + er.h + off + h / 2 or er.b + off - h / 2
            end
        end
        return Shown(cx - w / 2, cy - h / 2)
    end

    -- An estimated size counts only as the difference between A and B: A has
    -- its frame's real size, B that plus what the two estimates differ by.
    local function Calibrate(t, key, size)
        local ref = t.ref or t
        local real = ref.real[key]
        if not t.ref then t.guess[key] = size end
        local guess = ref.guess[key]
        if not (real and guess) then return size end
        return { w = math.max(1, real.w + size.w - guess.w), h = math.max(1, real.h + size.h - guess.h), est = size.est }
    end

    -- Fills model t from the profile in use now: for B this runs in UnderB.
    local function Read(t, layer, base)
        local stored, place, own, off = {}, {}, {}, t.off
        -- place: a bar that sits at a screen edge or fills an axis, wherever its position says
        local function At(key, elem)
            local p = PosFor(key, not own[key] and elem or nil, t.cdm, t.ab, layer, base)
            if place[key] then return place[key](p or nil) end
            return p or stored[key] or false
        end
        for _, fn in pairs(EllesmereUI._compareUnlockElements or {}) do
            local ok, list = pcall(fn)
            for _, e in ipairs(ok and type(list) == "table" and list or {}) do
                if type(e) == "table" and type(e.key) == "string" then
                    off[e.key], own[e.key], place[e.key], t.scale[e.key] = e.off, e.own, e.place, e.scale
                    if not e.off and Num(e.w) and Num(e.h) and e.w > 0 and e.h > 0 then
                        t.listed[e.key], t.label[e.key], t.ins[e.key] = true, e.label, e.ins
                        local size = { w = e.w, h = e.h, est = e.est }
                        t.size[e.key] = e.est and Calibrate(t, e.key, size) or size
                    end
                    if e.point and (e.own or not t.elems[e.key]) then
                        stored[e.key] = { point = e.point, relPoint = e.relPoint or e.point, x = e.x or 0, y = e.y or 0 }
                    end
                end
            end
        end
        -- Main chat stores its size; its module has no line for Compare.
        local chat = _G._ECHAT_DB and _G._ECHAT_DB.profile and _G._ECHAT_DB.profile.chat
        local cs = chat and chat.chatSize
        if cs and Num(cs.w) and Num(cs.h) then t.size.ECHAT_MainChat = { w = cs.w, h = cs.h } end
        for key, elem in pairs(t.elems) do
            if type(key) == "string" then
                local hidden, pinned = false, false
                if key:sub(1, 4) == "CDM_" then
                    -- The element reads A's bar cache: the bar list instead.
                    local bar = CdmBar(t.cdm, key:sub(5))
                    hidden = not bar or bar.enabled == false or bar.isGhostBar
                    local at = bar and bar.anchorTo
                    pinned = type(at) == "string" and (PIN_TYPES[at] or at:sub(1, 4) == "erb_")
                    t.away[key] = PIN_TYPES[at] or nil
                else
                    if elem.isHidden then
                        local ok, v = pcall(elem.isHidden, key)
                        hidden = ok and v
                    end
                    if elem.isAnchored then
                        local ok, v = pcall(elem.isAnchored, key)
                        pinned = ok and v
                    end
                    if key:find("^TBBG?_") then t.away[key] = NoTracking(key, elem, hidden) end
                end
                -- An element that answers from A's cached settings: its module's line counts.
                if own[key] and t.listed[key] then hidden = false end
                t.shown[key] = not (hidden or off[key]) or nil
                -- The frame's box round what shows, and what hangs below it.
                local k = t.scale[key] or t.ratio[key] or 1
                if elem.getInsets and not t.ins[key] then
                    local ok, l, r, top, b = pcall(elem.getInsets, key)
                    if ok and Num(l) then t.ins[key] = { l * k, (r or 0) * k, (top or 0) * k, (b or 0) * k } end
                end
                if elem.getBottomExtra then
                    local ok, down = pcall(elem.getBottomExtra, key)
                    if ok and Num(down) then t.extra[key] = down * k end
                end
                t.pinned[key] = pinned and true or nil
                t.pos[key] = At(key, elem)
            end
        end
        for key in pairs(t.listed) do
            if not t.elems[key] then
                t.shown[key] = true
                t.pos[key] = At(key)
            end
        end
        for key in pairs(t.shown) do
            local rect, why = nil, "pinned"
            if not t.pinned[key] then rect, why = Solve(t, key) else t.over[key] = nil end
            if not rect then t.rect[key], t.why[key] = false, why end
        end
    end

    local function NewModel(cdm, ab)
        return { cdm = cdm, ab = ab, elems = EllesmereUI._unlockRegisteredElements or {}, ratio = {}, real = {}, guess = {},
            over = {}, off = {}, away = {}, free = {}, scale = {}, ins = {}, extra = {}, size = {}, pos = {}, shown = {}, pinned = {}, listed = {}, label = {}, rect = {}, why = {} }
    end

    local function ModelA()
        local db = EllesmereUIDB or {}
        local t = NewModel(LiveProfileOf("EllesmereUICooldownManager"), LiveProfileOf("EllesmereUIActionBars"))
        t.anchors, t.w, t.h = db.unlockAnchors or {}, db.unlockWidthMatch or {}, db.unlockHeightMatch or {}
        t.wx, t.hx = db.unlockWidthMatchExtra or {}, db.unlockHeightMatchExtra or {}
        if not (EllesmereUI.SpecOverrides_UnlockActive and EllesmereUI.SpecOverrides_UnlockActive()) then
            t.over = OverAnchors(EllesmereUI.CompareProfileRoot(), function(key) return key end)
        end
        for key, elem in pairs(t.elems) do
            local hid = false
            if elem.isHidden then
                local ok, v = pcall(elem.isHidden, key)
                hid = ok and v
            end
            if type(key) == "string" and not hid then t.real[key], t.ratio[key] = RealRect(key, elem) end
        end
        Read(t)
        return t
    end

    -- ratio: the frames' scales, read from A's, where a module does not tell B's.
    local function ModelB(a)
        if not (S.active and S.bRoot) then return nil end
        local layer, base, links, match, own = Ghosts.BLayout()
        local t = NewModel(S.copies["EllesmereUICooldownManager"], S.copies["EllesmereUIActionBars"])
        t.ratio, t.ref = a.ratio, a
        -- No snapshot: a switch would stamp A's links and matches onto B.
        t.anchors = type(links) == "table" and links or a.anchors
        t.w, t.h, t.wx, t.hx = a.w, a.h, a.wx, a.hx
        if match then t.w, t.h, t.wx, t.hx = match.w, match.h, match.wx, match.hx end
        if type(links) == "table" then TbbLinks(t, own) end
        if not own then t.over = OverAnchors(S.bRoot, Renumbered) end
        return UnderB(Read, t, layer, base) and t or nil
    end

    local function SameLink(a, b)
        a, b = a and a.target and a, b and b.target and b
        if not a or not b then return not a and not b end
        local ea, eb = a.edge or {}, b.edge or {}
        return a.target == b.target and a.mode == b.mode and a.side == b.side
            and a.sourcePoint == b.sourcePoint and a.targetPoint == b.targetPoint
            and ea.key == eb.key and ea.side == eb.side
            and SamePixels(tonumber(a.offsetX) or 0, tonumber(b.offsetX) or 0)
            and SamePixels(tonumber(a.offsetY) or 0, tonumber(b.offsetY) or 0) and true or false
    end

    local function Label(key)
        local e = bT and (bT.a.label[key] or bT.b.label[key])
        if e then return EllesmereUI.L(e) end
        local ok, s = pcall(EllesmereUI.GetBarLabel or tostring, key)
        return ok and s and EllesmereUI.L(s) or tostring(key)
    end

    -- Neither an edge nor the centre stays within TOL on this axis.
    local function AxisMoved(a, aw, b, bw)
        local d = math.min(math.abs(b - a), math.abs(b + bw - a - aw), math.abs(b + bw / 2 - a - aw / 2))
        return d > TOL + 0.01
    end

    local function SizeDiffers(a, b)
        local tol = (a.est or b.est) and TOL or 1.5
        return math.abs(a.w - b.w) > tol or math.abs(a.h - b.h) > tol
    end

    -- Every element of A or B with what is different about it. kind: "moved",
    -- "size", "a" / "b" (only there), "anchor" (same place, other link; not
    -- counted), nil (the same). ra / rb: the rects to draw. now: A's real
    -- rects as they stand (a drag in Unlock Mode moves A, never B).
    local function Classify(now)
        local a, b, items = bT.a, bT.b, {}
        local seen = {}
        local function One(key)
            if seen[key] then return end
            seen[key] = true
            local inA, inB = a.shown[key], b.shown[key]
            if not (inA or inB) or (a.pinned[key] and b.pinned[key]) then return end
            local it = { key = key, label = Label(key), la = a.over[key] or a.anchors[key], lb = b.over[key] or b.anchors[key] }
            local ma, mb, real = a.rect[key] or nil, b.rect[key] or nil, a.real[key]
            -- Unlock Mode takes an Override Anchor back while it is open: the model's place
            if ma and ma.over then real = nil end
            it.est = mb and mb.est or nil
            it.ra = inA and (real or ma) or nil
            if ma and mb and real then
                it.rb = { l = real.l + mb.l - ma.l, b = real.b + mb.b - ma.b,
                    w = math.max(1, real.w + mb.w - ma.w), h = math.max(1, real.h + mb.h - ma.h) }
            else
                it.rb = mb
            end
            local cur = now and now[key]
            if cur and real and inA then
                it.ra = cur
                if ma then
                    ma = { l = ma.l + cur.l - real.l, b = ma.b + cur.b - real.b, est = ma.est,
                        w = ma.w + cur.w - real.w, h = ma.h + cur.h - real.h }
                end
                if now.links then it.la = now.links[key] end
            end
            if not inB then it.kind, it.rb = "a", nil
            elseif not inA then it.kind = "b"; it.why = not mb and b.why[key] or nil
            else
                local wa, wb = not ma and a.why[key] or nil, not mb and b.why[key] or nil
                local other = not SameLink(it.la, it.lb)
                local pa, pb = ma or it.ra, mb
                if wa ~= wb and (wb or not pa) then
                    it.kind, it.why = "moved", wb
                    if wb then it.rb = nil end
                elseif pa and pb then
                    -- What Unlock Mode cannot resize sizes itself (the FPS Counter by its
                    -- text): only a size match can be the user's edit there.
                    local e = a.elems[key]
                    local own = e and e.noResize and not (a.w[key] or a.h[key]) and a.rect[key]
                    if SizeDiffers(own or pa, pb) then it.sized = true end
                    if AxisMoved(pa.l, pa.w, pb.l, pb.w) or AxisMoved(pa.b, pa.h, pb.b, pb.h) then
                        it.kind = "moved"
                        local dx, dy = pb.l + pb.w / 2 - pa.l - pa.w / 2, pb.b + pb.h / 2 - pa.b - pa.h / 2
                        it.dist = math.floor(math.sqrt(dx * dx + dy * dy) + 0.5)
                    elseif it.sized then it.kind = "size"
                    elseif other then it.kind = "anchor" end
                else
                    -- No place in either: the sizes and the link are left.
                    local sa, sb = a.size[key], b.size[key]
                    if sa and sb and SizeDiffers(sa, sb) then it.kind = "size"
                    elseif other then it.kind = "moved"; it.why = wb; it.rb = nil end
                end
            end
            items[#items + 1], items[key] = it, it
        end
        for key in pairs(a.shown) do One(key) end
        for key in pairs(b.shown) do One(key) end
        -- Two of the same name (a Focus Cast Bar of Unit Frames and of Mythic+)
        -- say whose they are.
        local named = {}
        for _, it in ipairs(items) do named[it.label] = (named[it.label] or 0) + 1 end
        for _, it in ipairs(items) do
            local e = named[it.label] > 1 and a.elems[it.key]
            if e and e.group then it.label = it.label .. " (" .. L(e.group) .. ")" end
        end
        table.sort(items, function(x, y)
            if x.label ~= y.label then return x.label < y.label end
            return x.key < y.key
        end)
        return items
    end

    -- Moved elements that hang on each other in B share it.head: the one that
    -- moved furthest, among equals the one the others hang on.
    local function Chain(items)
        local root = {}
        for _, it in ipairs(items) do
            if it.kind == "moved" and it.rb then
                local top, depth, seen = it, 0, {}
                while not seen[top.key] do
                    seen[top.key] = true
                    local up = top.lb and top.lb.target and items[top.lb.target]
                    if not (up and up.kind == "moved" and up.rb) then break end
                    top, depth = up, depth + 1
                end
                it.depth, it.top = depth, top.key
                local h = root[top.key]
                if not h or (it.dist or 0) > (h.dist or 0) + 1
                    or (math.abs((it.dist or 0) - (h.dist or 0)) <= 1 and depth < h.depth) then
                    root[top.key] = it
                end
            end
        end
        for _, it in ipairs(items) do
            local h = it.top and root[it.top]
            if h then
                it.head = h
                h.group = h.group or {}
                h.group[#h.group + 1] = it
            end
        end
        return items
    end

    -- Both models. old: models read before, whose elements keep what they had:
    -- the sidebar's (Ghosts.last), so the map opens with the number it says
    -- (Unlock Mode itself changes some live sizes), or this session's, so a
    -- late element joins without moving the rest. Once Edit Layout was open
    -- (edited) A's frames as they stood before it stay the reference too.
    local function Build(old)
        bT = nil
        if not (S.active and S.bRoot) then return end
        -- B's copies were numbered anew or rebuilt since (a restart too): B is
        -- read anew, and only what an edit is measured against stays.
        local sameB = old and old.gen == S.copyGen
        if old and not sameB and not old.edited then old = nil end
        local a = ModelA()
        a.anchors = old and old.a.anchors or EllesmereUI.Lite.DeepCopy(a.anchors)
        local b = ModelB(a)
        if not b then return end
        for side, t in pairs(old and { a = a, b = sameB and b or nil } or {}) do
            local from = old[side]
            for key in pairs(from.pos) do
                for _, f in ipairs({ "rect", "why", "size", "shown", "pinned", "listed", "label" }) do t[f][key] = from[f][key] end
                if side == "a" and old.edited then t.real[key] = from.real[key] end
            end
        end
        bT = { a = a, b = b, gen = S.copyGen, edited = old and old.edited, live = old and old.live }
    end

    -- One physical pixel in the frame's own units.
    local function Px(f)
        local mult = EllesmereUI.PP and EllesmereUI.PP.mult or 1
        local fs = f:GetEffectiveScale()
        return (fs and fs > 0) and mult * UIParent:GetEffectiveScale() / fs or mult
    end

    local function Dash(g, n, x, y, w, h)
        local t = g._dash[n]
        if not t then
            t = g:CreateTexture(nil, "OVERLAY")
            t:SetColorTexture(CMP_R, CMP_G, CMP_B, 0.95)
            g._dash[n] = t
        end
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", g, "TOPLEFT", x, -y)
        t:SetSize(w, h)
        t:Show()
    end

    -- The ghost's frame: dashed, or solid while the view shows only B
    -- (solid nil: as it was).
    local function Dashes(g, w, h, solid)
        local px = Px(g)
        if solid == nil then solid = g._solid or false end
        if g._dw == w and g._dh == h and g._dpx == px and g._solid == solid then return end
        g._dw, g._dh, g._dpx, g._solid = w, h, px, solid
        local n, step, len = 0, (DASH + GAP) * px, DASH * px
        if solid then len = math.max(w, h); step = len end
        local x = 0
        while x < w do
            local l = math.min(len, w - x)
            n = n + 1; Dash(g, n, x, 0, l, px)
            n = n + 1; Dash(g, n, x, h - px, l, px)
            x = x + step
        end
        local y = px
        while y < h - px do
            local l = math.min(len, h - px - y)
            n = n + 1; Dash(g, n, 0, y, px, l)
            n = n + 1; Dash(g, n, w - px, y, px, l)
            y = y + step
        end
        for i = n + 1, #g._dash do g._dash[i]:Hide() end
    end

    ---------------------------------------------------------------------------
    --  The map: every element's box where it stands on the screen, over a calm
    --  ground, with a small window that lists the differences. A child of the
    --  Unlock Mode frame, so combat and closing hide it too. The movers are put
    --  away as Shift+Right Click does (_tempHidden, honoured by every sync and
    --  lifted by the next open), so nothing under the map can be clicked.
    ---------------------------------------------------------------------------
    local Map = { boxes = {}, rows = {}, lines = {}, leads = {}, rings = {}, z = 1, k = 1, alpha = 1 }
    local bar, screenFrame
    -- mode: a / both / b; open: the unfolded section; size: "Size only" is
    -- unfolded (nil: only while nothing moved); sel: an element's key; edit:
    -- the map is away for the normal Unlock Mode, only: with just that mover;
    -- fold: the window is collapsed
    local view = { mode = "both", edit = false, only = false, fold = false }
    Map.view = view
    local SECTIONS = { "place", "a", "b", "anchor" }
    local SEC_OF = { moved = "place", size = "place", a = "a", b = "b", anchor = "anchor" }
    local LIST_W, ROW_H, HEAD_H, FOOT_H, GLIDE = 264, 20, 30, 36, 0.4

    -- The top bar's filter rule, on the name as shown or untranslated.
    function Map.Keeps(it)
        local Keeps = EllesmereUI._unlockFilter.Keeps
        if Keeps(view.words, it.label) then return true end
        local ok, plain = pcall(EllesmereUI.GetBarLabel or tostring, it.key)
        return Keeps(view.words, bT.a.label[it.key] or bT.b.label[it.key] or ok and plain or "")
    end

    -- The items, their sections and the order < > steps through. A chain stays
    -- while one of its members passes the filter.
    -- A's frames settle after the open (shifts taken back, late icons), so
    -- until the first edit they are read anew; from then on what they moved
    -- by counts as the user's.
    function Map.Collect()
        local now = bT.edited and { links = EllesmereUIDB and EllesmereUIDB.unlockAnchors or {} } or nil
        local into = now or bT.a.real
        for key in pairs(bT.a.real) do into[key] = RealRect(key, bT.a.elems[key] or {}) or into[key] end
        local items = Chain(Classify(now))
        local sec, all = {}, 0
        for k in pairs(SEC_OF) do sec[k] = { n = 0 } end
        for _, it in ipairs(items) do
            local keep = Map.Keeps(it)
            for _, g in ipairs(it.head and it.head.group or {}) do keep = keep or Map.Keeps(g) end
            it.off = not keep
            local s = it.kind and sec[it.kind]
            if s then
                if it.kind ~= "anchor" then all = all + 1 end
                if keep then
                    s.n = s.n + 1
                    if not it.head or it.head == it then s[#s + 1] = it end
                end
            end
        end
        sec.place = { n = sec.moved.n + sec.size.n }
        Map.items, Map.sec, Map.all = items, sec, all
        if not view.picked and (not view.open or sec[view.open].n == 0) then
            view.open = nil
            for _, k in ipairs(SECTIONS) do
                if sec[k].n > 0 then view.open = k; break end
            end
        end
        -- In Edit Layout the selection stays, also once it sits at B's place.
        local sel = view.sel and items[view.sel]
        if not sel or not view.edit and (sel.off or not sel.kind or SEC_OF[sel.kind] ~= view.open) then view.sel, sel = nil, nil end
        Map.sized = view.size
        if Map.sized == nil then Map.sized = sec.moved.n == 0 end
        if sel and sel.kind == "size" then Map.sized = true end
        local rows = {}
        for _, s in ipairs(view.open == "place" and { sec.moved, Map.sized and sec.size or nil } or { view.open and sec[view.open] }) do
            for _, it in ipairs(s) do rows[#rows + 1] = it end
        end
        -- Counted are the rows; < > also steps through a chain's members.
        Map.order, Map.count = {}, #rows
        for i, it in ipairs(rows) do
            it.num = i
            Map.order[#Map.order + 1] = it
            if it.group then
                table.sort(it.group, function(x, y)
                    if x.depth ~= y.depth then return x.depth < y.depth end
                    return x.label < y.label
                end)
                for _, g in ipairs(it.group) do
                    if g ~= it then g.num = i; Map.order[#Map.order + 1] = g end
                end
            end
        end
    end

    local function Offset(r)
        local uw, uh = UIParent:GetWidth(), UIParent:GetHeight()
        return string.format("%d, %d", math.floor(r.l + r.w / 2 - uw / 2 + 0.5), math.floor(r.b + r.h / 2 - uh / 2 + 0.5))
    end
    local function SizeText(r, est)
        local s = string.format("%d x %d", math.floor(r.w + 0.5), math.floor(r.h + 0.5))
        return est and EllesmereUI.Lf("about %1$s", s) or s
    end
    local function LinkText(link) return link and link.target and Label(link.target) or EllesmereUI.L("none") end

    -- What an entry's tooltip says about it.
    local WHY = { default = "default position", pinned = "attached to another frame", unknown = "place unknown" }
    function Map.Note(it)
        if it.why == "unknown" and it.lb and it.lb.target then
            return EllesmereUI.Lf("anchored to %1$s, place unknown", Label(it.lb.target))
        elseif it.why then return L(WHY[it.why]) end
        if it.kind == "size" then return EllesmereUI.L("Same place, another size") end
        local t
        if it.lb and it.lb.target and it.kind ~= "a" then t = EllesmereUI.Lf("anchored to %1$s", Label(it.lb.target))
        elseif it.la and it.la.target then
            t = it.kind == "a" and EllesmereUI.Lf("anchored to %1$s", Label(it.la.target)) or EllesmereUI.Lf("was anchored to %1$s", Label(it.la.target))
        else t = EllesmereUI.L("not anchored") end
        if it.kind == "moved" and it.sized then t = EllesmereUI.Lf("%1$s, another size", t) end
        return t
    end
    function Map.Tip(it)
        if it.kind == "a" or it.kind == "b" then return EllesmereUI.Lf("Only in '%1$s'", it.kind == "a" and S.aName or S.bName) end
        return Map.Note(it)
    end

    -- A box: fill, four edges and, for an estimated size, dashes in their place.
    local function MakeBox(parent, button)
        local g = CreateFrame(button and "Button" or "Frame", nil, parent)
        g:EnableMouse(button and true or false)
        g._button = button
        g._fill = g:CreateTexture(nil, "BACKGROUND")
        g._fill:SetAllPoints()
        g._edge, g._dash = {}, {}
        for i, p in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
            local t = g:CreateTexture(nil, "BORDER")
            t:SetPoint(p[1]); t:SetPoint(p[2])
            if i < 3 then t:SetHeight(1) else t:SetWidth(1) end
            g._edge[i] = t
        end
        if button then
            g:SetScript("OnClick", function(self) Map.Click(self._key) end)
            g:SetScript("OnEnter", function(self)
                Map.Hover(self._key)
                local it = Map.items[self._key]
                if it then EllesmereUI.ShowWidgetTooltip(self, it.label, { footer = it.kind and Map.Tip(it) or EllesmereUI.L("The same in both profiles") }) end
            end)
            g:SetScript("OnLeave", function() Map.Hover(nil); EllesmereUI.HideWidgetTooltip() end)
        end
        return g
    end

    -- r, g, b, fill alpha, edge alpha, text alpha
    local STYLE = {
        ghost = { 1, 1, 1, 0, 0.14, 0.38 },             -- not in question
        a     = { 1, 1, 1, 0.10, 0.80, 1 },             -- A's place
        aold  = { 1, 1, 1, 0, 0.50, 1 },                -- A's place, B's is beside it
        ahot  = { 1, 1, 1, 0.18, 1, 1 },
        b     = { CMP_R, CMP_G, CMP_B, 0.30, 0.90, 1 }, -- B's place
        bdim  = { CMP_R, CMP_G, CMP_B, 0.12, 0.50, 0.85 },
        thin  = { CMP_R, CMP_G, CMP_B, 0, 0.42, 0 },    -- only its size differs
        bsame = { CMP_R, CMP_G, CMP_B, 0, 0.20, 0.38 }, -- B's picture, not in question
        hot   = { CMP_R, CMP_G, CMP_B, 0.55, 1, 1 },    -- selected
        plate = { 0.04, 0.05, 0.06, 0.92, 1, 1 },
    }
    local function Paint(g, style, dashed, er, eg, eb)
        local c = STYLE[style]
        g._style, g._dashed, g._hov = style, dashed, false
        g._fill:SetColorTexture(c[1], c[2], c[3], c[4])
        for _, t in ipairs(g._edge) do t:SetColorTexture(er or c[1], eg or c[2], eb or c[3], c[5]); t:SetShown(not dashed) end
    end

    I.MapParts = { Map, MakeBox, Paint }   -- for the tour

    -- Seats a box: r in UIParent units, kept inside the screen.
    local function Seat(g, r)
        local k, uw, uh = Map.k, UIParent:GetWidth(), UIParent:GetHeight()
        local l, b = math.max(0, math.min(uw - 4, r.l)), math.max(0, math.min(uh - 4, r.b))
        local w = math.max(3, (math.min(uw, r.l + r.w) - l) * k)
        local h = math.max(3, (math.min(uh, r.b + r.h) - b) * k)
        g:ClearAllPoints()
        g:SetPoint("BOTTOMLEFT", Map.stage, "BOTTOMLEFT", l * k, b * k)
        g:SetSize(w, h)
        g._l, g._b, g._w2, g._h2 = l * k, b * k, w, h
        -- a flat box stays easy to hit
        if g._button then g:SetHitRectInsets(math.min(0, (w - 12) / 2), math.min(0, (w - 12) / 2), math.min(0, (h - 12) / 2), math.min(0, (h - 12) / 2)) end
    end

    local function DashBox(g)
        if g._dashed then
            Dashes(g, g._w2, g._h2, false)
            for _, t in ipairs(g._dash) do t:SetAlpha(STYLE[g._style][5]) end
        else g._dw = nil; for _, t in ipairs(g._dash) do t:Hide() end end
    end

    -- What one element shows in the view: its box (rect, style) and, in Both,
    -- A's old place.
    function Map.Look(it)
        if it.off then return nil end
        local sel = view.sel and Map.items[view.sel]
        local mine = sel ~= nil and (it == sel or (it.head ~= nil and it.head == sel.head))
        local on = it.kind ~= nil and SEC_OF[it.kind] == view.open and (it.kind ~= "size" or Map.sized)
        if sel then on = mine end
        if view.mode == "a" then
            if it.kind == "b" then return nil end
            return it.ra, it == sel and "ahot" or on and "a" or "ghost"
        elseif view.mode == "b" then
            if it.kind == "a" or (it.why and it.kind == "moved") then return nil end
            local r = it.rb or it.ra
            if sel then return r, it == sel and "hot" or mine and "bdim" or "bsame" end
            return r, (it.kind == "moved" or it.kind == "b") and "b" or it.kind == "size" and "bdim" or "bsame"
        end
        if not on then
            if not sel and it.kind == "size" and it.rb and view.open == "place" then return it.rb, "thin" end
            return it.kind ~= "b" and it.ra or nil, "ghost"
        end
        if it.kind == "a" or not it.rb then return it.ra, it == sel and "ahot" or "a" end
        if it == sel then return it.rb, "hot", it.ra end
        return it.rb, (sel or it.kind == "size") and "bdim" or "b", it.ra
    end

    local function Overlaps(list, x, y, w, h)
        for _, o in ipairs(list) do
            if x < o[1] + o[3] and o[1] < x + w and y < o[2] + o[4] and o[2] < y + h then return true end
        end
        return false
    end

    -- A name over the arrows: plain, or on a dark plate with a coloured edge.
    function Map.Plate(owner, field, parent)
        local t = owner[field]
        if not t then
            t = MakeBox(parent or Map.labels, false)
            t._fs = EllesmereUI.MakeFont(t, 12, nil, 1, 1, 1, 1)
            t._fs:SetPoint("CENTER")
            t._fs:SetWordWrap(false)
            owner[field] = t
        end
        return t
    end
    function Map.PutPlate(t, text, w, h, plate, white, alpha)
        t._fs:SetText(text)
        t._fs:SetTextColor(1, 1, 1, alpha or 1)
        t:SetSize(w, h)
        if plate then Paint(t, "plate", false, white and 0.85 or CMP_R, white and 0.87 or CMP_G, white and 0.9 or CMP_B)
        else
            t._fill:SetColorTexture(0, 0, 0, 0)
            for _, e in ipairs(t._edge) do e:Hide() end
        end
        t:Show()
    end
    function Map.NoText()
        for _, g in pairs(Map.boxes) do
            if g._tag then g._tag:Hide() end
            if g._side then g._side:Hide() end
            if g._old and g._old._side then g._old._side:Hide() end
        end
        for _, ln in ipairs(Map.leads) do ln:Hide() end
    end

    -- The names, the selection's first: inside the box where it fits, else on
    -- a plate above it, or for a thin wide bar at its end with a short line. A
    -- name that would lie on another moves on, one that finds no room is left
    -- out (the list has them all). Elements not in question: the core ones, to
    -- find one's way by, and large ones.
    Map.CORE = { CDM_cooldowns = true, CDM_utility = true, CDM_buffs = true, player = true, target = true,
        RF_RaidFrames = true, RF_PartyFrames = true }
    function Map.Text()
        Map.NoText()
        local used, order, nl = {}, {}, 0
        local SW, SH = Map.stage:GetWidth() or 0, Map.stage:GetHeight() or 0
        for _, it in ipairs(Map.items) do
            local g = Map.boxes[it.key]
            if g and g:IsShown() then
                local s = g._style
                g._rank = (s == "hot" or s == "ahot") and 0 or (s == "a" or s == "b" or s == "bdim") and 1 or Map.CORE[it.key] and 2 or 3
                if g._rank < 3 or (s ~= "thin" and g._w2 >= 100 and g._h2 >= 100 and g._w2 * g._h2 >= 36000) then order[#order + 1] = g end
            end
        end
        table.sort(order, function(x, y)
            if x._rank ~= y._rank then return x._rank < y._rank end
            local p, q = x._w2 * x._h2, y._w2 * y._h2
            if p ~= q then return p > q end
            return x._key < y._key
        end)
        local function Try(t, x, y, w, h, dy)
            for i = 0, 8 do
                local yy = y + (i % 2 == 0 and -1 or 1) * math.ceil(i / 2) * (dy or 0)
                local xx = math.max(0, math.min(SW - w, x))
                yy = math.max(0, math.min(SH - h, yy))
                if not Overlaps(used, xx, yy, w, h) then
                    used[#used + 1] = { xx, yy, w, h }
                    t:ClearAllPoints()
                    t:SetPoint("BOTTOMLEFT", Map.stage, "BOTTOMLEFT", xx, yy)
                    return xx, yy
                end
                if not dy then return nil end
            end
        end
        for _, g in ipairs(order) do
            local it = Map.items[g._key]
            local t = Map.Plate(g, "_tag")
            local function Width(s) t._fs:SetText(s); return math.min(360, (t._fs:GetStringWidth() or 0) + 12) end
            local w, h = Width(it.label), 17
            local fits = g._w2 >= w and g._h2 >= 15
            local ofA = g._style == "ahot" or g._style == "a"
            if g._rank == 0 then
                -- The selection says whose place it is; A's old one below.
                local side = Map.Plate(g, "_side")
                local name = ofA and S.aName or S.bName
                if fits then
                    Map.PutPlate(t, it.label, w, h)
                    Try(t, g._l + g._w2 / 2 - w / 2, g._b + g._h2 / 2 - h / 2, w, h)
                    used[#used + 1] = { g._l, g._b, g._w2, g._h2 }
                end
                local say = fits and EllesmereUI.Lf("in '%1$s'", name) or EllesmereUI.Lf("%1$s in '%2$s'", it.label, name)
                local sw = Width(say)
                t._fs:SetText(it.label)
                Map.PutPlate(side, say, sw, h, true, ofA)
                if not Try(side, g._l + g._w2 / 2 - sw / 2, g._b + g._h2 + 6, sw, h, h + 2) then side:Hide() end
                local o = g._old
                if o and o:IsShown() then
                    local s2 = Map.Plate(o, "_side")
                    say = EllesmereUI.Lf("in '%1$s'", S.aName)
                    sw = Width(say)
                    t._fs:SetText(it.label)
                    Map.PutPlate(s2, say, sw, h, true, true)
                    if not Try(s2, o._l + o._w2 / 2 - sw / 2, o._b - h - 6, sw, h, h + 2) then s2:Hide() end
                end
            elseif g._rank == 2 then
                -- quiet, but on a ground of its own over the outlines
                Map.PutPlate(t, it.label, w, h, false, false, 0.6)
                if not fits then t._fill:SetColorTexture(0.075, 0.09, 0.11, 0.85) end
                if not Try(t, g._l + g._w2 / 2 - w / 2, fits and g._b + g._h2 / 2 - h / 2 or g._b + g._h2 + 3, w, h, h + 2) then t:Hide() end
            elseif fits then
                -- a tall one at its top, clear of the arrow
                local high = g._rank == 1 and g._h2 >= 44
                Map.PutPlate(t, it.label, w, h, false, false, STYLE[g._style][6])
                if not Try(t, g._l + g._w2 / 2 - w / 2, high and g._b + g._h2 - h - 4 or g._b + g._h2 / 2 - h / 2, w, h) then t:Hide() end
            else
                Map.PutPlate(t, it.label, w, h, true, ofA)
                local x, y
                if g._w2 > 2 * w then
                    x, y = Try(t, g._l + g._w2 + 14, g._b + g._h2 / 2 - h / 2, w, h, h + 2)
                    if x and x > g._l + g._w2 then
                        nl = nl + 1
                        local ln = Map.leads[nl]
                        if not ln then
                            ln = Map.arrows:CreateLine(nil, "ARTWORK")
                            ln:SetThickness(1.5)
                            Map.leads[nl] = ln
                        end
                        ln:SetColorTexture(ofA and 1 or CMP_R, ofA and 1 or CMP_G, ofA and 1 or CMP_B, 0.8)
                        ln:SetStartPoint("BOTTOMLEFT", Map.stage, g._l + g._w2, g._b + g._h2 / 2)
                        ln:SetEndPoint("BOTTOMLEFT", Map.stage, x, y + h / 2)
                        ln:Show()
                    end
                else
                    x = Try(t, g._l + g._w2 / 2 - w / 2, g._b + g._h2 + 3, w, h, h + 2)
                end
                if not x then t:Hide() end
            end
        end
    end

    -- An arrow from A's box to B's, edge to edge: a line and two short ones as
    -- its head. Boxes that overlap need none, unless selected (sel). a and b:
    -- { _l, _b, _w2, _h2 } from the bottom left of space.
    function Map.Arrow(set, layer, space, a, b, sel)
        if not set[1] then
            for i = 1, 3 do
                local ln = layer:CreateLine(nil, "ARTWORK")
                -- the anchor lines' look: a soft edge, off the pixel grid
                ln:SetThickness(3.5)
                ln:SetSnapToPixelGrid(false)
                ln:SetTexelSnappingBias(0)
                ln:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\textures\\soft-line")
                set[i] = ln
            end
        end
        local x1, y1 = a._l + a._w2 / 2, a._b + a._h2 / 2
        local x2, y2 = b._l + b._w2 / 2, b._b + b._h2 / 2
        -- Almost straight is drawn straight: a pixel of slant shows as a step.
        if math.abs(x2 - x1) < 4 then x1 = x2 end
        if math.abs(y2 - y1) < 4 then y1 = y2 end
        local dx, dy = x2 - x1, y2 - y1
        local function Out(g)
            return math.min(dx ~= 0 and (g._w2 / 2 + 2) / math.abs(dx) or 1, dy ~= 0 and (g._h2 / 2 + 2) / math.abs(dy) or 1)
        end
        local ca, cb = Out(a), Out(b)
        if ca + cb < 1 then
            x1, y1, x2, y2 = x1 + dx * ca, y1 + dy * ca, x2 - dx * cb, y2 - dy * cb
        elseif not sel then dx, dy = 0, 0 end
        if dx ~= 0 or dy ~= 0 then dx, dy = x2 - x1, y2 - y1 end
        local len = math.sqrt(dx * dx + dy * dy)
        if len < 6 then for _, ln in ipairs(set) do ln:Hide() end return end
        local ux, uy, hd = dx / len, dy / len, math.min(9, len / 2)
        local function Put(ln, xa, ya, xb, yb)
            ln:SetVertexColor(CMP_R, CMP_G, CMP_B, sel and 1 or 0.5)
            ln:SetStartPoint("BOTTOMLEFT", space, xa, ya)
            ln:SetEndPoint("BOTTOMLEFT", space, xb, yb)
            ln:Show()
        end
        Put(set[1], x1, y1, x2, y2)
        Put(set[2], x2 - ux * hd - uy * hd * 0.6, y2 - uy * hd + ux * hd * 0.6, x2, y2)
        Put(set[3], x2 - ux * hd + uy * hd * 0.6, y2 - uy * hd - ux * hd * 0.6, x2, y2)
    end

    -- Arrows, dashes and names: drawn once the boxes stand.
    function Map.Settle()
        local n = 0
        for _, it in ipairs(Map.items) do
            local g = Map.boxes[it.key]
            if g and g:IsShown() then
                DashBox(g)
                if g._old and g._old:IsShown() and it.kind == "moved" then
                    n = n + 1
                    Map.lines[n] = Map.lines[n] or {}
                    Map.Arrow(Map.lines[n], Map.arrows, Map.stage, g._old, g, it.key == view.sel)
                end
            end
        end
        for i = n + 1, #Map.lines do for _, ln in ipairs(Map.lines[i]) do ln:Hide() end end
        Map.Text()
    end

    -- Draws the view. glide: the boxes travel from where they stand.
    function Map.Draw(glide)
        local areas = {}
        local function Away(g) g:Hide(); g._cur = nil; if g._old then g._old:Hide() end end
        for key, g in pairs(Map.boxes) do if not Map.items[key] then Away(g) end end
        local moving = false
        for _, it in ipairs(Map.items) do
            local g = Map.boxes[it.key]
            local r, style, old = Map.Look(it)
            if not r then
                if g then Away(g) end
            else
                if not g then
                    g = MakeBox(Map.stage, true)
                    g._key = it.key
                    Map.boxes[it.key] = g
                end
                local ofB = STYLE[style][1] ~= 1
                if style == "hot" and view.mode == "b" then Paint(g, style, it.est, 0.85, 1, 0.95)
                else Paint(g, style, ofB and it.est and it.kind ~= nil) end
                g._from = glide and g:IsShown() and g._cur or nil
                g._to = r
                moving = moving or g._from ~= nil
                if not g._from then g._cur = r; Seat(g, r) end
                g:Show()
                areas[#areas + 1] = g
                if old then
                    if not g._old then g._old = MakeBox(Map.stage, false) end
                    Paint(g._old, style == "hot" and "ahot" or "aold")
                    Seat(g._old, old)
                    g._old:Show()
                elseif g._old then g._old:Hide() end
            end
        end
        -- smaller boxes above larger ones, B's place above A's
        table.sort(areas, function(x, y) return x._to.w * x._to.h > y._to.w * y._to.h end)
        local lvl = Map.stage:GetFrameLevel()
        for i, g in ipairs(areas) do
            g:SetFrameLevel(lvl + 1 + math.min(i, 100))
            if g._old then g._old:SetFrameLevel(lvl + 1) end
        end
        if not moving then Map.frame:SetScript("OnUpdate", nil); Map.Settle(); return end
        for _, set in ipairs(Map.lines) do for _, ln in ipairs(set) do ln:Hide() end end
        Map.NoText()
        for _, g in ipairs(areas) do
            g._dw = nil
            for _, t in ipairs(g._dash) do t:Hide() end
            for _, t in ipairs(g._edge) do t:Show() end
        end
        local at = 0
        Map.frame:SetScript("OnUpdate", function(self, dt)
            at = math.min(GLIDE, at + dt)
            local p = at / GLIDE
            p = p * p * (3 - 2 * p)
            for _, g in ipairs(areas) do
                local a, b = g._from, g._to
                if a then
                    g._cur = at >= GLIDE and b or { l = a.l + (b.l - a.l) * p, b = a.b + (b.b - a.b) * p,
                        w = a.w + (b.w - a.w) * p, h = a.h + (b.h - a.h) * p }
                    Seat(g, g._cur)
                end
            end
            if at >= GLIDE then
                self:SetScript("OnUpdate", nil)
                for _, g in ipairs(areas) do
                    g._from = nil
                    for _, t in ipairs(g._edge) do t:SetShown(not g._dashed) end
                end
                Map.Settle()
            end
        end)
    end

    function Map.Hover(key)
        for _, g in pairs(Map.boxes) do
            local on = key ~= nil and g._key == key
            if g._style and g._hov ~= on then
                g._hov = on
                local c = STYLE[g._style]
                g._fill:SetColorTexture(c[1], c[2], c[3], on and math.min(1, c[4] + 0.25) or c[4])
            end
        end
        for _, row in ipairs(Map.rows) do row._hov:SetShown(row:IsShown() and key ~= nil and row._key == key) end
    end

    function Map.Select(it, toggle)
        if toggle and view.sel == it.key then view.sel = nil else view.sel = it.key end
        view.open, view.picked = SEC_OF[it.kind], true
        if view.sel and it.kind == "size" then view.size = true end
        Map.Refresh()
        if view.sel then Map.Reveal(); Map.ringAt = 0 end
    end

    -- A click selects, a second one at the same spot opens Edit Layout with the
    -- element of the first: the list may have moved under the mouse since.
    function Map.Click(key)
        local now, x, y = GetTime(), GetCursorPosition()
        local c = Map.clicked
        Map.clicked = nil
        local double = c and now - c.at < 0.35 and math.abs(x - c.x) < 6 and math.abs(y - c.y) < 6
        local it = Map.items[double and c.key or key]
        if not (it and it.kind) then return end
        if double then
            Map.Select(it)
            Map.Edit(true)
        else
            Map.clicked = { key = key, at = now, x = x, y = y }
            Map.Select(it, true)
        end
    end

    function Map.Step(d)
        local order = Map.order or {}
        if #order == 0 then return end
        local at = d > 0 and 0 or 1
        for i, it in ipairs(order) do if it.key == view.sel then at = i end end
        view.sel = order[(at - 1 + d) % #order + 1].key
        Map.Deselect()
        Map.Refresh()
        Map.ringAt = 0
        if not view.edit then Map.Reveal() end
    end

    -- A faint ring closes in on a newly selected element, once: on the map its
    -- box, in Edit Layout its target (or its mover).
    function Map.DrawRing(dt)
        if not Map.ringAt then return end
        Map.ringAt = Map.ringAt + dt / 0.4
        local field = Map.up and "map" or "edit"
        local g
        if Map.up then g = view.sel and Map.boxes[view.sel]
        else g = Map.goal and Map.goal:IsShown() and Map.goal or Map.mover end
        local live = g and g:IsShown() and Map.ringAt < 1
        if not live then Map.ringAt = nil end
        for _, r in pairs(Map.rings) do r:Hide() end
        if not live then return end
        local r = Map.rings[field]
        if not r then
            r = MakeBox(Map.up and Map.arrows or Map.host, false)
            Paint(r, "b")
            r._fill:SetColorTexture(0, 0, 0, 0)
            Map.rings[field] = r
        end
        if not Map.up then r:SetFrameLevel(g:GetFrameLevel() + 1) end
        local p = 1 - Map.ringAt
        local pad = 3 + 14 * p * p
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", g, "TOPLEFT", -pad, pad)
        r:SetPoint("BOTTOMRIGHT", g, "BOTTOMRIGHT", pad, -pad)
        r:SetAlpha(0.6 * math.min(1, Map.ringAt * 4, p * 3))
        r:Show()
    end

    -- One line of the list; what it shows is set by List.
    local function MakeRow()
        local row = CreateFrame("Button", nil, Map.child)
        row._bg = row:CreateTexture(nil, "BACKGROUND")
        row._bg:SetAllPoints()
        row._hov = row:CreateTexture(nil, "BORDER")
        row._hov:SetAllPoints()
        row._hov:SetColorTexture(1, 1, 1, 0.05)
        row._mark = row:CreateTexture(nil, "ARTWORK")
        row._mark:SetPoint("TOPLEFT"); row._mark:SetPoint("BOTTOMLEFT")
        row._mark:SetWidth(2)
        row._mark:SetColorTexture(CMP_R, CMP_G, CMP_B, 1)
        row._name = EllesmereUI.MakeFont(row, 12, nil, 1, 1, 1, 1)
        row._note = EllesmereUI.MakeFont(row, 11, nil, 1, 1, 1, 1)
        row._val = EllesmereUI.MakeFont(row, 12, nil, CMP_R, CMP_G, CMP_B, 1)
        for _, k in ipairs({ "_name", "_note", "_val" }) do row[k]:SetWordWrap(false); row[k]:SetJustifyH("LEFT") end
        row:SetScript("OnEnter", function(self)
            if self._key then Map.Hover(self._key) else self._hov:Show() end
        end)
        row:SetScript("OnLeave", function(self) Map.Hover(nil); self._hov:Hide() end)
        row:SetScript("OnClick", function(self)
            if self._sec == "size" then
                view.size, view.picked = not Map.sized, true
                local sel = view.sel and Map.items[view.sel]
                if sel and sel.kind == "size" then view.sel = nil end
                Map.fadeAt = 0
                Map.Refresh()
            elseif self._sec then
                view.open, view.sel, view.picked = view.open ~= self._sec and self._sec or nil, nil, true
                Map.fadeAt = 0
                Map.Refresh()
            elseif self._key then Map.Click(self._key) end
        end)
        return row
    end

    function Map.SecTitle(k)
        if k == "a" then return EllesmereUI.Lf("Only in '%1$s'", ShortName(S.aName)) end
        if k == "b" then return EllesmereUI.Lf("Only in '%1$s'", ShortName(S.bName)) end
        return k == "place" and EllesmereUI.L("Position & Size") or EllesmereUI.L("Same place, other anchor")
    end

    function Map.List()
        local n, y = 0, 0
        local W = LIST_W - 4
        -- grey: 0.55 for what stands back
        local function Row(h, x, name, val, color, grey)
            n = n + 1
            local row = Map.rows[n] or MakeRow()
            Map.rows[n] = row
            row._sec, row._key = nil, nil
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", Map.child, "TOPLEFT", 0, -y)
            row:SetSize(W, h)
            row._bg:SetColorTexture(1, 1, 1, 0)
            row._mark:Hide(); row._hov:Hide()
            row._name:SetText(name); row._note:SetText(""); row._val:SetText(val or "")
            row._name:ClearAllPoints(); row._note:ClearAllPoints(); row._val:ClearAllPoints()
            row._name:SetWidth(0); row._val:SetWidth(0)
            row._val:SetPoint("RIGHT", row, "RIGHT", -10, 0)
            row._name:SetPoint("LEFT", row, "LEFT", x, 0)
            row._name:SetPoint("RIGHT", row._val, "LEFT", -6, 0)
            row._name:SetTextColor(1, 1, 1, grey and 0.55 or 1)
            if color then row._val:SetTextColor(CMP_R, CMP_G, CMP_B, 1) else row._val:SetTextColor(1, 1, 1, grey and 0.55 or 1) end
            row:EnableMouse(true)
            row:Show()
            y = y + h
            return row
        end
        -- Position, size and anchor of the selected entry, A's beside B's.
        local function Detail(it)
            local function Cells(name, a, b)
                local row = Row(18, 18, name, b, true, true)
                row:EnableMouse(false)
                row._bg:SetColorTexture(1, 1, 1, 0.04)
                row._note:SetText(a)
                row._name:ClearAllPoints(); row._val:ClearAllPoints()
                row._name:SetPoint("LEFT", row, "LEFT", 18, 0); row._name:SetWidth(54)
                row._note:SetPoint("LEFT", row, "LEFT", 74, 0); row._note:SetWidth(92)
                row._val:SetPoint("LEFT", row, "LEFT", 170, 0); row._val:SetWidth(W - 178)
            end
            local none = "-"
            Cells(EllesmereUI.L("Position"), it.kind ~= "b" and it.ra and Offset(it.ra) or none, it.kind ~= "a" and it.rb and Offset(it.rb) or none)
            Cells(EllesmereUI.L("Size"), it.kind ~= "b" and it.ra and SizeText(it.ra) or none, it.kind ~= "a" and it.rb and SizeText(it.rb, it.est) or none)
            Cells(EllesmereUI.L("Anchor"), it.kind ~= "b" and LinkText(it.la) or none, it.kind ~= "a" and LinkText(it.lb) or none)
            if it.why then
                local row = Row(18, 18, Map.Note(it), nil, false, true)
                row:EnableMouse(false)
                row._bg:SetColorTexture(1, 1, 1, 0.04)
            end
        end
        local sel = view.sel and Map.items[view.sel]
        Map.selY = nil
        local function Entry(it, x, text, grey)
            local row = Row(ROW_H, x, text, nil, false, grey)
            row._key = it.key
            if sel == it then
                row._bg:SetColorTexture(CMP_R, CMP_G, CMP_B, 0.14)
                Map.selY = y - ROW_H
                Detail(it)
            end
            return row
        end
        local function Entries(list)
            for _, it in ipairs(list) do
                local more = it.group and #it.group > 1 and #it.group - 1
                local inGroup = sel and (sel == it or (it.group and sel.head == it))
                local row = Entry(it, 18, it.label .. (more and " " .. CMP_HEX .. "+" .. more .. "|r" or ""))
                if inGroup then row._mark:Show() end
                for _, g in ipairs(inGroup and it.group or {}) do
                    if g ~= it then Entry(g, 30, g.label)._mark:Show() end
                end
            end
        end
        local shown = 0
        for _, k in ipairs(SECTIONS) do
            local s, open = Map.sec[k], view.open == k
            shown = shown + s.n
            if s.n > 0 then
                local head = Row(23, 10, Map.SecTitle(k), s.n .. (open and "  -" or "  +"), k == "place" or k == "b", k == "anchor")
                head._sec = k
                head._bg:SetColorTexture(1, 1, 1, open and 0.08 or 0.03)
                if open and k == "place" then
                    Entries(Map.sec.moved)
                    if Map.sec.size.n > 0 then
                        Row(ROW_H, 18, EllesmereUI.L("Size only"), Map.sec.size.n .. (Map.sized and "  -" or "  +"), false, true)._sec = "size"
                        if Map.sized then Entries(Map.sec.size) end
                    end
                elseif open then Entries(s) end
            end
        end
        if shown == 0 then
            local row = Row(44, 10, view.words and EllesmereUI.L("No element matches the filter.") or EllesmereUI.L("Both profiles place everything the same way."))
            row._name:SetWordWrap(true)
            row:EnableMouse(false)
            Map.said = row
        elseif Map.said then Map.said._name:SetWordWrap(false); Map.said = nil end
        for i = n + 1, #Map.rows do Map.rows[i]:Hide() end
        Map.child:SetHeight(math.max(1, y))
        -- The window is as high as its list, up to the room it may take.
        local H = UIParent:GetHeight() * Map.k
        local top = HEAD_H + 62
        local listH = math.max(44, math.min(y, math.min(480, math.max(300, H * 0.5)) - top - FOOT_H))
        Map.panelH = view.fold and HEAD_H + FOOT_H or top + listH + FOOT_H
        Map.panel:SetSize(LIST_W, Map.panelH)
        for _, f in ipairs({ Map.switch, Map.search, Map.scroll }) do f:SetShown(not view.fold) end
        Map.foldBtn._fs:SetText(view.fold and "+" or "-")
        if Map.thumb then Map.thumb() end
        Map.title:SetText(Map.all == 1 and EllesmereUI.L("1 difference") or EllesmereUI.Lf("%1$d differences", Map.all))
    end

    -- Scrolls the list so the selected entry is in sight.
    function Map.Reveal()
        local top, h = Map.selY, Map.scroll:GetHeight() or 0
        if not top or view.fold then return end
        local at = Map.scroll:GetVerticalScroll() or 0
        local span = ROW_H + 72
        if top < at then Map.scrollTo(top) elseif top + span > at + h then Map.scrollTo(math.max(0, math.min(top, top + span - h))) end
    end

    -- The map's own unit is 1/1080 of the screen's height whatever the UI
    -- scale, but never less than a pixel, so its text stays readable.
    function Map.Layout()
        local uh = UIParent:GetHeight()
        local _, ph = GetPhysicalScreenSize()
        Map.z = uh / 1080 * math.max(1, 1080 / (Num(ph) and ph > 0 and ph or 1080))
        Map.k = 1 / Map.z
        Map.frame:SetScale(Map.z)
        Map.stage:SetSize(UIParent:GetWidth() * Map.k, uh * Map.k)
    end

    -- The window's place: where it was dragged to (EllesmereUIDB.compareMapPos,
    -- from the top left in 1/1080 of the screen's height), else the top right.
    function Map.Place()
        if Map.drag then return end
        local W, H = UIParent:GetWidth() * Map.k, UIParent:GetHeight() * Map.k
        local at = EllesmereUIDB and EllesmereUIDB.compareMapPos
        local x, y
        if type(at) == "table" and Num(at.x) and Num(at.y) then x, y = at.x * H / 1080, at.y * H / 1080
        else x, y = W - LIST_W - 24, 24 end
        x, y = math.max(0, math.min(W - LIST_W, x)), math.max(0, math.min(H - Map.panelH, y))
        Map.at = { x, y }
        Map.panel:ClearAllPoints()
        Map.panel:SetPoint("TOPLEFT", Map.frame, "TOPLEFT", x, -y)
    end
    function Map.Drop()
        if not Map.drag then return end
        Map.drag = false
        Map.panel:StopMovingOrSizing()
        local l, t = Map.panel:GetLeft(), Map.panel:GetTop()
        if Num(l) and Num(t) and EllesmereUIDB then
            local H = UIParent:GetHeight() * Map.k
            EllesmereUIDB.compareMapPos = { x = l * 1080 / H, y = (H - t) * 1080 / H }
        end
        if Map.up then Map.Place() end
    end

    -- A button of the window or the bar in the house look.
    local function Button(parent, text, tip, click)
        local b = CreateFrame("Button", nil, parent)
        b:SetFrameLevel(parent:GetFrameLevel() + 2)
        local _, _, lbl = EllesmereUI.MakeStyledButton(b, text, 12, EllesmereUI.WB_COLOURS, click)
        lbl:SetWordWrap(false)
        b._lbl = lbl
        if tip then
            b:HookScript("OnEnter", function(self) EllesmereUI.ShowWidgetTooltip(self, tip, { justify = "LEFT" }) end)
            b:HookScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
        end
        return b
    end
    -- The window's view switch: cells side by side in one rounded frame. Not
    -- BuildSegmentedControl: two of them carry their box's look as a sample,
    -- the names change with the profiles, and it fills the window's width.
    local function Switch(parent, defs, click)
        local sw = CreateFrame("Frame", nil, parent)
        sw:SetFrameLevel(parent:GetFrameLevel() + 1)
        local bg = sw:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, 0.04)
        EllesmereUI.MakeRoundedBorder(sw, 1, 1, 1, 0.18, bg)
        sw._segs = {}
        for i, d in ipairs(defs) do
            local seg = CreateFrame("Button", nil, sw)
            seg:SetFrameLevel(sw:GetFrameLevel() + 1)
            seg._mode = d.mode
            seg._bg = seg:CreateTexture(nil, "ARTWORK")
            seg._bg:SetAllPoints()
            seg._fs = EllesmereUI.MakeFont(seg, 12, nil, 1, 1, 1, 0.75)
            seg._fs:SetWordWrap(false)
            seg._fs:SetPoint("CENTER", seg, "CENTER", d.sample and 7 or 0, 0)
            if d.sample then
                local g = MakeBox(seg, false)
                g:SetSize(11, 8)
                g:SetPoint("RIGHT", seg._fs, "LEFT", -5, 0)
                Paint(g, d.sample)
            end
            seg:SetScript("OnClick", function() click(d.mode) end)
            seg:SetScript("OnEnter", function(self) EllesmereUI.ShowWidgetTooltip(self, d.tip, { justify = "LEFT" }) end)
            seg:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            sw._segs[i] = seg
        end
        return sw
    end
    -- texts by mode; the cells share width w by their text.
    local function FitSwitch(sw, texts, samples, h, w)
        local sum, own = 0, {}
        for i, seg in ipairs(sw._segs) do
            seg._fs:SetText(texts[seg._mode])
            own[i] = math.floor((seg._fs:GetStringWidth() or 40) + (samples[seg._mode] and 32 or 18))
            sum = sum + own[i]
        end
        local x = 0
        for i, seg in ipairs(sw._segs) do
            local cw = i == #sw._segs and w - x or math.floor(own[i] * w / sum)
            seg:ClearAllPoints()
            seg:SetPoint("LEFT", sw, "LEFT", x, 0)
            seg:SetSize(cw, h)
            x = x + cw
        end
        sw:SetSize(w, h)
    end
    local function PaintSwitch(sw, mode)
        for _, seg in ipairs(sw._segs) do
            local on = seg._mode == mode
            seg._bg:SetColorTexture(CMP_R, CMP_G, CMP_B, on and 0.22 or 0)
            if on then seg._fs:SetTextColor(CMP_R, CMP_G, CMP_B, 1) else seg._fs:SetTextColor(1, 1, 1, 0.75) end
        end
    end

    -- Only the window's own box filters the map; the top bar's empties itself
    -- with the bar.
    function Map.ReadFilter()
        local text = tostring(Map.box:GetText() or "")
        local words = EllesmereUI._unlockFilter.Parse(text)
        Map.hint:SetShown(text == "")
        Map.clear:SetShown(text ~= "")
        local key = words and table.concat(words, " ") or ""
        if key == (Map.wordKey or "") then return end
        Map.wordKey, view.words, view.picked, view.size = key, words, nil, nil
        if bT and S.active then Map.Refresh() end
    end

    -- What the boxes mean and how the window is used, shown beside its "i".
    function Map.Info(on)
        local c = Map.info
        if not on then if c then c:Hide() end return end
        if not c then
            c = CreateFrame("Frame", nil, Map.panel)
            c:SetFrameLevel(Map.panel:GetFrameLevel() + 20)
            c:SetClampedToScreen(true)
            c:EnableMouse(false)
            EllesmereUI.MakeRoundedCard(c, 0.2, 0.98, nil, 0.05, 0.06, 0.07)
            c._fs = {}
            local y = 12
            for i, d in ipairs({ { "aold" }, { "b" }, { "b", true }, { "thin" }, { "ghost" }, {}, {}, {}, {}, {}, {} }) do
                if i == 6 then y = y + 6 end
                if d[1] then
                    local g = MakeBox(c, false)
                    g:SetSize(18, 11)
                    g:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -y - 2)
                    Paint(g, d[1], d[2])
                    if d[2] then Dashes(g, 18, 11, false) end
                end
                local fs = EllesmereUI.MakeFont(c, 12, nil, 1, 1, 1, 0.9)
                fs:SetWordWrap(false)
                fs:SetPoint("TOPLEFT", c, "TOPLEFT", d[1] and 40 or 12, -y)
                c._fs[i] = fs
                y = y + 19
            end
            c._h = y + 8
            Map.info = c
        end
        local w = 0
        for i, t in ipairs({ EllesmereUI.Lf("Place in '%1$s'", S.aName), EllesmereUI.Lf("Place in '%1$s'", S.bName), EllesmereUI.L("Size estimated"), EllesmereUI.L("Same place, another size"),
            EllesmereUI.L("No difference in this list"), EllesmereUI.L("Positions are only shown, not imported: move the element in Edit Layout."), EllesmereUI.L("Double Click an element: move it in Edit Layout."), EllesmereUI.L("Drag the title: move this window."), EllesmereUI.L("Double Click the title: put it back."),
            EllesmereUI.L("Hold Shift: hide this window."), EllesmereUI.L("Escape: leave Unlock Mode.") }) do
            c._fs[i]:SetText(t)
            w = math.max(w, (c._fs[i]:GetStringWidth() or 0) + (i < 6 and 52 or 24))
        end
        c:SetSize(w, c._h)
        c:ClearAllPoints()
        if Map.at and Map.at[1] + LIST_W + w + 8 > UIParent:GetWidth() * Map.k then c:SetPoint("TOPRIGHT", Map.panel, "TOPLEFT", -6, 0)
        else c:SetPoint("TOPLEFT", Map.panel, "TOPRIGHT", 6, 0) end
        c:Show()
    end

    local function MakePanel(f)
        local p = CreateFrame("Frame", nil, f)
        Map.panel = p
        p:SetFrameLevel(f:GetFrameLevel() + 132)
        p:SetMovable(true)
        p:SetClampedToScreen(true)
        p:EnableMouse(true)
        EllesmereUI.MakeRoundedCard(p, 0.22, 0.97, nil, 0.085, 0.10, 0.12)
        p:SetScript("OnHide", function() Map.Drop(); Map.Info(false) end)
        -- The head: drag to move, double click to put back.
        local head = CreateFrame("Button", nil, p)
        head:SetFrameLevel(p:GetFrameLevel() + 1)
        head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT")
        head:SetHeight(HEAD_H)
        head:RegisterForDrag("LeftButton")
        head:SetScript("OnDragStart", function() Map.drag = true; Map.Info(false); p:StartMoving() end)
        head:SetScript("OnDragStop", Map.Drop)
        head:SetScript("OnDoubleClick", function()
            if EllesmereUIDB then EllesmereUIDB.compareMapPos = nil end
            Map.Place()
        end)
        Map.head = head
        local grip = head:CreateTexture(nil, "ARTWORK")
        grip:SetSize(16, 16)
        grip:SetPoint("LEFT", head, "LEFT", 8, 0)
        grip:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-directions.png")
        grip:SetAlpha(0.6)
        head:SetScript("OnEnter", function() grip:SetAlpha(1) end)
        head:SetScript("OnLeave", function() grip:SetAlpha(0.6) end)
        Map.title = EllesmereUI.MakeFont(head, 14, nil, 1, 1, 1, 1)
        Map.title:SetPoint("LEFT", head, "LEFT", 30, 0)
        Map.title:SetPoint("RIGHT", head, "RIGHT", -56, 0)
        Map.title:SetJustifyH("LEFT")
        Map.title:SetWordWrap(false)
        local function Small(text, x)
            local b = CreateFrame("Button", nil, p)
            b:SetFrameLevel(head:GetFrameLevel() + 1)
            b:SetSize(22, 22)
            b:SetPoint("RIGHT", head, "RIGHT", x, 0)
            b._fs = EllesmereUI.MakeFont(b, 14, nil, 1, 1, 1, 0.7)
            b._fs:SetPoint("CENTER")
            b._fs:SetText(text)
            b:SetScript("OnEnter", function(self) self._fs:SetTextColor(1, 1, 1, 1) end)
            b:SetScript("OnLeave", function(self) self._fs:SetTextColor(1, 1, 1, 0.7) end)
            return b
        end
        local i = Small("", -30)
        local ico = i:CreateTexture(nil, "ARTWORK")
        ico:SetSize(15, 15)
        ico:SetPoint("CENTER")
        ico:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-info.png")
        ico:SetAlpha(0.7)
        i:HookScript("OnEnter", function() ico:SetAlpha(1); Map.Info(true) end)
        i:HookScript("OnLeave", function() ico:SetAlpha(0.7); Map.Info(false) end)
        Map.foldBtn = Small("-", -6)
        Map.foldBtn:SetScript("OnClick", function() view.fold = not view.fold; Map.Refresh() end)
        Map.switch = Switch(p, {
            { mode = "a", sample = "aold", tip = EllesmereUI.L("Shows only the active profile.") },
            { mode = "both", tip = EllesmereUI.L("Shows what differs: the active profile's place in white, the other's in green.") },
            { mode = "b", sample = "b", tip = EllesmereUI.L("Shows only the other profile.") },
        }, function(mode)
            view.mode = mode
            Map.Refresh(true)
        end)
        Map.switch:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -HEAD_H - 3)
        -- The filter, as the top bar's (which is away with it).
        local s = CreateFrame("Frame", nil, p)
        s:SetFrameLevel(p:GetFrameLevel() + 1)
        s:SetSize(LIST_W - 16, 24)
        s:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -HEAD_H - 33)
        local sbg = s:CreateTexture(nil, "BACKGROUND")
        sbg:SetAllPoints()
        sbg:SetColorTexture(0.02, 0.025, 0.03, 0.9)
        local edge = EllesmereUI.MakeRoundedBorder(s, 1, 1, 1, 0.18, sbg)
        local icon = s:CreateTexture(nil, "ARTWORK")
        icon:SetSize(13, 13)
        icon:SetPoint("LEFT", s, "LEFT", 8, 0)
        icon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\filter.png")
        icon:SetAlpha(0.7)
        Map.hint = EllesmereUI.MakeFont(s, 12, nil, 1, 1, 1, 0.45)
        Map.hint:SetPoint("LEFT", s, "LEFT", 28, 0)
        Map.hint:SetText(EllesmereUI.L("Filter elements..."))
        local box = CreateFrame("EditBox", nil, s)
        box:SetPoint("TOPLEFT", s, "TOPLEFT", 26, 0)
        box:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", -22, 0)
        box:SetAutoFocus(false)
        box:SetMaxLetters(40)
        local font = Map.hint:GetFont()
        if font then box:SetFont(font, 12, "") end
        box:SetTextInsets(2, 2, 0, 0)
        box:SetTextColor(1, 1, 1, 0.95)
        box:SetScript("OnTextChanged", Map.ReadFilter)
        box:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
        box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        -- A click anywhere else gives the keyboard back.
        box:SetScript("OnEditFocusGained", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN"); edge:SetColor(1, 1, 1, 0.4) end)
        box:SetScript("OnEditFocusLost", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN"); edge:SetColor(1, 1, 1, 0.18) end)
        box:SetScript("OnHide", function(self) self:ClearFocus() end)
        box:SetScript("OnEvent", function(self) if not s:IsMouseOver() then self:ClearFocus() end end)
        Map.search, Map.box = s, box
        Map.clear = CreateFrame("Button", nil, s)
        Map.clear:SetFrameLevel(box:GetFrameLevel() + 2)
        Map.clear:SetSize(18, 18)
        Map.clear:SetPoint("RIGHT", s, "RIGHT", -3, 0)
        local x = EllesmereUI.MakeFont(Map.clear, 12, nil, 1, 1, 1, 0.6)
        x:SetPoint("CENTER")
        x:SetText("x")
        Map.clear:SetScript("OnEnter", function() x:SetTextColor(1, 1, 1, 1) end)
        Map.clear:SetScript("OnLeave", function() x:SetTextColor(1, 1, 1, 0.6) end)
        Map.clear:SetScript("OnClick", function() box:SetText(""); box:ClearFocus() end)
        Map.clear:Hide()
        Map.scroll = CreateFrame("ScrollFrame", nil, p)
        Map.scroll:SetPoint("TOPLEFT", p, "TOPLEFT", 2, -HEAD_H - 62)
        Map.scroll:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -2, FOOT_H)
        Map.child = CreateFrame("Frame", nil, Map.scroll)
        Map.child:SetSize(LIST_W - 4, 1)
        Map.scroll:SetScrollChild(Map.child)
        Map.thumb, Map.scrollTo = EllesmereUI.AttachSmoothScrollbar(Map.scroll, { step = ROW_H * 3, child = Map.child })
        -- The foot: < where the selection stands >, Edit Layout, Exit.
        Map.prev = Button(p, "<", EllesmereUI.L("Previous difference"), function() Map.Step(-1) end)
        Map.next = Button(p, ">", EllesmereUI.L("Next difference"), function() Map.Step(1) end)
        Map.where = EllesmereUI.MakeFont(p, 12, nil, 1, 1, 1, 0.9)
        Map.where:SetWordWrap(false)
        Map.editBtn = Button(p, EllesmereUI.L("Edit Layout"), EllesmereUI.L("Move elements in the normal Unlock Mode. The selected element shows its place in the other profile."),
            function() Map.Edit(true) end)
        Map.exit = Button(p, EllesmereUI.L("Exit"), nil, function() EllesmereUI:ToggleUnlockMode() end)
        local ew = math.min(76, math.max(48, (Map.exit._lbl:GetStringWidth() or 0) + 18))
        local lw = math.min(LIST_W - 124 - ew, math.max(78, (Map.editBtn._lbl:GetStringWidth() or 0) + 18))
        Map.exit._lbl:SetWidth(ew - 6); Map.editBtn._lbl:SetWidth(lw - 6)
        Map.exit:SetSize(ew, 24); Map.editBtn:SetSize(lw, 24)
        Map.prev:SetSize(24, 24); Map.next:SetSize(24, 24)
        Map.prev:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 8, 6)
        Map.exit:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -8, 6)
        Map.editBtn:SetPoint("RIGHT", Map.exit, "LEFT", -6, 0)
        Map.next:SetPoint("RIGHT", Map.editBtn, "LEFT", -6, 0)
        Map.where:SetPoint("LEFT", Map.prev, "RIGHT", 2, 0)
        Map.where:SetPoint("RIGHT", Map.next, "LEFT", -2, 0)
        Map.where:SetJustifyH("CENTER")
    end

    function Map.Make(uf)
        if Map.frame then return end
        -- Everything the map puts on the screen hangs on this one, so
        -- Map.Aside takes it all away whatever is shown meanwhile.
        Map.host = CreateFrame("Frame", nil, uf)
        Map.host:SetAllPoints(UIParent)
        Map.host:EnableMouse(false)
        Map.host._umCatcher = true   -- not an element for the top bar's hover mode
        local f = CreateFrame("Frame", nil, Map.host)
        f:SetAllPoints(UIParent)
        f:SetFrameLevel(uf:GetFrameLevel() + 60)
        f:EnableMouse(true)
        f:EnableMouseWheel(true)
        f:SetScript("OnMouseWheel", function() end)
        Map.bg = f:CreateTexture(nil, "BACKGROUND")
        Map.bg:SetAllPoints()
        Map.bg:SetColorTexture(0.075, 0.09, 0.11, 0.98)
        Map.frame = f
        Map.stage = CreateFrame("Frame", nil, f)
        Map.stage:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
        Map.stage:SetFrameLevel(f:GetFrameLevel() + 1)
        Map.arrows = CreateFrame("Frame", nil, Map.stage)
        Map.arrows:SetAllPoints()
        Map.arrows:SetFrameLevel(Map.stage:GetFrameLevel() + 110)
        Map.arrows:EnableMouse(false)
        Map.labels = CreateFrame("Frame", nil, Map.stage)
        Map.labels:SetAllPoints()
        Map.labels:SetFrameLevel(Map.stage:GetFrameLevel() + 120)
        Map.labels:EnableMouse(false)
        MakePanel(f)
        f:Hide()
        -- Edit Layout: the world dimmed under one mover, and the map's ground
        -- fading out over everything. Neither takes the mouse.
        Map.dim = CreateFrame("Frame", nil, Map.host)
        Map.dim:SetAllPoints(UIParent)
        Map.dim:SetFrameLevel(uf:GetFrameLevel() + 3)
        local t = Map.dim:CreateTexture(nil, "BACKGROUND")
        t:SetAllPoints()
        t:SetColorTexture(0, 0, 0, 0.5)
        Map.veil = CreateFrame("Frame", nil, Map.host)
        Map.veil:SetAllPoints(UIParent)
        Map.veil:SetFrameLevel(uf:GetFrameLevel() + 890)
        t = Map.veil:CreateTexture(nil, "BACKGROUND")
        t:SetAllPoints()
        t:SetColorTexture(0.075, 0.09, 0.11, 0.98)
        for _, v in ipairs({ Map.dim, Map.veil }) do v:EnableMouse(false); v:Hide() end
        Map.clock = CreateFrame("Frame", nil, uf)
        Map.clock:SetScript("OnUpdate", Map.Tick)
        Map.clock:Hide()
    end

    -- A resting mover's alpha: 1, or 0.55 (MOVER_ALPHA) while the top bar says
    -- Dark Overlays are off; its switch has no getter outside Unlock Mode.
    function Map.Rest(uf)
        local hud = Map.hud
        local fs = hud and hud._darkOverlayBtn and hud._darkOverlayBtn._label
        return fs and fs:GetText() == EllesmereUI.L("Dark Overlays\nDisabled") and 0.55 or 1
    end

    -- The movers and the game's own Unlock Mode overlays, put away or back;
    -- with Only This on the selected one stays. True once at least one has
    -- faded in. One put away while it fades in comes back at its resting alpha
    -- (Map.Rest). One the top bar's filter hides is marked too: the filter
    -- forgets it as the bar goes, and its Sync decides whether it shows.
    function Map.Movers(uf, away)
        local rest, only = false, view.edit and view.only
        local on = Map.up or only
        local kids = { uf:GetChildren() }
        for i = 1, #kids do
            local m = kids[i]
            if m._barKey or m._applyAccent then
                if away and not (only and m._barKey and m._barKey == view.sel) then
                    if m:IsShown() then
                        rest = rest or (m:GetAlpha() or 1) >= 0.5
                        if on then
                            m._cmpAway, m._tempHidden, m._hoverPending = true, true, false
                            if m._hideOverlayText then m._hideOverlayText() end
                            if m._cogBtn then m._cogBtn:Hide() end
                            m:Hide()
                        end
                    elseif on and not m._tempHidden and (m._barKey or m._filterHidden) then
                        m._cmpAway, m._tempHidden = true, true
                    end
                elseif m._cmpAway then
                    m._cmpAway, m._tempHidden = nil, nil
                    if Ghosts.UnlockOpen() then
                        if (m:GetAlpha() or 1) < 0.5 then m:SetAlpha(m._barKey and Map.Rest(uf) or 1) end
                        if m._barKey and m.Sync then m:Sync() else m:Show() end
                    end
                end
            end
        end
        if away and on then
            if Map.up and EllesmereUI._DeselectSelectedMover then EllesmereUI._DeselectSelectedMover() end
            if EllesmereUI._HideFallbackGhosts then EllesmereUI._HideFallbackGhosts() end
            if EllesmereUI._HideOverrideGhosts then EllesmereUI._HideOverrideGhosts() end
        elseif not away and Ghosts.UnlockOpen() then
            for _, set in ipairs({ "Fallback", "Override" }) do
                if EllesmereUI["_Refresh" .. set .. "Ghosts"] then EllesmereUI["_Refresh" .. set .. "Ghosts"]() end
                if EllesmereUI["_Set" .. set .. "GhostsAlpha"] then EllesmereUI["_Set" .. set .. "GhostsAlpha"](1) end
            end
        end
        return rest
    end

    -- In the normal Unlock Mode: B's place of the selected element with an
    -- arrow from its mover. Nothing of it takes the mouse.
    function Map.Target(uf)
        local it = view.edit and view.sel and Map.items and Map.items[view.sel]
        local g = Map.goal
        if Map.dim then Map.dim:SetShown(view.edit and view.only and it ~= nil) end
        -- its name hangs on the Unlock Mode frame, not on g
        if g then g:Hide(); if g._name then g._name:Hide() end end
        if Map.now then Map.now:Hide() end
        Map.mover = nil
        if not it then return end
        if not g then
            g = MakeBox(Map.host, false)
            g:Hide()   -- an element only A has returns below, without a place
            g._set = {}
            Map.goal = g
        end
        local kids, top = { uf:GetChildren() }, uf:GetFrameLevel() + 60
        for i = 1, #kids do
            if kids[i]._barKey then top = math.max(top, kids[i]._raisedLevel or 0) end
            if kids[i]._barKey == it.key and kids[i]:IsShown() then Map.mover = kids[i] end
        end
        local function Say(owner, field, text, white)
            local t = Map.Plate(owner, field, Map.host)
            t:SetClampedToScreen(true)
            t:SetScale(Map.z)
            t:SetFrameLevel(top + 112)
            t._fs:SetText(text)
            Map.PutPlate(t, text, (t._fs:GetStringWidth() or 0) + 14, 19, true, white)
            t:ClearAllPoints()
            return t
        end
        if Map.mover then Say(Map, "now", EllesmereUI.Lf("now, in '%1$s'", S.aName), true):SetPoint("TOP", Map.mover, "BOTTOM", 0, -6) end
        if not it.rb or it.kind == "a" then return end
        g:ClearAllPoints()
        g:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", it.rb.l, it.rb.b)
        g:SetSize(it.rb.w, it.rb.h)
        g._l, g._b, g._w2, g._h2 = it.rb.l, it.rb.b, it.rb.w, it.rb.h
        Paint(g, "hot", it.est)
        DashBox(g)
        g:SetFrameLevel(top + 110)   -- over a hovered mover, under menus and popups
        g:Show()
        Say(g, "_name", EllesmereUI.Lf("%1$s in '%2$s'", it.label, S.bName or "?")):SetPoint("BOTTOM", g, "TOP", 0, 6)
        Map.followed = nil
        Map.Follow()
    end

    -- The arrow follows the mover while it is dragged.
    function Map.Follow()
        local g, m = Map.goal, Map.mover
        if not (g and g:IsShown()) then return end
        local l, b, w, h
        if m and m:IsShown() then l, b, w, h = m:GetLeft(), m:GetBottom(), m:GetWidth(), m:GetHeight() end
        if not (Num(l) and Num(b) and Num(w) and Num(h)) then
            for _, ln in ipairs(g._set) do ln:Hide() end
            return
        end
        local r = m:GetEffectiveScale() / UIParent:GetEffectiveScale()
        local sig = l * r + b * r * 10007
        if Map.followed == sig then return end
        Map.followed = sig
        Map.Arrow(g._set, g, UIParent, { _l = l * r, _b = b * r, _w2 = w * r, _h2 = h * r }, g, true)
    end

    -- on: the map goes, the normal Unlock Mode shows: only the selected
    -- element's mover, or all of them (only = false, or nothing selected).
    function Map.Edit(on, only)
        local uf = _G.EllesmereUnlockMode
        if on and not bT.edited then Map.Collect(); bT.edited = true end
        if only == nil then only = view.sel ~= nil end
        view.edit, view.only = on, on and only
        if not uf then return end
        Map.up = not on
        Map.frame:SetShown(not on)
        EllesmereUI.HideWidgetTooltip()
        if on then
            Map.Movers(uf, false)
            Map.HideTopBar(false)
            Map.veilAt = 0
            Map.veil:SetAlpha(1)
            Map.veil:Show()
            -- the first-open tip points at the top bar
            if Map.tip and not (EllesmereUIDB and EllesmereUIDB.unlockTipSeen) then EllesmereUI.ShowTipCallout(Map.tip) end
        else
            Map.veil:Hide()
            Map.Movers(uf, true)   -- before the bar goes: it marks what the bar's filter hid
            Map.HideTopBar(true)
            Map.Movers(uf, true)   -- and what the emptied filter brought back
            if Map.tip then Map.tip:Hide() end
            Map.backAt = 0
            Map.frame:SetAlpha(0)
        end
        Map.Refresh()
    end

    -- A mover that goes away must not stay the one the arrow keys move.
    function Map.Deselect()
        if view.edit and view.only and EllesmereUI._DeselectSelectedMover then EllesmereUI._DeselectSelectedMover() end
    end

    -- The switch in Edit Layout: one mover or all.
    function Map.Only(only)
        local uf = _G.EllesmereUnlockMode
        if only and not view.sel and Map.order and Map.order[1] then view.sel = Map.order[1].key end
        view.only = only and view.sel ~= nil
        Map.Deselect()
        if uf and not view.only then Map.Movers(uf, false) end
        Map.Refresh()
    end

    function Map.Refresh(glide)
        local uf = _G.EllesmereUnlockMode
        if not (bT and S.active and uf and Map.frame) then return end
        Map.Collect()
        Map.Layout()
        if Map.up then
            Map.Draw(glide)
            Map.List()
            Map.Place()
        elseif view.edit and view.only then
            if view.sel then Map.Movers(uf, true) else view.only = false; Map.Movers(uf, false) end
        end
        Map.Target(uf)
        Map.PaintBar()
    end

    -- True while the window lies on the selected element.
    function Map.Covers()
        local it = view.sel and Map.items and Map.items[view.sel]
        if not (it and Map.at) then return false end
        local k, H = Map.k, UIParent:GetHeight() * Map.k
        local r = view.mode ~= "a" and it.rb or it.ra
        if not r then return false end
        return Overlaps({ { r.l * k, H - (r.b + r.h) * k, r.w * k, r.h * k } }, Map.at[1], Map.at[2], LIST_W, Map.panelH or 0)
    end

    -- One clock for the fades, Shift and the opening. A child of the Unlock
    -- Mode frame and never hidden with the window, so a Shift released in
    -- between (or outside the game) is seen.
    local OPEN = 1.3
    -- Blizzard's windows that wait for an answer to a group: a queue pop, a
    -- ready check, a role check, an invite. They stand below the map, which
    -- would take their clicks. Only read, and only while the map's clock runs.
    local ASKS = { "LFGDungeonReadyPopup", "PVPReadyDialog", "PlunderstormFramePopup", "ReadyCheckListenerFrame",
        "LFDRoleCheckPopup", "RolePollPopup", "LFGInvitePopup", "LFGListInviteDialog" }
    local function GroupAsks()
        for i = 1, #ASKS do
            local f = _G[ASKS[i]]
            if f and f:IsVisible() then return true end
        end
        if StaticPopup_Visible and (StaticPopup_Visible("PARTY_INVITE") or StaticPopup_Visible("GROUP_INVITE_CONFIRMATION")) then return true end
        -- the same two with Party Sync on
        local q = _G.QuestSessionManager
        for i = 1, q and 2 or 0 do
            local f = q[i == 1 and "ConfirmInviteToGroupReceivedDialog" or "ConfirmInviteToGroupDialog"]
            if f and f:IsVisible() then return true end
        end
        return false
    end
    -- The map steps aside while one of them stands; the view stays as it was.
    function Map.Aside(away)
        if away == Map.host:IsShown() then
            if away then
                Map.Drop()
                EllesmereUI.HideWidgetTooltip()
            end
            Map.host:SetShown(not away)
        end
    end

    function Map.Tick(_, dt)
        Map.askAt = (Map.askAt or 0) - dt
        if Map.askAt <= 0 then
            Map.askAt = 0.1
            Map.Aside(GroupAsks())
        end
        local uf = _G.EllesmereUnlockMode
        local hud = Map.hud
        local typing = hud and hud._filterBox and hud._filterBox:HasFocus() or Map.box:HasFocus()
        local shift = IsShiftKeyDown() and not typing and not Map.drag
        if not Map.up then
            if Map.veilAt then
                Map.veilAt = Map.veilAt + dt / 0.2
                if Map.veilAt >= 1 then Map.veilAt = nil; Map.veil:Hide() else Map.veil:SetAlpha(1 - Map.veilAt) end
            end
            if bar and view.edit then bar:SetShown(not shift) end
            Map.Follow()
            Map.DrawRing(dt)
            return
        end
        if Map.age and Map.age < 3 then
            -- The opening builds and fades the movers over two seconds: each is
            -- put away in its first frame.
            Map.Movers(uf, true)
            local t = Map.age + dt
            Map.age = t
            local function Ramp(from, to) return math.max(0, math.min(1, (t - from) / (to - from))) end
            local bg, all, arrows = 1, 1, 1
            if t < OPEN then bg, all, arrows = Ramp(0.35, 0.85), Ramp(0.85, 1.15), Ramp(1.15, OPEN) end
            Map.bg:SetAlpha(bg)
            Map.openA = all
            Map.arrows:SetAlpha(arrows)
            screenFrame:SetAlpha(0.35 * bg)
            -- A's frames have settled: drawn once more where they are
            if t >= 3 and not Map.frame:GetScript("OnUpdate") then Map.Refresh() end
        end
        if Map.backAt then
            Map.backAt = Map.backAt + dt / 0.2
            Map.frame:SetAlpha(math.min(1, Map.backAt))
            if Map.backAt >= 1 then Map.backAt = nil end
        end
        local open = Map.openA or 1
        if Map.fadeAt then
            Map.fadeAt = Map.fadeAt + dt / 0.15
            if Map.fadeAt >= 1 then Map.fadeAt = nil end
        end
        Map.stage:SetAlpha(open * (Map.fadeAt and 0.4 + 0.6 * Map.fadeAt or 1))
        -- Shift hides the window; over the selection it is see-through while
        -- the mouse is elsewhere.
        local goal = 1
        if shift then goal = 0
        elseif not Map.drag and not typing and not Map.touring and Map.Covers() and not Map.panel:IsMouseOver() then goal = 0.35 end
        local step = dt / 0.15
        Map.alpha = Map.alpha < goal and math.min(goal, Map.alpha + step) or math.max(goal, Map.alpha - step)
        Map.panel:SetAlpha(Map.alpha * open)
        Map.panel:SetShown(Map.alpha > 0)
        Map.DrawRing(dt)
    end

    -- Where the selection stands, and the bar of Edit Layout.
    function Map.PaintBar()
        local it = view.sel and Map.items and Map.items[view.sel]
        local n = Map.count or 0
        local at = it and it.num and EllesmereUI.Lf("%1$d of %2$d", it.num, n) or n > 0 and tostring(n) or "-"
        Map.where:SetText(at)
        PaintSwitch(Map.switch, view.mode)
        if not bar then return end
        -- the place as wide as the last one's, so the buttons stay where they are
        bar._at:SetText(EllesmereUI.Lf("%1$d of %2$d", n, n))
        local aw = math.ceil(bar._at:GetUnboundedStringWidth() or 0) + 2
        bar._at:SetWidth(aw)
        bar._at:SetText(at)
        bar._name:SetText(it and it.label or "")
        local w = it and math.min(math.ceil(bar._name:GetUnboundedStringWidth() or 0) + 2, 220) or 0
        bar._name:SetWidth(math.max(1, w))
        bar:SetWidth(bar._w + aw + (it and w + 10 or 0))
        bar._paint()
        bar:SetShown(view.edit)
    end

    -- The top bar's frame: the Unlock Mode child that owns the public anchor
    -- (read only, no Unlock Mode file changed).
    local function TopBar(uf, anchor)
        if not anchor then return nil end
        local kids = { uf:GetChildren() }
        for i = 1, #kids do
            if kids[i]._hoverZone == anchor then return kids[i] end
        end
    end

    -- The top bar is away while the map shows. Hidden, not see-through: it
    -- sets its own alpha, and its buttons would still take clicks.
    function Map.HideTopBar(away)
        local hud = Map.hud
        if not hud then return end
        if away then hud:Hide()
        elseif Ghosts.UnlockOpen() and not hud:IsShown() then
            hud:Show()
            if hud._refitOutlines then hud._refitOutlines() end
        end
    end

    -- Edit Layout's bar under the top bar: Back to Map, < where >, the
    -- switch between one mover and all, and the selection's name. In the top
    -- bar's strata above every mover, but not its child: Hover Top Bar would
    -- take it away.
    local BAR_Z = 0.85   -- smaller than the map's window
    local function EnsureBar()
        if bar then return end
        bar = CreateFrame("Frame", nil, Map.host)
        bar:SetFrameStrata("TOOLTIP")
        bar:SetFrameLevel(880)
        bar:EnableMouse(true)
        EllesmereUI.MakeRoundedCard(bar, 0.2, 0.97, nil, 0.085, 0.10, 0.12)
        bar._back = Button(bar, EllesmereUI.L("Back to Map"), nil, function() Map.Edit(false) end)
        local bw = (bar._back._lbl:GetStringWidth() or 70) + 24
        bar._back:SetSize(bw, 26)
        bar._back:SetPoint("LEFT", bar, "LEFT", 7, 0)
        bar._prev = Button(bar, "<", EllesmereUI.L("Previous difference"), function() Map.Step(-1) end)
        bar._prev:SetSize(26, 26)
        bar._prev:SetPoint("LEFT", bar._back, "RIGHT", 10, 0)
        bar._at = EllesmereUI.MakeFont(bar, 12, nil, 1, 1, 1, 0.95)
        bar._at:SetWordWrap(false)
        bar._at:SetJustifyH("CENTER")
        bar._at:SetPoint("LEFT", bar._prev, "RIGHT", 6, 0)
        bar._next = Button(bar, ">", EllesmereUI.L("Next difference"), function() Map.Step(1) end)
        bar._next:SetSize(26, 26)
        bar._next:SetPoint("LEFT", bar._at, "RIGHT", 6, 0)
        local sw, _, paint, cells = EllesmereUI.BuildSegmentedControl({
            parent = bar, square = true, height = 26, width = 170, undo = false,
            keys = { "only", "all" }, labels = { only = EllesmereUI.L("Only This"), all = EllesmereUI.L("All Elements") },
            getChecked = function(mode) return (mode == "only") == view.only end,
            onToggle = function(mode) Map.Only(mode == "only") end,
        })
        bar._sw, bar._paint = sw, paint
        for mode, tip in pairs({ only = EllesmereUI.L("Shows only the selected element."),
            all = EllesmereUI.L("Shows every element: for snapping, anchoring and matching sizes.") }) do
            cells[mode]:HookScript("OnEnter", function(self) EllesmereUI.ShowWidgetTooltip(self, tip, { justify = "LEFT" }) end)
        end
        bar._sw:SetPoint("LEFT", bar._next, "RIGHT", 10, 0)
        -- the selection's name last, as wide as its text (PaintBar)
        bar._name = EllesmereUI.MakeFont(bar, 12, nil, 1, 1, 1, 0.95)
        bar._name:SetWordWrap(false)
        bar._name:SetPoint("LEFT", bar._sw, "RIGHT", 10, 0)
        bar._w = 7 + bw + 10 + 26 + 6 + 6 + 26 + 10 + (bar._sw:GetWidth() or 0) + 7
        bar:SetHeight(36)
        bar:Hide()
    end

    -- Everything around the map: the bars, the thin frame round the screen,
    -- and the hooks (installed on the first use, idle while no map shows).
    function Map.Dress(uf)
        local top = EllesmereUI.GetUnlockModeTopBarAnchor and EllesmereUI:GetUnlockModeTopBarAnchor()
        Map.hud = TopBar(uf, top)
        Map.Make(uf)
        Map.Layout()
        EnsureBar()
        bar:SetScale(Map.z * BAR_Z)
        bar:ClearAllPoints()
        -- Under the top bar's visible edge, right of the logo that hangs
        -- below its middle.
        if top then bar:SetPoint("TOPLEFT", top, "BOTTOM", 56 / BAR_Z, -4)
        else bar:SetPoint("TOP", UIParent, "TOP", 0, -72) end
        FitSwitch(Map.switch, { a = ShortName(S.aName), both = EllesmereUI.L("Both"), b = ShortName(S.bName) }, { a = true, b = true }, 25, LIST_W - 16)
        local hud = Map.hud
        if hud and not hud._cmpHooked then
            hud._cmpHooked = true
            -- The opening and the return from combat show it anew.
            hud:HookScript("OnShow", function(self) if Map.up then self:Hide() end end)
            local filter = hud._filterBox
            if filter then
                -- After the box's own handler: it brought movers and ghosts back.
                filter:HookScript("OnTextChanged", function()
                    local u = _G.EllesmereUnlockMode
                    if u and bT and S.active and (Map.up or view.edit and view.only) then Map.Movers(u, true) end
                end)
            end
        end
        if not Map.tipHook and EllesmereUI.ShowTipCallout then
            Map.tipHook = true
            hooksecurefunc(EllesmereUI, "ShowTipCallout", function(tip)
                if not (bT and Ghosts.UnlockOpen()) then return end
                Map.tip = tip
                if Map.up then tip:Hide() end
            end)
        end
        if not screenFrame then
            screenFrame = CreateFrame("Frame", nil, Map.host)
            screenFrame:SetAllPoints(UIParent)
            screenFrame:EnableMouse(false)
            screenFrame:SetFrameStrata("FULLSCREEN_DIALOG")
            screenFrame:SetFrameLevel(uf:GetFrameLevel() + 810)
            EllesmereUI.PP.CreateBorder(screenFrame, CMP_R, CMP_G, CMP_B, 0.9, 2)
            screenFrame:SetAlpha(0.35)
        end
        screenFrame:Show()
        Map.clock:Show()
    end

    -- What B's side depends on besides B itself: the session, the copies, the
    -- elements and what A hides.
    function Ghosts.Sig(elems)
        local n, ab, hid = 0, 0, {}
        for key, elem in pairs(elems) do
            n = n + 1
            if type(key) == "string" and key:sub(1, 4) ~= "CDM_" and elem.isHidden then
                local ok, h = pcall(elem.isHidden, key)
                if ok and h then hid[#hid + 1] = key end
            end
        end
        for _ in pairs(EllesmereUI._abBarKeys or {}) do ab = ab + 1 end
        table.sort(hid)
        return table.concat({ tostring(S.token), tostring(S.bGid), tostring(EllesmereUI._specID),
            tostring(S.copies), S.copyGen or 0,
            n, ab, table.concat(hid, ",") }, ";")
    end

    local KIND_NOTE = { moved = "moved", size = "another size" }

    -- The Unlock Mode row's count and card rows, by the map's own rules: one
    -- per element that is moved, sized differently or only in one profile.
    -- The session's own models are put back.
    function Ghosts.Count()
        local elems = EllesmereUI._unlockRegisteredElements
        if not (S.active and elems) then return nil end
        local keep = bT
        if not (keep and keep.live) then
            -- Unlock Mode closed: B's side is kept until its signature changes;
            -- a profile without a snapshot has A's links, so it is read again.
            local sig = type(S.bRoot.unlockLayout) == "table" and Ghosts.Sig(elems) or nil
            local a = sig and Ghosts.countSig == sig and Ghosts.countB and ModelA() or nil
            if a and StillFits(Ghosts.countB, a) then
                a.anchors = EllesmereUI.Lite.DeepCopy(a.anchors)
                bT = { a = a, b = Ghosts.countB, gen = S.copyGen }
            else
                Build()
                Ghosts.countB, Ghosts.countSig = sig and bT and bT.b or nil, sig
            end
            if not Ghosts.UnlockOpen() then Ghosts.last = bT end
        end
        local rows = {}
        for _, it in ipairs(bT and Classify() or {}) do
            local k = it.kind
            if k and k ~= "anchor" then
                rows[#rows + 1] = { text = it.label, only = k == "a" and S.aName or k == "b" and S.bName or nil,
                    note = KIND_NOTE[k] and L(it.why and WHY[it.why] or KIND_NOTE[k]) or nil }
            end
        end
        bT = keep
        return rows
    end

    -- Brings the map up, fading in over the opening, and keeps what appears
    -- later (the movers of the opening, a late one, the ghosts after combat)
    -- away.
    function Ghosts.Sync()
        if not (bT and S.active and Ghosts.UnlockOpen()) then return end
        local uf = _G.EllesmereUnlockMode
        if not (uf and uf:IsShown()) then return end
        Map.Dress(uf)
        if view.edit then
            -- opened at one element: from the moment its mover can be dragged
            if not bT.edited and Map.Movers(uf, true) then
                Map.Collect()
                bT.edited = true
                Map.Refresh()
            elseif view.only then Map.Movers(uf, true) end
        else
            if not Map.up then
                Map.up, Map.age, Map.openA, Map.alpha = true, 0, 0, 1
                Map.bg:SetAlpha(0); Map.stage:SetAlpha(0); Map.arrows:SetAlpha(0); Map.panel:SetAlpha(0)
                Map.frame:SetAlpha(1)
                screenFrame:SetAlpha(0)
                Map.frame:Show()
                Map.panel:Show()
                Map.HideTopBar(true)
                Map.Refresh()
            end
            Map.Movers(uf, true)
        end
        Map.PaintBar()
    end

    function Ghosts.UnlockOpen()
        return EllesmereUI.IsUnlockModeActive and EllesmereUI:IsUnlockModeActive() and true or false
    end
    -- The same, also while a fight hides the session (nothing of it is drawn then).
    function Ghosts.UnlockSession()
        return Ghosts.UnlockOpen() or EllesmereUI._unlockModeSessionActive == true
    end
    -- The session came back from a fight: B, built again meanwhile, is read now.
    function Ghosts.OnPause(on)
        if on and Ghosts.late then Ghosts.Refresh() end
    end

    function Ghosts.Hide()
        bT, Ghosts.countB, Ghosts.countSig, Ghosts.last, Ghosts.late = nil, nil, nil, nil, nil
        view.mode, view.open, view.sel, view.edit, view.picked, view.words = "both", nil, nil, false, nil, nil
        view.only, view.size, view.fold = false, nil, false
        if bar then bar:Hide() end
        if screenFrame then screenFrame:Hide(); screenFrame:SetAlpha(0.35) end
        if ticker then ticker:Cancel(); ticker = nil end
        Map.up = false
        if Map.frame then
            Map.frame:SetScript("OnUpdate", nil)
            Map.frame:Hide()
            Map.clock:Hide(); Map.dim:Hide(); Map.veil:Hide()
            Map.wordKey = ""
            Map.box:SetText("")
            Map.age, Map.backAt, Map.fadeAt, Map.veilAt, Map.ringAt = nil, nil, nil, nil, nil
            -- closed while it still faded in: the next one at an element never runs that ramp
            Map.openA = nil
            Map.bg:SetAlpha(1); Map.arrows:SetAlpha(1)
            for _, g in pairs(Map.boxes) do g._cur = nil end
        end
        if Map.goal then Map.goal:Hide(); if Map.goal._name then Map.goal._name:Hide() end end
        if Map.now then Map.now:Hide() end
        for _, r in pairs(Map.rings) do r:Hide() end
        Map.mover, Map.tip = nil, nil
        if _G.EllesmereUnlockMode then Map.Movers(_G.EllesmereUnlockMode, false) end
        Map.HideTopBar(false)
    end

    -- Both sides read again and the view with them: on open, after a restart,
    -- after an element registers late (a bar created in Unlock Mode). Movers
    -- appear during the open animation and late CDM bars up to ten seconds
    -- later (the unlock retry ticker): a short ticker of our own waits.
    function Ghosts.Refresh()
        Ghosts.late = S.active and not Ghosts.UnlockOpen() and Ghosts.UnlockSession() or nil
        if not (S.active and Ghosts.UnlockOpen()) then return end
        Build(bT and bT.live and bT or Ghosts.last)
        if bT then bT.live = true end
        -- Opened at one element (Move in Unlock Mode): that is what shows.
        if EllesmereUI._unlockAutoSelectKey then view.edit, view.sel = true, EllesmereUI._unlockAutoSelectKey end
        if Map.up or view.edit then Map.Refresh() end
        -- Told before the Unlock Mode frame shows, and combat hides and shows
        -- it without telling: the map follows the frame.
        local uf = _G.EllesmereUnlockMode
        if uf and not Map.follows then
            Map.follows = true
            uf:HookScript("OnShow", function() C_Timer.After(0, Ghosts.Sync) end)
        end
        Ghosts.Sync()
        if ticker then return end
        local n, tk = 0, nil
        tk = C_Timer.NewTicker(0.25, function()
            n = n + 1
            Ghosts.Sync()
            if n >= 48 or not bT then
                tk:Cancel()
                if ticker == tk then ticker = nil end
            end
        end)
        ticker = tk
    end

    function Ghosts.QueueRefresh()
        if rebuildQueued or not (bT and bT.live) then return end
        rebuildQueued = true
        C_Timer.After(0, function()
            rebuildQueued = false
            -- a restart still building B reads both sides itself (Ghosts.Refresh)
            if S.active and bT and bT.live then
                Build(bT)
                if bT then bT.live = true end
                Map.Refresh()
                Ghosts.Sync()
            end
        end)
    end

    -- Unlock Mode listener (registered on the first start). Compare keeps
    -- running while the session is open; on close the ghosts go, positions
    -- and links count again, and compare ends if the panel did not return.
    -- The custom Buff and Debuff Manager, live since the panel hid (OnHide in
    -- EUI_Profiles_Compare_Session.lua), give way to the base ones again.
    function Ghosts.BaseBack()
        local Base = EllesmereUI.SpecOverrides_BaseManagers
        if Base then
            Base(true)
            if S.active then I.RunPass("EllesmereUIRaidFrames") end   -- one that ran meanwhile read the custom ones
        end
    end
    function Ghosts.OnUnlock(active)
        if active then Ghosts.Refresh(); return end
        Ghosts.Hide()
        -- (B still being built, S.building: Start does the rest itself)
        if not (S.active or S.building) then return end
        if S.active then
            Ghosts.BaseBack()
            for folder in pairs(S.copies) do S.dirty[folder] = true end
            S.dirty["_EUIGlobal"] = true
        end
        C_Timer.After(0, function()
            local root = _G.EllesmereUIFrame
            if (S.active or S.building) and not (root and root:IsShown()) then I.End() end
        end)
    end
end
Ghosts.Init()

I.broken = false
