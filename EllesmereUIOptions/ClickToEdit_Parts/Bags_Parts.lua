if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/Bags_Parts.lua
--  Click to Edit Anything: the parts of Bags (the engine:
--  EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is built at
--  load; every function in it runs while the mode is on.
--
--  The bag windows have no Unlock Mode element: the bag window, the reagent
--  bag window, the bank and (WoW Forever) the keyring popup are elements of
--  their own while they show, each opening the row that edits it (the UI
--  Builder's bag window opens the Bags page's Layout). On the bag window the
--  top bar's icons are parts of their own, each opening Top Bar Icons
--  (the list that turns them on and off). The item slots
--  are pooled per window (more of them than the engine reads per element),
--  so they stay the window's. Read only: no frame is written here.
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIBags"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local type, rawget = type, rawget

-- One element per window: frames() hands back the window by its global
-- name (one reused table per element; empty while the window is not made).
local function Window(name)
    local list = {}
    return function()
        list[1] = _G[name]
        return list
    end
end

local function Bags() return _G.EUI_Bags end

-- A header icon of the bag window (EUI_Bags' own field), and its entry of
-- Top Bar Icons: { field, key, on while unset }.
local function HeaderIcon(field)
    return function()
        local b = Bags()
        return b and rawget(b, field)
    end
end

local BAGS_NAV = { module = FOLDER, page = "Bags", section = "LAYOUT", highlight = "Bag Style" }
-- the header icons live in the customization panel: its row on the page
local ICONS_NAV = { module = FOLDER, page = "Bags", section = "EXTRAS", highlight = "Open Customization" }

CTE.Register(FOLDER, {
    elements = {
        { id = "bags.main", label = "Bags", frames = Window("EUI_MainBagFrame"), nav = BAGS_NAV },
        { id = "bags.reagent", label = "Reagent Bag", frames = Window("EUI_ReagentBagFrame"),
          nav = { module = FOLDER, page = "Bags", section = "LAYOUT", highlight = "Slot Size" } },
        { id = "bags.keyring", label = "Keyring", frames = Window("EUI_BagsKeyringFrame"),
          nav = ICONS_NAV },
        { id = "bags.bank", label = "Bank", frames = Window("EUI_BankFrame"),
          nav = { module = FOLDER, page = "Bank", section = "DISPLAY", highlight = "Bank Display" } },
    },
    parts = {
        { id = "bags.sortIcon", label = "Sort Icon", element = "bags.main",
          find = HeaderIcon("_sortBtn"), nav = ICONS_NAV },
        { id = "bags.bagsIcon", label = "Bags Icon", element = "bags.main",
          find = HeaderIcon("_bagsBtn"), nav = ICONS_NAV },
        { id = "bags.quickIcon", label = "Quick Actions Icon", element = "bags.main",
          find = HeaderIcon("_quickBtn"), nav = ICONS_NAV },
        { id = "bags.junkIcon", label = "Junk Icon", element = "bags.main",
          find = HeaderIcon("_junkBtn"), nav = ICONS_NAV },
        { id = "bags.protectIcon", label = "Protect Icon", element = "bags.main",
          find = HeaderIcon("_protectBtn"), nav = ICONS_NAV },
        { id = "bags.keyringIcon", label = "Keyring Icon", element = "bags.main",
          find = HeaderIcon("_keyringBtn"), nav = ICONS_NAV },
    },
})
