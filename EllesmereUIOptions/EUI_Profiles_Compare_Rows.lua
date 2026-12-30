if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Profiles_Compare_Rows.lua
--
--  Compare Profiles: reads and counts the rows of every page, the
--  selector menus and the pass over all pages.
--  Loads after EUI_Profiles_Compare_Marks.lua; reads ns._compareInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._compareInternals
-- EUI_Profiles_Compare.lua or an earlier part of it failed to load.
if not I or I.broken then return end
I.broken = true

local PP = EllesmereUI.PanelPP
local L = EllesmereUI.L
local AccDiffers, AlignCopy, ApplyOverrides = I.AccDiffers, I.AlignCopy, I.ApplyOverrides
local BuildCopy, ChipText, CMP_B, CMP_G = I.BuildCopy, I.ChipText, I.CMP_B, I.CMP_G
local CMP_R, RawOf = I.CMP_R, I.RawOf
local Excluded, FS, GatedOff, LiveProfileOf = I.Excluded, I.FS, I.GatedOff, I.LiveProfileOf
local Ov, Pack, POSITION_KEYS, ProfilesDB = I.Ov, I.Pack, I.POSITION_KEYS, I.ProfilesDB
local PS, ReadAccessor, ResolveBGid = I.PS, I.ReadAccessor, I.ResolveBGid
local ROOT_MODULES, S, Same, SameDeep = I.ROOT_MODULES, I.S, I.Same, I.SameDeep
local SegKey, Segments, UnderB, UnderBKey = I.SegKey, I.Segments, I.UnderB, I.UnderBKey
local AccentRGB, AnchorNames, FrameText = I.AccentRGB, I.AnchorNames, I.FrameText
local Ghosts, HideCard, HideMark = I.Ghosts, I.HideCard, I.HideMark
local RowShowsDiff, ShortName, ShowMark = I.RowShowsDiff, I.ShortName, I.ShowMark
local Strike, Take, UpdateBanner = I.Strike, I.Take, I.UpdateBanner

-------------------------------------------------------------------------------
--  The walk
-------------------------------------------------------------------------------
local function IsExcludedPage()
    local module = EllesmereUI:GetActiveModule()
    local ex = Excluded(module)
    if ex == true then return true end
    if type(ex) == "table" then
        local page = EllesmereUI:GetActivePage()
        return (page and ex[page]) and true or false
    end
    return false
end

-- Compare Profiles: the cfg a region counts with. A Compare-only cfg
-- (_cmpCfg) wins over the slot's Spec Overrides cfg; its cogs' settings
-- (EllesmereUI.CompareCogCfg) join it as one row, built
-- once per pair. A list of elements (_cmpItems, EllesmereUI.CompareItems)
-- rides on the result as cmpItems, a row gate (_cmpShown,
-- EllesmereUI.CompareGateRows) as cmpShown. rawget: absorbers answer every
-- other key.
do
    local joined = setmetatable({}, { __mode = "k" })
    local withItems = setmetatable({}, { __mode = "k" })
    local gated = setmetatable({}, { __mode = "k" })
    -- A Compare-only cfg over a placeholder slot (a checklist's stand-in
    -- dropdown): the slot's other settings (inline swatches, added
    -- accessors) join it, only the placeholder is left out.
    local held = setmetatable({}, { __mode = "k" })
    local function OverPlaceholder(cfg, cap)
        local accs = type(cap) == "table" and cap.accessors
        local base = accs and accs[1]
        local vals = type(base) == "table" and base.values
        if not (type(vals) == "table" and (vals.__placeholder ~= nil or vals._placeholder ~= nil)) then return cfg end
        local j = held[cfg]
        if j and j.cap == cap and j.n == #accs then return j.cfg end
        local out = {}
        for k, v in pairs(cfg) do out[k] = v end
        out.type, out.accessors = "multi", {}
        for _, a in ipairs(cfg.accessors or { cfg }) do out.accessors[#out.accessors + 1] = a end
        local has = {}   -- a setting the Compare-only cfg brings itself joins once
        for _, a in ipairs(out.accessors) do if a.getValue then has[a.getValue] = true end end
        for i = 2, #accs do
            if not has[accs[i].getValue or false] then out.accessors[#out.accessors + 1] = accs[i] end
        end
        held[cfg] = { cap = cap, n = #accs, cfg = out }
        return out
    end
    local function SlotCfg(region)
        local cfg = rawget(region, "_cmpCfg")
        if type(cfg) == "function" then   -- left by a build while Compare was off
            cfg = cfg()
            rawset(region, "_cmpCfg", cfg)
        end
        if type(cfg) == "table" then cfg = OverPlaceholder(cfg, rawget(region, "_captureCfg")) end
        cfg = cfg or rawget(region, "_captureCfg")
        if type(cfg) ~= "table" or cfg.noCapture then cfg = nil end
        -- a widget whose value is more than its choice (Max Duration's seconds,
        -- Visibility's checklist), alone or with other settings in its slot
        -- (a function: made now, so a build without Compare costs nothing)
        local function Own(a)
            if type(a.cmpCfg) == "function" then a.cmpCfg = a.cmpCfg() end
            return a.cmpCfg or a
        end
        cfg = cfg and Own(cfg)
        local own = cfg and cfg.accessors
        for i = 1, own and #own or 0 do
            if own[i].cmpCfg then
                local k = held[own]
                if not (k and k.n == #own) then
                    local accs = {}
                    for x, a in ipairs(own) do accs[x] = Own(a) end
                    k = { n = #own, cfg = { type = "multi", text = cfg.text, accessors = accs } }
                    held[own] = k
                end
                cfg = k.cfg
                break
            end
        end
        -- a swatch list's chosen swatch (EllesmereUI.CompareSwatchChoice)
        local ch = rawget(region, "_cmpChoice")
        for i = type(ch) == "table" and #ch or 0, 1, -1 do
            if type(ch[i]) == "function" then
                local acc = ch[i]()
                if acc then ch[i] = acc else table.remove(ch, i) end
            end
        end
        if type(ch) == "table" and #ch > 0 then
            local k = held[ch]
            if not (k and k.base == cfg and k.n == #ch) then
                local accs = {}
                for _, a in ipairs(cfg and (cfg.accessors or { cfg }) or {}) do accs[#accs + 1] = a end
                for _, a in ipairs(ch) do accs[#accs + 1] = a end
                k = { base = cfg, n = #ch, cfg = { type = "multi", text = cfg and cfg.text or ch[1].text, accessors = accs } }
                held[ch] = k
            end
            cfg = k.cfg
        end
        local extra = EllesmereUI.CompareCogCfg and EllesmereUI.CompareCogCfg(region)
        if type(extra) ~= "table" then return cfg end
        if not cfg then return extra end
        local j = joined[extra]
        if j and j.base == cfg and j.n == #extra.accessors then return j.cfg end
        local accs = {}
        for _, a in ipairs(cfg.accessors or { cfg }) do accs[#accs + 1] = a end
        for _, a in ipairs(extra.accessors) do accs[#accs + 1] = a end
        j = { base = cfg, n = #extra.accessors, cfg = { type = "multi", text = cfg.text, accessors = accs } }
        joined[extra] = j
        return j.cfg
    end
    local function ItemsCfg(region)
        local cfg = SlotCfg(region)
        local items = rawget(region, "_cmpItems")
        if type(items) ~= "table" then return cfg end
        local j = withItems[items]
        if j and j.base == cfg then return j.cfg end
        j = { base = cfg, cfg = { type = "multi", text = cfg and cfg.text or items.text,
            accessors = cfg and (cfg.accessors or { cfg }) or {}, cmpItems = items.fn,
            cmpItemsText = items.text, cmpItemsSrc = items } }
        withItems[items] = j
        return j.cfg
    end
    function EllesmereUI.CompareSlotCfg(region)
        if type(region) ~= "table" then return nil end
        local cfg = ItemsCfg(region)
        local shown = rawget(region, "_cmpShown")
        if not cfg or type(shown) ~= "function" then return cfg end
        local both = rawget(region, "_cmpBoth") and true or nil
        local j = gated[region]
        if j and j.base == cfg and j.fn == shown and j.both == both then return j.cfg end
        j = { base = cfg, fn = shown, both = both, cfg = { type = "multi", text = cfg.text,
            accessors = cfg.accessors or { cfg }, cmpItems = cfg.cmpItems, cmpShown = shown,
            cmpItemsText = cfg.cmpItemsText, cmpItemsSrc = cfg.cmpItemsSrc, cmpBoth = both } }
        gated[region] = j
        return j.cfg
    end
    -- EllesmereUI.CompareGateRows(parent, from, fn, to, both): the rows built
    -- on parent after the mark from (EllesmereUI.CompareRowMark), up to the
    -- mark to (an entry only A has) read as unset in a profile where fn() is
    -- false; with both they are compared only where fn() is true in A and B
    -- (a bar on Never: its settings take no effect). A live mark keeps each child's pool
    -- generation: a rebuilt page reuses its frames, so a row built after the
    -- mark is one handed out (or made) since, wherever it sits among the
    -- children. In a hidden build a mark counts the pass's stand-in regions.
    local function PassRows()
        return EllesmereUI._PrebuildRows and EllesmereUI._PrebuildRows()
    end
    local function GenOf(kid)
        local Pool = EllesmereUI._Pool
        return Pool and Pool.Gen and Pool.Gen(kid) or false
    end
    function EllesmereUI.CompareRowMark(parent)
        local rows = PassRows()
        if rows then return #rows end
        local gens = {}
        for _, kid in ipairs({ parent:GetChildren() }) do gens[kid] = GenOf(kid) end
        return gens
    end
    local function Gate(row, fn, both)
        for _, rgn in ipairs({ row, rawget(row, "_leftRegion") or false, rawget(row, "_midRegion") or false,
            rawget(row, "_rightRegion") or false }) do
            if type(rgn) == "table" then
                rawset(rgn, "_cmpShown", fn)
                rawset(rgn, "_cmpBoth", both and true or nil)
            end
        end
    end
    function EllesmereUI.CompareGateRows(parent, from, fn, to, both)
        if type(parent) ~= "table" or type(fn) ~= "function" then return end
        local rows = PassRows()
        if rows then
            if type(from) ~= "number" then return end
            local last = type(to) == "number" and to or #rows
            for i = from + 1, math.min(last, #rows) do Gate(rows[i], fn, both) end
            return
        end
        if type(from) ~= "table" then return end
        for _, kid in ipairs({ parent:GetChildren() }) do
            local was, now = from[kid], GenOf(kid)
            if type(to) == "table" then now = to[kid] end
            if now ~= nil and (was == nil or was ~= now) then Gate(kid, fn, both) end
        end
    end
    -- CompareItems: elements a profile may have or lack, read under A and B.
    -- fn() -> { { key, text, value, chip, copy, idle, pairOnly, diffTip }, ... }
    -- (idle: no effect there; pairOnly: only where both have it; diffTip(a, b):
    -- the line's tooltip, and what B reads where both chips are equal). Each
    -- differing one counts a row. put(key, data) writes B's into A (nil removes it,
    -- for undo; put = true: the checklist on rgn ticks its box). ready(key): why A
    -- cannot take it now. menu: the dropdown lists what only B has
    -- (CompareListExtras). after: run by an import's undo and redo.
    function EllesmereUI.CompareItems(rgn, label, fn, put, ready, menu, after)
        if type(rgn) ~= "table" or type(fn) ~= "function" then return end
        rawset(rgn, "_cmpItems", { text = label, fn = fn, put = put, ready = ready, menu = menu and true or nil, after = after })
        if EllesmereUI._PrebuildSink then EllesmereUI._PrebuildSink(rgn) end
    end

    -- A spell list as an element (e: key, text, idle, put(copy)). The ticked
    -- spells are compared; the import replaces the whole list, unticked ones
    -- too. mine: the spells shown from your own casts only.
    function EllesmereUI.CompareSpellList(e, list, mine)
        local on, own, ids, all, n = {}, {}, {}, {}, 0
        for id, v in pairs(list or {}) do
            ids[id] = v == true
            all[id] = mine and mine[id] or nil
            if v == true then on[id], own[id], n = true, all[id], n + 1 end
        end
        e.value, e.copy = { ids = on, mine = own }, { ids = ids, mine = all }
        e.chip = n == 0 and EllesmereUI.L("None") or n == 1 and EllesmereUI.L("1 spell") or EllesmereUI.Lf("%1$d spells", n)
        e.diffTip = function(a, b)
            return EllesmereUI.CompareSpellDiff(a and a.ids, b and b.ids, a and a.mine, b and b.mine)
        end
        return e
    end

    -- The lists of a Tracked Auras popup (EllesmereUI.ShowTrackedAurasPopup) on
    -- the slot that opens it, one element per column. store(key): the table that
    -- holds them in the profile read, or nil (key: the element an import writes).
    -- k: its keys, inc, exc, one and mine (opt-in) or any (opt-out), and pre, what
    -- the elements' own keys start with. changed: the popup's own reapply. buffs: the
    -- column titles. more(out): elements beside them ({ put = } writes one).
    function EllesmereUI.CompareAuraLists(rgn, label, store, k, changed, buffs, more)
        local function Elements(key)
            local s, out = store(key), {}
            if not s then return out end
            local pre = k.pre or ""
            local inc, mine, some = s[k.inc] or {}, {}, false
            for id, v in pairs(inc) do
                if k.mine then mine[id] = s[k.mine] and s[k.mine][id] or nil
                else mine[id] = not (s[k.any] and s[k.any][id]) or nil end
                some = some or v == true
            end
            out[1] = EllesmereUI.CompareSpellList({ key = pre .. "inc",
                text = buffs and EllesmereUI.L("Included Buffs") or EllesmereUI.L("Included Debuffs"),
                put = function(t, c)
                    t[k.inc] = next(c.ids) and c.ids or nil
                    local flags = {}
                    for id in pairs(c.ids) do
                        if k.mine then flags[id] = c.mine[id] else flags[id] = not c.mine[id] or nil end
                    end
                    t[k.mine or k.any] = next(flags) and flags or nil
                    -- a spell is in one list only
                    for id in pairs(t[k.exc] and c.ids or {}) do t[k.exc][id] = nil end
                end }, inc, mine)
            out[2] = EllesmereUI.CompareSpellList({ key = pre .. "exc",
                text = buffs and EllesmereUI.L("Excluded Buffs") or EllesmereUI.L("Excluded Debuffs"),
                put = function(t, c)
                    t[k.exc] = next(c.ids) and c.ids or nil
                    for id in pairs(t[k.inc] and c.ids or {}) do t[k.inc][id] = nil end
                end }, s[k.exc])
            local one = s[k.one] ~= false
            out[3] = { key = pre .. "one", text = EllesmereUI.L("One Icon per Spell"), value = one, copy = { on = one }, idle = not some,
                chip = one and EllesmereUI.L("On") or EllesmereUI.L("Off"),
                put = function(t, c) if c.on then t[k.one] = nil else t[k.one] = false end end }
            if more then more(out, s) end
            return out
        end
        EllesmereUI.CompareItems(rgn, label, function() return Elements() end, function(key, c)
            local s = store(key)
            if not (s and type(c) == "table") then return end
            for _, e in ipairs(Elements(key)) do
                if e.key == key then e.put(s, c); break end
            end
            changed()
        end, nil, nil, changed)
    end
end

-- Whether a frame belongs to the page: shown, or hidden by the page's search or
-- Only differences, which keep the anchor of every row they lay out (_origAnchor,
-- ApplyInlineSearch). The counts are those of the whole page. With neither on, a
-- hidden row was hidden by the page itself (it keeps an anchor from before).
-- filtered: a cached page still holds the rows one of them hid when it was left.
local function OnPage(kid, filtered)
    if kid:IsShown() then return true end
    local box = EllesmereUI._tabBar and EllesmereUI._tabBar._searchBox
    if not (filtered or S.onlyDiff or box and box:GetText() ~= "") then return false end
    if not kid._origAnchor or kid._searchIgnore then return false end
    local Pool = EllesmereUI._Pool
    return not (Pool and Pool.IsIdle and Pool.IsIdle(kid))
end

-- The page's slots with a capture cfg, in walk order; every other frame of it
-- loses a stale marker on the way (pooled regions change use). A Compare-only
-- cfg (_cmpCfg) wins over the slot's Spec Overrides cfg (a checklist's placeholder),
-- a cog's checklists join it (EllesmereUI.CompareSlotCfg).
local function CollectSlots(frame, out, forceOff)
    if EllesmereUI.CompareSlotCfg(frame) and not forceOff then
        out[#out + 1] = frame
    elseif frame._euiCmpMark then
        HideMark(frame)
    end
    local kids = { frame:GetChildren() }
    for i = 1, #kids do
        local kid = kids[i]
        if OnPage(kid) then CollectSlots(kid, out, forceOff) end
    end
end

local function Accessors(cfg)
    return cfg.accessors or { cfg }
end

-- Every accessor of each cfg, read in the current profile state; gated
-- accessors also read their gate (GatedOff). acc.cmpShown() false: the
-- setting shows nothing in this profile (a hidden text), read as unset.
-- folder, tr (one table for a page's A and B read): override lines (Ov).
local function ReadCfgs(cfgs, folder, tr)
    local vals = {}
    local ov = folder and tr and (S.ovCand[folder] or S.ovCond[folder])
    if ov then Ov.Trace(cfgs, tr) end
    for i = 1, #cfgs do
        local accs = Accessors(cfgs[i])
        local row = {}
        -- a gated row (cmpShown on the cfg): every setting unset where it is off
        local gOk, gShown = true, true
        if cfgs[i].cmpShown then gOk, gShown = pcall(cfgs[i].cmpShown) end
        local rowOff = gOk and gShown == false
        row.off = rowOff or nil
        for j = 1, #accs do
            local acc = accs[j]
            local okS, shown = true, not rowOff
            if acc.cmpShown and not rowOff then okS, shown = pcall(acc.cmpShown) end
            -- hid: a setting this profile does not show (RowDiffs' bundle); was: what it holds
            row[j] = (okS and shown == false) and { n = 1, hid = true, was = not rowOff and ReadAccessor(acc) or nil } or ReadAccessor(acc)
            if acc.cmpGate then
                local ok, on = pcall(acc.cmpGate)
                row.gate = row.gate or {}
                row.gate[j] = ok and on == true
            end
            -- a swatch of a choice list (cmpSwatch): is it the chosen one
            local sc = acc.cmpSwatch
            if sc and type(sc.onClick) == "function" and type(sc.refreshAlpha) == "function" then
                local ok, a = pcall(sc.refreshAlpha)
                row.lit = row.lit or {}
                if ok and type(a) == "number" then row.lit[j] = a >= 0.99 end
            end
            -- a color a switch beside it turns off (cmpUsed): as one not chosen
            if acc.cmpUsed then
                local ok, on = pcall(acc.cmpUsed)
                row.lit = row.lit or {}
                if ok then row.lit[j] = on and true or false end
            end
            local keys = ov and Ov.Keys(acc, folder, tr)
            if keys then
                row.ov = row.ov or {}
                row.ov[j] = Ov.Read(acc, folder, keys)
            end
            -- a slot's content in B with B's overrides for this spec (RowDiffs' slotGone)
            if ov and S.swapped and S.ovB and acc.cmpGone then
                local all = {}
                for fk in pairs(S.ovB) do if fk:find(folder .. FS, 1, true) == 1 then all[#all + 1] = fk end end
                local function Shown() return (not acc.cmpShown or acc.cmpShown()) and acc.getValue() or nil end
                row.spec = Ov.Read({ getValue = Shown }, folder, { all = all, cand = all }).p
            end
        end
        if cfgs[i].cmpItems then
            local ok, list = pcall(cfgs[i].cmpItems)
            local items = { map = {}, order = {} }
            for _, it in ipairs(ok and type(list) == "table" and list or {}) do
                if type(it) == "table" and it.key ~= nil and items.map[it.key] == nil then
                    items.map[it.key] = it
                    items.order[#items.order + 1] = it.key
                end
            end
            row.items = items
        end
        vals[i] = row
    end
    return vals
end

local function RowTitle(cfg)
    local accs = Accessors(cfg)
    return L(cfg.text or (accs[1] and accs[1].text) or "Setting")
end

-- acc.cmpGone(v): the value shows nothing (a Nameplates text position set
-- to Remove), so it counts as missing like nil.
local function GoneIn(acc, v)
    if v == nil or not acc.cmpGone then return false end
    local ok, gone = pcall(acc.cmpGone, v)
    return ok and gone == true
end

-- A read value (p, packed) that is not there. A switch never touched reads
-- as off, unless the profile does not show it (p.hid).
function Take.Unset(acc, p)
    return p[1] == nil and (p.hid or not (acc.type == "toggle" or acc.type == "checkbox")) and true or false
end

-- A setting's name on the card; a cog's setting: its cog or list name
-- first, each translated.
local function PartOf(acc, cfg)
    return (acc.cmpPre and acc.text) and EllesmereUI.Lf("%1$s: %2$s", L(acc.cmpPre), L(acc.text))
        or L(acc.text or cfg.text or "Value")
end

-- A color B stores without having chosen it (Class Colored is on) shows
-- nothing there, only its opacity may (a border keeps it in every mode):
-- A's color with B's opacity, or nil where the swatch has none.
function Take.OpacityOnly(acc, pa, pb)
    if not (acc.hasAlpha and pa and pb and type(pa[1]) == "number" and type(pb[1]) == "number") then return nil end
    return { n = 4, pa[1], pa[2], pa[3], pb[4] or 1 }, pa[4] or 1
end
-- The swatches of acc's choice list in cfg, and the lit one clicked: again
-- where a click on it switched it off.
function Take.SwatchesOf(cfg, acc)
    for _, c in ipairs(acc.cmpSwatch and Accessors(cfg) or {}) do
        for _, sc in ipairs(c.cmpSwatches or {}) do
            if sc == acc.cmpSwatch then return c.cmpSwatches end
        end
    end
end
function Take.Lit(sc)
    if type(sc.onClick) ~= "function" or type(sc.refreshAlpha) ~= "function" then return false end
    local ok, a = pcall(sc.refreshAlpha)
    return ok and type(a) == "number" and a >= 0.99
end
function Take.ClickLit(sc)
    for _ = 1, 2 do
        sc.onClick({ _eabOrigClick = function() end })
        if Take.Lit(sc) then return end
    end
end

-- The settings of one row that differ ({ part, a, b } in accessor order), or nil.
local function RowDiffs(cfg, aRow, bRow)
    -- a row gated for both (cmpBoth): off in either profile, nothing to compare
    if cfg.cmpBoth and (aRow.off or bRow.off) then return nil end
    local accs = Accessors(cfg)
    local diffs, slotGone
    -- Same-named controls of one row (a style and its colour without names
    -- of their own): the first keeps the name, the others add their type.
    -- Controls from different sections of a cog (cmpSec) all add the section.
    -- A list's boxes (cmpGroup) show as the list's one line, never by their
    -- own names: a swatch named like a box keeps its plain name.
    local parts, used, sec = {}, {}, {}
    for j = 1, #accs do
        if not accs[j].cmpGroup then
            local p, s = PartOf(accs[j], cfg), accs[j].cmpSec or false
            if sec[p] == nil then sec[p] = s elseif sec[p] ~= s then sec[p] = true end
        end
    end
    for j = 1, #accs do
        local p = PartOf(accs[j], cfg)
        if not accs[j].cmpGroup then
            if sec[p] == true and accs[j].cmpSec then p = EllesmereUI.Lf("%1$s (%2$s)", p, L(accs[j].cmpSec)) end
            if used[p] then
                local base = EllesmereUI.Lf("%1$s: %2$s", p, L(accs[j].type == "colorpicker" and "Color" or "Value"))
                local n = 1
                p = base
                while used[p] do n = n + 1; p = base .. " " .. n end
            end
            used[p] = true
        end
        parts[j] = p
    end
    for j = 1, #accs do
        local acc = accs[j]
        local differs, sa, sb = false, nil, nil
        local only, was   -- a color B has not chosen: its opacity alone
        if GatedOff(acc, j, aRow, bRow) then differs = false
        elseif bRow.lit and bRow.lit[j] == false then   -- B does not use this color
            only, was = Take.OpacityOnly(acc, aRow[j], bRow[j])
            differs = only ~= nil and not Same(was, only[4])
        else
            differs, sa, sb = AccDiffers(acc, aRow[j], bRow[j])
        end
        -- one A only hides, set as in B: nothing to import, no difference (not a
        -- slot's content, cmpGone; one only B hides stays: A shows a row B lacks)
        local pa, pb = aRow[j], bRow[j]
        if differs and pa.hid and pa.was and not acc.cmpGone and not pb.hid and not AccDiffers(acc, pa.was, pb) then differs = false end
        if differs then
            diffs = diffs or {}
            -- colour values also hand the card their rgb (its swatch)
            local ta, ar, ag, ab = ChipText(acc, aRow[j])
            local tb, br, bg, bb = ChipText(acc, bRow[j])
            if only then
                ta, tb = math.floor(was * 100 + 0.5) .. "%", math.floor(only[4] * 100 + 0.5) .. "%"
                ar, br = nil, nil
            end
            local av, bv = aRow[j][1], bRow[j][1]
            local bGone = (Take.Unset(acc, bRow[j]) and av ~= nil) or (GoneIn(acc, bv) and not GoneIn(acc, av))
            -- an order: the shared keys' labels, one card line per few entries
            local aList, bList
            if sa then
                local la, lb = aRow[j][2] or {}, bRow[j][2] or {}
                aList, bList = {}, {}
                for i = 1, #sa do aList[i] = L(la[sa[i]] or lb[sa[i]] or tostring(sa[i])) end
                for i = 1, #sb do bList[i] = L(lb[sb[i]] or la[sb[i]] or tostring(sb[i])) end
                ta, tb, bGone = table.concat(aList, ", "), table.concat(bList, ", "), false
            end
            diffs[#diffs + 1] = {
                part = only and EllesmereUI.Lf("%1$s: %2$s", parts[j], EllesmereUI.L("Opacity")) or parts[j], opacity = only,
                a = ta or "?", aR = ar, aG = ag, aB = ab,
                b = tb or "?", bR = br, bG = bg, bB = bb,
                -- slotGone: the slot's own content (cmpGone) is missing in B,
                -- so the whole slot is, whatever its colours or size say.
                bGone = bGone, slotGone = (bGone and acc.cmpGone) and true or nil,
                acc = j, aList = aList, bList = bList,
                accRef = acc,   -- a cog popup marks its row (CompareCogRows)
                -- a value's own colour (cmpTint(v, isB) -> r, g, b: Show / Hide lanes)
                aTint = acc.cmpTint and Pack(pcall(acc.cmpTint, av, false)) or nil,
                bTint = acc.cmpTint and Pack(pcall(acc.cmpTint, bv, true)) or nil,
            }
        end
    end
    -- A list's boxes (cmpGroup): one line at its first differing box with
    -- each side's ticked entries (two lanes: shown first, then "Hide: x");
    -- its import sets every differing box (list: their accessor indexes).
    if diffs then
        local out, done = {}, {}
        for _, d in ipairs(diffs) do
            local g = d.accRef and d.accRef.cmpGroup
            if not g then
                out[#out + 1] = d
            elseif not done[g] then
                done[g] = true
                local list, canSet, noImp = {}, true, nil
                for _, x in ipairs(diffs) do
                    local a = x.accRef
                    if a and a.cmpGroup == g then
                        list[#list + 1] = x.acc
                        if not a.setValue then canSet = false end
                        noImp = noImp or a.cmpNoImport
                    end
                end
                local function Side(row)
                    local on, off = {}, {}
                    for j = 1, #accs do
                        if accs[j].cmpGroup == g then
                            local v, name = row[j] and row[j][1], L(accs[j].text or "?")
                            if v == true or v == "show" then on[#on + 1] = name
                            elseif v == "hide" then off[#off + 1] = EllesmereUI.Lf("%1$s: %2$s", EllesmereUI.L("Hide"), name) end
                        end
                    end
                    for _, s in ipairs(off) do on[#on + 1] = s end
                    if #on == 0 then on[1] = EllesmereUI.L("None") end
                    return on
                end
                local aL, bL, first = Side(aRow), Side(bRow), accs[list[1]]
                -- the list's own import (CompareCheckItems' group): every box at once
                local function Changes(t)
                    local out = {}
                    for j, v in pairs(t) do out[accs[j].cmpKey] = v end
                    return out
                end
                local ref = { type = "list", cmpList = true, cmpRow = first.cmpRow, cmpNoImport = noImp,
                    cmpAsks = g.asks and function(t) return g.asks(Changes(t)) end or nil,
                    cmpClosed = first.cmpClosed,
                    getValue = function()
                        local t = {}
                        for _, j in ipairs(list) do t[j] = accs[j].getValue() end
                        return t
                    end,
                    -- cleared boxes first: a radio pair's setter (Match Any /
                    -- Match All) takes the row it is given, whatever the value
                    setValue = g.set and function(t) g.set(Changes(t)) end or canSet and function(t)
                        for j, v in pairs(t) do if v == false or v == "off" then accs[j].setValue(v) end end
                        for j, v in pairs(t) do if not (v == false or v == "off") then accs[j].setValue(v) end end
                    end or nil }
                out[#out + 1] = { part = L(first.cmpPre or cfg.text or "Value"), list = list,
                    a = table.concat(aL, ", "), b = table.concat(bL, ", "), aList = aL, bList = bL,
                    acc = list[1], accRef = ref }
            end
        end
        diffs = out
        -- A slot's box list (a Nameplates slot: its content dropdown and
        -- the cog's element boxes, the dropdown's value one of the boxes in
        -- either profile) is its whole content: the list's line takes the
        -- dropdown's place, first, one import; a list that reads as the
        -- row's own value line goes the same way
        local own = diffs[1]
        if own and own.acc == 1 and not own.list and not own.item then
            local va, vb = aRow[1] and aRow[1][1], bRow[1] and bRow[1][1]
            for k = 2, #diffs do
                local d = diffs[k]
                local same = d.list and d.a == own.a and d.b == own.b
                for _, j in ipairs(d.list or {}) do
                    local ck = accs[j].cmpKey
                    if ck ~= nil and (ck == va or ck == vb) then same = true end
                end
                if same then
                    table.remove(diffs, k)
                    diffs[1] = d
                    break
                end
            end
        end
        -- B has no content in this slot: its size, place and colors there
        -- show nowhere, and an import would only change A's own text. Its
        -- override lines too, unless B's overrides show content for this spec.
        for _, d in ipairs(diffs) do slotGone = slotGone or (d.slotGone and d.accRef) end
        for _, d in ipairs(slotGone and diffs or {}) do d.bGone = true end
        local v = slotGone and bRow.spec and bRow.spec[1]
        if v and not GoneIn(slotGone, v) then slotGone = nil end
    end
    -- A slot only B fills (cmpGone content unset in A, Hold to Peek's build
    -- shows it): one difference, its content (or its box list), as A's view
    -- counts it.
    local d1, acc1 = diffs and diffs[1], accs[1]
    if d1 and (d1.acc == 1 or d1.list) and #diffs > 1 and acc1.cmpGone then
        local av, bv = aRow[1][1], bRow[1][1]
        if (av == nil or GoneIn(acc1, av)) and bv ~= nil and not GoneIn(acc1, bv) then diffs = { d1 } end
    end
    -- Override lines (Ov): after the settings, one per setting whose keys
    -- the override group holds differently; B's conditional on its value.
    local oa, ob = aRow.ov, bRow.ov
    if oa and ob then
        for _, d in ipairs(diffs or {}) do
            local xb = d.acc and not d.item and ob[d.acc]
            if xb and xb.cond then d.bCond = xb.cond end
        end
        for j = 1, #accs do
            local xa, xb = oa[j], ob[j]
            local cand = xa and xb and not GatedOff(accs[j], j, aRow, bRow) and xa.keys.cand
            if cand and #cand > 0 and (xa.keys.col == nil or xa.has or xb.has)
               and not Ov.Same(accs[j], xa, xb, aRow[j], bRow[j]) then
                local acc = accs[j]
                local function Text(x, layer)
                    if not x.has then return EllesmereUI.L("None") end
                    if x.p then return ChipText(acc, x.p) end
                    local v = layer and layer[cand[1]]
                    return (v == nil or v == EllesmereUI.SPECOV_NIL) and EllesmereUI.L("None") or tostring(v)
                end
                local ta, ar, ag, ab = Text(xa, S.ovA)
                local tb, br, bg, bb = Text(xb, S.ovB)
                local part = parts[j]
                -- the card's Base line over it: the setting's own line, else
                -- A's base value on both sides (eq, no button)
                local pre = #accs > 1 and (part .. ": ") or ""
                local own, base
                for _, d in ipairs(diffs or {}) do
                    if d.acc == j and not d.item and not d.list and not d.ovr then own = d end
                end
                if own then
                    own.cardPart = pre .. EllesmereUI.L("Base value")
                else
                    local t, r, g, b = ChipText(acc, aRow[j])
                    base = { part = pre .. EllesmereUI.L("Base value"), a = t or "?", b = t or "?", eq = true,
                        aR = r, aG = g, aB = b, bR = r, bG = g, bB = b }
                end
                diffs = diffs or {}
                diffs[#diffs + 1] = { part = EllesmereUI.Lf("%1$s (override '%2$s')", part, S.ovName or "?"),
                    cardPart = pre .. EllesmereUI.Lf("Override '%1$s'", S.ovName or "?"), baseOwn = own, base = base,
                    basePart = part, ovr = true, bGone = slotGone and true or nil, rm = not xb.has or nil, aNone = not xa.has or nil, fks = Ov.WithRoom(cand), acc = j, accRef = acc,
                    col = xa.keys.col, colOk = xa.keys.colOk,
                    a = ta or "?", aR = ar, aG = ag, aB = ab, b = tb or "?", bR = br, bG = bg, bB = bb }
            end
        end
    end
    -- The region's elements (cmpItems): one difference each, kept apart (item).
    local ia, ib = aRow.items, bRow.items
    if ia and ib then
        local seen = {}
        -- a chip "#rrggbb" also hands the card its swatch
        local function Hex(e)
            if type(e and e.chip) ~= "string" then return end
            local r, g, b = e.chip:match("^#(%x%x)(%x%x)(%x%x)")
            if r then return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255 end
        end
        local function One(k)
            if seen[k] then return end
            seen[k] = true
            local ea, eb = ia.map[k], ib.map[k]
            if ea and eb and SameDeep(ea.value, eb.value) then return end
            -- pairOnly: compared only where both profiles have it; idle: it
            -- takes no effect in that profile, so two idle ones never differ
            if not (ea and eb) and ((ea and ea.pairOnly) or (eb and eb.pairOnly)) then return end
            if ea and eb and ea.idle and eb.idle then return end
            local e = ea or eb
            local ar, ag, ab = Hex(ea)
            local br, bg, bb = Hex(eb)
            diffs = diffs or {}
            -- in one profile only: one card line naming it (only, onlyText)
            local only = not eb and "a" or not ea and "b" or nil
            local ta = ea and (ea.chip or EllesmereUI.L("On")) or EllesmereUI.L("None")
            local tb = eb and (eb.chip or EllesmereUI.L("On")) or EllesmereUI.L("None")
            -- diffTip(aValue, bValue): what differs in detail, the line's tooltip
            local tipFn, tip = (eb and eb.diffTip) or (ea and ea.diffTip), nil
            if type(tipFn) == "function" then
                local ok, t, alike = pcall(tipFn, ea and ea.value, eb and eb.value)
                if ok and type(t) == "string" and t ~= "" then tip = t end
                if ok and alike and ta == tb then tb = alike end
            end
            diffs[#diffs + 1] = { part = L(e.text or tostring(k)), item = true, key = k,
                bData = eb and (eb.copy ~= nil and eb.copy or eb.value) or nil,
                a = ta, b = tb,
                aR = ar, aG = ag, aB = ab, bR = br, bG = bg, bB = bb,
                only = only, onlyText = only and EllesmereUI.Lf("Only in '%1$s'", ShortName(only == "a" and S.aName or S.bName)),
                bGone = (eb == nil) or nil, tip = tip }
        end
        for _, k in ipairs(ia.order) do One(k) end
        for _, k in ipairs(ib.order) do One(k) end
    end
    return diffs
end

-- What a row with differences adds to its page: one for its settings, one
-- per differing element (cmpItems); the labels follow the same split.
-- shared (a selector's entry): row title -> whether a setting every entry has in
-- common (cmpShared, on a slot's first setting: the whole slot) differs. The
-- page counts those once (SetVariant); a row with nothing else is not in the
-- entry's own number and returns as the second one.
local function RowWeight(cfg, diffs, labels, shared)
    local accs = shared and Accessors(cfg) or nil
    local whole, common = accs and accs[1] and accs[1].cmpShared, false
    for i = 1, accs and #accs or 0 do common = common or accs[i].cmpShared or false end
    local function IsShared(d)
        if not common then return false end
        if whole then return true end
        for _, j in ipairs(d.list or {}) do if not accs[j].cmpShared then return false end end
        return d.list ~= nil or (d.accRef and d.accRef.cmpShared) or false
    end
    local n, plain, extra = 0, false, false
    for i = 1, diffs and #diffs or 0 do
        if diffs[i].item then
            n = n + 1
            -- the list's name ("Extra Spells"), as a checklist row is named
            labels[#labels + 1] = cfg.cmpItemsText and L(cfg.cmpItemsText) or diffs[i].part
        elseif IsShared(diffs[i]) then
            extra = true
        else
            plain = true
        end
    end
    if common then shared[RowTitle(cfg)] = extra end
    if plain then
        n = n + 1
        labels[#labels + 1] = RowTitle(cfg)
    end
    return n, extra and not plain and 1 or 0
end

-------------------------------------------------------------------------------
--  Row counts per page: one pass over every page (EllesmereUI.WalkPageRows),
--  each page's rows read under A, then under B in one swap, by the rules of the
--  row marks. The page on screen replaces its count after every walk (it sees
--  inline extras the frameless build cannot); a page with selector variants
--  keeps their sum. A write counts its module again at the next page change.
-------------------------------------------------------------------------------
-- An entry of a selector that exists in A only counts as one row.
local function OnlyInA()
    return 1, { EllesmereUI.Lf("Only in '%1$s'", S.aName or "?") }, true
end

local function CountRows(cfgs, folder, page, key)
    local n, labels, shared = 0, {}, key ~= nil and {} or nil
    local aVals, bVals, inB
    -- in the page's own read context (a pass reads after the build is done)
    local function Read()
        local tr = {}
        aVals = ReadCfgs(cfgs, folder, tr)
        local _
        _, inB = UnderBKey(folder, page, function() bVals = ReadCfgs(cfgs, folder, tr) end)
    end
    local Ctx = EllesmereUI.ComparePageContext
    if Ctx then Ctx(folder, page, Read) else Read() end
    if inB == false then return OnlyInA() end
    if #cfgs == 0 or not bVals then return n, labels end
    for i = 1, #cfgs do
        local diffs = RowDiffs(cfgs[i], aVals[i], bVals[i])
        if diffs or shared then n = n + (RowWeight(cfgs[i], diffs, labels, shared)) end
    end
    return n, labels, nil, shared
end

local function CollectCfgs(frame, out, filtered)
    local cfg = EllesmereUI.CompareSlotCfg(frame)
    if cfg then out[#out + 1] = cfg end
    local kids = { frame:GetChildren() }
    for i = 1, #kids do
        if OnPage(kids[i], filtered) then CollectCfgs(kids[i], out, filtered) end
    end
end

-- Entries of a selector that exist in B only, by the rule of UnderBKey
-- (same key, same identity): { key, text } each, nil without a selector.
-- B's list is read under B; A's selection is put back after (reading the
-- CDM variants clamps the shared bar index to B's bar count). A module
-- whose selector lists nothing in A (no Data Bar) has every B entry here.
local function OnlyInBEntries(folder, page)
    local PV = EllesmereUI.PageVariants
    local va = PV and PV(folder, page)
    if not (va and va.keys) then
        if not (PV and EllesmereUI.HasPageVariants and EllesmereUI.HasPageVariants(folder)) then return nil end
        va = nil
    end
    local idA = {}
    for _, k in ipairs(va and va.keys or {}) do idA[k] = va.identity and va.identity(k) or true end
    local out = {}
    UnderB(function()
        local vb = PV(folder, page)
        if not (vb and vb.keys) then return end
        for _, k in ipairs(vb.keys) do
            local idB = vb.identity and vb.identity(k) or true
            -- label nil: an entry the menu never lists (CDM's ghost bar).
            local text
            if vb.label then text = vb.label(k) else text = tostring(k) end
            if idA[k] ~= idB and text then
                out[#out + 1] = { key = k, text = text, icon = vb.icon and vb.icon(k) or nil,
                    group = vb.groupName and vb.groupName(k) or nil, bucket = vb.group and vb.group(k) or nil }
            end
        end
    end)
    if not va then return out end
    if va.restore then pcall(va.restore) elseif va.currentKey ~= nil then pcall(va.setter, va.currentKey) end
    return out
end

-- "only in '<profile>'" in that profile's colour (A accent, B compare), as a
-- list line's end; cap: the sentence of its own ("Only in ...").
function Take.OnlyTag(isB, cap)
    local r, g, b = CMP_R, CMP_G, CMP_B
    if not isB then r, g, b = AccentRGB() end
    local nm = ShortName(isB and S.bName or S.aName)
    return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
        .. (cap and EllesmereUI.Lf("Only in '%1$s'", nm) or EllesmereUI.Lf("only in '%1$s'", nm)) .. "|r"
end

-- "Differs from '<the other profile>'" in the compare colour.
function Take.DiffersTag(isB)
    return string.format("|cff%02x%02x%02x%s|r", CMP_R * 255 + 0.5, CMP_G * 255 + 0.5, CMP_B * 255 + 0.5,
        (EllesmereUI.Lf("Differs from '%1$s'", ShortName(isB and S.aName or S.bName)):gsub("|", "||")))
end

-- Tooltip lines: a name in white, what stands before a value in grey, a
-- warning in orange (the house tooltip has no title of its own).
function Take.TipLine(hex, s) return "|cff" .. hex .. (tostring(s or ""):gsub("|", "||")) .. "|r" end
Take.TIP_NAME, Take.TIP_DIM, Take.TIP_WARN = "ffffff", "a0a4a8", "e0a140"
-- The orange warning mark, after a spell and before its tooltip line.
function Take.WarnIcon()
    return "|T" .. (EllesmereUI.MEDIA_PATH or "") .. "icons\\eui-warning.png:12:12:0:0:30:30:0:30:0:30:224:161:64|t"
end

-- The custom Buff / Debuff Manager of the current spec (or conditional), which
-- the page leaves out (SpecOverrides_BaseManagers): one entry of its own where
-- one profile has one, counted unless both hold the same. A page's EllesmereUI._compareTiles entry
-- names it: manager = { dm, spec, cond (the stores), name, same(bLayer, aLayer,
-- copy: B's module copy), put(bLayer, copy) -> the layer for A, filters(bLayer,
-- copy) -> names it adds, names it finds with other spells; live(profile) -> what
-- it holds as a layer; view(layer, profile, A's or nil): puts the layer into
-- that copy; changes(layer, default layer, profile, A's or nil) -> { kind
-- ("changed", "added", "removed"), name, key (the default entry's on A's page) }
-- each; page: the entry whose settings are plain overrides }. Returns { key,
-- name, sub (B's group, else A's), show (A's, else B's: the user knows that
-- one), only (the profile's name, nil: both have one), same, imp (can be
-- imported), why, src, t, la, lb, a, b (layers and groups), gid (A's) } or nil.
-- eui-style: allow comment-budget (what a page has to hand over)
do
    local memo = {}
    function Take.ManagerReset() wipe(memo) end
    local function Read(m, copy)
        local gid = EllesmereUI.Conditions_AppliedGid and EllesmereUI.Conditions_AppliedGid() or nil
        local Own = EllesmereUI.CompareOwnLayer
        local ka, la, ga = Own(S.aRoot, m.spec, m.cond, gid)
        local kb, lb, gb, condB = Own(S.bRoot, m.spec, m.cond, S.bGid)
        if not (ka or kb) then return false end
        local same = ka and kb and m.same(lb, la, copy) or nil
        local why
        if not kb or same then why = nil
        elseif condB then why = EllesmereUI.L("Conditional: set it in the group")
        elseif EllesmereUI.IS_FOREVER then why = EllesmereUI.L("Cannot be imported: set it by hand") end
        return { key = "manager", mgr = true, name = EllesmereUI.L(m.name), sub = tostring((gb or ga).name or "?"),
            show = tostring((ga or gb).name or "?"),
            only = not kb and S.aName or not ka and S.bName or nil, onlyA = not kb,
            same = same, imp = kb and not same and not why or nil,
            why = why, src = lb or la, copy = copy, t = m, a = ga, b = gb, la = la, lb = lb, gid = ka }
    end
    function Take.Manager(folder, page)
        local t = EllesmereUI._compareTiles and EllesmereUI._compareTiles[folder]
        local m = t and t[page] and t[page].manager
        if not (m and S.active and S.copies[folder]) then return nil end
        local id = folder .. FS .. page
        if memo[id] == nil and not S.swapped then
            local ok, e = Take.Try(Read, m, S.copies[folder])
            memo[id] = ok and e
            if memo[id] then e.folder, e.page = folder, page end
        end
        return memo[id] or nil
    end
    function Take.ManagerLabel(e)
        return e.name .. ": " .. e.show .. (e.only and (" " .. Take.OnlyTag(not e.onlyA)) or "")
    end
end

-- A page without a selector entry in A: its rows, plus one per entry only
-- in B where its module has a selector (r.emptyA: the strip says so).
local function SetPageRows(folder, page, n, labels)
    local pages = S.rows[folder]
    if not pages then pages = {}; S.rows[folder] = pages end
    local r = { n = n, labels = labels, bars = Take.GlowBars and Take.GlowBars(folder, page) or nil }
    pages[page] = r
    local own = Take.Manager(folder, page)
    if own and not own.same then
        r.n = r.n + 1
        labels[#labels + 1] = Take.ManagerLabel(own)
    end
    local ob = OnlyInBEntries(folder, page)
    if not (ob and #ob > 0) then return end
    r.onlyB, r.emptyA = ob, true
    for _, e in ipairs(ob) do
        r.n = r.n + 1
        labels[#labels + 1] = tostring(e.text) .. " " .. Take.OnlyTag(true)
    end
end

-- One selector entry's count; the page holds the sum of its entries.
-- keys: the selector's entries now; an entry without a count yet is left
-- out until a walk reaches it. onlyA: the entry
-- exists in A only. Entries in B only count one each (r.onlyB, read again
-- when A's entries change). shared: RowWeight's; the page adds those rows
-- once (every entry shows the same, the last one read that has the row counts).
local function SetVariant(folder, page, key, n, labels, onlyA, spells, shared)
    local pages = S.rows[folder]
    if not pages then pages = {}; S.rows[folder] = pages end
    local r = pages[page]
    if not (r and r.variants) then r = { variants = {} }; pages[page] = r end
    r.reads = (r.reads or 0) + 1
    r.variants[key] = { n = n, labels = labels, onlyA = onlyA or nil,
        spells = spells and spells > 0 and spells or nil, shared = shared, read = r.reads }
    local PV = EllesmereUI.PageVariants
    local v = PV and PV(folder, page)
    local keys = v and v.keys or {}
    local sum, all, sig = 0, {}, {}
    local differ, read = {}, {}   -- shared row -> differs, the read that said so
    for _, k in ipairs(keys) do
        sig[#sig + 1] = tostring(k) .. FS .. tostring(v.identity and v.identity(k))
        local e = r.variants[k]
        if e then
            sum = sum + e.n
            -- an entry only in A: by its name (its own label says only "Only in")
            if e.onlyA then
                all[#all + 1] = tostring(v.label and v.label(k) or k) .. " " .. Take.OnlyTag(false)
            else
                for i = 1, #e.labels do all[#all + 1] = e.labels[i] end
            end
            for t, differs in pairs(e.shared or {}) do
                if e.read > (read[t] or 0) then differ[t], read[t] = differs, e.read end
            end
        end
    end
    r.sharedLabels = {}
    for t, differs in pairs(differ) do
        if differs then r.sharedLabels[#r.sharedLabels + 1] = t end
    end
    table.sort(r.sharedLabels)
    sum = sum + #r.sharedLabels
    for _, t in ipairs(r.sharedLabels) do all[#all + 1] = t end
    sig = table.concat(sig, PS)
    if r.onlyBSig ~= sig then
        r.onlyB, r.onlyBSig = OnlyInBEntries(folder, page) or {}, sig
    end
    for _, e in ipairs(r.onlyB) do
        sum = sum + 1
        all[#all + 1] = tostring(e.text) .. " " .. Take.OnlyTag(true)
    end
    local own = Take.Manager(folder, page)
    if own and not own.same then
        sum = sum + 1
        all[#all + 1] = Take.ManagerLabel(own)
    end
    r.n, r.labels = sum, all
end

-------------------------------------------------------------------------------
--  Selector menus: a note pill per entry (its differing rows, or "only in
--  <A>") and greyed entries at the end for B's entries missing in A. UF and
--  Action Bars pass their dropdown button to CompareSelectorMenu (the options
--  ride on ddBtn._menuOpts, EllesmereUI_Widgets.lua BuildDropdownMenu); CDM and
--  Data Bars build their own menus and ask CompareMenuNote/CompareMenuExtras.
--  Every tracked button's _invalidateMenu runs at Start, End and pass end.
-------------------------------------------------------------------------------
local function MenuNote(folder, page, key)
    if not (S.active and S.passDone) then return nil end
    local r = S.rows[folder] and S.rows[folder][page]
    local e = r and (r.variants or r.bars)
    e = e and e[key]
    if not e then return nil end
    -- an entry only in A: a dim note naming A (struck as well while peeking)
    if e.onlyA then return EllesmereUI.Lf("Only in '%1$s'", ShortName(S.aName)) end
    if e.n > 0 then return tostring(e.n) end
    return nil
end

-- A menu count's card: the entry's differing rows by name, a repeated name
-- once with its count, at most 12 lines.
local function MenuTip(folder, page, key)
    if not (S.active and S.passDone) then return nil end
    local r = S.rows[folder] and S.rows[folder][page]
    local e = r and (r.variants or r.bars)
    e = e and e[key]
    if not (e and e.labels and #e.labels > 0) then return nil end
    local seen, order = {}, {}
    for _, n in ipairs(e.labels) do
        if not seen[n] then seen[n] = 0; order[#order + 1] = n end
        seen[n] = seen[n] + 1
    end
    local lines = {}
    for i, n in ipairs(order) do
        if i > 12 then lines[#lines + 1] = EllesmereUI.Lf("and %1$d more", #order - 12); break end
        lines[#lines + 1] = seen[n] > 1 and (n .. " (" .. seen[n] .. ")") or n
    end
    return table.concat(lines, "\n"), not e.onlyA and e.n or nil, r.bars ~= nil
end

-- "1 entry differs" / "N entries differ" (the selector and group cards' title)
function Take.Differ(n)
    return n == 1 and EllesmereUI.L("1 entry differs") or EllesmereUI.Lf("%1$d entries differ", n)
end

-- The menu list as a tooltip: left-aligned, its count (the pill's) in the
-- footer. Returns a pill tip (function) or nil.
function Take.MenuTipFn(folder, page, key)
    local text, n, buttons = MenuTip(folder, page, key)
    if not text then return nil end
    local foot = n and (n == 1 and EllesmereUI.L("1 setting differs") or EllesmereUI.Lf("%1$d settings differ", n)) or nil
    if buttons then foot = n == 1 and EllesmereUI.L("1 button differs") or EllesmereUI.Lf("%1$d buttons differ", n) end
    return function(owner, show)
        if show then
            local hint = foot and Take.ListHint and Take.ListHint(folder, page, key)
            EllesmereUI.ShowWidgetTooltip(owner, text, { justify = "LEFT", footer = hint and (foot .. "\n" .. hint) or foot })
        else EllesmereUI.HideWidgetTooltip() end
    end
end

-- An entry only in A (the active profile) is struck through in the menu
-- while Hold to Peek shows B; outside the peek only its "only in" pill shows.
local function MenuStrike(folder, page, key)
    if not (S.active and S.passDone and S.peeking) then return false end
    local r = S.rows[folder] and S.rows[folder][page]
    local e = r and r.variants and r.variants[key]
    return e and e.onlyA and true or false
end

-- B's entries missing in A, listed after the menu's own: each { text, key,
-- style }, style(row, lbl, onImport) dresses the menu's row (CompareExtraRow).
local function MenuExtras(folder, page)
    if not (S.active and S.passDone) then return nil end
    local r = S.rows[folder] and S.rows[folder][page]
    if not (r and r.onlyB and #r.onlyB > 0) then return nil end
    local out = {}
    for i, e in ipairs(r.onlyB) do
        out[i] = { text = e.text, key = e.key, icon = e.icon, group = e.group, style = EllesmereUI.CompareExtraRow }
    end
    return out
end

-- A menu row for an entry only B has: laid out as the menu's own entries,
-- its name in the compare colour. onImport (an entry the import can add):
-- hovered, the row is tinted and shows an Import button at its right end;
-- the click runs onImport (the caller closes its menu there). On a reused
-- row (Data Bars keeps its rows) the button is made once.
-- why (no onImport): the reason, in a tooltip on hover.
function EllesmereUI.CompareExtraRow(row, lbl, onImport, why)
    lbl:SetTextColor(CMP_R, CMP_G, CMP_B, 1)
    -- "Only in '<B>'" in a muted compare colour at the row's end
    -- at the size of the menus' counts (12 at the panel's scale: a menu
    -- on UIParent, the CDM bar menu, runs at another)
    local note = row._cmpOnly
    if not note then
        note = EllesmereUI.MakeFont(row, 12, nil, CMP_R, CMP_G, CMP_B, 0.6)
        note:SetPoint("RIGHT", row, "RIGHT", -10, 0)
        note:SetWordWrap(false)
        row._cmpOnly = note
    end
    local mf, rs = EllesmereUI._mainFrame, row:GetEffectiveScale()
    local size = (mf and rs > 0) and 12 * mf:GetEffectiveScale() / rs or 12
    local path, _, flags = note:GetFont()
    if path then note:SetFont(path, size, flags or "") end
    note:SetText(EllesmereUI.Lf("Only in '%1$s'", ShortName(S.bName)))
    note:Show()
    lbl:SetPoint("RIGHT", note, "LEFT", -6, 0)
    local btn = row._cmpImport
    if not btn and onImport then
        -- a pooled row (the CDM bar menu) hands out the button of its last open
        btn = EllesmereUI._Pool.CreateFrame("Button", nil, row)
        PP.Size(btn, 56, 16)
        PP.Point(btn, "RIGHT", row, "RIGHT", -6, 0)
        btn:SetFrameLevel(row:GetFrameLevel() + 2)
        EllesmereUI.MakeStyledButton(btn, EllesmereUI.L("Import"), 11, Take.BTN_COLOURS, function()
            local fn = row._cmpImportFn
            if fn then fn() end
        end)
        local hl = row:CreateTexture(nil, "ARTWORK")
        hl:SetAllPoints()
        hl:SetColorTexture(CMP_R, CMP_G, CMP_B, 0.08)
        hl:Hide()
        local function Hover(on)
            on = on and row._cmpImportFn ~= nil
            hl:SetShown(on)
            btn:SetShown(on)
            note:SetShown(not on)
        end
        row:EnableMouse(true)
        row:HookScript("OnEnter", function() Hover(true) end)
        row:HookScript("OnLeave", function() if not row:IsMouseOver() then Hover(false) end end)
        btn:HookScript("OnLeave", function() if not row:IsMouseOver() then Hover(false) end end)
        -- a menu closed under the cursor sends no leave
        row:HookScript("OnHide", function() Hover(false) end)
        row._cmpImport, row._cmpHover = btn, Hover
    end
    row._cmpImportFn = onImport
    if btn then row._cmpHover(false) end   -- a reused row starts at rest
    if why and not onImport and not row._cmpWhyHooked then
        row._cmpWhyHooked = true
        row:EnableMouse(true)
        row:HookScript("OnEnter", function()
            if row._cmpWhy and EllesmereUI.ShowWidgetTooltip then EllesmereUI.ShowWidgetTooltip(row, row._cmpWhy, { justify = "LEFT" }) end
        end)
        row:HookScript("OnLeave", function()
            if row._cmpWhy and EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
        end)
    end
    row._cmpWhy = not onImport and why or nil
end

local menuButtons = setmetatable({}, { __mode = "k" })

-- all: End (every menu, an open one closes); otherwise an open menu is left
-- as it is and shows the new state at its next open.
local function InvalidateMenus(all)
    for btn, info in pairs(menuButtons) do
        if btn._cmpSel == info then
            local open = btn._ddMenu and btn._ddMenu:IsShown()
            if btn._compareMenuOpen then open = btn._compareMenuOpen() end
            if btn._invalidateMenu and (all or not open) then pcall(btn._invalidateMenu) end
        end
    end
end

-- A selector page's entries for the badge card and the sidebar tooltip:
-- { text, n (rows; nil: no count yet), only = profile name }.
local function SelectorEntries(folder, page, side)
    local r = S.rows[folder] and S.rows[folder][page]
    local own = r and Take.Manager(folder, page)
    own = own and not own.same and { text = own.name .. ": " .. own.show, n = 1, only = own.only } or nil
    if r and r.bars then   -- Bar Glows: its bars with differing buttons
        local t = {}
        for i, b in ipairs(r.bars.order) do t[i] = { text = b.text, n = r.bars[b.key].n } end
        -- the sidebar's card adds up to the tab: the glows on no bar too
        if side and (r.bars.off or 0) > 0 then t[#t + 1] = { text = EllesmereUI.L("Not on your bars"), n = r.bars.off } end
        return t
    end
    if r and r.emptyA then   -- A lists nothing here: B's entries
        local t = {}
        for i, e in ipairs(r.onlyB) do t[i] = { text = e.text, n = 1, only = S.bName } end
        t[#t + 1] = own
        return t
    end
    if not (r and r.variants) then return nil end
    local PV = EllesmereUI.PageVariants
    local v = PV and PV(folder, page)
    if not (v and v.keys) then return nil end
    local out = {}
    for _, k in ipairs(v.keys) do
        local text
        if v.label then text = v.label(k) else text = tostring(k) end
        if text then   -- nil: an entry the menu never lists
            local e = r.variants[k]
            if e and e.onlyA then
                out[#out + 1] = { text = text, n = 1, only = S.aName }
            elseif e then
                out[#out + 1] = { text = text, n = e.n, spells = e.spells }
            else
                out[#out + 1] = { text = text }
            end
        end
    end
    -- settings every entry has in common: a line of their own, no entry
    if #(r.sharedLabels or {}) > 0 then
        out[#out + 1] = { text = EllesmereUI.L("Shared by all"), n = #r.sharedLabels, shared = true }
    end
    for _, e in ipairs(r.onlyB or {}) do out[#out + 1] = { text = e.text, n = 1, only = S.bName } end
    out[#out + 1] = own
    return out
end

-- An entry's name in the import dialog: on a page of specs with the spec
-- another than the one shown keeps it in. v: the page's variants; short: the
-- name without the spec, where label has it.
local function WithSpec(v, g, text)
    local home = v.group and (v.currentKey ~= nil and v.group(v.currentKey) or v.view)
    if not g or g == home or v.short then return text end
    local names = EllesmereUI.BuildSpecBucketRoster and EllesmereUI.BuildSpecBucketRoster() or {}
    return names[g] and EllesmereUI.Lf("%1$s: %2$s", names[g], text) or text
end
local function ShortEntry(v, k)
    local text = v.label and v.label(k)
    if not text then return nil end
    local g = v.group and v.group(k)
    if v.short and g == (v.currentKey ~= nil and v.group(v.currentKey) or v.view) then return v.short(k) end
    return WithSpec(v, g, text)
end
-- The page's selected entry, nil without a selector.
function Take.EntryName()
    local folder, page = EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage()
    local v = folder and page and EllesmereUI.PageVariants and EllesmereUI.PageVariants(folder, page)
    return v and v.currentKey ~= nil and ShortEntry(v, v.currentKey) or nil
end
-- The other entries of the page that differ and hold something to import;
-- listed: keys the dialog lists itself. Entries only in B count on the pages
-- that show one spec's at a time (their bucket): the rest are lines there.
function Take.OtherEntries(listed)
    local folder, page = EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage()
    local r = S.passDone and S.rows[folder or ""] and S.rows[folder][page or ""]
    local v = r and r.variants and EllesmereUI.PageVariants and EllesmereUI.PageVariants(folder, page)
    local out = {}
    for _, k in ipairs(v and v.keys or {}) do
        local e = r.variants[k]
        if k ~= v.currentKey and e and not e.onlyA and (e.n or 0) > 0 then out[#out + 1] = ShortEntry(v, k) end
    end
    for _, e in ipairs(v and r.onlyB or {}) do
        if e.bucket and not listed[e.key] then out[#out + 1] = WithSpec(v, e.bucket, e.text) end
    end
    return out
end

-- The selector's mark: a 2px compare-colour edge at the dropdown button's
-- left side and "N entries differ" as text left of its arrow; hovering the text
-- shows the card (entry | rows | only in). On a pooled button it rides on
-- the button as the row marks do.
local function SelectorBadge(btn)
    local b = btn._euiCmpSel
    if b then
        if b._stale then b._stale = nil; b:SetFrameLevel(btn:GetFrameLevel() + 6) end
        return b
    end
    b = CreateFrame("Frame", nil, btn)
    b:SetFrameLevel(btn:GetFrameLevel() + 6)
    PP.Height(b, 20)
    local fs = EllesmereUI.MakeFont(b, 12, nil, CMP_R, CMP_G, CMP_B, 1)
    fs:SetPoint("RIGHT", b, "RIGHT", 0, 0)
    b._fs = fs
    PP.Point(b, "RIGHT", btn, "RIGHT", -30, 0)
    local edge = b:CreateTexture(nil, "OVERLAY", nil, 7)
    edge:SetColorTexture(CMP_R, CMP_G, CMP_B, 0.95)
    -- inside the field, clear of its border
    PP.Point(edge, "TOPLEFT", btn, "TOPLEFT", 4, -5)
    PP.Point(edge, "BOTTOMLEFT", btn, "BOTTOMLEFT", 4, 5)
    PP.Width(edge, 2)
    -- The button's own text ends before the badge ("..."); a button too
    -- narrow for both (110 for its text) keeps only the number. Its right anchor is restored
    -- when the badge goes (b:Release).
    function b:SetCount(n)
        b._n = n
        fs:SetText(Take.Differ(n))
        local w = fs:GetUnboundedStringWidth() or 60
        local bw = btn:GetWidth() or 0
        if bw > 0 and bw - 30 - w - 6 - 12 < 110 then
            fs:SetText(tostring(n))
            w = fs:GetUnboundedStringWidth() or 20
        end
        PP.Width(b, math.ceil(w))
        local lbl = FrameText(btn)
        if lbl and lbl ~= b._lbl then
            b:Release()
            for i = 1, lbl:GetNumPoints() do
                local pt, rel, rp, x, y = lbl:GetPoint(i)
                if pt == "RIGHT" then b._lblRight = { rel, rp, x, y } end
            end
            b._lbl = lbl
        end
        if lbl then lbl:SetPoint("RIGHT", b, "LEFT", -6, 0) end
    end
    function b:Release()
        local lbl, r = b._lbl, b._lblRight
        if lbl and r then lbl:SetPoint("RIGHT", r[1], r[2], r[3], r[4]) end
        b._lbl, b._lblRight = nil, nil
    end
    b:SetScript("OnEnter", function()
        -- above the button: under it the card would cover the list it opens
        if b._rows then
            HideCard()
            EllesmereUI.ShowCompareList(b, b._title, b._rows, { head = EllesmereUI.L("Entry"), up = true })
        end
    end)
    b:SetScript("OnLeave", function() EllesmereUI.HideCompareList() end)
    b:SetMouseClickEnabled(false)
    btn._euiCmpSel = b
    local Pool = EllesmereUI._Pool
    if Pool and Pool.Gen and Pool.Gen(btn) then
        Pool.Attach(btn, b, "_euiCmpSel", function(h) h._stale = true; h._rows = nil; h:Release() end)
    end
    return b
end

local UpdateManagerTiles   -- forward (the manager-page tiles, below)
Take.ghosts = setmetatable({}, { __mode = "k" })   -- tiles dressed as ghosts (Take.DressGhost)

-- "Only in '<profile>'" as a tile's last line. isB: B's name in its colour;
-- isA: A's; neither: no line. right: the room kept at the tile's right.
function Take.OnlyLine(tile, isB, right, isA)
    Take.TileLine(tile, (isB or isA) and Take.OnlyTag(isB and true or false, true) or nil, right)
end
function Take.TileLine(tile, text, right)
    local o = tile._euiCmpOnly
    if not text then
        if o then o:Hide() end
        return
    end
    if not o then
        o = CreateFrame("Frame", nil, tile)
        o:SetAllPoints(tile)
        o._fs = EllesmereUI.MakeFont(o, 11, nil, 1, 1, 1, 1)
        o._fs:SetJustifyH("LEFT")
        o._fs:SetWordWrap(false)
        tile._euiCmpOnly = o
        local Pool = EllesmereUI._Pool
        if Pool and Pool.Gen and Pool.Gen(tile) then
            Pool.Attach(tile, o, "_euiCmpOnly", function(h) h:Hide() end)
        end
    end
    local sub, fs = tile._cmpSub, o._fs
    local path = sub and sub:GetFont()
    if path then fs:SetFont(path, 11, "") end
    fs:ClearAllPoints()
    if sub then fs:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -3) end
    fs:SetPoint("RIGHT", tile, "RIGHT", right, 0)
    fs:SetText(text)
    o:SetFrameLevel(tile:GetFrameLevel() + 1)
    o:Show()
end

-- The gold dot left of a tile's toggle pill: a custom manager has other values
-- for this entry. lines: its tooltip, nil: no dot. No count.
function Take.OverrideDot(tile, lines)
    local d = tile._euiCmpDot
    if not lines then
        if d then d:Hide() end
        return
    end
    if not d then
        d = CreateFrame("Frame", nil, tile)
        PP.Size(d, 14, 14)
        PP.Point(d, "TOPRIGHT", tile, "TOPRIGHT", -43, -9)
        local t = d:CreateTexture(nil, "OVERLAY")
        PP.Size(t, 8, 8)
        t:SetPoint("CENTER", d, "CENTER", 0, 0)
        t:SetTexture("Interface\\Common\\CommonMaskCircle")
        t:SetVertexColor(Take.GOLD[1], Take.GOLD[2], Take.GOLD[3], 1)
        d:SetScript("OnEnter", function() EllesmereUI.ShowWidgetTooltip(d, table.concat(d._lines, "\n"), { justify = "LEFT", footer = d._lines.foot }) end)
        d:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
        d:SetMouseClickEnabled(false)
        tile._euiCmpDot = d
        local Pool = EllesmereUI._Pool
        if Pool and Pool.Gen and Pool.Gen(tile) then
            Pool.Attach(tile, d, "_euiCmpDot", function(h) h:Hide() end)
        end
    end
    d._lines = lines
    d:SetFrameLevel(tile:GetFrameLevel() + 6)
    d:Show()
end

-- A tile only A has, while Hold to Peek is held: its name struck, its icon pale.
function Take.StrikeTile(tile, on)
    local title, ico = tile._cmpTitle, tile._cmpIcon
    if not title or not (on or title._cmpStruck) then return end
    title._cmpStruck = on or nil
    Strike(title, on and true or false)
    if ico then ico:SetAlpha(on and 0.35 or 1) end
end

-- A list's lower edge: a green arrow and "N more" while tiles that differ, or
-- are on one side only, lie more than half below it; a click scrolls to the
-- next. It rides on the scroll frame and looks again when that scrolled.
function Take.MoreMark(sf)
    local m = sf._euiCmpMore
    local Pool = EllesmereUI._Pool
    local gen = Pool and Pool.Gen and Pool.Gen(sf)
    -- a pooled list handed out again keeps its mark but lost the hook
    if m then
        if m._gen ~= gen then m._gen = gen; sf:HookScript("OnVerticalScroll", m._onScroll) end
        return m
    end
    m = CreateFrame("Frame", nil, sf)
    m:SetPoint("BOTTOMLEFT", sf, "BOTTOMLEFT", 0, 0)
    m:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", 0, 0)
    PP.Height(m, 34)
    m._shade = m:CreateTexture(nil, "BACKGROUND")
    m._shade:SetAllPoints()
    m._shade:SetColorTexture(1, 1, 1, 1)
    if CreateColor and m._shade.SetGradient then
        m._shade:SetGradient("VERTICAL", CreateColor(0.02, 0.03, 0.03, 0.96), CreateColor(0.02, 0.03, 0.03, 0))
    end
    local btn = CreateFrame("Button", nil, m)
    PP.Size(btn, 80, 20)
    btn:SetPoint("BOTTOM", m, "BOTTOM", 0, 2)
    local ico = btn:CreateTexture(nil, "OVERLAY")
    ico:SetTexture(EllesmereUI.MEDIA_PATH .. "icons\\eui-arrow-down3.png")
    ico:SetVertexColor(CMP_R, CMP_G, CMP_B, 1)
    PP.Size(ico, 14, 14)
    ico:SetPoint("LEFT", btn, "LEFT", 0, 0)
    m._fs = EllesmereUI.MakeFont(btn, 12, nil, CMP_R, CMP_G, CMP_B, 1)
    m._fs:SetPoint("LEFT", ico, "RIGHT", 6, 0)
    m._btn = btn
    function m.Look()
        m._at = Take.ScrollOf(sf)
        local child, view, below = sf:GetScrollChild(), sf:GetHeight() or 0, {}
        Take.EachTile(function(tile, key, e)
            if tile:GetParent() ~= child or not (e and not e.same or tile._cmpHit) then return end
            local _, _, _, _, ty = tile:GetPoint(1)
            local h = tile:GetHeight() or 0
            if type(ty) == "number" and -ty + h / 2 > m._at + view then
                below[#below + 1] = { y = -ty, h = h, tile = tile, name = e and e.name }
            end
        end)
        table.sort(below, function(a, b) return a.y < b.y end)
        m._below = below
        local on = S.active and #below > 0
        -- the next tile whole, clear of the arrow
        m._to = on and below[1].y + below[1].h - view + 34 or nil
        m._shade:SetShown(on)
        btn:SetShown(on)
        if on then
            m._fs:SetText(EllesmereUI.Lf("%1$d more", #below))
            PP.Width(btn, 20 + math.ceil(m._fs:GetUnboundedStringWidth() or 40))
        end
    end
    function m.Go()
        if not m._to then return end
        Take.ScrollList(sf, m._to)
        m.Look()
    end
    btn:SetScript("OnClick", m.Go)
    btn:SetScript("OnEnter", function(self)
        local names = {}
        for i, b in ipairs(m._below or {}) do
            if i > 12 then names[i] = EllesmereUI.Lf("and %1$d more", #m._below - 12); break end
            names[i] = (tostring(b.name or Take.TileName(b.tile)):gsub("|", "||"))
        end
        EllesmereUI.ShowWidgetTooltip(self, table.concat(names, "\n"), { justify = "LEFT" })
    end)
    btn:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
    function m._onScroll()
        if sf._euiCmpMore == m and m:IsShown() and Take.ScrollOf(sf) ~= m._at then m.Look() end
    end
    m._gen = gen
    sf:HookScript("OnVerticalScroll", m._onScroll)
    sf._euiCmpMore = m
    if gen then
        Pool.Attach(sf, m, "_euiCmpMore", function(h) h:Hide() end)
    end
    Take.moreMarks[m] = true
    return m
end
Take.moreMarks = setmetatable({}, { __mode = "k" })
function Take.TileName(tile)
    local info = tile._cmpTile
    local v = info and EllesmereUI.PageVariants and EllesmereUI.PageVariants(info.folder, info.page)
    return v and v.label and v.label(info.key) or info and tostring(info.key) or ""
end
function Take.MoreMarks()
    if not S.active then
        for m in pairs(Take.moreMarks) do m:Hide() end
        return
    end
    for _, sf in ipairs(Take.Lists()) do
        local m = Take.MoreMark(sf)
        m:SetFrameLevel(sf:GetFrameLevel() + 30)
        m:Show()
        m.Look()
    end
end

-- A marked row's 2px edge on a manager tile: its
-- own frame on f (field: where f keeps it, pooled with f), shown when on.
local function MarkTint(f, field, on)
    local tint = f[field]
    if on and not tint then
        tint = CreateFrame("Frame", nil, f)
        tint:SetAllPoints()
        tint:EnableMouse(false)
        local bar = tint:CreateTexture(nil, "OVERLAY", nil, 7)
        bar:SetColorTexture(CMP_R, CMP_G, CMP_B, 0.95)
        bar:SetPoint("TOPLEFT", tint, "TOPLEFT", 0, 0)
        bar:SetPoint("BOTTOMLEFT", tint, "BOTTOMLEFT", 0, 0)
        PP.Width(bar, 2)
        f[field] = tint
        local Pool = EllesmereUI._Pool
        if Pool and Pool.Gen and Pool.Gen(f) then
            Pool.Attach(f, tint, field, function(h) h:Hide() end)
        end
    end
    if tint then
        tint:SetFrameLevel(f:GetFrameLevel() + 1)
        tint:SetShown(on and true or false)
    end
end

-- Every tracked selector still dressed as one (btn._cmpSel, a Lua key the
-- options pool clears when the button is dressed for something else).
local function UpdateSelectorBadges()
    local module, page = EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage()
    for btn, info in pairs(menuButtons) do
        if btn._cmpSel == info then
            -- The shown entry exists only in A: while peeking at B its name on
            -- the button is struck; a button that names a group of entries is
            -- not (the entry's tile is, Take.StrikeTile).
            local struck = not info.group and S.active and S.peeking and S.onlyInA and info.folder == module
                and info.page == page or false
            local fs = struck and FrameText(btn) or btn._euiCmpStruck
            if fs and EllesmereUI.SetStrike then Strike(fs, struck) end
            btn._euiCmpStruck = struck and fs or nil
            local entries = S.active and S.passDone and SelectorEntries(info.folder, info.page)
            local n, rows = 0, {}
            for _, e in ipairs(entries or {}) do
                if e.n and e.n > 0 then
                    if not e.shared then n = n + 1 end
                    rows[#rows + 1] = { text = e.text, n = not e.only and e.n or nil, only = e.only }
                end
            end
            if info.group and Take.Pv and Take.Pv.mgr then rows = Take.MgrRows(); n = #rows end
            if n > 0 then
                local b = SelectorBadge(btn)
                b:SetCount(n)
                b._rows, b._title = rows, Take.Differ(n)
                b:Show()
            elseif btn._euiCmpSel then
                btn._euiCmpSel:Hide()
                btn._euiCmpSel:Release()
                btn._euiCmpSel._rows = nil
            end
        elseif btn._euiCmpStruck then
            -- Dressed for something else since: its strike goes.
            if EllesmereUI.SetStrike then Strike(btn._euiCmpStruck, false) end
            btn._euiCmpStruck = nil
        end
    end
    UpdateManagerTiles()
end

local function Track(btn, folder, page)
    local info = { folder = folder, page = page }
    btn._cmpSel = info
    menuButtons[btn] = info
end

-- A BuildDropdownControl selector: options for the menu, tracked.
function EllesmereUI.CompareSelectorMenu(ddBtn, folder, page)
    ddBtn._menuOpts = {
        notePill = function(key) return MenuNote(folder, page, key) end,
        noteTip = function(key) return Take.MenuTipFn(folder, page, key) end,
        extraItems = function() return MenuExtras(folder, page) end,
        strike = function(key) return MenuStrike(folder, page, key) end,
    }
    Track(ddBtn, folder, page)
    UpdateSelectorBadges()
end
-- A module's own menu: btn._invalidateMenu closes it (it is built on every
-- open), btn._compareMenuOpen tells whether it is open.
function EllesmereUI.CompareTrackMenu(btn, folder, page)
    Track(btn, folder, page)
    UpdateSelectorBadges()
end
-- A selector over groups of the page's entries (the managers' Editing Spec:
-- a bucket holds many entries; the variants' group(key) names an entry's
-- menu key). Each menu row counts its group's differing entries and is tinted
-- like a marked row; the button carries the badge. menuOpts: the dropdown's
-- own option table (values._menuOpts), else the button's.
function EllesmereUI.CompareGroupMenu(ddBtn, folder, page, menuOpts)
    -- the variants once per menu open, not per row (they build a roster)
    local vCache, vAt
    local function Group(key)
        -- a custom manager's preview counts between the two custom ones
        if Take.Pv and Take.Pv.mgr then
            local rows = Take.MgrRows(key)
            return #rows, rows
        end
        local r = S.active and S.passDone and S.rows[folder] and S.rows[folder][page]
        if not (r and r.variants) then return 0 end
        local now = GetTime()
        if not vAt or now - vAt > 1 then
            local PV = EllesmereUI.PageVariants
            -- (not kept from a page built under B: it lacks A's own entries)
            vCache, vAt = PV and PV(folder, page), not S.swapped and now or nil
        end
        local v = vCache
        if not (v and v.group) then return 0 end
        -- one per differing entry, rows as on the badge card
        local rows = {}
        for vk, e in pairs(r.variants) do
            if (e.onlyA or (e.n or 0) > 0) and v.group(vk) == key then
                rows[#rows + 1] = { text = v.label and v.label(vk) or tostring(vk),
                    n = not e.onlyA and e.n or nil, only = e.onlyA and S.aName or nil }
            end
        end
        for _, e in ipairs(r.onlyB or {}) do
            -- (its Editing Spec entry as B lists it: A's variants do not know it)
            if e.bucket == key then rows[#rows + 1] = { text = e.text, only = S.bName } end
        end
        table.sort(rows, function(x, y) return tostring(x.text) < tostring(y.text) end)
        return #rows, rows
    end
    local o = menuOpts or {}
    o.notePill = function(key) local n = Group(key); return n > 0 and tostring(n) or nil end
    o.noteTip = function(key)
        local n, rows = Group(key)
        if n == 0 then return nil end
        return function(pill, show)
            if show then HideCard(); EllesmereUI.ShowCompareList(pill, Take.Differ(n), rows, { head = EllesmereUI.L("Entry") })
            else EllesmereUI.HideCompareList() end
        end
    end
    if not menuOpts then ddBtn._menuOpts = o end
    Track(ddBtn, folder, page)
    ddBtn._cmpSel.group = true
    UpdateSelectorBadges()
end
EllesmereUI.CompareMenuNote = MenuNote
EllesmereUI.CompareMenuTip = Take.MenuTipFn
EllesmereUI.CompareMenuExtras = MenuExtras
EllesmereUI.CompareMenuStrike = MenuStrike

-- Manager-page sidebar tiles (Player Aura Bars, Debuff Manager): a count pill
-- on each tile whose entry differs, its rows in the hover text. Tracked like
-- the selector buttons (tile._cmpTile, cleared when the pool dresses the tile
-- for something else) and updated with their badges.
do
    local tiles = setmetatable({}, { __mode = "k" })
    local function Update(tile, info)
        local r = S.active and S.passDone and S.rows[info.folder] and S.rows[info.folder][info.page]
        local e = r and r.variants and r.variants[info.key]
        -- a tile only B has (built while peeking): counts 1, as in the menu
        local onlyB
        if r and r.onlyB and (S.peeking or not e) then
            for _, ob in ipairs(r.onlyB) do
                if ob.key == info.key then onlyB = true; break end
            end
        end
        -- an entry on one side only: said in words, no number
        local onlyA = not onlyB and e and e.onlyA or false
        local n = not (onlyA or onlyB) and e and e.n or 0
        local p = tile._euiCmpTile
        Take.OverrideDot(tile, not onlyB and Take.ManagerDot(info.folder, info.page, info.key) or nil)
        -- a custom manager's preview: the counts are the default managers'; where
        -- both profiles have one, what differs between those two, no gold dot
        local mgr, d = Take.Pv and Take.Pv.mgr, nil
        if mgr then n, onlyA, onlyB = 0, false, nil end
        if mgr and mgr.diff then
            d = Take.MgrDiff(mgr, info.key)
            Take.OverrideDot(tile, nil)
            onlyA, onlyB = d and d.kind == "a" or false, d and d.kind == "b" or nil
            d = d and d.kind == "changed" or nil
        end
        tile._cmpHit = n > 0 or onlyA or onlyB or d or nil
        if d then Take.TileLine(tile, Take.DiffersTag(mgr.isB), -52) else Take.OnlyLine(tile, onlyB, -52, onlyA) end
        Take.StrikeTile(tile, onlyA and S.peeking)
        -- while peeking, a tile only B has is tinted like a marked row
        MarkTint(tile, "_euiCmpTileTint", d or onlyB and S.peeking or mgr and (onlyA or onlyB))
        if n <= 0 then
            if p then p:Hide() end
            return
        end
        if not p then
            p = EllesmereUI.MakeCountPill(tile, EllesmereUI.COMPARE_COUNT_D or 20, 12, { CMP_R, CMP_G, CMP_B, 0.9 })
            p:SetScript("OnEnter", function()
                p:SetFill(CMP_R, CMP_G, CMP_B, 1)
                if type(p._tip) == "function" then p._tip(p, true)
                elseif p._tip then EllesmereUI.ShowWidgetTooltip(p, p._tip) end
            end)
            p:SetScript("OnLeave", function()
                p:SetFill(CMP_R, CMP_G, CMP_B, 0.9)
                EllesmereUI.HideWidgetTooltip()
            end)
            p:SetMouseClickEnabled(false)
            tile._euiCmpTile = p
            local Pool = EllesmereUI._Pool
            if Pool and Pool.Gen and Pool.Gen(tile) then
                Pool.Attach(tile, p, "_euiCmpTile", function(h) h._tip = nil end)
            end
        end
        -- Left of the toggle pill's column, centered on the tile.
        p:ClearAllPoints()
        p:SetPoint("CENTER", tile, "RIGHT", -58, 0)
        p:SetFrameLevel(tile:GetFrameLevel() + 6)
        p:SetCount(tostring(n))
        p._tip = Take.MenuTipFn(info.folder, info.page, info.key)
        p:Show()
    end
    UpdateManagerTiles = function()
        for tile, info in pairs(tiles) do
            if tile._cmpTile == info then Update(tile, info)
            else
                tiles[tile] = nil
                if tile._euiCmpTile then tile._euiCmpTile:Hide() end
                if tile._euiCmpTileTint then tile._euiCmpTileTint:Hide() end
                -- (dressed as a ghost since: the line is the ghost's)
                local q = tile._euiCmpGhost
                if tile._euiCmpOnly and not (q and q:IsShown()) then tile._euiCmpOnly:Hide() end
                if tile._euiCmpDot then tile._euiCmpDot:Hide() end
            end
        end
        Take.MoreMarks()
    end
    -- Every list tile on screen: A's (and B's while peeking) and the ghosts.
    -- fn(tile, entry key, ghost entry or nil)
    function Take.EachTile(fn)
        for tile, info in pairs(tiles) do
            if tile._cmpTile == info and tile:IsVisible() then fn(tile, info.key, nil) end
        end
        for tile in pairs(Take.ghosts) do
            local g = tile._euiCmpGhost
            if g and g._e and g:IsShown() and tile:IsVisible() then fn(tile, g._e.key, g._e) end
        end
    end
    -- The lists those tiles sit in, top one first.
    function Take.Lists()
        local out, seen = {}, {}
        Take.EachTile(function(tile)
            local child = tile:GetParent()
            local sf = child and child:GetParent()
            if sf and sf.SetVerticalScroll and not seen[sf] then
                seen[sf] = true
                out[#out + 1] = sf
            end
        end)
        table.sort(out, function(a, b) return (a:GetTop() or 0) > (b:GetTop() or 0) end)
        return out
    end
    function Take.ScrollOf(sf)
        local v = sf:GetVerticalScroll()
        if type(v) ~= "number" or (issecretvalue and issecretvalue(v)) then return 0 end
        return v
    end
    function Take.ScrollList(sf, v)
        local child = sf:GetScrollChild()
        sf:SetVerticalScroll(math.max(0, math.min(v, child and math.max(0, child:GetHeight() - sf:GetHeight()) or v)))
        local fn = sf:GetScript("OnScrollRangeChanged")   -- its scrollbar follows
        if fn then pcall(fn, sf) end
    end
    -- A rebuild that keeps the page's lists where they stand (again a frame
    -- later, for a height set then).
    function Take.KeepLists(fn)
        local at = {}
        for i, sf in ipairs(Take.Lists()) do at[i] = Take.ScrollOf(sf) end
        fn()
        local function Put() for i, sf in ipairs(Take.Lists()) do if at[i] then Take.ScrollList(sf, at[i]) end end end
        Put()
        C_Timer.After(0, Put)
    end
    -- Scrolls the page's list to an entry's tile.
    function Take.ScrollToTile(key)
        local done = false
        Take.EachTile(function(tile, k)
            if k == key and not done then
                done = true
                local child = tile:GetParent()
                local sf = child and child:GetParent()
                local _, _, _, _, ty = tile:GetPoint(1)
                if sf and sf.SetVerticalScroll and type(ty) == "number" then
                    local h, view = tile:GetHeight(), sf:GetHeight()
                    local at, maxV = sf:GetVerticalScroll(), math.max(0, child:GetHeight() - view)
                    if -ty < at then at = -ty elseif -ty + h > at + view then at = -ty + h - view end
                    sf:SetVerticalScroll(math.max(0, math.min(at, maxV)))
                end
            end
        end)
    end
    -- key: the tile's entry as the page's selector variants name it.
    function EllesmereUI.CompareTile(tile, folder, page, key)
        if not tile or key == nil then return end
        local info = { folder = folder, page = page, key = key }
        tile._cmpTile = info
        tiles[tile] = info
        Update(tile, info)
    end
end

local CDM_FOLDER, CDM_PAGE = "EllesmereUICooldownManager", "CDM Bars"
local Spells = {}   -- filled in EUI_Profiles_Compare_Spells.lua
local RequestWalk   -- forward

local function OnPassPage(token, folder, page, key, cfgs, wrapper, filtered)
    if token ~= S.token then return end
    local ex = Excluded(folder)
    if ex == true or (type(ex) == "table" and ex[page]) then return end
    -- the list of hidden spells: no bar of the menu, filled per character
    if folder == CDM_FOLDER and key == "__ghost_cd" then return end
    if wrapper then
        cfgs = {}
        CollectCfgs(wrapper, cfgs, filtered)
    end
    cfgs = cfgs or {}
    local n, labels, onlyA, shared = CountRows(cfgs, folder, page, key)
    local sn = 0
    if key ~= nil and not onlyA then
        local sl
        sn, sl = Spells.Count(folder, page, key)
        n = n + sn
        for _, l in ipairs(sl or {}) do labels[#labels + 1] = l end
    end
    if key == nil then
        if folder == CDM_FOLDER and page == Spells.GLOW_PAGE then
            local gn, gl = Spells.Count(folder, page)
            n = n + gn
            for _, l in ipairs(gl) do labels[#labels + 1] = l end
        end
        SetPageRows(folder, page, n, labels)
        return
    end
    SetVariant(folder, page, key, n, labels, onlyA, sn, shared)
end

-- Frames whose position differs, per POSITION_KEYS subtree (one per entry
-- under it): counted in the tooltip, not as rows.
local function PositionCount(folder)
    local keys = POSITION_KEYS[folder]
    local raw = keys and RawOf(folder)
    if not raw then return 0 end
    local seen, n = {}, 0
    local pat = "^[^" .. FS .. "]+" .. FS .. "([^" .. PS .. "]+)" .. PS .. "([^" .. PS .. "]+)"
    for fkey in pairs(raw) do
        local top, item = fkey:match(pat)
        if top and keys[top] and not seen[top .. PS .. item] then
            seen[top .. PS .. item] = true
            n = n + 1
        end
    end
    return n
end

-- Sidebar and tab counts (EllesmereUI_Panel.lua): rows per module and page,
-- their names for the tooltips, and the lines rows cannot show (positions,
-- Unlock Mode anchors). Nothing until the first pass has finished.
local function PushCounts(clear)
    local fn = EllesmereUI.SetCompareCounts
    if not fn then return end
    if clear then fn(nil); return end
    -- Until the first pass has finished the shown counts stay (none, or a
    -- restart's previous ones).
    if not S.passDone then return end
    local counts, details = {}, {}
    for folder, pages in pairs(S.rows) do
        local n, pn, pl = 0, {}, {}
        for page, r in pairs(pages) do
            local total = r.n or 0
            if total > 0 then
                n = n + total
                pn[page], pl[page] = total, r.labels or {}
            end
        end
        counts[folder] = n
        details[folder] = { pages = pn, labels = pl }
        local P = folder == CDM_FOLDER and pages["Tracking Bars"] and Spells.TbbPairs()
        if P and P.arranged then
            details[folder].notes = { ["Tracking Bars"] = EllesmereUI.L("The bars are grouped or ordered differently. This is not compared.") }
        end
    end
    -- Per selector entry (the sidebar tooltip lists them under their tab):
    -- details[folder].entries[page] = { { text, n, only }, ... }.
    for folder, pages in pairs(S.rows) do
        for page, r in pairs(pages) do
            local d = details[folder]
            if (r.variants or r.bars) and d then
                local list = {}
                for _, e in ipairs(SelectorEntries(folder, page, true) or {}) do
                    if e.n and e.n > 0 then list[#list + 1] = e end
                end
                if #list > 0 then
                    d.entries = d.entries or {}
                    d.entries[page] = list
                end
            end
        end
    end
    -- Positions and anchors count on the sidebar's Unlock Mode row
    -- ("_EUIUnlock", Panel), not on the module or Global Settings.
    -- list: the rows of its sidebar card (Panel); extra: the same as text.
    -- With registered Unlock Mode elements the ghosts' own rules count
    -- (Ghosts.Count); the raw position and anchor keys are the fallback.
    local unlockN, unlockLines, unlockList = 0, {}, {}
    local byElem = Ghosts.Count and Ghosts.Count()
    if byElem then
        for _, r in ipairs(byElem) do
            unlockList[#unlockList + 1] = r
            unlockLines[#unlockLines + 1] = r.text .. ": " .. (r.note or EllesmereUI.Lf("Only in '%1$s'", r.only or "?"))
        end
        unlockN = #byElem
    end
    for folder in pairs(byElem and {} or POSITION_KEYS) do
        local m = PositionCount(folder)
        if m > 0 then
            unlockN = unlockN + m
            local title = EllesmereUI.GetModuleTitle and EllesmereUI:GetModuleTitle(folder)
            unlockLines[#unlockLines + 1] = EllesmereUI.Lf("%1$s: %2$d positions", L(title or folder), m)
            unlockList[#unlockList + 1] = { text = L(title or folder), n = m }
        end
    end
    local links = not byElem and RawOf("_EUIGlobal")
    if links and next(links) then
        local names, gN = AnchorNames(links), S.rawN["_EUIGlobal"]
        unlockN = unlockN + (#names > 0 and #names or gN)
        unlockLines[#unlockLines + 1] = #names > 0
            and EllesmereUI.Lf("Anchors: %1$s", table.concat(names, ", "))
            or EllesmereUI.Lf("%1$d layout differences.", gN)
        unlockList[#unlockList + 1] = { text = EllesmereUI.L("Anchors"), n = #names > 0 and #names or gN }
        for _, nm in ipairs(names) do unlockList[#unlockList + 1] = { text = nm, sub = true } end
    end
    if unlockN > 0 then
        counts["_EUIUnlock"] = unlockN
        details["_EUIUnlock"] = { title = EllesmereUI.L("Unlock Mode"), pages = {}, labels = {}, extra = unlockLines,
            list = unlockList }
    end
    S.same = next(S.rows) ~= nil
    for _, n in pairs(counts) do if n > 0 then S.same = false end end
    for _, d in pairs(details) do if d.entries or d.notes then S.same = false end end
    for _, pages in pairs(S.rows) do for _, r in pairs(pages) do if r.emptyA then S.same = false end end end
    S.unshown = S.same and S.Unshown() or nil
    fn(counts, details)
    UpdateSelectorBadges()
end

local passQueue = {}
local function RunPass(only)
    Take.ManagerReset()
    local Walker = EllesmereUI.WalkPageRows
    if not Walker then S.passDone = true; return end
    if S.cancelPass then
        -- One pass at a time: a module pass waits for the running one.
        if only then passQueue[only] = true end
        return
    end
    local token = S.token
    S.cancelPass = Walker(function(...)
        -- Counted against the base copies, also while Hold to Peek has the
        -- ones with B's spec values in their place.
        local peek = S.baseCopies ~= nil
        if peek then Ov.PeekSwap(false) end
        local ok, err = pcall(OnPassPage, token, ...)
        if peek then Ov.PeekSwap(true) end
        if not ok then geterrorhandler()(err) end
    end, function()
        if token ~= S.token then return end
        S.cancelPass = nil
        S.passDone = true
        PushCounts()
        InvalidateMenus()
        Take.SyncTiles()
        RequestWalk()
        local nextOne = next(passQueue)
        if nextOne then passQueue[nextOne] = nil; RunPass(nextOne) end
    end, only)
end

-- Development check, called by nothing: the stored differences no row of any
-- page reads, so nothing marks or counts them. /run EllesmereUI.CompareUnread()
-- while comparing. Per page each value of B is set to A's for one read of
-- every row: a value that changes none has no row there. Leaves out positions
-- and what lies outside a module's profile (spells, fonts, colors).
-- report(list) gets the keys, else they go to the chat.
function EllesmereUI.CompareUnread(report)
    local Walker = EllesmereUI.WalkPageRows
    if not (S.active and S.passDone and Walker) or S.cancelPass or S.peeking then return end
    local token, left = S.token, {}
    for folder in pairs(S.copies) do
        local pos, own = POSITION_KEYS[folder], {}
        for fkey in pairs(RawOf(folder)) do
            local segs = Segments(fkey:sub(#folder + #FS + 1))
            if not (pos and pos[segs[1]]) then own[fkey] = segs end
        end
        left[folder] = own
    end
    local function Seen(rows)
        for _, row in ipairs(rows) do
            local vals = {}
            for k, it in pairs(row.items and row.items.map or {}) do vals[k] = it.value == nil or it.value end
            row.items = vals
        end
        return rows
    end
    local function Page(folder, page, _, cfgs, wrapper, filtered)
        local own = left[folder]
        local ex = Excluded(folder)
        if not own or ex == true or (type(ex) == "table" and ex[page]) then return end
        if wrapper then
            cfgs = {}
            CollectCfgs(wrapper, cfgs, filtered)
        end
        local live = LiveProfileOf(folder)
        UnderBKey(folder, page, function()
            local before = Seen(ReadCfgs(cfgs or {}))
            for fkey, segs in pairs(own) do
                local a, b = live, S.copies[folder]
                for i = 1, #segs - 1 do
                    a, b = type(a) == "table" and a[SegKey(a, segs[i])], type(b) == "table" and b[SegKey(b, segs[i])]
                end
                if type(a) == "table" and type(b) == "table" then
                    local last = segs[#segs]
                    local k = b[SegKey(b, last)] ~= nil and SegKey(b, last) or SegKey(a, last)
                    local was = b[k]
                    b[k] = EllesmereUI.Lite.DeepCopy(a[k])
                    local ok, now = pcall(ReadCfgs, cfgs or {})
                    b[k] = was
                    if ok and not SameDeep(before, Seen(now)) then own[fkey] = nil end
                end
            end
        end)
    end
    S.cancelPass = Walker(function(...)
        if token == S.token then Page(...) end
    end, function()
        if token ~= S.token then return end
        S.cancelPass = nil
        local list = {}
        for _, own in pairs(left) do
            for fkey in pairs(own) do list[#list + 1] = (fkey:gsub("[" .. FS .. PS .. "]", ".")) end
        end
        table.sort(list)
        if report then report(list) else
            for _, k in ipairs(list) do print(k) end
        end
        local nextOne = next(passQueue)
        if nextOne then passQueue[nextOne] = nil; RunPass(nextOne) end
    end)
end

local function SessionActive()
    return EllesmereUI.SpecOverrides_EditSessionActive
        and EllesmereUI.SpecOverrides_EditSessionActive() or false
end

-- Profiles switched, deleted, renamed or replaced under the mode: it ends.
local function StillValid()
    local profiles = ProfilesDB()
    if not profiles then return false end
    if (EllesmereUIDB.activeProfile or "Default") ~= S.aName then return false end
    if profiles[S.aName] ~= S.aRoot or profiles[S.bName] ~= S.bRoot then return false end
    return S.bRoot ~= nil
end

-- B's copies hold B's overrides for the spec and conditional of the start:
-- a spec change or a conditional flip builds them again.
local function ViewActive()
    return EllesmereUI.SpecOverrides_ViewActive
        and EllesmereUI.SpecOverrides_ViewActive() or false
end

local restartQueued = false
local function RequestRestart()
    -- while B is still built: once more when it is done (Start)
    if S.building then S.again = true end
    if not S.active or restartQueued then return end
    restartQueued, S.asked = true, GetTime()
    C_Timer.After(0, function()
        restartQueued = false
        if S.active and S.bName then Take.OrEnd(function() I.Start(S.bName, true) end) end
    end)
end

local function Walk()
    local root = _G.EllesmereUIFrame
    if not (root and root:IsShown()) then return end
    -- A slider or color picker drag writes every frame; the drag end asks for
    -- one walk with the final value.
    if EllesmereUI._sliderDragging or EllesmereUI._colorDragging then return end
    if not StillValid() or SessionActive() then I.End(); return end
    if Take.Pv then return end   -- a standing preview shows B: no marks, no counts
    if EllesmereUI._panelCollapsed then return end   -- no row is shown: walked when it unfolds

    local recount = next(S.dirty) ~= nil and not S.peeking
    if recount then
        local rebuilt = false
        for folder in pairs(S.dirty) do
            local sm = EllesmereUIDB.syncedModules
            local t = sm and sm[folder]
            if type(t) == "table" and t[S.aName] and t[S.bName] then
                S.copies[folder] = BuildCopy(folder)
                ApplyOverrides(folder)
                Ov.PeekCopy(folder)
                rebuilt = true
                S.copyGen = (S.copyGen or 0) + 1
            end
            AlignCopy(folder, S.copies[folder])
            AlignCopy(folder, S.peekCopies[folder])
            S.raw[folder] = nil
            if ROOT_MODULES[folder] then S.raw["_EUIGlobal"] = nil end
        end
        wipe(S.dirty)
        -- A rebuilt synced copy can flip B's Dark Mode tier: B's conditional
        -- is resolved again, and a change builds everything anew.
        if rebuilt and ResolveBGid() ~= S.bGid then RequestRestart() end
    end
    -- Entering or leaving Default Editing Mode changes what A shows: B is
    -- resolved again for the new view.
    if ViewActive() ~= S.view or Ov.OnNow() ~= S.ovOn then RequestRestart() end
    -- An override changed without a setter (the Overrides list): its
    -- folders count their pages again.
    for f in pairs(Ov.Refresh()) do
        if S.passDone then RunPass(f) end
    end

    local excluded = IsExcludedPage()
    -- Only differences was turned off: its hidden rows come back before the
    -- count (Party hides differing rows too, those under its sync covers).
    if S.filterPending and not S.onlyDiff and not excluded and EllesmereUI.SetInlineRowFilter then
        EllesmereUI.SetInlineRowFilter(nil)
    end
    local slots = {}
    CollectSlots(root, slots, excluded)
    if excluded then
        for i = 1, #slots do HideMark(slots[i]) end
        PushCounts()
        UpdateBanner(true)
        return
    end

    local cfgs = {}
    for i = 1, #slots do cfgs[i] = EllesmereUI.CompareSlotCfg(slots[i]) end
    local module, page = EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage()
    local tr = {}
    local aVals = ReadCfgs(cfgs, module, tr)
    local bVals
    local _, inB, selKey = UnderBKey(module, page, function() bVals = ReadCfgs(cfgs, module, tr) end)
    S.onlyInA = inB == false

    -- sharedN: marked rows that count with the page, not with the entry
    local pageN, sharedN, labels, markedNow = 0, 0, {}, {}
    local shared = selKey ~= nil and bVals and {} or nil
    for i = 1, #slots do
        local region, cfg = slots[i], cfgs[i]
        local diffs = bVals and RowDiffs(cfg, aVals[i], bVals[i])
        if diffs or shared then
            local own, common = RowWeight(cfg, diffs, labels, shared)
            pageN, sharedN = pageN + own, sharedN + common
        end
        if diffs then
            ShowMark(region, RowTitle(cfg), diffs)
            markedNow[#markedNow + 1] = region
        else
            HideMark(region)
        end
    end
    if #markedNow > 0 then
        if S.peekBuild then Take.PeekDashes(markedNow) else Take.MarkDashes(markedNow) end
    end
    -- An entry in A only: no marks, it counts as one row (the strip says so).
    if S.onlyInA then pageN, labels = OnlyInA() end
    -- CDM Bars: the shown bar's spells (count and preview icons).
    local spellN = 0
    local glows = module == CDM_FOLDER and page == Spells.GLOW_PAGE
    if not S.onlyInA and (selKey ~= nil or (glows and not S.peekBuild)) then
        local sl
        spellN, sl = Spells.Count(module, page, selKey)
        pageN = pageN + spellN
        for _, l in ipairs(sl or {}) do labels[#labels + 1] = l end
    end
    -- A peek shows B's build of the page (S.peekBuild): its rows are marked
    -- against A, but no count, spell mark or pass state follows from them.
    local peekBuild = S.peekBuild
    if module == CDM_FOLDER and page == CDM_PAGE and not S.onlyInA and not peekBuild then
        Spells.MarkPreview(selKey)
    elseif glows then
        Spells.MarkGlows()   -- also on B's build: the marks stay, the import waits
    else
        Spells.ClearMarks()
    end
    -- The page on screen replaces its pass count; on a selector page the
    -- selected entry's count, and the page sum follows.
    if S.passDone and module and page and not peekBuild then
        local r = S.rows[module] and S.rows[module][page]
        if selKey ~= nil then
            -- an inherited entry's page holds no rows ("Edit it there"): its
            -- count of the pass stays
            local had = r and r.variants and r.variants[selKey]
            if #slots > 0 or S.onlyInA or spellN > 0 or not had then
                SetVariant(module, page, selKey, pageN, labels, S.onlyInA, spellN, shared)
            end
        elseif not (r and r.variants) or not (EllesmereUI.PageVariants and EllesmereUI.PageVariants(module, page)) then
            -- a selector page with no entry selected (Buff Manager without
            -- a chosen indicator) keeps the pass's entries; one whose last
            -- entry was deleted holds none now
            SetPageRows(module, page, pageN, labels)
        end
    end
    if not peekBuild then
        -- the import button also counts B's bars A lacks (dialog lines only):
        -- after the lists above, which an undo may just have changed
        local tbbN = 0
        for _, s in ipairs(Spells.BarSlots()) do
            for _, it in ipairs(s.items) do if it.tbbKey then tbbN = tbbN + 1 end end
        end
        -- an entry only in A holds nothing to import
        S.pageCount = (S.onlyInA and 0 or pageN + sharedN) + tbbN
        PushCounts()
    end
    -- Only differences: applied after the marks of a new page are known, never
    -- on a write (a row would vanish under the control being dragged).
    local differs = #markedNow > 0 or glows and Spells.glowRows
    if S.filterPending then
        S.filterPending, Take.keepH = false, nil
        if EllesmereUI.SetInlineRowFilter then
            EllesmereUI.SetInlineRowFilter(S.onlyDiff and RowShowsDiff or nil)
            -- the page's own covers (party sections synced with raid) keep their place
            -- while the rows move up: hidden as in a typed search
            if S.onlyDiff and EllesmereUI._onInlineSearch then EllesmereUI._onInlineSearch(" ") end
        end
        Take.FilterNote(S.onlyDiff and not differs, spellN > 0 and (not glows or Spells.glowShown))
    elseif differs then
        Take.FilterNote(false)
    end
    UpdateBanner(false)
    if not peekBuild then Take.SyncTiles() end
end

-- Only differences left no row on the page: one line says why it is empty.
-- icons: the preview's icons differ (CDM Bars). On the scroll child, whose
-- children a page switch hides.
function Take.FilterNote(on, icons)
    local f = Take._filterNote
    local child = on and EllesmereUI._scrollFrame and EllesmereUI._scrollFrame:GetScrollChild()
    local box = EllesmereUI._tabBar and EllesmereUI._tabBar._searchBox
    if not child or Take.FilterIdle() or S.peeking or Take.Pv or (box and box:GetText() ~= "") then
        if f then f:Hide() end
        return
    end
    if not f then
        f = CreateFrame("Frame", nil, child)
        PP.Size(f, 600, 20)
        f._fs = EllesmereUI.MakeFont(f, 14, nil, 1, 1, 1, 0.75)
        f._fs:SetPoint("CENTER")
        Take._filterNote = f
    end
    f:SetParent(child)
    f:ClearAllPoints()
    PP.Point(f, "TOP", child, "TOP", 0, -50 - (Take.keepH or 0))
    f:SetFrameLevel(child:GetFrameLevel() + 20)
    f._fs:SetText(S.onlyInA and EllesmereUI.Lf("Only in '%1$s'", (tostring(S.aName or "?"):gsub("|", "||")))
        or icons and EllesmereUI.L("No setting differs here. The marked icons above do.")
        or EllesmereUI.L("No setting differs here."))
    f:Show()
end

-- fn(...) with its error handed to the error handler: the caller goes on.
function Take.Try(fn, ...)
    local ok, r = pcall(fn, ...)
    if not ok then geterrorhandler()(r) end
    return ok, r
end

-- Runs fn; when it raises, Compare ends and says so. page: fn read the page
-- on screen, else the profiles.
function Take.OrEnd(fn, page)
    if Take.Try(fn) then return end
    Take.Try(I.End)
    EllesmereUI:ShowConfirmPopup({
        title = EllesmereUI.L("Compare & Import"),
        message = page and EllesmereUI.L("This page can't be compared. The comparison was closed.")
            or EllesmereUI.L("These profiles can't be compared. The comparison was closed."),
        confirmText = EllesmereUI.L("OK"),
        hideCancel = true,
        onConfirm = function() end,
    })
end

local function WalkNow()
    if S.active then Take.OrEnd(Walk, true) end
end

local walkQueued = false
RequestWalk = function()
    if not S.active or walkQueued then return end
    walkQueued = true
    C_Timer.After(0, function()
        walkQueued = false
        WalkNow()
    end)
end

I.Accessors, I.CDM_FOLDER, I.CDM_PAGE = Accessors, CDM_FOLDER, CDM_PAGE
I.CollectSlots, I.InvalidateMenus = CollectSlots, InvalidateMenus
I.IsExcludedPage, I.menuButtons, I.passQueue = IsExcludedPage, menuButtons, passQueue
I.PushCounts, I.ReadCfgs, I.RequestRestart = PushCounts, ReadCfgs, RequestRestart
I.RequestWalk, I.RowDiffs, I.RowTitle = RequestWalk, RowDiffs, RowTitle
I.RunPass, I.SessionActive, I.Spells = RunPass, SessionActive, Spells
I.StillValid, I.UpdateSelectorBadges = StillValid, UpdateSelectorBadges
I.ViewActive, I.WalkNow = ViewActive, WalkNow
I.broken = false
