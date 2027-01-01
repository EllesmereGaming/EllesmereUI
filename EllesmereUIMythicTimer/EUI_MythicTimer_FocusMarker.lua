if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
--------------------------------------------------------------------------------
--  EUI_MythicTimer_FocusMarker.lua
--  The Focus Marker window (Mythic+ Tools): a click on a raid marker moves
--  Focus Announce and the Set Focus macro to it and tells the group. It opens
--  from its Quickdraw entry with every marker (EllesmereUI.ToggleFocusMarker),
--  and by itself, as the Kick Tracker's Marker Clash Popup, when a group member
--  announces your marker. Markers of the group are red. Nothing changes without
--  a click. Built at its first open.
--
--  For the popup, members are heard from the ready check, inside a Mythic
--  dungeon with no key running, until the key starts, combat starts or you
--  zone: the party chat lines of any addon (or hand) with one raid marker in
--  them, and the markers EllesmereUI clients share (Rails in
--  EUI_MythicTimer_KickPlates.lua). Only READY_CHECK is registered outside
--  that time, and nothing while the popup is off.
--------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
if not ns.KT_Refresh then return end

local PlainString = EllesmereUI.PlainString
local wipe = wipe

local FONT_KEY = "mythicTimer"
local ICONS = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
local WIN_W, WIN_H, WIN_H_BUTTONS = 310, 116, 156
local ICON, GAP = 28, 6
local PARTY = { "party1", "party2", "party3", "party4" }

local ev = CreateFrame("Frame")
local settings           -- the Kick Tracker settings, from its last refresh
local cfg                -- the same while the popup is on, else nil
local listening = false
local heard = {}         -- member GUID -> the marker they told last
local kept = {}          -- member GUID -> the shared marker you chose to keep
local names, clashers, free, taken = {}, {}, {}, {}
local dimmer, win        -- the window and the (clear, click-through) frame that shows it
local clash = false      -- the window is up for a clash, not opened by hand

-- The one raid marker a chat line names ("{rt8}", "{skull}", the client's own
-- names), or nil: a line with several is a kill order, not a claim. In plain
-- words only a line that is nothing but the name counts ("diamond").
local function MarkerIn(text)
    local found
    for tag in text:gmatch("{(.-)}") do
        tag = tag:lower()
        local mk = tonumber(tag:match("^rt([1-8])$")) or ICON_TAG_LIST[tag]
        if mk then
            if found and found ~= mk then return nil end
            found = mk
        end
    end
    if found then return found end
    local word = text:lower():match("^%s*(.-)[%s%.!]*$")
    return #word > 3 and ICON_TAG_LIST[word] or nil
end

-- Focus Announce's marker while it is on, else nil: a pick never turns it on.
local function Announced()
    local marker = settings and settings.enabled and tonumber(settings.focusMarker) or 0
    return marker >= 1 and marker <= 8 and marker or nil
end

local function Close()
    if clash then
        for i = 1, #clashers do kept[clashers[i]] = settings.focusMarker end
    end
    dimmer:Hide()
end

local function Pick(marker)
    Close()
    EllesmereUI.SetFocusMacroMarker(marker)
    local announced = Announced()
    if not announced or announced == marker then return end
    settings.focusMarker = marker
    ns.KT_Refresh()
    ns.KT_AnnounceNow()
    local panel = EllesmereUI._mainFrame
    if panel and panel:IsShown() then EllesmereUI:RefreshPage() end
end

-- Hung from its top edge, so it grows downward; offsets in UIParent units.
local function PlaceWindow()
    local pos = settings and settings.windowPos
    local s = win:GetEffectiveScale() / UIParent:GetEffectiveScale()
    win:ClearAllPoints()
    win:SetPoint("TOP", UIParent, "TOP", (pos and pos.x or 0) / s, (pos and pos.y or -140) / s)
end

local function SaveWindow()
    win:StopMovingOrSizing()
    if settings then
        local s = win:GetEffectiveScale() / UIParent:GetEffectiveScale()
        settings.windowPos = {
            x = win:GetCenter() * s - UIParent:GetCenter(),
            y = win:GetTop() * s - UIParent:GetTop(),
        }
    end
    PlaceWindow()
end

local function BuildWindow()
    dimmer, win = EllesmereUI.BuildPopupShell("EUIFocusMarker", {
        w = WIN_W, h = WIN_H, bump = 1.5, strata = "DIALOG", dimAlpha = 0, clamp = true,
        windowLook = true, onEscape = Close,
    })
    dimmer:Hide()
    -- A small window, not a dialog: the ready check behind it keeps its clicks.
    dimmer:EnableMouse(false)
    dimmer:EnableMouseWheel(false)
    dimmer:SetScript("OnHide", function()
        clash = false
        win:StopMovingOrSizing()
    end)
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    win:SetDontSavePosition(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", SaveWindow)

    local barH = EllesmereUI.POPUP_TOP_BAR_H
    local title = EllesmereUI.MakeFont(win, 12, nil, 1, 1, 1)
    title:SetPoint("CENTER", win, "TOP", 0, -barH / 2)
    title:SetText(EllesmereUI.L("Focus Marker"))

    local close = CreateFrame("Button", nil, win)
    close:SetSize(barH, barH)
    close:SetPoint("TOPRIGHT")
    local x = close:CreateTexture(nil, "OVERLAY")
    x:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png")
    x:SetSize(14, 14)
    x:SetPoint("CENTER")
    x:SetAlpha(0.75)
    close:SetScript("OnEnter", function() x:SetAlpha(1) end)
    close:SetScript("OnLeave", function() x:SetAlpha(0.75) end)
    close:SetScript("OnClick", Close)

    win.text = EllesmereUI.MakeFont(win, 12, nil, 1, 1, 1, 0.85)
    EllesmereUI.ApplyModuleFontFamily(win.text, nil, 12, FONT_KEY)
    win.text:SetPoint("TOP", win, "TOP", 0, -barH - 14)
    win.text:SetWidth(WIN_W - 24)
    win.text:SetWordWrap(false)

    win.icons = {}
    for i = 1, 8 do
        local btn = CreateFrame("Button", nil, win)
        btn:SetSize(ICON, ICON)
        btn:SetPoint("TOPLEFT", win, "TOP",
            -(8 * ICON + 7 * GAP) / 2 + (i - 1) * (ICON + GAP), -barH - 42)
        local bg = EllesmereUI.SolidTex(btn, "BACKGROUND", 0, 0, 0, 0.5)
        bg:SetAllPoints()
        btn.border = EllesmereUI.MakeRoundedBorder(btn, 1, 1, 1, 0.2, bg)
        local icon = btn:CreateTexture(nil, "ARTWORK")
        icon:SetTexture(ICONS .. i)
        icon:SetPoint("TOPLEFT", 5, -5)
        icon:SetPoint("BOTTOMRIGHT", -5, 5)
        btn.icon = icon
        local glow = EllesmereUI.SolidTex(btn, "HIGHLIGHT", 1, 1, 1, 0.12)
        glow:SetAllPoints()
        EllesmereUI.RoundBody(btn, glow)
        btn.red = EllesmereUI.SolidTex(btn, "OVERLAY", 0.85, 0.1, 0.1, 0.4)
        btn.red:SetAllPoints()
        EllesmereUI.RoundBody(btn, btn.red)
        btn:SetScript("OnEnter", function(self)
            if taken[i] then EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.Lf("Taken by %s", taken[i])) end
        end)
        btn:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
        btn:SetScript("OnClick", function() Pick(i) end)
        win.icons[i] = btn
    end

    -- The confirm popup's buttons: dim white, and the accent one.
    local ac = EllesmereUI.ELLESMERE_GREEN
    win.keep = EllesmereUI.MakePopupButton(win, "BOTTOM", win, "BOTTOM", 0, 13,
        1, 1, 1, 0.7,  1, 1, 1, 0.9,  1, 1, 1, 0.5,  1, 1, 1, 0.6)
    win.keep:SetScript("OnClick", Close)
    win.create = EllesmereUI.MakePopupButton(win, "BOTTOM", win, "BOTTOM", 0, 13,
        ac.r, ac.g, ac.b, 0.9,  ac.r, ac.g, ac.b, 1,  ac.r, ac.g, ac.b, 0.9,  ac.r, ac.g, ac.b, 1)
    win.create._lbl:SetText(EllesmereUI.L("Create Macro"))
end

-- Keep only for a clash, Create only while the Set Focus macro is missing.
local function LayoutButtons()
    local missing = GetMacroIndexByName("EUI_Focus") == 0
    win.keep:SetShown(clash)
    win.create:SetShown(missing)
    local both = clash and missing
    win.keep:ClearAllPoints()
    win.create:ClearAllPoints()
    win.keep:SetPoint("BOTTOM", both and -70 or 0, 13)
    win.create:SetPoint("BOTTOM", both and 70 or 0, 13)
    win:SetHeight((clash or missing) and WIN_H_BUTTONS or WIN_H)
end

-- Notes who told marker (the red buttons and their tooltip).
local function Take(marker, unit)
    local name = PlainString(UnitName(unit)) or UNKNOWN
    taken[marker] = taken[marker] and (taken[marker] .. ", " .. name) or name
    return name
end

-- lit: the marker with the accent outline.
local function ShowWindow(text, current, lit)
    win.text:SetText(text)
    win.keep._lbl:SetText(EllesmereUI.Lf("Keep %1$s", _G["RAID_TARGET_" .. current]))
    win.create:SetScript("OnClick", function()
        EllesmereUI.SetFocusMacroMarker(current, true)
        LayoutButtons()
    end)
    local ac = EllesmereUI.ELLESMERE_GREEN
    for i = 1, 8 do
        local btn, isTaken = win.icons[i], taken[i] ~= nil
        btn.red:SetShown(isTaken)
        btn.icon:SetAlpha(isTaken and 0.45 or 1)
        if i == lit then
            btn.border:SetColor(ac.r, ac.g, ac.b, 1)
        elseif isTaken then
            btn.border:SetColor(0.85, 0.1, 0.1, 1)
        else
            btn.border:SetColor(1, 1, 1, 0.2)
        end
    end
    LayoutButtons()
    if not dimmer:IsShown() then
        PlaceWindow()
        dimmer:Show()
    end
end

-- The Quickdraw entry: yours is lit.
function EllesmereUI.ToggleFocusMarker()
    if not win then BuildWindow() end
    if dimmer:IsShown() then return Close() end
    clash = false
    wipe(taken)
    for i = 1, #PARTY do
        local guid = PlainString(UnitGUID(PARTY[i]))
        local marker = guid and (ns.KT_MarkerOf(guid) or heard[guid])
        if marker then Take(marker, PARTY[i]) end
    end
    local mine = Announced() or EllesmereUI.GetFocusMacroMarker()
    ShowWindow(EllesmereUI.Lf("Your marker: %s", "|T" .. ICONS .. mine .. ":0|t"), mine, mine)
end

local function Evaluate()
    local mine = cfg.focusMarker
    wipe(names)
    wipe(clashers)
    wipe(free)
    wipe(taken)
    for i = 1, #PARTY do
        local guid = PlainString(UnitGUID(PARTY[i]))
        local marker = guid and heard[guid]
        if marker then
            local name = Take(marker, PARTY[i])
            if marker == mine and kept[guid] ~= mine then
                clashers[#clashers + 1] = guid
                names[#names + 1] = name
            end
        end
    end
    if #clashers == 0 then
        if clash then dimmer:Hide() end
        return
    end
    for i = 1, 8 do
        if i ~= mine and not taken[i] then free[#free + 1] = i end
    end
    -- Everyone on the marker sees this window at once: your place among them
    -- picks the suggestion, so two who take theirs do not clash again.
    local me, place = UnitGUID("player"), 0
    for i = 1, #clashers do
        if clashers[i] < me then place = place + 1 end
    end
    if not win then BuildWindow() end
    clash = true
    ShowWindow(EllesmereUI.Lf("Also on %s: %s", "|T" .. ICONS .. mine .. ":0|t", table.concat(names, ", ")),
        mine, free[place % #free + 1])
end

local function Stop()
    if listening then
        listening = false
        ev:UnregisterAllEvents()
        wipe(kept)
        if clash then dimmer:Hide() end
    end
    if cfg then ev:RegisterEvent("READY_CHECK") else ev:UnregisterEvent("READY_CHECK") end
end

local function Listen()
    if InCombatLockdown() or not ns.KT_InMythicDungeon() then return end
    wipe(kept)
    if not listening then
        listening = true
        wipe(heard)
        for i = 1, #PARTY do
            local guid = PlainString(UnitGUID(PARTY[i]))
            if guid then heard[guid] = ns.KT_MarkerOf(guid) end
        end
        ev:RegisterEvent("CHAT_MSG_PARTY")
        ev:RegisterEvent("CHAT_MSG_PARTY_LEADER")
        ev:RegisterEvent("CHAT_MSG_INSTANCE_CHAT")
        ev:RegisterEvent("CHAT_MSG_INSTANCE_CHAT_LEADER")
        ev:RegisterEvent("GROUP_ROSTER_UPDATE")
        ev:RegisterEvent("PLAYER_REGEN_DISABLED")
        ev:RegisterEvent("CHALLENGE_MODE_START")
        ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    end
    Evaluate()
end

ev:SetScript("OnEvent", function(_, event, ...)
    if event == "READY_CHECK" then
        Listen()
    elseif event == "GROUP_ROSTER_UPDATE" then
        Evaluate()
    elseif event == "PLAYER_REGEN_DISABLED" or event == "CHALLENGE_MODE_START" or event == "PLAYER_ENTERING_WORLD" then
        Stop()
    else
        local text, guid = PlainString((...)), PlainString((select(12, ...)))
        local marker = text and guid and MarkerIn(text)
        if marker then ns.KT_ClashHeard(guid, marker) end
    end
end)

-- A member told their marker (0: they have none now), in chat or, from
-- Rails.Learn, on the addon channel.
function ns.KT_ClashHeard(guid, marker)
    if not listening or guid == UnitGUID("player") then return end
    if not ns.KT_InMythicDungeon() then return Stop() end
    heard[guid] = marker > 0 and marker or nil
    Evaluate()
end

-- From KT_Refresh, with the settings as they are now.
function ns.KT_ClashRefresh(kickTracker)
    settings = kickTracker
    cfg = Announced() and settings.clashPopup and settings or nil
    if not (cfg and listening) then return Stop() end
    Evaluate()
end
