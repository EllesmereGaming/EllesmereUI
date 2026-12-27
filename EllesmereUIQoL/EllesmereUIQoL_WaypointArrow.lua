if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIQoL_WaypointArrow.lua
--  Waypoint Arrow: a movable arrow, in the style you pick, turned toward what
--  you track (a quest, a map pin, your corpse), with the distance under it.
--  Up is straight ahead of your character. The bearing comes from where the
--  destination and you are on the map and from the way you face. A target
--  with no map position falls back to the game's navigation frame
--  (C_Navigation.GetFrame), the spot on screen where the game puts it; that
--  frame is only read. A client that keeps it from addons (WoW 12.2, WoW
--  Forever 1.60.2) has no such fallback: more kinds of target are looked up on
--  the map there (MoreOnMap), and one with no map position shows no arrow.
--  No event reports your facing or your position, so a frame shown only while
--  something is tracked reads them: the facing each frame, the position 20
--  times a second (the rate of Show Coordinates on Map).
-------------------------------------------------------------------------------
local _, ns = ...

local IsSecret = EllesmereUI.IsSecret
-- The game's navigation frame and its readings: nil where only Blizzard's own
-- code may call them.
local NAV = C_Navigation.GetFrame and C_Navigation or nil
local NS = Enum.NavigationState
local ST = Enum.SuperTrackingType
local MP = Enum.SuperTrackingMapPinType
local PI, TWO_PI = math.pi, 2 * math.pi

-- The arrow's styles, all pointing up unrotated. Our own art is a 64px square,
-- white with a dark edge, so the vertex color (Paint) tints it; "blizzard" is
-- the game's own tracked-target arrow. The options list them in STYLE_ORDER.
local ARROW_DIR = "Interface\\AddOns\\EllesmereUIQoL\\Media\\Arrows\\"
local STYLES = {
    dart     = { label = "Dart",     file = "dart.png" },
    arrow    = { label = "Arrow",    file = "arrow.png" },
    swept    = { label = "Swept",    file = "swept.png" },
    bold     = { label = "Bold",     file = "bold.png" },
    slim     = { label = "Slim",     file = "slim.png" },
    blizzard = { label = "Blizzard", atlas = "Navigation-Tracked-Arrow" },
}
local STYLE_ORDER = { "dart", "arrow", "swept", "bold", "slim", "blizzard" }

local BOX_PAD = 24           -- the box unlock mode moves is this much wider than the arrow
local TEXT_H = 14            -- and this much taller again: the distance under the arrow
local TICK = 0.05            -- seconds between position reads
local LOOK_TICKS = 20        -- position reads between two looks at a target no event reports
local NEAR = 5               -- yards: standing on the destination
local ARRIVE_MARGIN = 5      -- yards past the arrival point before the arrow comes back
-- On course: within about 9 degrees of dead ahead, until past about 11.
local COURSE_IN, COURSE_OUT = 0.16, 0.20
local DEFAULT_POS = { point = "CENTER", relPoint = "CENTER", x = 0, y = 220 }

-- Heard only while something is tracked (Sync). All but the first can move
-- the destination, the two quest ones that of a tracked quest only.
local TRACKED_EVENTS = {
    "NAVIGATION_DESTINATION_REACHED",
    "SUPER_TRACKING_PATH_UPDATED",
    "USER_WAYPOINT_UPDATED",
    "QUEST_POI_UPDATE",
    "QUEST_LOG_UPDATE",
}

-- Settings follow profiles, as every element Quality of Life draws on screen:
-- the profile's own waypointArrow table (EllesmereUI.QoLExtrasGet / Set),
-- else the account-wide EllesmereUIDB.waypointArrow a build before kept; the
-- first write in a profile copies that one into the profile (so a key the
-- profile's table leaves unset reads these, never the old table). pos is where
-- unlock mode put the arrow. Read never creates the table, and nothing reads
-- it as the file loads (the profile store is not readable then).
local DEFAULTS = {
    enabled   = false,
    style     = "dart",    -- a key of STYLES
    size      = 40,        -- the arrow's longer side
    colorMode = "accent",  -- the arrow takes your accent color, or "custom": color
    color     = { r = 1, g = 1, b = 1 },
    onCourse  = false,     -- white until you face the destination, then its color
}
local NONE = {}
local function Read()
    return EllesmereUI.QoLExtrasGet("waypointArrow") or NONE
end
local function Cfg()
    local old = EllesmereUIDB and EllesmereUIDB.waypointArrow
    local c = EllesmereUI.QoLExtrasGet("waypointArrow")
    if not c or c == old then
        c = old and CopyTable(old) or {}
        EllesmereUI.QoLExtrasSet("waypointArrow", c)
    end
    return c
end
local function Get(key)
    local v = Read()[key]
    if v == nil then return DEFAULTS[key] end
    return v
end
local function Enabled()
    return Get("enabled") == true
end
-- The saved style, or the default in place of one that no longer exists.
local function Style()
    local key = Get("style")
    return STYLES[key] and key or DEFAULTS.style
end
local function SavedPos()
    local pos = Read().pos
    return pos and pos.point and pos or DEFAULT_POS
end
local function BoxSize()
    local w = Get("size") + BOX_PAD
    return w, w + TEXT_H
end

-- Inert until the feature turns on.
local eventFrame = CreateFrame("Frame")
local holder, arrow, text, driver
local rangeFormat         -- the distance with a short unit (Build)
local navFrame            -- the game's navigation frame while one exists (never without NAV)
local tracking            -- something is tracked: the driver runs
local kind                -- its type at the last look for it (Resolve)
local bestMap             -- your map at the last position read
local destMap             -- the map the destination was found on: nil to look again, false for none
local destX, destY        -- the destination on that map, 0..1
local mapW, mapH          -- that map's size in yards
local bearing             -- to the destination, clockwise from north; nil with no map position
local dist                -- yards to it, from the map or else from the game; nil when unknown
local away = true         -- not there yet: the arrow may show
local sinceTick = 0       -- seconds since the last position read
local lookIn = 0          -- position reads until a destination is looked up again (no NAV)
local shown, hasText = false, false  -- arrow and distance visibility applied
local lastYards           -- distance written
local lastRot             -- rotation applied
local course              -- whether the last pass found you on course
local arrivedAt           -- the distance when the game said you got there
local spinRefresh         -- Party Mode spin (Build)
local registered          -- the unlock element

local function Place()
    if not holder then return end
    local pos = SavedPos()
    holder:ClearAllPoints()
    holder:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
end

-- Everything the style and the Size setting dress: at build and on each change.
local function Layout()
    local boxW, boxH = BoxSize()
    holder:SetSize(boxW, boxH)
    local style, size = STYLES[Style()], Get("size")
    local w, h = size, size
    if style.atlas then
        -- The game's art keeps its shape (it is not square) and is colored:
        -- grey first, so the vertex color tints it too.
        arrow:SetAtlas(style.atlas)
        local info = C_Texture.GetAtlasInfo(style.atlas)
        if info and info.width > 0 and info.height > 0 then
            local k = size / math.max(info.width, info.height)
            w, h = info.width * k, info.height * k
        end
    else
        arrow:SetTexture(ARROW_DIR .. style.file)
        arrow:SetTexCoord(0, 1, 0, 1)  -- an atlas shown before leaves its own
    end
    arrow:SetDesaturated(style.atlas ~= nil)
    arrow:SetSize(w, h)
    arrow:ClearAllPoints()
    arrow:SetPoint("CENTER", holder, "TOP", 0, -boxW / 2)
end

-- The arrow's color (your accent color, or the custom one), or white while
-- Highlight When On Course waits for you to face the destination: at build,
-- on an accent or setting change, and each time you come on or go off course.
local function Paint()
    if course == false and Get("onCourse") then
        arrow:SetVertexColor(1, 1, 1)
    elseif Get("colorMode") == "custom" then
        local c = Get("color")
        arrow:SetVertexColor(c.r or 1, c.g or 1, c.b or 1)
    else
        arrow:SetVertexColor(EllesmereUI.GetAccentColor())
    end
end

-- The position of the pin whose id field matches, in a map's list of pins.
local function Listed(pins, field, id)
    if not pins then return end
    for i = 1, #pins do
        if pins[i][field] == id then
            local pos = pins[i].position
            if pos then return pos.x, pos.y end
            return
        end
    end
end

-- Where a tracked map pin is on a map: an area event, a flight point, a dig
-- site or a quest on offer.
local function PinOnMap(mapID)
    local pinType, id = C_SuperTrack.GetSuperTrackedMapPin()
    if pinType == MP.AreaPOI then
        local info = C_AreaPoiInfo.GetAreaPOIInfo(mapID, id)
        local pos = info and info.position
        if pos then return pos.x, pos.y end
    elseif pinType == MP.TaxiNode then
        return Listed(C_TaxiMap.GetTaxiNodesForMap(mapID), "nodeID", id)
    elseif pinType == MP.DigSite then
        return Listed(C_ResearchInfo.GetDigSitesForMap(mapID), "researchSiteID", id)
    elseif pinType == MP.QuestOffer then
        local info = C_QuestLine.GetQuestLineInfo(id, mapID)
        if info then return info.x, info.y end
        return C_TaskQuest.GetQuestLocation(id, mapID)
    elseif not NAV and pinType == MP.HousingPlot then
        -- The plots of the neighborhood you stand in; the list names no map.
        if mapID ~= bestMap or not C_Housing.IsOnNeighborhoodMap() then return end
        local plots = C_HousingNeighborhood.GetNeighborhoodMapData()
        for i = 1, #plots do
            if plots[i].plotDataID == id then return plots[i].mapPosition.x, plots[i].mapPosition.y end
        end
    end
end

-- The targets the navigation frame's fallback covers while the client has one:
-- a rare (or another vignette) and a tracked achievement or appearance.
local function MoreOnMap(mapID)
    if kind == ST.Vignette then
        local guid = C_SuperTrack.GetSuperTrackedVignette()
        local pos = guid and C_VignetteInfo.GetVignettePosition(guid, mapID)
        if pos then return pos.x, pos.y end
    elseif kind == ST.Content then
        local what, id = C_SuperTrack.GetSuperTrackedContent()
        if not what then return end
        local _, stop = C_ContentTracking.GetNextWaypointForTrackable(what, id, mapID)
        if stop then return stop.x, stop.y end
        local _, list = C_ContentTracking.GetTrackablesOnMap(what, mapID)
        for i = 1, #list do
            if list[i].trackableID == id then return list[i].x, list[i].y end
        end
    end
end

-- Where what you track is on a map: x, y in 0..1, or nothing.
local function OnMap(mapID)
    if kind == ST.Corpse then
        local pos = C_DeathInfo.GetCorpseMapPosition(mapID)
        if pos then return pos.x, pos.y end
        return
    end
    -- The next stop on the way (a portal, a cave mouth) comes before the
    -- destination itself, as on the game's own marker.
    local x, y = C_Navigation.GetNextWaypointForMap(mapID)
    if x then return x, y end
    if kind == ST.Quest then
        local questID = C_SuperTrack.GetSuperTrackedQuestID()
        if not questID or questID == 0 then return end
        x, y = C_QuestLog.GetNextWaypointForMap(questID, mapID)
        if x then return x, y end
        local quests = C_QuestLog.GetQuestsOnMap(mapID)
        if quests then
            for i = 1, #quests do
                if quests[i].questID == questID then return quests[i].x, quests[i].y end
            end
        end
        return C_TaskQuest.GetQuestLocation(questID, mapID)  -- a world quest
    elseif kind == ST.UserWaypoint then
        local pos = C_Map.GetUserWaypointPositionForMap(mapID)
        if pos then return pos.x, pos.y end
    elseif kind == ST.MapPin then
        return PinOnMap(mapID)
    elseif not NAV then
        return MoreOnMap(mapID)
    end
end

-- The destination on your map, or on the first map above it that has it, up
-- to the continent: the map, x, y, and the map's size in yards.
local function Resolve(mapID)
    kind = C_SuperTrack.GetHighestPrioritySuperTrackingType()
    while mapID do
        local x, y = OnMap(mapID)
        -- On this map: inside it, and not the 0, 0 a lookup can give for "not here".
        if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 and (x > 0 or y > 0) then
            local w, h = C_Map.GetMapWorldSize(mapID)
            if w and h and w > 0 and h > 0 then return mapID, x, y, w, h end
        end
        local info = C_Map.GetMapInfo(mapID)
        mapID = info and info.mapType > Enum.UIMapType.Continent and info.parentMapID or nil
        if mapID == 0 then mapID = nil end
    end
end

-- Every TICK, never per frame (GetPlayerMapPosition allocates): you against
-- the destination, whether you are there, and the distance text. The
-- destination is looked up again only when your map changes or an event says
-- it may have moved. Without the navigation frame no event reports a rare
-- that walks or a spot whose data arrives late: those are looked up again once
-- a second, and with nothing left to track the driver stops.
local Sync
local function Tick()
    local mapID = C_Map.GetBestMapForUnit("player")
    if mapID ~= bestMap then
        bestMap = mapID
        destMap = nil
    end
    if not NAV then
        lookIn = lookIn - 1
        if lookIn <= 0 and (not destMap or kind == ST.Vignette) then destMap = nil end
    end
    if destMap == nil then
        local oldX, oldY = destX, destY
        lookIn = LOOK_TICKS
        destMap, destX, destY, mapW, mapH = Resolve(mapID)
        if not destMap then
            destMap = false
            if not NAV and not kind then
                bearing, dist = nil, nil
                return Sync()
            end
        elseif (NAV or kind ~= ST.Vignette) and (destX ~= oldX or destY ~= oldY) then
            arrivedAt = nil  -- a new spot
        end
    end

    bearing, dist = nil, nil
    local pos = destMap and C_Map.GetPlayerMapPosition(destMap, "player")
    local px, py = pos and pos.x, pos and pos.y
    if px and py and (px ~= 0 or py ~= 0) then
        -- Maps are north up: x grows east, y grows south.
        local east, north = (destX - px) * mapW, (py - destY) * mapH
        bearing = math.atan2(east, north)
        dist = math.sqrt(east * east + north * north)
    elseif navFrame then
        local d = NAV.GetDistance()
        if not IsSecret(d) then dist = d end
    end

    -- Hidden once the game says you got there, until you walk back out a few
    -- yards past that distance; and while you stand on the destination.
    if arrivedAt and dist and dist > arrivedAt + ARRIVE_MARGIN then arrivedAt = nil end
    away = not arrivedAt and not (dist and dist <= NEAR)

    -- Rewritten only when the rounded distance changes; the number up to 999,
    -- abbreviated above, as Blizzard_QuestNavigation writes it.
    if dist then
        local yards = math.floor(dist + 0.5)
        if yards ~= lastYards then
            lastYards = yards
            text:SetText(rangeFormat:format(yards < 1000 and tostring(yards) or AbbreviateNumbers(yards)))
        end
    end
end

-- For a target with no map position: the direction the game's own edge arrow
-- shows, and whether the destination is ahead. Nothing while it cannot be read.
local function ScreenTurn()
    if not NAV.HasValidScreenPosition() or NAV.GetTargetState() == NS.Disabled then return end
    -- The game's frame's geometry can be secret (its anchoring): no math on it,
    -- the arrow waits hidden until a pass can read it.
    local nx, ny = navFrame:GetCenter()
    local scale = navFrame:GetEffectiveScale()
    if IsSecret(nx) or IsSecret(ny) or IsSecret(scale) or not nx then return end
    -- The game's frame lives at WorldFrame's scale, the arrow at UIParent's.
    local cx, cy = UIParent:GetCenter()
    local s = scale / UIParent:GetEffectiveScale()
    local dx, dy = nx * s - cx, ny * s - cy
    local edge = NAV.WasClampedToScreen()
    -- In view the destination is ahead whatever its height on screen, so only
    -- its side counts: the direction one at the top edge would give.
    if not edge then dy = UIParent:GetHeight() / 2 end
    if dx == 0 and dy == 0 then return end
    return math.atan2(dy, dx) - PI / 2, not edge and math.abs(dx) <= dy * (course and COURSE_OUT or COURSE_IN)
end

-- Each frame while something is tracked.
local function OnUpdate(_, elapsed)
    sinceTick = sinceTick + elapsed
    if sinceTick >= TICK then
        sinceTick = 0
        Tick()
    end

    -- rot: the arrow's turn, counter-clockwise from straight up.
    local rot, on
    if away then
        local facing = bearing and GetPlayerFacing()
        if IsSecret(facing) then facing = nil end
        if facing then
            -- The facing is 0 to the north and grows counter-clockwise; the
            -- bearing grows clockwise.
            rot = -bearing - facing
            on = math.abs((rot + PI) % TWO_PI - PI) <= (course and COURSE_OUT or COURSE_IN)
        elseif navFrame then
            rot, on = ScreenTurn()
        end
    end

    local show = rot ~= nil
    if show ~= shown then
        shown = show
        arrow:SetShown(show)
    end
    local label = show and dist ~= nil
    if label ~= hasText then
        hasText = label
        text:SetShown(label)
    end
    if not show then return end
    if not lastRot or math.abs(rot - lastRot) > 0.004 then
        lastRot = rot
        arrow:SetRotation(rot)
    end
    if on ~= course then
        course = on
        if Get("onCourse") then Paint() end
    end
end

-- Party Mode > Spinning > Waypoint Arrow: orbits the screen center, as unit
-- frames do. The engine sends it home when it leaves the list.
local spinList = {}
local spinGroups = { { pivot = UIParent, frames = spinList } }
local function CollectSpin()
    wipe(spinList)
    if Enabled() then spinList[1] = holder end
    return spinGroups
end

-- Built the first time the feature has something to show or to place.
local function Build()
    if holder then return end
    holder = CreateFrame("Frame", nil, UIParent)

    arrow = holder:CreateTexture(nil, "ARTWORK")
    arrow:Hide()
    Layout()
    Place()
    Paint()

    text = holder:CreateFontString(nil, "OVERLAY")
    text:SetPoint("BOTTOM", holder, "BOTTOM", 0, 0)
    text:Hide()

    -- Shown, and so running, only while something is tracked (Sync); a child
    -- of UIParent, so it stops with the UI hidden (Alt-Z), as the arrow does.
    driver = CreateFrame("Frame", nil, UIParent)
    driver:Hide()
    driver:SetScript("OnUpdate", OnUpdate)

    rangeFormat = EllesmereUI.L("%s yd")
    EllesmereUI.RegAccent({ type = "callback", fn = Paint })
    spinRefresh = EllesmereUI.PartySpin_Create({ target = "waypointArrow", collect = CollectSpin })
    spinRefresh()  -- Party Mode may already be on
end

-- The distance text's font (the Fonts page's Quality of Life face and
-- outline): written only when either changed since the last write.
local fontPath, fontFlags
local function ApplyFont()
    local path, flags = EllesmereUI.GetFontPath("extras"), EllesmereUI.GetFontOutlineFlag("extras")
    if path == fontPath and flags == fontFlags then return end
    fontPath, fontFlags = path, flags
    EllesmereUI.ApplyModuleFont(text, path, 12, "extras", flags)
end

-- Starts or stops the driver with what you track: at login, from the options,
-- and each time the target or the game's navigation frame comes or goes.
-- fresh: a new target, nothing is known about it yet.
function Sync(fresh)
    local track = Enabled() and (navFrame ~= nil or C_SuperTrack.IsSuperTrackingAnything()
        or (not NAV and C_SuperTrack.GetHighestPrioritySuperTrackingType() ~= nil))
    if fresh or track ~= tracking then
        bestMap, destMap, bearing, dist, arrivedAt = nil, nil, nil, nil, nil
        away = true
        sinceTick = TICK  -- the next frame reads the position
    end
    if track then
        Build()
        ApplyFont()
        driver:Show()
    elseif holder then
        driver:Hide()
        arrow:Hide()
        text:Hide()
        shown, hasText = false, false
    end
    if track ~= tracking then
        tracking = track
        for i = 1, #TRACKED_EVENTS do
            if track then
                eventFrame:RegisterEvent(TRACKED_EVENTS[i])
            else
                eventFrame:UnregisterEvent(TRACKED_EVENTS[i])
            end
        end
    end
end

-- Unlock mode moves the arrow; the Size setting sizes it. Registered on first
-- enable.
local function RegisterMover()
    if registered then return end
    registered = true
    EllesmereUI:RegisterUnlockElements({ EllesmereUI.MakeUnlockElement({
        key      = "EUI_WaypointArrow",
        label    = "Waypoint Arrow",
        group    = "Quality of Life",
        order    = 723,
        noResize = true,
        isHidden = function() return not Enabled() end,
        getFrame = function()
            if not Enabled() then return nil end
            Build()
            return holder
        end,
        getSize  = BoxSize,
        savePos  = function(_, point, relPoint, x, y)
            if not point then return end
            Cfg().pos = { point = point, relPoint = relPoint, x = x, y = y }
            if not EllesmereUI._unlockActive then Place() end
        end,
        loadPos  = SavedPos,
        clearPos = function()
            Cfg().pos = nil
            Place()
        end,
        applyPos = function()
            if Enabled() then
                Build()
                Place()
            end
        end,
    }) }, "EllesmereUIQoL")
end

-- Login and the options switch; takes effect at once. Off: no event, nothing
-- built, nothing running.
local function Apply()
    if Enabled() then
        eventFrame:RegisterEvent("SUPER_TRACKING_CHANGED")
        if NAV then
            eventFrame:RegisterEvent("NAVIGATION_FRAME_CREATED")
            eventFrame:RegisterEvent("NAVIGATION_FRAME_DESTROYED")
            navFrame = NAV.GetFrame()
        else
            eventFrame:RegisterEvent("PLAYER_ALIVE")    -- a corpse to run to
            eventFrame:RegisterEvent("PLAYER_UNGHOST")  -- and back in it
        end
        RegisterMover()
    else
        eventFrame:UnregisterAllEvents()
        navFrame = nil
    end
    Sync(true)
    if spinRefresh then spinRefresh() end
end

-- The style and the cog's Size; the Size also sizes the mover.
local function Restyle()
    if not holder then return end
    Layout()
    Paint()
    lastRot = nil  -- the next frame turns the new art
    if EllesmereUI._unlockActive then
        EllesmereUI.RepositionBarToMover("EUI_WaypointArrow")
    end
end

-- Forever Essentials' Show Waypoints in the World ends with the navigation frame
-- (WoW Forever 1.60.2): whoever had it on gets this arrow instead. Once: turned
-- off afterwards, it stays off. The marker's switch was account-wide, so every
-- profile takes the arrow, the ones without settings of their own through the
-- account-wide table they read.
local function TakeOverMarker()
    if NAV or not EllesmereUI.IS_FOREVER then return end
    local marker = EllesmereUIDB and EllesmereUIDB.inGameNavigation
    if not marker or not marker.enabled or marker.arrowTookOver then return end
    if not C_AddOns.IsAddOnLoaded("EllesmereUIForeverEssentials") then return end
    marker.arrowTookOver = true
    for _, profile in pairs(EllesmereUIDB.profiles or NONE) do
        local own = profile.addons and profile.addons.EllesmereUIQoL
        own = own and own.waypointArrow
        if own then own.enabled = true end
    end
    local shared = EllesmereUIDB.waypointArrow
    if not shared then
        shared = {}
        EllesmereUIDB.waypointArrow = shared
    end
    shared.enabled = true
end

eventFrame:SetScript("OnEvent", function(_, event, region)
    if event == "PLAYER_LOGIN" then
        eventFrame:UnregisterEvent("PLAYER_LOGIN")
        TakeOverMarker()
        Apply()
    elseif event == "SUPER_TRACKING_CHANGED" then
        Sync(true)
    elseif event == "NAVIGATION_FRAME_CREATED" then
        navFrame = region
        destMap = nil  -- the game has a destination now: look for it (again)
        Sync()
    elseif event == "NAVIGATION_FRAME_DESTROYED" then
        navFrame = nil
        Sync()
    elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
        destMap = nil
        Sync()
    elseif event == "NAVIGATION_DESTINATION_REACHED" then
        -- Every arrival counts, whatever the payload's isWaypoint says: the
        -- game sets it on reaching the player's own map pin.
        -- At the distance the arrow shows, or else the game's own.
        local d = dist or NAV and NAV.GetDistance()
        if not IsSecret(d) then arrivedAt = d end
    elseif kind == ST.Quest or (event ~= "QUEST_POI_UPDATE" and event ~= "QUEST_LOG_UPDATE") then
        -- The route, the map pin or the tracked quest's spot may have moved:
        -- look again.
        destMap = nil
    end
end)

-- Options-page entry points. A value equal to its default is not saved.
ns.WaypointArrow = {
    Styles = STYLES, StyleOrder = STYLE_ORDER, StyleDir = ARROW_DIR,
    Style = Style,
    Get = Get,
    Set = function(key, value)
        if value == DEFAULTS[key] then value = nil end
        Cfg()[key] = value
        if key == "enabled" then
            Apply()
        elseif key == "style" or key == "size" then
            Restyle()
        elseif holder then
            Paint()  -- the color, its mode, Highlight When On Course
        end
    end,
}

-- A profile switch (the refresher list in EllesmereUI_Profiles.lua): the new
-- profile's switch, style, size, color and spot. Builds nothing while off.
function EllesmereUI._applyWaypointArrow()
    Apply()
    Restyle()
    if holder then Place() end
end

-- The settings are read at login (the profile store is not readable as the
-- file loads); with the arrow off, that login pass registers nothing.
eventFrame:RegisterEvent("PLAYER_LOGIN")
