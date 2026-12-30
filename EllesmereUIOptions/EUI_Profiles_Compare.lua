if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Profiles_Compare.lua -- Compare Profiles: marks the rows whose value
--  differs in profile B (picked on the Profiles page) and imports them.
--  B is a throwaway copy per module folder. db.profile points at it only inside
--  one synchronous call under pcall (UnderB) and is restored on every path: a
--  swap that outlived the call would let logout, harvest or sync save B as A.
--  This file: the state, the copies of B, the swap, reading and comparing
--  values, override lines. The rest, in load order: _Marks (row marker, card,
--  strip), _Rows (reading and counting rows, menus), _Spells (Cooldown Manager),
--  _Import, _Map (Edit Layout), _Session (peek, previews, Start and End, picker).
-------------------------------------------------------------------------------
--  For module authors: what a page tells Compare  -- eui-style: allow comment-budget
--  Factory rows, their cogs, inline swatches and gradients count by
--  themselves. Everything below is for the rest; without it a setting is
--  silently not compared (/run EllesmereUI.CompareUnread() while comparing
--  lists those). Each function is described where it is defined.
--
--  A setting no factory control holds:
--    CompareCheckItems   a checklist             CompareGridCell   a checkbox grid's box
--    CompareSetting      behind a button         CompareItems      entries a profile may lack
--    row.cmpRows, opts.cmpRows   the rows of a cog's own popup
--    region._cmpCfg      a cfg (or a function making it) in the place of the
--                        slot's _captureCfg, which stays Spec Overrides'
--    cfg.cmpCfg          the same for one setting inside a cfg
--    AddCaptureAccessor  a control built by hand inside a row (BuildInlineToggle)
--
--  Fields of a setting's cfg (the first three run under each profile):
--    cmpShown()    false: not on screen there, reads as unset
--    cmpGate()     compared while true in A or B, imported only where true in A
--    cmpUsed()     colors: false: stored but without effect, counts only where B
--                  uses it (CompareColorUsed for an inline swatch)
--    cmpGone(v)    this value means "nothing here"
--    cmpOrder()    a checklist row's drag order: only keys both profiles have count
--    cmpPre        the name before the setting's own on the card
--    cmpNoImport   a reason, or function(bValue) -> reason or nil
--    cmpAsks       true, or function(bValue): the setter opens a question
--    cmpWhole      the setter writes several keys: undo covers the profile
--    cmpShared     on a selector page: one setting for every entry, counted once
--  The other cmp* and _cmp* names are set by the widgets and by Compare.
--
--  A page:
--    CompareRebind(fn)   the getters keep a profile table in an upvalue
--    CompareRowMark, CompareGateRows   rows of an entry that is off or missing
--    CompareTrackMenu    its own selector menu; its rows: CompareMenuNote, -Tip,
--                        -Extras, -Strike, CompareExtraRow
--    _comparePrebuild    true in Compare's hidden build. Skip a part with
--                        "_prebuilding and not _comparePrebuild", never with
--                        _prebuilding alone, or its rows count only once opened
--    RegisterModule: accountWide (true or { [page] = true }: locked),
--    compareRootPages, compareReadPage (EllesmereUI_GlobalSearch.lua)
--
--  Tables on EllesmereUI, by module folder, all optional:
--    _comparePreview     repaints the page's preview (Hold to Peek);
--                        _comparePreviewPages: { [page] = true }, only these
--    _compareAlign       (copy, live, bRoot): numbers B's entries as A does
--    _compareAfter       refills runtime tables from A after a read under B
--    _compareBars        entries only in B, for the import dialog
--    _compareHold        (on, done): holds the setters' reload while an import
--                        runs; off: one reload if any was due, only of
--                        the previews when done (a full refresh ran)
--    _compareCards, _compareTiles   [folder][page]: the same drawn on the page
--    _compareUnlockElements   (any key) the frames of the profile in use for the
--      map, as a list, read only, UIParent units. key; label, w, h; est: the size is an
--      estimate; point, relPoint, x, y; off: no frame in this profile; own: the
--      spot is this line's, not the registered element's; scale: the frame's
--      own scale; ins: { left, right, top, bottom } between frame and visible
--      art; place(pos): pos moved to where the module really puts the frame
-------------------------------------------------------------------------------
local _, ns = ...
local PP = EllesmereUI.PanelPP
local L, Lf = EllesmereUI.L, EllesmereUI.Lf

-- Compare colour: EllesmereUI.COMPARE_RGB (Panel), one hue for every piece of
-- the mode. The left bar's shape is the main tell, not the hue.
local CMP_RGB = EllesmereUI.COMPARE_RGB or { 12/255, 210/255, 157/255 }
local CMP_R, CMP_G, CMP_B = CMP_RGB[1], CMP_RGB[2], CMP_RGB[3]
local CMP_HEX = string.format("|cff%02x%02x%02x", CMP_R * 255 + 0.5, CMP_G * 255 + 0.5, CMP_B * 255 + 0.5)

local EPS = 1e-4

-- Pages the mode cannot compare, greyed and locked while it runs
-- (EllesmereUI.CompareLocked): every row is account-wide or per character, or
-- the page has no row Compare reads (Talent Reminders). Appearance is locked as
-- a whole: its settings span every module and are not imported. A page with
-- only some account-wide rows is not listed. A module that is account-wide as a
-- whole says so itself (accountWide in its RegisterModule).
local EXCLUDED = {
    ["_EUIProfiles"] = true,
    ["_EUIPatchNotes"] = true,
    ["_EUIGlobal"] = true,
    ["_EUIAppearance"] = true,
    ["EllesmereUIRaidFrames"] = { ["HoverCast"] = true },
    ["EllesmereUIBlizzardSkin"] = { ["Blizzard Window Skins"] = true, ["Tooltips, Menus & Popups"] = true },
    ["EllesmereUIQoL"] = { ["Shifter"] = true },
    ["EllesmereUIAuraBuffReminders"] = { ["Talent Reminders"] = true, ["Loadout Manager"] = true },
}

local function Excluded(module)
    if not module then return nil end
    return EXCLUDED[module] or (EllesmereUI.ModuleAccountWide and EllesmereUI.ModuleAccountWide(module)) or nil
end

-- Modules whose raw differences sit on the profile root (the unlock anchor
-- links, counted for Global Settings): the trace cannot see those reads.
local ROOT_MODULES = { ["_EUIGlobal"] = true }

-- Per-character data parked in a profile, never compared: the export
-- strip's own list (EllesmereUI_Profiles.lua), as key sets.
local PRIVATE_KEYS = {}
for folder, keys in pairs(EllesmereUI._PrivateAddonKeys or {}) do
    local set = {}
    for _, k in ipairs(keys) do set[k] = true end
    PRIVATE_KEYS[folder] = set
end

-- Bookkeeping no row shows: an id counter, the bar picked in the menu, the
-- spec whose bar glows the page edits. Bags, Mythic+ Timer: keys nothing reads
-- any more.
local INTERNAL_KEYS = {
    ["EllesmereUIBags"]            = { bankHideEmptyWhenNested = true, bankSubGroupBy = true },
    ["EllesmereUIDataBars"]        = { nextBarId = true, selectedBarId = true },
    ["EllesmereUICooldownManager"] = { activeSpecKey = true },
    ["EllesmereUIMythicTimer"]     = { titleAlign = true, timerAlign = true, deathAlign = true, objectiveAlign = true },
}

-- Position subtrees: no row shows them, so the sidebar tooltip counts the
-- frames whose position differs. Their numbers are compared in whole screen
-- pixels: the sub-pixel drift a drag or a scale change leaves is not one.
local POSITION_KEYS = {
    ["EllesmereUICooldownManager"] = { cdmBarPositions = true },
}

local S = {
    active = false,      -- mode on (strip shown, walks run)
    token = 0,           -- bumps on every start/end; a stale build drops out
    aName = nil, bName = nil,
    aRoot = nil, bRoot = nil,   -- profile tables at start (replaced = mode ends)
    copies = {},         -- folder -> B copy
    renum = setmetatable({}, { __mode = "k" }), -- B copy -> { map, prefixes } (AlignCopy)
    raw = {},            -- folder -> { [fkey] = true } raw differences, filled by RawOf
    rawN = {},           -- folder -> count
    dirty = {},          -- folder -> true: written to, B's copy to align again
    bGid = nil,          -- B's conditional group that would apply now
    view = false,        -- A was in Default Editing Mode at the start: B is read the same way
    ovOn = false,        -- A has an override group with the current spec (at the start)
    ovShow = false,      -- view or ovOn: B's column is its base, override lines show
    ovA = nil, ovB = nil, -- the current spec's override layers (fkey -> stored value)
    ovName = nil,        -- the group the override lines name (A's, else B's)
    ovCand = {},         -- folder -> { [fkey] = true }: held differently in A and B
    ovCond = {},         -- folder -> { [fkey] = name }: B's column shows its conditional
    ovSig = {},          -- folder -> signature of ovCand (a change counts again)
    peekCopies = {},     -- folder -> B copy as it looks for the spec (Ov.PeekCopy)
    baseCopies = nil,    -- the copies Hold to Peek put aside (peekCopies swapped in)
    root = nil,          -- B's profile-root data swapped in by UnderB (BuildRootCopies)
    peeking = false,
    onlyInA = false,     -- the selected entry of the shown page exists in A only
    peekBuild = nil,     -- the peek shows the page as built under B
    peekBuilding = nil,  -- that build runs (EllesmereUI.CompareInA)
    onlyDiff = false,    -- Only differences: same rows hidden (kept for the session)
    filterPending = false, -- the next walk applies or lifts that filter
    rows = {},           -- folder -> page -> { n, labels[, variants] } (row counts)
    passDirty = {},      -- folder -> true: written to, count its pages again
    passDone = false,    -- the first row pass has finished
    same = false,        -- and it found no difference anywhere (PushCounts)
    cancelPass = nil,    -- stops the running row pass
    swapped = nil,       -- db -> real profile while UnderB runs
    pageCount = 0,
}

local FS, PS = "\31", "\30"   -- fkey separators, as EllesmereUI_SpecOverrides.lua

local function Registry()
    return EllesmereUI.Lite and EllesmereUI.Lite._dbRegistry
end

local function ProfilesDB()
    return EllesmereUIDB and EllesmereUIDB.profiles
end

-------------------------------------------------------------------------------
--  Value comparison: numbers with a tolerance, a missing alpha read as 1,
--  tables compared deep. Only a table of nothing but r, g, b, a is one leaf:
--  an entry with a color of its own (a threshold band) has values beside it.
-------------------------------------------------------------------------------
local function HasColor(t)
    return type(t) == "table" and type(t.r) == "number" and type(t.g) == "number"
        and type(t.b) == "number"
end

local function IsColor(t)
    if not HasColor(t) then return false end
    for k in pairs(t) do
        if k ~= "r" and k ~= "g" and k ~= "b" and k ~= "a" then return false end
    end
    return true
end

local function Same(a, b)
    if type(a) == "number" and type(b) == "number" then return math.abs(a - b) < EPS end
    return a == b
end

-- An empty table and a missing one read the same everywhere (an empty list,
-- no entries): not a difference.
local function Blank(v)
    return v == nil or (type(v) == "table" and next(v) == nil)
end

local function SamePixels(a, b)
    local gamePP = EllesmereUI.PP
    if gamePP and gamePP.ToPixels then
        local ok, pa = pcall(gamePP.ToPixels, a)
        local ok2, pb = pcall(gamePP.ToPixels, b)
        if ok and ok2 and type(pa) == "number" and type(pb) == "number" then
            return math.abs(pa - pb) < 1
        end
    end
    return math.abs(a - b) < 0.5
end

local function SameDeep(a, b, depth)
    if Blank(a) and Blank(b) then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return Same(a, b) end
    local color = HasColor(a) and HasColor(b)
    if color and not Same(a.a or 1, b.a or 1) then return false end
    depth = (depth or 0) + 1
    if depth > 20 then return true end
    for k, v in pairs(a) do
        if not (color and k == "a") and not SameDeep(v, b[k], depth) then return false end
    end
    for k, v in pairs(b) do
        if a[k] == nil and v ~= nil and not (color and k == "a") then return false end
    end
    return true
end

EllesmereUI.CompareSameDeep = SameDeep

-- Raw difference of two module tables (both filled with defaults): every
-- differing leaf as an fkey (folder FS seg PS seg ...), colours as one leaf.
-- Keys starting with "_" are internal markers and are skipped. px: numbers
-- are positions, compared in whole pixels (POSITION_KEYS, anchor links).
local function RawWalk(a, b, folder, prefix, out, depth, px)
    if depth > 30 then return end
    local seen, color = {}, HasColor(a) and HasColor(b)
    for pass = 1, 2 do
        local t = (pass == 1) and a or b
        if type(t) == "table" then
            for k in pairs(t) do
                if not seen[k] and not (type(k) == "string" and k:sub(1, 1) == "_") then
                    seen[k] = true
                    local va, vb
                    if type(a) == "table" then va = a[k] end
                    if type(b) == "table" then vb = b[k] end
                    if color and k == "a" then va, vb = va or 1, vb or 1 end
                    local path = prefix and (prefix .. PS .. tostring(k)) or tostring(k)
                    if Blank(va) and Blank(vb) then
                        -- nothing on either side
                    elseif IsColor(va) or IsColor(vb) then
                        if not (IsColor(va) and IsColor(vb) and SameDeep(va, vb)) then
                            out[folder .. FS .. path] = true
                        end
                    elseif type(va) == "table" and type(vb) == "table" then
                        RawWalk(va, vb, folder, path, out, depth + 1, px)
                    elseif type(va) == "table" or type(vb) == "table" then
                        out[folder .. FS .. path] = true
                    elseif px and type(va) == "number" and type(vb) == "number" then
                        if not SamePixels(va, vb) then out[folder .. FS .. path] = true end
                    elseif not Same(va, vb) then
                        out[folder .. FS .. path] = true
                    end
                end
            end
        end
    end
end

-------------------------------------------------------------------------------
--  B copies, one per module folder
-------------------------------------------------------------------------------
local function LiveProfileOf(folder)
    local reg = Registry()
    if not reg then return nil end
    for _, db in ipairs(reg) do
        if db.folder == folder and type(db.profile) == "table" then return db.profile end
    end
    return nil
end

-- Gives B's entries A's numbers, where each profile counts its own. groups:
-- { a, b (the lists), same(a, b), pin(a, b) } sharing one number space. Same
-- number first (same, or pin: shipped starters), then same alone; what is only
-- in B gets a number A never used (nextId: A's counter, dead: numbers A still
-- names somewhere). Writes B's lists; returns old number -> new.
function EllesmereUI.CompareRenumber(groups, nextId, dead)
    local used, new, claimed, map = {}, {}, {}, {}
    local top = type(nextId) == "number" and nextId - 1 or 0
    local function Num(id) if type(id) == "number" and id > top then top = id end end
    for id in pairs(dead or {}) do used[id] = true; Num(id) end
    for _, g in ipairs(groups) do
        for _, a in ipairs(g.a or {}) do if a.id ~= nil then used[a.id] = true; Num(a.id) end end
    end
    local first = top + 1   -- above every number A has had
    for _, g in ipairs(groups) do
        for _, b in ipairs(g.b or {}) do Num(b.id) end
    end
    for pass = 1, 2 do
        for _, g in ipairs(groups) do
            for _, b in ipairs(g.b or {}) do
                for _, a in ipairs(not new[b] and g.a or {}) do
                    if not new[b] and not claimed[a] and a.id ~= nil and (pass == 2 or a.id == b.id)
                        and (g.same(a, b) or (pass == 1 and g.pin and g.pin(a, b))) then
                        new[b], claimed[a] = a.id, true
                    end
                end
            end
        end
    end
    for _, g in ipairs(groups) do
        for _, b in ipairs(g.b or {}) do
            local id = new[b] or b.id
            if not new[b] and (id == nil or used[id] or (type(id) == "number" and id < first)) then
                top = top + 1
                id = top
            end
            if b.id ~= nil then map[b.id] = id end
            b.id = id
        end
    end
    return map
end

-- The custom Buff / Debuff Manager a profile (its root) has for the current
-- spec, else for its conditional gid, by the core's own order
-- (SpecOverrides_ApplyBm): its key in the store's pointer, the layer, its
-- group, true for a conditional's.
function EllesmereUI.CompareOwnLayer(root, specKey, condKey, gid)
    local s, c = root and root[specKey], root and root[condKey]
    local layouts = type(s) == "table" and type(s.layouts) == "table" and s.layouts or {}
    -- the current spec as its groups hold it (WoW Forever: a class has several)
    local Layer, sid = EllesmereUI.SpecOverrides_OverrideLayer, nil
    if Layer and root then sid = select(4, Layer("EllesmereUIRaidFrames", root)) end
    for _, g in ipairs(sid and root.specOverrideGroups or {}) do
        for _, id in ipairs(layouts[g.id] and g.specs or {}) do
            if id == sid then return g.id, layouts[g.id], g, false end
        end
    end
    local cl = type(c) == "table" and type(c.layouts) == "table" and gid and c.layouts[gid]
    if not cl then return nil end
    for _, g in ipairs(root.condOverrideGroups or {}) do
        if g.id == gid then return "cond:" .. gid, cl, g, true end
    end
    return "cond:" .. gid, cl, {}, true
end

-- B's base Buff / Debuff Manager (what both sides show, SpecOverrides_BaseManagers)
-- and its name, or nil when B's stored data is that layer already.
function EllesmereUI.CompareLayer(specKey)
    local s = S.bRoot and S.bRoot[specKey]
    if type(s) ~= "table" or s.active == nil or type(s.baselineLayout) ~= "table" then return nil end
    return s.baselineLayout, "baseline"
end

-- What an entry only in B needs of B's filters (numbered per profile too), by
-- name, a shipped one by its key: new = filters A lacks, other = A's of the
-- same name with other spells. Put(v, make): v's fields on A's numbers, make(f)
-- adds a missing one to A.
function EllesmereUI.CompareFilters(cfg, fields, bList, aList)
    local plan, hit, seen = { new = {}, other = {} }, {}, {}
    local function Same(a, b)
        if type(a.preset) == "string" or type(b.preset) == "string" then return a.preset == b.preset end
        return a.name == b.name
    end
    local function Differs(a, b)
        local shipped = type(b.preset) == "string"
        for _, p in ipairs({ { a.spells or {}, b.spells or {} }, { b.spells or {}, a.spells or {} } }) do
            for id, on in pairs(p[1]) do
                -- a shipped list grows with the addon: only what both know counts
                if (on and true or false) ~= (p[2][id] and true or false) and not (shipped and p[2][id] == nil) then return true end
            end
        end
        return false
    end
    for _, field in ipairs(fields) do
        for id in pairs(type(cfg[field]) == "table" and cfg[field] or {}) do seen[id] = true end
    end
    for _, b in ipairs(bList or {}) do
        if seen[b.id] then
            for _, a in ipairs(aList or {}) do
                if not hit[b.id] and Same(a, b) then hit[b.id] = a end
            end
            local a = hit[b.id]
            if not a then plan.new[#plan.new + 1] = b
            elseif Differs(a, b) then plan.other[#plan.other + 1] = a.name end
        end
    end
    function plan.Put(v, make)
        for _, b in ipairs(plan.new) do
            local f = make(b)
            for k, x in pairs(f and b or {}) do
                if k ~= "id" then f[k] = type(x) == "table" and EllesmereUI.Lite.DeepCopy(x) or x end
            end
            hit[b.id] = f
        end
        for _, field in ipairs(fields) do
            local t = type(v[field]) == "table" and v[field]
            if t then
                v[field] = {}
                for id, x in pairs(t) do if hit[id] then v[field][hit[id].id] = x end end
            end
        end
    end
    return plan
end

-- The spells B's filter adds (+) and drops (-) against A's, by name: the
-- tooltip of a "Filter 'X': spells" line. ma, mb: the spells of each shown from
-- your own casts only; one whose scope differs is in both lines.
function EllesmereUI.CompareSpellDiff(a, b, ma, mb)
    local function Names(from, minus, mine, other)
        local out = {}
        for id, on in pairs(from or {}) do
            local own = mine and mine[id]
            if on and not (minus and minus[id] and own == (other and other[id])) then
                local nm = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id) or tostring(id)
                out[#out + 1] = own and nm .. " (" .. EllesmereUI.L("MINE") .. ")" or nm
            end
        end
        table.sort(out)
        if #out > 8 then
            local n = #out - 8
            for i = #out, 9, -1 do out[i] = nil end
            out[9] = EllesmereUI.Lf and EllesmereUI.Lf("and %1$d more", n) or ("and " .. n .. " more")
        end
        return out
    end
    local add, drop = Names(b, a, mb, ma), Names(a, b, ma, mb)
    local lines = {}
    if #add > 0 then lines[#lines + 1] = "|cff0cd29d+ " .. table.concat(add, ", ") .. "|r" end
    if #drop > 0 then lines[#lines + 1] = "|cffd97070- " .. table.concat(drop, ", ") .. "|r" end
    return table.concat(lines, "\n")
end

-- The FocusKick bar, which the Cooldown Manager gives every profile it builds:
-- B gets it where A has it. Its function also clears the bar's spells, here in
-- a throwaway store. Overrides name a bar by its place: with any behind it, the
-- new bar goes to the end instead.
function S.LoginFocusKick(cdm, p, live)
    local function At(prof)
        for i, bd in ipairs(prof and prof.cdmBars and prof.cdmBars.bars or {}) do
            if bd.key == cdm.FOCUSKICK_BAR_KEY then return i end
        end
    end
    local bars = p.cdmBars and p.cdmBars.bars
    if not (bars and cdm.EnsureFocusKickBar and At(live)) or At(p) then return end
    local was = EllesmereUI._cdmCompareSpecProfiles
    local depth = S.PushBack(function()
        EllesmereUI._cdmCompareSpecProfiles, cdm._cdmStoreMemo = was, nil
    end)
    EllesmereUI._cdmCompareSpecProfiles, cdm._cdmStoreMemo = {}, nil
    local ok, err = pcall(cdm.EnsureFocusKickBar)
    S.Unwind(depth)
    if not ok then geterrorhandler()(err) end
    local at = At(p)
    for i = at or #bars, #bars - 1 do
        if ns._compareInternals.Spells.CdmBarOv(S.bRoot, i) > 0 then
            local bd = table.remove(bars, at)
            bars[#bars + 1] = bd
            break
        end
    end
end

-- The one-time steps a module runs at login on the profile in use only (style
-- seeds, conversions): B's copy gets them from the module's own functions, or
-- a profile not used since would show them as differences. A step added to a
-- module's login belongs here too. Each is stamped or can run again.
S.login = {
    EllesmereUIRaidFrames = function(ns, p)
        if ns.RF_Stock() then ns.RF_SeedStock(p, ns.RF_Style()) end
        ns.RF_MigrateSmRaidBar(p)
        ns._NormalizePartySyncSections()
        ns._NormalizeTierOffsetAnchors()
    end,
    EllesmereUIUnitFrames = function(ns, p)
        if ns.UF_Blizz() then ns.UF_SeedStock(p, ns.UF_Style(), ns.UF_Forever()) end
        if p.player then ns.UF_EnsurePlayerAuraLanes(p.player) end
        -- Player Aura Bars' first start (CreateBars): Blizzard's Edit Mode
        -- layout, the same for every profile, and the older module's look
        local s, I = p.playerAuraBars, rawget(ns, "_pabInternals")
        if type(s) ~= "table" or not I then return end
        if not s.pabEnableSeeded then
            s.pabEnableSeeded = true
            local old = p.playerAuras
            if s.enabled == nil and type(old) == "table" and old.enabled == true then s.enabled = true end
        end
        if s.enabled == true then I.SeedDefaultBuffsDebuffsFromLegacySources(s) end
    end,
    EllesmereUINameplates = function(ns, p)
        if ns.NP_Blizz() then ns.NP_SeedStock(p) end
        if ns.NP_Classic() then ns.NP_SeedClassic(p) end
        if ns.NP_Forever() then ns.NP_SeedForever(p) end
    end,
    EllesmereUIResourceBars = function(ns, p)
        if ns.ERB_CastBlizz() then ns.ERB_SeedStockCast(p.castBar) end
        if ns.ERB_BarsClassic() then ns.ERB_SeedStockBars(p, "classic") end
    end,
    EllesmereUIDamageMeters = function(ns, p)
        if ns.DMClassic() then ns.DMSeedClassic(p.dm) end
    end,
    EllesmereUICooldownManager = function(ns, p, live)
        S.LoginFocusKick(ns, p, live)
        if not (p.cdmBars and p.cdmBars.enabled) then return end
        ns.MigrateAlwaysShowBuffsToPerBar()
        ns.MigrateCustomBuffBarsToBuffBars()
        for _, bd in ipairs(p.cdmBars.bars or {}) do ns.MigrateGlowModes(bd) end
    end,
    EllesmereUIAuraBuffReminders = function(ns, p)
        ns.MigrateProfile(p)
        ns._abrInternals.EnsureGlowModeMigrated(p.display)
    end,
    EllesmereUIMinimap = function(ns, p) ns.MigrateExtraBtns(p.minimap) end,
    -- Our own list starts on the place and size of Blizzard's tracker (a
    -- profile that has it off: as soon as it is turned on).
    EllesmereUIQuestTracker = function(ns, p)
        local qt, EQT = p.questTracker, ns.EQT
        if type(qt) ~= "table" or qt.customPos ~= nil then return end
        if EQT.DB() == qt then EQT.TakeBlizzardSpot() end
    end,
}
-- Runs them with the module's profile, look and Unlock Mode links on B
-- (S.latches: Latch below); all of it is put back (S.PushBack).
function S.RunLogin(folder, copy)
    local fn, ns = S.login[folder], EllesmereUI._ModuleNS and EllesmereUI._ModuleNS[folder]
    if not (fn and copy and type(ns) == "table") or S.swapped then return end
    local saved, links, latch, setNP = {}, {}, nil, nil
    local live = LiveProfileOf(folder)
    local depth = S.PushBack(function()
        S.latches.Put(latch)
        for k, v in pairs(links) do EllesmereUIDB[k] = v or nil end
        for db, real in pairs(saved) do
            db.profile = real
            if setNP then pcall(setNP, real) end
        end
        -- Raid Frames keeps per-section flags read from the profile
        if folder == "EllesmereUIRaidFrames" and ns._RefreshProxyModes then pcall(ns._RefreshProxyModes) end
    end)
    for _, db in ipairs(Registry() or {}) do
        if db.folder == folder and type(db.profile) == "table" then
            saved[db] = db.profile
            db.profile = copy
        end
    end
    local I = rawget(ns, "_npInternals")
    setNP = type(I) == "table" and rawget(I, "SetProfile")
    if setNP then pcall(setNP, copy) end
    local layout = folder == "EllesmereUIResourceBars" and S.bRoot and S.bRoot.unlockLayout
    if type(layout) == "table" then
        for k, from in pairs({ unlockAnchors = "anchors", unlockWidthMatch = "widthMatch", unlockHeightMatch = "heightMatch",
            unlockWidthMatchExtra = "widthMatchExtra", unlockHeightMatchExtra = "heightMatchExtra" }) do
            links[k] = EllesmereUIDB[k] or false
            EllesmereUIDB[k] = layout[from] or {}
        end
    end
    latch = S.latches.Read(saved)
    S.latches.Clear(latch)
    local ok, err = pcall(fn, ns, copy, live)
    S.Unwind(depth)
    if not ok then geterrorhandler()(err) end
end

-- A module whose profiles number their entries themselves (Data Bars) gives
-- B's copy A's numbers (EllesmereUI._compareAlign[folder](copy, live, B's root)):
-- on every build of a copy, and again after a change in A. fn returns old
-- number -> new and the Unlock Mode key prefixes these numbers follow; the
-- runs add up in S.renum, from B's stored number to the current one.
local function AlignCopy(folder, copy)
    S.RunLogin(folder, copy)
    local fn = copy and EllesmereUI._compareAlign and EllesmereUI._compareAlign[folder]
    if not fn then return end
    local ok, map, prefixes = pcall(fn, copy, LiveProfileOf(folder), S.bRoot)
    if not ok then geterrorhandler()(map); return end
    if not (map and prefixes) then return end
    local sum = S.renum[copy]
    if not sum then S.renum[copy] = { map = map, prefixes = prefixes }; return end
    for old, id in pairs(sum.map) do
        if map[id] and map[id] ~= id then
            sum.map[old] = map[id]
            S.copyGen = (S.copyGen or 0) + 1   -- the kept Unlock Mode count is stale
        end
    end
end

-- B as the game would load it: B's stored table, or for a module synced
-- between A and B what B would get on the next switch (A plus B's excluded
-- keys, as EllesmereUI.SyncModuleToProfiles builds it), then every default of
-- the folder's dbs filled in.
local function BuildCopy(folder)
    local Lite = EllesmereUI.Lite
    local DeepCopy, Merge = Lite and Lite.DeepCopy, Lite and Lite.DeepMergeDefaults
    local profiles = ProfilesDB()
    if not (DeepCopy and Merge and profiles) then return nil end
    local bProf = profiles[S.bName]
    local stored = bProf and bProf.addons and bProf.addons[folder]
    local copy = type(stored) == "table" and DeepCopy(stored) or {}

    local sm = EllesmereUIDB.syncedModules
    local targets = sm and sm[folder]
    local live = LiveProfileOf(folder)
    if type(targets) == "table" and targets[S.aName] and targets[S.bName] and live
       and EllesmereUI._SelectiveOverlay then
        local exclusions = EllesmereUI._syncExclusions and EllesmereUI._syncExclusions[folder]
        local exFn = EllesmereUI._SyncExclusionsWithOverrides
        local aProf = profiles[S.aName]
        if exFn and aProf then
            local ok, m = pcall(exFn, folder, exclusions, aProf, bProf)
            if ok and m then exclusions = m end
        end
        if exclusions and next(exclusions) then
            EllesmereUI._SelectiveOverlay(live, copy, exclusions, DeepCopy)
        else
            copy = DeepCopy(live)
        end
    end

    for _, db in ipairs(Registry()) do
        if db.folder == folder and type(db._profileDefaults) == "table" then
            Merge(copy, db._profileDefaults)
        end
    end
    AlignCopy(folder, copy)
    return copy
end

-- B's spec and conditional overrides for the current spec and context, laid
-- over its copy (B was saved in the state of its last spec and conditional).
-- Written by the core's own writer (SpecOverrides_WriteInto); a deletion
-- marker on a key with a registered default is skipped, as the apply sites do.
local function SegKey(t, seg)
    if t[seg] ~= nil then return seg end
    local n = tonumber(seg)
    if n ~= nil and t[n] ~= nil then return n end
    return seg
end

local function Segments(path)
    local segs = {}
    for seg in (path .. PS):gmatch("(.-)" .. PS) do segs[#segs + 1] = seg end
    return segs
end

local function HasDefault(folder, segs)
    for _, db in ipairs(Registry()) do
        local t = db.folder == folder and db._profileDefaults
        for i = 1, #segs do
            if type(t) ~= "table" then t = nil; break end
            t = t[SegKey(t, segs[i])]
        end
        if t ~= nil then return true end
    end
    return false
end

-- A whole color is copied (B's store keeps its own table), and a table the last
-- removal emptied goes too, both as the core's own apply does it (ApplyLive).
local function SetPath(copy, folder, path, v)
    local segs = Segments(path)
    if v == nil and HasDefault(folder, segs) then return end
    if type(v) == "table" then v = EllesmereUI.Lite.DeepCopy(v) end
    local Write = EllesmereUI.SpecOverrides_WriteInto
    Write(copy, folder .. FS .. path, v)
    if v ~= nil or #segs < 2 then return end
    local last = table.remove(segs)
    local t = copy
    for i = 1, #segs do t = type(t) == "table" and t[SegKey(t, segs[i])] or nil end
    if type(t) == "table" and next(t) == nil and not tonumber(segs[#segs]) and not HasDefault(folder, segs) then
        Write(copy, folder .. FS .. path:sub(1, -#last - 2), nil)
    end
end

-- copy, dv (optional): another copy, read as Default Editing Mode shows it or not.
-- root, gid: another profile's than B's (a preview of A's).
local function ApplyOverrides(folder, copy, dv, root, gid)
    local Peek = EllesmereUI.SpecOverrides_PeekEffectiveValues
    copy = copy or S.copies[folder]
    if dv == nil then dv = S.view or S.ovOn end
    if not root then root, gid = S.bRoot, S.bGid end
    if not (Peek and copy and root) then return end
    local ok, map = pcall(Peek, folder, root, gid, dv)
    if not ok or type(map) ~= "table" then return end
    local NIL = EllesmereUI.SPECOV_NIL
    local prefix = folder .. FS
    for fkey, v in pairs(map) do
        if fkey:sub(1, #prefix) == prefix then
            if v == NIL then v = nil end
            SetPath(copy, folder, fkey:sub(#prefix + 1), v)
        end
    end
end

-- The conditional group B would apply in the current context: B's own groups
-- on the same ladder, its Dark Mode tier reading the B copies (UnderB).
local UnderB   -- forward
local function ResolveBGid()
    local groups = S.bRoot and S.bRoot.condOverrideGroups
    if type(groups) ~= "table" or #groups == 0 or not EllesmereUI.Conditions_ActiveGroup then
        return nil
    end
    -- inside a swap UnderB refuses: the known answer, not "no group"
    if S.swapped then return S.bGid end
    local gid
    UnderB(function()
        local g = EllesmereUI.Conditions_ActiveGroup(groups)
        gid = g and g.id
    end)
    return gid
end

local function CountRaw(folder, out)
    local n = 0
    for _ in pairs(out) do n = n + 1 end
    S.raw[folder], S.rawN[folder] = out, n
end

-- Raid Frames' party_<key> values show only where the key's section is set
-- to custom (EllesmereUIRaidFrames: _IsPartySectionCustom reads
-- partySyncSections[section] == false); elsewhere the party tab shows the
-- raid value, so a party_ difference there is seen nowhere.
local function DropDeadPartyKeys(folder, a, b, out)
    if folder ~= "EllesmereUIRaidFrames" then return end
    local rf = EllesmereUI._ModuleNS and EllesmereUI._ModuleNS.EllesmereUIRaidFrames
    local sections = rf and rf._PARTY_KEY_SECTION
    if type(sections) ~= "table" then return end
    local prefix = folder .. FS .. "party_"
    for fkey in pairs(out) do
        if fkey:sub(1, #prefix) == prefix then
            local base = fkey:sub(#prefix + 1):match("^[^" .. PS .. "]+")
            local sec = base and sections[base]
            if sec then
                local sa = type(a.partySyncSections) == "table" and a.partySyncSections
                local sb = type(b.partySyncSections) == "table" and b.partySyncSections
                if not ((sa and sa[sec] == false) or (sb and sb[sec] == false)) then
                    out[fkey] = nil
                end
            end
        end
    end
end

-- Marks a module leaves in a profile the first time it uses it, no difference.
local START_KEYS = {
    ["EllesmereUIUnitFrames"] = { "player.auraFilterLanesV1", "playerAuraBars.pabBarEnableV1", "playerAuraBars.pabDebuffFiltersV2",
        "playerAuraBars.pabEnchantsAutoV1", "playerAuraBars.pabFilterLanesV1" },
    ["EllesmereUIRaidFrames"] = { "dmDebuff.filtersV2", "dmDebuff.lanesV1" },
}
local function DropStartKeys(folder, a, b, out)
    local top = folder .. FS
    for _, k in ipairs(START_KEYS[folder] or {}) do out[top .. k:gsub("%.", PS)] = nil end
    if folder == "EllesmereUICooldownManager" then
        -- made by the first build: a spec's Bar Glows with none switched on, and
        -- the hidden bar for removed spells
        for _, t in ipairs({ a, b }) do
            for id, e in pairs(t.spec or {}) do
                local key, on = top .. "spec" .. PS .. tostring(id), false
                for _, m in pairs(type(e) == "table" and e.mappings or {}) do on = on or m.enabled ~= false end
                out[key .. PS .. "selectedMapping"] = nil
                if not on then out[key] = nil end
            end
            for i, bd in ipairs(t.cdmBars and t.cdmBars.bars or {}) do
                if bd.isGhostBar then out[top .. "cdmBars" .. PS .. "bars" .. PS .. i] = nil end
            end
        end
    elseif folder == "EllesmereUIUnitFrames" then
        -- Player Aura Bars' filters, as saved: one profile has none, the other
        -- only the shipped presets (B's copy may have got them from a read)
        local saved = S.bRoot and S.bRoot.addons and S.bRoot.addons[folder]
        local fa, fb = a.playerAuraBars and a.playerAuraBars.pabFilters, saved and saved.playerAuraBars and saved.playerAuraBars.pabFilters
        if fa and fb then return end
        for _, f in ipairs((fa or fb or {}).list or {}) do
            if not f.preset then return end
        end
        local key = top .. "playerAuraBars" .. PS .. "pabFilters"
        for k in pairs(out) do
            if k:sub(1, #key) == key then out[k] = nil end
        end
    end
end

-- Stored differences of one module: positions (POSITION_KEYS, in whole
-- pixels) and every other key; bookkeeping and per-character keys are left
-- out.
local function ComputeRaw(folder)
    -- (Hold to Peek has the copies with B's spec values in their place)
    local a, b = LiveProfileOf(folder), (S.baseCopies or S.copies)[folder]
    local out = {}
    if a and b then
        local skip, internal, pos = PRIVATE_KEYS[folder], INTERNAL_KEYS[folder], POSITION_KEYS[folder]
        local a2, b2 = {}, {}
        for k, v in pairs(a) do
            if not ((skip and skip[k]) or (internal and internal[k]) or (pos and pos[k])) then a2[k] = v end
        end
        for k, v in pairs(b) do
            if not ((skip and skip[k]) or (internal and internal[k]) or (pos and pos[k])) then b2[k] = v end
        end
        RawWalk(a2, b2, folder, nil, out, 0)
        DropDeadPartyKeys(folder, a2, b2, out)
        DropStartKeys(folder, a2, b2, out)
        for k in pairs(pos or {}) do
            RawWalk(a[k], b[k], folder, tostring(k), out, 1, true)
        end
    end
    CountRaw(folder, out)
end

-- B's profile-root data as the game would load it on a switch. Fonts: B's
-- snapshot, or none (a switch then keeps the current fonts). Colors: only
-- sections set per profile come from B; a shared section reads the same
-- table for both profiles, so it keeps A's (it may pull from A's root).
local ROOT_FIELDS = { "numberFormat", "darkMode", "customColors", "euiAccent", "chatBubbles" }
local BuildSpellCopy   -- below
local function BuildRootCopies()
    local DeepCopy = EllesmereUI.Lite and EllesmereUI.Lite.DeepCopy
    local a, b = S.aRoot, S.bRoot
    if not (DeepCopy and a and b) then S.root = nil; return end
    local r = { fields = {} }
    r.fields.numberFormat = DeepCopy(b.numberFormat)
    r.fields.darkMode = DeepCopy(b.darkMode)
    r.fields.euiAccent = DeepCopy(b.euiAccent)
    -- nil reads as the module's defaults, as in the game
    r.fields.chatBubbles = DeepCopy(b.chatBubbles)
    local secOf = EllesmereUI._COLOR_SECTION_OF
    local applyAll = EllesmereUI.ColorSectionApplyAll
    if type(secOf) == "table" and applyAll then
        local cc, aCC, bCC = {}, a.customColors or {}, b.customColors or {}
        for k, v in pairs(aCC) do cc[k] = v end
        for key, section in pairs(secOf) do
            if not applyAll(section) then
                cc[key] = DeepCopy(bCC[key])
            end
        end
        r.fields.customColors = cc
    else
        r.fields.customColors = a.customColors
    end
    if type(b.fonts) == "table" then
        local f = DeepCopy(b.fonts)
        if f.global == nil then f.global = "Expressway" end
        if f.outlineMode == nil then f.outlineMode = "shadow" end
        -- Equal fonts: no swap, so no font cache to drop on every walk.
        if not SameDeep(f, EllesmereUIDB.fonts) then r.fonts = f end
    end
    -- Caches to drop after a swap: only for the parts that differ.
    r.nfDiff = not SameDeep(a.numberFormat or {}, r.fields.numberFormat or {})
    -- Colors and dark mode both feed the lazily rebuilt color palette.
    r.colorDiff = not SameDeep(a.customColors or {}, r.fields.customColors or {})
        or not SameDeep(a.darkMode or {}, r.fields.darkMode or {})
    S.root = r
end

-- The Cooldown Manager keeps tracked spells, per-spell settings and Tracking
-- Bars per profile name and spec (EllesmereUIDB.spellAssignments), outside
-- db.profile: a throwaway copy of B's bucket, handed to the CDM store while
-- UnderB runs (EllesmereUI._cdmCompareSpecProfiles, EUI_CDM_Store.lua). Read
-- without creating anything; B without a bucket reads empty.
BuildSpellCopy = function()
    local DeepCopy = EllesmereUI.Lite and EllesmereUI.Lite.DeepCopy
    local sa = EllesmereUIDB and EllesmereUIDB.spellAssignments
    local bucket = type(sa) == "table" and type(sa.profiles) == "table" and sa.profiles[S.bName]
    local sp = type(bucket) == "table" and bucket.specProfiles
    S.spellB = (DeepCopy and type(sp) == "table") and DeepCopy(sp) or {}
    -- the Tracking Bars' Smooth Bars, beside the specs (GetTBBSmoothSettings)
    local sm = type(bucket) == "table" and bucket.tbbSmooth
    S.smoothB = (DeepCopy and type(sm) == "table") and DeepCopy(sm) or {}
    -- WoW Forever: each store keeps the class under a key of its own, so B's is
    -- resolved against B's store (ComputeLiveSpecKey, EUI_CDM_Spec.lua). Unset
    -- on Retail: both stores use the live spec's.
    S.specA, S.specB = nil, nil
    local ns = EllesmereUI._ModuleNS and EllesmereUI._ModuleNS.EllesmereUICooldownManager
    if EllesmereUI.IS_FOREVER and ns and ns.GetActiveSpecKey then
        local i = C_SpecializationInfo.GetSpecialization()
        local id = i and i ~= 0 and C_SpecializationInfo.GetSpecializationInfo(i)
        if id and id ~= 0 then
            S.specA = ns.GetActiveSpecKey()
            S.specB = tostring(EllesmereUI.SpecFor(id, EllesmereUI.SpecHasStringEntry, S.spellB))
        end
    end
end
-- The key S.spellB (and a Spells.Scratch of it) holds the current spec under.
local function SpecKeyB(ns)
    return S.specB or ns and ns.GetActiveSpecKey and ns.GetActiveSpecKey() or nil
end

-- Unlock Mode anchor links (Global Settings): B's snapshot against the live
-- links. A profile without a snapshot is stamped from the live links on its
-- first switch, so it would get A's links: nothing to count.
local function ComputeRootRaw()
    local b = S.bRoot
    local glob = {}
    local snap = EllesmereUI._SnapshotUnlockLayout
    if b and snap and type(b.unlockLayout) == "table" then
        local ok, live = pcall(snap)
        if ok and type(live) == "table" then
            RawWalk(live, b.unlockLayout, "_EUIGlobal", "unlockLayout", glob, 0, true)
        end
    end
    CountRaw("_EUIGlobal", glob)
end

-- The stored differences of a module, or of the anchor links ("_EUIGlobal"):
-- worked out when first read. A write drops them (Walk).
local function RawOf(folder)
    if not S.raw[folder] then
        if folder == "_EUIGlobal" then ComputeRootRaw() else ComputeRaw(folder) end
    end
    return S.raw[folder]
end

-- Whether the Cooldown Manager's spells of any spec differ (its store lies outside
-- the profile). Empty lists, the bar picked in a menu and Bar Glows as they start
-- are no difference.
local function SpellsDiffer()
    local sa = EllesmereUIDB.spellAssignments
    local bucket = type(sa) == "table" and type(sa.profiles) == "table" and sa.profiles[S.aName] or {}
    local function Bare(t)
        local o
        for k, v in pairs(t) do
            if type(v) == "table" then v = Bare(v) end
            if v ~= nil and k ~= "selectedBar" and not (type(k) == "string" and k:sub(1, 1) == "_") then
                o = o or {}
                o[k] = v
            end
        end
        return o
    end
    local function Specs(t)
        local out = {}
        for key, prof in pairs(t) do
            local p = type(prof) == "table" and Bare(prof) or nil
            local bg = p and p.barGlows
            if bg and bg.enabled == true then
                bg.enabled = nil
                if not next(bg) then p.barGlows = nil end
            end
            out[key] = p and next(p) and p or nil
        end
        return out
    end
    local a, b = Specs(bucket.specProfiles or {}), Specs(S.spellB or {})
    -- WoW Forever: each store has the class under a key of its own
    if S.specA and S.specA ~= S.specB then b[S.specA], b[S.specB] = b[S.specB], nil end
    return not SameDeep(a, b) or not SameDeep(Bare(bucket.tbbSmooth or {}), Bare(S.smoothB or {}))
end

-- Where saved values differ that no page counts, by name (nil: nowhere): asked
-- once every row agrees, before the strip says "No differences found".
function S.Unshown()
    local a, b, names = S.aRoot, S.bRoot, {}
    if not (a and b) then return nil end
    local function Name(folder)
        names[#names + 1] = L(EllesmereUI.GetModuleTitle and EllesmereUI:GetModuleTitle(folder) or folder)
    end
    local shared = EllesmereUI.ModuleAccountWide
    for folder in pairs(S.copies) do
        local differs = not (shared and shared(folder)) and (next(RawOf(folder)) ~= nil
            or folder == "EllesmereUICooldownManager" and SpellsDiffer())
        if differs then Name(folder) end
    end
    if (a.disableWindowSkins or false) ~= (b.disableWindowSkins or false) then names[#names + 1] = EllesmereUI.L("Window Skins") end
    local r = S.root
    if r and (r.fonts or r.nfDiff or r.colorDiff or not SameDeep(a.euiAccent, r.fields.euiAccent)
        or not SameDeep(a.chatBubbles, r.fields.chatBubbles)) then Name("_EUIGlobal") end
    if next(RawOf("_EUIGlobal")) then names[#names + 1] = EllesmereUI.L("Unlock Mode") end
    -- overrides, also those of another spec. Of the layouts only what a group
    -- stored: the baseline and the active mark follow the profile in use.
    local out = {}
    for _, k in ipairs({ "specOverrides", "specOverrideGroups", "condOverrides", "condOverrideGroups", "unlockOverrideAnchors" }) do
        RawWalk(a[k] or {}, b[k] or {}, k, nil, out, 0)
    end
    for _, k in ipairs({ "specUnlockOverrides", "condUnlockOverrides", "specBmOverrides", "condBmOverrides", "specDmOverrides", "condDmOverrides" }) do
        RawWalk(a[k] and a[k].layouts or {}, b[k] and b[k].layouts or {}, k, nil, out, 0)
    end
    if next(out) then names[#names + 1] = EllesmereUI.L("Overrides") end
    table.sort(names)
    return #names > 0 and names or nil
end

-- Style latches: each module reads its look from its profile once a session
-- (a profile switch reloads). Under B the latches of the swapped folders are
-- cleared, so B's page builds with B's look (Style banners, gated rows,
-- preview art), and put back after. Minimap and the Threat Meter keep theirs
-- (on the addon object / file upvalues, out of reach).
local Latch = {}
do
    -- { module ns folder, db folder if another, fields }
    local LIST = {
        { "EllesmereUIUnitFrames", nil, { "_ufStyle", "_ufForever", "UF_BLIZZ", "_pabStyle" } },
        { "EllesmereUINameplates", nil, { "_npStyle", "_npForever" } },
        { "EllesmereUIDamageMeters", nil, { "_dmStyle", "_dmForever", "_dmFvKind", "_dmFvHeavy" } },
        { "EllesmereUICooldownManager", nil, { "_cdmIconStyle", "_cdmFvIcons", "_cdmBarStyle", "_cdmFvBars" } },
        { "EllesmereUIRaidFrames", nil, { "_rfStyle" } },
        { "EllesmereUIResourceBars", nil, { "_erbCastStyle", "_erbFvCast", "_erbBarsStyle" } },
        { "EllesmereUIQuestTracker", nil, { "_qtStyle" } },
        { "EllesmereUIChat", nil, { "_chatStyle", "_chatForeverFlag", "_chatForever", "_chatFvKind" } },
        { "EllesmereUIBlizzardSkin", "EllesmereUIDragonRiding", { "_edrStyle" } },
    }
    -- A cleared latch reads the profile again; UF's kit pointer goes back to
    -- the Blizzard kit, which UF_Style replaces only for Classic / Forever.
    -- One entry { ns, field, value } per latch: a nil value must not shift
    -- a flat list.
    local function Clear(rec)
        for i = 1, #rec do
            local n, k = rec[i][1], rec[i][2]
            if k == "UF_BLIZZ" then
                n[k] = n.UF_KITS and n.UF_KITS.blizzard or rec[i][3]
            else
                n[k] = nil
            end
        end
    end
    -- The latches of the swapped folders as they are; Latch.Clear empties them.
    function Latch.Read(saved)
        local folders, rec = {}, {}
        for db in pairs(saved) do
            if db.folder then folders[db.folder] = true end
        end
        local reg = EllesmereUI._ModuleNS
        for _, e in ipairs(LIST) do
            local n = reg and reg[e[1]]
            if type(n) == "table" and folders[e[2] or e[1]] then
                for _, k in ipairs(e[3]) do
                    rec[#rec + 1] = { n, k, rawget(n, k) }
                end
            end
        end
        return rec
    end
    Latch.Clear = Clear
    function Latch.Put(rec)
        if not rec then return end
        for i = 1, #rec do rec[i][1][rec[i][2]] = rec[i][3] end
    end
    S.latches = Latch
end

-------------------------------------------------------------------------------
--  The way back. What points anything at B first hands in the function that
--  puts it back (S.PushBack -> depth) and runs it with S.Unwind(depth). The
--  game may cut a call off ("script ran too long") before it gets there: the
--  next frame, the end of Compare and the logout run what is left. An entry
--  goes only once it has run through, so each can run again from its start.
-------------------------------------------------------------------------------
do
    local back = {}
    -- No parent: it runs while the interface is hidden too.
    local watch = CreateFrame("Frame")
    watch:Hide()
    function S.PushBack(fn)
        local depth = #back
        if depth == 0 then watch:Show() end
        back[depth + 1] = fn
        return depth
    end
    function S.Unwind(depth)
        for i = #back, depth + 1, -1 do
            back[i]()
            back[i] = nil
        end
        if depth == 0 then watch:Hide() end
    end
    watch:SetScript("OnUpdate", function() S.Unwind(0) end)
    -- Before Lite writes db.profile into the saved copy.
    if EllesmereUI.Lite and EllesmereUI.Lite.RegisterPreLogout then
        EllesmereUI.Lite.RegisterPreLogout(function() S.Unwind(0) end)
    end
    -- For a module's _compareAlign and manager checks: fn runs with db.profile
    -- pointing at copy; after (optional) runs once the profile is back.
    -- Returns pcall's results.
    function EllesmereUI.CompareOnProfile(db, copy, fn, after)
        local keep = db.profile
        local depth = S.PushBack(function()
            db.profile = keep
            if after then after() end
        end)
        db.profile = copy
        local ok, err = pcall(fn)
        S.Unwind(depth)
        return ok, err
    end
end

-------------------------------------------------------------------------------
--  The swap. fn runs with every db.profile of a copied folder pointing at its
--  B copy; the real tables are put back on every path (S.PushBack).
--  No nesting, and never while the gold walk's trace holds the profiles
--  (that one is synchronous too, so the two never overlap).
-------------------------------------------------------------------------------
UnderB = function(fn, ...)
    local reg = Registry()
    local spells = S.spellDraw or S.spellB   -- Spells.Scratch: for this one call
    S.spellDraw = nil
    if S.swapped or not reg then return false end
    local saved = {}
    local r, aRoot = S.root, S.aRoot
    local rebind = EllesmereUI.RunCompareRebinds
    local npDB, npSet, latch
    local savedFields, savedFonts, fontsSwapped
    local depth = S.PushBack(function()
        EllesmereUI._cdmCompareSpecProfiles, EllesmereUI._cdmCompareTbbSmooth = nil, nil
        pcall(Latch.Put, latch)
        S.latch = nil
        for db, real in pairs(saved) do db.profile = real end
        if npSet then pcall(npSet, npDB.profile) end
        if rebind then rebind() end
        S.held = nil
        if savedFields then
            for _, f in ipairs(ROOT_FIELDS) do aRoot[f] = savedFields[f] end
        end
        -- Also when nil: a nil account font table (after Appearance reset) goes back as nil.
        if fontsSwapped then EllesmereUIDB.fonts = savedFonts end
        S.swapped, S.npSet, S.npDB = nil, nil, nil
        -- Caches filled from B during the call are dropped (each rebuilds from A).
        if savedFields then
            if fontsSwapped and EllesmereUI.InvalidateFontCache then pcall(EllesmereUI.InvalidateFontCache) end
            if r.nfDiff and EllesmereUI.RefreshNumberFormat then pcall(EllesmereUI.RefreshNumberFormat) end
            if r.colorDiff then
                if EllesmereUI.GetCustomColorsDB then pcall(EllesmereUI.GetCustomColorsDB) end
                if EllesmereUI.InvalidateColorCache then pcall(EllesmereUI.InvalidateColorCache) end
            end
        end
        -- The CDM keeps the last key it resolved: A's again, or its spec check
        -- takes B's for a change of spec.
        if S.specB and spells then pcall(EllesmereUI._ModuleNS.EllesmereUICooldownManager.GetActiveSpecKey) end
        -- A module that keeps values worked out from its profile (Raid Frames)
        -- works them out from A again: its live frames read them.
        for db in pairs(saved) do
            local after = EllesmereUI._compareAfter and EllesmereUI._compareAfter[db.folder]
            if after then
                local okA, errA = pcall(after)
                if not okA then geterrorhandler()(errA) end
            end
        end
    end)
    S.swapped = saved
    for _, db in ipairs(reg) do
        local c = db.folder and S.copies[db.folder]
        if c and type(db.profile) == "table" then
            saved[db] = db.profile
            db.profile = c
        end
    end
    -- Nameplates keeps a profile alias per file (p, set through SetProfile):
    -- pointed at B for the call, then at the real table, so getters reading
    -- it follow the swap and none is left on the copy.
    for db in pairs(saved) do
        if db.folder == "EllesmereUINameplates" then
            local mns = EllesmereUI._ModuleNS and EllesmereUI._ModuleNS.EllesmereUINameplates
            local I = type(mns) == "table" and rawget(mns, "_npInternals")
            npSet = type(I) == "table" and rawget(I, "SetProfile") or nil
            npDB = npSet and db
        end
    end
    if npSet then pcall(npSet, npDB.profile) end
    S.npSet, S.npDB = npSet, npDB
    -- Page builders that keep a profile table for their getters follow the
    -- swap the same way (EllesmereUI.CompareRebind), here and after it.
    S.held = rebind and rebind()   -- none is collected before the swap back
    -- Profile-root data: the same rule. All of A's noted before the first is
    -- swapped: the way back writes every one.
    if r and aRoot then
        local own = {}
        for _, f in ipairs(ROOT_FIELDS) do own[f] = aRoot[f] end
        savedFields = own
        for _, f in ipairs(ROOT_FIELDS) do aRoot[f] = r.fields[f] end
        if r.fonts then
            savedFonts, fontsSwapped = EllesmereUIDB.fonts, true
            EllesmereUIDB.fonts = r.fonts
            -- Under pcall: nothing between the swap and the put-back may raise.
            if EllesmereUI.InvalidateFontCache then pcall(EllesmereUI.InvalidateFontCache) end
        end
        -- The palette rebuilds lazily from the root fields: drop it so a read
        -- under B rebuilds from B, never from a palette A left behind.
        if r.colorDiff and EllesmereUI.InvalidateColorCache then pcall(EllesmereUI.InvalidateColorCache) end
        -- Only the cache: RefreshNumberFormat would redraw the live frames in B's format.
        if r.nfDiff then pcall(EllesmereUI.DropNumberFormat) end
    end
    if spells then EllesmereUI._cdmCompareSpecProfiles, EllesmereUI._cdmCompareTbbSmooth = spells, S.smoothB end
    local okL, was = pcall(Latch.Read, saved)
    if okL then
        latch, S.latch = was, was
        pcall(Latch.Clear, was)
    end
    local ok, err = pcall(fn, ...)
    S.Unwind(depth)
    if not ok and err then geterrorhandler()(err) end
    return ok, err
end

-- A selector page (CDM bars, Data Bars, Action Bars, unit frames) is read
-- under B with A's selection key, never with A's index or B's stored
-- selection: the page's setter picks the same entry in B's copy, and A's
-- selection is put back after (restore() where it is stored in the
-- profile). Returns ok, inB (false: the entry exists in A only and fn did
-- not run) and the key (nil on a page without a selector). scratch
-- (optional): Spells.Scratch, for a build or a redraw.
local function UnderBKey(folder, page, fn, scratch)
    local PV = EllesmereUI.PageVariants
    local v = PV and folder and page and PV(folder, page)
    local key = v and v.currentKey
    if scratch then S.spellDraw = scratch() end
    if key == nil then return UnderB(fn), true, nil end
    local idA = v.identity and v.identity(key)
    local inB = false
    local depth = S.PushBack(function()
        if v.restore then pcall(v.restore) else pcall(v.setter, key) end
    end)
    local ok = UnderB(function()
        local vb = PV(folder, page)
        if not vb then return end
        for _, k in ipairs(vb.keys) do
            if k == key then inB = true; break end
        end
        if inB and vb.identity and vb.identity(key) ~= idA then inB = false end
        if not inB then return end
        vb.setter(key)
        -- a builder's kept table may hang off the selection
        if EllesmereUI.RunCompareRebinds then EllesmereUI.RunCompareRebinds() end
        fn()
    end)
    S.Unwind(depth)
    -- refused (a swap runs) or failed: no answer, never "only in A"
    if not ok then inB = nil end
    return ok, inB, key
end

-------------------------------------------------------------------------------
--  Row values and the chip text
-------------------------------------------------------------------------------
local function Pack(ok, ...)
    if not ok then return nil end
    return { n = select("#", ...), ... }
end

-- Hold to Peek's build of a page (S.peekBuilding, inside the swap): fn runs
-- with the real profiles for the one call (db.profile, Nameplates' alias and
-- the kept tables of EllesmereUI.CompareRebind and the CDM spec store; root
-- data stays on B), so a slot builder can keep what only A shows and the
-- peek strikes it. Nil outside that build.  EllesmereUI.CompareInA(fn, ...) -> fn's results
do
    local keptSpell
    local function Point(toReal)
        for db, real in pairs(S.swapped) do
            db.profile = toReal and real or S.copies[db.folder]
        end
        if toReal then
            keptSpell, EllesmereUI._cdmCompareSpecProfiles = EllesmereUI._cdmCompareSpecProfiles, nil
        else
            EllesmereUI._cdmCompareSpecProfiles, keptSpell = keptSpell, nil
        end
        EllesmereUI._cdmCompareTbbSmooth = not toReal and S.smoothB or nil
        if S.npSet then pcall(S.npSet, S.npDB.profile) end
        if S.latch then pcall(toReal and Latch.Put or Latch.Clear, S.latch) end
        if EllesmereUI.RunCompareRebinds then EllesmereUI.RunCompareRebinds() end
    end
    function EllesmereUI.CompareInA(fn, ...)
        if not (S.peekBuilding and S.swapped) then return nil end
        Point(true)
        local ok, r = (function(k, ...) return k, { n = select("#", ...), ... } end)(pcall(fn, ...))
        Point(false)
        -- the caller does not run fn a second time; reported in dev mode
        if not ok then
            if EllesmereUI.IsDevModeActive and EllesmereUI.IsDevModeActive() then geterrorhandler()(r[1]) end
            return nil
        end
        return unpack(r, 1, r.n)
    end
end

-- The profile-root table a read sees: B's while a read runs under B (only
-- ROOT_FIELDS are swapped into A's root), else the active profile's. For
-- root data a module reads itself (Action Bars' bar spells).
function EllesmereUI.CompareProfileRoot()
    if S.swapped and S.bRoot then return S.bRoot end
    return EllesmereUI.GetActiveProfileData and EllesmereUI.GetActiveProfileData() or nil
end

-- B's copy of a module's profile while Compare runs, with both profiles'
-- names. Read only: never written, and a caller keeps none of its tables
-- (an import deep-copies what it takes). Nil outside Compare.
function EllesmereUI.CompareOtherProfile(folder)
    if not (S.active and S.passDone) then return nil end
    return S.copies[folder], S.aName, S.bName
end

local function ReadAccessor(acc)
    if not acc.getValue then return nil end
    return Pack(pcall(acc.getValue))
end

local function SamePacked(x, y)
    if not (x and y) then return true end   -- a getter failed: not comparable
    local n = math.max(x.n, y.n)
    for i = 1, n do
        if not SameDeep(x[i], y[i]) then return false end
    end
    return true
end

local function FmtNumber(v)
    if math.abs(v - math.floor(v + 0.5)) < EPS then
        return tostring(math.floor(v + 0.5))
    end
    local s = string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")
    return s
end

local function ColorOf(p)
    if not p then return nil end
    if HasColor(p[1]) then return p[1].r, p[1].g, p[1].b end
    if type(p[1]) == "number" and type(p[2]) == "number" and type(p[3]) == "number" then
        return p[1], p[2], p[3]
    end
    return nil
end

-- One accessor's value as its control shows it; colour accessors return the
-- rgb. full: long strings are not cut (the text compared, not the text shown).
local function ChipText(acc, p, full)
    if not p then return nil end
    local t = acc.type
    if t == "colorpicker" or IsColor(p[1]) then
        local r, g, b = ColorOf(p)
        if r then
            local text = string.format("#%02x%02x%02x", r * 255 + 0.5, g * 255 + 0.5, b * 255 + 0.5)
            local a = HasColor(p[1]) and p[1].a or p[4]
            if type(a) == "number" and a < 1 - EPS and acc.hasAlpha ~= false then
                text = text .. " " .. math.floor(a * 100 + 0.5) .. "%"
            end
            return text, r, g, b
        end
    end
    local v = p[1]
    -- Pixel sliders show screen pixels; their capture getter reads the saved
    -- coordinate units (PixelizeSliderCfg converts only the control).
    if t == "slider" and acc.pixel and type(v) == "number" then
        local gamePP = EllesmereUI.PP
        if gamePP and gamePP.ToPixels then
            local okP, px = pcall(gamePP.ToPixels, v)
            if okP and type(px) == "number" then v = px end
        end
    end
    if t == "dropdown" and acc.values ~= nil and v ~= nil then
        local values, order = acc.values, acc.order
        if type(values) == "function" then
            local ok, r = pcall(values); values = ok and r or nil
        end
        if type(order) == "function" then
            local ok, r = pcall(order); order = ok and r or nil
        end
        local WI = EllesmereUI._widgetInternals
        if type(values) == "table" and WI and WI.DDResolveLabel then
            local ok, label = pcall(WI.DDResolveLabel, values, type(order) == "table" and order or {}, v)
            if ok and label ~= nil then return tostring(label) end
        end
    end
    if type(v) == "boolean" then return v and EllesmereUI.L("On") or EllesmereUI.L("Off") end
    if type(v) == "number" and t == "slider" then
        -- The slider box's own format (FormatVal in BuildSliderCore).
        local step = acc.pixel and 1 or (tonumber(acc.step) or 1)
        if step >= 1 then return tostring(math.floor(v + 0.5)) end
        if step < 0.1 then return string.format("%.2f", v) end
        return string.format("%.1f", v)
    end
    if type(v) == "number" then return FmtNumber(v) end
    if type(v) == "string" then
        if not full and #v > 24 then v = v:sub(1, 23) .. "..." end
        return v
    end
    -- nothing set: what the control shows (an unticked box, an empty choice)
    if v == nil then return (t == "toggle" or t == "checkbox") and EllesmereUI.L("Off") or EllesmereUI.L("None") end
    return "{...}"
end

-- A row differs only where its control would show something else (the same box
-- text, screen pixel or dropdown entry reads as equal). A swatch without opacity
-- (hasAlpha false) counts by its colour alone. An order (cmpOrder): only the
-- keys both lists hold, nil in either profile is no difference; returns true
-- and both shared lists when they differ.
local function AccDiffers(acc, pa, pb)
    if acc.cmpOrder then
        local la, lb = pa and pa[1], pb and pb[1]
        if type(la) ~= "table" or type(lb) ~= "table" then return false end
        local inA, inB, sa, sb = {}, {}, {}, {}
        for _, k in ipairs(la) do inA[k] = true end
        for _, k in ipairs(lb) do inB[k] = true end
        for _, k in ipairs(la) do if inB[k] then sa[#sa + 1] = k end end
        for _, k in ipairs(lb) do if inA[k] then sb[#sb + 1] = k end end
        for i = 1, #sa do
            if sa[i] ~= sb[i] then return true, sa, sb end
        end
        return false
    end
    if SamePacked(pa, pb) then return false end
    local color = acc.type == "colorpicker" or IsColor(pa[1]) or IsColor(pb[1])
    if color and acc.hasAlpha == false then
        local r, g, b = ColorOf(pa)
        local r2, g2, b2 = ColorOf(pb)
        if r and r2 and Same(r, r2) and Same(g, g2) and Same(b, b2) then return false end
    end
    if color or (pa.n <= 1 and pb.n <= 1) then
        local ta, tb = ChipText(acc, pa, true), ChipText(acc, pb, true)
        if ta and ta == tb and ta ~= "{...}" then return false end
    end
    return true
end

-- Gated accessors (cmpGate, the gradient's settings in
-- EllesmereUI_Widgets_Gradient.lua) are compared only while their gate is on
-- in A or in B: a gradient that is off in both shows nothing of itself.
local function GatedOff(acc, j, aRow, bRow)
    if not acc.cmpGate then return false end
    local ga, gb = aRow.gate, bRow.gate
    return not (ga and ga[j]) and not (gb and gb[j])
end

-------------------------------------------------------------------------------
--  Override lines: a setting whose key the current spec's override group
--  holds differently in A and B is one more difference of its row. Only
--  where B's column is its base (S.ovShow, as A's Default Editing Mode).
--  Both layers are read again on every walk; a folder whose candidates
--  change counts its pages again. Getters are traced only in such folders.
-------------------------------------------------------------------------------
local Ov = {}
do
    local function FolderOf(fkey) return fkey:match("^([^" .. FS .. "]+)") end

    -- Hold to Peek shows B as it looks for the current spec. Where B's column
    -- is its base only because A has a group with the spec (outside Default
    -- Editing Mode), the peek reads copies of its own with B's spec values.
    function Ov.PeekCopy(folder)
        local c = S.ovOn and not S.view and BuildCopy(folder) or nil
        S.peekCopies[folder] = c
        if c then ApplyOverrides(folder, c, false) end
    end
    function Ov.PeekSwap(on)
        if on and not S.baseCopies and next(S.peekCopies) then
            S.baseCopies, S.copies = S.copies, S.peekCopies
        elseif not on and S.baseCopies then
            S.copies, S.baseCopies = S.baseCopies, nil
        end
    end

    -- A has an override group with the current spec.
    function Ov.OnNow()
        local cur, own = EllesmereUI.SpecOverrides_CurrentSpecID, EllesmereUI.SpecOverrides_OwningGroupFor
        return (cur and own and own(cur()) ~= nil) or false
    end

    -- Reads both layers. Returns the folders whose candidates changed.
    function Ov.Refresh()
        local Layer = EllesmereUI.SpecOverrides_OverrideLayer
        local cand, cond, changed = {}, {}, {}
        S.ovA, S.ovB, S.ovName = nil, nil, nil
        if Layer and S.ovShow and S.bRoot then
            local okA, a, gA = pcall(Layer, nil)
            local okB, b, gB, cb = pcall(Layer, nil, S.bRoot, S.bGid, true)
            if okA and okB and type(a) == "table" and type(b) == "table" then
                S.ovA, S.ovB, S.ovName = a, b, gA or gB
                local function Add(fk)
                    local f = FolderOf(fk)
                    if f then cand[f] = cand[f] or {}; cand[f][fk] = true end
                end
                for fk, v in pairs(a) do if not SameDeep(v, b[fk]) then Add(fk) end end
                for fk in pairs(b) do if a[fk] == nil then Add(fk) end end
                for fk, name in pairs(type(cb) == "table" and cb or {}) do
                    local f = FolderOf(fk)
                    if f then cond[f] = cond[f] or {}; cond[f][fk] = name end
                end
            end
        end
        local seen = {}
        for f, set in pairs(cand) do
            local list = {}
            for fk in pairs(set) do list[#list + 1] = fk .. "=" .. tostring(S.ovA[fk]) .. "/" .. tostring(S.ovB[fk]) end
            table.sort(list)
            local sig = table.concat(list, ";")
            if S.ovSig[f] ~= sig then changed[f] = true end
            S.ovSig[f], seen[f] = sig, true
        end
        for f in pairs(S.ovSig) do
            if not seen[f] then S.ovSig[f] = nil; changed[f] = true end
        end
        S.ovCand, S.ovCond = cand, cond
        return changed
    end

    -- A colour is one value: the channel keys (r g b a in a table, or
    -- <name>R/G/B/A) of the colour a getter reads, with an opacity key of its
    -- own (<name>Alpha, <name>Opacity). A getter that reads several colours:
    -- the one the differing keys belong to. Returns nil without one, else its
    -- keys and whether every differing key is one of them.
    function Ov.Colour(all, cand)
        local has, fams, n, pick = {}, {}, 0, nil
        for _, fk in ipairs(all) do has[fk] = true end
        local function Fam(fk)
            local p, c = fk:match("^(.*" .. PS .. ")([rgba])$")
            if p and has[p .. "r"] and has[p .. "g"] and has[p .. "b"] then return p end
            p, c = fk:match("^(.*)([RGBA])$")
            if p and has[p .. "R"] and has[p .. "G"] and has[p .. "B"] then return p end
        end
        for _, fk in ipairs(all) do
            local p = Fam(fk)
            if p then
                if not fams[p] then fams[p] = {}; n, pick = n + 1, p end
                fams[p][#fams[p] + 1] = fk
            end
        end
        if n > 1 then
            pick = nil
            for _, fk in ipairs(cand) do pick = pick or Fam(fk) end
        end
        local col = pick and fams[pick]
        if not col then return nil end
        if n == 1 and not (has[pick .. "a"] or has[pick .. "A"]) then
            local own, more = nil, false
            for _, fk in ipairs(all) do
                if fk:find("Alpha$") or fk:find("Opacity$") then own, more = fk, own ~= nil end
            end
            if own and not more then col[#col + 1] = own end
        end
        local mine, ok = {}, true
        for _, fk in ipairs(col) do mine[fk] = true end
        for _, fk in ipairs(cand) do ok = ok and mine[fk] == true end
        return col, ok
    end

    -- fn traces getters (SpecOverrides_Accessor...): a trace the game cuts off
    -- ends on the way back, before a swap around it does. Returns fn's results
    -- as Pack does, nil when it failed.
    function Ov.Traced(fn, ...)
        local depth = S.PushBack(function()
            local Stop, rebind = EllesmereUI.SpecOverrides_EndTrace, EllesmereUI.RunCompareRebinds
            if Stop and Stop() and rebind then rebind() end
        end)
        local r = Pack(pcall(fn, ...))
        S.Unwind(depth)
        return r
    end

    -- The stored keys the accessors of a page's rows read, traced together into
    -- tr.reads: a builder's kept tables (EllesmereUI.CompareRebind) follow the
    -- trace once for all of them, the list of those grows with every page built.
    function Ov.Trace(cfgs, tr)
        local Reads = EllesmereUI.SpecOverrides_AccessorReads
        if tr.reads or not Reads then return end
        local list = {}
        for i = 1, #cfgs do
            for _, acc in ipairs(cfgs[i].accessors or { cfgs[i] }) do
                if acc.getValue then list[#list + 1] = acc end
            end
        end
        local r = Ov.Traced(Reads, list, EllesmereUI.RunCompareRebinds)
        tr.reads = r and r[1] or {}
    end

    -- The keys behind one accessor that matter here, traced once per read of
    -- a page (tr: shared by its A and B read): { all, cand, cond, and for a
    -- colour col, colOk (Ov.Colour) } or false.
    function Ov.Keys(acc, folder, tr)
        local k = tr[acc]
        if k ~= nil then return k end
        k = false
        local reads = tr.reads and tr.reads[acc]
        local cs, cd = S.ovCand[folder] or {}, S.ovCond[folder] or {}
        if reads then
            local all, cand, cname = {}, {}, nil
            -- a colour A never set reads as its missing table only: its
            -- channels join where a layer holds one
            local colour = acc.type == "colorpicker"
            if colour then
                local more = {}
                for fk in pairs(reads) do
                    local t = fk .. PS
                    if cs[t .. "r"] or cs[t .. "g"] or cs[t .. "b"] or cs[t .. "a"] then more[#more + 1] = t end
                end
                for _, t in ipairs(more) do
                    for c in ("rgba"):gmatch(".") do reads[t .. c] = true end
                end
            end
            for fk in pairs(reads) do
                all[#all + 1] = fk
                if cs[fk] then cand[#cand + 1] = fk end
                if cd[fk] then cname = cname or cd[fk] end
            end
            if #cand > 0 or cname then
                table.sort(all); table.sort(cand)
                k = { all = all, cand = cand, cond = cname }
                if colour and #cand > 0 then k.col, k.colOk = Ov.Colour(all, cand) end
            end
        end
        tr[acc] = k
        return k
    end

    -- A registered default at a key's path (what a deletion marker shows).
    local function DefaultAt(folder, segs)
        for _, db in ipairs(Registry()) do
            local t = db.folder == folder and db._profileDefaults
            for i = 1, #segs do
                if type(t) ~= "table" then t = nil; break end
                t = t[SegKey(t, segs[i])]
            end
            if t ~= nil then return t end
        end
    end

    -- The getter's value with the given stored values laid over the
    -- profile it reads now (A's, or B's copy inside the swap): a copy of
    -- only the tables on each key's path; nothing is written.
    local function Through(acc, folder, vals)
        local db
        for _, d in ipairs(Registry() or {}) do
            if d.folder == folder and type(d.profile) == "table" then db = d; break end
        end
        if not db then return nil end
        local saved, NIL = db.profile, EllesmereUI.SPECOV_NIL
        local mine = {}
        local function Own(t)
            if mine[t] then return t end
            local c = {}
            for k, v in pairs(t) do c[k] = v end
            mine[c] = true
            return c
        end
        local root = Own(saved)
        local prefix = folder .. FS
        for fk, v in pairs(vals) do
            local segs = Segments(fk:sub(#prefix + 1))
            local t, up, upKey = root, nil, nil
            for i = 1, #segs - 1 do
                local k = SegKey(t, segs[i])
                -- a missing table is made, as the core's write does
                if t[k] == nil and v ~= NIL and not tonumber(k) then
                    t[k] = {}
                    mine[t[k]] = true
                end
                if type(t[k]) ~= "table" then t = nil; break end
                t[k] = Own(t[k])
                up, upKey = t, k
                t = t[k]
            end
            if t then
                if v == NIL then v = DefaultAt(folder, segs) end
                t[SegKey(t, segs[#segs])] = v
                if v == nil and up and next(t) == nil and segs[#segs]:find("^[rgba]$") and not tonumber(upKey) then up[upKey] = nil end
            end
        end
        local npSet
        local rebind = EllesmereUI.RunCompareRebinds
        local depth = S.PushBack(function()
            db.profile = saved
            if npSet then pcall(npSet, saved) end
            if rebind then rebind() end
        end)
        db.profile = root
        -- Nameplates' alias and the kept tables follow, as in UnderB
        local mns = folder == "EllesmereUINameplates" and EllesmereUI._ModuleNS
            and EllesmereUI._ModuleNS.EllesmereUINameplates
        local nI = type(mns) == "table" and rawget(mns, "_npInternals")
        npSet = type(nI) == "table" and rawget(nI, "SetProfile") or nil
        if npSet then pcall(npSet, root) end
        local _held = rebind and rebind()   -- none is collected before the way back
        local p = ReadAccessor(acc)
        S.Unwind(depth)
        return p
    end

    -- One accessor's override state in the profile read now: its layer's
    -- values for the keys, the getter's value with them, B's conditional.
    function Ov.Read(acc, folder, keys)
        local function Vals(layer)
            local vals, any, has = {}, false, false
            for _, fk in ipairs(keys.all) do
                if layer[fk] ~= nil then vals[fk], any = layer[fk], true end
            end
            for _, fk in ipairs(keys.col or keys.all) do has = has or layer[fk] ~= nil end
            return vals, any, has
        end
        local vals, any, has = Vals((S.swapped and S.ovB or S.ovA) or {})
        local x = { keys = keys, has = has }
        if any and #keys.cand > 0 then x.p = Through(acc, folder, vals) end
        if S.swapped then
            x.cond = keys.cond
            -- A's override over B's base: what A shows once the base is imported
            if #keys.all > 1 then
                local va, anyA = Vals(S.ovA or {})
                x.q = anyA and Through(acc, folder, va) or nil
            end
        end
        return x
    end

    -- Both profiles show the same with their overrides, now and after an
    -- import of the base value: no line, whatever keys hold it. A row that
    -- also reads another setting (Shift X reads Border Style) has none for
    -- that setting's override; it shows at the setting itself.
    function Ov.Same(acc, xa, xb, pa, pb)
        if #xa.keys.all < 2 then return false end
        local a, b, q = xa.p or pa, xb.p or pb, xb.q or pb
        if not (a and b and q) then return false end
        return not AccDiffers(acc, a, b) and not AccDiffers(acc, q, b)
    end

    -- A key's base value in A (live) or in B's copy.
    local function BaseOf(folder, fk, inB)
        local t
        if inB then
            t = (S.baseCopies or S.copies)[folder]
        else
            for _, d in ipairs(Registry() or {}) do
                if d.folder == folder and type(d.profile) == "table" then t = d.profile; break end
            end
        end
        for _, seg in ipairs(Segments(fk:sub(#folder + #FS + 1))) do
            if type(t) ~= "table" then return nil end
            t = t[SegKey(t, seg)]
        end
        if type(t) == "table" then return nil end
        return t
    end

    -- B's colour is not whole: a channel that neither its override nor its
    -- base holds.
    function Ov.Partial(col)
        for _, fk in ipairs(col) do
            if fk:find(PS .. "[rgb]$") and (S.ovB or {})[fk] == nil and BaseOf(FolderOf(fk), fk, true) == nil then
                return true
            end
        end
        return false
    end

    -- A's current override values of a colour's keys (key -> value).
    function Ov.Now(col)
        local Layer = EllesmereUI.SpecOverrides_OverrideLayer
        local out = {}
        local ok, l = false, nil
        if Layer then ok, l = pcall(Layer, FolderOf(col[1])) end
        if ok and type(l) == "table" then
            for _, fk in ipairs(col) do out[fk] = l[fk] end
        end
        return out
    end

    -- What A's group must hold so that it shows B's colour: B's own value of
    -- a channel; where B holds none, its base value if A's base differs, else
    -- nothing. Empty when B overrides no channel (a removal).
    function Ov.Plan(col)
        local folder, lb, out, any = FolderOf(col[1]), S.ovB or {}, {}, false
        for _, fk in ipairs(col) do any = any or lb[fk] ~= nil end
        if not any then return out end
        for _, fk in ipairs(col) do
            out[fk] = lb[fk]
            if lb[fk] == nil then
                local b = BaseOf(folder, fk, true)
                if b ~= BaseOf(folder, fk) then
                    if b == nil then b = EllesmereUI.SPECOV_NIL end
                    out[fk] = b
                end
            end
        end
        return out
    end

    -- A line's differing keys, with the mark a Party page setting carries once it
    -- is turned on ("<key>Room", PxCo in the core): no getter reads that one.
    function Ov.WithRoom(cand)
        local room = #cand == 1 and cand[1] .. "Room"
        if room and ((S.ovA or {})[room] ~= nil or (S.ovB or {})[room] ~= nil) then return { cand[1], room } end
        return cand
    end

    -- A's override of the colour is the one Ov.Plan asks for. One recorded as a
    -- whole value also holds the channels the plan leaves to the base.
    function Ov.Settled(col)
        local now, plan = Ov.Now(col), Ov.Plan(col)
        for _, fk in ipairs(col) do
            if not SameDeep(now[fk], plan[fk]) then
                local b = BaseOf(FolderOf(fk), fk)
                if b == nil then b = EllesmereUI.SPECOV_NIL end
                if next(plan) == nil or plan[fk] ~= nil or now[fk] ~= b then return false end
            end
        end
        return true
    end

    -- Values first, then the keys that leave: a new entry is made by a value.
    function Ov.Write(col, vals, meta)
        for _, fk in ipairs(col) do
            if vals[fk] ~= nil then EllesmereUI.SpecOverrides_ImportOverride(fk, vals[fk], meta) end
        end
        for _, fk in ipairs(col) do
            if vals[fk] == nil then EllesmereUI.SpecOverrides_ImportOverride(fk, nil, meta) end
        end
    end
end

-- Main-chunk locals the EUI_Profiles_Compare_*.lua files re-import by name.
-- End, Start, StartPeek, StopPeek (the last file) and RequestWalk are called as
-- I.End() by the files before theirs; I.Strip() returns the strip and the
-- preview hint, nil until the first start builds them.
-- broken: true while one of those files loads; a file that fails leaves it
-- set, and the files behind it return at their first lines.
EllesmereUI.NewInternals(ns, "_compareInternals", {
    AccDiffers = AccDiffers, AlignCopy = AlignCopy, ApplyOverrides = ApplyOverrides,
    BuildCopy = BuildCopy, BuildRootCopies = BuildRootCopies, BuildSpellCopy = BuildSpellCopy,
    ChipText = ChipText, CMP_B = CMP_B, CMP_G = CMP_G, CMP_HEX = CMP_HEX, CMP_R = CMP_R,
    RawOf = RawOf, Excluded = Excluded, FS = FS,
    GatedOff = GatedOff, LiveProfileOf = LiveProfileOf, Ov = Ov, Pack = Pack,
    POSITION_KEYS = POSITION_KEYS, ProfilesDB = ProfilesDB, PS = PS,
    ReadAccessor = ReadAccessor, Registry = Registry, ResolveBGid = ResolveBGid,
    ROOT_MODULES = ROOT_MODULES, S = S, Same = Same, SameDeep = SameDeep, SpecKeyB = SpecKeyB,
    SamePacked = SamePacked, SamePixels = SamePixels, SegKey = SegKey, Segments = Segments,
    UnderB = UnderB, UnderBKey = UnderBKey,
})
