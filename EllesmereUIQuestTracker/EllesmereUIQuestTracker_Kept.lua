if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
-- EllesmereUIQuestTracker_Kept.lua
--
-- Retail's share of our own quest tracker's mute. Blizzard's scenario block,
-- its zone widgets and its auto quest pop-ups stay Blizzard's own and stay
-- visible over the muted tracker (EQT.SetKept in the skin file); this file
-- decides when, keeps the scenario block readable (the muted tracker's line
-- font is 1 px only outside a scenario), moves our list out from under those
-- frames, switches the mouse of Blizzard's bonus objective and world quest
-- blocks off again after each of their layout passes, hides our list where
-- Blizzard's own tracker is hidden by rules our frame cannot join, and holds
-- the test of a header our secure overlay may click.
--
-- Nothing here calls Blizzard's tracker code, writes a field on one of its
-- tables or sets a script on one of its frames: it reads rects and shown
-- states, anchors frames of ours to Blizzard's modules to hear their size
-- change, and calls native alpha and mouse methods through the skin file.
-- Nothing runs until EQT.InitCustom has built our tracker (EQT.InitRetail).
-------------------------------------------------------------------------------
local _, ns = ...
if EllesmereUI.IS_FOREVER == true then return end
if ns.TRACKER_DEV ~= true then return end   -- RETAIL TRACKER GATE
local EQT = ns.EQT
local IsSecret = EllesmereUI.IsSecret

-- Further retail files add their own start here (run by EQT.InitRetail).
EQT.retailInits = {}

-------------------------------------------------------------------------------
-- The muted tracker's line font. Blizzard builds a block (our overlay's click
-- target) only for what fits its height, so the line font is 1 px while no
-- scenario shows; inside one the scenario block's objective lines draw with
-- that same font object, so Blizzard's own size comes back for as long as it
-- lasts. The header font is never touched here: module headers have a fixed
-- height, and the kept modules' headers draw with it.
--
-- The line font draws through the member fonts of the size family Edit Mode's
-- Text Size last pointed it at, and those members are the family's own: read
-- while it is shrunk, the line font answers our 1 px. So Blizzard's font of
-- every object shrunk here is kept from before our first write to it, and put
-- back from there.
-------------------------------------------------------------------------------
local held = setmetatable({}, { __mode = "k" })   -- font object -> its font before our shrink
local shrunk = false

local function InScenario()
    local v = C_Scenario.IsInScenario()
    if IsSecret(v) then return true end
    return v and true or false
end

-- Keeps a font read just now as Blizzard's own; one that reads our 1 px is no
-- record, so what was kept before stands.
local function Hold(obj, s)
    if s and s.face and s.size and s.size > 1.5 then held[obj] = s end
end

local function PutBack(obj, s)
    pcall(obj.SetFont, obj, s.face, s.size, s.flags or "")
    held[obj] = nil
end

-- family: the size family the line font was just pointed at. Its own font is
-- never written here, so it is what the line font's own should read.
local function Shrink(font, family)
    local snap = EllesmereUI.SnapshotFontObject(font)
    if not snap then return end
    local now = {}
    for alphabet, s in pairs(snap) do
        if alphabet ~= "own" and alphabet ~= "plain" then
            local ok, member = pcall(font.GetFontObjectForAlphabet, font, alphabet)
            if ok and member then
                now[member] = true
                Hold(member, s)
            end
        end
    end
    -- Members of a family the line font has left get Blizzard's font back.
    for obj, s in pairs(held) do
        if obj ~= font and not now[obj] then PutBack(obj, s) end
    end
    local own = family and EllesmereUI.SnapshotFontObject(family)
    Hold(font, own and (own.own or own.plain) or snap.own or snap.plain)
    EllesmereUI.SetFontObjectFace(font, nil, 1)
end

local function ApplyLineFont()
    local font = _G.ObjectiveTrackerLineFont
    if not font then return end
    local want = not InScenario()
    if want == shrunk then return end
    shrunk = want
    if want then
        Shrink(font)
    else
        for obj, s in pairs(held) do PutBack(obj, s) end
    end
end

function EQT.InitTrackerFonts()
    local font = _G.ObjectiveTrackerLineFont
    if not font then return end
    -- Edit Mode's Text Size points the line font at another size family: the
    -- family left behind gets its sizes back, the new one is shrunk.
    hooksecurefunc(font, "SetFontObject", function(self, to)
        if not shrunk then return end
        if type(to) == "string" then to = _G[to] end
        Shrink(self, type(to) == "table" and to.GetFont and to or nil)
    end)
    ApplyLineFont()
end

-------------------------------------------------------------------------------
-- The overlay's click target (EQT.HeaderOpen, asked before a header is armed).
-------------------------------------------------------------------------------
-- Blizzard's own test of a secure click's target: its click action refuses a
-- frame with access constraints, or one that forbids scripted input. A header
-- that fails it is never armed (the row's click is then our own); an answer
-- the game keeps secret counts as refused.
function EQT.HeaderOpen(header)
    if not (header.HasAccessConstraints and header.HasAnyForbiddenAspects and Enum.ForbiddenAspect) then return true end
    local constrained = header:HasAccessConstraints()
    if IsSecret(constrained) or constrained then return false end
    local forbidden = header:HasAnyForbiddenAspects(Enum.ForbiddenAspect.ScriptedInput)
    if IsSecret(forbidden) or forbidden then return false end
    return true
end

-------------------------------------------------------------------------------
-- Where Blizzard's own tracker is hidden by the engine and ours is not: a pet
-- battle, and the game rule that turns the objective tracker off.
-------------------------------------------------------------------------------
local petBattle = false
-- 12.2 CHANGE [training room]: Blizzard's tracker hides itself inside a
-- training room, and ours follows (the gates are below, at the events).
local trainingRoom = false

function EQT.RetailBlocked()
    if petBattle or trainingRoom then return true end
    local rule = Enum.GameRule and Enum.GameRule.ObjectiveTrackerDisabled
    return rule ~= nil and C_GameRules.IsGameRuleActive(rule) == true
end

-------------------------------------------------------------------------------
-- Kept frames follow our tracker's visibility (EQT.KeptVisible, from its
-- UpdateVisibility): hidden by a visibility rule, a raid setting or another
-- module's suppression (a Mythic+ key under Mythic+ Tools), they are muted
-- with the rest of Blizzard's tracker; an empty list of ours does not hide
-- them.
-------------------------------------------------------------------------------
local keptShown         -- nil until the first visibility pass
local MarkDirty         -- defined below

function EQT.KeptVisible(shown)
    if shown == keptShown then return end
    keptShown = shown
    EQT.SetKept(shown)
    MarkDirty()
end

-------------------------------------------------------------------------------
-- Make room. The kept frames stand at the top of Blizzard's tracker, which is
-- where our list starts until the player moves it. Whenever they change, a
-- frame later, the list's area is tested against their rects: while it grows
-- down and they reach into it, it starts under them and loses that much of
-- its height (frame.keptPush, read by Place and the height formula in the
-- tracker's file). A list parked elsewhere, growing up, or placed by an
-- Unlock Mode link is left alone.
-------------------------------------------------------------------------------
local GAP = 8
local POPUP_TEMPLATE = "AutoQuestPopUpBlockTemplate"

-- left, right, top, bottom in UIParent units; nothing for a frame that is not
-- on screen or whose rect cannot be read.
local function Rect(f)
    if not (f and f:IsVisible()) then return end
    local l, r, t, b = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
    if not (l and r and t and b) or IsSecret(l) or IsSecret(r) or IsSecret(t) or IsSecret(b) then return end
    local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return l * s, r * s, t * s, b * s
end

local uL, uR, uT, uB    -- the union being built
local function Join(f)
    local l, r, t, b = Rect(f)
    if not l or t - b < 2 then return end
    if not uL then
        uL, uR, uT, uB = l, r, t, b
    else
        if l < uL then uL = l end
        if r > uR then uR = r end
        if t > uT then uT = t end
        if b < uB then uB = b end
    end
end

local function JoinPopups(module)
    local used = module and module.usedBlocks
    local blocks = type(used) == "table" and used[POPUP_TEMPLATE]
    if type(blocks) ~= "table" then return end
    for _, block in pairs(blocks) do
        if type(block) == "table" then Join(block) end
    end
end

-- How far the kept frames reach into the list's area, 0 while they do not.
local function Push(frame)
    if EllesmereUI._unlockActive or EQT.Cfg("customGrowUp") == true then return 0 end
    uL = nil
    Join(_G.ScenarioObjectiveTracker)
    Join(_G.UIWidgetObjectiveTracker)
    JoinPopups(_G.CampaignQuestObjectiveTracker)
    JoinPopups(_G.QuestObjectiveTracker)
    if not uL then return 0 end
    local l, r, t = frame:GetLeft(), frame:GetRight(), frame:GetTop()
    if not (l and r and t) then return 0 end
    local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    l, r = l * s, r * s
    local area = EQT.Cfg("customMaxHeight") or 450
    -- The list's own top edge, without what it was already moved down by.
    local top = t * s + frame.keptPush
    if uL >= r or uR <= l or uB >= top or uT <= top - area then return 0 end
    return math.max(0, math.min(math.floor(top - uB + GAP + 0.5), area))
end

local popupEvents = false
local sweep = {}        -- modules that placed a block since the last flush (EQT.KeptSweep)
local evt = CreateFrame("Frame")
local flush = CreateFrame("Frame")
flush:Hide()

local function Flush()
    local frame = _G.EUI_CustomQuestTracker
    if not frame then return end
    -- Blizzard hands a block its icon button, and turns a bonus objective or
    -- world quest block's own mouse back on, after the hook that muted the
    -- block: those two modules and every module laid out since are muted
    -- once more.
    local bonus, wq = _G.BonusObjectiveTracker, _G.WorldQuestObjectiveTracker
    if bonus then sweep[bonus] = true end
    if wq then sweep[wq] = true end
    for module in pairs(sweep) do
        sweep[module] = nil
        EQT.SweepModuleMouse(module)
    end
    -- Kept frames that came up while hidden are muted with the rest.
    if keptShown == false then EQT.SetKept(false, true) end
    -- A list an Unlock Mode link places stands where the link puts it: its
    -- spot is not ours to change, so it stays whole.
    local anchored = EllesmereUI.IsUnlockAnchored("EQT_Tracker")
    local push = (keptShown and not anchored) and Push(frame) or 0
    if math.abs(push - frame.keptPush) >= 1 then
        -- The list's quest item buttons are secure and cannot follow it in a
        -- fight: with one up, the move waits for combat to end.
        local _, items = EQT.CustomRows.Mark()
        if items > 0 and InCombatLockdown() then
            ns.CombatQueue.Defer("EQT_KeptPush", MarkDirty)
        else
            frame.keptPush = push
            -- From its new spot the frame's old height may reach past the
            -- screen's edge, which would hold it back (it is clamped): the
            -- area's new height first.
            local cap = EQT.CustomListHeight(math.huge)
            if frame:GetHeight() > cap then frame:SetHeight(cap) end
            EQT.SyncPosition()
        end
    end
    -- A pop-up leaves with its quest: those events only while one is up.
    local popups = GetNumAutoQuestPopUps() > 0
    if popups ~= popupEvents then
        popupEvents = popups
        if popups then
            evt:RegisterEvent("QUEST_REMOVED")
            evt:RegisterEvent("QUEST_TURNED_IN")
            evt:RegisterEvent("QUEST_ACCEPTED")
        else
            evt:UnregisterEvent("QUEST_REMOVED")
            evt:UnregisterEvent("QUEST_TURNED_IN")
            evt:UnregisterEvent("QUEST_ACCEPTED")
        end
    end
end

-- One flush on the next frame, after Blizzard's own layout of that frame.
flush:SetScript("OnUpdate", function(self)
    self:Hide()
    Flush()
end)

function MarkDirty()
    flush:Show()
end
EQT.KeptDirty = MarkDirty

-- A muted module placed a block (the skin's AddBlock hook): it is muted once
-- more a frame later, after Blizzard has finished that block.
function EQT.KeptSweep(module)
    sweep[module] = true
    flush:Show()
end

-- A frame of ours stretched over one of Blizzard's modules: its size change
-- is that module's, heard without a hook or a script on Blizzard's frame.
local function Watch(module)
    if not module then return end
    local s = CreateFrame("Frame", nil, UIParent)
    s:SetPoint("TOPLEFT", module, "TOPLEFT")
    s:SetPoint("BOTTOMRIGHT", module, "BOTTOMRIGHT")
    s:SetScript("OnSizeChanged", MarkDirty)
end

evt:SetScript("OnEvent", function(_, event)
    if event == "PET_BATTLE_OPENING_START" or event == "PET_BATTLE_CLOSE" then
        local now = C_PetBattles.IsInBattle() and true or false
        if now ~= petBattle then
            petBattle = now
            EQT.UpdateVisibility()
        end
        return
    end
    -- 12.2 CHANGE [training room]: its two events (registered behind the gate).
    if EllesmereUI.IS_122 == true and (event == "ENTERED_TRAINING_ROOM" or event == "EXITED_TRAINING_ROOM") then
        trainingRoom = event == "ENTERED_TRAINING_ROOM"
        EQT.UpdateVisibility()
        return
    end
    if event == "PLAYER_ENTERING_WORLD" or event == "SCENARIO_UPDATE" or event == "SCENARIO_COMPLETED" then
        -- In the event itself: Blizzard lays the scenario out a frame later.
        ApplyLineFont()
    end
    MarkDirty()
end)

function EQT.InitRetail()
    petBattle = C_PetBattles.IsInBattle() and true or false
    for _, e in ipairs({ "PET_BATTLE_OPENING_START", "PET_BATTLE_CLOSE", "PLAYER_ENTERING_WORLD", "SCENARIO_UPDATE",
        "SCENARIO_COMPLETED", "EDIT_MODE_LAYOUTS_UPDATED", "UI_SCALE_CHANGED" }) do
        evt:RegisterEvent(e)
    end
    -- 12.2 CHANGE [training room]: hidden there, as Blizzard's own tracker is.
    if EllesmereUI.IS_122 == true then
        local inRoom = C_TrainingRoom.IsInTrainingRoom()
        trainingRoom = not IsSecret(inRoom) and inRoom and true or false
        evt:RegisterEvent("ENTERED_TRAINING_ROOM")
        evt:RegisterEvent("EXITED_TRAINING_ROOM")
    end
    Watch(_G.ScenarioObjectiveTracker)
    Watch(_G.UIWidgetObjectiveTracker)
    Watch(_G.BonusObjectiveTracker)
    Watch(_G.WorldQuestObjectiveTracker)
    -- Unlock Mode shows the list's whole area where the player put it (the
    -- tracker's own listener puts a list moved down back on its spot as the
    -- session opens). A session's end may have moved or linked it, so the
    -- test runs afresh.
    EllesmereUI:RegisterUnlockModeListener("EllesmereUIQuestTrackerKept", function(active)
        if not active then MarkDirty() end
    end)
    for _, init in ipairs(EQT.retailInits) do init() end
    MarkDirty()
end
