if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  ClickToEdit_Parts/Minimap_Parts.lua
--  Click to Edit Anything: the parts of the Minimap (the engine:
--  EllesmereUIOptions/EUI_ClickToEdit.lua). Only the def table is built at
--  load; every function in it runs while the mode is on.
--
--  The UI Builder's close-up of the map, piece for piece: every text and
--  button on and around the map is a part of its own, named as the builder
--  names it, opening the settings row the builder opens. Most of them stand
--  outside the map's own frame (the rows, the edge boxes, the corners), so
--  each is a registered element of its own whose frame is exactly what is
--  drawn (a boxed text's box, else the
--  text; an empty text, a hidden or faded button is never offered), labeled
--  as the map is ("Minimap: Clock"): a holder (never an item itself) of its
--  one part, which covers it whole. The map itself is the Unlock Mode
--  element EBS_Minimap (its Size row). Read only: no frame is written here.
-------------------------------------------------------------------------------
local FOLDER = "EllesmereUIMinimap"
if not EllesmereUI._ModuleNS[FOLDER] then return end   -- module not loaded
local CTE = EllesmereUI.ClickToEdit
if not CTE then return end

local EUI = EllesmereUI
local NS = EllesmereUI._ModuleNS[FOLDER]
local type, rawget, select = type, rawget, select

local PAGE = "Minimap"
local LABEL = "Minimap"   -- EBS_Minimap's own label: the pieces read "Minimap: <piece>"

local function MinimapDB()
    local db = _G._EMM_DB
    local p = db and db.profile
    return p and p.minimap
end

-- The module's internals table (guarded: only fields it has are read).
local function Internals()
    return NS._internals
end
local function Indicator(key)
    local I = Internals()
    local ci = I and I._customIndicators
    return ci and ci[key]
end
-- Great Vault, M+ Portals, the group button and the two flyouts (the
-- module's read-only export; nil until built).
local function RowButton(i)
    local fn = NS.MinimapRowButtons
    if type(fn) ~= "function" then return nil end
    return (select(i, fn()))
end

-- A text that shows something (an empty text is no piece: nothing is drawn
-- there; a secret one counts as shown).
local function Shown(fs)
    if type(fs) ~= "table" then return nil end
    local t = fs:GetText()
    if EUI.IsSecret(t) then return fs end
    if type(t) ~= "string" or t == "" then return nil end
    return fs
end

local function FirstText(...)
    for i = 1, select("#", ...) do
        local r = select(i, ...)
        if type(r) == "table" and r:GetObjectType() == "FontString" then return r end
    end
    return nil
end

-- A boxed text (the clock, the zone): the box while it is drawn (Edge Box),
-- else the text alone (Inside Map: the box is transparent there).
local function BoxedText(bg)
    if type(bg) ~= "table" then return nil end
    local _, _, _, a = bg:GetBackdropColor()
    if type(a) == "number" and not EUI.IsSecret(a) and a > 0 then return bg end
    return Shown(FirstText(bg:GetRegions()))
end

local function ClockObj() return BoxedText(_G._EBS_ClockBg) end
local function ZoneObj() return BoxedText(_G._EBS_LocationBg) end
local function CoordsObj() return Shown(_G._EBS_CoordFrame) end
-- The FPS readout's own frame: no backdrop (a plain frame of 60 x 20 holding
-- its texts), so it is the piece itself, never a BoxedText.
local function FpsObj() return _G._EBS_FpsBg end
local function DiffTextObj()
    local fn = NS.MinimapDiffText
    return Shown(type(fn) == "function" and fn() or nil)
end
local function FolioObj()
    if EUI.IS_FOREVER then return nil end
    return _G.ExpansionLandingPageMinimapButton
end
local function CompartmentObj() return _G.AddonCompartmentFrame end
-- Blizzard's difficulty flag: the shown banner, not its holder.
local function DiffFlagObj()
    local cluster = _G.MinimapCluster
    local f = (cluster and cluster.InstanceDifficulty) or _G.MiniMapInstanceDifficulty
    if type(f) ~= "table" then return nil end
    local d, g, c = rawget(f, "Default"), rawget(f, "Guild"), rawget(f, "ChallengeMode")
    if not (d or g or c) then return f end
    if d and d:IsShown() then return d end
    if g and g:IsShown() then return g end
    if c and c:IsShown() then return c end
    return nil
end
local function ZoomInObj()
    local m = _G.Minimap
    return m and (rawget(m, "ZoomIn") or _G.MinimapZoomIn)
end
local function ZoomOutObj()
    local m = _G.Minimap
    return m and (rawget(m, "ZoomOut") or _G.MinimapZoomOut)
end
-- The textured square border's art (the shared border engine's backdrop on
-- the module's border host): only while a textured style draws it.
local function BorderObj()
    local m = MinimapDB()
    local tex = m and m.borderTexture
    if type(tex) ~= "string" or tex == "" or tex == "solid" then return nil end
    if (m.borderSize or 1) <= 0 then return nil end
    local I = Internals()
    local EBS = I and I.EBS
    if not EBS or EBS._MinimapBlizz() or EBS._fvSquare then return nil end
    local shape = m.shape or "square"
    if shape ~= "square" and shape ~= "rectangular" then return nil end
    local ffd = I.GetFFD(_G.Minimap)
    local host = ffd and ffd.borderHost
    if type(host) ~= "table" then return nil end
    for i = 1, select("#", host:GetChildren()) do
        local k = select(i, host:GetChildren())
        if type(k) == "table" and k.GetBackdrop and k:IsShown() then return k end
    end
    return nil
end

-- One reused list per element: frames() allocates nothing.
local function One(get)
    local list = {}
    return function()
        list[1] = get()
        return list
    end
end

-- The minimap buttons of other addons that stand on the button row (the
-- ungrouped ones: on the map, wanted shown by their addon).
local ADDONS = {}
local function AddonButtons()
    local n = 0
    local all, vis, m = _G._EBS_CachedAddonButtons, _G._EBS_AddonVisible, _G.Minimap
    if type(all) == "table" and m then
        for i = 1, #all do
            local b = all[i]
            if type(b) == "table" and not (type(vis) == "table" and vis[b] == false)
               and b:GetParent() == m and b:IsShown() then
                n = n + 1
                ADDONS[n] = b
            end
        end
    end
    for i = #ADDONS, n + 1, -1 do ADDONS[i] = nil end
    return ADDONS
end
-- Ungroup Minimap Buttons asks for two or more buttons (the options' own test).
local function TwoOrMore()
    local all, vis, n = _G._EBS_CachedAddonButtons, _G._EBS_AddonVisible, 0
    if type(all) ~= "table" then return false end
    for i = 1, #all do
        local b = all[i]
        if type(b) == "table" and not (type(vis) == "table" and vis[b] == false) and b:GetName() then
            n = n + 1
            if n >= 2 then return true end
        end
    end
    return false
end

local function Nav(section, highlight)
    return { module = FOLDER, page = PAGE, section = section, highlight = highlight }
end
local DISPLAY = "DISPLAY"
local BUTTONS = "MINIMAP & QOL BUTTONS"
local BLIZZ = "BLIZZARD ELEMENTS"
local TEXT = "TEXT"

-- The group button and the row's addon buttons open Ungroup Minimap Buttons
-- while it can be used (two or more buttons), as the builder does.
local function GroupNav()
    return FOLDER, PAGE, BUTTONS, TwoOrMore() and "Ungroup Minimap Buttons" or "Show Extra Buttons"
end
local function AddonNav()
    return FOLDER, PAGE, BUTTONS, TwoOrMore() and "Ungroup Minimap Buttons" or "Button Row Position"
end

-- The pieces: { id, builder label, the drawn object, its settings link }.
local PIECES = {
    { "zone", "Zone Text", ZoneObj, Nav(TEXT, "Zone Text Style") },
    { "clock", "Clock", ClockObj, Nav(TEXT, "Clock Style") },
    { "coords", "Coordinates", CoordsObj, Nav(TEXT, "Show Coordinates") },
    { "fps", "FPS/MS", FpsObj, Nav(TEXT, "Show FPS/MS") },
    { "diff", "Instance Difficulty", DiffTextObj, Nav(TEXT, "Show Instance Difficulty as Text") },
    { "tracking", "Tracking", function() return Indicator("tracking") end, Nav(BLIZZ, "Show Blizzard Elements") },
    { "calendar", "Calendar", function() return Indicator("calendar") end, Nav(BLIZZ, "Show Blizzard Elements") },
    { "mail", "Mail", function() return Indicator("mail") end, Nav(BLIZZ, "Mail Position") },
    { "crafting", "Crafting Order", function() return Indicator("crafting") end, Nav(BLIZZ, "Show Blizzard Elements") },
    { "diffflag", "Difficulty", DiffFlagObj, Nav(BLIZZ, "Show Blizzard Elements") },
    { "zoomin", "Zoom +/- Icons", ZoomInObj, Nav(BLIZZ, "Show Blizzard Elements") },
    { "zoomout", "Zoom +/- Icons", ZoomOutObj, Nav(BLIZZ, "Show Blizzard Elements") },
    { "folio", "Omnium Folio", FolioObj, Nav(BLIZZ, "Show Omnium Folio") },
    { "compartment", "Addon Compartment", CompartmentObj, Nav(BLIZZ, "Show Addon Compartment") },
    { "flyout", "Group Button", function() return RowButton(3) end, GroupNav },
    { "vault", "Great Vault", function() return RowButton(1) end, Nav(BUTTONS, "Show Extra Buttons") },
    { "friends", "Friends Online", function() return Indicator("friends") end, Nav(BUTTONS, "Show Extra Buttons") },
    { "portals", "M+ Portals", function() return RowButton(2) end, Nav(BUTTONS, "Show Extra Buttons") },
}

local elements, parts = {}, {}
local function Self(frame) return frame end
local function AddPiece(id, label, get, nav)
    local eid = "mm." .. id
    elements[#elements + 1] = { id = eid, label = LABEL, frames = One(get), nav = nav,
        holder = true }
    parts[#parts + 1] = { id = eid, label = label, element = eid, find = Self, nav = nav }
end
for i = 1, #PIECES do
    local p = PIECES[i]
    AddPiece(p[1], p[2], p[3], p[4])
end
AddPiece("border", "Border", BorderObj, Nav(DISPLAY, "Border Style"))

-- The row's addon buttons: one element, a record per button.
elements[#elements + 1] = { id = "mm.addon", label = LABEL, frames = AddonButtons, nav = AddonNav,
    holder = true }
parts[#parts + 1] = { id = "mm.addon", label = "Minimap Buttons", element = "mm.addon", find = Self, nav = AddonNav }

-- The two flyouts a click opens (shown only when one was open as the mode
-- began): elements of their own, named after their settings.
elements[#elements + 1] = { id = "mm.flyoutPanel", label = "Addon Buttons",
    frames = One(function() return RowButton(4) end), nav = Nav(BUTTONS, "In-Group Button Size") }
elements[#elements + 1] = { id = "mm.portalFlyout", label = "M+ Portals",
    frames = One(function() if EUI.IS_FOREVER then return nil end return RowButton(5) end),
    nav = Nav(BUTTONS, "M+ Portals Scale") }

CTE.Register(FOLDER, {
    elements = elements,
    parts = parts,
})
