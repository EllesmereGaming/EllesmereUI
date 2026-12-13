if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_WispAndRuin.lua
--  The resident side of Wisp & Ruin, a small game that lives in a
--  load-on-demand addon of its own (EllesmereUIWispAndRuin). This file is all
--  of it that is loaded until the player opens the game: the switch, the small
--  button that opens it (shown in the places the player ticked, which are
--  watched only while the switch is on; Unlock Mode moves it), and /wisp. Its
--  settings are the Wisp & Ruin module's page in the options addon
--  (EUI_WispAndRuin_Options.lua).
-------------------------------------------------------------------------------
local GAME = "EllesmereUIWispAndRuin"
-- Held back from this release (EllesmereUI.HELD_BACK_ADDONS): none of this
-- runs, so there is no settings page, no button and no /wisp, and nothing
-- loads the game.
if EllesmereUI.HELD_BACK_ADDONS[GAME] then return end
local SHEET = "Interface\\AddOns\\EllesmereUIWispAndRuin\\Media\\shared\\veilkin.png"

-- EllesmereUIDB.wispAndRuin. enabled: the switch. flight, rested, world: the
-- places the button shows in. Without a default: pos (where Unlock Mode put
-- the button) and suspended (a game waits to be resumed, kept here so the
-- button can say so without loading the game's own saved data).
local DEFAULTS = { enabled = false, flight = true, rested = true, world = false }
local UNLOCK_KEY = "WispAndRuin"
local SIZE = 34                                                       -- the button, a square
local HOME = { point = "TOP", relPoint = "TOP", x = 0, y = -150 }     -- its place until it is moved

local function Get(key)
    local c = EllesmereUIDB and EllesmereUIDB.wispAndRuin
    local v = c and c[key]
    if v == nil then return DEFAULTS[key] end
    return v
end

local function Cfg()
    local c = EllesmereUIDB.wispAndRuin
    if not c then
        c = {}
        EllesmereUIDB.wispAndRuin = c
    end
    return c
end

local function On()
    return Get("enabled")
end

local flying = false   -- on a flight path, from its takeoff to its landing
local clicked          -- when a flight map destination was last clicked
local events = CreateFrame("Frame")
local started, entry

local function Open()
    if not On() then return end
    if not C_AddOns.IsAddOnLoaded(GAME) then
        local loaded, reason = C_AddOns.LoadAddOn(GAME)
        if not loaded and reason == "DISABLED" then
            C_AddOns.EnableAddOn(GAME)
            loaded, reason = C_AddOns.LoadAddOn(GAME)
        end
        if not (loaded and EllesmereUI._WispAndRuin) then
            EllesmereUI.PrintError("Wisp & Ruin could not be loaded" .. (reason and (" (" .. reason .. ")") or "") .. ".")
            return
        end
    end
    EllesmereUI._WispAndRuin.Open()
end

local function SavedPos()
    local pos = Get("pos")
    return pos and pos.point and pos or HOME
end

-- A CENTER point lands on the pixel grid for the button's size, as Unlock
-- Mode places it.
local function Place()
    local pos = SavedPos()
    local x, y = pos.x or 0, pos.y or 0
    if pos.point == "CENTER" then
        local PP = EllesmereUI.PP
        x, y = PP.SnapCenterForDim(x, SIZE), PP.SnapCenterForDim(y, SIZE)
    end
    entry:ClearAllPoints()
    entry:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, x, y)
end

-- The button: Veilkin, with a dot while a game waits. Built the first time it
-- shows or Unlock Mode asks for it.
local function Build()
    if not entry then
        entry = CreateFrame("Button", nil, UIParent)
        entry:Hide()
        entry:SetSize(SIZE, SIZE)
        Place()
        local back = entry:CreateTexture(nil, "BACKGROUND")
        back:SetAllPoints()
        back:SetColorTexture(0.05, 0.07, 0.09, 0.9)
        EllesmereUI.PP.CreateBorder(entry, 0, 0, 0, 1, 1)
        local body = entry:CreateTexture(nil, "ARTWORK")
        body:SetTexture(SHEET)
        body:SetAllPoints()
        body:SetTexCoord(0, 0.25, 0, 0.25)
        local eyes = entry:CreateTexture(nil, "ARTWORK", nil, 1)
        eyes:SetTexture(SHEET)
        eyes:SetAllPoints()
        eyes:SetTexCoord(0, 0.25, 0.5, 0.75)
        eyes:SetVertexColor(0.961, 0.953, 0.859)
        local green = EllesmereUI.ELLESMERE_GREEN
        entry.dot = entry:CreateTexture(nil, "OVERLAY")
        entry.dot:SetSize(7, 7)
        entry.dot:SetPoint("TOPRIGHT", -3, -3)
        entry.dot:SetColorTexture(green.r, green.g, green.b, 1)
        entry:SetScript("OnClick", Open)
        entry:SetScript("OnEnter", function(self) EllesmereUI.ShowWidgetTooltip(self, "Wisp & Ruin") end)
        entry:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
    end
    return entry
end

-- The button shows where the player stands in a place they ticked: on a
-- flight path, else in a rested area, else out in the world. Never inside an
-- instance.
local function ShowEntry()
    local show = false
    if On() then
        if flying then
            show = Get("flight")
        elseif not IsInInstance() then
            show = Get(IsResting() and "rested" or "world")
        end
    end
    if show then Build() end
    if not entry then return end
    entry:SetShown(show)
    entry.dot:SetShown(Get("suspended") == true)
end

-- The first time the switch is on: the flight map hook, and the button's
-- place in Unlock Mode (its mover stands there in every place, ticked or not).
local function Start()
    started = true
    hooksecurefunc("TakeTaxiNode", function() clicked = GetTime() end)
    EllesmereUI:RegisterUnlockElements({ EllesmereUI.MakeUnlockElement({
        key = UNLOCK_KEY, label = "Wisp & Ruin", group = "Wisp & Ruin", order = 900,
        noResize = true, noAnchorTarget = true, noSizeMatchTarget = true,
        elementOptions = { module = GAME, page = "Wisp & Ruin", sectionName = "WISP & RUIN" },
        isHidden = function() return not On() end,
        getFrame = function() return On() and Build() or nil end,
        getSize = function() return SIZE, SIZE end,
        savePos = function(_, point, relPoint, x, y)
            if not point then return end
            Cfg().pos = { point = point, relPoint = relPoint, x = x, y = y }
            if entry and not EllesmereUI._unlockActive then Place() end
        end,
        loadPos = SavedPos,
        clearPos = function()
            Cfg().pos = nil
            if entry then Place() end
        end,
        applyPos = function()
            if On() then
                Build()
                Place()
            end
        end,
    }) })
end

-- Called at login and by the options: the places are watched only while the
-- switch is on.
local function Apply()
    if On() then
        if not started then Start() end
        events:RegisterEvent("PLAYER_CONTROL_LOST")
        events:RegisterEvent("PLAYER_CONTROL_GAINED")
        events:RegisterEvent("PLAYER_UPDATE_RESTING")
        -- A loading screen: into or out of an instance, or a login in the middle of a flight.
        events:RegisterEvent("PLAYER_ENTERING_WORLD")
        flying = UnitOnTaxi("player")
    else
        events:UnregisterAllEvents()
        flying, clicked = false, nil
        local game = EllesmereUI._WispAndRuin
        if game then game.Close() end
    end
    ShowEntry()
end

events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        self:UnregisterEvent(event)
        return Apply()
    elseif event == "PLAYER_CONTROL_LOST" then
        -- Control is lost for many reasons: a fresh flight map click makes it a
        -- takeoff (UnitOnTaxi is still false at that moment).
        if clicked and GetTime() - clicked < 5 then flying = true end
        clicked = nil
    elseif event ~= "PLAYER_UPDATE_RESTING" then
        flying = UnitOnTaxi("player")
    end
    ShowEntry()
end)

EllesmereUI._WispAndRuinStub = {
    Get = Get, Cfg = Cfg, Apply = Apply, Open = Open,
    SetSuspended = function(on)
        Cfg().suspended = on or nil
        if entry then entry.dot:SetShown(on) end
    end,
    -- The module's reset: the settings and the button's place as new. The mark
    -- of a waiting game stays, and the game's own saved data is never touched.
    Reset = function()
        local c = EllesmereUIDB.wispAndRuin
        if not c then return end
        c.enabled, c.flight, c.rested, c.world, c.pos = nil, nil, nil, nil, nil
        if entry then Place() end
        Apply()
    end,
}

SLASH_EUIWISP1 = "/wisp"
SlashCmdList.EUIWISP = function(msg)
    msg = strtrim(msg or ""):lower()
    if msg == "dev spells" and On() then
        -- WISP GATE: lends Adventure all six abilities, to try them before their levels are cleared.
        Open()
        local game = EllesmereUI._WispAndRuin
        if game then
            print("|cff0cd29fEllesmereUI|r Wisp & Ruin, all six abilities in Adventure: " .. (game.DevSpells() and "on" or "off"))
        end
    elseif msg == "dev levels" and On() then
        -- WISP GATE: opens every level built in Adventure, to play one before those ahead of it are cleared.
        Open()
        local game = EllesmereUI._WispAndRuin
        if game then
            print("|cff0cd29fEllesmereUI|r Wisp & Ruin, every level open in Adventure: " .. (game.DevLevels() and "on" or "off"))
        end
    elseif msg == "dev reset" and On() then
        -- WISP GATE: forgets everything the game has saved, to try it from a first start.
        Open()
        local game = EllesmereUI._WispAndRuin
        if game then
            game.Reset()
            print("|cff0cd29fEllesmereUI|r Wisp & Ruin: saved data reset.")
        end
    elseif msg == "dev tutorial" and On() then
        -- WISP GATE: forgets the tutorial and what was shown once, to try them as a new player would. Progress stays.
        Open()
        local game = EllesmereUI._WispAndRuin
        if game then
            game.Tutorial()
            print("|cff0cd29fEllesmereUI|r Wisp & Ruin: the tutorial is offered again.")
        end
    else
        Open()
    end
end
