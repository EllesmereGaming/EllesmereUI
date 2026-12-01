if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_FirstInstall.lua
--
--  The first-install module picker is retired: the first-run setup wizard
--  (EllesmereUI_SetupWizard.lua) asks for the modules now, as its first step,
--  and owns the first-install gate and its handshake
--  (EllesmereUI._firstInstallPending, EllesmereUIDB.firstInstallPopupShown).
--
--  The picker's public entry point stays for callers outside this file: it
--  opens the wizard from its first step. The wizard is suite-only, so in a
--  standalone build (which still bundles this file) it does nothing.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end

function EllesmereUI.ShowFirstInstallPopup()
    local W = EllesmereUI._SetupWizard
    if W and W.Show then return W.Show() end
end
