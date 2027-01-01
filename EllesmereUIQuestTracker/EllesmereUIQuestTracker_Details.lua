if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
-- EllesmereUIQuestTracker_Details.lua
--
-- Our own quest details window, opened from the custom tracker, and the
-- custom tracker's quest card (its hover tooltip, made from the window's
-- pieces). Built only from quest log reads keyed by quest ID, so no Blizzard
-- quest or map code runs from it: opening Blizzard's map or quest popup from
-- addon code taints the map's pins (SetPassThroughButtons blocked in combat).
-- Works in combat.
-------------------------------------------------------------------------------
local _, ns = ...
local EQT = ns.EQT

-- Relaxed Animations (EllesmereUI_Motion.lua); nil while the feature is off.
-- The window fades out through EllesmereUI.CloseWindow; a fading window
-- counts as closed when its quest is clicked again.
local M
EllesmereUI.Motion.setters[#EllesmereUI.Motion.setters + 1] = function(v) M = v end

local W, H     = 360, 480
local PAD      = 14
local HEADER_H = 52   -- title, meta line, divider
local FOOTER_H = 50   -- divider, button row
local BTN_H    = 24
local TILE     = 34
local GAP      = 6
local WHEEL    = 40
local CHECK    = "Interface\\RaidFrame\\ReadyCheck-Ready"
local CLOSE    = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-close.png"
local EXPAND_ATLAS = "uitools-icon-external-window"

-- EllesmereUI panel look (see EllesmereUI_Popups.lua).
local BG       = { 0.077, 0.068, 0.058, 0.97 }
local TILE_BG  = { 0.11, 0.10, 0.09, 1 }

-------------------------------------------------------------------------------
-- Rewards: XP, money, then one entry per currency, item and choice.
-- Entry: name, texture, count, quality, itemID, type ("reward" / "choice"),
-- index (for the quest log tooltip calls), currency. Nil when none. Retail
-- adds its own kinds (EQT.MoreRewards): an entry with spellID (a spell) or
-- tip (a line of text for its tooltip: reputation, honor).
-------------------------------------------------------------------------------
function EQT.QuestRewards(questID)
    if not C_QuestLog.ShouldShowQuestRewards(questID) then return end
    local r = { xp = GetQuestLogRewardXP(questID), money = GetQuestLogRewardMoney(questID),
                rewards = {}, choices = {} }
    for i, cur in ipairs(C_QuestLog.GetQuestRewardCurrencies(questID)) do
        r.rewards[#r.rewards + 1] = { name = cur.name, texture = cur.texture, count = cur.totalRewardAmount,
            quality = cur.quality, type = "reward", index = i, currency = true }
    end
    for i = 1, GetNumQuestLogRewards(questID) do
        local name, texture, count, quality, _, itemID = GetQuestLogRewardInfo(i, questID)
        r.rewards[#r.rewards + 1] = { name = name, texture = texture, count = count, quality = quality,
            itemID = itemID, type = "reward", index = i }
    end
    -- Currency choices (reputation picks) are only counted when asked for. The
    -- tooltip calls number items and currencies apart (as Blizzard's quest log).
    local numChoices = GetNumQuestLogChoices(questID, true)
    local anyCurrency = numChoices > GetNumQuestLogChoices(questID)
    local itemIndex, currencyIndex = 0, 0
    for i = 1, numChoices do
        local cur = anyCurrency and C_QuestLog.GetQuestRewardCurrencyInfo(questID, i, true)
        if cur and cur.currencyID then
            currencyIndex = currencyIndex + 1
            local name, texture, count, quality = CurrencyContainerUtil.GetCurrencyContainerInfo(cur.currencyID,
                cur.totalRewardAmount, cur.name, cur.texture, cur.quality)
            r.choices[#r.choices + 1] = { name = name, texture = texture, count = count, quality = quality,
                type = "choice", index = currencyIndex, currency = true }
        else
            itemIndex = itemIndex + 1
            local name, texture, count, quality, _, itemID = GetQuestLogChoiceInfo(i, questID)
            r.choices[#r.choices + 1] = { name = name, texture = texture, count = count, quality = quality,
                itemID = itemID, type = "choice", index = itemIndex }
        end
    end
    if EQT.MoreRewards then EQT.MoreRewards(questID, r) end
    if r.xp <= 0 and r.money <= 0 and #r.rewards == 0 and #r.choices == 0 then return end
    return r
end

-- An entry's count on its icon; a currency's is shortened (1K), as Blizzard's.
local function CountText(e)
    if not e.count or e.count <= 1 then return "" end
    return e.currency and AbbreviateNumbers(e.count) or e.count
end

-- Calls fn once an entry's uncached item loads.
function EQT.OnRewardLoad(e, fn)
    local item = e.itemID and Item:CreateFromItemID(e.itemID)
    if item and not item:IsItemEmpty() and not item:IsItemDataCached() then
        item:ContinueOnItemLoad(fn)
    end
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local win, scroll, child, title, meta, metaLevel
local texts, tiles, marks = {}, {}, {}
local usedTexts, usedTiles, usedMarks = 0, 0, 0
local questID
local moved = false   -- dragged by the player: stop following the tracker
-- The edge the window opened from beside the tracker ("LEFT" / "RIGHT"), nil
-- once dragged: Relaxed Animations closes it back behind that edge.
local openKeep

-- A close the player asks for (the X, a second click on the quest, Escape):
-- back behind the edge it opened from, else a fade (EllesmereUI.CloseWindow).
local function CloseDetails()
    EllesmereUI.CloseWindow(win, nil, openKeep)
end

local function Accent()
    local g = EllesmereUI.ELLESMERE_GREEN
    return g.r, g.g, g.b
end

local function Dim()
    local d = EllesmereUI.TEXT_DIM
    return d.r, d.g, d.b, d.a
end

local function StyleText(fs, size)
    local flag = EllesmereUI.GetFontOutlineFlag("questTracker")
    if not pcall(fs.SetFont, fs, EQT.GetFont(), size, flag) then
        fs:SetFont("Fonts/FRIZQT__.TTF", size, flag)
    end
end

local function ContentWidth() return W - PAD * 2 end

-- Wrapped text at (x, y); returns its height.
local function AddText(text, x, y, size, r, g, b, a)
    usedTexts = usedTexts + 1
    local fs = texts[usedTexts]
    if not fs then
        fs = child:CreateFontString(nil, "OVERLAY")
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(true)
        texts[usedTexts] = fs
    end
    StyleText(fs, size)
    fs:SetSpacing(2)
    fs:SetWidth(ContentWidth() - x)
    fs:SetTextColor(r, g, b, a or 1)
    fs:SetText(text)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", child, "TOPLEFT", x, -y)
    fs:Show()
    return math.ceil(fs:GetStringHeight())
end

-- Section header: small accent capitals over a hairline.
local function AddSection(text, y)
    local r, g, b = Accent()
    local h = AddText(text:upper(), 0, y, 11, r, g, b)
    return h + 6
end

-- Objective marker: a check when finished, else a small accent square.
local function AddMark(done, y)
    usedMarks = usedMarks + 1
    local m = marks[usedMarks]
    if not m then
        m = child:CreateTexture(nil, "ARTWORK")
        marks[usedMarks] = m
    end
    m:ClearAllPoints()
    if done then
        m:SetTexture(CHECK)
        m:SetVertexColor(1, 1, 1, 1)
        m:SetSize(12, 12)
        m:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
    else
        local r, g, b = Accent()
        m:SetColorTexture(r, g, b, 0.9)
        m:SetSize(4, 4)
        m:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -(y + 5))
    end
    m:Show()
end

local function TileEnter(self)
    local r, g, b = Accent()
    self.frame:SetColor(r, g, b, 0.6)
    -- A reward with words of its own (reputation, honor): our tooltip.
    if self.entry.tip then
        EllesmereUI.ShowWidgetTooltip(self, self.entry.tip ~= self.entry.name
            and self.entry.name .. "\n" .. self.entry.tip or self.entry.name)
        return
    end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.entry.spellID then
        GameTooltip:SetSpellByID(self.entry.spellID)
    elseif self.entry.currency then
        GameTooltip:SetQuestLogCurrency(self.entry.type, self.entry.index, questID)
    else
        GameTooltip:SetQuestLogItem(self.entry.type, self.entry.index, questID)
    end
    GameTooltip:Show()
end

local function TileRest(t)
    local c = EllesmereUI.BORDER_COLOR
    t.frame:SetColor(c.r, c.g, c.b, 0.15)
end

local function TileLeave(self)
    TileRest(self)
    GameTooltip:Hide()
    EllesmereUI.HideWidgetTooltip()
end

local function AddTile(e, x, y, w)
    usedTiles = usedTiles + 1
    local t = tiles[usedTiles]
    if not t then
        t = CreateFrame("Button", nil, child)
        local bg = t:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(TILE_BG[1], TILE_BG[2], TILE_BG[3], TILE_BG[4])
        t.frame = EllesmereUI.MakeBorder(t, 1, 1, 1, 0.15)
        local holder = CreateFrame("Frame", nil, t)
        holder:SetSize(TILE - 8, TILE - 8)
        holder:SetPoint("LEFT", 4, 0)
        t.icon = holder:CreateTexture(nil, "ARTWORK")
        t.icon:SetAllPoints()
        t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        t.quality = EllesmereUI.MakeBorder(holder, 0, 0, 0, 1)
        t.count = holder:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        t.count:SetPoint("BOTTOMRIGHT", 1, 0)
        t.name = t:CreateFontString(nil, "OVERLAY")
        t.name:SetPoint("LEFT", holder, "RIGHT", 6, 0)
        t.name:SetPoint("RIGHT", -4, 0)
        t.name:SetJustifyH("LEFT")
        t.name:SetMaxLines(2)
        t:SetScript("OnEnter", TileEnter)
        t:SetScript("OnLeave", TileLeave)
        tiles[usedTiles] = t
    end
    t.entry = e
    t:SetSize(w, TILE)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", child, "TOPLEFT", x, -y)
    local c = e.quality and ColorManager.GetColorDataForItemQuality(e.quality)
    if c then t.quality:SetColor(c.r, c.g, c.b, 1) else t.quality:SetColor(0, 0, 0, 1) end
    t.icon:SetTexture(e.texture)
    t.count:SetText(CountText(e))
    StyleText(t.name, 11)
    t.name:SetText(e.name or RETRIEVING_DATA)
    if c then t.name:SetTextColor(c.r, c.g, c.b) else t.name:SetTextColor(1, 1, 1) end
    TileRest(t)
    t:Show()
end

-- Two columns of tiles; returns the height used.
local function AddTiles(list, y)
    local w = (ContentWidth() - GAP) / 2
    for i, e in ipairs(list) do
        local col = (i - 1) % 2
        AddTile(e, col * (w + GAP), y + math.floor((i - 1) / 2) * (TILE + GAP), w)
    end
    local rows = math.ceil(#list / 2)
    return rows * TILE + math.max(0, rows - 1) * GAP
end

-- A quest's header color: the tracker's Completed Color once it is ready to
-- turn in, else its difficulty color as the tracker's titles take it (the
-- game's content difficulty for the player), else from its level; nil for none.
local function DifficultyRGB(id)
    if EQT.CompletedColorOn() and C_QuestLog.IsComplete(id) then return EQT.GetCompletedRGB() end
    local r, g, b = EQT.QuestDifficultyRGB(id)
    if r then return r, g, b end
    local level = C_QuestLog.GetQuestDifficultyLevel(id)
    if level and level > 0 then
        local c = GetQuestDifficultyColor(level)
        if c then return c.r, c.g, c.b end
    end
end

-- The meta line in two parts: the level ("Level 12", drawn in the difficulty
-- color at full strength, on a string of its own so the dim color of the rest
-- never darkens it) and the rest ("Elite   Complete", dim); either may be "".
local function MetaParts(id)
    local level = C_QuestLog.GetQuestDifficultyLevel(id)
    local levelText = (level and level > 0) and (LEVEL .. " " .. level) or ""
    local tag = C_QuestLog.GetQuestTagInfo(id)
    local rest = (tag and tag.tagName) or ""
    if C_QuestLog.IsComplete(id) then rest = rest ~= "" and (rest .. "   " .. COMPLETE) or COMPLETE end
    if levelText ~= "" and rest ~= "" then rest = "   " .. rest end
    return levelText, rest
end

-- Paints a header: the bar in the header color (DifficultyRGB; the accent with none),
-- the level in it and the rest dim.
local function PaintMeta(id, bar, levelFS, restFS)
    local qr, qg, qb = DifficultyRGB(id)
    if qr then bar:SetColorTexture(qr, qg, qb) else bar:SetColorTexture(Accent()) end
    local levelText, rest = MetaParts(id)
    levelFS:SetText(levelText)
    if qr then levelFS:SetTextColor(qr, qg, qb, 1) else levelFS:SetTextColor(1, 1, 1, 1) end
    restFS:SetText(rest)
end

local Refresh

local function SetButtonEnabled(b, on)
    b:SetEnabled(on)
    b:SetAlpha(on and 1 or 0.35)
end

-- Sharing a quest is refused in combat (a blocked action from addon code), so Share is
-- off there. inCombat: the combat events pass their own edge; every other caller asks
-- the game.
local function UpdateButtons(inCombat)
    if inCombat == nil then inCombat = InCombatLockdown() end
    local focused = C_SuperTrack.GetSuperTrackedQuestID() == questID
    win.focus.label:SetText(focused and EllesmereUI.L("Unfocus") or SUPER_TRACK_QUEST)
    SetButtonEnabled(win.untrack, not EQT.Cfg("customShowAllQuests"))
    SetButtonEnabled(win.share, not inCombat and IsInGroup() and C_QuestLog.IsPushableQuest(questID))
    SetButtonEnabled(win.abandon, C_QuestLog.CanAbandonQuest(questID))
    -- Open Quest Log, as the tracker menu's: only for a quest Blizzard's
    -- tracker has a header for, off in combat (the secure click acts out of it).
    local header = questID and EQT.CustomQuestActions.Header(questID)
    win.expand:SetShown(header ~= nil)
    win.expand:SetEnabled(not inCombat)
    win.expand.icon:SetAlpha(inCombat and 0.25 or (win.expand:IsMouseOver() and 1 or 0.7))
end

function Refresh()
    if not (win and win:IsShown() and questID) then return end
    local logIndex = C_QuestLog.GetLogIndexForQuestID(questID)
    if not logIndex then win:Hide(); return end
    usedTexts, usedTiles, usedMarks = 0, 0, 0
    local dr, dg, db, da = Dim()
    title:SetText(C_QuestLog.GetTitleForQuestID(questID) or "")
    PaintMeta(questID, win.bar, metaLevel, meta)

    local description, objectivesText = GetQuestLogQuestText(logIndex)
    local y = 0
    local objectives = C_QuestLog.GetQuestObjectives(questID) or {}
    if #objectives > 0 or (objectivesText and objectivesText ~= "") then
        y = y + AddSection(QUEST_OBJECTIVES, y)
        for _, o in ipairs(objectives) do
            if o.text and o.text ~= "" then
                AddMark(o.finished, y)
                if o.finished then
                    y = y + AddText(o.text, 18, y, 12, dr, dg, db, da) + 4
                else
                    y = y + AddText(o.text, 18, y, 12, 1, 1, 1) + 4
                end
            end
        end
        if objectivesText and objectivesText ~= "" then
            y = y + 4 + AddText(objectivesText, 0, y + 4, 12, dr, dg, db, da)
        end
        y = y + 16
    end
    if description and description ~= "" then
        y = y + AddSection(QUEST_DESCRIPTION, y)
        y = y + AddText(description, 0, y, 12, 0.9, 0.9, 0.9) + 16
    end

    local r = EQT.QuestRewards(questID)
    if r then
        y = y + AddSection(QUEST_REWARDS, y)
        if r.xp > 0 then
            y = y + AddText(BONUS_OBJECTIVE_EXPERIENCE_FORMAT:format(r.xp), 0, y, 12, 1, 1, 1) + 4
        end
        if r.money > 0 then y = y + AddText(GetMoneyString(r.money), 0, y, 12, 1, 1, 1) + 4 end
        if #r.rewards > 0 then y = y + 4 + AddTiles(r.rewards, y + 4) + 4 end
        if #r.choices > 0 then
            y = y + 8
            y = y + AddText(REWARD_CHOICES, 0, y, 12, dr, dg, db, da) + 6
            y = y + AddTiles(r.choices, y)
        end
        -- Uncached items: redraw once each loads, if still on this quest.
        local shown = questID
        for _, list in ipairs({ r.rewards, r.choices }) do
            for _, e in ipairs(list) do
                if not e.name then
                    EQT.OnRewardLoad(e, function() if questID == shown then Refresh() end end)
                end
            end
        end
    end

    for i = usedTexts + 1, #texts do texts[i]:Hide() end
    for i = usedTiles + 1, #tiles do tiles[i]:Hide() end
    for i = usedMarks + 1, #marks do marks[i]:Hide() end
    child:SetSize(ContentWidth(), math.max(1, y))
    local maxScroll = math.max(0, y - scroll:GetHeight())
    scroll:SetVerticalScroll(math.min(scroll:GetVerticalScroll(), maxScroll))
    UpdateButtons()
end

-- Beside the tracker, on the side facing the screen centre.
-- Returns the window's edge that faces the tracker ("LEFT" / "RIGHT"), nil for
-- a window the player moved or with no tracker to stand by.
local function Place()
    if moved then return end
    local tracker = _G.EUI_CustomQuestTracker
    win:ClearAllPoints()
    local cx = tracker and tracker:GetCenter()
    if not cx then win:SetPoint("CENTER", UIParent, "CENTER", 0, 50); return end
    if cx * tracker:GetEffectiveScale() > UIParent:GetWidth() * UIParent:GetEffectiveScale() / 2 then
        win:SetPoint("TOPRIGHT", tracker, "TOPLEFT", -8, 0)
        return "RIGHT"
    end
    win:SetPoint("TOPLEFT", tracker, "TOPRIGHT", 8, 0)
    return "LEFT"
end

local function Button(text, onClick)
    local b = CreateFrame("Button", nil, win)
    b:SetSize((W - PAD * 2 - GAP * 3) / 4, BTN_H)
    local _, _, lbl = EllesmereUI.MakeStyledButton(b, text, 11, EllesmereUI.WB_COLOURS, onClick)
    lbl:SetWidth(b:GetWidth() - 6)
    lbl:SetWordWrap(false)
    b.label = lbl
    return b
end

local function Divider(y, fromBottom)
    local c = EllesmereUI.BORDER_COLOR
    local t = win:CreateTexture(nil, "BORDER")
    t:SetColorTexture(c.r, c.g, c.b, 0.15)
    t:SetHeight(1)
    local point = fromBottom and "BOTTOM" or "TOP"
    t:SetPoint(point .. "LEFT", PAD, y)
    t:SetPoint(point .. "RIGHT", -PAD, y)
end

local function Build()
    win = CreateFrame("Frame", "EUI_QuestDetails", UIParent)
    win:SetSize(W, H)
    win:SetFrameStrata("MEDIUM")
    win:SetToplevel(true)
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:SetMovable(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", function(self) self:StartMoving() end)
    win:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); moved = true; openKeep = nil end)
    win:Hide()

    local bg = win:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(BG[1], BG[2], BG[3], BG[4])
    win.bg = bg
    local c = EllesmereUI.BORDER_COLOR
    win.border = EllesmereUI.MakeBorder(win, c.r, c.g, c.b, 0.15)._frame

    -- Header: accent bar, title, meta line.
    win.bar = win:CreateTexture(nil, "ARTWORK")
    win.bar:SetSize(2, 32)
    win.bar:SetPoint("TOPLEFT", PAD, -PAD + 2)
    title = win:CreateFontString(nil, "OVERLAY")
    StyleText(title, 15)
    title:SetTextColor(1, 1, 1)
    title:SetPoint("TOPLEFT", win.bar, "TOPRIGHT", 8, 0)
    title:SetPoint("RIGHT", -54, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    metaLevel = win:CreateFontString(nil, "OVERLAY")
    StyleText(metaLevel, 11)
    metaLevel:SetPoint("BOTTOMLEFT", win.bar, "BOTTOMRIGHT", 8, 0)
    metaLevel:SetJustifyH("LEFT")
    meta = win:CreateFontString(nil, "OVERLAY")
    StyleText(meta, 11)
    meta:SetTextColor(Dim())
    meta:SetPoint("BOTTOMLEFT", metaLevel, "BOTTOMRIGHT", 0, 0)
    meta:SetJustifyH("LEFT")
    Divider(-HEADER_H)

    local close = CreateFrame("Button", nil, win)
    close:SetSize(12, 12)
    close:SetPoint("TOPRIGHT", -PAD, -PAD)
    close.icon = close:CreateTexture(nil, "OVERLAY")
    close.icon:SetAllPoints()
    close.icon:SetTexture(CLOSE)
    close.icon:SetAlpha(0.7)
    close:SetScript("OnEnter", function() close.icon:SetAlpha(1) end)
    close:SetScript("OnLeave", function() close.icon:SetAlpha(0.7) end)
    close:SetScript("OnClick", CloseDetails)

    -- Open Quest Log, left of the X: the tracker menu's entry as an icon. Its
    -- click goes to Blizzard's own header for the quest through Blizzard's
    -- secure click action (InsecureActionButtonTemplate, which acts only out
    -- of combat), whose left click opens the quest log at the quest, so no
    -- code of ours opens the map (that taints its pins). The header is read
    -- again at each click, since Blizzard's blocks are pooled. A click that
    -- opened the quest log closes the window.
    local expand = CreateFrame("Button", nil, win, "InsecureActionButtonTemplate")
    expand:SetSize(12, 12)
    expand:SetPoint("RIGHT", close, "LEFT", -8, 0)
    expand.icon = expand:CreateTexture(nil, "OVERLAY")
    expand.icon:SetAllPoints()
    expand.icon:SetAtlas(EXPAND_ATLAS)
    expand.icon:SetAlpha(0.7)
    expand:RegisterForClicks("LeftButtonUp")
    expand:SetAttribute("useOnKeyDown", false)
    expand:SetScript("PreClick", function(self)
        local header = questID and not InCombatLockdown() and EQT.CustomQuestActions.Header(questID)
        self:SetAttribute("type1", header and "click" or nil)
        self:SetAttribute("clickbutton1", header or nil)
    end)
    expand:SetScript("PostClick", function(self)
        if self:GetAttribute("type1") == "click" then CloseDetails() end
    end)
    expand:SetScript("OnEnter", function(self)
        if self:IsEnabled() then self.icon:SetAlpha(1) end
        EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("Open Quest Log"))
    end)
    expand:SetScript("OnLeave", function(self)
        if self:IsEnabled() then self.icon:SetAlpha(0.7) end
        EllesmereUI.HideWidgetTooltip()
    end)
    expand:Hide()
    win.expand = expand

    scroll = CreateFrame("ScrollFrame", nil, win)
    scroll:SetPoint("TOPLEFT", PAD, -HEADER_H - 12)
    scroll:SetPoint("BOTTOMRIGHT", -PAD, FOOTER_H + 8)
    scroll:SetClipsChildren(true)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, child:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScroll() - delta * WHEEL, max)))
    end)
    child = CreateFrame("Frame", nil, scroll)
    child:SetSize(ContentWidth(), 1)
    scroll:SetScrollChild(child)

    -- Footer: one row of buttons.
    Divider(FOOTER_H, true)
    local a = EQT.CustomQuestActions
    win.focus = Button(SUPER_TRACK_QUEST, function() a.Focus(questID) end)
    win.focus:SetPoint("BOTTOMLEFT", PAD, PAD)
    win.untrack = Button(UNTRACK_QUEST_ABBREV, function() a.Untrack(questID) end)
    win.untrack:SetPoint("LEFT", win.focus, "RIGHT", GAP, 0)
    win.share = Button(SHARE_QUEST_ABBREV, function()
        if InCombatLockdown() then return end
        QuestLogPushQuest(C_QuestLog.GetLogIndexForQuestID(questID))
    end)
    win.share:SetPoint("LEFT", win.untrack, "RIGHT", GAP, 0)
    win.abandon = Button(ABANDON_QUEST_ABBREV, function() a.Abandon(questID) end)
    win.abandon:SetPoint("LEFT", win.share, "RIGHT", GAP, 0)

    win:SetScript("OnEvent", function(_, event, id)
        if event == "QUEST_REMOVED" then
            if id == questID then win:Hide() end
        elseif event == "PLAYER_REGEN_DISABLED" then
            UpdateButtons(true)
        elseif event == "PLAYER_REGEN_ENABLED" then
            UpdateButtons(false)
        elseif event == "SUPER_TRACKING_CHANGED" or event == "GROUP_ROSTER_UPDATE" then
            UpdateButtons()
        else
            Refresh()
        end
    end)
    win:SetScript("OnShow", function(self)
        self:RegisterEvent("QUEST_LOG_UPDATE")
        self:RegisterEvent("QUEST_REMOVED")
        self:RegisterEvent("SUPER_TRACKING_CHANGED")
        self:RegisterEvent("GROUP_ROSTER_UPDATE")
        -- Share follows combat
        self:RegisterEvent("PLAYER_REGEN_DISABLED")
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
    end)
    win:SetScript("OnHide", function(self)
        self:UnregisterAllEvents()
        questID = nil
        -- The quest card comes back for a quest still under the cursor.
        EQT.ShowHoveredQuestCard()
    end)
    -- arrive: Relaxed Animations fades it in as it opens (no code writes its
    -- alpha); Escape closes it as the X does (CloseDetails).
    EllesmereUI.RegisterEscapeClose(win, { arrive = true, onEscape = CloseDetails })
end

-- Corners: the Window Skins Corner Radius of Blizzard Skins+
-- (EllesmereUIDB.blizzWinCornerRadius, account-wide, unset = square), read
-- as the window opens, while that module is loaded. The background rounds to
-- its own edge under the ring (the fill shows through the translucent ring,
-- as on the square window) and the ring on an owner of its own, the border
-- frame; nothing else is masked. The size is fixed, so nothing refits; an
-- unchanged radius does nothing, and nothing is made while it is unset.
local ROUND_BODY = { roots = {}, textures = {} }
local ROUND_RING = { roots = {}, style = "solid" }
local function RoundWindow()
    local r = 0
    if C_AddOns.IsAddOnLoaded("EllesmereUIBlizzardSkin") then
        r = math.floor(tonumber(EllesmereUIDB and EllesmereUIDB.blizzWinCornerRadius) or 0)
        if r < 1 then r = 0 end
    end
    if r == (win.roundR or 0) then return end
    win.roundR = r
    ROUND_BODY.textures[1] = win.bg
    EllesmereUI.RoundCorners(win, r, ROUND_BODY)
    ROUND_BODY.textures[1] = nil
    ROUND_RING.border = win.border
    EllesmereUI.RoundCorners(win.border, r, ROUND_RING)
    ROUND_RING.border = nil
end

-- Toggles the window for a quest; a second click on the same quest closes it
-- (one fading out opens again: its Show keeps it up).
function EQT.ShowQuestDetails(id)
    if not win then Build() end
    if win:IsShown() and questID == id and not (M and M.Departing(win)) then
        CloseDetails()
        return
    end
    questID = id
    scroll:SetVerticalScroll(0)
    local keep = Place()
    openKeep = keep
    RoundWindow()
    -- The quest card goes at once: the window opens where it stands.
    EQT.HideQuestCard(true)
    -- The buttons' disabled alpha before the show: under Relaxed Animations
    -- the show starts the window's fade (its OnShow), and an alpha written on
    -- a child while that fade plays does not take, so a disabled Share opened
    -- at full strength (owner report 2026-11-30).
    UpdateButtons()
    win:Show()
    Refresh()
    -- Relaxed Animations: the window opens behind a clip edge travelling away
    -- from the tracker, the window and its text standing still (nil while off;
    -- a moved window keeps its fade alone).
    if M and keep then M.Reveal(win, keep) end
end

-------------------------------------------------------------------------------
-- Quest card: the custom tracker's hover tooltip for a quest, made from this
-- window's pieces: the header (difficulty bar, title, level and type), the
-- objectives, the party's progress in a group and the rewards; no description
-- and no buttons. Built on the first hover and kept (pooled strings, marks and
-- reward rows); nothing is registered and nothing runs while it is hidden. Its
-- look and its fade come from the parent's tooltip helpers.
-------------------------------------------------------------------------------
local CARD_W, CARD_PAD = 280, 10
local CARD_ICON = 20
local CARD_PARTY_MAX = 20   -- party progress lines drawn at most
local card, cardBar, cardTitle, cardLevel, cardMeta
local cTexts, cParty, cMarks, cRewards = {}, {}, {}, {}
local cUsedT, cUsedP, cUsedM, cUsedR = 0, 0, 0, 0
-- cardBeside: the frame a card stands beside when it is not the tracker's
-- (Blizzard Skins+ puts it beside the World Map's quest log on WoW Forever).
local cardQuest, cardOwner, cardBeside

local function CardInner() return CARD_W - CARD_PAD * 2 end

-- Wrapped text at (x, y) inside the padding; returns its height.
local function CardText(text, x, y, size, r, g, b, a)
    cUsedT = cUsedT + 1
    local fs = cTexts[cUsedT]
    if not fs then
        fs = card:CreateFontString(nil, "OVERLAY")
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(true)
        cTexts[cUsedT] = fs
    end
    StyleText(fs, size)
    fs:SetSpacing(2)
    fs:SetWidth(CardInner() - x)
    fs:SetTextColor(r, g, b, a or 1)
    fs:SetText(text)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD + x, -y)
    fs:Show()
    return math.ceil(fs:GetStringHeight())
end

local function CardSection(text, y)
    local r, g, b = Accent()
    return CardText(text:upper(), 0, y, 10, r, g, b) + 5
end

-- Objective marker, as the window's: a check when finished, else a small square.
local function CardMark(done, y)
    cUsedM = cUsedM + 1
    local m = cMarks[cUsedM]
    if not m then
        m = card:CreateTexture(nil, "ARTWORK")
        cMarks[cUsedM] = m
    end
    m:ClearAllPoints()
    if done then
        m:SetTexture(CHECK)
        m:SetVertexColor(1, 1, 1, 1)
        m:SetSize(12, 12)
        m:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -y)
    else
        local r, g, b = Accent()
        m:SetColorTexture(r, g, b, 0.9)
        m:SetSize(4, 4)
        m:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD + 4, -(y + 5))
    end
    m:Show()
end

-- One party progress line. It names other players, so its font is a family
-- (its first font write); it is one line with no wrap and a fixed height,
-- since a name read in restricted content may be secret and a secret text is
-- never measured. Text and color go to the widget as they come.
local function CardPartyLine(text, color, y)
    cUsedP = cUsedP + 1
    local fs = cParty[cUsedP]
    if not fs then
        fs = card:CreateFontString(nil, "OVERLAY")
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        cParty[cUsedP] = fs
    end
    EllesmereUI.SetFontFamily(fs, EQT.GetFont(), 11, EllesmereUI.GetFontOutlineFlag("questTracker"), false)
    fs:SetWidth(CardInner())
    if color then fs:SetTextColor(color.r, color.g, color.b, 1) else fs:SetTextColor(1, 1, 1, 1) end
    fs:SetText(text)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -y)
    fs:Show()
    return 15
end

-- One reward: its icon with the quality border and count, its name beside it
-- in the quality color; returns the row's height.
local function CardReward(e, y)
    cUsedR = cUsedR + 1
    local t = cRewards[cUsedR]
    if not t then
        t = CreateFrame("Frame", nil, card)
        t:SetSize(CARD_ICON, CARD_ICON)
        t.icon = t:CreateTexture(nil, "ARTWORK")
        t.icon:SetAllPoints()
        t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        t.quality = EllesmereUI.MakeBorder(t, 0, 0, 0, 1)
        t.count = t:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        t.count:SetPoint("BOTTOMRIGHT", 1, 0)
        t.name = t:CreateFontString(nil, "OVERLAY")
        t.name:SetPoint("LEFT", t, "RIGHT", 6, 0)
        t.name:SetWidth(CardInner() - CARD_ICON - 6)
        t.name:SetJustifyH("LEFT")
        t.name:SetWordWrap(false)
        cRewards[cUsedR] = t
    end
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD, -y)
    local c = e.quality and ColorManager.GetColorDataForItemQuality(e.quality)
    if c then t.quality:SetColor(c.r, c.g, c.b, 1) else t.quality:SetColor(0, 0, 0, 1) end
    t.icon:SetTexture(e.texture)
    t.count:SetText(CountText(e))
    StyleText(t.name, 11)
    t.name:SetText(e.name or RETRIEVING_DATA)
    if c then t.name:SetTextColor(c.r, c.g, c.b) else t.name:SetTextColor(1, 1, 1) end
    t:Show()
    return CARD_ICON
end

local FillCard

-- An uncached reward came in: fill the card again while it still shows that quest.
local function RefillCard(shown)
    if not (card and cardOwner and cardQuest == shown and card:IsShown()) then return end
    if FillCard() then EllesmereUI.PaintTooltipLook(card) end
end

-- Lays the card out for cardQuest; false when the quest is not in the log
-- (a world quest watched from elsewhere is in none and needs none).
function FillCard()
    local id = cardQuest
    local logIndex = id and C_QuestLog.GetLogIndexForQuestID(id)
    if not logIndex and not (id and C_QuestLog.IsWorldQuest and C_QuestLog.IsWorldQuest(id)) then return false end
    cUsedT, cUsedP, cUsedM, cUsedR = 0, 0, 0, 0
    local dr, dg, db, da = Dim()

    -- Header: the bar runs from the title's top to the meta line's bottom.
    StyleText(cardTitle, 13)
    StyleText(cardLevel, 11)
    StyleText(cardMeta, 11)
    cardTitle:SetText(C_QuestLog.GetTitleForQuestID(id) or "")
    PaintMeta(id, cardBar, cardLevel, cardMeta)
    local barH = math.ceil(cardTitle:GetStringHeight()) + 16
    cardBar:SetHeight(barH)
    local y = CARD_PAD + barH + 10

    -- Objectives, or the log's objective summary for a quest that lists none.
    local any = false
    local objectives = C_QuestLog.GetQuestObjectives(id) or {}
    for _, o in ipairs(objectives) do
        if o.text and o.text ~= "" then
            any = true
            CardMark(o.finished, y)
            if o.finished then
                y = y + CardText(o.text, 18, y, 12, dr, dg, db, da) + 3
            else
                y = y + CardText(o.text, 18, y, 12, 1, 1, 1) + 3
            end
        end
    end
    if not any and logIndex then
        local _, objectivesText = GetQuestLogQuestText(logIndex)
        if objectivesText and objectivesText ~= "" then
            y = y + CardText(objectivesText, 0, y, 12, dr, dg, db, da) + 3
            any = true
        end
    end
    -- The gold it still asks for, as the tracker's row shows it.
    local gold = not C_QuestLog.IsComplete(id) and not C_QuestLog.IsFailed(id)
        and EQT.GoldText(C_QuestLog.GetRequiredMoney(id))
    if gold then
        CardMark(false, y)
        y = y + CardText(gold, 18, y, 12, 1, 1, 1) + 3
        any = true
    end

    -- The party's progress in a group (the game's own lines, the player left out).
    if IsInGroup() then
        local data = C_TooltipInfo.GetQuestPartyProgress(id, true, true)
        local lines = data and data.lines
        if lines and #lines > 0 then
            if any then y = y + 8 end
            y = y + CardSection(PARTY, y)
            for i = 1, math.min(#lines, CARD_PARTY_MAX) do
                local text = lines[i].leftText
                if type(text) == "string" and (EllesmereUI.IsSecret(text) or text ~= "") then
                    y = y + CardPartyLine(text, lines[i].leftColor, y)
                end
            end
            any = true
        end
    end

    -- Rewards: XP and money on one line, then one row per reward and choice.
    local r = EQT.QuestRewards(id)
    if r then
        if any then y = y + 8 end
        y = y + CardSection(QUEST_REWARDS, y)
        local xp = r.xp > 0 and BONUS_OBJECTIVE_EXPERIENCE_FORMAT:format(r.xp) or nil
        local money = r.money > 0 and GetMoneyString(r.money) or nil
        if xp or money then
            local line = (xp and money) and (xp .. "   " .. money) or xp or money
            y = y + CardText(line, 0, y, 12, 1, 1, 1) + 5
        end
        for _, e in ipairs(r.rewards) do y = y + CardReward(e, y) + 4 end
        if #r.choices > 0 then
            y = y + 2 + CardText(REWARD_CHOICES, 0, y + 2, 11, dr, dg, db, da) + 5
            for _, e in ipairs(r.choices) do y = y + CardReward(e, y) + 4 end
        end
        for _, list in ipairs({ r.rewards, r.choices }) do
            for _, e in ipairs(list) do
                if not e.name then EQT.OnRewardLoad(e, function() RefillCard(id) end) end
            end
        end
    end

    for i = cUsedT + 1, #cTexts do cTexts[i]:Hide() end
    for i = cUsedP + 1, #cParty do cParty[i]:Hide() end
    for i = cUsedM + 1, #cMarks do cMarks[i]:Hide() end
    for i = cUsedR + 1, #cRewards do cRewards[i]:Hide() end
    card:SetSize(CARD_W, y + CARD_PAD - 3)
    return true
end

-- Beside the tracker, level with the quest's title row (never above the
-- tracker's top edge), on the side facing the screen centre. With `beside`:
-- beside that frame instead, on its right while the card fits there, else on
-- its left (as Blizzard places its quest log tooltip). False while either
-- frame is not laid out.
local function PlaceCard(line, beside)
    local tracker = beside or _G.EUI_CustomQuestTracker
    local top = line:GetTop()
    local left, right, tTop
    if tracker then left, right, tTop = tracker:GetLeft(), tracker:GetRight(), tracker:GetTop() end
    if not (top and left and right and tTop) then return false end
    local ts, cs = tracker:GetEffectiveScale(), card:GetEffectiveScale()
    local y = math.min(top * line:GetEffectiveScale(), tTop * ts) / cs
    local screenW = UIParent:GetWidth() * UIParent:GetEffectiveScale()
    local onLeft
    if beside then
        onLeft = right * ts + (8 + CARD_W) * cs > screenW
    else
        onLeft = (left + right) / 2 * ts > screenW / 2
    end
    card:ClearAllPoints()
    if onLeft then
        card:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", left * ts / cs - 8, y)
    else
        card:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", right * ts / cs + 8, y)
    end
    return true
end

local function BuildCard()
    card = CreateFrame("Frame", nil, UIParent)
    card:SetFrameStrata("TOOLTIP")
    card:SetClampedToScreen(true)
    card:SetSize(CARD_W, 60)
    card:Hide()
    EllesmereUI.MakeTooltipLook(card)
    cardBar = card:CreateTexture(nil, "ARTWORK")
    cardBar:SetWidth(2)
    cardBar:SetPoint("TOPLEFT", CARD_PAD, -CARD_PAD)
    cardTitle = card:CreateFontString(nil, "OVERLAY")
    cardTitle:SetTextColor(1, 1, 1)
    cardTitle:SetJustifyH("LEFT")
    cardTitle:SetWordWrap(true)
    cardTitle:SetMaxLines(2)
    cardTitle:SetWidth(CardInner() - 10)
    cardTitle:SetPoint("TOPLEFT", cardBar, "TOPRIGHT", 8, 0)
    cardLevel = card:CreateFontString(nil, "OVERLAY")
    cardLevel:SetJustifyH("LEFT")
    cardLevel:SetPoint("BOTTOMLEFT", cardBar, "BOTTOMRIGHT", 8, 0)
    cardMeta = card:CreateFontString(nil, "OVERLAY")
    cardMeta:SetTextColor(Dim())
    cardMeta:SetJustifyH("LEFT")
    cardMeta:SetPoint("BOTTOMLEFT", cardLevel, "BOTTOMRIGHT", 0, 0)
end

-- The custom tracker's quest hover (line: the quest's title row): the card
-- beside the tracker, filled for that quest; a hover on another quest fills
-- it again where it stands. None while Quest Details is open (owner
-- 2026-11-27: the card hides as the window opens, in the same spot beside the
-- tracker); one fading out counts as closed.
-- beside: another frame the card stands beside (the World Map's quest log:
-- Blizzard Skins+ hands the hovered quest row and the log). Quest Details,
-- which opens beside the tracker, holds back only the tracker's own card.
function EQT.ShowQuestCard(line, id, beside)
    if not (line and id) then return end
    if not beside and win and win:IsShown() and not (M and M.Departing(win)) then return end
    if not card then BuildCard() end
    cardQuest, cardOwner, cardBeside = id, line, beside
    card:SetScale(EllesmereUI.TooltipFontScale())
    if not (FillCard() and PlaceCard(line, beside)) then
        cardOwner, cardBeside = nil, nil
        EllesmereUI.HideTooltipFrame(card, true)
        return
    end
    EllesmereUI.ShowTooltipFrame(card)
end

-- instant: no fade-out (Quest Details opening over it).
function EQT.HideQuestCard(instant)
    cardOwner, cardBeside = nil, nil
    if card then EllesmereUI.HideTooltipFrame(card, instant) end
end

-- The row the card is up for, its quest and, third, the frame it stands
-- beside when that row is not the tracker's (nil for the tracker's); nil
-- while no card is up (hidden, fading out or never shown). Read by the
-- tracker, which hides the card when its row goes (tester report 2026-11-30: a
-- row that went with the cursor on it never sent its leave, and the card
-- stayed until a reload), and leaves a card beside another frame alone.
function EQT.QuestCardOwner()
    if card and cardOwner and card:IsShown() then return cardOwner, cardQuest, cardBeside end
end
