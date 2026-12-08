if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_StyleChoicePopup.lua
--
--  The first-install style picker is retired: the first-run setup wizard
--  (EllesmereUI_SetupWizard.lua) asks for the look as its Style step. An
--  install that finished the old module picker with the style picker still
--  due (EllesmereUIDB.styleChoicePending) gets the wizard from that step.
--
--  The picker's public names stay as aliases into the wizard:
--    EllesmereUI.ShowStyleChoicePopup()      the wizard from its Style step
--    EllesmereUI.ApplyFirstInstallLook(key)  every loaded module to one look
--                                            (false when the options addon
--                                            cannot load; the caller reloads)
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end
local EUI_HOST_ADDON = ...
local IS_STANDALONE = type(EUI_HOST_ADDON) == "string" and EUI_HOST_ADDON:find("Standalone") ~= nil
if IS_STANDALONE then return end

function EllesmereUI.ShowStyleChoicePopup()
    local W = EllesmereUI._SetupWizard
    if W and W.Show then return W.Show({ resume = true }) end
end

function EllesmereUI.ApplyFirstInstallLook(styleKey)
    local W = EllesmereUI._SetupWizard
    if W and W.ApplyLook then return W.ApplyLook(styleKey) end
    return false
end
