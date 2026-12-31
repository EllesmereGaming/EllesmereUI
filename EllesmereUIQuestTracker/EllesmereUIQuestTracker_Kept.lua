if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
-- EllesmereUIQuestTracker_Kept.lua
--
-- Retail's share of our own quest tracker's mute. Blizzard's scenario block
-- and its zone widgets stay Blizzard's own and stay visible over the muted
-- tracker (EQT.SetKept in the skin file); this file decides when, keeps the
-- scenario block readable (inside a scenario the muted tracker's line font is
-- 1 px only while a muted module lays out), makes them one panel with our list
-- as they are one tracker under the skin (the headers' look, the list under
-- them, one background, Blizzard's tracker docked on the list), switches the
-- mouse of Blizzard's bonus objective and world quest blocks off again after
-- each of their layout passes, places Blizzard's invisible auto quest pop-up
-- blocks over our list's rows for them, hides our list where Blizzard's own
-- tracker is hidden by rules our frame cannot join, and holds the test of a
-- header our secure overlay may click.
--
-- Nothing here calls Blizzard's tracker code, writes a field on one of its
-- tables or sets a script on one of its frames: it reads rects and shown
-- states, anchors frames of ours to Blizzard's modules to hear their size
-- change and post-hooks the kept modules' EndLayout, the muted modules'
-- BeginLayout and EndLayout (the line font) and the two calls that change the
-- tracker's roleset filter; the pop-up blocks alone are moved and sized
-- (native calls). What it asks of Blizzard's frames goes through the
-- files that do the same for the skinned tracker: native alpha and mouse
-- calls and the header look through the skin file, the tracker's spot through
-- the position file. Nothing runs until EQT.InitCustom has built our tracker
-- (EQT.InitRetail).
-------------------------------------------------------------------------------
local _, ns = ...
if EllesmereUI.IS_FOREVER == true then return end
local EQT = ns.EQT
local IsSecret = EllesmereUI.IsSecret

-- Further retail files add their own start here (run by EQT.InitRetail).
EQT.retailInits = {}

-------------------------------------------------------------------------------
-- The muted tracker's line font. Blizzard builds a block (our overlay's click
-- target) only for what fits its height, so the line font is 1 px while no
-- scenario shows; inside one the scenario block's objective lines draw with
-- that same font object, so it keeps Blizzard's own size there and is 1 px only
-- while a muted module lays out (EQT.KeptModule). The header font is never
-- touched here: module headers have a fixed height, and the kept modules'
-- headers draw with it.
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

-- In a scenario the line font is 1 px only while a muted module lays out, so its
-- quests still fit and get the blocks and buttons our rows click.
function EQT.KeptModule(module)
    if not (module.BeginLayout and module.EndLayout) then return end
    local laying = false
    hooksecurefunc(module, "BeginLayout", function()
        if shrunk then return end
        laying = true
        Shrink(_G.ObjectiveTrackerLineFont)
        -- Blizzard's layout cut short by an error never reaches EndLayout: the flush
        -- puts the font back then.
        EQT.KeptPopupsDirty()
    end)
    hooksecurefunc(module, "EndLayout", function()
        if not laying then return end
        laying = false
        if shrunk then return end
        for obj, s in pairs(held) do PutBack(obj, s) end
    end)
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
-- battle, the game rule that turns the objective tracker off, and its rolesets.
-------------------------------------------------------------------------------
local petBattle = false
-- 12.2 CHANGE [training room]: Blizzard's tracker hides itself inside a
-- training room, and ours follows (the gates are below, at the events).
local trainingRoom = false
-- Blizzard's tracker is hidden while one of its rolesets is filtered; ours follows.
local rolesetHidden = false

function EQT.RetailBlocked()
    if petBattle or trainingRoom or rolesetHidden then return true end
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
-- One panel. On Blizzard's skinned tracker the scenario block is the first
-- section of the tracker: its header in the skin's look, the tracker's
-- background behind it, Blizzard's own art inside it. Under our own tracker it
-- is handled the same way:
--   - the kept modules' headers take the skin's header look (the skin file's
--     own code, EQT.SkinKeptHeaders), without the line under it;
--   - Blizzard's muted tracker stands where the kept frames open our list's
--     area (the dock: EQT.DockBlizzardTracker in the position file, the route
--     the skinned tracker's Unlock Mode mover takes), and follows a list the
--     player moves;
--   - the list starts under them (frame.keptPush, read by Place and the
--     height formula in the tracker's file) and its background reaches up
--     over them, so both are one panel. Kept frames that do not stand on the
--     list (it is empty and hidden, grows up, or Blizzard still places its
--     tracker itself) get the same background on a frame of their own.
-- In a Mythic+ key the skinned tracker draws no background, so none is drawn
-- behind the kept frames here either.
-------------------------------------------------------------------------------
local GAP = 10                  -- Blizzard's own spacing between two modules
local PAD_L, PAD_R = 6, 11      -- the skin's background around Blizzard's tracker
local PAD_B = 15                -- and under its last module
local PAD_TITLE = 8             -- our header's title in the list (PAD in the tracker's file)
local DOCK_L = 18               -- a docked tracker's inset: its scenario box looks centered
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

local uL, uR, uT, uB    -- the union of the kept frames on screen (uL nil: none)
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

local function Measure()
    uL = nil
    Join(_G.ScenarioObjectiveTracker)
    Join(_G.UIWidgetObjectiveTracker)
end

-- Blizzard's invisible pop-up blocks over our rows for them, mouse on, so a click
-- runs Blizzard's code; mouse off while the row is hidden, scrolled out or gone.
-- Whether the block already stands where it goes (Blizzard re-anchors it at
-- each of its layouts, so its own anchor and size are read, never a memo).
local function PlacedAt(block, row, x, w, h)
    if block:GetNumPoints() ~= 1 then return false end
    local p, rel, rp, px, py = block:GetPoint(1)
    local bw, bh = block:GetSize()
    if IsSecret(px) or IsSecret(py) or IsSecret(bw) or IsSecret(bh) then return false end
    return p == "TOPLEFT" and rel == row and rp == "TOPLEFT" and math.abs(px - x) < 0.01 and py == 0
        and math.abs(bw - w) < 0.01 and math.abs(bh - h) < 0.01
end

local function PlacePopups(module, shown)
    local used = module and module.usedBlocks
    local blocks = type(used) == "table" and used[POPUP_TEMPLATE]
    if type(blocks) ~= "table" then return end
    for _, block in pairs(blocks) do
        if type(block) == "table" and block.SetPoint and block:IsProtected() then
            -- A protected block is never moved from addon code: it keeps
            -- Blizzard's spot with its mouse off (that only out of combat).
            if InCombatLockdown() then
                ns.CombatQueue.Defer("EQT_KeptPopups", MarkDirty)
            else
                EQT.KeptMouse(block, false)
            end
        elseif type(block) == "table" and block.SetPoint then
            local row = shown and block.questID and EQT.PopupRow(block.questID)
            if row and EQT.CustomRows.InView(row) then
                local s = row:GetEffectiveScale() / block:GetEffectiveScale()
                local x, w, h = -(row.popX or 0) * s, (row.spanW + (row.popX or 0)) * s, row.spanH * s
                if not PlacedAt(block, row, x, w, h) then
                    block:ClearAllPoints()
                    block:SetPoint("TOPLEFT", row, "TOPLEFT", x, 0)
                    block:SetSize(w, h)
                end
                EQT.KeptMouse(block, true)
            else
                EQT.KeptMouse(block, false)
            end
        end
    end
end

local function PlaceAllPopups()
    local frame = _G.EUI_CustomQuestTracker
    if not frame then return end
    local shown = keptShown and frame:IsVisible()
    PlacePopups(_G.QuestObjectiveTracker, shown)
    PlacePopups(_G.CampaignQuestObjectiveTracker, shown)
end

-- Where the list's area starts: its left edge, and the top edge of the box it
-- fills (growing down that is its own top without the push; growing up, its
-- bottom edge plus the area's height).
local function AreaStart(frame)
    local l, t, b = frame:GetLeft(), frame:GetTop(), frame:GetBottom()
    if not (l and t and b) then return end
    local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if EQT.Cfg("customGrowUp") == true then
        return l * s, b * s + (EQT.Cfg("customMaxHeight") or 450)
    end
    return l * s, t * s + frame.keptPush
end

-- Blizzard's tracker's left, right and top, and where its first module
-- starts: under its master header, which never shows over a muted tracker.
local function BlizzardBox()
    local otf = _G.ObjectiveTrackerFrame
    local l, r, t = Rect(otf)
    if not l then return end
    local first = t
    local _, _, _, hb = Rect(otf.HeaderMenu or otf.Header)
    if hb and hb < t then first = hb end
    return l, r, t, first
end

-- The dock. Blizzard's tracker stands right when its first module starts on
-- the area's top edge, DockInset in from its left edge (PAD_L for a list
-- nobody moved). A list the player never moved keeps the place it took from Blizzard's
-- tracker, whose insets differ a little by style and option, so standing
-- near counts as docked; once the player has moved the list in Unlock Mode
-- (customDock, saved with the profile) it is followed exactly. A tracker
-- Blizzard's own container still places cannot be moved: for a moved list
-- its spot is saved into the Edit Mode layout, which frees it at the next
-- reload (the position file offers one for a move made this session). A list
-- an Unlock Mode link places counts as placed (the link is the player's move,
-- though it saves no spot of the list's own) and is followed exactly where the
-- link has it.
local userMove = false  -- an Unlock Mode session just saved another spot for the list
-- The spot last asked for while the tracker could not take it, and where the
-- tracker stood then.
local heldX, heldY, heldL, heldT

-------------------------------------------------------------------------------
-- On one of Blizzard's preset Edit Mode layouts Blizzard's tracker can never
-- take the list's spot (a preset cannot be saved), so the list takes
-- Blizzard's instead (owner pick 2026-12-16): placed by number where that
-- tracker's panel stands (EQT.BlizzardPanel, read only), its max height that
-- panel's, nothing docked or written; Unlock Mode shows the Blizzard-owned
-- "Move via Blizz Edit Mode" overlay over it in place of its mover. Leaving
-- the preset, a layout the player made while it was active (saved from Edit
-- Mode, their move in it) keeps the list where it followed; an older layout
-- sends it back to its own spot.
-------------------------------------------------------------------------------
local follow = {
    on = false,     -- the list follows Blizzard's tracker
    due = true,     -- the active layout is to be read again
    known = nil,    -- the player's own layouts at the last read on a preset
    scratch = {},
    pt = {},        -- the spot handed to Place (reused)
}

function EQT.Following() return follow.on end

function EQT.FollowMaxH()
    if not (follow.on and follow.h) then return nil end
    return math.max(100, math.min(1200, math.floor(follow.h + 0.5)))
end

function EQT.FollowSpot()
    if not follow.on then return nil end
    local left, top, _, h = EQT.BlizzardPanel()
    if not left then return nil end
    follow.x, follow.y, follow.h = math.floor(left + 0.5), math.floor(top + 0.5), h
    local p = follow.pt
    if EQT.Cfg("customGrowUp") == true then
        p.point, p.relPoint, p.x, p.y = "BOTTOMLEFT", "BOTTOMLEFT", follow.x, follow.y - EQT.FollowMaxH()
    else
        p.point, p.relPoint, p.x, p.y = "TOPLEFT", "BOTTOMLEFT", follow.x, follow.y
    end
    return p
end

-- The active layout read when due (a layout event), then the list placed
-- again when Blizzard's panel moved (its column laid out anew).
local function Follow()
    if EllesmereUI._unlockActive or EllesmereUI.EditModeOpen() then return end
    local owed = false  -- the active layout changed: place the list again
    if follow.due then
        local preset, key = EQT.EditModeLayoutState(follow.scratch)
        if preset ~= nil then
            follow.due = false
            if preset ~= follow.on then
                if not preset and key and follow.known and not follow.known[key] and follow.x then
                    EQT.Set("customPos", { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = follow.x, y = follow.y })
                end
                follow.on = preset
                owed = true
            end
            if preset then follow.known, follow.scratch = follow.scratch, follow.known or {} end
        end
    end
    if not owed then
        if not follow.on then return end
        local left, top, _, h = EQT.BlizzardPanel()
        if not left or (follow.x and math.abs(math.floor(left + 0.5) - follow.x) < 1
            and math.abs(math.floor(top + 0.5) - follow.y) < 1 and math.abs(h - follow.h) < 1) then
            return
        end
    end
    -- In a fight too: only the secure quest buttons wait for its end (SyncItems).
    EQT.SyncPosition()
end

-- A placed list that Blizzard's tracker follows (never on a preset layout).
local function Docked()
    return not follow.on and (EQT.Cfg("customDock") == true or EllesmereUI.IsUnlockAnchored("EQT_Tracker"))
end

-- As far in as the list leaves room for, so the tracker never passes its right edge.
local function DockInset(frame, trackerW)
    local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return math.max(PAD_L, math.min(DOCK_L, frame:GetWidth() * s - trackerW))
end

-- Where a list its tracker is docked to stands: a reset position lands there again.
function EQT.DockedLeft()
    local otf, frame = _G.ObjectiveTrackerFrame, _G.EUI_CustomQuestTracker
    if not (frame and Docked()) or otf:IsInDefaultPosition() then return end
    local l, w = otf:GetLeft(), otf:GetWidth()
    if not (l and w) or IsSecret(l) or IsSecret(w) then return end
    local s = otf:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return l * s - DockInset(frame, w * s)
end

local function Dock(frame)
    if EllesmereUI._unlockActive or EllesmereUI.EditModeOpen() then return false end
    -- Following Blizzard's tracker: nothing to dock.
    if follow.on then return false end
    local aL, aT = AreaStart(frame)
    local oL, oR, oT, first = BlizzardBox()
    -- Not measurable yet (Blizzard's tracker shows nothing): a move still
    -- owed stays owed.
    if not (aL and oL) then return false end
    local prompt = userMove
    local moved = Docked()
    local want = moved and DockInset(frame, oR - oL) or PAD_L
    local inset, drop = oL - aL, aT - first
    if math.abs(inset - want) < 1.5 and math.abs(drop) < 1.5 then
        userMove = false
        return false
    end
    if not moved and inset > -1.5 and inset < 24 and drop > -2 and drop < 60 then return false end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("EQT_KeptDock", MarkDirty)
        return false
    end
    userMove = false
    local x, y = aL + want, aT + (oT - first)
    -- Asked before and not taken (Blizzard's container holds the tracker, or
    -- its layout is a preset): not asked again for the same spot while the
    -- tracker stands where it stood.
    if not prompt and heldX and math.abs(heldX - x) < 0.5 and math.abs(heldY - y) < 0.5
        and math.abs(heldL - oL) < 0.5 and math.abs(heldT - oT) < 0.5 then
        return false
    end
    local res = EQT.DockBlizzardTracker(x, y, moved, prompt, want - PAD_L)
    if res == "held" then
        heldX, heldY, heldL, heldT = x, y, oL, oT
        return false
    end
    heldX = nil
    return true
end

-- How far the kept frames reach into the list's area from its top edge, 0
-- while they do not (or in Unlock Mode, which shows the whole area).
local function Push(frame)
    if EllesmereUI._unlockActive or not uL then return 0 end
    local l, r = frame:GetLeft(), frame:GetRight()
    local _, top = AreaStart(frame)
    if not (l and r and top) then return 0 end
    local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    l, r = l * s, r * s
    local area = EQT.Cfg("customMaxHeight") or 450
    if uL >= r or uR <= l or uB >= top or uT <= top - area then return 0 end
    return math.max(0, math.min(math.floor(top - uB + GAP + 0.5), area))
end

-------------------------------------------------------------------------------
-- The background. Standing on the list, the kept frames take the list's own
-- background: its holder reaches up over them (and right, past a list
-- narrower than Blizzard's tracker). Elsewhere a frame of ours carries the
-- same paint behind them, sized as the skin sizes its background.
-------------------------------------------------------------------------------
local panel             -- the kept frames' own background
local lookDirty = true  -- the headers' look and the panel's paint are owed

local function Extend(frame, up, right)
    if frame.keptUp == up and frame.keptRight == right then return end
    frame.keptUp, frame.keptRight = up, right
    local holder = frame.bgHolder
    holder:ClearAllPoints()
    if up == 0 and right == 0 then
        holder:SetAllPoints(frame)
    else
        holder:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, up)
        holder:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", right, 0)
    end
    EQT.RefitChrome(holder)
end

local function PaintPanel()
    local c = EQT.DB()
    local a, gc = c.bgAlpha or 0.5, c.bgGradientColor
    EllesmereUI.Gradient.Solid(panel.bg,
        c.bgGradientEnabled and (c.bgGradientDir == "VERTICAL" and "VERTICAL" or "HORIZONTAL") or nil,
        c.bgR or 0, c.bgG or 0, c.bgB or 0, a, gc and gc.r or 0.20, gc and gc.g or 0.20, gc and gc.b or 0.80, a)
    local lr, lg, lb = EQT.GetLineRGB()
    panel.line:SetColorTexture(lr, lg, lb, EQT.GetLineAlpha())
    -- Below Header is a line under our own header: this panel has none.
    panel.line:SetShown(c.showTopLine ~= false and c.topLinePos ~= "below")
    EQT.ApplyChrome(panel, panel.bg, panel.line)
end

local function ShowPanel(l, r, t, b)
    if not panel then
        -- Under Blizzard's modules.
        panel = CreateFrame("Frame", nil, UIParent)
        panel:SetFrameStrata("LOW")
        local otf = _G.ObjectiveTrackerFrame
        panel:SetFrameLevel(math.max(0, (otf and otf:GetFrameLevel() or 1) - 1))
        panel.bg = panel:CreateTexture(nil, "BACKGROUND")
        panel.bg:SetAllPoints()
        panel.line = panel:CreateTexture(nil, "BORDER")
        panel.line:SetPoint("TOPLEFT")
        panel.line:SetPoint("TOPRIGHT")
        panel.line:SetHeight(1)
        panel.painted = false
    end
    if panel.l ~= l or panel.r ~= r or panel.t ~= t or panel.b ~= b then
        panel.l, panel.r, panel.t, panel.b = l, r, t, b
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
        panel:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMLEFT", r, b)
    end
    panel:Show()
    if not panel.painted then
        panel.painted = true
        PaintPanel()
    else
        EQT.RefitChrome(panel)
    end
end

local function Panels(frame)
    local oL, oR, _, first = BlizzardBox()
    local kept = keptShown and uL ~= nil and oL ~= nil
    -- A key: bare, as under the skinned tracker.
    local bare = kept and C_ChallengeMode.IsChallengeModeActive()
    local s = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    -- What the dock moved the tracker in: that much more on its left, less on its right.
    local dockIn = 0
    if kept and Docked() and frame:GetLeft() then
        local extra = DockInset(frame, oR - oL) - PAD_L
        if math.abs(oL - frame:GetLeft() * s - PAD_L - extra) < 1.5 then dockIn = extra end
    end
    -- The kept titles start where the list's does: PAD_TITLE in from the left
    -- edge of the background they stand on (the list, or the panel below).
    local edge = kept and oL - PAD_L - dockIn
    local merged = false
    if kept and frame:IsShown() and frame.keptPush > 0 and EQT.Cfg("customGrowUp") ~= true then
        local fl, fr = frame:GetLeft(), frame:GetRight()
        if fl and fr then
            local inset = oL - fl * s
            -- Blizzard's tracker starts anywhere inside the list: one background (a wider list too).
            if inset > -1.5 and inset < (fr - fl) * s then
                edge = fl * s
                if not bare then
                    merged = true
                    Extend(frame, frame.keptPush, math.max(0, math.floor(oR + PAD_R - dockIn - fr * s + 0.5)))
                end
            end
        end
    end
    if not merged then Extend(frame, 0, 0) end
    if edge then EQT.AlignKeptTitles(edge + PAD_TITLE * s) end
    -- On a frame of their own: never under Background on Hover, which shows
    -- the list's background only while the list is hovered.
    if kept and not bare and not merged and not EQT.Cfg("customBgHover") then
        -- From where Blizzard's first module starts, as the skin's does; kept
        -- frames that start lower (zone widgets, no scenario) are covered from just above their own top.
        ShowPanel(oL - PAD_L - dockIn, oR + PAD_R - dockIn, math.min(first, uT + 4), uB - PAD_B)
    elseif panel then
        panel:Hide()
    end
end

-- The headers' look or the background's paint changed (the tracker's own
-- ApplyBackground and RefreshFonts): applied again at the next flush.
function EQT.KeptLook()
    lookDirty = true
    MarkDirty()
end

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
    -- The kept headers in the skin's look; between changes of it, only their
    -- minimize buttons (Blizzard draws them again).
    if lookDirty then
        lookDirty = false
        if panel then panel.painted = false end
        EQT.SkinKeptHeaders()
    else
        EQT.SkinKeptHeaders(true)
    end
    -- On a preset layout the list onto Blizzard's tracker instead (Follow).
    Follow()
    Measure()
    -- Blizzard's tracker onto the list's area; moved, the kept frames are
    -- measured where they stand now.
    if Dock(frame) then Measure() end
    -- A list an Unlock Mode link places moves down through its link (the
    -- extra offset InitRetail registers), never off it.
    local push = keptShown and Push(frame) or 0
    -- The list's width too: capped to Blizzard's spot (EQT.ListWidth), unreadable before login.
    if math.abs(push - frame.keptPush) >= 1 or math.abs(EQT.ListWidth() - frame:GetWidth()) >= 1 then
        -- In a fight too: only the secure quest buttons wait for its end (SyncItems).
        frame.keptPush = push
        -- From its new spot the frame's old height may reach past the
        -- screen's edge, which would hold it back (it is clamped): the
        -- area's new height first.
        local cap = EQT.CustomListHeight(math.huge)
        if frame:GetHeight() > cap then frame:SetHeight(cap) end
        EQT.SyncPosition()
    end
    Panels(frame)
    PlaceAllPopups()
end

-- One flush on the next frame, after Blizzard's own layout of that frame; a
-- frame that only asked for the pop-up blocks (a scroll) runs only that part.
local full = false
flush:SetScript("OnUpdate", function(self)
    self:Hide()
    if not shrunk then for obj, s in pairs(held) do PutBack(obj, s) end end
    if full then
        full = false
        Flush()
    else
        PlaceAllPopups()
    end
end)

function MarkDirty()
    full = true
    flush:Show()
end
EQT.KeptDirty = MarkDirty

function EQT.KeptPopupsDirty()
    flush:Show()
end

-- A muted module placed a block (the skin's AddBlock hook): it is muted once
-- more a frame later, after Blizzard has finished that block.
function EQT.KeptSweep(module)
    sweep[module] = true
    flush:Show()
end

-- A frame of ours stretched over one of Blizzard's modules: its size change
-- is that module's, heard without a script on Blizzard's frame; a kept module's
-- show or hide through a post-hook on its EndLayout.
local function Watch(module, kept)
    if not module then return end
    local s = CreateFrame("Frame", nil, UIParent)
    s:SetPoint("TOPLEFT", module, "TOPLEFT")
    s:SetPoint("BOTTOMRIGHT", module, "BOTTOMRIGHT")
    s:SetScript("OnSizeChanged", MarkDirty)
    -- A kept module shown or hidden at the same size (a delve's end) changes no size.
    if kept and module.EndLayout then
        local was = module:IsShown()
        hooksecurefunc(module, "EndLayout", function(m)
            local now = m:IsShown()
            if now ~= was then was = now; MarkDirty() end
        end)
    end
end

-- The list's saved spot and box, as one comparable value (session edges only).
local function SpotKey()
    local p = EQT.Cfg("customPos")
    return (p and (tostring(p.point) .. ":" .. tostring(p.relPoint) .. ":" .. tostring(p.x) .. ":" .. tostring(p.y)) or "-")
        .. ":" .. tostring(EQT.Cfg("customWidth")) .. ":" .. tostring(EQT.Cfg("customMaxHeight"))
        .. ":" .. tostring(EQT.Cfg("customGrowUp"))
        -- Linking or unlinking the list moves it too (the link is kept by Unlock Mode).
        .. ":" .. tostring(EllesmereUI.IsUnlockAnchored("EQT_Tracker"))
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
        if event == "PLAYER_ENTERING_WORLD" then follow.due = true end
    elseif event == "EDIT_MODE_LAYOUTS_UPDATED" then
        -- Another layout may take the spot the last one refused, or be a
        -- preset the list follows Blizzard's tracker on.
        heldX = nil
        follow.due = true
    end
    MarkDirty()
end)

function EQT.InitRetail()
    petBattle = C_PetBattles.IsInBattle() and true or false
    for _, e in ipairs({ "PET_BATTLE_OPENING_START", "PET_BATTLE_CLOSE", "PLAYER_ENTERING_WORLD", "SCENARIO_UPDATE",
        "SCENARIO_COMPLETED", "EDIT_MODE_LAYOUTS_UPDATED", "UI_SCALE_CHANGED", "CHALLENGE_MODE_START" }) do
        evt:RegisterEvent(e)
    end
    -- Read again as either side of the filter changes: the tracker's own
    -- rolesets, and the filters Blizzard's UI modes (a pet battle) set and lift.
    local bt = _G.ObjectiveTrackerFrame
    if bt then
        rolesetHidden = bt:IsRolesetFiltered()
        local function Reread()
            local now = bt:IsRolesetFiltered()
            if now ~= rolesetHidden then
                rolesetHidden = now
                EQT.UpdateVisibility()
            end
        end
        hooksecurefunc(bt, "SetRolesets", Reread)
        hooksecurefunc(C_Roleset, "ApplyRolesetFilters", Reread)
    end
    -- Blizzard's tracker laid out again: a list following it moves along, and
    -- Edit Mode's close (which applies the layout) settles a layout read owed.
    EQT.WatchBlizzardTracker(function()
        if follow.on or follow.due then MarkDirty() end
    end)
    -- Unlock Mode's Blizzard-owned overlay stands over the list while it
    -- follows Blizzard's tracker (EUI_UnlockMode_Tools.lua).
    EllesmereUI._QuestTrackerEditModeFrame = function()
        if follow.on and EQT.Cfg("enabled") then return _G.EUI_CustomQuestTracker end
    end
    -- 12.2 CHANGE [training room]: hidden there, as Blizzard's own tracker is.
    if EllesmereUI.IS_122 == true then
        local inRoom = C_TrainingRoom.IsInTrainingRoom()
        trainingRoom = not IsSecret(inRoom) and inRoom and true or false
        evt:RegisterEvent("ENTERED_TRAINING_ROOM")
        evt:RegisterEvent("EXITED_TRAINING_ROOM")
    end
    Watch(_G.ScenarioObjectiveTracker, true)
    Watch(_G.UIWidgetObjectiveTracker, true)
    Watch(_G.BonusObjectiveTracker)
    Watch(_G.WorldQuestObjectiveTracker)
    -- A list linked to another element in Unlock Mode: the link owns its spot,
    -- so the move under the kept frames is folded into the link's own
    -- placement (before its settle check) instead of applied after it. Only
    -- while linked: an unlinked list takes it in Place.
    EllesmereUI._anchorExtraOffset = EllesmereUI._anchorExtraOffset or {}
    EllesmereUI._anchorExtraOffset.EQT_Tracker = function()
        local list = _G.EUI_CustomQuestTracker
        if not list or EllesmereUI._unlockActive or EQT.Cfg("customGrowUp") == true
            or not EllesmereUI.IsUnlockAnchored("EQT_Tracker") then
            return 0, 0
        end
        return 0, -(list.keptPush or 0)
    end
    -- Unlock Mode shows the list's whole area where the player put it (the
    -- tracker's own listener puts a list moved down back on its spot as the
    -- session opens). A session's end may have moved or linked it, so the
    -- test runs afresh, and Blizzard's tracker follows a spot that was saved.
    local spotAtOpen
    EllesmereUI:RegisterUnlockModeListener("EllesmereUIQuestTrackerKept", function(active, closeAction)
        if active then
            spotAtOpen = SpotKey()
        elseif closeAction == "save" and spotAtOpen and SpotKey() ~= spotAtOpen then
            -- The player placed the list: from now on Blizzard's tracker
            -- follows it (saved with the profile).
            if EQT.Cfg("customDock") ~= true then
                EQT.Set("customDock", true)
                -- Placed now: the full width, no longer capped to Blizzard's spot (EQT.ListWidth).
                EQT.SyncPosition()
            end
            userMove = true
        end
        MarkDirty()
    end)
    for _, init in ipairs(EQT.retailInits) do init() end
    MarkDirty()
end
