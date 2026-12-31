if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
--------------------------------------------------------------------------------
--  EUI_MythicTimer_MarkerClash.lua
--  Kick Tracker (Mythic+ Tools), the Marker Clash Popup: when a group member
--  announces the raid marker your Focus Announce uses, a small window lists
--  the free ones. A pick moves Focus Announce and the Set Focus macro to it
--  and tells the group; nothing changes without a click.
--
--  Members are heard from the ready check, inside a Mythic dungeon with no key
--  running, until the key starts, combat starts or you zone: the party chat
--  lines of any addon (or hand) with one raid marker in them, and the markers
--  EllesmereUI clients share (Rails in EUI_MythicTimer_KickPlates.lua). Only
--  READY_CHECK is registered outside that window, and nothing while off.
--------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
if not ns.KT_Refresh then return end

local PlainString = EllesmereUI.PlainString
local wipe = wipe

local FONT_KEY = "mythicTimer"
local ICONS = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
local WIN_W, WIN_H, BAR_H = 300, 142, 25
local ICON, GAP = 28, 6
local PARTY = { "party1", "party2", "party3", "party4" }

local ev = CreateFrame("Frame")
local cfg                -- the Kick Tracker settings while the popup is on, else nil
local listening = false
local heard = {}         -- member GUID -> the marker they told last
local kept = {}          -- member GUID -> the shared marker you chose to keep
local names, clashers, free, taken = {}, {}, {}, {}
local win

-- The one raid marker a chat line names ("{rt8}", "{skull}", the client's own
-- names), or nil: a line with several is a kill order, not a claim.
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
    return found
end

local function MacroMissing()
    return GetMacroIndexByName("EUI_Focus") == 0
end

local function Pick(marker)
    if InCombatLockdown() then return end
    cfg.focusMarker = marker
    EllesmereUI.SetFocusMacroMarker(marker)
    ns.KT_Refresh()
    ns.KT_AnnounceNow()
    local panel = EllesmereUI._mainFrame
    if panel and panel:IsShown() then EllesmereUI:RefreshPage() end
end

local function Keep()
    for i = 1, #clashers do kept[clashers[i]] = cfg.focusMarker end
    win:Hide()
end

local function TextButton(parent, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetHeight(24)
    local _, _, label = EllesmereUI.MakeStyledButton(btn, "", 11, EllesmereUI.WB_COLOURS, onClick)
    btn.label = label
    return btn
end

local function BuildWindow()
    win = CreateFrame("Frame", nil, UIParent)
    win:SetFrameStrata("DIALOG")
    win:SetSize(WIN_W, WIN_H)
    win:SetPoint("TOP", UIParent, "TOP", 0, -160)
    win:EnableMouse(true)
    win:Hide()
    EllesmereUI.BuildWindowShell(win, { topBar = BAR_H, onClose = Keep })

    local title = EllesmereUI.MakeFont(win, 12, nil, 1, 1, 1)
    title:SetPoint("CENTER", win, "TOP", 0, -BAR_H / 2)
    title:SetText(EllesmereUI.L("Same Focus Marker"))

    win.text = EllesmereUI.MakeFont(win, 12, nil, 1, 1, 1, 0.85)
    EllesmereUI.ApplyModuleFontFamily(win.text, nil, 12, FONT_KEY)
    win.text:SetPoint("TOP", win, "TOP", 0, -BAR_H - 12)
    win.text:SetWidth(WIN_W - 24)
    win.text:SetWordWrap(false)

    win.icons = {}
    for i = 1, 8 do
        local btn = CreateFrame("Button", nil, win)
        btn:SetSize(ICON, ICON)
        local bg = EllesmereUI.SolidTex(btn, "BACKGROUND", 1, 1, 1, 0.06)
        bg:SetAllPoints()
        btn.border = EllesmereUI.MakeRoundedBorder(btn, 1, 1, 1, 0.2, bg)
        local icon = btn:CreateTexture(nil, "ARTWORK")
        icon:SetTexture(ICONS .. i)
        icon:SetPoint("TOPLEFT", 5, -5)
        icon:SetPoint("BOTTOMRIGHT", -5, 5)
        local glow = EllesmereUI.SolidTex(btn, "HIGHLIGHT", 1, 1, 1, 0.12)
        glow:SetAllPoints()
        btn:SetScript("OnClick", function() Pick(i) end)
        win.icons[i] = btn
    end

    win.keep = TextButton(win, Keep)
    win.create = TextButton(win, function()
        EllesmereUI.SetFocusMacroMarker(cfg.focusMarker, true)
        win:Layout()
    end)
    win.create.label:SetText(EllesmereUI.L("Create Focus Macro"))

    -- Keep alone in the middle, or beside Create while there is no macro.
    function win:Layout()
        local missing = MacroMissing()
        self.create:SetShown(missing)
        self.keep:ClearAllPoints()
        self.create:ClearAllPoints()
        if missing then
            self.keep:SetSize(110, 24)
            self.create:SetSize(150, 24)
            self.keep:SetPoint("BOTTOMLEFT", 16, 14)
            self.create:SetPoint("BOTTOMRIGHT", -16, 14)
        else
            self.keep:SetSize(150, 24)
            self.keep:SetPoint("BOTTOM", 0, 14)
        end
    end
end

-- suggested: the free marker with the accent outline.
local function ShowWindow(mine, suggested)
    if not win then BuildWindow() end
    win.text:SetText(EllesmereUI.Lf("Also on %s: %s", "|T" .. ICONS .. mine .. ":0|t", table.concat(names, ", ")))
    win.keep.label:SetText(EllesmereUI.Lf("Keep %1$s", _G["RAID_TARGET_" .. mine]))
    local x = -(#free * ICON + (#free - 1) * GAP) / 2
    for i = 1, 8 do win.icons[i]:Hide() end
    local accent = EllesmereUI.ELLESMERE_GREEN
    for i = 1, #free do
        local btn = win.icons[free[i]]
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", win, "TOP", x + (i - 1) * (ICON + GAP), -BAR_H - 36)
        if free[i] == suggested then
            btn.border:SetColor(accent.r, accent.g, accent.b, 1)
        else
            btn.border:SetColor(1, 1, 1, 0.2)
        end
        btn:Show()
    end
    win:Layout()
    win:Show()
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
            taken[marker] = true
            if marker == mine and kept[guid] ~= mine then
                clashers[#clashers + 1] = guid
                names[#names + 1] = PlainString(UnitName(PARTY[i])) or UNKNOWN
            end
        end
    end
    if #clashers == 0 then
        if win then win:Hide() end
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
    ShowWindow(mine, free[place % #free + 1])
end

local function Stop()
    if listening then
        listening = false
        ev:UnregisterAllEvents()
        wipe(heard)
        wipe(kept)
        if win then win:Hide() end
    end
    if cfg then ev:RegisterEvent("READY_CHECK") else ev:UnregisterEvent("READY_CHECK") end
end

local function Listen()
    if InCombatLockdown() or not ns.KT_InMythicDungeon() then return end
    wipe(kept)
    if not listening then
        listening = true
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
function ns.KT_ClashRefresh(settings)
    local marker = settings and tonumber(settings.focusMarker) or 0
    local on = settings and settings.enabled and settings.clashPopup and marker >= 1 and marker <= 8
    cfg = on and settings or nil
    if not (on and listening) then return Stop() end
    Evaluate()
end
