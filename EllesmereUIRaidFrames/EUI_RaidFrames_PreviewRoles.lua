if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_RaidFrames_PreviewRoles.lua
--
--  Role and class assignment of the preview slots.
--  Reads the earlier preview files through ns and ns._previewInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._previewInternals
-- EUI_RaidFrames_Preview.lua or an earlier preview file failed to load.
if not I or I.broken then return end
I.broken = true

local ipairs       = ipairs
local wipe         = wipe
local tinsert      = table.insert
local UnitName              = UnitName
local UnitClass             = UnitClass

local RF = ns._internals -- the table of the Raid Frames chain

local previewClassTokens = I.previewClassTokens

-- Shared state: one copy per file. A write goes through the Set<Name>
-- function of the table that holds its list, which hands the value to
-- every copy: db, PP and containerFrame are the Raid Frames chain's.
local db
RF.dbSetters[#RF.dbSetters + 1] = function(v) db = v end

-- Preview role assignments: 2 tanks, 4 healers, 14 DPS in a 20-man.
-- Player (slot 1) uses their real role and counts toward the total.
local previewRoles = {}  -- [slot] = "TANK"/"HEALER"/"DAMAGER"

local function BuildPreviewRoles()
    -- Clear numeric role assignments but preserve random state (underscore keys)
    for i = 1, 40 do previewRoles[i] = nil end
    wipe(previewClassTokens)

    -- Effective role: the player's spec wins over a stale assigned role
    local playerRole = EllesmereUI.UnitEffectiveRole("player")
    if playerRole ~= "TANK" and playerRole ~= "HEALER" then
        playerRole = "DAMAGER"
    end
    previewRoles[1] = playerRole
    local _, pct = UnitClass("player")
    previewClassTokens[1] = pct or "WARRIOR"

    -- EUI LEGENDS: slots 2-20 come from the permanent named roster (event
    -- winners + team) -- fixed name/class/role triples instead of the old
    -- round-robin class pools. ns._pvNames rides along through the sort.
    --
    -- The Holy Paladin problem (user design): of the four hpal Legends, TWO
    -- stay Holy Paladins and TWO re-roll to a random non-paladin DPS class
    -- (names kept). Rolled once per preview session -- the pick lives on
    -- previewRoles so it resets exactly with the other random picks.
    if not previewRoles._hpalPick then
        local hpals = {}
        for ri = 1, #ns._PV_ROSTER do
            if ns._PV_ROSTER[ri].hpal then hpals[#hpals + 1] = ri end
        end
        for i = #hpals, 2, -1 do
            local j = math.random(i)
            hpals[i], hpals[j] = hpals[j], hpals[i]
        end
        local pick = {}
        for k = 3, #hpals do
            local pool = {}
            for _, c in ipairs(ns._PV_DPS_CLASSES) do
                if c ~= "PALADIN" then pool[#pool + 1] = c end
            end
            pick[hpals[k]] = pool[math.random(#pool)]
        end
        previewRoles._hpalPick = pick
    end
    ns._pvNames = ns._pvNames or {}
    ns._pvNames[1] = nil  -- slot 1 = the player's real name
    local count = ns.PvRaidCount()
    local roster = ns._PV_ROSTER
    for i = 2, count do
        -- The roster fills a 20-man; larger sizes repeat its roles under other names.
        local ri = (i - 2) % #roster + 1
        local e = roster[ri]
        local role, class = e.role, e.class
        local reroll = previewRoles._hpalPick[ri]
        if reroll then
            role, class = "DAMAGER", reroll
        end
        previewRoles[i] = role
        previewClassTokens[i] = class
        ns._pvNames[i] = i <= #roster + 1 and e.name or ns._PV_NAMES[(i - 1) % #ns._PV_NAMES + 1]
    end

    -- Sort within each group based on sort settings
    local sortMode = db.profile.sortMode or "INDEX"
    -- Self ordering pins the player first (or last). Separated mode moves the
    -- player within each preview group; merged mode flows the whole grid in
    -- one sort, which the per-group preview approximates with the player at
    -- the first cell. showSelfFirst here means "self ordering active";
    -- selfLast picks the end.
    local selfLast = db.profile.showSelfLast
    local showSelfFirst = db.profile.showSelfFirst or db.profile.showSelfLast
    -- Same gate as the live headers: FrameSort's list wins only while it is loaded.
    local prioritizeClass = db.profile.prioritizeClass == true
        and not (sortMode == "FRAMESORT" and ns._FrameSortApi())
    previewRoles._playerSlot = 1  -- default: player is slot 1

    if sortMode == "ROLE" or showSelfFirst or prioritizeClass then
        for g = 0, count / 5 - 1 do
            local base = g * 5
            -- Build sortable list for this group
            local group = {}
            for u = 1, 5 do
                local idx = base + u
                group[u] = {
                    role = previewRoles[idx],
                    classToken = previewClassTokens[idx],
                    name = ns._pvNames and ns._pvNames[idx],
                    isPlayer = (idx == 1),
                    idx = u,
                }
            end

            if prioritizeClass then
                -- Mirror the live order (the CLASS grouping / ns._BuildRaidClassLists):
                -- role (Sort By = Role) -> class -> name; Self Position below.
                local sortByRole = (sortMode == "ROLE")
                local pName = UnitName("player") or ""
                local rolePri = {}
                for pri, role in ipairs(db.profile.roleOrder or { "TANK", "HEALER", "DAMAGER" }) do
                    rolePri[role] = pri
                end
                local classPri = {}
                for pri, c in ipairs(db.profile.classOrder or ns._GetDefaultClassOrder()) do
                    classPri[c] = pri
                end
                table.sort(group, function(a, b)
                    if sortByRole then
                        local ra, rb = rolePri[a.role] or 99, rolePri[b.role] or 99
                        if ra ~= rb then return ra < rb end
                    end
                    local ca, cb = classPri[a.classToken] or 99, classPri[b.classToken] or 99
                    if ca ~= cb then return ca < cb end
                    -- Slot 1 (the player) carries no preview name.
                    local na, nb = a.name or pName, b.name or pName
                    if na ~= nb then return na < nb end
                    return a.idx < b.idx
                end)
            elseif sortMode == "ROLE" then
                local roleOrder = db.profile.roleOrder or { "TANK", "HEALER", "DAMAGER" }
                local rolePriority = {}
                for pri, role in ipairs(roleOrder) do
                    rolePriority[role] = pri
                end
                -- Stable sort by role priority
                local tmpGroup = {}
                for pri, role in ipairs(roleOrder) do
                    for _, entry in ipairs(group) do
                        if entry.role == role then
                            tmpGroup[#tmpGroup + 1] = entry
                        end
                    end
                end
                -- Any roles not in roleOrder (shouldn't happen, but safe)
                for _, entry in ipairs(group) do
                    if not rolePriority[entry.role] then
                        tmpGroup[#tmpGroup + 1] = entry
                    end
                end
                group = tmpGroup
            end

            if showSelfFirst then
                local playerPos
                for i, entry in ipairs(group) do
                    if entry.isPlayer then playerPos = i; break end
                end
                if playerPos then
                    if selfLast and playerPos < #group then
                        local playerEntry = table.remove(group, playerPos)
                        group[#group + 1] = playerEntry
                    elseif not selfLast and playerPos > 1 then
                        local playerEntry = table.remove(group, playerPos)
                        tinsert(group, 1, playerEntry)
                    end
                end
            end

            -- Write back sorted data
            for u = 1, 5 do
                local idx = base + u
                previewRoles[idx] = group[u].role
                previewClassTokens[idx] = group[u].classToken
                if ns._pvNames then ns._pvNames[idx] = group[u].name end
                if group[u].isPlayer then
                    previewRoles._playerSlot = idx
                end
            end
        end
    end

    -- Random element picks: only randomize once per preview session.
    -- Subsequent calls (from setting changes) reuse the same values.
    if not previewRoles._randomized then
        previewRoles._randomized = true

        -- Pick a random tank for the aggro indicator
        local tanks = {}
        for i = 1, count do
            if previewRoles[i] == "TANK" then tanks[#tanks + 1] = i end
        end
        previewRoles._threatIndex = tanks[math.random(#tanks)] or 1

        -- Indicators (randomized)
        local indicators = {}
        for i = 1, 2 do indicators[#indicators + 1] = "rc_notready" end
        for i = 1, 5 do indicators[#indicators + 1] = "rc_ready" end
        for i = 1, 2 do indicators[#indicators + 1] = "rc_pending" end
        indicators[#indicators + 1] = "summon_pending"
        indicators[#indicators + 1] = "summon_accepted"
        indicators[#indicators + 1] = "summon_declined"
        indicators[#indicators + 1] = "other_phase"
        indicators[#indicators + 1] = "other_party"
        indicators[#indicators + 1] = "dead" -- plain corpse
        indicators[#indicators + 1] = "rez" -- corpse with incoming rez icon
        indicators[#indicators + 1] = "offline"
        indicators[#indicators + 1] = "afk"
        indicators[#indicators + 1] = "marker1"
        indicators[#indicators + 1] = "marker2"
        -- Shuffle
        for i = #indicators, 2, -1 do
            local j = math.random(i)
            indicators[i], indicators[j] = indicators[j], indicators[i]
        end
        previewRoles._indicators = indicators

        -- Dispel types: one of each in group 1 (slots 1-5)
        local dispelTypes = { "Magic", "Curse", "Disease", "Poison", "" }
        local dispelMap = {}
        for i, dt in ipairs(dispelTypes) do
            dispelMap[i] = dt
        end
        previewRoles._dispelMap = dispelMap
    end
end

I.BuildPreviewRoles, I.previewRoles = BuildPreviewRoles, previewRoles
I.broken = false
