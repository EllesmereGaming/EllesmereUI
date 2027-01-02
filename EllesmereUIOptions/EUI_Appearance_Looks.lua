if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Appearance_Looks.lua -- the look engine of the Appearance Icons, Bars
--  and Windows tabs (EllesmereUI._Looks). One engine for the three tabs: the
--  adapter registry, the look controls (Corner Radius, Adjust Crop, Border
--  Style, Border Size, Border Color, Icon Shape, Bar Texture), set-all with its
--  in-memory Undo, the note under the rows, the Per module line, the style
--  banner and the preview host. The contract every other lane builds on is
--  .tools/appearance-tab/STAGE2_CONTRACT.md: keep the two in step.
--
--  A look control writes every module it reaches through that module's own
--  pick function (an adapter's set), only on a user change. Before each write
--  the engine records the raw value of every key the adapter names (unset
--  recorded as unset), so Undo puts back exactly what was there. Nothing here
--  is saved, and nothing runs while the panel is closed.
-------------------------------------------------------------------------------

-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host are reset and dressed again by the next build instead of made anew;
-- elsewhere (no parent) this is CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame

local Looks = {}
EllesmereUI._Looks = Looks

-- The recorded state of a key that had no value: Undo writes nil back.
local UNSET = setmetatable({}, { __tostring = function() return "UNSET" end })
Looks.UNSET = UNSET

-- The Spec Overrides fkey separators (EllesmereUI_SpecOverrides.lua: folder,
-- then the path segments).
local FS, PS = "\31", "\30"

local function DeepCopy(v) return EllesmereUI.Lite.DeepCopy(v) end

-- A def's text field: a translated string, or a function returning one.
local function Text(v)
    if type(v) == "function" then return v() or "" end
    return v or ""
end

-- An adapter function, called so that one broken adapter never takes the
-- page down: its error is reported and the call answers nil.
local function Call(fn, ...)
    if not fn then return nil end
    local ok, a, b = pcall(fn, ...)
    if not ok then
        geterrorhandler()(a)
        return nil
    end
    return a, b
end

-------------------------------------------------------------------------------
--  Controls and tabs
-------------------------------------------------------------------------------
-- shape: a style owns the setting (a module on another style is skipped);
-- the paint control (Bar Texture) reaches every style.
local CONTROLS = {
    radius      = { shape = true,  kind = "number" },
    crop        = { shape = true,  kind = "number" },
    borderStyle = { shape = true,  kind = "string" },
    borderSize  = { shape = true,  kind = "number" },
    borderColor = { shape = true,  kind = "color" },
    shape       = { shape = true,  kind = "string" },
    texture     = { shape = false, kind = "string" },
    -- Corner Radius Sides: the round corners bits (1 top left, 2 top right,
    -- 4 bottom left, 8 bottom right; EllesmereUI_RoundedCorners.lua), a cog
    -- control of the Bars tab's Corner Radius (TABS.bars.cogs): never in a
    -- tab's ctls, so the Per module rows and the themes leave it alone.
    corners     = { shape = true,  kind = "number" },
}
Looks.CONTROLS = CONTROLS

local function ControlLabel(ctl)
    if ctl == "radius" then return EllesmereUI.L("Corner Radius")
    elseif ctl == "crop" then return EllesmereUI.L("Adjust Crop")
    elseif ctl == "borderStyle" then return EllesmereUI.L("Border Style")
    elseif ctl == "borderSize" then return EllesmereUI.L("Border Size")
    elseif ctl == "borderColor" then return EllesmereUI.L("Border Color")
    elseif ctl == "shape" then return EllesmereUI.L("Icon Shape")
    elseif ctl == "texture" then return EllesmereUI.L("Bar Texture")
    elseif ctl == "corners" then return EllesmereUI.L("Corner Radius Sides") end
    return ctl
end
Looks.ControlLabel = ControlLabel

local function DefaultValue(ctl)
    if ctl == "radius" then return 0
    elseif ctl == "crop" then return 10
    elseif ctl == "borderStyle" then return "solid"
    elseif ctl == "borderSize" then return 1
    elseif ctl == "borderColor" then return { mode = "custom", r = 0, g = 0, b = 0, a = 1 }
    elseif ctl == "shape" then return "none"
    elseif ctl == "texture" then return "none"
    elseif ctl == "corners" then return 15 end
end
Looks.DefaultValue = DefaultValue

-- The icon shapes every icon module lists (Action Bars, Cooldown Manager,
-- Player Aura Bars, Battle Res, AuraBuff Reminders).
Looks.SHAPE_VALUES = {
    none = "None", cropped = "Cropped", square = "Square", circle = "Circle",
    csquare = "Curved Square", diamond = "Diamond", hexagon = "Hexagon",
    portrait = "Portrait", shield = "Shield",
}
Looks.SHAPE_ORDER = { "none", "cropped", "---", "square", "circle", "csquare", "diamond", "hexagon", "portrait", "shield" }

-- rows: the look rows (DualRows), ctls: every control of the tab (the rows'
-- and the one the pages lane places: Bar Texture), modes: the Border Color
-- swatches, left to right, cogs: the controls an inline cog on a row's
-- control holds (Bars: Corner Radius Sides on Corner Radius).
local TABS = {
    icons = { page = "Icons", header = "ICON LOOK",
        rows = { { "radius", "borderColor" }, { "borderStyle", "borderSize" }, { "shape", "crop" } },
        ctls = { "radius", "crop", "borderStyle", "borderSize", "borderColor", "shape" },
        modes = { "gradient", "custom", "class" } },
    bars = { page = "Bars", header = "BAR LOOK",
        rows = { { "radius", "borderStyle" }, { "borderSize", "borderColor" } },
        ctls = { "radius", "borderStyle", "borderSize", "borderColor", "texture" },
        modes = { "gradient", "custom", "class" },
        cogs = { radius = "corners" } },
    windows = { page = "Windows", header = "WINDOW LOOK",
        rows = { { "radius", "borderStyle" }, { "borderSize", "borderColor" } },
        ctls = { "radius", "borderStyle", "borderSize", "borderColor" },
        modes = { "custom", "class" } },
}
Looks.TABS = TABS

-- Whether a tab's control reaches a module of this build (a standalone build
-- has one: EllesmereUI._Offers, EllesmereUI_Panel.lua; the suite has them all).
local function Offered(tab, ctl) return EllesmereUI._Offers(tab, ctl) end
Looks.Offered = Offered
if EllesmereUI._IS_STANDALONE then
    -- The rows again from the controls the module has, two by two, no slot left open between them.
    for tab, t in pairs(TABS) do
        local ctls = {}
        for _, pair in ipairs(t.rows) do
            for _, ctl in ipairs(pair) do
                if Offered(tab, ctl) then ctls[#ctls + 1] = ctl end
            end
        end
        t.rows = {}
        for i = 1, #ctls, 2 do t.rows[#t.rows + 1] = { ctls[i], ctls[i + 1] } end
        if t.cogs and not Offered(tab, "corners") then t.cogs = nil end
    end
end

-------------------------------------------------------------------------------
--  The adapter registry
-------------------------------------------------------------------------------
local adapters = { icons = {}, bars = {}, windows = {} }

local function SortDefs(a, b)
    local oa, ob = a.order or 100, b.order or 100
    if oa ~= ob then return oa < ob end
    return tostring(a.id) < tostring(b.id)
end

function Looks.Register(def)
    local list = def and adapters[def.tab]
    if not list or def.id == nil then return end
    for i = 1, #list do
        if list[i].id == def.id then table.remove(list, i); break end
    end
    list[#list + 1] = def
    table.sort(list, SortDefs)
end

function Looks.Adapters(tab) return adapters[tab] or {} end

-- Loaded (a module that is off registers no page and has no saved table to
-- write): its ns, unless the def answers itself.
local function Available(def)
    if def.available then return Call(def.available) and true or false end
    return EllesmereUI._ModuleNS ~= nil and EllesmereUI._ModuleNS[def.folder] ~= nil
end
Looks.Available = Available

local function Instances(def, c)
    local out = {}
    Call((c and c.instances) or def.instances, out)
    return out
end
Looks.Instances = Instances

-- The style label of an instance's module while it renders another style
-- than EllesmereUI Style (latched for the session), else nil.
local function StockLabel(def, inst)
    local key = (inst and inst.style) or def.style
    local BS = EllesmereUI.BlizzStyle
    if key and BS.Get(key) then return EllesmereUI.L(BS.Label(key)) end
    return nil
end
Looks.StockLabel = StockLabel

-------------------------------------------------------------------------------
--  Values
-------------------------------------------------------------------------------
function Looks.ColorMode(v) return type(v) == "table" and v.mode or nil end

local function R3(x) return math.floor((tonumber(x) or 0) * 1000 + 0.5) end

function Looks.ValueKey(ctl, v)
    if v == nil then return nil end
    if type(v) ~= "table" then return v end
    local m = v.mode
    if m == "custom" then
        return ("custom:%d:%d:%d:%d"):format(R3(v.r), R3(v.g), R3(v.b), R3(v.a == nil and 1 or v.a))
    elseif m == "gradient" then
        local tail = v.endMode or ("%d:%d:%d:%d"):format(R3(v.er), R3(v.eg), R3(v.eb), R3(v.ea == nil and 1 or v.ea))
        return ("gradient:%d:%d:%d:%d:%s:%s"):format(R3(v.r), R3(v.g), R3(v.b), R3(v.a == nil and 1 or v.a),
            v.dir or "HORIZONTAL", tail)
    end
    return m
end

-- A custom color as its hex code, drawn in that color; one too dark to read on
-- the tooltip's background keeps the text's own color.
local function Hex(r, g, b)
    local function C(x) return math.max(0, math.min(1, tonumber(x) or 0)) end
    r, g, b = C(r), C(g), C(b)
    local code = EllesmereUI.HexColor(r, g, b)
    local hex = "#" .. code:sub(5):upper()
    if 0.299 * r + 0.587 * g + 0.114 * b < 0.28 then return hex end
    return code .. hex .. "|r"
end

-- The border style list (EllesmereUI_PixelPerfect.lua): its names, read once
-- per frame (the list is built anew on every call).
local bsNames, bsAt
local function BorderStyleName(key)
    local now = GetTime()
    if not bsNames or bsAt ~= now then
        bsNames = EllesmereUI.GetBorderTextureDropdown()
        bsAt = now
    end
    return bsNames[key] or key
end

-- The statusbar texture list Bar Texture offers: the shared catalogue plus
-- the SharedMedia tail, built and registered once a session by the texture
-- cards' own catalogue (EUI_Textures_Options.lua), which keeps it current.
function Looks.TextureList()
    return EllesmereUI._OwnBarCatalogue("appearance", true)
end

function Looks.ValueText(ctl, v)
    local L = EllesmereUI.L
    if v == nil then return "" end
    if ctl == "crop" then return tostring(v) .. "%" end
    if ctl == "borderStyle" then return L(BorderStyleName(v)) end
    if ctl == "shape" then return L(Looks.SHAPE_VALUES[v] or tostring(v)) end
    if ctl == "texture" then
        local names = Looks.TextureList().names
        return L((names and names[v]) or tostring(v))
    end
    if ctl == "corners" then return EllesmereUI.RoundedCornerSummary(tonumber(v)) end
    if ctl == "borderColor" and type(v) == "table" then
        local m = v.mode
        if m == "custom" then return Hex(v.r, v.g, v.b) end
        if m == "class" then return EllesmereUI.L("Class Colored") end
        if m == "accent" then return EllesmereUI.L("Accent Colored") end
        if m == "gradient" then return EllesmereUI.L("Gradient") end
        return tostring(m)
    end
    return tostring(v)
end

-- Most common value of a tally: { [key] = { n, v, o } }; a tie goes to the
-- one seen first.
local function Tally(t, ctl, v, o)
    if v == nil then return end
    local k = Looks.ValueKey(ctl, v)
    local e = t[k]
    if not e then
        e = { n = 0, v = v, o = o }
        t[k] = e
    end
    e.n = e.n + 1
end
local function Top(t)
    local best
    for _, e in pairs(t) do
        if not best or e.n > best.n or (e.n == best.n and e.o < best.o) then best = e end
    end
    if best then return best.v, best.n end
    return nil, 0
end

-------------------------------------------------------------------------------
--  Spec / Conditional Override capture: one set per operation, from both
--  stores. A key is held when an entry holds it, a table above it or a leaf
--  below it.
-------------------------------------------------------------------------------
local function AddPrefixes(anc, k)
    local pos = k:find(FS, 1, true)
    while pos do
        local nxt = k:find(PS, pos + 1, true)
        if not nxt then return end
        anc[k:sub(1, nxt - 1)] = true
        pos = nxt
    end
end

local function ScanStore(store, set, anc)
    if type(store) ~= "table" then return false end
    local any = false
    for _, e in ipairs(store) do
        local vals = type(e) == "table" and e.values
        if type(vals) == "table" then
            for _, map in pairs(vals) do
                if type(map) == "table" then
                    for k in pairs(map) do
                        if type(k) == "string" then
                            set[k] = true
                            AddPrefixes(anc, k)
                            any = true
                        end
                    end
                end
            end
        end
    end
    return any
end

function Looks.BuildCaptured()
    local set, anc = {}, {}
    local prof = EllesmereUI.GetActiveProfileData()
    local a = ScanStore(prof and prof.specOverrides, set, anc)
    local b = ScanStore(EllesmereUI._CondOv.GetStore(), set, anc)
    if a or b then return { set = set, anc = anc } end
    return nil
end

local function FKey(folder, path, key)
    local parts = {}
    for i = 1, #path do parts[i] = tostring(path[i]) end
    parts[#parts + 1] = tostring(key)
    return tostring(folder) .. FS .. table.concat(parts, PS)
end

local function CapturedIn(cap, fkey)
    if not cap then return false end
    if cap.set[fkey] or cap.anc[fkey] then return true end
    local pos = fkey:find(FS, 1, true)
    while pos do
        local nxt = fkey:find(PS, pos + 1, true)
        if not nxt then return false end
        if cap.set[fkey:sub(1, nxt - 1)] then return true end
        pos = nxt
    end
    return false
end

function Looks.IsCaptured(folder, path, key, cap)
    cap = cap or Looks.BuildCaptured()
    return CapturedIn(cap, FKey(folder, path or {}, key))
end

-------------------------------------------------------------------------------
--  The held record (one at a time), the flush and Undo
-------------------------------------------------------------------------------
local held          -- the record of the last change, or nil
local epoch = 0     -- bumped by a profile apply, an import, a spec override apply
local hooked = false
local writeGen = 0  -- bumped by every engine write (the shown-value memo)
local dirty = {}    -- [def] = true: refresh at the flush
local flushFrame
local previews = {} -- [tab] = { spec, host, built }
-- True while the engine runs the modules' own picks and refreshes: a
-- profile apply one of them reaches is the engine's own work, never a change
-- behind a record (Valid still compares every recorded key).
local busy = false

local function Bump() if not busy then epoch = epoch + 1 end end

-- Post-hooks, installed the first time a record is made: their body is one
-- test and one increment, so they cost nothing while no record is held.
local function InstallHooks()
    if hooked then return end
    hooked = true
    local names = { "RefreshAllAddons", "ApplyProfileData", "SpecOverrides_Apply", "SpecOverrides_ApplyValues" }
    for i = 1, #names do hooksecurefunc(EllesmereUI, names[i], Bump) end
end

local function ProfileName()
    return EllesmereUI.GetActiveProfileName()
end

local function Raw(t, k)
    local v = rawget(t, k)
    if v == nil then return UNSET end
    return DeepCopy(v)
end

local function Same(a, b, depth)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    depth = (depth or 0) + 1
    if depth > 20 then return false end
    for k, v in pairs(a) do
        if not Same(v, rawget(b, k), depth) then return false end
    end
    for k in pairs(b) do
        if rawget(a, k) == nil then return false end
    end
    return true
end

-- The cheap half of Valid: same profile, spec and table generation.
local function Fresh(rec)
    return rec.profile == ProfileName() and rec.spec == EllesmereUI._specID and rec.epoch == epoch
end

-- Still the data the record was made on: same profile, spec and table
-- generation, the modules' profile tables, and every key as written.
-- side: "now" (default, as written) or "had" (as before the record).
local function Valid(rec, side)
    if not rec then return false end
    if not Fresh(rec) then return false end
    for id, box in pairs(rec.dbs) do
        local def = rec.adapters[id]
        if def and def.profile and Call(def.profile) ~= box.t then return false end
    end
    side = side or "now"
    for i = 1, #rec.entries do
        local e = rec.entries[i]
        local cur, v = rawget(e.t, e.k), e[side]
        if v == UNSET then
            if cur ~= nil then return false end
        elseif not Same(v, cur) then
            return false
        end
    end
    return true
end
Looks.Valid = Valid

function Looks.Held() return held end

-- The record goes; what it wrote stays.
function Looks.Drop()
    held = nil
    writeGen = writeGen + 1
end

-- Another tab of the section shows: a record of another tab goes.
function Looks.PageShown(pageName)
    if held and held.page ~= pageName then Looks.Drop() end
end

-- Each written module's live apply once, the record's written values read
-- back (after the module had its say), then the page repaints: the light
-- refresh re-reads the controls, the note, the Per module line and the
-- preview (BuildPreview registers its paint there).
-- Module folders whose kept option pages build again at their next show: a
-- page reads some settings only at its build (a Corner Radius cog greyed by
-- the border style it saw, rows that exist only under one style), so a write
-- from here would leave them stale (tester report 2026-11-29: Pixels, then
-- Clean, and the Cooldown Manager's radius cog still asked for Solid). Marked
-- once per pick (a held record's first write to a module), per Undo and per
-- theme switch, never per drag frame; dropped at the flush.
local stalePages = {}
function Looks.StalePages(def)
    if def and def.folder then stalePages[def.folder] = true end
end

local function Flush()
    if flushFrame then flushFrame:Hide() end
    local list = {}
    for def in pairs(dirty) do list[#list + 1] = def end
    table.sort(list, SortDefs)
    busy = true
    for i = 1, #list do
        dirty[list[i]] = nil
        if list[i].refresh then Call(list[i].refresh) end
    end
    busy = false
    if next(stalePages) then
        for folder in pairs(stalePages) do
            stalePages[folder] = nil
            EllesmereUI:InvalidateModulePageCache(folder)
        end
    end
    if held then
        for i = 1, #held.entries do
            local e = held.entries[i]
            e.now = Raw(e.t, e.k)
        end
    end
    -- Options undo steps closed before this flush: their after values too.
    local recent = Looks._undoRecent
    if recent then
        Looks._undoRecent = nil
        for j = 1, #recent do
            local es = recent[j].entries
            for i = 1, #es do es[i].now = Raw(es[i].t, es[i].k) end
        end
    end
    writeGen = writeGen + 1
    EllesmereUI:RefreshPage()
end
Looks.Flush = Flush

local function ScheduleFlush()
    if not flushFrame then
        flushFrame = CreateFrame("Frame")
        flushFrame:Hide()
        flushFrame:SetScript("OnUpdate", Flush)
    end
    flushFrame:Show()
end

-- The reason text of a skip (the note).
local function ReasonText(reason, extra, ctl, value)
    if type(reason) == "table" then return Text(reason.note) end
    if reason == "style" then return EllesmereUI.Lf("on %1$s", extra or "") end
    if reason == "optin" then return EllesmereUI.L("its border is off") end
    if reason == "unsupported" then return EllesmereUI.Lf("has no %1$s", Looks.ValueText(ctl, value)) end
    if reason == "override" then return EllesmereUI.L("an override holds it") end
    return tostring(reason)
end
Looks.ReasonText = ReasonText

local function AddReason(list, text)
    for i = 1, #list do
        if list[i] == text then return end
    end
    list[#list + 1] = text
end

-- The first gate an instance meets, or nil (write it).
local function Gate(def, c, ctl, inst, value, cap)
    if CONTROLS[ctl].shape then
        local lbl = StockLabel(def, inst)
        if lbl then return "style", lbl end
    end
    local sup = c.supports
    if sup ~= nil then
        local ok
        if type(sup) == "function" then
            ok = Call(sup, inst, value)
        elseif CONTROLS[ctl].kind == "color" then
            ok = sup[Looks.ColorMode(value)]
        else
            ok = sup[value]
        end
        if not ok then return "unsupported" end
    end
    if c.skip then
        local r = Call(c.skip, inst, value)
        if r ~= nil then return r end
    end
    if cap and c.keys then
        local folder = inst.folder or def.folder
        local hit = false
        Call(c.keys, inst, value, function(key, tbl, path)
            if hit then return end
            local p
            if tbl == nil then p = inst.path else p = path end
            if p and CapturedIn(cap, FKey(folder, p, key)) then hit = true end
        end)
        if hit then return "override" end
    end
    return nil
end

local function Snapshot(rec, c, inst, value)
    if not c.keys then return end
    Call(c.keys, inst, value, function(key, tbl)
        local t = tbl or inst.tbl
        if type(t) ~= "table" or key == nil then return end
        local byT = rec.idx[t]
        if not byT then
            byT = {}
            rec.idx[t] = byT
        end
        if byT[key] then return end
        local e = { t = t, k = key, had = Raw(t, key) }
        byT[key] = e
        rec.entries[#rec.entries + 1] = e
    end)
end

local function NewRecord(tab, ctl)
    InstallHooks()
    return {
        tab = tab, ctl = ctl, page = TABS[tab] and TABS[tab].page,
        profile = ProfileName(), spec = EllesmereUI._specID, epoch = epoch,
        entries = {}, idx = {}, adapters = {}, dbs = {},
        had = {}, skipped = {}, written = {},
    }
end

-- An instance already on the value: nothing to write or name. A get of nil
-- (the instance does not count for the shown value) is written as before.
local function OnValue(c, ctl, inst, want)
    local now = c.get and Call(c.get, inst)
    return now ~= nil and Looks.ValueKey(ctl, now) == want, now
end

-- Whether any covered instance is not on the value yet (written, or skipped
-- and named in the note). omit: adapter ids left out.
local function AnyDiffers(list, ctl, want, omit)
    for _, def in ipairs(list) do
        local c = def.controls and def.controls[ctl]
        if c and Available(def) and not (omit and omit[def.id]) then
            local insts = Instances(def, c)
            for i = 1, #insts do
                if not OnValue(c, ctl, insts[i], want) then return true end
            end
        end
    end
    return false
end

-- A pick reaches only the instances that differ from it: one already on the
-- value takes no write and none of its pick's side writes. A pick every
-- instance already has changes nothing, the held record (and its Undo)
-- included; one some instance lacks goes on, a skip named in the note.
-- omit (optional): a set of adapter ids the pick leaves alone entirely, not
-- named in the note (the setup wizard's Corner Radius seed leaves Chat,
-- Damage Meters and the Quest Tracker out, and its Theme step squares those
-- three alone by leaving out every other). The tab's own controls never pass
-- one.
function Looks.SetAll(tab, ctl, value, omit)
    local list = adapters[tab]
    if not list or not CONTROLS[ctl] or value == nil then return end
    local want = Looks.ValueKey(ctl, value)
    if not AnyDiffers(list, ctl, want, omit) then return held end
    -- The options undo's step record this write adds to (Looks.UndoRecord);
    -- on its first write, the old values it writes over (olds) and the
    -- value the control showed before (read before the record takes it).
    local u = Looks._undoOpen
    local shown = u and not u.counted and {}
    local shownKey = shown and Looks.ValueKey(ctl, Looks.Shown(tab, ctl))
    if held and not (held.tab == tab and held.ctl == ctl and Valid(held)) then Looks.Drop() end
    local rec = held or NewRecord(tab, ctl)
    local cap = Looks.BuildCaptured()
    rec.value = DeepCopy(value)
    rec.skipped = {}
    -- Every gate, old value and snapshot first, then the writes: one module's
    -- pick never changes what a later instance is judged on or records.
    local queue = {}
    for _, def in ipairs(list) do
        local c = def.controls and def.controls[ctl]
        if c and Available(def) and not (omit and omit[def.id]) then
            local insts = Instances(def, c)
            local skips, olds, todo = nil, {}, nil
            for i = 1, #insts do
                local inst = insts[i]
                local same, now = OnValue(c, ctl, inst, want)
                if not same then
                    local reason, extra = Gate(def, c, ctl, inst, value, cap)
                    if reason then
                        skips = skips or {}
                        AddReason(skips, ReasonText(reason, extra, ctl, value))
                    else
                        Tally(olds, ctl, now, i)
                        Snapshot(rec, c, inst, value)
                        if u then Snapshot(u, c, inst, value) end
                        if shown and now ~= nil then shown[Looks.ValueKey(ctl, now)] = true end
                        todo = todo or {}
                        todo[#todo + 1] = inst
                    end
                end
            end
            if todo then
                if u then
                    u.adapters[def.id] = def
                    if def.profile and u.dbs[def.id] == nil then u.dbs[def.id] = { t = Call(def.profile) } end
                end
                queue[#queue + 1] = { set = c.set, todo = todo }
                rec.adapters[def.id] = def
                if not rec.written[def.id] then Looks.StalePages(def) end
                rec.written[def.id] = true
                dirty[def] = true
                if def.profile and rec.dbs[def.id] == nil then rec.dbs[def.id] = { t = Call(def.profile) } end
                if rec.had[def.id] == nil then
                    local v = Top(olds)
                    rec.had[def.id] = { value = v, key = Looks.ValueKey(ctl, v) }
                end
            end
            rec.skipped[def.id] = skips
        end
    end
    -- Several old values written over, or one the control did not show:
    -- undo names no single old value.
    if shown then
        u.counted = true
        local n, only = 0, nil
        for k in pairs(shown) do n, only = n + 1, k end
        u.mixed = n > 1 or (n == 1 and only ~= shownKey)
    end
    busy = true
    for _, q in ipairs(queue) do
        for i = 1, #q.todo do Call(q.set, q.todo[i], value) end
    end
    busy = false
    -- Read back at once (the flush reads again after the modules' applies).
    for i = 1, #rec.entries do
        local e = rec.entries[i]
        e.now = Raw(e.t, e.k)
    end
    held = rec
    writeGen = writeGen + 1
    if next(dirty) then ScheduleFlush() else Flush() end
    return rec
end

-- Writes side ("had" in reverse, "now" in order) of a record back raw; the
-- held record goes, and every module it reached applies and rebuilds its
-- pages at the flush.
function Looks.WriteSide(rec, side)
    local es = rec.entries
    local first, last, step = 1, #es, 1
    if side == "had" then first, last, step = #es, 1, -1 end
    for i = first, last, step do
        local e = es[i]
        local v = e[side]
        if v == UNSET then rawset(e.t, e.k, nil) else rawset(e.t, e.k, DeepCopy(v)) end
    end
    Looks.Drop()
    for _, def in pairs(rec.adapters) do
        dirty[def] = true
        Looks.StalePages(def)
    end
    Flush()
end

function Looks.Undo()
    local rec = held
    if not rec then return false end
    if flushFrame and flushFrame:IsShown() then Flush() end
    if not Valid(rec) then
        Looks.Drop()
        EllesmereUI.PrintError(EllesmereUI.L("Undo is no longer available: these settings changed since."))
        EllesmereUI:RefreshPage()
        return false
    end
    Looks.WriteSide(rec, "had")
    return true
end

-------------------------------------------------------------------------------
--  Options undo (a slot's own record, EUI_Options_Undo.lua): a look control's
--  write is one step that keeps, as the page's Undo does, every key's raw
--  value before the step (had) and after it (now). Undo writes had, redo now.
--  A step holds while the profile, spec, table generation, the modules'
--  profile tables and every key it wrote are as it left them.
-------------------------------------------------------------------------------
Looks.UndoRecord = {
    new = function()
        return { entries = {}, idx = {}, adapters = {}, dbs = {},
            profile = ProfileName(), spec = EllesmereUI._specID, epoch = epoch }
    end,
    open = function(u) Looks._undoOpen = u end,
    close = function(u)
        if Looks._undoOpen == u then Looks._undoOpen = nil end
        local changed = false
        for i = 1, #u.entries do
            local e = u.entries[i]
            e.now = Raw(e.t, e.k)
            if not changed and not Same(e.had, e.now) then changed = true end
        end
        -- The modules' applies at the flush may still adjust what was written.
        if changed and flushFrame and flushFrame:IsShown() then
            local r = Looks._undoRecent or {}
            Looks._undoRecent = r
            r[#r + 1] = u
        end
        return changed
    end,
    holds = function(u, side) return Valid(u, side == "old" and "had" or "now") end,
    writes = function(u, t, k) return u.idx[t] ~= nil and u.idx[t][k] ~= nil end,
    apply = function(u, side)
        if flushFrame and flushFrame:IsShown() then Flush() end
        Looks.WriteSide(u, side == "old" and "had" or "now")
    end,
}

-------------------------------------------------------------------------------
--  Shown values and the Per module data
-------------------------------------------------------------------------------
local memo = {}   -- [tab .. ctl] = { t, gen, v }

-- The most common value among the covered instances (available, style gate
-- passed); while a record of this control is held, its value.
function Looks.Shown(tab, ctl)
    local rec = held
    if rec and not Fresh(rec) then
        Looks.Drop()
        rec = nil
    end
    if rec and rec.tab == tab and rec.ctl == ctl and rec.value ~= nil then return rec.value end
    local key = tab .. ctl
    local now = GetTime()
    local m = memo[key]
    if m and m.t == now and m.gen == writeGen then return m.v end
    local t, o = {}, 0
    local list = adapters[tab]
    if list then
        local shape = CONTROLS[ctl] and CONTROLS[ctl].shape
        for _, def in ipairs(list) do
            local c = def.controls and def.controls[ctl]
            if c and c.get and Available(def) then
                local insts = Instances(def, c)
                for i = 1, #insts do
                    if not (shape and StockLabel(def, insts[i])) then
                        o = o + 1
                        Tally(t, ctl, Call(c.get, insts[i]), o)
                    end
                end
            end
        end
    end
    local v = Top(t)
    if v == nil then v = DefaultValue(ctl) end
    if not m then
        m = {}
        memo[key] = m
    end
    m.t, m.gen, m.v = now, writeGen, v
    return v
end

-- One entry per available adapter of the tab: its state ("follows",
-- "differs", "style", "skipped"), the style label while one keeps it, and
-- its own most common value per control (values) with the controls where it
-- differs from the shown value (differs). A module is "style" once every part
-- with a style key keeps its style's art, whatever its Bar Texture and its
-- parts with no key (the GCD bar). One answer per frame and engine write (the
-- summary, the rows and the preview of one repaint share it): callers read it
-- and never change it.
local rowsMemo = {}   -- [tab] = { t, gen, rows }
function Looks.Rows(tab)
    local now = GetTime()
    local m = rowsMemo[tab]
    if m and m.t == now and m.gen == writeGen then return m.rows end
    local out = {}
    local tdef = TABS[tab]
    local list = adapters[tab]
    if not (tdef and list) then return out end
    for _, def in ipairs(list) do
        if Available(def) then
            local r = { def = def, values = {}, differs = {} }
            local covered, shaped, styled = false, false, false
            for _, ctl in ipairs(tdef.ctls) do
                local c = def.controls and def.controls[ctl]
                if c then
                    local shape = CONTROLS[ctl].shape
                    local t, o = {}, 0
                    local insts = Instances(def, c)
                    for i = 1, #insts do
                        local lbl = shape and StockLabel(def, insts[i])
                        if lbl then
                            styled = true
                            r.styleLabel = r.styleLabel or lbl
                        elseif c.get then
                            if shape and (insts[i].style or def.style) then shaped = true end
                            o = o + 1
                            Tally(t, ctl, Call(c.get, insts[i]), o)
                        end
                    end
                    local v = Top(t)
                    if v ~= nil then
                        covered = true
                        r.values[ctl] = v
                        if Looks.ValueKey(ctl, v) ~= Looks.ValueKey(ctl, Looks.Shown(tab, ctl)) then
                            r.differs[#r.differs + 1] = ctl
                        end
                    end
                end
            end
            if styled and not shaped then r.state = "style"
            elseif #r.differs > 0 then r.state = "differs"
            elseif covered then r.state = "follows"
            else r.state = "skipped" end
            out[#out + 1] = r
        end
    end
    -- The generation as it stands now (a shown value read above may have
    -- dropped a record that no longer matches the data).
    if not m then
        m = {}
        rowsMemo[tab] = m
    end
    m.t, m.gen, m.rows = now, writeGen, out
    return out
end

local function StatusText(r)
    if r.state == "follows" then return EllesmereUI.L("Follows") end
    if r.state == "style" then return EllesmereUI.Lf("Keeps its own art (%1$s)", r.styleLabel or "") end
    if r.state == "skipped" then return EllesmereUI.L("Not set by this look") end
    local parts = {}
    for i = 1, math.min(2, #r.differs) do
        local ctl = r.differs[i]
        parts[#parts + 1] = EllesmereUI.Lf("%1$s %2$s", ControlLabel(ctl), Looks.ValueText(ctl, r.values[ctl]))
    end
    local s = table.concat(parts, ", ")
    if #r.differs > 2 then s = s .. ", ..." end
    return EllesmereUI.Lf("Differs: %1$s", s)
end
Looks.StatusText = StatusText

-- The hover tip of a preview group marked (custom): the module's own value of
-- each control where it differs from the tab, and why a pick on the tab
-- leaves it as it is, where one would (the gate a pick of the shown value
-- meets on every instance that differs). Read on hover only.
function Looks.CustomTip(tab, r)
    local lines = { EllesmereUI.Lf("%1$s uses its own settings:", Text(r.def.label)) }
    local cap, open = nil, false
    for _, ctl in ipairs(r.differs) do
        local line = EllesmereUI.Lf("%1$s %2$s", ControlLabel(ctl), Looks.ValueText(ctl, r.values[ctl]))
        local c = r.def.controls and r.def.controls[ctl]
        local shown = Looks.Shown(tab, ctl)
        local why
        if c and shown ~= nil then
            cap = cap or Looks.BuildCaptured()
            local want = Looks.ValueKey(ctl, shown)
            local insts = Instances(r.def, c)
            for i = 1, #insts do
                if not OnValue(c, ctl, insts[i], want) then
                    local reason, extra = Gate(r.def, c, ctl, insts[i], shown, cap)
                    if not reason then
                        why = nil
                        break
                    end
                    why = ReasonText(reason, extra, ctl, shown)
                end
            end
        end
        if why then
            line = line .. ": " .. why
        else
            open = true
        end
        lines[#lines + 1] = line
    end
    if open then lines[#lines + 1] = EllesmereUI.L("Pick a value on this tab to set it here too.") end
    return table.concat(lines, "\n")
end

-- The Per module line's sentence ("8 modules use this look. 3 keep their own
-- style's art. AuraBuff Reminders has its own setting.").
function Looks.Summary(tab)
    local fol, stk, own = 0, 0, {}
    for _, r in ipairs(Looks.Rows(tab)) do
        if r.state == "follows" then fol = fol + 1
        elseif r.state == "style" then stk = stk + 1
        elseif r.state == "differs" then own[#own + 1] = Text(r.def.label) end
    end
    local parts = {}
    if fol == 0 then parts[1] = EllesmereUI.L("No module uses this look.")
    elseif fol == 1 then parts[1] = EllesmereUI.L("1 module uses this look.")
    else parts[1] = EllesmereUI.Lf("%1$d modules use this look.", fol) end
    if stk == 1 then parts[#parts + 1] = EllesmereUI.L("1 keeps its own style's art.")
    elseif stk > 1 then parts[#parts + 1] = EllesmereUI.Lf("%1$d keep their own style's art.", stk) end
    if #own == 1 then parts[#parts + 1] = EllesmereUI.Lf("%1$s has its own setting.", own[1])
    elseif #own > 1 and #own <= 3 then parts[#parts + 1] = EllesmereUI.Lf("%1$s have their own settings.", table.concat(own, ", "))
    elseif #own > 3 then parts[#parts + 1] = EllesmereUI.Lf("%1$d modules have their own settings.", #own) end
    return table.concat(parts, " ")
end

-------------------------------------------------------------------------------
--  The note
-------------------------------------------------------------------------------
-- The note's parts (owner 2026-11-30: one short line, Undo first): the module
-- count ("4 modules", drawn in the accent), the rest of the line ("set Corner
-- Radius to 7") and the count's tooltip, one line per module: what each
-- written module had, then every skip with its reason.
function Looks.NoteParts(rec)
    local ctl = rec.ctl
    local n = 0
    for _ in pairs(rec.written) do n = n + 1 end
    local count
    if n == 0 then count = EllesmereUI.L("No modules")
    elseif n == 1 then count = EllesmereUI.L("1 module")
    else count = EllesmereUI.Lf("%1$d modules", n) end
    local line = EllesmereUI.Lf("set %1$s to %2$s", ControlLabel(ctl), Looks.ValueText(ctl, rec.value))
    local newKey = Looks.ValueKey(ctl, rec.value)
    local list = adapters[rec.tab] or {}
    local lines = {}
    for _, def in ipairs(list) do
        if rec.written[def.id] then
            local h = rec.had[def.id]
            if h and h.value ~= nil and h.key ~= newKey then
                lines[#lines + 1] = EllesmereUI.Lf("%1$s had %2$s.", Text(def.label), Looks.ValueText(ctl, h.value))
            else
                lines[#lines + 1] = EllesmereUI.Lf("%1$s changed.", Text(def.label))
            end
        end
    end
    for _, def in ipairs(list) do
        local s = rec.skipped[def.id]
        if s then
            for i = 1, #s do
                lines[#lines + 1] = EllesmereUI.Lf("%1$s skipped (%2$s).", Text(def.label), s[i])
            end
        end
    end
    return count, line, table.concat(lines, "\n"), n
end

-- The whole note as plain text: the line, then the tooltip's lines.
function Looks.NoteText(rec)
    if not rec then return "" end
    local count, line, detail = Looks.NoteParts(rec)
    local text = count .. " " .. line
    if detail ~= "" then text = text .. "\n" .. detail end
    return text
end

local function NoteFor(tab, ctls)
    local rec = held
    if not rec or rec.tab ~= tab then return nil end
    for i = 1, #ctls do
        if ctls[i] == rec.ctl then return rec end
    end
    return nil
end

local NOTE_H = 38

-- A fixed-height slot (the rows above never move) holding one line while a
-- record of one of ctls is held: "Undo  |  4 modules set Corner Radius to 7".
-- Undo and its divider only while the record wrote; the count in the accent,
-- its hover listing each module's old value and every skip.
function Looks.BuildNoteSlot(parent, y, tab, ctls)
    if EllesmereUI._prebuilding then return y - NOTE_H end
    local PP = EllesmereUI.PanelPP
    local row = CreateFrame("Frame", nil, parent)
    PP.Size(row, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, NOTE_H)
    PP.Point(row, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y)
    row._skipRowDivider = true
    row._searchIgnore = true
    local undo = EllesmereUI.BuildAccentLink(row, EllesmereUI.L("Undo"), function() Looks.Undo() end)
    undo:SetPoint("LEFT", row, "LEFT", 20, 0)
    local divider = EllesmereUI.MakeFont(row, 12, nil, 1, 1, 1, 0.3)
    divider:SetText("|")
    divider:SetPoint("LEFT", undo, "RIGHT", 8, 0)
    local detail = ""
    local count = EllesmereUI.BuildAccentLink(row, "", function() end, {
        onEnter = function(self)
            if detail ~= "" then EllesmereUI.ShowWidgetTooltip(self, detail) end
        end,
        onLeave = function() EllesmereUI.HideWidgetTooltip() end,
    })
    local fs = EllesmereUI.MakeFont(row, 12, nil, 1, 1, 1, 0.6)
    fs:SetPoint("LEFT", count, "RIGHT", 4, 0)
    fs:SetPoint("RIGHT", row, "RIGHT", -20, 0)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    local function Paint()
        local rec = NoteFor(tab, ctls)
        if rec and not Valid(rec) then
            Looks.Drop()
            rec = nil
        end
        if not rec then
            detail = ""
            undo:Hide(); divider:Hide(); count:Hide()
            fs:SetText("")
            return
        end
        local countText, line
        countText, line, detail = Looks.NoteParts(rec)
        local wrote = #rec.entries > 0
        undo:SetShown(wrote)
        divider:SetShown(wrote)
        count.fs:SetText(countText)
        count:SetWidth(math.ceil(count.fs:GetStringWidth()) + 2)
        count:ClearAllPoints()
        if wrote then count:SetPoint("LEFT", divider, "RIGHT", 8, 0)
        else count:SetPoint("LEFT", row, "LEFT", 20, 0) end
        count:Show()
        fs:SetText(line)
    end
    Paint()
    EllesmereUI.RegisterWidgetRefresh(Paint)
    return y - NOTE_H
end

-------------------------------------------------------------------------------
--  The look controls (DualRow halves)
-------------------------------------------------------------------------------
-- The Border Size slider's top: the one EllesmereUI.BorderPxSliderCfg uses.
local function BorderPxMax()
    local probe = EllesmereUI.BorderPxSliderCfg({
        getStep = function() return 0 end, setStep = function() end,
        getTex = function() return "solid" end, getPx = function() return nil end,
        setPx = function() end })
    return probe.max
end

local gradScratch = {}  -- [tab] = { endMode }: the End chips write here

local function ColorNow(tab)
    local v = Looks.Shown(tab, "borderColor")
    if type(v) ~= "table" then v = DefaultValue("borderColor") end
    return v
end
local lastCustom = {}   -- [tab] = the last custom color set this session

-- The custom (and gradient start) color the swatch shows.
local function CustomRGBA(tab)
    local v = ColorNow(tab)
    if v.mode == "custom" or v.mode == "gradient" then return v.r or 0, v.g or 0, v.b or 0, v.a or 1 end
    local c = lastCustom[tab]
    if c then return c.r, c.g, c.b, c.a end
    return 0, 0, 0, 1
end

-- A gradient value: the shown one (or one started from the custom color),
-- with over's fields on top; over.endMode = false clears the End mode.
local function Grad(tab, over)
    local v = ColorNow(tab)
    local g
    if v.mode == "gradient" then
        g = DeepCopy(v)
    else
        local r, gg, b, a = CustomRGBA(tab)
        g = { mode = "gradient", r = r, g = gg, b = b, a = a, dir = "HORIZONTAL", er = 1, eg = 1, eb = 1, ea = 1 }
    end
    for k, x in pairs(over or {}) do
        if x == false then g[k] = nil else g[k] = x end
    end
    g.mode = "gradient"
    return g
end

local function SetColor(tab, v)
    if v.mode == "custom" then lastCustom[tab] = { r = v.r, g = v.g, b = v.b, a = v.a or 1 } end
    Looks.SetAll(tab, "borderColor", v)
end

-- A picker opening (the custom swatch's color picker, the gradient picker):
-- what its Cancel puts back, taken as it opens. The picker calls it only
-- after it wrote. A Border Color record this opening made is undone; one
-- held before it opened (the picker's writes merged into it) gets the color
-- it showed then, which every module it reached had; nothing once another
-- control's change or the tab left took the record.
local function PickerRestore(tab)
    local before, recBefore = DeepCopy(ColorNow(tab)), held
    return function()
        local rec = held
        if not (rec and rec.tab == tab and rec.ctl == "borderColor") then return end
        if rec ~= recBefore then Looks.Undo() else Looks.SetAll(tab, "borderColor", before) end
    end
end

local function ColorSwatches(tab)
    local function ModeIs(m) return ColorNow(tab).mode == m end
    local out = {}
    for _, mode in ipairs(TABS[tab].modes) do
        if mode == "gradient" then
            local scratch = gradScratch[tab]
            if not scratch then
                scratch = {}
                gradScratch[tab] = scratch
            end
            local endModes = EllesmereUI.GradientEndModes(
                function()
                    local v = ColorNow(tab)
                    scratch.endMode = (v.mode == "gradient") and v.endMode or nil
                    return scratch
                end, "endMode",
                function() SetColor(tab, Grad(tab, { endMode = scratch.endMode or false })) end,
                { "class" })
            out[#out + 1] = { tooltip = "Gradient", hasAlpha = true,
                getValue = function()
                    local v = ColorNow(tab)
                    if v.mode == "gradient" then return v.er or 1, v.eg or 1, v.eb or 1, v.ea or 1 end
                    return 1, 1, 1, 1
                end,
                setValue = function(r, g, b, a) SetColor(tab, Grad(tab, { er = r, eg = g, eb = b, ea = a or 1, endMode = false })) end,
                gradientPicker = {
                    enabled = function() return ModeIs("gradient") end,
                    setEnabled = function(on)
                        if on then
                            SetColor(tab, Grad(tab))
                        elseif ModeIs("gradient") then
                            local r, g, b, a = CustomRGBA(tab)
                            SetColor(tab, { mode = "custom", r = r, g = g, b = b, a = a })
                        end
                    end,
                    dir = function()
                        local v = ColorNow(tab)
                        return (v.mode == "gradient" and v.dir) or "HORIZONTAL"
                    end,
                    setDir = function(d) SetColor(tab, Grad(tab, { dir = d })) end,
                    start = function() return CustomRGBA(tab) end,
                    setStart = function(r, g, b, a) SetColor(tab, Grad(tab, { r = r, g = g, b = b, a = a or 1 })) end,
                    startHasAlpha = true,
                    endModes = endModes,
                    snapshot = function() return PickerRestore(tab) end,
                } }
        elseif mode == "custom" then
            local function SetCustom(r, g, b, a) SetColor(tab, { mode = "custom", r = r, g = g, b = b, a = a or 1 }) end
            out[#out + 1] = { tooltip = "Custom Color", hasAlpha = true,
                getValue = function() return CustomRGBA(tab) end,
                setValue = SetCustom,
                -- The picker owns its rollback: a close without a change
                -- writes nothing (an unbound picker would write the color it
                -- opened on to every module), Cancel puts back what was there.
                bindPicker = function() return SetCustom, PickerRestore(tab) end,
                -- With the gradient on, a click only turns it off: that already
                -- picks Custom (its start color), so no picker opens.
                offOnly = function() return true end,
                onClick = function(self)
                    if not ModeIs("custom") then
                        local r, g, b, a = CustomRGBA(tab)
                        SetColor(tab, { mode = "custom", r = r, g = g, b = b, a = a })
                        return
                    end
                    if self._eabOrigClick then self._eabOrigClick(self) end
                end,
                refreshAlpha = function() return ModeIs("custom") and 1 or 0.3 end }
        elseif mode == "class" then
            out[#out + 1] = { tooltip = "Class Colored",
                getValue = function()
                    local r, g, b = EllesmereUI.GetPlayerClassColor()
                    return r, g, b, 1
                end,
                setValue = function() end,
                onClick = function() SetColor(tab, { mode = "class" }) end,
                refreshAlpha = function() return ModeIs("class") and 1 or 0.3 end }
        end
    end
    return out
end

-- Corner Radius (and its Sides cog) greyed only while a radius set-all would
-- reach no module: every instance of every available module on the tab meets
-- a gate (a Border Style that cannot round, Pixels or Pixels Textured, a
-- module switched off). While one module still rounds, the slider stays live
-- and the others are named in the skip note. The page's refresh after a
-- Border Style set-all re-reads it.
local RADIUS_STYLE_REQ = "This option requires the Solid, Glow or Shadow border style."
function Looks.RadiusBlocked(tab)
    local list = adapters[tab]
    if not list then return false end
    local v = tonumber(Looks.Shown(tab, "radius"))
    if not v or v <= 0 then v = 4 end
    local any = false
    for _, def in ipairs(list) do
        local c = def.controls and def.controls.radius
        if c and Available(def) then
            local insts = Instances(def, c)
            for i = 1, #insts do
                any = true
                if not Gate(def, c, "radius", insts[i], v) then return false end
            end
        end
    end
    return any
end

-- A DualRow half for one control of a tab. Its getValue shows Looks.Shown;
-- its setValue runs the set-all.
function Looks.ControlCfg(tab, ctl)
    if ctl == "radius" then
        return { type = "slider", text = "Corner Radius", min = 0, max = EllesmereUI.ROUNDED_MAX_RADIUS, step = 1,
            disabled = function() return Looks.RadiusBlocked(tab) end,
            disabledTooltip = RADIUS_STYLE_REQ, rawTooltip = true,
            getValue = function() return Looks.Shown(tab, ctl) end,
            setValue = function(v) Looks.SetAll(tab, ctl, math.floor(v + 0.5)) end }
    elseif ctl == "crop" then
        local row = EllesmereUI.CropRow(function() return Looks.Shown(tab, ctl) end, function() end)
        -- Live only while the icons crop (Icon Shape: Cropped, as most modules
        -- show it); the page's refresh after a set-all re-reads it. A standalone
        -- build with no Icon Shape has its cropping on the module's own pages.
        return { type = "slider", text = row.label, min = row.min, max = row.max, step = 1,
            tooltip = row.tooltip,
            disabled = function() return Offered(tab, "shape") and Looks.Shown(tab, "shape") ~= "cropped" end,
            disabledTooltip = "This option requires the Icon Shape to be Cropped.",
            getValue = function() return EllesmereUI.CropPercent(Looks.Shown(tab, ctl)) end,
            setValue = function(v) Looks.SetAll(tab, ctl, math.floor(v + 0.5)) end }
    elseif ctl == "borderStyle" then
        local values, order = EllesmereUI.GetBorderTextureDropdown()
        return { type = "dropdown", text = "Border Style", values = values, order = order,
            getValue = function() return Looks.Shown(tab, ctl) end,
            setValue = function(v) Looks.SetAll(tab, ctl, v) end }
    elseif ctl == "borderSize" then
        return { type = "slider", text = "Border Size", min = 0, max = BorderPxMax(), step = 1,
            getValue = function() return Looks.Shown(tab, ctl) end,
            setValue = function(v) Looks.SetAll(tab, ctl, math.floor(v + 0.5)) end }
    elseif ctl == "borderColor" then
        return { type = "multiSwatch", text = "Border Color",
            swatches = ColorSwatches(tab) }
    elseif ctl == "shape" then
        local values = {}
        for k, v in pairs(Looks.SHAPE_VALUES) do values[k] = v end
        local order = {}
        for i, k in ipairs(Looks.SHAPE_ORDER) do order[i] = k end
        return { type = "dropdown", text = "Icon Shape", values = values, order = order,
            getValue = function() return Looks.Shown(tab, ctl) end,
            setValue = function(v) Looks.SetAll(tab, ctl, v) end }
    elseif ctl == "texture" then
        local cat = Looks.TextureList()
        local values, order = EllesmereUI._CopyBarDD(cat.names, cat.order, cat.lookup, false)
        return { type = "dropdown", text = "Bar Texture", values = values, order = order,
            getValue = function() return Looks.Shown(tab, ctl) end,
            setValue = function(v) Looks.SetAll(tab, ctl, v) end }
    end
end

-- The tab's section: its header, its look rows and the note slot under them.
function Looks.BuildLookRows(parent, y, tab)
    local W = EllesmereUI.Widgets
    local t = TABS[tab]
    if not t then return y end
    local _, h = W:SectionHeader(parent, t.header, y);  y = y - h
    local rowCtls = {}
    for _, pair in ipairs(t.rows) do
        local right = pair[2] and Looks.ControlCfg(tab, pair[2]) or EllesmereUI.BlankRowCfg()
        local row
        row, h = W:DualRow(parent, y, Looks.ControlCfg(tab, pair[1]), right);  y = y - h
        rowCtls[#rowCtls + 1] = pair[1]
        if pair[2] then rowCtls[#rowCtls + 1] = pair[2] end
        -- A control's inline cog (outside every prebuild guard: the cog
        -- registers its rows for the search and builds nothing then).
        -- Options undo: the control's steps keep each module's own values
        -- (Looks.UndoRecord), never a set-all replay of the shown value.
        for side, ctl in ipairs(pair) do
            if row then row[side == 1 and "_leftRegion" or "_rightRegion"]._undoRecord = Looks.UndoRecord end
            local cogCtl = t.cogs and t.cogs[ctl]
            if cogCtl and row then
                Looks.BuildControlCog(row[side == 1 and "_leftRegion" or "_rightRegion"], tab, ctl, cogCtl)
                rowCtls[#rowCtls + 1] = cogCtl
            end
        end
    end
    return Looks.BuildNoteSlot(parent, y, tab, rowCtls)
end

-- The inline cog a control's row carries (TABS[tab].cogs): Corner Radius
-- Sides on the Bars tab's Corner Radius, the module cogs' own row
-- (EllesmereUI.RoundedCornerRows) over the set-all, so a pick reaches every
-- bar with sides of its own as each module's cog writes it. No capture
-- region: the Appearance tabs' controls are never Spec Override slots.
function Looks.BuildControlCog(rgn, tab, ctl, cogCtl)
    if not rgn or cogCtl ~= "corners" then return end
    EllesmereUI.BuildInlineCog(rgn, {
        title = ControlLabel(ctl), tip = ControlLabel(cogCtl),
        disabled = function() return Looks.RadiusBlocked(tab) end,
        disabledTooltip = RADIUS_STYLE_REQ,
        rows = EllesmereUI.RoundedCornerRows({},
            function() return Looks.Shown(tab, cogCtl) end,
            function(v) Looks.SetAll(tab, cogCtl, v) end),
    })
end

-------------------------------------------------------------------------------
--  The style banner
-------------------------------------------------------------------------------
-- The styles other than EllesmereUI Style one adapter renders (its profile's,
-- then each instance's with a style of its own), each once, in order; into
-- out when given (seen: the names out holds). The Theme page's banner walks
-- the same list across its tabs.
function Looks.StockStyles(def, out, seen)
    out, seen = out or {}, seen or {}
    local function Add(lbl)
        if lbl and not seen[lbl] then
            seen[lbl] = true
            out[#out + 1] = lbl
        end
    end
    Add(StockLabel(def, nil))
    local insts = Instances(def, nil)
    for i = 1, #insts do
        if insts[i].style then Add(StockLabel(def, insts[i])) end
    end
    return out
end

-- The available adapters that render another style: { label, styles = {...} }.
local function StockModules(tab)
    local out = {}
    for _, def in ipairs(adapters[tab] or {}) do
        if Available(def) then
            local styles = Looks.StockStyles(def)
            if #styles > 0 then out[#out + 1] = { label = Text(def.label), styles = styles } end
        end
    end
    return out
end

function Looks.BannerText(tab, suffix)
    local mods = StockModules(tab)
    if #mods == 0 then return nil end
    local one, names = nil, {}
    for _, m in ipairs(mods) do
        for _, s in ipairs(m.styles) do
            if one == nil then one = s elseif one ~= s then one = false end
        end
    end
    local s
    if one then
        for i, m in ipairs(mods) do names[i] = m.label end
        if #mods == 1 then s = EllesmereUI.Lf("%1$s uses %2$s, so this look skips it.", names[1], one)
        else s = EllesmereUI.Lf("%1$s use %2$s, so this look skips them.", table.concat(names, ", "), one) end
    else
        for i, m in ipairs(mods) do names[i] = m.label .. " (" .. table.concat(m.styles, ", ") .. ")" end
        if #mods == 1 then s = EllesmereUI.Lf("%1$s uses another style, so this look skips it.", names[1])
        else s = EllesmereUI.Lf("%1$s use other styles, so this look skips them.", table.concat(names, ", ")) end
    end
    if suffix and suffix ~= "" then s = s .. " " .. suffix end
    return s
end

-- One row under the tab bar naming the modules on another style, with Open
-- Style; nothing while every module renders EllesmereUI Style (latched for
-- the session, so a build-time decision).
local function OpenStyle()
    EllesmereUI:NavigateToElementSettings(EllesmereUI.APPEARANCE_KEY, "Style")
end

function Looks.BuildStyleBanner(parent, y, tab, suffix)
    local text = Looks.BannerText(tab, suffix)
    if not text then return y end
    -- The shared banner row (it advances alone in the search prebuild).
    y = EllesmereUI.BuildNoteRow(parent, y, text,
        { banner = true, button = { text = "Open Style", onClick = OpenStyle } })
    return y - 10
end

-- The look tabs' last line, the active theme (EUI_Appearance_Theme.lua; not in
-- a standalone build whose module takes no theme).
function Looks.BuildThemeFooter(parent, y)
    local build = _G._EUI_BuildAppearanceThemeFooter
    return build and build(parent, y) or y
end

-------------------------------------------------------------------------------
--  The preview host: built once, placed in the page's content header on every
--  header build (the panel's preview strip, as every module's preview: the
--  header draws the tint and divider, the host no background of its own),
--  painted after every build, refresh, set-all and Undo. The page's scroll
--  content takes no room for it.
-------------------------------------------------------------------------------
-- The look tabs, and the Text and Colors pages, which show a preview with no
-- look rows.
local PREVIEW_PAGES = { text = true, colors = true }
function Looks.RegisterPreview(tab, spec)
    if (TABS[tab] or PREVIEW_PAGES[tab]) and spec then previews[tab] = { spec = spec } end
end

-- The content header's builder for a tab's preview (nil while none is
-- registered), made once per preview: the page sets it, and the Appearance
-- shell's getHeaderBuilder hands it back for a cached page whose header was
-- dropped.
function Looks.HeaderBuilder(tab)
    local p = previews[tab]
    -- A look tab whose preview draws nothing of a standalone build's module has none.
    if not p or (TABS[tab] and not EllesmereUI._Offers("samples", tab)) then return nil end
    if p.header then return p.header end
    p.header = function(header, width)
        local h = p.spec.height or 120
        local PP = EllesmereUI.PanelPP
        local host = p.host
        if not host then
            host = CreateFrame("Frame")
            host._searchIgnore = true  -- the inline search never hides it
            p.host = host
        end
        host:Hide()
        host:SetParent(header)
        -- On a kept header root the host rides it as an attachment: the
        -- root's next dress hides it and never moves it to the graveyard.
        EllesmereUI._Pool.Attach(header, host)
        host:ClearAllPoints()
        PP.Size(host, width, h)
        PP.Point(host, "TOPLEFT", header, "TOPLEFT", 0, 0)
        host:SetFrameLevel(header:GetFrameLevel() + 2)
        host:Show()
        if not p.built then
            p.built = true
            Call(p.spec.build, host)
        end
        if p.spec.paint then
            Call(p.spec.paint, host)
            EllesmereUI.RegisterWidgetRefresh(function()
                if host:GetParent() == header and host:IsShown() then Call(p.spec.paint, host) end
            end)
        end
        return h
    end
    return p.header
end

function Looks.BuildPreview(parent, y, tab)
    if EllesmereUI._prebuilding then return y end
    local hb = Looks.HeaderBuilder(tab)
    if hb then EllesmereUI:SetContentHeader(hb) end
    return y
end

-------------------------------------------------------------------------------
--  The Per module line: one card, open until clicked shut (session only;
--  owner 2026-11-30, the dev's feedback: the Glows page's rows), its sentence
--  as the description; one row per module with a status dot and word (the
--  module's values on hover) and Open Settings.
-------------------------------------------------------------------------------
local pmShut = {}   -- [tab] = true while clicked shut (session only)
-- The card's expand table: open unless shut (the card writes the flip).
local pmOpen = setmetatable({}, {
    __index = function(_, tab) return not pmShut[tab] end,
    __newindex = function(_, tab, v) pmShut[tab] = (not v) or nil end,
})
local ALL_OPEN = setmetatable({}, { __index = function() return true end })

local function OpenModule(def)
    local o = def.open
    if type(o) == "function" then
        EllesmereUI:NavigateToElementSettings(o())
    elseif type(o) == "table" then
        EllesmereUI:NavigateToElementSettings(o[1], o[2], o[3], o[4], o[5])
    end
end

local function RowLabel(def)
    local s = Text(def.label)
    local sub = def.sub and Text(def.sub)
    if sub and sub ~= "" then s = s .. "  " .. EllesmereUI.COLOR_CODES.DIM .. sub .. "|r" end
    return s
end

-- A row's hover over a module that differs: its own values and why a pick on
-- the tab leaves them (Looks.CustomTip), read from the rows at hover. One
-- function per tab and adapter for the session.
local tipFns = {}
local function DiffTip(tab, id)
    local t = tipFns[tab]
    if not t then
        t = {}
        tipFns[tab] = t
    end
    local fn = t[id]
    if not fn then
        fn = function()
            for _, r in ipairs(Looks.Rows(tab)) do
                if r.def.id == id then return r.state == "differs" and Looks.CustomTip(tab, r) or nil end
            end
            return nil
        end
        t[id] = fn
    end
    return fn
end

-- A Per module row's status: its word, the dot's color and the hover.
local function RowStatus(tab, r)
    local SC = EllesmereUI.STATUS_COLORS
    if r.state == "follows" then return EllesmereUI.L("Follows"), SC.green, nil end
    if r.state == "differs" then return EllesmereUI.L("Differs"), SC.amber, DiffTip(tab, r.def.id) end
    if r.state == "style" then
        return r.styleLabel or "", SC.grey, EllesmereUI.Lf("Keeps its own art (%1$s)", r.styleLabel or "")
    end
    return EllesmereUI.L("Not set by this look"), SC.grey, nil
end

local ROW_H = 40   -- EllesmereUI.BuildLinkRow's height

local function BuildRows(parent, y, W, tab, extra)
    local rows = Looks.Rows(tab)
    -- The rows hold nothing the search indexes: the prebuild only advances
    -- (what extra builds, the texture cards, is indexed).
    if EllesmereUI._prebuilding then
        y = y - ROW_H * #rows
        if extra then y = extra(parent, y, W) or y end
        return y
    end
    local built = {}
    for i, r in ipairs(rows) do
        local def = r.def
        local word, color, tip = RowStatus(tab, r)
        local row
        y, row = EllesmereUI.BuildLinkRow(parent, y, RowLabel(def), nil, nil, nil, nil, {
            status = word, dot = color, statusTip = tip, onClick = function() OpenModule(def) end })
        built[i] = { id = def.id, row = row }
    end
    if #built > 0 then
        EllesmereUI.RegisterWidgetRefresh(function()
            local now = Looks.Rows(tab)
            for i, b in ipairs(built) do
                local r = now[i]
                if r and r.def.id == b.id and b.row and b.row.SetStatus then b.row:SetStatus(RowStatus(tab, r)) end
            end
        end)
    end
    if extra then y = extra(parent, y, W) or y end
    return y
end

-- The Per module line's glyph: three short bars, a list (the Text tab's
-- Per module line, EUI_Fonts_Options.lua, wears it too).
function Looks.PerModuleGlyph(hdr)
    local PP = EllesmereUI.PanelPP
    for i = 0, 2 do
        local bar = hdr:CreateTexture(nil, "ARTWORK")
        bar:SetColorTexture(1, 1, 1, 0.45)
        PP.Size(bar, 14, 2)
        PP.Point(bar, "LEFT", hdr, "LEFT", 20, 4 - i * 4)
    end
end

function Looks.BuildPerModule(parent, y, W, tab, extra)
    -- key: the tab (pmOpen is the card's own expand table)
    local tile = { key = tab, display = EllesmereUI.L("Per module"), desc = Looks.Summary(tab) }
    tile.buildContent = function(par, yy, WW) return BuildRows(par, yy, WW, tab, extra) end
    y = EllesmereUI.BuildModuleCard(parent, y, W, tile, {
        enabled = true, noSearch = true, descW = 600,
        -- The search prebuild indexes what the card holds (the pages lane's
        -- texture cards); a deep link opens the card first (below).
        expanded = EllesmereUI._prebuilding and ALL_OPEN or pmOpen,
        glyph = Looks.PerModuleGlyph,
    })
    if not EllesmereUI._prebuilding and tile._descFS then
        local fs = tile._descFS
        EllesmereUI.RegisterWidgetRefresh(function() fs:SetText(Looks.Summary(tab)) end)
    end
    return y
end

-- The section's look tabs by page name.
local PAGE_TAB = {}
for tab, t in pairs(TABS) do PAGE_TAB[t.page] = tab end
Looks.PAGE_TAB = PAGE_TAB

-- Sections of a look tab that sit outside its Per module card (a deep link
-- to one leaves the card closed): the look rows' header, and any the page
-- adds (Looks.TopSection).
local topSections = {}
for tab, t in pairs(TABS) do topSections[tab] = { [t.header] = true } end
function Looks.TopSection(tab, name)
    if topSections[tab] and name then topSections[tab][name] = true end
end
local function IsTopSection(tab, name)
    local set = topSections[tab]
    if not (set and name) then return false end
    if set[name] then return true end
    for k in pairs(set) do
        if EllesmereUI.L(k) == name then return true end
    end
    return false
end
Looks.IsTopSection = IsTopSection

-------------------------------------------------------------------------------
--  Hooks: a deep link into a look tab with a section opens its Per module
--  card first (its rows and cards are built only while it is open); the
--  panel closing drops the record.
-------------------------------------------------------------------------------
do
    local origNav = EllesmereUI.NavigateToElementSettings
    function EllesmereUI:NavigateToElementSettings(moduleName, pageName, sectionName, preSelectFn, highlightText)
        -- The original refuses in combat: no page state changes then.
        if InCombatLockdown() then
            return origNav(self, moduleName, pageName, sectionName, preSelectFn, highlightText)
        end
        local m, p = EllesmereUI._ResolveMovedPage(moduleName, pageName, sectionName)
        local tab = (m == EllesmereUI.APPEARANCE_KEY) and PAGE_TAB[p]
        if tab and (sectionName or highlightText) and pmShut[tab]
           and not IsTopSection(tab, sectionName) then
            pmShut[tab] = nil
            EllesmereUI:InvalidatePageCache()
        end
        return origNav(self, moduleName, pageName, sectionName, preSelectFn, highlightText)
    end
end

-- The panel closed (not the UI hidden with it open): the tab is left.
EllesmereUI:RegisterOnHide(function()
    local mf = EllesmereUI._mainFrame
    if mf and mf:IsShown() then return end
    if held then Looks.Drop() end
end)

-------------------------------------------------------------------------------
--  For the theme engine (EUI_Appearance_Themes.lua): the same gates, capture
--  test, adapter calls and refresh the look controls use
--  (.tools/appearance-tab/STAGE3_CONTRACT.md section 13).
-------------------------------------------------------------------------------
Looks.Gate = Gate
Looks.CapturedIn = CapturedIn
Looks.FKey = FKey
Looks.Call = Call
Looks.Same = Same
-- The engine's write generation (every set-all, flush and record drop).
function Looks.Gen() return writeGen end
-- An adapter whose refresh the next flush runs (once).
function Looks.MarkDirty(def) if def then dirty[def] = true end end
