if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if EllesmereUI and EllesmereUI.IS_FOREVER then return end -- WoW Forever: no talent trees; the Loadout Manager keeps its spec groups
------------------------------------------------------------------------------- -- eui-style: allow comment-budget (file header below the client gate)
--  EUI_AuraBuffReminders_TalentBuilds.lua  --  Talent Builds engine
--  Saves talent export strings with tags, account-wide in
--  EllesmereUIDB.talentBuilds, and applies one by staging it on the active
--  config and committing it into the "EllesmereUI" saved loadout this file
--  owns per spec, so a build never overwrites one of the player's own
--  Blizzard loadouts and the number of builds is not capped by theirs.
--  The string format is Blizzard's, read through its own
--  ClassTalentImportExportMixin (Blizzard_PlayerSpells): a client change to
--  the format or to a tree reaches this file with no edit here.
--  The Loadout Manager (EUI_AuraBuffReminders_Loadouts.lua) and its tab use
--  it through ns.TalentBuilds, which stays nil on WoW Forever.
-------------------------------------------------------------------------------
local _, ns = ...
local TB = {}
ns.TalentBuilds = TB

local SLOT_NAME = "EllesmereUI"   -- the saved loadout this module owns, one per spec
TB.SLOT_NAME = SLOT_NAME
local COMMIT_TIMEOUT = 10         -- seconds; Blizzard's own backup is 6
local COMMIT_SPELL = Constants.TraitConsts.COMMIT_COMBAT_TRAIT_CONFIG_CHANGES_SPELL_ID
local EMPTY = {}

local function AC() return EllesmereUI.HexColor(EllesmereUI.GetAccentColor()) end
local function Print(msg) EllesmereUI.Print(AC() .. EllesmereUI.L("Talent Builds") .. ":|r", msg) end
TB.Print = Print
-- A click's result: success in chat, a refusal or failure in a popup, where it is not missed.
local function Tell(ok, msg)
    if not msg then return end
    if ok then return Print(msg) end
    EllesmereUI:ShowConfirmPopup({ title = "Talent Builds", message = msg, confirmText = "OK", hideCancel = true })
end
TB.Tell = Tell

-------------------------------------------------------------------------------
--  Store: { builds = { { name, specID, str, picks, tags = { ... }, remind } } }.
--  A build's specID and string mean the same on every character, so any
--  character of the class sees it and can apply it.
-------------------------------------------------------------------------------
local function Store()
    local s = EllesmereUIDB.talentBuilds
    if type(s) ~= "table" then s = {}; EllesmereUIDB.talentBuilds = s end
    if type(s.builds) ~= "table" then s.builds = {} end
    return s
end

-- The saved builds, read only: no key is made until a build is saved.
local function Saved()
    local s = EllesmereUIDB.talentBuilds
    return type(s) == "table" and type(s.builds) == "table" and s.builds or EMPTY
end

local function CurrentSpecID() return PlayerUtil.GetCurrentSpecID() end
TB.CurrentSpecID = CurrentSpecID

-- The Loadout Manager's switch: while it is off, nothing here watches talents.
local function LMOn() return ns.Loadouts ~= nil and ns.Loadouts.DB().enabled and true or false end

-- This spec's builds, in saved order.
function TB.BuildsFor(specID)
    local out = {}
    for _, b in ipairs(Saved()) do
        if b.specID == specID then out[#out + 1] = b end
    end
    return out
end

-------------------------------------------------------------------------------
--  Codec: Blizzard's mixin on a table of our own (its stream methods need no
--  frame). Its ImportLoadout and ViewLoadout are not used: they raise
--  StaticPopups.
-------------------------------------------------------------------------------
local codec
local function Codec()
    if not codec then
        if not ClassTalentImportExportMixin then C_AddOns.LoadAddOn("Blizzard_PlayerSpells") end
        if ClassTalentImportExportMixin then codec = CreateFromMixins(ClassTalentImportExportMixin) end
    end
    return codec
end

-- A string's header: specID, treeHash, and the stream left at the talents;
-- or nil and Blizzard's own error text.
local function ReadHeader(str)
    local c = Codec()
    if not c then return nil, LOADOUT_ERROR_IMPORT_FAILED end
    if type(str) ~= "string" or str == "" then return nil, LOADOUT_ERROR_BAD_STRING end
    local stream = ExportUtil.MakeImportDataStream(str)
    local ok, valid, version, specID, treeHash = pcall(c.ReadLoadoutHeader, c, stream)
    if not (ok and valid) then return nil, LOADOUT_ERROR_BAD_STRING end
    if version ~= C_Traits.GetLoadoutSerializationVersion() then
        return nil, LOADOUT_ERROR_SERIALIZATION_VERSION_MISMATCH
    end
    return specID, treeHash, stream
end

-- The build's specID, or nil and an error text.
function TB.SpecOf(str) return (ReadHeader(str)) end

-- True once a patch changed the tree under a string that carries a hash. A
-- string with an empty hash (build sites write those) cannot be checked
-- until Stamp gives it one.
function TB.Outdated(str)
    local specID, treeHash = ReadHeader(str)
    local treeID = specID and C_ClassTalents.GetTraitTreeForSpec(specID)
    if not treeID then return false end
    local c = Codec()
    return not c:IsHashEmpty(treeHash) and not c:HashEquals(treeHash, C_Traits.GetTreeHash(treeID))
end

-- str with an empty tree hash given the live tree's; any other str as it is.
-- Only for a string read as the live tree: then a patch makes it Outdated.
local HEADER_BITS = 8 + 16 + 128 -- ReadLoadoutHeader's: version, specID, hash
local function Stamp(str)
    local specID, treeHash, stream = ReadHeader(str)
    local treeID = specID and C_ClassTalents.GetTraitTreeForSpec(specID)
    local c = Codec()
    if not (c and treeID and c:IsHashEmpty(treeHash)) then return str end
    local out = ExportUtil.MakeExportDataStream()
    c:WriteLoadoutHeader(out, C_Traits.GetLoadoutSerializationVersion(), specID, C_Traits.GetTreeHash(treeID))
    -- The talents after the header, bit for bit.
    local left = stream:GetNumberOfBits() - HEADER_BITS
    while left > 0 do
        local w = math.min(6, left)
        out:AddValue(w, stream:ExtractValue(w))
        left = left - w
    end
    return out:GetExportString()
end

-- A string's talents as Blizzard's ImportLoadoutEntryInfo list, read against
-- configID: entries, specID, treeID; or nil and an error text.
local function Entries(str, configID)
    local specID, treeHash, stream = ReadHeader(str)
    if not specID then return nil, treeHash end
    local treeID = C_ClassTalents.GetTraitTreeForSpec(specID)
    if not treeID then return nil, LOADOUT_ERROR_BAD_STRING end
    local c = Codec()
    local ok, entries = pcall(function()
        return c:ConvertToImportLoadoutEntryInfo(configID, treeID, c:ReadLoadoutContent(stream, treeID))
    end)
    if not ok or type(entries) ~= "table" then return nil, LOADOUT_ERROR_BAD_STRING end
    return entries, specID, treeID
end

-- Loads a string into the view config Blizzard uses for talent links (any
-- class, any spec): its configID, specID and treeID; or nil and an error text.
-- shortcut: the one view config is Blizzard's too, so this replaces a talent link
-- the Talents window is showing; a second view config would need a client API.
function TB.LoadView(str)
    local specID, err = ReadHeader(str)
    if not specID then return nil, err end
    local configID = Constants.TraitConsts.VIEW_TRAIT_CONFIG_ID
    C_ClassTalents.InitializeViewLoadout(specID, GetMaxLevelForPlayerExpansion())
    local entries, _, treeID = Entries(str, configID)
    if not entries then return nil, LOADOUT_ERROR_BAD_STRING end
    if not C_ClassTalents.ViewLoadout(entries, str) then return nil, LOADOUT_ERROR_IMPORT_FAILED end
    return configID, specID, treeID
end

-- What a string asks of the tree, read against configID:
-- { [nodeID] = { r = ranks to buy, e = entryID to pick } }, specID, treeID;
-- or nil and an error text.
local function Read(str, configID)
    local entries, specID, treeID = Entries(str, configID)
    if not entries then return nil, specID end

    -- A tiered node comes as one entry per tier: its ranks add up.
    local want = {}
    for _, e in ipairs(entries) do
        local r = e.ranksPurchased or 0
        if r > 0 then
            local w = want[e.nodeID]
            if w then w.r = w.r + r else want[e.nodeID] = { r = r, e = e.selectionEntryID } end
        end
    end

    -- The hero tree is the one the build's hero talents sit in: a string can
    -- carry its choice node as granted, which records no pick.
    local subs, picks = {}, {}
    for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or EMPTY) do
        local info = C_Traits.GetNodeInfo(configID, nodeID)
        if info then
            if want[nodeID] and info.subTreeID then subs[info.subTreeID] = true end
            if info.type == Enum.TraitNodeType.SubTreeSelection then picks[nodeID] = info end
        end
    end
    for nodeID, info in pairs(picks) do
        for _, entryID in ipairs(info.entryIDs or EMPTY) do
            local entry = C_Traits.GetEntryInfo(configID, entryID)
            if entry and entry.subTreeID and subs[entry.subTreeID] then
                local w = want[nodeID] or { r = 0 }
                w.e = entryID
                want[nodeID] = w
            end
        end
    end
    return want, specID, treeID
end

local function PickedEntry(info)
    return info.activeEntry and info.activeEntry.entryID
end

-- True when the active talents are the build's (staged picks count).
function TB.Matches(str)
    local configID = C_ClassTalents.GetActiveConfigID()
    if not configID then return false end
    local want, specID, treeID = Read(str, configID)
    if not want or specID ~= CurrentSpecID() then return false end
    local SUBTREE, SELECTION = Enum.TraitNodeType.SubTreeSelection, Enum.TraitNodeType.Selection
    for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or EMPTY) do
        local info = C_Traits.GetNodeInfo(configID, nodeID)
        local w = want[nodeID]
        if info then
            if info.type == SUBTREE then
                if w and w.e and PickedEntry(info) ~= w.e then return false end
            else
                if (info.ranksPurchased or 0) ~= (w and w.r or 0) then return false end
                if w and w.e and info.type == SELECTION and PickedEntry(info) ~= w.e then return false end
            end
        end
    end
    return true
end

-------------------------------------------------------------------------------
--  Staging. Gates and edges need earlier picks bought first, and the string's
--  node order is not purchase order, so each pass buys what it can and the
--  passes go on until one buys nothing. Each node is brought up to its
--  target, so a pass that fails halfway through a node resumes there.
-------------------------------------------------------------------------------
local function StageNode(configID, nodeID, w)
    local info = C_Traits.GetNodeInfo(configID, nodeID)
    if not info then return false end
    local choice = info.type == Enum.TraitNodeType.Selection or info.type == Enum.TraitNodeType.SubTreeSelection
    if choice and w.e and (PickedEntry(info) ~= w.e or (info.ranksPurchased or 0) == 0) then
        if not C_Traits.SetSelection(configID, nodeID, w.e) then return false end
        info = C_Traits.GetNodeInfo(configID, nodeID)
    end
    for _ = (info.ranksPurchased or 0) + 1, w.r do
        if not C_Traits.PurchaseRank(configID, nodeID) then return false end
    end
    return true
end

-- How many nodes could not be bought (0: all of them) and how many were
-- asked for, or nil if the reset failed.
local function Stage(configID, treeID, want)
    if not C_Traits.ResetTree(configID, treeID) then return nil end
    local todo, row = {}, {}
    for nodeID in pairs(want) do
        local info = C_Traits.GetNodeInfo(configID, nodeID)
        todo[#todo + 1], row[nodeID] = nodeID, info and info.posY or 0
    end
    -- Top rows first, as a character levels: one short of points keeps the early talents.
    table.sort(todo, function(a, b) return row[a] < row[b] end)
    local total = #todo
    while #todo > 0 do
        local left = {}
        for _, nodeID in ipairs(todo) do
            if not StageNode(configID, nodeID, want[nodeID]) then left[#left + 1] = nodeID end
        end
        if #left == #todo then return #left, total end
        todo = left
    end
    return 0, total
end

-------------------------------------------------------------------------------
--  Export
-------------------------------------------------------------------------------
-- The active talents (staged picks included) as an export string.
-- configID: a saved loadout of the current spec to export instead (read without loading it).
function TB.ExportActive(configID)
    local c = Codec()
    configID = configID or C_ClassTalents.GetActiveConfigID()
    local specID = CurrentSpecID()
    local treeID = specID and C_ClassTalents.GetTraitTreeForSpec(specID)
    if not (c and configID and treeID) then return nil end
    local stream = ExportUtil.MakeExportDataStream()
    c:WriteLoadoutHeader(stream, C_Traits.GetLoadoutSerializationVersion(), specID, C_Traits.GetTreeHash(treeID))
    -- Blizzard's writer raises on a choice node with no valid entry.
    if not pcall(c.WriteLoadoutContent, c, stream, configID, treeID) then return nil end
    return stream:GetExportString()
end

-------------------------------------------------------------------------------
--  Builds
-------------------------------------------------------------------------------
local function SpecName(specID)
    local _, name = GetSpecializationInfoByID(specID)
    return name or tostring(specID)
end
TB.SpecName = SpecName

-- Saves a string as a new build: the build, or nil and an error text.
local function SameWant(a, b)
    for nodeID, w in pairs(a) do
        local o = b[nodeID]
        if not (o and o.r == w.r and o.e == w.e) then return false end
    end
    for nodeID in pairs(b) do
        if not a[nodeID] then return false end
    end
    return true
end

-- The build of str's spec, other than except, with the same talents; or nil.
-- Another spec's strings compare as text: reading one needs its spec's tree.
function TB.Duplicate(str, except)
    local specID = ReadHeader(str)
    if not specID then return nil end
    local configID = C_ClassTalents.GetActiveConfigID()
    local mine = specID == CurrentSpecID() and configID and Read(str, configID)
    for _, b in ipairs(TB.BuildsFor(specID)) do
        if b ~= except then
            if b.str == str then return b end
            local theirs = mine and Read(b.str, configID)
            if theirs and SameWant(mine, theirs) then return b end
        end
    end
end

local function DuplicateText(build)
    return EllesmereUI.Lf("These talents are already saved as %s.", build.name)
end

-- Sets a build's string and its picks ({ [nodeID] = { r, e } }, Read's
-- shape). A patch to the tree makes the string unreadable but leaves node IDs
-- in place, so TB.Heal rebuilds the string from the picks. Read against the
-- live tree only: another spec's picks wait until it is active (the sweep below).
local function SetStr(build, str)
    local configID = build.specID == CurrentSpecID() and C_ClassTalents.GetActiveConfigID()
    build.picks = configID and not TB.Outdated(str) and (Read(str, configID)) or nil
    build.str = build.picks and Stamp(str) or str
end

function TB.Import(str, name)
    str = type(str) == "string" and str:match("^%s*(.-)%s*$") or ""
    local specID, err = ReadHeader(str)
    if not specID then return nil, err end
    if not C_ClassTalents.GetTraitTreeForSpec(specID) then return nil, LOADOUT_ERROR_BAD_STRING end
    local dup = TB.Duplicate(str)
    if dup then return nil, DuplicateText(dup) end
    name = type(name) == "string" and name:match("^%s*(.-)%s*$") or ""
    if name == "" then name = EllesmereUI.Lf("%s build %d", SpecName(specID), #TB.BuildsFor(specID) + 1) end
    local store = Store()
    -- The Loadout Manager points at a build by this id: list positions move.
    store.nextID = (store.nextID or 0) + 1
    local build = { id = store.nextID, name = name, specID = specID, tags = {} }
    SetStr(build, str)
    store.builds[#store.builds + 1] = build
    TB.Watch()
    return build
end

-- Copies this spec's Blizzard loadouts, all but the EllesmereUI one, into
-- builds under their own names, and leaves the loadouts in place. Talents
-- already saved as a build are skipped. The result goes to a pop-up.
function TB.ImportBlizzard()
    local specID = CurrentSpecID()
    local activeID = C_ClassTalents.GetActiveConfigID()
    local saved, dups, bad = 0, 0, 0
    for _, configID in ipairs(specID and C_ClassTalents.GetConfigIDsBySpecID(specID) or EMPTY) do
        local info = C_Traits.GetConfigInfo(configID)
        if info and info.name ~= SLOT_NAME then
            local str = TB.ExportActive(configID)
            -- A loadout the client has not filled in yet reads as no talents at all.
            local want = str and activeID and Read(str, activeID)
            if not (want and next(want)) then
                bad = bad + 1
            elseif TB.Duplicate(str) then
                dups = dups + 1
            elseif TB.Import(str, info.name) then
                saved = saved + 1
            else
                bad = bad + 1
            end
        end
    end
    local msg = EllesmereUI.Lf("Copied %1$d Blizzard loadouts into builds; %2$d were already saved.", saved, dups)
    if saved + dups + bad == 0 then msg = EllesmereUI.L("This spec has no Blizzard loadouts to copy.") end
    if bad > 0 then msg = msg .. "\n\n" .. EllesmereUI.Lf("%d could not be read and were skipped.", bad) end
    -- A pop-up either way: deleting the originals is the user's call, so the advice must not be missed.
    if saved + dups > 0 then
        msg = msg .. "\n\n" .. EllesmereUI.L("For the smoothest applies, delete the copied loadouts in the Talents window. While Blizzard's dropdown shows another loadout, applying a build takes two talent changes instead of one. A loadout with its own action bars loses them when deleted, and Loadout Manager entries using it need a build instead.")
    end
    EllesmereUI:ShowConfirmPopup({ title = "Talent Builds", message = msg, confirmText = "OK", hideCancel = true })
    return saved
end

function TB.ByID(id)
    for _, b in ipairs(Saved()) do
        if b.id == id then return b end
    end
end

function TB.Delete(build)
    local builds = Saved()
    for i = #builds, 1, -1 do
        if builds[i] == build then table.remove(builds, i) end
    end
    TB.Watch()
end

-- Gives a build edited talents, unless another build already has them (said in a popup).
function TB.Update(build, str)
    local dup = TB.Duplicate(str, build)
    if dup then
        Tell(false, DuplicateText(dup))
        return false
    end
    SetStr(build, str)
    return true
end

-------------------------------------------------------------------------------
--  Apply: one at a time. Its events are registered only while it runs.
-------------------------------------------------------------------------------
local pending
local exporter = CreateFrame("Frame") -- TB.ExportToBlizzard's wait, below; an apply ends it
local events = CreateFrame("Frame")

-- Ends the apply: the result goes to the caller's onDone(ok, msg, again), else
-- to Tell. again: the commit was cut short (an interrupt, a refusal, no answer)
-- rather than a build that cannot be applied, so trying again may work.
local function Finish(msg, ok, again)
    local onDone = pending and pending.onDone
    if pending and pending.timer then pending.timer:Cancel() end
    if pending and pending.warned and ns.TalentWarning then ns.TalentWarning(nil) end
    pending = nil
    events:UnregisterAllEvents()
    if onDone then onDone(ok == true, msg, again) else Tell(ok == true, msg) end
end

local function Fail(msg, again)
    C_Traits.RollbackConfig(C_ClassTalents.GetActiveConfigID())
    if pending and (pending.phase == "commit" or pending.phase == "load" or pending.phase == "switch") then
        C_ClassTalents.UpdateLastSelectedSavedConfigID(pending.specID, pending.prevLast or nil)
    end
    Finish(msg, false, again)
end

-- The reason talents cannot change now, or nil.
local function Blocker()
    if InCombatLockdown() then return ERR_NOT_IN_COMBAT end
    local canEdit, err = C_ClassTalents.CanEditTalents()
    if not canEdit then return (err and err ~= "") and err or EllesmereUI.L("Talents cannot be changed right now.") end
end

-- Stages a build of the current spec on the live tree without committing it
-- (the editor's start): the active configID, treeID and how many talents were
-- left out, or nil and an error text. partial: stage what this character can
-- learn (Preview); the editor needs all of it, or an edit saves a cut build.
function TB.Stage(str, partial)
    -- Staged picks would stall an apply's commit (it waits for none to be left).
    if pending then return nil, EllesmereUI.L("A build is already being applied.") end
    local block = Blocker()
    if block then return nil, block end
    if C_ClassTalents.GetStarterBuildActive() then
        return nil, EllesmereUI.L("Switch off the Starter Build in the Talents window first.")
    end
    local configID = C_ClassTalents.GetActiveConfigID()
    local want, specID, treeID = Read(str, configID)
    if not want then return nil, specID end
    if specID ~= CurrentSpecID() then return nil, LOADOUT_ERROR_WRONG_SPEC end
    local left, total = Stage(configID, treeID, want)
    if left ~= 0 and not (partial and left and left < total) then
        C_Traits.RollbackConfig(configID)
        return nil, left and EllesmereUI.Lf("%d talents of this build cannot be learned: a talent or the points they need are missing.", left) or LOADOUT_ERROR_IMPORT_FAILED
    end
    return configID, treeID, left
end

-- Drops every staged change on the live tree.
function TB.Rollback() C_Traits.RollbackConfig(C_ClassTalents.GetActiveConfigID()) end

-- A build whose tree a patch changed, rebuilt from its picks: staged on the
-- live tree, exported, rolled back. True once its string reads. Not while you
-- have unapplied talents, which the staging would drop, nor below max level,
-- where talents short of points would read as removed and be cut from it.
function TB.Heal(build)
    if not TB.Outdated(build.str) then return true end
    local configID = C_ClassTalents.GetActiveConfigID()
    local treeID = C_ClassTalents.GetTraitTreeForSpec(build.specID)
    if not (build.picks and configID and treeID and build.specID == CurrentSpecID()) or pending or Blocker()
        or C_ClassTalents.GetStarterBuildActive() or C_Traits.ConfigHasStagedChanges(configID)
        or UnitLevel("player") < GetMaxLevelForPlayerExpansion() then
        return false
    end
    local left, total = Stage(configID, treeID, build.picks)
    -- Nothing of it could be staged: an empty export is no build.
    local str = left and (left == 0 or left < total) and TB.ExportActive()
    C_Traits.RollbackConfig(configID)
    if not str then return false end
    SetStr(build, str)
    if left > 0 then
        Print(EllesmereUI.Lf("A patch removed %2$d talents of %1$s. Check it before you use it.", build.name, left))
    end
    EventRegistry:TriggerEvent("EllesmereUI.TalentBuilds.Changed")
    return true
end

-- This character's record of its EllesmereUI loadout per spec:
-- CharData("talentBuilds")[specID] = { id = buildID, str = that build's string
-- when the slot last took it, got = the part it took when short of points }.
local function Held(specID)
    local v = (EllesmereUI.CharData("talentBuilds") or EMPTY)[specID]
    if type(v) == "table" then return TB.ByID(v.id), v.str, v.got end
end
TB.Held = Held

local function Hold(specID, build, got)
    EllesmereUI.CharData("talentBuilds", true)[specID] = { id = build.id, str = build.str, got = got }
end

-- True when the active talents are the build's, or the part of it this
-- character had the points for when it was applied. A level-up does not
-- change that: applying it again spends the new points.
function TB.Holds(build)
    if TB.Matches(build.str) then return true end
    local held, seen, got = Held(build.specID)
    return held == build and seen == build.str and got ~= nil and TB.Matches(got)
end

local function AppliedText(p)
    if not p.left then return EllesmereUI.Lf("Applied %s.", p.name) end
    return EllesmereUI.Lf("Applied %1$s, except %2$d talents this character does not have the points for yet.", p.name, p.left)
end

local function FindSlot(specID)
    for _, configID in ipairs(C_ClassTalents.GetConfigIDsBySpecID(specID) or EMPTY) do
        local info = C_Traits.GetConfigInfo(configID)
        if info and info.name == SLOT_NAME then return configID end
    end
end

local Commit -- below; a deadline can fall back to it

-- Each cast gets its own deadline: a load that falls back to a commit casts twice.
local function Deadline(p)
    if p.timer then p.timer:Cancel() end
    p.timer = C_Timer.NewTimer(COMMIT_TIMEOUT, function()
        if pending ~= p then return end
        -- A load that never cast found nothing to load (or was refused): save into the slot instead.
        if (p.phase == "load" or p.phase == "switch") and not p.cast then return Commit() end
        Fail(EllesmereUI.Lf("%s could not be applied: the change took too long.", p.name), true)
    end)
end

-- Blizzard makes a loadout the last selected before it loads or commits into
-- it, from client code; so do we.
local function Select(p)
    if not p.prevLast then p.prevLast = C_ClassTalents.GetLastSelectedSavedConfigID(p.specID) or false end
    C_ClassTalents.UpdateLastSelectedSavedConfigID(p.specID, p.slotID)
end

function Commit()
    local p = pending
    -- A spec change landed since the apply began: this tree is not the build's.
    if CurrentSpecID() ~= p.specID then return Fail(EllesmereUI.Lf("%s is a build for %s.", p.name, SpecName(p.specID))) end
    Deadline(p)
    p.cast = nil
    local configID = C_ClassTalents.GetActiveConfigID()
    local want, specID, treeID = Read(p.str, configID)
    if not want then return Finish(specID) end
    local left, total = Stage(configID, treeID, want)
    -- Short of points, what can be learned is applied, as Blizzard loads a loadout.
    if not left or (left > 0 and left == total) then
        return Fail(left and EllesmereUI.Lf("%d talents of %s could not be learned.", left, p.name) or LOADOUT_ERROR_IMPORT_FAILED)
    end
    p.left = left > 0 and left or nil
    -- Already committed (only unapplied picks of your own differed): nothing to save.
    if not C_Traits.ConfigHasStagedChanges(configID) then
        if not p.left then return Finish(EllesmereUI.Lf("%s is already your build.", p.name), true) end
        Hold(p.specID, p, TB.ExportActive())
        return Finish(AppliedText(p), true)
    end
    p.phase = "commit"
    Select(p)
    if not C_ClassTalents.CommitConfig(p.slotID) then return Fail(EllesmereUI.Lf("%s could not be applied: the game refused the change.", p.name)) end
end

-- The slot last took this build (the sync keeps the two in step), and saving
-- talents into a loadout that already holds them fails: switch to it instead,
-- as Blizzard's dropdown does. A slot that turns out to differ is saved into.
-- SwitchToLoadoutByIndex is refused while these add-on restrictions hold (the
-- Loadout Manager waits out the same ones before SwitchToLoadoutByName).
local SWITCH_RESTRICTIONS = { "ChallengeMode", "PvPMatch", "Encounter", "Combat" }

-- The slot's dropdown index while Blizzard's loader can take it, else nil.
-- The index is into the loader's own list, which refreshes only while the
-- window is shown: a slot made while it was hidden is not in it yet.
local function SwitchIndex(slotID)
    local tf = PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame
    if not (tf and tf.variablesLoaded and tf.configIDs) then return nil end
    for _, kind in ipairs(SWITCH_RESTRICTIONS) do
        local r = Enum.AddOnRestrictionType[kind]
        if r and C_RestrictedActions.IsAddOnRestrictionActive(r) then return nil end
    end
    for i, configID in ipairs(tf.configIDs) do
        if configID == slotID then return i end
    end
end

-- The slot holds another build: when the dropdown shows some other loadout,
-- switch to the slot first (a cast that moves the dropdown), then save into it.
-- Not when the slot's build is already live: that switch casts nothing and
-- moves nothing, so the commit goes ahead alone and the panel's warning covers it.
local function SwitchFirst(p)
    local tf = PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame
    local held = Held(p.specID)
    if not (held and tf and tf.LoadSystem) or tf.LoadSystem:GetSelectionID() == p.slotID or TB.Matches(held.str) then return false end
    local index = SwitchIndex(p.slotID)
    if not index then return false end
    p.phase = "switch"
    Select(p)
    if not pcall(C_ClassTalents.SwitchToLoadoutByIndex, index) then return false end
    -- The Loadout Manager's DON'T MOVE panel, held up across both casts.
    if ns.TalentWarning then
        p.warned = true
        ns.TalentWarning(EllesmereUI.Lf("Step 1 of 2: switching to the %s loadout.", SLOT_NAME))
    end
    return true
end

local function Load()
    local p = pending
    p.phase = "load"
    Select(p)
    -- Blizzard's own switch: a client event runs the Talents window's loader,
    -- whose commit selects the slot in its dropdown when the cast lands (a
    -- LoadConfig of ours never moves it). It refuses only by printing, which
    -- the deadline covers.
    local index = SwitchIndex(p.slotID)
    if index and pcall(C_ClassTalents.SwitchToLoadoutByIndex, index) then return end
    local result = C_ClassTalents.LoadConfig(p.slotID, true)
    if result ~= Enum.LoadConfigResult.LoadInProgress then return Commit() end
end

events:SetScript("OnEvent", function(_, event, a1, a2, a3)
    local p = pending
    if not p or issecretvalue(a1) or issecretvalue(a2) or issecretvalue(a3) then return end
    if event == "TRAIT_CONFIG_CREATED" then
        if p.phase == "slot" and a1 and a1.name == SLOT_NAME and a1.type == Enum.TraitConfigType.Combat then
            p.slotID = a1.ID
            p.phase = "populate"
            -- A new loadout copies the active one and may fill in a moment later.
            if C_ClassTalents.IsConfigPopulated(a1.ID) then Commit() end
        end
    elseif event == "TRAIT_CONFIG_UPDATED" then
        if p.phase == "populate" and a1 == p.slotID then
            Commit()
        elseif (p.phase == "commit" or p.phase == "load" or p.phase == "switch") and a1 == C_ClassTalents.GetActiveConfigID()
            and not C_Traits.ConfigHasStagedChanges(a1) then
            if p.phase == "switch" then
                -- On the slot now: a failure from here leaves it selected. Let
                -- Blizzard's frame finish its own update before the next commit.
                p.phase, p.prevLast, p.cast = "switched", p.slotID, nil
                if p.warned then ns.TalentWarning(EllesmereUI.Lf("Step 2 of 2: saving %s into it.", p.name)) end
                return C_Timer.After(0, function() if pending == p then Commit() end end)
            end
            if p.phase == "load" and not TB.Matches(p.str) then return Commit() end
            Hold(p.specID, p, p.left and TB.ExportActive()) -- id, the string applied, and the part taken
            Finish(AppliedText(p), true)
        end
    elseif event == "CONFIG_COMMIT_FAILED" then
        Fail(EllesmereUI.Lf("%s could not be applied: the game refused the change.", p.name), true)
    elseif a3 ~= COMMIT_SPELL then
        return
    elseif event == "UNIT_SPELLCAST_START" then
        if (p.phase == "commit" or p.phase == "load" or p.phase == "switch") and not p.cast then p.cast = a2 end
    elseif a2 == p.cast then -- UNIT_SPELLCAST_INTERRUPTED / FAILED of this commit, not another refused one
        Fail(EllesmereUI.Lf("%s could not be applied: the talent change was interrupted.", p.name), true)
    end
end)

local function Start(build, specID, slotID, onDone)
    exporter:UnregisterAllEvents()
    pending = { id = build.id, str = build.str, name = build.name, specID = specID, slotID = slotID, onDone = onDone }
    local p = pending
    Deadline(p)
    events:RegisterEvent("TRAIT_CONFIG_UPDATED")
    events:RegisterEvent("CONFIG_COMMIT_FAILED")
    events:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
    events:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
    events:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
    if slotID and Held(specID) == build then return Load() end
    if slotID then return SwitchFirst(p) or Commit() end
    p.phase = "slot"
    events:RegisterEvent("TRAIT_CONFIG_CREATED")
    if not C_ClassTalents.RequestNewConfig(SLOT_NAME) then Finish(LOADOUT_ERROR_IMPORT_FAILED) end
end

-- Applies a build of the current spec. A click passes no onDone: the result
-- goes to Tell, and a loss of unsaved talents is confirmed first. The Loadout
-- Manager's automation passes onDone(ok, msg) and gets the result instead,
-- with no prompt (its own Ask Before Swap is the prompt). confirmed: the
-- prompt was answered, and every check runs again.
function TB.Apply(build, onDone, confirmed)
    local function Done(ok, msg)
        if onDone then onDone(ok, msg) else Tell(ok, msg) end
    end
    if pending then return Done(false, EllesmereUI.L("A build is already being applied.")) end
    local block = Blocker()
    if block then return Done(false, block) end
    local specID = CurrentSpecID()
    local buildSpec, err = ReadHeader(build.str)
    if not buildSpec then return Done(false, err) end
    if buildSpec ~= specID then
        return Done(false, EllesmereUI.Lf("%s is a build for %s.", build.name, SpecName(buildSpec)))
    end
    local outdated = TB.Outdated(build.str)
    local outdatedText = EllesmereUI.Lf("%s was made before a patch changed this talent tree. Import it again.", build.name)
    if outdated and not build.picks then return Done(false, outdatedText) end
    -- Matches counts unapplied picks: a preview of this build still needs its commit.
    local activeID = C_ClassTalents.GetActiveConfigID()
    local staged = activeID and C_Traits.ConfigHasStagedChanges(activeID)
    local matches = not outdated and TB.Matches(build.str)
    if matches and not staged then return Done(true, EllesmereUI.Lf("%s is already your build.", build.name)) end
    -- The Starter Build drives the tree itself; leaving it resets staged picks.
    if C_ClassTalents.GetStarterBuildActive() then
        return Done(false, EllesmereUI.L("Switch off the Starter Build in the Talents window first."))
    end

    local slotID = FindSlot(specID)
    if not slotID and not C_ClassTalents.CanCreateNewConfig() then
        local msg = EllesmereUI.Lf("Talent Builds applies builds into a talent loadout of its own, named %s, and you have no free loadout slot for it. Delete a loadout in the Talents window, then apply again.", SLOT_NAME)
        return Done(false, msg)
    end

    local function Go()
        -- Rebuilt from its picks first; unapplied picks are given up by now (the
        -- prompt below, or the Loadout Manager waits them out).
        if outdated then
            TB.Rollback()
            if not TB.Heal(build) then return Done(false, outdatedText) end
            -- Readable now, and it may be the build in use: a load would cast nothing and wait out the deadline.
            if TB.Matches(build.str) then return Done(true, EllesmereUI.Lf("%s is already your build.", build.name)) end
        end
        Start(build, specID, FindSlot(specID), onDone)
    end

    -- With no saved loadout selected the build in use lives only in the
    -- active config, and unapplied picks live only there too: both are lost.
    -- A preview of this build is not lost: it is what gets applied.
    local unsaved = C_ClassTalents.GetLastSelectedSavedConfigID(specID) == nil
    local lose = staged and not matches
    if not onDone and not confirmed and (unsaved or lose) then
        return EllesmereUI:ShowConfirmPopup({
            title = "Talent Builds",
            message = (lose and EllesmereUI.L("Your unapplied talent changes will be lost.")
                or EllesmereUI.L("Your current talents are not saved in a loadout and will be replaced."))
                .. "\n\n" .. EllesmereUI.Lf("Apply %s?", build.name),
            confirmText = "Apply",
            -- Checked again: the spec, a slot or the talents may have changed while it was open.
            onConfirm = function() TB.Apply(build, nil, true) end,
        })
    end
    Go()
end

-- True while a build is being applied.
function TB.Busy() return pending ~= nil end

-------------------------------------------------------------------------------
--  Copies a build into a Blizzard loadout on this character, named as the
--  build. ImportLoadout stages the build on the active config, as Blizzard's
--  Import does before its window loads the new loadout; here that is rolled
--  back once the loadout has filled in. Not while the Talents window shows:
--  it would load the new loadout.
-------------------------------------------------------------------------------
local function TalentsShown()
    local tf = PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame
    return tf ~= nil and tf:IsVisible()
end

-- A build's loadout name: Blizzard's 30 letters (less room, cut at a whole character).
local function LoadoutName(b, room)
    local name, max = b.name, 30 - (room or 0)
    if #name > max then name = name:sub(1, max):gsub("[\192-\255][\128-\191]*$", "") end
    if name == SLOT_NAME then name = name .. " build" end -- that name is the slot's
    return name
end

-- The name a copy is made under, until Relist (below) names it LoadoutName.
local function MadeName(b) return LoadoutName(b, 1) .. "*" end

-- Blizzard's Talents window re-reads its loadout list only on config events
-- while it shows, so a loadout made while it was hidden is missing from its
-- dropdown. A rename is such an event: a copy is made under its name plus
-- "*", and renamed to its name once the window shows, one at a time as the
-- client confirms each. CharData("loadoutNames"): { [configID] = name } still to do.
local relist = CreateFrame("Frame")

local function Relist()
    local names = EllesmereUI.CharData("loadoutNames")
    if not names or InCombatLockdown() then return end
    for id, name in pairs(names) do
        local info = C_Traits.GetConfigInfo(id)
        if not info or info.name == name then
            names[id] = nil
            if relist.asked == id then relist.asked = nil end
        end
    end
    if not next(names) then return relist:UnregisterAllEvents() end
    if relist.asked or not PlayerSpellsFrame.TalentsFrame:IsVisible() then return end
    local id, name = next(names)
    -- Refused: tried again on the next config event or show.
    relist:RegisterEvent("TRAIT_CONFIG_UPDATED")
    relist:RegisterEvent("TRAIT_CONFIG_LIST_UPDATED")
    if C_ClassTalents.RenameConfig(id, name) then relist.asked = id end
end
relist:SetScript("OnEvent", Relist)
EventUtil.ContinueOnAddOnLoaded("Blizzard_PlayerSpells", function()
    PlayerSpellsFrame.TalentsFrame:HookScript("OnShow", Relist)
end)

-- The new loadout, once filled in (as Blizzard's Talents window waits before loading one).
exporter:SetScript("OnEvent", function(self, event, a1)
    if issecretvalue(a1) then return end
    if event == "TRAIT_CONFIG_CREATED" then
        -- Only the copy itself: a loadout of your own made meanwhile keeps its name.
        if not (a1 and a1.type == Enum.TraitConfigType.Combat and a1.name == self.madeName) then return end
        self.newID = a1.ID
        if not C_ClassTalents.IsConfigPopulated(a1.ID) then return end
    elseif a1 == nil or a1 ~= self.newID then
        return
    end
    self:UnregisterAllEvents()
    TB.Rollback()
    EllesmereUI.CharData("loadoutNames", true)[self.newID] = self.loadoutName
    Print(EllesmereUI.Lf("Copied %s into your Blizzard loadouts.", self.name))
end)

function TB.ExportToBlizzard(build)
    if pending then return Tell(false, EllesmereUI.L("A build is already being applied.")) end
    if exporter:IsEventRegistered("TRAIT_CONFIG_CREATED") then
        return Tell(false, EllesmereUI.L("A build is already being copied."))
    end
    if InCombatLockdown() then return Tell(false, ERR_NOT_IN_COMBAT) end
    if TalentsShown() then return Tell(false, EllesmereUI.L("Close the Talents window first: it would load the new loadout.")) end
    if build.specID ~= CurrentSpecID() then
        return Tell(false, EllesmereUI.Lf("%s is a build for %s.", build.name, SpecName(build.specID)))
    end
    local activeID = C_ClassTalents.GetActiveConfigID()
    if not activeID then return end
    if C_Traits.ConfigHasStagedChanges(activeID) then
        return Tell(false, EllesmereUI.L("Apply or undo your unapplied talent changes first."))
    end
    local name = LoadoutName(build)
    for _, configID in ipairs(C_ClassTalents.GetConfigIDsBySpecID(build.specID) or EMPTY) do
        local info = C_Traits.GetConfigInfo(configID)
        if info and (info.name == name or info.name == MadeName(build)) then
            return Tell(false, EllesmereUI.Lf("You already have a Blizzard loadout named %s.", name))
        end
    end
    if not C_ClassTalents.CanCreateNewConfig() then
        return Tell(false, EllesmereUI.L("Your Blizzard loadout slots are full. Delete one in the Talents window first."))
    end
    if not TB.Heal(build) then
        return Tell(false, EllesmereUI.Lf("%s was made before a patch changed this talent tree. Import it again.", build.name))
    end
    local entries = Entries(build.str, activeID)
    if not entries then return Tell(false, LOADOUT_ERROR_BAD_STRING) end
    exporter.newID, exporter.name, exporter.loadoutName, exporter.madeName = nil, build.name, name, MadeName(build)
    exporter:RegisterEvent("TRAIT_CONFIG_CREATED")
    exporter:RegisterEvent("TRAIT_CONFIG_UPDATED")
    -- A copy the client never confirms stops waiting, so the next one is not refused for good.
    local token = {}
    exporter.token = token
    C_Timer.After(COMMIT_TIMEOUT, function()
        if exporter.token ~= token or not exporter:IsEventRegistered("TRAIT_CONFIG_CREATED") then return end
        exporter:UnregisterAllEvents()
        TB.Rollback()
    end)
    local ok, err = C_ClassTalents.ImportLoadout(activeID, entries, exporter.madeName, build.str)
    if not ok then
        exporter:UnregisterAllEvents()
        TB.Rollback()
        Tell(false, EllesmereUI.Lf("%s could not be copied: %s", build.name, (err and err ~= "") and err or LOADOUT_ERROR_IMPORT_FAILED))
    end
end

-------------------------------------------------------------------------------
--  While the Loadout Manager is on, talents applied in Blizzard's window into
--  the EllesmereUI loadout save into the build last applied there. Only its
--  Apply counts (CommitConfig / SaveConfig), not a pick from its dropdown.
--  Not below max level, nor into a build changed since this character's slot
--  took it, or only partly learned there: those can be saved as a new build.
-------------------------------------------------------------------------------
local sync = CreateFrame("Frame")

local function Disarm()
    sync:UnregisterAllEvents()
    if sync.timer then sync.timer:Cancel() end
    sync.build, sync.timer = nil, nil
end

local function Arm(configID)
    if pending or not LMOn() or issecretvalue(configID) or UnitLevel("player") < GetMaxLevelForPlayerExpansion() then return end
    local specID = CurrentSpecID()
    local build, seen, got = Held(specID)
    if not (build and build.specID == specID and configID == FindSlot(specID)) then return end
    Disarm()
    sync.build, sync.seen, sync.got = build, seen, got
    sync.timer = C_Timer.NewTimer(COMMIT_TIMEOUT, Disarm)
    sync:RegisterEvent("TRAIT_CONFIG_UPDATED")
    sync:RegisterEvent("CONFIG_COMMIT_FAILED")
    sync:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
    sync:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
end
hooksecurefunc(C_ClassTalents, "CommitConfig", Arm)
hooksecurefunc(C_ClassTalents, "SaveConfig", Arm)

sync:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "TRAIT_CONFIG_UPDATED" then
        if C_Traits.ConfigHasStagedChanges(C_ClassTalents.GetActiveConfigID()) then return end
    elseif event ~= "CONFIG_COMMIT_FAILED" and (issecretvalue(spellID) or spellID ~= COMMIT_SPELL) then
        return
    end
    local build, seen, got = sync.build, sync.seen, sync.got
    Disarm()
    if event ~= "TRAIT_CONFIG_UPDATED" then return end
    if TB.Matches(build.str) then return Hold(build.specID, build) end
    local str = TB.ExportActive()
    if not str then return end
    local dup = TB.Duplicate(str, build)
    if dup then
        -- The loadout now holds that other build: its later edits go there.
        Hold(build.specID, dup)
        Print(EllesmereUI.Lf("These talents are your build %1$s, so %2$s is unchanged. Later changes save to %1$s.", dup.name, build.name))
        return
    end
    if got or (build.str ~= seen and build.str ~= Stamp(seen)) then
        return EllesmereUI:ShowConfirmPopup({
            title = "Talent Builds",
            message = EllesmereUI.Lf("%s was not updated: this character holds an older or partial copy of it.", build.name)
                .. "\n\n" .. EllesmereUI.L("Save these talents as a new build?"),
            confirmText = "Save",
            onConfirm = function() TB.SaveAs(str, function(new)
                Hold(new.specID, new)
                EventRegistry:TriggerEvent("EllesmereUI.TalentBuilds.Changed")
            end) end,
        })
    end
    SetStr(build, str)
    Hold(build.specID, build)
    Print(EllesmereUI.Lf("Saved your talent changes to %s.", build.name))
    EventRegistry:TriggerEvent("EllesmereUI.TalentBuilds.Changed")
end)

-- Picks for this spec's builds that have none (saved for another spec, or
-- before the client had a tree to read them on), read while their strings
-- still match the tree: once a patch changes it, it is too late. Heard only
-- while the Loadout Manager is on and a build exists (TB.Watch).
local sweep = CreateFrame("Frame")
sweep:SetScript("OnEvent", function()
    if InCombatLockdown() or pending then return end
    for _, b in ipairs(TB.BuildsFor(CurrentSpecID())) do
        if not b.picks then SetStr(b, b.str) end
    end
end)

function TB.Watch()
    if LMOn() and next(Saved()) then
        sweep:RegisterEvent("TRAIT_CONFIG_LIST_UPDATED")
        sweep:RegisterEvent("ACTIVE_COMBAT_CONFIG_CHANGED")
    else
        sweep:UnregisterAllEvents()
    end
end

-------------------------------------------------------------------------------
--  Save prompts, shared by the Loadout Manager tab and the Talents window
--  panel. onSaved(build) runs once a build is saved.
-------------------------------------------------------------------------------
-- Saves a string as a build: one that reads asks for its name first; a bad
-- one says why at once.
function TB.SaveAs(str, onSaved)
    local function Save(name)
        local build, err = TB.Import(str, name)
        if not build then
            return EllesmereUI:ShowInfoPopup({ title = "Talent Builds", content = err or LOADOUT_ERROR_IMPORT_FAILED })
        end
        -- Kept with its own spec's builds, so this spec's lists do not show it.
        if build.specID ~= CurrentSpecID() then
            Print(EllesmereUI.Lf("%1$s was saved for %2$s.", build.name, SpecName(build.specID)))
        end
        if onSaved then onSaved(build) end
    end
    -- A bad string or a duplicate says why before asking for a name.
    if not TB.SpecOf(str) or TB.Duplicate(str) then return Save() end
    EllesmereUI:ShowInputPopup({ title = "Name Build", placeholder = "Enter build name...",
        allowEmpty = true, confirmText = "Save", onConfirm = Save })
end

-- Asks for a pasted build string and saves it (TB.SaveAs).
function TB.ImportPrompt(onSaved)
    EllesmereUI:ShowImportPopup(function(str) TB.SaveAs(str, onSaved) end, EllesmereUI.L("Import Build"),
        EllesmereUI.L("Paste a talent build string below"),
        { confirmLabel = "Import", rawPaste = true, keep = "talentBuilds" })
end
