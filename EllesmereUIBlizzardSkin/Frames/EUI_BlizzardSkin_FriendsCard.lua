if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  The settings of the Window Skins "Friends List" card (winKey socialui), both
--  clients: EllesmereUIDB.friendsListCard, one table for every profile. The
--  friends kit and the friends windows read them through Card.View, where an
--  unset key reads its default; the options card goes through ns.FriendsCardGet /
--  FriendsCardSet. Each client's own file (EUI_BlizzardSkin_FriendsFrame.lua on
--  retail, EllesmereUIBlizzardSkin_FriendsForever.lua) adds its defaults and
--  Card.Apply. Auto-accepting group invites starts here, whatever the card's look.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EllesmereUI = _G.EllesmereUI
local Kit = EllesmereUI.FriendsKit

local Card = {}
ns.FriendsCard = Card

-- A function gives a default that depends on something else; a pick equal to
-- what it gives is stored as unset, so the setting keeps following it.
local DEFAULTS = {
    enabled = true, showClassIcons = true, iconStyle = "modern", classColorNames = true,
    factionBanners = false, showRegionIcons = true, accentColors = true,
    autoAcceptFriendInvites = false, autoAcceptGuildInvites = false,
}
Card.DEFAULTS = DEFAULTS

local View = setmetatable({}, { __index = function(_, k)
    local t = EllesmereUIDB and EllesmereUIDB.friendsListCard
    local v = t and t[k]
    if v == nil then
        v = DEFAULTS[k]
        if type(v) == "function" then v = v() end
    end
    return v
end })
Card.View = View
function Card.Settings() return View end

-- Card.Apply(k): the client's repaint after setting k changed (nil: any of them)
function Card.Apply() end

function ns.FriendsCardGet(k)
    return View[k]
end

function ns.FriendsCardSet(k, v)
    if not EllesmereUIDB then EllesmereUIDB = {} end
    local t = EllesmereUIDB.friendsListCard
    if not t then t = {}; EllesmereUIDB.friendsListCard = t end
    local def = DEFAULTS[k]
    if type(def) == "function" and v == def() then v = nil end
    t[k] = v
    if k == "autoAcceptFriendInvites" or k == "autoAcceptGuildInvites" then
        Kit.SyncAutoAccept(Card.Settings)
    else
        Card.Apply(k)
    end
end

-- After a reset cleared the settings
function ns.FriendsCardRefresh()
    Kit.SyncAutoAccept(Card.Settings)
    Card.Apply()
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")
    Kit.SyncAutoAccept(Card.Settings)
end)
