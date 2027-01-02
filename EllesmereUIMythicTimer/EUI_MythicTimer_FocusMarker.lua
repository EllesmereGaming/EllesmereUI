if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
--------------------------------------------------------------------------------
--  EUI_MythicTimer_FocusMarker.lua
--  The Focus Marker window: a click on a raid marker moves Focus Announce and
--  the Set Focus macro to it and tells the group. Opens from its Quickdraw
--  entry (EllesmereUI.ToggleFocusMarker) and by itself, as the Kick Tracker's
--  Marker Clash Popup, when a group member announces your marker.
--
--  The popup hears members (party chat of any addon or hand, and Rails in
--  EUI_MythicTimer_KickPlates.lua) from a ready check in a Mythic dungeon until
--  the key or combat starts or you zone. Otherwise only READY_CHECK and the
--  zone-in, which forgets everyone, are registered; nothing while it is off.
--------------------------------------------------------------------------------
local _, ns = ...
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
local heard = {}         -- member GUID -> the marker they told last, by either way
local kept = {}          -- member GUID -> the shared marker you chose to keep
local names, clashers, free, taken = {}, {}, {}, {}
local dimmer, win        -- the window and the (clear, click-through) frame that shows it
local clash = false      -- the window is up for a clash, not opened by hand
local shown              -- the marker the window opened with
local made = false       -- the macro was made here and not dragged out yet
local held = false       -- still open after a pick, for the macro step
local declined = false   -- closed while held: picks close the window again

local function Set(list)
    local set = {}
    for word in list:gmatch("%a+") do set[word] = true end
    return set
end
-- Words that make a line the sender's own claim, and words that undo it.
-- Lines are split at apostrophes too: "I'll" is "i", "don't" ends in "t".
local CLAIM = Set("i im ill ive my me mine got taking")
local NO_CLAIM = Set("t not dont cant wont you u your he she they who")

-- The one raid marker a chat line names ("{rt8}", "{skull}", the client's own
-- names), or nil: a line with several is a kill order, not a claim. In plain
-- words it must be the name alone ("diamond") or a claim ("I have moon").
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
    text = text:lower()
    local name = text:match("^%s*(.-)[%s%.!]*$")
    if #name > 3 and ICON_TAG_LIST[name] then return ICON_TAG_LIST[name] end
    if text:find("?", 1, true) then return nil end
    local claim
    for word in text:gmatch("[^%s%p]+") do
        if NO_CLAIM[word] then return nil end
        claim = claim or CLAIM[word]
        local mk = (#word > 3 or word == "x") and ICON_TAG_LIST[word]
        if mk then
            if found and found ~= mk then return nil end
            found = mk
        end
    end
    return claim and found or nil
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

-- What the Set Focus macro still needs, as the macro button's label, or nil.
local function MacroStep()
    if GetMacroIndexByName("EUI_Focus") == 0 then return EllesmereUI.L("Create Macro") end
    local _, marks = EllesmereUI.GetFocusMacroMarker()
    if not marks then return EllesmereUI.L("Enable Auto Mark") end
    if made then return EllesmereUI.L("Drag to Action Bars") end
end

local function Dismiss()
    if held and MacroStep() then declined = true end
    made = false
    Close()
end

local function Apply(marker)
    EllesmereUI.SetFocusMacroMarker(marker)
    local announced = Announced()
    if not announced or announced == marker then return end
    settings.focusMarker = marker
    EllesmereUI._NotifySettingWrite()
    ns.KT_Refresh()
    ns.KT_AnnounceNow()
    local panel = EllesmereUI._mainFrame
    if panel and panel:IsShown() then EllesmereUI:RefreshPage() end
end

-- The window stays open while the macro needs a step, until declined once.
local function Pick(marker)
    Close()
    Apply(marker)
    if MacroStep() and not declined then
        EllesmereUI.ToggleFocusMarker()
        held = true
    end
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

-- Keep only for a clash, the macro button only while a step is left.
local function LayoutButtons()
    local step = MacroStep()
    win.keep:SetShown(clash)
    win.macro:SetShown(step ~= nil)
    win.macro._lbl:SetText(step or "")
    local both = clash and step
    win.keep:ClearAllPoints()
    win.macro:ClearAllPoints()
    win.keep:SetPoint("BOTTOM", both and -70 or 0, 13)
    win.macro:SetPoint("BOTTOM", both and 70 or 0, 13)
    win:SetHeight((clash or step) and WIN_H_BUTTONS or WIN_H)
end

local function MacroButton()
    if InCombatLockdown() then return end
    if made then
        PickupMacro(GetMacroIndexByName("EUI_Focus"))
        made = false
    else
        local missing = GetMacroIndexByName("EUI_Focus") == 0
        EllesmereUI.SetFocusMacroMarker(shown, true)
        made = missing and GetMacroIndexByName("EUI_Focus") ~= 0
    end
    LayoutButtons()
end

local function BuildWindow()
    dimmer, win = EllesmereUI.BuildPopupShell("EUIFocusMarker", {
        w = WIN_W, h = WIN_H, bump = 1.5, strata = "DIALOG", dimAlpha = 0, clamp = true,
        windowLook = true, onEscape = Dismiss,
    })
    dimmer:Hide()
    -- A small window, not a dialog: the ready check behind it keeps its clicks.
    dimmer:EnableMouse(false)
    dimmer:EnableMouseWheel(false)
    dimmer:HookScript("OnHide", function()
        clash, held = false, false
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
    close:SetScript("OnClick", Dismiss)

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
    win.macro = EllesmereUI.MakePopupButton(win, "BOTTOM", win, "BOTTOM", 0, 13,
        ac.r, ac.g, ac.b, 0.9,  ac.r, ac.g, ac.b, 1,  ac.r, ac.g, ac.b, 0.9,  ac.r, ac.g, ac.b, 1)
    win.macro:SetScript("OnClick", MacroButton)
    win.macro:RegisterForDrag("LeftButton")
    win.macro:SetScript("OnDragStart", function() if made then MacroButton() end end)
end

-- Notes who told marker (the red buttons and their tooltip).
local function Take(marker, unit)
    local name = PlainString(UnitName(unit)) or UNKNOWN
    taken[marker] = taken[marker] and (taken[marker] .. ", " .. name) or name
    return name
end

-- lit: the marker with the accent outline.
local function PaintMarkers(lit)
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
end

local function ShowWindow(text, current, lit)
    win.text:SetText(text)
    win.keep._lbl:SetText(EllesmereUI.Lf("Keep %1$s", _G["RAID_TARGET_" .. current]))
    shown = current
    PaintMarkers(lit)
    LayoutButtons()
    if not dimmer:IsShown() then
        PlaceWindow()
        dimmer:Show()
    end
end

-- The Quickdraw entry: yours is lit.
function EllesmereUI.ToggleFocusMarker()
    if not win then BuildWindow() end
    if dimmer:IsShown() then return Dismiss() end
    clash = false
    wipe(taken)
    for i = 1, #PARTY do
        local guid = PlainString(UnitGUID(PARTY[i]))
        local marker = guid and (heard[guid] or ns.KT_MarkerOf(guid))
        if marker then Take(marker, PARTY[i]) end
    end
    local mine = Announced() or EllesmereUI.GetFocusMacroMarker()
    ShowWindow(EllesmereUI.Lf("Your marker: %s", "|T" .. ICONS .. mine .. ":0|t"), mine, mine)
end

local function Evaluate()
    local mine = Announced()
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
        if clash then
            dimmer:Hide()
        elseif win and dimmer:IsShown() then
            PaintMarkers(shown)
        end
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
    if cfg then
        ev:RegisterEvent("READY_CHECK")
        ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    else
        ev:UnregisterAllEvents()
        wipe(heard)
    end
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
    end
    Evaluate()
end

ev:SetScript("OnEvent", function(_, event, ...)
    if event == "READY_CHECK" then
        Listen()
    elseif event == "GROUP_ROSTER_UPDATE" then
        Evaluate()
    elseif event == "PLAYER_ENTERING_WORLD" then
        wipe(heard)
        Stop()
    elseif event == "PLAYER_REGEN_DISABLED" or event == "CHALLENGE_MODE_START" then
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
    if not cfg or guid == UnitGUID("player") then return end
    heard[guid] = marker > 0 and marker or nil
    if not listening then return end
    if not ns.KT_InMythicDungeon() then return Stop() end
    Evaluate()
end

-- From KT_Refresh, with the settings as they are now.
function ns.KT_ClashRefresh(kickTracker)
    settings = kickTracker
    cfg = Announced() and settings.clashPopup and settings or nil
    if not (cfg and listening) then return Stop() end
    Evaluate()
end
