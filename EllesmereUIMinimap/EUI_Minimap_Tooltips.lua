if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Minimap_Tooltips.lua
--
--  The friends tooltip and the calendar tooltip with its lockout list.
--  Reads the earlier Minimap files through ns._internals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._internals
-- EllesmereUIMinimap.lua or an earlier EUI_Minimap_*.lua file failed to load.
if not I or I.broken then return end
I.broken = true

local EBS, GetCustomTooltipScale = I.EBS, I.GetCustomTooltipScale

-- Shared state: one copy per file. A write goes through the Set<Name>
-- function of ns._internals, which hands the value to every copy.
local MO_Evaluate
I.moEvaluateSetters[#I.moEvaluateSetters + 1] = function(v) MO_Evaluate = v end

-------------------------------------------------------------------------------
--  Friends Online indicator: guild, BNet favorites and BNet/character friends on
--  hover. No background work: the data is read when the tooltip opens, the hover
--  asks the server for fresh guild / friend zones, and only the open tooltip listens.
-------------------------------------------------------------------------------
local FRIENDS_ATLAS = "housefinder_neighborhood-friends-icon"

local function GatherOnlineFriends()
    local guild, favorites, friends = {}, {}, {}
    -- One character on two lists is told by its GUID: a namesake is someone else.
    local seenBNet = {}
    -- Notes are stored raw: the tooltip cleans only the rows it shows, and only with Show Notes on.

    if IsInGuild and IsInGuild() then
        local total = GetNumGuildMembers() or 0
        local myGUID = UnitGUID("player")
        for i = 1, total do
            local name, _, _, level, _, zone, publicNote, _, online, _, classFile, _, _, _, _, _, guid = GetGuildRosterInfo(i)
            if online and name and guid ~= myGUID then
                local short = name:match("^([^%-]+)") or name
                -- Fix "Name-Realm-Realm" to "Name-Realm"
                guild[#guild + 1] = { name = short, full = EllesmereUI.BuildFullName(name) or name, guid = guid, class = classFile, zone = zone or "", level = level, note = publicNote, kind = "guild" }
            end
        end
    end

    local numBNet = BNGetNumFriends and BNGetNumFriends() or 0
    for i = 1, numBNet do
        local acct = C_BattleNet and C_BattleNet.GetFriendAccountInfo and C_BattleNet.GetFriendAccountInfo(i)
        if acct then
            local gameInfo = acct.gameAccountInfo
            if gameInfo and gameInfo.isOnline and gameInfo.clientProgram == "WoW" then
                local charName = gameInfo.characterName
                if charName == "" then charName = nil end -- no character, as nil
                local classFile = (gameInfo.classFilename ~= "" and gameInfo.classFilename)
                    or EllesmereUI.ClassTokenFromLocalized(gameInfo.className)
                if gameInfo.classID and C_CreatureInfo and C_CreatureInfo.GetClassInfo then
                    local ci = C_CreatureInfo.GetClassInfo(gameInfo.classID)
                    if ci and ci.classFile then classFile = ci.classFile end
                end
                local zone = gameInfo.areaName or ""
                -- Fix "Name-Realm-Realm" to "Name-Realm". None for a character of another
                -- WoW version: nobody to invite here (a whisper goes by Battle.net name).
                local full = (gameInfo.wowProjectID == WOW_PROJECT_ID or gameInfo.wowProjectID == nil)
                    and (EllesmereUI.BuildFullName(charName, gameInfo.realmName) or charName) or nil
                -- Battle tag without the #discriminator (fall back to accountName/RealID)
                local rawTag = acct.battleTag or acct.accountName
                local tagName = rawTag and rawTag:match("^([^#]+)") or rawTag
                local entry = {
                    name = charName or tagName or "???",
                    full = full,
                    noChar = not charName,
                    guid = gameInfo.playerGuid,
                    class = classFile,
                    zone = zone,
                    level = gameInfo.characterLevel,
                    bnetTag = tagName,
                    bnetName = acct.accountName or acct.battleTag,
                    bnetID = acct.bnetAccountID,
                    isFavorite = acct.isFavorite,
                    note = acct.note,
                    kind = "bnet",
                }
                if entry.guid then seenBNet[entry.guid] = true end
                if acct.isFavorite then
                    favorites[#favorites + 1] = entry
                else
                    friends[#friends + 1] = entry
                end
            end
        end
    end

    -- Character friends, skipping anyone already seen on the BNet list.
    local numChar = C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetNumFriends() or 0
    for i = 1, numChar do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        if info and info.connected then
            local charName = info.name
            if charName and not seenBNet[info.guid] then
                friends[#friends + 1] = {
                    name = charName:match("^([^%-]+)") or charName,
                    full = EllesmereUI.BuildFullName(charName) or charName,
                    guid = info.guid,
                    class = EllesmereUI.ClassTokenFromLocalized(info.className),
                    zone = info.area or "",
                    level = info.level,
                    note = info.notes,
                    kind = "char",
                }
            end
        end
    end

    -- Guild members are removed from the friends lists to avoid duplicates.
    local guildSet = {}
    for _, g in ipairs(guild) do
        if g.guid then guildSet[g.guid] = true end
    end
    for i = #friends, 1, -1 do
        if guildSet[friends[i].guid] then table.remove(friends, i) end
    end
    for i = #favorites, 1, -1 do
        if guildSet[favorites[i].guid] then table.remove(favorites, i) end
    end

    -- Sort by zone (empty zones last), then name -- groups same-location together
    local function byZone(a, b)
        local az, bz = a.zone or "", b.zone or ""
        if (az == "") ~= (bz == "") then return az ~= "" end
        if az ~= bz then return az < bz end
        return (a.name or "") < (b.name or "")
    end
    -- Friends/favorites sort A-Z by battle tag (fall back to name); guild stays grouped by zone
    local function byTag(a, b)
        return (a.bnetTag or a.name or ""):lower() < (b.bnetTag or b.name or ""):lower()
    end
    table.sort(guild, byZone)
    table.sort(favorites, byTag)
    table.sort(friends, byTag)

    return guild, favorites, friends
end

-- Custom two-column friends tooltip (same pattern as the M+ death tooltip). FTT_FONT
-- stays file-scope (shared with the calendar tooltip below); everything else lives
-- in the do-block.
-- Only ShowFriendsTooltip/HideFriendsTooltip are used outside, hence the forward declarations.
local function FTT_FONT()
    return (EllesmereUI.GetFontPath("minimap")) or EllesmereUI.EXPRESSWAY or "Fonts\\FRIZQT__.TTF"
end
local ShowFriendsTooltip, HideFriendsTooltip
do
local _friendsTT
local _friendsTTRows = {}
local _friendsTTHeaders = {}
local _friendsTTDividers = {}
local FTT_PAD     = 8
local FTT_ROW_H   = 14
local FTT_HDR_H   = 16
local FTT_GAP     = 2
local FTT_DIV_PAD = 5   -- padding above and below the divider line
local FTT_NOTE_H  = 12  -- height of the optional note line under a row
local FTT_NOTE_INDENT = 8
local FTT_NOTE_MAX_W  = 260  -- longer notes truncate instead of widening the tooltip
local FTT_HDR_MAX_W   = 260  -- a section title widens the tooltip up to this, then truncates
local NO_COMMUNITIES  = {}   -- community sections while the option is off (read only)

-- The name and note lines and the section headers (a community's title) show
-- other players' writing: a font family (no outline, no shadow), so Cyrillic,
-- Korean and Chinese letters draw in the client's own faces. Every font write
-- to those strings goes through here: a string keeps the face of its first
-- write, so a plain SetFont before it would stick.
local function FTTNameFont(fs, size)
    EllesmereUI.SetFontFamily(fs, FTT_FONT(), size, "", false)
end

-- The tooltip hides the moment the cursor is on none of the friends button, the
-- tooltip and the rows' menu (owner 2026-11-27, replacing the 0.15 s hide grace of
-- 2026-05-24). Its rows take clicks, so the cursor must reach it across the gap it
-- hangs from the button by (EBS._Grow.edge, 4 units): the tooltip's mouse area
-- reaches across that gap (FTTPlace), and the hover test counts it, so crossing
-- it never hides the tooltip. Back on the tooltip while it fades out (Relaxed
-- Animations), it stays up.
local FTT_BRIDGE = 5        -- the anchor's 4-unit gap and one more
local _fttMenuOpen = false
local _fttOwner             -- the button the tooltip hangs from
-- IsMouseOver offsets (top, bottom, left, right) that add the bridge on the side
-- facing the button, per grow direction.
local FTT_REACH = {
    left  = { 0, 0, 0, FTT_BRIDGE },
    right = { 0, 0, -FTT_BRIDGE, 0 },
    up    = { 0, -FTT_BRIDGE, 0, 0 },
    down  = { FTT_BRIDGE, 0, 0, 0 },
}
local _fttReach = FTT_REACH.left

local function CancelFTTHide()
    EllesmereUI.KeepTooltipFrame(_friendsTT)
end

-- The cursor on the tooltip or on its button.
local function FTTCursorOn()
    local tt = _friendsTT
    local r = _fttReach
    if tt and tt:IsShown() and tt:IsMouseOver(r[1], r[2], r[3], r[4]) then return true end
    return _fttOwner and _fttOwner:IsMouseOver() or false
end

local function FTTHovered()
    return _fttMenuOpen or FTTCursorOn()
end

local function ScheduleFTTHide()
    if FTTHovered() then return end
    EllesmereUI.HideTooltipFrame(_friendsTT)
end

-- Protected content = anywhere chat/whisper secret values can taint Blizzard's chat
-- code: a Mythic+ run (entire run), raid combat, rated/instanced PvP. That is exactly
-- EllesmereUI.InProtectedInstance(), the canonical EUI guard for taint-sensitive ops.
-- Whispering is suppressed entirely there; invites stay allowed.
local function FTTInProtectedContent()
    return EllesmereUI.InProtectedInstance() or false
end

-- Open a whisper. BNet friends go via their Battle.net account (reaches any character/
-- faction/realm), everyone else by character name. An explicit chat frame skips
-- ChatFrame_SendTell's FCF_OpenTemporaryWindow path (SetTellTarget/windowList/
-- MessageEventHandler taint cascade); a "/w" macro can't open the editbox, only send.
local function FTTOpenWhisper(charName, bnetName)
    -- Suppress whispers in protected content, and while /euidev is on (it forces the
    -- same secret-value environment as a real Mythic+). InProtectedInstance() itself
    -- reports true in dev mode; the separate branch exists only for the clearer message.
    local blocked
    if EllesmereUI.IsDevModeActive() then
        blocked = "This action is protected while dev mode (/euidev) is on."
    elseif FTTInProtectedContent() then
        blocked = "This action is protected in Mythic+ and raid combat."
    end
    if blocked then
        if UIErrorsFrame then UIErrorsFrame:AddMessage(blocked, 1.0, 0.3, 0.3, 1.0) end
        return
    end
    if bnetName and bnetName ~= "" then
        local sendBN = (ChatFrameUtil and ChatFrameUtil.SendBNetTell) or ChatFrame_SendBNetTell
        if sendBN then sendBN(bnetName, DEFAULT_CHAT_FRAME); return end
    end
    if charName and charName ~= "" then
        local sendTell = (ChatFrameUtil and ChatFrameUtil.SendTell) or ChatFrame_SendTell
        -- Fix "Name-Realm-Realm" to "Name-Realm"
        local target = EllesmereUI.BuildFullName(charName) or charName
        if sendTell then sendTell(target, DEFAULT_CHAT_FRAME) end
    end
end

local _fttMenu

-- The cursor left the button, the tooltip, a row or the menu's side area (_side).
-- An open menu holds the tooltip, but gets no OnLeave from a cursor that never
-- entered it: with the cursor on none of them it closes here, and its OnHide hides
-- the tooltip.
local function FTTLeave()
    if _fttMenuOpen and not _fttMenu:IsMouseOver() and not _fttMenu._side:IsMouseOver()
        and not FTTCursorOn() then
        _fttMenu:Hide()
    else
        ScheduleFTTHide()
    end
end

-- Reusable right-click menu: plain buttons. Whisper -> FTTOpenWhisper (frame-scoped,
-- no FCF taint); Invite -> C_PartyInfo.InviteUnit (taint-safe, opens no chat window).
local function GetFTTMenu()
    if _fttMenu then return _fttMenu end
    local PAD, RH, MW = 4, 18, 96
    local m = CreateFrame("Frame", nil, UIParent)
    m:SetFrameStrata("TOOLTIP")
    m:SetFrameLevel(500)
    m:SetClampedToScreen(true)
    m:EnableMouse(true)
    m:SetSize(MW, PAD * 2 + RH * 2)
    m:Hide()
    local bg = m:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.067, 0.067, 0.067, 0.95)
    EllesmereUI.MakeBorder(m, 1, 1, 1, 0.15, EllesmereUI.PanelPP)

    -- The items ask too: a fast cursor leaves one without touching the menu's edge.
    local function CloseIfLeft()
        if not m:IsMouseOver() then m:Hide() end
    end

    local function MakeItem(text, yOff, onClick)
        local b = CreateFrame("Button", nil, m)
        b:RegisterForClicks("AnyUp")
        b:SetPoint("TOPLEFT", m, "TOPLEFT", PAD, yOff)
        b:SetPoint("TOPRIGHT", m, "TOPRIGHT", -PAD, yOff)
        b:SetHeight(RH)
        local hl = b:CreateTexture(nil, "BACKGROUND")
        hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.10); hl:Hide()
        b:SetScript("OnEnter", function() hl:Show() end)
        b:SetScript("OnLeave", function() hl:Hide(); CloseIfLeft() end)
        b:SetScript("OnClick", function()
            onClick(m._target, m._bnet)
            m:Hide()
        end)
        local fs = b:CreateFontString(nil, "OVERLAY")
        fs:SetFont(FTT_FONT(), 11, "")
        fs:SetJustifyH("LEFT")
        fs:SetPoint("LEFT", b, "LEFT", 6, 0)
        fs:SetText(text)
    end

    -- Whisper(charName, bnetName); Invite always uses the character name.
    MakeItem(EllesmereUI.L("Whisper"), -PAD, FTTOpenWhisper)
    MakeItem(EllesmereUI.L("Invite"), -PAD - RH, function(target)
        if target and target ~= "" and C_PartyInfo and C_PartyInfo.InviteUnit then
            C_PartyInfo.InviteUnit(EllesmereUI.BuildFullName(target) or target)
        end
    end)

    m:SetScript("OnLeave", CloseIfLeft)
    m:SetScript("OnHide", function()
        _fttMenuOpen = false
        ScheduleFTTHide()
    end)
    -- On the last rows the menu hangs out below the tooltip. This area, behind the
    -- tooltip (level 200), spans from the row to the menu's bottom, so the cursor can
    -- cut that corner on its way to a menu item. Hover only: a click goes to what is
    -- beneath, through the template, since SetPropagateMouseClicks is blocked in combat.
    local side = CreateFrame("Frame", nil, m, "InsecureMouseClicksPropagatorTemplate")
    side:SetFrameLevel(199)
    side:EnableMouse(true)
    side:SetPoint("BOTTOMRIGHT", m, "BOTTOMLEFT", 0, 0)
    side:SetScript("OnLeave", FTTLeave)
    side:SetMouseClickEnabled(false)  -- after the script, which turns clicks on
    m._side = side
    _fttMenu = m
    return m
end

local function FTTShowRowMenu(rowBtn)
    local target = rowBtn and rowBtn._fttTarget
    local bnet = rowBtn and rowBtn._fttBnet
    if (not target or target == "") and (not bnet or bnet == "") then return end
    local m = GetFTTMenu()
    m._target = target
    m._bnet = bnet
    _fttMenuOpen = true
    CancelFTTHide()
    m:ClearAllPoints()
    m:SetPoint("TOPLEFT", rowBtn, "TOPRIGHT", 0, 0)
    m._side:SetPoint("TOPLEFT", rowBtn, "TOPLEFT", 0, 0)
    m:Show()
end

local function GetFriendsTT()
    if _friendsTT then return _friendsTT end
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetFrameStrata("TOOLTIP")
    f:SetFrameLevel(200)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetScript("OnEnter", CancelFTTHide)
    f:SetScript("OnLeave", FTTLeave)
    f:HookScript("OnHide", function() if _fttMenu then _fttMenu:Hide() end end)
    f:Hide()
    -- The tooltip look (the game tooltip's while Blizzard Skins+ reskins it).
    EllesmereUI.MakeTooltipLook(f)
    -- Hovering this tooltip counts as hovering the extra-button stack (crossing onto it
    -- must not hide them); MO_OverAny reads it via EBS since this local is do-block
    -- scoped. The OnHide hook is required or nothing re-runs the fade-out on close.
    EBS._friendsTT = f
    f:HookScript("OnShow", function() if MO_Evaluate then MO_Evaluate() end end)
    f:HookScript("OnHide", function() if MO_Evaluate then MO_Evaluate() end end)
    -- Fresh guild/friend zones arrive after the hover asked for them: one redraw on
    -- the next frame per burst of updates (hidden until an update shows it), while
    -- hovered, not while fading out or with the row menu open.
    local refresh = CreateFrame("Frame")
    refresh:Hide()
    refresh:SetScript("OnEvent", function(self) self:Show() end)
    refresh:SetScript("OnUpdate", function(self)
        self:Hide()
        if not _fttMenuOpen and FTTHovered() then ShowFriendsTooltip(_fttOwner) end
    end)
    f:HookScript("OnShow", function()
        refresh:RegisterEvent("GUILD_ROSTER_UPDATE")
        refresh:RegisterEvent("FRIENDLIST_UPDATE")
    end)
    f:HookScript("OnHide", function()
        refresh:UnregisterAllEvents()
        refresh:Hide()
    end)
    _friendsTT = f
    return f
end

-- Guild and character-friend zones are cached until asked for: ask at most
-- once per 10 s, out of combat; the reply redraws the open tooltip.
local _fttLastAsk = 0
local function FTTRequestZones()
    local now = GetTime()
    if InCombatLockdown() or (now - _fttLastAsk) < 10 then return end
    _fttLastAsk = now
    if IsInGuild() then C_GuildInfo.GuildRoster() end
    if C_FriendList.IsLegacyFriendSystemEnabled() then C_FriendList.ShowFriends() end
end

-- Hangs the tooltip from its button on the grow side and stretches its mouse
-- area across the gap to the button; the hover test's reach matches.
local function FTTPlace(tt, anchor)
    local dir = EBS._Grow.Dir()
    if not EBS._Grow.edge[dir] then dir = "left" end
    local gpt = EBS._Grow.edge[dir]
    tt:ClearAllPoints()
    tt:SetPoint(gpt[1], anchor, gpt[2], gpt[3], gpt[4])
    _fttOwner = anchor
    _fttReach = FTT_REACH[dir]
    local b = FTT_BRIDGE
    if dir == "left" then
        tt:SetHitRectInsets(0, -b, 0, 0)
    elseif dir == "right" then
        tt:SetHitRectInsets(-b, 0, 0, 0)
    elseif dir == "up" then
        tt:SetHitRectInsets(0, 0, 0, -b)
    else
        tt:SetHitRectInsets(0, 0, -b, 0)
    end
end

local function EnsureFTTRow(idx)
    if _friendsTTRows[idx] then return _friendsTTRows[idx] end
    local tt = GetFriendsTT()
    local btn = CreateFrame("Button", nil, tt)
    btn:EnableMouse(true)
    btn:RegisterForClicks("AnyUp")
    btn:SetHeight(FTT_ROW_H)
    local hl = btn:CreateTexture(nil, "BACKGROUND")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    hl:Hide()
    btn._hl = hl
    btn:SetScript("OnEnter", function(self)
        CancelFTTHide()
        if self._entry and (self._fttTarget or self._fttBnet) then self._hl:Show() end
    end)
    btn:SetScript("OnLeave", function(self)
        self._hl:Hide()
        FTTLeave()
    end)
    -- Left-click whispers (frame-scoped, no FCF taint); right-click opens the menu.
    -- A row with no one to whisper (a Battle.net community member) takes no clicks.
    btn:SetScript("OnClick", function(self, mouseButton)
        if not (self._entry and (self._fttTarget or self._fttBnet)) then return end
        if mouseButton == "RightButton" then
            FTTShowRowMenu(self)
        elseif mouseButton == "LeftButton" then
            FTTOpenWhisper(self._fttTarget, self._fttBnet)
            CancelFTTHide()
            EllesmereUI.HideTooltipFrame(_friendsTT)
        end
    end)
    -- Name/zone are centred on the first line (not the button), so a note row can grow
    -- the button downward without moving them.
    local nameFS = btn:CreateFontString(nil, "OVERLAY")
    FTTNameFont(nameFS, 10)
    nameFS:SetJustifyH("LEFT")
    nameFS:SetPoint("LEFT", btn, "TOPLEFT", 0, -FTT_ROW_H / 2)
    local zoneFS = btn:CreateFontString(nil, "OVERLAY")
    zoneFS:SetFont(FTT_FONT(), 10, "")
    zoneFS:SetJustifyH("RIGHT")
    zoneFS:SetPoint("RIGHT", btn, "TOPRIGHT", 0, -FTT_ROW_H / 2)
    -- Optional second line: guild/friend note, indented, truncated to the row width.
    -- One line only: a line break inside a note would overlap the rows around it.
    local noteFS = btn:CreateFontString(nil, "OVERLAY")
    FTTNameFont(noteFS, 9)
    noteFS:SetJustifyH("LEFT")
    noteFS:SetWordWrap(false)
    noteFS:SetMaxLines(1)
    noteFS:SetTextColor(0.75, 0.75, 0.75, 0.9)
    noteFS:SetPoint("LEFT", btn, "TOPLEFT", FTT_NOTE_INDENT, -FTT_ROW_H - FTT_NOTE_H / 2)
    noteFS:SetPoint("RIGHT", btn, "TOPRIGHT", 0, -FTT_ROW_H - FTT_NOTE_H / 2)
    noteFS:Hide()
    _friendsTTRows[idx] = { button = btn, name = nameFS, zone = zoneFS, note = noteFS }
    return _friendsTTRows[idx]
end

-- Row targets (read by its OnClick and the menu): target = character name (invite + character whisper), bnet = Battle.net account (preferred for whisper).
local function FTTSetRowTarget(btn, target, bnet)
    btn._fttTarget = target
    btn._fttBnet = bnet
end

local function EnsureFTTHeader(idx)
    if _friendsTTHeaders[idx] then return _friendsTTHeaders[idx] end
    local tt = GetFriendsTT()
    local fs = tt:CreateFontString(nil, "OVERLAY")
    FTTNameFont(fs, 12)
    fs:SetJustifyH("CENTER")
    fs:SetWordWrap(false)
    fs:SetMaxLines(1)
    fs:SetTextColor(1, 1, 1, 0.9)
    _friendsTTHeaders[idx] = fs
    return fs
end

local function EnsureFTTDivider(idx)
    if _friendsTTDividers[idx] then return _friendsTTDividers[idx] end
    local tt = GetFriendsTT()
    local tex = tt:CreateTexture(nil, "ARTWORK")
    tex:SetColorTexture(1, 1, 1, 0.12)
    local PP = EllesmereUI.PP
    if PP and PP.Snap then
        tex:SetHeight(PP.Snap(1))
    else
        tex:SetHeight(1)
    end
    _friendsTTDividers[idx] = tex
    return tex
end

function ShowFriendsTooltip(anchor)
    -- No minimap tooltip while Click to Edit Anything is on.
    if EllesmereUI._clickToEditActive then return end
    CancelFTTHide()
    FTTRequestZones()
    local guild, favorites, friends = GatherOnlineFriends()
    local mp = EBS.db and EBS.db.profile and EBS.db.profile.minimap
    -- Opt-in: one section per community with someone online (EllesmereUI_Communities.lua).
    local communities = (mp and mp.friendsCommunities and EllesmereUI.Communities.GatherOnline()) or NO_COMMUNITIES
    local tt = GetFriendsTT()
    -- Scale the whole tooltip to the user's Custom Tooltip Size and the game
    -- tooltip's Font Size Scale (re-applied each show).
    tt:SetScale(GetCustomTooltipScale() * EllesmereUI.TooltipFontScale())
    local total = #guild + #favorites + #friends
    for _, sec in ipairs(communities) do total = total + #sec.list end

    local maxRows = mp and tonumber(mp.friendsMaxRows) or 0
    if maxRows and maxRows < 0 then maxRows = 0 end
    -- Hard cap 30 rows per section, even at 0 ("no cap") or stale over-max values -- big guilds otherwise build enormous tooltips. Overflow gets "...and N more".
    if maxRows == 0 or maxRows > 30 then maxRows = 30 end
    local showNotes = mp and mp.friendsShowNotes

    local font = FTT_FONT()
    for i = 1, #_friendsTTRows do
        FTTNameFont(_friendsTTRows[i].name, 10)
        _friendsTTRows[i].zone:SetFont(font, 10, "")
    end
    for i = 1, #_friendsTTHeaders do
        FTTNameFont(_friendsTTHeaders[i], 12)
    end

    -- Hide pooled elements and clear stale entry refs.
    for i = 1, #_friendsTTRows do
        local r = _friendsTTRows[i]
        r.name:Hide()
        r.zone:Hide()
        r.note:Hide()
        if r.button then
            r.button:Hide()
            r.button:SetHeight(FTT_ROW_H)
            r.button._entry = nil
            FTTSetRowTarget(r.button, nil)
            if r.button._hl then r.button._hl:Hide() end
        end
    end
    for i = 1, #_friendsTTHeaders do _friendsTTHeaders[i]:Hide() end
    for i = 1, #_friendsTTDividers do _friendsTTDividers[i]:Hide() end

    if total == 0 then
        local row = EnsureFTTRow(1)
        FTTNameFont(row.name, 10)
        row.name:SetText(EllesmereUI.COLOR_CODES.DIM .. EllesmereUI.L("No friends online") .. "|r")
        row.zone:SetText("")
        tt:SetSize(FTT_PAD * 2 + 140, FTT_PAD + FTT_ROW_H + FTT_PAD)
        row.button:ClearAllPoints()
        row.button:SetPoint("TOPLEFT", tt, "TOPLEFT", FTT_PAD, -FTT_PAD)
        row.button:SetPoint("TOPRIGHT", tt, "TOPRIGHT", -FTT_PAD, -FTT_PAD)
        row.button._entry = nil
        FTTSetRowTarget(row.button, nil)
        row.button:Show()
        row.name:Show()
        FTTPlace(tt, anchor)
        EllesmereUI.ShowTooltipFrame(tt)
        return total
    end

    local sections = {}
    if #favorites > 0 then sections[#sections + 1] = { title = "Favorites", list = favorites } end
    if #guild > 0 then sections[#sections + 1] = { title = "Guild", list = guild } end
    if #friends > 0 then sections[#sections + 1] = { title = "Friends", list = friends } end
    -- Community names are the players' own: shown as written, never translated.
    for _, sec in ipairs(communities) do
        sections[#sections + 1] = { title = sec.title, list = sec.list, rawTitle = true }
    end

    local rowIdx = 0
    local hdrIdx = 0
    local divIdx = 0
    local maxNameW, maxZoneW, maxNoteW, maxHdrW = 0, 0, 0, 0
    local curY = -FTT_PAD

    for si, sec in ipairs(sections) do
        -- Divider line between sections (not before the first)
        if si > 1 then
            curY = curY - FTT_DIV_PAD
            divIdx = divIdx + 1
            local div = EnsureFTTDivider(divIdx)
            div:ClearAllPoints()
            div:SetPoint("TOPLEFT", tt, "TOPLEFT", FTT_PAD, curY)
            div:SetPoint("TOPRIGHT", tt, "TOPRIGHT", -FTT_PAD, curY)
            div:Show()
            curY = curY - div:GetHeight() - FTT_DIV_PAD
        end

        curY = curY - 5  -- spacing above header
        hdrIdx = hdrIdx + 1
        local hdr = EnsureFTTHeader(hdrIdx)
        FTTNameFont(hdr, 12)
        local ac = EllesmereUI.ELLESMERE_GREEN or EllesmereUI._accentColor
        local acHex = ac and format("%02x%02x%02x", (ac.r or 0.05) * 255, (ac.g or 0.82) * 255, (ac.b or 0.62) * 255) or "0cd29f"
        hdr:SetText((sec.rawTitle and sec.title or EllesmereUI.L(sec.title)) .. " (|cff" .. acHex .. #sec.list .. "|r)")
        hdr:ClearAllPoints()
        hdr:SetPoint("TOP", tt, "TOP", 0, curY)
        hdr:Show()
        local hw = hdr:GetUnboundedStringWidth() or 0
        if hw > maxHdrW then maxHdrW = hw end
        curY = curY - FTT_HDR_H - 5  -- spacing below header

        local shown = #sec.list
        if maxRows > 0 and shown > maxRows then shown = maxRows end
        for i = 1, shown do
            local e = sec.list[i]
            rowIdx = rowIdx + 1
            local row = EnsureFTTRow(rowIdx)
            FTTNameFont(row.name, 10)
            row.zone:SetFont(font, 10, "")

            -- The suite's class colors (a custom one included); a class the client
            -- does not know stays uncolored.
            local cc = e.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[e.class]
                and EllesmereUI.GetClassColor(e.class)
            local colored = cc and EllesmereUI.ColorText(e.name, cc.r, cc.g, cc.b) or e.name
            -- BNet friends: show battle tag before the in-game name, e.g. "Bigmacz (Unholyftw)"; the tag alone with no character.
            if e.bnetTag then
                colored = "|cffffd100" .. e.bnetTag .. "|r" .. (e.noChar and "" or " (" .. colored .. ")")
            end
            -- Level to the right of the in-game name, e.g. "Unholyftw 80"
            local lvl = tonumber(e.level)
            if lvl and lvl > 0 then
                colored = colored .. " |cffb0b0b0" .. lvl .. "|r"
            end
            row.name:SetText(colored)
            row.name:SetTextColor(1, 1, 1, 0.85)

            local zone = e.zone or ""
            if zone ~= "" then
                row.zone:SetText(EllesmereUI.COLOR_CODES.DIM .. zone .. "|r")
            else
                row.zone:SetText("")
            end

            row.button._entry = e
            -- No e.full (a Battle.net community member, a friend in another WoW version): no target.
            FTTSetRowTarget(row.button, e.full, e.bnetName)
            row.button:ClearAllPoints()
            row.button:SetPoint("TOPLEFT", tt, "TOPLEFT", FTT_PAD, curY)
            row.button:SetPoint("TOPRIGHT", tt, "TOPRIGHT", -FTT_PAD, curY)
            row.button:Show()
            row.name:Show()
            row.zone:Show()

            local nw = row.name:GetStringWidth() or 0
            local zw = row.zone:GetStringWidth() or 0
            if nw > maxNameW then maxNameW = nw end
            if zw > maxZoneW then maxZoneW = zw end

            local rowH = FTT_ROW_H
            local note = showNotes and EllesmereUI.StripFriendNoteTag(e.note)
            if note then
                FTTNameFont(row.note, 9)
                row.note:SetText(note)
                row.note:Show()
                local ntw = row.note:GetUnboundedStringWidth() or 0
                if ntw > FTT_NOTE_MAX_W then ntw = FTT_NOTE_MAX_W end
                if ntw > maxNoteW then maxNoteW = ntw end
                rowH = FTT_ROW_H + FTT_NOTE_H
            end
            row.button:SetHeight(rowH)

            curY = curY - (rowH + FTT_GAP)
        end

        if maxRows > 0 and #sec.list > maxRows then
            rowIdx = rowIdx + 1
            local row = EnsureFTTRow(rowIdx)
            FTTNameFont(row.name, 10)
            row.name:SetText(EllesmereUI.COLOR_CODES.DIM .. EllesmereUI.Lf("...and %1$d more", #sec.list - maxRows) .. "|r")
            row.zone:SetText("")
            row.button._entry = nil
            FTTSetRowTarget(row.button, nil)
            row.button:ClearAllPoints()
            row.button:SetPoint("TOPLEFT", tt, "TOPLEFT", FTT_PAD, curY)
            row.button:SetPoint("TOPRIGHT", tt, "TOPRIGHT", -FTT_PAD, curY)
            row.button:Show()
            row.name:Show()
            curY = curY - (FTT_ROW_H + FTT_GAP)
        end
    end

    local contentW = FTT_PAD + maxNameW + 16 + maxZoneW + FTT_PAD
    local noteW = FTT_PAD + FTT_NOTE_INDENT + maxNoteW + FTT_PAD
    local hdrW = FTT_PAD + math.min(maxHdrW, FTT_HDR_MAX_W) + FTT_PAD
    local ttW = math.max(contentW, noteW, hdrW, 160)
    local ttH = -curY + FTT_PAD
    -- A title wider than the tooltip (a long community name) truncates; every
    -- other header goes back to its own width (width 0).
    local fitW = ttW - 2 * FTT_PAD
    for i = 1, hdrIdx do
        local hdr = _friendsTTHeaders[i]
        hdr:SetWidth((hdr:GetUnboundedStringWidth() or 0) > fitW and fitW or 0)
    end

    tt:SetSize(ttW, ttH)
    FTTPlace(tt, anchor)
    EllesmereUI.ShowTooltipFrame(tt)
    -- SetClampedToScreen handles off-screen for every Grow direction.
    return total
end

function HideFriendsTooltip()
    FTTLeave()
end
end  -- friends tooltip do-block

-- Custom calendar tooltip with right-aligned kill counts and server/reset footer.
local _calendarTT
local _calendarTTTitle
local _calendarTTRows = {}
local _calendarTTFooters = {}
local CTT_PAD = 8
local CTT_ROW_H = 14
local CTT_TITLE_H = 16
local CTT_GAP = 6

local function GetCalendarTT()
    if _calendarTT then return _calendarTT end
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetFrameStrata("TOOLTIP")
    f:SetFrameLevel(200)
    f:SetClampedToScreen(true)
    f:Hide()
    -- The tooltip look (the game tooltip's while Blizzard Skins+ reskins it).
    EllesmereUI.MakeTooltipLook(f)
    _calendarTT = f
    return f
end

local function EnsureCalendarTTRow(idx)
    if _calendarTTRows[idx] then return _calendarTTRows[idx] end
    local tt = GetCalendarTT()
    local leftFS = tt:CreateFontString(nil, "OVERLAY")
    leftFS:SetFont(FTT_FONT(), 10, "")
    leftFS:SetJustifyH("LEFT")
    local rightFS = tt:CreateFontString(nil, "OVERLAY")
    rightFS:SetFont(FTT_FONT(), 10, "")
    rightFS:SetJustifyH("RIGHT")
    _calendarTTRows[idx] = { left = leftFS, right = rightFS }
    return _calendarTTRows[idx]
end

local function EnsureCalendarTTFooter(idx)
    if _calendarTTFooters[idx] then return _calendarTTFooters[idx] end
    local tt = GetCalendarTT()
    local leftFS = tt:CreateFontString(nil, "OVERLAY")
    leftFS:SetFont(FTT_FONT(), 10, "")
    leftFS:SetJustifyH("LEFT")
    leftFS:SetTextColor(1, 1, 1, 0.65)
    local rightFS = tt:CreateFontString(nil, "OVERLAY")
    rightFS:SetFont(FTT_FONT(), 10, "")
    rightFS:SetJustifyH("RIGHT")
    rightFS:SetTextColor(1, 1, 1, 0.80)
    _calendarTTFooters[idx] = { left = leftFS, right = rightFS }
    return _calendarTTFooters[idx]
end

local function EnsureCalendarTTTitle()
    if _calendarTTTitle then return _calendarTTTitle end
    local tt = GetCalendarTT()
    local fs = tt:CreateFontString(nil, "OVERLAY")
    fs:SetFont(FTT_FONT(), 12, "")
    fs:SetJustifyH("CENTER")
    fs:SetTextColor(1, 1, 1, 0.90)
    _calendarTTTitle = fs
    return fs
end

local function GetServerTimeText()
    local h, m = GetGameTime()
    local use24h = GetCVar("timeMgrUseMilitaryTime") == "1"
    if use24h then
        return format("%02d:%02d", h, m)
    end
    local ampm = h >= 12 and "PM" or "AM"
    h = h % 12
    if h == 0 then h = 12 end
    return format("%d:%02d %s", h, m, ampm)
end

local function GetWeeklyResetText()
    if C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset and SecondsToTime then
        local secs = C_DateAndTime.GetSecondsUntilWeeklyReset()
        if secs then
            return SecondsToTime(secs, true, nil, 3)
        end
    end
    return ""
end

local function HideCalendarTooltip()
    EllesmereUI.HideTooltipFrame(_calendarTT)
end

local function ShowCalendarTooltip(anchor, lockoutEntries)
    if EllesmereUI._clickToEditActive then return end
    local tt = GetCalendarTT()
    -- Scale the whole tooltip to the user's Custom Tooltip Size and the game
    -- tooltip's Font Size Scale (re-applied each show).
    tt:SetScale(GetCustomTooltipScale() * EllesmereUI.TooltipFontScale())
    local font = FTT_FONT()

    for i = 1, #_calendarTTRows do
        _calendarTTRows[i].left:Hide()
        _calendarTTRows[i].right:Hide()
    end
    for i = 1, #_calendarTTFooters do
        _calendarTTFooters[i].left:Hide()
        _calendarTTFooters[i].right:Hide()
    end

    local title = EnsureCalendarTTTitle()
    title:SetFont(font, 12, "")
    title:SetText(EllesmereUI.L("Calendar"))

    local footerData = {
        { left = EllesmereUI.L("Server Time"), right = GetServerTimeText() },
        { left = format("%s %s", WEEKLY or "Weekly", RESET or "Reset"), right = GetWeeklyResetText() },
    }

    local maxLeftW, maxRightW = 0, 0
    local curY = -CTT_PAD

    title:ClearAllPoints()
    title:SetPoint("TOP", tt, "TOP", 0, curY)
    title:Show()
    curY = curY - CTT_TITLE_H - CTT_GAP

    for i, entry in ipairs(lockoutEntries) do
        local row = EnsureCalendarTTRow(i)
        row.left:SetFont(font, 10, "")
        row.right:SetFont(font, 10, "")
        row.left:SetText(entry.left)
        row.right:SetText(entry.right or "")
        row.left:ClearAllPoints()
        row.left:SetPoint("TOPLEFT", tt, "TOPLEFT", CTT_PAD, curY)
        row.right:ClearAllPoints()
        row.right:SetPoint("TOPRIGHT", tt, "TOPRIGHT", -CTT_PAD, curY)
        row.left:Show()
        if entry.right and entry.right ~= "" then row.right:Show() end

        local lw = row.left:GetStringWidth() or 0
        local rw = row.right:GetStringWidth() or 0
        if lw > maxLeftW then maxLeftW = lw end
        if rw > maxRightW then maxRightW = rw end

        curY = curY - CTT_ROW_H
    end

    curY = curY - CTT_GAP

    for i, fd in ipairs(footerData) do
        local footer = EnsureCalendarTTFooter(i)
        footer.left:SetFont(font, 10, "")
        footer.right:SetFont(font, 10, "")
        footer.left:SetText(fd.left)
        footer.right:SetText(fd.right)
        footer.left:ClearAllPoints()
        footer.left:SetPoint("TOPLEFT", tt, "TOPLEFT", CTT_PAD, curY)
        footer.right:ClearAllPoints()
        footer.right:SetPoint("TOPRIGHT", tt, "TOPRIGHT", -CTT_PAD, curY)
        footer.left:Show()
        footer.right:Show()

        local lw = footer.left:GetStringWidth() or 0
        local rw = footer.right:GetStringWidth() or 0
        if lw > maxLeftW then maxLeftW = lw end
        if rw > maxRightW then maxRightW = rw end

        curY = curY - CTT_ROW_H
    end

    local contentW = CTT_PAD + maxLeftW + 16 + maxRightW + CTT_PAD
    local ttW = math.max(contentW, 180)
    local ttH = -curY + CTT_PAD

    tt:SetSize(ttW, ttH)
    tt:ClearAllPoints()
    local gpt = EBS._Grow.edge[EBS._Grow.Dir()] or EBS._Grow.edge.left
    tt:SetPoint(gpt[1], anchor, gpt[2], gpt[3], gpt[4])
    EllesmereUI.ShowTooltipFrame(tt)
end

-- Saved instance lockouts for the calendar tooltip: inclusion/tier come from each
-- save's own live data (GetDifficultyInfo flags, encounter counts, DifficultyUtil LFR ids), never hardcoded difficulty ID lists, which rot as Blizzard adds difficulties.
local LOCKOUT_TIER_ORDER = { lfr = 1, normal = 2, heroic = 3, mythic = 4 }

-- Tier string + display label for one saved instance's difficulty.
local function LockoutTierAndLabel(difficulty, fallbackLabel)
    local tier, label = "normal", fallbackLabel
    if GetDifficultyInfo and difficulty then
        local d = { GetDifficultyInfo(difficulty) }
        label = d[1] or fallbackLabel
        if d[6] then
            tier = "mythic"      -- displays as mythic
        elseif d[3] or d[5] then
            tier = "heroic"      -- is, or displays as, heroic
        end
    end
    local du = _G.DifficultyUtil
    if du and du.ID
        and (difficulty == du.ID.RaidLFR or difficulty == du.ID.PrimaryRaidLFR) then
        tier = "lfr"
    end
    return tier, label or ""
end

local function GetCalendarLockoutEntries()
    if not GetNumSavedInstances or not GetSavedInstanceInfo then return end

    if RequestRaidInfo then RequestRaidInfo() end

    local entries = {}
    for i = 1, GetNumSavedInstances() do
        local name, _, _, difficulty, locked, extended, _, isRaid, _, difficultyName, numEncounters, encounterProgress =
            GetSavedInstanceInfo(i)
        local held = name and (locked or extended)
        -- Dungeon rows only matter when the hold tracks real encounters; raids always show.
        if held and not isRaid and not (numEncounters and numEncounters > 0) then
            held = false
        end
        if held then
            local tier, diffLabel = LockoutTierAndLabel(difficulty, difficultyName)

            local rightText = diffLabel
            if numEncounters and numEncounters > 0 and encounterProgress and encounterProgress >= 0 then
                rightText = format("%s %d/%d", diffLabel, encounterProgress, numEncounters)
            end
            entries[#entries + 1] = {
                name = name,
                tierOrder = LOCKOUT_TIER_ORDER[tier] or LOCKOUT_TIER_ORDER.normal,
                left = name,
                right = rightText,
            }
        end
    end

    if #entries == 0 then return end

    table.sort(entries, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.tierOrder < b.tierOrder
    end)
    return entries
end

I.FRIENDS_ATLAS, I.GetCalendarLockoutEntries = FRIENDS_ATLAS, GetCalendarLockoutEntries
I.HideCalendarTooltip, I.HideFriendsTooltip = HideCalendarTooltip, HideFriendsTooltip
I.ShowCalendarTooltip, I.ShowFriendsTooltip = ShowCalendarTooltip, ShowFriendsTooltip
I.broken = false
