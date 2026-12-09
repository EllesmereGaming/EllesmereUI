if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- Flight master maps (card "flightmap", reskinFlightMap), both clients: TaxiFrame
-- (WoW Forever, retail's legacy map) and FlightMapFrame (Blizzard_FlightMap).
local ADDON_NAME, ns = ...
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end
local WSkin = ns.WSkin
if not (WSkin and WSkin.RegisterWindow and WSkin.Shell) then return end

do
local KEY = "flightmap"
local _, GetFD = EllesmereUI.NewFrameData()

local Skin_Taxi = WSkin.WindowCallback(KEY, function()
    local f = _G.TaxiFrame
    if not f or f:IsForbidden() then return end
    local d = GetFD(f)
    if d.done then return end
    d.done = true
    -- The map: InsetBg on WoW Forever, MapTexture on retail (GamepadBaseDialogTemplate).
    local map = f.InsetBg or f.MapTexture
    WSkin.Shell(KEY, f)
    -- Faded with the frame art: restore it, keep it out of restrips.
    if map then
        map:SetAlpha(1)
        WSkin.Register(f, { [map] = true })
    end
    -- The map reaches the bottom corners; TaxiRouteMap is a frame on its rect.
    if _G.TaxiRouteMap then WSkin.ShellSquareUnder(f, _G.TaxiRouteMap) end
    WSkin.CommonChrome(f, nil, true)
    local fd = WSkin.GetFFD(f)
    local close = f.CloseButton
    if close and fd.topBar then
        if ns.ForeverSkinClose then
            ns.ForeverSkinClose(close, fd.topBar)
        else
            close:ClearAllPoints()
            close:SetPoint("CENTER", fd.topBar, "RIGHT", -16, 0)
        end
    end
    -- The title: TitleText on WoW Forever, NineSlice.Text on retail.
    local title = f.TitleText or (f.NineSlice and f.NineSlice.Text)
    if title then WSkin.Font(title); WSkin.White(title) end
end)

-- Dressed like the World Map: border frame faded, house close button and title.
local Skin_FlightMap = WSkin.WindowCallback(KEY, function()
    local f = _G.FlightMapFrame
    if not f or f:IsForbidden() then return end
    local d = GetFD(f)
    if d.done then return end
    d.done = true
    WSkin.Shell(KEY, f)
    -- The map canvas fills the window below the title row.
    if f.ScrollContainer then WSkin.ShellSquareUnder(f, f.ScrollContainer) end
    WSkin.RemovePortrait(f)
    local bf = f.BorderFrame
    if not bf then return end
    WSkin.RemovePortrait(bf)
    WSkin.FadeRegions(bf)
    WSkin.Register(bf, true)
    if bf.NineSlice then WSkin.FadeNineSlice(bf.NineSlice) end
    if bf.PortraitContainer then
        WSkin.FadeRegions(bf.PortraitContainer)
        WSkin.Register(bf.PortraitContainer, true)
    end
    if bf.CloseButton then WSkin.CloseButton(bf.CloseButton) end
    local title = (bf.TitleContainer and bf.TitleContainer.TitleText) or bf.TitleText
    if title then WSkin.Font(title); WSkin.White(title) end
end)

-- Hooked once per window and built at its first show, so a login builds nothing.
local function Watch(f, skin)
    if not f then return end
    WSkin.HookShow(f, skin)
    if f:IsShown() then skin() end
end

WSkin.RegisterWindow({
    key = KEY,
    apply = function() Watch(_G.TaxiFrame, Skin_Taxi) end,
})
WSkin.RegisterWindow({
    key = KEY,
    addons = { Blizzard_FlightMap = true },
    apply = function() Watch(_G.FlightMapFrame, Skin_FlightMap) end,
})
end  -- flight map pack do-block
