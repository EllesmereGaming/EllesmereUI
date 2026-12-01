if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Options_Shortcuts.lua
--  Keyboard in the options window. Escape closes an open dropdown, cog popup
--  or module popup before the window (for everyone). Ctrl+Z (undo) and Ctrl+F (search)
--  only when "Keyboard Shortcuts" is on in Global Settings
--  (EllesmereUIDB.optionsShortcuts); every other key reaches the game.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI

function EllesmereUI.OptionsShortcutsOn()
    return EllesmereUIDB and EllesmereUIDB.optionsShortcuts == true or false
end

-- A module's own popup without a dimmer (Nameplates module cog, Resource
-- Bars Color Bands and list editor), the newest made of those shown. A popup
-- with a dimmer is modal and handles Escape itself.
local function HideModulePopup()
    local pops = EllesmereUI._popupFrames
    if not pops then return false end
    for i = #pops, 1, -1 do
        local e = pops[i]
        local p = e.popup
        if not e.dimmer and p and p:IsShown() then
            p:Hide()
            return true
        end
    end
    return false
end

--- One Escape step inside the window; true when it closed something. A
--- controller's Back keeps closing the whole window, so does a collapsed one.
function EllesmereUI._PanelEscapeStep()
    if EllesmereUI.PadInUse and EllesmereUI.PadInUse() then return false end
    local body = EllesmereUI._panelBody
    if not (body and body:IsShown()) then return false end
    local dd = EllesmereUI._openDropdownMenu
    if dd and dd:IsShown() then
        dd:Hide()
        return true
    end
    local hide = EllesmereUI._HideNewestPanelPopup
    if hide and hide() then return true end
    return HideModulePopup()
end

-- The module search is greyed on pages it cannot filter (SelectPage).
local searchOff, searchHooked = false, false
local function HookSearch()
    local tb = EllesmereUI._tabBar
    if searchHooked or not (tb and tb._setSearchDisabled) then return end
    searchHooked = true
    hooksecurefunc(tb, "_setSearchDisabled", function(off) searchOff = off and true or false end)
end
hooksecurefunc(EllesmereUI, "SelectModule", HookSearch)

local function FocusSearch()
    local tb = EllesmereUI._tabBar
    local box = tb and tb._searchBox
    if not (box and not searchOff and tb._searchFrame and tb._searchFrame:IsVisible()) then
        box = EllesmereUI._sidebarSearchBox
    end
    if not (box and box:IsVisible()) then return end
    -- Next frame, so the F of this key press does not land in the box.
    C_Timer.After(0, function() if box:IsVisible() then box:SetFocus() end end)
end

-- A modal of ours (confirm, info, input, color picker) passes keys on; the
-- window under it must not act on them.
local function ModalOpen()
    local d = _G.EUIConfirmDimmer
    if d and d:IsShown() then return true end
    d = _G.EUIInfoDimmer
    if d and d:IsShown() then return true end
    d = _G.EUIInputDimmer
    if d and d:IsShown() then return true end
    local cp = EllesmereUI._colorPickerPopup
    return cp and cp:IsShown() or false
end

-- Undo may switch pages: an open menu or cog popup would stay over the old one.
local function CloseMenus()
    local dd = EllesmereUI._openDropdownMenu
    if dd and dd:IsShown() then dd:Hide() end
    local hide = EllesmereUI._HideNewestPanelPopup
    if hide then
        for _ = 1, 10 do
            if not hide() then break end
        end
    end
    for _ = 1, 10 do
        if not HideModulePopup() then break end
    end
end

local keys
local zHeld = false   -- a held Ctrl+Z undoes once, not through the history
local function ApplyShortcuts()
    if keys then keys:SetShown(EllesmereUI.OptionsShortcutsOn()) end
end
EllesmereUI._ApplyOptionsShortcuts = ApplyShortcuts

-- Built with the window: the frame sits under the panel body, so a collapsed
-- window takes no keys. An edit box with focus (search, slider value, chat)
-- gets its keys first; this frame then sees none.
local function Setup()
    if keys or not EllesmereUI._panelBody then return ApplyShortcuts() end
    local body = EllesmereUI._panelBody
    keys = CreateFrame("Frame", nil, body)
    keys:SetAllPoints(body)
    keys:EnableMouse(false)
    keys:SetFrameLevel(body:GetFrameLevel())
    keys:Hide()
    -- Keyboard only out of combat, passing keys on by default (EllesmereUI_Popups.lua).
    EllesmereUI.PopupTakeKeys(keys, keys)
    keys:SetScript("OnKeyDown", function(self, key)
        if InCombatLockdown() then return end
        if (key == "Z" or key == "F") and IsControlKeyDown() and not IsAltKeyDown() and not IsShiftKeyDown()
           and not ModalOpen() then
            self:SetPropagateKeyboardInput(false)
            if key == "F" then
                FocusSearch()
            elseif not zHeld then
                zHeld = true
                CloseMenus()
                EllesmereUI.UndoLast()
            end
            return
        end
        self:SetPropagateKeyboardInput(true)
    end)
    keys:SetScript("OnKeyUp", function(self, key)
        if key == "Z" then zHeld = false end
        if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
    end)
    keys:HookScript("OnHide", function() zHeld = false end)
    ApplyShortcuts()
end
EllesmereUI:RegisterOnShow(Setup)
Setup()   -- the window may already be built when this addon loads
