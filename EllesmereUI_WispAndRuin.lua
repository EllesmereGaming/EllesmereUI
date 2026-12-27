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
-- the button), suspended (a game waits to be resumed), size (how large the
-- player set the game's window: Size) and iconScale (how large the player set
-- the button: IconScale).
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

-- How large the button is drawn: SIZE times a share from 1 to ICON_MOST. With
-- nothing chosen (or fresh) the share goes by the screen's height: ICON_MOST
-- from 2160 pixels, 1 under that.
local ICON_MOST = 2
local function IconScale(fresh)
    local v = not fresh and Get("iconScale")
    if v then return math.max(1, math.min(ICON_MOST, v)) end
    local _, high = GetPhysicalScreenSize()
    return (high or 0) >= 2160 and ICON_MOST or 1
end

-- The button's side: SIZE itself at a share of 1, else that many times it on
-- a whole number of the screen's pixels.
local function Side()
    local k = IconScale()
    if k == 1 then return SIZE end
    return EllesmereUI.PP.Snap(SIZE * k)
end

-- How large the game's window is drawn: how many of the screen's pixels stand
-- to one unit of its playfield, which is 860 of them across. From 1 (860
-- pixels) to MOST, where its paintings (1720 pixels across) stand pixel for
-- pixel; the interface's scale has no part in a size that was chosen. With
-- nothing chosen (or fresh) it goes by the screen's height: 1 under 1440
-- pixels, 1.5 from there, 1.75 from 2160, and never smaller than the window
-- is laid at the interface's own scale (a unit of it larger than a pixel)
-- up to that 1.75. The largest size is only ever chosen.
local MOST = 2
local function Size(fresh)
    local v = not fresh and Get("size")
    if v then return math.max(1, math.min(MOST, v)) end
    local _, high = GetPhysicalScreenSize()
    high = high or 0
    local auto = high >= 2160 and 1.75 or high >= 1440 and 1.5 or 1
    return math.min(1.75, math.max(auto, UIParent:GetEffectiveScale() * high / 768))
end

-- Off too while the game's own addon runs in this one's place (it does only
-- while this copy's game addon is disabled in the addon list): one button,
-- one /wisp. In that addon this file is the one running, and the test is
-- never true.
local function On()
    local other = WispAndRuin and WispAndRuin._WispAndRuinStub
    return Get("enabled") and not (other and other ~= EllesmereUI._WispAndRuinStub)
end

local flying = false   -- on a flight path: "takeoff" until UnitOnTaxi reads true, then "air"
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
        local PP, side = EllesmereUI.PP, Side()
        x, y = PP.SnapCenterForDim(x, side), PP.SnapCenterForDim(y, side)
    end
    entry:ClearAllPoints()
    entry:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, x, y)
end

-- Build the Veilkin button when shown or requested by Unlock Mode.
local function Build()
    if not entry then
        entry = CreateFrame("Button", nil, UIParent)
        entry:Hide()
        local side = Side()
        entry:SetSize(side, side)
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
        entry:SetScript("OnClick", Open)
        entry:SetScript("OnEnter", function(self) EllesmereUI.ShowWidgetTooltip(self, "Wisp & Ruin") end)
        entry:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
    end
    return entry
end

-- The button at the size now chosen: placed for that side first (a CENTER
-- place lands on the pixel grid by it), then sized. Unlock Mode hears a new
-- size by itself and lays a button anchored to another element again.
local function Resize()
    if not entry then return end
    local side = Side()
    if not EllesmereUI._unlockActive then Place() end
    entry:SetSize(side, side)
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
        getSize = function()
            local side = Side()
            return side, side
        end,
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

-- UnitOnTaxi can still read true as control comes back at a landing, so the
-- player's UNIT_FLAGS, watched only on a flight, tells its end.
local function SetFlying(state)
    flying = state
    if state then
        events:RegisterUnitEvent("UNIT_FLAGS", "player")
    else
        events:UnregisterEvent("UNIT_FLAGS")
    end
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
        SetFlying(UnitOnTaxi("player") and "air" or false)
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
        if clicked and GetTime() - clicked < 5 then SetFlying("takeoff") end
        clicked = nil
    elseif event == "UNIT_FLAGS" then
        if UnitOnTaxi("player") then
            flying = "air"
            return
        end
        if flying ~= "air" then return end
        SetFlying(false)
    elseif event ~= "PLAYER_UPDATE_RESTING" then
        SetFlying(UnitOnTaxi("player") and "air" or false)
    end
    ShowEntry()
end)

EllesmereUI._WispAndRuinStub = {
    Get = Get, Cfg = Cfg, Apply = Apply, Open = Open,
    Size = Size,
    -- The player's own size (the options' slider, the game's own Game Size
    -- rows, Ctrl and the wheel over the window), or none again (nil: by the
    -- screen), drawn at once on an open window.
    SetSize = function(v)
        Cfg().size = v and math.max(1, math.min(MOST, v)) or nil
        local game = EllesmereUI._WispAndRuin
        if game and game.Resize then game.Resize() end
    end,
    IconScale = IconScale,
    -- The player's own share for the button (the options' slider), or none
    -- again (nil: by the screen), drawn at once on a button that is built.
    SetIconScale = function(v)
        Cfg().iconScale = v and math.max(1, math.min(ICON_MOST, v)) or nil
        Resize()
    end,
    SetSuspended = function(on)
        Cfg().suspended = on or nil
    end,
    -- The module's reset: the settings, the button's place and its size as
    -- new. The mark of a waiting game stays, and the game's own saved data is
    -- never touched.
    Reset = function()
        local c = EllesmereUIDB.wispAndRuin
        if not c then return end
        c.enabled, c.flight, c.rested, c.world, c.pos, c.size, c.iconScale = nil, nil, nil, nil, nil, nil, nil
        if entry then
            local side = Side()
            Place()
            entry:SetSize(side, side)
        end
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
