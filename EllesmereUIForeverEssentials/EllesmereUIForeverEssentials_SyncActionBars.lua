if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
-- Sync Action Bars (WoW Forever only): both talent groups keep the same action slots.
local _, module = ...

local RANDOM_FAVORITE_MOUNT = 268435455
local FIELD = "syncActionBars"

-- Action pages per bar, as the Action Bars module pages them; Bar 1 includes its stance and form pages.
local BARS = {
    { key = "MainBar", label = "Action Bar 1 (Main)", pages = { 1, 7, 8, 9 } },
    { key = "Bar2",    label = "Action Bar 2",        pages = { 6 } },
    { key = "Bar3",    label = "Action Bar 3",        pages = { 5 } },
    { key = "Bar4",    label = "Action Bar 4",        pages = { 3 } },
    { key = "Bar5",    label = "Action Bar 5",        pages = { 4 } },
    { key = "Bar6",    label = "Action Bar 6",        pages = { 13 } },
    { key = "Bar7",    label = "Action Bar 7",        pages = { 14 } },
    { key = "Bar8",    label = "Action Bar 8",        pages = { 15 } },
    { key = "Bar9",    label = "Action Bar 9",        pages = { 2 } },
    { key = "Bar10",   label = "Action Bar 10",       pages = { 10 } },
}

-- Settings: enabled, and off[barKey] = true for a bar left out.
local F = module.Feature("syncActionBars", { enabled = false })

local events, flusher
local booted        -- the login apply has run
local running       -- on at the last Apply: turning it off clears every character's snapshot
local entered       -- the world is loaded: action slots and the active group are readable
local started       -- the first check since login ran
local declined      -- the baseline prompt was dismissed this session
local asking
local fullScan = false
local macroScan = false -- the full read follows a macro change: a kept macro reads differently, it was not placed
local dirty = {}
local slotBar       -- slot -> bar key, built on first enable

local IsSecret = EllesmereUI.IsSecret

local function Plain(v, kind)
    if not IsSecret(v) and type(v) == (kind or "number") then return v end
end

local function HasDualSpec()
    return GetNumSpecGroups() == 2
end

local function ActiveGroup()
    return Plain(C_SpecializationInfo.GetActiveSpecGroup())
end

local function BarOn(key)
    local off = F.Get("off")
    return not (off and off[key])
end

local function SyncedSlot(slot)
    local key = slotBar[slot]
    return key and BarOn(key)
end

local function ForEachSlot(fn, state)
    for slot in pairs(slotBar) do
        if SyncedSlot(slot) then fn(slot, state) end
    end
end

-- Macros are stored by name (indexes shift). Where the macros of one name differ, what follows the first line
-- says which it is: the list that holds it ("a" the account's, "c" the character's), then its text.
local MAX_ACCOUNT = Constants.MacroConsts.MAX_ACCOUNT_MACROS
local macros        -- name -> the indexes that have it; built on first use, dropped on UPDATE_MACROS

local function MacroList(index) return index > MAX_ACCOUNT and "c" or "a" end

-- The index of a stored macro: nil when it is gone, false when several fit and their texts differ. One whose
-- text was edited since is still the only one of its name in its list.
local function StoredMacro(id)
    if not macros then
        macros = {}
        local account, character = GetNumMacros()
        for i = 1, MAX_ACCOUNT + character do
            local name = (i <= account or i > MAX_ACCOUNT) and GetMacroInfo(i)
            if name then
                macros[name] = macros[name] or {}
                table.insert(macros[name], i)
            end
        end
    end
    local name, list, text = id:match("^([^\n]+)\n(.)(.*)$")
    local all = macros[name or id] or {}
    if not text and #all < 2 then return all[1] end
    local found, several
    for _, i in ipairs(all) do
        if not list or MacroList(i) == list then
            local body = select(3, GetMacroInfo(i))
            if body == text then return i end
            several = several or (found and body ~= select(3, GetMacroInfo(found)))
            found = found or i
        end
    end
    if several then return false end
    return found
end

-- The list and text of the macro in a slot whose name several have: told by the slot's icon, then by what its
-- action names (an index, or the spell the macro casts). nil: can't be told.
local function WhichInSlot(slot, name, id, sub)
    local icon = C_ActionBar.GetActionTexture(slot)
    local best, which = 0, nil
    for _, i in ipairs(macros[name]) do
        local _, macroIcon, text = GetMacroInfo(i)
        local named = sub == "spell" and GetMacroSpell(i) == id or sub ~= "spell" and sub ~= "item" and i == id
        local fit = (macroIcon == icon and 2 or 0) + (named and 1 or 0)
        if fit > best then
            best, which = fit, MacroList(i) .. text
        elseif fit == best and which ~= MacroList(i) .. text then
            which = nil
        end
    end
    return which
end

local PICKUP = {
    spell = function(id) C_Spell.PickupSpell(tonumber(id)) end,
    item = function(id) C_Item.PickupItem(tonumber(id)) end,
    macro = function(id)
        local index = StoredMacro(id)
        if index then PickupMacro(index) end
    end,
    summonmount = function(id)
        local n = tonumber(id)
        if n == RANDOM_FAVORITE_MOUNT then
            C_MountJournal.Pickup(0)
        else
            local _, spellID = C_MountJournal.GetMountInfoByID(n)
            if spellID then C_Spell.PickupSpell(spellID) end
        end
    end,
    summonpet = function(id) C_PetJournal.PickupPet(id) end,
    equipmentset = function(id)
        local setID = tonumber(id) or C_EquipmentSet.GetEquipmentSetID(id)
        if setID then C_EquipmentSet.PickupEquipmentSet(setID) end
    end,
}

-- "kind:id"; nil when empty, false when unreadable or not placeable.
local function ReadSlot(slot)
    local kind, id, sub = GetActionInfo(slot)
    if kind == nil then return nil end
    kind = Plain(kind, "string")
    id = Plain(id) or Plain(id, "string")
    if not (kind and PICKUP[kind]) or id == nil then return false end
    if kind == "macro" then
        local name = Plain(C_ActionBar.GetActionText(slot), "string")
        if not name or name == "" then return false end
        local which = StoredMacro(name) == false and WhichInSlot(slot, name, id, sub)
        id = which and name .. "\n" .. which or name
    end
    return kind .. ":" .. id
end

local function Pickup(entry)
    local kind, id = entry:match("^([^:]+):(.*)$")
    local fn = kind and PICKUP[kind]
    if not fn then return false end
    ClearCursor()
    pcall(fn, id)
    return GetCursorInfo() ~= nil
end

-- missing[slot]: this group cannot hold the stored action (an unknown spell); the slot stays empty here.
-- For a macro that can't be told from another of its name the slot keeps what it had: missing names that.
local function PutSlot(slot, state)
    local want, have = state.slots[slot], ReadSlot(slot)
    if have == false then return end
    state.missing[slot] = nil
    if have == want then return end
    if want ~= nil and Pickup(want) then
        PlaceAction(slot)
    else
        local kept = want and want:find("^macro:") and StoredMacro(want:sub(7)) == false and have
        if have ~= nil and not kept then PickupAction(slot) end
        if want ~= nil then state.missing[slot] = kept or true end
    end
    ClearCursor()
end

local function ScanSlot(slot, state)
    local live = ReadSlot(slot)
    if live == false then return end
    local missing = state.missing[slot]
    if missing and (live == nil or live == missing) then return end
    if macroScan and live and live:find("^macro:") and type(missing) == "string" and missing:find("^macro:") then
        state.missing[slot] = live
        return
    end
    state.missing[slot] = nil
    state.slots[slot] = live
end

local function State()
    local state = EllesmereUI.CharData(FIELD)
    if state and state.group and type(state.slots) == "table" and type(state.missing) == "table" then return state end
end

local function Forget()
    local guid = EllesmereUI.CharGUID()
    if guid then EllesmereUI.ForgetCharField(guid, FIELD) end
end

local Queue

-- "current": this group's bars become both groups'; "other": the next group switched to keeps its own.
local function SetBaseline(which)
    local group = ActiveGroup()
    local state = group and EllesmereUI.CharData(FIELD, true)
    if not state then return end
    wipe(state)
    state.group, state.slots, state.missing = group, {}, {}
    if which == "other" then state.adopt = true end
    started, declined, fullScan = true, false, true
    Queue()
end

-- outsidePanel: the prompt that comes up by itself, not from the options page.
local function Ask(onPick, onDismiss, outsidePanel)
    EllesmereUI:ShowConfirmPopup({
        title       = "Sync Action Bars",
        message     = "Both talent sets will share one set of action bars. Keep the bars you see now, or your other talent set's?",
        disclaimer  = "The set you don't keep loses its bars for good: Current overwrites your other set at your next switch, Other overwrites these bars when you switch back.",
        confirmText = "Current",
        cancelText  = "Other",
        undoOwnStep = true,
        outsidePanel = outsidePanel,
        onConfirm   = function() onPick("current") end,
        onCancel    = function() onPick("other") end,
        onDismiss   = onDismiss or function() end,
    })
end

local function AskBaseline()
    if asking or declined then return end
    asking = true
    Ask(function(which)
        asking = false
        if F.Enabled() then SetBaseline(which) end
    end, function()
        asking = false
        declined = true
    end, true)
end

local function Check()
    flusher:Hide()
    if not (entered and F.Enabled() and HasDualSpec()) then return end
    local group = ActiveGroup()
    if not group then return end
    if InCombatLockdown() then
        EllesmereUI.CombatQueue.Defer("SyncActionBars", Check)
        return
    end
    local state = State()
    if state and not started and state.group ~= group then
        -- The group changed while nothing synced: neither set is known to be the newer one.
        Forget()
        state = nil
    end
    started = true
    if not state then
        wipe(dirty)
        AskBaseline()
        return
    end

    events:UnregisterEvent("CURSOR_CHANGED")
    if state.adopt then
        wipe(dirty)
        if state.group == group then return end
        state.adopt, state.group = nil, group
        wipe(state.slots)
        wipe(state.missing)
        fullScan = true
    elseif state.group ~= group then
        wipe(dirty)
        if GetCursorInfo() then
            events:RegisterEvent("CURSOR_CHANGED")
            return
        end
        ForEachSlot(PutSlot, state)
        state.group, macroScan = group, false
        return
    end

    if fullScan or dirty[0] then  -- slot 0: the game reports every slot changed
        ForEachSlot(ScanSlot, state)
    else
        for slot in pairs(dirty) do
            if SyncedSlot(slot) then ScanSlot(slot, state) end
        end
    end
    fullScan, macroScan = false, false
    wipe(dirty)
end

-- The next frame runs one check for every event of this one.
Queue = function()
    if not flusher then
        flusher = CreateFrame("Frame")
        flusher:Hide()
        flusher:SetScript("OnUpdate", Check)
    end
    flusher:Show()
end

local function OnEvent(_, event, slot)
    if event == "ACTIONBAR_SLOT_CHANGED" then
        slot = Plain(slot)
        if slot then dirty[slot] = true end
    elseif event == "UPDATE_MACROS" then
        -- A new macro can share a name already stored: the slots are read again.
        macros, fullScan, macroScan = nil, true, true
    elseif event == "PLAYER_ENTERING_WORLD" then
        entered = true
        events:UnregisterEvent("PLAYER_ENTERING_WORLD")
    end
    Queue()
end

local function Apply()
    if events then events:UnregisterAllEvents() end
    if flusher then flusher:Hide() end
    local login = not booted
    booted = true
    wipe(dirty)
    macros = nil
    asking = false
    if not F.Enabled() then
        if running then
            running = false
            EllesmereUI.ClearCharField(FIELD)
        end
        started, declined = false, false
        return
    end
    running = true
    if not slotBar then
        slotBar = {}
        for _, bar in ipairs(BARS) do
            for _, page in ipairs(bar.pages) do
                for i = 1, 12 do slotBar[(page - 1) * 12 + i] = bar.key end
            end
        end
    end
    if not events then
        events = CreateFrame("Frame")
        events:SetScript("OnEvent", OnEvent)
    end
    events:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
    events:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
    events:RegisterEvent("UPDATE_MACROS")
    if login then
        events:RegisterEvent("PLAYER_ENTERING_WORLD")
    else
        -- Bars turned (back) on take this group's bars as their baseline.
        entered, fullScan = true, true
        Queue()
    end
end

-- Options-page entry points.
EllesmereUI._SyncActionBars = {
    BARS = BARS,
    Get = F.Get,
    Cfg = F.Cfg,
    Apply = Apply,
    BarOn = BarOn,
    HasDualSpec = HasDualSpec,
    Ask = Ask,
    SetBaseline = SetBaseline,
}

F.Start(Apply)
