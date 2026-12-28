if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_RaidFrames_BuffManagerCompare.lua
--  The Buff Manager page for Compare Profiles: its indicators as variants, B's
--  copy on A's numbers, and the indicators and custom managers to import.
-------------------------------------------------------------------------------

local ns = EllesmereUI._ModuleNS["EllesmereUIRaidFrames"]  -- module namespace (published by the module at its load)
if not ns then return end  -- module disabled: no options page

local max = math.max

-- The page's own names (EUI_RaidFrames_BuffManager.lua)
local BM = ns._bmInternals
local MAX_PER_SPEC, INDICATOR_TYPE_MAP, SPEC_BY_KEY = BM.MAX_PER_SPEC, BM.INDICATOR_TYPE_MAP, BM.SPEC_BY_KEY
local POSITION_VALUES, SPELL_NAME_BY_ID, GetSpellIcon = BM.POSITION_VALUES, BM.SPELL_NAME_BY_ID, BM.GetSpellIcon
local SelectedBucketClass, RebuildLookup = BM.SelectedBucketClass, BM.RebuildLookup
local Selected, Select = BM.Selected, BM.Select

-- Compare Profiles: one variant per indicator ("<bucket>\31<id>": ids count
-- per bucket), from the saved buckets only. The setter selects it in its own
-- bucket; restore puts the page's selection back as it was when read.
function ns.BM_CompareVariants()
    local p = ns.db and ns.db.profile
    local specs = p and type(p.bm2) == "table" and p.bm2.specs
    if type(specs) ~= "table" then return nil end
    local buckets = {}
    for bk in pairs(specs) do buckets[#buckets + 1] = bk end
    table.sort(buckets, function(a, b) return tostring(a) < tostring(b) end)
    local names = EllesmereUI.BuildSpecBucketRoster and EllesmereUI.BuildSpecBucketRoster(ns.BM_HealerRosterLead, ns.BM2_ForeverKey) or {}
    local keys, label, short, where = {}, {}, {}, {}
    for _, bk in ipairs(buckets) do
        for _, ind in ipairs(ns.BM_RawInds(bk) or {}) do
            local k = ind.id ~= nil and (bk .. "\31" .. tostring(ind.id))
            if k and not where[k] then
                local ti = INDICATOR_TYPE_MAP[ind.type]
                local name = ind.name and EllesmereUI.L(ind.name)
                    or EllesmereUI.L((ti and ti.name or tostring(ind.type)) .. " Indicator")
                keys[#keys + 1], where[k] = k, { bk, ind.id }
                short[k] = name
                label[k] = names[bk] and EllesmereUI.Lf("%1$s: %2$s", names[bk], name) or name
            end
        end
    end
    local spec, sel = Selected()
    local selKey, inh = ns._bmSelectedSpecKey, ns._bm2InhSel
    local cur = inh and (tostring(inh.group) .. "\31" .. tostring(inh.id))
        or (spec and sel and (spec .. "\31" .. tostring(sel.id)))
    if not where[cur] then cur = nil end
    local inhSel = inh and { group = inh.group, id = inh.id }
    -- the first entry of the view on screen: its own bucket, then the groups it
    -- inherits; false: none
    local near = false
    local function Near(bk)
        for _, k in ipairs(keys) do
            if where[k][1] == bk then near = near or k end
        end
    end
    Near(spec)
    for _, g in ipairs(ns.BM_InheritedGroupsFor(spec) or {}) do Near(g) end
    return {
        keys = keys, currentKey = cur, near = near, view = spec,
        label = function(k) return label[k] end,
        short = function(k) return short[k] end,
        -- the Editing Spec entry an indicator sits in (also one only in B)
        group = function(k) return type(k) == "string" and k:match("^(.-)\31") or nil end,
        -- entries are paired by number: B's copy has A's (_compareAlign)
        byContent = function() return true end,
        -- another type under the same id is another indicator
        identity = function(k)
            local w = where[k]
            local ind = w and ns.BM_RawIndicator(w[1], w[2])
            return ind and ind.type or nil
        end,
        -- No page refresh: Compare calls it inside its profile swap. keep: an
        -- entry the view inherits is selected there, the view stays.
        setter = function(k, keep)
            local w = where[k]
            if not w then return end
            local view = Selected()
            for _, g in ipairs(keep and ns.BM_InheritedGroupsFor(view) or {}) do
                if g == w[1] then
                    Select(view, nil)
                    ns._bm2InhSel, ns._bmSelectedSpecKey = { group = g, id = w[2] }, view
                    return
                end
            end
            Select(w[1], ns.BM_RawIndicator(w[1], w[2]))
            ns._bmSelectedSpecKey, ns._bm2InhSel = w[1], nil
        end,
        restore = function()
            Select(spec, sel)
            ns._bmSelectedSpecKey = selKey
            ns._bm2InhSel = inhSel and { group = inhSel.group, id = inhSel.id }
        end,
    }
end

-- Compare Profiles: B's copy takes A's numbers, bucket by bucket (each counts
-- its own); anchors and per-spec disables follow. The copy first becomes what
-- B would show: a store from before this manager is converted, and the override
-- layer for the current spec painted. Writes the copy only.
EllesmereUI._compareAlign = EllesmereUI._compareAlign or {}
do
    local STARTER = { ["Defensives & Utility"] = true, ["Defensives & Consumables"] = true,
        ["Core Healing Buffs"] = true, ["Lesser Healing Buffs"] = true }
    local function Num(id) return tonumber(id) or id end
    local layered = setmetatable({}, { __mode = "k" })   -- copy -> the layer painted
    -- The starters the addon places as a spec is first opened are no difference:
    -- a bucket only A has opened gets them in the copy; from one A never opened
    -- the unchanged ones leave it (not one an anchor or a disable names), and
    -- come back once A has the bucket. held: specs -> bucket -> as B saved it.
    local held = setmetatable({}, { __mode = "k" })
    local function Starters(copy, live)
        local b, a = copy.bm2, live and type(live.bm2) == "table" and live.bm2.specs
        if type(b) ~= "table" or type(b.specs) ~= "table" or type(b.seeded) ~= "table" then return end
        local specs, seeded = b.specs, b.seeded
        a = type(a) == "table" and a or {}
        for bk, s in pairs(held[specs] or {}) do
            if specs[bk] then s.inhDis = specs[bk].inhDis end   -- renumbered meanwhile
            specs[bk], seeded[bk] = s, true
        end
        held[specs] = {}
        for bk in pairs(a) do
            if not (specs[bk] or seeded[bk]) then ns.BM2_SpecInds(bk) end
        end
        local used, only = {}, {}   -- used: "<bucket>:<id>" a per-spec disable names
        for bk, s in pairs(specs) do
            for k in pairs(type(s) == "table" and s.inhDis or {}) do used[tostring(k)] = true end
            if not a[bk] and type(s) == "table" and type(s.inds) == "table" and #s.inds > 0 then only[#only + 1] = bk end
        end
        for _, bk in ipairs(only) do
            local s, to, left = specs[bk], {}, {}
            specs[bk], seeded[bk] = nil, nil
            local fresh = ns.BM2_SpecInds(bk) or {}
            for _, ind in ipairs(s.inds) do if ind.anchorTo ~= nil then to[ind.anchorTo] = true end end
            for _, ind in ipairs(s.inds) do
                local same = false
                for _, f in ipairs(fresh) do same = same or EllesmereUI.CompareSameDeep(f, ind) end
                if not same or to[ind.id] or used[bk .. ":" .. tostring(ind.id)] then left[#left + 1] = ind end
            end
            if #left < #s.inds then held[specs][bk] = s end
            if #left == 0 and next(s.inhDis or {}) == nil then
                specs[bk], seeded[bk] = nil, nil
            else
                specs[bk], seeded[bk] = { nextId = s.nextId, inds = left, inhDis = s.inhDis }, true
            end
        end
    end
    -- A copy of an override layer; one from before this manager is converted, as
    -- its first use does (_ERF_BM2ApplyLayer; WoW Forever starts it blank).
    local function LayerCopy(layer)
        local l, fv = EllesmereUI.Lite.DeepCopy(layer), EllesmereUI.FvBW
        if type(l.bm2) ~= "table" and not (fv and fv.BlankLayer(l)) then
            l.bm2 = ns.BM2_ConvertLegacySet(l.indicators or {}, l.displayMode)
        end
        return l
    end
    local function Prepare(copy, live, root)
        if ns.db then
            local keep = ns.db.profile
            ns.db.profile = copy
            pcall(ns.BM2_GetFilter, 0)
            -- and the spells the addon added to its own filters since B was loaded
            -- (WoW Forever: this places its starters too, for a saved profile
            -- only, and writes its override layers: a throwaway one of copies)
            local profs, tmp = EllesmereUI.IS_FOREVER and EllesmereUIDB and EllesmereUIDB.profiles, "\31compare"
            if profs then
                profs[tmp] = { addons = { EllesmereUIRaidFrames = copy } }
                for _, k in ipairs({ "specBmOverrides", "condBmOverrides" }) do
                    local st = root and root[k]
                    if type(st) == "table" then profs[tmp][k] = EllesmereUI.Lite.DeepCopy(st) end
                end
            end
            if ns.BM2_Filters then pcall(ns.BM2_Filters) end
            if profs then profs[tmp] = nil end
            ns.db.profile = keep
            ns.BM2_Invalidate()
        end
        local done = layered[copy] or {}
        layered[copy] = done
        local layer, name = EllesmereUI.CompareLayer("specBmOverrides")
        if layer and copy.bm2 and done.bm ~= name then
            done.bm = name
            local l = LayerCopy(layer)
            copy.bm2.specs, copy.bm2.seeded = l.bm2.specs or {}, l.bm2.seeded or {}
            copy.bmDisplayMode, copy.bmIconZoom = l.displayMode or "custom", l.iconZoom or 0.08
        end
        layer, name = EllesmereUI.CompareLayer("specDmOverrides")
        if layer and type(layer.dm) == "table" and done.dm ~= name then
            done.dm = name
            copy.dmDebuff = EllesmereUI.Lite.DeepCopy(layer.dm)
        end
        if ns.db then
            local keep = ns.db.profile
            ns.db.profile = copy
            -- the Debuff Manager's one-time conversions, on the painted layer too
            if ns.DM_Active then pcall(ns.DM_Active) end
            local ok, err = pcall(Starters, copy, live)
            ns.db.profile = keep
            ns.BM2_Invalidate()
            if not ok then geterrorhandler()(err) end
        end
    end
    local function Align(copy, live)
        local specs = type(copy.bm2) == "table" and copy.bm2.specs
        local aSpecs = live and type(live.bm2) == "table" and live.bm2.specs or {}
        if type(specs) ~= "table" then return end
        local dead, maps = {}, {}
        for _, s in pairs(aSpecs) do
            for k in pairs(type(s) == "table" and s.inhDis or {}) do
                local g, id = tostring(k):match("^(.-):(.+)$")
                if g then dead[g] = dead[g] or {}; dead[g][Num(id)] = true end
            end
        end
        local function Same(a, b) return a.type == b.type and a.name == b.name end
        for bk, s in pairs(specs) do
            if type(s) == "table" and type(s.inds) == "table" then
                local a = type(aSpecs[bk]) == "table" and aSpecs[bk] or {}
                -- the shipped starters keep their number whatever they are called
                local n = bk == "nonhealer" and 1 or SPEC_BY_KEY[bk] and 3 or EllesmereUI.IS_FOREVER and bk == "allspecs" and 2 or 0
                local map = EllesmereUI.CompareRenumber({ { a = a.inds, b = s.inds, same = Same, pin = function(x, y)
                    return x.type == y.type and type(x.id) == "number" and x.id <= 1000000 + n
                        and (STARTER[x.name or ""] or STARTER[y.name or ""]) or false
                end } }, a.nextId, dead[bk])
                maps[bk] = map
                for _, ind in ipairs(s.inds) do
                    if ind.anchorTo ~= nil then ind.anchorTo = map[ind.anchorTo] end
                end
            end
        end
        for _, s in pairs(specs) do
            if type(s) == "table" and type(s.inhDis) == "table" then
                local t = {}
                for k, v in pairs(s.inhDis) do
                    local g, id = tostring(k):match("^(.-):(.+)$")
                    local to = g and maps[g] and maps[g][Num(id)]
                    if to then t[g .. ":" .. tostring(to)] = v end
                end
                s.inhDis = t
            end
        end
    end
    EllesmereUI._compareAlign.EllesmereUIRaidFrames = function(copy, live, root)
        Prepare(copy, live, root)
        -- the preview keeps its mode under B (as ns._RFPvMode): B's would
        -- show the overlay's box beside a real preview
        copy.previewMode = live and live.previewMode
        if ns.DMP_CompareAlign then ns.DMP_CompareAlign(copy, live) end
        Align(copy, live)
    end

    -- The indicators only B has, as tiles and import lines (CompareGhostTiles).
    local function Name(ind)
        local ti = INDICATOR_TYPE_MAP[ind.type]
        return ind.name and EllesmereUI.L(ind.name) or EllesmereUI.L(ti and ti.name or tostring(ind.type))
    end
    local function Inds(p, bk)
        local s = p and type(p.bm2) == "table" and type(p.bm2.specs) == "table" and p.bm2.specs[bk]
        return type(s) == "table" and type(s.inds) == "table" and s.inds or {}
    end
    local function Find(bk, id)
        for _, ind in ipairs(Inds(ns.db.profile, bk)) do if ind.id == id then return ind end end
    end
    local function BCopy()   -- B's copy, A's name, B's name
        if EllesmereUI.CompareOtherProfile then return EllesmereUI.CompareOtherProfile("EllesmereUIRaidFrames") end
    end
    local FIELDS = { "filters", "negFilters", "filterColors" }
    local function Plan(e, copy)
        local b, a = copy or BCopy(), ns.db.profile.bm2
        return EllesmereUI.CompareFilters(e.src, FIELDS, b and b.bm2 and b.bm2.filters and b.bm2.filters.list, a and a.filters and a.filters.list)
    end
    -- The indicator ind is anchored to, where A lacks it.
    local function Target(bk, ind)
        local to = ind.anchorTo
        if to == nil or Find(bk, to) then return nil end
        local b = BCopy()
        for _, x in ipairs(Inds(b, bk)) do if x.id == to then return x end end
    end
    -- A custom Buff Manager (Take.Manager): layer as a Raid Frames profile, on
    -- the filters of p. buckets: these opened too, as a visit fills them with
    -- the starters.
    local function AsProfile(layer, p, buckets)
        local out = { bm2 = {} }
        local l = LayerCopy(layer)
        for k, v in pairs(p and p.bm2 or {}) do out.bm2[k] = v end
        out.bm2.specs, out.bm2.seeded = l.bm2.specs or {}, l.bm2.seeded or {}
        out.bmDisplayMode, out.bmIconZoom = l.displayMode or "custom", l.iconZoom or 0.08
        if buckets then
            local keep = ns.db.profile
            ns.db.profile = out
            local ok, err = pcall(function() for bk in pairs(buckets) do ns.BM2_SpecInds(bk) end end)
            ns.db.profile = keep
            ns.BM2_Invalidate()
            if not ok then geterrorhandler()(err) end
        end
        return out, l
    end
    local function Buckets(l, out)
        for bk in pairs(type(l.bm2) == "table" and l.bm2.specs or {}) do out[bk] = true end
        return out
    end
    -- fn(plan, indicator) for each indicator of specs: B's filters against A's
    local function EachPlan(specs, copy, fn)
        for _, s in pairs(specs) do
            for _, ind in ipairs(type(s) == "table" and s.inds or {}) do fn(Plan({ src = ind }, copy), ind) end
        end
    end
    local Manager = { spec = "specBmOverrides", cond = "condBmOverrides", name = "Custom Buff Manager",
        same = function(lb, la, copy)
            local all = Buckets(la, Buckets(lb, {}))
            local b, a = AsProfile(lb, copy, all), AsProfile(la, ns.db.profile, all)
            if b.bmDisplayMode ~= a.bmDisplayMode or b.bmIconZoom ~= a.bmIconZoom then return false end
            Align(b, a)
            local lacks = false
            EachPlan(b.bm2.specs, copy, function(plan, ind)
                if #plan.new > 0 then lacks = true else plan.Put(ind) end
            end)
            if lacks then return false end
            for _, x in ipairs({ a, b }) do
                for bk, s in pairs(x.bm2.specs) do
                    x.bm2.specs[bk] = (#(s.inds or {}) > 0 or next(s.inhDis or {})) and { s.inds or {}, s.inhDis or {} } or nil
                end
            end
            return EllesmereUI.CompareSameDeep(a.bm2.specs, b.bm2.specs)
        end,
        filters = function(lb, copy)
            local new, other, seen = {}, {}, {}
            EachPlan(AsProfile(lb, copy).bm2.specs, copy, function(plan)
                for _, f in ipairs(plan.new) do
                    if not seen[f] then seen[f] = true; new[#new + 1] = tostring(f.name) end
                end
                for _, n in ipairs(plan.other) do
                    if not seen[n] then seen[n] = true; other[#other + 1] = tostring(n) end
                end
            end)
            return new, other
        end,
        put = function(lb, copy)
            -- with every bucket A has opened: a visit of the page would add them
            -- to the manager, and undo takes that for a change by hand
            local x, l = AsProfile(lb, copy, Buckets(ns.db.profile, {}))
            l.bm2.specs, l.bm2.seeded = x.bm2.specs, x.bm2.seeded
            EachPlan(l.bm2.specs, copy, function(plan, ind)
                plan.Put(ind, function(f) return ns.BM2_AddFilter(f.name) end)
            end)
            return l
        end,
        live = function(p)
            return type(p.bm2) == "table" and { bm2 = { specs = p.bm2.specs, seeded = p.bm2.seeded },
                displayMode = p.bmDisplayMode, iconZoom = p.bmIconZoom } or nil
        end,
        -- other: the manager it is shown beside, its buckets opened here too
        view = function(l, p, a, other)
            local x = AsProfile(l, p, other and Buckets(l, Buckets(other, {})))
            p.bm2, p.bmDisplayMode, p.bmIconZoom = x.bm2, x.bmDisplayMode, x.bmIconZoom
            if a then Align(p, a) end
        end,
        uses = function(specs, key) return ns.BM_BucketReaches(specs, key) end,
        -- the indicators two views (B's on A's numbers) do not share or differ in
        diff = function(b, a)
            local out, all = {}, Buckets(a, Buckets(b, {}))
            local names = EllesmereUI.BuildSpecBucketRoster and EllesmereUI.BuildSpecBucketRoster(ns.BM_HealerRosterLead, ns.BM2_ForeverKey) or {}
            local bl, al = b.bm2.filters and b.bm2.filters.list, a.bm2.filters and a.bm2.filters.list
            local function Add(bk, ind, kind)
                local name = Name(ind)
                out[#out + 1] = { key = bk .. "\31" .. tostring(ind.id), bucket = bk, kind = kind,
                    text = names[bk] and EllesmereUI.Lf("%1$s: %2$s", names[bk], name) or name }
            end
            for bk in pairs(all) do
                local mine = {}
                for _, ind in ipairs(Inds(a, bk)) do mine[ind.id] = ind end
                for _, ind in ipairs(Inds(b, bk)) do
                    local o = mine[ind.id]
                    if o then
                        mine[ind.id] = nil
                        local x = EllesmereUI.Lite.DeepCopy(ind)
                        local plan = EllesmereUI.CompareFilters(x, FIELDS, bl, al)
                        if #plan.new == 0 then plan.Put(x) end
                        if #plan.new > 0 or not EllesmereUI.CompareSameDeep(o, x) then Add(bk, ind, "changed") end
                    else Add(bk, ind, "b") end
                end
                for _, ind in pairs(mine) do Add(bk, ind, "a") end
                -- an inherited one switched on or off for this spec
                local sa, sb = a.bm2.specs[bk], b.bm2.specs[bk]
                local da, db = sa and sa.inhDis or {}, sb and sb.inhDis or {}
                local seen = {}
                for _, t in ipairs({ da, db }) do
                    for k in pairs(t) do
                        local gk, id = tostring(k):match("^(.-):(.+)$")
                        if gk and not seen[k] and (da[k] and true or false) ~= (db[k] and true or false) then
                            seen[k] = true
                            for _, p in ipairs({ a, b }) do
                                for _, ind in ipairs(seen[k] ~= 1 and Inds(p, gk) or {}) do
                                    if tostring(ind.id) == id then
                                        seen[k] = 1
                                        out[#out + 1] = { key = gk .. "\31" .. id, bucket = bk, kind = "changed", switch = true,
                                            text = EllesmereUI.Lf("%1$s: %2$s", names[bk] or bk, Name(ind)) .. " (" .. EllesmereUI.L("Enabled") .. ")" }
                                    end
                                end
                            end
                        end
                    end
                end
            end
            return out
        end,
        changes = function(l, base, p, a)
            local all, out, num = Buckets(base, Buckets(l, {})), {}, {}
            local own, def = AsProfile(l, p, all).bm2.specs, AsProfile(base, p, all)
            -- the default's entries by the numbers A's page knows them under
            local x = a and EllesmereUI.Lite.DeepCopy(def) or nil
            for _, s in pairs(x and x.bm2.specs or {}) do
                for _, ind in ipairs(s.inds or {}) do ind._raw = ind.id end
            end
            if x then Align(x, a) end
            for bk, s in pairs(x and x.bm2.specs or {}) do
                for _, ind in ipairs(s.inds or {}) do num[bk .. ":" .. tostring(ind._raw)] = ind.id end
            end
            for bk in pairs(all) do
                local mine, seen = {}, {}
                for _, ind in ipairs(own[bk] and own[bk].inds or {}) do mine[ind.id] = ind end
                for _, ind in ipairs(def.bm2.specs[bk] and def.bm2.specs[bk].inds or {}) do
                    local o, kind = mine[ind.id], nil
                    if not (o and o.type == ind.type) then kind = "removed"
                    else
                        seen[ind.id] = true
                        if not EllesmereUI.CompareSameDeep(o, ind) then kind = "changed" end
                    end
                    if kind then
                        out[#out + 1] = { kind = kind, name = Name(ind),
                            key = bk .. "\31" .. tostring(num[bk .. ":" .. tostring(ind.id)] or ind.id) }
                    end
                end
                for id, ind in pairs(mine) do
                    if not seen[id] then out[#out + 1] = { kind = "added", name = Name(ind) } end
                end
            end
            return out
        end }
    EllesmereUI._compareTiles = EllesmereUI._compareTiles or {}
    EllesmereUI._compareTiles.EllesmereUIRaidFrames = EllesmereUI._compareTiles.EllesmereUIRaidFrames or {}
    EllesmereUI._compareTiles.EllesmereUIRaidFrames["Buff Manager"] = {
        title = "New indicators", new = "New indicator", keep = { nextId = true }, manager = Manager,
        entries = function(p)
            local out = {}
            local function Add(bk, group)
                for _, ind in ipairs(Inds(p, bk)) do
                    if ind.id ~= nil then
                        out[#out + 1] = { key = bk .. "\31" .. tostring(ind.id), bucket = bk, src = ind, name = Name(ind), group = group }
                    end
                end
            end
            local spec = Selected()
            if not spec then return out end
            Add(spec)
            for _, g in ipairs(ns.BM_InheritedGroupsFor(spec) or {}) do
                local info = ns.BM_GROUP_BUCKET_INFO[g]
                Add(g, info and EllesmereUI.L(info.name) or g)
            end
            return out
        end,
        face = function(ind)
            local spells = ns.BM2_ResolveSpells and ns.BM2_ResolveSpells(ind) or ind.spells or {}
            local names = {}
            for i, id in ipairs(spells) do
                if i > 8 then names[i] = EllesmereUI.Lf("and %1$d more", #spells - 8); break end
                names[i] = SPELL_NAME_BY_ID[id] or tostring(id)
            end
            local ti = INDICATOR_TYPE_MAP[ind.type]
            local head = EllesmereUI.L(ti and ti.name or tostring(ind.type))
            if ti and ti.placed and ind.position then
                head = head .. ", " .. EllesmereUI.L(POSITION_VALUES[ind.position:upper()] or ind.position)
            end
            local first = #spells > 0 and (ns.BM2_PreferredSpell and ns.BM2_PreferredSpell(ind, SelectedBucketClass()) or spells[1])
            return first and GetSpellIcon(first) or 136243, { head, #names > 0 and table.concat(names, ", ") or EllesmereUI.L("(no spells)") }
        end,
        room = function(bk) return math.max(0, MAX_PER_SPEC - #Inds(ns.db.profile, bk)) end,
        why = function(e)
            if e.src.type == "framealpha" then return EllesmereUI.L("This indicator type no longer exists") end
            if #Inds(ns.db.profile, e.bucket) >= MAX_PER_SPEC then
                return EllesmereUI.Lf("Maximum of %1$d indicators reached", MAX_PER_SPEC)
            end
        end,
        -- its anchor's target, that one's own and so on (keys)
        with = function(e)
            local out, seen, x = {}, { [e.src.id] = true }, Target(e.bucket, e.src)
            while x and not seen[x.id] do
                seen[x.id] = true
                out[#out + 1] = e.bucket .. "\31" .. tostring(x.id)
                x = Target(e.bucket, x)
            end
            return out
        end,
        rows = function(e)
            local out, to = {}, Target(e.bucket, e.src)
            local _, aName = BCopy()
            if to then
                out[1] = { anchor = Name(to), key = e.bucket .. "\31" .. tostring(to.id) }
            elseif e.src.anchorTo ~= nil then
                local mine = Find(e.bucket, e.src.anchorTo)
                if mine then out[1] = { text = EllesmereUI.Lf("Stays anchored to your '%1$s'", Name(mine)) } end
            end
            local plan = Plan(e)
            for _, f in ipairs(plan.new) do
                out[#out + 1] = { text = EllesmereUI.Lf("Also adds the filter '%1$s' to '%2$s'", tostring(f.name), aName or "?") }
            end
            for _, n in ipairs(plan.other) do
                out[#out + 1] = { warn = true, text = EllesmereUI.Lf("Uses your filter '%1$s', which has other spells", tostring(n)) }
            end
            return out
        end,
        has = function(e) return Find(e.bucket, e.src.id) ~= nil end,
        add = function(e)
            -- seeds a bucket A never opened: its starters come first
            ns.BM2_SpecInds(e.bucket)
            local bm = ns.db.profile.bm2
            if not bm.specs[e.bucket] then bm.specs[e.bucket] = { nextId = 1000001, inds = {} } end
            local spec = bm.specs[e.bucket]
            if #spec.inds >= MAX_PER_SPEC or Find(e.bucket, e.src.id) then return end
            local v = EllesmereUI.Lite.DeepCopy(e.src)
            Plan(e).Put(v, function(f) return ns.BM2_AddFilter(f.name) end)
            spec.inds[#spec.inds + 1] = v
            spec.nextId = max(spec.nextId or 0, v.id + 1)
            ns.BM2_Invalidate()
        end,
        -- after every line came: an anchor whose target stayed behind goes, its
        -- number may be handed out again
        settle = function(e)
            local v = Find(e.bucket, e.src.id)
            if v and v.anchorTo ~= nil and not Find(e.bucket, v.anchorTo) then v.anchorTo = nil end
        end,
        after = function()
            ns.BM2_Invalidate()
            RebuildLookup(ns.db)
            if ns.ReloadFrames then ns.ReloadFrames() end
        end,
    }
end
