if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
-- EllesmereUIQuestTracker_Custom.lua
--
-- Our own quest tracker frame, used instead of ObjectiveTrackerFrame when the
-- Custom Quest Tracker option is on. Blizzard's tracker is muted (alpha 0,
-- click-through, see EQT.MuteBlizzardTracker) and never skinned or fed watch
-- list edits. This file only reads the quest log, the watch list and the
-- tracked recipes: untracking, zone auto-track, filters and sorting all live
-- in our own list (the Forever file's quest tools, read-only).
-------------------------------------------------------------------------------
local _, ns = ...
local EQT = ns.EQT
local IsSecret = EllesmereUI.IsSecret
local function Cfg(k) return EQT.Cfg(k) end

-- The tracker's width, and the height it grows to before it scrolls: the
-- values a new profile starts on, and the range a user can set.
local DEF_WIDTH, DEF_HEIGHT = 260, 450
local WIDTH_MIN, WIDTH_MAX = 150, 600
local HEIGHT_MIN, HEIGHT_MAX = 100, 1200
-- Its Unlock Mode element: the key Blizzard's tracker has when this one is off.
local UNLOCK_KEY = "EQT_Tracker"

-- Retail, following Blizzard's tracker (a preset) or never moved: the list keeps its left
-- edge on that tracker's, so it is no wider than the room to the screen's right edge.
function EQT.ListWidth()
    local w = Cfg("customWidth") or DEF_WIDTH
    if EllesmereUI.IS_FOREVER == true then return w end
    local left = EQT.BlizzardPanel()
    if not left then return w end
    left = math.floor(left + 0.5)
    local placed = Cfg("customDock") == true or EllesmereUI.IsUnlockAnchored(UNLOCK_KEY)
    if placed and not EQT.Following() then
        -- Placed on that tracker while Edit Mode's column holds it (a new layout): it
        -- cannot dock there before a reload, so the list keeps that left edge too.
        local p, otf = Cfg("customPos"), _G.ObjectiveTrackerFrame
        local onIt = p and p.x and p.point and p.point:sub(-4) == "LEFT" and (p.relPoint or p.point):sub(-4) == "LEFT"
            and math.abs(p.x - left) < 1
        if not (onIt and otf.IsInDefaultPosition and otf:IsInDefaultPosition()) then return w end
    end
    return math.min(w, math.max(WIDTH_MIN, math.floor(UIParent:GetWidth() - left)))
end

-- Defaults, merged into the module's table before its DB is made at login.
-- Whether this tracker is used at all has no default here: the loader's
-- ns.CustomTrackerWanted decides it from the profile's style and pick.
-- Its spot is customPos (none until one is taken or saved).
do
    local qt = ns.QT_DEFAULTS.profile.questTracker
    qt.customGroupByZone       = true
    qt.customShowAllQuests     = false     -- lists the whole quest log, tracked or not
    qt.customWidth             = DEF_WIDTH
    qt.customMaxHeight         = DEF_HEIGHT
    qt.customGrowUp            = false     -- grows up from its bottom edge
    qt.customCollapseCompleted = false
    qt.customZoneFontSize      = 13
    qt.customQuestSpacing      = 4
    qt.customObjSpacing        = 1
    qt.customWrapTitles        = true      -- off: one line, cut with "..."
    qt.customWrapObjectives    = true
    qt.customScrollbar         = "always"  -- always / hover / hidden
    qt.customBgHover           = false     -- background + top line only while hovered
    qt.customBgFade            = true      -- fade it in and out
    -- Quest item buttons beside titles: on by default on retail, where
    -- Blizzard's tracker shows them (owner 2026-12-09); off on WoW Forever.
    qt.customItemButtons       = EllesmereUI.IS_FOREVER ~= true
    qt.customTargetButtons     = false     -- WoW Forever: a target button on kill objectives
    qt.customTargetPick        = "first"   -- first (living, then dead) / living / any
    qt.customFlashUpdates      = false     -- flash objectives that just changed
    qt.customQuestIcons        = "blizzard" -- none / blizzard / map / dynamic (the progress ring)
    -- Quest Click Behavior (owner 2026-12-01; a key of its own: the removed
    -- Quest Click's customClickAction is never read): details / log. Open
    -- Quest Log by default (owner the same day; every profile put on it once,
    -- migration qt_quest_click_open_log_v1).
    qt.customQuestClick        = "log"
end

local PAD      = 8
local HEADER_H = 24
-- The rows' top, 5 above the header's bottom (owner 2026-11-27: the gap
-- under the header was 5 too much, grouped by zone or not). A list folded
-- shut leaves the whole header.
local LIST_TOP = HEADER_H - 5
-- Scrollbar track width; the track starts at the list's clip (the header's
-- bottom) and stops HEADER_H - LIST_TOP short of the list's bottom.
local BAR_W    = 3
local BAR_GAP  = 6    -- space kept for the track right of the text
local OBJ_IND  = 10   -- objective indent
local FOCUS_GAP = 6   -- focus button to title
local WHEEL    = 40

-- Inert until InitCustom registers events (zero cost while off).
local evt = CreateFrame("Frame")

local frame, header, scroll, child, track, thumb
local lines, used = {}, 0
local headLine  -- the quest or recipe title the next objective lines belong to
local order, zoneOf, seen = {}, {}, {}
local pending = false
local stale = false   -- skipped a render while hidden
local empty = false   -- nothing to list: hidden, like Blizzard's empty tracker
local emptyOnly = false  -- hidden for that alone: renders go on, to see the first quest come in
local UpdateVisibility
local fontGen = 1
local inEncounter = false
local prevObj = {}    -- questID -> objective texts last shown (update flashes)
local rowHooks, hookW = {}, 0  -- public row hooks; hookW: width they reserve
local TITLE_MIN_W = 40         -- the narrowest a quest title gets, whatever the hooks reserve

-- Relaxed Animations (EllesmereUI_Motion.lua); nil while the feature is off.
-- foldAsk: the player folded a quest, a zone or the whole list, so the next
-- render glides the height; rollUp: that fold drops the last rows listed,
-- which stay drawn under the rising edge until the fold ends (folds, above
-- Render).
local M
local foldAsk, rollUp = false, false
EllesmereUI.Motion.setters[#EllesmereUI.Motion.setters + 1] = function(v) M = v; foldAsk, rollUp = false, false end

-------------------------------------------------------------------------------
-- Per-character state: untracked = removed from our list by the player,
-- collapsed = questID / "z:<zone>" / "all", doneOpen = completed quests
-- expanded while Collapse Completed Quests is on, pinned = kept listed and
-- sorted first. Kept per character in the
-- account DB, as the Forever file keeps its watch sets.
-------------------------------------------------------------------------------
local charDB
local function CharDB()
    if charDB then return charDB end
    local kept = EllesmereUI.CharData("questTracker", true)
    local sv = kept or {} -- GUID unread: a throwaway with the same sets, not cached
    if type(sv.ctUntracked) ~= "table" then sv.ctUntracked = {} end
    if type(sv.ctCollapsed) ~= "table" then sv.ctCollapsed = {} end
    if type(sv.ctDoneOpen) ~= "table" then sv.ctDoneOpen = {} end
    if type(sv.ctPinned) ~= "table" then sv.ctPinned = {} end
    charDB = kept
    return sv
end

-------------------------------------------------------------------------------
-- Quest list: watched quests in watch order (Blizzard's order), then quests
-- under the current zone header when zone auto-track is on (the whole log with
-- Show All Quests, untracked ones too), then pinned ones.
-- Pinned quests sort first; grouped by zone they form their own Pinned group.
-------------------------------------------------------------------------------
local listPos, listRank, zoneRank = {}, {}, {}

local function ByRank(a, b)
    local ra, rb = listRank[a], listRank[b]
    if ra ~= rb then return ra < rb end
    return listPos[a] < listPos[b]
end

-- Stable sort of order by listRank, lowest first.
local function SortByRank()
    wipe(listPos)
    for i, questID in ipairs(order) do listPos[questID] = i end
    table.sort(order, ByRank)
end

local function BuildList()
    wipe(order); wipe(seen); wipe(listRank)
    local db = CharDB()
    local untracked, pinned = db.ctUntracked, db.ctPinned
    local watched = seen
    local showAll = Cfg("customShowAllQuests")
    for i = 1, C_QuestLog.GetNumQuestWatches() do
        local questID = C_QuestLog.GetQuestIDForQuestWatchIndex(i)
        if questID then
            watched[questID] = true
            if showAll or not untracked[questID] then order[#order + 1] = questID end
        end
    end
    -- One log snapshot per pass; filters and sort keys read it too.
    local log, zones = EQT.QuestLogSnapshot()
    local auto = EQT.AutoTrackOn()
    for _, info in ipairs(log) do
        local questID = info.questID
        if questID and not info.isHeader then
            if showAll or pinned[questID] or (auto and EQT.QuestInArea(info, zones[questID])) then
                if not watched[questID] and (showAll or not untracked[questID])
                   and not info.isHidden and not info.isTask and not info.isBounty then
                    order[#order + 1] = questID
                end
            elseif untracked[questID] and not watched[questID] then
                -- An auto-tracked quest untracked here: free again once out of the zone.
                untracked[questID] = nil
            end
        end
    end
    local filtered = false
    for i = #order, 1, -1 do
        if EQT.IsQuestFiltered(order[i]) then table.remove(order, i); filtered = true end
    end
    -- Returned to Render: the filters removed every listed quest.
    local filterEmptied = filtered and order[1] == nil
    EQT.SortQuestList(order)
    -- Each listed quest's group header. Grouped by zone, a pinned quest leaves
    -- its zone for the Pinned group, listed first; the rest of its zone stays
    -- where its other quests put it.
    local group = Cfg("customGroupByZone")
    local pinGroup = group and next(pinned) and EllesmereUI.L("Pinned")
    wipe(zoneOf)
    -- own: a group of its own a quest leaves its zone for, listed after the
    -- pinned ones and before the zones (retail: Campaign, EQT.QuestGroup).
    local own
    for _, questID in ipairs(order) do
        local g = group and EQT.QuestGroup(questID)
        if g then own = g end
        zoneOf[questID] = pinGroup and pinned[questID] and pinGroup or g or zones[questID]
    end
    if next(pinned) or own then
        for _, questID in ipairs(order) do
            listRank[questID] = pinned[questID] and 0 or (own and zoneOf[questID] == own) and 1 or 2
        end
        SortByRank()
    end
    if not group then return filterEmptied end
    -- Zones in order of their first quest.
    wipe(zoneRank)
    local n = 0
    for _, questID in ipairs(order) do
        local z = zoneOf[questID] or ""
        if not zoneRank[z] then n = n + 1; zoneRank[z] = n end
        listRank[questID] = zoneRank[z]
    end
    SortByRank()
    return filterEmptied
end

-------------------------------------------------------------------------------
-- Lines: one pooled Button per row (zone header, quest title, objective).
-------------------------------------------------------------------------------
local OnLineClick, OnLineEnter, OnLineLeave, ToggleFocus, SyncItems, HideOverlay, Queue  -- defined below
local CollapseQuest, QuestArrow, SyncQuestCard  -- defined below

-- Outline and shadow follow the Fonts page's Module Outline.
local function StyleText(fs, size)
    EllesmereUI.PrimeFontShadow(fs, EllesmereUI.GetFontUseShadow("questTracker") and true or false)
    local flag = EllesmereUI.GetFontOutlineFlag("questTracker")
    if not pcall(fs.SetFont, fs, EQT.GetFont(), size, flag) then
        fs:SetFont("Fonts/FRIZQT__.TTF", size, flag)
    end
end

local SIZE_KEY = { zone = "customZoneFontSize", quest = "titleFontSize", recipe = "titleFontSize", obj = "objectiveFontSize" }
local SIZE_DEF = { zone = 13, quest = 12, recipe = 12, obj = 10 }

-- A "-" / "+" sign's box in its font: the wider sign's width in whole pixels
-- (both signs centred in it, so nothing beside it moves when it turns), how
-- far the "-" stands left of the box's right edge, and the "-" width. nil
-- while the font gives no width yet. The header's sign (FitToggle) and the
-- zone headers' (ZoneSign) measure through it.
local function SignBox(fs)
    local cur = fs:GetText()
    fs:SetText("-")
    local wm = fs:GetStringWidth()
    fs:SetText("+")
    local wp = fs:GetStringWidth()
    fs:SetText(cur)
    if not (wm and wp and wm > 0 and wp > 0) then return nil end
    local w = math.ceil(math.max(wm, wp))
    return w, math.floor((w - wm) / 2 + 0.5), wm
end

-- A zone header's sign ("-" while the zone is open, "+" while folded): the
-- header sign's font and size in its own box. A section of its own (an "@" id:
-- Achievements, Professions) has it at the far right as the tracker's header
-- does (owner 2026-12-30), ZONE_SIGN_OUT past the row's end, right up to the
-- scrollbar's track; a group inside the quests (Campaign, a zone) right after
-- its name, 5 off. The name wraps 5 short of the sign. Returns its width.
local ZONE_SIGN_OUT = BAR_GAP - BAR_W
local function ZoneSign(l, width, id)
    local s = l.sign
    if not s then
        s = l:CreateFontString(nil, "OVERLAY")
        s:SetJustifyH("CENTER")
        l.sign = s
    end
    l.signOut = id:sub(1, 1) == "@" and ZONE_SIGN_OUT or nil
    if not l.signW then
        StyleText(s, Cfg("headerFontSize") or 13)
        local w = SignBox(s)
        if w then
            l.signW = w
            s:SetWidth(w)
        end
    end
    s:Show()
    if not l.signW then return width end
    return width + (l.signOut or 0) - l.signW - 5
end
-- Places the sign, centred on the name's first line (the row's measuring pass;
-- a pooled row that turns from one kind to the other has another name width).
local function PlaceZoneSign(l, nameW)
    if not l.signW then return end
    local fs = l.text
    local lines = tonumber(fs.GetNumLines and fs:GetNumLines()) or 1
    local lineH = l.lastH / math.max(1, lines)
    l.sign:ClearAllPoints()
    if l.signOut then
        l.sign:SetPoint("RIGHT", l, "TOPRIGHT", l.signOut, -lineH / 2)
        return
    end
    local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
    if type(w) ~= "number" then w = nameW end
    l.sign:SetPoint("LEFT", fs, "TOPLEFT", math.min(math.ceil(w), nameW) + 5, -lineH / 2)
end

-- A row hidden under its quest card (released by a render, or hidden with the
-- whole list) sends no leave: the card goes with it, or it stays up with no
-- row left to leave (tester report 2026-11-30: until a reload).
local function OnLineHide(self)
    if EQT.QuestCardOwner() == self then EQT.HideQuestCard() end
end

-- key: objective identity, so a flash survives re-renders of the same row.
local function AcquireLine(kind, id, text, x, y, width, key)
    used = used + 1
    local l = lines[used]
    if not l then
        l = CreateFrame("Button", nil, child)
        l:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        l.text = l:CreateFontString(nil, "OVERLAY")
        l.text:SetPoint("TOPLEFT")
        l.text:SetJustifyH("LEFT")
        l:SetScript("OnClick", OnLineClick)
        l:SetScript("OnEnter", OnLineEnter)
        l:SetScript("OnLeave", OnLineLeave)
        l:SetScript("OnHide", OnLineHide)
        lines[used] = l
    end
    if l.kind ~= kind or l.gen ~= fontGen then
        l.kind, l.gen = kind, fontGen
        StyleText(l.text, Cfg(SIZE_KEY[kind]) or SIZE_DEF[kind])
        l.lastText = nil
        l.dashW = nil  -- a timer bar's indent, measured in this font
        l.signW = nil  -- a zone header's sign box, measured in this font
    end
    -- A retail pop-up row lets clicks through to Blizzard's block (Sections).
    if l.noClick then
        l.noClick = nil
        l:SetMouseClickEnabled(true)
        if l.popBand then l.popBand:Hide(); l.popIcon:Hide() end
    end
    -- A zone header's sign; the name wraps short of it.
    local nameW = width
    if kind == "zone" then
        nameW = ZoneSign(l, width, id)
    elseif l.sign then
        l.sign:Hide()
    end
    l.spanned = false  -- SpanRows widens quest rows; Render resets the rest (SetInsets)
    l.id = id
    -- An objective clicks and hovers as its title.
    if kind == "obj" then
        l.head = headLine
    else
        l.head = nil
        -- every title row (a quest, a recipe, retail's other kinds) heads
        -- the objective lines under it
        headLine = kind ~= "zone" and l or nil
    end
    if l.flash and l.key ~= key then l.flash:Stop() end
    l.key = key
    if l.focus and kind ~= "quest" then l.focus:Hide() end
    if l.arrow and kind ~= "quest" then l.arrow:Hide() end
    if l.slots and kind ~= "quest" then
        for _, s in ipairs(l.slots) do s:Hide() end
    end
    if l.bar then l.bar:Hide() end
    if l.badge then l.badge:Hide() end
    if l.badgeDisc then l.badgeDisc:Hide(); l.badgeDragon:Hide(); l.badgeClock:Hide() end
    -- Only a changed row is measured or moved.
    local wrap = Cfg(kind == "obj" and "customWrapObjectives" or "customWrapTitles") ~= false
    if l.lastText ~= text or l.lastWidth ~= width or l.lastWrap ~= wrap or l.lastNameW ~= nameW then
        l.lastText, l.lastWidth, l.lastWrap, l.lastNameW = text, width, wrap, nameW
        l.text:SetWordWrap(wrap)
        l.text:SetWidth(nameW)
        l.text:SetText(text)
        l.lastH = math.ceil(l.text:GetStringHeight())
        -- Font not ready: measure again next pass.
        if l.lastH <= 0 then l.lastText = nil end
        l:SetSize(width, l.lastH)
        if kind == "zone" then PlaceZoneSign(l, nameW) end
    end
    if l.lastX ~= x or l.lastY ~= y then
        l.lastX, l.lastY = x, y
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", child, "TOPLEFT", x, -y)
    end
    l:Show()
    return l, l.lastH
end

-- A row's hit rect insets (the top is always 0), written only when they
-- change: a render that spans the rows as the last one did writes nothing.
local function SetInsets(l, left, right, bottom)
    if l.insL == left and l.insR == right and l.insB == bottom then return end
    l.insL, l.insR, l.insB = left, right, bottom
    l:SetHitRectInsets(left, right, 0, bottom)
end

-- Widens rows first..used to one click area: x to right, down to bottom (child
-- y); the title keeps its size for the overlay (ShowOverlay).
local function SpanRows(first, x, right, bottom)
    for i = first, used do
        local l = lines[i]
        local nextY = i < used and lines[i + 1].lastY or bottom
        l.spanned = true
        SetInsets(l, math.min(0, x - l.lastX), math.min(0, l.lastX + l.lastWidth - right),
            math.min(0, l.lastY + l.lastH - nextY))
    end
    local head = lines[first]
    head.spanW, head.spanH = right - x, bottom - head.lastY
    -- A quest's collapse arrow, at the right end of its title row.
    if head.kind == "quest" then QuestArrow(head, right - head.lastX) end
end

-- Update flash: a white band that fades in and out behind the row.
local function Flash(l)
    local f = l.flash
    if not f then
        local tex = l:CreateTexture(nil, "BACKGROUND")
        tex:SetPoint("TOPLEFT", -2, 1)
        tex:SetPoint("BOTTOMRIGHT", 2, -1)
        tex:SetColorTexture(1, 1, 1)
        tex:SetBlendMode("ADD")
        tex:SetAlpha(0)
        f = l:CreateAnimationGroup()
        local a = f:CreateAnimation("Alpha")
        a:SetTarget(tex); a:SetFromAlpha(0); a:SetToAlpha(0.3); a:SetDuration(0.15); a:SetOrder(1)
        a = f:CreateAnimation("Alpha")
        a:SetTarget(tex); a:SetFromAlpha(0.3); a:SetToAlpha(0); a:SetDuration(0.85); a:SetOrder(2)
        l.flash = f
    end
    f:Stop()
    f:Play()
end

-------------------------------------------------------------------------------
-- Colors
-------------------------------------------------------------------------------
local OBJ_RGB = OBJECTIVE_TRACKER_COLOR and OBJECTIVE_TRACKER_COLOR.Normal or { r = 0.8, g = 0.8, b = 0.8 }
local DONE_RGB = OBJECTIVE_TRACKER_COLOR and OBJECTIVE_TRACKER_COLOR.Complete or { r = 0.6, g = 0.6, b = 0.6 }

local function TitleRGB(questID, complete)
    if EQT.FocusColorOn() and questID == C_SuperTrack.GetSuperTrackedQuestID() then return EQT.GetFocusRGB() end
    if complete and EQT.CompletedColorOn() then return EQT.GetCompletedRGB() end
    -- Title Difficulty Colors: the game's own option (EQT.TitleDifficultyOn)
    if EQT.TitleDifficultyOn() then
        local r, g, b = EQT.QuestDifficultyRGB(questID)
        if r then return r, g, b end
    end
    return EQT.GetTitleRGB()
end

-- Zone headers: the color picked on Group Quests by Zone (the accent or a
-- custom color); with no pick, the Header Color. The fourth return is true
-- while that color is the accent.
local function ZoneRGB()
    local c = EQT.DB()
    local accent = c.customZoneUseAccent
    if accent == nil then
        local r, g, b = EQT.GetHeaderRGB()
        return r, g, b, not (c.headerShowClassColor or c.headerUseAccent == false)
    end
    if accent then
        local a = EllesmereUI.ELLESMERE_GREEN
        return a.r, a.g, a.b, true
    end
    return c.customZoneR or 1, c.customZoneG or 1, c.customZoneB or 1, false
end
EQT.CustomZoneRGB = ZoneRGB

-- obj: a C_QuestLog.GetQuestObjectives entry. Also read by Blizzard Skins+
-- for the World Map's quest log (EQT.CustomObjectiveRGBA, below).
local function ObjectiveRGBA(obj)
    local r, g, b = OBJ_RGB.r, OBJ_RGB.g, OBJ_RGB.b
    if obj.finished then r, g, b = DONE_RGB.r, DONE_RGB.g, DONE_RGB.b end
    if Cfg("objProgressColor") then
        local req = obj.numRequired
        if obj.finished then
            r, g, b = EQT.ProgressRGB(1)
        elseif type(req) == "number" and req > 0 then
            r, g, b = EQT.ProgressRGB(math.min((obj.numFulfilled or 0) / req, 1))
        end
    end
    local a = (obj.finished and Cfg("objDimCompleted")) and (Cfg("objDimAlpha") or 45) / 100 or 1
    return r, g, b, a
end
EQT.CustomObjectiveRGBA = ObjectiveRGBA

-- "[12+] Title (Elite)", as Blizzard's Forever tracker writes it.
local titleInfo = {}

local function QuestTitle(questID)
    local title = C_QuestLog.GetTitleForQuestID(questID) or ""
    titleInfo.questID, titleInfo.difficultyLevel = questID, C_QuestLog.GetQuestDifficultyLevel(questID)
    local prefix = QuestUtilsOverrides.GetQuestTitlePrefix(titleInfo)
    local tag = QuestUtilsOverrides.GetQuestTagText(questID)
    return (prefix or "") .. title .. (tag and (" " .. tag) or "")
end

-------------------------------------------------------------------------------
-- Scrollbar: shown only while the list is taller than the frame.
-------------------------------------------------------------------------------
local contentH, viewH = 0, 0

local function MaxScroll() return math.max(0, contentH - viewH) end

-- Scrollbar mode; the wheel scrolls in every mode. A drag in progress
-- keeps a hover-mode bar up.
local function BarMode() return Cfg("customScrollbar") or "always" end

local function Hovered() return frame:IsMouseOver() or scroll:GetScript("OnUpdate") ~= nil end
local function HoverWanted() return BarMode() == "hover" or Cfg("customBgHover") end

local function BarVisible()
    local mode = BarMode()
    if mode == "hidden" then return false end
    if mode == "hover" then return Hovered() end
    return true
end

-- Background (+ top line) shown: always, or only while hovered, faded by an
-- alpha animation on their holder (no OnUpdate). A reversal mid-fade starts
-- from the alpha reached so far.
local FADE_TIME = 0.2

local function ShowBackground(instant)
    local h = frame.bgHolder
    frame.topLine:SetShown(Cfg("showTopLine") ~= false)
    local target = (not Cfg("customBgHover") or Hovered()) and 1 or 0
    if instant or not Cfg("customBgFade") then
        h.fade:Stop()
        h.target = target
        h:SetAlpha(target)
        return
    end
    if h.target == target then return end
    h.target = target
    local cur = h:GetAlpha()
    if h.fade:IsPlaying() then
        cur = h.from + (h.to - h.from) * h.anim:GetSmoothProgress()
        h.fade:Stop()
    end
    h.from, h.to = cur, target
    h.anim:SetFromAlpha(cur)
    h.anim:SetToAlpha(target)
    h.anim:SetDuration(math.max(FADE_TIME * math.abs(target - cur), 0.01))
    h.fade:Play()
end

local function UpdateHover()
    if not HoverWanted() then return end
    if BarMode() == "hover" and MaxScroll() > 0 then track:SetShown(BarVisible()) end
    if Cfg("customBgHover") then ShowBackground() end
end

local function UpdateThumb()
    local range = MaxScroll()
    if range <= 0 then
        track:Hide()
        scroll:SetVerticalScroll(0)
        return
    end
    track:SetShown(BarVisible())
    local cur = math.min(scroll:GetVerticalScroll(), range)
    scroll:SetVerticalScroll(cur)
    local barH = math.max(viewH - (HEADER_H - LIST_TOP), 0)
    local thumbH = math.min(barH, math.max(20, barH * viewH / contentH))
    thumb:SetHeight(thumbH)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOP", track, "TOP", 0, -(barH - thumbH) * cur / range)
end

local function ScrollTo(v)
    scroll:SetVerticalScroll(math.max(0, math.min(v, MaxScroll())))
    HideOverlay()
    UpdateThumb()
    SyncItems()
    -- Retail's pop-up rows: Blizzard's block over each is checked again (_Kept.lua).
    if EQT.popupsListed then EQT.KeptPopupsDirty() end
end

-------------------------------------------------------------------------------
-- Render
-------------------------------------------------------------------------------
-- Focus button, beside the title: the module's own quest art and Blizzard's
-- quest map inner glow on hover. The focused quest has no glow of its own
-- (owner 2026-11-29); the tooltip says which it is. Quest Icons
-- (customQuestIcons, owner 2026-11-29): Blizzard (the default) draws these
-- images and nothing else, the focused quest its own pair (owner 2026-11-29;
-- the same canvas as the plain pair); Map Style draws Blizzard's map button, a
-- filled disc under its mark; Dynamic draws the progress ring below (Ring) and
-- its own question mark; None shows no button. One table: the main chunk is at
-- Lua's 200-local cap.
local ART = {
    progress = "Interface\\AddOns\\EllesmereUIQuestTracker\\media\\quest-progress.png",
    complete = "Interface\\AddOns\\EllesmereUIQuestTracker\\media\\quest-complete.png",
    progressFocused = "Interface\\AddOns\\EllesmereUIQuestTracker\\media\\quest-progress_focused.png",
    completeFocused = "Interface\\AddOns\\EllesmereUIQuestTracker\\media\\quest-complete_focused.png",
}
-- An atlas at Blizzard's proportions to its 20 px map button.
function ART.Atlas(tex, atlas, size)
    local info = C_Texture.GetAtlasInfo(atlas)
    tex:SetAtlas(atlas)
    if info then tex:SetSize(info.width * size / 20, info.height * size / 20) end
end

-- Blizzard's map pin per quest type (POIButton): the atlas name part.
ART.POI = { campaign = "Campaign", legendary = "Legendary", important = "Important",
    meta = "Wrapper", recurring = "Recurring" }

-- Map Style's two layers, made the first time a button draws it.
-- kind: the quest's type key (EDGE.Type), nil for a plain quest.
-- pin: the quest's own map pin (EQT.QuestPin), drawn instead.
function ART.Map(b, complete, focused, size, kind, pin)
    if not b.disc then
        b.disc = b:CreateTexture(nil, "BACKGROUND")
        b.disc:SetPoint("CENTER")
        b.mark = b:CreateTexture(nil, "ARTWORK")
        b.mark:SetPoint("CENTER")
    end
    if pin then
        local look = focused and pin.buttonSelected or pin.button
        ART.Atlas(b.disc, look.normal, size)
        ART.Atlas(b.mark, look.icon, size)
        return
    end
    local poi = "UI-QuestPoi" .. (ART.POI[kind] or "")
    ART.Atlas(b.disc, poi .. (focused and "-QuestNumber-SuperTracked" or "-QuestNumber"), size)
    ART.Atlas(b.mark, complete and (kind and poi .. "-QuestBangTurnIn" or "UI-QuestIcon-TurnIn-Normal")
        or (focused and "Quest-In-Progress-Icon-Brown" or "Quest-In-Progress-Icon-yellow"), size)
end

local function FocusOnEnter(self)
    EllesmereUI.ShowWidgetTooltip(self, self.id == C_SuperTrack.GetSuperTrackedQuestID()
        and STOP_SUPER_TRACK_QUEST or SUPER_TRACK_QUEST)
end

-------------------------------------------------------------------------------
-- Quest Icons' Dynamic: the in-progress art shows the quest's progress (owner
-- 2026-11-28). Its ring is a cooldown swipe of quest-progress-ring.png (the
-- art's ring with its gap filled, on the art's own canvas) held at the quest's
-- share, from 12 o'clock clockwise, with a round cap at each end as the art
-- has; the dot is quest-progress-dot.png (the art's dot alone). A quest at 0
-- shows the dot alone; one with nothing to measure shows the art itself (its
-- ring is three quarters round), static. With Relaxed Animations' Bar Fill
-- on, a change of the quest a button already shows sweeps (M.Sweep); anything
-- else lands at once. Nothing of it is built, read or run until a button
-- draws Dynamic (Ring.Build). One table: the main chunk is at Lua's local cap.
-------------------------------------------------------------------------------
local Ring = {
    DOT = "Interface\\AddOns\\EllesmereUIQuestTracker\\media\\quest-progress-dot.png",
    ART = "Interface\\AddOns\\EllesmereUIQuestTracker\\media\\quest-progress-ring.png",
    -- Dynamic's own art: the ring with its gap and dot, and its question mark.
    PROGRESS = "Interface\\AddOns\\EllesmereUIQuestTracker\\media\\quest-progress-dynamic.png",
    COMPLETE = "Interface\\AddOns\\EllesmereUIQuestTracker\\media\\quest-complete-dynamic.png",
    -- The art's band in its 55 px canvas (middle radius, thickness) and its
    -- dot's diameter, measured from quest-progress-dynamic.png; the band's own alpha.
    MID = 20.8 / 55, BAND = 6.1 / 55, DOT_D = 11.2 / 55, ALPHA = 243 / 255,
}

-- The ring's frames, made the first time a button draws Dynamic: the swipe
-- over the dot, then the caps on the frame above it (which also holds the
-- hover glow, so the glow still lies over the art).
function Ring.Build(b)
    if b.cd then return end
    local cd = CreateFrame("Cooldown", nil, b)
    cd:SetPoint("CENTER")
    cd:EnableMouse(false)
    cd:SetDrawEdge(false)
    cd:SetDrawBling(false)
    cd:SetHideCountdownNumbers(true)
    cd:SetReverse(true)
    cd:SetSwipeTexture(Ring.ART)
    cd:SetSwipeColor(1, 1, 1, 1)
    cd.noCooldownCount = true
    cd:Hide()
    b.cd = cd
    b.top:SetFrameLevel(cd:GetFrameLevel() + 1)
    b.capA, b.capB = Ring.Cap(b.top), Ring.Cap(b.top)
end

-- A round end of the band: the dot art at the band's thickness.
function Ring.Cap(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture(Ring.DOT, nil, nil, "TRILINEAR")
    t:SetAlpha(Ring.ALPHA)
    t:Hide()
    return t
end

-- A cap's spot, frac of the way round clockwise from 12 o'clock.
function Ring.Place(b, cap, frac)
    local r, a = b.ringS * Ring.MID, frac * 2 * math.pi
    cap:ClearAllPoints()
    cap:SetPoint("CENTER", b, "CENTER", r * math.sin(a), r * math.cos(a))
end

-- The ring at drawn size s (the art's size).
function Ring.Size(b, s)
    if b.ringS == s then return end
    b.ringS = s
    b.cd:SetSize(s, s)
    local cs = s * Ring.BAND / Ring.DOT_D
    b.capA:SetSize(cs, cs)
    b.capB:SetSize(cs, cs)
    Ring.Place(b, b.capA, 0)
    if b.ringP and b.ringP > 0 then Ring.Set(b, b.ringP) end
end

-- Shows share p of the ring (0 hides it); also the sweep's apply.
function Ring.Set(b, p)
    b.ringP = p
    local cd = b.cd
    if not p or p <= 0 then
        cd:Hide()
        b.capA:Hide()
        b.capB:Hide()
        return
    end
    if p > 0.999 then p = 0.999 end
    cd:Show()
    cd:SetCooldown(GetTime() - 100 * p, 100)
    cd:Pause()
    b.capA:Show()
    b.capB:Show()
    Ring.Place(b, b.capB, p)
end

-- A quest's share, 0 to 1: each objective's own (done, a count, a progress
-- bar), averaged so every objective weighs the same; nil when nothing can be
-- measured (no objective, or one with no count or bar).
function Ring.Fraction(questID, objectives)
    if type(objectives) ~= "table" then return nil end
    local n = #objectives
    if n == 0 then return nil end
    local sum, measured = 0, n > 1
    for i = 1, n do
        local o = objectives[i]
        local need = o.numRequired
        local f = 0
        if o.type == "progressbar" then
            measured = true
            local pct = GetQuestProgressBarPercent(questID)
            if type(pct) == "number" then f = pct / 100 end
        elseif type(need) == "number" and need > 0 then
            measured = true
            if type(o.numFulfilled) == "number" then f = o.numFulfilled / need end
        end
        if o.finished then f = 1 end
        if f < 0 then f = 0 elseif f > 1 then f = 1 end
        sum = sum + f
    end
    if not measured then return nil end
    return sum / n
end

-- The objectives read for a ring, handed to AddObjectives, which runs next
-- for the same quest in the same render, so a quest's list is read once.
function Ring.Read(questID)
    local list = C_QuestLog.GetQuestObjectives(questID)
    Ring.stashID, Ring.stashAt, Ring.stash = questID, GetTime(), list
    return list
end

function Ring.Take(questID)
    if Ring.stashID == questID and Ring.stashAt == GetTime() then
        local list = Ring.stash
        Ring.stashID, Ring.stash = nil, nil
        return list
    end
    return C_QuestLog.GetQuestObjectives(questID)
end

-- again: the button showed this quest and is on screen (a change may sweep).
function Ring.Paint(b, questID, again)
    local frac = Ring.Fraction(questID, Ring.Read(questID))
    local mode = frac and "ring" or "art"
    if b.ringMode ~= mode then
        b.ringMode, b.ringTo, again = mode, nil, false
        b.ring:SetTexture(mode == "ring" and Ring.DOT or Ring.PROGRESS, nil, nil, "TRILINEAR")
        if mode == "art" then
            if M then M.Settle(b) end
            Ring.Set(b, 0)
        end
    end
    if mode == "art" or frac == b.ringTo then return end
    b.ringTo = frac
    local from = b.ringP
    if again and from and M and M.Sweep(b, from, frac, Ring.Set) then return end
    if M then M.Settle(b) end
    Ring.Set(b, frac)
end

-- Dynamic's ring for the active prey hunt: four quarters around its crystal,
-- lit clockwise with the hunt's stage. Its events are heard only while drawn.
do
    local Prey = { ART = "Interface\\AddOns\\EllesmereUIQuestTracker\\media\\quest-prey-quarter.png",
        CRYSTAL = 1.55 }  -- the crystal's size factor inside the ring (ART.Type)
    Ring.Prey = Prey
    local WIDGET = Enum.UIWidgetVisualizationType.PreyHuntProgress
    -- Enum.PreyHuntProgressState (cold, warm, hot, final) -> the lit quarters' color.
    local STAGE = { [0] = { 0.95, 0.85, 0.10 }, { 0.95, 0.55, 0.10 }, { 0.85, 0.15, 0.10 }, { 0.65, 0.03, 0.08 } }
    -- The art is the top right quarter; the others are it flipped.
    local FLIP = { { 0, 1, 0, 1 }, { 0, 1, 1, 0 }, { 1, 0, 1, 0 }, { 1, 0, 0, 1 } }
    local ear, hearing, wanted, button, hunt
    local stage  -- nil while no prey widget shows (away from the hunt's zone): no ring

    local function Read()
        stage = nil
        for _, w in ipairs(C_UIWidgetManager.GetAllWidgetsBySetID(C_UIWidgetManager.GetPowerBarWidgetSetID())) do
            local info = w.widgetType == WIDGET and C_UIWidgetManager.GetPreyHuntProgressWidgetVisualizationInfo(w.widgetID)
            if info and info.shownState ~= Enum.WidgetShownState.Hidden then stage = info.progressState end
        end
    end

    -- A hunt whose first objective is done is at its final stage: the widget
    -- reads cold for a moment as the kill objective comes in.
    local function Paint(b, objectives)
        local first = objectives and objectives[1]
        local at = stage and (first and first.finished and #STAGE or stage)
        if b.preyStage == at and b.preyPainted then return end
        b.preyStage, b.preyPainted = at, true
        local c = STAGE[at]
        for i, t in ipairs(b.prey) do
            t:SetShown(c ~= nil)
            if c and i <= at + 1 then t:SetVertexColor(c[1], c[2], c[3], 1) else t:SetVertexColor(1, 1, 1, 0.24) end
        end
    end

    local function OnEvent(_, event, widget)
        if event == "UPDATE_UI_WIDGET" and widget.widgetType ~= WIDGET then return end
        Read()
        if button.id == hunt then Paint(button, C_QuestLog.GetQuestObjectives(hunt)) end
    end

    function Prey.Show(b, questID, size)
        if not b.prey then
            b.prey = {}
            for i, f in ipairs(FLIP) do
                local t = b:CreateTexture(nil, "ARTWORK")
                t:SetPoint("CENTER")
                t:SetTexture(Prey.ART, nil, nil, "TRILINEAR")
                t:SetTexCoord(f[1], f[2], f[3], f[4])
                b.prey[i] = t
            end
        end
        if b.preySize ~= size then
            b.preySize = size
            for _, t in ipairs(b.prey) do t:SetSize(size + 2, size + 2) end
        end
        wanted, button = true, b
        local new = hunt ~= questID
        hunt = questID
        if not hearing then
            hearing, new = true, true
            if not ear then ear = CreateFrame("Frame"); ear:SetScript("OnEvent", OnEvent) end
            ear:RegisterEvent("UPDATE_UI_WIDGET")
            ear:RegisterEvent("UPDATE_ALL_UI_WIDGETS")
        end
        if new then Read() end
        Paint(b, Ring.Read(questID))
    end

    function Prey.Hide(b)
        if not b.preySize then return end
        b.preySize, b.preyPainted = nil, nil
        for _, t in ipairs(b.prey) do t:Hide() end
    end

    -- Render's start and end: deaf again once no ring was drawn.
    function Prey.Begin() wanted = false end
    function Prey.End()
        if hearing and not wanted then hearing = false; ear:UnregisterAllEvents() end
    end
end

local function FocusButton(line)
    local b = line.focus
    if b then return b end
    b = CreateFrame("Button", nil, line)
    b.ring = b:CreateTexture(nil, "ARTWORK")
    b.ring:SetPoint("CENTER")
    -- The hover glow on a frame above the art (and above Dynamic's ring, which
    -- Ring.Build makes under it when first wanted).
    local top = CreateFrame("Frame", nil, b)
    top:SetAllPoints()
    top:SetFrameLevel(b:GetFrameLevel() + 2)
    top:EnableMouse(false)
    b.top = top
    local hl = top:CreateTexture(nil, "OVERLAY")
    hl:SetPoint("CENTER")
    hl:SetAtlas("UI-QuestPoi-InnerGlow")
    hl:Hide()
    b.hl = hl
    hl:SetBlendMode("ADD")
    b:SetScript("OnClick", function(self) ToggleFocus(self.id) end)
    b:SetScript("OnEnter", function(self) self.hl:Show(); UpdateHover(); FocusOnEnter(self) end)
    b:SetScript("OnLeave", function(self) self.hl:Hide(); UpdateHover(); EllesmereUI.HideWidgetTooltip() end)
    line.focus = b
    return b
end

-- A typed quest's art (EDGE.Type) on tex, for an icon of this size.
function ART.Type(tex, typeAtlas, typeScale, typeBox, size)
    local d = (size - 2) * typeScale
    local info = typeBox and C_Texture.GetAtlasInfo(typeAtlas)
    local file = info and (info.file or info.filename)
    if file and info.width > 0 and info.height > 0 then
        -- The box is cut from the atlas's file with the file's own coords:
        -- coords set after SetAtlas count inside the atlas's square, so
        -- the crop never goes through SetAtlas.
        local l, t = info.leftTexCoord, info.topTexCoord
        local u, v = (info.rightTexCoord - l) / info.width, (info.bottomTexCoord - t) / info.height
        tex:SetTexture(file, nil, nil, "TRILINEAR")
        tex:SetTexCoord(l + u * typeBox[1], l + u * typeBox[3], t + v * typeBox[2], t + v * typeBox[4])
        tex:SetSize(d * (typeBox[3] - typeBox[1]) / info.width, d * (typeBox[4] - typeBox[2]) / info.height)
    else
        tex:SetTexCoord(0, 1, 0, 1)
        tex:SetAtlas(typeAtlas, false, "TRILINEAR", true)
        tex:SetSize(d, d)
    end
end

-- typeAtlas: a typed quest's art (EDGE.Type), drawn in place of the style's;
-- typeBox: the part of it to draw (EDGE.ART's fourth entry), nil = all of it.
-- typeKey: the type's key; Map Style draws that type's map pin instead.
-- pin: the quest's own map pin; Blizzard and Map Style draw it whole (as EDGE.Badge).
local function ShowFocusButton(line, questID, complete, size, typeAtlas, typeScale, typeBox, typeKey, pin)
    local b = FocusButton(line)
    local style = Cfg("customQuestIcons")
    local dynamic = style == "dynamic" and not typeAtlas
    local map = style == "map" or (pin and style == "blizzard") or false
    local prey = pin and style == "dynamic" and questID == C_QuestLog.GetActivePreyQuest()
    -- Not Dynamic: the focused quest takes its own art (a focus change renders
    -- the list, SUPER_TRACKING_CHANGED).
    local focused = not dynamic and questID == C_SuperTrack.GetSuperTrackedQuestID()
    -- The same quest painted again on a button on screen: its ring may sweep.
    local again = b.id == questID and b:IsVisible()
    b.id = questID
    b:Show()
    if b.lastSize ~= size or b.lastComplete ~= complete or b.lastStyle ~= style or b.lastFocused ~= focused
        or b.lastType ~= typeAtlas or b.lastPin ~= pin or b.lastPrey ~= prey then
        b.lastSize, b.lastComplete, b.lastStyle, b.lastFocused, b.lastType = size, complete, style, focused, typeAtlas
        b.lastPin, b.lastPrey = pin, prey
        b:SetSize(size, size)
        local art = size * 1.6
        b.hl:SetSize(art, art)
        b:ClearAllPoints()
        b:SetPoint("TOPRIGHT", line, "TOPLEFT", -FOCUS_GAP, (size - (Cfg("titleFontSize") or 12)) / 2)
        -- The art 2 px inside the button, the question mark a little smaller
        -- (owner 2026-11-27: both 2 px smaller than first drawn); the button and
        -- the title column keep their sizes. Trilinear: the art is drawn
        -- far below its file size (as Blizzard's maps draw their scaled-down tiles).
        if complete or not dynamic then
            -- No ring: a question mark, or Blizzard's in-progress image. A ring
            -- drawn before (Dynamic) is put away.
            if b.cd then
                if M then M.Settle(b) end
                Ring.Set(b, 0)
            end
            b.ringMode = nil
        end
        -- Map Style has its own textures, so the image ones keep their coords.
        b.ring:SetShown(not map)
        if b.disc then
            b.disc:SetShown(map)
            b.mark:SetShown(map)
        end
        -- An atlas drawn before keeps its coords under SetTexture.
        if not typeAtlas then b.ring:SetTexCoord(0, 1, 0, 1) end
        -- Type art has no focused look (owner 2026-12-16: no focus glow on it);
        -- the inner glow is the hover's alone.
        if typeAtlas and not map then
            ART.Type(b.ring, typeAtlas, prey and Ring.Prey.CRYSTAL or typeScale, typeBox, size)
        elseif map then
            ART.Map(b, complete, focused, size, typeKey, pin)
        elseif complete then
            b.ring:SetTexture(dynamic and Ring.COMPLETE or (focused and ART.completeFocused or ART.complete),
                nil, nil, "TRILINEAR")
            b.ring:SetSize(size * 0.9 - 2, size * 0.9 - 2)
        elseif dynamic then
            b.ring:SetSize(size - 2, size - 2)
            Ring.Build(b)
            Ring.Size(b, size - 2)
        else
            b.ring:SetTexture(focused and ART.progressFocused or ART.progress, nil, nil, "TRILINEAR")
            b.ring:SetSize(size - 2, size - 2)
        end
    end
    if dynamic and not complete then Ring.Paint(b, questID, again) end
    if prey then Ring.Prey.Show(b, questID, size) else Ring.Prey.Hide(b) end
end

-- A quest's item button reaches down past its title: lines starting above
-- itemBottom stop itemCut short of it. Render sets both per quest.
local itemBottom, itemCut = 0, 0
local function LineW(y, w)
    return y < itemBottom and math.max(TITLE_MIN_W, w - itemCut) or w
end

-- The gold a quest asks for, under its objectives while the player carries less,
-- as Blizzard's tracker shows it. The purse is heard only while a listed quest
-- asks for any. All fields: the main chunk is at its local cap.
do
    -- most: the highest price this render met; price: the last render's;
    -- short: the purse was below that price.
    local most, price, short = 0, 0, false

    -- "have / need"; nil while the player carries enough (or nothing is asked).
    function EQT.GoldText(need)
        local have = GetMoney()
        if need > have then return GetMoneyString(have) .. " / " .. GetMoneyString(need) end
    end

    function EQT.AddGold(questID, y, width, x)
        local need = C_QuestLog.GetRequiredMoney(questID)
        if need > most then most = need end
        local text = EQT.GoldText(need)
        if not text then return y end
        local l, h = AcquireLine("obj", questID, "- " .. text, x, y, LineW(y, width - x))
        l.text:SetTextColor(OBJ_RGB.r, OBJ_RGB.g, OBJ_RGB.b, 1)
        return y + h + (Cfg("customObjSpacing") or 1)
    end

    -- Render's end.
    function EQT.GoldEnd()
        if (most > 0) ~= (price > 0) then
            if most > 0 then evt:RegisterEvent("PLAYER_MONEY") else evt:UnregisterEvent("PLAYER_MONEY") end
        end
        price, most = most, 0
        short = GetMoney() < price
    end

    -- The purse changed: false while it was and stays above every price, where
    -- no line shows or comes to show.
    function EQT.GoldMoved()
        local was = short
        short = GetMoney() < price
        return was or short
    end
end

-- A finished auto-complete quest: a plain click completes it through Blizzard's
-- header, whatever Quest Click Behavior says (owner 2026-12-27).
function EQT.CompletesOnClick(questID)
    local info = EQT.QuestLogInfo(questID)
    return info ~= nil and info.isAutoComplete == true and C_QuestLog.IsComplete(questID) == true
end

-- The mob a kill objective names, read back through the game's own format
-- ("%2$d/%3$d %1$s slain"), so it works in every language. Nil for a finished
-- objective, another kind, or a text the quest words its own way.
do
    local pattern
    function EQT.ObjectiveMob(obj)
        if obj.type ~= "monster" or obj.finished then return end
        if not pattern then
            pattern = QUEST_MONSTERS_KILLED:gsub("%%%d?%$?d", "\1"):gsub("%%%d?%$?s", "\2")
            pattern = pattern:gsub("%p", "%%%0"):gsub("\1", "%%d+"):gsub("\2", "(.+)")
            pattern = "^" .. pattern .. "$"
        end
        return obj.text:match(pattern)
    end
end

local function AddObjectives(questID, y, width, x)
    local gap = Cfg("customObjSpacing") or 1
    local w = width - x
    local l, h
    if C_QuestLog.IsFailed(questID) then
        l, h = AcquireLine("obj", questID, "- " .. FAILED, x, y, LineW(y, w))
        l.text:SetTextColor(DIM_RED_FONT_COLOR.r, DIM_RED_FONT_COLOR.g, DIM_RED_FONT_COLOR.b, 1)
        return y + h + gap
    end
    if C_QuestLog.IsComplete(questID) then
        -- An auto-complete quest has no turn-in: Blizzard's two lines for it.
        local auto = EQT.CompletesOnClick(questID)
        local logIndex = C_QuestLog.GetLogIndexForQuestID(questID)
        local text = auto and QUEST_WATCH_QUEST_COMPLETE or logIndex and GetQuestLogCompletionText(logIndex)
            or C_QuestLog.GetNextWaypointText(questID) or QUEST_WATCH_QUEST_READY
        l, h = AcquireLine("obj", questID, "- " .. text, x, y, LineW(y, w))
        local r, g, b = OBJ_RGB.r, OBJ_RGB.g, OBJ_RGB.b
        if EQT.CompletedColorOn() then r, g, b = EQT.GetCompletedRGB() end
        l.text:SetTextColor(r, g, b, 1)
        y = y + h + gap
        if auto then
            l, h = AcquireLine("obj", questID, "- " .. QUEST_WATCH_CLICK_TO_COMPLETE, x, y, LineW(y, w))
            l.text:SetTextColor(r, g, b, 1)
            y = y + h + gap
        end
        return y
    end
    local objectives = Ring.Take(questID)
    if not objectives then return EQT.AddGold(questID, y, width, x) end
    -- First sight of a quest records its texts without flashing.
    local prev = Cfg("customFlashUpdates") and prevObj[questID]
    if Cfg("customFlashUpdates") and not prev then prev = {}; prevObj[questID] = prev end
    -- WoW Forever only: retail words most kill objectives freely, with no mob's exact name.
    local targets = EllesmereUI.IS_FOREVER == true and Cfg("customTargetButtons")
    local mobSize = (Cfg("objectiveFontSize") or 10) + 2
    for i, obj in ipairs(objectives) do
        local text = obj.text
        if text and text ~= "" then
            local mob = targets and EQT.ObjectiveMob(obj)
            -- A progress objective names its percent; many of the game's
            -- texts carry it already.
            if obj.type == "progressbar" and not text:find("%", 1, true) then
                text = text .. " (" .. math.floor(GetQuestProgressBarPercent(questID) or 0) .. "%)"
            end
            l, h = AcquireLine("obj", questID, "- " .. text, x, y, LineW(y, w) - (mob and mobSize + 4 or 0), questID * 100 + i)
            if mob then EQT.WantMob(questID, mob, mobSize, l) end
            l.text:SetTextColor(ObjectiveRGBA(obj))
            if prev then
                if prev[i] and prev[i] ~= text then Flash(l) end
                prev[i] = text
            end
            y = y + h + gap
        end
    end
    return EQT.AddGold(questID, y, width, x)
end

-------------------------------------------------------------------------------
-- Quest timers. Blizzard shows them in QuestTimerFrame, a child of its muted
-- tracker, so they went with it. Render puts a timer line under each listed
-- quest with a running timer, collapsed or complete included, and a bar under
-- the text when the quest's total time is known; while one shows, a tick
-- repaints only those lines, just after each displayed second changes.
-------------------------------------------------------------------------------
local timerEnd = {}                -- questID -> GetTime() its timer runs out at
local timerLines, timerN = {}, 0   -- the timer lines the last render placed
local tickArmed = false
local TimerTick                    -- defined below
local BAR_H = 5
-- Fill: gold, red under a third of the time left (the skin's timer colors).
local TIMER_FILL, TIMER_LOW = { 1, 0.82, 0.2 }, { 1, 0.3, 0.3 }

-- Blizzard's timer ramp: white, yellow under two thirds left, red under one.
local function TimerRGB(pct)
    if pct > 0.66 then return 1, 1, 1 end
    if pct > 0.33 then return 1, 1, (pct - 0.33) / 0.33 end
    return 1, pct / 0.33, 0
end

local function TimerText(left)
    return "- " .. TIME_REMAINING .. " " .. SecondsToClock(left)
end

-- The bar under a timer line: a track in the shared pixel border, made once
-- per line (AcquireLine hides it).
local function TimerBar(l)
    local bar = l.bar
    if bar then return bar end
    bar = CreateFrame("StatusBar", nil, l)
    bar:SetHeight(BAR_H)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetMinMaxValues(0, 1)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.15, 0.15, 0.15, 0.8)
    EllesmereUI.PP.CreateBorder(bar, 0, 0, 0, 0.9, 1, "OVERLAY", 1)
    l.bar = bar
    return bar
end

-- Repaints one timer line. False when its new text no longer fits the row it
-- was laid out in, or (a line with a bar) changed length: the bar is sized from
-- the text's length (AddTimer), so the hour mark's shorter clock sizes it again.
-- A full render places it again.
local function PaintTimer(l, now)
    local left = timerEnd[l.timerQuest] - now
    if left < 0 then left = 0 end
    local text = TimerText(left)
    if l.lastText ~= text then
        local resize = l.timerTotal and l.lastText and #text ~= #l.lastText
        l.text:SetText(text)
        l.lastText = text
        if resize or math.ceil(l.text:GetStringHeight()) ~= l.lastH then return false end
    end
    local total = l.timerTotal
    local pct = total and math.min(left / total, 1) or 1
    local r, g, b = TimerRGB(pct)
    l.text:SetTextColor(r, g, b, 1)
    local bar = total and l.bar
    if bar then
        bar:SetValue(pct)
        local c = pct > 0.33 and TIMER_FILL or TIMER_LOW
        bar:SetStatusBarColor(c[1], c[2], c[3])
    end
    return true
end

-- The next tick lands just after the soonest displayed second changes
-- (SecondsToClock floors).
local function ArmTick(now)
    if tickArmed or timerN == 0 then return end
    local wait = 1
    for i = 1, timerN do
        local left = timerEnd[timerLines[i].timerQuest] - now
        if left > 0 then
            local frac = left - math.floor(left)
            if frac < wait then wait = frac end
        end
    end
    tickArmed = true
    C_Timer.After(wait + 0.02, TimerTick)
end

TimerTick = function()
    tickArmed = false
    if timerN == 0 or not frame then return end
    -- Hidden: stop; the show renders again and the tick comes back with it.
    if not frame:IsShown() then stale = true; return end
    local now = GetTime()
    for i = 1, timerN do
        if not PaintTimer(timerLines[i], now) then Queue(); return end
    end
    ArmTick(now)
end

local function AddTimer(questID, y, width, x)
    local ends = timerEnd[questID]
    if not ends then return y end
    local now = GetTime()
    local shown = TimerText(math.max(ends - now, 0))
    local l, h = AcquireLine("obj", questID, shown, x, y, LineW(y, width - x))
    y = y + h + (Cfg("customObjSpacing") or 1)
    local total = C_QuestLog.GetTimeAllowed(questID)
    l.timerQuest = questID
    l.timerTotal = (total and total > 0) and total or nil
    timerN = timerN + 1
    timerLines[timerN] = l
    if l.timerTotal then
        local bar = TimerBar(l)
        if not l.dashW or l.dashW <= 0 then
            -- The "- " prefix's width in the line's font: the bar starts under the text.
            -- A font not ready yet measures 0: the next render measures again.
            l.text:SetText("- ")
            l.dashW = l.text:GetStringWidth()
        end
        -- Sized from the shown time with even digits: the countdown never resizes it
        -- (but at a change of the clock's length, PaintTimer).
        l.text:SetText((shown:gsub("%d", "0")))
        bar:SetWidth(math.max(l.text:GetStringWidth() - l.dashW, 1))
        l.text:SetText(shown)
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", l, "BOTTOMLEFT", l.dashW, -1)
        bar:Show()
        y = y + BAR_H + 2
    end
    PaintTimer(l, now)
    return y
end

-------------------------------------------------------------------------------
-- Tracked recipes. Blizzard lists them in its tracker's Professions module,
-- muted with the rest of that tracker, so they follow the quests here under a
-- Professions header: each recipe with its required reagents, written as
-- Blizzard writes them. A click on a recipe goes to its block in Blizzard's
-- tracker through the header overlay below (out of combat), so Blizzard's own
-- code opens the recipe, untracks it or opens its menu.
-------------------------------------------------------------------------------
local RECIPE_KEY = "@recipes"                 -- the header's id, never a zone name
local RECIPE_COLLAPSED = "z:" .. RECIPE_KEY   -- its key in the collapsed set
local reagentState = {}     -- a reagent line's progress, for ObjectiveRGBA
local recipeEvents = false  -- bag and currency events: while a recipe is listed
local nameAsked = {}        -- itemID -> true once its name was asked for, false if it never loads
local nameWait, nameListen = false, false  -- a reagent name is loading; ITEM_DATA_LOAD_RESULT registered
local schematics = {}       -- recipe id (negative: recraft) -> its schematic, until the tracked recipes change

-- One required reagent slot: "- 2/4 Linen Cloth". A reagent whose item name
-- has not loaded is left out, asked for once; its load renders the list again.
local function AddReagent(id, slot, y, width, x)
    local r = slot.reagents and slot.reagents[1]
    if not r then return y end
    local name
    if ProfessionsUtil.IsReagentSlotBasicRequired(slot) then
        if r.itemID then
            name = C_Item.GetItemNameByID(r.itemID)
            if not name and nameAsked[r.itemID] ~= false then
                nameWait = true
                if not nameAsked[r.itemID] then
                    nameAsked[r.itemID] = true
                    C_Item.RequestLoadItemDataByID(r.itemID)
                end
            end
        elseif r.currencyID then
            local info = C_CurrencyInfo.GetCurrencyInfo(r.currencyID)
            name = info and info.name
        end
    elseif ProfessionsUtil.IsReagentSlotModifyingRequired(slot) and slot.slotInfo then
        name = slot.slotInfo.slotText
    end
    if not name then return y end
    local text
    if slot:IsVariableQuantityReagent(r) then
        text = PROFESSIONS_TRACKER_REAGENT_RANGE_FORMAT:format(slot:GetVariableQuantityRange(r))
        reagentState.finished, reagentState.numRequired = false, 0
    else
        local need = slot:GetQuantityRequired(r)
        local have = ProfessionsUtil.AccumulateReagentsInPossession(slot.reagents)
        text = PROFESSIONS_TRACKER_REAGENT_COUNT_FORMAT:format(have, need)
        reagentState.finished, reagentState.numFulfilled, reagentState.numRequired = have >= need, have, need
    end
    local l, h = AcquireLine("obj", id, "- " .. PROFESSIONS_TRACKER_REAGENT_FORMAT:format(text, name), x, y, width - x)
    l.text:SetTextColor(ObjectiveRGBA(reagentState))
    return y + h + (Cfg("customObjSpacing") or 1)
end

-- id: the recipe, negative for a recraft, as Blizzard keys its blocks.
local function AddRecipeList(list, isRecraft, y, width, titleX, objX)
    for _, recipeID in ipairs(list) do
        local id = isRecraft and -recipeID or recipeID
        -- A recipe's schematic is game data: read once and kept until the
        -- tracked recipes change (names and counts are read on every pass).
        local schematic = schematics[id]
        if not schematic then
            schematic = ProfessionsUtil.GetRecipeSchematic(recipeID, isRecraft)
            schematics[id] = schematic
        end
        local name = schematic.name or ""
        if isRecraft then name = PROFESSIONS_CRAFTING_FORM_RECRAFTING_HEADER:format(name) end
        local l, h = AcquireLine("recipe", id, name, titleX, y, math.max(TITLE_MIN_W, width - titleX))
        local first = used
        local r, g, b = EQT.GetTitleRGB()
        l.text:SetTextColor(r, g, b, 1)
        y = y + h + 2
        -- Modifying reagent slots first, as Blizzard lists them.
        local slots = schematic.reagentSlotSchematics
        for _, slot in ipairs(slots) do
            if ProfessionsUtil.IsReagentSlotModifyingRequired(slot) then
                y = AddReagent(id, slot, y, width, objX)
            end
        end
        for _, slot in ipairs(slots) do
            if ProfessionsUtil.IsReagentSlotRequired(slot) and not ProfessionsUtil.IsReagentSlotModifyingRequired(slot) then
                y = AddReagent(id, slot, y, width, objX)
            end
        end
        SpanRows(first, titleX, width, y)
        y = y + (Cfg("customQuestSpacing") or 4)
    end
    return y
end

-- Frames other addons attach to Blizzard's (muted) Professions header: moved
-- onto a holder at the right end of ours, left of its sign. Secure frames stay
-- put, and so does every frame Blizzard's own code keeps on the header under a
-- key (its minimize button today, any button a later build adds).
do
    local dock, seen, held, drawn
    -- The chain is laid again from the holder's own frames, so a frame its
    -- addon took back or elsewhere is gone from it and drags nothing along.
    local function Chain()
        local kids = { dock:GetChildren() }
        for _, f in ipairs(kids) do f:ClearAllPoints() end
        for i, f in ipairs(kids) do
            if i == 1 then f:SetPoint("RIGHT", dock, "RIGHT") else f:SetPoint("RIGHT", kids[i - 1], "LEFT", -4, 0) end
        end
        held = #kids
    end
    function EQT.DockHeaderExtras(l)
        local bh = _G.ProfessionsRecipeTracker and _G.ProfessionsRecipeTracker.Header
        local n = bh and bh:GetNumChildren() or 0
        if n ~= seen then
            seen = n
            if n > 1 then
                if not dock then
                    dock = CreateFrame("Frame", nil, child)
                    dock:SetSize(1, 1)
                    dock:SetFrameLevel(child:GetFrameLevel() + 10)
                end
                local own = {}
                for k, v in pairs(bh) do
                    if type(k) == "string" and type(v) == "table" and issecurevariable(bh, k) then own[v] = true end
                end
                for _, f in ipairs({ bh:GetChildren() }) do
                    if not own[f] and not f:IsProtected() then
                        f:SetParent(dock)
                        f:SetFrameLevel(dock:GetFrameLevel() + 1)
                    end
                end
                seen = bh:GetNumChildren()
                Chain()
            end
        end
        if dock and dock:GetNumChildren() ~= held then Chain() end
        drawn = true
        if not dock then return end
        dock:ClearAllPoints()
        dock:SetPoint("RIGHT", l, "RIGHT", l.signW and ZONE_SIGN_OUT - l.signW - 4 or 0, 0)
        dock:Show()
    end
    -- Render's start and end: the holder hides only when the header was not drawn.
    function EQT.HeaderDockBegin() drawn = false end
    function EQT.HeaderDockEnd() if dock and not drawn then dock:Hide() end end
end

-- The Professions section, after the quests. Its bag and currency events
-- (reagent counts) are registered only while a recipe is tracked.
-- rise: where the list's first row starts, taken by a Professions header that
-- opens the list (the quests folded, or none listed), as a section's is.
local function AddRecipes(y, width, titleX, objX, collapsed, zr, zg, zb, rise)
    local list, recrafts = C_TradeSkillUI.GetRecipesTracked(false), C_TradeSkillUI.GetRecipesTracked(true)
    local any = (list[1] or recrafts[1]) ~= nil
    if any ~= recipeEvents then
        recipeEvents = any
        if any then
            evt:RegisterEvent("BAG_UPDATE_DELAYED")
            evt:RegisterEvent("CURRENCY_DISPLAY_UPDATE")
        else
            evt:UnregisterEvent("BAG_UPDATE_DELAYED")
            evt:UnregisterEvent("CURRENCY_DISPLAY_UPDATE")
        end
    end
    nameWait = false
    if any then
        if y > 0 then y = y + 6 elseif rise then y = rise end
        local shut = collapsed[RECIPE_COLLAPSED]
        local l, h = AcquireLine("zone", RECIPE_KEY, PROFESSIONS_TRACKER_HEADER_PROFESSION, 0, y, width)
        l.text:SetTextColor(zr, zg, zb, 1)
        l.sign:SetText(shut and "+" or "-")
        l.sign:SetTextColor(zr, zg, zb, 1)
        EQT.DockHeaderExtras(l)
        -- The first recipe keeps Quest Spacing above it, as a zone's first quest does.
        y = y + h + 3 + (shut and 0 or (Cfg("customQuestSpacing") or 4))
        if not shut then
            y = AddRecipeList(list, false, y, width, titleX, objX)
            y = AddRecipeList(recrafts, true, y, width, titleX, objX)
        end
    end
    if nameWait ~= nameListen then
        nameListen = nameWait
        if nameWait then evt:RegisterEvent("ITEM_DATA_LOAD_RESULT") else evt:UnregisterEvent("ITEM_DATA_LOAD_RESULT") end
    end
    return y
end

-------------------------------------------------------------------------------
-- Quest item buttons (customItemButtons). Secure, so they live on their own
-- layer under UIParent and are placed by screen position, never anchored to
-- our frame (which must stay free to move and hide in combat). In combat a
-- layout change waits for combat to end; buttons keep their spot and item.
-------------------------------------------------------------------------------
local itemLayer
local items, itemWant, itemN = {}, {}, 0  -- itemWant: pooled, first itemN in use
EQT.CustomItemButtons = items  -- read only by Click to Edit Anything (the item button parts)
local cdRegistered = false

-- Tooltip side facing the screen centre, away from the edge.
local function TooltipSide()
    local cx = frame:GetCenter()
    local onLeft = cx and cx * frame:GetEffectiveScale() < UIParent:GetWidth() * UIParent:GetEffectiveScale() / 2
    return onLeft and "ANCHOR_RIGHT" or "ANCHOR_LEFT"
end

-- Log index looked up per use: it shifts as quests come and go.
local function UpdateItemCooldown(b)
    local logIndex = C_QuestLog.GetLogIndexForQuestID(b.questID)
    if not logIndex then return end
    local start, duration, enable = GetQuestLogSpecialItemCooldown(logIndex)
    if start then CooldownFrame_Set(b.cd, start, duration, enable) end
end

local function ItemButton(i)
    local b = items[i]
    if b then return b end
    b = CreateFrame("Button", nil, itemLayer, "SecureActionButtonTemplate")
    b:SetFrameLevel(itemLayer:GetFrameLevel() + 2)  -- above the quest overlay
    b:RegisterForClicks("AnyUp")
    b:SetAttribute("type", "item")
    b:SetAttribute("useOnKeyDown", false)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetAllPoints(b.icon)
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.count:SetPoint("BOTTOMRIGHT", -1, 1)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b.questItem = true  -- OnLineEnter shows no quest card over an item button
    b:SetScript("OnEnter", function(self)
        UpdateHover()
        -- The item's tooltip takes the quest card's place: both stand beside
        -- the tracker, so they overlapped. Leaving the button for the quest's
        -- rows shows the card again (the overlay's enter).
        EQT.HideQuestCard(true)
        GameTooltip:SetOwner(self, TooltipSide())
        local logIndex = C_QuestLog.GetLogIndexForQuestID(self.questID)
        if logIndex then GameTooltip:SetQuestLogSpecialItem(logIndex) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() UpdateHover(); GameTooltip:Hide() end)
    items[i] = b
    return b
end

-- Right-edge buttons: a quest's item button, then its find-group button, which
-- stands rightmost as on Blizzard's tracker. One table: the main chunk is at
-- Lua's 200-local cap. gen counts Blizzard's layouts (an eye re-arms after one).
-- mobs: the target buttons beside kill objectives.
local EDGE = { pool = {}, mobs = {}, can = {}, gen = 0, modules = { "QuestObjectiveTracker",
    "CampaignQuestObjectiveTracker", "WorldQuestObjectiveTracker", "BonusObjectiveTracker" } }

-- Cached as Blizzard caches it: fixed until the quest is done. WoW Forever has
-- no premade group list (its group finder never loads), so no quest offers one.
function EDGE.Can(questID)
    local can = EDGE.can[questID]
    if can == nil then
        can = EllesmereUI.IS_FOREVER ~= true and C_LFGList.CanCreateQuestGroup(questID) and true or false
        EDGE.can[questID] = can
    end
    return can
end

-- Blizzard's own find-group button in its muted tracker, under the module's own key.
function EDGE.Blizzard(questID)
    for _, name in ipairs(EDGE.modules) do
        local m = _G[name]
        local used, key = m and m.usedRightEdgeFrames, m and m.findGroupButtonSettings
        local btn = used and key and used[tostring(key) .. questID]
        if btn and btn:GetAttribute("questID") == questID then return btn end
    end
end

-- The click goes to Blizzard's button, so the group finder opens untainted.
-- Stamped: SyncItems arms again only after a Blizzard layout or for another quest.
function EDGE.Arm(b)
    b.armGen, b.armQ = EDGE.gen, b.questID
    local target = EDGE.Blizzard(b.questID)
    if target ~= b.target then
        b.target = target
        b:SetAttribute("clickbutton1", target)
    end
end

function EDGE.Button(i)
    local b = EDGE.pool[i]
    if b then return b end
    b = CreateFrame("Button", nil, itemLayer, "SecureActionButtonTemplate")
    b:SetFrameLevel(itemLayer:GetFrameLevel() + 2)  -- above the quest overlay
    b:RegisterForClicks("LeftButtonUp")
    b:SetAttribute("type1", "click")
    b:SetAttribute("useOnKeyDown", false)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 1)
    local fill = b:CreateTexture(nil, "BORDER")
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    fill:SetColorTexture(0.12, 0.12, 0.12, 1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("CENTER")
    b.icon:SetAtlas("socialqueuing-icon-eye")
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b.questItem = true  -- OnLineEnter shows no quest card over it
    -- Blizzard pools its blocks: the target is read again at the click.
    b:SetScript("PreClick", function(self) if not InCombatLockdown() then EDGE.Arm(self) end end)
    b:SetScript("OnEnter", function(self)
        UpdateHover()
        if self:GetAlpha() == 0 then return end  -- left behind (EDGE.Strand)
        EQT.HideQuestCard(true)
        EllesmereUI.ShowWidgetTooltip(self, TOOLTIP_TRACKER_FIND_GROUP_BUTTON)
    end)
    b:SetScript("OnLeave", function() UpdateHover(); EllesmereUI.HideWidgetTooltip() end)
    EDGE.pool[i] = b
    return b
end

function EDGE.Push(questID, size, offset, group)
    itemN = itemN + 1
    local w = itemWant[itemN]
    if not w then w = {}; itemWant[itemN] = w end
    w.questID, w.size, w.offset, w.group, w.mob = questID, size, offset, group, nil
    return w
end

-- Target buttons (customTargetButtons): a click targets the mob the kill
-- objective on line l names. Placed and deferred as the item buttons are.
function EQT.WantMob(questID, mob, size, l)
    local w = EDGE.Push(questID, size, 0, false)
    w.mob, w.line = mob, l
end

-- /targetexact takes the nearest one, dead or alive. plate: a living one's
-- nameplate, for when that is a corpse. Alive Only drops a corpse.
function EDGE.MobMacro(mob, plate)
    local macro = "/targetexact " .. mob
    if plate then
        macro = macro .. "\n/stopmacro [exists,nodead]\n/target [@" .. plate .. ",exists,nodead] " .. plate
    end
    if Cfg("customTargetPick") == "living" then macro = macro .. "\n/cleartarget [dead]" end
    return macro
end

function EDGE.LivingPlate(mob)
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
        local unit = plate.namePlateUnitToken
        if unit then
            local name, dead = UnitName(unit), UnitIsDead(unit)
            if not (IsSecret(name) or IsSecret(dead)) and name == mob and not dead then return unit end
        end
    end
end

function EDGE.MobButton(i)
    local b = EDGE.mobs[i]
    if b then return b end
    b = CreateFrame("Button", nil, itemLayer, "SecureActionButtonTemplate")
    b:SetFrameLevel(itemLayer:GetFrameLevel() + 2)  -- above the quest overlay
    b:RegisterForClicks("LeftButtonUp")
    b:SetAttribute("type1", "macro")
    b:SetAttribute("useOnKeyDown", false)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture("Interface\\AddOns\\EllesmereUIQuestTracker\\media\\quest-target.png")
    b.questItem = true  -- OnLineEnter shows no quest card over it
    -- Nameplate units change hands, so one is written for this click alone; in
    -- combat the macro cannot change and the nearest one is taken.
    b:SetScript("PreClick", function(self)
        if InCombatLockdown() or Cfg("customTargetPick") == "any" then return end
        local plate = EDGE.LivingPlate(self.mob)
        if plate then self:SetAttribute("macrotext1", EDGE.MobMacro(self.mob, plate)) end
    end)
    b:SetScript("PostClick", function(self)
        if not InCombatLockdown() then self:SetAttribute("macrotext1", self.macro) end
    end)
    b:SetScript("OnEnter", function(self)
        UpdateHover()
        if self:GetAlpha() == 0 then return end  -- left behind (EDGE.StrandMobs)
        EQT.HideQuestCard(true)
        self.icon:SetVertexColor(1, 1, 1)
        EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.Lf("Click to target %s", self.mob))
    end)
    b:SetScript("OnLeave", function(self)
        UpdateHover()
        EDGE.TintMob(self)
        EllesmereUI.HideWidgetTooltip()
    end)
    EDGE.mobs[i] = b
    return b
end

function EDGE.TintMob(b)
    local c = EllesmereUI.ELLESMERE_GREEN
    b.icon:SetVertexColor(c.r, c.g, c.b)
end

-- In combat a target button cannot follow its objective: it is clear while no
-- line naming its mob stands beside it.
function EDGE.StrandMobs()
    for _, b in ipairs(EDGE.mobs) do
        local on = false
        for i = 1, itemN do
            local w = itemWant[i]
            if w.mob and w.mob == b.mob then
                local l = w.line
                local lt, lr = l:GetTop(), l:GetRight()
                local s = l:GetEffectiveScale() / b:GetEffectiveScale()
                if lt and math.abs(lt * s - b.lastY) < 0.5 and math.abs((lr + 4) * s - b.lastX) < 0.5 then
                    on = true
                    break
                end
            end
        end
        b:SetAlpha(on and 1 or 0)
    end
end

-- True while a target button shows (no fold glides under one).
function EDGE.MobShown()
    local b = EDGE.mobs[1]
    return b ~= nil and b:IsShown()
end

-- Wants a quest's right-edge buttons: the first want's index (nil for none)
-- and the room they take beside the title.
function EDGE.Want(questID, complete, size)
    local first, room = itemN + 1, 0
    if Cfg("customItemButtons") then
        local logIndex = C_QuestLog.GetLogIndexForQuestID(questID)
        local link, tex, charges, showDone
        if logIndex then link, tex, charges, showDone = GetQuestLogSpecialItemInfo(logIndex) end
        local itemID = link and tonumber(link:match("item:(%d+)"))
        if itemID and (not complete or showDone) then
            local w = EDGE.Push(questID, size, room, false)
            w.itemID, w.tex, w.charges = itemID, tex, charges
            room = room + size + 4
        end
    end
    -- Only while Blizzard's muted tracker has its button: the click goes there.
    if EDGE.Can(questID) then
        EDGE.Hook()
        local has = EDGE.Blizzard(questID) ~= nil
        EDGE.drawn[questID] = has
        if has then
            EDGE.Push(questID, size, room, true)
            room = room + size + 4
        end
    end
    if room == 0 then return nil, 0 end
    return first, room + 4
end

-- The list moved in combat: its find-group buttons cannot follow, so they are clear
-- while it stands off the spot they were placed for. Item buttons stay in sight.
function EDGE.Strand()
    local off = math.abs((frame:GetRight() or 0) - (EDGE.right or 0)) > 0.5
        or math.abs((frame:GetTop() or 0) - (EDGE.top or 0)) > 0.5
    for _, b in ipairs(EDGE.pool) do b:SetAlpha(off and 0 or 1) end
end

-- True while a quest item button (not a find-group or target one) is wanted.
function EDGE.AnyItem()
    for i = 1, itemN do
        if not (itemWant[i].group or itemWant[i].mob) then return true end
    end
    return false
end

-- Blizzard lays its tracker out a frame after the event (dirtiable): after each
-- layout, a listed quest whose button came or went renders the list again.
EDGE.drawn = {}  -- questID -> whether Blizzard's button was found at the last render
-- The focused quest, read once per render by the first world quest pin.
EDGE.super, EDGE.superRead = nil, false
function EDGE.Begin() wipe(EDGE.drawn); EDGE.superRead = false end

function EDGE.Check()
    EDGE.gen = EDGE.gen + 1
    -- A hidden list renders at its next show (stale): nothing to queue.
    if stale then return end
    for questID, had in pairs(EDGE.drawn) do
        if (EDGE.Blizzard(questID) ~= nil) ~= had then Queue(); return end
    end
end

-- Hooked once, the first time a listed quest can have a find-group button.
function EDGE.Hook()
    if EDGE.hooked then return end
    EDGE.hooked = true
    for _, name in ipairs(EDGE.modules) do
        local m = _G[name]
        if m and m.EndLayout then hooksecurefunc(m, "EndLayout", EDGE.Check) end
    end
end

function EDGE.SetLine(first, l)
    if first then for i = first, itemN do itemWant[i].line = l end end
end

-- Quest type art for the focus button (HD atlases): active, turn-in, and
-- a size factor the skinned tracker uses for each type's padding. A fourth
-- entry is the art's visible box in the atlas's own pixels (left, top, right,
-- bottom): the campaign banner is tall and stands right of its square's
-- center, so only that box is drawn, at the same scale, centered. The atlas
-- files carry no mipmaps, so the banner's thin outline breaks up when the
-- 128 px art is drawn near 16 px: campaign takes the 32 px art, 1.2 times the
-- base size (owner 2026-12-15: slightly larger; its banner then stands as tall
-- as the important triangle).
EDGE.ART = {
    campaign  = { "Crosshair_campaignquest_32", "Crosshair_campaignquestturnin_32", 1.2, { 10, 2, 31, 31 } },
    legendary = { "Crosshair_legendaryquest_128", "Crosshair_legendaryquestturnin_128", 1 },
    important = { "Crosshair_important_128", "Crosshair_importantturnin_128", 22 / 16 },
    recurring = { "Crosshair_Recurring_128", "Crosshair_Recurringturnin_128", 18 / 16 },
    meta      = { "Crosshair_Wrapper_128", "Crosshair_Wrapperturnin_128", 1.2 },  -- owner: as campaign
}
EDGE.cls = {}  -- questID -> type key, false for none; fixed per quest

function EDGE.Classify(questID)
    local QC = Enum.QuestClassification
    local c = C_QuestInfoSystem.GetQuestClassification(questID)
    if c == nil then return nil end  -- not loaded yet: read again next render
    if c == QC.Campaign then return "campaign" end
    if c == QC.Important then return "important" end
    if c == QC.Legendary then return "legendary" end
    if c == QC.Meta then return "meta" end
    if c == QC.Recurring then return "recurring" end
    -- A daily or weekly the game still calls normal (Blizzard's own check).
    local logIndex = C_QuestLog.GetLogIndexForQuestID(questID)
    local info = logIndex and C_QuestLog.GetInfo(logIndex)
    if info and info.frequency and info.frequency ~= Enum.QuestFrequency.Default then return "recurring" end
    return false
end

-- The quest's type atlas, size factor, box, type key and own map pin; nil for a
-- quest with neither. Pin art fills about half its square, hence the factor 2.
function EDGE.Type(questID, complete)
    local key = EDGE.cls[questID]
    if key == nil then
        key = EDGE.Classify(questID)
        if key == nil then return end
        EDGE.cls[questID] = key
    end
    local pin = not complete and EQT.QuestPin(questID)
    if pin then return pin.button.icon, 2, nil, key, pin end
    if not key then return end
    local art = EDGE.ART[key]
    return complete and art[2] or art[1], art[3], art[4], key
end

-- Blizzard's low-time clock on a world quest pin (info: its tag info): true
-- when due, else the seconds until it is (nil: never).
function EDGE.ClockDue(questID, info)
    if not (info and info.displayExpiration) then return end
    local left = C_TaskQuest.GetQuestTimeLeftSeconds(questID)
    if not left or left <= 0 then return end
    local short = C_QuestInfoSystem.GetQuestHasShortExpirationWarning(questID)
    local wait = left - 60 * (short and WORLD_QUESTS_TIME_CRITICAL_MINUTES or WORLD_QUESTS_TIME_LOW_MINUTES)
    if wait <= 0 then return true end
    return wait
end

-- A world quest's badge in the title's left icon column (none without one);
-- returns the seconds until its clock shows, if it will.
function EDGE.Badge(l, kind, questID, x)
    if kind ~= "wq" or x <= 0 then return end
    local info = C_QuestLog.GetQuestTagInfo(questID)
    if not info then return end
    local atlas, w, h = QuestUtil.GetWorldQuestAtlasInfo(questID, info, false)
    if not atlas then return end
    local b = l.badge
    if not b then b = l:CreateTexture(nil, "ARTWORK", nil, 1); l.badge = b end
    -- Blizzard and Map Style draw Blizzard's whole world quest pin: the
    -- quest disc, the icon, the dragon frame of an elite and the low-time clock.
    local style = Cfg("customQuestIcons")
    local pin = style == "blizzard" or style == "map"
    local focused = false
    if pin then
        if not EDGE.superRead then EDGE.super, EDGE.superRead = C_SuperTrack.GetSuperTrackedQuestID(), true end
        focused = questID == EDGE.super
    end
    local elite = pin and info.isElite or false
    -- Centred where a quest's focus button is; painted again only on a change.
    local font = Cfg("titleFontSize") or 12
    if b.lastAtlas ~= atlas or b.lastFont ~= font or b.lastPin ~= pin or b.lastFocused ~= focused
        or b.lastElite ~= elite then
        b.lastAtlas, b.lastFont, b.lastPin, b.lastFocused, b.lastElite = atlas, font, pin, focused, elite
        local size = font + 6
        b:SetAtlas(atlas)
        b:ClearAllPoints()
        b:SetPoint("CENTER", l, "TOPLEFT", -FOCUS_GAP - size / 2, -font / 2)
        if pin then
            if not l.badgeDisc then
                l.badgeDisc = l:CreateTexture(nil, "ARTWORK")
                l.badgeDisc:SetPoint("CENTER", b)
                l.badgeDragon = l:CreateTexture(nil, "BORDER")
                l.badgeDragon:SetPoint("CENTER", b)
                l.badgeClock = l:CreateTexture(nil, "OVERLAY")
                l.badgeClock:SetAtlas("worldquest-icon-clock")
            end
            -- Blizzard's clock: 22 px, 9 px right of and below the pin's centre.
            l.badgeClock:SetSize(22 * size / 20, 22 * size / 20)
            l.badgeClock:ClearAllPoints()
            l.badgeClock:SetPoint("CENTER", b, "CENTER", 9 * size / 20, -9 * size / 20)
            -- The icon at Blizzard's size for it in its 20 px pin.
            b:SetSize((w or 20) * size / 20, (h or 20) * size / 20)
            ART.Atlas(l.badgeDisc, focused and "UI-QuestPoi-QuestNumber-SuperTracked" or "UI-QuestPoi-QuestNumber", size)
            if elite then ART.Atlas(l.badgeDragon, "worldquest-questmarker-dragon", size) end
        else
            local box = size * 1.3
            local scale = box / math.max(w or box, h or box, 1)
            b:SetSize((w or box) * scale, (h or box) * scale)
        end
    end
    b:Show()
    if not l.badgeDisc then return end
    l.badgeDisc:SetShown(pin)
    l.badgeDragon:SetShown(elite)
    local due = pin and EDGE.ClockDue(questID, info)
    l.badgeClock:SetShown(due == true)
    if due ~= true then return due or nil end
end

-- Shows each wanted button whose title row is fully in view.
function SyncItems()
    if not itemLayer or (#items == 0 and #EDGE.pool == 0 and #EDGE.mobs == 0 and itemN == 0) then return end
    if InCombatLockdown() then
        EDGE.Strand()
        EDGE.StrandMobs()
        ns.CombatQueue.Defer("EQT_CustomItems", SyncItems)
        return
    end
    local n, g, m = 0, 0, 0
    EDGE.right, EDGE.top = frame:GetRight(), frame:GetTop()
    local top, bottom = scroll:GetTop(), scroll:GetBottom()
    if frame:IsVisible() and top then
        for i = 1, itemN do
            local w = itemWant[i]
            local l = w.line
            local lt, lr = l:GetTop(), l:GetRight()
            if lt and lt <= top + 0.5 and lt - w.size >= bottom - 0.5 then
                local b
                if w.group then
                    g = g + 1
                    b = EDGE.Button(g)
                elseif w.mob then
                    m = m + 1
                    b = EDGE.MobButton(m)
                else
                    n = n + 1
                    b = ItemButton(n)
                end
                local s = l:GetEffectiveScale() / b:GetEffectiveScale()
                -- Row hooks stand beside titles only, not beside an objective.
                local x, y, size = (lr + (w.mob and 0 or hookW) + 4 + w.offset) * s, lt * s, w.size * s
                if b.lastX ~= x or b.lastY ~= y or b.lastSize ~= size then
                    b.lastX, b.lastY, b.lastSize = x, y, size
                    b:SetSize(size, size)
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
                    if w.group then b.icon:SetSize(size * 0.55, size * 0.55) end
                end
                b.questID = w.questID
                if w.group then
                    -- Not on every scroll step: PreClick reads the target again anyway.
                    if b.armGen ~= EDGE.gen or b.armQ ~= b.questID then EDGE.Arm(b) end
                    b:SetAlpha(1)
                elseif w.mob then
                    local macro = EDGE.MobMacro(w.mob)
                    if b.macro ~= macro then
                        b.mob, b.macro = w.mob, macro
                        b:SetAttribute("macrotext1", macro)
                    end
                    if not b:IsMouseOver() then EDGE.TintMob(b) end
                    b:SetAlpha(1)
                else
                    if b.itemID ~= w.itemID then
                        b.itemID = w.itemID
                        b:SetAttribute("item", "item:" .. w.itemID)
                    end
                    b.icon:SetTexture(w.tex)
                    b.count:SetText((w.charges and w.charges > 1) and w.charges or "")
                    UpdateItemCooldown(b)
                end
                b:Show()
            end
        end
    end
    for i = g + 1, #EDGE.pool do EDGE.pool[i]:Hide() end
    for i = n + 1, #items do items[i]:Hide() end
    for i = m + 1, #EDGE.mobs do EDGE.mobs[i]:Hide() end
end

-------------------------------------------------------------------------------
-- Row hooks (public, EllesmereUI.RegisterQuestTrackerRow): other addons add
-- their own icons or buttons to quest title rows. Each hook gets its own slot
-- frame per row, right of the title, its reserved width wide. Developer
-- guide: PLUGINS_API.md.
-------------------------------------------------------------------------------
local function RunRowHooks(l, questID)
    local slots = l.slots
    if not slots then slots = {}; l.slots = slots end
    for i, h in ipairs(rowHooks) do
        local s = slots[i]
        if not s then
            s = CreateFrame("Frame", nil, l)
            -- Above the quest overlay (itemLayer + 1), which spans the quest's
            -- rows and, with an item button on the row, the hook column: a
            -- hook's button stays clickable. Set before the hook builds its
            -- children, which take this level + 1; the slot takes no mouse.
            if itemLayer then s:SetFrameLevel(itemLayer:GetFrameLevel() + 2) end
            s:SetPoint("TOPLEFT", l, "TOPRIGHT", h.x, 0)
            s:SetPoint("BOTTOMLEFT", l, "BOTTOMRIGHT", h.x, 0)
            s:SetWidth(h.width)
            slots[i] = s
        end
        s:Show()
        local ok, err = pcall(h.fn, s, questID, l.text)
        if not ok then geterrorhandler()(err) end
    end
end

-- The header's filter button in the header color, as the header's text and
-- the button on Blizzard's header are. Desaturated first, so the art's own
-- color does not multiply with ours.
local function TintFilterToggle()
    local btn = header.filter
    if not btn then return end
    local r, g, b = EQT.GetHeaderRGB()
    local normal, pushed, highlight = btn:GetNormalTexture(), btn:GetPushedTexture(), btn:GetHighlightTexture()
    if normal then normal:SetDesaturated(true); normal:SetVertexColor(r, g, b) end
    if pushed then pushed:SetDesaturated(true); pushed:SetVertexColor(r, g, b) end
    if highlight then highlight:SetDesaturated(true); highlight:SetVertexColor(r, g, b) end
end

-- Show Toggle on Quests Header: the Forever file puts it on Blizzard's
-- header, which is muted here. Built on first use.
local function SyncFilterToggle()
    local btn = header.filter
    local want = Cfg("filterHeaderToggle") == true
    if not btn then
        if not want then return end
        btn = CreateFrame("Button", nil, header)
        btn:SetSize(16, 16)
        btn:SetPoint("RIGHT", header.count, "LEFT", -6, 0)
        btn:SetNormalAtlas("ui-questtrackerbutton-filter")
        btn:SetPushedAtlas("ui-questtrackerbutton-filter-pressed")
        btn:SetHighlightAtlas("ui-questtrackerbutton-red-highlight", "ADD")
        btn:SetScript("OnEnter", function(self) UpdateHover(); EllesmereUI.ShowWidgetTooltip(self, EQT.FilterToggleTip()) end)
        btn:SetScript("OnLeave", function() UpdateHover(); EllesmereUI.HideWidgetTooltip() end)
        btn:SetScript("OnClick", function(self)
            EQT.Set("filterEnabled", not Cfg("filterEnabled"))
            EQT.ApplyQuestWatches()
            EllesmereUI:RefreshPage()
            EllesmereUI.ShowWidgetTooltip(self, EQT.FilterToggleTip())
        end)
        header.filter = btn
        TintFilterToggle()
    end
    btn:SetShown(want)
    btn:SetAlpha(Cfg("filterEnabled") and 1 or 0.4)
end

-------------------------------------------------------------------------------
-- Relaxed Animations: folds (only while the feature is on). A quest, a zone or
-- the whole list folded by the player glides the tracker's height to the one
-- its next render computes (M.Fold), and a render while a fold glides moves
-- its end there (M.FoldTo), so the frame always ends on its render's height.
-- A fold that drops the last rows listed (the whole list folded up under its
-- header, or the last zone or quest) keeps them drawn while the bottom edge
-- rises over them; any other fold has its rows placed at once. The fold's end
-- hides the rows it dropped, and an Unlock Mode link and a rounded background
-- follow the height reached (FoldDone). No fold while a quest item
-- button shows or is wanted: those secure buttons are placed by screen
-- position and cannot follow a moving row.
-------------------------------------------------------------------------------
local FoldDone   -- below Render

-- shut: the fold closes. line: the zone header or quest title folded, nil for
-- the tracker's header (the quests and the world quests). Its rows are the
-- last ones when nothing but its own lines follows it (a quest's timer line
-- stays, moving up: not counted as dropped); the header's, when no section or
-- recipe row follows the quests (frame.questEnd, the last quest row of the
-- last render).
local function FoldAsk(line, shut)
    foldAsk, rollUp = true, false
    if not shut then return end
    if not line then rollUp = frame.questEnd == used; return end
    local at
    for i = 1, used do
        if lines[i] == line then at = i; break end
    end
    if not at or (line.kind == "quest" and timerEnd[line.id]) then return end
    for i = at + 1, used do
        local l = lines[i]
        if line.kind == "zone" then
            if l.kind == "zone" then return end
        elseif l.head ~= line then
            return
        end
    end
    rollUp = true
end

-- The rows a render drops stay drawn: a roll-up asked for or gliding.
local function KeepRows()
    return rollUp and (foldAsk or M.Folding(frame))
end

-- The render's height h: a fold asked for glides there and a fold gliding
-- moves its end there (true); false = the render writes h itself.
local function FoldHeight(h)
    -- held: a quest item button shows or is wanted (secure, placed by screen
    -- position): no glide starts, and one already gliding ends here.
    local held = itemN > 0 or (items[1] and items[1]:IsShown()) or (EDGE.pool[1] and EDGE.pool[1]:IsShown()) or EDGE.MobShown()
    if not foldAsk and not held then return M.FoldTo(frame, h) end
    foldAsk = false
    local was = M.Folding(frame)
    if not held and M.Fold(frame, frame:GetHeight(), h, FoldDone) then
        return true
    end
    -- No fold: the rows it would have kept go now.
    if rollUp then
        rollUp = false
        for i = used + 1, #lines do lines[i]:Hide() end
    end
    if held then
        -- Equal heights end a glide unwritten (its done does not run): this
        -- render writes h.
        if was then M.Fold(frame, h, h) end
    elseif M.FoldTo(frame, h) then
        return true
    end
    -- A glide ended short of its end: the link and the background follow h.
    if was then frame.renderH = nil end
    return false
end

-------------------------------------------------------------------------------
-- Relaxed Animations: a quest's objectives fold (Collapse & Expand). A quest
-- the player opens or folds shut glides its objective lines in or out behind
-- a clip frame of ours on the scroll child, whose height glides between 0 and
-- their block's height on whole physical pixels (M.Fold, snapped); the rows
-- under the block hang from its bottom edge meanwhile, so they move with it,
-- while the tracker's own height glides the same way. Nothing is resized or
-- re-wrapped: the lines keep their spots and the clip edge passes over them.
-- Opening: the render lays out the open quest, then the fold starts at 0.
-- Folding shut: the fold runs over the open layout first and its end renders
-- the folded quest, the rows then standing exactly where the glide left them.
-- Any render while one glides lands it first (every row back on the scroll
-- child at its own spot). None while Quest Item Buttons is on or a button
-- shows (secure, placed by screen position) or while the tracker is hidden;
-- the quest then folds as before (the height glides, its rows at once). Every
-- entry point is an EQT field: the main chunk is at Lua's 200-local cap and
-- Render at the 60-upvalue cap.
-------------------------------------------------------------------------------
do
    -- on: a fold glides; ask: the quest ID whose opening the next render glides.
    local of = { on = false, ask = nil, objs = {}, rows = {}, objN = 0, rowN = 0 }
    EQT.objFold = of

    -- Quest Item Buttons on, a button wanted or shown: no objective fold (the
    -- rows under a fold move, and the secure buttons cannot follow them).
    local function Held()
        return Cfg("customItemButtons") or itemN > 0 or EDGE.MobShown() or (items[1] and items[1]:IsShown()) or (EDGE.pool[1] and EDGE.pool[1]:IsShown()) and true or false
    end

    -- Every row back on the scroll child at its own spot; the clip frame hides.
    local function Land()
        if not of.on then return end
        of.on = false
        -- A glide still running ends unwritten, its done unrun (equal heights).
        if M then M.Fold(of.holder, 0, 0) end
        for i = 1, of.objN do
            local l = of.objs[i]
            of.objs[i] = nil
            l:SetParent(child)
        end
        for i = 1, of.rowN do
            local r = of.rows[i]
            of.rows[i] = nil
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", child, "TOPLEFT", r.lastX, -r.lastY)
        end
        of.objN, of.rowN = 0, 0
        of.holder:SetClipsChildren(false)
        of.holder:Hide()
    end
    EQT.ObjFoldLand = Land

    -- The objective block of the quest title at lines[at] as the last render
    -- laid it out: its line count and height, nil when it holds none or the
    -- rows no longer match (a render since, a pooled row reused).
    local function Block(at)
        local head = lines[at]
        local n, d = head.objN, head.objD
        if not (n and n > 0 and d and d > 0) or at + n > used then return nil end
        for i = at + 1, at + n do
            if lines[i].head ~= head then return nil end
        end
        return n, d
    end

    -- Starts the fold over lines[at + 1 .. at + n] (d tall) from fromH to toH,
    -- the rows after them hanging from its bottom edge; done runs at its end.
    -- False = nothing started.
    local function Start(at, n, d, fromH, toH, done)
        local holder = of.holder
        if not holder then
            holder = CreateFrame("Frame", nil, child)
            holder:Hide()
            of.holder = holder
        end
        local top = lines[at + 1].lastY
        holder:ClearAllPoints()
        holder:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -top)
        holder:SetWidth(math.max(child:GetWidth(), 1))
        holder:Show()
        if not M.Fold(holder, fromH, toH, done, true) then
            holder:Hide()
            return false
        end
        holder:SetClipsChildren(true)
        of.on = true
        for i = 1, n do
            local l = lines[at + i]
            of.objs[i] = l
            l:SetParent(holder)
        end
        of.objN = n
        -- A row's top sits as far under the block's end as it does in the
        -- layout, so at the full height every row stands on its own spot.
        local below = top + d
        local k = 0
        for i = at + n + 1, used do
            local r = lines[i]
            k = k + 1
            of.rows[k] = r
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", r.lastX, below - r.lastY)
        end
        of.rowN = k
        return true
    end

    -- Render, after its layout: the quest the player opened glides its
    -- objectives in.
    EQT.ObjFoldOpen = function()
        local id = of.ask
        of.ask = nil
        if not (M and id) or Held() or not frame:IsVisible() then return end
        for at = 1, used do
            local l = lines[at]
            if l.kind == "quest" and l.id == id then
                local n, d = Block(at)
                if n then Start(at, n, d, 0, d, Land) end
                return
            end
        end
    end

    -- The tracker's height for a list y tall: the list under the header (its
    -- extra rows under Below Header too), at most Max Height; Unlock Mode
    -- shows the whole area the tracker may grow into, so its mover and Height
    -- row match what is being set.
    EQT.CustomListHeight = function(y)
        local maxH = EQT.FollowMaxH() or Cfg("customMaxHeight") or DEF_HEIGHT
        local body = y > 0 and (y + PAD) or 0
        local x = frame.hdrX
        if EllesmereUI._unlockActive then return maxH end
        -- Less what retail's kept frames take from the area (keptPush).
        return math.min(HEADER_H + x + (body > 0 and frame.listGap or 0) + body, math.max(maxH - frame.keptPush, HEIGHT_MIN))
    end

    -- The end of a fold shut: the render lays out the folded quest.
    local function ShutDone()
        Land()
        FoldDone()
    end

    -- A quest the player folded shut: its objectives glide away over the open
    -- layout, the tracker's height with them, before the render that drops
    -- them. False = the usual fold.
    local function Shut(line)
        if Held() or not frame:IsVisible() then return false end
        local at
        for i = 1, used do
            if lines[i] == line then at = i; break end
        end
        local n, d
        if at then n, d = Block(at) end
        if not n then return false end
        Land()
        HideOverlay()
        if not Start(at, n, d, d, 0, ShutDone) then return false end
        M.Fold(frame, frame:GetHeight(), EQT.CustomListHeight(contentH - d), FoldDone)
        return true
    end

    -- A fold the player asked for, Relaxed Animations on (shut: the new
    -- state). True = a quest's objectives glide shut now and the glide's end
    -- renders; false = queue the render (a quest opening glides in it).
    EQT.FoldClick = function(line, shut)
        if line and line.kind == "quest" then
            if shut and Shut(line) then return true end
            if not shut then of.ask = line.id end
        end
        FoldAsk(line, shut)
        return false
    end
end

local function Render()
    pending = false
    if not frame then return end
    EQT.QuestListChanged()
    -- Hidden only for being empty: still render, to see the first quest come
    -- in. Hidden by anything else, the render waits for the next show.
    if not frame:IsShown() and not emptyOnly then stale = true; return end
    stale = false
    -- An objective fold gliding lands first (its rows back on their spots).
    if EQT.objFold.on then EQT.ObjFoldLand() end
    HideOverlay()
    frame:SetMouseMotionEnabled(HoverWanted() and true or false)
    if not Cfg("customFlashUpdates") then wipe(prevObj) end
    itemN = 0
    EDGE.Begin()
    Ring.Prey.Begin()
    wipe(timerEnd)
    timerN = 0
    local timers = C_QuestLog.GetQuestTimers()
    if timers then
        local now = GetTime()
        for _, t in ipairs(timers) do
            if t.questID and t.questTimer then timerEnd[t.questID] = now + t.questTimer end
        end
    end
    local filterEmptied = BuildList()
    local collapsed = CharDB().ctCollapsed
    local width = frame:GetWidth() - PAD * 2 - BAR_GAP
    child:SetWidth(width)
    EQT.HeaderDockBegin()
    used = 0
    headLine = nil
    local y = 0
    local itemSize = (Cfg("titleFontSize") or 12) + 12
    -- The tracker's header folds the quests and the world quests (web bug
    -- #785; world quests owner 2026-12-16, in the sections file): the other
    -- sections and the recipes keep their own headers and folds.
    do
        local group = Cfg("customGroupByZone")
        -- Focus buttons take a column left of the titles (the Quest Focus choice
        -- is gone and a saved one is never read), unless Quest Icons is None
        -- (owner 2026-11-29): no button, the titles at the list's left edge.
        local titleSize = Cfg("titleFontSize") or 12
        local focusSize = titleSize + 6
        local icons = Cfg("customQuestIcons") ~= "none"
        -- The art overhangs the button by 0.3x each side; keep it off the clip edge, less 2
        -- (the ring's outer edge is the atlas padding).
        local titleX = icons and focusSize * 1.3 - 2 + FOCUS_GAP or 0
        -- It also rises above its title: the button sits (size - font) / 2 higher, and
        -- 0.5x past it is kept clear (the hover glow reaches 0.3x). A quest on the first
        -- row starts that far down, under None too (owner 2026-11-29: the first zone
        -- or quest must not move when the icons are turned off).
        -- The list clips at the header's bottom (listGap under Below Header's line), HEADER_H -
        -- LIST_TOP + listGap below the rows' top: the first row stays put, text scrolls out under it.
        local focusRise = math.max(math.ceil((focusSize - titleSize) / 2 + focusSize * 0.5) - (HEADER_H - LIST_TOP) - frame.listGap, 0)
        local objX = math.max(OBJ_IND, titleX)
        local collapseDone = Cfg("customCollapseCompleted")
        local doneOpen = CharDB().ctDoneOpen
        local lastZone
        local zr, zg, zb = ZoneRGB()
        -- Retail's world quests lead the list, above every quest group
        -- whatever the sorting and grouping (no section on WoW Forever).
        y = EQT.AddSections(y, width, titleX, objX, collapsed, "top", focusRise)
        -- Under them, quests no zone groups take a header of their own, folded
        -- as a zone is; with no world quest listed the list has none. The
        -- tracker's header folded lists no quest and no quest header.
        local questsShut = collapsed.all
        if not questsShut and y > 0 and not group and order[1] then
            y, questsShut = EQT.CustomRows.Header("@quests", TRACKER_HEADER_QUESTS, y, width, collapsed)
        end
        for _, questID in ipairs(order) do
            if questsShut then break end
            local zone = zoneOf[questID] or OTHER or "Other"
            if group and zone ~= lastZone then
                lastZone = zone
                -- The first zone header starts where the first quest title
                -- would ungrouped, below its focus art's rise.
                if y == 0 then y = focusRise elseif y > 0 then y = y + 6 end
                local l, h = AcquireLine("zone", zone, zone, 0, y, width)
                l.text:SetTextColor(zr, zg, zb, 1)
                l.sign:SetText(collapsed["z:" .. zone] and "+" or "-")
                l.sign:SetTextColor(zr, zg, zb, 1)
                -- An open zone's first quest keeps Quest Spacing above it too,
                -- as every quest after it does (a folded zone lists none).
                y = y + h + 3 + (collapsed["z:" .. zone] and 0 or (Cfg("customQuestSpacing") or 4))
            end
            if not (group and collapsed["z:" .. zone]) then
                local complete = C_QuestLog.IsComplete(questID) == true
                local edge, edgeW = EDGE.Want(questID, complete, itemSize)
                if y == 0 then y = focusRise end
                local top = y
                -- 18: the collapse arrow's column at the row's right end (ARROW_COL).
                local l, h = AcquireLine("quest", questID, QuestTitle(questID), titleX, y,
                    math.max(TITLE_MIN_W, width - titleX - edgeW - hookW - 18))
                local first = used
                -- Alpha given: a pooled row keeps the alpha it last had, such
                -- as a finished objective's Dim Completed Objectives fade.
                local r, g, b = TitleRGB(questID, complete)
                l.text:SetTextColor(r, g, b, 1)
                if rowHooks[1] then RunRowHooks(l, questID) end
                if icons then
                    ShowFocusButton(l, questID, complete, focusSize, EDGE.Type(questID, complete))
                elseif l.focus then
                    l.focus:Hide()
                end
                EDGE.SetLine(edge, l)
                y = y + h + 2
                local shut
                if complete and collapseDone then
                    shut = not doneOpen[questID]
                else
                    shut = collapsed[questID]
                end
                l.shut = shut and true or false  -- the arrow's direction (QuestArrow)
                -- The button sits right of the title, which the arrow's 18 has narrowed:
                -- lines beside it stop that much shorter too.
                itemBottom, itemCut = edge and top + itemSize or 0, edge and edgeW + 18 or 0
                local u0, y0 = used, y
                if not shut then y = AddObjectives(questID, y, width, objX) end
                -- The objective block for Relaxed Animations' objective fold.
                if M then l.objN, l.objD = used - u0, y - y0 end
                y = AddTimer(questID, y, width, objX)
                itemBottom = 0
                if edge then y = math.max(y, top + itemSize + 2) end
                SpanRows(first, titleX, width, y)
                y = y + (Cfg("customQuestSpacing") or 4)
            end
        end
        -- The header's fold rolls up only while nothing follows the quests (FoldAsk).
        frame.questEnd = used
        -- Retail's other sections (none on WoW Forever), in Blizzard's order:
        -- the tracked kinds before the recipes, the area's bonus objectives
        -- after them.
        y = EQT.AddSections(y, width, titleX, objX, collapsed, false, focusRise)
        y = AddRecipes(y, width, titleX, objX, collapsed, zr, zg, zb, focusRise)
        y = EQT.AddSections(y, width, titleX, objX, collapsed, true, focusRise)
    end
    -- A fold rolling up over the rows dropped here keeps them until its end.
    if not (M and KeepRows()) then for i = used + 1, #lines do lines[i]:Hide() end end
    -- Rows no quest or recipe spanned this render (zone headers, a reused row)
    -- take plain insets again; a section header's reach to the end of its sign.
    for i = 1, used do
        local l = lines[i]
        if not l.spanned then SetInsets(l, 0, l.kind == "zone" and l.signOut and -l.signOut or 0, 0) end
    end

    -- Retail: the quests its log lists, counted by the snapshot (EQT.logListed).
    local _, numQuests = C_QuestLog.GetNumQuestLogEntries()
    header.count:SetText((EQT.logListed or numQuests or 0) .. "/" .. C_QuestLog.GetMaxNumQuestsCanAccept())
    header.toggle:SetText(collapsed.all and "+" or "-")
    -- The sign's fixed box, once its font gives a width (FitToggle).
    if not header.toggleFit then header.fitToggle() end
    SyncFilterToggle()

    contentH = y
    child:SetHeight(math.max(y, 1))
    local h = EQT.CustomListHeight(y)
    viewH = math.max(h - HEADER_H - frame.hdrX - frame.listGap - PAD, 0)
    -- A quest opened by the player glides its objectives in (objective folds
    -- above), and a fold glides the height there (folds above).
    if EQT.objFold.ask then EQT.ObjFoldOpen() end
    if not (M and FoldHeight(h)) then frame:SetHeight(h) end
    -- An Unlock Mode link places the tracker by its centre, from its height:
    -- back onto it in the render that changed the height, as Unlock Mode's own
    -- resize notice is throttled and can skip the last change of a burst (a
    -- quest in a new zone arrives over several renders). While a fold glides,
    -- its end does it (FoldDone).
    if h ~= frame.renderH and not (M and M.Folding(frame)) then
        frame.renderH = h
        if not EllesmereUI._unlockActive then EllesmereUI.ReapplyOwnAnchor(UNLOCK_KEY) end
        -- A Corner Radius whose drawn radius the new height changes fits again.
        EQT.RefitChrome(frame.bgHolder)
    end
    UpdateThumb()
    Ring.Prey.End()
    -- Item cooldowns are heard only while a quest item button is wanted.
    if EDGE.AnyItem() ~= cdRegistered then
        cdRegistered = not cdRegistered
        if cdRegistered then evt:RegisterEvent("BAG_UPDATE_COOLDOWN") else evt:UnregisterEvent("BAG_UPDATE_COOLDOWN") end
    end
    EQT.GoldEnd()
    SyncItems()
    ArmTick(GetTime())
    -- Unlock Mode keeps it shown, so the mover stays visible; so does the
    -- header's filter button, when the filters emptied the list.
    local nowEmpty = order[1] == nil and not EllesmereUI._unlockActive
        and not (filterEmptied and Cfg("filterHeaderToggle") == true)
        and C_TradeSkillUI.GetRecipesTracked(false)[1] == nil
        and C_TradeSkillUI.GetRecipesTracked(true)[1] == nil
        and not EQT.SectionsAny()
    if nowEmpty ~= empty then
        empty = nowEmpty
        UpdateVisibility()
    end
    SyncQuestCard()
    EQT.HeaderDockEnd()
end

-- A fold's end. A fold of the tracker (host) glided to the state its render
-- laid out before the glide, so that state stands: the rows a roll-up kept go,
-- and an Unlock Mode link and a rounded background follow the height reached.
-- No second render there: the whole list built again as the glide ended was a
-- hitch at the end of every fold (website bug #587). With no host (a quest's
-- objectives folded shut, whose render waited for its glide) the render runs.
FoldDone = function(host)
    if not host then
        frame.renderH = nil
        Render()
        return
    end
    -- The rows past the last render's layout belong to the fold that ended (a
    -- fold asked meanwhile keeps its own in its queued render).
    for i = used + 1, #lines do lines[i]:Hide() end
    frame.renderH = EQT.CustomListHeight(contentH)
    if not EllesmereUI._unlockActive then EllesmereUI.ReapplyOwnAnchor(UNLOCK_KEY) end
    EQT.RefitChrome(frame.bgHolder)
    UpdateThumb()
end

function Queue()
    if pending then return end
    pending = true
    C_Timer.After(0, Render)
end

-- The quests listed, for the Quest Item Hotkey (_QoL.lua). A render keeps them
-- current; with one skipped (hidden) or due they are gathered here.
function EQT.CustomQuests()
    if stale or pending then BuildList() end
    return order
end

-- Options / profile entry point. A Distance sort re-sorts when the player
-- stops moving.
function EQT.RefreshCustom()
    if EQT.SortUses("distance") then
        evt:RegisterEvent("PLAYER_STOPPED_MOVING")
    else
        evt:UnregisterEvent("PLAYER_STOPPED_MOVING")
    end
    Queue()
end

-- Public: fn(slot, questID, titleFontString) runs for each quest title row on
-- every render. width (0-64, default 0) is kept free right of the title.
local HOOK_MAX_W = 64
function EllesmereUI.RegisterQuestTrackerRow(id, fn, width)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false end
    for _, h in ipairs(rowHooks) do
        if h.id == id then return false end
    end
    width = Clamp(math.floor(tonumber(width) or 0), 0, HOOK_MAX_W)
    rowHooks[#rowHooks + 1] = { id = id, fn = fn, width = width, x = hookW }
    hookW = hookW + width
    Queue()
    return true
end

-- Public: re-render the tracker, for a hook whose own state changed.
EllesmereUI.RefreshQuestTrackerRows = Queue

-------------------------------------------------------------------------------
-- Interaction. Nothing here touches Blizzard's tracker, the watch list, the
-- super-track or the world map (opening it from addon code taints its pins:
-- SetPassThroughButtons blocked in combat, tested 2026-10-17). Untrack is our
-- list's own; a modified click that untracks reaches Blizzard's own quest header
-- through the secure overlay below, whose code edits the watch list.
-------------------------------------------------------------------------------
local function Untrack(questID)
    -- Every quest is listed whatever its mark: one set here would drop the pin
    -- now and hide the quest once Show All Quests goes off.
    if Cfg("customShowAllQuests") then return end
    local db = CharDB()
    db.ctUntracked[questID] = true
    db.ctPinned[questID] = nil
    Queue()
end

local function TogglePin(questID)
    local pinned = CharDB().ctPinned
    pinned[questID] = not pinned[questID] or nil
    Queue()
end

-- The game abandons the quest marked for it, and marks the selected one: the
-- selection is put back each time, as Blizzard's quest log does.
local function Abandon(questID)
    local function Mark(id)
        C_QuestLog.SetSelectedQuest(id)
        C_QuestLog.SetAbandonQuest()
    end
    -- The items the game destroys with the quest are read off the marked one.
    local selected, marked = C_QuestLog.GetSelectedQuest(), C_QuestLog.GetAbandonQuest()
    Mark(questID)
    local names = {}
    for _, itemID in ipairs(C_QuestLog.GetAbandonQuestItems() or {}) do
        names[#names + 1] = C_Item.GetItemNameByID(itemID)
    end
    -- Blizzard's own question may be open for another quest: its Yes abandons
    -- the marked one, so that mark is put back too.
    if marked and marked ~= 0 then Mark(marked) end
    C_QuestLog.SetSelectedQuest(selected)
    local title = C_QuestLog.GetTitleForQuestID(questID) or ""
    EllesmereUI:ShowConfirmPopup({
        title       = ABANDON_QUEST,
        message     = names[1] and ABANDON_QUEST_CONFIRM_WITH_ITEMS:format(title, table.concat(names, ", "))
            or ABANDON_QUEST_CONFIRM:format(title),
        confirmText = ACCEPT,
        cancelText  = CANCEL,
        outsidePanel = true,
        onConfirm   = function()
            local current = C_QuestLog.GetSelectedQuest()
            Mark(questID)
            C_QuestLog.SetSelectedQuest(current)
            C_QuestLog.AbandonQuest()
        end,
    })
end

-- Focus: sets the super-track straight from our click, on both clients (the
-- skin of Blizzard's own tracker never does: from there it tainted the world
-- map's pins).
function ToggleFocus(questID)
    local cur = C_SuperTrack.GetSuperTrackedQuestID()
    C_SuperTrack.SetSuperTrackedQuestID(cur == questID and 0 or questID)
end

-- For the details window (Details.lua).
EQT.CustomQuestActions = { Focus = ToggleFocus, Untrack = Untrack, Abandon = Abandon }

local function Disabled() return true end
local MENU_OPTS = { fontKey = "questTracker" }

local QUEST_MODULES = { "QuestObjectiveTracker", "CampaignQuestObjectiveTracker" }

-- The header button of Blizzard's block for the quest, if it has one (its
-- muted tracker builds blocks only for the quests it lists).
local function BlizzardHeader(questID)
    for _, name in ipairs(QUEST_MODULES) do
        local module = _G[name]
        local block = module and module.GetExistingBlock and module:GetExistingBlock(questID)
        if block and block.HeaderButton then return block.HeaderButton end
    end
end
-- Quest Details' Open Quest Log icon clicks the same header (a field: the
-- main chunk is at the 200-local cap).
EQT.CustomQuestActions.Header = BlizzardHeader

-- The quest's title heads the menu as a disabled row.
local function ShowMenu(owner, questID)
    local items = { { text = C_QuestLog.GetTitleForQuestID(questID) or "", noLoc = true, isDisabled = Disabled } }
    local focused = C_SuperTrack.GetSuperTrackedQuestID() == questID
    items[#items + 1] = { text = focused and EllesmereUI.L("Unfocus") or SUPER_TRACK_QUEST, noLoc = true,
        onClick = function() ToggleFocus(questID) end }
    -- Open Quest Log: the row's click goes to Blizzard's own header for the
    -- quest (clickButton), whose left click opens the quest log at it, so no
    -- addon code opens the map (that taints its pins). Only for a quest
    -- Blizzard's tracker lists; greyed in combat (the click acts out of it).
    local header = BlizzardHeader(questID)
    if header then
        items[#items + 1] = { text = EllesmereUI.L("Open Quest Log"), noLoc = true,
            isDisabled = InCombatLockdown, clickButton = header }
    end
    items[#items + 1] = { noLoc = true,
        text = CharDB().ctPinned[questID] and EllesmereUI.L("Unpin") or EllesmereUI.L("Pin to Top"),
        onClick = function() TogglePin(questID) end }
    if not Cfg("customShowAllQuests") then
        items[#items + 1] = { text = OBJECTIVES_STOP_TRACKING, noLoc = true, onClick = function() Untrack(questID) end }
    end
    -- Sharing a quest is refused in combat (a blocked action from addon code): the entry
    -- is greyed there, and a click after combat began with the menu open does nothing.
    if IsInGroup() and C_QuestLog.IsPushableQuest(questID) then
        items[#items + 1] = { text = SHARE_QUEST, noLoc = true, isDisabled = InCombatLockdown, onClick = function()
            if InCombatLockdown() then return end
            QuestLogPushQuest(C_QuestLog.GetLogIndexForQuestID(questID))
        end }
    end
    items[#items + 1] = { text = ABANDON_QUEST_ABBREV, noLoc = true, onClick = function() Abandon(questID) end }
    -- Wowhead Quest Links: the entry Blizzard's tracker menu gets, after a divider
    -- as there (QuestLinks.lua).
    if EQT.WowheadQuestOK(questID) then
        items[#items + 1] = "---"
        items[#items + 1] = { text = EllesmereUI.L("Wowhead Link"), noLoc = true,
            onClick = function() EQT.ShowWowheadLink(questID) end }
    end
    EllesmereUI.ShowContextMenu(owner, items, MENU_OPTS)
end

-- line: the zone header or quest title clicked (nil: the tracker's header).
local function ToggleCollapsed(key, line)
    local collapsed = CharDB().ctCollapsed
    collapsed[key] = not collapsed[key] or nil
    -- A quest folding shut glides its objectives away first (its end renders).
    if M and EQT.FoldClick(line, collapsed[key] == true) then return end
    Queue()
end

function OnLineClick(self, button)
    if self.kind == "obj" then
        if self.head then OnLineClick(self.head, button) end
        return
    end
    local id = self.id
    if self.kind == "zone" then
        ToggleCollapsed("z:" .. id, self)
    elseif self.kind == "quest" then
        if button == "RightButton" then ShowMenu(self, id); return end
        if IsModifiedClick("CHATLINK") and ChatFrameUtil.TryInsertQuestLinkForQuestID(id) then return end
        if IsModifiedClick("QUESTWATCHTOGGLE") then Untrack(id); return end
        -- A click does what Quest Click Behavior says (customQuestClick; the
        -- old Quest Click's key is never read): Open Quest Details (in combat
        -- too), or Open Quest Log, the overlay's own click on Blizzard's
        -- header (which also completes a finished auto-complete quest under
        -- either), which reaches here only in combat or for a quest Blizzard's
        -- tracker has no block for (then shown in our details window, out of
        -- combat). A click with a modifier held folds the quest, as the title's
        -- arrow does. Unset reads as Open Quest Log, the default (as the
        -- options row reads it).
        if not IsModifierKeyDown() then
            if Cfg("customQuestClick") == "details" or not InCombatLockdown() then
                EQT.ShowQuestDetails(id)
            end
            return
        end
        CollapseQuest(self)
    end
end

-- Folds a quest or opens it again (a modified quest click and the title's
-- arrow): a completed quest under Collapse Completed Quests by its own open
-- set, any other by the collapsed set.
function CollapseQuest(line)
    local id = line.id
    if Cfg("customCollapseCompleted") and C_QuestLog.IsComplete(id) then
        local open = CharDB().ctDoneOpen
        open[id] = not open[id] or nil
        if M and EQT.FoldClick(line, not open[id]) then return end
        Queue()
    else
        ToggleCollapsed(id, line)
    end
end

-- The collapse arrow at the right end of a quest's title row (x: that end,
-- from the title's left), in a column of its own (ARROW_COL, the title that
-- much narrower). It folds the quest (a plain quest click opens Quest
-- Details): the quest overlay stops short of that column (ShowOverlay), so
-- the arrow, a child of its row, takes its own click (a higher frame level alone did not: the owner
-- found it unclickable under the overlay, which sits in another frame tree);
-- its hover is the quest's (the card and the overlay). It points down while
-- the quest is open and right while it is folded (l.shut, set by Render).
-- Built once per row; a row that shows no quest hides it (AcquireLine).
local ARROW_SIZE = 14
local ARROW_COL = ARROW_SIZE + 4   -- Render's title width and item cut take the same 18
local function ArrowClick(self) CollapseQuest(self.line) end
local function ArrowEnter(self) self:SetAlpha(0.9); OnLineEnter(self.line) end
local function ArrowLeave(self) self:SetAlpha(0.45); OnLineLeave(self.line) end
function QuestArrow(l, x)
    local a = l.arrow
    if not a then
        a = CreateFrame("Button", nil, l)
        a:SetSize(ARROW_COL, ARROW_COL)
        a.tex = a:CreateTexture(nil, "OVERLAY")
        a.tex:SetPoint("CENTER")
        a.tex:SetSize(ARROW_SIZE, ARROW_SIZE)
        a.tex:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-down3.png")
        a:SetAlpha(0.45)
        a:RegisterForClicks("LeftButtonUp")
        a:SetScript("OnClick", ArrowClick)
        a:SetScript("OnEnter", ArrowEnter)
        a:SetScript("OnLeave", ArrowLeave)
        a.line = l
        l.arrow = a
    end
    -- Centred on the title's first line.
    local size = Cfg("titleFontSize") or 12
    if a.lastX ~= x or a.lastSize ~= size then
        a.lastX, a.lastSize = x, size
        a:ClearAllPoints()
        a:SetPoint("TOPRIGHT", l, "TOPLEFT", x, math.floor((ARROW_COL - size) / 2))
    end
    -- Relaxed Animations (Collapse & Expand): the arrow turns when the quest it
    -- already shows on screen folds or opens; another quest on the pooled row,
    -- or a hidden one, lands at once (a turn still running settles first).
    local shut = l.shut == true
    local id = l.id
    if a.lastShut ~= shut or a.lastId ~= id then
        local to = shut and math.pi / 2 or 0
        local turn = M and a.lastId == id and a.lastShut ~= nil and a:IsVisible()
        if not (turn and M.Turn(a.tex, a.lastShut and math.pi / 2 or 0, to)) then
            if M then M.Settle(a.tex) end
            a.tex:SetRotation(to)
        end
        a.lastShut, a.lastId = shut, id
    end
    a:Show()
end

-------------------------------------------------------------------------------
-- Blizzard header overlay. One secure button over the hovered quest line clicks
-- the quest's block in Blizzard's muted tracker, so Blizzard's own header click
-- does what addon code cannot do cleanly: the untrack modifier (QUESTWATCHTOGGLE,
-- Shift by default) untracks the quest in the game's own watch list, so the
-- quest log follows (or, with the chat box open, puts its link in chat); under
-- Quest Click Behavior's Open Quest Log a plain left click goes to the header
-- too, which opens the quest log at the quest, and on a finished auto-complete
-- quest it always does, which completes it. Any other click goes to PostClick,
-- our own line click (a plain one opens Quest Details). Over a tracked recipe
-- it takes every left and right click to the recipe's block, whose own code
-- opens the recipe, untracks it, links it or opens its menu. Only for a quest or recipe Blizzard's tracker lists; placed by
-- screen position like the item buttons; out of combat only: it hides when
-- combat starts, and a click then takes our own path (none for a recipe).
-- Quest Details is our own window (Details.lua).
-------------------------------------------------------------------------------
-- The untrack modifier as a secure attribute prefix (a single-modifier binding)
local UNTRACK_PREFIX = { SHIFT = "shift-", CTRL = "ctrl-", ALT = "alt-" }
local overlay

-- The header button of Blizzard's block for a tracked recipe (id: negative
-- for a recraft, as Blizzard keys its blocks), if it has one.
local function RecipeHeader(id)
    local module = _G.ProfessionsRecipeTracker
    local block = module and module.GetExistingBlock and module:GetExistingBlock(id)
    return block and block.HeaderButton
end

local function Overlay()
    if overlay then return overlay end
    overlay = CreateFrame("Button", nil, itemLayer, "SecureActionButtonTemplate")
    overlay:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    -- The clicks set per line (ShowOverlay) go to Blizzard's header; the rest
    -- go to PostClick, our own line click.
    overlay:SetAttribute("useOnKeyDown", false)
    -- The line's click target in Blizzard's muted tracker: a recipe's block,
    -- another kind's (EQT.KindHeader, retail) or the quest's. Nil for none,
    -- and for one the game restricts (EQT.HeaderOpen, retail).
    overlay.Resolve = function(l)
        local header
        if l.kind == "recipe" then
            header = RecipeHeader(l.id)
        elseif l.kind ~= "quest" then
            header = EQT.KindHeader(l.kind, l.id)
        else
            header = BlizzardHeader(l.id)
        end
        if header and EQT.HeaderOpen(header) then return header end
    end
    -- The clicks that go to the header (nil: none). A recipe (retail: any
    -- other kind's row too): every left and right click. A quest: the untrack
    -- modifier, and the plain left click under Quest Click Behavior's Open
    -- Quest Log (Blizzard's header click opens the quest log at the quest;
    -- otherwise a plain left click is our own, Quest Details) or on a quest
    -- that click completes. Unset reads as Open Quest Log, the default.
    overlay.Arm = function(l, header)
        local recipe = l.kind ~= "quest"
        local done = not recipe and EQT.CompletesOnClick(l.id)
        local plain = header and (recipe or done or Cfg("customQuestClick") ~= "details")
        overlay:SetAttribute("type1", plain and "click" or nil)
        overlay:SetAttribute("clickbutton1", plain and header or nil)
        local untrack = UNTRACK_PREFIX[GetModifiedClick("QUESTWATCHTOGGLE") or ""]
        for _, prefix in pairs(UNTRACK_PREFIX) do
            local on = header and (recipe or prefix == untrack)
            overlay:SetAttribute(prefix .. "type1", on and "click" or nil)
            overlay:SetAttribute(prefix .. "clickbutton1", on and header or nil)
        end
        local right = header and recipe
        overlay:SetAttribute("type2", right and "click" or nil)
        overlay:SetAttribute("clickbutton2", right and header or nil)
        overlay.header, overlay.done = header, done
    end
    -- Blizzard pools its blocks, and a render may have given the row another
    -- entry since the hover, or the quest is finished by now: the click's
    -- target is read again at the click.
    overlay:SetScript("PreClick", function(self)
        if InCombatLockdown() then return end
        local l = self.line
        local header = l:IsVisible() and l.kind ~= "obj" and l.kind ~= "zone" and self.Resolve(l) or nil
        if header ~= self.header or l.kind == "quest" and EQT.CompletesOnClick(l.id) ~= self.done then self.Arm(l, header) end
    end)
    overlay:SetScript("PostClick", function(self, button)
        -- A recipe (retail: any other kind's row too): Blizzard's block took the click.
        if self.line.kind ~= "quest" then return end
        if button == "LeftButton" then
            local prefix = SecureButton_GetModifierPrefix(self)
            if self:GetAttribute(prefix .. "type1") == "click" then
                -- Blizzard's header took it. A quest it untracked also leaves our
                -- list for good, or zone auto-track would list it again.
                if prefix ~= "" and not C_QuestLog.GetQuestWatchType(self.line.id) then
                    Untrack(self.line.id)
                end
                return
            end
        end
        OnLineClick(self.line, button)
    end)
    overlay:SetScript("OnEnter", function(self) OnLineEnter(self.line) end)
    overlay:SetScript("OnLeave", function()
        OnLineLeave()
        HideOverlay()
    end)
    return overlay
end

function HideOverlay()
    if overlay and not InCombatLockdown() then overlay:Hide() end
end

-- Covers the quest's rows (title to last objective) inside the scroll view.
local function ShowOverlay(l)
    if InCombatLockdown() then return end
    local o = Overlay()
    local header = o.Resolve(l)
    if not header then return end
    -- The quest's whole area (SpanRows), short of the row hooks right of the title.
    local spanH = l.spanH or l:GetHeight()
    local top, bottom = math.min(l:GetTop(), scroll:GetTop()), math.max(l:GetTop() - spanH, scroll:GetBottom())
    if top <= bottom then return end
    local s = l:GetEffectiveScale() / o:GetEffectiveScale()
    o:ClearAllPoints()
    o:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l:GetLeft() * s, top * s)
    -- A quest's overlay also stops short of its collapse arrow's column (QuestArrow).
    local arrowW = l.kind == "quest" and ARROW_COL or 0
    o:SetSize(math.max((l.spanW or l:GetWidth()) - hookW - arrowW, l:GetWidth()) * s, (top - bottom) * s)
    o.Arm(l, header)
    o.line = l
    o:Show()
end

function OnLineEnter(self)
    -- A row a render released (the overlay, a secure button, can outlive it
    -- in combat) shows nothing.
    if not self:IsVisible() then return end
    if self.kind == "obj" then
        if self.head then OnLineEnter(self.head) else UpdateHover() end
        return
    end
    UpdateHover()
    if self.kind == "zone" then return end
    ShowOverlay(self)
    -- A recipe (retail: a kind with no quest behind it too): only the overlay
    -- that takes its clicks to Blizzard's block.
    if not EQT.cardKinds[self.kind] or self.id < 0 then return end
    -- Our quest card (EllesmereUIQuestTracker_Details.lua), beside the tracker;
    -- none while the cursor is on a quest item button, whose own tooltip shows
    -- (Quest Details closing re-hovers the quest under the cursor).
    local focus = GetMouseFoci()[1]
    if focus and not focus:IsForbidden() and focus.questItem then return end
    EQT.ShowQuestCard(self, self.id)
end

-- True while the cursor is inside a quest's rows: SpanRows' block, from its
-- title to its last row and across to the row's right end (its arrow too),
-- AND the frame under it is the tracker's own (a row, its arrow or hook slot,
-- the quest overlay or an item button on itemLayer). The rect alone counts a
-- window drawn over the tracker (the bags) as inside, and a pointer moved
-- onto such a window sends the rows no further leave, so the card stayed on
-- screen. Read in a leave, the focus is already the frame the pointer went to.
local function InQuestBlock(head)
    if not (EQT.cardKinds[head.kind] and head.spanW and head:IsShown()
        and head:IsMouseOver(0, head:GetHeight() - head.spanH, 0, head.spanW - head:GetWidth())) then
        return false
    end
    local focus = GetMouseFoci()[1]
    while focus do
        if focus:IsForbidden() then return false end
        if focus == frame or focus == itemLayer then return true end
        focus = focus:GetParent()
    end
    return false
end

-- self: the row left (the arrow passes its row); nil from the overlay's own
-- leave, which stands for the quest it covers.
function OnLineLeave(self)
    UpdateHover()
    -- Still inside the quest's rows (the overlay coming up under the cursor, a
    -- move between its rows, onto or off its arrow): the next enter shows the
    -- same card, so it stays. Hidden and shown in one frame, its fade-in would
    -- start over there, and the game holds a fade started over like that at
    -- its start alpha until its end (the card popped in instead of fading in).
    local head = self and (self.head or self) or (overlay and overlay.line)
    if head and InQuestBlock(head) then return end
    EQT.HideQuestCard()
end

-- After a render: the card's row still shows a quest under the cursor, the
-- card stays (filled again for a quest that took the row over); a row
-- released, folded away, given another kind or left behind takes it down.
-- Nothing while no card is up.
function SyncQuestCard()
    local owner, quest, beside = EQT.QuestCardOwner()
    -- a card beside another frame (the map's quest log) is not the tracker's
    if not owner or beside then return end
    if frame:IsVisible() and owner:IsVisible() and EQT.cardKinds[owner.kind] and InQuestBlock(owner) then
        if owner.id ~= quest then EQT.ShowQuestCard(owner, owner.id) end
        return
    end
    EQT.HideQuestCard()
end

-- Quest Details closed (its OnHide): the quest still under the cursor is
-- hovered again, so its card comes back as a fresh hover would show it (owner
-- 2026-11-27). Nothing while the tracker is not on screen.
function EQT.ShowHoveredQuestCard()
    if not (frame and frame:IsVisible()) then return end
    for i = 1, used do
        local l = lines[i]
        if InQuestBlock(l) then
            OnLineEnter(l)
            return
        end
    end
end

-------------------------------------------------------------------------------
-- Frame
-------------------------------------------------------------------------------
local function ApplyBackground()
    if not frame then return end
    local c = EQT.DB()
    -- Flat, or with its Gradient (bgGradientEnabled / Dir / Color, off by
    -- default) from the background color to the gradient's, both at the
    -- background's opacity.
    local a, gc = c.bgAlpha or 0.5, c.bgGradientColor
    EllesmereUI.Gradient.Solid(frame.bg,
        c.bgGradientEnabled and (c.bgGradientDir == "VERTICAL" and "VERTICAL" or "HORIZONTAL") or nil,
        c.bgR or 0, c.bgG or 0, c.bgB or 0, a, gc and gc.r or 0.20, gc and gc.g or 0.20, gc and gc.b or 0.80, a)
    -- The line's color at the Header Line's Opacity (its cog).
    local lr, lg, lb = EQT.GetLineRGB()
    frame.topLine:SetColorTexture(lr, lg, lb, EQT.GetLineAlpha())
    -- Header Line: along the top edge, or with Below Header (topLinePos
    -- "below", this tracker only) on the header's last pixel row, under its
    -- Quests text, inside the frame even while the list is folded shut. The
    -- list clips frame.listGap (2) under that row, so scrolled text never
    -- meets the line. With the line shown there the header is 4 taller
    -- (frame.hdrX; owner 2026-11-29: it looked cramped over its line), its
    -- text and sign centred in it, the line on its new last row, the rows 4
    -- lower and the clip 6; the heights follow in the render it queues.
    local below = c.topLinePos == "below"
    local extra = (below and c.showTopLine ~= false) and 4 or 0
    if frame.topLineBelow ~= below or frame.hdrX ~= extra then
        frame.topLineBelow = below
        local ly = below and 1 - HEADER_H - extra or 0
        -- Below Header hangs from the tracker itself, the line along the top
        -- edge from the background, which on retail may reach higher (over
        -- Blizzard's kept frames).
        local on = below and frame or frame.bgHolder
        frame.topLine:ClearAllPoints()
        frame.topLine:SetPoint("TOPLEFT", on, "TOPLEFT", 0, ly)
        frame.topLine:SetPoint("TOPRIGHT", on, "TOPRIGHT", 0, ly)
        if frame.hdrX ~= extra then
            frame.hdrX = extra
            -- 2 clear under Below Header's line: scrolled text met it after pixel rounding.
            frame.listGap = extra > 0 and 2 or 0
            header:SetHeight(HEADER_H + extra)
            scroll:SetPoint("TOPLEFT", PAD, -(HEADER_H + extra + frame.listGap))
            Queue()
        end
    end
    -- Its border and Corner Radius on the holder, so both fade with the
    -- background (off by default: EQT.ApplyChrome).
    EQT.ApplyChrome(frame.bgHolder, frame.bg, frame.topLine)
    ShowBackground(true)
    local hr, hg, hb = EQT.GetHeaderRGB()
    header.text:SetTextColor(hr, hg, hb)
    header.toggle:SetTextColor(hr, hg, hb)
    TintFilterToggle()
    EQT.KeptLook()
end

-- The minimize sign keeps one box for "-" and "+" (the wider), centred on
-- where the "-" stands, so the count and the filter button beside it never
-- move when it turns (owner 2026-11-27); the "-" state is laid out exactly as
-- with no box. Measured after every font change (RefreshFonts); a font not
-- ready yet (no width) is measured again by the next render (header.fitToggle).
local function FitToggle()
    local t = header.toggle
    local w, shift, wm = SignBox(t)
    if not w then return end
    t:SetWidth(w)
    t:SetJustifyH("CENTER")
    t:ClearAllPoints()
    t:SetPoint("RIGHT", header, "RIGHT", -PAD - 2 + shift, 1)
    header.count:ClearAllPoints()
    header.count:SetPoint("RIGHT", t, "LEFT", w - wm - shift - 6, -1)
    header.toggleFit = true
end

local function RefreshFonts()
    if not frame then return end
    fontGen = fontGen + 1
    local size = Cfg("headerFontSize") or 13
    StyleText(header.text, size)
    StyleText(header.toggle, size)
    StyleText(header.count, Cfg("objectiveFontSize") or 10)
    header.text:SetText(TRACKER_HEADER_QUESTS)
    header.toggleFit = nil
    FitToggle()
    EQT.KeptLook()
    Queue()
end

local function SavedPos()
    local p = Cfg("customPos")
    return p and p.point and p or { point = "TOPRIGHT", relPoint = "TOPRIGHT", x = -80, y = -280 }
end

-- Anchor fractions per point, for re-anchoring a saved position by the edge
-- the tracker keeps in place.
local HX = { LEFT = 0, CENTER = 0.5, RIGHT = 1, TOP = 0.5, BOTTOM = 0.5,
             TOPLEFT = 0, TOPRIGHT = 1, BOTTOMLEFT = 0, BOTTOMRIGHT = 1 }
local VY = { TOP = 1, CENTER = 0.5, BOTTOM = 0, LEFT = 0.5, RIGHT = 0.5,
             TOPLEFT = 1, TOPRIGHT = 1, BOTTOMLEFT = 0, BOTTOMRIGHT = 0 }
-- The same horizontal point on the other vertical edge.
local OTHER_EDGE = { TOPLEFT = "BOTTOMLEFT", TOP = "BOTTOM", TOPRIGHT = "BOTTOMRIGHT",
                     BOTTOMLEFT = "TOPLEFT", BOTTOM = "TOP", BOTTOMRIGHT = "TOPRIGHT" }

-- Grow Direction: the tracker keeps its top edge and grows down, or keeps its
-- bottom edge and grows up.
local function GrowsUp() return Cfg("customGrowUp") == true end

-- Same spot, anchored by the edge the tracker keeps, so a height change grows
-- away from it. A spot on the other edge is that edge of the same area (the
-- width by the max height): both directions fill one box, from opposite
-- ends. Unlock Mode hands back CENTER points; the current size places the edge.
local function Anchored(p)
    local point, rel = p.point, p.relPoint or p.point
    local up = GrowsUp()
    local vy = VY[point]
    if vy == (up and 0 or 1) or not (HX[point] and HX[rel]) then return p end
    if OTHER_EDGE[point] then
        local maxH = Cfg("customMaxHeight") or DEF_HEIGHT
        return { point = OTHER_EDGE[point], relPoint = rel,
                 x = p.x or 0, y = (p.y or 0) + (up and -maxH or maxH) }
    end
    if not frame then return p end
    local px = UIParent:GetWidth() * HX[rel] + (p.x or 0)
    local py = UIParent:GetHeight() * VY[rel] + (p.y or 0)
    local left = px - frame:GetWidth() * HX[point]
    if up then
        return { point = "BOTTOMLEFT", relPoint = "BOTTOMLEFT", x = left, y = py - frame:GetHeight() * vy }
    end
    return { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = left, y = py + frame:GetHeight() * (1 - vy) }
end

-- The saved spot by the edge the tracker keeps: what Unlock Mode reads and
-- places it by at login.
local function GrowSpot() return Anchored(SavedPos()) end

local function Place()
    -- On a preset Edit Mode layout retail's list stands where Blizzard's
    -- tracker is (_Kept.lua), its saved spot and link set aside.
    local p = EQT.FollowSpot() or GrowSpot()
    frame:ClearAllPoints()
    -- keptPush: how far retail's kept Blizzard frames reach into the list's
    -- area (0 elsewhere); a tracker that grows down starts under them.
    frame:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, (p.y or 0) - (GrowsUp() and 0 or frame.keptPush))
    -- Linked to another element in Unlock Mode: back onto that link (which
    -- takes the move under retail's kept frames itself, _Kept.lua).
    if not EQT.Following() then EllesmereUI.ReapplyOwnAnchor(UNLOCK_KEY) end
    SyncItems()
end

-------------------------------------------------------------------------------
-- Starting place. With no spot saved, the tracker takes the place and size of
-- Blizzard's tracker, which it replaces (muted, but still placed by Edit
-- Mode), so turning it on does not move the quest list. Under the EllesmereUI
-- look that tracker's background ran from 6 left of it (19 with Blizzard's
-- quest icons shown) to 11 right of it, and began under the master header
-- while that header was hidden; a stock style showed the tracker's own box.
-------------------------------------------------------------------------------
local SKIN_LEFT, SKIN_LEFT_ICONS, SKIN_RIGHT = 6, 19, 11
local SEED_TRIES = 10    -- then the fallback spot stands until the next login
local seedWait = false   -- a spot is still to be taken from Blizzard's tracker
local seedTries, seedQueued = 0, false
local worldReady = false -- the first PLAYER_ENTERING_WORLD has come

-- Blizzard's tracker stands where it will stay: the world has loaded (at
-- login the right-side frames are still settling before that) and Edit Mode
-- has placed its systems.
local function BlizzardPlaced()
    local otf = _G.ObjectiveTrackerFrame
    return worldReady and otf ~= nil and (not otf.IsInitialized or otf:IsInitialized())
end

-- Left, top, width and height of that panel in UIParent units; nothing until
-- Edit Mode has placed Blizzard's tracker, or while its rect cannot be read.
local function BlizzardPanel()
    if not BlizzardPlaced() then return end
    local otf = _G.ObjectiveTrackerFrame
    local left, top, w, h = otf:GetLeft(), otf:GetTop(), otf:GetWidth(), otf:GetHeight()
    local scale, ui = otf:GetEffectiveScale(), UIParent:GetEffectiveScale()
    if not (left and top and w and h and scale and ui) then return end
    if IsSecret(left) or IsSecret(top) or IsSecret(w) or IsSecret(h) or IsSecret(scale) then return end
    if w < 1 or h < 1 or ui <= 0 then return end
    local s = scale / ui
    if EQT.Blizz() then return left * s, top * s, w * s, h * s end
    local padLeft = Cfg("showQuestIcons") and SKIN_LEFT_ICONS or SKIN_LEFT
    local panelTop = top
    local header = otf.HeaderMenu or otf.Header
    if header and EQT.ShouldHideMasterHeader() then
        local bottom = header:GetBottom()
        if bottom and not IsSecret(bottom) and bottom < top then panelTop = bottom end
    end
    return (left - padLeft) * s, panelTop * s, (w + padLeft + SKIN_RIGHT) * s, (h - (top - panelTop)) * s
end
EQT.BlizzardPanel = BlizzardPanel  -- the spot retail's list follows on a preset layout (_Kept.lua)

-- Takes the spot from Blizzard's tracker, and its width and height while ours
-- are still the ones a new profile starts on. False while it has no place.
local function TakeBlizzardSpot()
    local left, top, w, h = BlizzardPanel()
    if not left then return false end
    left = EQT.DockedLeft() or left
    local c = EQT.DB()
    if (c.customWidth or DEF_WIDTH) == DEF_WIDTH then
        c.customWidth = Clamp(math.floor(w + 0.5), WIDTH_MIN, WIDTH_MAX)
    end
    if (c.customMaxHeight or DEF_HEIGHT) == DEF_HEIGHT then
        c.customMaxHeight = Clamp(math.floor(h + 0.5), HEIGHT_MIN, HEIGHT_MAX)
    end
    -- The panel's top edge; growing up, the bottom edge of the same area.
    c.customPos = Anchored({ point = "TOPLEFT", relPoint = "BOTTOMLEFT",
                             x = math.floor(left + 0.5), y = math.floor(top + 0.5) })
    return true
end
EQT.TakeBlizzardSpot = TakeBlizzardSpot  -- Compare Profiles, on its copy (S.login, EUI_Profiles_Compare.lua)

-- The profile's spot and width, the spot taken from Blizzard's tracker first
-- when the profile has none. Until that tracker is placed (it is not yet at
-- login) the frame sits at the fallback spot; Edit Mode's layout event, heard
-- only while a spot is still to be taken, moves it once (SeedSoon).
local function ApplySpot()
    local wait = Cfg("customPos") == nil and not TakeBlizzardSpot()
    if wait ~= seedWait then
        seedWait = wait
        if wait then
            seedTries = 0
            evt:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
        else
            evt:UnregisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
        end
    end
    frame:SetWidth(EQT.ListWidth())
    if EllesmereUI._unlockActive then
        frame:SetHeight(EQT.FollowMaxH() or Cfg("customMaxHeight") or DEF_HEIGHT)
    else
        Place()
    end
    -- Retail measures again how far Blizzard's kept frames reach into the area.
    EQT.KeptDirty()
    Queue()
end

-- Edit Mode has placed its systems, or the world or the quest log has loaded:
-- one more try a frame later, once every handler of that event has run. A
-- placed tracker whose rect still cannot be read stops the tries after a
-- few; the fallback spot then stands until the next login.
local function SeedSoon()
    if not seedWait or seedQueued then return end
    seedQueued = true
    C_Timer.After(0, function()
        seedQueued = false
        if not seedWait then return end
        ApplySpot()
        if seedWait and BlizzardPlaced() then
            seedTries = seedTries + 1
            if seedTries >= SEED_TRIES then
                seedWait = false
                evt:UnregisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
            end
        end
    end)
end

local function BuildFrame()
    frame = CreateFrame("Frame", "EUI_CustomQuestTracker", UIParent)
    frame:SetFrameStrata("LOW")
    frame:SetWidth(Cfg("customWidth") or DEF_WIDTH)
    frame:SetHeight(HEADER_H)
    frame.hdrX = 0   -- what the header has over HEADER_H (ApplyBackground)
    frame.listGap = 0  -- space between the header and the list's clip (ApplyBackground)
    frame.keptPush = 0  -- what retail's kept Blizzard frames take from the list's area (Place)
    -- Always on screen (owner 2026-11-29): the saved forceOnScreen is Blizzard's
    -- tracker's alone.
    frame:SetClampedToScreen(true)
    frame:SetScript("OnShow", function()
        itemLayer:SetAlpha(frame:GetAlpha())
        -- A fold asked for before the hide skipped its render: the render made
        -- up here is no fold (it would glide a height no click asked for).
        if stale then foldAsk, rollUp = false, false; Render() else SyncItems() end
    end)
    -- Alpha first: in combat the hide itself waits for combat to end.
    frame:SetScript("OnHide", function()
        itemLayer:SetAlpha(0); SyncItems(); HideOverlay()
        -- The card goes with the tracker (emptied, or hidden by a visibility
        -- rule); one beside another frame (the map's quest log) stays.
        if not select(3, EQT.QuestCardOwner()) then EQT.HideQuestCard() end
    end)
    -- Item buttons sit outside our frame: they follow its alpha (mouseover fade).
    itemLayer = CreateFrame("Frame", nil, UIParent)
    itemLayer:SetFrameStrata("LOW")
    itemLayer:SetFrameLevel(frame:GetFrameLevel() + 20)
    EQT.CustomItemLayer = itemLayer   -- read only by Click to Edit Anything (the tracker's own layer)
    hooksecurefunc(frame, "SetAlpha", function(_, a) itemLayer:SetAlpha(a) end)
    -- Hover modes only: motion (no clicks) so hover sees the cursor over gaps.
    frame:SetMouseClickEnabled(false)
    frame:SetScript("OnEnter", UpdateHover)
    frame:SetScript("OnLeave", UpdateHover)
    local holder = CreateFrame("Frame", nil, frame)
    holder:SetAllPoints()
    holder:SetFrameLevel(frame:GetFrameLevel())
    holder.fade = holder:CreateAnimationGroup()
    holder.fade:SetToFinalAlpha(true)
    holder.anim = holder.fade:CreateAnimation("Alpha")
    frame.bgHolder = holder
    frame.bg = holder:CreateTexture(nil, "BACKGROUND")
    frame.bg:SetAllPoints()
    frame.topLine = holder:CreateTexture(nil, "BORDER")
    frame.topLine:SetPoint("TOPLEFT")
    frame.topLine:SetPoint("TOPRIGHT")
    frame.topLine:SetHeight(1)

    header = CreateFrame("Button", nil, frame)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    header:SetHeight(HEADER_H)
    header.text = header:CreateFontString(nil, "OVERLAY")
    header.text:SetPoint("LEFT", PAD, 0)
    header.toggle = header:CreateFontString(nil, "OVERLAY")
    -- The minimize sign sits 2 left and 1 up of the header's edge (owner
    -- 2026-11-27); the count keeps its own place beside it. FitToggle (below,
    -- at every font change) gives the sign its fixed box.
    header.toggle:SetPoint("RIGHT", -PAD - 2, 1)
    header.count = header:CreateFontString(nil, "OVERLAY")
    header.count:SetPoint("RIGHT", header.toggle, "LEFT", -6, -1)
    header.fitToggle = FitToggle
    header.count:SetTextColor(1, 1, 1, 0.5)
    header:SetScript("OnClick", function() ToggleCollapsed("all") end)
    header:SetScript("OnEnter", UpdateHover)
    header:SetScript("OnLeave", UpdateHover)

    scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", PAD, -HEADER_H)
    scroll:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    scroll:SetClipsChildren(true)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        ScrollTo(self:GetVerticalScroll() - delta * WHEEL)
    end)
    child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)

    track = CreateFrame("Frame", nil, frame)
    track:SetWidth(BAR_W)
    track:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 0, 0)
    track:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 0, HEADER_H - LIST_TOP)
    track.bg = track:CreateTexture(nil, "BACKGROUND")
    track.bg:SetAllPoints()
    track.bg:SetColorTexture(1, 1, 1, 0.05)
    track:Hide()

    -- Draggable thumb; OnUpdate only while dragging, and on the scroll frame,
    -- which stays shown when the list shrinks to fit and hides the thumb.
    thumb = CreateFrame("Frame", nil, track)
    thumb:SetWidth(BAR_W)
    thumb:EnableMouse(true)
    thumb.tex = thumb:CreateTexture(nil, "ARTWORK")
    thumb.tex:SetAllPoints()
    thumb.tex:SetColorTexture(1, 1, 1, 0.3)
    local function EndDrag() scroll:SetScript("OnUpdate", nil); UpdateHover() end
    local function OnDrag()
        -- A thumb hidden while held never sees its release.
        if not IsMouseButtonDown(thumb.button) then EndDrag(); return end
        if not thumb:IsVisible() then return end
        local _, cy = GetCursorPosition()
        local dy = (thumb.startY - cy) / thumb:GetEffectiveScale()
        local free = viewH - (HEADER_H - LIST_TOP) - thumb:GetHeight()
        if free > 0 then ScrollTo(thumb.startScroll + dy * MaxScroll() / free) end
    end
    thumb:SetScript("OnMouseDown", function(self, button)
        local _, cy = GetCursorPosition()
        self.button = button
        self.startY, self.startScroll = cy, scroll:GetVerticalScroll()
        scroll:SetScript("OnUpdate", OnDrag)
    end)
    thumb:SetScript("OnMouseUp", EndDrag)

    ApplySpot()
    ApplyBackground()
    RefreshFonts()
end

-------------------------------------------------------------------------------
-- Visibility: the module's visibility rules, raid / arena auto-hide and
-- cross-module suppression, on our own frame.
-------------------------------------------------------------------------------
local function AutoHidden()
    local _, instanceType = IsInInstance()
    if instanceType == "arena" then return true end
    if instanceType == "raid" then
        local mode = Cfg("hideInRaidMode")
        return mode == "always" or (mode ~= "never" and inEncounter)
    end
    return false
end

-- Visibility options that cannot change during a fight.
local FIGHT_STATIC = {
    visOnlyInstances = true, visHideInstances = true,
    visOnlyDungeons  = true, visHideDungeons  = true,
    visOnlyMythicPlus = true, visHideMythicPlus = true,
    visOnlyHousing   = true, visHideHousing   = true,
    visOnlyResting   = true, visHideResting   = true,
}

-- The tracker can hide mid-fight: Hide When In Raid (unless Never), a combat or
-- group rule, or any other visibility option (target, mounted, vehicle, Party Mode).
local function CanHideInCombat()
    local _, instanceType = IsInInstance()
    if instanceType == "raid" and Cfg("hideInRaidMode") ~= "never" then return true end
    local db = EQT.DB()
    if EllesmereUI.VisDependsOnCombat(db, "visibility") then return true end
    local sel = EllesmereUI.GetVisibilitySelection(db, "visibility")
    if sel.in_raid or sel.in_party or sel.solo then return true end
    for _, k in ipairs(EllesmereUI.VIS_OPT_KEYS) do
        if db[k] and not FIGHT_STATIC[k] then return true end
    end
    return false
end

local function Blocked()
    return Cfg("enabled") == false or EQT.IsSuppressed() or AutoHidden() or EQT.RetailBlocked()
end

function UpdateVisibility()
    if not frame then return end
    local vis = not Blocked() and EllesmereUI.EvalVisibility(EQT.DB())
    -- The hover scan keeps its answer until the visibility dispatcher's next event,
    -- and a boss pull, a pet battle or the Mythic+ Timer is none: a verdict that
    -- turns the hover on or off drops the kept answer. An empty list never hovers.
    local hoverable = vis == "mouseover" and not empty
    if hoverable ~= frame.hoverable then
        frame.hoverable = hoverable
        EllesmereUI.InvalidateMouseoverTarget(frame)
    end
    -- Retail's kept Blizzard frames show and hide with the tracker (empty or not).
    EQT.KeptVisible(vis and true or false)
    -- An empty tracker that would otherwise show is hidden with its renders
    -- going on; one skipped while something else hid it is made up now.
    emptyOnly = (vis and empty) and true or false
    if emptyOnly and stale then Queue() end
    if not vis or empty then frame:Hide(); return end
    -- Under the cursor the hover scan owns the alpha: it writes only on a change
    -- of its own, so a revealed tracker faded here would stay invisible.
    local hovered = vis == "mouseover" and frame:IsShown() and frame:IsMouseOver()
    frame:Show()
    if not hovered then frame:SetAlpha(vis == "mouseover" and 0 or 1) end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------
local EVENTS = {
    "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED", "QUEST_ACCEPTED", "QUEST_REMOVED",
    "SUPER_TRACKING_CHANGED", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA",
    "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "ENCOUNTER_START", "ENCOUNTER_END",
    "PLAYER_REGEN_DISABLED", "TRACKED_RECIPE_UPDATE",
}

evt:SetScript("OnEvent", function(_, event, questID, added)
    if event == "PLAYER_REGEN_DISABLED" then
        -- InCombatLockdown() is already true here, but protected writes stay
        -- legal until this handler returns: last chance to hide secure buttons,
        -- which would otherwise stay clickable on a hidden tracker.
        if overlay then overlay:Hide() end
        if CanHideInCombat() then
            for _, b in ipairs(items) do b:Hide() end
            for _, b in ipairs(EDGE.pool) do b:Hide() end
            for _, b in ipairs(EDGE.mobs) do b:Hide() end
            ns.CombatQueue.Defer("EQT_CustomItems", SyncItems)
        end
        return
    elseif event == "PLAYER_STOPPED_MOVING" then
        -- Distance sort. Hidden, the next show renders anyway (empty: nothing to
        -- sort); folded shut, no row shows the order (unfolding renders).
        if not (frame and frame:IsShown()) then
            if not emptyOnly then stale = true end
            return
        end
        if CharDB().ctCollapsed.all then return end
        -- The item buttons cannot follow a re-sort in combat: wait for it to end.
        if InCombatLockdown() then
            ns.CombatQueue.Defer("EQT_CustomResort", Queue)
            return
        end
        -- Re-sort only when a quest changed places.
        if not EQT.DistanceOrderMoved(order) then return end
    elseif event == "BAG_UPDATE_COOLDOWN" then
        for _, b in ipairs(items) do
            if b:IsShown() then UpdateItemCooldown(b) end
        end
        return
    elseif event == "PLAYER_MONEY" then
        if not EQT.GoldMoved() then return end
    elseif event == "EDIT_MODE_LAYOUTS_UPDATED" then
        SeedSoon()
        return
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        -- A reagent name the recipe list asked for (questID is the item here,
        -- added whether it loaded); any other item load is not ours.
        if not nameAsked[questID] then return end
        if not added then nameAsked[questID] = false end
    elseif event == "TRACKED_RECIPE_UPDATE" then
        wipe(schematics)
    elseif event == "QUEST_WATCH_LIST_CHANGED" then
        -- Tracking it again in the quest log brings it back.
        if questID and added then CharDB().ctUntracked[questID] = nil end
    elseif event == "QUEST_REMOVED" and questID then
        local db = CharDB()
        db.ctUntracked[questID] = nil
        db.ctCollapsed[questID] = nil
        db.ctDoneOpen[questID] = nil
        db.ctPinned[questID] = nil
        prevObj[questID] = nil
    elseif event == "ENCOUNTER_START" or event == "ENCOUNTER_END" or event == "PLAYER_ENTERING_WORLD" then
        if event == "PLAYER_ENTERING_WORLD" then
            worldReady = true
            -- A fight under way at a reload or a loading screen sends no second start.
            inEncounter = C_InstanceEncounter.IsEncounterInProgress()
        else
            inEncounter = event == "ENCOUNTER_START"
        end
        UpdateVisibility()
    end
    if seedWait then SeedSoon() end
    Queue()
end)

-------------------------------------------------------------------------------
-- Entry point (loader, custom mode only). Takes over the EQT entry points the
-- options page and profile refresh call, so none of them reach Blizzard's
-- tracker.
-------------------------------------------------------------------------------
local function Noop() end

-- The muted tracker builds a block (the overlay's click target) only for quests
-- that fit its height: a 1px font there lets every watched quest fit.
local function ShrinkTrackerFont(font)
    -- Through the shared writer: every member of the font's family takes 1 px
    -- too (faces and outlines kept), so another alphabet's lines shrink as well.
    EllesmereUI.SetFontObjectFace(font, nil, 1)
end

-- Both tracker fonts at 1 px for the session (Edit Mode's Text Size swaps the
-- font object back in). Retail's kept frames file takes this entry over: its
-- scenario block draws with those fonts and has to stay readable.
function EQT.InitTrackerFonts()
    for _, font in ipairs({ _G.ObjectiveTrackerLineFont, _G.ObjectiveTrackerHeaderFont }) do
        ShrinkTrackerFont(font)
        hooksecurefunc(font, "SetFontObject", ShrinkTrackerFont)
    end
end

-------------------------------------------------------------------------------
-- Seams for retail's own files (the kept Blizzard frames, the other tracked
-- kinds). These defaults do nothing, so WoW Forever runs as before; the retail
-- files replace them. All fields: the main chunk is at its local cap.
-------------------------------------------------------------------------------
function EQT.AddSections(y) return y end      -- (y, width, titleX, objX, collapsed, where, rise): the next y
function EQT.SectionsAny() return false end   -- this render placed a section's row
function EQT.KindHeader() end                 -- (kind, id): Blizzard's block header button for a row
function EQT.HeaderOpen() return true end     -- (header): the game lets a secure click reach it
function EQT.RetailBlocked() return false end -- hidden by a rule Blizzard's own tracker follows
function EQT.KeptVisible() end                -- (shown): the kept frames follow the tracker
function EQT.KeptDirty() end                  -- the kept frames or the list's area changed: measured again
function EQT.KeptPopupsDirty() end            -- only Blizzard's pop-up blocks over their rows (a scroll)
function EQT.KeptSweep() end                  -- (module): a muted module of Blizzard's placed a block
function EQT.KeptModule() end                 -- (module): a module of Blizzard's was muted (once each)
function EQT.KeptLook() end                   -- the header look or the background's paint changed
function EQT.InitRetail() end                 -- the end of InitCustom
function EQT.QuestGroup() end                 -- (questID): a group of its own under Group Quests by Zone
function EQT.Following() return false end     -- the list follows Blizzard's tracker (a preset layout)
function EQT.FollowSpot() end                 -- the list's spot while it follows (a point), else nil
function EQT.FollowMaxH() end                 -- its max height while it follows, else nil
function EQT.DockedLeft() end                 -- the left edge of a list Blizzard's tracker is docked to, else nil
function EQT.QuestListChanged() end           -- a render is due: the Quest Item Hotkey scans again (_QoL.lua)
EQT.cardKinds = { quest = true }              -- row kinds whose hover shows the quest card

-- The row pool for those files, laid out as the recipes are (AddRecipes).
EQT.CustomRows = {
    SizeKey = SIZE_KEY, SizeDef = SIZE_DEF,
    Queue = function() Queue() end,
    -- The rows and item buttons placed so far, and back to those counts (a
    -- section that failed half way leaves no row or button behind).
    Mark = function() return used, itemN end,
    Rewind = function(n, items)
        used = n
        headLine = nil
        if items then itemN = items end
    end,
    -- A section header: the next y, and whether the section is folded. rise:
    -- where the list's first row starts (a header that opens the list).
    Header = function(key, text, y, width, collapsed, rise)
        if y > 0 then y = y + 6 elseif rise then y = rise end
        local shut = collapsed["z:" .. key] and true or false
        local zr, zg, zb = ZoneRGB()
        local l, h = AcquireLine("zone", key, text, 0, y, width)
        l.text:SetTextColor(zr, zg, zb, 1)
        l.sign:SetText(shut and "+" or "-")
        l.sign:SetTextColor(zr, zg, zb, 1)
        return y + h + 3 + (shut and 0 or (Cfg("customQuestSpacing") or 4)), shut
    end,
    -- A title row: the row, the next y, its index (for Span).
    Title = function(kind, id, text, x, y, width)
        local l, h = AcquireLine(kind, id, text, x, y, math.max(TITLE_MIN_W, width - x))
        return l, y + h + 2, used
    end,
    -- A task's title row with its quest item button beside it (Quest Item
    -- Buttons, a task in the quest log with an item): the row, the next y, its
    -- index, the button's room and bottom (0, 0 with none), and EDGE.Badge's wait.
    TaskTitle = function(kind, id, text, x, y, width)
        local size, edge, room = (Cfg("titleFontSize") or 12) + 12, nil, 0
        if id > 0 then edge, room = EDGE.Want(id, C_QuestLog.IsComplete(id) == true, size) end
        local l, h = AcquireLine(kind, id, text, x, y, math.max(TITLE_MIN_W, width - x - (edge and room + hookW or 0)))
        EDGE.SetLine(edge, l)
        local wait = id > 0 and EDGE.Badge(l, kind, id, x) or nil
        return l, y + h + 2, used, room, edge and y + size or 0, wait
    end,
    -- A bar under a row (a task's progress, a timed step's time left), filled
    -- from 0 to 1 in the given color: the next y.
    Bar = function(l, y, pct, r, g, b)
        local bar = TimerBar(l)
        if not l.dashW or l.dashW <= 0 then
            -- The "- " prefix's width in the row's font: the bar starts under the text.
            local shown = l.lastText
            l.text:SetText("- ")
            l.dashW = l.text:GetStringWidth()
            l.text:SetText(shown)
        end
        bar:SetWidth(math.max(math.min(l:GetWidth() - l.dashW, 160), 1))
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", l, "BOTTOMLEFT", l.dashW, -1)
        bar:SetValue(pct)
        bar:SetStatusBarColor(r, g, b)
        bar:Show()
        return y + BAR_H + 2
    end,
    -- A row's text written again between renders (a countdown). False when
    -- the new text is taller or shorter: the list has to be laid out again.
    Repaint = function(l, text)
        if l.lastText == text then return true end
        l.text:SetText(text)
        l.lastText = text
        return math.ceil(l.text:GetStringHeight()) == l.lastH
    end,
    -- A line under the last title: the row and the next y.
    Line = function(id, text, x, y, width, key)
        local l, h = AcquireLine("obj", id, text, x, y, width - x, key)
        return l, y + h + (Cfg("customObjSpacing") or 1)
    end,
    -- One click area from the title at index first down to y: the next y.
    Span = function(first, x, width, y)
        SpanRows(first, x, width, y)
        return y + (Cfg("customQuestSpacing") or 4)
    end,
    -- A typed quest's art (EDGE.Type) on tex at a focus button's size; false for none.
    -- tex.iconAtlas / tex.iconSize: what it shows (a caller drawing another atlas on it sets them too).
    TypeIcon = function(tex, questID, complete, size)
        local atlas, scale, box = EDGE.Type(questID, complete)
        if not atlas then return false end
        if tex.iconAtlas ~= atlas or tex.iconSize ~= size then
            tex.iconAtlas, tex.iconSize = atlas, size
            ART.Type(tex, atlas, scale, box, size)
        end
        return true
    end,
    -- Whether a title row's whole click area (Span) shows inside the list's view.
    InView = function(l)
        if not (l.spanH and l:IsVisible()) then return false end
        local top, st, sb = l:GetTop(), scroll:GetTop(), scroll:GetBottom()
        if not (top and st and sb) then return false end
        return top <= st + 0.5 and top - l.spanH >= sb - 0.5
    end,
}

-- Compare Profiles (EUI_Profiles_Compare.lua): a profile on the other tracker
-- than the one in use keeps its spot in that tracker's own field, which the
-- registered element does not read. Read only.
EllesmereUI._compareUnlockElements = EllesmereUI._compareUnlockElements or {}
EllesmereUI._compareUnlockElements.EllesmereUIQuestTracker = function()
    local qt = EQT.DB()
    local custom = ns.CustomTrackerWanted(qt)
    if custom == ns.UseCustomTracker() then return {} end
    local p = qt.position
    if custom then p = qt.customPos and GrowSpot() end
    p = p or {}
    local x = p.x and p.x - (p.dockX or 0)
    return { { key = UNLOCK_KEY, own = true, point = p.point, relPoint = p.relPoint, x = x, y = p.y } }
end

function EQT.InitCustom()
    EQT.MuteBlizzardTracker()
    EQT.InitTrackerFonts()
    BuildFrame()

    EQT.UpdateVisibility    = UpdateVisibility
    -- The shared pass, not the bare updater: the mouseover scan drops its cached answer.
    EQT.RefreshStateDriver  = EllesmereUI.RequestVisibilityUpdate
    EQT.ApplyBackground     = ApplyBackground
    EQT.RefreshFonts        = RefreshFonts
    EQT.RestyleAll          = function() ApplyBackground(); RefreshFonts() end
    EQT.ApplyForceOnScreen  = Noop   -- always on screen (BuildFrame)
    EQT.ApplyMasterHeaderVisibility = Noop
    EQT.QueueResize         = Noop
    EQT.ResizeBGToContent   = Noop
    -- Profile swap, and the options page's Width and Max Height: the
    -- profile's width, height and spot.
    EQT.SyncPosition        = ApplySpot

    for _, e in ipairs(EVENTS) do evt:RegisterEvent(e) end
    EllesmereUI.RegisterVisibilityUpdater(UpdateVisibility)
    EllesmereUI.RegisterMouseoverTarget(frame, function()
        return not empty and not Blocked() and EllesmereUI.EvalVisibility(EQT.DB()) == "mouseover"
    end)
    EllesmereUI.RegAccent({ type = "callback", fn = EQT.RestyleAll })

    -- Unlock Mode keeps the edge the tracker grows away from: its own answer
    -- in place of the one Blizzard's tracker has under this key.
    EllesmereUI.GetQuestTrackerGrowDir = function() return GrowsUp() and "UP" or "DOWN" end

    EllesmereUI:RegisterUnlockElements({ EllesmereUI.MakeUnlockElement({
        key      = UNLOCK_KEY,
        label    = "Quest Tracker",
        group    = "Quest Tracker",
        order    = 560,
        getFrame = function() return frame end,
        -- Following Blizzard's tracker (a preset layout, _Kept.lua) its spot is
        -- Edit Mode's: Unlock Mode shows the Blizzard-owned overlay instead.
        isHidden = function() return not Cfg("enabled") or EQT.Following() end,
        -- One spot for every spec, like Blizzard's tracker under this key.
        noSpecLayout = true,
        -- The list's width (EQT.ListWidth: the Width, capped while the list
        -- keeps Blizzard's tracker's left edge), and the height the tracker may
        -- grow to: in Unlock Mode the frame fills that whole area (Render), so
        -- the mover outlines it.
        getSize  = function()
            return EQT.ListWidth(), Cfg("customMaxHeight") or DEF_HEIGHT
        end,
        -- Unlock Mode also calls these with no size, to lay the element out again.
        setWidth = function(_, w)
            if w then EQT.Set("customWidth", Clamp(math.floor(w + 0.5), WIDTH_MIN, WIDTH_MAX)) end
            frame:SetWidth(EQT.ListWidth())
            Queue()
        end,
        setHeight = function(_, h)
            if h then EQT.Set("customMaxHeight", Clamp(math.floor(h + 0.5), HEIGHT_MIN, HEIGHT_MAX)) end
            if EllesmereUI._unlockActive then frame:SetHeight(Cfg("customMaxHeight") or DEF_HEIGHT) end
            Queue()
        end,
        sizeStore = function()
            return EQT.DB(), { "customWidth", "customMaxHeight" }, function()
                frame:SetWidth(EQT.ListWidth())
                if EllesmereUI._unlockActive then frame:SetHeight(Cfg("customMaxHeight") or DEF_HEIGHT) end
                Queue()
            end
        end,
        savePos  = function(_, point, relPoint, x, y)
            if not point then return end
            EQT.Set("customPos", Anchored({ point = point, relPoint = relPoint, x = x, y = y }))
            if not EllesmereUI._unlockActive then Place() end
        end,
        loadPos  = GrowSpot,
        -- Back to its starting place: where Blizzard's tracker sits.
        clearPos = function() EQT.Set("customPos", nil); ApplySpot(); Place() end,
        applyPos = Place,
        -- Moved down under retail's kept Blizzard frames (keptPush), the list
        -- does not stand on its saved spot: outside a session Unlock Mode's
        -- position passes leave it to Place. A linked list is never held: its
        -- link places it, the move folded in. Following Blizzard's tracker
        -- it is always held, its link too.
        isPositionHeld = function()
            return EQT.Following() or (frame.keptPush ~= 0 and not EllesmereUI.IsUnlockAnchored(UNLOCK_KEY))
        end,
    }) }, "EllesmereUIQuestTracker")

    -- Unlock Mode outlines the whole area the tracker may fill; a closed
    -- session takes it back to the height of its quests. A drag leaves the
    -- frame on Unlock Mode's own anchor, so it first goes back onto the edge
    -- it keeps.
    EllesmereUI:RegisterUnlockModeListener("EllesmereUIQuestTracker", function(active)
        -- A fold still gliding lands first (Relaxed Animations).
        if M then M.Settle(frame) end
        if active then
            -- A list retail moved down under Blizzard's kept frames goes
            -- back onto its own spot: the mover follows the frame.
            if frame.keptPush ~= 0 then
                frame.keptPush = 0
                local p = EQT.FollowSpot() or GrowSpot()
                frame:ClearAllPoints()
                frame:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
                if not EQT.Following() then EllesmereUI.ReapplyOwnAnchor(UNLOCK_KEY) end
            end
            frame:SetHeight(EQT.FollowMaxH() or Cfg("customMaxHeight") or DEF_HEIGHT)
        else
            Place()
        end
        Render()
    end)

    EQT.InitRetail()
    UpdateVisibility()
    Queue()
end

-- The options page's sliders: the width and height a user can set.
function EQT.CustomSizeRange()
    return WIDTH_MIN, WIDTH_MAX, HEIGHT_MIN, HEIGHT_MAX
end

-- The options page's Grow Direction. The saved spot moves to the other edge
-- of the same area, so the tracker fills the box it had from its other end,
-- and a later Max Height change leaves the edge it keeps where it is.
function EQT.SetCustomGrowUp(up)
    up = up and true or false
    if GrowsUp() == up then return end
    EQT.Set("customGrowUp", up)
    local p = Cfg("customPos")
    if p and p.point then EQT.Set("customPos", Anchored(p)) end
    if frame then ApplySpot() end
end
