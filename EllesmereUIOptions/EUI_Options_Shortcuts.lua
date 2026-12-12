if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Options_Shortcuts.lua
--  Keyboard in the options window. Escape closes an open dropdown, cog popup
--  or module popup before the window (for everyone). Ctrl+F (search) and Ctrl+Z
--  (undo) each only when checked in Global Settings' Keyboard Shortcuts
--  (EllesmereUIDB.optionsShortcutSearch / optionsShortcutUndo); every other key
--  reaches the game.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI

-- which: "search" (Ctrl+F) or "undo" (Ctrl+Z). The old single switch
-- (optionsShortcuts, before the two were split) reads as both on until the
-- first pick (SetOptionsShortcut) takes over from it.
local function ShortcutOn(which)
    local db = EllesmereUIDB
    if type(db) ~= "table" then return false end
    if db.optionsShortcuts == true then return true end
    return db[which == "search" and "optionsShortcutSearch" or "optionsShortcutUndo"] == true
end
EllesmereUI.OptionsShortcutOn = ShortcutOn

-- Either shortcut on: the key frame listens.
function EllesmereUI.OptionsShortcutsOn()
    return ShortcutOn("search") or ShortcutOn("undo")
end

local ApplyShortcuts
function EllesmereUI.SetOptionsShortcut(which, on)
    if type(EllesmereUIDB) ~= "table" then EllesmereUIDB = {} end
    local db = EllesmereUIDB
    local search, undo = ShortcutOn("search"), ShortcutOn("undo")
    if which == "search" then search = on else undo = on end
    db.optionsShortcutSearch = search and true or nil
    db.optionsShortcutUndo = undo and true or nil
    db.optionsShortcuts = nil
    ApplyShortcuts()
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

local keys

-- The module search, unless SelectPage greyed it on a page it cannot filter
-- (tb._searchOff, read live); else the sidebar's.
local function FocusSearch()
    local tb = EllesmereUI._tabBar
    local box = tb and tb._searchBox
    if not (box and not tb._searchOff and tb._searchFrame and tb._searchFrame:IsVisible()) then
        box = EllesmereUI._sidebarSearchBox
    end
    if not (box and box:IsVisible()) then return end
    -- Next frame, so the F of this key press does not land in the box. The
    -- box then takes the key ups, so the key frame passes keys on again here.
    C_Timer.After(0, function()
        if box:IsVisible() then box:SetFocus() end
        if keys and not InCombatLockdown() then keys:SetPropagateKeyboardInput(true) end
    end)
end

-- A modal of ours (any popup of ours: confirm, info, input, a popup shell;
-- the color picker) passes keys on; the window under it must not act on them.
local function ModalOpen()
    if EllesmereUI.PopupShowing() then return true end
    if EllesmereUI._npPositionEditorActive then return true end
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

local zHeld = false   -- a held Ctrl+Z undoes once, not through the history
function ApplyShortcuts()
    if keys then
        keys:SetShown(EllesmereUI.OptionsShortcutsOn() and not EllesmereUI._npPositionEditorActive)
    end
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
        local upperKey = type(key) == "string" and key:upper() or key
        if EllesmereUI._npPositionEditorActive then
            local handler = EllesmereUI._npPositionEditorShortcut
            local shift = IsShiftKeyDown() and true or false
            if ((upperKey == "Z") or (upperKey == "Y" and not shift)) and ShortcutOn("undo")
               and IsControlKeyDown() and not IsAltKeyDown() and handler then
                local consumed = handler(upperKey, shift)
                self:SetPropagateKeyboardInput(not consumed)
                return
            end
            self:SetPropagateKeyboardInput(true)
            return
        end
        if ((upperKey == "F" and ShortcutOn("search")) or (upperKey == "Z" and ShortcutOn("undo")))
           and IsControlKeyDown() and not IsAltKeyDown() and not IsShiftKeyDown() and not ModalOpen() then
            self:SetPropagateKeyboardInput(false)
            if upperKey == "F" then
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
        local upperKey = type(key) == "string" and key:upper() or key
        if upperKey == "Z" or upperKey == "LCTRL" or upperKey == "RCTRL" then
            zHeld = false
            if EllesmereUI._npPositionEditorKeyUp then
                EllesmereUI._npPositionEditorKeyUp(upperKey)
            end
        elseif upperKey == "Y" and EllesmereUI._npPositionEditorKeyUp then
            EllesmereUI._npPositionEditorKeyUp(upperKey)
        end
        if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
    end)
    keys:HookScript("OnHide", function() zHeld = false end)
    ApplyShortcuts()
end
EllesmereUI:RegisterOnShow(Setup)
Setup()   -- the window may already be built when this addon loads
