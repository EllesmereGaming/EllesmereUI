if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_ClickToEdit.lua
--  Click to Edit Anything, the resident part: the four entry points, the
--  two key binding labels (Bindings.xml in this folder declares the
--  commands) and /euiedit. Nothing else runs here: no frame, event or
--  timer exists until the mode is first entered. The engine lives in the
--  LoadOnDemand options addon (EllesmereUIOptions/EUI_ClickToEdit.lua,
--  EllesmereUI.ClickToEdit), loaded by the first entry.
--
--  EllesmereUI.ToggleClickToEdit()      enter, or leave when on; refused
--                                       in combat
--  EllesmereUI.ClickToEditActive()      true while the mode is on
--  EllesmereUI.ClickToEditShow(nav)     enter and pulse the element a
--                                       settings link points at; false when
--                                       none is on screen (the caller says so)
--  EllesmereUI.ToggleUnlockModeKey()    the Unlock Mode key binding
--
--  Entering closes the options panel; a click on an element opens it again at
--  that element's settings, where the player left it, and it stays usable
--  while the mode is on.
-------------------------------------------------------------------------------
local EUI = EllesmereUI
local L = EUI.L

-- Key bindings (Bindings.xml: category EllesmereUI, header EUI_GENERAL). The
-- engine sets the two names again as it loads, once a translation is there.
_G.BINDING_HEADER_EUI_GENERAL = "EllesmereUI"
_G.BINDING_NAME_EUI_TOGGLE_UNLOCKMODE = L("Unlock Mode")
_G.BINDING_NAME_EUI_TOGGLE_CLICKTOEDIT = L("Click to Edit Anything")

-- The engine, loading the options addon when it is not there yet; nil when
-- the options addon cannot load (EnsureOptionsLoaded says why).
local function Engine()
    if not EUI.ClickToEdit then
        if not EUI.EnsureOptionsLoaded() then return nil end
        if not EUI.ClickToEdit then
            EUI.PrintError(L("Click to Edit Anything is not available."))
            return nil
        end
    end
    return EUI.ClickToEdit
end

function EUI.ClickToEditActive()
    return EUI._clickToEditActive == true
end

local function RefuseInCombat()
    EUI.PrintError(L("Cannot enter Click to Edit Anything during combat."))
end

local function EnterNow()
    if InCombatLockdown() then return RefuseInCombat() end
    local E = Engine()
    if E then E.Enter() end
end

function EUI.ToggleClickToEdit()
    if EUI._clickToEditActive then
        local E = EUI.ClickToEdit
        if E then E.Leave() end
        return
    end
    if InCombatLockdown() then return RefuseInCombat() end
    if EUI.ClickToEdit then
        EnterNow()
    else
        -- The first entry loads the options addon: a fresh execution of its
        -- own, as the slash bootstraps do (a key press or a chat line has a
        -- running time budget).
        C_Timer.After(0, EnterNow)
    end
end

function EUI.ClickToEditShow(nav)
    if InCombatLockdown() then
        EUI.PrintError(L("Cannot enter Click to Edit Anything during combat."))
        return false
    end
    local E = Engine()
    if not E then return false end
    return E.Show(nav) == true
end

-- Opening runs one frame later, a fresh execution (as /unlock does): the
-- first open builds the whole Unlock Mode. Click to Edit Anything, when on,
-- leaves as the session opens (its Unlock Mode listener).
local function OpenUnlockNow()
    if InCombatLockdown() then
        EUI.PrintError(L("Cannot enter Unlock Mode during combat."))
        return
    end
    if EUI._unlockModeSessionActive then return end
    EUI:EnsureUnlockCore()
    if EUI._openUnlockMode then
        EUI._openUnlockMode()
    else
        EUI.PrintError(L("Unlock Mode is not available."))
    end
end

function EUI.ToggleUnlockModeKey()
    if EUI._unlockActive then
        if EUI.ToggleUnlockMode then EUI:ToggleUnlockMode() end
        return
    end
    if InCombatLockdown() then
        EUI.PrintError(L("Cannot enter Unlock Mode during combat."))
        return
    end
    -- A session a fight suspended comes back by itself.
    if EUI._unlockModeSessionActive then return end
    C_Timer.After(0, OpenUnlockNow)
end

-- /euiedit toggles the mode; /euiedit audit lists the shown elements with no
-- specific settings link and the drawn regions no part covers (a coverage
-- check after new features).
SLASH_EUICLICKTOEDIT1 = "/euiedit"
SlashCmdList.EUICLICKTOEDIT = function(msg)
    local audit = type(msg) == "string" and msg:lower():match("^%s*audit%s*$") ~= nil
    C_Timer.After(0, function()
        if not audit then
            EUI.ToggleClickToEdit()
            return
        end
        if InCombatLockdown() then
            EUI.PrintError(L("Cannot enter Click to Edit Anything during combat."))
            return
        end
        local E = Engine()
        if E then E.Audit() end
    end)
end
