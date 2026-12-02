if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/ActionBars_Parts.lua
--  Click to Edit Anything: the elements and parts of Action Bars and the
--  Blizzard bars it follows (the engine: EllesmereUIOptions/EUI_ClickToEdit.lua).
--  Only the def table is built at load; every function in it runs while the
--  mode is on and reads only (a click opens the settings its link names).
--
--  Unlock Mode elements (their links come from the Unlock Mode map, every bar
--  with its bar selected): MainBar, Bar2 to Bar10, StanceBar, PetBar, XPBar,
--  RepBar, FavorBar. On each action bar's buttons (12 slots): Action Button
--  (bars 1 to 10, while the button draws something), Keybind Text, Charge
--  Numbers and Macro Text (bars 1 to 10), Cooldown Numbers (the cooldown and
--  the recharge countdowns); on the data bars their Bar Text.
--
--  Elements of this file (frames() hands over what is drawn now):
--    the end caps of every bar, the micro menu and the bag bar (holders: one
--      per bar, its two caps; the caps lie past the bar's own box, where the
--      bar never answers the cursor);
--    the XP bar's other texts and its Divider Text (a holder: the texts at
--      Top Left / Top Right / Bottom Left / Bottom Right sit outside the bar);
--    Paging Arrows (Action Bar 1's arrows and page number, one setting);
--    the micro menu and the bag bar's buttons (Blizzard's own, placed by Edit
--      Mode: no Unlock Mode element exists for them);
--    Blizzard's XP and reputation bars while Use Blizzard's Rep Bars is on;
--    the Extra Action Button and the zone ability buttons (the Unlock Mode
--      element is a 100 x 100 holder that stays shown with no button in it,
--      so it gets no link; these are its buttons).
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIActionBars"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local ns = EllesmereUI._ModuleNS[FOLDER]
local L = EllesmereUI.L
local IsSecret = EllesmereUI.IsSecret
local TextExtent = CTE.TextExtent
local type, rawget = type, rawget
local _G = _G

local PAGE_BARS = "Bar Display"
local PAGE_XP   = "XP Bar"
local PAGE_MENU = "Menu, Bags & Rep Bars"
local SKIN      = "EllesmereUIBlizzardSkin"
local PAGE_SKIN = "Tooltips, Menus & Popups"
local BUTTONS   = 12          -- button slots named per bar
local XP        = "XPBar"

local ACTION_KEYS = { "MainBar", "Bar2", "Bar3", "Bar4", "Bar5", "Bar6", "Bar7", "Bar8", "Bar9", "Bar10" }
local ALL_KEYS = { "MainBar", "Bar2", "Bar3", "Bar4", "Bar5", "Bar6", "Bar7", "Bar8", "Bar9", "Bar10",
    "StanceBar", "PetBar" }
-- The module's own bar names (EllesmereUIActionBars.lua BAR_CONFIG / EXTRA_BARS).
local BAR_LABEL = {
    MainBar = "Action Bar 1 (Main)", Bar2 = "Action Bar 2", Bar3 = "Action Bar 3", Bar4 = "Action Bar 4",
    Bar5 = "Action Bar 5", Bar6 = "Action Bar 6", Bar7 = "Action Bar 7", Bar8 = "Action Bar 8",
    Bar9 = "Action Bar 9", Bar10 = "Action Bar 10", StanceBar = "Stance Bar", PetBar = "Pet Bar",
    MicroBar = "Micro Menu Bar", BagBar = "Bag Bar",
}

-------------------------------------------------------------------------------
--  Settings (read inside the functions only)
-------------------------------------------------------------------------------
local function Profile()
    local EAB = ns.EAB
    local db = EAB and EAB.db
    return db and db.profile
end

-- The Bar Display page's bar selection (Unlock Mode's SelectActionBar): one
-- closure per bar key, made once.
local SELECT_BAR = {}
local function SelectBar(key)
    local fn = SELECT_BAR[key]
    if not fn then
        fn = function()
            if EllesmereUI._setActionBarKey then EllesmereUI._setActionBarKey(key) end
            EllesmereUI._pendingActionBarSelect = key
        end
        SELECT_BAR[key] = fn
    end
    return fn
end

local function ButtonAt(key, i)
    local all = ns.barButtons
    local list = all and all[key]
    return list and list[i]
end

-- A plain shown flag and a plain alpha above 0 (a secret one counts as not
-- drawn: nothing is compared with it).
local function Drawn(r)
    if type(r) ~= "table" then return false end
    local shown = r:IsShown()
    if IsSecret(shown) or not shown then return false end
    local a = r:GetAlpha()
    if IsSecret(a) or type(a) ~= "number" then return false end
    return a > 0
end

-- A text that shows something (a secret one is taken as shown).
local function ShowsText(fs)
    local t = fs:GetText()
    if IsSecret(t) then return true end
    return type(t) == "string" and t ~= "" and t ~= rawget(_G, "RANGE_INDICATOR")
end

-- Whether a button draws anything: its action, else on an empty slot (Always
-- Show Buttons) the slot background at an opacity above 0, its border, the
-- Blizzard Icon Background or Blizzard's own slot art (the stock looks).
local function ButtonDrawn(btn)
    if ns.ButtonHasAction and ns.ButtonHasAction(btn) then return true end
    local all = ns._eabFD
    local fd = all and all[btn]
    if type(fd) == "table" then
        local p = Profile()
        local a = p and p.slotBgOpacity
        if a == nil then a = 50 end
        if type(a) == "number" and a > 0 and Drawn(fd.slotBG) then return true end
        if Drawn(fd.borders) then return true end
        if Drawn(fd.iconBgClip) and Drawn(fd.iconBg) then return true end
    end
    if Drawn(rawget(btn, "SlotBackground")) or Drawn(rawget(btn, "SlotArt")) then return true end
    return false
end

-- The countdown text of a cooldown frame (the main cooldown or the recharge
-- one), as the cooldown font apply styles it.
local function Countdown(cd)
    if type(cd) ~= "table" or not cd.GetCountdownFontString then return nil end
    return cd:GetCountdownFontString()
end

-------------------------------------------------------------------------------
--  Links
-------------------------------------------------------------------------------
local function TextNav(highlight)
    return function(ctx)
        return FOLDER, PAGE_BARS, "TEXT", highlight, SelectBar(ctx.key)
    end
end

-- A button opens its bar's APPEARANCE (the game preview's button click: the
-- Custom Button Shape row; under a stock look that row is not built, and the
-- section's first row is the look's note).
local function ButtonNav(ctx)
    local hl = (ns.AB_Style and ns.AB_Style() == "eui") and "Custom Button Shape" or nil
    return FOLDER, PAGE_BARS, "APPEARANCE", hl, SelectBar(ctx.key)
end

local DATA_SECTIONS = { RepBar = "REPUTATION BAR", FavorBar = "HOUSE FAVOR BAR" }

-------------------------------------------------------------------------------
--  Parts on every bar's buttons
-------------------------------------------------------------------------------
local KEYBIND_NAV = TextNav("Keybind Text Size")
local MACRO_NAV = TextNav("Macro Text Size")
local COUNT_NAV = TextNav("Charge Text Size")
local COOLDOWN_NAV = TextNav("Cooldown Text Size")

local parts = {}
local function Add(p) parts[#parts + 1] = p end

for slot = 1, BUTTONS do
    local i = slot
    Add({ id = "ab.button" .. i, label = "Action Button", element = ACTION_KEYS,
        find = function(_, ctx)
            local b = ButtonAt(ctx.key, i)
            if type(b) == "table" and ButtonDrawn(b) then return b end
            return nil
        end,
        nav = ButtonNav })
    -- The texts' regions span the button's width (two-point anchors): the
    -- part is the drawn string (TextExtent).
    Add({ id = "ab.keybind" .. i, label = "Keybind Text", element = ALL_KEYS,
        find = function(_, ctx)
            local b = ButtonAt(ctx.key, i)
            return b and rawget(b, "HotKey")
        end,
        span = TextExtent, nav = KEYBIND_NAV })
    Add({ id = "ab.count" .. i, label = "Charge Numbers", element = ACTION_KEYS,
        find = function(_, ctx)
            local b = ButtonAt(ctx.key, i)
            return b and rawget(b, "Count")
        end,
        span = TextExtent, nav = COUNT_NAV })
    Add({ id = "ab.macro" .. i, label = "Macro Text", element = ACTION_KEYS,
        find = function(_, ctx)
            local b = ButtonAt(ctx.key, i)
            return b and rawget(b, "Name")
        end,
        span = TextExtent, nav = MACRO_NAV })
    Add({ id = "ab.cooldown" .. i, label = "Cooldown Numbers", element = ALL_KEYS,
        find = function(_, ctx)
            local b = ButtonAt(ctx.key, i)
            return b and Countdown(rawget(b, "cooldown"))
        end,
        span = TextExtent, nav = COOLDOWN_NAV })
    Add({ id = "ab.recharge" .. i, label = "Cooldown Numbers", element = ALL_KEYS,
        find = function(_, ctx)
            local b = ButtonAt(ctx.key, i)
            return b and Countdown(rawget(b, "chargeCooldown"))
        end,
        span = TextExtent, nav = COOLDOWN_NAV })
end

-------------------------------------------------------------------------------
--  Data bars: the bar text
-------------------------------------------------------------------------------
Add({ id = "ab.barText", label = "Bar Text", element = { "RepBar", "FavorBar" },
    find = function(frame) return rawget(frame, "_text") end,
    span = TextExtent,
    nav = function(ctx) return FOLDER, PAGE_MENU, DATA_SECTIONS[ctx.key], "Text Size" end })
Add({ id = "ab.xpBarText", label = "Bar Text", element = XP,
    find = function(frame) return rawget(frame, "_text") end,
    span = TextExtent,
    nav = { module = FOLDER, page = PAGE_XP, section = "DISPLAY", highlight = "Text Size" } })

-------------------------------------------------------------------------------
--  The XP bar's other texts and its Divider Text (a holder element)
-------------------------------------------------------------------------------
-- Up to three texts per position, saved as textSlot<Stem>, <Stem>2, <Stem>3
-- with their own offsets (Center's first is the bar text above, so its own
-- start at 2); built while they show (frame._xpSlot[key], kind set).
local XP_POSITIONS = {
    { stem = "Left", label = "Left Text" },
    { stem = "Right", label = "Right Text" },
    { stem = "TopLeft", label = "Top Left Text" },
    { stem = "TopRight", label = "Top Right Text" },
    { stem = "BottomLeft", label = "Bottom Left Text" },
    { stem = "BottomRight", label = "Bottom Right Text" },
    { stem = "Center", label = "Center Text", first = 2 },
}
local XP_SLOTS = {}
for p = 1, #XP_POSITIONS do
    local pos = XP_POSITIONS[p]
    for n = pos.first or 1, 3 do
        XP_SLOTS[#XP_SLOTS + 1] = { key = "textSlot" .. pos.stem .. (n > 1 and n or ""), stem = pos.stem,
            label = pos.label }
    end
end

local function XPHolder()
    local h = rawget(_G, "EllesmereEAB_XPBar")
    if type(h) == "table" then return h end
    return nil
end

local function SlotFS(h, key)
    local slots = rawget(h, "_xpSlot")
    local rec = type(slots) == "table" and slots[key]
    if type(rec) == "table" and rec.kind then return rec.fs end
    return nil
end

local function DividerLabels(h)
    local host = rawget(h, "_divHost")
    if type(host) ~= "table" then return nil, 0 end
    local lbl, n = rawget(host, "_lbl"), rawget(host, "_nLbl")
    if type(lbl) ~= "table" or type(n) ~= "number" then return nil, 0 end
    return lbl, n
end

-- The XP Bar page names a position's second and third text "<label> 2" / "3"
-- (its texts that show something, counted in order; Center's first is the bar
-- text), in the reader's language: the row labels are built translated.
local RANKED = {}
local function RowLabel(label, rank)
    local t = RANKED[label]
    if not t then
        t = {}
        RANKED[label] = t
    end
    local s = t[rank]
    if not s then
        s = (rank > 1) and (L(label) .. " " .. rank) or L(label)
        t[rank] = s
    end
    return s
end
local function SlotRank(h, slot)
    local rank = 1
    if slot.stem == "Center" then
        local c = rawget(h, "_xpC")
        if type(c) == "table" and c.kind then rank = rank + 1 end
    end
    for i = 1, #XP_SLOTS do
        local d = XP_SLOTS[i]
        if d == slot then break end
        if d.stem == slot.stem and SlotFS(h, d.key) then rank = rank + 1 end
    end
    return rank
end
local function SlotNav(slot)
    return function()
        local h = XPHolder()
        if not h then return nil end
        return FOLDER, PAGE_XP, "CORE TEXT POSITIONS", RowLabel(slot.label, SlotRank(h, slot))
    end
end
local DIVIDER_NAV = { module = FOLDER, page = PAGE_XP, section = "CORE", highlight = "Divider Text" }

local XPT = {}
local function XPTextFrames()
    local n = 0
    local h = XPHolder()
    if h then
        for i = 1, #XP_SLOTS do
            local fs = SlotFS(h, XP_SLOTS[i].key)
            if fs and ShowsText(fs) then
                n = n + 1
                XPT[n] = fs
            end
        end
        local lbl, nl = DividerLabels(h)
        for i = 1, nl do
            local fs = lbl[i]
            if type(fs) == "table" and ShowsText(fs) then
                n = n + 1
                XPT[n] = fs
            end
        end
    end
    for i = #XPT, n + 1, -1 do XPT[i] = nil end
    return XPT
end

for i = 1, #XP_SLOTS do
    local slot = XP_SLOTS[i]
    local key = slot.key
    Add({ id = "ab.xp." .. key, label = slot.label, element = "ab.xpTexts",
        find = function(frame)
            local h = XPHolder()
            if h and SlotFS(h, key) == frame then return frame end
            return nil
        end,
        span = TextExtent, nav = SlotNav(slot) })
end
Add({ id = "ab.xpDivider", label = "Divider Text", element = "ab.xpTexts",
    find = function(frame)
        local h = XPHolder()
        if not h then return nil end
        local lbl, nl = DividerLabels(h)
        for i = 1, nl do
            if lbl[i] == frame then return frame end
        end
        return nil
    end,
    span = TextExtent, nav = DIVIDER_NAV })

-- The holder's own link (Audit): the text's.
local function XPTextsNav(ctx)
    local h = XPHolder()
    if not h then return nil end
    for i = 1, #XP_SLOTS do
        local slot = XP_SLOTS[i]
        if SlotFS(h, slot.key) == ctx.frame then
            return FOLDER, PAGE_XP, "CORE TEXT POSITIONS", RowLabel(slot.label, SlotRank(h, slot))
        end
    end
    return DIVIDER_NAV
end

-------------------------------------------------------------------------------
--  End caps (a holder per bar: its two caps)
-------------------------------------------------------------------------------
local function Chrome(key)
    local all = ns._abChrome
    local st = all and all[key]
    if type(st) == "table" then return st end
    return nil
end

local CAPS_KEYS = { "MainBar", "Bar2", "Bar3", "Bar4", "Bar5", "Bar6", "Bar7", "Bar8", "Bar9", "Bar10",
    "StanceBar", "PetBar", "MicroBar", "BagBar" }
local elements = {}

for c = 1, #CAPS_KEYS do
    local key = CAPS_KEYS[c]
    local extra = (key == "MicroBar" or key == "BagBar")
    local id = "ab.caps." .. key
    local list = {}
    local nav, label
    if extra then
        label = (key == "MicroBar") and "Micro Menu End Caps" or "Bag Bar End Caps"
        nav = { module = FOLDER, page = PAGE_MENU, section = "MICRO MENU & BAGS", highlight = label }
    else
        label = "End Caps"
        nav = { module = FOLDER, page = PAGE_BARS, section = "APPEARANCE", highlight = "End Caps", preSelect = SelectBar(key) }
    end
    elements[#elements + 1] = { id = id, label = BAR_LABEL[key], holder = true,
        frames = function()
            local st = Chrome(key)
            local n = 0
            if st and st.capsOn and st.capHost then
                if st.capL then n = n + 1; list[n] = st.capL end
                if st.capR then n = n + 1; list[n] = st.capR end
            end
            for i = #list, n + 1, -1 do list[i] = nil end
            return list
        end,
        nav = nav }
    Add({ id = "ab.capL." .. key, label = label, element = id,
        find = function(frame)
            local st = Chrome(key)
            if st and st.capL == frame then return frame end
            return nil
        end,
        nav = nav })
    Add({ id = "ab.capR." .. key, label = label, element = id,
        find = function(frame)
            local st = Chrome(key)
            if st and st.capR == frame then return frame end
            return nil
        end,
        nav = nav })
end

elements[#elements + 1] = { id = "ab.xpTexts", label = "XP Bar", holder = true,
    frames = XPTextFrames, nav = XPTextsNav }

-------------------------------------------------------------------------------
--  Paging Arrows (Action Bar 1's arrows and page number: one setting)
-------------------------------------------------------------------------------
local PAGING = {}
elements[#elements + 1] = { id = "ab.paging", label = "Paging Arrows",
    frames = function()
        local f = rawget(_G, "EABPagingFrame")
        PAGING[1] = type(f) == "table" and f or nil
        return PAGING
    end,
    nav = { module = FOLDER, page = PAGE_BARS, section = "BEHAVIOR & PAGING", highlight = "Paging Arrows",
        preSelect = SelectBar("MainBar") } }

-------------------------------------------------------------------------------
--  The micro menu and the bag bar (Blizzard's frames: Edit Mode places them;
--  Action Bars sets when they show)
-------------------------------------------------------------------------------
-- The micro menu's buttons, while they sit in their container (a vehicle or a
-- pet battle docks them in its own frame, where these settings do not reach).
local MICRO = {}
elements[#elements + 1] = { id = "ab.micro", label = "Micro Menu Bar",
    frames = function()
        local c, m = rawget(_G, "MicroMenuContainer"), rawget(_G, "MicroMenu")
        local f = nil
        if type(c) == "table" and type(m) == "table" and m:GetParent() == c then f = m end
        MICRO[1] = f
        return MICRO
    end,
    nav = { module = FOLDER, page = PAGE_MENU, section = "MICRO MENU & BAGS", highlight = "Micro Menu Visibility" } }

-- Each bag button on its own: retail's bar keeps its whole length while it is
-- collapsed, so its own box would hold empty slots.
local BAG_NAMES = { "MainMenuBarBackpackButton", "BagBarExpandToggle", "CharacterBag0Slot", "CharacterBag1Slot",
    "CharacterBag2Slot", "CharacterBag3Slot", "CharacterReagentBag0Slot", "KeyRingButton" }
local BAGS = {}
elements[#elements + 1] = { id = "ab.bags", label = "Bag Bar",
    frames = function()
        local n = 0
        for i = 1, #BAG_NAMES do
            local f = rawget(_G, BAG_NAMES[i])
            if type(f) == "table" then
                n = n + 1
                BAGS[n] = f
            end
        end
        for i = #BAGS, n + 1, -1 do BAGS[i] = nil end
        return BAGS
    end,
    nav = { module = FOLDER, page = PAGE_MENU, section = "MICRO MENU & BAGS", highlight = "Bag Bar Visibility" } }

-------------------------------------------------------------------------------
--  Blizzard's XP and reputation bars (Use Blizzard's Rep Bars: one switch for
--  both, on the Menu, Bags & Rep Bars page)
-------------------------------------------------------------------------------
local CONTAINERS = { "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer" }
local BLIZZ_NAV = { module = FOLDER, page = PAGE_MENU, section = "REPUTATION BAR", highlight = "Use Blizzard's Rep Bars" }
-- want: "xp", "favor" or "rep" (every other bar Blizzard shows there).
local function BlizzBars(want)
    local list = {}
    return function()
        local n = 0
        local p = Profile()
        local info = rawget(_G, "StatusTrackingBarInfo")
        local enum = type(info) == "table" and info.BarsEnum
        if p and p.useBlizzardDataBars and type(enum) == "table" then
            for i = 1, #CONTAINERS do
                local c = rawget(_G, CONTAINERS[i])
                local idx = type(c) == "table" and rawget(c, "shownBarIndex")
                if type(idx) == "number" and not IsSecret(idx) and idx ~= enum.None then
                    local kind = (idx == enum.Experience and "xp") or (idx == enum.HouseFavor and "favor") or "rep"
                    if kind == want then
                        n = n + 1
                        list[n] = c
                    end
                end
            end
        end
        for i = #list, n + 1, -1 do list[i] = nil end
        return list
    end
end
elements[#elements + 1] = { id = "ab.blizzXP", label = "XP Bar", frames = BlizzBars("xp"), nav = BLIZZ_NAV }
elements[#elements + 1] = { id = "ab.blizzRep", label = "Reputation Bar", frames = BlizzBars("rep"), nav = BLIZZ_NAV }
elements[#elements + 1] = { id = "ab.blizzFavor", label = "House Favor Bar", frames = BlizzBars("favor"), nav = BLIZZ_NAV }

-------------------------------------------------------------------------------
--  The Extra Action Button and the zone ability buttons (retail; their one
--  setting is Blizzard Skins+' Reskin Extra Action Buttons)
-------------------------------------------------------------------------------
local EXTRA = {}
elements[#elements + 1] = { id = "ab.extra", label = "Extra Action Button",
    frames = function()
        local n = 0
        local b = rawget(_G, "ExtraActionButton1")
        if type(b) == "table" then
            n = n + 1
            EXTRA[n] = b
        end
        local z = rawget(_G, "ZoneAbilityFrame")
        local sc = type(z) == "table" and rawget(z, "SpellButtonContainer")
        if type(sc) == "table" then
            n = n + 1
            EXTRA[n] = sc
        end
        for i = #EXTRA, n + 1, -1 do EXTRA[i] = nil end
        return EXTRA
    end,
    nav = function()
        if EllesmereUI.IS_FOREVER or not EllesmereUI._ModuleNS[SKIN] then return nil end
        return SKIN, PAGE_SKIN, "BLIZZARD BARS, POPUPS & BUTTONS", "Reskin Extra Action Buttons"
    end }

CTE.Register(FOLDER, {
    elements = elements,
    parts = parts,
})
