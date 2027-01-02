if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Appearance_Themes.lua -- the Appearance themes (EllesmereUI._Themes):
--  Clean, Soft, Pixels, Nightfall (id night), Class and Bold as click-to-apply looks beside
--  My Custom Setup, the player's own. The contract every other lane builds on
--  is .tools/appearance-tab/STAGE3_CONTRACT.md (keep the two in step); the
--  readable copy of the built-in values is THEME_VALUES.md beside it.
--
--  A theme adds no setting: a click mass-sets the settings that already exist
--  through the look adapters' own picks (EUI_Appearance_Looks.lua), only where
--  a module's value differs, with every look gate (another style, a value the
--  module lacks, its own skips, keys a Spec or Conditional Override holds).
--  Before anything is written, the look being left is banked in each module's
--  own profile data (home._themeBank): My Custom Setup as a snapshot of every
--  look key that is not at its default, a theme as the player's own edits to
--  it. Going back writes the bank raw (unset stays unset), so no switch loses a
--  value. Themes.Adopt makes the theme in use My Custom Setup, writing no
--  setting. Nothing is saved until a card is clicked, and nothing here runs
--  while the panel is closed (but for the one note a record from before the
--  notes takes: Themes.TakeNotes).
-------------------------------------------------------------------------------

local Looks = EllesmereUI._Looks

local Themes = {}
EllesmereUI._Themes = Themes

local UNSET = Looks.UNSET
local Call = Looks.Call
local Same = Looks.Same

local RECORD = "_themeBank"
local CUSTOM = "custom"
-- Entry separators: id / key, a side table without a path, the style slot.
local IDS, SIDE, SLOT = "\30", "\29", "\31"
local DARK_ID = "!dark"

Themes.RECORD_KEY = RECORD
Themes.CUSTOM = CUSTOM
-- The cards, left to right.
Themes.ORDER = { CUSTOM, "clean", "soft", "pixels", "night", "class", "bold" }
-- The built-in looks, in the order a derived match names them.
local LOOKS = { "clean", "soft", "pixels", "night", "class", "bold" }
local TAB_ORDER = { "icons", "bars", "windows" }
-- A look loads control by control: a Border Style pick resets the size and
-- color, and the radius and color gates read the style an earlier pick set.
local LOAD_ORDER = { "shape", "borderStyle", "borderSize", "borderColor", "radius", "crop", "texture" }
-- The controls a My Custom Setup snapshot covers, by instance.
local CODE = { radius = "r", crop = "c", borderStyle = "s", borderSize = "z", borderColor = "b", shape = "h", texture = "t" }

local function DeepCopy(v) return EllesmereUI.Lite.DeepCopy(v) end

local function Text(v)
    if type(v) == "function" then return v() or "" end
    return v or ""
end

-------------------------------------------------------------------------------
--  The built-in themes (THEME_VALUES.md). Per tab, a value per control in the
--  look engine's unit; a control a theme leaves out is never written by it.
--  Clean has no table: its value is each instance's module default.
-------------------------------------------------------------------------------
local function Custom(r, g, b) return { mode = "custom", r = r, g = g, b = b, a = 1 } end
local CLASS = { mode = "class" }

local THEMES = {
    clean = { clean = true, dark = false },
    -- Shadow and Pixels are textured styles: their own pick sets each
    -- module's size and color for them (a pixel size would differ per screen).
    -- What a click left there is noted in the record (NoteOf), so a change
    -- since is the player's own.
    soft = { dark = false,
        icons   = { radius = 8, crop = 10, borderStyle = "shadow", shape = "none" },
        bars    = { radius = 8, borderStyle = "shadow", texture = "glass" },
        windows = { radius = 8, borderStyle = "shadow" } },
    pixels = { dark = false,
        icons   = { radius = 0, crop = 10, borderStyle = "pixels", shape = "none" },
        bars    = { radius = 0, borderStyle = "pixels", texture = "pixels-fill" },
        windows = { radius = 0, borderStyle = "pixels" } },
    night = { dark = true,
        icons   = { radius = 4, crop = 10, borderStyle = "solid", borderSize = 1, borderColor = Custom(0, 0, 0), shape = "none" },
        bars    = { radius = 4, borderStyle = "solid", borderSize = 1, borderColor = Custom(0, 0, 0), texture = "matte" },
        windows = { radius = 4, borderStyle = "solid", borderSize = 1, borderColor = Custom(0.1, 0.1, 0.1) } },
    class = { dark = false,
        icons   = { radius = 0, crop = 10, borderStyle = "solid", borderSize = 1, borderColor = CLASS, shape = "none" },
        bars    = { radius = 0, borderStyle = "solid", borderSize = 1, borderColor = CLASS, texture = "glass" },
        windows = { radius = 0, borderStyle = "solid", borderSize = 1, borderColor = CLASS } },
    bold = { dark = false,
        icons   = { radius = 0, crop = 10, borderStyle = "solid", borderSize = 3, borderColor = Custom(0, 0, 0), shape = "none" },
        bars    = { radius = 0, borderStyle = "solid", borderSize = 3, borderColor = Custom(0, 0, 0), texture = "plating" },
        windows = { radius = 0, borderStyle = "solid", borderSize = 3, borderColor = Custom(0, 0, 0) } },
}

-- A card's name and its line (translated).
function Themes.Info(id)
    if id == CUSTOM then
        return EllesmereUI.L("My Custom Setup"), EllesmereUI.L("Your own look, exactly as you set it. Kept safe while you try a theme.")
    elseif id == "clean" then
        return EllesmereUI.L("Clean"), EllesmereUI.L("Square corners, thin black borders, flat bars. The EllesmereUI default.")
    elseif id == "soft" then
        return EllesmereUI.L("Soft"), EllesmereUI.L("Rounded corners, soft shadows and Glass bars.")
    elseif id == "pixels" then
        return EllesmereUI.L("Pixels"), EllesmereUI.L("Pixels borders and Pixels Fill bars, a crisp retro edge.")
    elseif id == "night" then
        return EllesmereUI.L("Nightfall"), EllesmereUI.L("Dark Mode bars, Matte texture and dark window borders.")
    elseif id == "class" then
        return EllesmereUI.L("Class"), EllesmereUI.L("Class Colored borders with Glass bars.")
    elseif id == "bold" then
        return EllesmereUI.L("Bold"), EllesmereUI.L("Thick borders and Plating bars that read from across the screen.")
    end
    return tostring(id), ""
end

-- The footer's name of a look ("Soft", "Soft (edited)").
function Themes.Label(id, edited)
    local name = Themes.Info(id)
    if edited then return EllesmereUI.Lf("%1$s (edited)", name) end
    return name
end

-- A copy of a theme's built-in value (nil for Clean, My Custom Setup and a
-- control the theme leaves alone).
function Themes.Value(id, tab, ctl)
    local t = THEMES[id]
    local v = t and t[tab] and t[tab][ctl]
    if v == nil then return nil end
    return DeepCopy(v)
end

-- Whether a theme turns Dark Mode on (nil for My Custom Setup).
function Themes.Dark(id)
    local t = THEMES[id]
    if t then return t.dark end
    return nil
end

function Themes.IsTheme(id) return THEMES[id] ~= nil end

-------------------------------------------------------------------------------
--  Dark Mode: each provider's raw keys (EllesmereUI_Colors.lua providers). Its
--  off path cannot restore a mixed state (Unit Frames sets every unit, Raid
--  Frames puts back its stash or "class"), so the keys are banked and
--  restored raw. add(table, path from the profile root or nil, key).
--  The options undo of a Dark Mode tick keeps the same keys (Themes.DARK,
--  EUI_Appearance_Bars.lua).
-------------------------------------------------------------------------------
local DARK_UNITS = { "player", "target", "focus", "targettarget", "focustarget", "pet", "boss" }
local DARK = {
    unitFrames = {
        folder = "EllesmereUIUnitFrames",
        label = function() return EllesmereUI.L("Unit Frames") end,
        keys = function(p, add)
            add(p, nil, "darkTheme")
            for i = 1, #DARK_UNITS do
                local s = rawget(p, DARK_UNITS[i])
                if type(s) == "table" then add(s, { DARK_UNITS[i] }, "darkTheme") end
            end
        end,
    },
    raidFrames = {
        folder = "EllesmereUIRaidFrames",
        label = function() return EllesmereUI.L("Raid & Party Frames") end,
        keys = function(p, add)
            add(p, nil, "healthColorMode")
            -- Present only while the party color section is its own: restored
            -- raw, never made.
            add(p, nil, "party_healthColorMode")
            add(p, nil, "partyTargetHealthColorMode")
            add(p, nil, "_darkPrevHealthColorMode")
            add(p, nil, "_darkPrevPartyHealthColorMode")
            add(p, nil, "_darkPrevPartyTargetHealthColorMode")
            local pf = rawget(p, "petFrames")
            if type(pf) == "table" then
                add(pf, { "petFrames" }, "healthColorMode")
                add(pf, { "petFrames" }, "_darkPrevHealthColorMode")
            end
        end,
    },
    resourceBars = {
        folder = "EllesmereUIResourceBars",
        label = function() return EllesmereUI.L("Resource & Cast Bars") end,
        keys = function(p, add)
            local s = rawget(p, "secondary")
            if type(s) == "table" then add(s, { "secondary" }, "darkTheme") end
        end,
    },
}
Themes.DARK = DARK

-------------------------------------------------------------------------------
--  One operation's view (a switch, a reset, a state read): the captured set,
--  the defaults index and every theme-owned pair, grouped by home.
-------------------------------------------------------------------------------
local function Registry()
    local reg = EllesmereUI.Lite and EllesmereUI.Lite._dbRegistry
    return type(reg) == "table" and reg or {}
end

-- Every live table of a registered Lite db that has a defaults table, mapped
-- to it (the live profile holds the defaults merged in, at the same places):
-- the lookup's fallback for a table its path does not reach.
local function DefaultsIndex()
    local idx = {}
    local function Walk(live, dflt, depth)
        if idx[live] == nil then idx[live] = dflt end
        if depth >= 12 then return end
        for k, dv in pairs(dflt) do
            if type(dv) == "table" then
                local lv = rawget(live, k)
                if type(lv) == "table" then Walk(lv, dv, depth + 1) end
            end
        end
    end
    local reg = Registry()
    for i = 1, #reg do
        local db = reg[i]
        if type(db) == "table" and type(db.profile) == "table" and type(db._profileDefaults) == "table" then
            Walk(db.profile, db._profileDefaults, 0)
        end
    end
    return idx
end

-- The walk's answers, kept across operations (every derive of the state
-- looks them up again): live table -> its defaults table, or false where it
-- has none. Dropped when the profile or the set of dbs changes; a table the
-- kept answers do not know (made since) walks again, once per operation.
local idxCache, idxKey = setmetatable({}, { __mode = "k" }), nil

local function FullDefaults(op, t)
    local key = tostring(EllesmereUI.GetActiveProfileName()) .. ":" .. #Registry()
    if key ~= idxKey then
        idxCache = setmetatable({}, { __mode = "k" })
        idxKey = key
    end
    local d = idxCache[t]
    if d ~= nil then return d end
    if not op.full then
        op.full = DefaultsIndex()
        for live, dflt in pairs(op.full) do idxCache[live] = dflt end
    end
    d = op.full[t] or false
    idxCache[t] = d
    return d
end

local function LiteDB(folder)
    local reg = Registry()
    for i = 1, #reg do
        local db = reg[i]
        if type(db) == "table" and db.folder == folder and type(db.profile) == "table" then return db end
    end
    return nil
end

local function LiteProfile(folder)
    local db = LiteDB(folder)
    return db and db.profile
end

-- The defaults table of a live table, or nil: its path walked from its
-- module's Lite root beside the defaults (an override path: folder and
-- segments from the module's profile root), confirmed by reaching the same
-- table; else the walk of every db (FullDefaults: kept across operations). A
-- table outside every Lite db (a bank home of its own) has none.
local function DefaultsOf(op, t, folder, path, outside)
    if type(t) ~= "table" then return nil end
    local d = op.dmap[t]
    if d ~= nil then return d or nil end
    if outside then
        op.dmap[t] = false
        return nil
    end
    if folder and type(path) == "table" then
        local db = op.dbs[folder]
        if db == nil then
            db = LiteDB(folder) or false
            op.dbs[folder] = db
        end
        if db and type(db._profileDefaults) == "table" then
            local live, dflt = db.profile, db._profileDefaults
            for i = 1, #path do
                if type(live) ~= "table" or type(dflt) ~= "table" then
                    live = nil
                    break
                end
                live, dflt = rawget(live, path[i]), rawget(dflt, path[i])
            end
            if live == t then d = (type(dflt) == "table") and dflt or false end
        end
    end
    if d == nil then d = FullDefaults(op, t) end
    op.dmap[t] = d
    return d or nil
end

local function Join(p)
    local parts = {}
    for i = 1, #p do parts[i] = tostring(p[i]) end
    return table.concat(parts, IDS)
end

-- The instance's lasting address inside its home: its bankPath, else its
-- override path when no segment is an index (an index moves when an earlier
-- element is deleted).
local function BankId(inst)
    local p = inst.bankPath
    if type(p) == "string" then
        if p == "" then return nil end
        return p
    end
    if type(p) ~= "table" then
        p = inst.path
        if type(p) ~= "table" then return nil end
        for i = 1, #p do
            if type(p[i]) ~= "string" then return nil end
        end
    end
    if #p == 0 then return "~" end
    return Join(p)
end

-- Bar Texture on a module whose profile picks another style: a texture the
-- style keeps per look goes to its EllesmereUI style slot ("slot"), or is
-- left when there is none or the adapter cannot name its key ("noslot"); a
-- texture the style does not keep per look (the adapter's slotKey answers
-- false, or the style keeps no slots) is written live, as on EllesmereUI
-- Style. A live texture keeps its slot key for the EllesmereUI value it banks.
local function Route(p)
    if p.ctl ~= "texture" then return end
    local styleKey = p.inst.style or p.def.style
    if not styleKey then return end
    local BS = EllesmereUI.BlizzStyle
    local sk = p.c.slotKey and Call(p.c.slotKey, p.inst)
    local known, live
    if sk == false then
        live = true
    elseif type(sk) == "string" and BS.IsSlotKey(styleKey, sk) then
        known = sk
    elseif sk == nil then
        live = not BS.HasSlots(styleKey)
    end
    if BS.ProfileStyle(styleKey) == "eui" then
        p.slotKey = known
        return
    end
    if live then return end
    local slot = known and BS.EuiSlot(styleKey)
    if slot then
        p.route, p.slot, p.slotKey = "slot", slot, known
    else
        p.route = "noslot"
    end
end

local function NewOp()
    return {
        homes = {}, list = {}, dmap = {}, dbs = {}, cap = Looks.BuildCaptured(),
        cur = {}, clean = {}, ent = {}, shadow = {},
        unowned = {}, skipped = {}, skipOrder = {}, written = {}, darkChanged = false,
    }
end

local function HomeOf(op, home, label, folder)
    local H = op.homes[home]
    if not H then
        H = { home = home, label = label, folder = folder, pairs = {}, defs = {} }
        op.homes[home] = H
        op.list[#op.list + 1] = H
    end
    return H
end

-- One control's instances of one adapter as pairs, grouped by home. With
-- only (a relisting), just that home's instances the pairs do not hold yet.
local function AddPairs(op, def, tab, ctl, prof, only)
    local c = def.controls and def.controls[ctl]
    if not (c and c.set) then return end
    local have
    if only then
        have = {}
        for _, p in ipairs(only.pairs) do
            if p.def == def and p.ctl == ctl then have[p.id] = true end
        end
    end
    local insts = Looks.Instances(def, c)
    for i = 1, #insts do
        local inst = insts[i]
        local home = inst.bankHome or prof
        if type(home) == "table" and (not only or home == only.home) then
            local id = BankId(inst)
            if id then
                if not (have and have[id]) then
                    local H = only or HomeOf(op, home, Text(def.label), inst.folder or def.folder)
                    H.defs[def] = tab
                    local p = { def = def, c = c, ctl = ctl, tab = tab, inst = inst, id = id, code = CODE[ctl] }
                    Route(p)
                    H.pairs[#H.pairs + 1] = p
                end
            elseif not only then
                local lbl = Text(def.label)
                if not op.unowned[lbl] then
                    op.unowned[lbl] = true
                    op.unowned[#op.unowned + 1] = lbl
                end
            end
        end
    end
end

local function Collect(op)
    for _, tab in ipairs(TAB_ORDER) do
        local tdef = Looks.TABS[tab]
        for _, def in ipairs(Looks.Adapters(tab)) do
            if def.theme ~= false and Looks.Available(def) then
                local prof = def.profile and Call(def.profile)
                for _, ctl in ipairs(tdef.ctls) do AddPairs(op, def, tab, ctl, prof) end
            end
        end
    end
    local NS = EllesmereUI._ModuleNS
    for _, prov in ipairs(EllesmereUI._darkModeToggles or {}) do
        local spec = DARK[prov.id]
        if spec and NS and NS[spec.folder] ~= nil then
            local prof = LiteProfile(spec.folder)
            if prof then
                local H = HomeOf(op, prof, spec.label(), spec.folder)
                H.dark = { prov = prov, spec = spec, prof = prof }
            end
        end
    end
    return op
end

-------------------------------------------------------------------------------
--  Values
-------------------------------------------------------------------------------
local function VK(ctl, v) return Looks.ValueKey(ctl, v) end

-- What the pair shows now: the slot's value for a slot texture, else get.
local function CurNow(p)
    if p.route == "slot" then return rawget(p.slot, p.slotKey) end
    if p.route == "noslot" or not p.c.get then return nil end
    return Call(p.c.get, p.inst)
end
local function Cur(op, p)
    local v = op.cur[p]
    if v == nil then
        v = CurNow(p)
        if v == nil then v = UNSET end
        op.cur[p] = v
    end
    if v == UNSET then return nil end
    return v
end

-- What the pair draws from its module's defaults: its get over a copy of the
-- instance's defaults table (the unset state where it has none).
local function CleanValue(op, p)
    local m = op.clean[p]
    if m ~= nil then
        if m == UNSET then return nil end
        return m
    end
    local inst = p.inst
    local src = inst.defaults
        or DefaultsOf(op, inst.tbl, inst.folder or p.def.folder, inst.path, inst.bankHome ~= nil and inst.path == nil)
    local copy = src and op.shadow[src]
    if src and not copy then
        copy = DeepCopy(src)
        op.shadow[src] = copy
    end
    local shadow = {}
    for k, x in pairs(inst) do shadow[k] = x end
    shadow.tbl = copy or {}
    local v = p.c.get and Call(p.c.get, shadow)
    op.clean[p] = (v == nil) and UNSET or v
    return v
end

-- A look's value for a pair: UNSET writes nil into a style slot (its install
-- default); nil = the look does not set this pair.
local function ThemeValue(op, look, p)
    local t = THEMES[look]
    if not t then return nil end
    if t.clean then
        if p.route == "slot" then return UNSET end
        return CleanValue(op, p)
    end
    local tv = t[p.tab]
    return tv and tv[p.ctl]
end

-- The look reaches the pair: not a shape control on another rendered style,
-- not a texture whose style keeps it.
local function Counted(p)
    if p.route == "noslot" then return false end
    if p.route == "slot" then return true end
    if Looks.CONTROLS[p.ctl].shape and Looks.StockLabel(p.def, p.inst) then return false end
    return true
end

-- A slot texture meets only the adapter's supports: the module renders
-- another style, so its own skips answer for that style.
local function SlotSupports(p, tv)
    local sup = p.c.supports
    if sup == nil or tv == UNSET then return true end
    if type(sup) == "function" then return Call(sup, p.inst, tv) and true or false end
    return sup[tv] and true or false
end

local function GateOf(op, p, tv)
    if p.route == "slot" then
        if SlotSupports(p, tv) then return nil end
        return "unsupported"
    end
    return Looks.Gate(p.def, p.c, p.ctl, p.inst, tv, op.cap)
end

-- The pair is on the look: the same value, nothing to compare, or a value the
-- look could not write there.
local function OnLook(op, look, p)
    if not Counted(p) then return true end
    local tv = ThemeValue(op, look, p)
    if tv == nil then return true end
    local cur = Cur(op, p)
    if tv == UNSET then return cur == nil end
    -- An empty slot is the install default; elsewhere nil does not count.
    if cur == nil then return p.route ~= "slot" or GateOf(op, p, tv) ~= nil end
    if VK(p.ctl, cur) == VK(p.ctl, tv) then return true end
    return GateOf(op, p, tv) ~= nil
end

local function DarkOn(H)
    local ok, on = pcall(H.dark.prov.isOn)
    return (ok and on) and true or false
end

-------------------------------------------------------------------------------
--  Entries: the raw (table, key) a pair can write (STAGE3_CONTRACT.md 5). A
--  pair whose keys cannot be listed (no keys, or keys raised) is broken: it
--  is never banked, written or restored, since its pick could write a key
--  no bank holds.
-------------------------------------------------------------------------------
local function Entries(op, p)
    local list = op.ent[p]
    if list then return list end
    list = {}
    op.ent[p] = list
    if p.route == "slot" then
        list[1] = { k = p.id .. SLOT .. p.slotKey, tbl = p.slot, key = p.slotKey, p = p, held = false, slot = true }
        return list
    end
    if p.route == "noslot" then return list end
    if not p.c.keys then
        p.broken = true
        return list
    end
    local inst = p.inst
    local folder = inst.folder or p.def.folder
    local outside = inst.bankHome ~= nil and inst.path == nil
    local seen, sideN, nSides = {}, {}, 0
    local function add(key, tbl, path)
        if key == nil then return end
        local t = tbl or inst.tbl
        if type(t) ~= "table" then return end
        local by = seen[t]
        if not by then
            by = {}
            seen[t] = by
        end
        if by[key] then return end
        by[key] = true
        local k, capPath
        if t == inst.tbl then
            k, capPath = p.id .. IDS .. tostring(key), inst.path
        elseif type(path) == "table" then
            k, capPath = "@" .. Join(path) .. IDS .. tostring(key), path
        else
            local n = sideN[t]
            if not n then
                nSides = nSides + 1
                n = nSides
                sideN[t] = n
            end
            k = p.id .. SIDE .. p.ctl .. n .. IDS .. tostring(key)
        end
        local d
        if t == inst.tbl then
            d = inst.defaults or DefaultsOf(op, t, folder, inst.path, outside)
        else
            d = DefaultsOf(op, t, folder, (type(path) == "table") and path or nil, false)
        end
        local held = false
        if capPath and op.cap then held = Looks.CapturedIn(op.cap, Looks.FKey(folder, capPath, key)) end
        list[#list + 1] = { k = k, tbl = t, key = key, dflt = d, p = p, held = held }
    end
    -- Every value a switch may hand the pick, so a key named for one value
    -- only is covered too: the fixed ones first (the default, then each
    -- look's), so a side table with no path keeps its number whatever the
    -- current value is, then the current value.
    local vals, n = {}, 0
    n = n + 1; vals[n] = Looks.DefaultValue(p.ctl)
    for _, look in ipairs(LOOKS) do
        local t = THEMES[look]
        local tv = t[p.tab] and t[p.tab][p.ctl]
        if tv ~= nil then n = n + 1; vals[n] = tv end
    end
    local cur = Cur(op, p)
    if cur ~= nil then n = n + 1; vals[n] = cur end
    for i = 1, n do
        local ok, err = pcall(p.c.keys, inst, vals[i], add)
        if not ok then
            p.broken = true
            geterrorhandler()(err)
            break
        end
    end
    -- A live texture's EllesmereUI value, for a restore after a Style switch.
    if p.slotKey then list[#list + 1] = { k = p.id .. SLOT .. p.slotKey, twin = true, p = p, held = false } end
    return list
end

-- Whether the pair's keys could not be listed (its entries are listed first).
local function Broken(op, p)
    Entries(op, p)
    return p.broken == true
end

local function DarkEntries(op, H)
    if H.darkEnt then return H.darkEnt end
    local list = {}
    local folder = H.dark.spec.folder
    H.dark.spec.keys(H.dark.prof, function(t, path, key)
        path = path or {}
        local held = false
        if op.cap then held = Looks.CapturedIn(op.cap, Looks.FKey(folder, path, key)) end
        list[#list + 1] = { k = DARK_ID .. IDS .. (#path > 0 and Join(path) or "~") .. IDS .. key,
            tbl = t, key = key, dflt = DefaultsOf(op, t, folder, path, false), dark = true, held = held }
    end)
    H.darkEnt = list
    return list
end

-- A Dark Mode key an override holds: the provider is left to it.
local function DarkHeld(op, H)
    for _, e in ipairs(DarkEntries(op, H)) do
        if e.held then return true end
    end
    return false
end

-- Unset: nil, or equal to the default the live table holds merged in.
local function IsUnset(e, raw)
    if raw == nil then return true end
    local d = e.dflt
    if type(d) == "table" then
        local dv = rawget(d, e.key)
        if dv ~= nil and Same(raw, dv) then return true end
    end
    return false
end

-- Writes a banked state raw: UNSET -> the current default (nil only where
-- there is none). A table where the key's default is a plain value, or a
-- plain value where it is a table, is dropped (an imported or hand-edited
-- bank: the next load would replace it); plain values of another kind are
-- written (an exact size of false over a numeric default is a real value).
-- True when the table changed.
local function Write(e, val)
    local d = e.dflt
    local dv
    if type(d) == "table" then dv = rawget(d, e.key) end
    local new
    if val == UNSET then
        if dv ~= nil then new = DeepCopy(dv) end
    else
        if dv ~= nil and (type(dv) == "table") ~= (type(val) == "table") then return false end
        new = DeepCopy(val)
    end
    if Same(rawget(e.tbl, e.key), new) then return false end
    rawset(e.tbl, e.key, new)
    return true
end

-------------------------------------------------------------------------------
--  The note of a look that names a Border Style but no Border Size or Color:
--  what those entries of a home hold as the look has just been put on it,
--  whether its style reached the border or not. What differs later is the
--  player's own change. It sits in the home's record, for its active look:
--    ids[instance] = "z1b2": per control its code and the number of its state
--    was[n]        = { shown, v = raw values by key (unset left out), x = the
--                    keys an override held }, one per different state, so an
--                    instance costs one short text
--  A border on another style notes its Border Style's entries as well, so a
--  Reset takes a changed one back whole. An instance made since is not in it.
--  A theme's bank keeps the states its changes were made from (KeepState).
-------------------------------------------------------------------------------
-- The style a look names for the pair's tab beside no size or color.
local function StyleAlone(look, p)
    local tv = THEMES[look] and THEMES[look][p.tab]
    if tv and tv.borderStyle and tv.borderSize == nil and tv.borderColor == nil then return tv.borderStyle end
    return nil
end
local function Noted(look)
    for _, tab in ipairs(TAB_ORDER) do
        if StyleAlone(look, { tab = tab }) then return true end
    end
    return false
end
-- The pair is a size or color the look leaves to the note.
local function LeftOut(look, p)
    return (p.ctl == "borderSize" or p.ctl == "borderColor") and StyleAlone(look, p) ~= nil
end
-- A Border Style pair that draws another style than the look's.
local function OffStyle(op, look, p)
    local cur = Cur(op, p)
    return cur ~= nil and VK(p.ctl, cur) ~= VK(p.ctl, StyleAlone(look, p))
end
-- The Border Style pair of the pair's own border, if it has one.
local function StyleOf(H, p)
    local by = H.styles
    if not by then
        by = {}
        H.styles = by
        for _, s in ipairs(H.pairs) do
            if s.ctl == "borderStyle" then
                by[s.def] = by[s.def] or {}
                by[s.def][s.id] = s
            end
        end
    end
    return by[p.def] and by[p.def][p.id]
end
-- An override holds the instance itself (a Buff or Debuff Manager layer).
local function LayerHeld(op, p)
    local v = Cur(op, p)
    if v == nil then v = Looks.DefaultValue(p.ctl) end
    return p.c.skip ~= nil and Call(p.c.skip, p.inst, v) == "override"
end

local function NoteIn(r)
    local n = r and r.note
    if type(n) == "table" and type(n.ids) == "table" and type(n.was) == "table" then return n end
    return nil
end
-- The pair's noted state (nil: not in the note).
local function StateIn(note, p)
    local codes = note.ids[p.id]
    local n = type(codes) == "string" and codes:match(p.code .. "(%d+)")
    return n and note.was[tonumber(n)] or nil
end
local function SetState(note, p, s)
    local n = 1
    while note.was[n] and not Same(note.was[n], s) do n = n + 1 end
    note.was[n] = note.was[n] or s
    note.ids[p.id] = (note.ids[p.id] or ""):gsub(p.code .. "%d+", "") .. p.code .. n
end
-- An entry's key without its instance, so equal instances share a state.
local function StateKey(p, e)
    if e.k:sub(1, #p.id) == p.id then return e.k:sub(#p.id + 1) end
    return e.k
end

local function NoteOf(op, H, look)
    local note = { ids = {}, was = {} }
    for _, p in ipairs(H.pairs) do
        local take = LeftOut(look, p)
        if p.ctl == "borderStyle" and StyleAlone(look, p) then take = OffStyle(op, look, p) end
        if take and not Broken(op, p) and not LayerHeld(op, p) then
            local s = { shown = VK(p.ctl, Cur(op, p)), v = {} }
            for _, e in ipairs(Entries(op, p)) do
                local raw = rawget(e.tbl, e.key)
                if e.held then
                    s.x = s.x or {}
                    s.x[StateKey(p, e)] = true
                elseif not IsUnset(e, raw) then
                    s.v[StateKey(p, e)] = DeepCopy(raw)
                end
            end
            SetState(note, p, s)
        end
    end
    if next(note.ids) == nil then return nil end
    return note
end

-- The pair is as the note has it: every entry, or what it shows (a value set
-- back by hand can be stored another way). So is one the note does not cover
-- and one an override holds.
local function AsNoted(op, p, note)
    local s = StateIn(note, p)
    if not s or not Counted(p) or Broken(op, p) then return true end
    local same = true
    for _, e in ipairs(Entries(op, p)) do
        if e.held then return true end
        local k = StateKey(p, e)
        if same and not (s.x and s.x[k]) then
            local raw = rawget(e.tbl, e.key)
            if s.v[k] == nil then same = IsUnset(e, raw) else same = Same(raw, s.v[k]) end
        end
    end
    local cur = Cur(op, p)
    if same or (cur ~= nil and VK(p.ctl, cur) == s.shown) then return true end
    return LayerHeld(op, p)
end

-- The noted values back, raw. onStyle: only of the borders that were on the
-- look's style (or have none).
local function BackToNote(op, H, note, onStyle)
    for _, p in ipairs(H.pairs) do
        local s = StateIn(note, p)
        if s and onStyle then
            local style = StyleOf(H, p)
            if style and StateIn(note, style) then s = nil end
        end
        if s and Counted(p) and not Broken(op, p) and not LayerHeld(op, p) then
            for _, e in ipairs(Entries(op, p)) do
                local k = StateKey(p, e)
                if not e.held and not (s.x and s.x[k]) then
                    local val = s.v[k]
                    if val == nil then val = UNSET end
                    if Write(e, val) then op.written[p.def] = true end
                end
            end
        end
    end
end

-- The states of a changed size or color and of its border's style, from one
-- note into another.
local function KeepState(H, p, from, to)
    local style = StyleOf(H, p)
    if StateIn(from, p) then SetState(to, p, StateIn(from, p)) end
    if style and StateIn(from, style) then SetState(to, style, StateIn(from, style)) end
end

-- A home's own changes are on top of the look again. One the look before left
-- as it was (or gave by chance) was noted as it is now: it is a change all the
-- same, from what it was made from.
local function NoteChanges(op, H, look, note, from)
    op.cur = {}   -- the changes were laid on top since
    for _, p in ipairs(H.pairs) do
        if LeftOut(look, p) and StateIn(from, p) and StateIn(note, p) and AsNoted(op, p, note) then
            KeepState(H, p, from, note)
        end
    end
end

-- OnLook for a home's record: what the look leaves out is as its note says.
local function OnTheme(op, look, p, note)
    if note and LeftOut(look, p) then return AsNoted(op, p, note) end
    return OnLook(op, look, p)
end

-------------------------------------------------------------------------------
--  Banks (STAGE3_CONTRACT.md 6)
-------------------------------------------------------------------------------
local function NoneIn(t) return type(t) ~= "table" or next(t) == nil end

-- No entry: nothing stored and nothing covered.
local function EmptyBank(b)
    return type(b) ~= "table" or (NoneIn(b.v) and NoneIn(b.u) and NoneIn(b.ids))
end

-- My Custom Setup's bank of a setup that looked like Clean (own unset): no
-- card of its own, and Clean takes it.
local function OwnLook(b) return type(b) == "table" and b.own == true end

-- My Custom Setup: every theme-owned entry of the home, only those not at
-- their default stored, with the instances and controls it covers (so a
-- setup of every default still comes back raw: unset stays unset). own:
-- the setup did not look like Clean. listed (optional): filled with every
-- entry key the snapshot saw, for MergeRest.
local function FullSnapshot(op, H, own, listed)
    local v, ids, x = {}, {}, {}
    local any = false
    for _, p in ipairs(H.pairs) do
        local list = (p.route ~= "noslot") and Entries(op, p) or nil
        if list and not p.broken then
            local code = (p.route == "slot") and "T" or p.code
            local have = ids[p.id] or ""
            if not have:find(code, 1, true) then ids[p.id] = have .. code end
            for _, e in ipairs(list) do
                if listed then listed[e.k] = true end
                if e.twin then
                    local cur = Cur(op, p)
                    if cur ~= nil and v[e.k] == nil and VK(p.ctl, cur) ~= VK(p.ctl, CleanValue(op, p)) then
                        v[e.k] = DeepCopy(cur)
                        any = true
                    end
                elseif e.held then
                    x[e.k] = true
                else
                    local raw = rawget(e.tbl, e.key)
                    if not IsUnset(e, raw) then
                        v[e.k] = DeepCopy(raw)
                        any = true
                    end
                end
            end
        end
    end
    if H.dark then
        local held = DarkHeld(op, H)
        if not held then ids[DARK_ID] = "d" end
        for _, e in ipairs(DarkEntries(op, H)) do
            if listed and not held then listed[e.k] = true end
            if held then
                x[e.k] = true
            else
                local raw = rawget(e.tbl, e.key)
                if not IsUnset(e, raw) then
                    v[e.k] = DeepCopy(raw)
                    any = true
                end
            end
        end
    end
    if next(ids) == nil then return nil end
    local b = { ids = ids }
    if any then b.v = v end
    if next(x) then b.x = x end
    if own then b.own = true end
    return b
end

-- A theme: the entries of every pair the player changed from its built-in
-- value (and the theme could write there) or from its note, and its Dark Mode
-- keys when they differ. A live texture's value is kept under its slot's name
-- too, so the edit crosses a Style switch made before the theme is back.
local function TweakBank(op, H, look, note)
    local v, u = {}, {}
    local states = { ids = {}, was = {} }
    local any = false
    local function Keep(e)
        if e.held then return end
        if e.twin then
            local cur = Cur(op, e.p)
            if cur ~= nil then
                v[e.k] = DeepCopy(cur)
                any = true
            end
            return
        end
        local raw = rawget(e.tbl, e.key)
        if IsUnset(e, raw) then u[e.k] = true else v[e.k] = DeepCopy(raw) end
        any = true
    end
    for _, p in ipairs(H.pairs) do
        local list = Entries(op, p)
        if not p.broken and not OnTheme(op, look, p, note) then
            for _, e in ipairs(list) do Keep(e) end
            -- A changed size or color comes back with the rest of its border:
            -- on a style the look's cannot replace, or one the look before
            -- turned off, it would be half the change.
            if LeftOut(look, p) then
                local s = StyleOf(H, p)
                if s and not Broken(op, s) then
                    for _, e in ipairs(Entries(op, s)) do Keep(e) end
                end
                KeepState(H, p, note, states)
            end
        end
    end
    local want = THEMES[look].dark
    if H.dark and want ~= nil and not DarkHeld(op, H) and DarkOn(H) ~= want then
        for _, e in ipairs(DarkEntries(op, H)) do Keep(e) end
    end
    if not any then return nil end
    local b = { v = v }
    if next(u) then b.u = u end
    if next(states.ids) then b.note = states end
    return b
end

-- Every entry's raw value, for a rollback (memory only).
local function Backup(op, H)
    local list, seen = {}, {}
    local function Keep(t, k)
        if type(t) ~= "table" or k == nil then return end
        local by = seen[t]
        if not by then
            by = {}
            seen[t] = by
        end
        if by[k] then return end
        by[k] = true
        list[#list + 1] = { t = t, k = k, v = DeepCopy(rawget(t, k)) }
    end
    for _, p in ipairs(H.pairs) do
        for _, e in ipairs(Entries(op, p)) do
            if e.tbl then Keep(e.tbl, e.key) end
        end
    end
    if H.dark then
        for _, e in ipairs(DarkEntries(op, H)) do Keep(e.tbl, e.key) end
    end
    return list
end

local function Rollback(list)
    for i = #list, 1, -1 do
        local b = list[i]
        rawset(b.t, b.k, b.v)
    end
end

-------------------------------------------------------------------------------
--  The record (home._themeBank)
-------------------------------------------------------------------------------
local function Record(home)
    local r = rawget(home, RECORD)
    if type(r) == "table" then return r end
    return nil
end

-- The look a record says the home stands for ("custom" for nil).
local function ActiveOf(r)
    local a = r and r.active
    if type(a) == "string" and a ~= "" then return a end
    return CUSTOM
end

-- The record after a switch. With no bank left, My Custom Setup and Clean
-- need none: the home derives them from its live values, as a fresh install.
-- pin: My Custom Setup keeps an empty record anyway, because its values are
-- a theme's (Themes.Adopt): derived, it would read as that theme and its card
-- would go. note: the look's (NoteOf).
local function Commit(home, active, banks, pin, note)
    local keep
    for k, b in pairs(banks or {}) do
        if not EmptyBank(b) then
            keep = keep or {}
            keep[k] = b
        end
    end
    if (active == nil or active == "clean") and not keep then
        rawset(home, RECORD, (pin and active == nil) and {} or nil)
        return
    end
    rawset(home, RECORD, { active = active, banks = keep, note = note })
end

-- A home with no record beside homes whose records all name Clean is on
-- Clean: a click left it there with nothing to keep (a click onto any other
-- look leaves a record), or it was turned on or reset since. It reads, switches
-- and resets as a Clean record with no bank, so its edits since are Clean's
-- own. With no record anywhere, a home derives its look from its live values
-- (a fresh install, a setup from before the themes).
local CLEAN_RECORD = { active = "clean" }
local function CleanFloor(op)
    local any = false
    for _, H in ipairs(op.list) do
        local r = Record(H.home)
        if r then
            if ActiveOf(r) ~= "clean" then return false end
            any = true
        end
    end
    return any
end

-------------------------------------------------------------------------------
--  Loads
-------------------------------------------------------------------------------
local function Skip(op, H, text)
    local list = op.skipped[H.label]
    if not list then
        list = {}
        op.skipped[H.label] = list
        op.skipOrder[#op.skipOrder + 1] = H.label
    end
    for i = 1, #list do
        if list[i] == text then return end
    end
    list[#list + 1] = text
end

local function Mark(op, H)
    for def in pairs(H.defs) do op.written[def] = true end
end

-- The instances of one control listed again (only new ones are added): an
-- earlier control's pick may give an instance a key of this control (a
-- Debuff Manager tile's Border Style pick gives it its own color and size).
local function Relist(op, H, ctl)
    for def, tab in pairs(H.defs) do
        local tdef = Looks.TABS[tab]
        for _, c in ipairs(tdef and tdef.ctls or {}) do
            if c == ctl then
                AddPairs(op, def, tab, ctl, def.profile and Call(def.profile), H)
                break
            end
        end
    end
end

-- A look's built-in values into one home: control by control, the gates of a
-- control's instances first, then their picks; only what differs. A control
-- after one whose picks ran lists its instances again. Runs inside the
-- switch's pcall: a pick or a Dark Mode flip that raises reaches it
-- unprotected, so the home is put back.
local function LoadLook(op, H, look)
    local picked = false
    for _, ctl in ipairs(LOAD_ORDER) do
        if picked then Relist(op, H, ctl) end
        local todo
        for _, p in ipairs(H.pairs) do
            if p.ctl == ctl and not Broken(op, p) then
                local tv = ThemeValue(op, look, p)
                if tv ~= nil then
                    if p.route == "slot" then
                        local new = (tv ~= UNSET) and tv or nil
                        if not SlotSupports(p, tv) then
                            Skip(op, H, Looks.ReasonText("unsupported", nil, ctl, tv))
                        elseif VK(ctl, rawget(p.slot, p.slotKey)) ~= VK(ctl, new) then
                            rawset(p.slot, p.slotKey, new)
                        end
                    elseif p.route == "noslot" then
                        Skip(op, H, EllesmereUI.L("keeps its texture until it is back on EllesmereUI Style"))
                    else
                        local cur = CurNow(p)
                        if not (cur ~= nil and VK(ctl, cur) == VK(ctl, tv)) then
                            local reason, extra = Looks.Gate(p.def, p.c, ctl, p.inst, tv, op.cap)
                            if reason then
                                Skip(op, H, Looks.ReasonText(reason, extra, ctl, tv))
                            else
                                todo = todo or {}
                                todo[#todo + 1] = p
                            end
                        end
                    end
                end
            end
        end
        if todo then
            picked = true
            for i = 1, #todo do
                local p = todo[i]
                op.written[p.def] = true
                p.c.set(p.inst, DeepCopy(ThemeValue(op, look, p)))
            end
        end
    end
    local want = THEMES[look] and THEMES[look].dark
    if H.dark and want ~= nil then
        if DarkHeld(op, H) then
            Skip(op, H, Looks.ReasonText("override"))
        elseif DarkOn(H) ~= want then
            op.darkChanged = true
            Mark(op, H)
            H.dark.prov.setOn(want)
        end
    end
end

-- A texture banked in its EllesmereUI style slot, back on a module that is
-- on EllesmereUI Style again: through the module's pick (gated), or, for an
-- empty slot (its install default), the live keys back to unset. False when
-- a gate kept the value out (an override holds the texture now).
local function SlotToLive(op, p, val, skipKeys)
    if val ~= nil then
        local cur = CurNow(p)
        if cur ~= nil and VK(p.ctl, cur) == VK(p.ctl, val) then return true end
        if Looks.Gate(p.def, p.c, p.ctl, p.inst, val, op.cap) then return false end
        op.written[p.def] = true
        p.c.set(p.inst, DeepCopy(val))
        return true
    end
    for _, e in ipairs(Entries(op, p)) do
        if not e.twin and not e.held and not (skipKeys and skipKeys[e.k]) and Write(e, UNSET) then
            op.written[p.def] = true
        end
    end
    return true
end

-- A home a switch leaves as it is (it already matches the look) still names
-- the textures its style keeps from the look.
local function NameStock(op, H, look)
    for _, p in ipairs(H.pairs) do
        if p.route == "noslot" and ThemeValue(op, look, p) ~= nil then
            Skip(op, H, EllesmereUI.L("keeps its texture until it is back on EllesmereUI Style"))
        end
    end
end

-- Whether a bank entry's key belongs to an instance id (its own keys, a
-- side table without a path, its style slot).
local function Belongs(k, id)
    local s = k:sub(1, #id + 1)
    return s == id .. IDS or s == id .. SIDE or s == id .. SLOT
end

-- My Custom Setup's snapshot back, raw: every covered entry to its value or
-- to unset; an instance it does not cover (made since) is left alone. What
-- an override holds now is returned as the leftover (rest = true), kept as
-- My Custom Setup's bank so the player's value is not dropped: a held key
-- (h, with its value in v or unset in u), and the Dark Mode set while an
-- override holds it (ids[DARK_ID] with its entries). A leftover's own
-- entries go back one by one, as its pair is not covered. An instance that
-- is not listed now (deleted, or a unit on Blizzard frames) leaves nothing.
local function RestoreFull(op, H, bank)
    local ids = type(bank.ids) == "table" and bank.ids or {}
    local v = type(bank.v) == "table" and bank.v or {}
    local x = type(bank.x) == "table" and bank.x or {}
    local u = type(bank.u) == "table" and bank.u or {}
    local done, held, reached = {}, {}, {}
    local function Covered(id, code)
        local c = ids[id]
        return type(c) == "string" and c:find(code, 1, true) ~= nil
    end
    local function Done(id, code) done[id] = (done[id] or "") .. code end
    local function Back(e)
        if e.twin or x[e.k] then
            reached[e.k] = true
            return false
        end
        if e.held then
            held[e.k] = true
            return false
        end
        reached[e.k] = true
        local val = v[e.k]
        if val == nil then val = UNSET end
        return Write(e, val)
    end
    local function One(e)
        if e.twin or (v[e.k] == nil and not u[e.k]) then return false end
        if e.held then
            held[e.k] = true
            return false
        end
        reached[e.k] = true
        local val = v[e.k]
        if val == nil then val = UNSET end
        return Write(e, val)
    end
    for _, p in ipairs(H.pairs) do
        if Broken(op, p) then
            -- Its keys cannot be listed: left as it is.
        elseif p.route == "slot" then
            -- Banked in the slot, or live before a Style switch (its
            -- EllesmereUI value): either way into the slot.
            local e = Entries(op, p)[1]
            if Covered(p.id, "T") or Covered(p.id, "t") then
                Done(p.id, "Tt")
                Back(e)
            else
                One(e)
            end
        elseif p.route ~= "noslot" then
            if Covered(p.id, p.code) then
                Done(p.id, p.code)
                for _, e in ipairs(Entries(op, p)) do
                    if Back(e) then op.written[p.def] = true end
                end
            elseif p.slotKey and Covered(p.id, "T") then
                -- Banked in the slot before a Style switch back to
                -- EllesmereUI Style.
                if SlotToLive(op, p, v[p.id .. SLOT .. p.slotKey], x) then
                    Done(p.id, "T")
                    reached[p.id .. SLOT .. p.slotKey] = true
                end
            else
                for _, e in ipairs(Entries(op, p)) do
                    if One(e) then op.written[p.def] = true end
                end
            end
        end
    end
    if H.dark and Covered(DARK_ID, "d") and not DarkHeld(op, H) then
        Done(DARK_ID, "d")
        local changed = false
        for _, e in ipairs(DarkEntries(op, H)) do
            if Back(e) then changed = true end
        end
        if changed then
            op.darkChanged = true
            Mark(op, H)
        end
    end
    -- The leftover: the held keys, and Dark Mode while it is held.
    local rid, rv, ru, rx = {}, {}, {}, {}
    if H.dark and Covered(DARK_ID, "d") and not (done[DARK_ID] or ""):find("d", 1, true) then
        rid[DARK_ID] = "d"
        for k, val in pairs(v) do
            if not reached[k] and Belongs(k, DARK_ID) then rv[k] = val end
        end
        for k in pairs(u) do
            if not reached[k] and Belongs(k, DARK_ID) then ru[k] = true end
        end
        for k in pairs(x) do
            if Belongs(k, DARK_ID) then rx[k] = true end
        end
    end
    for k in pairs(held) do
        if v[k] ~= nil then rv[k] = v[k] else ru[k] = true end
    end
    if next(rid) == nil and next(held) == nil then return nil end
    local rest = { rest = true }
    if next(rid) then rest.ids = rid end
    if next(held) then rest.h = held end
    if next(rv) then rest.v = rv end
    if next(ru) then rest.u = ru end
    if next(rx) then rest.x = rx end
    if bank.own then rest.own = true end
    return rest
end

-- A new My Custom Setup snapshot with a leftover carried over: a held key
-- an override still holds keeps the player's value (the snapshot's x drops
-- it, so a restore writes it), and Dark Mode while the snapshot does not
-- cover it (still held) keeps its entries. A key no override holds now is
-- the player's as it is, so the leftover's value is dropped (as for a key
-- of an instance that is gone). listed: every entry key the snapshot saw.
local function MergeRest(snap, rest, listed)
    if not (type(rest) == "table" and rest.rest) then return snap end
    local out = snap or { ids = {} }
    out.ids = out.ids or {}
    local v, u, x = out.v or {}, out.u or {}, out.x or {}
    local rv, ru = type(rest.v) == "table" and rest.v or {}, type(rest.u) == "table" and rest.u or {}
    local rh = type(rest.h) == "table" and rest.h or {}
    local back = snap == nil   -- a value of the player's came over
    for k in pairs(rh) do
        if x[k] then
            x[k] = nil
            if rv[k] ~= nil then v[k] = DeepCopy(rv[k]); back = true else u[k] = true end
        end
    end
    -- Dark Mode (the leftover's one id): the entries the snapshot did not
    -- see while it does not cover the set.
    for id, codes in pairs(type(rest.ids) == "table" and rest.ids or {}) do
        local have, add = out.ids[id] or "", ""
        for c in tostring(codes):gmatch(".") do
            if not have:find(c, 1, true) then add = add .. c end
        end
        if add ~= "" then
            out.ids[id] = have .. add
            for k, val in pairs(rv) do
                if not rh[k] and not listed[k] and Belongs(k, id) then v[k] = DeepCopy(val); back = true end
            end
            for k in pairs(ru) do
                if not rh[k] and not listed[k] and Belongs(k, id) then u[k] = true end
            end
            for k in pairs(type(rest.x) == "table" and rest.x or {}) do
                if not listed[k] and Belongs(k, id) then x[k] = true end
            end
        end
    end
    out.v = next(v) and v or nil
    out.u = next(u) and u or nil
    out.x = next(x) and x or nil
    -- The setup that looked its own keeps its mark with that value (and its card).
    if back and rest.own then out.own = true end
    if next(out.ids) == nil and not out.v and not out.u then return nil end
    return out
end

-- A theme's own edits on top of its built-in values, raw. A texture edit
-- banked in its style slot, on a module back on EllesmereUI Style, goes
-- through the pick; one banked live, on a module now on another style, goes
-- into the slot (the bank keeps it under the slot's name too).
local function Overlay(op, H, bank)
    local v = type(bank.v) == "table" and bank.v or {}
    local u = type(bank.u) == "table" and bank.u or {}
    local map, twins, hit = {}, {}, {}
    for _, p in ipairs(H.pairs) do
        if not Broken(op, p) then
            for _, e in ipairs(Entries(op, p)) do
                if e.twin then twins[e.k] = p
                elseif not e.held then map[e.k] = e end
            end
        end
    end
    local darkOK = H.dark and not DarkHeld(op, H)
    if darkOK then
        for _, e in ipairs(DarkEntries(op, H)) do map[e.k] = e end
    end
    local function Put(k, val)
        local e = map[k]
        if not e then return end
        if e.p then hit[e.p] = true end
        if not Write(e, val) then return end
        if e.dark then
            op.darkChanged = true
            Mark(op, H)
        elseif e.p and not e.slot then
            op.written[e.p.def] = true
        end
    end
    for k, val in pairs(v) do Put(k, val) end
    for k in pairs(u) do Put(k, UNSET) end
    for k, p in pairs(twins) do
        if not hit[p] and (v[k] ~= nil or u[k]) then SlotToLive(op, p, v[k]) end
    end
end

-------------------------------------------------------------------------------
--  Derived state (STAGE3_CONTRACT.md 8)
-------------------------------------------------------------------------------
local function Matches(op, H, look, note)
    local t = THEMES[look]
    if not t then return false end
    for _, p in ipairs(H.pairs) do
        if not OnTheme(op, look, p, note) then return false end
    end
    if H.dark and t.dark ~= nil and not DarkHeld(op, H) and DarkOn(H) ~= t.dark then return false end
    return true
end

-- A leftover a click could put back now: a held key (or the Dark Mode set)
-- no override holds any more. Read only while a leftover exists.
local function LeftoverReady(op, H, b)
    if type(b.ids) == "table" and b.ids[DARK_ID] and H.dark and not DarkHeld(op, H) then return true end
    local h = type(b.h) == "table" and b.h
    if not h then return false end
    for _, p in ipairs(H.pairs) do
        for _, e in ipairs(Entries(op, p)) do
            if h[e.k] and not e.held then return true end
        end
    end
    return false
end

local gen = 0           -- bumped by a switch, a reset, Invalidate and the hooks
local hooked = false
local memoKey, memoState

local function Bump() gen = gen + 1 end

-- Post-hooks that drop the state memo (installed by the first State read):
-- one increment each.
local function InstallHooks()
    if hooked then return end
    hooked = true
    local names = { "SetDarkModeAll", "RefreshAllAddons", "ApplyProfileData", "SpecOverrides_ApplyValues" }
    for i = 1, #names do hooksecurefunc(EllesmereUI, names[i], Bump) end
end

-- A settings write outside the look controls (a page build, a cache
-- restore, the panel shown): the next State read derives again.
function Themes.Invalidate() Bump() end

function Themes.State()
    InstallHooks()
    local key = table.concat({ tostring(Looks.Gen()), tostring(gen),
        tostring(EllesmereUI.GetActiveProfileName()), tostring(EllesmereUI._specID) }, ":")
    if memoState and memoKey == key then return memoState end
    local op = Collect(NewOp())
    local cand
    local edited, modules = {}, {}
    local customBank, themed, leftover = false, false, false
    local floor = CleanFloor(op)
    for _, H in ipairs(op.list) do
        local r = Record(H.home) or (floor and CLEAN_RECORD) or nil
        local set = {}
        local act, homeEdited = nil, false
        if r then
            act = ActiveOf(r)
            if act ~= CUSTOM and not THEMES[act] then act = CUSTOM end
            set[act] = true
            if act ~= CUSTOM then themed = true end
            if type(r.banks) == "table" then
                for bid, b in pairs(r.banks) do
                    if bid == CUSTOM then
                        -- A setup that looked like Clean has no card of its own.
                        if OwnLook(b) then customBank = true end
                        if type(b) == "table" and b.rest and LeftoverReady(op, H, b) then leftover = true end
                    elseif THEMES[bid] and bid ~= act and not EmptyBank(b) then
                        edited[bid] = true
                    end
                end
            end
            if act ~= CUSTOM and not Matches(op, H, act, NoteIn(r)) then
                edited[act] = true
                homeEdited = true
            end
        else
            for _, look in ipairs(LOOKS) do
                if Matches(op, H, look) then
                    set[look] = true
                    act = act or look
                end
            end
            if not act then
                act = CUSTOM
                set[CUSTOM] = true
            end
        end
        if cand then
            for k in pairs(cand) do
                if not set[k] then cand[k] = nil end
            end
        else
            cand = set
        end
        modules[#modules + 1] = { label = H.label, active = act, edited = homeEdited }
    end
    local active
    if not cand then
        active = "clean"
    else
        for _, look in ipairs(LOOKS) do
            if cand[look] then
                active = look
                break
            end
        end
        active = active or CUSTOM
    end
    memoState = {
        active = active,
        showCustom = (active == CUSTOM) or customBank,
        -- My Custom Setup reads as in use, yet a click still changes
        -- something: a module whose record names a theme (beside modules
        -- that derive another look), or a leftover an override let go of.
        customPick = (active == CUSTOM) and (themed or leftover),
        edited = edited,
        modules = modules,
        unowned = op.unowned,
    }
    memoKey = key
    return memoState
end

-------------------------------------------------------------------------------
--  Switch and Reset (STAGE3_CONTRACT.md 7, 12)
-------------------------------------------------------------------------------
-- Whether a theme can be clicked now, and the red line when not.
function Themes.CanSwitch()
    if InCombatLockdown() then return false, EllesmereUI.L("Themes cannot be changed in combat.") end
    if EllesmereUI.SpecOverrides_EditSessionActive() then
        return false, EllesmereUI.L("Close the override you are editing before you change the theme.")
    end
    return true
end

local function Report(op)
    local skipped = {}
    for _, lbl in ipairs(op.skipOrder) do skipped[#skipped + 1] = { label = lbl, reasons = op.skipped[lbl] } end
    local n, seen = 0, {}
    for def in pairs(op.written) do
        local lbl = Text(def.label)
        if not seen[lbl] then
            seen[lbl] = true
            n = n + 1
        end
    end
    local unowned = {}
    for i = 1, #op.unowned do unowned[i] = op.unowned[i] end
    return { skipped = skipped, written = n, unowned = unowned, changed = op.changed == true }
end

-- One refresh per written module, Dark Mode's repaint and recheck when a
-- flag changed, then the page.
local function Finish(op)
    for def in pairs(op.written) do
        Looks.MarkDirty(def)
        -- Its kept option pages build again at their next show (Looks.StalePages).
        Looks.StalePages(def)
    end
    if op.darkChanged then
        EllesmereUI.RefreshDarkMode()
        EllesmereUI.Conditions_Recheck()
    end
    EllesmereUI._settingsChanged = true
    Bump()
    Looks.Flush()
end

function Themes.Switch(id)
    if id ~= CUSTOM and not THEMES[id] then return false end
    local ok, why = Themes.CanSwitch()
    if not ok then
        EllesmereUI.PrintError(why)
        return false
    end
    Looks.Drop()
    local op = Collect(NewOp())
    -- READ pass: every home's leaving bank and raw values before any write.
    local jobs = {}
    local floor = CleanFloor(op)
    for _, H in ipairs(op.list) do
        local r = Record(H.home)
        local from = r and ActiveOf(r) or (floor and "clean") or nil
        local rest = r and type(r.banks) == "table" and r.banks[CUSTOM]
        if not (type(rest) == "table" and rest.rest) then rest = nil end
        -- A home that looks like it already: nothing to write, but it takes its
        -- record too, so a later change is the look's (Clean needs none:
        -- CleanFloor).
        local same = not from and id ~= CUSTOM and Matches(op, H, id)
        if same then NameStock(op, H, id) end
        local skip
        -- My Custom Setup again with a leftover: what it could not put back
        -- is tried again.
        if from then skip = (from == id) and not (id == CUSTOM and rest)
        else skip = (id == CUSTOM) or (same and id == "clean") end
        if not skip then
            local banks = {}
            if r and type(r.banks) == "table" then
                for k, b in pairs(r.banks) do banks[k] = b end
            end
            local leaving = from or CUSTOM
            if leaving == CUSTOM then
                if id ~= CUSTOM then
                    local listed = {}
                    banks[CUSTOM] = MergeRest(FullSnapshot(op, H, not Matches(op, H, "clean"), listed), rest, listed)
                end
            elseif THEMES[leaving] then
                banks[leaving] = TweakBank(op, H, leaving, NoteIn(r))
                -- Clean left exactly as it is, with no setup of the player's
                -- banked (or only a leftover): its raw state is kept the same
                -- way, so the next Clean puts unset keys back unset again.
                if leaving == "clean" and banks.clean == nil and (banks[CUSTOM] == nil or rest) then
                    local listed = {}
                    banks[CUSTOM] = MergeRest(FullSnapshot(op, H, false, listed), rest, listed)
                end
            else
                -- A look this build does not know (a record from a newer
                -- build, or edited by hand): its live values are kept whole
                -- under its own name.
                banks[leaving] = FullSnapshot(op, H, true)
            end
            local inbank = banks[id]
            banks[id] = nil
            jobs[#jobs + 1] = { H = H, from = from, same = same, banks = banks, inbank = inbank, back = Backup(op, H) }
        end
    end
    -- WRITE pass, one home at a time; an error puts that home back. What a
    -- restore could not put back stays as My Custom Setup's bank.
    for _, j in ipairs(jobs) do
        local okw, err = pcall(function()
            if id == CUSTOM then
                local b = j.inbank
                if b and b.rest then
                    -- Only a leftover: from a theme, My Custom Setup looked
                    -- like Clean (the leftover stayed through Clean).
                    if j.from ~= CUSTOM then LoadLook(op, j.H, "clean") end
                    j.banks[CUSTOM] = RestoreFull(op, j.H, b)
                elseif b then
                    j.banks[CUSTOM] = RestoreFull(op, j.H, b)
                else
                    LoadLook(op, j.H, "clean")
                end
            elseif id == "clean" and j.banks[CUSTOM] and not OwnLook(j.banks[CUSTOM]) then
                -- My Custom Setup looked like Clean: its snapshot puts the
                -- tables back raw, then Clean's values reach what it does
                -- not cover (an instance made since).
                j.banks[CUSTOM] = RestoreFull(op, j.H, j.banks[CUSTOM])
                LoadLook(op, j.H, "clean")
            elseif not j.same then
                LoadLook(op, j.H, id)
            end
        end)
        if not okw then
            Rollback(j.back)
            j.failed = true
            geterrorhandler()(err)
        end
    end
    -- A theme's note, then its own edits on top: a fresh view (a pick may have
    -- made a table).
    local noted = Noted(id)
    local later
    for _, j in ipairs(jobs) do
        if id ~= CUSTOM and (j.inbank or noted) and not j.failed then later = true; break end
    end
    if later then
        local op2 = Collect(NewOp())
        for _, j in ipairs(jobs) do
            local H2 = op2.homes[j.H.home]
            if id ~= CUSTOM and (j.inbank or noted) and not j.failed and H2 then
                local okw, err = pcall(function()
                    if noted then j.note = NoteOf(op2, H2, id) end
                    if j.inbank then Overlay(op2, H2, j.inbank) end
                    if j.note and NoteIn(j.inbank) then NoteChanges(op2, H2, id, j.note, NoteIn(j.inbank)) end
                end)
                if not okw then
                    Rollback(j.back)
                    j.failed = true
                    geterrorhandler()(err)
                end
            end
        end
        for def in pairs(op2.written) do op.written[def] = true end
        if op2.darkChanged then op.darkChanged = true end
    end
    for _, j in ipairs(jobs) do
        if not j.failed then
            Commit(j.H.home, (id ~= CUSTOM) and id or nil, j.banks, nil, j.note)
            if not j.same then op.changed = true end
        end
    end
    -- My Custom Setup back from an own setup (not a Clean look) that now reads
    -- as a theme as a whole (an adopted theme, Themes.Adopt): the homes it
    -- restored keep an empty record, so it reads as My Custom Setup and its
    -- card stays. One module matching a theme by itself is no reason: the
    -- other homes keep the state My Custom Setup, and no record is left.
    if id == CUSTOM then
        local own = false
        for _, j in ipairs(jobs) do
            if not j.failed and OwnLook(j.inbank) then
                own = true
                break
            end
        end
        if own then
            Bump()
            if Themes.State().active ~= CUSTOM then
                for _, j in ipairs(jobs) do
                    if not j.failed and Record(j.H.home) == nil then rawset(j.H.home, RECORD, {}) end
                end
            end
        end
    end
    Finish(op)
    return true, Report(op)
end

-- Adopt: the theme in use, as it stands (its own changes included), becomes
-- My Custom Setup. No setting is written: each home that stands for id takes
-- a record of My Custom Setup, dropping the setup banked before (its leftover
-- too) and id's own bank; the other themes keep their changes. The record
-- stays even with no bank left (Commit's pin): derived, the home would read
-- as id again.
function Themes.Adopt(id)
    if not THEMES[id] then return false end
    local ok, why = Themes.CanSwitch()
    if not ok then
        EllesmereUI.PrintError(why)
        return false
    end
    -- Only the theme in use (the card that offers it), read fresh.
    Bump()
    if Themes.State().active ~= id then return false end
    Looks.Drop()
    local op = Collect(NewOp())
    local floor = CleanFloor(op)
    local any = false
    for _, H in ipairs(op.list) do
        local r = Record(H.home)
        local act
        if r then
            act = ActiveOf(r)
        elseif floor then
            act = "clean"
        elseif Matches(op, H, id) then
            act = id
        end
        if act == id then
            local banks = {}
            if r and type(r.banks) == "table" then
                for k, b in pairs(r.banks) do
                    if k ~= CUSTOM and k ~= id then banks[k] = b end
                end
            end
            Commit(H.home, nil, banks, true)
            any = true
        end
    end
    Finish(op)
    return any
end

-- Reset: a theme's own edits gone. Banked (another look active): the bank
-- dropped. Active: its built-in values written again (the edits are not
-- kept).
function Themes.Reset(id)
    if not THEMES[id] then return false end
    local ok, why = Themes.CanSwitch()
    if not ok then
        EllesmereUI.PrintError(why)
        return false
    end
    Looks.Drop()
    local op = Collect(NewOp())
    local any, done = false, {}
    local floor = CleanFloor(op)
    for _, H in ipairs(op.list) do
        local r = Record(H.home) or (floor and CLEAN_RECORD) or nil
        if r then
            local act = ActiveOf(r)
            if act == id then
                local back = Backup(op, H)
                -- What the look leaves out goes back to the note. A style picked
                -- again sets the size and color once more: a border that was on it
                -- has the noted ones, one it reaches only now has the style's.
                local note = NoteIn(r)
                local okw, err = pcall(function()
                    if note then BackToNote(op, H, note) end
                    LoadLook(op, H, id)
                    if note then BackToNote(op, H, note, true) end
                end)
                if okw then
                    done[H.home] = r
                    op.changed = true
                else
                    Rollback(back)
                    geterrorhandler()(err)
                end
                any = true
            elseif type(r.banks) == "table" and r.banks[id] ~= nil then
                local banks = {}
                for k, b in pairs(r.banks) do
                    if k ~= id then banks[k] = b end
                end
                Commit(H.home, (act ~= CUSTOM) and act or nil, banks, nil, NoteIn(r))
                op.changed = true
                any = true
            end
        end
    end
    -- As it stands now is the look's again.
    if Noted(id) and next(done) then
        local op2 = Collect(NewOp())
        for _, H in ipairs(op2.list) do
            if done[H.home] then done[H.home].note = NoteOf(op2, H, id) end
        end
    end
    Finish(op)
    return any, Report(op)
end

-- The note of a record that has none (made before there were notes, or by
-- another build): taken once, from what stands, so the next change counts.
-- Nothing is done for a profile no such look is in use in.
function Themes.TakeNotes()
    local due = false
    for _, db in ipairs(Registry()) do
        local r = type(db) == "table" and type(db.profile) == "table" and Record(db.profile)
        if r and Noted(ActiveOf(r)) then due = true; break end
    end
    if not due then return end
    local op = Collect(NewOp())
    for _, H in ipairs(op.list) do
        local r = Record(H.home)
        if r and Noted(ActiveOf(r)) and not NoteIn(r) then r.note = NoteOf(op, H, ActiveOf(r)) end
    end
end

-- When the options have loaded, and once the modules have taken a profile that
-- was switched to or imported since (RefreshAllAddons' tail drops the pages).
EllesmereUI._deferredInits[#EllesmereUI._deferredInits + 1] = function()
    Themes.TakeNotes()
    local due = false
    local function Due() due = true end
    hooksecurefunc(EllesmereUI, "SwitchProfile", Due)
    hooksecurefunc(EllesmereUI, "ApplyProfileData", Due)
    hooksecurefunc(EllesmereUI, "InvalidatePageCache", function()
        if not due then return end
        due = false
        Themes.TakeNotes()
    end)
end
