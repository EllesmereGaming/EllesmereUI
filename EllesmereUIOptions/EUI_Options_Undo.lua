if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Options_Undo.lua  -- eui-style: allow comment-budget (file header below the client gate)
--  Step-by-step undo for the options panel. The widget factory brackets each
--  write with _UndoBegin/_UndoEnd; a step keeps the widget's own getter and
--  setter and its value before and after, and undo replays that setter with
--  the old value. Memory only (last 20 steps), nothing is saved.
--  A row whose setter writes more than its own key opts into a deep step
--  (cfg.undoDeep): the step also keeps every key of a root table the write
--  changed, and undo restores all of them.
--  A Border Style row needs no flag: a dropdown over the shared style list
--  (EllesmereUI.GetBorderTextureDropdown) is a deep step by itself, as a pick
--  also writes the style's color, offsets, size and Show Behind. The row names
--  its root (undoDeep) only when its settings live outside the module's
--  profile, and its repaint (undoAfter) only when EllesmereUI.RunModuleRefresh
--  does not draw it.
--  A multiSwatch swatch's own click (sc.onClick) is a swatch step: it keeps
--  which swatch of its group was lit (refreshAlpha 1) before and after, and
--  undo clicks the one lit before, as a click on it by hand would.
--  Undo for a new control (factory rows need nothing):
--    row whose setter writes more than its key  cfg.undoDeep = true (or fn -> root); a setter
--                                               that paints before the restore lands adds
--                                               cfg.undoAfter (run after undo / redo restored)
--    setter that writes, then a reload prompt   cfg.undoReload = true
--    selector that only changes the view        frame._undoView = true
--    hand-built write with no undo step         _NotifySettingWrite(frame, snap) after it (the barrier)
--    write that cannot be undone, on purpose    cfg.noUndo / frame._noUndo (every control below
--                                               that frame too; the check stays quiet)
--    segmented control                          cfg.undo = true
--    checkbox dropdown                          opts.undo = true (one key per row) or "list",
--                                               opts.undoDeep + undoAfter, item.undo (action
--                                               rows; false: its popup leaves the barrier),
--                                               opts.undo = false (a draft list)
--    hand-built color swatches                  BuildInlineSwatches, or
--                                               _UndoSwatchClick(frame, swatches, i, run)
--    hand-built edit box commit                 _UndoInputBegin / _UndoInputEnd
--    module action (add, delete, copy, rename)  _UndoDo(frame, label, tag, deep, after, fn, keep, settle),
--                                               or a page wrapper from _UndoAction
--    confirm prompt whose Enable writes         undoOwnStep = true + _UndoDo in onConfirm
--    one write into several modules             frame._undoRecord (see Appearance)
--    check a new control                        /euidev (dev mode): chat names writes that notify
--                                               without a step, blocked steps, and clicks that
--                                               changed EllesmereUIDB with neither (silent writes)
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
local L = EllesmereUI.L
local PP = EllesmereUI.PanelPP
local GetTime, InCombatLockdown, type, select, pcall, unpack = GetTime, InCombatLockdown, type, select, pcall, unpack
local floor, format, rawget = math.floor, string.format, rawget
local isSecret = issecretvalue   -- nil on clients without secret values

local MAX_STEPS = 20
local SLIDER_MERGE = 1.5        -- seconds: a drag or wheel burst is one step
local list = {}
local gen = 0                   -- bumped by every wipe; a write spanning one is dropped
local applying = false
local cur = nil                 -- the step whose setter is running
local scratch = { n = 0 }
local btn, UpdateButton
local card, redoStep            -- the result card and the step its click redoes
local pendingCancel             -- an undone step whose reload prompt may still be cancelled
local identNext = false         -- the next _UndoBegin keeps table identity (_UndoDoBegin, _UndoInputBegin ident)

-- The color picker open: undo and redo wait, as Ctrl+Z does (a press on the
-- button or the card keeps the picker open, see its click-off close).
local function PickerOpen()
    local cp = EllesmereUI._colorPickerPopup
    return cp and cp:IsShown() or false
end

--- For the picker's click-off close: the press lands on the undo button or
--- the clickable result card, which refuse while the picker is open.
function EllesmereUI._UndoKeepsPicker()
    return (btn and btn:IsVisible() and btn:IsMouseOver())
        or (card and card:IsVisible() and card:IsMouseEnabled() and card:IsMouseOver()) or false
end

local function Pack(t, ...)
    local n = select("#", ...)
    for i = n + 1, t.n or 0 do t[i] = nil end
    t.n = n
    for i = 1, n do t[i] = (select(i, ...)) end
    return t
end

-- true / false, or nil when a value cannot be compared (secret, table, function).
local function Same(a, b)
    if a.n ~= b.n then return false end
    for i = 1, a.n do
        local x, y = a[i], b[i]
        if isSecret and (isSecret(x) or isSecret(y)) then return nil end
        local tx, ty = type(x), type(y)
        if tx == "table" or ty == "table" or tx == "function" or ty == "function" then return nil end
        if tx == "number" and ty == "number" then
            if math.abs(x - y) > 1e-6 then return false end
        elseif x ~= y then
            return false
        end
    end
    return true
end

local function SessionActive()
    local so = EllesmereUI.SpecOverrides_EditSessionActive
    return so and so() or false
end

-- An options editor window with its own history (the Nameplate Element Editor) is open:
-- the panel's Undo and Redo stand down until it closes.
local function EditorActive()
    return EllesmereUI._optionsEditorOpen == true
end

local function Recording()
    if applying or EllesmereUI._prebuilding then return false end
    local mf = _G.EllesmereUIFrame
    if not (mf and mf:IsShown()) then return false end
    return not SessionActive()
end

-- The window's color picker cancels as the window closes, and a popup opened
-- from it can stay: they still write, no step is kept, a change is a barrier
-- (none for a picker's Cancel that takes back its whole opening).
local function WindowClosed()
    if applying or EllesmereUI._prebuilding then return false end
    local mf = _G.EllesmereUIFrame
    return mf and not mf:IsShown() and not SessionActive()
end

-- The slot a write belongs to, read BEFORE the setter runs (a rebuild
-- dresses the same frames for other slots); same walk as the Spec Overrides
-- attribution, a cog popup continues at its cog button (_owner). inPanel:
-- false for EUI windows outside the options panel. deep / reload: the row
-- cfg's undoDeep / undoReload. A cog popup closes on the first click into
-- its swatch's color picker and forgets its owner: the picker's writes keep
-- the owner it had when the picker opened (ShowColorPicker hook).
local pickPopup, pickOwner
local pickOpenedAt   -- GetTime() of the last picker opening
-- shallowCog: the write came through the row's cog popup and the row cfg
-- sets undoCogShallow (every cog slider writes one key whose getter falls
-- back to a constant), so a cog slider skips the deep copy per drag tick.
-- shallowColor: the row cfg sets undoColorShallow (its color swatches' own
-- accessors write one key each), so a color write in its slot is a plain
-- step, not a whole-profile diff per picker tick.
-- view: a control flagged _undoView only switches what the page shows (a
-- spec or element selector): its write is neither a step nor a barrier.
-- _undoSlot = { text, undoReload } names a hand-built slot that is its own
-- section header (a Window Skins card header): its section opens the jump
-- but is not shown (headerSlot), the text names the card.
-- card: the _undoCard of the slot's frame chain (a Window Skins card's key),
-- handed to the page's nav pre-hook by the undo jump.
local function SlotOf(frame)
    local label, section, inPanel, noUndo, deep, reload, shallowCog, bind, view, shallowColor, headerSlot, own, card, after
    local n, hops, viaCog = frame, 0, false
    while n and hops < 40 do
        if n._noUndo then noUndo = true end
        if card == nil and n._undoCard ~= nil then card = n._undoCard end
        -- A slot that keeps its own record of what a write changed (see
        -- _UndoBegin): its steps hold, undo and redo through it.
        if not own and n._undoRecord then own = n._undoRecord end
        if n._undoView then view = true end
        local cc = n._captureCfg
        -- A dual row half whose cfg is no setting (a label hosting a checkbox
        -- dropdown) still names its own slot, not the row's joined label.
        local half = not cc and not n._labelText and n._label and n._cfg
        if half and not (type(half.text) == "string" and half.text ~= "") then half = nil end
        if not label and (cc or n._labelText or half) then
            -- A slot with a swatch or cog promotes its cfg into a "multi" one; the row's own cfg is its first accessor.
            local own = cc and cc.accessors and cc.accessors[1] or cc
            if own and own.noUndo then noUndo = true end
            if own then
                deep, reload = own.undoDeep, own.undoReload
                -- A deep row's repaint after the restore (its setter painted the
                -- replay before the diff put the rest back).
                after = not viaCog and type(own.undoAfter) == "function" and own.undoAfter or nil
                shallowCog = viaCog and own.undoCogShallow and true or nil
                shallowColor = own.undoColorShallow and true or nil
            end
            label = bind and bind._undoLabel or cc and cc.text or n._labelText or half and half.text
            local row = n._isOptionRow and n or (n.GetParent and n:GetParent())
            local hdr = row and row._sectionHeader
            section = hdr and hdr._sectionName
        end
        local hs = not label and n._undoSlot
        if hs then
            label, reload, section, headerSlot = hs.text, hs.undoReload, n._sectionName, true
        end
        if n == _G.EllesmereUIFrame or n == EllesmereUI._colorPickerPopup then
            inPanel = true
        end
        local owner = n._euiOptionsPopup and (n._owner or (n == pickPopup and pickOwner))
        -- A module's own popup reused by several cogs (_undoOwner): its widgets
        -- forward to the cog that opened it last, so the step keeps that binding.
        if not owner and n._undoOwner then
            owner = n._undoOwner
            bind = bind or n
        end
        if owner and not label then viaCog = true end
        n = owner or (n.GetParent and n:GetParent()) or nil
        hops = hops + 1
    end
    return label, section, inPanel, noUndo, deep, reload, shallowCog, bind, view, shallowColor, headerSlot, own, card, after
end

-- A step from a reused module popup still fits only while that popup was not
-- opened from another cog (or the same cog dressed for another element) since.
-- A manager page's step fits only the manager it wrote to: the base and a
-- custom one take turns in the same tables (anyMgr: a step in neither).
local function LiveManager(page)
    local fn = EllesmereUI.SpecOverrides_LiveManager
    return fn and fn(page)
end
local function BindHolds(e)
    if not e.anyMgr and e.mgr ~= LiveManager(e.page) then return false end
    local p = e.bind
    return not p or (p._undoOwner == e.bindOwner and p._undoGen == e.bindGen)
end

local function ReadInto(t, get) Pack(t, get()) end

-------------------------------------------------------------------------------
--  Deep steps: a copy of the root before the write, diffed after it into
--  { tbl, key, old, new, path } entries (path: the keys from the root to tbl).
-------------------------------------------------------------------------------
local DeepCopy = EllesmereUI.Lite.DeepCopy

-- deep: true = the module's own profile (its Lite db), a function = that table.
local function RootOf(deep, module)
    if type(deep) == "function" then
        local ok, t = pcall(deep)
        return ok and type(t) == "table" and t or nil
    end
    local reg = EllesmereUI.Lite._dbRegistry
    for i = 1, #reg do
        local db = reg[i]
        if db.folder == module and type(db.profile) == "table" then return db.profile end
    end
end

-- Plain data equality (a table value compares by content). Here and in the
-- helpers below keys are read raw: a CDM spell entry falls through to its
-- bar's settings by metatable, which is no value of its own.
local function Eq(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for k, v in pairs(a) do
        if not Eq(v, rawget(b, k)) then return false end
    end
    for k in pairs(b) do
        if rawget(a, k) == nil then return false end
    end
    return true
end

-- A diff value as stored or written: tables as copies of their own.
local function Own(v)
    if type(v) == "table" then return DeepCopy(v) end
    return v
end

-- A diff-only step's copy of its root: map[copy table] = the live table it
-- was copied from, so the diff can tell a table that was replaced or moved
-- (a list entry deleted, the entries after it shifted up) from one edited in
-- place, and undo can put the very same tables back (option rows and older
-- steps hold them).
local function CopyMapped(t, map)
    local c = {}
    map[c] = t
    for k, v in pairs(t) do
        if type(v) == "table" then c[k] = CopyMapped(v, map) else c[k] = v end
    end
    return c
end

-- Records one changed key; returns the path of live (copied on first use).
local function AddDiff(out, byKey, live, k, sv, lv, stack, path)
    local m = byKey[live]
    local d = m and m[k]
    if d then d.new = lv; return path end
    if not path then
        path = { n = stack.n }
        for i = 1, stack.n do path[i] = stack[i] end
    end
    d = { tbl = live, key = k, old = sv, new = lv, path = path }
    out[#out + 1] = d
    if not m then m = {}; byKey[live] = m end
    m[k] = d
    return path
end

-- Records a key whose table object changed (identity entry): old / new are
-- the table objects themselves (or nil), oldC / newC copies of their contents
-- on each side; undo and redo write back what the step changed (SideValue).
local function AddIdent(out, byKey, live, k, oldObj, oldC, newObj, stack, path)
    local m = byKey[live]
    local d = m and m[k]
    if d then d.new = newObj; return path end
    if not path then
        path = { n = stack.n }
        for i = 1, stack.n do path[i] = stack[i] end
    end
    d = { tbl = live, key = k, old = oldObj, oldC = oldC, new = newObj, path = path, ident = true }
    out[#out + 1] = d
    if not m then m = {}; byKey[live] = m end
    m[k] = d
    return path
end

-- A table with only plain values inside (a color, a stored position): when
-- it comes, goes or replaces a value, it is one value itself, written back
-- as a copy. Rows read such tables through their key.
local function Leaf(t)
    for _, v in pairs(t) do
        if type(v) == "table" then return false end
    end
    return true
end

-- A color table: r, g, b and maybe a, nothing else.
local function IsColor(t)
    if type(t.r) ~= "number" or type(t.g) ~= "number" or type(t.b) ~= "number" then return false end
    for k in pairs(t) do
        if k ~= "r" and k ~= "g" and k ~= "b" and k ~= "a" then return false end
    end
    return true
end

-- Collects the changed keys of live against its copy snap into out. stack
-- holds the keys down to live; a path is copied only for a table with a
-- change. byKey: live table -> key -> entry (a merged slider step only
-- updates the new value). A subtable holding tables that came or went returns
-- false (the old table may still be held), unless wholeTables (the caller
-- replaces them whole: one entry keeps a copy of each side); a Leaf one is a
-- value. map (CopyMapped): a key whose table object changed, came or went is
-- one identity entry. wholeKeys: a table under one of these keys is always one
-- value, compared by content and never written into. colors (a Border Style
-- or a color step): a color table is one value too, whether the setters around
-- the step store a new one per write or write into the one there.
local function DiffInto(snap, live, stack, out, byKey, wholeTables, map, wholeKeys, colors)
    local path
    for k, lv in pairs(live) do
        local sv = snap[k]
        local tl, ts = type(lv) == "table", type(sv) == "table"
        local m = byKey[live]
        local held = m and m[k]
        if colors and tl and ts and IsColor(sv) and IsColor(lv) then
            if not Eq(sv, lv) then
                path = AddDiff(out, byKey, live, k, Own(sv), Own(lv), stack, path)
                byKey[live][k].color = true
            end
        elseif tl and ts and not (map and map[sv] ~= lv) and not (wholeKeys and wholeKeys[k]) then
            -- A value table an earlier write of the burst brought: its entry
            -- re-reads the whole table (CloseDiff), no entries inside it.
            if not (held and not held.ident) then
                local n = stack.n + 1
                stack[n], stack.n = k, n
                local ok = DiffInto(sv, lv, stack, out, byKey, wholeTables, map, wholeKeys, colors)
                stack[n], stack.n = nil, n - 1
                if not ok then return false end
            end
        elseif map and (tl or ts) then
            path = AddIdent(out, byKey, live, k, ts and map[sv] or nil, ts and sv or nil,
                tl and lv or nil, stack, path)
        elseif tl or ts then
            if not (wholeTables or ((not tl or Leaf(lv)) and (not ts or Leaf(sv)))) then return false end
            path = AddDiff(out, byKey, live, k, Own(sv), Own(lv), stack, path)
        elseif lv ~= sv then
            path = AddDiff(out, byKey, live, k, sv, lv, stack, path)
        end
    end
    for k, sv in pairs(snap) do
        if rawget(live, k) == nil then
            if type(sv) == "table" and map then
                path = AddIdent(out, byKey, live, k, map[sv], sv, nil, stack, path)
            else
                if type(sv) == "table" and not (wholeTables or Leaf(sv)) then return false end
                path = AddDiff(out, byKey, live, k, Own(sv), nil, stack, path)
            end
        end
    end
    return true
end

-- An entry's value on side ("old" / "new") still in place. An identity
-- entry needs the very table object; for strict transactional steps, nested
-- table contents are also verified so external in-place edits are never
-- silently overwritten. at (an import's step): the table now at the entry's
-- path; there the contents alone count, except for a list entry the import
-- added (a bar, an override entry): the same table is enough, as for an Add
-- by hand, or an older step would take an entry out from under it.
local function SideHolds(x, side, strict, at)
    local v = rawget(at or x.tbl, x.key)
    -- a value an import took out again, written back by the undo of a later
    -- change by hand (newToo: Compare Profiles)
    if side == "new" and v ~= nil and x.newToo ~= nil and Eq(v, x.newToo) then return true end
    if not x.ident then return Eq(v, x[side]) end
    if at then
        if v ~= nil and v == x[side] and x[side == "old" and "new" or "old"] == nil
            and type(x.key) == "number" and rawget(at, 1) ~= nil then return true end
        -- none on this side, but the module's refresh made its own again (a
        -- store it seeds): the other side's contents are no outside change
        if v ~= nil and x[side] == nil then return Eq(v, x[side == "old" and "newC" or "oldC"]) end
        return Eq(v, x[side == "old" and "oldC" or "newC"])
    end
    if v ~= x[side] then return false end
    if strict and v ~= nil then
        local expected = x[side == "old" and "oldC" or "newC"]
        return Eq(v, expected)
    end
    return true
end

-- The table at path below root, or nil when it is gone or was replaced.
local function Walk(root, path)
    local t = root
    for i = 1, path.n do
        t = type(t) == "table" and rawget(t, path[i]) or nil
    end
    return type(t) == "table" and t or nil
end

-- Every diff entry still in place and holding the value of side ("old" / "new").
-- A Border Style step holds while its row shows the style (Holds): the undo of
-- a size or color picked after it may leave the same value in another form (no
-- exact size as nil for false, a color with its alpha).
local function DiffHolds(e, side)
    local root = RootOf(e.deep, e.module)
    if root ~= e.root then return false end
    if e.strictTx then
        if e.validateSide then
            local okV, valid = pcall(e.validateSide, side, root)
            if not (okV and valid) then return false end
        end
    end
    local d = e.diff
    for i = 1, #d do
        local x = d[i]
        local t = Walk(root, x.path)
        if e.import then
            if not x.same and not (t and (e.style or SideHolds(x, side, true, t))) then return false end
        elseif t ~= x.tbl or not (e.style or SideHolds(x, side, e.strictTx)) then
            return false
        end
    end
    return true
end

-- The conditional override whose own value shows in a setting the step writes,
-- or nil. A step keeps the one it was made on (condGid): under another one, or
-- none, undo and redo would write one owner's value over the other's.
local function CondOwner(e)
    local shows = EllesmereUI.SpecOverrides_CondShows
    if not shows then return nil end
    local own, d = e.own, e.diff
    return shows(e.get, (own and own.writes or d) and function(t, k)
        if own then return own.writes(e.rec, t, k) end
        for i = 1, #d do
            local x = d[i]
            -- an import's entry: the table now at its path (WriteSide)
            if x.key == k and (x.tbl == t or e.import and Walk(e.root, x.path) == t) then return true end
        end
        return false
    end)
end

-- Makes live equal to target (both plain data tables).
local function SyncTo(live, target)
    for k, tv in pairs(target) do
        local lv = rawget(live, k)
        if type(tv) == "table" then
            if type(lv) == "table" then SyncTo(lv, tv) else live[k] = DeepCopy(tv) end
        elseif lv ~= tv then
            live[k] = tv
        end
    end
    for k in pairs(live) do
        if rawget(target, k) == nil then live[k] = nil end
    end
end

-- Makes the step's own change (from to to) in live; a value something else
-- changed since stays. A list's places belong together, as do a color's or a
-- position's parts: each is one value.
local function MergeTo(live, from, to)
    if Eq(live, from) then SyncTo(live, to); return end
    if rawget(from, 1) ~= nil or rawget(to, 1) ~= nil then return end
    for k, tv in pairs(to) do
        local fv, lv = rawget(from, k), rawget(live, k)
        if type(tv) == "table" and type(fv) == "table" and type(lv) == "table" then
            if Eq(lv, fv) or not (Leaf(fv) and Leaf(tv)) then MergeTo(lv, fv, tv) end
        elseif not Eq(fv, tv) and Eq(lv, fv) then
            live[k] = Own(tv)
        end
    end
    for k, fv in pairs(from) do
        if rawget(to, k) == nil and Eq(rawget(live, k), fv) then live[k] = nil end
    end
end

-- The value undo or redo writes for side: an identity entry's table object.
-- Only what the step itself changed inside it goes back (CloseDiff): a bar that
-- moved up in its list keeps what Unlock Mode or a later click gave it. A strict
-- step checked the contents (SideHolds) and puts them back whole.
local function SideValue(x, side, strict)
    if not x.ident then return Own(x[side]) end
    local o = x[side]
    if o then
        local from, to = x[side == "old" and "oldEnd" or "newStart"], x[side == "old" and "oldC" or "newC"]
        if strict then SyncTo(o, to) elseif from then MergeTo(o, from, to) end
    end
    return o
end

local function Trim()
    while #list > MAX_STEPS do table.remove(list, 1) end
end

-- A step no write merges into any more: its root copy and the diff lookup
-- that only merged writes use go.
local function DropCopy(e)
    e.snap, e.byKey, e.map = nil, nil, nil
end

-- A write the history cannot undo, so undo never jumps back over it.
local function PushBarrier()
    -- A write the history cannot follow: a cancelled prompt hands nothing back.
    pendingCancel = nil
    local top = list[#list]
    if not top or top.barrier then return end
    -- A burst under a barrier never merges again: its copy is not needed.
    DropCopy(top)
    list[#list + 1] = { barrier = true }
    Trim()
end

-- Undo check while dev mode is on (/euidev, its DEV MODE badge shows it):
-- names every write undo cannot follow; the table at the top says what to
-- use instead. A write that notifies nothing never gets here.
local UndoWarn, Checking, Seen
do
    local IsDev = EllesmereUI.IsDevModeActive
    function Checking() return IsDev() end
    local held, heldN, upFrame = {}, 0, nil   -- a drag's lines, printed on release
    local function Flush()
        upFrame:UnregisterEvent("GLOBAL_MOUSE_UP")
        for i = 1, heldN do EllesmereUI.PrintError(held[i]); held[i] = nil end
        heldN = 0
    end
    -- A control no row names: its first visible texts (a segmented control's
    -- button labels), at most three, at most three frames deep.
    local function Texts(f, out, depth)
        local regions = { f:GetRegions() }
        for i = 1, #regions do
            local r = regions[i]
            if #out >= 3 then return end
            if r:GetObjectType() == "FontString" and r:IsShown() then
                local t = r:GetText()
                if type(t) == "string" and not (isSecret and isSecret(t)) and t ~= "" then out[#out + 1] = t end
            end
        end
        if depth >= 3 then return end
        local kids = { f:GetChildren() }
        for i = 1, #kids do
            if #out >= 3 then return end
            Texts(kids[i], out, depth + 1)
        end
    end
    function UndoWarn(label, section, why, frame)
        if not Checking() then return end
        local where
        if label then
            where = section and (" (" .. tostring(section) .. ")") or ""
        else
            local out = {}
            if type(frame) == "table" and frame.GetRegions then Texts(frame, out, 0) end
            label = out[1] and table.concat(out, " / ") or "unnamed control"
            where = format(" on %s / %s", tostring(EllesmereUI:GetActiveModule()), tostring(EllesmereUI:GetActivePage()))
        end
        local line = format("Undo check: %q%s %s (see the top of EUI_Options_Undo.lua)", tostring(label), where, why)
        -- A drag (a slider) reports once, when the mouse button is released.
        if IsMouseButtonDown("LeftButton") then
            for i = 1, heldN do if held[i] == line then return end end
            heldN = heldN + 1
            held[heldN] = line
            if not upFrame then
                upFrame = CreateFrame("Frame")
                upFrame:SetScript("OnEvent", Flush)
            end
            upFrame:RegisterEvent("GLOBAL_MOUSE_UP")
            return
        end
        EllesmereUI.PrintError(line)
    end

    -- Silent writes: a click in the panel that changed saved data while no
    -- write of it reached undo (no _UndoBegin, no barrier, no undo/redo).
    -- Copies EllesmereUIDB at mouse down (the active profile, no backups or
    -- logs) and compares one frame after mouse up, when OnClick has run.
    -- Left out: the profiles (the active one is compared on its own), backups
    -- and logs, the panel's own UI state (hints as /euiresethint lists them,
    -- sidebar groups, search picks, tips) and profile management, which undo
    -- handles by clearing its history.
    local SKIP = { profiles = true, profileBackups = true, debugErrors = true, _anchorDebugLog = true,
        previewHintDismissed = true, unlockTipSeen = true, sidebarUnlockTipSeen = true,
        rfEyeHintSeen = true, bmIconHintDismissed = true, cdmButtonTipSeen = true,
        bagCategoryTipSeen = true, inlineCogTipSeen = true, cogSeen = true, appearanceNewSeen = true,
        npElementEditorTipSeen = true, compareTourSeen = true, compareMapTourSeen = true,
        sidebarCollapsed = true, searchPicks = true, patchDotPending = true,
        videoGuidesSeen = true, tutorialTipsSeen = true, profileOrder = true, specProfiles = true }
    local snap, snapGen, snapProfile, seen, watchFrame
    function Seen() seen = true end
    -- EllesmereUIDB as compared: its own keys, and the active profile under
    -- "profiles.<name>" (a copy when copy is set).
    local function View(copy)
        local db = _G.EllesmereUIDB
        if type(db) ~= "table" then return nil end
        local v = {}
        for k, x in pairs(db) do
            if not SKIP[k] then v[k] = (copy and type(x) == "table") and DeepCopy(x) or x end
        end
        local name = db.activeProfile or "Default"
        local p = type(db.profiles) == "table" and db.profiles[name]
        if type(p) == "table" then v["profiles." .. tostring(name)] = copy and DeepCopy(p) or p end
        return v
    end
    -- The path of the first key that differs, or nil.
    local function FirstDiff(a, b, path, depth)
        if a == b then return nil end
        if type(a) ~= "table" or type(b) ~= "table" then return path end
        if depth >= 8 then return (not Eq(a, b)) and path or nil end
        for k, x in pairs(a) do
            local p = FirstDiff(x, b[k], path .. "." .. tostring(k), depth + 1)
            if p then return p end
        end
        for k in pairs(b) do
            if a[k] == nil then return path .. "." .. tostring(k) end
        end
    end
    local function Compare()
        local s = snap
        snap = nil
        -- Not recording now: the click opened an override edit session (it
        -- writes the override values into the profile) or closed the panel.
        if not s or seen or gen ~= snapGen or not Checking() or not Recording() then return end
        -- A profile switch: undo clears its history for it on its own.
        local db = _G.EllesmereUIDB
        if type(db) ~= "table" or db.activeProfile ~= snapProfile then return end
        local path = FirstDiff(s, View(false), "EllesmereUIDB", 0)
        if not path then return end
        EllesmereUI.PrintError(format("Undo check: silent write on %s / %s: %s (no undo step, no _NotifySettingWrite; see the top of EUI_Options_Undo.lua)",
            tostring(EllesmereUI:GetActiveModule()), tostring(EllesmereUI:GetActivePage()), path))
    end
    local function OnMouse(_, event, button)
        if button ~= "LeftButton" then return end
        if event == "GLOBAL_MOUSE_DOWN" then
            snap = nil
            if not Recording() then return end
            -- Only a click on the panel or one of its popups, not on a noUndo slot.
            local foci = GetMouseFoci and GetMouseFoci()
            local f = foci and foci[1]
            if type(f) ~= "table" or not f.GetParent or (f.IsForbidden and f:IsForbidden()) then return end
            local _, _, inPanel, noUndo = SlotOf(f)
            if noUndo then return end
            -- A page dropdown's menu sits on UIParent: an options popup counts too.
            local n, hops = f, 0
            while not inPanel and n and hops < 40 do
                if n._euiOptionsPopup then inPanel = true end
                n, hops = n.GetParent and n:GetParent() or nil, hops + 1
            end
            if not inPanel then return end
            local db = _G.EllesmereUIDB
            snap, snapGen, seen = View(true), gen, false
            snapProfile = type(db) == "table" and db.activeProfile or nil
        elseif snap then
            C_Timer.After(0, Compare)
        end
    end
    -- Mouse events only while dev mode is on: each /euidev toggle (and login)
    -- calls UpdateDevModeIndicator.
    local function SyncWatch()
        if Checking() then
            if not watchFrame then
                watchFrame = CreateFrame("Frame")
                watchFrame:SetScript("OnEvent", OnMouse)
            end
            watchFrame:RegisterEvent("GLOBAL_MOUSE_DOWN")
            watchFrame:RegisterEvent("GLOBAL_MOUSE_UP")
        elseif watchFrame then
            watchFrame:UnregisterAllEvents()
            snap = nil
        end
    end
    SyncWatch()
    hooksecurefunc(EllesmereUI, "UpdateDevModeIndicator", SyncWatch)
end
-- Why a step ended blocked: a prompt or reload (the hooks below), or a write
-- the step could not replay.
local function BlockedWhy(e)
    if e.blockedBy == "prompt" then
        return "opened a prompt (undoReload / undoOwnStep, or noUndo if intended)"
    elseif e.blockedBy == "swatch" then
        return "left several swatches lit (no one swatch to click back)"
    elseif e.blockedBy == "outside" then
        return "changed nothing in its undo root (wrote outside it, or nothing)"
    end
    return "wrote something undo cannot replay (a table or secret value, a table added or removed: _UndoDo)"
end

-- The row highlight an undo or redo's jump put up lasts as long as its card
-- (the panel keeps a jump's highlight until the next page pass otherwise).
local navJump = false
local function DropNavHighlight()
    if not navJump then return end
    navJump = false
    -- Every jump highlight since the last page pass: one that came up after a
    -- quick second undo had already started belongs to this card too.
    local nh = EllesmereUI._navHighlights
    if nh then
        -- Only one still on its row: the panel hands a released highlight
        -- out again for another row.
        for i = 1, #nh do
            local hl = nh[i]
            if hl:GetParent() == hl._undoRow then hl:Hide() end
        end
        wipe(nh)
    end
end

-- Hides the result card; its redo would no longer fit what the page shows.
local function HideCard()
    DropNavHighlight()
    redoStep = nil
    if card then
        card._fade:Stop()
        card._glow:Stop()
        card:Hide()
    end
end

local function Wipe()
    wipe(list)
    gen = gen + 1
    cur, pendingCancel = nil, nil
    if redoStep then HideCard() end
    if UpdateButton then UpdateButton() end
end
EllesmereUI._UndoWipe = Wipe

-------------------------------------------------------------------------------
--  Views: a manager page (Player Aura Bars, Tracking Bars, Debuff and Buff
--  Manager) edits the element selected in its sidebar, and its rows read that
--  selection. Each step keeps the selection it was made on; undo and redo
--  select that element again before they replay, so a selection change keeps
--  the history and a step never lands on another element.
-------------------------------------------------------------------------------
local views = {}   -- "module::page" -> { tok, restore, name }, the last build's

local function ViewKey(mod, page)
    return mod and page and (mod .. "::" .. page) or nil
end

local function CurView()
    return views[ViewKey(EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage())]
end

-- The open page shows the selection of view record rec.
local function ViewShows(rec)
    local v = CurView()
    return v ~= nil and v.tok == rec.tok
end

-- Selects rec's element on the open page and rebuilds it; true when the
-- page then shows it (false: the element is gone).
local function ShowView(rec)
    if ViewShows(rec) then return true end
    local ok, err = pcall(rec.restore)
    if not ok then geterrorhandler()(err); return false end
    EllesmereUI:RefreshPage(true)
    return ViewShows(rec)
end

--- Called by a manager page's build, after its own selection checks.
--- tok: a string naming the selection (spec view and element). restore: sets
--- the page's selection back to this one (no rebuild). name: the element's
--- name, shown after a step's row name ("Icon Size (Procs)").
function EllesmereUI._UndoView(tok, restore, name)
    if EllesmereUI._prebuilding then return end
    local k = ViewKey(EllesmereUI._buildingModule or EllesmereUI:GetActiveModule(),
        EllesmereUI._buildingPage or EllesmereUI:GetActivePage())
    if k then views[k] = { tok = tok, restore = restore, name = name } end
end

-- What a write without a step starts from: its value (get) or a copy of its
-- root (deep), so _UndoInputEnd leaves a barrier only for a real change.
local function InputRecord(frame, get, deep)
    local t = { input = true, frame = frame, get = get }
    if get then
        t.before = {}
        if not pcall(ReadInto, t.before, get) then t.before = nil end
    elseif deep then
        t.deep, t.module = deep, EllesmereUI:GetActiveModule()
        t.root = RootOf(deep, t.module)
        t.before = t.root and DeepCopy(t.root)
    end
    return t
end

-- _UndoBegin's answer while the window is closed. As cur it holds the write's
-- own notice back until the compare: a color picker cancelled as the window
-- closes and a box committing its old value then write too. opening: the step
-- on top of the history, when this write is of the picker opening it holds.
local function ClosedRecord(frame, get, deep, opening)
    local top = list[#list]
    if not top or top.barrier or not WindowClosed() then return nil end
    local t = InputRecord(frame, get, deep)
    if not get and not t.root then return nil end
    t.t0, t.opening = GetTime(), opening
    cur = t
    return t
end

-- The repaint after undo or redo of a Border Style pick (its page is the open one).
local function RefreshModule()
    EllesmereUI.RunModuleRefresh(EllesmereUI:GetActiveModule())
end

--- Called by the widget factory before a setter runs. get/set: the caller's own  -- eui-style: allow comment-budget (API reference)
--- accessors (before any factory wrapper). kind: "toggle" | "slider" |
--- "dropdown" | "color" | "text" | "keybind" | "list" | "diff". fmt: slider step,
--- dropdown values or keybind formatter. group: a token that keeps several
--- writes in one step (one color picker opening). deep: overrides the row
--- cfg's undoDeep (true = the module profile, a function = that root table).
--- kind "list": get returns several values (a checklist's rows); fmt (a
--- function) reads the row's text, shown like a diff step's.
--- kind "diff" has no getter: the step is its diff alone, set (optional) is
--- called without arguments after undo or redo wrote the values back.
--- Returns the step to hand to _UndoEnd, or nil when this write is not recorded.
--- Fields a caller may set on the returned step before _UndoEnd:
---   quiet: a diff step that changed nothing in its root wrote nothing at all
---     (no barrier then; without it such a click wrote elsewhere: a barrier).
---   softRefresh: undo and redo only re-read the page instead of rebuilding
---     it (set redraws what it wrote; a full pass would close a module popup).
---   labelTag: shown in brackets after the row's name in the tooltip and card
---     (the label itself stays: the undo jump finds the row by it).
---   label: the step's name when its frame sits on no labelled row (a
---     module's own button); without a section it opens no jump.
---   keepKeys: { [key] = true } for a diff step: changes of those keys are
---     left out of it (an id counter that must never hand an id back).
---   wholeKeys: { [key] = true } for a diff step: the table under such a key
---     is one value (its setter stores a new table per write, so entries
---     inside it would not hold for the steps before).
---   import (with strictTx): Compare Profiles' step over several setters. No
---     diff step inside it takes it over (nested keeps their set, run after
---     the step's own), and it holds by path and contents, since setters and
---     the override harvest put new tables with the same values in place.
--- fallback (optional): an own record (see own below) for the step when
--- deep finds no root (a module without a profile, keys in EllesmereUIDB).
function EllesmereUI._UndoBegin(frame, get, set, kind, fmt, group, deep, fallback)
    -- A new write (recorded or not): a cancelled reload prompt can no longer
    -- hand its step back.
    pendingCancel = nil
    Seen()   -- the undo check: this click's write reached undo
    local ident = identNext
    identNext = false
    local diffOnly = kind == "diff"
    if not ((get and set) or (diffOnly and deep)) then return nil end
    if not Recording() then
        local top = list[#list]
        local opening = group and top and top.group == group and WindowClosed() and top or nil
        -- The gradient picker's keys may live outside its root, and it writes
        -- only real changes: no compare, its own notice leaves the barrier.
        if diffOnly and group then return opening and { input = true, opening = opening } end
        return ClosedRecord(frame, get, deep, opening)
    end
    local now = GetTime()
    -- A write from inside another write's setter belongs to that step. A step
    -- left over from a setter that raised (older t0) is simply replaced.
    -- Exception: a module's own diff step inside a menu pick (Add Text Slot)
    -- takes over the pick's step, whose getter cannot see those writes. The
    -- pick's step becomes current again when the diff step ends (so the menu's
    -- own write notice lands in it) and then ends without being recorded.
    local host
    if cur and cur.t0 == now then
        if cur.import and diffOnly and set then
            local n = cur.nested or {}
            cur.nested = n
            for i = 1, #n do if n[i] == set then return nil end end
            n[#n + 1] = set
        end
        if cur.import or not (diffOnly and cur.fresh) then return nil end
        host = cur
    end
    local label, section, inPanel, noUndo, cfgDeep, reload, shallowCog, bind, view, shallowColor, headerSlot, own, card, rowAfter = SlotOf(frame)
    if noUndo or view or not inPanel then return nil end
    -- own: the slot records what its writes change itself (several modules
    -- at once, Appearance): own.new() -> rec, own.open(rec) before the write,
    -- own.close(rec) -> true when it changed something, own.holds(rec, side),
    -- own.apply(rec, side); rec.mixed: the old side has no one value to name.
    -- own.writes(rec, tbl, key) (optional): whether the step wrote that key.
    -- The getter only names the values. No diff root then.
    if own then deep, cfgDeep = false, nil end
    -- A reused popup's forwarder resolved to the setter wired right now: that
    -- one keeps editing its own element, so the step needs no binding (keep:
    -- the popup keeps it for its highlight; a dropped one leaves its name).
    -- A diff step's resolver answers its after function alone.
    local tag
    if bind and bind._undoResolve then
        local g, s, keep = bind._undoResolve(set, get, diffOnly)
        if s and (g or diffOnly) then
            get, set = g, s
            if not keep then tag, bind = bind._undoTag, nil end
        end
    end
    if deep == nil and not (shallowCog and kind == "slider") and not (shallowColor and kind == "color") then
        deep = cfgDeep
    end
    local module = EllesmereUI:GetActiveModule()
    -- A Border Style pick (see the top): deep over the row's own root, else over
    -- the module's profile. A module without one keeps a plain step.
    local style = not own and kind == "dropdown" and type(fmt) == "table" and fmt._borderStyles
    local byList = style and not deep and RootOf(true, module) ~= nil
    if byList then deep = true end
    local root = deep and RootOf(deep, module)
    -- A deep row without its root: no step, its write becomes a barrier,
    -- unless the caller records the step itself then (fallback).
    if deep and not root then
        if not fallback then return nil end
        own, deep = fallback, false
    end
    local top = list[#list]
    local view = views[ViewKey(module, EllesmereUI:GetActivePage())]
    local e
    if (not diffOnly or group) and top and not top.barrier and top.bind == bind and BindHolds(top) and top.own == own
        and (top.view and top.view.new.tok) == (view and view.tok)
        and ((group and top.group == group)
        or (kind == "slider" and not group and top.set == set and top.t and now - top.t < SLIDER_MERGE)) then
        e = top
        -- A merged deep write diffs against the state right before it. The
        -- copy from the burst's first write is brought up to date in place
        -- (allocates only for what changed), not copied again per tick.
        if e.deep then
            if root ~= e.root then return nil end
            -- A picker opening (fromStart) keeps the copy from its first write
            -- and diffs every write against it (CloseDiff): a setter that puts
            -- a new color table per tick leaves no entry on a table now gone.
            if not (e.fromStart and e.snap) then
                e.fromStart = nil
                if e.snap then SyncTo(e.snap, root) else e.snap = DeepCopy(root) end
            end
        end
    else
        -- The burst of the step below is over: its copy is not needed any more.
        if top and top.snap then DropCopy(top) end
        local old = {}
        if get and not pcall(ReadInto, old, get) then return nil end
        e = { set = set, get = get, old = old, new = { n = 0 }, kind = kind, fmt = fmt,
              group = group, label = label, section = section, reload = reload,
              module = module, page = EllesmereUI:GetActivePage(),
              profile = EllesmereUI.GetActiveProfileName(), fresh = true }
        e.mgr = LiveManager(e.page)
        e.headerSlot, e.card, e.src = headerSlot, card, frame   -- src: names an unlabeled slot (undo check)
        if own then e.own, e.rec = own, own.new() end
        if bind then
            e.bind, e.bindOwner, e.bindGen = bind, bind._undoOwner, bind._undoGen
            e.frame = frame   -- highlighted inside the popup while it is open
            e.labelTag = bind._undoTag   -- the popup's name after the row's
        elseif tag then
            e.labelTag = tag
        end
        -- A manager page's selection: undo selects it again (see Views).
        if view then
            e.view = { old = view, new = view }
            if not e.labelTag then e.labelTag = view.name end
        end
        if deep then
            e.deep, e.root, e.diff = deep, root, {}
            -- A diff step's own set already runs after the restore.
            if not diffOnly then e.after = rowAfter or (style and RefreshModule) or nil end
            e.style, e.byList = style, byList
            -- A module action's step (or an input commit asking for it)
            -- tells moved or replaced tables apart (CopyMapped); other diff
            -- steps keep comparing them by content. A picker opening's diff
            -- step maps them too: its setters put a new color table per
            -- write, and undo must put the opening's table back (an older
            -- opening's step holds that one).
            if ident or (diffOnly and group) then
                e.map = {}
                e.snap = CopyMapped(root, e.map)
            else
                e.snap = DeepCopy(root)
            end
            e.fromStart = group ~= nil or nil
        end
        -- A diff-only step's fmt (optional) reads what the row shows (a
        -- checklist's summary): the change has no single value otherwise.
        if (diffOnly or kind == "list") and type(fmt) == "function" then
            local ok, s = pcall(fmt)
            e.oldText = ok and type(s) == "string" and s or nil
        end
    end
    e.gen, e.blocked, e.t0 = gen, nil, now
    if own then own.open(e.rec) end
    if host then
        host.taken = true
        DropCopy(host)
        e.host = host
    end
    cur = e
    return e
end

-- Diffs a deep step's copy against its root (merged into the diff a merged
-- slider step already has). false: a subtable holding tables came or went,
-- not replayable.
-- The copy stays on the step; the caller drops it when no write can merge.
local function CloseDiff(e)
    local snap = e.snap
    if not snap or RootOf(e.deep, e.module) ~= e.root then return false end
    -- The lookup lives as long as the copy; a step that merges again after
    -- it went (a redone picker step) builds it once from its diff.
    local d, byKey = e.diff, e.byKey
    if e.fromStart then
        -- Diffed anew against the opening's copy (see _UndoBegin).
        for i = #d, 1, -1 do d[i] = nil end
        byKey = {}
        e.byKey = byKey
    elseif not byKey then
        byKey = {}
        for i = 1, #d do
            local x = d[i]
            local m = byKey[x.tbl]
            if not m then m = {}; byKey[x.tbl] = m end
            m[x.key] = x
        end
        e.byKey = byKey
    end
    -- A diff-only step's caller (the visibility checklist) replaces its
    -- subtables whole, so a subtable coming or going is a value there; a
    -- swatch click sets or clears a color table the same way.
    local whole = e.kind == "diff" or e.kind == "swatch"
    if not DiffInto(snap, e.root, { n = 0 }, d, byKey, whole, e.map, e.wholeKeys,
        e.style or e.kind == "color") then return false end
    -- Re-read the new values; drop the paths that are back at their old
    -- value, and the keys the caller keeps out of the step (keepKeys: an id
    -- counter, never handed back).
    local keep = e.keepKeys
    for i = #d, 1, -1 do
        local x = d[i]
        if Walk(e.root, x.path) ~= x.tbl then return false end
        local back
        if x.ident then
            x.new = rawget(x.tbl, x.key)
            x.newC = Own(x.new)
            back = x.new == x.old and (x.new == nil or Eq(x.newC, x.oldC))
            -- An import's new table with the old values: no change, but undo
            -- puts the old one back (an older step may hold it).
            x.same = e.import and x.new ~= x.old and Eq(x.newC, x.oldC) or nil
        else
            x.new = Own(rawget(x.tbl, x.key))
            -- A value table that gained a table later in the burst is no value.
            if type(x.new) == "table" and not whole and not Leaf(x.new) then return false end
            back = Eq(x.new, x.old) or (keep and keep[x.key])
        end
        if back then
            table.remove(d, i)
            byKey[x.tbl][x.key] = nil
        end
    end
    -- Tables that moved, came or went: the contents on the step's other side,
    -- kept only where the step changed them (SideValue).
    if e.map and not e.strictTx then
        local start = {}
        for i = 1, #d do
            local x = d[i]
            if x.ident and x.old then start[x.old] = x.oldC end
        end
        for i = 1, #d do
            local x = d[i]
            if x.ident then
                local was = x.new and start[x.new]
                x.oldEnd = x.old and not Eq(x.old, x.oldC) and Own(x.old) or nil
                x.newStart = was and not Eq(was, x.newC) and was or nil
            end
        end
    end
    return true
end

-- Everything a picker opening's step changed is what it was before its first
-- write (CloseDiff, not Holds: a setter may put a new color table per write).
local function BackAtStart(e)
    if not BindHolds(e) then return false end
    if e.own then return e.own.holds(e.rec, "old") end
    if e.get and not (pcall(ReadInto, scratch, e.get) and Same(scratch, e.old) == true) then return false end
    return not e.deep or (CloseDiff(e) and not e.diff[1])
end

-- A diff that changed a value (not only swapped a table for an equal one).
local function Changed(d)
    for i = 1, #d do
        if not d[i].same then return true end
    end
    return false
end

function EllesmereUI._UndoEnd(e)
    if e and e.input then EllesmereUI._UndoInputEnd(e); return end
    if not e or cur ~= e then
        -- A step ended out of turn still lets go of its own record.
        if e and e.own then e.own.close(e.rec) end
        return
    end
    -- A pick's step a diff step took over: only a prompt it met still counts.
    if e.taken then
        if e.own then e.own.close(e.rec) end
        cur = nil
        if e.blocked and e.gen == gen then
            PushBarrier()
            UndoWarn(e.label, e.section, BlockedWhy(e), e.src)
        end
        UpdateButton()
        return
    end
    cur, e.host = e.host, nil
    local drop
    local changed = e.own and e.own.close(e.rec)
    if e.blocked or e.gen ~= gen then
        drop = true
        DropCopy(e)
    elseif e.own then
        drop = not changed
        if e.get then pcall(ReadInto, e.new, e.get) end
    else
        local same
        if e.get then
            if pcall(ReadInto, e.new, e.get) then same = Same(e.old, e.new) end
        else
            same = true
        end
        -- Not comparable (secret, table) or unreadable: a write undo cannot replay.
        if same == nil then
            e.blocked = true
            DropCopy(e)
            drop = true
        elseif e.kind == "swatch" and (same or e.old[1] == false or e.new[1] == false) then
            -- The same swatch still lit: nothing to replay (a click on the lit
            -- one opens the picker). Several lit on either side: no one swatch
            -- to click back, a write undo cannot replay.
            DropCopy(e)
            drop = true
            if not same then e.blocked, e.blockedBy = true, "swatch" end
        elseif e.deep then
            if not CloseDiff(e) then
                -- A step deep only by its list still undoes the style itself.
                if e.byList then e.deep, e.after = nil, nil else e.blocked = true end
                DropCopy(e)
                drop = e.blocked or same
            else
                -- Kept for the next write of the burst (slider, picker group).
                if not (e.group or e.kind == "slider") then DropCopy(e) end
                -- A deep step stays while any key it covers changed.
                drop = same and not Changed(e.diff)
                -- A diff-only click that changed nothing in its root wrote
                -- somewhere else: keep the barrier it had before. A quiet step
                -- (Apply to All) knows it writes only there: nothing changed.
                if drop and e.kind == "diff" and not e.quiet then e.blocked, e.blockedBy = true, "outside" end
            end
        else
            drop = same
        end
    end
    e.t = GetTime()
    -- The selection after the write (an add or delete selects another element).
    if not drop and e.view then
        local v = CurView()
        if v then e.view.new = v end
    end
    if not drop and e.oldText then
        local ok, s = pcall(e.fmt)
        e.newText = ok and type(s) == "string" and s or nil
    end
    if drop then
        if not e.fresh and list[#list] == e then list[#list] = nil end
        if e.blocked and e.gen == gen then
            PushBarrier()
            UndoWarn(e.label, e.section, BlockedWhy(e), e.src)
        end
    elseif e.fresh then
        e.fresh = nil
        e.condGid = CondOwner(e)
        list[#list + 1] = e
        Trim()
    end
    UpdateButton()
end

-- A setter that opens a confirmation or reload prompt has effects undo cannot
-- replay. A prompt without onConfirm only informs or offers the reload; the
-- write already happened, so it keeps the step on a row checked for it (deep,
-- or undoReload: a setter that writes its one key). A prompt opened while undo
-- or redo replays a setter means a reload is pending: the card then offers no redo.
local popupWhileApplying = false
-- Compare Profiles' Hold to Peek shows the other profile's page: undo and
-- redo wait (a jump away would keep that page).
local function Peeking()
    return EllesmereUI.ComparePeeking and EllesmereUI.ComparePeeking() or false
end
-- True while undo or redo replays a setter: a setter's own notice stands down then.
function EllesmereUI._UndoReplaying() return applying end
hooksecurefunc(EllesmereUI, "ShowConfirmPopup", function(_, opts)
    if applying then popupWhileApplying = true end
    if not cur then return end
    if (cur.deep or cur.reload) and type(opts) == "table" and opts.onConfirm == nil then return end
    -- A prompt whose confirm records its own step (opts.undoOwnStep): the
    -- click wrote nothing yet, its step ends empty.
    if type(opts) == "table" and opts.undoOwnStep then return end
    cur.blocked, cur.blockedBy = true, "prompt"
end)
hooksecurefunc(EllesmereUI, "RequestReload", function() if cur then cur.blocked, cur.blockedBy = true, "prompt" end end)

--- A write no step covers (text inputs, keybinds, segmented controls, checkbox
--- dropdowns, noUndo rows, module-own writes) becomes a barrier. Options writes
--- notify; the widgets that do not call this after their write. The factory
--- notifies before _UndoEnd, so a recorded write still has cur set here.
function EllesmereUI._UndoBarrier(frame)
    Seen()
    -- A step left over from a setter that raised (older t0) is no running write.
    if cur and cur.t0 ~= GetTime() then cur = nil end
    if cur or type(frame) ~= "table" or not (list[1] or Checking())
        or not (Recording() or WindowClosed()) then return end
    -- A cog swatch click notifies after its onClick; one that only opened the
    -- picker wrote nothing (the picker's writes are steps of their own).
    if pickOpenedAt == GetTime() then return end
    -- A cog swatch click recorded as a swatch step: its notify is that step.
    local top = list[#list]
    if top and top.kind == "swatch" and top.t == GetTime() then return end
    local label, section, inPanel, noUndo, _, _, _, _, view = SlotOf(frame)
    -- The closing window parks a manager page off it: a hidden frame of the
    -- options page pool is still an options row.
    if not inPanel and WindowClosed() and not frame:IsVisible() then
        inPanel = EllesmereUI._Pool.Managed(frame)
    end
    if inPanel and not view then
        -- The check names it even with no history yet (no barrier to push then).
        if not noUndo and Recording() then UndoWarn(label, section, "is no undo step", frame) end
        if list[1] then
            PushBarrier()
            UpdateButton()
        end
    end
end
hooksecurefunc(EllesmereUI, "_NotifySettingWrite", function(frame)
    -- With the window closed a notice alone proves no change (a cog box commits
    -- its old text as it closes): it counts only from an open popup or picker.
    if WindowClosed() and not (EllesmereUI.PopupShowing() or PickerOpen()) then return end
    EllesmereUI._UndoBarrier(frame)
end)

-------------------------------------------------------------------------------
--  Writes that notify no barrier of their own (edit boxes, keybinds, module
--  popups): a step when one can be recorded, else a barrier only when the
--  value really changed.
-------------------------------------------------------------------------------
--- Stamps holder with the page an edit starts on (an edit box's focus, a
--- module popup's opening). A commit landing after a page or module switch
--- (the box hides with focus) would carry the page it lands on.
function EllesmereUI._UndoStamp(holder)
    holder._undoMod, holder._undoPage = EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage()
end

--- Before the write: _UndoBegin(frame, get, set, kind, fmt, nil, deep), unless
--- holder (optional, stamped by _UndoStamp) was stamped on another page.
--- Without a step it keeps the value (get) or a copy of the root (deep, for
--- a diff write), so _UndoInputEnd notifies a barrier only for a real change.
--- Hand the result to _UndoInputEnd after the write (nil is fine).
--- ident: a write whose tables may move (a re-sort) or be replaced; undo
--- puts the same tables back, as for _UndoDoBegin.
function EllesmereUI._UndoInputBegin(holder, frame, get, set, kind, fmt, deep, ident)
    local moved = holder and (holder._undoMod ~= EllesmereUI:GetActiveModule()
        or holder._undoPage ~= EllesmereUI:GetActivePage())
    local u
    if not moved then
        identNext = ident and true or false
        u = EllesmereUI._UndoBegin(frame, get, set, kind, fmt, nil, deep)
        identNext = false
    end
    if u then return u end
    -- No history, or not recording: a barrier would not be kept anyway
    -- (the undo check still names the write).
    if not (list[1] or Checking()) or not (Recording() or WindowClosed()) then return nil end
    return InputRecord(frame, get, deep)
end

function EllesmereUI._UndoInputEnd(u)
    if not u then return end
    if not u.input then EllesmereUI._UndoEnd(u); return end
    if cur == u then cur = nil end
    -- A Cancel that took back its whole opening: no step and no barrier.
    local e = u.opening
    if e and list[#list] == e and BackAtStart(e) then
        list[#list] = nil
        UpdateButton()
        return
    end
    local changed
    if u.get then
        -- Unreadable or not comparable (secret, table): counts as changed.
        changed = not (u.before and pcall(ReadInto, scratch, u.get) and Same(scratch, u.before) == true)
    elseif u.deep then
        -- No root on either side (nothing to edit): nothing changed.
        changed = RootOf(u.deep, u.module) ~= u.root or (u.root and not Eq(u.root, u.before))
    end
    if changed then EllesmereUI._UndoBarrier(u.frame) end
end

--- One write as a step, or a barrier when it changed the value and no step
--- was recorded: fn(...) runs between the two.
function EllesmereUI._UndoWrite(frame, get, set, kind, fmt, fn, ...)
    local u = EllesmereUI._UndoInputBegin(nil, frame, get, set, kind, fmt)
    fn(...)
    EllesmereUI._UndoInputEnd(u)
end

--- A module's own action (add, delete, copy, rename, a tile toggle) as one
--- diff step over root deep (true or a function returning it); fn() writes
--- only there, so one that changed nothing adds no barrier. frame: on the
--- page, never a popup's. label / tag: the step's name and element (tag nil:
--- the selected element, false: none). after: runs after undo/redo wrote
--- back. keep: { [key] = true }, keys left out (id counters). Undo puts back
--- the very tables the action removed or moved. _UndoDoBegin: the same
--- without fn, returns the step for _UndoEnd (nil is fine). fallback: as
--- _UndoBegin's. settle(side) (optional) runs once undo ("old") or redo ("new")
--- wrote the values, before after: what it writes into the root stays.
function EllesmereUI._UndoDoBegin(frame, label, tag, deep, after, keep, fallback)
    identNext = true
    local u = EllesmereUI._UndoBegin(frame, nil, after, "diff", nil, nil, deep, fallback)
    identNext = false
    if u then
        if label then u.label = label end
        if tag ~= nil then u.labelTag = tag or nil end
        u.quiet, u.keepKeys = true, keep
        -- Window closed: its own frame, the page's may be parked off it by now.
        if u.input then u.frame = _G.EllesmereUIFrame end
    end
    return u
end

function EllesmereUI._UndoDo(frame, label, tag, deep, after, fn, keep, settle)
    local u = EllesmereUI._UndoDoBegin(frame, label, tag, deep, after, keep)
    if u then u.settle = settle end
    fn()
    if u then EllesmereUI._UndoEnd(u) end
end

-- Restores a live table to its CopyMapped snapshot while preserving original
-- subtable object references recorded in map.
local function RestoreMapped(live, snap, map)
    for k, sv in pairs(snap) do
        if type(sv) == "table" then
            local orig = map and map[sv] or nil
            if orig then
                RestoreMapped(orig, sv, map)
                live[k] = orig
            else
                if type(live[k]) == "table" then SyncTo(live[k], sv) else live[k] = DeepCopy(sv) end
            end
        elseif live[k] ~= sv then
            live[k] = sv
        end
    end
    for k in pairs(live) do
        if snap[k] == nil then live[k] = nil end
    end
end

--- Atomic transactional commit over root deep: guarantees that profile write
--- and global Undo step registration succeed or fail together.
--- Returns: ok, status ("committed"|"noop"|"not_recording"|"write_error"|
---   "blocked"|"registration_failed"), stepOrErr
--- opts: keep, validateSide(side, root) (false refuses that side's undo or redo),
---   softRefresh (as _UndoDoBegin's).
function EllesmereUI._UndoCommitTransaction(frame, label, tag, deep, after, writeFn, opts)
    if type(writeFn) ~= "function" then return false, "write_error", "missing writeFn" end
    local u = Recording() and EllesmereUI._UndoDoBegin(frame, label, tag, deep, after, opts and opts.keep)
    if not u or not u.root or not u.snap then
        return false, "not_recording"
    end
    u.strictTx = true
    if opts then
        u.validateSide = opts.validateSide
        u.softRefresh = opts.softRefresh
    end
    local root, snap, map = u.root, u.snap, u.map
    local prevLen = #list
    local prevEntries = {}
    for i = 1, prevLen do prevEntries[i] = list[i] end
    local prevPending = pendingCancel
    local prevGen = gen

    local function RollbackHistory()
        if cur == u then
            cur, u.host = u.host, nil
        end
        DropCopy(u)
        if gen == prevGen then
            for i = #list, 1, -1 do list[i] = nil end
            for i = 1, prevLen do list[i] = prevEntries[i] end
            pendingCancel = prevPending
        end
        UpdateButton()
    end

    local okW, errW = pcall(writeFn, root)
    if not okW then
        RestoreMapped(root, snap, map)
        RollbackHistory()
        return false, "write_error", errW
    end
    if Eq(root, snap) then
        -- No-op: zero changes made, zero global entry created.
        RollbackHistory()
        return true, "noop"
    end
    EllesmereUI._UndoEnd(u)
    local registered = (list[#list] == u) and (not u.blocked) and (u.diff ~= nil) and (u.diff[1] ~= nil)
    if not registered then
        local reason = u.blocked and "blocked" or "registration_failed"
        RestoreMapped(root, snap, map)
        RollbackHistory()
        return false, reason
    end
    return true, "committed", u
end

--- A page's action wrapper: returns Step(label, tag, fn), which returns fn
--- wrapped in an _UndoDo step. frameFn() returns the page frame the step
--- belongs to (nil: the page is not built, fn runs unrecorded; with the
--- window closed a change still leaves its barrier).
function EllesmereUI._UndoAction(frameFn, deep, after, keep)
    return function(label, tag, fn)
        return function(...)
            local frame = frameFn()
            if not frame and not WindowClosed() then return fn(...) end
            local n, a = select("#", ...), { ... }
            EllesmereUI._UndoDo(frame, label, tag, deep, after, function() fn(unpack(a, 1, n)) end, keep)
        end
    end
end

--- A root function for a store whose deletes also re-key or prune Unlock
--- Mode links (anchors, size matches, account-wide): one table for the
--- session (a step keeps its identity) over main() and those stores. A store
--- not there yet is created empty, so none comes or goes inside a step.
local UNLOCK_STORES = { "unlockAnchors", "unlockWidthMatch", "unlockHeightMatch",
    "unlockWidthMatchExtra", "unlockHeightMatchExtra" }
function EllesmereUI._UndoUnlockRoot(main)
    local root = {}
    return function()
        local m = main()
        local db = _G.EllesmereUIDB
        if type(m) ~= "table" or type(db) ~= "table" then return nil end
        root.main = m
        for i = 1, #UNLOCK_STORES do
            local k = UNLOCK_STORES[i]
            if type(db[k]) ~= "table" then db[k] = {} end
            root[k] = db[k]
        end
        return root
    end
end

-- The options popup (cog) the picker opened from, and its owner at that time.
local function OnPickerOpen(_, _, anchor)
    pickPopup, pickOwner, pickOpenedAt = nil, nil, GetTime()
    local n, hops = anchor, 0
    while n and hops < 40 do
        if n._euiOptionsPopup then
            pickPopup, pickOwner = n, n._owner
            return
        end
        n = n.GetParent and n:GetParent() or nil
        hops = hops + 1
    end
end
-- ShowColorPicker comes from the widgets' deferred init, which runs after this
-- file loads (EnsureLoaded runs the inits in order, this one after the widgets').
local function HookPicker()
    if EllesmereUI.ShowColorPicker then hooksecurefunc(EllesmereUI, "ShowColorPicker", OnPickerOpen) end
end
if EllesmereUI.ShowColorPicker then
    HookPicker()
elseif EllesmereUI._deferredInits then
    EllesmereUI._deferredInits[#EllesmereUI._deferredInits + 1] = HookPicker
end

-------------------------------------------------------------------------------
--  Swatch steps: a multiSwatch group (Rows, BuildInlineSwatches, cog rows)
--  whose swatches carry refreshAlpha (1 lit, 0.3 dim) and their own onClick.
-------------------------------------------------------------------------------
-- The group's gradient entry a sibling click turns off (EllesmereUI.GradientOf),
-- nil while it is disabled: GradientSibling then leaves it alone too.
local function GradientIn(swatches)
    local g = EllesmereUI.GradientOf and EllesmereUI.GradientOf(swatches)
    if not g then return nil end
    local d = g.disabled
    if type(d) == "function" then d = d() end
    if d then return nil end
    return g
end

-- The lit swatch of a group: its index, 0 when none is lit, false when
-- several are (no single swatch a click could bring back).
local function LitSwatch(swatches)
    -- A gradient that is on is the row's color: the siblings are dimmed
    -- under it whatever their own mode, so it alone counts as lit.
    local g = GradientIn(swatches)
    if g and g.gradientPicker.enabled() then
        for i = 1, #swatches do
            if swatches[i] == g then return i end
        end
    end
    -- A disabled gradient colors nothing, whatever its own switch says: not lit.
    local off = not g and EllesmereUI.GradientOf and EllesmereUI.GradientOf(swatches) or nil
    local lit = 0
    for i = 1, #swatches do
        local ra = swatches[i] ~= off and swatches[i].refreshAlpha
        local a = ra and ra()
        if type(a) == "number" and a > 0.65 then
            if lit ~= 0 then return false end
            lit = i
        end
    end
    return lit
end

-- What a replayed onClick gets as self: it opens no picker, and no pooled
-- frame that a rebuild may have dressed for another row is touched.
local function Noop() end
local REPLAY_SELF = { _eabOrigClick = Noop }

-- Undo and redo click swatch i, the one lit on that side. 0 (none lit): the
-- lit one is clicked, which switches a toggle swatch off; a click on a lit
-- mode swatch changes nothing, and Apply then finds the side not reached.
-- A gradient in the group is set first, as the real click left it: on for
-- its own index, off for any other (GradientSibling turns it off).
local function ClickSwatch(swatches, i)
    local g = GradientIn(swatches)
    if g then
        local on = i ~= 0 and swatches[i] == g
        local gp = g.gradientPicker
        if (gp.enabled() and true or false) ~= on then gp.setEnabled(on) end
        if on then return end
        -- The real click on a sibling already lit only turned the gradient off.
        if i ~= 0 and LitSwatch(swatches) == i then return end
    end
    if i == 0 then i = LitSwatch(swatches) end
    local sc = i and swatches[i]
    if sc and sc.onClick then sc.onClick(REPLAY_SELF) end
end

-- Re-applies the module after the diff put back a value the replayed click
-- had dropped (a custom color a mode click cleared): the lit swatch's own
-- color setter, the one its picker uses, with the color it holds again.
local function ReapplySwatch(sc)
    sc.setValue(sc.getValue())
end

--- The click handler for swatches[i]: runs its own onClick inside a swatch
--- step. frame: the swatch's parent (the slot the step names). The step also
--- diffs the module profile (when the module has one), so undo can put back
--- what the replayed click leaves out (see Apply). run (optional): what the
--- real click runs in place of the onClick (a gradient sibling's wrapper).
function EllesmereUI._UndoSwatchClick(frame, swatches, i, run)
    local onClick = run or swatches[i].onClick
    -- Per call, no cache: a weak-keyed cache whose values close over the key
    -- never lets the key go in Lua 5.1 (no ephemerons).
    local function get() return LitSwatch(swatches) end
    local function set(j) ClickSwatch(swatches, j) end
    return function(self, ...)
        local u
        if Recording() then
            local deep = RootOf(true, EllesmereUI:GetActiveModule()) and true or false
            u = EllesmereUI._UndoBegin(frame, get, set, "swatch", swatches, nil, deep)
        end
        onClick(self, ...)
        if u then EllesmereUI._UndoEnd(u) end
    end
end

-- Data replaced wholesale: steps would replay onto other values.
for _, name in ipairs({ "SwitchProfile", "ApplyProfileData", "SpecOverrides_OnSpecChanged" }) do
    if EllesmereUI[name] then hooksecurefunc(EllesmereUI, name, Wipe) end
end
-- A deep link that pre-selects a unit, bar or type (search, Unlock Mode, What's New):
-- the target page's view selects a step's element again before undo replays it.
-- A link that did not land (page refused, e.g. during an override session), or
-- one that landed on a page with no view (a plugin's selector page), still
-- clears: its pre-select changed a selection no step can select back.
hooksecurefunc(EllesmereUI, "NavigateToElementSettings", function(_, m, p, s, preSelectFn)
    if not preSelectFn or InCombatLockdown() then return end
    m, p = EllesmereUI._ResolveMovedPage(m, p, s)
    if EllesmereUI:GetActiveModule() ~= m or EllesmereUI:GetActivePage() ~= p
        or not views[ViewKey(m, p)] then Wipe() end
end)

-------------------------------------------------------------------------------
--  Text
-------------------------------------------------------------------------------
local GREY, GREEN = "|cff8c8c8c", "|cff0cd29f"
-- Icons tinted grey, so the source stays ASCII. The y offsets (negative = down)
-- seat them on the text's middle. ARROW between two values, SEP (the suite's
-- chevron, cropped to the glyph) between module and section.
local ARROW = "|T" .. EllesmereUI.MEDIA_PATH .. "icons\\eui-arrow-long-right.png:11:11:0:-4:20:20:0:20:0:20:140:140:140|t"
local SEP = " |T" .. EllesmereUI.MEDIA_PATH .. "icons\\right-arrow.png:7:5:0:-5:20:20:3:17:0:20:140:140:140|t "

local function Crumb(e)
    local parts = {}
    local title = e.module and EllesmereUI:GetModuleTitle(e.module)
    if title then parts[#parts + 1] = L(title) end
    if e.section and not e.headerSlot then parts[#parts + 1] = L(e.section) end
    return table.concat(parts, SEP)
end

local function ValueText(e, t)
    local v, k = t[1], e.kind
    if k == "toggle" then return v and EllesmereUI.L("On") or EllesmereUI.L("Off") end
    if k == "color" then
        local r, g, b = t[1], t[2], t[3]
        if type(r) == "number" and type(g) == "number" and type(b) == "number" then
            return format("#%02X%02X%02X", floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5))
        end
    elseif k == "slider" and type(v) == "number" then
        local step, dec = e.fmt, 0
        if type(step) == "number" and step > 0 and step < 1 then
            dec = math.min(3, math.ceil(-math.log10(step) - 1e-9))
        end
        return format("%." .. dec .. "f", v)
    elseif k == "dropdown" then
        local vals = e.fmt
        if type(vals) == "function" then
            local ok, r = pcall(vals)
            vals = ok and r or nil
        end
        local s = type(vals) == "table" and vals[v] or nil
        if type(s) == "table" then s = s.text end
        if type(s) == "string" then return L(s) end
    elseif k == "keybind" then
        if v == nil or v == "" then return EllesmereUI.L("Not Bound") end
        if type(e.fmt) == "function" then
            local ok, s = pcall(e.fmt, v)
            if ok and type(s) == "string" then return s end
        end
    elseif k == "text" then
        return "\"" .. tostring(v or "") .. "\""
    end
    return tostring(v)
end

-- The row's label; without one, module > section stands in for it. A toggle
-- step with a string fmt is one entry of a checkbox list: "Row: Entry".
local function RowName(e)
    local name = e.label and L(e.label) or Crumb(e)
    if e.labelTag then name = name .. " (" .. e.labelTag .. ")" end
    if e.kind == "toggle" and type(e.fmt) == "string" then
        name = name .. ": " .. L(e.fmt)
    end
    return name
end

-- Holds the values of side ("old" / "new"): the getter's and, for a deep
-- step, every key of its diff. An equal value of another owner is not the
-- step's (CondOwner).
local function Holds(e, side)
    if not BindHolds(e) then return false end
    if e.own then
        if not e.own.holds(e.rec, side) then return false end
    else
        if e.get and not (pcall(ReadInto, scratch, e.get) and Same(scratch, e[side]) == true) then return false end
        if e.deep and not DiffHolds(e, side) then return false end
    end
    return CondOwner(e) == e.condGid
end

-- Still holds the value the step wrote (nothing else changed it since).
local function Current(e) return Holds(e, "new") end

-- The step a click would undo. One on the open page that was changed
-- elsewhere is skipped (an import's is not: its click says so); one on
-- another page is checked once its page is open.
local function NextShown()
    local mod, page = EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage()
    for i = #list, 1, -1 do
        local e = list[i]
        -- A step of another selection is checked once that one is open.
        if e.barrier or e.import or e.module ~= mod or e.page ~= page or (e.view and not ViewShows(e.view.new))
            or Current(e) then return e end
    end
end

-- A diff-only step's shown text for side t (e.old / e.new), when both sides
-- have one and they differ; nil otherwise.
local DIFF_TEXT_MAX = 40   -- characters; a longer summary would stretch the card
local function DiffText(e, t)
    local a, b = e.oldText, e.newText
    if not (a and b) or a == b then return nil end
    if strlenutf8(a) > DIFF_TEXT_MAX or strlenutf8(b) > DIFF_TEXT_MAX then return nil end
    return t == e.old and a or b
end

-- A swatch step's side t as its lit swatch's name (its tooltip up to the
-- first full stop), or nil (none lit, no tooltip, too long).
local function SwatchName(e, t)
    local sc = type(t[1]) == "number" and e.fmt[t[1]]
    local s = sc and sc.tooltip
    if type(s) ~= "string" then return nil end
    s = L(s)
    s = s:match("^(.-)%.%s") or s:match("^(.-)%.$") or s
    if s == "" or strlenutf8(s) > DIFF_TEXT_MAX then return nil end
    return s
end

local function Change(e, from, to)
    -- A diff-only step shows the row's text, or only its name without one;
    -- a swatch step the names of the swatches lit.
    local mixed = e.rec and e.rec.mixed
    if e.kind == "diff" or e.kind == "list" or e.kind == "swatch" or mixed then
        local Text = e.kind == "swatch" and not mixed and SwatchName or DiffText
        local a, b = Text(e, from), Text(e, to)
        if not (a and b) then return RowName(e) end
        return RowName(e) .. "   " .. GREY .. a .. "|r " .. ARROW .. " " .. GREEN .. b .. "|r"
    end
    return RowName(e) .. "   " .. GREY .. ValueText(e, from) .. "|r " .. ARROW .. " " .. GREEN .. ValueText(e, to) .. "|r"
end

-- The hover text: the row and its change (now, then what the click brings
-- back) and where it sits. What a click does is the smaller footer below.
local function TipText()
    if SessionActive() then return EllesmereUI.L("Undo is off while editing overrides.") end
    local e = NextShown()
    if not e then return EllesmereUI.L("Nothing to undo") end
    if e.barrier then return EllesmereUI.L("The last change can't be undone.") end
    -- Where the row sits, without the row itself (it leads the line).
    local where = e.label and Crumb(e) or ""
    if where == "" then return Change(e, e.new, e.old) end
    return Change(e, e.new, e.old) .. "\n" .. GREY .. where .. "|r"
end

local function HintText()
    if SessionActive() then return nil end
    local e = NextShown()
    if not e then return nil end
    local on = EllesmereUI.OptionsShortcutOn("undo")
    if e.barrier then
        return on and EllesmereUI.L("Click or Ctrl+Z to skip it") or EllesmereUI.L("Click to skip it")
    end
    return on and EllesmereUI.L("Click or Ctrl+Z to undo") or EllesmereUI.L("Click to undo")
end
local TIP_OPTS = { footer = HintText }

-- The result of a click, in the content's top right corner under the module
-- search, on the open dropdown menu's background. It fades out and, after an
-- undo, a click on it redoes that step.
local Redo
local CARD_PAD, CARD_STRIPE = 10, 2
local function MakeCard()
    card = CreateFrame("Button", nil, btn:GetParent())
    card:SetFrameStrata("TOOLTIP")
    card._brd = EllesmereUI.MakeRoundedCard(card, 0.2, EllesmereUI.DD_BG_HA, nil,
        EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B)
    -- A muted stripe on the left edge marks the result (green done, grey not),
    -- clipped to the rounded outline like a settings card's side strip.
    card._stripe = card:CreateTexture(nil, "ARTWORK")
    PP.Point(card._stripe, "TOPLEFT", card, "TOPLEFT", 1, -1)
    PP.Point(card._stripe, "BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
    PP.Width(card._stripe, CARD_STRIPE)
    card._brd:Clip(card._stripe)
    -- One short green glow when the card changes, so a new result is noticed.
    local glow = card:CreateTexture(nil, "BORDER")
    glow:SetAllPoints()
    glow:SetColorTexture(0.35, 0.75, 0.64, 1)
    glow:SetAlpha(0)
    card._brd:Clip(glow)
    local ga = glow:CreateAnimationGroup()
    local up = ga:CreateAnimation("Alpha")
    up:SetFromAlpha(0)
    up:SetToAlpha(0.25)
    up:SetDuration(0.12)
    up:SetOrder(1)
    local down = ga:CreateAnimation("Alpha")
    down:SetFromAlpha(0.25)
    down:SetToAlpha(0)
    down:SetDuration(0.45)
    down:SetSmoothing("IN")
    down:SetOrder(2)
    ga:SetScript("OnFinished", function() glow:SetAlpha(0) end)
    card._glow = ga
    card._l1 = EllesmereUI.MakeFont(card, 12, nil, 1, 1, 1, 0.9)
    card._l1:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD + CARD_STRIPE, -CARD_PAD)
    card._hint = EllesmereUI.MakeFont(card, 10, nil, 0.55, 0.55, 0.55)
    card._hint:SetPoint("TOPLEFT", card._l1, "BOTTOMLEFT", 0, -4)
    local fade = card:CreateAnimationGroup()
    local a = fade:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(0)
    a:SetStartDelay(3)
    a:SetDuration(0.4)
    fade:SetScript("OnFinished", function()
        HideCard()
        if btn:IsVisible() and btn:IsMouseOver() then
            EllesmereUI.ShowWidgetTooltip(btn, TipText, TIP_OPTS)
        end
    end)
    card._fade = fade
    -- A result stays while the mouse is on it, so it can be clicked.
    card:SetScript("OnEnter", function(self) self._fade:Stop(); self:SetAlpha(1) end)
    card:SetScript("OnLeave", function(self) self._fade:Play() end)
    card:SetScript("OnClick", function(self)
        if EditorActive() or PickerOpen() then return end
        local s = redoStep
        HideCard()
        if s then Redo(s) end
    end)
end

-- text: one line; hint: the small grey line under it (or nil).
-- result: true colors the stripe green, false grey. glow: one short flash,
-- also given whenever the card already shows (a new text is easy to miss).
local function ShowCard(text, hint, result, step, glow)
    if not (btn and btn:IsVisible()) then return end
    if not card then MakeCard() end
    if card:IsShown() then glow = true end
    redoStep = step
    if result then
        card._stripe:SetColorTexture(0.35, 0.75, 0.64, 1)
    else
        card._stripe:SetColorTexture(0.55, 0.55, 0.55, 1)
    end
    card._l1:SetText(text)
    card._hint:SetText(hint or "")
    card._hint:SetShown(hint ~= nil)
    card:ClearAllPoints()
    local sf = btn:GetParent()._searchFrame
    PP.Point(card, "TOPRIGHT", sf or btn, "BOTTOMRIGHT", 0, -8)
    card:EnableMouse(step ~= nil)
    card._fade:Stop()
    card:SetAlpha(1)
    card:Show()
    -- Measured once shown: font geometry is wrong on a hidden frame.
    local textW = card._l1:GetStringWidth()
    local h = card._l1:GetStringHeight()
    if hint then
        textW = math.max(textW, card._hint:GetStringWidth())
        h = h + 4 + card._hint:GetStringHeight()
    end
    PP.Size(card, math.ceil(textW) + CARD_PAD * 2 + CARD_STRIPE + 2, math.ceil(h) + CARD_PAD * 2)
    card._brd:Fit()
    card._glow:Stop()
    if glow then card._glow:Play() end
    -- A clickable card under the cursor stays until the mouse leaves it.
    if not (step and card:IsMouseOver()) then card._fade:Play() end
    -- The hover tooltip names the next step now.
    if btn:IsMouseOver() then EllesmereUI.ShowWidgetTooltip(btn, TipText, TIP_OPTS) end
end

local function Notice(text, done)
    ShowCard(text, nil, done)
end

-- "<row> back to <value>": what the click on the button or the card set.
local function BackTo(e, t)
    local mixed = e.rec and e.rec.mixed and t == e.old
    if e.kind == "diff" or e.kind == "list" or e.kind == "swatch" or mixed then
        local s = (e.kind == "swatch" and not mixed and SwatchName or DiffText)(e, t)
        if s then return EllesmereUI.Lf("%1$s back to %2$s", RowName(e), s) end
        if t == e.old then return EllesmereUI.Lf("%1$s: change undone", RowName(e)) end
        return EllesmereUI.Lf("%1$s: change redone", RowName(e))
    end
    return EllesmereUI.Lf("%1$s back to %2$s", RowName(e), ValueText(e, t))
end

-- Opens a page also where Compare Profiles locks it (_navForced), then draws
-- the locks that jump lifted again.
local function ForcePage(module, page)
    EllesmereUI._navForced = true
    local ok, err = pcall(function()
        EllesmereUI:SelectModule(module)
        if page then EllesmereUI:SelectPage(page) end
    end)
    EllesmereUI._navForced = nil
    if not ok then geterrorhandler()(err) end
    if EllesmereUI.ProfileCompareActive and EllesmereUI.ProfileCompareActive() then EllesmereUI.RefreshCompareLocks() end
end

-- Opens the step's own page: a setter may read the open tab (Raid Frames party/raid).
-- A step whose page does not open is dropped, and an older one undone in its place.
local function OnPage(e)
    if e.module and (e.module ~= EllesmereUI:GetActiveModule() or e.page ~= EllesmereUI:GetActivePage()) then
        ForcePage(e.module, e.page)
    end
    return EllesmereUI:GetActiveModule() == e.module and EllesmereUI:GetActivePage() == e.page
end

-- OnPage, then the step's selection rec (a view record, or nil). A page not
-- open yet gets the selection before it is built, so one build has it.
-- Returns onPage and whether the page shows rec's element (true without rec).
local function OpenStep(e, rec)
    if rec and (e.module ~= EllesmereUI:GetActiveModule() or e.page ~= EllesmereUI:GetActivePage()) then
        local ok, err = pcall(rec.restore)
        if not ok then geterrorhandler()(err) end
    end
    if not OnPage(e) then return false, false end
    return true, not rec or ShowView(rec)
end

-- The way back to the page a click started on, and to the selection it showed
-- there (a manager page). Navigates first: entering a page may reset its view
-- (WoW Forever's Buff Manager lands on All Specs), then selects what it showed.
local function WayBack()
    local startMod, startPage = EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage()
    local startView = views[ViewKey(startMod, startPage)]
    return function()
        if startMod and (startMod ~= EllesmereUI:GetActiveModule() or startPage ~= EllesmereUI:GetActivePage()) then
            -- (a page built a frame later has not said yet what it shows)
            if startView then views[ViewKey(startMod, startPage)] = nil end
            ForcePage(startMod, startPage)
        end
        if startView and EllesmereUI:GetActiveModule() == startMod and EllesmereUI:GetActivePage() == startPage then
            ShowView(startView)
        end
    end
end

-- Compare Profiles imports into the base Buff / Debuff Manager. Once it is
-- closed a custom one is live in the same tables: the base one takes its place
-- while fn undoes or redoes such a step, then the custom one again, on the page
-- the click started on (back): the step's own page shows the custom one and
-- opens its editing session, which holds redo back.
local baseHeld = false
local function NeedsBase(e)
    return e.import and not baseHeld and e.mgr == nil and LiveManager(e.page) ~= nil
end
-- An error in a repaint cut the switch off: the values are swapped, the pointer
-- to the manager they belong to is not. The switch banked both sides before, so
-- the custom one is painted from its store; banking now would mix them up.
local function OwnedAgain()
    EllesmereUI._soBaseManagers = nil
    local bm = pcall(EllesmereUI.SpecOverrides_ApplyBm, nil, true)
    local dm = pcall(EllesmereUI.SpecOverrides_ApplyDm, nil, true)
    EllesmereUI._soBaseManagers = true
    return bm and dm
end
local function WithBase(back, fn, e)
    local Base = EllesmereUI.SpecOverrides_BaseManagers
    baseHeld = true
    local ok, err = pcall(Base, true)
    if ok then ok, err = pcall(fn, e)
    elseif EllesmereUI._soBaseManagers then OwnedAgain() end
    local okB, errB = pcall(Base, false)
    if not okB then
        if OwnedAgain() then pcall(Base, false) else EllesmereUI._soBaseManagers = nil end
    end
    baseHeld = false
    back()
    UpdateButton()
    if not ok then geterrorhandler()(err) end
    if not okB then geterrorhandler()(errB) end
end

-- side: "old" (undo) or "new" (redo). A deep step first writes the diff's
-- values of that side, so the setter rebuilds from the whole state it had;
-- then everything the setter changed beyond that is put back to the target
-- (the root as it was, with the diff's values), so keys the diff does not
-- name stay as they were.
-- A color goes into the table there: other steps may hold it.
-- An import's entry moves to the table now at its path; one that only swapped
-- equal tables is written while they still are.
local function WriteSide(e, side)
    local d = e.diff
    for i = 1, #d do
        local x = d[i]
        if e.import then x.tbl = Walk(e.root, x.path) or x.tbl end
        local v, live = SideValue(x, side, e.strictTx), rawget(x.tbl, x.key)
        if x.color and type(live) == "table" then
            SyncTo(live, v)
        elseif not x.same or Eq(live, x.newC) then
            x.tbl[x.key] = v
        end
    end
end

-- The same values written into copy, a copy of a swatch step's root (it has
-- no identity entries).
local function WriteSideInto(copy, d, side)
    for i = 1, #d do
        local x = d[i]
        Walk(copy, x.path)[x.key] = Own(x[side])
    end
end

-- Puts the root back to state, re-applies it through swatch sc's own color
-- setter, and puts back what that setter wrote beyond it.
local function Settle(root, state, sc)
    SyncTo(root, state)
    if sc and sc.getValue and sc.setValue then
        local ok, err = pcall(ReapplySwatch, sc)
        if not ok then geterrorhandler()(err) end
        SyncTo(root, state)
    end
end

-- A swatch step replays its click on the state as it is (what a click does
-- depends on the swatch lit) and returns false when that did not light the
-- side's swatch. Its diff only completes a replay that got there: the values
-- it left out are written back, then the lit swatch's setter re-applies them.
local function Apply(e, side)
    local vals = e[side]
    local swatch = e.kind == "swatch" and not e.own
    -- One copy of the root: with the side's diff values written, the state a
    -- deep step ends in. A swatch step copies it before the replay and adds them
    -- once the replay's result is known.
    local target, preLit
    if e.deep then
        if swatch then
            preLit = LitSwatch(e.fmt)
        else
            WriteSide(e, side)
            if e.settle then
                local okS, errS = pcall(e.settle, side)
                if not okS then geterrorhandler()(errS) end
            end
        end
        target = DeepCopy(e.root)
    end
    -- The root as target. An import's setters may have put new tables in
    -- place again: the side's own go back.
    local function ToTarget()
        SyncTo(e.root, target)
        if e.import then WriteSide(e, side) end
    end
    popupWhileApplying = false
    applying = true
    Seen()
    local ok, err, reached
    if e.own then
        ok, err = pcall(e.own.apply, e.rec, side)
    elseif e.kind == "diff" then
        if e.set then ok, err = pcall(e.set) else ok = true end
    else
        ok, err = pcall(e.set, unpack(vals, 1, vals.n))
    end
    -- What the diff steps inside an import run after their own undo.
    if e.nested then
        if target then ToTarget() end
        for i = 1, #e.nested do
            local okN, errN = pcall(e.nested[i])
            if not okN then geterrorhandler()(errN) end
        end
    end
    if swatch then
        reached = ok and pcall(ReadInto, scratch, e.get) and Same(scratch, vals) == true
        if target then
            -- Reached: the copy gets the side's diff values the replayed click
            -- may have left out. Not reached: the replay is taken back, the
            -- root as before it through the swatch lit before it (no half state).
            if reached then WriteSideInto(target, e.diff, side) end
            local lit = reached and vals[1] or preLit
            if not Eq(e.root, target) then Settle(e.root, target, lit and e.fmt[lit]) end
        end
    elseif target then
        ToTarget()
        if e.after then
            local okA, errA = pcall(e.after)
            if not okA then geterrorhandler()(errA) end
        end
    end
    applying = false
    EllesmereUI._settingsChanged = true
    if not ok then geterrorhandler()(err) end
    -- A deep step's setter may skip its own rebuild for a value it already
    -- holds: rebuild the page instead of only re-reading it.
    -- softRefresh: the step's own set redraws what it wrote (a module popup
    -- over an editor a full pass would close).
    -- A manager page selects the side's element (undo of a delete selects the
    -- element again, undo of an add the one selected before); a full pass.
    local full = e.deep and not e.softRefresh
    local rec = e.view and e.view[side]
    if rec and not ViewShows(rec) then
        local ok2, err2 = pcall(rec.restore)
        if not ok2 then geterrorhandler()(err2) end
        full = true
    end
    EllesmereUI:RefreshPage(full and true or nil)
    if swatch and not reached then return false end
    -- The previous jump's highlight goes before this one comes up.
    DropNavHighlight()
    -- An open module popup (Resource Bars editor) covers the row it belongs
    -- to: the line inside it that wrote is highlighted instead.
    local inPopup = e.bind and e.frame and e.bind:IsShown() and e.frame:IsVisible()
    if inPopup and EllesmereUI.GetSearchHighlight and EllesmereUI.PlaySearchHighlight then
        navJump = true
        local hl = EllesmereUI.GetSearchHighlight()
        EllesmereUI.PlaySearchHighlight(hl, e.frame)
        hl._undoRow = e.frame
        local nh = EllesmereUI._navHighlights
        if not nh then nh = {}; EllesmereUI._navHighlights = nh end
        nh[#nh + 1] = hl
    elseif e.section and not baseHeld then   -- (held: its page is left again)
        navJump = true
        -- _undoJump: a page's own nav pre-hook can tell this jump from a
        -- search or deep link: true, or the step's card (Window Skins opens
        -- only that card).
        EllesmereUI._undoJump = e.card or true
        local okN, errN = pcall(EllesmereUI.NavigateToElementSettings, EllesmereUI, e.module, e.page, e.section, nil, e.label)
        EllesmereUI._undoJump = nil
        if not okN then geterrorhandler()(errN) end
    end
end

-- The result card's click: writes the undone step's value again and puts the
-- step back on the history, unless something changed that value since.
Redo = function(e)
    if InCombatLockdown() or applying or SessionActive() or EditorActive() or PickerOpen() or Peeking() then return end
    -- A wipe since the undo (spec or profile switch, a refused deep link): the getter may
    -- read another element now.
    if e.gen ~= gen then return end
    if e.profile ~= EllesmereUI.GetActiveProfileName() then return end
    if NeedsBase(e) then return WithBase(WayBack(), Redo, e) end
    local onPage, viewOk = OpenStep(e, e.view and e.view.old)
    if not onPage then return end
    -- Building its page cleared the history (see UndoLast).
    if e.gen ~= gen then return end
    -- Its element is gone: a getter would read another one.
    if e.get and not viewOk then return end
    if not Holds(e, "old") then return end
    if Apply(e, "new") == false then
        UpdateButton()
        return
    end
    e.t = nil   -- never merged with the next slider write
    list[#list + 1] = e
    Trim()
    UpdateButton()
    ShowCard(BackTo(e, e.new), nil, true, nil, true)
end

-------------------------------------------------------------------------------
--  Undo
-------------------------------------------------------------------------------

function EllesmereUI.UndoLast()
    if InCombatLockdown() or applying or SessionActive() or EditorActive() or PickerOpen() or Peeking() then return end
    local mf = _G.EllesmereUIFrame
    if not (mf and mf:IsShown()) then return end
    if not list[1] then return end
    pendingCancel = nil
    -- The page the click started on: a click that undid nothing after
    -- skipping stale steps (each opened on its own page first) goes back there.
    local BackToStart = WayBack()
    -- The first step dropped because its value was changed elsewhere: the
    -- tooltip named it, so the card says why nothing was undone.
    local stale
    while list[1] do
        local e = list[#list]
        list[#list] = nil
        DropCopy(e)
        if e.barrier then
            BackToStart()
            UpdateButton()
            Notice(EllesmereUI.L("The last change can't be undone."), false)
            return
        end
        if e.profile ~= EllesmereUI.GetActiveProfileName() then
            Wipe()
            BackToStart()
            Notice(EllesmereUI.L("Undo history cleared."), false)
            return
        end
        if NeedsBase(e) then
            list[#list + 1] = e
            return WithBase(BackToStart, EllesmereUI.UndoLast)
        end
        -- A step whose page did not open, or whose value something outside the
        -- widgets changed since (Unlock Mode, presets, import, Apply to All), is
        -- dropped without a word: never overwrite that. The next step is tried.
        -- A manager page's step first gets its element selected again.
        local onPage, viewOk = OpenStep(e, e.view and e.view.new)
        -- A wipe while the page opened (a guard; page builds no longer clear
        -- the history): the step went with it.
        if e.gen ~= gen then
            BackToStart()
            UpdateButton()
            Notice(EllesmereUI.L("Undo history cleared."), false)
            return
        end
        -- Its element is gone: a getter would read another one (a diff step
        -- checks its own tables).
        -- Strict transactional step: on external conflict or invalid context,
        -- fail closed with zero writes and do NOT automatically skip to undo
        -- an older unrelated step in this same click.
        if e.strictTx and not (onPage and (viewOk or not e.get) and Current(e)) then
            BackToStart()
            UpdateButton()
            -- The steps before it stay: the next click undoes them.
            ShowCard(EllesmereUI.Lf("%1$s was changed elsewhere since", RowName(e)),
                not list[1] and EllesmereUI.L("Nothing left to undo") or nil, false)
            return
        end
        if onPage and (viewOk or not e.get) and Current(e) then
            -- A swatch click that could not be clicked back counts as a barrier.
            if Apply(e, "old") == false then
                UpdateButton()
                Notice(EllesmereUI.L("The last change can't be undone."), false)
                return
            end
            -- A reload prompt came up again: redo would undo what it is about.
            -- A prompt whose cancel writes the value back (Show As List) hands
            -- the step back to the history then (UpdateButton).
            if popupWhileApplying then
                ShowCard(BackTo(e, e.old), nil, true, nil)
                pendingCancel = e
                UpdateButton()
            else
                UpdateButton()
                ShowCard(BackTo(e, e.old), EllesmereUI.L("Click to redo"), true, e)
            end
            return
        end
        if onPage and not stale then stale = e end
    end
    BackToStart()
    UpdateButton()
    if stale then
        ShowCard(EllesmereUI.Lf("%1$s was changed elsewhere since", RowName(stale)),
            EllesmereUI.L("Nothing left to undo"), false)
    else
        Notice(EllesmereUI.L("Nothing to undo"), false)
    end
end

-------------------------------------------------------------------------------
--  Tab bar button (left of the overrides glyph, or of the module search)
-------------------------------------------------------------------------------
UpdateButton = function()
    -- An undo whose reload prompt was cancelled (the cancel wrote the value
    -- back and refreshed the page): the step goes back on top, as if the undo
    -- had not been clicked. Runs before the button check, which needs no button.
    local pc = pendingCancel
    if pc and not applying and pc.gen == gen and Holds(pc, "new") then
        pendingCancel = nil
        list[#list + 1] = pc
        Trim()
        HideCard()
    end
    if not btn then return end
    -- The picker's show and hide light the button down and up again (the
    -- gradient picker opens it without ShowColorPicker).
    local cp = EllesmereUI._colorPickerPopup
    if cp and not cp._undoHooked then
        cp._undoHooked = true
        cp:HookScript("OnShow", function() UpdateButton() end)
        cp:HookScript("OnHide", function() UpdateButton() end)
    end
    -- Lit only when a click would do something: matches the tooltip.
    local on = list[1] and not SessionActive() and not PickerOpen() and NextShown() ~= nil
    btn._undoOn = on and true or false
    btn._baseAlpha = on and 0.9 or 0.3
    -- Under the cursor it keeps its hover light only while a click still does
    -- something (undoing the last step leaves it dim at once).
    if not btn:IsMouseOver() or not on then
        btn:SetAlpha(btn._baseAlpha)
    else
        btn:SetAlpha(1)
    end
end

local function PlaceButton()
    local tb = EllesmereUI._tabBar
    local sf = tb and tb._searchFrame
    if not sf then return end
    if not btn then
        btn = CreateFrame("Button", nil, tb)
        PP.Size(btn, 26, 26)
        local tex = btn:CreateTexture(nil, "ARTWORK")
        PP.Size(tex, 18, 18)
        PP.Point(tex, "CENTER", btn, "CENTER", 0, 0)
        tex:SetTexture(EllesmereUI.UNDO_ICON)
        btn:SetScript("OnEnter", function(self)
            -- No hover at all while the picker is open (the button waits),
            -- no hover light while a click would do nothing (nothing to undo,
            -- override editing): the same test that lights the button.
            if PickerOpen() then return end
            if self._undoOn then self:SetAlpha(1) end
            EllesmereUI.ShowWidgetTooltip(self, TipText, TIP_OPTS)
        end)
        btn:SetScript("OnLeave", function(self)
            self:SetAlpha(self._baseAlpha or 0.3)
            EllesmereUI.HideWidgetTooltip()
        end)
        btn:SetScript("OnClick", function() EllesmereUI.UndoLast() end)
    end
    btn:SetParent(tb)
    btn:SetFrameLevel(tb:GetFrameLevel() + 2)
    btn:ClearAllPoints()
    local so = tb._specOvBtn
    if so and so:IsShown() then
        PP.Point(btn, "RIGHT", so, "LEFT", -8, 0)
    elseif sf:IsShown() then
        PP.Point(btn, "RIGHT", sf, "LEFT", -8, 0)
    else
        PP.Point(btn, "RIGHT", sf, "RIGHT", 2, 0)
    end
    btn:Show()
    UpdateButton()
end

-- The toolbar shows or hides the glyph and the search per module (SelectModule).
hooksecurefunc(EllesmereUI, "SelectModule", PlaceButton)
-- An override session starting or ending repaints the page; a page switch
-- changes which steps the tooltip can show.
hooksecurefunc(EllesmereUI, "RefreshPage", function() if UpdateButton then UpdateButton() end end)
hooksecurefunc(EllesmereUI, "SelectPage", function() if UpdateButton then UpdateButton() end end)
-- The card belongs to the open window.
EllesmereUI:RegisterOnHide(HideCard)
