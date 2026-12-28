if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- Debug Mode (Global Settings > General): turns other addons off for this character,
-- noted at EllesmereUIDB.debugAddOns[GUID] so exiting restores only those.
local ADDON_NAME = ...
local IsSecret = EllesmereUI.IsSecret
-- Saved errors kept (the newest), and the longest text an entry keeps of its
-- message and stack, and of its locals (a dump that can run long).
local ERRORS_MAX, TEXT_MAX, LOCALS_MAX = 50, 4000, 2000

-- The AddOns API names a character by GUID (as Blizzard's AddOn List does); also the store key.
local function Who()
    local guid = UnitGUID("player")
    return guid, guid
end

local function MyList()
    local t = type(EllesmereUIDB) == "table" and EllesmereUIDB.debugAddOns
    if type(t) ~= "table" then return nil end
    local _, key = Who()
    local list = t[key]
    return type(list) == "table" and list or nil
end

function EllesmereUI.DebugModeActive()
    return MyList() ~= nil
end

-- Suppress Lua Errors is on unless turned off, in the suite and in Quality of
-- Life's own standalone build, which has the option on its page. In every other
-- standalone an unset option leaves the game's setting to the player.
local ERRORS_DEFAULT = type(ADDON_NAME) ~= "string" or not ADDON_NAME:find("Standalone")
    or ADDON_NAME == "EllesmereUIQoL"
EllesmereUI._ERRORS_DEFAULT = ERRORS_DEFAULT

--- True while EllesmereUI is to keep Lua errors hidden.
function EllesmereUI.SuppressErrorsOn()
    local v = EllesmereUIDB and EllesmereUIDB.suppressErrors
    if v == nil then return ERRORS_DEFAULT end
    return v ~= false
end

--- Suppress Lua Errors (suppressErrors) may have changed without its toggle: a full
--- account restore or import, Reset ALL. The game's setting follows it while it still
--- holds the value EllesmereUI last set; one the player set stays. Debug Mode keeps the
--- error window on until it ends.
function EllesmereUI.SyncScriptErrors()
    if MyList() or EllesmereUI.CVarLastSet("scriptErrors") ~= GetCVar("scriptErrors") then return end
    if EllesmereUI._ERRORS_DEFAULT == false and EllesmereUIDB.suppressErrors == nil then return end
    EllesmereUI.SetCVar("scriptErrors", EllesmereUIDB.suppressErrors == false and "1" or "0")
end

-- EllesmereUI's own addons, by exact folder name (never by the name's start:
-- another addon may begin its name the same way): this addon (a standalone's
-- own folder), the options and locales addons, every module of the roster and
-- the ones this client or this release leaves out of it.
local function IsSuite(name)
    if name == ADDON_NAME or name == "EllesmereUI" or name == "EllesmereUIOptions"
       or name == "EllesmereUILocales" or EllesmereUI.FOREVER_HIDDEN_ADDONS[name]
       or EllesmereUI.FOREVER_ONLY_ADDONS[name] or EllesmereUI.HELD_BACK_ADDONS[name] then
        return true
    end
    for _, info in ipairs(EllesmereUI.ADDON_ROSTER) do
        if info.folder == name then return true end
    end
    return false
end

-- Turns off every non-EllesmereUI addon on for this character and shows Lua errors; the caller reloads.
function EllesmereUI.EnterDebugMode()
    if MyList() or type(EllesmereUIDB) ~= "table" then return end
    local me, key = Who()
    local list = {}
    for i = 1, C_AddOns.GetNumAddOns() do
        local name = C_AddOns.GetAddOnInfo(i)
        if name and not IsSuite(name)
           and C_AddOns.GetAddOnEnableState(name, me) > 0 then
            list[#list + 1] = name
            C_AddOns.DisableAddOn(name, me)
        end
    end
    local was = GetCVar("scriptErrors")
    if was ~= "1" and EllesmereUI.HoldCVar("scriptErrors", "1") then list.scriptErrorsWas = was end
    if type(EllesmereUIDB.debugAddOns) ~= "table" then EllesmereUIDB.debugAddOns = {} end
    EllesmereUIDB.debugAddOns[key] = list
    EllesmereUIDB.debugErrors = nil
    C_AddOns.SaveAddOns()
end

-- Turns back on what EnterDebugMode turned off (skipping removed ones); the caller reloads.
function EllesmereUI.ExitDebugMode()
    local list = MyList()
    if not list then return end
    local me, key = Who()
    for _, name in ipairs(list) do
        if C_AddOns.DoesAddOnExist(name) then C_AddOns.EnableAddOn(name, me) end
    end
    if list.scriptErrorsWas then EllesmereUI.ReleaseCVar("scriptErrors", list.scriptErrorsWas) end
    local t = EllesmereUIDB.debugAddOns
    t[key] = nil
    if next(t) == nil then EllesmereUIDB.debugAddOns = nil end
    EllesmereUI.SyncScriptErrors()
    C_AddOns.SaveAddOns()
end

-- Uninstall turns EllesmereUI off: give this character its addons back first.
EllesmereUI.OnUninstall(EllesmereUI.ExitDebugMode)

-- Saved Lua errors (EllesmereUIDB.debugErrors), oldest first; nil when there are none.
function EllesmereUI.DebugErrors()
    local e = type(EllesmereUIDB) == "table" and EllesmereUIDB.debugErrors
    return type(e) == "table" and #e > 0 and e or nil
end

function EllesmereUI.DebugErrorsText()
    local e = EllesmereUI.DebugErrors()
    if not e then return "" end
    local parts = {}
    for i, d in ipairs(e) do
        parts[i] = ("Message: %s\nTime: %s\nCount: %s\nStack:\n%s\nLocals:\n%s"):format(
            d.message or "", d.time or "", d.count or 1, d.stack or "", d.locals or "")
    end
    return table.concat(parts, "\n\n----------\n\n")
end

-- Blizzard's error frame keeps this session's errors in order (errorData) and
-- counts a repeat on its first entry. copied: how many of its entries were
-- handled; slot[i]: the saved entry frame entry i fills (none for a warning or
-- a secret one); base[entry]: its count from earlier sessions.
local copied, slot, base = 0, {}, setmetatable({}, { __mode = "k" })

local function Clip(s, n)
    if type(s) == "string" and #s > n then return s:sub(1, n) .. "\n..." end
    return s
end

-- Run after every message the frame takes: copies only its new entries, and
-- otherwise brings the counts up to date, so a repeated error builds nothing.
local function SaveErrors(frame)
    local data = frame.errorData
    if type(data) ~= "table" or type(EllesmereUIDB) ~= "table" then return end
    local n = #data
    if n <= copied then
        for i, e in pairs(slot) do
            local d = data[i]
            if d then e.count = base[e] + (d.count or 1) end
        end
        return
    end
    local out = EllesmereUIDB.debugErrors
    if type(out) ~= "table" then out = {}; EllesmereUIDB.debugErrors = out end
    for i = copied + 1, n do
        local d = data[i]
        local m, s, l = d.message, d.stack, d.locals
        if d.messageType == 0 and not IsSecret(m) and not IsSecret(s) and not IsSecret(l) then
            m, s = Clip(m, TEXT_MAX), Clip(s, TEXT_MAX)
            -- The same error saved in an earlier session moves to the end and
            -- counts on, so one that comes back at every login keeps one slot.
            local e
            for k = #out, 1, -1 do
                if out[k].message == m and out[k].stack == s then
                    e = table.remove(out, k)
                    break
                end
            end
            if e then
                base[e] = e.count or 1
                e.time, e.locals = d.time, Clip(l, LOCALS_MAX)
            else
                e = { message = m, stack = s, locals = Clip(l, LOCALS_MAX), time = d.time }
                base[e] = 0
            end
            e.count = base[e] + (d.count or 1)
            out[#out + 1] = e
            slot[i] = e
            -- Full: the oldest goes.
            if #out > ERRORS_MAX then table.remove(out, 1) end
        end
    end
    copied = n
    if #out == 0 then EllesmereUIDB.debugErrors = nil end
end

function EllesmereUI.ClearDebugErrors()
    if type(EllesmereUIDB) == "table" then EllesmereUIDB.debugErrors = nil end
    local data = ScriptErrorsFrame and ScriptErrorsFrame.errorData
    copied = type(data) == "table" and #data or 0
    wipe(slot)
end

-- The "Debug Mode is on" line: the login reminder and the closed AddOns list.
local function PrintDebugModeLine(list)
    local msg = #list == 1
        and EllesmereUI.L("Debug Mode is on: 1 other addon is turned off. Deactivate it in Global Settings > General.")
        or EllesmereUI.Lf("Debug Mode is on: %d other addons are turned off. Deactivate it in Global Settings > General.", #list)
    EllesmereUI.Print(EllesmereUI.COLOR_CODES.BRAND .. "EllesmereUI:|r " .. msg)
end

-- Escape menu AddOns button greyed out in place, as Blizzard does in Kiosk mode,
-- so the list is not turned back on there.
local function DisableAddOnsButton(menu)
    local pool = menu.buttonPool
    if not pool or not MyList() then return end
    for b in pool:EnumerateActive() do
        if b:GetText() == ADDONS then b:SetEnabled(false); return end
    end
end

-- The AddOns list, opened any other way (a macro, another addon), closes again
-- and says why; the panel is fully shown once ShowUIPanel returns.
local function CloseAddonList(frame)
    if frame ~= AddonList or not frame:IsShown() or InCombatLockdown() then return end
    local list = MyList()
    if not list then return end
    HideUIPanel(frame)
    PrintDebugModeLine(list)
end

do
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        local list = MyList()
        if not list then return end
        -- Errors are saved only on the character Debug Mode is on for; the
        -- first pass takes what the frame collected before login.
        local frame = ScriptErrorsFrame
        if frame and frame.DisplayMessageInternal then
            hooksecurefunc(frame, "DisplayMessageInternal", function(fr) pcall(SaveErrors, fr) end)
            pcall(SaveErrors, frame)
        end
        -- Entering and leaving Debug Mode both reload, so these hooks are only set while it is on.
        if GameMenuFrame and GameMenuFrame.InitButtons then
            hooksecurefunc(GameMenuFrame, "InitButtons", DisableAddOnsButton)
        end
        hooksecurefunc("ShowUIPanel", CloseAddonList)
        -- Login reminder while it is on, so the missing addons are no surprise.
        PrintDebugModeLine(list)
    end)
end
