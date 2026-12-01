if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_LayoutSets.lua
--
--  The setup wizard's four whole-UI layout sets (Classic Center, Healer Hub,
--  Low Profile, Wide Angle) as data, and the pure resolver that turns a set
--  into Unlock Mode links and rects for one screen. No game state is read
--  here and nothing is written: the caller hands in the screen size, the
--  look, the element sizes, which elements exist and the frames a set never
--  moves (chat, minimap, quest tracker, Blizzard's micro menu, bag bar and
--  status bars). EllesmereUI_SetupWizard_Layout.lua draws the cards from it
--  and writes the picked set at Finish.
--
--  How a set holds on every screen: what hugs a screen edge is linked to that
--  edge (the Relative to Screen links, SCREEN_BOTTOM and kin, a cross-axis
--  edge for a corner); a formation (the bottom bars, the center column) is a
--  chain of point links between its elements with fixed gaps, rooted at one
--  element linked to the bottom edge. A root's height is worked out for this
--  screen when the set is written: a fraction of the screen, raised until
--  its chain clears the bars, the chat and Blizzard's bottom row under it.
--  So the game places every element from the real frame sizes at each login,
--  whatever the look or class, and only a root's height is the screen's.
--
--  A placement lists candidates; the resolver takes the first whose target
--  is placed, that stays on screen and overlaps nothing placed before it nor
--  a frame the set never moves (unless the candidate allows that one):
--    { to = key, p = point, tp = targetPoint, x = n, y = n }  point link
--    { scr = point, p = point, x = n, y = n }  screen link (p defaults to scr)
--  x / y: a number or a token: "FLOOR" (the bottom edge, above Blizzard's
--  bottom row where it lies under the element), ROOT (a formation's root),
--  UFX (the unit frames' distance from the column axis), WIDE (wide apart),
--  LEFTOF / TOPOF / UNDER (beside a frame the set never moves). with = settings the
--  module takes for that spot (the party frames fill up from the bottom
--  beside the player, centered in a row).
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end
local EUI_HOST_ADDON = ...
if type(EUI_HOST_ADDON) == "string" and EUI_HOST_ADDON:find("Standalone") ~= nil then return end

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local pairs, ipairs, type = pairs, ipairs, type

local LS = {}
EllesmereUI._LayoutSets = LS

local AB  = "EllesmereUIActionBars"
local UF  = "EllesmereUIUnitFrames"
local CDM = "EllesmereUICooldownManager"
local RB  = "EllesmereUIResourceBars"
local RF  = "EllesmereUIRaidFrames"
local DM  = "EllesmereUIDamageMeters"
local MM  = "EllesmereUIMinimap"
local CH  = "EllesmereUIChat"
local QT  = "EllesmereUIQuestTracker"
LS.FOLDERS = { AB, UF, CDM, RB, RF, DM, MM, CH, QT }

-- Every element a set may place, by its Unlock Mode key, and its module.
local KEY_FOLDER = {
    MainBar = AB, Bar2 = AB, Bar3 = AB, Bar4 = AB, Bar5 = AB, Bar6 = AB, Bar7 = AB, Bar8 = AB,
    StanceBar = AB, PetBar = AB,
    player = UF, target = UF, targettarget = UF, focus = UF, pet = UF, boss = UF,
    CDM_cooldowns = CDM, CDM_utility = CDM, CDM_buffs = CDM,
    ERB_Health = RB, ERB_Power = RB, ERB_ClassResource = RB, ERB_CastBar = RB,
    RF_RaidFrames = RF, RF_PartyFrames = RF,
    EDM_Win1 = DM,
    EBS_Minimap = MM, ECHAT_MainChat = CH, EQT_Tracker = QT,
}
LS.KEY_FOLDER = KEY_FOLDER

-- The frames the other sets never move (they build round them), by the
-- element each is: a set that places one of them (Forever Classic) leaves it
-- out of the frames it builds round, where its module is kept.
local ELEMENT_OBSTACLE = { EBS_Minimap = "minimap", ECHAT_MainChat = "chat", EQT_Tracker = "tracker" }
LS.ELEMENT_OBSTACLE = ELEMENT_OBSTACLE

-- The numbered bars a set may show; every one it does not list is hidden.
LS.NUMBERED_BARS = { "MainBar", "Bar2", "Bar3", "Bar4", "Bar5", "Bar6", "Bar7", "Bar8" }

-- Distances in UI units.
local EDGE  = 12   -- from a free screen edge
local CLEAR = 8    -- from a frame the set never moves
local SIDE  = 20   -- group frames and corners from the side edges
LS.EDGE, LS.CLEAR, LS.SIDE = EDGE, CLEAR, SIDE

-- What hangs off an element besides its own rect, for the overlap tests only
-- (the links use the frames' own rects): the target's cast bar and a row of
-- debuffs under it, the focus frame's cast bar.
local PADS = {
    target = { b = 38 },
    focus  = { b = 18 },
}
LS.PADS = PADS

-- Pairs that never show at once (party frames hide in a raid).
local ALLOW_PAIR = {
    RF_PartyFrames = { RF_RaidFrames = true },
    RF_RaidFrames  = { RF_PartyFrames = true },
}
LS.ALLOW_PAIR = ALLOW_PAIR

-------------------------------------------------------------------------------
--  Tokens
-------------------------------------------------------------------------------
-- Blizzard's bottom row: never covered.
local BOTTOM_ROW = { "micro", "bags", "status" }
-- What a center column stays above where it lies over it.
local STACK = { "MainBar", "Bar2", "Bar3", "Bar4", "Bar5", "StanceBar", "PetBar", "ERB_CastBar" }
local COLUMN_OBST = { "chat", "micro", "bags", "status" }

-- A formation's root: frac of the screen height above the bottom edge,
-- raised until no element of its chain (leaves aside) stands over one of
-- clear (elements) or obst (unmoved frames) it shares a column of the screen
-- with. Blizzard's bottom row and the clear elements always win; the chat and
-- the meter lift a root by at most SOFT_LIFT of the screen height (a narrow
-- screen keeps the column near the character and the overlap is reported).
local SOFT = { "EDM_Win1" }
local SOFT_LIFT = 0.12
local function ROOT(frac, clear, obst, gap)
    return { root = true, frac = frac, clear = clear or STACK, soft = SOFT, obst = obst or COLUMN_OBST,
             gap = gap or 12 }
end
-- The bottom bars' root: on the bottom edge, above Blizzard's bottom row.
local function BASE()
    local r = ROOT(0, {}, BOTTOM_ROW, CLEAR)
    r.soft = {}
    return r
end
local function UFX(sign, rows) return { ufx = sign, rows = rows } end
local function LEFTOF(name, gap) return { leftOf = name, gap = gap or 24 } end
local function TOPOF(name, off) return { topOf = name, off = off or 0 } end
local function UNDER(name, gap) return { under = name, gap = gap or CLEAR } end
local function WIDE(sign) return { wide = sign } end
-- Raid & Party Frames' Grow party frames setting for a spot: up from the
-- bottom of the five slots, or centered in them.
local UP = { partyFlipGrowth = true }
local CENTERED = { partyFlipGrowth = "centered" }

-------------------------------------------------------------------------------
--  The sets
--  eui:  sizes the set gives on the EllesmereUI look only (the arrangement's
--        own numbers: button size, icon sizes, bar widths, group frame size,
--        meter size); a short screen takes them smaller (LS.EuiSizes). The
--        stock looks keep every size.
--  ab:   the numbered bars it shows, each { rows }; Stance and Pet always.
--  cdm:  per bar { grow, rows }.
--  rf:   raid growth and the party frames' direction.
--  ufx:  the unit frames' least distance from the column axis.
--  caps: the bars that carry Action Bar 1's end caps (left, right).
--  leaf: a placement that follows its chain but never raises it.
--  name: the set's English name (the step's cards translate their words).
-------------------------------------------------------------------------------
--  looks:    the looks a set is offered under (nil: every look).
--  overlap:  pairs of elements that may overlap (the stock art's own).
--  cdmCount: icons a cooldown bar is sized for, where the set's differ.
--  qt:       the WoW Forever quest tracker's width and most height, written
--            with its spot (a spot of its own stops it taking Blizzard's).
--  own:      a placement written as the element's own saved spot alone, no
--            link (the minimap, chat and the quest tracker keep theirs so).
--  tooltipAboveMeter: Blizzard Skins+' fixed tooltip box right above the
--            damage meter, their right edges in line (the box's own saved
--            spot: the tooltip element takes no link; the wizard's
--            Layout.WriteTooltip).
local SETS = {}
LS.SETS = SETS
LS.ORDER = { "classic", "healer", "lowprofile", "wide", "foreverclassic" }

-- Whether a set is offered under a look.
function LS.Offered(id, look)
    local s = SETS[id]
    if s == nil then return false end
    -- A set built round one client's own frames (Forever Classic: WoW
    -- Forever's Edit Mode spots), read live so a harness can switch clients.
    if s.foreverOnly and EllesmereUI.IS_FOREVER ~= true then return false end
    return s.looks == nil or s.looks[look] == true
end

-- Boss frames: left of the quest tracker, their tops level with it, else
-- higher up beside it, else the game's own spot under the minimap (over the
-- tracker, as Blizzard's boss frames sit).
local function Boss()
    return { "boss", leaf = true,
        { scr = "TOPRIGHT", x = LEFTOF("tracker", 24), y = TOPOF("tracker") },
        { scr = "TOPRIGHT", x = LEFTOF("tracker", 24), y = TOPOF("minimap", -24) },
        { scr = "TOPRIGHT", x = LEFTOF("tracker", 24), y = UNDER("databars") },
        { scr = "TOPRIGHT", x = LEFTOF("tracker", 24), y = -SIDE },
        { scr = "TOPRIGHT", x = -60, y = -250, allow = { "tracker" } },
        { scr = "TOPRIGHT", x = -10, y = -250, allow = { "tracker", "minimap" } },
        { scr = "TOPRIGHT", x = -10, y = -SIDE, allow = { "tracker", "minimap" } } }
end
-- The meter: the bottom right corner, above Blizzard's bags; narrower on
-- the EllesmereUI look where a frame stands in its way.
local function Meter()
    return { "EDM_Win1", leaf = true,
        { scr = "BOTTOMRIGHT", x = -EDGE, y = "FLOOR" },
        { scr = "BOTTOMRIGHT", x = -EDGE, y = "FLOOR", fitW = 200 } }
end
-- Focus: right of the target, else over the target of target, else over the
-- player.
local function Focus(gap)
    return { "focus", leaf = true,
        { to = "target", p = "TOPLEFT", tp = "TOPRIGHT", x = gap or 30 },
        { to = "targettarget", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 24 },
        { to = "player", p = "BOTTOMLEFT", tp = "TOPLEFT", y = 24 } }
end

-- The column above a root: power, class resource, health, then the buffs
-- bar, each on the one under it (a missing one is skipped).
local function ResourceStack(base, gap, rootFrac)
    return {
        { "ERB_Power",
            { to = base, p = "BOTTOM", tp = "TOP", y = gap },
            { scr = "BOTTOM", y = ROOT(rootFrac) } },
        { "ERB_ClassResource",
            { to = "ERB_Power", p = "BOTTOM", tp = "TOP", y = 3 },
            { to = base, p = "BOTTOM", tp = "TOP", y = gap },
            { scr = "BOTTOM", y = ROOT(rootFrac) } },
        { "ERB_Health",
            { to = "ERB_ClassResource", p = "BOTTOM", tp = "TOP", y = 3 },
            { to = "ERB_Power", p = "BOTTOM", tp = "TOP", y = 3 },
            { to = base, p = "BOTTOM", tp = "TOP", y = gap },
            { scr = "BOTTOM", y = ROOT(rootFrac) } },
    }
end

local function Append(list, more)
    for i = 1, #more do list[#list + 1] = more[i] end
    return list
end

-- 1. Classic Center: three full bars at the bottom, the cooldowns and
--    resources in one column under the character, player and target either
--    side of it, the party beside the player, the raid in the top left.
SETS.classic = {
    id = "classic", name = "Classic Center",
    eui = { ab = 40, small = 28, cd = 42, ut = 34, bf = 30, rb = 230, cast = 230,
            rf = { 110, 52 }, dm = { 330, 150 } },
    ufx = 248,
    ab = { MainBar = { rows = 1 }, Bar2 = { rows = 1 }, Bar3 = { rows = 1 } },
    cdm = { cooldowns = { grow = "CENTER", rows = 1 }, utility = { grow = "CENTER", rows = 1 },
            buffs = { grow = "CENTER", rows = 1 } },
    rf = { groupGrowth = "RIGHT", unitGrowth = "DOWN", partyHorizontal = false },
    shiftNoResource = "Down",
}
SETS.classic.place = Append({
    { "MainBar",   { scr = "BOTTOM", y = BASE() } },
    { "Bar2",      { to = "MainBar", p = "BOTTOM", tp = "TOP", y = 4 } },
    { "Bar3",      { to = "Bar2", p = "BOTTOM", tp = "TOP", y = 4 } },
    { "StanceBar", { to = "Bar3", p = "BOTTOMLEFT", tp = "TOPLEFT", y = 4 } },
    { "PetBar",    { to = "Bar3", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 4 } },
    { "CDM_cooldowns", { scr = "BOTTOM", y = ROOT(0.30) } },
    { "CDM_utility",   { to = "CDM_cooldowns", p = "TOP", tp = "BOTTOM", y = -4 } },
    { "ERB_CastBar",
        { to = "CDM_utility", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "CDM_cooldowns", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "Bar3", p = "BOTTOM", tp = "TOP", y = 46 } },
}, ResourceStack("CDM_cooldowns", 6, 0.31))
Append(SETS.classic.place, {
    { "CDM_buffs",
        { to = "ERB_Health", p = "BOTTOM", tp = "TOP", y = 6 },
        { to = "ERB_ClassResource", p = "BOTTOM", tp = "TOP", y = 6 },
        { to = "ERB_Power", p = "BOTTOM", tp = "TOP", y = 6 },
        { to = "CDM_cooldowns", p = "BOTTOM", tp = "TOP", y = 6 } },
    { "player",
        { to = "CDM_cooldowns", p = "TOPRIGHT", tp = "TOP", x = UFX(-1) },
        { to = "ERB_Power", p = "TOPRIGHT", tp = "TOP", x = UFX(-1) },
        { scr = "BOTTOM", p = "TOPRIGHT", x = UFX(-1), y = ROOT(0.36) } },
    { "target",
        { to = "CDM_cooldowns", p = "TOPLEFT", tp = "TOP", x = UFX(1) },
        { to = "ERB_Power", p = "TOPLEFT", tp = "TOP", x = UFX(1) },
        { to = "player", p = "TOPLEFT", tp = "TOPRIGHT", x = UFX(2) } },
    { "targettarget", leaf = true, { to = "target", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 6 } },
    Meter(),
    Boss(),
    Focus(30),
    { "pet", leaf = true,
        { to = "player", p = "TOPLEFT", tp = "BOTTOMLEFT", y = -8 },
        { to = "player", p = "TOPRIGHT", tp = "TOPLEFT", x = -10 } },
    { "RF_RaidFrames", leaf = true, { scr = "TOPLEFT", x = SIDE, y = -SIDE } },
    { "RF_PartyFrames", leaf = true,
        { to = "player", p = "BOTTOMRIGHT", tp = "BOTTOMLEFT", x = -14, with = UP },
        { scr = "TOPLEFT", x = SIDE, y = -SIDE } },
})

-- 2. Healer Hub (owner 2026-11-29: "the raid frames below the unit frames with
--    action bar in the middle and cdm bar above action bar. so basically my
--    ellesmereui layout"): one bar in the middle with your frames on either
--    side of it, the stance and pet bars on its ends, the cast bar, resources
--    and cooldowns stacked over them, and the group frames right under it in
--    rows of five, groups growing down. The bar is the root: it rises until
--    the group frames under it clear the bottom edge and Blizzard's bottom row.
-- The room over the bar the stance and pet bars take, under the column.
local HUB_LIFT = 42
-- How far the healer frames stand from the axis: clear of the bar and of the
-- group frames under it (the target's cast bar and debuffs hang down beside
-- them; the stock looks' group frames are wider than the bar).
local HUB_ROWS = { "MainBar", "RF_RaidFrames", "RF_PartyFrames" }
SETS.healer = {
    id = "healer", name = "Healer Hub",
    eui = { ab = 38, small = 26, cd = 34, ut = 28, bf = 28, rb = 240, cast = 200,
            rf = { 96, 42 }, dm = { 300, 150 } },
    ufx = 200,
    ab = { MainBar = { rows = 1 } },
    cdm = { cooldowns = { grow = "CENTER", rows = 1 }, utility = { grow = "LEFT", rows = 1 },
            buffs = { grow = "RIGHT", rows = 1 } },
    rf = { groupGrowth = "DOWN", unitGrowth = "RIGHT", partyHorizontal = true },
    shiftNoResource = "Down",
}
-- A column element: on the nearest of under that is placed (each name with
-- its gap), else the lift over the bar, else over the group frames (no bar),
-- else a root of its own (neither).
local function OnHub(key, under)
    local e = { key }
    for i = 1, #under, 2 do
        e[#e + 1] = { to = under[i], p = "BOTTOM", tp = "TOP", y = under[i + 1] }
    end
    e[#e + 1] = { to = "MainBar", p = "BOTTOM", tp = "TOP", y = HUB_LIFT }
    e[#e + 1] = { to = "RF_RaidFrames", p = "BOTTOM", tp = "TOP", y = HUB_LIFT }
    e[#e + 1] = { scr = "BOTTOM", y = ROOT(0.30) }
    return e
end
SETS.healer.place = {
    { "MainBar",   { scr = "BOTTOM", y = ROOT(0.20, {}) } },
    { "RF_RaidFrames",
        { to = "MainBar", p = "TOP", tp = "BOTTOM", y = -14 },
        { scr = "BOTTOM", p = "TOP", y = ROOT(0.22, {}) } },
    { "RF_PartyFrames",
        { to = "MainBar", p = "TOP", tp = "BOTTOM", y = -14, with = CENTERED },
        { scr = "BOTTOM", p = "TOP", y = ROOT(0.22, {}), with = CENTERED } },
    { "StanceBar", { to = "MainBar", p = "BOTTOMLEFT", tp = "TOPLEFT", y = 4 } },
    { "PetBar",    { to = "MainBar", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 4 } },
    OnHub("ERB_CastBar", {}),
    OnHub("ERB_Power", { "ERB_CastBar", 6 }),
    OnHub("ERB_ClassResource", { "ERB_Power", 3, "ERB_CastBar", 6 }),
    OnHub("ERB_Health", { "ERB_ClassResource", 3, "ERB_Power", 3, "ERB_CastBar", 6 }),
    OnHub("CDM_cooldowns", { "ERB_Health", 6, "ERB_ClassResource", 6, "ERB_Power", 6, "ERB_CastBar", 6 }),
    { "CDM_utility",   { to = "CDM_cooldowns", p = "RIGHT", tp = "LEFT", x = -12 } },
    { "CDM_buffs",     { to = "CDM_cooldowns", p = "LEFT", tp = "RIGHT", x = 12 } },
    { "player",
        { to = "MainBar", p = "RIGHT", tp = "CENTER", x = UFX(-1, HUB_ROWS) },
        { to = "RF_RaidFrames", p = "BOTTOMRIGHT", tp = "TOP", x = UFX(-1, HUB_ROWS), y = 14 },
        { scr = "BOTTOM", p = "BOTTOMRIGHT", x = UFX(-1, HUB_ROWS), y = ROOT(0.28) } },
    { "target",
        { to = "MainBar", p = "LEFT", tp = "CENTER", x = UFX(1, HUB_ROWS) },
        { to = "RF_RaidFrames", p = "BOTTOMLEFT", tp = "TOP", x = UFX(1, HUB_ROWS), y = 14 },
        { to = "player", p = "TOPLEFT", tp = "TOPRIGHT", x = UFX(2, HUB_ROWS) } },
    { "targettarget", leaf = true, { to = "target", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 6 } },
    Meter(),
    Boss(),
    Focus(30),
    { "pet", leaf = true,
        { to = "player", p = "TOPLEFT", tp = "BOTTOMLEFT", y = -8 },
        { to = "player", p = "TOPRIGHT", tp = "TOPLEFT", x = -10 } },
}

-- 3. Low Profile: the bottom of the screen left free: two smaller bars hang
--    right under the cooldowns, close to the character, the frames tight
--    beside the column, the group frames out of the way in the top left.
local LOW_ROWS = { "CDM_cooldowns", "ERB_Power", "ERB_ClassResource", "ERB_Health", "Bar2", "MainBar" }
SETS.lowprofile = {
    id = "lowprofile", name = "Low Profile",
    eui = { ab = 36, small = 22, cd = 36, ut = 30, bf = 28, rb = 200, cast = 200,
            rf = { 100, 44 }, dm = { 300, 130 } },
    ufx = 214,
    ab = { MainBar = { rows = 1 }, Bar2 = { rows = 1 } },
    cdm = { cooldowns = { grow = "CENTER", rows = 1 }, utility = { grow = "CENTER", rows = 1 },
            buffs = { grow = "CENTER", rows = 1 } },
    rf = { groupGrowth = "RIGHT", unitGrowth = "DOWN", partyHorizontal = false },
    shiftNoResource = "Down",
}
SETS.lowprofile.place = Append({
    { "CDM_cooldowns", { scr = "BOTTOM", y = ROOT(0.33, {}) } },
    { "CDM_utility",   { to = "CDM_cooldowns", p = "TOP", tp = "BOTTOM", y = -4 } },
    { "Bar2",
        { to = "CDM_utility", p = "TOP", tp = "BOTTOM", y = -8 },
        { to = "CDM_cooldowns", p = "TOP", tp = "BOTTOM", y = -8 },
        { scr = "BOTTOM", y = ROOT(0.26, {}) } },
    { "MainBar",
        { to = "Bar2", p = "TOP", tp = "BOTTOM", y = -4 },
        { scr = "BOTTOM", y = ROOT(0.24, {}) } },
    { "StanceBar", { to = "MainBar", p = "TOPLEFT", tp = "BOTTOMLEFT", y = -4 } },
    { "PetBar",    { to = "MainBar", p = "TOPRIGHT", tp = "BOTTOMRIGHT", y = -4 } },
    { "ERB_CastBar",
        { to = "MainBar", p = "TOP", tp = "BOTTOM", y = -36 },
        { to = "CDM_utility", p = "TOP", tp = "BOTTOM", y = -8 },
        { scr = "BOTTOM", y = ROOT(0.22, {}) } },
}, ResourceStack("CDM_cooldowns", 5, 0.33))
Append(SETS.lowprofile.place, {
    { "CDM_buffs",
        { to = "ERB_Health", p = "BOTTOM", tp = "TOP", y = 5 },
        { to = "ERB_ClassResource", p = "BOTTOM", tp = "TOP", y = 5 },
        { to = "ERB_Power", p = "BOTTOM", tp = "TOP", y = 5 },
        { to = "CDM_cooldowns", p = "BOTTOM", tp = "TOP", y = 5 } },
    { "player",
        { to = "CDM_cooldowns", p = "TOPRIGHT", tp = "TOP", x = UFX(-1, LOW_ROWS) },
        { to = "ERB_Power", p = "TOPRIGHT", tp = "TOP", x = UFX(-1, LOW_ROWS) },
        { scr = "BOTTOM", p = "TOPRIGHT", x = UFX(-1, LOW_ROWS), y = ROOT(0.38, {}) } },
    { "target",
        { to = "CDM_cooldowns", p = "TOPLEFT", tp = "TOP", x = UFX(1, LOW_ROWS) },
        { to = "ERB_Power", p = "TOPLEFT", tp = "TOP", x = UFX(1, LOW_ROWS) },
        { to = "player", p = "TOPLEFT", tp = "TOPRIGHT", x = UFX(2, LOW_ROWS) } },
    { "targettarget", leaf = true, { to = "target", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 6 } },
    Meter(),
    Boss(),
    Focus(24),
    { "pet", leaf = true,
        { to = "player", p = "BOTTOMLEFT", tp = "TOPLEFT", y = 6 },
        { to = "player", p = "TOPRIGHT", tp = "TOPLEFT", x = -10 } },
    { "RF_RaidFrames", leaf = true, { scr = "TOPLEFT", x = SIDE, y = -SIDE } },
    { "RF_PartyFrames", leaf = true,
        { to = "player", p = "BOTTOMRIGHT", tp = "BOTTOMLEFT", x = -14, with = UP },
        { scr = "TOPLEFT", x = SIDE, y = -SIDE } },
})

-- 4. Wide Angle: symmetric and spread out for big and ultrawide screens: a
--    wall of three bars with a square block on each side, two cooldown grids
--    meeting in the middle, the frames far out toward the edges.
SETS.wide = {
    id = "wide", name = "Wide Angle",
    eui = { ab = 40, small = 28, cd = 38, ut = 38, bf = 30, rb = 200, cast = 240,
            rf = { 116, 54 }, dm = { 360, 160 } },
    ufx = 300,
    wide = { wf = 0.22, hf = 0.40 },
    ab = { MainBar = { rows = 1 }, Bar2 = { rows = 1 }, Bar3 = { rows = 1 },
           Bar4 = { rows = 3 }, Bar5 = { rows = 3 } },
    caps = { "Bar4", "Bar5" },
    cdm = { cooldowns = { grow = "LEFT", rows = 2 }, utility = { grow = "RIGHT", rows = 2 },
            buffs = { grow = "CENTER", rows = 1 } },
    rf = { groupGrowth = "RIGHT", unitGrowth = "DOWN", partyHorizontal = false },
}
SETS.wide.place = {
    { "MainBar",   { scr = "BOTTOM", y = BASE() } },
    { "Bar2",      { to = "MainBar", p = "BOTTOM", tp = "TOP", y = 4 } },
    { "Bar3",      { to = "Bar2", p = "BOTTOM", tp = "TOP", y = 4 } },
    { "Bar4",      { to = "MainBar", p = "BOTTOMRIGHT", tp = "BOTTOMLEFT", x = -12 } },
    { "Bar5",      { to = "MainBar", p = "BOTTOMLEFT", tp = "BOTTOMRIGHT", x = 12 } },
    { "StanceBar", { to = "Bar3", p = "BOTTOMLEFT", tp = "TOPLEFT", y = 4 } },
    { "PetBar",    { to = "Bar3", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 4 } },
    { "CDM_cooldowns", { scr = "BOTTOM", p = "BOTTOMRIGHT", x = -6, y = ROOT(0.27) } },
    { "CDM_utility",
        { to = "CDM_cooldowns", p = "BOTTOMLEFT", tp = "BOTTOMRIGHT", x = 12 },
        { scr = "BOTTOM", p = "BOTTOMLEFT", x = 6, y = ROOT(0.27) } },
    { "ERB_Power",
        { to = "CDM_cooldowns", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 6 },
        { scr = "BOTTOM", p = "BOTTOMRIGHT", x = -6, y = ROOT(0.30) } },
    { "ERB_ClassResource",
        { to = "ERB_Power", p = "BOTTOMLEFT", tp = "BOTTOMRIGHT", x = 12 },
        { to = "CDM_utility", p = "BOTTOMLEFT", tp = "TOPLEFT", y = 6 },
        { scr = "BOTTOM", p = "BOTTOMLEFT", x = 6, y = ROOT(0.30) } },
    { "ERB_Health",
        { to = "ERB_Power", p = "BOTTOM", tp = "TOP", y = 3 },
        { to = "CDM_cooldowns", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 6 },
        { scr = "BOTTOM", p = "BOTTOMRIGHT", x = -6, y = ROOT(0.30) } },
    { "ERB_CastBar",
        { to = "ERB_ClassResource", p = "BOTTOM", tp = "TOPLEFT", x = -6, y = 8 },
        { to = "ERB_Health", p = "BOTTOM", tp = "TOPRIGHT", x = 6, y = 8 },
        { to = "ERB_Power", p = "BOTTOM", tp = "TOPRIGHT", x = 6, y = 8 },
        { to = "CDM_cooldowns", p = "BOTTOM", tp = "TOPRIGHT", x = 6, y = 8 },
        { scr = "BOTTOM", y = ROOT(0.33) } },
    { "CDM_buffs",
        { to = "ERB_CastBar", p = "BOTTOM", tp = "TOP", y = 6 },
        { to = "ERB_ClassResource", p = "BOTTOM", tp = "TOPLEFT", x = -6, y = 8 },
        { to = "CDM_cooldowns", p = "BOTTOM", tp = "TOPRIGHT", x = 6, y = 8 } },
    { "player",
        { to = "CDM_cooldowns", p = "BOTTOMRIGHT", tp = "BOTTOMRIGHT", x = WIDE(-1), y = 30 },
        { scr = "BOTTOM", p = "BOTTOMRIGHT", x = WIDE(-1), y = ROOT(0.30) } },
    { "target",
        { to = "CDM_utility", p = "BOTTOMLEFT", tp = "BOTTOMLEFT", x = WIDE(1), y = 30 },
        { to = "player", p = "BOTTOMLEFT", tp = "BOTTOMRIGHT", x = WIDE(2) } },
    { "targettarget", leaf = true, { to = "target", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 6 } },
    Meter(),
    Boss(),
    Focus(30),
    { "pet", leaf = true,
        { to = "player", p = "TOPLEFT", tp = "BOTTOMLEFT", y = -8 },
        { to = "player", p = "BOTTOMLEFT", tp = "TOPLEFT", y = 6 } },
    { "RF_RaidFrames", leaf = true, { scr = "TOPLEFT", x = SIDE, y = -SIDE } },
    { "RF_PartyFrames", leaf = true,
        { to = "player", p = "BOTTOMRIGHT", tp = "BOTTOMLEFT", x = -16, with = UP },
        { scr = "LEFT", x = SIDE, y = 0, with = CENTERED },
        { scr = "TOPLEFT", x = SIDE, y = -SIDE } },
}

-- 5. Forever Classic (owner 2026-11-29: "my current profile in wow forever
--    savedvariables should be a layout ONLY for wow forever theme as the
--    default selected theme called 'Forever Classic'"): the owner's own WoW
--    Forever profile, measured on its screen (2133 x 1200 units) and linked
--    so the game lands every element there on that screen and keeps the
--    arrangement on others. The bars stand where WoW Forever's Edit Mode has
--    them: bar 1 left of the micro menu on the bottom edge (its end cap out
--    to the bag bar), bars 2 and 3 side by side over Blizzard's XP bars, the
--    stance and pet bars on bar 2's left end, bar 4 upright on the right
--    edge; the cooldowns in a column in the middle (utility, cooldowns,
--    buffs), the player and target either side of it above them, the focus
--    right of the target; the minimap, chat and quest tracker at the
--    profile's own spots (the owner's fixes the same day: "minimap + chat +
--    quest tracker + right screen side action bar need their starting
--    positions fixed"), each from its own screen corner. What it does not
--    place keeps the module's own default, as that profile does (the group
--    frames, the meter, the boss frames, Resource Bars). Built round
--    Blizzard's Edit Mode Modern preset, which Finish makes the active
--    layout (the owner's moves of the same day, made under it: chat 16 px
--    right, bars 2 and 3 20 px lower, bar 2 16 px right of that, bar 3 14
--    px nearer bar 2, the minimap 10 px right and 5 up; px on the owner's
--    screen, 0.8333 units each). Offered under every look on WoW Forever
--    (owner the same day: "make this same forever classic layout available
--    for the other 3 styles"), never on retail.
local FC_CLEAR = { "MainBar", "Bar2", "Bar3", "Bar4", "StanceBar", "PetBar", "ERB_CastBar",
                   "CDM_utility", "CDM_cooldowns", "CDM_buffs", "ECHAT_MainChat" }
SETS.foreverclassic = {
    id = "foreverclassic", name = "Forever Classic",
    foreverOnly = true,
    -- Finish makes Blizzard's Edit Mode Modern preset the active layout and
    -- places the set round that preset's micro menu, bags and XP bars
    -- (LS.DefaultObstacles), not round where the current layout has them.
    editMode = "modern",
    -- Bar 1, the micro menu and the bags in one row need about 1190 units
    -- of width, bar 4 upright 562 of height (the largest UI scale on a
    -- 1080p screen has 1187 x 668): offered only where it all fits.
    fitOnly = true,
    ufx = 220,
    ab = { MainBar = { rows = 1, grow = "center" }, Bar2 = { rows = 1, grow = "center" },
           Bar3 = { rows = 1, grow = "center" }, Bar4 = { rows = 1, grow = "center", vertical = true } },
    caps = { false, "BagBar" },
    -- WoW Forever's classes track fewer cooldowns than retail's.
    cdmCount = { cooldowns = 8 },
    -- Bars 2 and 3 sit over one of Blizzard's XP and reputation bars (the
    -- owner's spot): a second one shown at once lies under their bottom edge.
    statusRoom = 1,
    qt = { width = 277, maxHeight = 768 },
    -- The tooltip right above the meter, right edges in line (owner 2026-11-30).
    tooltipAboveMeter = true,
    -- The target of target over the target frame's top edge, as WoW Forever's
    -- own frames and the module's default sit.
    overlap = { targettarget = { target = true }, target = { targettarget = true } },
}
SETS.foreverclassic.place = {
    { "MainBar",   { scr = "BOTTOM", p = "BOTTOMRIGHT", x = LEFTOF("micro", 4.5), y = 2 } },
    -- Point links are whole units: 22 + 13.33 and 42 - 16.67; 22 - 11.67.
    { "Bar2",      { to = "MainBar", p = "BOTTOMLEFT", tp = "TOPLEFT", x = 35, y = 25 } },
    { "Bar3",      { to = "Bar2", p = "BOTTOMLEFT", tp = "BOTTOMRIGHT", x = 10 } },
    { "StanceBar", { to = "Bar2", p = "BOTTOMLEFT", tp = "TOPLEFT", x = 8, y = 3 } },
    { "PetBar",    { to = "StanceBar", p = "BOTTOMLEFT", tp = "TOPLEFT", y = 4 } },
    { "Bar4",      { scr = "RIGHT", x = 0, y = -23 } },
    -- Chat centered 275 from the left edge and 221.5 up; where that meets the
    -- stance and pet bars (a screen narrower than the owner's), right above them.
    { "ECHAT_MainChat", own = true, leaf = true,
        { scr = "BOTTOMLEFT", p = "CENTER", x = 275, y = 221.5 },
        { scr = "BOTTOMLEFT", p = "BOTTOM", x = 275, y = 213 } },
    { "EBS_Minimap", own = true, leaf = true, { scr = "TOPRIGHT", p = "CENTER", x = -118.33, y = -124 } },
    { "EQT_Tracker", own = true, leaf = true, { scr = "TOPRIGHT", p = "TOPLEFT", x = -341.67, y = -344.17 } },
    { "CDM_utility",   { scr = "BOTTOM", y = ROOT(0.20625) } },
    { "CDM_cooldowns", { to = "CDM_utility", p = "BOTTOM", tp = "TOP", y = 4 } },
    { "CDM_buffs",     { to = "CDM_cooldowns", p = "BOTTOM", tp = "TOP", y = 5 } },
    { "player",
        { scr = "BOTTOM", p = "BOTTOMRIGHT", x = UFX(-1, {}), y = ROOT(0.3104, FC_CLEAR) } },
    { "target",
        { to = "player", p = "BOTTOMLEFT", tp = "BOTTOMRIGHT", x = 441, y = -6 },
        { scr = "BOTTOM", p = "BOTTOMLEFT", x = UFX(1, {}), y = ROOT(0.305, FC_CLEAR) } },
    { "targettarget", leaf = true, { to = "target", p = "BOTTOMRIGHT", tp = "TOPRIGHT", x = 18, y = -9 } },
    Focus(46),
    { "pet", leaf = true,
        { to = "player", p = "TOPLEFT", tp = "BOTTOMLEFT", x = 50, y = -6 },
        { to = "player", p = "TOPRIGHT", tp = "TOPLEFT", x = -10 } },
}

-------------------------------------------------------------------------------
--  Sizes. The EllesmereUI look takes the set's sizes, smaller on a short
--  screen (the bars, frames and meter of a 768 unit tall screen at four
--  fifths); the stock looks keep every size. Units at UIParent's scale.
-------------------------------------------------------------------------------
-- The factor a screen H units tall takes the set's own sizes by.
function LS.Compact(H)
    if not H or H >= 1000 then return 1 end
    local f = H / 1000
    if f < 0.8 then f = 0.8 end
    return f
end

-- The set's EllesmereUI look sizes for a screen H units tall (a new table).
function LS.EuiSizes(set, H)
    local e, f = set.eui or {}, LS.Compact(H)
    local function S(v, lo) if not v then return nil end return max(lo or 1, floor(v * f + 0.5)) end
    local out = {
        ab = S(e.ab, 24), small = S(e.small, 20), cd = S(e.cd, 24), ut = S(e.ut, 20), bf = S(e.bf, 20),
        rb = S(e.rb, 150), cast = S(e.cast, 150),
        ufx = S(set.ufx, 160),
        -- The boss frames' step (Unit Frames' Boss Spacing): a frame and its
        -- cast bar never closer than 58.
        bossStep = S(LS.BOSS_STEP, 58),
    }
    -- A short screen narrows the unit frames' bars too (Bar Width, the
    -- portrait kept): written only then, the defaults stay untouched.
    if f < 1 then
        out.uf = {}
        for unit, bw in pairs(LS.UF_BAR_W) do out.uf[unit] = max(90, floor(bw * f + 0.5)) end
    end
    if e.rf then out.rf = { S(e.rf[1], 72), S(e.rf[2], 32) } end
    if e.dm then out.dm = { S(e.dm[1], 220), S(e.dm[2], 100) } end
    return out
end

-- Icons a cooldown bar is sized for (a class with more grows it).
LS.CDM_COUNT = { cooldowns = 10, utility = 6, buffs = 6 }
function LS.CdmCount(set, bk)
    return (set and set.cdmCount and set.cdmCount[bk]) or LS.CDM_COUNT[bk] or 6
end
local STOCK_CDM = { cooldowns = 50, utility = 30, buffs = 40 }
-- The unit frames as drawn: the EllesmereUI look's defaults, the stock looks'
-- art (the frame minus its transparent rim, what a point link measures).
local STOCK_UF = {
    player = { 194, 68 }, target = { 191, 65 }, focus = { 191, 65 },
    targettarget = { 120, 49 }, pet = { 120, 49 }, bossFrame = { 191, 65 },
}
local EUI_UF = {
    player = { 233, 52 }, target = { 233, 52 }, focus = { 200, 40 },
    targettarget = { 101, 25 }, pet = { 101, 25 }, bossFrame = { 160, 40 },
}
LS.STOCK_UF, LS.EUI_UF = STOCK_UF, EUI_UF
-- The unit frames' bar widths (frameWidth) and what the frame adds to it (an
-- attached portrait): the EllesmereUI look's defaults.
LS.UF_BAR_W = { player = 181, target = 181, focus = 160, boss = 160 }
LS.UF_EXTRA_W = { player = 52, target = 52, focus = 40, boss = 0 }
LS.BOSS_STEP, LS.BOSS_CAST = 80, 14
LS.RF_DEFAULT = { 125, 60 }
LS.DM_DEFAULT = { 375, 150 }
-- The minimap's map (a WoW Forever install takes Blizzard's, 198), the main
-- chat window, the quest tracker's width and the height it is checked at.
LS.MAP_DEFAULT = 198
LS.CHAT_DEFAULT = { 430, 170 }
LS.TRACKER_DEFAULT = { 260, 240 }

-- Width and height of a bar of n buttons of size s in rows (horizontal).
local function BarDims(n, rows, s, pad)
    rows = max(1, rows or 1)
    local cols = ceil(n / rows)
    rows = ceil(n / cols)
    return cols * s + (cols - 1) * pad, rows * s + (rows - 1) * pad
end
LS.BarDims = BarDims

-- The raid container's base (4 group) footprint and the party container.
function LS.RaidFootprint(fw, fh, unitGrowth, groupGrowth, cs, gs)
    cs, gs = cs or -1, gs or -1
    local vUnit = unitGrowth == "DOWN" or unitGrowth == "UP"
    local gw, gh
    if vUnit then gw, gh = fw, 5 * fh + 4 * cs else gw, gh = 5 * fw + 4 * cs, fh end
    if groupGrowth == "DOWN" or groupGrowth == "UP" then
        return gw, 4 * gh + 3 * gs
    end
    return 4 * gw + 3 * gs, gh
end
function LS.PartyFootprint(fw, fh, horizontal, cs)
    cs = cs or -1
    if horizontal then return 5 * fw + 4 * cs, fh end
    return fw, 5 * fh + 4 * cs
end

-- Nominal size of key for a set on a look ("eui" or a stock look) on a
-- screen H units tall.
function LS.NominalSize(key, set, look, forever, H)
    local eui = look == "eui"
    local e = eui and LS.EuiSizes(set, H) or {}
    local f = KEY_FOLDER[key]
    if f == AB then
        if key == "StanceBar" then return BarDims(6, 1, e.small or 30, 2) end
        if key == "PetBar" then return BarDims(10, 1, e.small or 30, 2) end
        local spec = set.ab and set.ab[key]
        if not spec then return nil end
        local w, h = BarDims(12, spec.rows, e.ab or 45, 2)
        if spec.vertical then w, h = h, w end
        return w, h
    elseif f == CDM then
        local bk = key:sub(5)
        local spec = set.cdm and set.cdm[bk] or {}
        local s
        if eui then
            s = (bk == "cooldowns" and e.cd) or (bk == "utility" and e.ut) or (bk == "buffs" and e.bf) or 36
        else
            s = STOCK_CDM[bk] or 36
        end
        return BarDims(LS.CdmCount(set, bk), spec.rows or 1, s, 2)
    elseif f == RB then
        local w = e.rb or 214
        if key == "ERB_Power" then return w, 14 end
        if key == "ERB_ClassResource" then return w, 20 end
        if key == "ERB_Health" then return w, 16 end
        if key == "ERB_CastBar" then return (e.cast or 220) + 20, 20 end
    elseif f == UF then
        local t = eui and EUI_UF or STOCK_UF
        local nw = e.uf and e.uf[key] and (e.uf[key] + LS.UF_EXTRA_W[key])
        if key == "boss" then
            local b = t.bossFrame
            return nw or b[1], 4 * (e.bossStep or LS.BOSS_STEP) + b[2] + LS.BOSS_CAST
        end
        local s = t[key]
        if not s then return nil end
        if nw then return nw, s[2] end
        if key == "pet" and eui and forever then return s[1], s[2] + 6 end
        if key == "pet" and not eui and look ~= "blizzard" then return 128, 53 end
        if key == "targettarget" and not eui and look ~= "blizzard" then return 93, 45 end
        return s[1], s[2]
    elseif f == RF then
        local fr = e.rf or LS.RF_DEFAULT
        local rf = set.rf or {}
        if key == "RF_PartyFrames" then
            return LS.PartyFootprint(fr[1], fr[2], rf.partyHorizontal)
        end
        return LS.RaidFootprint(fr[1], fr[2], rf.unitGrowth or "DOWN", rf.groupGrowth or "RIGHT")
    elseif f == DM then
        local d = e.dm or LS.DM_DEFAULT
        return d[1], d[2]
    elseif f == MM then
        return LS.MAP_DEFAULT, LS.MAP_DEFAULT
    elseif f == CH then
        return LS.CHAT_DEFAULT[1], LS.CHAT_DEFAULT[2]
    elseif f == QT then
        return (set.qt and set.qt.width) or LS.TRACKER_DEFAULT[1], LS.TRACKER_DEFAULT[2]
    end
    return nil
end

-------------------------------------------------------------------------------
--  Blizzard's and the unmoved modules' frames, as a new install has them
--  (Blizzard's Edit Mode "Modern" preset; WoW Forever's Camelot constants).
--  The cards and the harness use these; Finish reads the live frames first.
--  bottom = a frame of Blizzard's bottom row ("FLOOR" and BASE lift above it).
-------------------------------------------------------------------------------
-- ownBars: WoW Forever with Action Bars' own XP and reputation bars in place
-- of Blizzard's (the setup wizard's EllesmereUI Style pick); retail has them
-- by default.
function LS.DefaultObstacles(W, H, forever, ownBars)
    local mid = W / 2
    local o = {}
    local function Add(name, l, b, w, h, bottom)
        o[name] = { l = l, b = b, r = l + w, t = b + h, bottom = bottom or nil }
    end
    Add("minimap", W - 256, H - 256, 256, 256)
    Add("tracker", W - 370, H - 515, 260, 240)
    if forever then
        Add("chat", 75, 145, 430, 170)
        local mw = 11 * 32 - 10 * 5
        local ml = mid + 116.5 - mw / 2
        Add("micro", ml, 6, mw, 40, true)
        Add("bags", ml + mw + 7, 2, 6 * 45 + 33 + 12, 45, true)
        if not ownBars then
            -- Blizzard's XP and reputation bars: the stack Edit Mode keeps above
            -- its own action bar 1 (left of the micro menu), as wide as the row;
            -- one = one bar's height (Edit Mode stacks only the bars shown).
            local barL = ml - 4.5 - (12 * 45 + 11 * 2)
            Add("status", barL, 51, 1192, 30, true)
            o.status.one = 13
        end
    else
        Add("chat", 75, 50, 430, 170)
        local mw = 12 * 32 - 11 * 5
        Add("micro", W - 4 - mw, 4, mw, 40, true)
        Add("bags", W - 4 - 208, 52, 208, 48, true)
    end
    if ownBars or not forever then
        -- EllesmereUI's own XP and reputation bars at the top center (both
        -- clients place them there: EUI_ActionBars_DataBars.lua).
        Add("databars", mid - 200, H - 104, 400, 36)
    end
    return o
end

-------------------------------------------------------------------------------
--  The resolver
-------------------------------------------------------------------------------
local PT = {
    TOPLEFT = { 0, 1 }, TOP = { 0.5, 1 }, TOPRIGHT = { 1, 1 },
    LEFT = { 0, 0.5 }, CENTER = { 0.5, 0.5 }, RIGHT = { 1, 0.5 },
    BOTTOMLEFT = { 0, 0 }, BOTTOM = { 0.5, 0 }, BOTTOMRIGHT = { 1, 0 },
}
LS.PT = PT

-- The screen strip a screen point lies on, and that point on the strip.
local SCREEN_STRIP = {
    BOTTOM = { "SCREEN_BOTTOM", "TOP" }, BOTTOMLEFT = { "SCREEN_BOTTOM", "TOPLEFT" },
    BOTTOMRIGHT = { "SCREEN_BOTTOM", "TOPRIGHT" },
    TOP = { "SCREEN_TOP", "BOTTOM" }, TOPLEFT = { "SCREEN_TOP", "BOTTOMLEFT" },
    TOPRIGHT = { "SCREEN_TOP", "BOTTOMRIGHT" },
    LEFT = { "SCREEN_LEFT", "RIGHT" }, RIGHT = { "SCREEN_RIGHT", "LEFT" },
}

local function Rect(l, b, w, h) return { l = l, b = b, r = l + w, t = b + h } end

local function PointOf(r, p)
    local f = PT[p] or PT.CENTER
    return r.l + (r.r - r.l) * f[1], r.b + (r.t - r.b) * f[2]
end
LS.PointOf = PointOf

local function Overlap(a, b, eps)
    eps = eps or 0.5
    return a.l < b.r - eps and b.l < a.r - eps and a.b < b.t - eps and b.b < a.t - eps
end
LS.Overlap = Overlap

local function OverlapArea(a, b)
    local w = min(a.r, b.r) - max(a.l, b.l)
    local h = min(a.t, b.t) - max(a.b, b.b)
    if w <= 0 or h <= 0 then return 0 end
    return w * h
end

local function XOverlap(a, b, m)
    m = m or 0
    return a.l < b.r + m and b.l < a.r + m
end

local function Footprint(key, r)
    local p = PADS[key]
    if not p then return r end
    return { l = r.l - (p.l or 0), r = r.r + (p.r or 0), b = r.b - (p.b or 0), t = r.t + (p.t or 0) }
end
LS.Footprint = Footprint

local function Snap(v) return floor(v + 0.5) end

local function OnScreen(r, W, H)
    return r.l >= -0.5 and r.b >= -0.5 and r.r <= W + 0.5 and r.t <= H + 0.5
end
LS.OnScreen = OnScreen

-- The bottom edge for an element spanning l..r: EDGE, or above every frame
-- of Blizzard's bottom row under it.
local function FloorFor(env, l, r)
    local y = EDGE
    for _, o in pairs(env.obstacles or {}) do
        if o.bottom and o.l < r + CLEAR and l - CLEAR < o.r then
            y = max(y, o.t + CLEAR)
        end
    end
    return ceil(y)
end

-- Distance of the unit frames from the column axis: the set's own, or half
-- the widest row they stand beside plus a gap, whichever is more.
local COLUMN_ROWS = { "CDM_cooldowns", "ERB_Power", "ERB_ClassResource", "ERB_Health", "ERB_CastBar" }
local function UfxFor(set, env, sizes, placed, rows)
    local base = (env.eui and env.eui.ufx) or set.ufx or 240
    local widest = 0
    for _, k in ipairs(rows or COLUMN_ROWS) do
        if placed[k] and sizes[k] then widest = max(widest, sizes[k][1]) end
    end
    return max(base, ceil(widest / 2) + 12)
end

-- Wide apart: a share of the screen's width, held to a share of its height
-- (an ultrawide screen keeps them in view), never closer than the set's own.
local function WideFor(set, env)
    local wd = set.wide or {}
    local d = min((wd.wf or 0.22) * env.W, (wd.hf or 0.40) * env.H)
    local lo = (env.eui and env.eui.ufx) or set.ufx or 280
    return max(lo, floor(d))
end

-- The position a candidate gives a w x h element: its rect, its link, its
-- root token and the width it fits to. nil when its target is not placed or
-- a frame it names is missing.
local function Evaluate(set, env, key, c, w, h, placed, sizes, shift)
    local W, H = env.W, env.H
    local p = c.p or c.scr
    local pf = PT[p]
    if not pf then return nil end
    local x, y = c.x or 0, c.y or 0
    local root
    if type(x) == "table" then
        if x.ufx then
            local u = UfxFor(set, env, sizes, placed, x.rows)
            x = (x.ufx == 2 or x.ufx == -2) and 2 * u or x.ufx * u
        elseif x.wide then
            local d = WideFor(set, env)
            x = (x.wide == 2 or x.wide == -2) and 2 * d or x.wide * d
        elseif x.leftOf then
            local o = env.obstacles and env.obstacles[x.leftOf]
            if not o or not c.scr then return nil end
            -- The element's right edge gap left of the frame.
            x = (o.l - x.gap) - W * PT[c.scr][1] - w * (1 - pf[1])
        else
            return nil
        end
    end
    local tx, ty
    if c.to then
        local tr = placed[c.to]
        if not tr then return nil end
        tx, ty = PointOf(tr, c.tp or "CENTER")
    else
        local sp = PT[c.scr]
        if not sp then return nil end
        tx, ty = W * sp[1], H * sp[2]
    end
    local yFloor = false
    if y == "FLOOR" then
        yFloor, y = true, 0
    elseif type(y) == "table" then
        if y.root then
            root = y
            y = Snap(y.frac * H) + (shift[key] or 0)
        elseif y.topOf or y.under then
            local o = env.obstacles and env.obstacles[y.topOf or y.under]
            if not o then return nil end
            local top = y.under and (o.b - y.gap) or (o.t + (y.off or 0))
            y = top - ty - h * (1 - pf[2])
        else
            return nil
        end
    end
    -- A meter narrower than the set's own where a placed element stands in
    -- its row (the EllesmereUI look only: the stock looks keep sizes).
    if c.fitW then
        if not env.eui then return nil end
        local right = tx + x + w * (1 - pf[1])
        local b0 = ty + y - h * pf[2]
        if yFloor then b0 = FloorFor(env, right - w, right) end
        local edge = -math.huge
        for k2, r2 in pairs(placed) do
            local fp = Footprint(k2, r2)
            if fp.b < b0 + h and b0 < fp.t and fp.l < right then edge = max(edge, fp.r) end
        end
        local avail = floor(right - edge - CLEAR)
        if avail >= w or avail < c.fitW then return nil end
        w = avail
    end
    local l = tx + x - w * pf[1]
    if yFloor then
        local fy = FloorFor(env, l, l + w)
        y = fy - ty + h * pf[2]
    end
    local b = ty + y - h * pf[2]
    local r = Rect(l, b, w, h)
    local link
    if c.to then
        link = { mode = "POINT", target = c.to, sourcePoint = p, targetPoint = c.tp or "CENTER",
                 offsetX = Snap(x), offsetY = Snap(y) }
    else
        link = { screen = c.scr, point = p, x = Snap(x), y = Snap(y) }
    end
    return r, link, root, c.fitW and w or nil
end

-- The Unlock Mode record for a screen link on a placed rect: the side form
-- (Relative to Screen; a cross-axis edge for a corner) when the element's
-- own point is the screen point, else a point link to the screen strip.
function LS.ScreenAnchor(link, r, W, H)
    local s, p = link.screen, link.point
    local cx, cy = (r.l + r.r) / 2, (r.b + r.t) / 2
    if s ~= p then
        local st = SCREEN_STRIP[s]
        if not st then return nil end
        return { mode = "POINT", target = st[1], sourcePoint = p, targetPoint = st[2],
                 offsetX = link.x, offsetY = link.y }
    end
    local ox, oy = Snap(cx - W / 2), Snap(cy - H / 2)
    if s == "BOTTOM" then
        return { target = "SCREEN_BOTTOM", side = "TOP", offsetX = ox, offsetY = Snap(r.b) }
    elseif s == "BOTTOMLEFT" then
        return { target = "SCREEN_BOTTOM", side = "TOP", offsetX = ox, offsetY = Snap(r.b),
                 edge = { key = "SCREEN_LEFT", side = "RIGHT", offset = Snap(r.l) } }
    elseif s == "BOTTOMRIGHT" then
        return { target = "SCREEN_BOTTOM", side = "TOP", offsetX = ox, offsetY = Snap(r.b),
                 edge = { key = "SCREEN_RIGHT", side = "LEFT", offset = Snap(r.r - W) } }
    elseif s == "TOP" then
        return { target = "SCREEN_TOP", side = "BOTTOM", offsetX = ox, offsetY = Snap(r.t - H) }
    elseif s == "TOPLEFT" then
        return { target = "SCREEN_TOP", side = "BOTTOM", offsetX = ox, offsetY = Snap(r.t - H),
                 edge = { key = "SCREEN_LEFT", side = "RIGHT", offset = Snap(r.l) } }
    elseif s == "TOPRIGHT" then
        return { target = "SCREEN_TOP", side = "BOTTOM", offsetX = ox, offsetY = Snap(r.t - H),
                 edge = { key = "SCREEN_RIGHT", side = "LEFT", offset = Snap(r.r - W) } }
    elseif s == "LEFT" then
        return { target = "SCREEN_LEFT", side = "RIGHT", offsetX = Snap(r.l), offsetY = oy }
    elseif s == "RIGHT" then
        return { target = "SCREEN_RIGHT", side = "LEFT", offsetX = Snap(r.r - W), offsetY = oy }
    end
    return nil
end

-- Whether two elements may overlap: party and raid frames everywhere, and
-- the pairs a set names (its overlap table).
local function MayOverlap(set, a, b)
    local p = ALLOW_PAIR[a]
    if p and p[b] then return true end
    local o = set and set.overlap and set.overlap[a]
    return o ~= nil and o[b] == true
end
LS.MayOverlap = MayOverlap

-- How badly a rect sits: off screen, over a placed element, over an unmoved
-- frame (0 = clean).
local function Penalty(set, env, key, fp, placed, allow)
    local W, H = env.W, env.H
    local pen = 0
    if not OnScreen(fp, W, H) then
        pen = pen + 1e7 + (max(0, -fp.l) + max(0, fp.r - W) + max(0, -fp.b) + max(0, fp.t - H)) * 1000
    end
    for k2, r2 in pairs(placed) do
        if not MayOverlap(set, key, k2) then
            local a = OverlapArea(fp, Footprint(k2, r2))
            if a > 0.25 then pen = pen + 1e5 + a end
        end
    end
    for name, o in pairs(env.obstacles or {}) do
        if not (allow and allow[name]) then
            local a = OverlapArea(fp, o)
            if a > 0.25 then pen = pen + (o.bottom and 1e6 or 1e4) + a end
        end
    end
    return pen
end

-- One placement pass with the roots raised by shift.
local function Pass(set, env, shift)
    local placed, sizes, out, order, roots, leaf = {}, {}, {}, {}, {}, {}
    for _, def in ipairs(set.place) do
        local key = def[1]
        local w, h = env.size(key)
        if w and h and w > 0 and h > 0 then
            sizes[key] = { w, h }
            local best, bestPen
            for ci = 2, #def do
                local c = def[ci]
                local r, link, root, fitW = Evaluate(set, env, key, c, w, h, placed, sizes, shift)
                if r then
                    local allow
                    if c.allow then
                        allow = {}
                        for _, n in ipairs(c.allow) do allow[n] = true end
                    end
                    local pen = Penalty(set, env, key, Footprint(key, r), placed, allow)
                    if not best or pen < bestPen then
                        best, bestPen = { r = r, link = link, root = root, allow = c.allow, cand = ci - 1,
                                          fitW = fitW, with = c.with }, pen
                    end
                    -- A spine element takes the first candidate it can link
                    -- (the later ones stand in for a missing target); its root
                    -- rises until it is clear. A leaf takes the first clean one.
                    if pen == 0 or not def.leaf then break end
                end
            end
            if best then
                placed[key] = best.r
                if best.fitW then sizes[key] = { best.fitW, h } end
                out[key] = { rect = best.r, link = best.link, cand = best.cand, penalty = bestPen,
                             folder = KEY_FOLDER[key], allow = best.allow, fitW = best.fitW, with = best.with,
                             own = def.own or nil }
                order[#order + 1] = key
                if best.root then roots[key] = best.root end
                if def.leaf then leaf[key] = true end
            end
        end
    end
    return out, order, roots, leaf
end

-- The keys whose links lead to root (root itself included).
local function Subtree(out, root)
    local members = {}
    for key in pairs(out) do
        local k, guard = key, 0
        while k and guard < 40 do
            if k == root then members[key] = true; break end
            local ek = out[k]
            local link = ek and ek.link
            if link and link.mode == "POINT" and out[link.target] then k = link.target else k = nil end
            guard = guard + 1
        end
    end
    return members
end

local function MidY(r) return (r.b + r.t) / 2 end

-- How far root must rise: its chain's elements (leaves aside) stay above the
-- bottom edge, and above every clear element and unmoved frame they share a
-- column of the screen with and stand over.
local function RootDeficit(out, leaf, env, rkey, rt)
    local members = Subtree(out, rkey)
    local gap = rt.gap or 12
    local hard, soft = 0, 0
    for k in pairs(members) do
        if not leaf[k] then
            local fp = Footprint(k, out[k].rect)
            hard = max(hard, EDGE - fp.b)
            for _, ck in ipairs(rt.clear or {}) do
                local e2 = out[ck]
                if e2 and not members[ck] then
                    local c = Footprint(ck, e2.rect)
                    if XOverlap(fp, c, 2) and MidY(fp) >= MidY(c) then hard = max(hard, c.t + gap - fp.b) end
                end
            end
            for _, ck in ipairs(rt.soft or {}) do
                local e2 = out[ck]
                if e2 and not members[ck] then
                    local c = Footprint(ck, e2.rect)
                    if XOverlap(fp, c, 2) and MidY(fp) >= MidY(c) then soft = max(soft, c.t + CLEAR - fp.b) end
                end
            end
            for _, name in ipairs(rt.obst or {}) do
                local o = env.obstacles and env.obstacles[name]
                if o and XOverlap(fp, o, CLEAR) and MidY(fp) >= MidY(o) then
                    if o.bottom then
                        hard = max(hard, o.t + CLEAR - fp.b)
                    else
                        soft = max(soft, o.t + CLEAR - fp.b)
                    end
                end
            end
        end
    end
    return hard, soft
end

-- LS.Resolve(id, env): env = { W, H, look ("eui" or a stock look), eui (the
-- EllesmereUI look's sizes for this screen, LS.EuiSizes; nil on a stock
-- look), size = fn(key) -> w, h (nil: not placed), obstacles = { [name] =
-- { l, b, r, t, bottom } } }. Returns { set, el = { [key] = { rect, anchor,
-- cand, penalty, folder, fitW, own } }, order = { key, ... }, fits, moved =
-- { [obstacle name] = true } }, every rect in UI units with its origin at the
-- screen's bottom left. An own element has no anchor (its spot alone).
function LS.Resolve(id, env)
    local set = SETS[id]
    if not set or type(env) ~= "table" or not env.W or not env.H or not env.size then return nil end
    if env.eui == nil and env.look == "eui" then env.eui = LS.EuiSizes(set, env.H) end
    -- The frames this set places itself (its module kept) leave the obstacles.
    local movedObst
    for _, def in ipairs(set.place) do
        local name = ELEMENT_OBSTACLE[def[1]]
        if name and env.obstacles and env.obstacles[name] and env.size(def[1]) then
            movedObst = movedObst or {}
            movedObst[name] = true
        end
    end
    -- A set that keeps room for one of Blizzard's XP and reputation bars
    -- (statusRoom = 1: Edit Mode stacks only the bars shown) takes the
    -- stack's lowest bar alone.
    local st = env.obstacles and env.obstacles.status
    local trim = set.statusRoom == 1 and st and st.one and (st.t - st.b) > st.one
    if movedObst or trim then
        local o = {}
        for k, v in pairs(env.obstacles) do
            if not (movedObst and movedObst[k]) then o[k] = v end
        end
        if trim then
            o.status = { l = st.l, r = st.r, b = st.b, t = st.b + st.one, bottom = st.bottom, one = st.one }
        end
        env = setmetatable({ obstacles = o }, { __index = env })
    end
    local shift, softUsed = {}, {}
    local out, order, roots, leaf
    for _ = 1, 8 do
        out, order, roots, leaf = Pass(set, env, shift)
        local moved = false
        -- Roots in placement order: an earlier formation settles first.
        for _, rkey in ipairs(order) do
            local rt = roots[rkey]
            if rt then
                local hard, soft = RootDeficit(out, leaf, env, rkey, rt)
                local cur = shift[rkey] or 0
                local room = max(0, floor(SOFT_LIFT * env.H) - (softUsed[rkey] or 0))
                local d = max(hard, min(soft, room))
                if d > 0.5 then
                    if d > hard then softUsed[rkey] = (softUsed[rkey] or 0) + ceil(d) end
                    shift[rkey] = cur + ceil(d)
                    moved = true
                    break
                end
            end
        end
        if not moved then break end
    end
    local fits = true
    for _, key in ipairs(order) do
        local e = out[key]
        if e.own then
            e.anchor = nil
        elseif e.link.mode == "POINT" then
            e.anchor = e.link
        else
            e.anchor = LS.ScreenAnchor(e.link, e.rect, env.W, env.H)
        end
        if not OnScreen(Footprint(key, e.rect), env.W, env.H) then fits = false end
    end
    -- fits: every element on the screen. A set marked fitOnly is offered only
    -- where it fits (its arrangement is a fixed one: Forever Classic).
    -- obstacles: the frames it was placed round (moved ones gone, a status
    -- room trimmed), for the card's drawing and the harness.
    return { set = set, el = out, order = order, fits = fits, moved = movedObst, obstacles = env.obstacles }
end

-- Whether a set is offered under a look on the screen a resolve was for.
function LS.OfferedOn(id, look, res)
    if not LS.Offered(id, look) then return false end
    local s = SETS[id]
    return not (s.fitOnly and res and not res.fits)
end
