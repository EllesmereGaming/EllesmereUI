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
--  How a set is built: a formation (the bottom bars, the center column) is a
--  chain of placements relative to each other with fixed gaps, rooted at one
--  element placed from the bottom edge. A root's height is worked out for
--  this screen when the set is written: a fraction of the screen, raised
--  until its chain clears the bars, the chat and Blizzard's bottom row under
--  it. Every placed element is written as its own saved spot.
--
--  What is written as an Unlock Mode anchor (new users get the simple form
--  only, and only where an element must follow another at runtime): a
--  placement candidate that names anchor = "TOP" | "BOTTOM" | "LEFT" |
--  "RIGHT" is written as the simple anchor to its target on that side (the
--  child centered on the target's cross axis plus an offset, the offsets
--  worked out from the resolved rects); nothing else is anchored, and no
--  element is linked to a screen edge. A set marked pointLinks (Forever
--  Classic, the owner's measured arrangement) keeps the full form: its
--  relative placements written as point anchors, its screen placements as
--  Relative to Screen links.
--
--  A placement lists candidates; the resolver takes the first whose target
--  is placed, that stays on screen and overlaps nothing placed before it nor
--  a frame the set never moves (unless the candidate allows that one):
--    { to = key, p = point, tp = targetPoint, x = n, y = n, anchor = side }
--        relative to a placed element (anchor: written as the simple anchor)
--    { scr = point, p = point, x = n, y = n }  from the screen (p defaults to scr)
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
-- Blizzard's own spot centered on the right edge over the tracker, else on
-- that edge right under the minimap, else (a short screen) the edge's center
-- over the minimap's foot, last the top right corner over the minimap. None
-- stands left of the minimap near the screen top: the player's buffs and
-- debuffs are there (Blizzard's, and Player Aura Bars, which copies their
-- spots), and the obstacles do not model them.
local function Boss()
    return { "boss", leaf = true,
        { scr = "TOPRIGHT", x = LEFTOF("tracker", 24), y = TOPOF("tracker") },
        { scr = "RIGHT", x = -10, y = 0, allow = { "tracker" } },
        { scr = "TOPRIGHT", x = -10, y = UNDER("minimap"), allow = { "tracker" } },
        { scr = "RIGHT", x = -10, y = 0, allow = { "tracker", "minimap" } },
        { scr = "TOPRIGHT", x = -4, y = -SIDE, allow = { "tracker", "minimap" } } }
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

-- 1. Classic Center: three full bars at the bottom and, under the character,
--    one centered column with the frames on either side of it. Top down:
--    the buffs, the cooldowns, the utility, then the power bar, the class
--    resource and the cast bar, one width on the EllesmereUI look, with the
--    player and target frames level with those three, their tops in line
--    with the power bar's; the focus under the column, the party filling up
--    beside the player, the raid in the top left, the meter in the bottom
--    right. The three cooldown bars, whose width changes with the spec,
--    all stand above the frames, so they can grow to any width without
--    meeting them; only bars of a fixed width stand beside the frames.
--    The anchors are the resource stack's own: the cast bar hangs from the
--    class resource's bottom edge and the class resource from the power
--    bar's, and Resource Bars' Shift Elements if No Resource / if No Power
--    (Up) lift what hangs below into the place of a bar the spec does not
--    have (no class resource for about a quarter of the specs; no power bar
--    for Beast Mastery and Marksmanship Hunters, whose Focus is the class
--    resource), so the column shows no hole. The buffs and the cast bar,
--    which come and go, are the column's two ends, so an empty one leaves
--    no gap inside it. Every other element is its own saved spot.
-- The fixed-width rows the frames stand beside (their distance from the axis).
local CC_ROWS = { "ERB_Health", "ERB_Power", "ERB_ClassResource", "ERB_CastBar" }
SETS.classic = {
    id = "classic", name = "Classic Center",
    eui = { ab = 40, small = 28, cd = 42, ut = 34, bf = 30, rb = 280, cast = 260,
            rf = { 110, 52 }, dm = { 330, 150 } },
    ufx = 140,
    ab = { MainBar = { rows = 1 }, Bar2 = { rows = 1 }, Bar3 = { rows = 1 } },
    cdm = { cooldowns = { grow = "CENTER", rows = 1 }, utility = { grow = "CENTER", rows = 1 },
            buffs = { grow = "CENTER", rows = 1 } },
    -- The utility drawn at a usual retail count, about the resource bars'
    -- width (the position written is its center either way).
    cdmCount = { utility = 8 },
    rf = { groupGrowth = "RIGHT", unitGrowth = "DOWN", partyHorizontal = false },
    shiftNoResource = "Up",
    shiftNoPower = "Up",
    -- Added to each shift, so a lifted bar keeps the stack's own step (the
    -- shift alone is the missing bar's height, which leaves the gaps above
    -- and below it both).
    shiftExtraY = 3,
}
SETS.classic.place = {
    { "MainBar",   { scr = "BOTTOM", y = BASE() } },
    { "Bar2",      { to = "MainBar", p = "BOTTOM", tp = "TOP", y = 4 } },
    { "Bar3",      { to = "Bar2", p = "BOTTOM", tp = "TOP", y = 4 } },
    { "StanceBar", { to = "Bar3", p = "BOTTOMLEFT", tp = "TOPLEFT", y = 4 } },
    { "PetBar",    { to = "Bar3", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 4 } },
    -- The column's root: the cooldowns, raised until everything under them
    -- (the frames, the target's cast bar and debuffs included) clears the
    -- bars, and by a little more the chat and the meter. Each element under
    -- it hangs from the nearest one placed over it, else stands at about the
    -- same height on a root of its own (a module or bar that is off).
    { "CDM_cooldowns", { scr = "BOTTOM", y = ROOT(0.38) } },
    { "CDM_utility",
        { to = "CDM_cooldowns", p = "TOP", tp = "BOTTOM", y = -4 },
        { scr = "BOTTOM", y = ROOT(0.345) } },
    { "ERB_Health",
        { to = "CDM_utility", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "CDM_cooldowns", p = "TOP", tp = "BOTTOM", y = -6 },
        { scr = "BOTTOM", y = ROOT(0.34) } },
    { "ERB_Power",
        { to = "ERB_Health", p = "TOP", tp = "BOTTOM", y = -3 },
        { to = "CDM_utility", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "CDM_cooldowns", p = "TOP", tp = "BOTTOM", y = -6 },
        { scr = "BOTTOM", y = ROOT(0.325) } },
    -- The class resource hangs from the power bar's bottom edge where the set
    -- shifts for a spec with no power (it and the cast bar on it rise by the
    -- power bar's height plus the step), else it is its own spot.
    { "ERB_ClassResource",
        { to = "ERB_Power", p = "TOP", tp = "BOTTOM", y = -3,
          anchor = SETS.classic.shiftNoPower and "BOTTOM" or nil },
        { to = "ERB_Health", p = "TOP", tp = "BOTTOM", y = -3 },
        { to = "CDM_utility", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "CDM_cooldowns", p = "TOP", tp = "BOTTOM", y = -6 },
        { scr = "BOTTOM", y = ROOT(0.305) } },
    -- The cast bar hangs from the class resource's bottom edge (it rises by
    -- the class resource's height plus the step for a spec without one).
    { "ERB_CastBar",
        { to = "ERB_ClassResource", p = "TOP", tp = "BOTTOM", y = -6, anchor = "BOTTOM" },
        { to = "ERB_Power", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "ERB_Health", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "CDM_utility", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "CDM_cooldowns", p = "TOP", tp = "BOTTOM", y = -6 },
        { scr = "BOTTOM", y = ROOT(0.28) } },
    -- The buffs on top; with no cooldown bars, over the resource bars.
    { "CDM_buffs",
        { to = "CDM_cooldowns", p = "BOTTOM", tp = "TOP", y = 6 },
        { to = "CDM_utility", p = "BOTTOM", tp = "TOP", y = 6 },
        { to = "ERB_Health", p = "BOTTOM", tp = "TOP", y = 6 },
        { to = "ERB_Power", p = "BOTTOM", tp = "TOP", y = 6 },
        { scr = "BOTTOM", y = ROOT(0.38) } },
    -- The frames: tops level with the highest fixed-width row (the power bar
    -- on a new install), else just under the utility (WoW Forever, where
    -- the power bar and class resource start off: the cast bar alone).
    { "player",
        { to = "ERB_Health", p = "TOPRIGHT", tp = "TOP", x = UFX(-1, CC_ROWS) },
        { to = "ERB_Power", p = "TOPRIGHT", tp = "TOP", x = UFX(-1, CC_ROWS) },
        { to = "ERB_ClassResource", p = "TOPRIGHT", tp = "TOP", x = UFX(-1, CC_ROWS) },
        { to = "CDM_utility", p = "TOPRIGHT", tp = "BOTTOM", x = UFX(-1, CC_ROWS), y = -6 },
        { to = "CDM_cooldowns", p = "TOPRIGHT", tp = "BOTTOM", x = UFX(-1, CC_ROWS), y = -6 },
        { to = "ERB_CastBar", p = "TOPRIGHT", tp = "TOP", x = UFX(-1, CC_ROWS) },
        { scr = "BOTTOM", p = "TOPRIGHT", x = UFX(-1, CC_ROWS), y = ROOT(0.34) } },
    { "target",
        { to = "ERB_Health", p = "TOPLEFT", tp = "TOP", x = UFX(1, CC_ROWS) },
        { to = "ERB_Power", p = "TOPLEFT", tp = "TOP", x = UFX(1, CC_ROWS) },
        { to = "ERB_ClassResource", p = "TOPLEFT", tp = "TOP", x = UFX(1, CC_ROWS) },
        { to = "CDM_utility", p = "TOPLEFT", tp = "BOTTOM", x = UFX(1, CC_ROWS), y = -6 },
        { to = "CDM_cooldowns", p = "TOPLEFT", tp = "BOTTOM", x = UFX(1, CC_ROWS), y = -6 },
        { to = "ERB_CastBar", p = "TOPLEFT", tp = "TOP", x = UFX(1, CC_ROWS) },
        { to = "player", p = "TOPLEFT", tp = "TOPRIGHT", x = UFX(2, CC_ROWS) },
        { scr = "BOTTOM", p = "TOPLEFT", x = UFX(1, CC_ROWS), y = ROOT(0.34) } },
    -- The target of target over the target's right end, under the cooldown
    -- bars and far out from the utility (no plausible utility bar reaches
    -- it), else beside the target's top right (the stock looks' taller art).
    { "targettarget", leaf = true,
        { to = "target", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 6 },
        { to = "target", p = "TOPLEFT", tp = "TOPRIGHT", x = 6 } },
    Meter(),
    Boss(),
    -- The focus centered under the column at the column's own step, else
    -- right of the target or of the target of target. Its own spot: a lifted
    -- cast bar (a spec without a class resource or power bar) only widens
    -- the gap over it.
    { "focus", leaf = true,
        { to = "ERB_CastBar", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "target", p = "TOPLEFT", tp = "TOPRIGHT", x = 24 },
        { to = "targettarget", p = "TOPLEFT", tp = "TOPRIGHT", x = 24 },
        { to = "ERB_ClassResource", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "ERB_Power", p = "TOP", tp = "BOTTOM", y = -6 } },
    -- The pet under the player, else beside it on the outer side, tops
    -- level. The party beside the player, bottoms level (8 over the default
    -- chat window where it lies under that spot), else beside the pet.
    { "pet", leaf = true,
        { to = "player", p = "TOPLEFT", tp = "BOTTOMLEFT", y = -8 },
        { to = "player", p = "TOPRIGHT", tp = "TOPLEFT", x = -10 } },
    -- The raid in the top left, its top under EllesmereUI's XP and
    -- reputation bars, so a raid of seven or eight groups growing right
    -- passes under them; the corner where there are none.
    { "RF_RaidFrames", leaf = true,
        { scr = "TOPLEFT", x = SIDE, y = UNDER("databars") },
        { scr = "TOPLEFT", x = SIDE, y = -SIDE } },
    { "RF_PartyFrames", leaf = true,
        { to = "player", p = "BOTTOMRIGHT", tp = "BOTTOMLEFT", x = -14, with = UP },
        { to = "player", p = "BOTTOMRIGHT", tp = "BOTTOMLEFT", x = -14, y = 9, with = UP },
        { to = "pet", p = "BOTTOMRIGHT", tp = "BOTTOMLEFT", x = -14, with = UP },
        { scr = "TOPLEFT", x = SIDE, y = -SIDE } },
}

-- 2. Healer Hub (owner 2026-11-29: "the raid frames below the unit frames with
--    action bar in the middle and cdm bar above action bar. so basically my
--    ellesmereui layout"): one action bar under the screen's middle, the
--    player and target level with it on either side, the group frames right
--    under it in rows of five (groups growing down, the party one centered
--    row), and one centered column over it: the cast bar, health and power,
--    then the cooldowns with the utility bar and the buffs bar stacked on top
--    of them, as the owner's own profile has them. The stance bar sits on
--    the player frame, the pet bar beside the player on the bar's line and
--    the pet frame under it; the target of target on the target's top right,
--    the focus beside the target.
--    The column's bars are all centered and grow from their centers, so a
--    spec that tracks more or fewer spells widens or narrows a bar in place
--    with nothing beside it to meet. The class resource stands between the
--    utility bar and the buffs bar, the one element on it: a spec with none
--    (Shift Elements if No Resource: Down) drops the buffs bar into its
--    place, its one anchor. Every other element is its own saved spot.
-- The bar's bottom, a share of the screen height (the owner's own profile
-- has it at 0.308): room under it for seven groups of the set's group frames
-- on a 1080 tall screen, the column's top under the middle.
local HUB_ROOT = 0.305
-- Between the bar and the group frames; the bar's room where Action Bars is
-- off (the frames and the column stand where they would over a bar).
local HUB_GAP, HUB_BAR = 12, 40
-- The rows the player and target stand beside: the bar and the group frames
-- (the stock looks' group frames are wider than the bar).
local HUB_ROWS = { "MainBar", "RF_RaidFrames", "RF_PartyFrames" }
-- The hub's root: HUB_ROOT of the screen, raised only until the group
-- frames clear the screen's edge and Blizzard's bottom row. The chat and the
-- meter never lift it: on a short screen the lift a root may take cannot
-- clear them and would carry the column over the character, so the overlap
-- is reported instead.
local function HUB_BASE(frac)
    local r = ROOT(frac or HUB_ROOT, {}, { "micro", "bags", "status" })
    r.soft = {}
    return r
end
SETS.healer = {
    id = "healer", name = "Healer Hub",
    eui = { ab = 40, small = 26, cd = 36, ut = 26, bf = 26, rb = 240, cast = 220,
            rf = { 100, 42 }, dm = { 300, 150 } },
    ufx = 200,
    ab = { MainBar = { rows = 1 } },
    cdm = { cooldowns = { grow = "CENTER", rows = 1 }, utility = { grow = "CENTER", rows = 1 },
            buffs = { grow = "CENTER", rows = 1 } },
    rf = { groupGrowth = "DOWN", unitGrowth = "RIGHT", partyHorizontal = true },
    -- A big raid's sizes that the rows under the bar cannot hold run eight
    -- columns of five under it (LS.BigRaidTiers).
    bigRaid = true,
    shiftNoResource = "Down",
}
-- A column element: on the nearest of under that is placed (each name with
-- its gap), else lift over the bar, else where the bar would put it over the
-- group frames (Action Bars off), else a root of its own (neither).
local function OnHub(key, under, lift)
    lift = lift or 6
    local e = { key }
    for i = 1, #under, 2 do
        e[#e + 1] = { to = under[i], p = "BOTTOM", tp = "TOP", y = under[i + 1] }
    end
    e[#e + 1] = { to = "MainBar", p = "BOTTOM", tp = "TOP", y = lift }
    e[#e + 1] = { to = "RF_RaidFrames", p = "BOTTOM", tp = "TOP", y = HUB_GAP + HUB_BAR + lift }
    e[#e + 1] = { scr = "BOTTOM", y = HUB_BASE(HUB_ROOT + 0.04) }
    return e
end
-- The buffs bar: on the class resource as its simple anchor (what Shift
-- Elements if No Resource moves: a spec with none drops it by the class
-- resource's height, 4 over the utility bar, as where it is not placed), else
-- on what lies under it.
local HUB_BUFFS = OnHub("CDM_buffs", { "ERB_ClassResource", 2, "CDM_utility", 4, "CDM_cooldowns", 4 })
HUB_BUFFS[2].anchor = "TOP"
-- The player and target: level with the bar, their inner edges UFX from the
-- axis; where Action Bars is off, level with where the bar would be.
local function HubFrame(key, sign)
    local p = sign < 0 and "RIGHT" or "LEFT"
    return { key,
        { to = "MainBar", p = p, tp = "CENTER", x = UFX(sign, HUB_ROWS) },
        { to = "RF_RaidFrames", p = p, tp = "TOP", x = UFX(sign, HUB_ROWS), y = HUB_GAP + HUB_BAR / 2 },
        { scr = "BOTTOM", p = p, x = UFX(sign, HUB_ROWS), y = HUB_BASE() } }
end
-- The meter in the bottom right corner, as in the other sets; where a short
-- screen leaves it no room there, the top left corner, which this set keeps
-- free (its group frames are in the hub).
local HUB_METER = Append(Meter(), { { scr = "TOPLEFT", x = SIDE, y = -SIDE } })
-- The boss frames left of the quest tracker, their tops level with it (the
-- other sets' spot), else under the minimap over the tracker (where
-- Blizzard's own boss frames sit), else the top left corner, then the spots
-- over the minimap, then under the meter. Never higher up beside the
-- minimap: Blizzard's own buffs and debuffs run leftward from there.
local HUB_BOSS = { "boss", leaf = true,
    { scr = "TOPRIGHT", x = LEFTOF("tracker", 24), y = TOPOF("tracker") },
    { scr = "TOPRIGHT", x = -60, y = UNDER("minimap"), allow = { "tracker" } },
    { scr = "TOPLEFT", x = SIDE, y = -SIDE },
    { scr = "TOPRIGHT", x = -10, y = -250, allow = { "tracker", "minimap" } },
    { scr = "TOPRIGHT", x = -10, y = -SIDE, allow = { "tracker", "minimap" } },
    { to = "EDM_Win1", p = "TOPLEFT", tp = "BOTTOMLEFT", y = -16 } }
SETS.healer.place = {
    { "MainBar",   { scr = "BOTTOM", y = HUB_BASE() } },
    { "RF_RaidFrames",
        { to = "MainBar", p = "TOP", tp = "BOTTOM", y = -HUB_GAP },
        { scr = "BOTTOM", p = "TOP", y = HUB_BASE() } },
    { "RF_PartyFrames",
        { to = "MainBar", p = "TOP", tp = "BOTTOM", y = -HUB_GAP, with = CENTERED },
        { scr = "BOTTOM", p = "TOP", y = HUB_BASE(), with = CENTERED } },
    HubFrame("player", -1),
    HubFrame("target", 1),
    -- The stance bar centered on the player frame (it is as wide as the
    -- class's forms, centered on its spot); Unit Frames off: where the
    -- player would be.
    { "StanceBar",
        { to = "player", p = "BOTTOM", tp = "TOP", y = 4 },
        { to = "MainBar", p = "RIGHT", tp = "LEFT", x = -12 } },
    -- The column, bottom to top: cast bar, health, power, cooldowns, utility,
    -- class resource, buffs (a missing one is skipped).
    OnHub("ERB_CastBar", {}),
    OnHub("ERB_Health", { "ERB_CastBar", 4 }),
    OnHub("ERB_Power", { "ERB_Health", 3, "ERB_CastBar", 4 }),
    OnHub("CDM_cooldowns", { "ERB_Power", 4, "ERB_Health", 4, "ERB_CastBar", 4 }),
    OnHub("CDM_utility", { "CDM_cooldowns", 4, "ERB_Power", 4, "ERB_Health", 4, "ERB_CastBar", 4 }),
    OnHub("ERB_ClassResource", { "CDM_utility", 2, "CDM_cooldowns", 2, "ERB_Power", 3, "ERB_Health", 3,
                                 "ERB_CastBar", 4 }),
    HUB_BUFFS,
    -- The pet bar left of the player on the bar's line, else under the
    -- player, else where the target would be (Unit Frames off), else over the
    -- stance bar (a short screen).
    { "PetBar", leaf = true,
        { to = "player", p = "RIGHT", tp = "LEFT", x = -12 },
        { to = "player", p = "TOPRIGHT", tp = "BOTTOMRIGHT", y = -6 },
        { to = "MainBar", p = "LEFT", tp = "RIGHT", x = 12 },
        { to = "StanceBar", p = "BOTTOM", tp = "TOP", y = 4 } },
    HUB_METER,
    HUB_BOSS,
    -- The target of target on the target's top right; beside the target
    -- where the boss frames (placed first) come down to that spot, under the
    -- target's cast bar and debuffs where both are taken.
    { "targettarget", leaf = true,
        { to = "target", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 4 },
        { to = "target", p = "TOPLEFT", tp = "TOPRIGHT", x = 6 },
        { to = "target", p = "TOPRIGHT", tp = "BOTTOMRIGHT", y = -42 } },
    -- The focus beside the target, as far off it as the pet bar is off the
    -- player, or beside, under or over the target of target wherever that
    -- went, else over the player.
    { "focus", leaf = true,
        { to = "target", p = "TOPLEFT", tp = "TOPRIGHT", x = 12 },
        { to = "targettarget", p = "TOPLEFT", tp = "TOPRIGHT", x = 12 },
        { to = "targettarget", p = "TOPRIGHT", tp = "BOTTOMRIGHT", y = -6 },
        { to = "targettarget", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 24 },
        { to = "player", p = "BOTTOMLEFT", tp = "TOPLEFT", y = 24 } },
    -- The pet frame under the player, as far off it as the stance bar is
    -- over it, else over the pet bar, else beside the player.
    { "pet", leaf = true,
        { to = "player", p = "TOPLEFT", tp = "BOTTOMLEFT", y = -4 },
        { to = "PetBar", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 4 },
        { to = "player", p = "TOPRIGHT", tp = "TOPLEFT", x = -10 } },
}
-- 3. Low Profile: everything in one small block just under your character,
--    the bottom of the screen left free. One centered column, top to bottom:
--    the tracked buffs, the class resource, power and health bars (the
--    module's own order), the cooldowns, the utility cooldowns, the cast bar,
--    then bars 2 and 1 with the stance and pet bars hanging off bar 1's ends.
--    The player and target flank the cooldowns, tops level with them, clear
--    of a row of twelve cooldowns; the target of target and the pet frame
--    sit on their outer ends, the focus right of the target, the party left
--    of the player filling up from its bottom, the raid in the top left in
--    rows of five, groups growing down, the boss frames on the right side
--    clear of the player's buffs and debuffs.
-- The column's root is the cooldowns, a third of the way up. It rises for
-- Blizzard's bottom row (and a little for the meter), never for the chat:
-- where the bars meet the chat (a narrow screen) they cover its corner
-- rather than lift the column over the character.
local function LowRoot(frac) return ROOT(frac, {}, BOTTOM_ROW) end
-- The rows the frames stand clear of, 12 past the widest. The cooldowns are
-- sized for twelve (cdmCount), so a spec tracking up to twelve never reaches
-- the frames: on the EllesmereUI look that row is exactly the bars' width, on
-- the stock looks (50 px icons) it is wider than the bars and sets the
-- distance.
local LOW_ROWS = { "CDM_cooldowns", "CDM_utility", "ERB_Health", "ERB_Power", "ERB_ClassResource",
                   "ERB_CastBar", "Bar2", "MainBar" }
-- A column element under the first of over that is placed (each name with
-- its gap), else a root of its own at frac.
local function LowUnder(key, over, frac)
    local e = { key }
    for i = 1, #over, 2 do
        e[#e + 1] = { to = over[i], p = "TOP", tp = "BOTTOM", y = -over[i + 1] }
    end
    e[#e + 1] = { scr = "BOTTOM", y = LowRoot(frac) }
    return e
end
-- A column element on the first of under that is placed, else a root.
local function LowOn(key, under, frac)
    local e = { key }
    for i = 1, #under, 2 do
        e[#e + 1] = { to = under[i], p = "BOTTOM", tp = "TOP", y = under[i + 1] }
    end
    e[#e + 1] = { scr = "BOTTOM", y = LowRoot(frac) }
    return e
end
-- A unit frame beside the column (sign -1 left, +1 right), its top level with
-- the cooldowns' top, else the power bar's, the class resource's or bar 2's.
local function LowFrame(key, sign)
    local p = sign < 0 and "TOPRIGHT" or "TOPLEFT"
    local x = UFX(sign, LOW_ROWS)
    return { key,
        { to = "CDM_cooldowns", p = p, tp = "TOP", x = x },
        { to = "ERB_Power", p = p, tp = "TOP", x = x },
        { to = "ERB_ClassResource", p = p, tp = "TOP", x = x },
        { to = "Bar2", p = p, tp = "TOP", x = x },
        { scr = "BOTTOM", p = p, x = x, y = LowRoot(0.36) } }
end
-- The meter in the bottom right corner (Meter), else on the bottom edge left
-- of Blizzard's micro menu.
local function LowMeter()
    local m = Meter()
    m[#m + 1] = { scr = "BOTTOMRIGHT", x = LEFTOF("micro", 24), y = "FLOOR" }
    return m
end
-- The focus right of the target, tops level (Focus), else right of the
-- target of target, else over it, else over the player.
local function LowFocus()
    local f = Focus(24)
    table.insert(f, 3, { to = "targettarget", p = "TOPLEFT", tp = "TOPRIGHT", x = 24 })
    return f
end
SETS.lowprofile = {
    id = "lowprofile", name = "Low Profile",
    eui = { ab = 36, small = 22, cd = 36, ut = 30, bf = 28, rb = 200, cast = 200,
            rf = { 100, 44 }, dm = { 300, 130 } },
    -- The bars' half width and 12: the frames stand there without bars too.
    ufx = 239,
    -- The frames beside the cooldowns stand clear of a row of twelve.
    cdmCount = { cooldowns = 12 },
    ab = { MainBar = { rows = 1 }, Bar2 = { rows = 1 } },
    cdm = { cooldowns = { grow = "CENTER", rows = 1 }, utility = { grow = "CENTER", rows = 1 },
            buffs = { grow = "CENTER", rows = 1 } },
    rf = { groupGrowth = "DOWN", unitGrowth = "RIGHT", partyHorizontal = false },
    -- A spec with no class resource closes its slot: the buffs bar, the one
    -- element standing on it, is anchored to it and drops into its place
    -- (the health bar stands under the power bar, so nothing else moves).
    shiftNoResource = "Down",
    -- A spec with no power bar (Beast Mastery and Marksmanship Hunters, whose
    -- Focus is the class resource) closes its slot the same way: the class
    -- resource is anchored to it and drops into its place, the buffs bar
    -- with it.
    shiftNoPower = "Down",
    -- Added to each shift: the step between the power bar and the class
    -- resource, so a dropped bar keeps the step under the slot it closes.
    shiftExtraY = 3,
}
-- The class resource on the power bar, anchored to it while the set shifts
-- for a spec with no power bar.
local LOW_CR = LowOn("ERB_ClassResource", { "ERB_Power", 3, "ERB_Health", 3, "CDM_cooldowns", 5, "CDM_utility", 5 },
    0.31)
LOW_CR[2].anchor = SETS.lowprofile.shiftNoPower and "TOP" or nil
SETS.lowprofile.place = {
    { "CDM_cooldowns", { scr = "BOTTOM", y = LowRoot(0.33) } },
    LowUnder("CDM_utility", { "CDM_cooldowns", 4 }, 0.31),
    -- The resources on the cooldowns: health lowest, then power, the class
    -- resource on top (a missing one is skipped).
    LowOn("ERB_Health", { "CDM_cooldowns", 5, "CDM_utility", 5 }, 0.31),
    LowOn("ERB_Power", { "ERB_Health", 3, "CDM_cooldowns", 5, "CDM_utility", 5 }, 0.31),
    LOW_CR,
    -- The buffs bar on top: on the class resource it is anchored to it (the
    -- slot the shift closes), anywhere else its own spot.
    { "CDM_buffs",
        { to = "ERB_ClassResource", p = "BOTTOM", tp = "TOP", y = 5, anchor = "TOP" },
        { to = "ERB_Power", p = "BOTTOM", tp = "TOP", y = 5 },
        { to = "ERB_Health", p = "BOTTOM", tp = "TOP", y = 5 },
        { to = "CDM_cooldowns", p = "BOTTOM", tp = "TOP", y = 5 },
        { to = "CDM_utility", p = "BOTTOM", tp = "TOP", y = 5 },
        { scr = "BOTTOM", y = LowRoot(0.40) } },
    -- Under the cooldowns (else under the lowest resource): the cast bar,
    -- then the two bars, the stance and pet bars on bar 1's ends.
    LowUnder("ERB_CastBar", { "CDM_utility", 6, "CDM_cooldowns", 6, "ERB_Health", 6, "ERB_Power", 6,
                              "ERB_ClassResource", 6 }, 0.28),
    LowUnder("Bar2", { "ERB_CastBar", 6, "CDM_utility", 6, "CDM_cooldowns", 6, "ERB_Health", 6,
                       "ERB_Power", 6, "ERB_ClassResource", 6 }, 0.24),
    LowUnder("MainBar", { "Bar2", 4 }, 0.20),
    { "StanceBar", { to = "MainBar", p = "TOPLEFT", tp = "BOTTOMLEFT", y = -4 } },
    { "PetBar",    { to = "MainBar", p = "TOPRIGHT", tp = "BOTTOMRIGHT", y = -4 } },
    LowFrame("player", -1),
    LowFrame("target", 1),
    { "targettarget", leaf = true, { to = "target", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 4 } },
    LowMeter(),
    Boss(),
    LowFocus(),
    -- The pet frame on the player's outer end, else beside it, else under it.
    { "pet", leaf = true,
        { to = "player", p = "BOTTOMLEFT", tp = "TOPLEFT", y = 4 },
        { to = "player", p = "TOPRIGHT", tp = "TOPLEFT", x = -10 },
        { to = "player", p = "TOPLEFT", tp = "BOTTOMLEFT", y = -4 } },
    -- The raid in the top left corner, else under the XP bars where its rows
    -- would reach them (a narrow screen).
    { "RF_RaidFrames", leaf = true,
        { scr = "TOPLEFT", x = SIDE, y = -SIDE },
        { scr = "TOPLEFT", x = SIDE, y = UNDER("databars") } },
    { "RF_PartyFrames", leaf = true,
        { to = "player", p = "BOTTOMRIGHT", tp = "BOTTOMLEFT", x = -14, with = UP },
        { scr = "TOPLEFT", x = SIDE, y = -SIDE } },
}

-- 4. Wide Angle: for big and ultrawide screens: a wall of bars at the bottom
--    (bars 1 to 3 stacked as one grid, bars 4 and 5 as towers of three by
--    four either side), one compact column in the middle (the cooldowns as a
--    block of two rows, utility and the cast bar under it, the resources and
--    the buffs over it), the player and target far out to either side, level
--    with the column. Two anchors: the buffs on the class resource, so a
--    spec without one closes the gap (Shift Elements if No Resource), and the
--    class resource on the power bar, so a spec without a power bar (Beast
--    Mastery and Marksmanship Hunters) closes that one (if No Power). The rest
--    holds on its own saved spot: every cooldown bar grows from its center and
--    nothing stands beside one (the frames are WIDE apart, far past any count
--    of cooldowns), and the wall, the resource bars and the frames keep their
--    sizes.
SETS.wide = {
    id = "wide", name = "Wide Angle",
    -- The resource bars and the cast bar with its icon as wide as the
    -- cooldowns block (five icons of 40), utility and buffs six of 32.
    eui = { ab = 40, small = 28, cd = 40, ut = 32, bf = 32, rb = 208, cast = 188,
            rf = { 116, 54 }, dm = { 360, 160 } },
    ufx = 300,
    wide = { wf = 0.22, hf = 0.40 },
    ab = { MainBar = { rows = 1 }, Bar2 = { rows = 1 }, Bar3 = { rows = 1 },
           Bar4 = { rows = 4 }, Bar5 = { rows = 4 } },
    caps = { "Bar4", "Bar5" },
    cdm = { cooldowns = { grow = "CENTER", rows = 2 }, utility = { grow = "CENTER", rows = 1 },
            buffs = { grow = "CENTER", rows = 1 } },
    rf = { groupGrowth = "RIGHT", unitGrowth = "DOWN", partyHorizontal = false },
    shiftNoResource = "Down",
    shiftNoPower = "Down",
    -- Added to each shift: the step between the power bar and the class
    -- resource, so a dropped bar keeps the step under the slot it closes.
    shiftExtraY = 3,
}
-- A column element over the cooldowns: on the first of under that is placed
-- (each name with its gap), centered on it, else a root of its own.
local function WideOver(key, under)
    local e = { key }
    for i = 1, #under, 2 do
        e[#e + 1] = { to = under[i], p = "BOTTOM", tp = "TOP", y = under[i + 1] }
    end
    e[#e + 1] = { scr = "BOTTOM", y = ROOT(0.36) }
    return e
end
-- The class resource on the power bar, anchored to it while the set shifts
-- for a spec with no power bar.
local WIDE_CR = WideOver("ERB_ClassResource",
    { "ERB_Power", 3, "ERB_Health", 3, "CDM_cooldowns", 6, "CDM_utility", 6 })
WIDE_CR[2].anchor = SETS.wide.shiftNoPower and "TOP" or nil
SETS.wide.place = {
    -- The wall: bars 1 to 3 two apart (the button gap), so their rows line up
    -- with the towers' first three; the stance and pet bars over bar 3's ends,
    -- level with the towers' fourth row.
    { "MainBar",   { scr = "BOTTOM", y = BASE() } },
    { "Bar2",      { to = "MainBar", p = "BOTTOM", tp = "TOP", y = 2 } },
    { "Bar3",      { to = "Bar2", p = "BOTTOM", tp = "TOP", y = 2 } },
    { "Bar4",      { to = "MainBar", p = "BOTTOMRIGHT", tp = "BOTTOMLEFT", x = -12 } },
    { "Bar5",      { to = "MainBar", p = "BOTTOMLEFT", tp = "BOTTOMRIGHT", x = 12 } },
    { "StanceBar", { to = "Bar3", p = "BOTTOMLEFT", tp = "TOPLEFT", y = 8 } },
    { "PetBar",    { to = "Bar3", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 8 } },
    -- The column, centered on the screen: the cooldowns block's top edge at
    -- the frames' line, a share of the screen up (raised until what hangs
    -- under it stands CLEAR over the wall: the stock looks on WoW Forever,
    -- whose XP bars lift the wall, and the small screens), utility under the
    -- block, the cast bar under utility.
    { "CDM_cooldowns", { scr = "BOTTOM", p = "TOP", y = ROOT(0.35, nil, nil, CLEAR) } },
    { "CDM_utility",
        { to = "CDM_cooldowns", p = "TOP", tp = "BOTTOM", y = -4 },
        { scr = "BOTTOM", p = "TOP", y = ROOT(0.35, nil, nil, CLEAR) } },
    -- Over the block: health (when shown), power and the class resource,
    -- then the buffs on top. A bar that is off at Finish is skipped, so it
    -- leaves no gap; a power bar the module hides at runtime (Beast Mastery
    -- and Marksmanship Hunters, whose Focus is the class resource) is closed
    -- by the class resource dropping into its slot (WIDE_CR).
    WideOver("ERB_Health", { "CDM_cooldowns", 6, "CDM_utility", 6 }),
    WideOver("ERB_Power", { "ERB_Health", 3, "CDM_cooldowns", 6, "CDM_utility", 6 }),
    WIDE_CR,
    { "ERB_CastBar",
        { to = "CDM_utility", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "CDM_cooldowns", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "ERB_Health", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "ERB_Power", p = "TOP", tp = "BOTTOM", y = -6 },
        { to = "ERB_ClassResource", p = "TOP", tp = "BOTTOM", y = -6 },
        { scr = "BOTTOM", y = ROOT(0.32) } },
    -- The buffs on the class resource (anchored: they follow it down when the
    -- spec has none), else on the highest bar under them.
    { "CDM_buffs",
        { to = "ERB_ClassResource", p = "BOTTOM", tp = "TOP", y = 6, anchor = "TOP" },
        { to = "ERB_Power", p = "BOTTOM", tp = "TOP", y = 6 },
        { to = "ERB_Health", p = "BOTTOM", tp = "TOP", y = 6 },
        { to = "CDM_cooldowns", p = "BOTTOM", tp = "TOP", y = 6 },
        { to = "CDM_utility", p = "BOTTOM", tp = "TOP", y = 6 },
        { scr = "BOTTOM", y = ROOT(0.40) } },
    -- The player and target WIDE apart from the middle, a root of their own
    -- at the column's share of the screen: their bottom edges level with the
    -- cooldowns block's top edge (beside the resources over it) wherever the
    -- column stands at its share, and they stay low where the column has to
    -- rise to clear the wall. The target level with the player, the target
    -- of target over the target's outer end.
    { "player", { scr = "BOTTOM", p = "BOTTOMRIGHT", x = WIDE(-1), y = ROOT(0.35) } },
    { "target",
        { to = "player", p = "BOTTOMLEFT", tp = "BOTTOMRIGHT", x = WIDE(2) },
        { scr = "BOTTOM", p = "BOTTOMLEFT", x = WIDE(1), y = ROOT(0.35) } },
    { "targettarget", leaf = true, { to = "target", p = "BOTTOMRIGHT", tp = "TOPRIGHT", y = 6 } },
    Meter(),
    -- The boss frames before the focus, so they keep a spot clear of the
    -- player's buffs (left of the tracker, else Blizzard's own on the right
    -- edge); the focus right of the target, 30 out (the party frames stand
    -- 16 from the player) to leave room for the elite and rare art the stock
    -- looks draw round the target's portrait, else over the target of target
    -- or the player.
    Boss(),
    Focus(30),
    -- The pet under the player, else over it, else beside it toward the middle.
    { "pet", leaf = true,
        { to = "player", p = "TOPLEFT", tp = "BOTTOMLEFT", y = -8 },
        { to = "player", p = "BOTTOMLEFT", tp = "TOPLEFT", y = 6 },
        { to = "player", p = "BOTTOMLEFT", tp = "BOTTOMRIGHT", x = 10 } },
    -- The raid in the top left under the top center XP and reputation bars
    -- (groups grow right: seven or eight would reach them), else the corner.
    { "RF_RaidFrames", leaf = true,
        { scr = "TOPLEFT", x = SIDE, y = UNDER("databars") },
        { scr = "TOPLEFT", x = SIDE, y = -SIDE } },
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
    -- The owner's measured arrangement keeps its full links (point anchors
    -- and Relative to Screen links); every other set anchors only what must
    -- follow, in the simple form.
    pointLinks = true,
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

-- Big raids under a set's bar (the set's bigRaid; Healer Hub, owner pick
-- 2026-12-01). The group frames there grow down in rows of five, and the
-- rows a big raid needs can run onto Blizzard's bottom row or off the screen
-- (WoW Forever's 40 player raids). Each Raid & Party Frames size tier whose
-- groups the rows cannot hold (25: five groups, 30: six, 40: eight) runs
-- eight columns of five instead, centered under the bar (Center Groups),
-- from just under what hangs below the elements beside the bar (the frames'
-- cast bars and debuffs), in frames as large as the set's own (fw0, fh0) but
-- held to the room down to the bottom row and across to the chat, the meter
-- and anything else in that band. Where that room is too short for frames
-- BIG_MIN_H tall (a small screen), the block starts at the bar instead, held
-- in between the frames beside it, if that gives taller frames. The rows
-- keep every size they hold. Returns nil (the rows hold every size, or no
-- raid placed), else { tiers = { [25] = true, ... }, w, h, oy }: the frame
-- size and the tier's top below the base box's top (Raid & Party Frames'
-- tier offsetY). The module's group and cell spacing is -1 (borders
-- overlap), as LS.RaidFootprint has it.
local BIG_TIERS = { { 25, 5 }, { 30, 6 }, { 40, 8 } }
local BIG_MIN_H = 24
function LS.BigRaidTiers(set, res, fw0, fh0, W)
    local rf = set.bigRaid and res and res.el and res.el.RF_RaidFrames
    if not rf then return nil end
    local base, obst = rf.rect, res.obstacles or {}
    local env = { obstacles = obst }
    local gs, cs = -1, -1
    -- Rows of five that fit from the base box's top down to the bottom row.
    local room = base.t - FloorFor(env, base.l, base.r)
    local fit = floor((room + gs) / (fh0 + gs))
    local tiers, any = {}, false
    for _, t in ipairs(BIG_TIERS) do
        if fit < t[2] then tiers[t[1]] = true; any = true end
    end
    if not any then return nil end
    local cx = (base.l + base.r) / 2
    local maxHalf = (8 * fw0 + 7 * gs) / 2
    local function Other(key) return key ~= "RF_RaidFrames" and key ~= "RF_PartyFrames" end
    -- The block's top: under every footprint that crosses it within the
    -- widest the block can be (each drop may bring another into reach).
    local top = base.t
    for _ = 1, 8 do
        local lower = top
        for key, e in pairs(res.el) do
            if Other(key) then
                local f = Footprint(key, e.rect)
                if f.b < lower and f.t > lower and f.l < cx + maxHalf and f.r > cx - maxHalf then
                    lower = f.b - CLEAR
                end
            end
        end
        if lower == top then break end
        top = lower
    end
    local fl = FloorFor(env, cx - maxHalf, cx + maxHalf)
    -- The frame size for a block from y down to the floor: whatever stands in
    -- that band, left or right of the bar's center, holds it in from that side.
    local function Size(y)
        local lo, hi = SIDE, W - SIDE
        local function Side(l, b, r, t)
            if t > fl and b < y then
                if (l + r) / 2 < cx then lo = max(lo, r + CLEAR) else hi = min(hi, l - CLEAR) end
            end
        end
        for _, o in pairs(obst) do Side(o.l, o.b, o.r, o.t) end
        for key, e in pairs(res.el) do
            if Other(key) then
                local f = Footprint(key, e.rect)
                Side(f.l, f.b, f.r, f.t)
            end
        end
        local half = min(cx - lo, hi - cx)
        return min(fw0, floor((2 * half - 7 * gs) / 8)), min(fh0, floor((y - fl - 4 * cs) / 5))
    end
    local w, h = Size(top)
    if h < BIG_MIN_H and top < base.t then
        local w2, h2 = Size(base.t)
        if h2 > h then w, h, top = w2, h2, base.t end
    end
    return { tiers = tiers, w = max(w, 32), h = max(h, 16), oy = floor(top - base.t) }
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

-- The simple Unlock Mode anchor (EUI_UnlockMode_Positions.lua
-- ApplyAnchorPosition's offset form) that lands rect r on side of target
-- rect t: TOP / BOTTOM center the child on the target's center plus offsetX,
-- its near edge offsetY from the target's edge; LEFT / RIGHT the same across.
function LS.SideAnchor(target, side, r, t)
    local cx, cy = (r.l + r.r) / 2, (r.b + r.t) / 2
    local tcx, tcy = (t.l + t.r) / 2, (t.b + t.t) / 2
    local ox, oy
    if side == "TOP" then ox, oy = cx - tcx, r.b - t.t
    elseif side == "BOTTOM" then ox, oy = cx - tcx, r.t - t.b
    elseif side == "LEFT" then ox, oy = r.r - t.l, cy - tcy
    elseif side == "RIGHT" then ox, oy = r.l - t.r, cy - tcy
    else return nil end
    return { target = target, side = side, offsetX = Snap(ox), offsetY = Snap(oy) }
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
                                          fitW = fitW, with = c.with, side = c.to and c.anchor or nil }, pen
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
                             own = def.own or nil, side = best.side }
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
-- screen's bottom left. An element with no anchor is written as its spot
-- alone: an own one, and in a set without pointLinks every one whose
-- placement asks for none.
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
        elseif set.pointLinks then
            if e.link.mode == "POINT" then
                e.anchor = e.link
            else
                e.anchor = LS.ScreenAnchor(e.link, e.rect, env.W, env.H)
            end
        else
            -- Its own saved spot alone, unless its placement asked for the
            -- simple anchor to the element it stands against.
            local t = e.side and e.link.mode == "POINT" and out[e.link.target]
            e.anchor = t and LS.SideAnchor(e.link.target, e.side, e.rect, t.rect) or nil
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
