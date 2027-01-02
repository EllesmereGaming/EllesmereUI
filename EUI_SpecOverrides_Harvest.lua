if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_SpecOverrides_Harvest.lua
--
--  Harvest and apply (save-on-leave, apply-on-enter) and the unlock layout
--  overrides.
--  Reads the earlier Spec Overrides files through EUI_NS._soInternals.
-------------------------------------------------------------------------------
local _, EUI_NS = ...
EUI_NS = EUI_NS.__euiCoreNS or EUI_NS  -- standalone builds: the core's own table (EllesmereUI.lua)
local I = EUI_NS._soInternals
-- EllesmereUI_SpecOverrides.lua or an earlier Spec Overrides file failed to
-- load.
if not I or I.broken then return end
I.broken = true

local ApplyLive, BlacklistedFKey, ConflictSpec = I.ApplyLive, I.BlacklistedFKey, I.ConflictSpec
local CurrentSpecID, DeepCopy, EntryOwning = I.CurrentSpecID, I.DeepCopy, I.EntryOwning
local FKeyLoaded, FS, GetGroups = I.FKeyLoaded, I.FS, I.GetGroups
local GetProfileRoot, GetStore, GOLD_B = I.GetProfileRoot, I.GetStore, I.GOLD_B
local GOLD_G, GOLD_R, GroupById = I.GOLD_G, I.GOLD_R, I.GroupById
local HasRegisteredDefault, L, MatchOwnedFKey = I.HasRegisteredDefault, I.L, I.MatchOwnedFKey
local NIL_SENT, PS, PxCo, ReadLive = I.NIL_SENT, I.PS, I.PxCo, I.ReadLive
local RebuildFKeyIndex, RunRefreshers = I.RebuildFKeyIndex, I.RunRefreshers
local SnapValue, SpecHolds, SpecInAnyGroup = I.SnapValue, I.SpecHolds, I.SpecInAnyGroup
local SameValue, SplitFKey, TableKey = I.SameValue, I.SplitFKey, I.TableKey
local SetEditGroup, SetDefaultView = I.SetEditGroup, I.SetDefaultView
local SetInTransition, SetActiveSpec = I.SetInTransition, I.SetActiveSpec

-- This file's copies of shared names; Set<Name> keeps every copy current
-- (the lists are built at the end of EllesmereUI_SpecOverrides.lua).
local _editGroup = nil
I.editGroupSetters[#I.editGroupSetters + 1] = function(v) _editGroup = v end
local _defaultView = false   -- panel open in Default Editing Mode: live holds
                             -- the stored DEFAULT values for captured paths
I.defaultViewSetters[#I.defaultViewSetters + 1] = function(v) _defaultView = v end
local _enterSnap = nil       -- profiles snapshot from session start (set by editing-as
                             -- enter flows; baseline for exit-sweep + HarvestGroup revert detection)
I.enterSnapSetters[#I.enterSnapSetters + 1] = function(v) _enterSnap = v end
local RequestGoldWalk
I.goldWalkSetters[#I.goldWalkSetters + 1] = function(v) RequestGoldWalk = v end
local SweepUncaptured
I.sweepSetters[#I.sweepSetters + 1] = function(v) SweepUncaptured = v end
local TeardownEditSession
I.teardownSetters[#I.teardownSetters + 1] = function(v) TeardownEditSession = v end
local PanelShown
I.panelShownSetters[#I.panelShownSetters + 1] = function(v) PanelShown = v end
local EnterDefaultView
I.enterDefaultViewSetters[#I.enterDefaultViewSetters + 1] = function(v) EnterDefaultView = v end
local UpdateIndicator
I.updateIndicatorSetters[#I.updateIndicatorSetters + 1] = function(v) UpdateIndicator = v end
local RefreshCardsPopup
I.refreshCardsSetters[#I.refreshCardsSetters + 1] = function(v) RefreshCardsPopup = v end

-------------------------------------------------------------------------------
--  Harvest / Apply  (save-on-leave, apply-on-enter)
-------------------------------------------------------------------------------
local _inTransition = false   -- suppresses HarvestCurrent between leave & apply
I.inTransitionSetters[#I.inTransitionSetters + 1] = function(v) _inTransition = v end
local _activeSpec = nil       -- spec whose values currently sit in the live db
                              -- (ignoring a temporary Editing-as swap)
I.activeSpecSetters[#I.activeSpecSetters + 1] = function(v) _activeSpec = v end
local _managerPageStale = false   -- a spec transition took a condition's own Buff /
                                  -- Debuff Manager off live; the open page still shows it
-- The store whose live values the login kept (I.loginLive), only when the login's own apply
-- has to wait: for the end of a fight, or for a spec the client reports late.
local _loginStore, loginLive = nil, I.loginLive

-- Reads the live value of every captured path into a map.
local function HarvestMap()
    local store = GetStore()
    if not store or #store == 0 then return nil end
    local maps = {}
    for i, entry in ipairs(store) do
        local m = {}
        for fkey in pairs(entry.values.default) do
            if not FKeyLoaded(fkey) then
                -- Disabled child addon: keep the recorded default so the equality
                -- branch retains each spec's stored value instead of banking NIL_SENT over it.
                m[fkey] = entry.values.default[fkey]
            else
                local v = ReadLive(fkey)
                if v == nil then
                    m[fkey] = NIL_SENT
                elseif type(v) == "table" and not TableKey(entry, fkey) then
                    m[fkey] = entry.values.default[fkey]   -- structure changed; keep default
                else
                    m[fkey] = DeepCopy(v)
                end
            end
        end
        maps[i] = m
    end
    return maps
end

--- The login's PLAYER_ENTERING_WORLD, after the spec handler had its turn.
local function KeepLoginValues()
    local maps = not _activeSpec and HarvestMap()
    if not maps then return end
    _loginStore = GetStore()
    for _, m in ipairs(maps) do
        for fkey, v in pairs(m) do loginLive[fkey] = v end
    end
end

-- Until the session's first apply, live holds what the last session left there, which can
-- be another spec's. True for a value nothing has changed since the login: it is not known
-- to be the current spec's, so no bank may file it. v: the live value, NIL_SENT for none.
local function LeftByLastSession(fkey, v)
    if _activeSpec then return false end
    local was
    if _loginStore == GetStore() then was = loginLive[fkey] end
    return was == nil or SameValue(was, v)
end

-- REVERT SEMANTICS shared by the spec-side banks: a value the USER moved back onto
-- the entry's recorded default is a REVERT ("set back to default = no longer an
-- override") and clears instead of storing. CRITICAL: bare equality is NOT proof of
-- a revert -- the default is movable (Default Editing Mode edits rewrite it), and
-- once edited ONTO a group's value every held override compares equal; clearing on
-- equality alone would dissolve overrides one harvest at a time as the next default
-- edit drags them along. HarvestGroup treats equality as a revert ONLY when the
-- session actually changed the value (live differs from the session-start snapshot);
-- Harvest has no session context and never clears a held key on equality alone.
local function Harvest(specID)
    if not specID then return end
    local store = GetStore()
    local maps = HarvestMap()
    if not maps then return end
    -- Per-spec adoption is for GROUP MEMBERS only: an ungrouped spec's live data
    -- mirrors the shared defaults (panel edits go through the Default view), so any
    -- diff here is a foreign write (unlock layer size stamp, deleted-group leftover,
    -- out-of-panel edit) that would plant a permanent self-renewing phantom override.
    -- Ungrouped specs keep their existing stored maps (legacy pre-group data).
    if not SpecInAnyGroup(specID) then return end
    local C = EllesmereUI._CondOv
    for i, entry in ipairs(store) do
        local m = maps[i]
        local prev = entry.values[specID]
        local has = false
        for fkey, dv in pairs(entry.values.default) do
            if C and C.HoldsLive(fkey) then
                -- The applied conditional's value is live for an fkey this spec
                -- holds none of its own for: never a spec edit.
                if prev then m[fkey] = prev[fkey] else m[fkey] = nil end
            elseif MatchOwnedFKey(fkey) then
                -- Match-owned size keys: live is the match engine's write, never a user
                -- edit; Apply skips them so live permanently diverges from stored.
                -- Banking it would adopt the matched width into every spec map it
                -- touches (store-wide homogenization) -- retain stored verbatim.
                if prev then m[fkey] = prev[fkey] else m[fkey] = nil end
            elseif SameValue(m[fkey], dv) or LeftByLastSession(fkey, m[fkey]) then
                -- Equal to default is never a revert outside a session (the default
                -- may have moved onto the override); retain the stored value. No
                -- and/or chain: a stored boolean false must survive retention.
                if prev then m[fkey] = prev[fkey] else m[fkey] = nil end
            end
            if m[fkey] ~= nil then has = true end
        end
        entry.values[specID] = has and m or nil
    end
end

-- Garbage-collects fkeys no group map holds a value for (their harvests all
-- diff-cleared as reverts), and entries left with no fkeys. NEVER judges by equality
-- against the default: the default is movable (Default view edits rewrite it), and
-- equality-pruning against a moved default deletes intentional overrides.
local function PruneRedundantValues()
    local store = GetStore()
    if not store then return end
    local changed = false
    for i = #store, 1, -1 do
        local e = store[i]
        local def = e.values and e.values.default
        if def then
            for fkey in pairs(def) do
                local held = false
                for k, m in pairs(e.values) do
                    if k ~= "default" and type(m) == "table" and m[fkey] ~= nil then
                        held = true
                        break
                    end
                end
                if not held then
                    -- An exact-size companion stays while its size key does (PxCo).
                    local base = fkey:sub(-2) == "Px" and fkey:sub(1, -3) or nil
                    if base and def[base] ~= nil and PxCo.Partner(base) == fkey then held = true end
                end
                if not held then
                    -- GC only when live actually matches the recorded default: a cleared
                    -- holder whose repaint has not landed (spec-nil login window,
                    -- deferred heal apply) still has the override LIVE, and dropping the
                    -- default would orphan it permanently. Blacklisted paths are never
                    -- applied and GC freely; an unloaded module can't be verified and is kept.
                    local canGC = BlacklistedFKey(fkey)
                    if not canGC and FKeyLoaded(fkey) then
                        local dv = def[fkey]
                        if dv == NIL_SENT then dv = nil end
                        local cur = ReadLive(fkey)
                        if ((type(dv) == "table" or type(cur) == "table") and not TableKey(e, fkey))
                           or SameValue(cur, dv) then
                            canGC = true
                        end
                    end
                    if canGC then
                        EllesmereUI._CondOv.TakeSpecBase(fkey, def[fkey])
                        def[fkey] = nil
                        changed = true
                    end
                end
            end
            if not next(def) then
                table.remove(store, i)
                changed = true
            end
        end
    end
    if changed then
        RebuildFKeyIndex()
        RequestGoldWalk()
    end
end

-- Banks live values into EVERY member spec of a group. Entries owned by a CONFLICTING
-- group (shared specs) are skipped entirely -- those slots are blocked in the UI and
-- the other group's values must survive untouched. Revert detection: a live value
-- equal to the recorded default clears the members' override ONLY when this session
-- moved it there (live differs from the session-start snapshot); merely comparing
-- equal without having moved it retains each member's stored value instead.
local function HarvestGroup(group)
    if not group then return end
    local store = GetStore()
    local maps = HarvestMap()
    if not maps then return end
    for i, entry in ipairs(store) do
        if not ConflictSpec(entry, group) then
            local m = maps[i]
            local preserve
            for fkey, dv in pairs(entry.values.default) do
                if MatchOwnedFKey(fkey) or not FKeyLoaded(fkey) then
                    -- Match-owned size keys never bank FROM live (see Harvest): the
                    -- broadcast below would stamp the match engine's write onto EVERY
                    -- member at once. A disabled module has no live value, and its
                    -- snapshot reads nil, which would pass for a revert. Route both
                    -- through preserve so each member keeps its own value.
                    preserve = preserve or {}
                    preserve[fkey] = true
                    m[fkey] = nil
                elseif SameValue(m[fkey], dv) then
                    local s = _enterSnap and SnapValue(_enterSnap, fkey)
                    if type(s) == "table" and not TableKey(entry, fkey) then s = nil end
                    s = (s == nil) and NIL_SENT or s
                    if not _enterSnap or SameValue(s, m[fkey]) then
                        -- Untouched this session: not a revert. Each member
                        -- keeps its own stored value below.
                        preserve = preserve or {}
                        preserve[fkey] = true
                    end
                    m[fkey] = nil
                end
            end
            for _, specID in ipairs(group.specs or {}) do
                local prev = entry.values[specID]
                local out = next(m) ~= nil and DeepCopy(m) or nil
                if preserve and prev then
                    for fkey in pairs(preserve) do
                        local pv = prev[fkey]
                        if pv ~= nil then
                            out = out or {}
                            out[fkey] = (type(pv) == "table") and DeepCopy(pv) or pv
                        end
                    end
                end
                entry.values[specID] = out
            end
        end
    end
    PruneRedundantValues()
end

-- Pairs every captured size key with its exact-size companion, run before an
-- apply or a default bank walks a store (cond = the conditional store). A size
-- key whose companion no entry records (an entry from before the companion
-- existed) adopts the live baseline exact size into its default map -- a store
-- write only on a profile that has one. Once a default holds a real exact size,
-- every override map holding its own legacy size gets NIL_SENT for the
-- companion, so that spec or condition draws its own size, not the baseline's.
-- Defined here, after the locals it reads.
function PxCo.Pair(store, cond)
    if not store then return end
    local CO = EllesmereUI._CondOv
    local changed = false
    for _, entry in ipairs(store) do
        local def = entry.values and entry.values.default
        if def then
            local adopt
            for fkey in pairs(def) do
                local p = PxCo.Partner(fkey)
                if p and def[p] == nil and FKeyLoaded(p) and not EntryOwning(p)
                   and not (CO and CO.EntryOwning and CO.EntryOwning(p)) then
                    local cur = ReadLive(p)
                    if cur ~= nil and type(cur) ~= "table" then
                        adopt = adopt or {}
                        adopt[p] = cur
                    end
                end
            end
            if adopt then
                for p, v in pairs(adopt) do def[p] = v end
                changed = true
            end
            for fkey in pairs(def) do
                local p = PxCo.Partner(fkey)
                local pv = p and def[p]
                if type(pv) == "string" and pv ~= NIL_SENT then
                    for k, m in pairs(entry.values) do
                        if k ~= "default" and type(m) == "table"
                           and m[fkey] ~= nil and m[p] == nil then
                            m[p] = NIL_SENT
                            changed = true
                        end
                    end
                end
            end
        end
    end
    if changed then
        if cond then CO.RebuildIndex() else RebuildFKeyIndex() end
        RequestGoldWalk()
    end
end

-- Raw writer: puts the given spec's stored values into the live profile
-- tables. Returns the set of folders whose values actually changed, or nil.
local function WriteSpecValues(specID)
    -- No spec to go back to yet: an editing view's values stay live, and nothing in live
    -- tells a later change of the player's from them.
    if not specID then _loginStore = nil end
    local store = GetStore()
    if not store or #store == 0 or not specID then return nil end
    PxCo.Pair(store)
    local touched = nil
    for _, entry in ipairs(store) do
        local m = entry.values[specID] or entry.values.default
        for fkey, def in pairs(entry.values.default) do
            -- Apply-side folder blacklist: legacy entries can carry paths into
            -- hands-off addons (CDM runs its own per-spec system; a stale write
            -- re-injects frozen spell data and its unmapped folder forces a full
            -- RefreshAllAddons mid-play). Match-owned keys: the match engine owns
            -- them while a link exists, so stored is a stale copy.
            if not BlacklistedFKey(fkey) and not MatchOwnedFKey(fkey) then
                local v = m[fkey]
                if v == nil then v = def end
                if v == NIL_SENT then v = nil end
                -- Key-removal markers are honored ONLY for keys with no registered
                -- default: on defaults-backed keys the marker is harvest residue (see
                -- HasRegisteredDefault) and writing nil strips a key consumers read
                -- raw. Skip; live keeps the merged default and the next harvest self-heals.
                local nilPoison = (v == nil) and HasRegisteredDefault(fkey)
                if not nilPoison and ApplyLive(entry, fkey, v) then
                    local folder = SplitFKey(fkey)
                    if folder then
                        touched = touched or {}
                        touched[folder] = true
                    end
                end
            end
        end
    end
    return touched
end

-- Group variant: seeds from the group's first member spec.
local function WriteGroupValues(group)
    local seed = group and group.specs and group.specs[1]
    if not seed then return nil end
    return WriteSpecValues(seed)
end

-- Default variant: writes the stored DEFAULT values (what specs outside any
-- group use). Powers the panel's Default Editing Mode view.
-- exact: the stored defaults were banked from live a moment ago, so a missing key is
-- one live did not hold, a registered default or not.
local function WriteDefaultValues(exact)
    local store = GetStore()
    if not store or #store == 0 then return nil end
    local touched = nil
    for _, entry in ipairs(store) do
        for fkey, def in pairs(entry.values.default) do
            -- Same apply-side blacklist + match-ownership skip as WriteSpecValues.
            if not BlacklistedFKey(fkey) and not MatchOwnedFKey(fkey) then
                local v = def
                if v == NIL_SENT then v = nil end
                -- Same defaults-backed nil-poison skip as WriteSpecValues.
                local nilPoison = not exact and (v == nil) and HasRegisteredDefault(fkey)
                if not nilPoison and ApplyLive(entry, fkey, v) then
                    local folder = SplitFKey(fkey)
                    if folder then
                        touched = touched or {}
                        touched[folder] = true
                    end
                end
            end
        end
    end
    return touched
end

-- Banks live values into the entries' DEFAULT maps (Default Editing Mode
-- edits are edits to the shared baseline).
local function HarvestDefaults()
    local store = GetStore()
    -- A Default view edit to an exact size an entry does not record yet is a
    -- baseline edit: pair it first so it banks.
    PxCo.Pair(store)
    local maps = HarvestMap()
    if not maps then return end
    for i, entry in ipairs(store) do
        -- Match-owned size keys never bank FROM live: live holds whatever the
        -- match engine last wrote (it re-pulls and persists on every target
        -- resize, including the Default view's own value writes), never a user
        -- default edit. Keep the recorded default verbatim.
        local m = maps[i]
        local prev = entry.values.default
        for fkey in pairs(m) do
            if MatchOwnedFKey(fkey) then
                if prev ~= nil then m[fkey] = prev[fkey] else m[fkey] = nil end
            end
        end
        entry.values.default = m
    end
    PruneRedundantValues()
end

-- The applied conditional's values over the spec values just written, merged
-- into touched (canonical live, as Cond.ExitEdit restores it).
local function CondOverlay(touched)
    local C = EllesmereUI._CondOv
    local t2 = C and C.WriteValues(EllesmereUI.Conditions_AppliedGid
        and EllesmereUI.Conditions_AppliedGid() or nil)
    if t2 then
        touched = touched or {}
        for k in pairs(t2) do touched[k] = true end
    end
    return touched
end

local function ApplyValuesFor(specID)
    EllesmereUI.SpecOverrides_RebankNoted()
    SetInTransition(false)
    if specID then SetActiveSpec(specID) end
    -- While Editing-as (or the Default view) holds swapped values live, generic
    -- re-applies (e.g. a fallback RefreshAllAddons) must preserve the swap.
    if _editGroup then
        return WriteGroupValues(_editGroup)
    end
    if EllesmereUI._CondOv and EllesmereUI._CondOv._edit then
        -- Editing-as-conditional view: shared defaults with the session group's
        -- values overlaid (forSession: they show even over spec-owned fkeys).
        -- Falling through to WriteSpecValues repaints spec values into the open
        -- session and the exit bank records them as the conditional's edits.
        local touched = WriteDefaultValues()
        local t2 = EllesmereUI._CondOv.WriteValues(EllesmereUI._CondOv._edit.id, true)
        if t2 then
            touched = touched or {}
            for k in pairs(t2) do touched[k] = true end
        end
        return touched
    end
    if _defaultView then
        return WriteDefaultValues()
    end
    return WriteSpecValues(specID)
end

--- Values-only apply, called at the TOP of EllesmereUI.RefreshAllAddons so
--- every profile swap / import picks the current spec's overrides up through
--- the full refresh that follows. No refresh of its own.
function EllesmereUI.SpecOverrides_ApplyValues(specID)
    -- WoW Forever: re-resolve the spec the class acts as against the groups
    -- of the profile now active (a profile swap or import can move it).
    if EllesmereUI.IS_FOREVER then specID = CurrentSpecID() or specID end
    ApplyValuesFor(specID or _activeSpec or CurrentSpecID())
    -- Unlock layout overrides ride the same hook: stores must hold the current
    -- spec's effective layout before every module refresh that follows. Always
    -- keyed to the REAL spec -- editing-as swaps option values, never layout.
    if EllesmereUI.SpecOverrides_ApplyUnlock then
        EllesmereUI.SpecOverrides_ApplyUnlock(specID or _activeSpec or CurrentSpecID())
    end
    if EllesmereUI.SpecOverrides_ApplyBm then
        EllesmereUI.SpecOverrides_ApplyBm(specID or _activeSpec or CurrentSpecID())
    end
    if EllesmereUI.SpecOverrides_ApplyDm then
        EllesmereUI.SpecOverrides_ApplyDm(specID or _activeSpec or CurrentSpecID())
    end
    -- Conditional value overlay rides last: it skips the spec-tracked fkeys
    -- the spec layer keeps (Cond.SpecWins).
    if EllesmereUI._CondOv then EllesmereUI._CondOv.ApplyValues() end
    -- Close the import window (see ImportProfile): this is the first apply on a
    -- session OTHER than the importing one (its runtime flag died at the ReloadUI).
    -- Converge live to the imported store's layer truth exactly once: the exported
    -- blob carries whatever layer was LIVE on the exporter at export time
    -- (SnapshotAllAddons copies stores verbatim), and nothing on the normal login
    -- path re-applies the recipient spec's layer over it (import-tail ApplyLayer's
    -- flush died at the ReloadUI; the plain login apply early-outs on
    -- want == s.active). Forced apply resolves the spec's fork, else the exporter's
    -- true baselineLayout; FlushUnlock's equality guards no-op once blob and bucket
    -- agree, and its pend overlay keeps post-clear boundary banks intent-true until
    -- the flush lands. Clear-first so an apply error can never wedge the window shut.
    if not EllesmereUI._importGuardArmedNow then
        local prof = GetProfileRoot()
        if prof and prof._importEstablishPending then
            -- Resolve the spec BEFORE closing the window: a spec-less apply must leave
            -- the flag set (bounded stuck-window, next apply retries) rather than burn
            -- the one-shot converge with nothing to converge to. pcall so a converge
            -- error can't abort the caller's module fan-out (RefreshAllAddons runs
            -- ApplyValues as its first statement).
            local sid = specID or _activeSpec or CurrentSpecID()
            if sid then
                prof._importEstablishPending = nil
                -- One converge serves both windows: the forced apply below
                -- also satisfies a pending reset-pointer converge.
                EllesmereUI._unlockResetConvergePending = nil
                if EllesmereUI.SpecOverrides_ApplyUnlock then
                    pcall(EllesmereUI.SpecOverrides_ApplyUnlock, sid, true)
                end
                if EllesmereUI.SpecOverrides_ApplyBm then
                    pcall(EllesmereUI.SpecOverrides_ApplyBm, sid, true)
                end
                if EllesmereUI.SpecOverrides_ApplyDm then
                    pcall(EllesmereUI.SpecOverrides_ApplyDm, sid, true)
                end
            end
        end
    end
    -- Reset-pointer converge (see SpecOverrides_UnlockResetActive): a profile
    -- activation restored baseline links and cleared a live layer pointer, but
    -- module elem positions still hold that layer's geometry. A baseline-spec
    -- login early-outs on want == active == nil, leaving the desync for the next
    -- harvest to bank into baselineLayout; one forced apply paints the pointer's
    -- truth instead. Same contract as the import converge (spec resolved before
    -- clearing, clear-first, pcall'd). No ApplyBm -- the BM pointer is never
    -- reset, so it is never lied about.
    if EllesmereUI._unlockResetConvergePending then
        local sid = specID or _activeSpec or CurrentSpecID()
        if sid then
            EllesmereUI._unlockResetConvergePending = nil
            if EllesmereUI.SpecOverrides_ApplyUnlock then
                pcall(EllesmereUI.SpecOverrides_ApplyUnlock, sid, true)
            end
        end
    end
end

--- Full account import, once the live profile is the imported one and before
--- the reload's logout bank. The import's live values are those of the spec it
--- was made on: this writes the current spec's stored values over them, else the
--- logout would file them as this spec's. The applied conditional becomes the
--- import's own pointer, which names the group whose values its live data holds;
--- the first login afterwards takes the change to the condition met then. Values
--- only: no module refresh (the tables carry no defaults until the reload).
--- Where the import's live layout is another spec's, the import window stays open:
--- no layout is banked before the first apply of the next session puts this spec's
--- own in place. Its own needs no window, which would paint the stored layout over
--- newer live sizes.
function EllesmereUI.SpecOverrides_ApplyImported()
    local spec = EllesmereUI.IS_FOREVER and CurrentSpecID() or _activeSpec or CurrentSpecID()
    local root = GetProfileRoot()
    local s = root.specUnlockOverrides
    local live = s and type(s.active) == "number" and s.active or nil
    if I.OwnerGid(spec) ~= live then root._importEstablishPending = true end
    EllesmereUI.Conditions_MarkStale()
    ApplyValuesFor(spec)
    EllesmereUI._CondOv.ApplyValues()
end

--- Full apply: values + targeted refresh of the touched addons.
--- deferLogin: first-login call -- waits two frames so child addon OnEnable and
--- deferred registrations complete first (mirrors the profile switcher).
function EllesmereUI.SpecOverrides_Apply(specID, deferLogin)
    if deferLogin then
        C_Timer.After(0, function()
            C_Timer.After(0, function() EllesmereUI.SpecOverrides_Apply(specID) end)
        end)
        return
    end
    -- WoW Forever: every caller means "the current spec"; the client's own
    -- spec ID never keys a group, so resolve the spec the class acts as.
    if specID and EllesmereUI.IS_FOREVER then specID = CurrentSpecID() or specID end
    local touched = ApplyValuesFor(specID)
    -- The applied conditional over the new spec's values (it wins the fkeys the
    -- new spec holds none of its own for); a session's or the Default view's
    -- view keeps every spec-tracked fkey (Cond.SpecWins).
    if EllesmereUI._CondOv then
        local t2 = EllesmereUI._CondOv.ApplyValues()
        if t2 then
            touched = touched or {}
            for k in pairs(t2) do touched[k] = true end
        end
    end
    if touched then RunRefreshers(touched) end
    -- Unlock layout overrides: a same-profile spec change never runs RefreshAllAddons,
    -- so this is its only unlock apply; on the profile-switch path ApplyValues already
    -- ran it and this repeat is a value-equal no-op.
    if EllesmereUI.SpecOverrides_ApplyUnlock then
        EllesmereUI.SpecOverrides_ApplyUnlock(specID)
    end
    if EllesmereUI.SpecOverrides_ApplyBm then
        EllesmereUI.SpecOverrides_ApplyBm(specID)
    end
    if EllesmereUI.SpecOverrides_ApplyDm then
        EllesmereUI.SpecOverrides_ApplyDm(specID)
    end
    if UpdateIndicator then UpdateIndicator() end   -- passive owner may change
    -- Spec changed with the cards popup open: rebuild so each group's unlock
    -- icon reflects the new spec's membership (the click handler re-checks
    -- membership regardless).
    if RefreshCardsPopup then RefreshCardsPopup() end
    -- Spec changed with the panel open: return it to the Default view.
    if PanelShown and PanelShown() and not _editGroup and not _defaultView
       and EnterDefaultView then
        EnterDefaultView()
    end
    if _managerPageStale then
        _managerPageStale = false
        -- The Default view already rebuilt the page when it was entered.
        if not _defaultView then EllesmereUI:RefreshPage(true) end
    end
    -- Conditional overrides re-arm after every spec transition: the engine
    -- bails while the value system is mid-swap; this is its retry point.
    if EllesmereUI.Conditions_Recheck then EllesmereUI.Conditions_Recheck() end
    -- Import-window close + one-shot layer converge; contract identical to the
    -- copy in SpecOverrides_ApplyValues above.
    if not EllesmereUI._importGuardArmedNow then
        local prof = GetProfileRoot()
        if prof and prof._importEstablishPending then
            local sid = specID or _activeSpec or CurrentSpecID()
            if sid then
                prof._importEstablishPending = nil
                -- One converge serves both windows: the forced apply below
                -- also satisfies a pending reset-pointer converge.
                EllesmereUI._unlockResetConvergePending = nil
                if EllesmereUI.SpecOverrides_ApplyUnlock then
                    pcall(EllesmereUI.SpecOverrides_ApplyUnlock, sid, true)
                end
                if EllesmereUI.SpecOverrides_ApplyBm then
                    pcall(EllesmereUI.SpecOverrides_ApplyBm, sid, true)
                end
                if EllesmereUI.SpecOverrides_ApplyDm then
                    pcall(EllesmereUI.SpecOverrides_ApplyDm, sid, true)
                end
            end
        end
    end
    -- Reset-pointer converge; same contract as the copy above.
    if EllesmereUI._unlockResetConvergePending then
        local sid = specID or _activeSpec or CurrentSpecID()
        if sid then
            EllesmereUI._unlockResetConvergePending = nil
            if EllesmereUI.SpecOverrides_ApplyUnlock then
                pcall(EllesmereUI.SpecOverrides_ApplyUnlock, sid, true)
            end
        end
    end
end

--- Spec transition entry point, called by the profile system's spec handler
--- BEFORE any spec-profile switch.
function EllesmereUI.SpecOverrides_OnSpecChanged(oldSpecID, newSpecID)
    EllesmereUI._EndColorPicker()
    -- WoW Forever: the outgoing spec is the one whose values are live, the
    -- incoming one the spec the class acts as.
    if EllesmereUI.IS_FOREVER then
        if oldSpecID then oldSpecID = _activeSpec end
        if newSpecID then newSpecID = CurrentSpecID() or newSpecID end
    end
    -- Unlock layout: bank live into the outgoing layer FIRST, while live still
    -- belongs to the old state (the new spec's values/refreshers have not run
    -- yet). The per-spec layer apply rides ApplyUnlock later.
    if EllesmereUI.SpecOverrides_HarvestUnlockLayout then
        EllesmereUI.SpecOverrides_HarvestUnlockLayout()
    end
    if EllesmereUI.SpecOverrides_HarvestBmLayout then
        EllesmereUI.SpecOverrides_HarvestBmLayout()
    end
    if EllesmereUI.SpecOverrides_HarvestDmLayout then
        EllesmereUI.SpecOverrides_HarvestDmLayout()
    end
    -- An editing-as-conditional session banks and ends here; the transition
    -- re-establishes canonical live itself (noRestore).
    if EllesmereUI._CondOv and EllesmereUI._CondOv.ExitEdit then
        if EllesmereUI._bmSessionGid or EllesmereUI._dmSessionGid then
            _managerPageStale = true
        end
        EllesmereUI._CondOv.ExitEdit(true)
    end
    if EllesmereUI._CondOv and EllesmereUI._CondOv._panelEdits then
        EllesmereUI._CondOv.BankPanelEdits()
    end
    if _editGroup then
        -- Bank unsaved Editing-as changes (plus a sweep of uncaptured writes)
        -- to the group's members. Live holds group values, so the outgoing
        -- spec must NOT be harvested from it.
        local g = _editGroup
        SetEditGroup(nil)
        if SweepUncaptured then SweepUncaptured(g) end
        HarvestGroup(g)
        if TeardownEditSession then TeardownEditSession() end
    elseif _defaultView then
        -- Live holds the DEFAULT values; bank them there. The outgoing spec's
        -- own values were banked when the view was entered.
        SetDefaultView(false)
        HarvestDefaults()
        -- Conditional-only edits are shared-default edits (Cond.Harvest baseline).
        if EllesmereUI._CondOv then
            EllesmereUI._CondOv.Harvest(EllesmereUI.Conditions_AppliedGid
                and EllesmereUI.Conditions_AppliedGid() or nil, true)
        end
        if UpdateIndicator then UpdateIndicator() end
    elseif oldSpecID and oldSpecID ~= newSpecID then
        Harvest(oldSpecID)
    elseif _loginStore and not _activeSpec then
        -- The login's apply had to wait: what changed meanwhile banks, as HarvestCurrent
        -- does it, before the stored values are written over it.
        EllesmereUI._CondOv.Harvest(EllesmereUI.Conditions_AppliedGid())
        Harvest(newSpecID)
    end
    SetActiveSpec(newSpecID)
    SetInTransition(true)
end

-- WoW Forever: creating or deleting a group can move the spec the class acts
-- as (CurrentSpecID) while _activeSpec still names the spec whose values are
-- live. Runs the transition a spec change runs, once: OnSpecChanged banks
-- what is live (the unlock, Buff Manager and Debuff Manager layers, then the
-- Default view or the outgoing spec), then the new spec applies. Stands down
-- while an editing session holds its own values live (its exit converges)
-- and while a spec transition is mid-flight (its apply resolves the new
-- spec). Retail never calls this.
function EllesmereUI._SO_ForeverConverge()
    local r = CurrentSpecID()
    if not r or r == _activeSpec or _inTransition then return end
    if _editGroup or (EllesmereUI._CondOv and EllesmereUI._CondOv._edit) then return end
    EllesmereUI.SpecOverrides_OnSpecChanged(_activeSpec, r)
    EllesmereUI.SpecOverrides_Apply(r)
end

--- Harvest the live values of the spec currently in the live db. Called on
--- logout and before manual profile switches/imports/exports so normal
--- options-page edits are never lost. An active Editing-as session is banked
--- to its group and ended, and canonical live data restored (the caller is
--- about to snapshot or switch).
function EllesmereUI.SpecOverrides_HarvestCurrent()
    if _inTransition then return end
    -- Unlock layout: bank live into its current layer (callers are about to
    -- snapshot or swap stores).
    if EllesmereUI.SpecOverrides_HarvestUnlockLayout then
        EllesmereUI.SpecOverrides_HarvestUnlockLayout()
    end
    if EllesmereUI.SpecOverrides_HarvestBmLayout then
        EllesmereUI.SpecOverrides_HarvestBmLayout()
    end
    if EllesmereUI.SpecOverrides_HarvestDmLayout then
        EllesmereUI.SpecOverrides_HarvestDmLayout()
    end
    -- An editing-as-conditional session: bank it and end it. ExitEdit restores
    -- canonical live, but with the panel shown its tail re-enters the Default view,
    -- which banks the real spec's values and swaps the DEFAULTS live -- harvesting the
    -- spec from that state diff-clears its entire map (every value equals its default).
    -- Fall through to the _defaultView branch below. noRecheck: shared banking plumbing
    -- (logout, export, profile switch), never "the user finished editing". A
    -- conditional transition resolved here would run ApplyUnlock, whose flush is two
    -- frames out -- at LOGOUT it never lands, leaving the advanced active pointer to
    -- early-out the next login's apply with module position stores still on the OLD
    -- layer. Values still bank (Cond.HarvestEdit inside); only the flip waits.
    if EllesmereUI._CondOv and EllesmereUI._CondOv._edit then
        EllesmereUI._CondOv.ExitEdit(nil, true)
        if not _defaultView then
            Harvest(_activeSpec or CurrentSpecID())
            return
        end
    end
    -- Conditional values bank only over settings that are canonical live: after
    -- an Editing-as session this runs AFTER WriteSpecValues restores the real
    -- values. The Default view swaps only spec-tracked settings, so its
    -- conditional-only ones are canonical and bank as shared defaults
    -- (baseline) BEFORE the overlay writes the recorded values back.
    local function BankCond(baseline)
        if EllesmereUI._CondOv then
            EllesmereUI._CondOv.Harvest(EllesmereUI.Conditions_AppliedGid
                and EllesmereUI.Conditions_AppliedGid() or nil, baseline)
        end
    end
    if _editGroup then
        local g = _editGroup
        SetEditGroup(nil)
        if SweepUncaptured then SweepUncaptured(g) end
        HarvestGroup(g)
        if TeardownEditSession then TeardownEditSession() end
        local touched = CondOverlay(WriteSpecValues(_activeSpec or CurrentSpecID()))
        if touched then RunRefreshers(touched) end
        BankCond()
        return
    end
    if _defaultView then
        -- Bank default-view edits, then restore the real spec's values so the
        -- caller (export/switch/logout) sees canonical live data.
        SetDefaultView(false)
        HarvestDefaults()
        BankCond(true)
        if UpdateIndicator then UpdateIndicator() end
        local touched = CondOverlay(WriteSpecValues(_activeSpec or CurrentSpecID()))
        if touched then RunRefreshers(touched) end
        return
    end
    if EllesmereUI._CondOv and EllesmereUI._CondOv._panelEdits then
        EllesmereUI._CondOv.BankPanelEdits()
    end
    BankCond()
    Harvest(_activeSpec or CurrentSpecID())
end

--- Banks the open panel's edits as HarvestCurrent does, but leaves its Default
--- view up: live data, the page and the view stay as they are. For a copy of the
--- profile taken while the player goes on editing (ExportProfile). Nothing to
--- bank while the panel is closed; an Editing-as session banks as it ends.
function EllesmereUI.SpecOverrides_HarvestOpenPanel()
    local C = EllesmereUI._CondOv
    if _inTransition or _editGroup or C._edit then return end
    if not (_defaultView or C._panelEdits) then return end
    EllesmereUI.SpecOverrides_HarvestUnlockLayout()
    EllesmereUI.SpecOverrides_HarvestBmLayout()
    EllesmereUI.SpecOverrides_HarvestDmLayout()
    if not _defaultView then
        C.BankPanelEdits()
        return
    end
    -- Cond.Harvest banks no shared default while the view is up. While an
    -- establish is pending, live may hold values of a group the applied
    -- pointer does not name (Cond.BankPanelEdits).
    SetDefaultView(false)
    HarvestDefaults()
    if not EllesmereUI.Conditions_EstablishPending() then
        C.Harvest(EllesmereUI.Conditions_AppliedGid(), true)
    end
    SetDefaultView(true)
end

-------------------------------------------------------------------------------
--  Unlock Layout Overrides
--  Per-GROUP overrides for unlock-mode layout aspects: element position (pos),
--  anchor link (anchor), grow direction (grow), width match (wm), height match (hm).
--  Stored OUTSIDE the fkey entries system: anchors and matches live in GLOBAL
--  EllesmereUIDB tables the Lite registry can't address, and unlock values bank
--  one-per-group, not one-per-spec.
--
--  Legacy per-aspect shape (still reachable from old import strings):
--    profile.specUnlockOverrides = {
--        groups   = { [groupId] = { [elementKey] = {
--                        pos    = saved-position entry (incl. tgt* follow
--                                 baselines for CDM/AB grow bars) | NIL_SENT,
--                        anchor = { target, side, offsetX, offsetY } | NIL_SENT,
--                        grow   = direction string | NIL_SENT,
--                        wm     = targetKey | NIL_SENT,
--                        hm     = targetKey | NIL_SENT } } },
--        baseline = { [elementKey] = same aspect shapes },
--        applied  = { [elementKey] = groupId },
--    }
--  baseline shadows the SHARED value of every overridden aspect and is the restore
--  source for a non-member spec / a removed override. applied is PERSISTED: after a
--  /reload the live globals still hold the previous spec's override values, so the
--  map lets the next apply restore exactly the overlaid elements -- never the whole
--  baseline bucket, which would clobber live drift (anchor-offset upkeep) on every
--  RefreshAllAddons. The CURRENT shape is the layer model: see GetUnlockStore.
-------------------------------------------------------------------------------

EllesmereUI.SPECOV_NIL = NIL_SENT
EllesmereUI._SPECOV_GOLD = { GOLD_R, GOLD_G, GOLD_B }

local function GetUnlockStore(create)
    local prof = GetProfileRoot()
    if not prof then return nil end
    local s = prof.specUnlockOverrides
    if not s then
        if not create then return nil end
        s = {}
        prof.specUnlockOverrides = s
    end
    -- Layer model: layouts[gid] = a COMPLETE unlock-layout fork for that group;
    -- baselineLayout = the shared layout, stored whenever a group layer is
    -- live; active = which layer the LIVE stores currently hold (nil =
    -- baseline).
    s.layouts = s.layouts or {}
    return s
end

--- True when any override entry -- spec or conditional -- holds this setting
--- (a module folder plus its path segments from the module's profile root),
--- or a table above it. A caller that writes settings outside a tracked
--- widget (the Style page's per-style slots and first-visit defaults) leaves
--- such a setting alone, so the override keeps winning (an applied
--- conditional's value would otherwise be banked over at logout). Read-only.
function EllesmereUI.SpecOverrides_IsCaptured(folder, ...)
    local fkey = folder .. FS .. table.concat({ ... }, PS)
    local C = EllesmereUI._CondOv
    for pass = 1, 2 do
        local store
        if pass == 1 then store = GetStore()
        elseif C and C.GetStore then store = C.GetStore() end
        if store then
            for _, e in ipairs(store) do
                local vals = e.values
                if type(vals) == "table" then
                    for _, map in pairs(vals) do
                        if type(map) == "table" then
                            for k in pairs(map) do
                                if k == fkey or (#k < #fkey and fkey:sub(1, #k + 1) == k .. PS) then return true end
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end

--- Which overrides hold any of these settings: keys are top-level keys of
--- the module's profile root (no table sits above one, so IsCaptured's match
--- is the key itself). An array of { kind = "spec", id = specID } and
--- { kind = "cond", id = condition group id }, each once; empty when none
--- does. One pass over both stores. Read-only, for options pages that tell
--- apart where an override applies.
function EllesmereUI.SpecOverrides_CapturedBy(folder, keys)
    local want = {}
    for i = 1, #keys do want[folder .. FS .. keys[i]] = true end
    local C = EllesmereUI._CondOv
    local out, seen = {}, { spec = {}, cond = {} }
    for pass = 1, 2 do
        local store, kind
        if pass == 1 then store, kind = GetStore(), "spec"
        elseif C and C.GetStore then store, kind = C.GetStore(), "cond" end
        if store then
            local seenKind = seen[kind]
            for _, e in ipairs(store) do
                local vals = e.values
                if type(vals) == "table" then
                    for id, map in pairs(vals) do
                        if type(id) == "number" and type(map) == "table" and not seenKind[id] then
                            for k in pairs(map) do
                                if want[k] then
                                    seenKind[id] = true
                                    out[#out + 1] = { kind = kind, id = id }
                                    break
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return out
end

function EllesmereUI.SpecOverrides_GroupById(gid)
    return GroupById(gid)
end

--- READ-ONLY view-state probe: true ONLY while the panel's Default Editing
--- Mode swap is live. Editing-as sessions (spec group or conditional)
--- deliberately preview their OWN swapped values, so the RF effective overlay
--- must stay OFF there ("click an override" keeps previewing that override).
--- Only the Default view needs panel-closed effective resolution.
--- (_CondOv, not the Cond local: Cond is declared in EUI_SpecOverrides_Conditional.lua.)
function EllesmereUI.SpecOverrides_ViewActive()
    if _editGroup then return false end
    local C = EllesmereUI._CondOv
    if C and C._edit then return false end
    return _defaultView and true or false
end

--- READ-ONLY: the CUSTOM unlock-layer fork of the override session being edited
--- (editing-as group or conditional); nil when no session is open or the
--- session's group has no custom unlock mode. Second return is the shared
--- baselineLayout for per-element fallback. Lets the RF real preview mirror the
--- session's unlock positions (recorded layer elems; anchored containers use
--- their recorded bookkeeping coordinates).
function EllesmereUI.SpecOverrides_EditSessionUnlockLayer()
    local s = GetUnlockStore()
    if _editGroup then
        local layer = s and s.layouts and s.layouts[_editGroup.id]
        if layer then return layer, s.baselineLayout end
        return nil
    end
    local C = EllesmereUI._CondOv
    local e = C and C._edit
    if e and e.id then
        local cs = C.GetUnlockStore and C.GetUnlockStore()
        local layer = cs and cs.layouts and cs.layouts[e.id]
        if layer then return layer, s and s.baselineLayout or nil end
    end
    return nil
end

--- READ-ONLY: display name of the override session being edited (editing-as
--- group or conditional), nil when none. Drives the preview chrome while a
--- session's own values are on screen.
function EllesmereUI.SpecOverrides_EditSessionName()
    if _editGroup then return _editGroup.name or _editGroup.label end
    local C = EllesmereUI._CondOv
    local e = C and C._edit
    if e and e.id and EllesmereUI.Conditions_GroupById then
        local cg = EllesmereUI.Conditions_GroupById(e.id)
        return cg and (cg.name or cg.label)
    end
    return nil
end

--- READ-ONLY: the override session being edited as kind ("spec" | "cond")
--- plus its group id, nil when none (EditSessionName's source).
function EllesmereUI.SpecOverrides_EditSessionInfo()
    if _editGroup then return "spec", _editGroup.id end
    local C = EllesmereUI._CondOv
    local e = C and C._edit
    if e and e.id then return "cond", e.id end
    return nil
end

--- READ-ONLY: true while the session being edited has another value of fkey live than
--- the current real spec's own, v (SpecOverrides_PeekEffectiveValues). False for what
--- the session edits for that spec or for the applied conditional, and for a removal
--- WriteSpecValues skips.
function EllesmereUI.SpecOverrides_SessionCovers(fkey, v)
    if v == NIL_SENT and HasRegisteredDefault(fkey) then return false end
    local specID = CurrentSpecID()
    if _editGroup then
        local e = EntryOwning(fkey)
        if not e or ConflictSpec(e, _editGroup) then return true end
        for _, sid in ipairs(_editGroup.specs or {}) do
            if sid == specID then return false end
        end
        return true
    end
    local C = EllesmereUI._CondOv
    local g = C and C._edit
    if not g then return false end
    return g.id ~= EllesmereUI.Conditions_AppliedGid() or SpecHolds(fkey, specID)
end

--- READ-ONLY owning group for a spec's VALUES: first group in creation order
--- containing the spec. Unlock-layout ownership (OwnerGid) is a different,
--- layout-carrying rule -- never use it for values.
function EllesmereUI.SpecOverrides_OwningGroupFor(specID)
    if not specID then return nil end
    for _, g in ipairs(GetGroups() or {}) do
        for _, sid in ipairs(g.specs or {}) do
            if sid == specID then return g end
        end
    end
    return nil
end

--- READ-ONLY effective-value resolver for ONE folder: what the value system
--- WOULD hold live for the current REAL spec with the panel closed. Mirrors
--- WriteSpecValues' ladder (values[spec] or default per fkey, blacklist/
--- match-owned skipped, only recorded tables resolved) with Cond.WriteValues'
--- RUNTIME overlay on top (the applied conditional's values for fkeys the spec
--- store does not track, and for a tracked one its group's own value where the
--- current spec holds none: Cond.SpecWins). NIL_SENT stays ENCODED in the
--- returned map (decode against EllesmereUI.SPECOV_NIL); like the writers it is
--- decoded conceptually BEFORE the table-type skip, so sentinel deletions
--- always resolve. Returns (flatMap fkey->value or nil, specSrc, condSrc).
--- ZERO writes, no store creation, safe from any module at any time.
--- root (optional): another profile's root table (Compare Profiles): its own
--- spec and conditional stores are read instead of the active profile's, gid
--- names its applied conditional group (nil = none), and no source names are
--- returned. defaultView (with root): what Default Editing Mode shows instead
--- (WriteDefaultValues): every spec entry's default, the conditional only on
--- fkeys the spec store does not track. Without root the result is unchanged.
function EllesmereUI.SpecOverrides_PeekEffectiveValues(folder, root, gid, defaultView)
    if not folder then return nil end
    local specID = root and I.RootSpecID(root) or CurrentSpecID()
    local out, specSrc, condSrc
    local store, owning, holds = GetStore(), EntryOwning, SpecHolds
    if root then
        store = root.specOverrides
        local idx = {}
        for _, entry in ipairs(store or {}) do
            for fkey in pairs(entry.values and entry.values.default or {}) do
                idx[fkey] = entry
            end
        end
        owning = function(fkey) return idx[fkey] end
        holds = function(fkey, sid)
            local e = sid and idx[fkey]
            local m = e and e.values[sid]
            return m ~= nil and m[fkey] ~= nil
        end
    end
    local dv = root and defaultView
    -- Its shared values are still to be recorded (SpecOverrides_RebankNoted): its
    -- module data holds them, not the stored defaults, which are left out then.
    local noted = root and root._ovRebank and root._ovRebank[folder]
    if store and (specID or dv) then
        for _, entry in ipairs(store) do
            local m = (not dv and entry.values[specID]) or entry.values.default
            for fkey, def in pairs(entry.values.default) do
                if not BlacklistedFKey(fkey) and not MatchOwnedFKey(fkey)
                   and SplitFKey(fkey) == folder then
                    local v = m[fkey]
                    if v == nil then v = def end
                    local skip = noted and (m == entry.values.default or m[fkey] == nil)
                    if not skip and (type(v) ~= "table" or TableKey(entry, fkey)) then
                        out = out or {}
                        out[fkey] = v
                        if not root and not specSrc and m ~= entry.values.default
                           and m[fkey] ~= nil then
                            local g = EllesmereUI.SpecOverrides_OwningGroupFor(specID)
                            specSrc = (g and (g.name or g.label))
                                or EllesmereUI.IS_FOREVER and EllesmereUI.L("Class Override") or L("Spec Override")
                        end
                    end
                end
            end
        end
    end
    local C = EllesmereUI._CondOv
    if C and C.GetStore then
        local cstore
        if root then cstore = root.condOverrides else cstore = C.GetStore() end
        if cstore and #cstore > 0 then
            if not root then
                gid = EllesmereUI.Conditions_AppliedGid
                    and EllesmereUI.Conditions_AppliedGid() or nil
            end
            for _, entry in ipairs(cstore) do
                local map = gid and entry.values[gid] or nil
                for fkey, def in pairs(entry.values.default) do
                    -- A spec-tracked fkey takes only the group's own value, and
                    -- only where the real spec holds none of its own (the rule
                    -- with the panel closed: Cond.SpecWins also answers for the
                    -- view open now, which this resolver ignores).
                    local tracked = owning(fkey)
                    if not BlacklistedFKey(fkey) and not MatchOwnedFKey(fkey)
                       and SplitFKey(fkey) == folder
                       and (not tracked or (not dv and map and map[fkey] ~= nil
                           and not holds(fkey, specID))) then
                        local v = def
                        local fromCond = false
                        if map and map[fkey] ~= nil then
                            v = map[fkey]
                            fromCond = true
                        end
                        if (fromCond or not noted) and (type(v) ~= "table" or TableKey(entry, fkey)) then
                            out = out or {}
                            out[fkey] = v
                            if fromCond and not root and not condSrc then
                                local cg = EllesmereUI.Conditions_GroupById
                                    and EllesmereUI.Conditions_GroupById(gid)
                                condSrc = cg and (cg.name or cg.label)
                            end
                        end
                    end
                end
            end
        end
    end
    return out, specSrc, condSrc
end

-------------------------------------------------------------------------------
--  Compare Profiles: the current spec's override layer of a profile, and one
--  value imported into the active profile's layer.
-------------------------------------------------------------------------------
do
    local function InGroups(sid, groups)
        for _, g in ipairs(groups or {}) do
            for _, s in ipairs(g.specs or {}) do
                if s == sid then return g end
            end
        end
        return nil
    end

    -- The current spec as another profile's own groups resolve it (WoW
    -- Forever: the spec the class acts as there); every root read uses it.
    function I.RootSpecID(root)
        local sid = CurrentSpecID()
        if sid and EllesmereUI.IS_FOREVER and EllesmereUI.SpecFor then
            sid = EllesmereUI.SpecFor(EllesmereUI._specID, InGroups, root.specOverrideGroups or {}) or sid
        end
        return sid
    end

    -- A color recorded as one value (TableKey) is read and written here by its
    -- channels, as one recorded part by part. WholeColor: the color fkey is a
    -- channel of, and the entry of the active profile recording it whole, or nil.
    local CHANNELS = { "r", "g", "b", "a" }
    local function WholeColor(fkey)
        local color, channel = (fkey or ""):match("^(.*)" .. PS .. "([rgba])$")
        if not color then return nil end
        local C = EllesmereUI._CondOv
        local e, ce = EntryOwning(color), C and C.EntryOwning and C.EntryOwning(color)
        if e and not TableKey(e, color) then e = nil end
        if not e and not (ce and TableKey(ce, color)) then return nil end
        return color, channel, e, ce
    end
    -- The channel's stored form; an opacity only where the shared color has one.
    local function Channel(v, def, c)
        local x
        if type(v) == "table" then x = v[c] end
        if x == nil and (c ~= "a" or (type(def) == "table" and def.a ~= nil)) then x = NIL_SENT end
        return x
    end

    --- READ-ONLY: one profile's spec override layer for the current spec.
    --- folder nil = all. root nil = the active profile and its applied
    --- conditional, else another profile's root and gid its conditional
    --- (nil = none); dv: read as Default Editing Mode shows it. Returns spec
    --- (fkey -> the spec's own value, NIL_SENT encoded, no tables: a color
    --- recorded as one value comes as its channels), the name
    --- of the group holding the spec, cond (fkey -> name of the conditional
    --- giving the shown value), specID. A spec's map counts only when the
    --- spec is in one of the groups or the entry has none (Overrides list).
    function EllesmereUI.SpecOverrides_OverrideLayer(folder, root, gid, dv)
        local groups, store, cstore, cname, sid
        if root then
            groups, store, cstore = root.specOverrideGroups or {}, root.specOverrides, root.condOverrides
            sid = I.RootSpecID(root)
            cname = function(id)
                for _, cg in ipairs(root.condOverrideGroups or {}) do
                    if cg.id == id then return cg.name or cg.label end
                end
            end
        else
            local C = EllesmereUI._CondOv
            groups, store = GetGroups() or {}, GetStore()
            cstore = C and C.GetStore and C.GetStore()
            sid = _activeSpec or CurrentSpecID()
            gid = EllesmereUI.Conditions_AppliedGid and EllesmereUI.Conditions_AppliedGid() or nil
            cname = function(id)
                local cg = EllesmereUI.Conditions_GroupById and EllesmereUI.Conditions_GroupById(id)
                return cg and (cg.name or cg.label)
            end
        end
        local g = sid and InGroups(sid, groups)
        local spec, tracked, cond = {}, {}, {}
        local function Mine(fkey)
            if BlacklistedFKey(fkey) or MatchOwnedFKey(fkey) then return false end
            return folder == nil or SplitFKey(fkey) == folder
        end
        for _, e in ipairs(store or {}) do
            local vals = e.values
            local m = sid and vals and (g or e.group == nil) and vals[sid]
            for fkey in pairs(vals and vals.default or {}) do
                tracked[fkey] = true
                local v
                if type(m) == "table" then v = m[fkey] end
                if v ~= nil and TableKey(e, fkey) then
                    for _, c in ipairs(Mine(fkey) and CHANNELS or {}) do
                        local k = fkey .. PS .. c
                        spec[k], tracked[k] = Channel(v, vals.default[fkey], c), true
                    end
                elseif v ~= nil and type(v) ~= "table" and Mine(fkey) then
                    spec[fkey] = v
                end
            end
        end
        for _, e in ipairs(cstore or {}) do
            local map = gid and e.values and e.values[gid]
            if type(map) == "table" then
                for fkey in pairs(map) do
                    if Mine(fkey) and (not tracked[fkey] or (not dv and spec[fkey] == nil)) then
                        cond[fkey] = cname(gid) or "?"
                    end
                end
            end
        end
        return spec, g and (g.name or g.label) or nil, cond, sid
    end

    --- Why a value cannot go into the current spec's override group of the
    --- active profile, or nil: a code ("nospec", "nogroup", "blocked",
    --- "conflict", "cond") and, where it has one, the reason text. section:
    --- the setting's section name (excluded contexts). group: another group
    --- than the owning one (a custom manager's, SpecOverrides_ManagerGroup).
    function EllesmereUI.SpecOverrides_ImportOverrideBlocked(fkey, section, group)
        local sid = _activeSpec or CurrentSpecID()
        if not sid then return "nospec", EllesmereUI.IS_FOREVER and EllesmereUI.L("No class known yet") or L("No spec known yet") end
        local g = group or EllesmereUI.SpecOverrides_OwningGroupFor(sid)
        if not g then return "nogroup" end
        fkey = WholeColor(fkey) or fkey
        local folder, path = SplitFKey(fkey or "")
        local num = false
        for seg in (path or ""):gmatch("[^" .. PS .. "]+") do
            if tonumber(seg) then num = true; break end
        end
        if not folder or BlacklistedFKey(fkey) or MatchOwnedFKey(fkey) or I.LayerOwnedFKey(fkey)
           or not FKeyLoaded(fkey) or (num and not I.NumAllowedFKey(fkey))
           or (I.IsExcludedContext and I.IsExcludedContext(section)) then
            return "blocked", L("This setting can't be overridden.")
        end
        local e = EntryOwning(fkey)
        local conflict = e and ConflictSpec(e, g)
        if conflict then
            return "conflict", string.format(L("This setting already has an override for %s"), I.SpecName(conflict))
        end
        -- the applied conditional's value is live: a new default would bank it
        local C = EllesmereUI._CondOv
        local gid = C and C.EntryOwning and EllesmereUI.Conditions_AppliedGid and EllesmereUI.Conditions_AppliedGid()
        local ce = gid and C.EntryOwning(fkey)
        local cm = ce and ce.values and ce.values[gid]
        if cm and cm[fkey] ~= nil and not SpecHolds(fkey, sid) then return "cond" end
        return nil
    end

    --- Writes raw (store-encoded; nil = remove) as the value of every spec of
    --- the current spec's group for fkey. The entry owning fkey, else the
    --- slot's entry as a capture finds it (meta: slotLabel, module, page,
    --- section, cfg = the slot's capture cfg, for one that was renamed or moved
    --- since), else a new one, its default seeded as a capture seeds it.
    --- meta.group: the group, where it is not the owning one.
    --- Writes into the existing tables (undo replays by identity); the live
    --- value is not touched. Returns true when written.
    function EllesmereUI.SpecOverrides_ImportOverride(fkey, raw, meta)
        meta = meta or {}
        if EllesmereUI.SpecOverrides_ImportOverrideBlocked(fkey, meta.section, meta.group) then return false end
        local g = meta.group or EllesmereUI.SpecOverrides_OwningGroupFor(_activeSpec or CurrentSpecID())
        local store = GetStore(true)
        if not (g and store) then return false end
        local color, channel, e, ce = WholeColor(fkey)
        if color then
            if not e and raw == nil then return false end
            fkey = color
        else
            e = EntryOwning(fkey)
        end
        if not e then
            if raw == nil then return false end
            local label, module, page, section = tostring(meta.slotLabel or "?"), meta.module, meta.page, meta.section
            local element = I.CurrentContext and I.CurrentContext() or nil
            for _, x in ipairs(store) do
                if x.slotLabel == label and x.module == module and (x.element or "") == (element or "")
                   and (x.page or "") == (page or "") and (x.section or "") == (section or "")
                   and not ConflictSpec(x, g) then
                    e = x
                    break
                end
            end
            if not e and meta.cfg and I.SlotOwnerEntry then
                e = I.SlotOwnerEntry(meta.cfg, nil, nil, module, element, page, label, store, g)
                if e then I.TakeOverEntry(e, label, module, element, page, section) end
            end
            if not e then
                e = { label = label, slotLabel = label,
                    crumb = I.BuildEntryCrumb and I.BuildEntryCrumb(module, element, page, section) or nil,
                    module = module, page = page, element = element, section = section,
                    group = g.id, values = { default = {} } }
                store[#store + 1] = e
            end
        end
        -- the shared default as a capture records it (a conditional's own default
        -- first); the exact-size companion (PxCo) comes along, as a capture brings it
        local C = EllesmereUI._CondOv
        local function Seed(k)
            local v = ReadLive(k)
            local ce = C and C.EntryOwning and C.EntryOwning(k)
            if ce then v = ce.values.default[k]; if v == NIL_SENT then v = nil end end
            if type(v) == "table" then v = nil end
            e.values.default[k] = (v == nil) and NIL_SENT or v
        end
        if color then
            -- the whole color changes by this one channel
            local all = e.values
            if all.default[color] == nil then
                all.default[color] = DeepCopy(ce.values.default[color])
                e.tables = e.tables or {}
                e.tables[color] = true
            end
            local def = all.default[color]
            for _, s in ipairs(g.specs or {}) do
                local m = all[s]
                local held = type(m) == "table" and m[color]
                if raw ~= nil or held then
                    local v = held or def
                    v = type(v) == "table" and DeepCopy(v) or {}
                    if raw == nil then v[channel] = type(def) == "table" and def[channel] or nil
                    elseif raw == NIL_SENT then v[channel] = nil
                    else v[channel] = raw end
                    if v.r == nil and v.g == nil and v.b == nil then v = NIL_SENT end
                    if type(m) ~= "table" then m = {}; all[s] = m end
                    m[color] = v
                    if raw == nil and SameValue(v, def) then
                        m[color] = nil
                        if next(m) == nil then all[s] = nil end
                    end
                end
            end
            if raw == nil then PruneRedundantValues() end
            RebuildFKeyIndex()
            RequestGoldWalk()
            return true
        end
        if e.values.default[fkey] == nil then Seed(fkey) end
        local partner = PxCo.Partner(fkey)
        local free = partner and (EntryOwning(partner) or e) == e
        if free and e.values.default[partner] == nil then Seed(partner) end
        -- meta.pair: the line carries the companion, its value meta.partnerRaw;
        -- without it the companion's spec values stay as they are
        local keys, kvs = { fkey }, { raw }
        if free and meta.pair then
            keys[2], kvs[2] = partner, meta.partnerRaw
        end
        for _, s in ipairs(g.specs or {}) do
            for i = 1, #keys do
                local m, k, kv = e.values[s], keys[i], kvs[i]
                if kv == nil then
                    if type(m) == "table" then
                        m[k] = nil
                        if next(m) == nil then e.values[s] = nil end
                    end
                else
                    if type(m) ~= "table" then m = {}; e.values[s] = m end
                    m[k] = (type(kv) == "table") and DeepCopy(kv) or kv
                end
            end
        end
        -- a removed last override leaves only the default: drop it as a revert
        -- does, or the slot stays gold until the next bank
        if raw == nil then PruneRedundantValues() end
        RebuildFKeyIndex()
        RequestGoldWalk()
        return true
    end

    --- After undo or redo put the stores back: both fkey indexes and the gold walk.
    function EllesmereUI.SpecOverrides_StoreChanged()
        RebuildFKeyIndex()
        local C = EllesmereUI._CondOv
        if C and C.RebuildIndex then C.RebuildIndex() end
        RequestGoldWalk()
    end

end

--- Active layer gid; nil = the baseline layout is live.
function EllesmereUI.SpecOverrides_UnlockActive()
    local s = GetUnlockStore()
    return s and s.active or nil
end

--- Deterministic owner layer for a spec: the FIRST group in creation order that
--- contains specID and HAS a layout. Specs in no such group use the baseline.
--- s, groups (optional): another profile's unlock store and groups (Compare).
local function OwnerGid(specID, s, groups)
    if not specID then return nil end
    s = s or GetUnlockStore()
    if not s or not s.layouts or not next(s.layouts) then return nil end
    for _, g in ipairs(groups or GetGroups() or {}) do
        if s.layouts[g.id] then
            for _, sid in ipairs(g.specs or {}) do
                if sid == specID then return g.id end
            end
        end
    end
    return nil
end

--- READ-ONLY: the RESOLVED effective unlock-layer fork for the current REAL
--- spec -- the owner group's fork, else the applied conditional's fork, else
--- nil (baseline effective: live positioning is already correct). Mirrors
--- SpecOverrides_ApplyUnlock's want resolution WITHOUT reading s.active: the
--- live pointer lags membership and panel-open unlock-mode edits, and the RF
--- real preview must show the layer that WOULD apply at the next boundary.
--- Second return is baselineLayout for per-element fallback.
--- root (optional): another profile's root table (Compare Profiles): its own
--- groups and unlock stores are read, nothing is created, and gid names its
--- applied conditional group (nil = none). Without root the result is unchanged.
function EllesmereUI.SpecOverrides_EffectiveUnlockLayer(root, gid)
    local s
    if root then s = root.specUnlockOverrides else s = GetUnlockStore() end
    if not s then return nil end
    local specID = root and I.RootSpecID(root) or CurrentSpecID()
    if not specID then return nil end
    local want = OwnerGid(specID, s, root and (root.specOverrideGroups or {}))
    if want and s.layouts and s.layouts[want] then
        return s.layouts[want], s.baselineLayout
    end
    local cond, cs
    if root then
        cond, cs = gid, root.condUnlockOverrides
    else
        local C = EllesmereUI._CondOv
        cond = C and C.ResolveGid and C.ResolveGid() or nil
        cs = cond and C.GetUnlockStore and C.GetUnlockStore()
    end
    local layer = cond and cs and cs.layouts and cs.layouts[cond]
    if layer then return layer, s.baselineLayout end
    return nil
end

I.ApplyValuesFor, I.GetUnlockStore = ApplyValuesFor, GetUnlockStore
I.HarvestDefaults, I.HarvestGroup, I.OwnerGid = HarvestDefaults, HarvestGroup, OwnerGid
I.CondOverlay = CondOverlay
I.KeepLoginValues, I.LeftByLastSession = KeepLoginValues, LeftByLastSession
I.PruneRedundantValues, I.WriteDefaultValues = PruneRedundantValues, WriteDefaultValues
I.WriteGroupValues, I.WriteSpecValues = WriteGroupValues, WriteSpecValues
I.broken = false
