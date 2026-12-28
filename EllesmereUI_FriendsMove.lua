if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_FriendsMove.lua
--
--  Retail, one time: Friends List is a card of Blizzard Skins+ now, so a player
--  who had Friends List on and Blizzard Skins+ off AT THE UPDATE would lose it.
--  The settings themselves move in EllesmereUI_Migration.lua
--  (friends_list_into_window_skins_v1), which marks the characters to look at,
--  each at its next login; none while Blizzard Skins+ is on for all of them. One
--  popup for the whole account, on the first character that had both, ends it:
--    * Blizzard Skins+ off on every character (friendsListOnly): it is turned on
--      with every other part of it off (EUI_BlizzardSkin_Core.lua, as it loads),
--      and the popup offers the reload.
--    * Off on some: its other parts are in use elsewhere and its switches are
--      account-wide, so the popup asks for this character.
--  Turned off everywhere since the update, it is the player's choice: no popup.
--  EllesmereUIFriends ships as an empty folder for now: whether it was on is the
--  one thing only the addon list knows. This file goes when that folder does.
-------------------------------------------------------------------------------
if EUI_CLIENT_FOREVER == true then return end

local EllesmereUI = _G.EllesmereUI
local OLD, NEW = "EllesmereUIFriends", "EllesmereUIBlizzardSkin"

-- Out of combat, and never over another popup of ours.
local function WhenQuiet(show)
    if InCombatLockdown() or EllesmereUI.PopupShowing() then
        C_Timer.After(2, function() WhenQuiet(show) end)
    else
        show()
    end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    local db = EllesmereUIDB
    local char = EllesmereUI.CharEntry()
    if not (db.friendsListMoved or (char and char.friendsMove)) then return end
    db.friendsListMoved = nil
    if char then char.friendsMove = nil end

    if C_AddOns.IsAddOnLoaded(NEW) or not C_AddOns.DoesAddOnExist(NEW) then return end
    local offEverywhere = C_AddOns.GetAddOnEnableState(NEW) == 0
    if offEverywhere and not db.friendsListOnly then
        EllesmereUI.ClearCharField("friendsMove")
        return
    end
    local me = UnitGUID("player")
    if C_AddOns.DoesAddOnExist(OLD) and C_AddOns.GetAddOnEnableState(OLD, me) == 0 then return end
    -- Kept until the popup shows: a logout before that asks again.
    if char then char.friendsMove = true end

    local popup = {
        title   = "Friends List Has Moved",
        message = "Friends List is now part of Blizzard Skins+, which is turned off on this character.\n\nTurn it on to keep your friends list?",
        confirmText = "Enable & Reload",
        cancelText  = "Not Now",
        reload      = true,
        onConfirm   = function() C_AddOns.EnableAddOn(NEW, me) end,
    }
    if offEverywhere then
        db.friendsListOnly = true
        C_AddOns.EnableAddOn(NEW)
        popup.message = "Friends List is now part of Blizzard Skins+. That module was off, so it has been turned on with only the Friends List active.\n\nReload to get your friends list back."
        popup.confirmText, popup.cancelText, popup.onConfirm = "Reload Now", "Later", nil
    end
    C_Timer.After(2, function() WhenQuiet(function()
        EllesmereUI.ClearCharField("friendsMove")
        EllesmereUI:ShowConfirmPopup(popup)
    end) end)
end)
