if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_AuraBuffReminders_Folio.lua  --  Loadout Manager Omnium Folio runes
--  The Midnight Omnium Folio (Runes of Power) trait tree. Reads the runes
--  on now and puts saved ones back. EUI_AuraBuffReminders_Loadouts.lua
--  decides when. Retail only, since ConfigID is nil on WoW Forever.
-------------------------------------------------------------------------------
local _, ns = ...
local Folio = {}
ns.Folio = Folio

-- From RUNES_OF_POWER_SYSTEM_ID and _TREE_ID in
-- Blizzard_MidnightLandingPage.lua.
local SYSTEM_ID, TREE_ID = 48, 1186
local FALLBACK_ICON = 134400

-- A talent load sent while our commit runs fails, so this stays true until
-- the game reports the commit done.
Folio.applying = false
local commitWatch = CreateFrame("Frame")
local function CommitDone()
    Folio.applying = false
    Folio.doneAt = GetTime()
    commitWatch:UnregisterAllEvents()
end
commitWatch:SetScript("OnEvent", function(_, _, configID)
    if issecretvalue(configID) or configID ~= Folio.ConfigID() then return end
    CommitDone()
end)

-- True while handling the event of our own commit. Another frame can hear that
-- event before or after ours, so the same frame's time counts too.
function Folio.OwnCommit() return Folio.applying or Folio.doneAt == GetTime() end

local function Call(fn, ...)
    if not fn then return nil end
    local ok, a = pcall(fn, ...)
    if ok then return a end
end

-- Nil while the Folio is locked.
function Folio.ConfigID()
    if EllesmereUI.IS_FOREVER or not (C_Traits and C_PlayerInfo and LE_EXPANSION_MIDNIGHT) then return nil end
    if Call(C_PlayerInfo.IsExpansionLandingPageUnlockedForPlayer, LE_EXPANSION_MIDNIGHT) ~= true then return nil end
    local id = Call(C_Traits.GetConfigIDBySystemID, SYSTEM_ID)
    if id and id ~= 0 then return id end
end

-- { [nodeID] = { purchased, active, entries = { [entryID] = true }, posX, posY } }
function Folio.ReadNodes(configID)
    local nodes = {}
    if not configID then return nodes end
    for _, nodeID in ipairs(Call(C_Traits.GetTreeNodes, TREE_ID) or {}) do
        local info = Call(C_Traits.GetNodeInfo, configID, nodeID)
        if type(info) == "table" and info.ID and info.ID ~= 0 then
            local entries = {}
            for _, e in ipairs(info.entryIDs or {}) do entries[e] = true end
            nodes[nodeID] = {
                purchased = (info.ranksPurchased or 0) > 0 or (info.currentRank or 0) > 0,
                active = info.activeEntry and info.activeEntry.entryID or nil,
                entries = entries, posX = info.posX, posY = info.posY,
            }
        end
    end
    return nodes
end

-- Every bought node's active entry, keyed by node ID.
function Folio.Capture()
    local runes = {}
    for nodeID, node in pairs(Folio.ReadNodes(Folio.ConfigID())) do
        if node.purchased and node.active then runes[nodeID] = node.active end
    end
    return runes
end

local function EntryText(configID, entryID)
    local entry = configID and Call(C_Traits.GetEntryInfo, configID, entryID)
    local def = entry and entry.definitionID and Call(C_Traits.GetDefinitionInfo, entry.definitionID)
    local spellID = def and (def.overriddenSpellID or def.spellID)
    local name = def and def.overrideName
    if (not name or name == "") and spellID and C_Spell then name = Call(C_Spell.GetSpellName, spellID) end
    local icon = def and def.overrideIcon
    if (not icon or icon == 0) and spellID and C_Spell then icon = Call(C_Spell.GetSpellTexture, spellID) end
    if not name or name == "" then name = EllesmereUI.Lf("Rune %d", entryID) end
    return name, icon or FALLBACK_ICON
end

-- Every loadout row describes its runes on a repaint, so the Folio is read once
-- per frame for them.
local shown = {}
local function ShownNodes(configID)
    local now = GetTime()
    if shown.at ~= now or shown.configID ~= configID then
        shown.at, shown.configID = now, configID
        shown.nodes = Folio.ReadNodes(configID)
        shown.rows = ns.LoadoutRules.RuneRows(shown.nodes)
    end
    return shown.nodes, shown.rows
end

-- Saved runes for display, in Folio row order. Each has row, nodeID,
-- entryID, name, icon, differs and currentName.
function Folio.Describe(saved)
    local list = {}
    if type(saved) ~= "table" then return list end
    local configID = Folio.ConfigID()
    local nodes, rows = ShownNodes(configID)
    for nodeID, entryID in pairs(saved) do
        local name, icon = EntryText(configID, entryID)
        local node = nodes[nodeID]
        local current = node and node.purchased and node.active or nil
        local differs = current ~= nil and current ~= entryID
        list[#list + 1] = { row = rows[nodeID], nodeID = nodeID, entryID = entryID, name = name, icon = icon,
            differs = differs, currentName = differs and (EntryText(configID, current)) or nil }
    end
    table.sort(list, function(a, b)
        local ra, rb = a.row or math.huge, b.row or math.huge
        if ra ~= rb then return ra < rb end
        return a.nodeID < b.nodeID
    end)
    return list
end

-- Returns "applied", "none" when nothing differs, "locked", or "failed" when
-- the commit was rolled back. The caller keeps it out of combat.
function Folio.Apply(saved)
    local configID = Folio.ConfigID()
    if not configID then return "locked" end
    local changes = ns.LoadoutRules.RuneChanges(saved, Folio.ReadNodes(configID))
    if #changes == 0 then return "none" end
    local selected = 0
    for _, c in ipairs(changes) do
        if Call(C_Traits.SetSelection, configID, c.nodeID, c.entryID) then selected = selected + 1 end
    end
    shown.at = nil
    -- The commit's event can come inside the call, so we watch from
    -- before it.
    Folio.applying = true
    commitWatch:RegisterEvent("TRAIT_CONFIG_UPDATED")
    commitWatch:RegisterEvent("CONFIG_COMMIT_FAILED")
    if selected == 0 or not Call(C_Traits.CommitConfig, configID) then
        CommitDone()
        Call(C_Traits.RollbackConfig, configID)
        return "failed"
    end
    return "applied"
end
