if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_SLCPopup.lua
--
--  One-time login popup announcing Simple Loot Council (released with 10.2)
--  to EXISTING users on both clients. The logo's mark beside a plain title heads
--  it, as it heads every Simple Loot Council window; under it a small council
--  table plays while the popup shows: an item up for council, four candidates
--  with their response and equipped gear, the votes arriving one by one and the
--  winner's row marked Awarded, all by fades. Four bullets (no video), then
--  Enable and Not Now: the module ships off (owner 2026-12-16), so
--  Enable reloads from the click with the module switched on as its pre-reload
--  work; once it is on, the pair reads Open Settings and Got It. Escape is the
--  right-hand button.
--
--  Only a character above level 10 whose guild rank is the Guild Master or an officer
--  sees it (Blizzard's own test: IsGuildLeader() or C_GuildInfo.IsGuildOfficer()),
--  or whose rank's name contains "officer", in any case;
--  any other login leaves the account's stamp alone, so it shows, once per
--  account, the first time such a character logs in.
--
--  NEW users never see it: the decision is taken at the parent ADDON_LOADED,
--  while EllesmereUIDB still holds only the previous session's data, exactly
--  as the earlier announcements do (a profile already carrying `addons` data
--  is an existing or upgrade user; a nil DB or none is a fresh install,
--  stamped at login so it never fires later either).
--
--  Retail and WoW Forever (owner 2026-12-16), never the 12.2 PTR, where the
--  one-time PTR warning is the login popup. Built on its first show, then
--  kept; the table's loop runs only while the popup shows.
--
--  Fires once, at PLAYER_LOGIN. Guarded by EllesmereUIDB.slcIntroShown. Only
--  the newest announcement stays live: the 10.0 popup is retired on both
--  clients (EllesmereUI_Release10Popup.lua), so nobody sees two back to back.
-------------------------------------------------------------------------------

local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end

-- Suite-only: a single-module standalone build ships no Simple Loot Council.
local EUI_HOST_ADDON = ...
local IS_STANDALONE = type(EUI_HOST_ADDON) == "string" and EUI_HOST_ADDON:find("Standalone") ~= nil
if IS_STANDALONE then return end

local PP = EllesmereUI.PanelPP
local SLC_FOLDER = "EllesmereUISimpleLootCouncil"
local SLC_PAGE = "Loot and Sessions"
local LOGO = "Interface\\AddOns\\EllesmereUISimpleLootCouncil\\art\\logo"
-- The logo's mark alone (the three lines with a check): the file's top-left
-- 34 x 24, at its own size beside the 26 px title.
local MARK_U, MARK_V0, MARK_V1 = 34 / 512, 3 / 64, 27 / 64
local MARK_W, MARK_H, MARK_GAP = 34, 24, 12
local WHITE = "Interface\\Buttons\\WHITE8X8"

local POPUP_W, TOP_PAD = 600, 30
local STAGE_W, STAGE_H = 520, 178
local BULLET_W = 470

local function L(s) return EllesmereUI.L(s) end

-------------------------------------------------------------------------------
--  Conflict-check handoff: the auto conflict check (EllesmereUI.lua, ~2 s
--  after load for existing users) waits while our popup is due or open, and
--  runs once it closes, so the two never stack.
-------------------------------------------------------------------------------
local function ReleaseConflictCheck()
    EllesmereUI._slcIntroPending = nil
    if EllesmereUIDB and EllesmereUIDB.firstInstallPopupShown and EllesmereUI._RunConflictCheck then
        C_Timer.After(0.3, EllesmereUI._RunConflictCheck)
    end
end

local function SLCLoaded()
    return C_AddOns.IsAddOnLoaded(SLC_FOLDER) and true or false
end

local function Text(parent, font, size, r, g, b, a)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(font, size, "")
    fs:SetTextColor(r or 1, g or 1, b or 1, a or 1)
    return fs
end

-------------------------------------------------------------------------------
--  The council table. Its parts are plain textures and font strings of ours;
--  one looping animation group fades them in a 7 s cycle while it plays.
-------------------------------------------------------------------------------
-- Simple Loot Council's default responses, in its own colors.
local RESP = {
    MAIN = { "Mainspec", 0.20, 0.80, 0.20 },
    OFF  = { "Offspec",  1.00, 0.60, 0.10 },
    MOG  = { "Transmog", 0.30, 0.75, 0.85 },
}
-- name, class color, response, equipped item qualities, votes it gets
local CANDIDATES = {
    { "Aurelith", 0.96, 0.55, 0.73, RESP.MAIN, { 4, 3 }, 3 },
    { "Kesh",     1.00, 0.49, 0.04, RESP.MAIN, { 3, 3 }, 1 },
    { "Vorrak",   0.78, 0.61, 0.43, RESP.OFF,  { 4, 4 }, 1 },
    { "Lunaria",  0.25, 0.78, 0.92, RESP.MOG,  { 4, 2 }, 0 },
}
local QUALITY = { [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 }, [4] = { 0.64, 0.21, 0.93 } }
local LOOP_S = 7
local VOTE_T0, VOTE_STEP, FADE_IN = 0.6, 0.42, 0.25
local AWARD_T, OUT_T, OUT_S = 3.3, 6.2, 0.6

local function Clamp01(v) return v < 0 and 0 or (v > 1 and 1 or v) end

local function BuildTable(parent, font, EG)
    local stage = CreateFrame("Frame", nil, parent)
    PP.Size(stage, STAGE_W, STAGE_H)
    local fill = stage:CreateTexture(nil, "BACKGROUND", nil, 1)
    fill:SetAllPoints()
    fill:SetColorTexture(0.072, 0.067, 0.062, 1)
    EllesmereUI.MakeBorder(stage, 1, 1, 1, 0.10, PP)

    -- The item up for council: its icon in an epic border, name and slot.
    local iconHost = CreateFrame("Frame", nil, stage)
    PP.Size(iconHost, 34, 34)
    PP.Point(iconHost, "TOPLEFT", stage, "TOPLEFT", 16, -14)
    local icon = iconHost:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture(C_Item.GetItemIconByID(19019) or "Interface\\Icons\\INV_Misc_QuestionMark")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local q4 = QUALITY[4]
    EllesmereUI.MakeBorder(iconHost, q4[1], q4[2], q4[3], 1, PP)
    local itemName = Text(stage, font, 13, q4[1] + 0.15, q4[2] + 0.2, q4[3], 1)
    PP.Point(itemName, "TOPLEFT", iconHost, "TOPRIGHT", 10, -2)
    itemName:SetText(L("Blade of the Ninth Council"))
    local itemSub = Text(stage, font, 11, 1, 1, 1, 0.45)
    PP.Point(itemSub, "TOPLEFT", itemName, "BOTTOMLEFT", 0, -4)
    itemSub:SetText(L("One-Hand Sword"))

    -- The votes counter at the top right.
    local votesLbl = Text(stage, font, 11, 1, 1, 1, 0.45)
    PP.Point(votesLbl, "TOPRIGHT", stage, "TOPRIGHT", -16, -16)
    votesLbl:SetText(L("COUNCIL VOTES"))
    local votesNum = Text(stage, font, 14, EG.r, EG.g, EG.b, 1)
    PP.Point(votesNum, "TOPRIGHT", votesLbl, "BOTTOMRIGHT", 0, -3)

    -- Column labels.
    local COL_NAME, COL_RESP, COL_GEAR, COL_VOTE = 16, 150, 270, 360
    local HEAD_Y, ROW_Y0, ROW_H = -60, -76, 23
    local function Head(text, x)
        local fs = Text(stage, font, 10, 1, 1, 1, 0.35)
        PP.Point(fs, "TOPLEFT", stage, "TOPLEFT", x, HEAD_Y)
        fs:SetText(L(text))
    end
    Head("CANDIDATE", COL_NAME); Head("RESPONSE", COL_RESP); Head("EQUIPPED", COL_GEAR); Head("VOTES", COL_VOTE)

    local rule = stage:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(1, 1, 1, 0.08)
    PP.Size(rule, STAGE_W - 32, 1)
    PP.Point(rule, "TOPLEFT", stage, "TOPLEFT", 16, HEAD_Y - 13)

    local pips, award = {}, {}
    for i, c in ipairs(CANDIDATES) do
        local y = ROW_Y0 - (i - 1) * ROW_H
        local name = Text(stage, font, 12, c[2], c[3], c[4], 1)
        PP.Point(name, "TOPLEFT", stage, "TOPLEFT", COL_NAME, y - 4)
        name:SetText(c[1])
        -- Response chip: a soft fill in the response's color with its name.
        local resp = c[5]
        local chip = stage:CreateTexture(nil, "ARTWORK")
        chip:SetColorTexture(resp[2], resp[3], resp[4], 0.16)
        PP.Size(chip, 84, 17)
        PP.Point(chip, "TOPLEFT", stage, "TOPLEFT", COL_RESP, y - 1)
        local respFs = Text(stage, font, 11, resp[2], resp[3], resp[4], 1)
        PP.Point(respFs, "CENTER", chip, "CENTER", 0, 0)
        respFs:SetText(L(resp[1]))
        -- Equipped gear: two small squares in their item quality.
        for g = 1, 2 do
            local q = QUALITY[c[6][g]]
            local sq = stage:CreateTexture(nil, "ARTWORK")
            sq:SetColorTexture(q[1], q[2], q[3], 0.85)
            PP.Size(sq, 15, 15)
            PP.Point(sq, "TOPLEFT", stage, "TOPLEFT", COL_GEAR + (g - 1) * 20, y)
            local inner = stage:CreateTexture(nil, "OVERLAY")
            inner:SetColorTexture(0.072, 0.067, 0.062, 1)
            PP.Size(inner, 11, 11)
            PP.Point(inner, "CENTER", sq, "CENTER", 0, 0)
        end
        -- Vote pips: an empty well each, the vote fading in over it.
        for v = 1, 3 do
            local x = COL_VOTE + (v - 1) * 16
            local well = stage:CreateTexture(nil, "ARTWORK")
            well:SetColorTexture(1, 1, 1, 0.07)
            PP.Size(well, 11, 11)
            PP.Point(well, "TOPLEFT", stage, "TOPLEFT", x, y - 2)
            if v <= c[7] then
                local pip = stage:CreateTexture(nil, "OVERLAY")
                pip:SetColorTexture(EG.r, EG.g, EG.b, 1)
                PP.Size(pip, 11, 11)
                PP.Point(pip, "TOPLEFT", stage, "TOPLEFT", x, y - 2)
                pip:SetAlpha(0)
                pips[#pips + 1] = pip
            end
        end
        if i == 1 then
            -- The winner's row: an accent band behind it and the Awarded tag.
            local band = stage:CreateTexture(nil, "BORDER")
            band:SetColorTexture(EG.r, EG.g, EG.b, 0.12)
            PP.Size(band, STAGE_W - 24, ROW_H - 2)
            PP.Point(band, "TOPLEFT", stage, "TOPLEFT", 12, y + 2)
            local edge = stage:CreateTexture(nil, "ARTWORK")
            edge:SetColorTexture(EG.r, EG.g, EG.b, 1)
            PP.Size(edge, 2, ROW_H - 2)
            PP.Point(edge, "TOPLEFT", band, "TOPLEFT", 0, 0)
            local tag = Text(stage, font, 11, EG.r, EG.g, EG.b, 1)
            PP.Point(tag, "TOPRIGHT", stage, "TOPRIGHT", -16, y - 3)
            tag:SetText(L("AWARDED"))
            award = { band, edge, tag }
            for _, r in ipairs(award) do r:SetAlpha(0) end
        end
    end
    local total = #pips

    -- The cycle: the votes arrive one by one (pips in row order), the winner
    -- is marked, and everything fades back out before the next round.
    local holder = CreateFrame("Frame", nil, stage)
    holder:SetSize(1, 1)
    holder:SetPoint("TOPLEFT")
    local ag = holder:CreateAnimationGroup()
    ag:SetLooping("REPEAT")
    local anim = ag:CreateAnimation("Animation")
    anim:SetDuration(LOOP_S)
    local lastCount
    anim:SetScript("OnUpdate", function(self)
        local t = (self:GetProgress() or 0) * LOOP_S
        local out = t >= OUT_T and 1 - Clamp01((t - OUT_T) / OUT_S) or 1
        local count = 0
        for i = 1, total do
            local a = Clamp01((t - VOTE_T0 - (i - 1) * VOTE_STEP) / FADE_IN)
            if a >= 1 then count = count + 1 end
            pips[i]:SetAlpha(a * out)
        end
        local aw = Clamp01((t - AWARD_T) / 0.4) * out
        for _, r in ipairs(award) do r:SetAlpha(aw) end
        if t >= OUT_T then count = 0 end
        if count ~= lastCount then
            lastCount = count
            votesNum:SetText(count .. " / " .. total)
        end
    end)
    votesNum:SetText("0 / " .. total)
    return stage, ag
end

-------------------------------------------------------------------------------
--  The popup, built on its first show
-------------------------------------------------------------------------------
local built

local function Build()
    local FONT = EllesmereUI._font or EllesmereUI.EXPRESSWAY
        or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
    local EG = EllesmereUI.ELLESMERE_GREEN
    local b = {}
    local Finish
    local dimmer, popup = EllesmereUI.BuildPopupShell("EUISLCIntro", {
        w = POPUP_W, h = 640, bump = 1.15,
        onEscape = function() Finish(false) end,
    })
    b.dimmer = dimmer

    local eyebrow = Text(popup, FONT, 13, EG.r, EG.g, EG.b, 0.9)
    PP.Point(eyebrow, "TOP", popup, "TOP", 0, -TOP_PAD)
    eyebrow:SetText(L("NEW IN ELLESMEREUI"))

    -- The title: the logo's mark left of the plain name, the pair centered (the
    -- title steps right by half the mark and its gap).
    local SHIFT = (MARK_W + MARK_GAP) / 2
    local title = Text(popup, FONT, 26)
    PP.Point(title, "TOP", eyebrow, "BOTTOM", SHIFT, -6)
    title:SetText(L("Simple Loot Council"))
    local mark = popup:CreateTexture(nil, "ARTWORK")
    mark:SetTexture(LOGO)
    mark:SetTexCoord(0, MARK_U, MARK_V0, MARK_V1)
    PP.Size(mark, MARK_W, MARK_H)
    PP.Point(mark, "RIGHT", title, "LEFT", -MARK_GAP, 0)

    local desc = Text(popup, FONT, 14, 1, 1, 1, 0.5)
    desc:SetWidth(POPUP_W - 110)
    desc:SetJustifyH("CENTER")
    desc:SetWordWrap(true)
    PP.Point(desc, "TOP", title, "BOTTOM", -SHIFT, -10)
    desc:SetText(L("Loot council voting for your raid, now part of EllesmereUI. Raiders say what each drop means to them, and the council votes."))

    local stage, ag = BuildTable(popup, FONT, EG)
    b.ag = ag

    -- Bullets: an accent dot, then the line.
    local BULLETS = {
        "Sessions start from the boss's drops, or on their own when a boss dies",
        "Raiders answer Mainspec, Offspec or Transmog, with a note",
        "The council compares equipped gear and past awards, then votes",
        "Votes, awards and loot history sync across the whole council",
    }
    local bullets = {}
    for i, line in ipairs(BULLETS) do
        local dot = popup:CreateTexture(nil, "ARTWORK")
        dot:SetTexture(WHITE)
        dot:SetVertexColor(EG.r, EG.g, EG.b, 1)
        PP.Size(dot, 5, 5)
        local fs = Text(popup, FONT, 14, 1, 1, 1, 0.72)
        fs:SetWidth(BULLET_W - 16)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(true)
        fs:SetText(L(line))
        PP.Point(dot, "TOPRIGHT", fs, "TOPLEFT", -10, -6)
        bullets[i] = fs
    end

    local primary = EllesmereUI.MakeActionButton(popup, FONT, "", EG.r, EG.g, EG.b, { w = 200 })
    local gotIt = EllesmereUI.MakeActionButton(popup, FONT, "", 1, 1, 1,
        { w = 200, secondary = true, hoverA = 0.8 })
    gotIt:SetScript("OnClick", function() Finish(false) end)
    primary:SetScript("OnClick", function()
        if SLCLoaded() then
            Finish(true)
        else
            -- Enable: the reload first (asked from the click), then the module
            -- switched on and the stamp saved as its pre-reload work.
            EllesmereUI.RequestReload(nil, nil, function()
                C_AddOns.EnableAddOn(SLC_FOLDER)
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.slcIntroShown = true
            end)
        end
    end)
    function b.PaintButtons()
        local on = SLCLoaded()
        primary._label:SetText(on and L("Open Settings") or L("Enable"))
        gotIt._label:SetText(on and L("Got It") or L("Not Now"))
    end

    local footnote = Text(popup, FONT, 12, 1, 1, 1, 0.35)
    footnote:SetWidth(POPUP_W - 90)
    footnote:SetJustifyH("CENTER")
    footnote:SetWordWrap(true)
    footnote:SetText(L("Made by Laxx. Works in raid groups. Find it under Simple Loot Council in /eui."))

    -- Stamp and close; open = Open Settings.
    Finish = function(open)
        if not EllesmereUIDB then EllesmereUIDB = {} end
        EllesmereUIDB.slcIntroShown = true
        ag:Stop()
        dimmer:Hide()
        ReleaseConflictCheck()
        if not open then return end
        if InCombatLockdown() then
            EllesmereUI.PrintError(L("Cannot open options during combat. Simple Loot Council is in /eui."))
            return
        end
        EllesmereUI:NavigateToElementSettings(SLC_FOLDER, SLC_PAGE)
    end

    -- Height from the laid-out text. A font string not yet rendered reports
    -- its unwrapped height, so this runs once shown and again a frame later.
    function b.Layout()
        local y = TOP_PAD + math.ceil(eyebrow:GetStringHeight() or 13) + 6
            + math.ceil(title:GetStringHeight() or 26) + 10
            + math.ceil(desc:GetStringHeight() or 34) + 22
        stage:ClearAllPoints()
        PP.Point(stage, "TOP", popup, "TOP", 0, -y)
        y = y + STAGE_H + 22
        for _, fs in ipairs(bullets) do
            fs:ClearAllPoints()
            PP.Point(fs, "TOPLEFT", popup, "TOPLEFT", (POPUP_W - BULLET_W) / 2 + 16, -y)
            y = y + math.ceil(fs:GetStringHeight() or 17) + 8
        end
        y = y + 12
        primary:ClearAllPoints()
        gotIt:ClearAllPoints()
        PP.Point(primary, "TOPRIGHT", popup, "TOP", -8, -y)
        PP.Point(gotIt, "TOPLEFT", popup, "TOP", 8, -y)
        footnote:ClearAllPoints()
        PP.Point(footnote, "TOP", popup, "TOP", 0, -(y + 38 + 14))
        local h = y + 38 + 14 + math.ceil(footnote:GetStringHeight() or 24) + 22
        PP.Size(popup, POPUP_W, h)
        EllesmereUI.ClampPopupToScreen(popup, POPUP_W, h)
    end
    return b
end

local function ShowSLCPopup()
    if not (PP and EllesmereUI.ELLESMERE_GREEN and EllesmereUI.BuildPopupShell and EllesmereUI.MakeBorder) then
        ReleaseConflictCheck()
        return
    end
    if not built then built = Build() end
    built.PaintButtons()
    built.dimmer:Show()
    built.Layout()
    built.ag:Play()
    C_Timer.After(0, function()
        if built.dimmer:IsShown() then built.Layout() end
    end)
end

EllesmereUI.ShowSLCIntroPopup = ShowSLCPopup

-------------------------------------------------------------------------------
--  Trigger: existing users, once, at login
--    "show" -> existing/upgrade user (a profile already carries addon data)
--    "new"  -> fresh install, or the session a first-install or style picker
--              owns; stamped at login so it never fires later
--    "done" -> already shown before
--    "ptr"  -> the 12.2 PTR (nothing stamped)
-------------------------------------------------------------------------------
local _decision

-- Who sees it. Rank permissions can arrive a moment after the loading screen, so
-- a guild member who does not read as an officer yet asks for the roster and
-- hears the guild events for OFFICER_WAIT seconds at most, then unregisters.
local OFFICER_WAIT = 5
local MIN_LEVEL = 11

local function GuildOfficer()
    if IsGuildLeader() or C_GuildInfo.IsGuildOfficer() then return true end
    local _, rank = GetGuildInfo("player")
    rank = EllesmereUI.PlainString(rank)
    return rank ~= nil and rank:lower():find("officer", 1, true) ~= nil
end

local officerWatch
local function WhenEligible(show)
    if UnitLevel("player") < MIN_LEVEL or not IsInGuild() then
        ReleaseConflictCheck()
        return
    end
    if GuildOfficer() then
        show()
        return
    end
    officerWatch = officerWatch or CreateFrame("Frame")
    local done = false
    local function Stop(eligible)
        if done then return end
        done = true
        officerWatch:UnregisterAllEvents()
        officerWatch:SetScript("OnEvent", nil)
        if eligible then show() else ReleaseConflictCheck() end
    end
    officerWatch:SetScript("OnEvent", function()
        if GuildOfficer() then Stop(true) end
    end)
    officerWatch:RegisterEvent("GUILD_ROSTER_UPDATE")
    officerWatch:RegisterEvent("GUILD_RANKS_UPDATE")
    officerWatch:RegisterEvent("PLAYER_GUILD_UPDATE")
    C_GuildInfo.GuildRoster()
    C_Timer.After(OFFICER_WAIT, function() Stop(false) end)
end

local function ComputeDecision()
    -- 12.2 UNTAGGED [C_DamageMeter amounts]: on the 12.2 PTR the one-time PTR warning (the head of
    -- EllesmereUI._RunConflictCheck) is the login popup instead: this announcement never shows
    -- there and nothing is stamped, so the conflict check is not held. Delete with that warning.
    if EllesmereUI.IS_122 == true then return "ptr" end
    if EllesmereUI._firstInstallPending then return "new" end
    if not EllesmereUIDB then return "new" end
    if EllesmereUIDB.slcIntroShown then return "done" end
    if EllesmereUIDB.styleChoicePending then
        EllesmereUIDB.slcIntroShown = true
        return "new"
    end
    local profiles = EllesmereUIDB.profiles
    if type(profiles) == "table" then
        for _, prof in pairs(profiles) do
            if type(prof) == "table" and type(prof.addons) == "table" and next(prof.addons) then
                return "show"
            end
        end
    end
    EllesmereUIDB.slcIntroShown = true
    return "new"
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, addonName)
    if event == "ADDON_LOADED" then
        if addonName ~= "EllesmereUI" then return end
        self:UnregisterEvent("ADDON_LOADED")
        _decision = ComputeDecision()
        if _decision == "show" then
            EllesmereUI._slcIntroPending = true
        end
    elseif event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")
        if _decision == "new" or EllesmereUI._firstInstallPending then
            if not EllesmereUIDB then EllesmereUIDB = {} end
            EllesmereUIDB.slcIntroShown = true
            if EllesmereUI._slcIntroPending then ReleaseConflictCheck() end
            return
        end
        if _decision ~= "show" then return end
        local function TryShow()
            if EllesmereUIDB and EllesmereUIDB.slcIntroShown then
                ReleaseConflictCheck()
                return
            end
            -- Defer behind an older login announcement still pending or open.
            if EllesmereUI._release10IntroPending or EllesmereUI._kickTrackerIntroPending
                or EllesmereUI._launchVideoIntroPending then
                C_Timer.After(0.4, TryShow)
                return
            end
            WhenEligible(ShowSLCPopup)
        end
        -- Shown once the loading screen is down (text built behind it is never
        -- laid out); the 8 s fallback covers a client that never reports it.
        local function Go()
            if self._go == nil then return end
            self._go = nil
            self:UnregisterEvent("LOADING_SCREEN_DISABLED")
            C_Timer.After(0.5, TryShow)
        end
        self._go = Go
        self:RegisterEvent("LOADING_SCREEN_DISABLED")
        C_Timer.After(8, Go)
    elseif event == "LOADING_SCREEN_DISABLED" then
        if self._go then self._go() end
    end
end)

-------------------------------------------------------------------------------
--  Reset command: the announcement fires again on the next /reload (testing).
-------------------------------------------------------------------------------
SLASH_EUISLCINTRO1 = "/euislcintro"
SlashCmdList["EUISLCINTRO"] = function()
    if EllesmereUIDB then EllesmereUIDB.slcIntroShown = nil end
    EllesmereUI.Print(EllesmereUI.COLOR_CODES.BRAND .. L("EllesmereUI:|r Simple Loot Council announcement reset. It fires on your next /reload on a guild officer above level 10."))
end
