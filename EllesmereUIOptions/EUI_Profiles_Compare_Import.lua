if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Profiles_Compare_Import.lua
--
--  Compare Profiles: takes values of B into A, from a card or the Import
--  dialog.
--  Loads after EUI_Profiles_Compare_Spells.lua; reads ns._compareInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._compareInternals
-- EUI_Profiles_Compare.lua or an earlier part of it failed to load.
if not I or I.broken then return end
I.broken = true

local PP = EllesmereUI.PanelPP
local L = EllesmereUI.L
local AccDiffers, CMP_B, CMP_G, CMP_R, FS = I.AccDiffers, I.CMP_B, I.CMP_G, I.CMP_R, I.FS
local LiveProfileOf, Ov, Pack, Registry, S = I.LiveProfileOf, I.Ov, I.Pack, I.Registry, I.S
local SameDeep, SamePacked, UnderBKey = I.SameDeep, I.SamePacked, I.UnderBKey
local AccentRGB, HoverTip, NAME_MAX_W = I.AccentRGB, I.HoverTip, I.NAME_MAX_W
local PreviewRepaint, ProfilePill, ShortName = I.PreviewRepaint, I.ProfilePill, I.ShortName
local Take, Accessors, CollectSlots = I.Take, I.Accessors, I.CollectSlots
local IsExcludedPage, ReadCfgs, RowDiffs = I.IsExcludedPage, I.ReadCfgs, I.RowDiffs
local RowTitle, Spells, StillValid = I.RowTitle, I.Spells, I.StillValid
local ViewActive = I.ViewActive

-------------------------------------------------------------------------------
--  Take from B: B's value of a differing row written into A through the
--  row's own setter, as one undo step (a badge click, or the page dialog of
--  the strip's take button). B is never written. Every row is read into
--  accessors before the first write: a setter that rebuilds the page hands
--  its regions to other rows.
-------------------------------------------------------------------------------
do
    local DeepCopy = EllesmereUI.Lite.DeepCopy
    local KIND = { toggle = "toggle", checkbox = "toggle", slider = "slider",
        dropdown = "dropdown", colorpicker = "color" }
    local GREY_RGB = { 0.7, 0.7, 0.72 }

    -- A setting held by an override in A: the first line of the gold tip
    -- (any group, also another spec's or an inactive conditional's), traced
    -- for the one accessor (SpecOverrides_AccessorHeldTip); without that
    -- function the slot's own gold tip or live conditional overlay.
    local function FirstLine(tip)
        if type(tip) == "string" and tip ~= "" then return tip:match("^[^\n]+") or tip end
    end
    local function HeldBy(region, acc)
        local per = EllesmereUI.SpecOverrides_AccessorHeldTip
        -- Default Editing Mode writes the base values under the overrides,
        -- as a click by hand does there; the applied conditional's keys
        -- stay blocked, as for the hand
        if S.view then
            if not (per and acc) then return nil end
            local r = Ov.Traced(per, acc)
            return (r and r[2]) and EllesmereUI.L("Conditional: set it in the group") or nil
        end
        if per then
            if not acc then return nil end
            local r = Ov.Traced(per, acc)
            return r and FirstLine(r[1]) or nil
        end
        local tip = FirstLine(region._specOvTip)
        if tip then return tip end
        local ca = region._specOvCondActive
        if ca and ca:IsShown() then
            return (ca._label and ca._label:GetText()) or EllesmereUI.Lf("Overridden in '%1$s'", S.aName or "?")
        end
    end

    -- Override lines: A's stored value of a key for the current spec, and
    -- why B's cannot go into A's group, or nil.
    local function OvNow(fk)
        local Layer = EllesmereUI.SpecOverrides_OverrideLayer
        local ok, l = false, nil
        if Layer then ok, l = pcall(Layer, fk:match("^([^" .. FS .. "]+)")) end
        if ok and type(l) == "table" then return l[fk] end
        return nil
    end
    local function SectionKey(region)
        local row = region._isOptionRow and region or region:GetParent()
        local hdr = row and row._sectionHeader
        return hdr and hdr._sectionName or nil
    end
    -- a border size key and its exact-size companion ("<key>Px") go together, as
    -- does a Party page setting with the mark that it was turned on (Ov.WithRoom)
    function Ov.Pair(fks)
        return #fks == 2 and (fks[2] == fks[1] .. "Px" or fks[2] == fks[1] .. "Room")
    end
    local function OvReason(d, module, region)
        if d.bGone then return EllesmereUI.Lf("Only in '%1$s'", S.aName or "?") end
        -- a color goes whole: every channel must be free
        if (d.col and not d.colOk) or (not d.col and #d.fks > 1 and not Ov.Pair(d.fks)) then
            return EllesmereUI.L("Cannot be imported: set it in the override group")
        end
        local Why = EllesmereUI.SpecOverrides_ImportOverrideBlocked
        if not (Why and EllesmereUI.SpecOverrides_ImportOverride and LiveProfileOf(module or "")) then
            return EllesmereUI.L("Cannot be imported: set it by hand")
        end
        local ok, code, text
        for _, fk in ipairs(d.col or { d.fks[1] }) do
            ok, code, text = pcall(Why, fk, SectionKey(region))
            if not ok then return EllesmereUI.L("Cannot be imported: set it by hand") end
            if code then break end
        end
        if not code and d.col and not d.rm and Ov.Partial(d.col) then return EllesmereUI.L("Cannot be imported: set it by hand") end
        if code == "nogroup" then
            return EllesmereUI.IS_FOREVER and EllesmereUI.Lf("No override group for your class in '%1$s'", S.aName or "?")
                or EllesmereUI.Lf("No override group for this spec in '%1$s'", S.aName or "?")
        end
        if code == "cond" then return EllesmereUI.L("Conditional: set it in the group") end
        if code then return text or EllesmereUI.L("Cannot be imported: set it by hand") end
        return nil
    end

    -- Why one difference cannot be taken, or nil.
    -- src: the slot's elements (EllesmereUI.CompareItems), or nil.
    local function Reason(d, acc, aRow, bRow, held, src)
        if d.item then
            if d.bData == nil then return EllesmereUI.Lf("Only in '%1$s'", S.aName or "?") end
            if not (src and type(src.put) == "function") then return EllesmereUI.L("This list cannot be imported yet") end
            if held then return held end
            if type(src.ready) == "function" then
                local ok, why = pcall(src.ready, d.key)
                if ok and type(why) == "string" then return L(why) end
            end
            return nil
        end
        if not acc then return EllesmereUI.L("Cannot be imported: set it by hand") end
        -- cmpNoImport: a reason, or function(bValue) -> a reason or nil
        local no = acc.cmpNoImport
        if type(no) == "function" then no = no(bRow[d.acc] and bRow[d.acc][1]) end
        if no then return L(no) end
        if acc.cmpOrder and not acc.setValue then return EllesmereUI.L("Order cannot be imported yet") end
        if acc.cmpList and not acc.setValue then return EllesmereUI.L("This list cannot be imported yet") end
        if not acc.setValue then return EllesmereUI.L("Cannot be imported: set it by hand") end
        if held then return held end
        if d.bGone then return EllesmereUI.Lf("Only in '%1$s'", S.aName or "?") end
        local p = aRow[d.acc]
        local hidden = EllesmereUI.Lf("'%1$s' does not show this: turn on what it belongs to first", S.aName or "?")
        -- a setting A only hides (its slot holds another element) imports on its own
        if aRow.off or not p or (Take.Unset(acc, p) and not p.hid) then
            return hidden
        end
        if acc.cmpGate and not (aRow.gate and aRow.gate[d.acc]) then return hidden end
        return nil
    end

    -- regions -> slots { title, frame, items }; item { part, a, b, reason }
    -- and, when takeable, its accessors and a copy of B's value (no table of
    -- B's copy reaches A).
    function Take.Snap(regions)
        local module, page = EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage()
        local cfgs = {}
        for i = 1, #regions do cfgs[i] = EllesmereUI.CompareSlotCfg(regions[i]) end
        local tr = {}
        local aVals, bVals = ReadCfgs(cfgs, module, tr), nil
        -- Selector keys are ids counted per profile (BM indicators, PAB
        -- bars): the same key may name another entry in B. Its label under
        -- A and under B must match, else nothing on the page is imported.
        local PV = EllesmereUI.PageVariants
        local v = PV and module and page and PV(module, page)
        local key = v and v.currentKey
        local labA, labB = key ~= nil and v.label and v.label(key) or nil, nil
        local _, inB = UnderBKey(module, page, function()
            bVals = ReadCfgs(cfgs, module, tr)
            local vb = labA and PV(module, page)
            labB = vb and vb.label and vb.label(key) or nil
        end)
        local slots = {}
        if inB == false or not bVals then return slots end
        local root
        -- byContent: a key made of the entry's content (Tracking Bars groups) pairs whatever the names
        if labA and labA ~= labB and not (v.byContent and v.byContent(key)) then
            root = EllesmereUI.Lf("'%1$s' has another entry in this place: set it by hand", S.bName or "?")
        end
        for i = 1, #regions do
            local aRow, bRow = aVals[i], bVals[i]
            local diffs = RowDiffs(cfgs[i], aRow, bRow)
            if diffs then
                local slot = { title = RowTitle(cfgs[i]), frame = regions[i], items = {} }
                -- the row's element list, traced like an accessor (its getter)
                local itemsAcc = cfgs[i].cmpItems and { getValue = cfgs[i].cmpItems } or nil
                for _, d in ipairs(diffs) do
                    local acc = d.accRef
                    local it = { part = d.part, a = d.a, b = d.b, frame = regions[i],
                        aR = d.aR, aG = d.aG, aB = d.aB, bR = d.bR, bG = d.bG, bB = d.bB,
                        bCond = d.bCond, onlyA = d.only == "a" or nil, onlyB = d.only == "b" or nil,
                        key = d.item and d.key or nil, tip = d.tip }
                    local held = not d.ovr and not d.list and HeldBy(regions[i], d.item and itemsAcc or acc) or nil
                    -- a list: any of its differing boxes held
                    for _, j in ipairs(not d.ovr and d.list or {}) do
                        held = held or HeldBy(regions[i], Accessors(cfgs[i])[j])
                    end
                    it.held = held
                    local src = cfgs[i].cmpItemsSrc
                    if d.ovr then
                        it.ovr, it.basePart, it.fks, it.rm, it.aNone = true, d.basePart, d.fks, d.rm, d.aNone
                        -- A's base value (the card's Base line): what a removal leaves
                        local bs = d.baseOwn or d.base
                        if bs then it.baseA, it.baseR, it.baseG, it.baseB = bs.a, bs.aR, bs.aG, bs.aB end
                        it.reason = root or OvReason(d, module, regions[i])
                    else
                        it.reason = root or Reason(d, acc, aRow, bRow, held, src)
                    end
                    if d.ovr then
                        -- the override store only: B's stored value for the
                        -- current spec's group (nil removes A's)
                        if not it.reason then
                            local fk, px = d.fks[1], d.fks[2]
                            local raw = S.ovB and S.ovB[fk]
                            local cc = rawget(regions[i], "_captureCfg") or cfgs[i]
                            local meta = { slotLabel = tostring(cc.text or "?"), module = module, page = page,
                                section = SectionKey(regions[i]), cfg = cc }
                            it.raw, it.kind = DeepCopy(raw), "dropdown"
                            it.val = { n = px and 2 or 1, it.raw, px and S.ovB and S.ovB[px] or nil }
                            it.get = function() return OvNow(fk), px and OvNow(px) or nil end
                            it.set = function(v, pv)
                                meta.pair, meta.partnerRaw = px ~= nil, pv
                                EllesmereUI.SpecOverrides_ImportOverride(fk, v, meta)
                            end
                            if px and raw == nil then it.raw = S.ovB and S.ovB[px] end
                            if d.col then
                                -- the import (false) asks for B's color as the
                                -- bases stand then; undo's record passes a map
                                local col = d.col
                                it.raw = not d.rm or nil
                                it.val = { n = 1, false }
                                it.get = function() return Ov.Now(col) end
                                it.set = function(v) Ov.Write(col, v or Ov.Plan(col), meta) end
                                it.same = function() return Ov.Settled(col) end
                            end
                        end
                    elseif not it.reason and d.item then
                        -- an element: read back by its key, written by the slot's put
                        local list, key = cfgs[i].cmpItems, d.key
                        it.item, it.kind = true, "dropdown"
                        it.get = function()
                            local ok, l = pcall(list)
                            for _, e in ipairs(ok and type(l) == "table" and l or {}) do
                                if e.key == key then
                                    if e.copy ~= nil then return e.copy end
                                    return e.value
                                end
                            end
                            return nil
                        end
                        it.set = function(v) src.put(key, v) end
                        it.val = { n = 1, DeepCopy(d.bData) }
                        -- the row's own store outside the profile joins the step
                        local cc = rawget(regions[i], "_captureCfg")
                        it.deepFn = type(cc) == "table" and type(cc.undoDeep) == "function" and cc.undoDeep or nil
                        it.after = src.after
                    elseif not it.reason then
                        local p, v = d.opacity or bRow[d.acc], {}
                        v.n = p.n
                        for k = 1, p.n do v[k] = DeepCopy(p[k]) end
                        if v[1] == nil and (acc.type == "toggle" or acc.type == "checkbox") then v.n, v[1] = math.max(v.n, 1), false end
                        -- a list: B's state of each differing box ({ [index] = value })
                        if d.list then
                            v = { n = 1, {} }
                            for _, j in ipairs(d.list) do v[1][j] = DeepCopy(bRow[j][1]) end
                        end
                        it.val, it.get, it.set, it.acc = v, acc.getValue, acc.setValue, acc
                        it.closed = acc.cmpClosed
                        -- its setter writes other settings too (a swatch A has not
                        -- chosen: the choice): a step over the profile
                        local sws = aRow.lit and aRow.lit[d.acc] == false and Take.SwatchesOf(cfgs[i], acc) or nil
                        it.whole = acc.cmpWhole or (aRow.lit and aRow.lit[d.acc] == false) or nil
                        if sws and d.opacity then
                            -- the opacity alone: A's choice stays what it is
                            it.set = function(...)
                                local lit
                                for _, sc in ipairs(sws) do lit = lit or Take.Lit(sc) and sc or nil end
                                local ok, err = pcall(acc.setValue, ...)
                                if lit and not Take.Lit(lit) then Take.ClickLit(lit) end
                                if not ok then error(err, 0) end
                            end
                        end
                        -- undo where the module has no full refresh: the choice it put back paints
                        it.repaint = sws and function()
                            for _, sc in ipairs(sws) do
                                if Take.Lit(sc) then
                                    if sc == acc.cmpSwatch then acc.setValue(acc.getValue()) else Take.ClickLit(sc) end
                                    return
                                end
                            end
                        end or nil
                        -- what the row's own undo would cover, read before any write
                        local cc = rawget(regions[i], "_captureCfg")
                        local deep = acc.undoDeep or (type(cc) == "table" and cc.undoDeep)
                        it.deepFn = type(deep) == "function" and deep or nil
                        it.after = acc.undoAfter or (type(cc) == "table" and cc.undoAfter)
                            or (acc.cmpList and cfgs[i].cmpItemsSrc and cfgs[i].cmpItemsSrc.after) or nil
                        it.reload = acc.undoReload or (type(cc) == "table" and cc.undoReload) or nil
                        -- cmpAsks: true, or function(bValue) for a row that asks on one edge only
                        local ca = acc.cmpAsks
                        if type(ca) == "function" then
                            local ok, r = pcall(ca, v[1])
                            ca = not ok or r
                        end
                        it.asks = ca and true or nil
                        -- a row the undo never records (SlotOf's noUndo rule)
                        local own = type(cc) == "table" and (cc.accessors and cc.accessors[1] or cc)
                        it.noUndo = (acc.noUndo or (own and own.noUndo) or rawget(regions[i], "_noUndo")) and true or nil
                        it.kind = KIND[acc.type] or "dropdown"
                        if it.kind == "slider" then it.fmt = acc.step
                        elseif it.kind == "dropdown" and type(acc.values) == "table" then it.fmt = acc.values end
                    end
                    slot.items[#slot.items + 1] = it
                end
                -- A gold slot where no setting traced as held (a trace that
                -- could not run): every setting stays blocked. The held one
                -- may be equal in both profiles, so every accessor is asked.
                local gold = not S.view and EllesmereUI.SpecOverrides_AccessorHeldTip and FirstLine(regions[i]._specOvTip)
                if gold then
                    local found = false
                    for _, a in ipairs(cfgs[i].accessors or { cfgs[i] }) do
                        if HeldBy(regions[i], a) then found = true; break end
                    end
                    if not found and itemsAcc and HeldBy(regions[i], itemsAcc) then found = true end
                    if not found then
                        for _, it in ipairs(slot.items) do
                            if not it.reason and not it.ovr then it.reason, it.val = gold, nil end
                        end
                    end
                end
                slots[#slots + 1] = slot
            end
        end
        return slots
    end

    local function PageSlots()
        local root, out = _G.EllesmereUIFrame, {}
        if root and root:IsShown() then CollectSlots(root, out, false) end
        return out
    end
    function Take.PageSnap()
        local slots = Take.Snap(PageSlots())
        for _, s in ipairs(Spells.PageSlots()) do slots[#slots + 1] = s end
        for _, s in ipairs(Spells.BarSlots()) do slots[#slots + 1] = s end
        return slots
    end

    -- The texts of a setting that only imports alone (it.waits of MarkAsks:
    -- "asks" or "undo"): its line in the dialog, that line's tooltip ("tip")
    -- and the card ("card"), where its own button imports it.
    function Take.WaitText(kind, where)
        local asks = kind == "asks"
        if where == "card" then
            return asks and EllesmereUI.L("Use its own Import button: it opens a popup") or EllesmereUI.L("Use its own Import button: it cannot be undone")
        elseif where == "tip" then
            return EllesmereUI.L("Ticking it clears the other ticks. Untick it to get them back.")
        end
        return asks and EllesmereUI.L("Imports alone: it opens a popup") or EllesmereUI.L("Imports alone: it cannot be undone")
    end

    -- A row that asks before it writes (cmpAsks: a confirmation popup) or
    -- that undo never records (noUndo) cannot share an undo step: with
    -- other settings to import it waits (it.waits); the dialog's box for it
    -- counts alone (it.alone: what goes together, Take.TickAlone).
    -- The settings of one noUndo row go together (no step either way).
    local function MarkAsks(slots)
        local n, rowOf, oneRow = 0, nil, true
        for _, s in ipairs(slots) do
            for _, it in ipairs(s.items) do
                if not it.reason then
                    n = n + 1
                    if not it.noUndo or (rowOf and rowOf ~= s) then oneRow = false end
                    rowOf = s
                end
            end
        end
        if n < 2 then return slots end
        for _, s in ipairs(slots) do
            for _, it in ipairs(s.items) do
                if it.asks and not it.reason then
                    it.reason, it.waits = Take.WaitText("asks"), "asks"
                    it.alone = it
                elseif it.noUndo and not oneRow and not it.reason then
                    it.reason, it.waits = Take.WaitText("undo"), "undo"
                    it.alone = s
                end
            end
        end
        return slots
    end

    -- The section a slot sits in (the page's section header), or its title.
    local function SectionOf(region)
        local row = region._isOptionRow and region or region:GetParent()
        local hdr = row and row._sectionHeader
        local name = hdr and (hdr._sectionNameLoc or (hdr._sectionName and L(hdr._sectionName)))
        return name
    end

    -- The importable rows by section, title and occurrence there (the notice
    -- counts the ones an import made importable; a row that only waits for
    -- an import of its own counts as importable).
    local function TakeableKeys(slots)
        local keys, seen = {}, {}
        for _, s in ipairs(slots) do
            local k = (SectionOf(s.frame) or "") .. "\31" .. s.title
            seen[k] = (seen[k] or 0) + 1
            for _, it in ipairs(s.items) do
                if not it.reason or it.waits then keys[k .. "\31" .. seen[k]] = true; break end
            end
        end
        return keys
    end

    -- Rows with at least one takeable setting.
    local function Takeable(slots)
        local n = 0
        for _, s in ipairs(slots) do
            for _, it in ipairs(s.items) do
                if not it.reason then n = n + 1; break end
            end
        end
        return n
    end

    -- Why nothing on the page can be taken right now, or nil. bars: the
    -- dialog, which still offers Tracking Bars only in B beside an entry in A only.
    -- pv: a preview is no reason (it ends first).
    local function Blocked(bars, pv)
        if not (S.active and StillValid()) then return EllesmereUI.L("Compare has ended") end
        if Take.Pv and not pv then return EllesmereUI.L("Not available during a preview. Click Back first.") end
        if S.peeking then return EllesmereUI.L("Not while peeking") end
        if InCombatLockdown() then return EllesmereUI.L("Not in combat") end
        if S.onlyInA and not (bars and #Spells.BarSlots() > 0) then return EllesmereUI.Lf("Only in '%1$s'", S.aName or "?") end
        return nil
    end

    local function Run(it)
        local ok, err = pcall(it.set, unpack(it.val, 1, it.val.n))
        if not ok then geterrorhandler()(err) end
    end

    -- A holds B's value: as the row compares it (an order only over the keys
    -- both hold, a slider by its shown step), an element by its data.
    local function Holds(it)
        local cur = Pack(pcall(it.get))
        if not cur then return false end
        if it.same then return it.same() end
        if it.ovr then return SameDeep(cur[1], it.val[1]) and SameDeep(cur[2], it.val[2]) end
        if it.spell then return SamePacked(cur, it.val) end
        if it.acc then return not AccDiffers(it.acc, cur, it.val) end
        return SamePacked(cur, it.val) and cur[1] ~= nil
    end

    -- The module's full refresh; false where it has none. One that raises has
    -- run: the step around it still ends.
    local function Refresh(module)
        if not EllesmereUI.RunModuleRefresh then return false end
        local ok, done = Take.Try(EllesmereUI.RunModuleRefresh, module)
        return not ok or done
    end

    -- One undo step over several setters (the undo's own record): open
    -- keeps every item's value before, close after; undo and redo run the
    -- setters with one side's values (last item first for the old side),
    -- then the module's full refresh where it has one.
    local function ImportRecord(items, module)
        local function Read(it)
            local p = Pack(pcall(it.get))
            if p then for k = 1, p.n do p[k] = DeepCopy(p[k]) end end
            return p
        end
        local rec = {}
        function rec.new() return { mixed = true } end
        function rec.open(r)
            r.old = {}
            for i, it in ipairs(items) do r.old[i] = Read(it) end
        end
        function rec.close(r)
            r.new = {}
            local changed = false
            for i, it in ipairs(items) do
                r.new[i] = Read(it)
                if not (r.new[i] and r.old[i] and SamePacked(r.new[i], r.old[i])) then changed = true end
            end
            return changed
        end
        function rec.holds(r, side)
            local vals = r[side]
            if not vals then return false end
            for i, it in ipairs(items) do
                local cur = Pack(pcall(it.get))
                if not (cur and vals[i] and SamePacked(cur, vals[i])) then return false end
            end
            return true
        end
        function rec.apply(r, side)
            local vals = r[side]
            local n = #items
            -- twice: a setter may write over a value set before it (Auto Size
            -- over a custom size), the second round sets only what is off
            for j = 1, 2 * n do
                local i = (j - 1) % n + 1
                if side == "old" then i = n - i + 1 end
                local v = vals and vals[i]
                local cur = j > n and v and Pack(pcall(items[i].get))
                if v and not (cur and SamePacked(cur, v)) then
                    local c = { n = v.n }
                    for k = 1, v.n do c[k] = DeepCopy(v[k]) end
                    local ok, err = pcall(items[i].set, unpack(c, 1, c.n))
                    if not ok then geterrorhandler()(err) end
                end
            end
            Refresh(module)
            for _, it in ipairs(items) do
                if it.item then EllesmereUI:RefreshPage(true); break end
            end
        end
        return rec
    end
    local NO_ROOT = function() return nil end

    -- ImportRoot: the module profile and every store a row's own undo names
    -- outside it (undoDeep), as one root table for the import's step; nil
    -- without a module profile (the record stands in, ImportRecord). A single
    -- setting is a step of its own (_UndoWrite), several are one step; the write
    -- is reported inside it (_NotifySettingWrite).
    local function ImportRoot(live, module)
        local root, seen = {}, {}
        for _, db in ipairs(Registry() or {}) do
            if db.folder == module and type(db.profile) == "table" then
                root[1], seen[db.profile] = db.profile, true
                break
            end
        end
        -- a page without a profile of its own (Forever Essentials): only rows
        -- that name the table they write to
        for _, it in ipairs(not root[1] and live or {}) do
            if not it.deepFn then return nil end
        end
        -- CDM: Tracking Bars and per-spell settings live in A's spell store
        -- (BuildSpellCopy's path), not every row of it names undoDeep
        if module == "EllesmereUICooldownManager" then
            local sa = EllesmereUIDB and EllesmereUIDB.spellAssignments
            local bucket = type(sa) == "table" and type(sa.profiles) == "table" and sa.profiles[S.aName]
            local sp = type(bucket) == "table" and bucket.specProfiles
            if type(sp) == "table" and not seen[sp] then
                seen[sp] = true
                root[#root + 1] = sp
            end
            if type(bucket) == "table" then
                bucket.tbbSmooth = type(bucket.tbbSmooth) == "table" and bucket.tbbSmooth or {}
                root[#root + 1] = bucket.tbbSmooth
            end
        end
        for _, it in ipairs(live) do
            if it.deepFn then
                local ok, t = pcall(it.deepFn)
                if ok and type(t) == "table" and not seen[t] then
                    seen[t] = true
                    root[#root + 1] = t
                end
            end
        end
        return root[1] and root or nil
    end

    -- The marks of racials Blizzard placed (per character, outside every
    -- profile): an import takes them off the spells it moves. close() notes
    -- which, swap() puts them back on undo and off again on redo. Not in
    -- ImportRoot: the module sets them by itself, and undo would then refuse
    -- the step as changed elsewhere.
    local function RacialMarks(module)
        local function All(create)
            return module == "EllesmereUICooldownManager" and EllesmereUI.CharData("cdmNativeRacials", create) or nil
        end
        local was, gone, undone = DeepCopy(All() or {}), {}, false
        local marks = {}
        function marks.close()
            local all = All() or {}
            for spec, ids in pairs(was) do
                for id in pairs(type(ids) == "table" and ids or {}) do
                    if not (type(all[spec]) == "table" and all[spec][id]) then gone[#gone + 1] = { spec, id } end
                end
            end
        end
        function marks.swap()
            undone = not undone
            local all = gone[1] and All(true)
            for _, g in ipairs(all and gone or {}) do
                local spec, id = g[1], g[2]
                if undone then
                    if type(all[spec]) ~= "table" then all[spec] = {} end
                    all[spec][id] = true
                elseif type(all[spec]) == "table" then
                    all[spec][id] = nil
                end
            end
        end
        return marks
    end

    -- What an import wrote though B leaves it unset (a setting that follows
    -- another one) goes again, key by key, as long as every imported value
    -- stands without it. Only in the module's own profile, against B's copy;
    -- lists are paired by id or key, an entry of A alone is left as it is.
    -- was: a copy of the profile before the import. Returns the keys that went,
    -- { table, key, value }, or false.
    local function ClearFollowers(module, was, items)
        local live, copy = LiveProfileOf(module), S.copies[module]
        if not (was and live and copy) then return false end
        local keys = {}
        local function Mate(list, e)
            local id = type(e) == "table" and (e.id or e.key)
            for _, x in ipairs(id ~= nil and id ~= false and list or {}) do
                if type(x) == "table" and (x.id or x.key) == id then return x end
            end
        end
        -- one value: anything but a table of settings (a color, a list of names)
        local function Leaf(v)
            return type(v) ~= "table" or type(v.r) == "number" or v[1] ~= nil and type(v[1]) ~= "table"
        end
        local function Walk(t, old, b, depth)
            for k, v in pairs(t) do
                local o, vb = old[k], b[k]
                local list = type(k) == "number" and #t > 0
                if list then o, vb = Mate(old, v), Mate(b, v) end
                if list and not (o and vb) or SameDeep(v, o) or type(k) == "string" and k:sub(1, 1) == "_" then
                    -- not written, no pair to read B from, or a marker
                elseif vb == nil and (Leaf(v) or type(o) ~= "table") then
                    keys[#keys + 1] = { t, k }
                elseif not Leaf(v) and type(o) == "table" and depth < 20 then
                    Walk(v, o, type(vb) == "table" and vb or {}, depth + 1)
                end
            end
        end
        Walk(live, was, copy, 0)
        local hold = {}
        for _, it in ipairs(items) do if Holds(it) then hold[#hold + 1] = it end end
        local gone, again = false, true
        while again do   -- a key may go only once another one has
            again = false
            for i = #keys, 1, -1 do
                local t, k = keys[i][1], keys[i][2]
                local v, ok = t[k], true
                t[k] = nil
                for _, it in ipairs(hold) do
                    if not Holds(it) then ok = false; break end
                end
                if ok then
                    table.remove(keys, i)
                    gone, again = gone or {}, true
                    gone[#gone + 1] = { t, k, DeepCopy(v) }
                else
                    t[k] = v
                end
            end
        end
        return gone
    end
    -- The undo of a later change by hand writes such a value back through its
    -- setter: the step takes it for its own then (SideHolds, x.newToo).
    local function AlsoNew(u, gone)
        for _, g in ipairs(gone or {}) do
            for _, x in ipairs(u.diff or {}) do
                if x.tbl == g[1] and x.key == g[2] then x.newToo = g[3] end
            end
        end
    end

    -- Writes items whose value in A still differs from B's. One plain
    -- setting: a step with its value, as a click on its row. More:
    -- one diff step over ImportRoot, as Apply to All records (undo writes
    -- back every key the setters changed, then runs the module refresh and
    -- the rows' own undoAfter); a setter that depends on another's state is
    -- run once more inside it. label (a page import): the step's name.
    -- Returns the rows now holding B's value, whether elements were written,
    -- and whether anything was written at all.
    local function Apply(items, frame, tag, label)
        local module = EllesmereUI:GetActiveModule()
        local live, elements, ovr = {}, false, {}
        for _, it in ipairs(items) do
            if not Holds(it) then
                -- override lines after the setters (a new entry's default is the new base)
                if it.ovr then ovr[#ovr + 1] = it else live[#live + 1] = it end
                if it.item then elements = true end
            end
        end
        for _, it in ipairs(ovr) do live[#live + 1] = it end
        if #live == 0 then return 0 end
        -- a list that asks: its popup writes later, as a step of its own
        if #live == 1 and live[1].asks and type(live[1].val[1]) == "table" then
            Run(live[1])
            return 0, false, true
        end
        EllesmereUI._settingsChanged = true
        local Notify = EllesmereUI._NotifySettingWrite
        local one = #live == 1 and not elements and #ovr == 0 and type(live[1].val[1]) ~= "table"
            and not live[1].spell and not live[1].whole
        local own = LiveProfileOf(module)
        local hold = EllesmereUI._compareHold and EllesmereUI._compareHold[module]
        if one then
            -- over ImportRoot too, so the neighbours its setter resets come
            -- back; not a row that asks first (its prompt records the step)
            local it = live[1]
            local root = not it.asks and ImportRoot(live, module) or nil
            local u = EllesmereUI._UndoInputBegin(nil, it.frame, it.get, it.set, it.kind, it.fmt,
                root and function() return root end, root ~= nil)
            if root and u and u.fresh then
                u.import, u.strictTx = true, true
                local rowAfter = it.after or u.after
                u.after = function()   -- the setter painted before they were back
                    Refresh(module)
                    if it.repaint then pcall(it.repaint) end
                    if type(rowAfter) == "function" then pcall(rowAfter) end
                end
            end
            local was = u and u.import and own and DeepCopy(own)
            if hold then hold(true) end
            Run(it)
            local ok, gone = Take.Try(ClearFollowers, module, was, live)
            local done = ok and gone and Refresh(module)
            if hold then Take.Try(hold, false, done) end
            Notify(it.frame)
            EllesmereUI._UndoInputEnd(u)
            if u and u.import then
                u.t = nil   -- no slider drag merges into it
                AlsoNew(u, ok and gone)
            end
        else
            local root = ImportRoot(live, module)
            -- the override store joins the step (made first, so undo finds it)
            -- (it.stores: an item that writes overrides besides its own)
            local stores = #ovr > 0
            for _, it in ipairs(live) do stores = stores or it.stores or false end
            local prof = stores and root and EllesmereUI.GetActiveProfileData()
            if prof then
                prof.specOverrides = prof.specOverrides or {}
                root[#root + 1] = prof.specOverrides
            end
            local marks = RacialMarks(module)
            local afters, seenAfter = {}, {}
            for _, it in ipairs(live) do
                if type(it.after) == "function" and not seenAfter[it.after] then
                    seenAfter[it.after] = true
                    afters[#afters + 1] = it.after
                end
            end
            -- A module without a full refresh (Bags, QoL, ...) repaints
            -- through each setter, run once with the value undo put back
            -- (not a row that asks for a reload).
            local function after()
                marks.swap()   -- before the refresh, which places racials by them
                if hold then hold(true) end
                if not Refresh(module) then
                    for _, it in ipairs(live) do
                        -- (a whole one's setter may write more than its getter reads: its undoAfter applies)
                        local p = not (it.item or it.reload or it.ovr or it.whole) and Pack(pcall(it.get))
                        if p then
                            local ok, err = pcall(it.set, unpack(p, 1, p.n))
                            if not ok then geterrorhandler()(err) end
                        end
                        if it.repaint then pcall(it.repaint) end
                    end
                end
                for _, f in ipairs(afters) do pcall(f) end
                if hold then hold(false, true) end
                if stores and EllesmereUI.SpecOverrides_StoreChanged then pcall(EllesmereUI.SpecOverrides_StoreChanged) end
                -- The profile's only override is back: the shared view, which ended
                -- as the store went empty, is on again and closing has it to leave.
                if stores and EllesmereUI.SpecOverrides_ResumeDefaultView then pcall(EllesmereUI.SpecOverrides_ResumeDefaultView) end
            end
            -- an item's guard (a CDM bar's): false takes the step out of undo
            local function Root()
                for _, it in ipairs(live) do
                    if it.guard and not it.guard() then return nil end
                end
                return root
            end
            -- it.keep (a bar of a module that selects its bars by undo views):
            -- its keys stay out of the step (id counter, selection), and the
            -- page is built inside it, so the step's view is the new bar
            local keep
            for _, it in ipairs(live) do keep = keep or it.keep end
            local u = EllesmereUI._UndoDoBegin(frame, nil, nil, root and Root or NO_ROOT, after, keep,
                not (keep and root) and ImportRecord(live, module) or nil)
            if u then
                u.import, u.strictTx, u.quiet = true, true, keep and true or nil
                u.labelTag = tag
                if label then u.label, u.section = label, nil end
                -- it.last: once undo and redo have put everything back (what
                -- after() writes into the profile, they still write over)
                -- (nothing but whole custom managers: written beside the live one)
                u.anyMgr = true
                for _, it in ipairs(live) do
                    if not it.last then u.anyMgr = nil end
                    if it.last then
                        local own = u.after
                        u.after = function()
                            if type(own) == "function" then pcall(own) end
                            it.last()
                        end
                    end
                end
            end
            local plain, was = {}, root and not keep and own and DeepCopy(own)
            for _, it in ipairs(live) do
                if not it.ovr then plain[#plain + 1] = it end
                if it.stores then was = nil end
            end
            local gone, done   -- keys cleared again; the module's full refresh ran
            if hold then hold(true) end
            Take.Try(function()
                -- a setting that holds B's value by now follows one written
                -- before it: not written, or it would stop following
                for _, it in ipairs(plain) do
                    if not it.acc or it.whole or not Holds(it) then Run(it) end
                end
                for _, it in ipairs(plain) do
                    if not Holds(it) then Run(it) end
                end
                -- before the overrides, which write the live profile too
                gone = was and ClearFollowers(module, was, plain)
                for _, it in ipairs(ovr) do Run(it) end
                for _, it in ipairs(#ovr > 0 and live or ovr) do
                    if not Holds(it) then Run(it) end
                end
            end)
            local built = {}   -- what only a build shows (Tracking Bars)
            for _, it in ipairs(live) do
                if it.build and not built[it.build] then
                    built[it.build] = true
                    Take.Try(it.build)
                end
            end
            -- counted before the clean-up, which may turn an id of B into its base
            for _, it in ipairs(live) do
                if it.settle then it.held = Holds(it); Take.Try(it.settle) end
            end
            -- A's first override entry: the panel shows the base from now on,
            -- so a hand edit after the import lands in the base, not in the spec.
            -- In that view already: out and back in, which tidies the store (new
            -- defaults, entries no group holds) inside this step instead of when
            -- the window closes, so undo still finds what the import left.
            if stores and EllesmereUI.SpecOverrides_ResumeDefaultView then
                if ViewActive() then pcall(EllesmereUI.SpecOverrides_SuspendDefaultView) end
                pcall(EllesmereUI.SpecOverrides_ResumeDefaultView)
            end
            -- a new element shows only after its module and page are rebuilt
            if elements or gone then done = Refresh(module) end
            if hold then Take.Try(hold, false, done) end
            -- without a step (a noUndo row) this notice is the barrier
            Notify(frame)
            if u and keep then Take.Try(EllesmereUI.RefreshPage, EllesmereUI, true) end
            -- a list's menu acts as it closes (a page rebuild, a reload prompt)
            local shut = {}
            for _, it in ipairs(live) do
                if it.closed then shut[it.closed] = shut[it.closed] or it.acc.cmpOrder or false end
            end
            for fn, ordered in pairs(shut) do
                local ok, err = pcall(fn, ordered)
                if not ok then geterrorhandler()(err) end
            end
            marks.close()
            if u then
                EllesmereUI._UndoEnd(u)
                AlsoNew(u, gone)
            end
            -- a page refresh only re-reads the rows: the preview shows the new list now
            for _, it in ipairs(live) do
                local repaint = (it.list or it.settle) and PreviewRepaint(module)
                if repaint then pcall(repaint); break end
            end
        end
        local rows, n = {}, 0
        for _, it in ipairs(live) do
            if (it.held or Holds(it)) and not rows[it.frame] then
                rows[it.frame] = true
                n = n + 1
            end
        end
        return n, elements, true
    end

    -- The strip's note after a take: what was taken, and the rows a taken
    -- parent switch made takeable (before: takeable on the page before).
    -- added: the CDM bars this import brought ({ key, name, tip, never }), the
    -- first of them selected by now; withRows: settings came along.
    -- say: this text instead (Take.Say).
    local function Notice(taken, more, added, withRows, of, say)
        local banner = I.Strip()
        if not banner then return end
        local n = banner._takeNote
        if not n then
            n = Take.StrokeNote(banner)
            HoverTip(n, function() return n._full, n._foot end)
            banner._takeNote = n
            -- above the strip the note covers "Special thanks to", hidden meanwhile
            function n.Thanks(on)
                local t = EllesmereUI._thanksBtn
                if t then t:SetAlpha(on and 1 or 0); t:EnableMouse(on) end
            end
            n:HookScript("OnHide", function() n.Thanks(true) end)
        end
        -- a custom manager alone (Take.ManagerSlot)
        local whole = say or taken > 0 and (of or 0) == 1 and not added and Take.mgrDone or nil
        Take.mgrDone = nil
        local function Compose(name)
            local t
            if whole then t = whole
            elseif added and #added > 1 then t = EllesmereUI.Lf("Added %1$d bars, '%2$s' is selected here", #added, name)
            elseif added and added[1].never then
                t = withRows and EllesmereUI.Lf("Imported values and added '%1$s' (hidden), now selected here", name) or EllesmereUI.Lf("Added '%1$s' (hidden), now selected here", name)
            elseif added then t = withRows and EllesmereUI.Lf("Imported values and added '%1$s', now selected here", name) or EllesmereUI.Lf("Added '%1$s', now selected here", name)
            elseif taken > 0 and (of or 0) > taken then t = EllesmereUI.Lf("Imported %1$d of %2$d settings from '%3$s'", taken, of, name)
            else t = taken > 0 and EllesmereUI.Lf("Imported values from '%1$s'", name) or EllesmereUI.L("Nothing could be imported") end
            if more == 1 then t = t .. "  " .. EllesmereUI.L("1 more row can be imported now")
            elseif more > 1 then t = t .. "  " .. EllesmereUI.Lf("%1$d more rows can be imported now", more) end
            return t
        end
        n:ClearAllPoints()
        local obh = banner._onlyBHint
        local anchor = (obh and obh:IsShown()) and obh or banner._box
        -- Beside the strip when the whole text fits up to the window's edge
        -- (12 px margin), else above its right end, up to the page title: there
        -- B's name gives way first ("..."), then the text cuts itself; the tip
        -- shows it whole.
        local br, ar = banner:GetRight(), anchor:GetRight()
        local room = (br and ar) and (br - ar - 10 - 12 - 8) or math.huge
        local name = tostring(added and added[1].name or S.bName or "?")
        local full = Compose(name)
        local text = full
        n._text:SetWidth(0)
        n._text:SetText(text)
        if (n._text:GetUnboundedStringWidth() or 0) <= room then
            n:SetPoint("LEFT", anchor, "RIGHT", 10, 0)
            n.Thanks(true)
        else
            n.Thanks(false)
            n:SetPoint("BOTTOMRIGHT", banner._box, "TOPRIGHT", 0, 6)
            local hdr = banner:GetParent()
            local title = hdr and hdr._title
            local l = title and title:GetRight() or banner:GetLeft()
            local r = banner._box:GetRight()
            room = (l and r) and (r - l - 20 - 8) or room
        end
        while taken > 0 and #name > 4 and (n._text:GetUnboundedStringWidth() or 0) > room do
            name = name:sub(1, -2):gsub("[\192-\255][\128-\191]*$", "")
            text = Compose(name .. "...")
            n._text:SetText(text)
        end
        local w = n._text:GetUnboundedStringWidth() or 0
        if w > room then
            w = math.max(room, 0)
            n._text:SetWidth(w)
            text = nil
        end
        n._full, n._foot = text ~= full and full or nil, nil
        if added then
            -- one block per bar (the note itself is on screen), its warning with it
            local t = {}
            for i, b in ipairs(added) do
                if i > 4 then t[#t + 1] = EllesmereUI.Lf("and %1$d more", #added - 4); break end
                t[#t + 1] = b.tip
            end
            if more > 0 then t[#t + 1] = more == 1 and EllesmereUI.L("1 more row can be imported now") or EllesmereUI.Lf("%1$d more rows can be imported now", more) end
            n._full, n._foot = table.concat(t, "\n\n"), EllesmereUI.L("One undo takes everything back.")
        end
        n:EnableMouse(n._full ~= nil)
        n:SetTextWidth(w)
        n._page = EllesmereUI:GetActivePage()   -- it speaks of this one (UpdateBanner)
        n:Show()
        n._gen = (n._gen or 0) + 1
        local gen = n._gen
        C_Timer.After(8, function() if n._gen == gen then n:Hide() end end)
    end

    function Take.Say(text) Notice(0, 0, nil, nil, 0, text) end
    function Take.SayChanged() Take.Say(EllesmereUI.L("The values may have changed. Nothing was imported.")) end
    -- Whether y, read again, is what x showed: an import writes only that.
    function Take.AsShown(x, y)
        return x and y and x.part == y.part and x.basePart == y.basePart and x.a == y.a and x.b == y.b
            and x.baseA == y.baseA and (x.raw == nil) == (y.raw == nil) and SamePacked(x.val, y.val) or false
    end

    -- quiet: the import only opened a row's own question (cmpAsks), whose
    -- answer writes later; no "nothing" note meanwhile.
    -- added: new CDM bars: the first is selected, its preview flashes once.
    -- items: what was asked for; taken counts the rows of it that hold B's now.
    local function After(before, taken, items, rebuild, quiet, added, withRows)
        if taken > 0 and not quiet then Take.imports = (Take.imports or 0) + 1 end   -- read by the tour
        local of, seen = 0, {}
        -- a custom manager among other lines: the general note
        if #items > 1 then Take.mgrDone = nil end
        for _, it in ipairs(items) do
            if not seen[it.frame] then seen[it.frame], of = true, of + 1 end
        end
        if added and EllesmereUI._setCDMBar then
            EllesmereUI._setCDMBar(added[1].key)
            rebuild = true
        end
        Take.Try(EllesmereUI.RefreshPage, EllesmereUI, rebuild and true or nil)
        C_Timer.After(0, function()
            if not S.active or quiet then return end
            local more = 0
            for k in pairs(TakeableKeys(Take.PageSnap())) do
                if not before[k] then more = more + 1 end
            end
            Notice(taken, more, added, withRows, of)
            local pf = added and EllesmereUI._cdmHeaderPreview
            if pf and EllesmereUI.PlayWhiteFlash then EllesmereUI.PlayWhiteFlash(pf) end
        end)
    end

    -- A badge click: every takeable difference of the slot, after a
    -- confirmation (a row that asks itself skips it); confirm reads again.
    -- pick(it, i): only the slot's settings it accepts (a card line's import)
    local function BadgeItems(region, pick)
        if Blocked() then return nil end
        local slots = region._cmpSpellKey ~= nil and Spells.Slots(region._cmpSpellBar, region._cmpSpellKey)
            or Take.Snap({ region })
        if pick and slots[1] then
            local keep = {}
            for i, it in ipairs(slots[1].items) do
                if pick(it, i) then keep[#keep + 1] = it end
            end
            slots[1].items = keep
        end
        slots = MarkAsks(slots)
        if not slots[1] or Takeable(slots) == 0 then return nil end
        local items = {}
        for _, it in ipairs(slots[1].items) do
            if not it.reason then items[#items + 1] = it end
        end
        return items, slots[1]
    end
    -- shown: the items a question listed; nothing is written once one differs.
    local function BadgeImport(region, title, pick, shown)
        local items, slot = BadgeItems(region, pick)
        -- the region is a pool frame: it must still show the clicked row
        local ok = items ~= nil and (not title or slot.title == title) and (not shown or #shown == #items)
        for i, it in ipairs(ok and shown or {}) do ok = ok and Take.AsShown(it, items[i]) end
        if not ok then
            if shown and S.active then Take.SayChanged() end
            return
        end
        local before = TakeableKeys(Take.PageSnap())
        local n, rebuild, wrote = Apply(items, region, EllesmereUI.Lf("Import from '%1$s'", ShortName(S.bName)))
        if wrote then After(before, n, items, rebuild, n == 0 and #items == 1 and items[1].asks) end
    end
    -- direct (the card's buttons, which show every value already): no
    -- confirmation, unless the import removes an override or cannot be undone.
    function Take.Badge(region, pick, direct)
        local items, slot = BadgeItems(region, pick)
        if not items then return end
        if #items == 1 and items[1].asks then return BadgeImport(region, nil, pick) end
        if direct then
            local warn = false
            for _, it in ipairs(items) do
                if it.noUndo or (it.ovr and it.raw == nil) then warn = true end
            end
            if not warn then return BadgeImport(region, slot.title, pick) end
        end
        -- The dialog's lines in small: "<setting>:  A -> B" for each, the
        -- override ones under a gold head, removals under a red one.
        local strip = function(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
        local function C255(c) return math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5) end
        local function Hex(c) return EllesmereUI.HexColor(c[1], c[2], c[3]) end
        -- a color value's hex is written in its own color (the popup's text
        -- cannot hold a framed swatch); one too dark to read on the popup keeps
        -- the line's color
        local function Own(r, g, b, fallback)
            if not r or (0.299 * r + 0.587 * g + 0.114 * b) < 0.25 then return fallback end
            return Hex({ r, g, b })
        end
        local function Line(name, a, b, ac, bc, it)
            local ca = Own(it.aR, it.aG, it.aB, it.aHex)
            return strip(name) .. ":  " .. (ca and (ca .. strip(a) .. "|r") or strip(a)) .. "  |T" .. EllesmereUI.MEDIA_PATH
                .. "icons\\eui-arrow-long-right.png:11:11:0:-4:20:20:0:20:0:20:"
                .. string.format("%d:%d:%d", C255(ac)) .. "|t  " .. Own(it.bR, it.bG, it.bB, Hex(bc)) .. strip(b) .. "|r"
        end
        local G, gold, red, cmp = S.ovName or "?", Take.GOLD, Take.RED, { CMP_R, CMP_G, CMP_B }
        local base, ov, rm, noUndo = {}, {}, {}, false
        for _, it in ipairs(items) do
            if it.noUndo then noUndo = true end
            if not it.ovr then
                base[#base + 1] = Line(it.part, it.a, it.b, { 0.55, 0.55, 0.55 }, cmp, it)
            elseif it.raw == nil then
                -- as the dialog: the base value that applies then
                local known = it.baseA ~= nil
                rm[#rm + 1] = Line(it.basePart, it.a, known and it.baseA or EllesmereUI.L("Base value"),
                    { 0.55, 0.55, 0.55 }, { 1, 1, 1 }, { aR = it.aR, aG = it.aG, aB = it.aB, aHex = Hex(gold),
                        bR = known and it.baseR or nil, bG = it.baseG, bB = it.baseB })
                    .. (known and (" " .. EllesmereUI.COLOR_CODES.DIM .. EllesmereUI.L("(base)") .. "|r") or "")
            else
                ov[#ov + 1] = Line(it.basePart, it.a, it.b, gold, cmp, it)
            end
        end
        -- one block's lines, at most 8
        local function Join(t)
            local n = #t
            if n <= 8 then return table.concat(t, "\n") end
            return table.concat(t, "\n", 1, 8) .. "\n" .. EllesmereUI.Lf("and %1$d more", n - 8)
        end
        local parts = {}
        local rmOnly = #rm > 0 and #base == 0 and #ov == 0
        if #base > 0 then
            -- next to an override block the plain lines get a head of their own
            local head = (#ov > 0 or #rm > 0) and (Hex({ 0.7, 0.7, 0.72 }) .. EllesmereUI.L("Base value") .. "|r\n") or ""
            parts[#parts + 1] = head .. Join(base)
        end
        if #ov > 0 then
            parts[#parts + 1] = Hex(gold) .. EllesmereUI.Lf("Override '%1$s'", G) .. "|r\n" .. Join(ov)
            if #base == 0 and #rm == 0 then parts[#parts + 1] = EllesmereUI.L("Only the override changes, not the base value.") end
        end
        if rmOnly then
            parts[#parts + 1] = Join(rm) .. "\n" .. (#rm == 1
                and EllesmereUI.Lf("'%1$s' has no override for this setting. The base value applies again.", S.bName or "?")
                or EllesmereUI.Lf("'%1$s' has no override for these settings. The base values apply again.", S.bName or "?"))
        elseif #rm > 0 then
            parts[#parts + 1] = Hex(red) .. EllesmereUI.Lf("Remove from override '%1$s'", G) .. "|r\n" .. Join(rm)
        end
        if noUndo then parts[#parts + 1] = Take.TipLine(Take.TIP_WARN, EllesmereUI.L("This cannot be undone.")) end
        local msg = table.concat(parts, "\n\n")
        -- a restart takes the question down (Take.Close)
        Take.asked = EllesmereUI:ShowConfirmPopup({
            title = rmOnly and EllesmereUI.Lf("Remove from override '%1$s'", ShortName(G)) or EllesmereUI.Lf("Import from '%1$s'", ShortName(S.bName)),
            message = msg,
            confirmText = rmOnly and EllesmereUI.L("Remove") or EllesmereUI.L("Import"),
            cancelText = EllesmereUI.L("Cancel"),
            onCancel = function() Take.asked = nil end,
            onConfirm = function()
                Take.asked = nil
                BadgeImport(region, slot.title, pick, items)
            end,
        })
    end

    -- The card's footer: the click's effect first, then each difference it
    -- leaves and why.
    -- noClick: the docked card, whose buttons say what a click imports
    -- locked: the card's locked lines (CardActs); with any, a lock line
    -- counts its settings instead of naming them (the lines show the names)
    function Take.Footer(region, noClick, locked)
        if not S.active then return nil end
        local why = Blocked()
        if why then return { { why, GREY_RGB[1], GREY_RGB[2], GREY_RGB[3], lock = true } } end
        -- a spell's circle in the CDM preview: its slot, as its click reads it
        local spell = region._cmpSpellKey
        local s = MarkAsks(spell ~= nil and Spells.Slots(region._cmpSpellBar, spell) or Take.Snap({ region }))[1]
        -- a spell that changed place or is in one profile only: grey, the dialog row
        -- (the bar's spell list) that imports it
        local function Moved()
            local res = spell ~= nil and Spells.Bar(region._cmpSpellBar)
            local r = res and res[spell]
            if r and r.away then return { r.away, GREY_RGB[1], GREY_RGB[2], GREY_RGB[3] } end
            local ls = r and (r.moved or r.onlyA or r.onlyB) and Spells.ListSlot(region._cmpSpellBar)
            if not ls then return nil end
            -- the default buff bar's list leaves a buff in place: no promise
            local line = r.moved and EllesmereUI.Lf("'%1$s' in the Import dialog sets this position", ls.title)
                or region._cmpSpellBar == "buffs" and EllesmereUI.Lf("See '%1$s' in the Import dialog", ls.title)
                or r.onlyB and EllesmereUI.Lf("'%1$s' in the Import dialog adds it to this bar", ls.title)
                or EllesmereUI.Lf("'%1$s' in the Import dialog removes it from this bar", ls.title)
            return { line, GREY_RGB[1], GREY_RGB[2], GREY_RGB[3] }
        end
        if not s and spell ~= nil then
            local res = Spells.Bar(region._cmpSpellBar)
            local r = res and res[spell]
            return r and (r.movedOnly or r.onlyA or r.onlyB) and { Moved() } or nil
        end
        if not s then return nil end
        local out, seen, any = {}, {}, false
        -- Locks with one reason and one name prefix ("Spell Name Settings:")
        -- share a line: the prefix once, then the names (three and "and N
        -- more" past four). An element only in A: its card line says so, and
        -- so does the docked card's locked line of a setting only in A.
        local groups, gList = {}, {}
        local said = locked and EllesmereUI.Lf("Only in '%1$s'", S.aName or "?")
        for _, it in ipairs(s.items) do
            if it.waits then
                -- no lock: the value's own button works
                local line = Take.WaitText(it.waits, "card")
                if not seen[line] then
                    seen[line] = true
                    out[#out + 1] = { line, GREY_RGB[1], GREY_RGB[2], GREY_RGB[3] }
                end
            elseif it.reason and not it.onlyA and it.reason ~= said then
                local named = #s.items > 1 or it.part ~= s.title
                local pre, rest = it.part:match("^(.-): (.+)$")
                local gk = (named and "1" or "0") .. "\0" .. it.reason .. "\0" .. (pre or "")
                local g = groups[gk]
                if not g then
                    g = { reason = it.reason, pre = pre, named = named, names = {} }
                    groups[gk] = g
                    gList[#gList + 1] = g
                end
                g.names[#g.names + 1] = pre and rest or it.part
            elseif not it.reason then
                any = true
            end
        end
        for _, g in ipairs(gList) do
            local line = g.reason
            if g.named and locked and next(locked) ~= nil then
                local n = 0
                for _, g2 in ipairs(gList) do
                    if g2.named and g2.reason == g.reason then n = n + #g2.names end
                end
                line = n == 1 and EllesmereUI.Lf("1 setting: %1$s", g.reason) or EllesmereUI.Lf("%1$d settings: %2$s", n, g.reason)
            elseif g.named then
                local nm = g.names
                local list = #nm > 4 and EllesmereUI.Lf("%1$s and %2$d more", table.concat(nm, ", ", 1, 3), #nm - 3)
                    or table.concat(nm, ", ")
                if g.pre then list = EllesmereUI.Lf("%1$s: %2$s", g.pre, list) end
                line = EllesmereUI.Lf("%1$s: %2$s", list, g.reason)
            end
            if not seen[line] then
                seen[line] = true
                out[#out + 1] = { line, GREY_RGB[1], GREY_RGB[2], GREY_RGB[3], lock = true }
            end
        end
        -- B's column from its applied conditional: an import sets the base
        for _, it in ipairs(s.items) do
            if it.bCond then
                local line = EllesmereUI.Lf("'%1$s' shows this from conditional '%2$s'", S.bName or "?", it.bCond)
                if not seen[line] then
                    seen[line] = true
                    out[#out + 1] = { line, GREY_RGB[1], GREY_RGB[2], GREY_RGB[3] }
                end
            end
        end
        -- an override line A's group holds nothing for yet: the import adds it
        for _, it in ipairs(s.items) do
            if it.ovr and it.aNone and not it.reason then
                local line, g = EllesmereUI.Lf("Creates a new override in '%1$s'", S.ovName or "?"), Take.GOLD
                if not seen[line] then
                    seen[line] = true
                    out[#out + 1] = { line, g[1], g[2], g[3] }
                end
            end
        end
        if any and not noClick then
            table.insert(out, 1, { EllesmereUI.Lf("Click to import '%1$s''s value", S.bName or "?"), CMP_R, CMP_G, CMP_B })
        end
        out[#out + 1] = Moved()
        return out
    end

    -- A docked card's imports (ShowCard's acts): a button per line that can
    -- be imported on its own, "Import all" when more than one goes together.
    -- acts.locked[i]: the reason of a line that cannot be imported
    function Take.CardActs(region, diffs, hit)
        if Blocked() then return nil end
        local spell = region._cmpSpellKey
        local slot = (spell ~= nil and Spells.Slots(region._cmpSpellBar, spell) or Take.Snap({ region }))[1]
        if not slot then return nil end
        local acts, n = { take = {}, dock = region, hit = hit }, 0
        -- a line with a reason (not one only A has): grey, a lock at its end
        acts.locked = {}
        for i, d in ipairs(diffs) do
            local it = slot.items[i]
            if it and it.part == d.part and not it.reason then
                n = n + 1
                acts.take[i] = function()
                    Take.Badge(region, function(_, k) return k == i end, true)
                end
            elseif it and it.part == d.part and it.reason and not it.onlyA then
                acts.locked[i] = it.reason
            end
        end
        if n == 0 then return acts end
        -- removing one of A's overrides stays out of Import all (the dialog
        -- never ticks it either); its line keeps its own button
        local function Keep(it) return not (it.ovr and (it.rm or (not it.reason and it.raw == nil))) end
        local together = 0
        for k, it in ipairs(MarkAsks({ slot })[1].items) do
            if not it.reason and Keep(it) then together = together + 1 end
        end
        if together > 1 then
            acts.all, acts.allN = function() Take.Badge(region, Keep, true) end, together
        end
        return acts
    end

    -- The elements only B has on rgn's list (EllesmereUI.CompareItems with
    -- menu), for rows of their own in its checklist menu: { text, import,
    -- why } each; import takes the element as its card line does, why is
    -- the reason it cannot. nil outside Compare or without such a list.
    function EllesmereUI.CompareListExtras(rgn)
        local src = type(rgn) == "table" and rawget(rgn, "_cmpItems")
        if not (type(src) == "table" and src.menu and S.active) then return nil end
        local slot = Take.Snap({ rgn })[1]
        if not slot then return nil end
        local out, blocked = {}, Blocked()
        for _, it in ipairs(slot.items) do
            if it.key ~= nil and it.onlyB then
                local key, why = it.key, blocked or it.reason
                out[#out + 1] = { text = it.part, why = why, import = not why and function()
                    Take.Badge(rgn, function(x) return x.key == key end, true)
                end or nil }
            end
        end
        return out
    end

    -- After a walk: a marked slot none of whose settings can be imported
    -- gets a dashed edge.
    function Take.MarkDashes(regions)
        -- open: true, or "ov" when every line that can be imported is an override line
        local open = {}
        -- kept by row title (and its occurrence) for Hold to Peek's build,
        -- which cannot read what A can import (Take.PeekDashes)
        local kinds, seen = {}, {}
        Take.peekKinds = kinds
        for _, s in ipairs(Take.Snap(regions)) do
            for _, it in ipairs(s.items) do
                if not it.reason then
                    if it.ovr and open[s.frame] ~= true then open[s.frame] = "ov" else open[s.frame] = true end
                end
            end
        end
        for _, r in ipairs(regions) do
            local m = r._euiCmpMark
            if m and m._setDashed then
                m._setDashed(not open[r], open[r] == "ov")
                local t = tostring(m._title)
                seen[t] = (seen[t] or 0) + 1
                kinds[t .. "\31" .. seen[t]] = { not open[r], open[r] == "ov" }
            end
        end
    end
    -- Hold to Peek: B's build of the page takes each row's look from A's
    -- walk before it (a row only B has keeps the compare color)
    function Take.PeekDashes(regions)
        local kinds, seen = Take.peekKinds or {}, {}
        for _, r in ipairs(regions) do
            local m = r._euiCmpMark
            if m and m._setDashed then
                local t = tostring(m._title)
                seen[t] = (seen[t] or 0) + 1
                local k = kinds[t .. "\31" .. seen[t]]
                m._setDashed(k and k[1] or false, k and k[2] or nil)
            end
        end
    end

    ---------------------------------------------------------------------------
    --  The page dialog: every difference of the page by section, one line each.
    --  A setting that cannot be imported here is locked and grey, one that only
    --  goes alone puts the other ticks aside; the reason is a line under it
    --  (Take.WhyLine). Confirm reads the page again and imports the ticked
    --  settings that still differ, as one undo step.
    ---------------------------------------------------------------------------
    local dlg
    -- DLG_W, LIST_W, the columns and the value widths follow each open (Take.DlgCols)
    local DLG_W, ROW_H, HEAD_H, PAD = 690, 28, 24, 16
    local LIST_W = DLG_W - 2 * PAD
    local COL_A, COL_ARROW, COL_B = 440, 448, 468   -- x of A's value end, the arrow's left, B's value
    local SW = 10   -- swatch size
    -- The fonts of the options rows: names and values as a row's label (14),
    -- lines under them 13, heads and tags 12. TOP: the list's start, SUB_H and
    -- NOTE_H: a line with a spec, one without.
    Take.FONT = { row = 14, sub = 13, head = 12, foot = 13, title = 16, pill = 15 }
    Take.TOP, Take.SUB_H, Take.NOTE_H, Take.BOX, Take.BOX_S = 92, 24, 20, 18, 16
    -- sz high on its line, from x on, on whole pixels (centring by LEFT lands
    -- between two of them where the sizes differ by an odd number)
    function Take.Seat(obj, ln, x, sz)
        obj:ClearAllPoints()
        PP.Point(obj, "TOPLEFT", ln, "TOPLEFT", x, -((ln._h or ROW_H) - sz) / 2)
    end
    Take.VAL_A, Take.VAL_B = 144, 144   -- widest value cell of A and of B (swatch included)
    Take.IND = 8   -- a line's indent under its shared prefix
    Take.GUTTER = 14   -- kept clear right of the values: the scrollbar (4 wide, 2 in) and air
    local WARN = { 0.88, 0.63, 0.25 }
    Take.LOCK = { 0.65, 0.69, 0.71 }   -- a locked line, as on the card
    Take.HAVE = { 0.54, 0.56, 0.58 }   -- a bar A has already (g.gone)
    Take.DLG_TEXT_W = LIST_W - 2 * 125 - 10 - 16   -- the footer's text, left of Cancel and Import
    Take.GOLD = EllesmereUI._SPECOV_GOLD or { 0.78, 0.65, 0.35 }
    Take.RED = { 0.90, 0.33, 0.29 }   -- what an import removes
    local esc = Take.Esc
    local plain = function(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

    -- Ticked rows are found again by title, setting and occurrence.
    local function Key(s, it, seen)
        local k = s.title .. "\31" .. it.part
        seen[k] = (seen[k] or 0) + 1
        return k .. "\31" .. seen[k]
    end

    -- A profile name as on the strip (ProfilePill): a 2px stroke left of
    -- it, A's in the accent, B's (and B's text) in the compare color;
    -- SetPill names it, cut to maxW (full name on hover).
    function Take.Pill(parent, isB, h, size)
        local p = ProfilePill(parent, isB)
        PP.Height(p, h)
        local path, _, flags = p._text:GetFont()
        if path then p._text:SetFont(path, size, flags or "") end
        return p
    end
    function Take.SetPill(p, name, maxW)
        p._name = name or "?"
        p._text:SetWidth(0)
        p._text:SetText(esc(p._name))
        local w = math.min(p._text:GetStringWidth() or 0, maxW)
        p._text:SetWidth(w)
        PP.Width(p, w + 8)
        local r, g, b = AccentRGB()
        p._stroke:SetColorTexture(p._isB and CMP_R or r, p._isB and CMP_G or g, p._isB and CMP_B or b, 1)
        if p._isB then p._text:SetTextColor(CMP_R, CMP_G, CMP_B, 1) else p._text:SetTextColor(1, 1, 1, 1) end
    end

    local function UpdateCount()
        local n = 0
        -- a bar's other specs are part of it: the footer names them
        for k in pairs(dlg._ticked) do if not (dlg._items[k] and dlg._items[k].withBar) then n = n + 1 end end
        dlg._import._lbl:SetText(EllesmereUI.Lf("Import %1$d", n))
        dlg._import:SetAlpha(n > 0 and 1 or 0.3)
        dlg._import:EnableMouse(n > 0)
        -- the head box: ticked when every line is (removals too), empty when
        -- none is, else a dash (some ticked)
        local all, none, any = true, true, false
        for _, ln in ipairs(dlg._lines) do
            if ln:IsShown() and ln._key and ln._bar then ln._paint(ln:IsMouseOver()) end
            if ln:IsShown() and (ln._lock or ln._dim) then
                -- the current spec's box follows its bar; its lines are bright with it
                local on = dlg._ticked[ln._lock or ln._dim] and true or false
                if ln._lock then ln._apply(on, false) end
                ln._subT:SetAlpha(on and 1 or 0.6)
                ln._subN:SetAlpha(on and 1 or 0.6)
            end
            if ln:IsShown() and ln._anchor then Take.PaintAnchor(ln) end
            if ln:IsShown() and ln._grp then Take.PaintGroup(ln, ln:IsMouseOver()) end
            if ln:IsShown() and ln._key and not (ln._withBar or ln._alone) then
                any = true
                if dlg._ticked[ln._key] then none = false else all = false end
            end
        end
        dlg._allApply(any and all, false)
        dlg._allDash:SetShown(any and not all and not none)
        dlg._allBtn:SetShown(any)
        -- the usual footer names how many ticked lines go into the override
        -- and how many overrides go
        if dlg._aloneOn then
            dlg._msg:SetText(Take.AloneText(n))
        elseif not dlg._msgStd then
            dlg._msg:SetText(dlg._msgBase or "")
        else
            local nOv, nRm = 0, 0
            for k in pairs(dlg._ticked) do
                if dlg._ovKeys[k] then nOv = nOv + 1 elseif dlg._rmKeys[k] then nRm = nRm + 1 end
            end
            local bars, moves, specs, seen = 0, 0, 0, {}
            for k in pairs(dlg._ticked) do
                local it = dlg._items[k]
                if it and (it.cdmBar or it.withBar) then
                    if it.cdmBar then bars = bars + 1 end
                    moves = moves + it.moves
                    if it.moves > 0 and not seen[it.specName] then seen[it.specName] = true; specs = specs + 1 end
                end
            end
            dlg._msg:SetText(Take.FootText(nOv, nRm, bars, moves, specs))
        end
    end
    -- The footer while a setting that only imports alone is ticked.
    function Take.AloneText(n)
        local asks = false
        for k in pairs(dlg._ticked) do asks = asks or (dlg._items[k] and dlg._items[k].waits == "asks") end
        if asks then return EllesmereUI.L("Imports only this setting. It opens a popup.") end
        return n == 1 and EllesmereUI.L("Imports only this setting. It cannot be undone.")
            or EllesmereUI.L("Imports only these settings. They cannot be undone.")
    end
    -- A click on ln where a setting that only imports alone is ticked or
    -- meant: ticking it puts the other ticks aside, unticking it or ticking
    -- a usual one brings them back. True when that was all the click does.
    function Take.TickAlone(ln)
        local g = ln._alone
        if not (g or dlg._aloneOn) then return false end
        if g and dlg._aloneOn ~= g then
            if not dlg._aloneOn then dlg._aside = dlg._ticked end
            dlg._ticked, dlg._aloneOn = {}, g
            for _, o in ipairs(dlg._lines) do
                if o:IsShown() and o._key and o._alone == g then dlg._ticked[o._key] = true end
            end
        else
            dlg._ticked, dlg._aloneOn, dlg._aside = dlg._aside or {}, nil, nil
        end
        for _, o in ipairs(dlg._lines) do
            if o:IsShown() and o._key then o._paint(o == ln) end
        end
        if not g and not dlg._ticked[ln._key] then return false end
        UpdateCount()
        return true
    end
    -- How many of a new bar's other specs are not ticked.
    function Take.SpecsOff(bar)
        local n = 0
        for _, o in ipairs(dlg._lines) do
            if o:IsShown() and o._key and o._withBar == bar and not dlg._ticked[o._key] then n = n + 1 end
        end
        return n
    end
    -- The short dash of a box that is ticked in part.
    function Take.BoxDash(box)
        local dash = box:CreateTexture(nil, "OVERLAY")
        local eg = EllesmereUI.ELLESMERE_GREEN or { r = 1, g = 1, b = 1 }
        dash:SetColorTexture(eg.r, eg.g, eg.b, 1)
        PP.Height(dash, 2)
        PP.Point(dash, "TOPLEFT", box, "TOPLEFT", 5, -8)
        PP.Point(dash, "TOPRIGHT", box, "TOPRIGHT", -5, -8)
        dash:Hide()
        return dash
    end
    -- bars, moves, specs: what the ticked new CDM bars do (Spells.CdmBarSlots)
    function Take.BarText(bars, moves, specs)
        local b = bars == 1 and EllesmereUI.L("1 bar") or EllesmereUI.Lf("%1$d bars", bars)
        if moves == 0 then return EllesmereUI.Lf("Adds %1$s.", b) end
        local m = moves == 1 and EllesmereUI.L("1 spell") or EllesmereUI.Lf("%1$d spells", moves)
        if specs > 1 then return EllesmereUI.Lf("Adds %1$s and moves %2$s in %3$d specs.", b, m, specs) end
        return EllesmereUI.Lf("Adds %1$s and moves %2$s.", b, m)
    end
    function Take.FootText(nOv, nRm, bars, moves, specs)
        local function Hex(c) return EllesmereUI.HexColor(c[1], c[2], c[3]) end
        local G = S.ovName or "?"
        local m = EllesmereUI.L("The ticked settings are imported as one undo step.")
        if bars and bars > 0 then m = m .. "\n" .. Take.BarText(bars, moves, specs) end
        if nOv > 0 then
            local nm = Hex(Take.GOLD) .. G .. "|r"
            m = m .. "\n" .. (nOv == 1 and EllesmereUI.Lf("1 of them is written to override '%1$s'.", nm)
                or EllesmereUI.Lf("%1$d of them are written to override '%2$s'.", nOv, nm))
        end
        if nRm > 0 then
            m = m .. "\n" .. Hex(Take.RED) .. (nRm == 1 and EllesmereUI.Lf("1 override value is removed from '%1$s'.", G)
                or EllesmereUI.Lf("%1$d override values are removed from '%2$s'.", nRm, G)) .. "|r"
        end
        return m
    end

    -- A value cell: its text and, for a color, a swatch before it; returns
    -- the cell's width.
    local function ValueCell(ln, key, x, right, text, r, g, b, tr, tg, tb, tail)
        local fs, sw = ln[key], ln[key .. "Sw"]
        fs:ClearAllPoints()
        sw:ClearAllPoints()
        fs:SetText(esc(text) .. (tail or ""))
        fs:SetTextColor(tr, tg, tb, 1)
        local swW = r and (SW + 4) or 0
        local w = math.max(0, math.min(fs:GetStringWidth() or 0, (right and Take.VAL_A or Take.VAL_B) - swW))
        -- a few px of slack: a measured width can come out short of the drawn text
        fs:SetWidth(w + 4)
        if right then
            fs:SetPoint("RIGHT", ln, "LEFT", x, 0)
            if r then Take.Seat(sw, ln, x - w - 4 - SW, SW) end
        else
            if r then Take.Seat(sw, ln, x, SW) end
            fs:SetPoint("LEFT", ln, "LEFT", x + swW, 0)
        end
        if r then sw._fill:SetColorTexture(r, g, b, 1) end
        sw:SetShown(r ~= nil)
        return w + swW
    end

    local function Line(i)
        local ln = dlg._lines[i]
        if ln then return ln end
        ln = CreateFrame("Button", nil, dlg._list)
        PP.Size(ln, LIST_W, ROW_H)
        local box, _, brd, apply = EllesmereUI.BuildCheckboxControl(ln, ln:GetFrameLevel() + 1)
        PP.Point(box, "LEFT", ln, "LEFT", 4, 0)
        -- an empty box keeps a light outline (it reads as tickable on the
        -- tinted blocks too), the accent green while hovered
        ln._box, ln._boxBrd = box, brd
        ln._apply = function(on, hov)
            apply(on, hov)
            if not on and brd and brd.SetColor then
                if hov then
                    local eg = EllesmereUI.ELLESMERE_GREEN or { r = 1, g = 1, b = 1 }
                    brd:SetColor(eg.r, eg.g, eg.b, 0.9)
                else
                    brd:SetColor(1, 1, 1, 0.35)
                end
            end
        end
        -- as ticked; a new bar without all of its specs: a dash
        ln._dash = Take.BoxDash(box)
        ln._paint = function(hov)
            local on = dlg._ticked[ln._key] and true or false
            local part = on and ln._bar ~= nil and Take.SpecsOff(ln._bar) > 0
            ln._apply(on and not part, hov)
            ln._dash:SetShown(part)
        end
        local name = EllesmereUI.MakeFont(ln, Take.FONT.row, nil, 1, 1, 1, 0.9)
        name:SetJustifyH("LEFT")
        name:SetWordWrap(false)
        name:SetPoint("LEFT", ln, "LEFT", 30, 0)
        ln._name = name
        -- a button's spell before its name (Bar Glows)
        local pic = ln:CreateTexture(nil, "ARTWORK")
        PP.Size(pic, 16, 16)
        Take.Seat(pic, ln, 30, 16)
        pic:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        ln._ico = pic
        for _, k in ipairs({ "_a", "_b" }) do
            local fs = EllesmereUI.MakeFont(ln, Take.FONT.row, nil, 1, 1, 1, 1)
            fs:SetWordWrap(false)
            fs:SetJustifyH(k == "_a" and "RIGHT" or "LEFT")
            ln[k] = fs
            local s = Take.Swatch(ln, SW)
            local sw = s.brd
            sw._fill = s.fill
            ln[k .. "Sw"] = sw
        end
        local arrow = ln:CreateTexture(nil, "ARTWORK")
        PP.Size(arrow, 12, 12)
        arrow:SetTexture(EllesmereUI.MEDIA_PATH .. "icons\\eui-arrow-long-right.png")
        ln._arrow = arrow
        -- the lock of a line that cannot be imported, in the box's place
        local lk = ln:CreateTexture(nil, "ARTWORK")
        lk:SetTexture(EllesmereUI.MEDIA_PATH .. "icons\\eui-lock-locked.png")
        lk:SetVertexColor(Take.LOCK[1], Take.LOCK[2], Take.LOCK[3], 1)
        PP.Size(lk, 9, 12)
        ln._lockI = lk
        local sep = ln:CreateTexture(nil, "ARTWORK")
        sep:SetColorTexture(1, 1, 1, 0.06)
        PP.Point(sep, "BOTTOMLEFT", ln, "BOTTOMLEFT", 0, 0)
        PP.Size(sep, LIST_W, 1)
        ln._sep = sep
        local head = EllesmereUI.MakeFont(ln, Take.FONT.head, nil, CMP_R, CMP_G, CMP_B, 1)
        head:SetPoint("BOTTOMLEFT", ln, "BOTTOMLEFT", 4, 3)
        ln._head = head
        local headR = EllesmereUI.MakeFont(ln, Take.FONT.head, nil, 0.6, 0.63, 0.65, 1)
        headR:SetPoint("BOTTOMRIGHT", ln, "BOTTOMRIGHT", -6, 4)
        headR:SetWordWrap(false)
        ln._headR = headR
        -- a line under a new bar: the spec, then its text (Take.SubLines)
        for _, k in ipairs({ "_subN", "_subT" }) do
            local fs = EllesmereUI.MakeFont(ln, Take.FONT.sub, nil, 1, 1, 1, 1)
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(false)
            fs:Hide()
            ln[k] = fs
        end
        -- (i) after a head: its note on hover (the removal block's)
        local info = CreateFrame("Frame", nil, ln)
        PP.Size(info, 12, 12)
        info:SetPoint("LEFT", head, "RIGHT", 6, 0)
        local ico = info:CreateTexture(nil, "ARTWORK")
        ico:SetAllPoints()
        ico:SetTexture(EllesmereUI.MEDIA_PATH .. "icons\\eui-info.png")
        ico:SetVertexColor(0.55, 0.57, 0.58)
        HoverTip(info, function() return ln._infoTip or "", ln._infoFoot end)
        info:Hide()
        ln._info = info
        local function Click(self)
            if self._clickAs then return Click(self._clickAs) end
            if self._grp then return Take.TickGroup(self) end
            if not self._key or Take.TickAlone(self) then return end
            local on = not dlg._ticked[self._key]
            -- a bar and its lines for other specs: ticking one ticks the bar;
            -- the bar's box goes from this spec (a dash) to every spec to none
            local fill = not on and self._bar and Take.SpecsOff(self._bar) > 0
            on = on or fill
            dlg._ticked[self._key] = on or nil
            local up = on and not fill
            local want = up and "_bar" or "_withBar"
            local pair = self[up and "_withBar" or "_bar"]
            if pair then
                for _, o in ipairs(dlg._lines) do
                    if o:IsShown() and o._key and o[want] == pair then
                        dlg._ticked[o._key] = on or nil
                        o._paint(false)
                    end
                end
            end
            self._paint(true)
            UpdateCount()
        end
        ln:SetScript("OnClick", Click)
        ln:SetScript("OnEnter", function(self)
            local k = self._clickAs or self
            if k._key then k._paint(true) elseif k._grp then Take.PaintGroup(k, true) end
            if self._tip and not self._tipIdle and EllesmereUI.ShowWidgetTooltip then EllesmereUI.ShowWidgetTooltip(self, self._tip, { justify = "LEFT", footer = self._tipFoot }) end
        end)
        ln:SetScript("OnLeave", function(self)
            local k = self._clickAs or self
            if k._key then k._paint(false) elseif k._grp then Take.PaintGroup(k, false) end
            EllesmereUI.HideWidgetTooltip()
        end)
        dlg._lines[i] = ln
        return ln
    end

    -- A line as a head (text) or a setting (it); nothing else shows. kind:
    -- nil (base settings), "ov" (into A's override), "rm" (removes one of
    -- A's overrides); a head: "ov"/"rm" for a block's own head (right: its
    -- note, tip: a longer one behind (i)), "sub" for a section inside a block,
    -- "pre" for a prefix its lines share (short: a line's name without it).
    local function Dress(ln, y, h, text, it, key, kind, right, tip, foot, short)
        ln:ClearAllPoints()
        PP.Point(ln, "TOPLEFT", dlg._list, "TOPLEFT", 0, -y)
        PP.Height(ln, h)
        ln._h = h
        ln:SetAlpha(1)
        ln._key, ln._why, ln._tip, ln._tipIdle, ln._clickAs = nil, nil, nil, nil, nil
        ln._alone = it and it.alone
        ln._bar, ln._withBar = it and it.tbbKey, it and it.withBar
        ln._lock, ln._dim, ln._anchor, ln._grp, ln._y = nil, nil, nil, nil, y
        ln._subN:Hide(); ln._subT:Hide()
        if ln._link then ln._link:Hide() end
        for _, f in ipairs({ ln._name, ln._a, ln._b, ln._arrow }) do f:SetAlpha(1) end   -- a group's line dims them
        local gx = it and (it.grp or it.gone) and 32 or 0   -- a bar under its group's line
        if ln._bgT then ln._bgT:Hide() end
        if gx > 0 then Take.SeatBox(ln, 38, 1) else Take.SeatBox(ln) end
        local isHead, gold = it == nil, Take.GOLD
        ln._head:SetShown(isHead)
        ln._headR:SetShown(isHead and right ~= nil)
        ln._info:Hide()
        ln._rm = kind == "rm"
        ln._glowOff = it and it.glowOff
        ln._ico:SetShown(it ~= nil and it.icon ~= nil)
        if it and it.icon then ln._ico:SetTexture(it.icon); Take.Seat(ln._ico, ln, 30 + gx, 16) end
        local have = it ~= nil and it.gone == true
        ln._ico:SetDesaturated(have)
        ln._ico:SetAlpha(have and 0.5 or 1)
        ln._sep:SetShown(not isHead)
        for _, f in ipairs({ ln._name, ln._a, ln._b, ln._arrow }) do f:SetShown(not isHead) end
        ln._box:Hide()
        ln._dash:Hide()
        ln._lockI:Hide()
        ln._aSw:Hide(); ln._bSw:Hide()
        if isHead then
            local c = kind == "ov" and gold or kind == "rm" and Take.RED or { 0.54, 0.54, 0.57 }
            ln._head:SetTextColor(c[1], c[2], c[3], 1)
            ln._head:SetText(kind == "pre" and esc(text) or string.upper(esc(text)))
            ln._head:ClearAllPoints()
            ln._head:SetPoint("BOTTOMLEFT", ln, "BOTTOMLEFT", kind == "pre" and 30 or 4, 3)
            -- a note of several lines (a spell list's moves) keeps its first
            -- on the head, the others behind the (i)
            local first, rest
            if right then first, rest = right:match("^([^\n]*)\n(.*)$") end
            if first then
                tip = tip and (tip .. "\n\n" .. rest) or rest
                right = first
            end
            ln._headR:SetText(esc(right))
            -- the note never runs into the head (cut, whole on the (i) or the row's tip)
            ln._headR:SetWidth(0)
            local hw = (ln._head:GetStringWidth() or 0) + (tip and 18 or 0) + 24
            ln._headR:SetWidth(math.max(40, math.min(ln._headR:GetStringWidth() or 0, LIST_W - 16 - hw)))
            ln._infoTip, ln._infoFoot = tip, foot
            ln._headR:SetShown(right ~= nil)
            ln._info:SetShown(tip ~= nil)
            ln:EnableMouse(false)
            ln:Show()
            return
        end
        local grey = it.reason and not it.waits and (it.gone and Take.HAVE or Take.LOCK) or nil
        local tr, tg, tb = 1, 1, 1
        if grey then tr, tg, tb = grey[1], grey[2], grey[3] end
        local aW = ValueCell(ln, "_a", COL_A, true, it.a, it.aR, it.aG, it.aB, tr, tg, tb)
        if kind == "rm" and it.baseA ~= nil then
            -- the value A keeps once its override goes: its base value
            ValueCell(ln, "_b", COL_B, false, it.baseA, it.baseR, it.baseG, it.baseB, tr, tg, tb,
                " " .. EllesmereUI.COLOR_CODES.DIM .. esc(EllesmereUI.L("(base)")) .. "|r")
        elseif kind == "rm" then
            ValueCell(ln, "_b", COL_B, false, EllesmereUI.L("Base value"), nil, nil, nil, tr, tg, tb)
        else
            local w = grey or it.bWarn and WARN
            ValueCell(ln, "_b", COL_B, false, it.b, it.bR, it.bG, it.bB, w and w[1] or CMP_R, w and w[2] or CMP_G, w and w[3] or CMP_B, it.bTail)
        end
        -- in a block the block names the override; the tooltip keeps it
        ln._name:SetText(esc(short or kind and it.basePart or it.part))
        ln._name:SetTextColor(tr, tg, tb, grey and 1 or 0.9)
        local nx = 30 + gx + (short and Take.IND or 0) + (it.icon and 22 or 0)
        ln._name:ClearAllPoints()
        ln._name:SetPoint("LEFT", ln, "LEFT", nx, 0)
        ln._arrow:SetVertexColor(1, 1, 1, 0.55)
        -- placed on each dress: the columns move with every open's widths
        ln._arrow:ClearAllPoints()
        ln._arrow:SetPoint("LEFT", ln, "LEFT", COL_ARROW, 0)
        -- the full name in the tooltip (a long one is cut on the line)
        local whole = it.tipOwn
        if not whole then
            whole = plain(it.part)
            local tip = it.waits and Take.WaitText(it.waits, "tip") or it.tip
            if tip or it.tipWarn then
                whole = Take.TipLine(Take.TIP_NAME, whole)
                -- a line in its own color (an element's diffTip) stays as it is
                for s in (tip or ""):gmatch("[^\n]+") do
                    whole = whole .. "\n" .. (s:find("^|c%x%x%x%x%x%x%x%x") and s or Take.TipLine(Take.TIP_DIM, s))
                end
                if it.tipWarn then whole = whole .. "\n" .. Take.TipLine(Take.TIP_WARN, it.tipWarn) end
            end
        end
        ln._tip, ln._tipFoot = whole, it.tipFoot
        -- the name ends 16 before A's value
        local room0 = COL_A - aW - 16 - nx
        local nameW = math.max(0, math.min(ln._name:GetStringWidth() or 0, room0))
        -- no tooltip that says what the line shows whole already
        ln._tipIdle = not (it.tip or it.tipWarn or it.tipOwn or it.reason or short or (kind and it.basePart ~= nil))
            and (ln._name:GetUnboundedStringWidth() or 0) <= room0
        ln._why = it.reason and plain(it.reason) or nil
        if it.reason and not it.waits then
            ln._tipFoot = ln._why
            Take.Seat(ln._lockI, ln, gx > 0 and 42 or 8, 12)
            ln._lockI:Show()
        else
            ln._key = key
            ln._box:Show()
            ln._apply(dlg._ticked[key] and true or false, false)
        end
        ln:EnableMouse(true)
        ln._name:SetWidth(math.max(1, math.min(nameW + 4, room0)))
        ln:Show()
    end

    -- The line of a group of new bars, above them (it.grp, Spells.TbbGroupInfo):
    -- its box ticks its bars, a dash where only some are. It has no key: the
    -- count and the head box never see it. Returns the new n and y.
    function Take.GroupLine(n, y, g)
        n = n + 1
        Dress(Line(n), y, ROW_H, nil, { part = g.own and EllesmereUI.Lf("%1$s (group)", g.name) or g.name, a = "", b = "", tip = g.tip }, nil)
        local ln, one = dlg._lines[n], #dlg._grpKeys[g] == 1
        ln._grp = g
        if g.own then ln._name:SetText(EllesmereUI.CompareGroupLabel(g.name, 1, 1, 1)) end
        y = y + ROW_H
        local notes = {}
        for i, x in ipairs(g.notes) do notes[i] = x end
        if g.mode == "join" then
            local s = one and EllesmereUI.L("The bar takes the size of your group.") or EllesmereUI.L("The bars take the size of your group.")
            notes[1] = { text = g.from and (g.from .. " " .. s) or s }
        elseif #dlg._grpKeys[g] < g.miss then
            table.insert(notes, 1, { text = EllesmereUI.Lf("%1$d of %2$d bars of this group", #dlg._grpKeys[g], g.miss) })
        end
        ln._sep:SetShown(#notes == 0)
        for _, x in ipairs(notes) do
            n, y = Take.SubLines(n, y, x)
            dlg._lines[n]._sep:Hide()
        end
        -- its bars A has elsewhere: grey, locked, never counted
        for _, x in ipairs(g.gone) do
            n = n + 1
            Dress(Line(n), y, ROW_H, nil, x, nil)
            local gl = dlg._lines[n]
            if not gl._bgT then
                gl._bgT = gl:CreateTexture(nil, "BACKGROUND")
                gl._bgT:SetColorTexture(1, 1, 1, 0.05)
                -- from the rule above to the line's own
                PP.Point(gl._bgT, "TOPLEFT", gl, "TOPLEFT", 32, 0)
                PP.Point(gl._bgT, "BOTTOMRIGHT", gl, "BOTTOMRIGHT", 0, 1)
            end
            gl._bgT:Show()
            gl._arrow:Hide()
            y = y + ROW_H
        end
        return n, y
    end
    function Take.PaintGroup(ln, hov)
        local g, on = ln._grp, 0
        local keys = dlg._grpKeys[g]
        for _, k in ipairs(keys) do if dlg._ticked[k] then on = on + 1 end end
        local a, b = EllesmereUI.L("None"), EllesmereUI.L("New group")
        ln._apply(on == #keys, hov)
        ln._dash:SetShown(on > 0 and on < #keys)
        if g.mode == "join" then
            local function Bars(m) return m == 1 and EllesmereUI.L("1 bar") or EllesmereUI.Lf("%1$d bars", m) end
            a, b = Bars(g.have), on > 0 and EllesmereUI.Lf("%1$s (+%2$d)", Bars(g.have + on), on) or Bars(g.have)
        end
        ValueCell(ln, "_a", COL_A, true, a, nil, nil, nil, 1, 1, 1)
        ValueCell(ln, "_b", COL_B, false, b, nil, nil, nil, CMP_R, CMP_G, CMP_B)
        local dim = on > 0 and 1 or 0.6
        for _, f in ipairs({ ln._name, ln._a, ln._b, ln._arrow }) do f:SetAlpha(dim) end
    end
    -- Every bar of the group ticked: none is; else all are.
    function Take.TickGroup(ln)
        local g = ln._grp
        -- a setting that only imports alone gives way
        if dlg._aloneOn then dlg._ticked, dlg._aloneOn, dlg._aside = dlg._aside or {}, nil, nil end
        local all = true
        for _, k in ipairs(dlg._grpKeys[g]) do all = all and dlg._ticked[k] or false end
        for _, k in ipairs(dlg._grpKeys[g]) do dlg._ticked[k] = not all or nil end
        for _, o in ipairs(dlg._lines) do if o:IsShown() and o._key then o._paint(false) end end
        UpdateCount()
        Take.PaintGroup(ln, true)
    end
    -- An entry whose anchor's target has a line too stands right under it.
    function Take.Linked(it) return it.under ~= nil and dlg._tiles[it.under] ~= nil end
    -- The stroke from the box above (ln._linkFrom, its lower edge) down to
    -- ln's box, with a chain halfway where that box is the target's
    -- (ln._linkIcon). state: "on" closed in A's color, "lost" open and orange,
    -- "off" grey (the entry itself is not ticked).
    Take.LINK = 14
    function Take.PaintLink(ln, state)
        local f = ln._link
        if not ln._linkFrom then if f then f:Hide() end return end
        if not f then
            f = CreateFrame("Frame", nil, ln)
            f:SetAllPoints(ln)
            f._up, f._low, f._ico = f:CreateTexture(nil, "ARTWORK"), f:CreateTexture(nil, "ARTWORK"), f:CreateTexture(nil, "ARTWORK")
            PP.Size(f._ico, Take.LINK, Take.LINK)
            ln._link = f
        end
        local r, g, b = 0.45, 0.47, 0.5
        if state == "lost" then r, g, b = WARN[1], WARN[2], WARN[3] elseif state == "on" then r, g, b = AccentRGB() end
        local from, to = ln._linkFrom - ln._y + 2, (ln._h - Take.BOX) / 2 - 2
        local function Stroke(t, a, z)
            t:SetColorTexture(r, g, b, 1)
            t:ClearAllPoints()
            PP.Point(t, "TOPLEFT", ln, "TOPLEFT", 13, -a)
            PP.Size(t, 1, math.max(1, z - a))
            t:Show()
        end
        f._open = state == "lost"
        f._ico:SetShown(ln._linkIcon)
        f._low:SetShown(ln._linkIcon)
        if ln._linkIcon then
            local at = math.floor((from + to - Take.LINK) / 2)
            f._ico:SetTexture(EllesmereUI.MEDIA_PATH .. "icons\\" .. (f._open and "unlinked.png" or "linked.png"))
            f._ico:SetVertexColor(r, g, b, 1)
            f._ico:ClearAllPoints()
            PP.Point(f._ico, "TOPLEFT", ln, "TOPLEFT", 6, -at)
            Stroke(f._up, from, at - 1)
            Stroke(f._low, at + Take.LINK + 1, to)
        else
            Stroke(f._up, from, to)
        end
        f:Show()
    end
    -- What becomes of an anchor, as the boxes stand now.
    function Take.PaintAnchor(ln)
        local r = ln._anchor
        local tKey = dlg._tiles[r.key]
        local tIt = tKey and dlg._items[tKey]
        local on, lost, text = dlg._ticked[ln._dim] and true or false, false, nil
        if not on then text = EllesmereUI.Lf("Anchored to '%1$s'", r.anchor)
        elseif tKey and dlg._ticked[tKey] then text = EllesmereUI.Lf("Stays anchored to '%1$s'", r.anchor)
        elseif tIt and tIt.reason then lost, text = true, EllesmereUI.Lf("Loses its anchor: '%1$s' cannot be imported", r.anchor)
        else lost, text = true, EllesmereUI.Lf("Loses its anchor: '%1$s' is not ticked", r.anchor) end
        ln._subT:SetText(esc(text))
        if lost then ln._subT:SetTextColor(WARN[1], WARN[2], WARN[3], 1) else ln._subT:SetTextColor(0.54, 0.54, 0.57, 1) end
        ln._tip = plain(text)
        ln._tipIdle = (ln._subT:GetUnboundedStringWidth() or 0) <= (ln._subT:GetWidth() or 0)
        if r.line then Take.PaintLink(r.line, lost and "lost" or on and "on" or "off") end
    end
    -- The line's box: at its usual place, or small at x (Take.SubLines).
    function Take.SeatBox(ln, x, alpha)
        local sz = x and Take.BOX_S or Take.BOX
        if ln._boxSz ~= sz then
            ln._boxSz = sz
            PP.Size(ln._box, sz, sz)
            if ln._boxBrd and ln._boxBrd.Fit then ln._boxBrd:Fit() end
        end
        Take.Seat(ln._box, ln, x or 4, sz)
        ln._box:SetAlpha(alpha or 1)
    end
    -- As many of a group's spells as fit into room, then "and N more".
    function Take.FitSpells(fs, lead, texts, room)
        for n = #texts, 1, -1 do
            local t = lead .. table.concat(texts, ", ", 1, n)
            if n < #texts then t = t .. " " .. EllesmereUI.COLOR_CODES.DIM .. EllesmereUI.Lf("and %1$d more", #texts - n) .. "|r" end
            fs:SetText(t)
            if n == 1 or (fs:GetUnboundedStringWidth() or 0) <= room then return n < #texts end
        end
    end
    -- The lines under a new bar (its rows) or one other spec (its row), from
    -- n and y on: a warning, a plain note, or a spec with its spells, one
    -- line per bar they leave. barKey: the dialog key of the bar's own line;
    -- it, key: another spec's setting. Returns the new n and y.
    function Take.SubLines(n, y, r, barKey, it, key)
        local X = 30 + Take.IND
        local tx = X
        if r.spec then tx = X + Take.BOX_S + 6 + (dlg._specW or 60) + 10 end
        local list = r.groups and #r.groups > 0 and r.groups or { false }
        local head   -- a spec's first line: the next ones click and hover as it
        local made, tip = {}, r.tip
        for gi, g in ipairs(list) do
            n = n + 1
            local ln = Line(n)
            local h = r.spec and Take.SUB_H or Take.NOTE_H
            Dress(ln, y, h, "")
            ln._head:Hide()
            ln._sep:Hide()
            -- what leaves a bar reads as well before its line is ticked
            ln._dim = not (g and g.lead) and (key or barKey) or nil
            local first = gi == 1 and r.spec
            if first then head = ln elseif r.spec and not r.lock then ln._clickAs = head end
            if first then
                Take.SeatBox(ln, X, r.lock and 0.45 or 1)
                ln._box:Show()
                ln._subN:ClearAllPoints()
                ln._subN:SetPoint("LEFT", ln, "LEFT", X + Take.BOX_S + 6, 0)
                ln._subN:SetText(esc(r.spec))
                ln._subN:Show()
                if r.lock then
                    ln._lock = barKey
                else
                    ln._key, ln._withBar = key, it.withBar
                    ln._apply(dlg._ticked[key] and true or false, false)
                end
            end
            local fs, room = ln._subT, LIST_W - tx - 10
            fs:SetAlpha(1)   -- UpdateCount fades the ones under a bar
            fs:ClearAllPoints()
            fs:SetPoint("LEFT", ln, "LEFT", tx, 0)
            fs:SetWidth(0)
            if g then
                if Take.FitSpells(fs, EllesmereUI.COLOR_CODES.DIM .. esc(Spells.CdmFrom(g)) .. "|r ", g.texts, room) then
                    tip = (tip and (tip .. "\n") or "") .. Spells.CdmGroupTip(g)
                end
                fs:SetTextColor(1, 1, 1, 0.9)
            else
                fs:SetText(esc(r.text))
                if r.warn then fs:SetTextColor(WARN[1], WARN[2], WARN[3], 1) else fs:SetTextColor(0.54, 0.54, 0.57, 1) end
            end
            fs:SetWidth(r.anchor and room or math.max(1, math.min((fs:GetUnboundedStringWidth() or 0) + 4, room)))
            fs:Show()
            ln._anchor = r.anchor and r or nil   -- its text follows the boxes (UpdateCount)
            ln._tip, ln._tipFoot = r.tip or r.text, r.foot
            ln._tipIdle = not (r.tip or r.foot) and (fs:GetUnboundedStringWidth() or 0) <= room
            if g then made[#made + 1] = ln end
            ln:EnableMouse(true)
            y = y + h
        end
        -- a spec's lines share one tooltip, with every group cut short
        for _, ln in ipairs(made) do ln._tip, ln._tipIdle = tip, tip == nil end
        return n, y
    end
    -- The reason under line n: orange where the setting goes alone (a click
    -- on it ticks the setting), else grey. The rule between two settings
    -- moves below it.
    function Take.WhyLine(n, y, it)
        local ln = dlg._lines[n]
        n, y = Take.SubLines(n, y, { text = plain(it.reason), warn = it.waits, tip = it.waits and ln._tip or nil })
        ln._sep:Hide()
        dlg._lines[n]._sep:Show()
        if it.waits then dlg._lines[n]._clickAs = ln end
        return n, y
    end
    -- One reason for every setting of a section (two or more, none waiting):
    -- it stands once at the section's head.
    function Take.SecWhy(list)
        local i = 1
        while i <= #list do
            local e, j = list[i], i
            local why = not e.note and plain(e.it.reason) or ""
            local same = why ~= ""
            while list[j] and list[j].sec == e.sec do
                local it = list[j].it
                same = same and plain(it.reason) == why and not (it.waits or it.cdmBar or it.withBar)
                j = j + 1
            end
            if same and j - i > 1 then
                e.note = why
                for k = i, j - 1 do list[k].secWhy = true end
            end
            i = j
        end
    end

    -- The settings window as the player sees it: its click area (the main
    -- frame also holds the backdrop's shadow margin, 1500 x 1154 against
    -- 1300 x 946 seen).
    function Take.DlgWindow()
        return EllesmereUI._clickArea or EllesmereUI._mainFrame
    end

    -- The columns follow this open's widest name and widest values: the
    -- dialog is as wide as they need, at least 690, at most the settings
    -- window less 80; short of room the names give first (down to 40 %),
    -- then the values. GUTTER stays clear on the right for the scrollbar.
    -- entries: { it, kind, short } as OpenDialog lists them.
    function Take.DlgCols(entries, heads)
        -- measured at the scale the dialog shows at (a font measures
        -- differently at another one: names came out a few px short)
        Take.DlgScale()
        local m, mt = dlg._meas, dlg._measTag
        local function Wd(fs, s)
            fs:SetText(esc(s))
            return fs:GetStringWidth() or 0
        end
        local nameMax, aMax, bMax = 0, 0, 0
        for _, e in ipairs(entries) do
            local it, kind = e.it, e.kind
            local nw = Wd(m, e.short or kind and it.basePart or it.part) + (e.short and Take.IND or 0) + (it.icon and 22 or 0) + ((it.grp or it.gone) and 32 or 0)
            nameMax = math.max(nameMax, nw)
            aMax = math.max(aMax, Wd(m, it.a) + (it.aR and SW + 4 or 0))
            local bt, bsw = it.b .. (it.bTailText or ""), it.bR
            if kind == "rm" then
                bt = it.baseA ~= nil and (tostring(it.baseA) .. " " .. EllesmereUI.L("(base)")) or EllesmereUI.L("Base value")
                bsw = it.baseA ~= nil and it.baseR or nil
            end
            bMax = math.max(bMax, Wd(m, bt) + (bsw and SW + 4 or 0))
        end
        -- a head and its note on one line: "REMOVE FROM OVERRIDE 'X'" (i) ... "Not in 'B'"
        local headNeed = 0
        for _, h in ipairs(heads or {}) do
            local w = 4 + Wd(mt, string.upper(h[1] or "")) + 18 + 24 + Wd(mt, h[2] or "") + 6 + 10
            if w > headNeed then headNeed = w end
        end
        m:SetText(""); mt:SetText("")
        aMax, bMax = math.min(math.ceil(aMax) + 1, 260), math.min(math.ceil(bMax) + 1, 260)
        nameMax = math.ceil(nameMax) + 1
        local G = Take.GUTTER
        -- box and gap, 16 before A's value, the arrow (28 from A's end to B), the gutter
        local fixed = 30 + 16 + 28 + G
        local win = Take.DlgWindow()
        local ww = win and win.GetWidth and win:GetWidth()
        local maxList = ((type(ww) == "number" and ww > 0) and ww - 80 or 900) - 2 * PAD
        local minList = math.min(690 - 2 * PAD, maxList)
        local over = fixed + nameMax + aMax + bMax - maxList
        if over > 0 then
            local cut = math.min(over, math.max(0, nameMax - math.max(120, nameMax * 0.4)))
            nameMax, over = nameMax - cut, over - cut
        end
        if over > 0 then
            local vcut = math.min(over, math.max(0, aMax + bMax - 160))
            local sum = aMax + bMax
            if sum > 0 then aMax, bMax = aMax - vcut * aMax / sum, bMax - vcut * bMax / sum end
            over = over - vcut
        end
        if over > 0 then nameMax = math.max(40, nameMax - over) end
        LIST_W = math.floor(math.max(minList, math.min(maxList, math.max(headNeed, fixed + nameMax + aMax + bMax))))
        DLG_W = LIST_W + 2 * PAD
        Take.VAL_A, Take.VAL_B = aMax, bMax
        -- B's column keeps room for its head pill (up to 110); spare width
        -- goes to the names, the values stay right
        COL_B = LIST_W - G - math.max(bMax, 110)
        COL_A, COL_ARROW = COL_B - 28, COL_B - 20
        Take.DLG_TEXT_W = LIST_W - 2 * 125 - 10 - 16
    end

    -- The dialog's height follows its list (listH): head Take.TOP, the list, 16 to
    -- the footer, the footer (its text next to the buttons, room kept for its
    -- longest text so ticking never moves it); at least 260, at most the
    -- settings window less 80 (and 70 % of the screen), past that the list
    -- scrolls and its lines end before the scrollbar. It runs at the
    -- settings window's scale; its width comes from Take.DlgCols.
    -- The settings window's scale; the dialog centred on the window (a
    -- scaled window no longer sits at the screen's centre).
    function Take.DlgScale()
        local f, win = dlg, Take.DlgWindow()
        local pes = f:GetParent() and f:GetParent():GetEffectiveScale()
        if not (win and win.GetEffectiveScale and pes and pes > 0) then return end
        local k = win:GetEffectiveScale() / pes
        if k > 0 then f:SetScale(k) end
        if win.IsShown and win:IsShown() then
            f:ClearAllPoints()
            f:SetPoint("CENTER", win, "CENTER", 0, 0)
        end
    end
    -- Centred, the dialog's edges can lie between two pixels (an odd size):
    -- every 1px line in it was then drawn 2px on one side. Moved onto them.
    function Take.DlgSnap()
        local f, win = dlg, Take.DlgWindow()
        local es, perfect = f:GetEffectiveScale(), EllesmereUI.PP.perfect
        if not (win and win.IsShown and win:IsShown() and type(perfect) == "number" and es and es > 0) then return end
        local l, t, px = f:GetLeft(), f:GetTop(), perfect / es
        if not (l and t) then return end
        f:ClearAllPoints()
        f:SetPoint("CENTER", win, "CENTER", math.floor(l / px + 0.5) * px - l, math.floor(t / px + 0.5) * px - t)
    end
    function Take.DlgLayout(listH)
        local f = dlg
        local win = Take.DlgWindow()
        Take.DlgScale()
        local winH
        if win and win.GetEffectiveScale then
            local wh = win:GetHeight()
            if type(wh) == "number" and wh > 0 then winH = wh * win:GetEffectiveScale() / f:GetEffectiveScale() - 80 end
        end
        local nOv, nRm = 0, 0
        for _ in pairs(f._ovKeys) do nOv = nOv + 1 end
        for _ in pairs(f._rmKeys) do nRm = nRm + 1 end
        f._msg:SetWidth(Take.DLG_TEXT_W)
        f._note:SetWidth(Take.DLG_TEXT_W)
        local keep = f._msg:GetText()
        if f._msgStd then f._msg:SetText(Take.FootText(nOv, nRm, f._nBars, 88, 2)) end
        local textH = f._msg:GetStringHeight() or 14
        f._msg:SetText(keep or "")
        local nt = f._note:GetText()
        if nt and nt ~= "" then textH = textH + 4 + (f._note:GetStringHeight() or 14) end
        local footH = math.max(27, textH) + 26
        local es, ues = f:GetEffectiveScale(), UIParent:GetEffectiveScale()
        local maxH = (es and es > 0) and UIParent:GetHeight() * ues / es * 0.7 or 600
        if winH and winH < maxH then maxH = winH end
        -- 2 spare when it fits: pixel snapping at the dialog's own scale left the
        -- list a fraction taller than its view, a scrollbar showed over the blocks
        local need = Take.TOP + listH + 16 + footH
        local h = math.max(260, need <= maxH and need + 2 or maxH)
        PP.Size(f, DLG_W, h)
        Take.DlgSnap()
        if f._brd and f._brd.Fit then f._brd:Fit() end
        -- the widths of this open
        PP.Size(f._hr, DLG_W, 1)
        PP.Size(f._footRule, DLG_W, 1)
        PP.Size(f._cols, LIST_W, 24)
        PP.Size(f._hr2, LIST_W, 1)
        f._sub:SetWidth(LIST_W)
        f._colA:ClearAllPoints()
        f._colA:SetPoint("RIGHT", f._cols, "LEFT", COL_A, 0)
        f._colB:ClearAllPoints()
        f._colB:SetPoint("LEFT", f._cols, "LEFT", COL_B - 8, 0)
        -- scrolling: lines, rules and blocks end before the scrollbar
        local rowW = LIST_W - ((need > h) and 10 or 0)
        PP.Width(f._list, rowW)
        for _, ln in ipairs(f._lines) do
            if ln:IsShown() then PP.Width(ln, rowW); PP.Width(ln._sep, rowW) end
        end
        for _, box in pairs(f._boxes) do
            if box:IsShown() then PP.Width(box, rowW); if box._brd and box._brd.Fit then box._brd:Fit() end end
        end
        f._footRule:ClearAllPoints()
        PP.Point(f._footRule, "BOTTOMLEFT", f, "BOTTOMLEFT", 0, footH)
        f._msg:ClearAllPoints()
        PP.Point(f._msg, "TOPLEFT", f, "BOTTOMLEFT", PAD, footH - 13 - math.max(0, (27 - textH) / 2))
        f._sf:ClearAllPoints()
        PP.Point(f._sf, "TOPLEFT", f, "TOPLEFT", PAD, -Take.TOP)
        PP.Point(f._sf, "BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, footH + 16)
        -- the client keeps the scroll range from the last layout: after a
        -- new scale or size SetVerticalScroll stopped short of the list's end
        if f._sf.UpdateScrollChildRect then f._sf:UpdateScrollChildRect() end
        if f._thumb then f._thumb() end
    end

    local function BuildDialog()
        local Close
        local dimmer, f = EllesmereUI.BuildPopupShell("EUIProfileCompareImport", {
            w = DLG_W, h = 500,
            onEscape = function() Close() end,
            onDimmerDown = function() Close() end,
        })
        dimmer:Hide()
        Close = function() dimmer:Hide() end
        f._dimmer, f._close = dimmer, Close
        -- "Import from [B] into [A]": the names as pills in their colors
        local t1 = EllesmereUI.MakeFont(f, Take.FONT.title, "", 1, 1, 1)
        PP.Point(t1, "TOPLEFT", f, "TOPLEFT", PAD, -17)
        t1:SetText(EllesmereUI.L("Import from"))
        f._pillB = Take.Pill(f, true, 22, Take.FONT.pill)
        f._pillB:SetPoint("LEFT", t1, "RIGHT", 8, 0)
        local t2 = EllesmereUI.MakeFont(f, Take.FONT.title, "", 1, 1, 1)
        t2:SetPoint("LEFT", f._pillB, "RIGHT", 8, 0)
        t2:SetText(EllesmereUI.L("into"))
        f._pillA = Take.Pill(f, false, 22, Take.FONT.pill)
        f._pillA:SetPoint("LEFT", t2, "RIGHT", 8, 0)
        local sub = EllesmereUI.MakeFont(f, Take.FONT.sub, nil, 0.54, 0.54, 0.57, 1)
        PP.Point(sub, "TOPLEFT", f, "TOPLEFT", PAD, -42)
        sub:SetJustifyH("LEFT")
        sub:SetWordWrap(false)
        sub:SetWidth(LIST_W)
        f._sub = sub
        local hr = f:CreateTexture(nil, "ARTWORK")
        hr:SetColorTexture(1, 1, 1, 0.1)
        PP.Point(hr, "TOPLEFT", f, "TOPLEFT", 0, -62)
        PP.Size(hr, DLG_W, 1)
        -- column heads over the list: the setting, A's value, B's value
        local cols = CreateFrame("Frame", nil, f)
        PP.Point(cols, "TOPLEFT", f, "TOPLEFT", PAD, -66)
        PP.Size(cols, LIST_W, 24)
        local cs = EllesmereUI.MakeFont(cols, Take.FONT.head, nil, 0.7, 0.7, 0.72, 1)
        cs:SetPoint("LEFT", cols, "LEFT", 30, 0)
        cs:SetText(string.upper(EllesmereUI.L("Settings")))
        f._cols, f._hr, f._hr2 = cols, hr, nil
        -- the head box ticks every importable line or none; a removal is
        -- only ever ticked on its own line
        local allBtn = CreateFrame("Button", nil, cols)
        PP.Size(allBtn, 26, 24)
        PP.Point(allBtn, "LEFT", cols, "LEFT", 0, 0)
        local allBox, _, _, allApply = EllesmereUI.BuildCheckboxControl(allBtn, allBtn:GetFrameLevel() + 1)
        PP.Point(allBox, "TOPLEFT", allBtn, "TOPLEFT", 4, -3)
        -- some ticked: a short dash in the empty box
        local dash = Take.BoxDash(allBox)
        allBtn:SetScript("OnClick", function()
            -- every importable line ticked: clear all; else tick them (a
            -- removal stays a choice of its own line)
            local all = true
            -- a setting that only imports alone gives way
            if f._aloneOn then f._ticked, f._aloneOn, f._aside = {}, nil, nil end
            for _, ln in ipairs(f._lines) do
                if ln._alone and ln:IsShown() then ln._apply(false, false) end
                if ln:IsShown() and ln._key and not (ln._rm or ln._withBar or ln._glowOff or ln._alone) and not f._ticked[ln._key] then all = false end
            end
            for _, ln in ipairs(f._lines) do
                if ln:IsShown() and ln._key and not ln._alone and (all or not (ln._rm or ln._withBar or ln._glowOff)) then
                    f._ticked[ln._key] = (not all) or nil
                    ln._apply(not all, false)
                end
            end
            UpdateCount()
        end)
        f._allBtn, f._allApply, f._allDash = allBtn, allApply, dash
        f._colA = Take.Pill(cols, false, 18, Take.FONT.head)
        f._colA:SetPoint("RIGHT", cols, "LEFT", COL_A, 0)
        f._colB = Take.Pill(cols, true, 18, Take.FONT.head)
        f._colB:SetPoint("LEFT", cols, "LEFT", COL_B - 8, 0)
        local hr2 = f:CreateTexture(nil, "ARTWORK")
        hr2:SetColorTexture(1, 1, 1, 0.14)
        PP.Point(hr2, "TOPLEFT", f, "TOPLEFT", PAD, -90)
        PP.Size(hr2, LIST_W, 1)
        f._hr2 = hr2
        local sf = CreateFrame("ScrollFrame", nil, f)
        PP.Point(sf, "TOPLEFT", f, "TOPLEFT", PAD, -Take.TOP)
        local child = CreateFrame("Frame", nil, sf)
        PP.Size(child, LIST_W, 1)
        sf:SetScrollChild(child)
        -- the house scrollbar (thumb, smooth wheel)
        f._thumb = EllesmereUI.AttachSmoothScrollbar(sf, { step = ROW_H * 3, child = child })
        f._sf, f._list, f._lines = sf, child, {}
        -- Take.DlgCols measures with these: a line's name/value font and its tag's
        f._meas = EllesmereUI.MakeFont(f, Take.FONT.row, nil, 1, 1, 1, 0)
        f._measTag = EllesmereUI.MakeFont(f, Take.FONT.head, nil, 1, 1, 1, 0)
        -- the override block (gold) and the removal block (red): a tinted
        -- frame under their lines, one level below them
        f._boxes = {}
        for kind, c in pairs({ ov = Take.GOLD, rm = Take.RED }) do
            local box = CreateFrame("Frame", nil, child)
            box:SetFrameLevel(child:GetFrameLevel())
            local bg = box:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(c[1], c[2], c[3], kind == "ov" and 0.05 or 0.015)
            if EllesmereUI.PP.CreateBorder then
                EllesmereUI.PP.CreateBorder(box, c[1], c[2], c[3], 0.6, 1)
            end
            box:Hide()
            f._boxes[kind] = box
        end
        local fr = f:CreateTexture(nil, "ARTWORK")
        fr:SetColorTexture(1, 1, 1, 0.1)
        PP.Size(fr, DLG_W, 1)
        f._footRule = fr
        local dim = EllesmereUI.TEXT_DIM or { r = 1, g = 1, b = 1, a = 0.7 }
        local msg = EllesmereUI.MakeFont(f, Take.FONT.foot, nil, dim.r, dim.g, dim.b, dim.a)
        msg:SetWidth(Take.DLG_TEXT_W)
        msg:SetJustifyH("LEFT")
        f._msg = msg
        local note = EllesmereUI.MakeFont(f, Take.FONT.foot, nil, WARN[1], WARN[2], WARN[3], 1)
        note:SetPoint("TOPLEFT", msg, "BOTTOMLEFT", 0, -4)
        note:SetWidth(Take.DLG_TEXT_W)
        note:SetJustifyH("LEFT")
        f._note = note
        local EG = EllesmereUI.ELLESMERE_GREEN or { r = 1, g = 1, b = 1 }
        local import = EllesmereUI.MakePopupButton(f, "BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 13,
            EG.r, EG.g, EG.b, 0.9, EG.r, EG.g, EG.b, 1, EG.r, EG.g, EG.b, 0.9, EG.r, EG.g, EG.b, 1)
        import:SetScript("OnClick", function() Take.Confirm() end)
        f._import = import
        local cancel = EllesmereUI.MakePopupButton(f, "BOTTOMRIGHT", import, "BOTTOMLEFT", -10, 0,
            1, 1, 1, 0.7, 1, 1, 1, 0.9, 1, 1, 1, 0.5, 1, 1, 1, 0.6)
        cancel._lbl:SetText(EllesmereUI.L("Cancel"))
        cancel:SetScript("OnClick", function() Close() end)
        f._cancel = cancel
        EllesmereUI:RegisterOnHide(function() Close() end)
        return f
    end

    -- only: { [bar key] = true } (a bar menu's CompareImportEntry; false: its
    -- line too, not ticked): only those
    -- bars ticked (else a CDM bar is not: it takes spells off A's bars); { list = true }: only the CDM bar's spell list;
    -- { glow = key }: only that button's glows. The dialog then shows only
    -- those, with the other specs of such a bar.
    function Take.Only(only, it)
        return (it.tbbKey and only[it.tbbKey] ~= nil) or (it.withBar and only[it.withBar]) or (it.list and only.list)
            or (it.glowKey and it.glowKey == only.glow) or false
    end
    function Take.OpenDialog(only)
        if Blocked(true) or IsExcludedPage() then return end
        local slots = MarkAsks(Take.PageSnap())
        dlg = dlg or BuildDialog()
        dlg._ticked, dlg._nImport, dlg._ovKeys, dlg._rmKeys = {}, 0, {}, {}
        dlg._aloneOn, dlg._aside = nil, nil
        -- Keys first, in slot order (Confirm finds them again in that order);
        -- then the lines: base settings, A's override, removals from it.
        dlg._items, dlg._nBars, dlg._tiles, dlg._grpKeys = {}, 0, {}, {}
        local seen, undoable, barLine = {}, false, {}
        local lists = { base = {}, ov = {}, rm = {} }
        for _, s in ipairs(slots) do
            local sec = SectionOf(s.frame) or s.title
            for _, it in ipairs(s.items) do
                local key = Key(s, it, seen)   -- for every item: Confirm counts them alike
                if not only or Take.Only(only, it) then
                    local e = { sec = sec, it = it, key = key, note = s.note, tip = s.tip, foot = s.tipFoot }
                    dlg._items[e.key] = it
                    if it.tbbKey then dlg._tiles[it.tbbKey] = e.key end
                    if it.grp then
                        local keys = dlg._grpKeys[it.grp] or {}
                        dlg._grpKeys[it.grp], keys[#keys + 1] = keys, e.key
                    end
                    if it.cdmBar then barLine[it.tbbKey] = e.key; dlg._nBars = dlg._nBars + 1 end
                    -- a removal: B holds nothing for it (it.rm); importable ones carry no raw
                    local kind = it.ovr and ((it.rm or (not it.reason and it.raw == nil)) and "rm" or "ov") or "base"
                    local list = lists[kind]
                    list[#list + 1] = e
                    if kind == "ov" then dlg._ovKeys[e.key] = true end
                    if kind == "rm" then dlg._rmKeys[e.key] = true end
                    if not it.reason then
                        -- removing one of A's overrides is never ticked for the user
                        local pick = not it.offByDefault
                        if only then pick = it.tbbKey and only[it.tbbKey] or it.list and only.list or it.glowKey and it.glowKey == only.glow end
                        if kind ~= "rm" and pick then dlg._ticked[e.key] = true end
                        dlg._nImport = dlg._nImport + 1
                        if not it.noUndo then undoable = true end
                    end
                end
            end
        end
        local all = {}
        for _, kind in ipairs({ "base", "ov", "rm" }) do
            -- a section's lines in a row: a prefix they share is named once
            local run = {}
            for i, e in ipairs(lists[kind]) do
                if not e.it.withBar then run[#run + 1] = e end
                local nx = lists[kind][i + 1]
                if not nx or nx.sec ~= e.sec then
                    Take.Prefix(run, function(x) return plain(kind ~= "base" and x.it.basePart or x.it.part) end)
                    run = {}
                end
                if not e.it.withBar then all[#all + 1] = e end
                e.kind = kind ~= "base" and kind or nil
            end
        end
        -- the heads with a note of their own (blocks, a section's first note line)
        local heads = {}
        local G0 = S.ovName or "?"
        if #lists.ov > 0 then heads[#heads + 1] = { EllesmereUI.Lf("Override '%1$s'", G0), EllesmereUI.L("Written to the override group") } end
        if #lists.rm > 0 then heads[#heads + 1] = { EllesmereUI.Lf("Remove from override '%1$s'", G0), EllesmereUI.Lf("Not in '%1$s'", S.bName or "?") } end
        for _, kind in ipairs({ "base", "ov", "rm" }) do
            Take.SecWhy(lists[kind])
            for _, e in ipairs(lists[kind]) do
                if e.note then heads[#heads + 1] = { e.sec or "", (e.note:match("^([^\n]*)")) } end
                if e.head then heads[#heads + 1] = { e.head } end
            end
        end
        -- the group lines' widest texts, for the columns only
        local cols = {}
        for i, e in ipairs(all) do cols[i] = e end
        for g, keys in pairs(dlg._grpKeys) do
            for _, x in ipairs(g.gone) do cols[#cols + 1] = { it = x } end
            cols[#cols + 1] = { it = { part = EllesmereUI.Lf("%1$s (group)", g.name), a = EllesmereUI.Lf("%1$d bars", g.have), b = g.mode == "new" and EllesmereUI.L("New group") or EllesmereUI.Lf("%1$s (+%2$d)", EllesmereUI.Lf("%1$d bars", g.have + #keys), #keys) } }
        end
        Take.DlgCols(cols, heads)
        -- the spec names of new bars share a column
        dlg._specW = 0
        local mt = Line(1)._subN
        for _, it in pairs(dlg._items) do
            local sp = it.row and it.row.spec
            for _, x in ipairs(it.rows or {}) do sp = sp or x.spec end
            if sp then
                mt:SetText(esc(sp))
                dlg._specW = math.max(dlg._specW, math.ceil(mt:GetStringWidth() or 0))
            end
        end
        local n, y = 0, 0
        local prevAt, prevKey   -- the setting's line before: its top, its tile key
        local function Run(list, kind)
            local last, grp
            for i, e in ipairs(list) do
                if e.sec ~= last then
                    last = e.sec
                    n = n + 1
                    Dress(Line(n), y, HEAD_H, e.sec, nil, nil, kind and "sub", e.note, e.tip, e.foot)
                    y = y + HEAD_H
                end
                if e.head then
                    n = n + 1
                    Dress(Line(n), y, HEAD_H, e.head, nil, nil, "pre")
                    y = y + HEAD_H
                end
                local it = e.it
                if it.grp and it.grp ~= grp then n, y = Take.GroupLine(n, y, it.grp) end
                grp = it.grp
                if it.withBar then
                    n, y = Take.SubLines(n, y, it.row, barLine[it.withBar], it, e.key)
                    if it.last then n, y = Take.SubLines(n, y, it.last, barLine[it.withBar]) end
                else
                    n = n + 1
                    local linked, own = Take.Linked(it) and prevAt ~= nil, prevKey == it.under
                    -- the chain needs a note's height between the two boxes
                    if linked and own then y = math.max(y, prevAt + ROW_H + Take.NOTE_H) end
                    Dress(Line(n), y, ROW_H, nil, it, e.key, kind, nil, nil, nil, e.short)
                    local ln = dlg._lines[n]
                    ln._linkFrom, ln._linkIcon = linked and prevAt + (ROW_H + Take.BOX) / 2 or nil, own
                    prevAt, prevKey = y, it.tbbKey
                    if kind == "rm" and not it.reason then dlg._lines[n]._apply(false, false) end
                    y = y + ROW_H
                    if it.reason and not e.secWhy then n, y = Take.WhyLine(n, y, it) end
                    if it.rows and #it.rows > 0 then
                        dlg._lines[n]._sep:Hide()
                        for _, x in ipairs(it.rows) do
                            if x.anchor then x.line = ln end
                            n, y = Take.SubLines(n, y, x, e.key)
                        end
                    end
                end
                -- a new bar's block ends with the rule and some air
                local nx = list[i + 1]
                if nx and Take.Linked(nx.it) then
                    dlg._lines[n]._sep:Hide()
                elseif (it.cdmBar or it.withBar or (it.rows and #it.rows > 0)) and not (nx and nx.it.withBar) then
                    dlg._lines[n]._sep:Show()
                    y = y + 4
                elseif it.grp and not (nx and nx.it.grp == it.grp) then
                    y = y + 4
                end
            end
        end
        Run(lists.base)
        local G = S.ovName or "?"
        for _, kind in ipairs({ "ov", "rm" }) do
            local box = dlg._boxes[kind]
            box:Hide()
            if #lists[kind] > 0 then
                if y > 0 then y = y + 10 end
                local top = y
                n = n + 1
                if kind == "ov" then
                    Dress(Line(n), y + 2, HEAD_H, EllesmereUI.Lf("Override '%1$s'", G), nil, nil, "ov",
                        EllesmereUI.L("Written to the override group"))
                else
                    Dress(Line(n), y + 2, HEAD_H, EllesmereUI.Lf("Remove from override '%1$s'", G), nil, nil, "rm",
                        EllesmereUI.Lf("Not in '%1$s'", S.bName or "?"), EllesmereUI.Lf("'%1$s' has no override for these settings.", S.bName or "?"),
                        EllesmereUI.Lf("Tick a setting to remove its override from '%1$s'; the base value applies again. Nothing is removed unless ticked.",
                            S.aName or "?"))
                end
                y = y + 2 + HEAD_H
                Run(lists[kind], kind)
                -- the block's outline closes it: no rule under its last line
                dlg._lines[n]._sep:Hide()
                y = y + 6
                box:ClearAllPoints()
                PP.Point(box, "TOPLEFT", dlg._list, "TOPLEFT", 0, -top)
                PP.Size(box, LIST_W, y - top)
                box:Show()
            end
        end
        -- the entries of the page that differ too and are not in this list
        local entry, others = Take.EntryName(), not only and Take.OtherEntries(dlg._tiles) or {}
        if #others > 0 then
            y = y + 4
            local text = #others > 4 and table.concat(others, ", ", 1, 4) .. " " .. EllesmereUI.Lf("and %1$d more", #others - 4)
                or table.concat(others, ", ")
            n, y = Take.SubLines(n, y, { text = EllesmereUI.Lf("Not included: %1$s. Select them on the page first.", text),
                tip = EllesmereUI.Lf("Not included: %1$s. Select them on the page first.", table.concat(others, ", ")) })
            local ln = dlg._lines[n]
            ln._subT:ClearAllPoints()
            ln._subT:SetPoint("LEFT", ln, "LEFT", 4, 0)
            ln._subT:SetWidth(math.max(1, math.min((ln._subT:GetUnboundedStringWidth() or 0) + 4, LIST_W - 14)))
        end
        -- the entry on the page, where one of the lines is a setting of its own
        local own = false
        for _, it in pairs(dlg._items) do own = own or not (it.tbbKey or it.withBar or it.glowKey) end
        for i = n + 1, #dlg._lines do dlg._lines[i]:Hide(); dlg._lines[i]._key = nil end
        PP.Height(dlg._list, math.max(1, y))
        dlg._sf:SetVerticalScroll(0)
        if dlg._thumb then dlg._thumb() end
        local page = EllesmereUI:GetActivePage()
        -- the title's names share the line ("Import from", "into" ~ 120);
        -- the column pills stay over their values
        local pw = math.max(NAME_MAX_W, math.floor((LIST_W - 140) / 2))
        Take.SetPill(dlg._pillB, S.bName, pw)
        Take.SetPill(dlg._pillA, S.aName, pw)
        Take.SetPill(dlg._colA, S.aName, math.max(60, math.min(240, COL_A - 120)))
        Take.SetPill(dlg._colB, S.bName, math.max(60, math.min(240, LIST_W - Take.GUTTER - COL_B)))
        dlg._sub:SetText((page and esc(L(page)) or "") .. (own and entry and (": " .. EllesmereUI.COLOR_CODES.WHITE .. esc(entry) .. "|r") or ""))
        dlg._msgStd = false
        if dlg._nImport == 0 then
            local waits = false
            for _, it in pairs(dlg._items) do waits = waits or it.waits ~= nil end
            dlg._msgBase = waits and EllesmereUI.L("Import these settings one at a time.") or EllesmereUI.L("Nothing on this page can be imported.")
        elseif not undoable then
            -- only one noUndo row is left to import (MarkAsks)
            dlg._msgBase = EllesmereUI.L("The ticked settings cannot be undone.")
        else
            dlg._msgStd = true
        end
        dlg._msg:SetText(not dlg._msgStd and dlg._msgBase or "")   -- UpdateCount writes the rest
        local module = EllesmereUI:GetActiveModule()
        -- Skyriding syncs under a folder of its own, not the module's (syncFolder)
        if EllesmereUI:GetActivePage() == "Dragon Riding" then module = "EllesmereUIDragonRiding" end
        local synced = EllesmereUI.IsProfileSynced
        if module and synced and synced(module, S.aName) then
            local t = EllesmereUI.Lf("'%1$s' is synced for this module: the synced profiles get these values at the next logout or profile switch.", S.aName)
            -- (Nameplates sync everything)
            local ex = EllesmereUI._syncExclusions
            if ex and ex[module] then t = t .. " " .. EllesmereUI.L("Some position and size settings are not synced and keep each profile's own values.") end
            dlg._note:SetText(t)
        else
            dlg._note:SetText("")
        end
        Take.DlgLayout(y)
        UpdateCount()
        local left, right = EllesmereUI.PopupButtonOrder(dlg._cancel, dlg._import)
        left:ClearAllPoints()
        right:ClearAllPoints()
        right:SetPoint("BOTTOMRIGHT", dlg, "BOTTOMRIGHT", -PAD, 13)
        left:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT", -10, 0)
        dlg._dimmer:Show()
    end

    -- Tracking Bars, CDM Bars: an entry only in B, picked in the bar menu (a
    -- bar's key, or a group's "g:<bar keys>"). test: whether the page dialog
    -- imports it, and if not why; else opens that dialog with only its bars ticked.
    function EllesmereUI.CompareImportEntry(key, test)
        -- (from the menu that stays in use during a preview)
        local pv = Take.UsableSelector() ~= nil
        if type(key) ~= "string" or Blocked(true, pv) or IsExcludedPage() then return false end
        if pv and not test then Take.EndPreview() end
        local want = {}
        if key:sub(1, 2) == "g:" then
            for k in key:sub(3):gmatch("[^,]+") do want[k] = true end
        else
            want[key] = true
        end
        local hit, why = false, nil
        -- a standing preview (peekBuild) lists none otherwise
        local held = S.peekBuild
        local depth = S.PushBack(function() S.peekBuild = held end)
        if pv and test then S.peekBuild = nil end
        local list = Spells.BarSlots()
        S.Unwind(depth)
        for _, s in ipairs(list) do
            for _, it in ipairs(s.items) do
                if want[it.tbbKey] and not it.reason then hit = true end
                if want[it.tbbKey] and it.reason then why = it.reason end
            end
        end
        if test or not hit then return hit, why end
        Take.OpenDialog(want)
        return true
    end

    function Take.Confirm()
        if not dlg then return end
        if InCombatLockdown() then
            dlg._msg:SetText(EllesmereUI.L("Not in combat. Nothing was changed."))
            return
        end
        if Blocked(true) then dlg._close(); return end
        local slots = MarkAsks(Take.PageSnap())
        local before = TakeableKeys(slots)
        local items, seen = {}, {}
        -- alone: what a setting that only imports alone, or one undo never
        -- records, sends the way of its row's card, which asks first
        local alone, own = nil, {}
        -- left: ticked lines not found again as the dialog shows them
        local left = 0
        for _, on in pairs(dlg._ticked) do if on then left = left + 1 end end
        for _, s in ipairs(slots) do
            for i, it in ipairs(s.items) do
                local key = Key(s, it, seen)
                if dlg._ticked[key] and Take.AsShown(dlg._items[key], it) then left = left - 1 end
                if dlg._ticked[key] and (it.waits or (it.noUndo and not it.reason)) then
                    alone = alone or it.alone or s
                    if alone == (it.alone or s) then own.frame = s.frame; own[i] = true end
                elseif not it.reason and dlg._ticked[key] then
                    items[#items + 1] = it
                end
            end
        end
        dlg._close()
        if left > 0 then return Take.SayChanged() end
        if alone and #items == 0 then
            return Take.Badge(own.frame, function(_, i) return own[i] end)
        end
        if #items == 0 then return end
        local page = EllesmereUI:GetActivePage()
        local n, rebuild, wrote = Apply(items, items[1].frame, page and L(page) or nil,
            EllesmereUI.Lf("Import from '%1$s'", ShortName(S.bName)))
        -- the CDM bars that came, each with its spells per spec
        local added, withRows, byKey = {}, false, {}
        for _, it in ipairs(items) do
            if it.cdmBar and Spells.CdmBarAt(it.tbbKey) then
                local b = { key = it.tbbKey, name = it.part, never = it.never, tips = {} }
                added[#added + 1], byKey[b.key] = b, b
            end
            local b = byKey[it.tbbKey or it.withBar or false]
            if b and it.count > 0 then
                b.tips[#b.tips + 1] = Take.TipLine(Take.TIP_DIM, it.specName .. ":") .. " "
                    .. (it.count == 1 and EllesmereUI.L("1 spell") or EllesmereUI.Lf("%1$d spells", it.count))
            end
            if not (it.cdmBar or it.withBar) then withRows = true end
        end
        for _, b in ipairs(added) do
            if b.never then b.tips[#b.tips + 1] = Take.TipLine(Take.TIP_WARN, EllesmereUI.L("Hidden: bar visibility is 'Never'")) end
            b.tip = Take.TipLine(Take.TIP_NAME, b.name) .. (#b.tips > 0 and ("\n" .. table.concat(b.tips, "\n")) or "")
        end
        if wrote then
            After(before, n, items, rebuild, n == 0 and #items == 1 and items[1].asks, #added > 0 and added or nil, withRows)
        end
    end

    Take.Why = Blocked
    -- the page's dialog holds a CDM bar's spell list
    function Take.HasList()
        for _, s in ipairs(Spells.PageSlots()) do
            if s.items[1] and s.items[1].list then return true end
        end
        return false
    end

    -- restart: B is read anew, so an open dialog or question showed old values.
    -- A note just said stays: an import can cause the restart itself.
    function Take.Close(restart)
        local open = Take.asked or dlg and dlg._dimmer:IsShown()
        if dlg then dlg._close() end
        EllesmereUI:CloseConfirmPopup(Take.asked)
        Take.asked = nil
        local banner = I.Strip()
        if not restart and banner and banner._takeNote then banner._takeNote:Hide() end
        if restart and open then Take.SayChanged() end
    end
end

I.broken = false
