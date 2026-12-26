if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_CDM_BuffBarStore.lua
--
--  Per-spec unlock-link views and the bar list: add, remove, reorder within a
--  group and broadcast a tracking bar across specs.
--  Reads the earlier Tracking Bars files through ns and ns._buffBarInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._buffBarInternals
-- EllesmereUICdmBuffBars.lua or an earlier Tracking Bars file failed to load.
if not I or I.broken then return end
I.broken = true

local max = math.max

local TBB_DEFAULT_BAR = I.TBB_DEFAULT_BAR

-- Shared state: one copy per file. A write goes through the Set<Name>
-- function of ns._buffBarInternals, which hands the value to every copy.
local ECME
I.ecmeSetters[#I.ecmeSetters + 1] = function(v) ECME = v end

-------------------------------------------------------------------------------
--  Per-spec unlock-link views (anchor / width-match / height-match entries)
--
--  Unlock links are stored account-globally by element key, but TBB keys by
--  BAR INDEX ("TBB_1") while bar lists are per-spec -- a raw global entry
--  would glue bar 1 of every spec to one link. Fix: each (profile, spec)
--  keeps its own copy of the TBB child-role entries in a bucket next to
--  tbbPositions. The global stores hold exactly ONE spec's entries -- the
--  "owner", stamped in EllesmereUIDB._tbbLinkOwner -- maintained by
--  SyncTBBUnlockLinks: owner==active banks live->bucket (live stores are
--  that spec's working truth); owner~=active banks the old owner then swaps
--  the active spec's bucket in; force (profile restore replaced the stores
--  wholesale) swaps in only, NEVER banks -- live entries no longer belong to
--  the stamped owner. A spec's first-ever view seeds from live entries,
--  keeping only slots with a bar on that spec.
--
--  Entries where a TBB bar is the TARGET stay under the child's key
--  untouched ("follow whatever bar 1 is on this spec"); the fallback-anchor
--  system covers an empty slot. A bar that leaves one spec's list moves or
--  cuts such a link for that spec alone (tbbLinkEnds, below).
-------------------------------------------------------------------------------
do
    local CopyEntry = EllesmereUI.Lite.DeepCopy

    local function LiveStores(create)
        local db = EllesmereUIDB
        if not db then return nil end
        if create then
            db.unlockAnchors     = db.unlockAnchors     or {}
            db.unlockWidthMatch  = db.unlockWidthMatch  or {}
            db.unlockHeightMatch = db.unlockHeightMatch or {}
        end
        return db.unlockAnchors, db.unlockWidthMatch, db.unlockHeightMatch
    end

    local function Bucket(profileName, specKey, create)
        if not profileName or not specKey then return nil end
        local sp = ns.GetSpecProfilesForProfile and ns.GetSpecProfilesForProfile(profileName)
        if not sp then return nil end
        local prof = sp[specKey]
        if not prof then
            if not create then return nil end
            prof = EllesmereUI.StampSpecProfile({ barSpells = {} })
            sp[specKey] = prof
        end
        if not prof.tbbUnlockLinks and create then
            prof.tbbUnlockLinks = { anchors = {}, wm = {}, hm = {} }
        end
        return prof.tbbUnlockLinks
    end

    -- Whether a banked entry equals the live one (a size match is a plain key,
    -- an anchor link a table that can hold a table: its edge).
    local function SameEntry(a, b)
        if type(a) == "table" and type(b) == "table" then return tCompare(a, b, 10) end
        return a == b
    end

    -- Copy a live store's TBB child entries into a bucket table (slot-keyed).
    -- An unchanged entry keeps its banked table: the options' undo steps hold
    -- the bucket's tables, and every bar build banks.
    local function BankOne(store, dest)
        if not store then wipe(dest); return end
        for slot in pairs(dest) do
            if store["TBB_" .. slot] == nil then dest[slot] = nil end
        end
        for k, v in pairs(store) do
            if type(k) == "string" then
                local slot = k:match("^TBB_(%d+)$")
                if slot and not SameEntry(dest[slot], v) then dest[slot] = CopyEntry(v) end
            end
        end
    end

    -- A TBB child's Extra Width / Height rides its bucket beside its link (wmx /
    -- hmx; liveField = the account store). The live stores can exist empty
    -- (profile restores write them), so a missing bucket table is created only
    -- once the store holds a TBB entry.
    local function BankExtra(b, field, liveField)
        local db = EllesmereUIDB
        local store = db and db[liveField]
        local dest = b[field]
        if not dest then
            if not store then return end
            local any
            for k in pairs(store) do
                if type(k) == "string" and k:find("^TBB_%d+$") then any = true; break end
            end
            if not any then return end
            dest = {}
            b[field] = dest
        end
        BankOne(store, dest)
    end

    local function Bank(profileName, specKey)
        -- WoW Forever: never recreate a missing bucket here. The saved owner
        -- can name a key the class no longer resolves to, and a recreated
        -- bucket would steer which key the next session reads; a missing
        -- bucket has nothing live to bank.
        if EllesmereUI.IS_FOREVER then
            local sp = profileName and specKey and ns.GetSpecProfilesForProfile
                and ns.GetSpecProfilesForProfile(profileName)
            if not (sp and sp[specKey]) then return end
        end
        local b = Bucket(profileName, specKey, true)
        if not b then return end
        local an, wm, hm = LiveStores(false)
        BankOne(an, b.anchors)
        BankOne(wm, b.wm)
        BankOne(hm, b.hm)
        BankExtra(b, "wmx", "unlockWidthMatchExtra")
        BankExtra(b, "hmx", "unlockHeightMatchExtra")
    end

    -- Replace a live store's TBB child entries with a bucket table's.
    local function SwapOne(store, src)
        local kill
        for k in pairs(store) do
            if type(k) == "string" and k:match("^TBB_%d+$") then
                kill = kill or {}
                kill[#kill + 1] = k
            end
        end
        if kill then
            for _, k in ipairs(kill) do store[k] = nil end
        end
        for slot, v in pairs(src) do
            store["TBB_" .. slot] = CopyEntry(v)
        end
    end

    -- Swap a bucket's extras into the account store: a spec without extras (no
    -- wmx / hmx, or empty) clears every live TBB extra, and a missing store is
    -- created only to hold one. NO_EXTRA is read-only (SwapOne never writes src).
    local NO_EXTRA = {}
    local function SwapExtra(liveField, src)
        local db = EllesmereUIDB
        local store = db[liveField]
        if not store then
            if not src or next(src) == nil then return end
            store = {}
            db[liveField] = store
        end
        SwapOne(store, src or NO_EXTRA)
    end

    local function SwapIn(profileName, specKey)
        local an, wm, hm = LiveStores(true)
        if not an then return end
        local b = Bucket(profileName, specKey, false)
        if not b then
            b = Bucket(profileName, specKey, true)
            if not b then return end
            -- First view for this spec: seed from live entries, keeping only slots that have a bar here.
            BankOne(an, b.anchors)
            BankOne(wm, b.wm)
            BankOne(hm, b.hm)
            local t = ns.GetTrackedBuffBars and ns.GetTrackedBuffBars()
            local bars = (t and t.bars) or {}
            local sets = { b.anchors, b.wm, b.hm }
            for i = 1, 3 do
                local set, drop = sets[i], nil
                for slot in pairs(set) do
                    if not bars[tonumber(slot)] then
                        drop = drop or {}
                        drop[#drop + 1] = slot
                    end
                end
                if drop then
                    for _, slot in ipairs(drop) do set[slot] = nil end
                end
            end
            -- Extras seed and prune like their links.
            BankExtra(b, "wmx", "unlockWidthMatchExtra")
            BankExtra(b, "hmx", "unlockHeightMatchExtra")
            local xsets = { b.wmx, b.hmx }
            for i = 1, 2 do
                local set = xsets[i]
                if set then
                    for slot in pairs(set) do
                        if not bars[tonumber(slot)] then set[slot] = nil end
                    end
                end
            end
        end
        SwapOne(an, b.anchors)
        SwapOne(wm, b.wm)
        SwapOne(hm, b.hm)
        SwapExtra("unlockWidthMatchExtra", b.wmx)
        SwapExtra("unlockHeightMatchExtra", b.hmx)
        -- Modules memoize views over the anchor DB (extent watch etc.).
        EllesmereUI._anchorLinksStamp = (EllesmereUI._anchorLinksStamp or 0) + 1
    end

    -- A spec's own end of a link to a Tracking Bar, made as a bar left its list:
    -- prof.tbbLinkEnds[child] = { own = the bar the child is linked to on this
    -- spec (nil = released), link = the link every other spec has, bar = the
    -- broadcast key of the bar Remove Bar from All Specs released it from }.
    -- The live store holds the owner's ends; what outlives the owner (profile
    -- snapshots, the baseline layout) gets the shared links. An unlock layer has
    -- links of its own: the ends stand for the baseline's alone.
    local NO_ENDS = {}   -- read-only
    local function Ends(profileName, specKey)
        local prof = ns.GetSpecProfilesForProfile(profileName)[specKey]
        return prof and prof.tbbLinkEnds or NO_ENDS
    end

    local function TargetOf(info) return info and info.target end

    -- link = the shared one; an end that is no different is none.
    local function SetEnd(profileName, specKey, child, link, own, bar)
        local prof = ns.GetSpecProfilesForProfile(profileName)[specKey]
        local ends = prof.tbbLinkEnds
        if own ~= TargetOf(link) then
            if not ends then ends = {}; prof.tbbLinkEnds = ends end
            ends[child] = { own = own, link = CopyEntry(link), bar = bar }
        elseif ends then
            ends[child] = nil
        end
    end

    -- The active spec lets go of `child`'s link. A Tracking Bar's own link is its
    -- spec's already; a global group's is every spec's, and the others keep it.
    function ns.CutTBBLink(child)
        local an, profName, specKey = LiveStores(true), ns.GetActiveProfileName(), ns.GetActiveSpecKey()
        if not child:find("^TBB_%d+$") and not EllesmereUI.SpecOverrides_UnlockActive() then
            local e = Ends(profName, specKey)[child]
            SetEnd(profName, specKey, child, e and e.link or an[child])
        end
        an[child] = nil
    end

    -- The bar number an element other than a Tracking Bar is linked to, else nil.
    local function TargetSlot(child, target)
        if not target or child:find("^TBB_%d+$") then return nil end
        return tonumber(target:match("^TBB_(%d+)$"))
    end

    -- The owner's ends in `anchors` back to the shared links. An edit made to
    -- such a link on this spec (offsets, side) is shared like any other.
    local function ShareEnds(anchors, profileName, specKey)
        local ends = Ends(profileName, specKey)
        if not next(ends) or EllesmereUI.SpecOverrides_UnlockActive() then return end
        for child, e in pairs(ends) do
            if TargetOf(anchors[child]) == e.own then
                local link = CopyEntry(anchors[child] or e.link)
                link.target = e.link.target
                anchors[child] = link
            end
        end
    end

    -- The spec's ends into the live store, which holds the shared links. A child
    -- linked elsewhere or unlinked meanwhile has one link for every spec again.
    local function TakeEnds(profileName, specKey)
        local ends = Ends(profileName, specKey)
        if not next(ends) or EllesmereUI.SpecOverrides_UnlockActive() then return end
        local an = LiveStores(true)
        for child, e in pairs(ends) do
            local live = an[child]
            if live and live.target == e.link.target then
                e.link = CopyEntry(live)
                if e.own then
                    live.target = e.own
                else
                    an[child] = nil
                    EllesmereUI.SpecOverrides_FreePlace(child)
                end
            else
                ends[child] = nil
            end
        end
    end

    -- The links every spec shares, as the active spec has them stored or live.
    local function SharedLinks(profileName)
        local base = EllesmereUI.SpecOverrides_UnlockBaselineLinks()
        if base then return base end
        local links = CopyEntry(LiveStores(true))
        ShareEnds(links, profileName, ns.GetActiveSpecKey())
        return links
    end

    -- Bar `idx` of `oldCount` was deleted on the active spec: its links go with
    -- the bars. The shared link follows only where no other spec stands on it: by
    -- a bar in the slot it names or would name now, a fallback or an end of its own.
    function ns.RekeyTBBLinks(idx, oldCount)
        local profName, specKey = ns.GetActiveProfileName(), ns.GetActiveSpecKey()
        local shared = SharedLinks(profName)
        EllesmereUI.ShiftIndexedAnchorKeys("TBB_", idx, oldCount)
        if EllesmereUI.SpecOverrides_UnlockActive() then
            -- The layer's links are done; the baseline's are for the spec's return to it.
            ns.RekeyTBBLinksOf(specKey, { idx }, oldCount)
            return
        end
        local an = LiveStores(true)
        local freed = EllesmereUI._TBBFreed() or NO_ENDS
        for child, link in pairs(shared) do
            local slot = TargetSlot(child, link.target)
            local own = TargetOf(an[child])
            if slot then
                local to = TargetSlot(child, own)
                local kept = false
                for key, prof in pairs(ns.GetSpecProfilesForProfile(profName)) do
                    local bars = prof.trackedBuffBars and prof.trackedBuffBars.bars or NO_ENDS
                    if key ~= specKey and (link.fallback or (prof.tbbLinkEnds or NO_ENDS)[child]
                        or bars[slot] or (to and bars[to])) then
                        kept = true
                        break
                    end
                end
                -- A link Remove Bar from All Specs released here still returns with its bar.
                local e = not own and Ends(profName, specKey)[child]
                if e and e.bar then kept = true end
                -- Free here from now on, as on another spec already: at the shared place.
                if not own and not e and freed[child] then EllesmereUI.SpecOverrides_FreePlace(child) end
                -- Not kept: the live link is the one every spec has.
                SetEnd(profName, specKey, child, kept and link or an[child], own, e and e.bar or nil)
            end
        end
    end

    -- The bars at `slots` (ascending) left a spec's list of `oldCount`: its ends of
    -- the shared links, which are not live, go with the bars. barKey = the bar that
    -- Remove Bar from All Specs took.
    function ns.RekeyTBBLinksOf(specKey, slots, oldCount, barKey)
        local profName = ns.GetActiveProfileName()
        for child, link in pairs(SharedLinks(profName)) do
            local e = Ends(profName, specKey)[child]
            local own = link.target
            if e and e.link.target == own then own = e.own end
            local slot = TargetSlot(child, own)
            if slot and slot <= oldCount then
                local to, released = slot, false
                for _, j in ipairs(slots) do
                    if j == slot then released = true elseif j < slot then to = to - 1 end
                end
                if released then
                    SetEnd(profName, specKey, child, link, nil, barKey)
                else
                    SetEnd(profName, specKey, child, link, "TBB_" .. to)
                end
            end
        end
    end

    -- Add Bar to All Specs brought a bar back to a spec, at `idx`: what Remove
    -- Bar from All Specs released from it there follows it again.
    function ns.ReturnTBBLinksTo(specKey, barKey, idx)
        local ends = Ends(ns.GetActiveProfileName(), specKey)
        for child, e in pairs(ends) do
            if e.bar == barKey then
                e.own, e.bar = "TBB_" .. idx, nil
                if e.own == e.link.target then ends[child] = nil end
            end
        end
    end

    -- For the profile and baseline layout snapshots taken from the live store.
    EllesmereUI._TBBShareLinks = function(anchors)
        local own = EllesmereUIDB._tbbLinkOwner
        if own and own.profile == ns.GetActiveProfileName() then ShareEnds(anchors, own.profile, own.spec) end
    end

    -- For the baseline layout just written into the live store.
    EllesmereUI._TBBTakeLinks = function()
        local own = EllesmereUIDB._tbbLinkOwner
        if own and own.profile == ns.GetActiveProfileName() then TakeEnds(own.profile, own.spec) end
    end

    -- The elements that stand free of their shared link on some spec, nil for none.
    EllesmereUI._TBBFreed = function()
        local freed
        for _, prof in pairs(ns.GetSpecProfilesForProfile(ns.GetActiveProfileName())) do
            for child, e in pairs(prof.tbbLinkEnds or NO_ENDS) do
                if not e.own then
                    freed = freed or {}
                    freed[child] = true
                end
            end
        end
        return freed
    end

    -- For a reset of the unlock layout: no link is left to have an end of.
    EllesmereUI._TBBForgetLinks = function()
        for _, prof in pairs(ns.GetSpecProfilesForProfile(ns.GetActiveProfileName())) do prof.tbbLinkEnds = nil end
    end

    function ns.SyncTBBUnlockLinks(force)
        if not EllesmereUIDB then return end
        local profName = ns.GetActiveProfileName and ns.GetActiveProfileName()
        local specKey  = ns.GetActiveSpecKey and ns.GetActiveSpecKey()
        if not profName or not specKey then
            -- The live links were replaced before the spec is known: they are no spec's
            -- yet, and the next build puts this one's in.
            if force then EllesmereUIDB._tbbLinkOwner = nil end
            return
        end
        local own  = EllesmereUIDB._tbbLinkOwner
        local same = own and own.profile == profName and own.spec == specKey
        if force then
            SwapIn(profName, specKey)
        elseif same then
            Bank(profName, specKey)
            return
        else
            if own then
                Bank(own.profile, own.spec)
                if own.profile == profName then ShareEnds(LiveStores(true), profName, own.spec) end
            end
            SwapIn(profName, specKey)
        end
        TakeEnds(profName, specKey)
        EllesmereUIDB._tbbLinkOwner = { profile = profName, spec = specKey }
    end

    -- Called by profile-restore choke points right after they replace the live unlock
    -- stores wholesale from an unlockLayout snapshot: the snapshot's TBB entries are stale
    -- copies of whichever spec last saved unlock mode, so the active spec's own entries are re-asserted here.
    EllesmereUI._TBBRestoreUnlockLinks = function()
        -- Mid-apply, the active-store cache still holds the outgoing profile's
        -- store, and on WoW Forever the spec key resolves against that store.
        ns._cachedSpecProfiles = nil
        ns.SyncTBBUnlockLinks(true)
    end

    -- Unlock Save & Exit: bank the active spec's live TBB links and extras into its
    -- bucket (only while live belongs to it), so a profile restore before the next
    -- bar build cannot swap an older bucket over them.
    EllesmereUI._TBBBankUnlockLinks = function()
        if not EllesmereUIDB then return end
        local own = EllesmereUIDB._tbbLinkOwner
        local profName = ns.GetActiveProfileName and ns.GetActiveProfileName()
        local specKey  = ns.GetActiveSpecKey and ns.GetActiveSpecKey()
        if own and own.profile == profName and own.spec == specKey then
            Bank(profName, specKey)
            -- A link the player changed here is the one every spec has.
            local ends = Ends(profName, specKey)
            if next(ends) and not EllesmereUI.SpecOverrides_UnlockActive() then
                local an = LiveStores(true)
                for child, e in pairs(ends) do
                    if TargetOf(an[child]) ~= e.own then ends[child] = nil end
                end
            end
        end
    end
end

-- Create a new bar config (no rebuild). `targetGid`: nil = follow the last
-- bar's group (quick-add default), 0 = independent, N = that group. Style
-- comes from the group's style source so the bar lands looking like its
-- group; independent bars copy the last bar. Spell identity and stack fields
-- always start fresh.
local function AddTrackedBuffBarCore(tbb, targetGid)
    local bars = tbb.bars
    local gid
    if targetGid ~= nil then
        gid = targetGid
    elseif #bars > 0 then
        gid = ns.TBBBarGroupID(bars[#bars])
    else
        gid = 1
    end

    -- Style priority: 1) preset on a bar already in the target group, 2) the target
    -- group's current look (style source bar), 3) a preset on any bar of this spec
    -- else any saved preset, 4) the last bar's look (legacy inherit), 5) defaults.
    local preset, styleSrc
    if gid ~= 0 and ns.ResolveTBBGroupPreset then
        preset = ns.ResolveTBBGroupPreset(tbb, gid)
    end
    if not preset and gid ~= 0 and ns.TBBGroupStyleSource then
        styleSrc = ns.TBBGroupStyleSource(gid)
    end
    if not preset and not styleSrc and ns.ResolveTBBFallbackPreset then
        preset = ns.ResolveTBBFallbackPreset(tbb)
    end
    if not preset and not styleSrc and #bars > 0 then
        styleSrc = bars[#bars]
    end

    -- Base from pure defaults (spell identity, enable state and stack-threshold numbers
    -- start fresh), then dress it: the style key set is the authoritative visual copy.
    local newBar = {}
    for k, v in pairs(TBB_DEFAULT_BAR) do newBar[k] = v end
    if preset then
        ns.ApplyTBBStylePresetToCfg(preset, newBar)
    elseif styleSrc then
        ns.CopyTBBStyle(styleSrc, newBar)
    end
    newBar.spellID = 0
    newBar.name = "Bar " .. (#bars + 1)
    newBar.popularKey = nil
    newBar.spellIDs = nil
    newBar.baseSpellID = nil
    newBar.customDuration = nil
    newBar.glowBased = nil
    newBar.trackType = nil
    newBar.enabled = true
    ns.TBBSetBarGroup(newBar, gid)
    bars[#bars + 1] = newBar
    tbb.selectedBar = #bars

    -- Vertical bars read better side by side: when a vertical bar FOUNDS a group whose grow direction was never chosen, default it to RIGHT rather than the global DOWN.
    if gid ~= 0 and newBar.verticalOrientation and ns.TBBGroupedCount(gid) <= 1 then
        local g = tbb.groups and tbb.groups[tostring(gid)]
        local hasStored = (g and g.grow) or (gid == 1 and tbb.groupGrowDirection)
        if not hasStored then
            ns.TBBSetGroupGrow(gid, "RIGHT")
        end
    end

    -- Auto-position adjacent to the previous bar; matters only for independent bars (grouped bars chain off their group anchor).
    local p = ECME and ECME.db and ECME.db.profile
    if p then
        local _tbbPos = ns.GetTBBPositions()
        local prevIdx = #bars - 1
        if prevIdx >= 1 then
            local prevPos = _tbbPos[tostring(prevIdx)]
            local prevCfg = bars[prevIdx]
            if prevPos and prevPos.point then
                local px, py = prevPos.x or 0, prevPos.y or 0
                if newBar.verticalOrientation then
                    -- Step sideways by the previous bar's on-screen width (width/height are always VISUAL dimensions).
                    local barW = (prevCfg and prevCfg.width or 24) + 4
                    _tbbPos[tostring(#bars)] = {
                        point = prevPos.point, relPoint = prevPos.relPoint or prevPos.point,
                        x = px + barW, y = py,
                    }
                else
                    local barH = (prevCfg and prevCfg.height or 24) + 4
                    _tbbPos[tostring(#bars)] = {
                        point = prevPos.point, relPoint = prevPos.relPoint or prevPos.point,
                        x = px, y = py + barH,
                    }
                end
            end
        end
    end

    return #bars
end

function ns.AddTrackedBuffBar(targetGid)
    local tbb = ns.GetTrackedBuffBars()
    local idx = AddTrackedBuffBarCore(tbb, targetGid)
    ns.BuildTrackedBuffBars()
    return idx
end

-- A group stands where its first enabled bar is saved. GroupPlaces reads every
-- group's place before a change of the bar list, KeepGroupPlaces hands it to the
-- bar that is first after it, so the group stays put.
local function GroupPlaces(tbb, pos)
    local places = {}
    for i, c in ipairs(tbb.bars) do
        local gid = ns.TBBBarGroupID(c)
        if gid ~= 0 and c.enabled ~= false and places[gid] == nil then
            places[gid] = pos[tostring(i)] or false
        end
    end
    return places
end

local function KeepGroupPlaces(tbb, pos, places)
    for gid, p in pairs(places) do
        local first = p and ns.TBBGroupAnchorIndex(gid, tbb)
        if first and pos[tostring(first)] ~= p then
            pos[tostring(first)] = { point = p.point, relPoint = p.relPoint, x = p.x, y = p.y }
        end
    end
end

-- A group's screen anchor hangs on its first bar's key (`was`): the bar that is
-- first now takes it, or none (a global group's own key keeps its link).
local function KeepGroupLink(tbb, gid, was)
    local first, anchors = was and ns.TBBGroupAnchorIndex(gid, tbb), EllesmereUIDB.unlockAnchors
    if not (first and anchors) or first == was then return end
    if not ns.TBBGroupGlobalKey(gid) then anchors["TBB_" .. first] = anchors["TBB_" .. was] end
    anchors["TBB_" .. was] = nil
    EllesmereUI._anchorLinksStamp = (EllesmereUI._anchorLinksStamp or 0) + 1
end

-- The key that places a grouped bar: its group's own while global, else its
-- first bar's (nil for that bar itself, and for any other key).
function EllesmereUI._TBBPlacedBy(key)
    local i = tonumber(key:match("^TBB_(%d+)$"))
    local gid = i and ns.TBBBarGroupID(ns.GetTrackedBuffBars().bars[i]) or 0
    if gid == 0 then return end
    local gkey, first = ns.TBBGroupGlobalKey(gid), ns.TBBGroupAnchorIndex(gid)
    if gkey then return "TBBG_" .. gkey end
    return first and first ~= i and "TBB_" .. first or nil
end

-- A group cannot hang on itself: a link (or its fallback) that leads to one of
-- the group's own bars goes (the group was anchored to a bar that joined it).
local function DropCircle(tbb, gid)
    local gkey, first, anchors = ns.TBBGroupGlobalKey(gid), ns.TBBGroupAnchorIndex(gid, tbb), EllesmereUIDB.unlockAnchors
    local key = gkey and "TBBG_" .. gkey or first and "TBB_" .. first
    local link = key and anchors and anchors[key]
    if not link then return end
    if EllesmereUI._WouldCloseAnchorCircle(key, link.target) then
        ns.CutTBBLink(key)
    elseif link.fallback and EllesmereUI._WouldCloseAnchorCircle(key, link.fallback.target) then
        link.fallback = nil
    else
        return
    end
    EllesmereUI._anchorLinksStamp = (EllesmereUI._anchorLinksStamp or 0) + 1
end

-- A build leaves an anchored bar where its frame stands: after a change of the
-- bars' order the anchored ones are put on their anchors.
function ns.BuildTBBOnAnchors()
    ns.BuildTrackedBuffBars()
    for key in pairs(EllesmereUIDB.unlockAnchors or {}) do
        if key:find("^TBBG?_") then EllesmereUI.ReapplyOwnAnchor(key) end
    end
end

-- Adds a finished bar (another profile's, a copy the caller gives away) to the
-- end of the list, without a build. gid: 0 = loose, else a group; group
-- ({ grow, spacing, name, pos }) makes that group new, else the bar takes the
-- group's shared style. pos: its place on screen. Returns its index.
function ns.AddTrackedBuffBarCopy(nb, pos, gid, group)
    local bars = ns.GetTrackedBuffBars().bars
    local idx = #bars + 1
    ns.ClearBarLinks("TBB_" .. idx)
    if gid ~= 0 and not group then
        local src = ns.TBBGroupStyleSource(gid)
        for _, k in ipairs({ "height", "width", "verticalOrientation", "strata" }) do nb[k] = src and src[k] end
    end
    ns.TBBSetBarGroup(nb, gid)
    bars[idx] = nb
    if group then
        ns.TBBResetGroupSettings(gid)
        ns.TBBSetGroupGrow(gid, group.grow)
        ns.TBBSetGroupSpacing(gid, group.spacing)
        ns.TBBSetGroupName(gid, group.name)
        pos = group.pos or pos
    end
    if type(pos) == "table" then ns.GetTBBPositions()[tostring(idx)] = EllesmereUI.Lite.DeepCopy(pos) end
    return idx
end

-- The smallest group id free of bars and of memberless global links.
function ns.TBBFreeGroupID()
    local t, used, g = ns.GetTrackedBuffBars(), {}, 1
    for _, b in ipairs(t.bars or {}) do used[ns.TBBBarGroupID(b)] = true end
    for k, x in pairs(type(t.groups) == "table" and t.groups or {}) do
        if type(x) == "table" and x.globalKey and tonumber(k) then used[tonumber(k)] = true end
    end
    while used[g] do g = g + 1 end
    return g
end

function ns.RemoveTrackedBuffBar(idx)
    local tbb = ns.GetTrackedBuffBars()
    if idx < 1 or idx > #tbb.bars then return end
    local oldCount = #tbb.bars
    local pos = ns.GetTBBPositions()
    local places = GroupPlaces(tbb, pos)
    local gid = ns.TBBBarGroupID(tbb.bars[idx])
    local first = gid ~= 0 and ns.TBBGroupAnchorIndex(gid, tbb)
    ns.TBBSetBarGroup(tbb.bars[idx], 0)
    KeepGroupLink(tbb, gid, first)
    table.remove(tbb.bars, idx)
    -- Positions are keyed by bar index: re-key so bars after the removed index keep their coordinates.
    for j = idx, oldCount - 1 do
        pos[tostring(j)] = pos[tostring(j + 1)]
    end
    pos[tostring(oldCount)] = nil
    KeepGroupPlaces(tbb, pos, places)
    -- Re-key element-anchor / size-match links the same way (TBB_3 -> TBB_2) so anchors
    -- keep tracking the same visual bar; links pointing AT the deleted bar are severed.
    -- On this spec alone: every other spec keeps its links to its own bars.
    ns.RekeyTBBLinks(idx, oldCount)
    if tbb.selectedBar > #tbb.bars then tbb.selectedBar = max(1, #tbb.bars) end
    ns.BuildTBBOnAnchors()
end

-- Move a grouped bar to place `pos` among its group's members (1 = first). The
-- members trade the slots they already hold, so bars outside the group keep
-- their indices and positions / unlock links stay with their slot: the group
-- stays put and whatever is anchored to it stays anchored. Style is untouched.
-- Returns the bar's new index.
function ns.MoveTrackedBuffBarInGroup(idx, pos)
    local tbb = ns.GetTrackedBuffBars()
    local bars = tbb.bars
    local cfg = bars[idx]
    local gid = ns.TBBBarGroupID(cfg)
    if gid == 0 then return idx end
    local slots, members, from = {}, {}, nil
    for j, c in ipairs(bars) do
        if ns.TBBBarGroupID(c) == gid then
            slots[#slots + 1] = j
            members[#members + 1] = c
            if j == idx then from = #slots end
        end
    end
    pos = max(1, math.min(pos, #slots))
    if pos == from then return idx end
    local oldAnchor = ns.TBBGroupAnchorIndex(gid)
    table.remove(members, from)
    table.insert(members, pos, cfg)
    for k, j in ipairs(slots) do bars[j] = members[k] end
    -- A disabled member can hand the anchor role to another slot: carry the
    -- group origin there, as the group mover's save does for every member.
    local newAnchor = ns.TBBGroupAnchorIndex(gid)
    local posDB = ns.GetTBBPositions()
    local origin = oldAnchor and posDB[tostring(oldAnchor)]
    if newAnchor and newAnchor ~= oldAnchor and origin then
        posDB[tostring(newAnchor)] = { point = origin.point, relPoint = origin.relPoint, x = origin.x, y = origin.y }
    end
    ns.BuildTrackedBuffBars()
    return slots[pos]
end

-- The bar at `idx` just became independent. A group's place is saved for every
-- member, so it can hold the place of a bar that stands there: it steps off,
-- away from where that bar's group grows (above an independent one), until it
-- has a place of its own.
local function StepClear(tbb, pos, idx)
    local cfg, dx, dy = tbb.bars[idx], nil, nil
    local j = 1
    while j <= #tbb.bars do
        local gid = ns.TBBBarGroupID(tbb.bars[j])
        local p, q = pos[tostring(idx)], nil
        if j ~= idx and (gid == 0 or j == ns.TBBGroupAnchorIndex(gid, tbb)) then
            local gkey = gid ~= 0 and ns.TBBGroupGlobalKey(gid)
            if gkey then q = ns.TBBGlobalGroup(gkey).pos else q = pos[tostring(j)] end
        end
        if p and q and p.point == q.point and p.x == q.x and p.y == q.y then
            if not dx then
                local grow = gid ~= 0 and ns.TBBGroupGrow(gid):upper() or "DOWN"
                local w, h = (cfg.width or 270) + 4, (cfg.height or 24) + 4
                dx = grow == "RIGHT" and -w or grow == "LEFT" and w or 0
                dy = grow == "DOWN" and h or grow == "UP" and -h or 0
            end
            pos[tostring(idx)] = { point = p.point, relPoint = p.relPoint, x = (p.x or 0) + dx, y = (p.y or 0) + dy }
            j = 1
        else
            j = j + 1
        end
    end
end

-- Put a bar into another group (gid 0 = independent), no style copy and no
-- rebuild. The group it leaves and the one it joins both stay where they are,
-- anchored or not (the caller rebuilds with ns.BuildTBBOnAnchors).
function ns.MoveTrackedBuffBarToGroup(idx, gid)
    local tbb = ns.GetTrackedBuffBars()
    local cfg, pos = tbb.bars[idx], ns.GetTBBPositions()
    local places = GroupPlaces(tbb, pos)
    local from = ns.TBBBarGroupID(cfg)
    local fromFirst = from ~= 0 and ns.TBBGroupAnchorIndex(from, tbb)
    local toFirst = gid ~= 0 and ns.TBBGroupAnchorIndex(gid, tbb)
    ns.TBBSetBarGroup(cfg, gid)
    KeepGroupPlaces(tbb, pos, places)
    KeepGroupLink(tbb, from, fromFirst)
    KeepGroupLink(tbb, gid, toFirst)
    if gid == 0 then StepClear(tbb, pos, idx) else DropCircle(tbb, gid) end
end

-- Stable identity for the broadcast toggle and the single source of truth for whether a
-- bar can broadcast across specs: only when it targets a spec-agnostic buff -- a preset
-- (popularKey, keyed "p:<key>") or a custom buff ID (keyed "s:<spellID>"). A Blizzard
-- CDM tracked spell is spec/class- specific and must NEVER be broadcastable; it's told
-- apart from a custom buff by having NO customDuration (custom-buff popup always sets
-- one, CDM picker clears it). Freshly-added empty bars return nil.
function ns.TBBBroadcastKey(cfg)
    if type(cfg) ~= "table" then return nil end
    if cfg.popularKey and cfg.popularKey ~= "" then return "p:" .. cfg.popularKey end
    if cfg.spellID and cfg.spellID > 0
       and type(cfg.customDuration) == "number" and cfg.customDuration > 0 then
        return "s:" .. tostring(cfg.spellID)
    end
    return nil
end

-- Broadcastable only when TBBBroadcastKey yields an identity (preset or custom buff); Blizzard CDM spells and empty bars are excluded.
function ns.IsTrackedBuffBarBroadcastable(cfg)
    return ns.TBBBroadcastKey(cfg) ~= nil
end

-- True when the bar's buff is marked broadcast to all specs (button reads "Remove Bar from All Specs"). Read from the persistent per-profile set.
function ns.IsTrackedBuffBarBroadcast(cfg)
    local key = ns.TBBBroadcastKey(cfg)
    if not key then return false end
    local set = ns.GetActiveTBBBroadcastSet and ns.GetActiveTBBBroadcastSet()
    return set ~= nil and set[key] == true
end

-- Copy a configured bar (preset or custom buff) into every OTHER spec of the player's
-- class; config and position are deep-copied so it appears identically everywhere.
-- Specs already holding it are skipped, so repeated clicks never pile up duplicates.
-- Returns the number of specs added to.
function ns.AddBarToAllSpecs(srcIdx)
    local DeepCopy = EllesmereUI.Lite and EllesmereUI.Lite.DeepCopy
    if not DeepCopy then return 0 end
    local activeKey = ns.GetActiveSpecKey and ns.GetActiveSpecKey()
    if not activeKey then return 0 end

    local srcTbb = ns.GetTrackedBuffBars()
    local srcBar = srcTbb and srcTbb.bars and srcTbb.bars[srcIdx]
    if not ns.IsTrackedBuffBarBroadcastable(srcBar) then return 0 end

    local srcPos = ns.GetTBBPositions()[tostring(srcIdx)]

    local sp = ns.GetActiveSpecProfiles and ns.GetActiveSpecProfiles()
    if not sp then return 0 end

    -- Wider than RemoveBarFromAllSpecs' match on purpose: a custom bar is not copied into a spec
    -- that already tracks its spell from Blizzard's list (that spec would show two bars for one
    -- buff), while Remove takes only bars carrying this bar's broadcast key, so that spec's own
    -- bar survives a later Remove.
    local function HasSameBar(bars)
        for _, b in ipairs(bars) do
            -- A cooldown-tracking bar is never the same bar as a buff bar for the same spell: track types must match first.
            if (b.trackType or "buff") == (srcBar.trackType or "buff") then
                if srcBar.popularKey and srcBar.popularKey ~= "" then
                    if b.popularKey == srcBar.popularKey then return true end
                elseif (not b.popularKey or b.popularKey == "")
                       and b.spellID and b.spellID == srcBar.spellID then
                    return true
                end
            end
        end
        return false
    end

    local added = 0
    -- WoW Forever: the class has no other spec to copy into (the store key it
    -- runs on is the only one it reads).
    local numSpecs = (not EllesmereUI.IS_FOREVER) and GetNumSpecializations and GetNumSpecializations() or 0
    for i = 1, numSpecs do
        local specID = C_SpecializationInfo.GetSpecializationInfo(i)
        if specID then
            local key = tostring(specID)
            if key ~= activeKey then
                if not sp[key] then sp[key] = EllesmereUI.StampSpecProfile({ barSpells = {} }) end
                local prof = sp[key]
                if not prof.trackedBuffBars then
                    prof.trackedBuffBars = { selectedBar = 1, bars = {} }
                end
                local tbb = prof.trackedBuffBars
                if not HasSameBar(tbb.bars) then
                    -- The source is already converted: convert this spec's own bars before
                    -- the copy joins them, or its first read would convert the copy again.
                    ns.ConvertTrackedBuffBars(tbb)
                    local newBar = DeepCopy(srcBar)
                    -- Join the target spec's group only when its bars all live in ONE
                    -- group (mirrors quick-add); otherwise start independent so its layout
                    -- stays undisturbed. Empty spec starts the bar in group 1.
                    local gid
                    if #tbb.bars == 0 then
                        gid = 1
                    else
                        gid = ns.TBBBarGroupID(tbb.bars[1])
                        for j = 2, #tbb.bars do
                            if ns.TBBBarGroupID(tbb.bars[j]) ~= gid then gid = 0; break end
                        end
                    end
                    ns.TBBSetBarGroup(newBar, gid)
                    local newIdx = #tbb.bars + 1
                    tbb.bars[newIdx] = newBar
                    if srcPos then
                        if not prof.tbbPositions then prof.tbbPositions = {} end
                        prof.tbbPositions[tostring(newIdx)] = DeepCopy(srcPos)
                    end
                    ns.ReturnTBBLinksTo(key, ns.TBBBroadcastKey(srcBar), newIdx)
                    added = added + 1
                end
            end
        end
    end

    -- Mark broadcast so the button flips to "Remove..." in every spec; set even when added == 0 (all specs already held it).
    -- WoW Forever copies nowhere (see above), so nothing is marked there.
    local set = (not EllesmereUI.IS_FOREVER) and ns.GetActiveTBBBroadcastSet and ns.GetActiveTBBBroadcastSet()
    if set then
        local key = ns.TBBBroadcastKey(srcBar)
        if key then set[key] = true end
    end

    return added
end

-- Inverse of AddBarToAllSpecs: remove the bar's buff from every OTHER spec and clear the
-- broadcast flag. The CURRENT spec's bar is left untouched. Returns specs removed from.
function ns.RemoveBarFromAllSpecs(srcIdx)
    local activeKey = ns.GetActiveSpecKey and ns.GetActiveSpecKey()
    if not activeKey then return 0 end

    local srcTbb = ns.GetTrackedBuffBars()
    local srcBar = srcTbb and srcTbb.bars and srcTbb.bars[srcIdx]
    local broadcastKey = ns.TBBBroadcastKey(srcBar)
    if not broadcastKey then return 0 end

    local sp = ns.GetActiveSpecProfiles and ns.GetActiveSpecProfiles()
    if not sp then return 0 end

    local function Matches(b)
        -- Track types must match: a broadcast buff bar for spell X must NEVER delete a cooldown-tracking bar for the same spell.
        if (b.trackType or "buff") ~= (srcBar.trackType or "buff") then
            return false
        end
        -- Same broadcast identity only: another spec's Blizzard CDM bar for this spell must survive.
        return ns.TBBBroadcastKey(b) == broadcastKey
    end

    local removed = 0
    local numSpecs = (not EllesmereUI.IS_FOREVER) and GetNumSpecializations and GetNumSpecializations() or 0
    for i = 1, numSpecs do
        local specID = C_SpecializationInfo.GetSpecializationInfo(i)
        if specID then
            local specKey = tostring(specID)
            if specKey ~= activeKey then
                local prof = sp[specKey]
                local tbb = prof and prof.trackedBuffBars
                if tbb and tbb.bars and #tbb.bars > 0 then
                    -- Rebuild excluding matches, re-keying positions so compacted indices and
                    -- tbbPositions stay aligned (plain table.remove would strand stale indices).
                    local oldPos = prof.tbbPositions or {}
                    local places = GroupPlaces(tbb, oldPos)
                    local newBars, newPos = {}, {}
                    local gone = {}
                    for j, b in ipairs(tbb.bars) do
                        if Matches(b) then
                            gone[#gone + 1] = j
                        else
                            newBars[#newBars + 1] = b
                            local p = oldPos[tostring(j)]
                            if p then newPos[tostring(#newBars)] = p end
                        end
                    end
                    if gone[1] then
                        ns.RekeyTBBLinksOf(specKey, gone, #tbb.bars, broadcastKey)
                        tbb.bars = newBars
                        prof.tbbPositions = newPos
                        KeepGroupPlaces(tbb, newPos, places)
                        if tbb.selectedBar and tbb.selectedBar > #newBars then
                            tbb.selectedBar = math.max(1, #newBars)
                        end
                        removed = removed + 1
                    end
                end
            end
        end
    end

    -- Clear the broadcast flag so the button flips back to "Add...".
    local set = ns.GetActiveTBBBroadcastSet and ns.GetActiveTBBBroadcastSet()
    if set then set[broadcastKey] = nil end

    return removed
end

I.AddTrackedBuffBarCore = AddTrackedBuffBarCore
I.broken = false
