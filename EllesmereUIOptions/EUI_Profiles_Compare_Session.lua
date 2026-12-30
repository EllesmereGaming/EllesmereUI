if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Profiles_Compare_Session.lua
--
--  Compare Profiles: Hold to Peek, the previews of what only B has, the
--  hooks, Start and End, the picker.
--  Loads after EUI_Profiles_Compare_Map.lua; reads ns._compareInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._compareInternals
-- EUI_Profiles_Compare.lua or an earlier part of it failed to load.
if not I or I.broken then return end
I.broken = true

local PP = EllesmereUI.PanelPP
local L = EllesmereUI.L
local AlignCopy, ApplyOverrides, BuildCopy = I.AlignCopy, I.ApplyOverrides, I.BuildCopy
local BuildRootCopies, BuildSpellCopy, CMP_B = I.BuildRootCopies, I.BuildSpellCopy, I.CMP_B
local CMP_G, CMP_R = I.CMP_G, I.CMP_R
local Excluded, FS = I.Excluded, I.FS
local LiveProfileOf, Ov, ProfilesDB, PS = I.LiveProfileOf, I.Ov, I.ProfilesDB, I.PS
local Registry, ResolveBGid, ROOT_MODULES, S = I.Registry, I.ResolveBGid, I.ROOT_MODULES, I.S
local UnderB, UnderBKey, ClearStrikes = I.UnderB, I.UnderBKey, I.ClearStrikes
local EnsureBanner, Ghosts, HideCard = I.EnsureBanner, I.Ghosts, I.HideCard
local HideMark, marked = I.HideMark, I.marked
local PreviewRepaint, ShortName, StrikeSlot = I.PreviewRepaint, I.ShortName, I.StrikeSlot
local STRIP_H, Take, UpdateBanner = I.STRIP_H, I.Take, I.UpdateBanner
local UpdateOnlyButton, UpdateShows = I.UpdateOnlyButton, I.UpdateShows
local CDM_FOLDER, InvalidateMenus = I.CDM_FOLDER, I.InvalidateMenus
local IsExcludedPage, menuButtons, passQueue = I.IsExcludedPage, I.menuButtons, I.passQueue
local PushCounts, RequestRestart, RequestWalk = I.PushCounts, I.RequestRestart, I.RequestWalk
local RunPass, SessionActive, Spells = I.RunPass, I.SessionActive, I.Spells
local StillValid, UpdateSelectorBadges = I.StillValid, I.UpdateSelectorBadges
local WalkNow, AccentRGB, ProfilePill = I.WalkNow, I.AccentRGB, I.ProfilePill
local CollectSlots, ReadCfgs, RowDiffs, RowTitle, ShowMark = I.CollectSlots, I.ReadCfgs, I.RowDiffs, I.RowTitle, I.ShowMark

local End, Start, StartPeek, StopPeek   -- forward

-- A 2 px compare-colour frame round the options window while compare runs
-- (on the click area, the window's visible body; motion and clicks pass).
local winFrame
local function WindowFrame(on)
    local ca = EllesmereUI._clickArea
    if on and ca and not winFrame then
        winFrame = CreateFrame("Frame", nil, ca)
        -- The window art reaches 1 px further left than the click area
        -- (x 99..1399 of 1500 against 100..1399); top, right and bottom match.
        PP.Point(winFrame, "TOPLEFT", ca, "TOPLEFT", -1, 0)
        PP.Point(winFrame, "BOTTOMRIGHT", ca, "BOTTOMRIGHT", 0, 0)
        winFrame:EnableMouse(false)
        winFrame:SetFrameLevel(ca:GetFrameLevel() + 80)
        -- The window art's corners (backgrounds\eui-bg.png) round by about 5 px.
        EllesmereUI.MakeRoundedBorder(winFrame, CMP_R, CMP_G, CMP_B, 0.9, nil, 5, nil, 2)
    end
    if winFrame then winFrame:SetShown(on) end
end

-------------------------------------------------------------------------------
--  Peek: the page is built again under B (RefreshPage(true) in one swap, its
--  widgets read once more under B), so rows only B has show too; the real
--  profiles are back while the build keeps showing B, its rows marked against
--  A (Walk with S.peekBuild: no counts). Release builds the page under A
--  again. An entry only in A has nothing to build: its name is struck.
-------------------------------------------------------------------------------
local function CanFastRefresh()
    local list = EllesmereUI._widgetRefreshList
    return type(list) == "table" and #list > 0
end

-- One pcall per widget: a refresher that cannot read B's data leaves that
-- one widget on A instead of skipping the rest of the page.
local function RefreshWidgetsQuietly()
    local list = EllesmereUI._widgetRefreshList
    for i = 1, #list do pcall(list[i]) end
    local repaint = PreviewRepaint(EllesmereUI:GetActiveModule())
    if repaint then pcall(repaint) end
end

-- What a peek's rebuild would lose: the page's shown scroll frames (pooled
-- frames come back at 0) and in-page editors registered with
-- EllesmereUI.CompareKeepOpen(key, isOpen, open). Snap before the rebuild,
-- Put after it (again a frame later, for a height set on the next frame).
local PeekKeep = { open = {} }
-- True while Hold to Peek is held: no gold override borders (RequestGoldWalk).
function EllesmereUI.ComparePeeking() return S.peeking and true or false end
function PeekKeep.GoldBack()
    if EllesmereUI.SpecOverrides_RequestGoldWalk then EllesmereUI.SpecOverrides_RequestGoldWalk(true) end
end
-- The outlines a peek's build made, on whole pixels in the frame it shows.
function PeekKeep.Seat()
    if EllesmereUI.SeatNewLayers then EllesmereUI.SeatNewLayers() end
end
-- True while Hold to Peek shows an entry only A has (StartPeek).
function EllesmereUI.ComparePeekGone()
    return (S.peeking and S.peekGone) and true or false
end
-- A page's settings while the peeked entry is only in A: "Not in '<B>'" on
-- parent at y in their place, true; nil else.
function EllesmereUI.ComparePeekNote(parent, y)
    if not EllesmereUI.ComparePeekGone() then return nil end
    local fs = EllesmereUI.MakeFont(parent, 14, nil, 1, 1, 1, 0.75)
    fs:SetPoint("TOP", parent, "TOP", 0, y)
    fs:SetText(EllesmereUI.Lf("Not in '%1$s'", (tostring(S.bName or "?"):gsub("|", "||"))))
    return true
end
function EllesmereUI.CompareKeepOpen(key, isOpen, open)
    if EllesmereUI._prebuilding or key == nil then return end
    PeekKeep.open[key] = { isOpen = isOpen, open = open }
end
do
    -- f is shown; hidden branches (the cached pages) are not searched.
    local function Scrolls(f, out)
        if f.GetObjectType and f:GetObjectType() == "ScrollFrame" then out[#out + 1] = f end
        for _, kid in ipairs({ f:GetChildren() }) do
            if kid:IsShown() then Scrolls(kid, out) end
        end
        return out
    end
    local function ReadScroll(sf)
        local ok, v = pcall(sf.GetVerticalScroll, sf)
        if not ok or type(v) ~= "number" or (issecretvalue and issecretvalue(v)) then return nil end
        return v
    end
    -- The page's scroll offset that shows view (its content's place in the
    -- window) under the header as high as it is now: a preview with more or
    -- fewer aura rows moves the page's top.
    local function HeaderH()
        local hdr = EllesmereUI._contentHeader
        return hdr and hdr:IsShown() and hdr:GetHeight() or 0
    end
    local function OffsetFor(sf, view)
        local child = sf:GetScrollChild()
        local v = math.max(0, view + HeaderH())
        return child and math.min(v, math.max(0, child:GetHeight() - sf:GetHeight())) or v
    end
    -- was: the snap of the press; a page not scrolled since goes back to its place.
    function PeekKeep.Snap(was)
        local root = EllesmereUI._scrollFrame
        local s = { scroll = {}, open = {} }
        if root then
            for i, sf in ipairs(Scrolls(root, {})) do s.scroll[i] = ReadScroll(sf) or 0 end
            local at = s.scroll[1] or 0
            s.view = at - HeaderH()
            if was and was.view and math.abs(OffsetFor(root, was.view) - at) < 1 then s.view = was.view end
        end
        for k, e in pairs(PeekKeep.open) do
            local ok, on = pcall(e.isOpen)
            if ok and on then s.open[k] = true end
        end
        return s
    end
    local function PutScroll(s)
        local root = EllesmereUI._scrollFrame
        if not root then return end
        for i, sf in ipairs(Scrolls(root, {})) do
            local v = s.scroll[i]
            if i == 1 and s.view then v = OffsetFor(sf, s.view) end
            if v and (v > 0 or i == 1) then
                local child = sf:GetScrollChild()
                local maxV = child and math.max(0, child:GetHeight() - sf:GetHeight()) or v
                sf:SetVerticalScroll(math.min(v, maxV))
                local fn = sf:GetScript("OnScrollRangeChanged")
                if fn then pcall(fn, sf) end
            end
        end
    end
    function PeekKeep.PutOpen(s)
        for k in pairs(s.open) do
            local e = PeekKeep.open[k]
            if e then pcall(e.open) end
        end
    end
    function PeekKeep.PutScroll(s)
        PutScroll(s)
        C_Timer.After(0, function() PutScroll(s) end)
    end
end

-- Strikes follow the peek: the slots whose values are all unset in B
-- and the selector button of an entry only in A.
local function ApplyStrikes()
    for region in pairs(marked) do
        local m = region._euiCmpMark
        local want = m and m._gone and S.peeking or false
        if m and (want or m._struck) then StrikeSlot(region, want) end
        if m then m._struck = want or nil end
    end
    UpdateSelectorBadges()
end

-- What a CDM page built or redrawn under B reads as B's spells: its own copy
-- of the current spec's, since the icon preview writes the live bar's icons
-- into the list it draws. Nil on other modules.
function Spells.Scratch()
    if not S.spellB or EllesmereUI:GetActiveModule() ~= CDM_FOLDER then return nil end
    local ns = EllesmereUI._ModuleNS and EllesmereUI._ModuleNS[CDM_FOLDER]
    local key = I.SpecKeyB(ns)
    local t = {}
    for k, v in pairs(S.spellB) do t[k] = k == key and EllesmereUI.Lite.DeepCopy(v) or v end
    return t
end
-- A typed value not yet entered is written on focus loss: now, into A, not
-- while the page is built under B. Only a box of the options window or of one
-- of its popups: the chat's would run Blizzard's code tainted.
function Take.DropFocus()
    local f = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
    local p = f
    while p and not p:IsForbidden() do
        local own = p == EllesmereUIFrame
        for _, e in ipairs(EllesmereUI._popupFrames or {}) do own = own or p == e.popup end
        if own then f:ClearFocus(); return end
        p = p:GetParent()
    end
end

-- An entry B lacks (inB false): the widgets stay on A, the peek only strikes
-- its name, since B has nothing to show for it.
StartPeek = function()
    if not S.active or S.peeking or Take.Pv or IsExcludedPage() then return end
    Take.DropFocus()
    S.peeking = true
    Ov.PeekSwap(true)
    Spells.ClearMarks()   -- the preview may repaint B's icons in the same slots
    UpdateShows()
    S.peekBuild = true
    Spells.GlowPeek()
    local keep = PeekKeep.Snap()
    S.peekKeep = keep
    local ok, inB = UnderBKey(EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage(), function()
        -- The build reports its own errors (RunPagePass); the re-read runs anyway.
        S.peekBuilding = true
        pcall(EllesmereUI.RefreshPage, EllesmereUI, true)
        S.peekBuilding = nil
        RefreshWidgetsQuietly()
        PeekKeep.PutOpen(keep)   -- an editor reopened reads B too
    end, Spells.Scratch)
    PeekKeep.PutScroll(keep)
    if inB == false then S.peekBuild = nil end
    if not ok then StopPeek(); return end
    if inB == false and not S.onlyInA then StopPeek(); return end
    if inB == false then
        -- An entry only A has: the page is built again on A, where pages that
        -- ask EllesmereUI.ComparePeekGone() leave out the entry's settings and
        -- preview; its name stays, struck.
        S.peekGone, S.peekBuild = true, true
        pcall(EllesmereUI.RefreshPage, EllesmereUI, true)
    end
    if S.peekBuild then
        if EllesmereUI:GetActivePage() == I.CDM_PAGE and not S.peekGone then Take.HoldIcons(EllesmereUI._cdmHeaderPreview) end
        S.filterPending = true
        WalkNow()
        -- A build that shows its preview a frame later (Raid Frames:
        -- C_Timer.After(0, ShowPreview)) paints it under A: repainted under B
        -- after that frame and the next, while the peek still shows B.
        local repaint = PreviewRepaint(EllesmereUI:GetActiveModule())
        if repaint then
            local function Again(more)
                if not S.peekBuild then return end
                UnderBKey(EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage(), repaint, Spells.Scratch)
                if more then C_Timer.After(0, function() Again(false) end) end
            end
            C_Timer.After(0, function() Again(true) end)
        end
    end
    ApplyStrikes()
    PeekKeep.Seat()
end

StopPeek = function()
    if not S.peeking then return end
    S.peeking, S.peekGone, S.peekBuilding = false, nil, nil
    Ov.PeekSwap(false)
    ApplyStrikes()
    if EllesmereUI.SetStrike then ClearStrikes() end
    UpdateShows()
    local built, keep = S.peekBuild, nil
    if built then
        keep = PeekKeep.Snap(S.peekKeep)
        EllesmereUI:RefreshPage(true)
        PeekKeep.PutOpen(keep)
        S.peekBuild = nil
        S.filterPending = true
        WalkNow()
    elseif CanFastRefresh() then
        EllesmereUI:RefreshPage()
    end
    local repaint = PreviewRepaint(EllesmereUI:GetActiveModule())
    if repaint then pcall(repaint) end
    if keep then PeekKeep.PutScroll(keep) end   -- the preview has its height
    S.peekKeep = nil
    PeekKeep.GoldBack()   -- also when the page was not built again
    PeekKeep.Seat()
    -- marked above already, except the Cooldown Manager's icons: drawn again since
    if not built or EllesmereUI:GetActiveModule() == CDM_FOLDER then RequestWalk() end
end

-------------------------------------------------------------------------------
--  Preview of an entry only in B: the page is built under B for it and stands
--  until Back, Import, a page switch, another rebuild (undo) or the end of
--  Compare (Take.Pv). Its widgets write A once built, so a guard over the
--  content takes every click; the banner at its top imports or goes back.
-------------------------------------------------------------------------------
-- fn under B with the previewed entry selected; A's selection comes back.
function Take.InPreview(fn)
    local pv, PV = Take.Pv, EllesmereUI.PageVariants
    local v = pv and PV and PV(pv.module, pv.page)
    local mgr = pv and pv.mgr
    if not v and not (pv and (pv.empty or mgr)) then return false end   -- empty: A lists nothing, no selection to put back
    S.spellDraw = Spells.Scratch()
    -- a custom manager (Take.PreviewManager): its copy in place of B's; A's own
    -- beside nothing else of B
    local copies, root = S.copies, S.root
    local depth = S.PushBack(function()
        S.copies, S.root = copies, root
        if v and v.restore then pcall(v.restore) elseif v then pcall(v.setter, v.currentKey) end
    end)
    if mgr then
        S.copies = setmetatable({ [pv.module] = mgr.view }, { __index = mgr.isB and copies or nil })
        if not mgr.isB then S.root = nil end
    end
    local ok = UnderB(function()
        local vb = PV(pv.module, pv.page)
        if mgr then
            -- an entry it lacks, or none selected: the first of the view on screen
            local key = vb and vb.near
            if vb and key == nil then key = vb.keys[1] end
            for _, k in ipairs(vb and vb.keys or {}) do if k == pv.key then key = k end end
            if key then vb.setter(key, true) end
            fn()
            return
        end
        if not vb then return end
        vb.setter(pv.key)
        if EllesmereUI.RunCompareRebinds then EllesmereUI.RunCompareRebinds() end
        fn()
    end)
    S.Unwind(depth)
    return ok
end
-- The CDM icon preview is redrawn by the running game (every reanchor):
-- while the page preview or Hold to Peek stands, each redraw reads B. The
-- rebuild that ends either sets Update anew.
function Take.HoldIcons(pf)
    local own = pf and pf.Update
    if not own then return end
    pf.Update = function(...)
        local peek = S.peeking and S.peekBuild and not S.peekGone
        if S.swapped or not (Take.Pv or peek) then return own(...) end
        local a = { n = select("#", ...), ... }
        local function Draw() own(unpack(a, 1, a.n)) end
        if Take.Pv then Take.InPreview(Draw); return end
        UnderBKey(EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage(), Draw, Spells.Scratch)
    end
end
-- The page's selector (and what stands beside it, btn._cmpBeside) while a
-- preview stands: unseen under the banner, its place kept, so the header
-- keeps its height. One further down the page stays in use (btn._cmpUsable, its
-- row). on again after a header rebuild: hidden again.
function Take.HideSelectors(on)
    local was = Take.pvHidden or {}
    if on then
        local pv = Take.Pv
        local function Hide(f, a)
            if was[f] == nil then was[f] = f:GetAlpha() end
            f:SetAlpha(a or 0)
        end
        -- a page of tiles leaves room for the banner: its selector says where
        -- the entry belongs
        local tiles = Take.TilePage()
        for btn, info in pairs(tiles and {} or menuButtons) do
            if info.folder == pv.module and info.page == pv.page and not btn._cmpUsable then
                Hide(btn)
                for _, f in ipairs(btn._cmpBeside or {}) do Hide(f) end
            end
        end
        local banner, previewHint = I.Strip()
        if previewHint then previewHint:Hide() end
        Take.pvHidden = was
        if banner and banner._peek then Hide(banner._peek, 0.35) end
        if banner and banner._take then Hide(banner._take, 0.35) end
    else
        for f, a in pairs(was) do f:SetAlpha(a) end
        Take.pvHidden = nil
    end
end
-- The selector that stays in use while a preview stands, or nil. The cover hands
-- it the mouse (Take.PvClick): it scrolls with the page.
function Take.UsableSelector()
    local pv = Take.Pv
    if not pv or pv.tiles or pv.mgr then return nil end
    for btn, info in pairs(menuButtons) do
        if btn._cmpSel == info and btn._cmpUsable and info.folder == pv.module and info.page == pv.page and btn:IsVisible() then return btn end
    end
end
-- The wheel turns the innermost list under the cursor (f or inside it): some
-- pages scroll in frames of their own. True when one took it.
function Take.WheelTo(f, delta)
    for _, k in ipairs({ f:GetChildren() }) do
        if k:IsVisible() and k:IsMouseOver() and Take.WheelTo(k, delta) then return true end
    end
    local fn = f:GetObjectType() == "ScrollFrame" and f:GetScript("OnMouseWheel")
    if fn then fn(f, delta) end
    return fn and true or false
end
-- True while the page is built for a preview. A page of tiles is built under A
-- (its list stays) and hands its left part to ComparePreviewPart: built under
-- B with the entry selected, fn(true). Everywhere else fn just runs. A
-- rebuild by something else (undo) is A's alone.
function EllesmereUI.ComparePreviewing() return Take.Pv ~= nil and not Take.Pv.ready end
-- The group B keeps the previewed entry in, while the left part is built.
function EllesmereUI.ComparePreviewGroup() return EllesmereUI.ComparePreviewing() and Take.Pv.group or nil end
function EllesmereUI.ComparePreviewPart(fn)
    local pv = Take.Pv
    if not (pv and pv.tiles) or pv.ready or S.swapped then return fn() end
    local list = EllesmereUI._widgetRefreshList
    local n0 = #list
    Take.InPreview(function() fn(true) end)
    pv.own = {}
    for i = n0 + 1, #list do pv.own[#pv.own + 1] = list[i] end
end
-- Reads what shows B once more under B: the page, or a tile page's left part.
-- The Editing Spec beside it keeps A's view.
function Take.RereadPv()
    local pv = Take.Pv
    if not pv.tiles then Take.InPreview(RefreshWidgetsQuietly); return end
    Take.InPreview(function()
        for _, fn in ipairs(pv.own or {}) do pcall(fn) end
        local repaint = PreviewRepaint(pv.module)
        if repaint then pcall(repaint) end
    end)
    for btn, info in pairs(menuButtons) do
        if btn._cmpSel == info and info.folder == pv.module and info.page == pv.page and btn._refreshLabel then
            pcall(btn._refreshLabel)
        end
    end
end
-- A click on the cover over a tile page: the arrow at a list's edge, another
-- ghost (its preview), or one of A's tiles (the preview ends, it is selected).
function Take.PvClick()
    local pv = Take.Pv
    for _, sf in ipairs(pv and (pv.mgr or pv.tiles) and Take.Lists() or {}) do
        local m = sf._euiCmpMore
        if m and m._btn:IsShown() and m._btn:IsMouseOver() then m.Go(); return end
    end
    if pv and pv.mgr then
        -- another entry of the manager shown
        local _, at = Take.TileUnder()
        if at == nil then Take.LockHint() end
        if at == nil or at == pv.key then return end
        Take.KeepLists(function()
            Take.PvDown()
            S.peekBuild = nil
            if not Take.PreviewManager(pv.mgr.e, pv.mgr.isB, at, pv.mgr) then EllesmereUI:RefreshPage(true) end
        end)
        return
    end
    if not pv then return end
    local sel = Take.UsableSelector()
    if sel and sel:IsMouseOver() then sel:GetScript("OnClick")(sel, "LeftButton"); return end
    local hit, key, ghost
    if pv.tiles then hit, key, ghost = Take.TileUnder() end
    if not hit then Take.LockHint(); return end
    if ghost and key == pv.key then return end
    local click = hit:GetScript("OnClick")
    if not click then return end
    Take.KeepLists(function()
        Take.PvDown()
        S.peekBuild = nil
        click(hit, "LeftButton")
        -- no preview came: the page is A's again
        if ghost and not Take.Pv and S.active then EllesmereUI:RefreshPage(true) end
    end)
end
function Take.TileUnder()
    local hit, key, ghost
    Take.EachTile(function(tile, k, e)
        local child = tile:GetParent()
        local sf = child and child:GetParent()
        if tile:IsMouseOver() and sf and sf:IsMouseOver() then hit, key, ghost = tile, k, e end
    end)
    return hit, key, ghost
end
-- The preview is over: guard and banner go, the selector is seen again.
function Take.PvDown()
    if Take.Pv and Take.Pv.mgr then
        for region in pairs(marked) do HideMark(region) end
        Take._pvGuard._row = nil
    end
    Take.LiftSpec(nil)
    Take.UnlockRows()
    Take.Pv = nil
    if Take._pvGuard then Take._pvGuard:Hide() end
    Take.HideSelectors(false)
    UpdateShows()
end
-- The page's preview picture, and what stands beside it, stay clear of the
-- veil: down to below, the first thing under it. Called by a page as it is
-- built for a preview, again when below moved. A picture in the content header
-- needs no call.
function EllesmereUI.ComparePreviewBand(below)
    local pv = Take.Pv
    if not pv then return end
    if pv.ready then Take._pvGuard._veil:Fit() else pv.below = below end
end
-- Buttons of the page that only change the picture (Raid / Party): they take
-- clicks under the cover (Take.LiftSpec).
function EllesmereUI.ComparePreviewClicks(btns)
    if not EllesmereUI.ComparePreviewing() then return end
    Take.Pv.clicks = {}
    for _, b in pairs(btns) do table.insert(Take.Pv.clicks, b) end
end
-- True while a page is built or redrawn for a preview.
function EllesmereUI.ComparePreviewShows() return Take.Pv ~= nil and S.swapped and true or false end
-- A page draws its picture again while its preview stands (the panel folded and
-- opened): fn runs under B, as the page was built. False: no preview, draw as usual.
function EllesmereUI.ComparePreviewRun(fn)
    if not (Take.Pv and Take.Pv.ready) or S.swapped then return false end
    Take.Pv.picture = fn   -- drawn once more when a rebuild ends the preview
    Take.InPreview(fn)
    return true
end
-- The veil over the previewed settings: from under the picture to the page's
-- end, but for the list on its right (its tiles take clicks) and the row of a
-- selector that stays in use. Above it only
-- the page's background changes: a little darker, with a breath of the shown
-- side's colour, on a frame of the panel's own under everything the page
-- draws (the page's scroll frame sits three levels over it, this one two).
Take.VEIL = 0.3
Take.BAND_DARK, Take.BAND_TINT = 0.25, 0.01
function Take.MakeVeil(g)
    local t, u, t2
    local L = EllesmereUI.MakePixelLayer(g, function(L, k)
        if not t then return end
        local function Px(v) return v and math.floor(v * k + 0.5) end
        local left, top, right, bottom = Px(g:GetLeft()), Px(g:GetTop()), Px(g:GetRight()), Px(g:GetBottom())
        t:SetShown(left and top and right and bottom and true or false)
        if not t:IsShown() then return end
        local list = Take.Lists()[1]
        local x = list and Px(list:GetLeft())
        if x and x > left then right = math.min(right, x) end
        local below, hdr = Take.Pv and Take.Pv.below, EllesmereUI._contentHeader
        local y = below and Px(below:GetTop()) or not below and hdr and hdr:IsShown() and Px(hdr:GetBottom())
        if not (y and y < top and y > bottom) then y = top end
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", L._frame, "TOPLEFT", 0, y - top)
        t:SetSize(right - left, y - bottom)
        local sel = Take.UsableSelector()
        local rowT, rowB = sel and Px(sel._cmpUsable:GetTop()), sel and Px(sel._cmpUsable:GetBottom())
        local cut = rowT and rowB and rowT > bottom and rowB < y
        t2:SetShown(cut and rowB > bottom or false)
        if cut then
            rowT = math.min(rowT, y)
            t:SetShown(rowT < y)
            if rowT < y then t:SetSize(right - left, y - rowT) end
            t2:ClearAllPoints()
            t2:SetPoint("TOPLEFT", L._frame, "TOPLEFT", 0, rowB - top)
            t2:SetSize(right - left, math.max(1, rowB - bottom))
        end
        u:SetShown(y < top and hdr ~= nil)
        if not u:IsShown() then return end
        u:GetParent():SetScale(L._frame:GetScale())
        u:ClearAllPoints()
        u:SetPoint("TOPLEFT", L._frame, "TOPLEFT", 0, 0)
        u:SetSize(right - left, top - y)
        local r, gr, b = CMP_R, CMP_G, CMP_B
        local mgr = Take.Pv and Take.Pv.mgr
        if mgr and not mgr.isB then r, gr, b = AccentRGB() end
        -- black, then the colour over it, as one fill
        local a = 1 - (1 - Take.BAND_DARK) * (1 - Take.BAND_TINT)
        local c = Take.BAND_TINT / a
        u:SetColorTexture(r * c, gr * c, b * c, a)
    end)
    local area = g:GetParent()
    local under = CreateFrame("Frame", nil, area)
    under:SetFrameLevel(area:GetFrameLevel() + 2)
    under:SetIgnoreParentScale(true)   -- the pixel layer's units
    under:SetAllPoints(L._frame)
    under:EnableMouse(false)
    under:SetShown(g:IsShown())
    g:HookScript("OnShow", function() under:Show() end)
    g:HookScript("OnHide", function() under:Hide() end)
    u = under:CreateTexture(nil, "BACKGROUND")
    t = L._frame:CreateTexture(nil, "BACKGROUND")
    t:SetColorTexture(0, 0, 0, Take.VEIL)
    t2 = L._frame:CreateTexture(nil, "BACKGROUND")
    t2:SetColorTexture(0, 0, 0, Take.VEIL)
    t2:Hide()
    L.tex, L.band, g._veil = t, u, L
end
-- The banner's bottom line and the open tab above it (L.cell), in one piece: on
-- one pixel layer, every edge on a whole pixel and 1 pixel wide at every Window
-- Scale. The tab's round bottom is cut off at the line, open to the page.
function Take.TabLine(g, bar)
    local clip, tab, left, right
    local L = EllesmereUI.MakePixelLayer(bar, function(L, k)
        if not L.color then return end
        local r, gr, b = unpack(L.color)
        local layer, c = L._frame, L.cell
        local x0, x1, at = 0, 0, bar:GetLeft()
        local cl, cr = c and c:GetLeft(), c and c:GetRight()
        if at and cl and cr then
            at = math.floor(at * k + 0.5)
            x0, x1 = math.floor(cl * k + 0.5) - at, math.floor(cr * k + 0.5) - at
        end
        clip:SetShown(x1 > x0)
        if x1 > x0 then
            local h = math.floor(28 * k + 0.5)
            clip:ClearAllPoints()
            clip:SetPoint("BOTTOMLEFT", layer, "BOTTOMLEFT", x0, 0)
            clip:SetSize(x1 - x0, h)
            tab:SetSize(x1 - x0, h + 12)
            tab._brd:SetColor(r, gr, b, 1)
            tab._brd:Fit()
        end
        left:SetColorTexture(r, gr, b, 1)
        right:SetColorTexture(r, gr, b, 1)
        left:SetShown(x0 > 0)
        left:SetSize(math.max(1, x0), 1)
        right:SetPoint("BOTTOMLEFT", layer, "BOTTOMLEFT", x1, 0)
    end)
    local layer = L._frame
    clip = CreateFrame("Frame", nil, layer)
    clip:SetClipsChildren(true)
    tab = CreateFrame("Frame", nil, clip)
    tab:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, 0)
    local bg = tab:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.102, 0.102, 0.102, 1)
    tab._brd = EllesmereUI.MakeRoundedBorder(tab, 1, 1, 1, 1, bg)
    left, right = layer:CreateTexture(nil, "ARTWORK"), layer:CreateTexture(nil, "ARTWORK")
    left:SetPoint("BOTTOMLEFT", layer, "BOTTOMLEFT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", layer, "BOTTOMRIGHT", 0, 0)
    right:SetHeight(1)
    g._tab = L
end
function Take.PreviewGuard()
    local g = Take._pvGuard
    if g then return g end
    local sf = EllesmereUI._scrollFrame
    local area = sf and sf:GetParent()
    if not area then return nil end
    g = CreateFrame("Frame", nil, area)
    g:SetFrameLevel(math.min(9000, area:GetFrameLevel() + 500))
    g:EnableMouse(true)
    g:EnableMouseWheel(true)
    g:SetScript("OnMouseWheel", function(_, delta)
        Take.WheelTo(EllesmereUI._scrollFrame, delta)
    end)
    g:SetScript("OnMouseUp", function(_, button) if button == "LeftButton" then Take.PvClick() end end)
    -- the tile under the cursor, as its own hover
    g._hov = g:CreateTexture(nil, "ARTWORK")
    g._hov:SetColorTexture(1, 1, 1, 0.05)
    g._hov:Hide()
    g:SetScript("OnUpdate", function()
        local pv = Take.Pv
        -- a selector that stays in use: its own hover
        -- (not under the bar, an open menu, a popup)
        local over = g:IsMouseMotionFocus()
        local sel = over and Take.UsableSelector()
        sel = sel and sel:IsMouseOver() and sel or nil
        if sel ~= g._sel then
            local old = g._sel
            g._sel = sel
            if old and old._cmpUsable then old:GetScript("OnLeave")(old) end
            if sel then sel:GetScript("OnEnter")(sel) end
        end
        if not (pv and (pv.tiles or pv.mgr)) then return end
        local tile, key, ghost
        if over then tile, key, ghost = Take.TileUnder() end
        if (ghost or pv.mgr) and key == pv.key then tile = nil end
        -- a marked row of a custom manager: its card, the cover takes the mouse
        if pv.mgr and pv.mgr.diff then
            local on
            if over and not tile then
                for region in pairs(marked) do if region:IsVisible() and Take.InSight(region) then on = region; break end end
            end
            if on ~= g._row and not (g._row and not on and Take.CardOver()) then
                local was = g._row and g._row._euiCmpMark
                g._row = on
                if was then was._openCard(false) end
                if on then on._euiCmpMark._openCard(true) end
            end
        end
        if tile == g._over then return end
        g._over = tile
        g._hov:SetShown(tile ~= nil)
        if tile then
            g._hov:ClearAllPoints()
            g._hov:SetAllPoints(tile)
        end
    end)
    local bar = CreateFrame("Frame", nil, g)
    bar:SetPoint("TOPLEFT", g, "TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", g, "TOPRIGHT", 0, 0)
    PP.Height(bar, 34)
    bar:SetFrameLevel(g:GetFrameLevel() + 2)
    bar:EnableMouse(true)
    g._bar = bar
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.05, 0.94)
    Take.TabLine(g, bar)
    Take.MakeVeil(g)
    -- (the CDM bar's picture may change the header's height later)
    if EllesmereUI._contentHeader then
        EllesmereUI._contentHeader:HookScript("OnSizeChanged", function() if Take.Pv and Take.Pv.ready then g._veil:Fit() end end)
    end
    sf:HookScript("OnVerticalScroll", function() if Take.UsableSelector() then g._veil:Fit() end end)
    g._pre = EllesmereUI.MakeFont(bar, 12, nil, 1, 1, 1, 0.6)
    g._pre:SetText(EllesmereUI.L("Preview:"))
    g._txt = EllesmereUI.MakeFont(bar, 12, nil, 1, 1, 1, 0.9)
    g._txt:SetWordWrap(false)
    g._txt:SetJustifyH("LEFT")
    -- a text cut short: whole on hover
    local more = CreateFrame("Frame", nil, bar)
    more:SetAllPoints(g._txt)
    more:EnableMouse(true)
    more:SetScript("OnEnter", function()
        if (g._txt:GetUnboundedStringWidth() or 0) > (g._txt:GetWidth() or 0) + 1 then
            EllesmereUI.ShowWidgetTooltip(more, g._txt:GetText())
        end
    end)
    more:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
    g._back = CreateFrame("Button", nil, bar)
    PP.Size(g._back, 64, 22)
    PP.Point(g._back, "RIGHT", bar, "RIGHT", -10, 0)
    g._back:SetFrameLevel(bar:GetFrameLevel() + 2)
    local function Fit(btn, _, _, lbl)
        PP.Width(btn, math.max(64, math.ceil(lbl:GetUnboundedStringWidth() or 0) + 20))
    end
    Fit(g._back, EllesmereUI.MakeStyledButton(g._back, EllesmereUI.L("Back"), 11, EllesmereUI.WB_COLOURS, function() Take.EndPreview() end))
    g._imp = CreateFrame("Button", nil, bar)
    PP.Size(g._imp, 64, 22)
    PP.Point(g._imp, "RIGHT", g._back, "LEFT", -8, 0)
    g._imp:SetFrameLevel(bar:GetFrameLevel() + 2)
    Fit(g._imp, EllesmereUI.MakeStyledButton(g._imp, EllesmereUI.L("Import"), 11, Take.BTN_COLOURS, function()
        local fn = Take.Pv and Take.Pv.onImport
        Take.EndPreview()
        if fn then fn() end
    end))
    -- whose is shown: a cell per profile, both only for a custom manager both have
    g._sw = CreateFrame("Frame", nil, bar)
    PP.Height(g._sw, 28)
    g._sw:SetFrameLevel(bar:GetFrameLevel() + 1)
    g._cells = {}
    for i, isB in ipairs({ false, true }) do
        local c = CreateFrame("Button", nil, g._sw)
        PP.Height(c, 26)
        c:SetFrameLevel(bar:GetFrameLevel() + 2)
        c._bg = c:CreateTexture(nil, "BACKGROUND")
        c._bg:SetAllPoints()
        EllesmereUI.RoundBody(c, c._bg)
        c._pill = ProfilePill(c, isB)
        c._pill:EnableMouse(false)
        c._role = EllesmereUI.MakeFont(c, 11, nil, 1, 1, 1, 0.6)
        PP.Point(c._role, "LEFT", c._pill, "RIGHT", 6, 0)
        c._role:SetText(isB and EllesmereUI.L("other") or EllesmereUI.L("yours"))
        c:SetScript("OnEnter", function()
            if c._other then
                c._pill:SetAlpha(1)
                c._bg:SetColorTexture(1, 1, 1, 0.08)
            end
            EllesmereUI.ShowWidgetTooltip(c, c._pill._name)
        end)
        c:SetScript("OnLeave", function()
            if c._other then
                c._pill:SetAlpha(0.75)
                c._bg:SetColorTexture(1, 1, 1, 0)
            end
            EllesmereUI.HideWidgetTooltip()
        end)
        c:SetScript("OnClick", function()
            local m, key = Take.Pv and Take.Pv.mgr, Take.Pv and Take.Pv.key
            if not (m and c._other) then return end
            EllesmereUI.HideWidgetTooltip()
            local keep = PeekKeep.Snap()
            Take.PvDown()
            S.peekBuild = nil
            if not Take.PreviewManager(m.e, isB, key, m) then EllesmereUI:RefreshPage(true) end
            PeekKeep.PutScroll(keep)
        end)
        g._cells[i] = c
    end
    -- the page takes no changes: said here, flashed by a click on it
    local chip = CreateFrame("Frame", nil, bar)
    PP.Height(chip, 22)
    chip:SetFrameLevel(bar:GetFrameLevel() + 1)
    local cbg = chip:CreateTexture(nil, "BACKGROUND")
    cbg:SetAllPoints()
    cbg:SetColorTexture(1, 1, 1, 0.08)
    EllesmereUI.MakeRoundedBorder(chip, 1, 1, 1, 0.35, cbg)
    Take.LockIcon(chip, 1):SetPoint("LEFT", chip, "LEFT", 9, 0)
    local cfs = EllesmereUI.MakeFont(chip, 12, nil, 1, 1, 1, 1)
    PP.Point(cfs, "LEFT", chip, "LEFT", 24, 0)
    cfs:SetText(EllesmereUI.L("Read only"))
    PP.Width(chip, 24 + math.ceil(cfs:GetUnboundedStringWidth() or 0) + 9)
    -- two pulses, as an empty choice's (EllesmereUI_Widgets_CheckboxDropdowns.lua)
    local flash = chip:CreateTexture(nil, "ARTWORK")
    flash:SetAllPoints()
    flash:SetColorTexture(0.9, 0.15, 0.15, 0.45)
    EllesmereUI.RoundBody(chip, flash)
    flash:SetAlpha(0)
    local ag, loops = flash:CreateAnimationGroup(), 0
    for i, t in ipairs({ 0.10, 0.45 }) do
        local an = ag:CreateAnimation("Alpha")
        an:SetFromAlpha(i - 1)
        an:SetToAlpha(2 - i)
        an:SetDuration(t)
        an:SetOrder(i)
    end
    ag:SetLooping("REPEAT")
    ag:SetScript("OnPlay", function() loops = 0 end)
    ag:SetScript("OnLoop", function(self)
        loops = loops + 1
        if loops >= 2 then self:Stop() end
    end)
    g._chip, chip._flash = chip, ag
    -- how many entries of the two custom managers differ, their names on hover
    g._cnt = CreateFrame("Frame", nil, bar)
    PP.Height(g._cnt, 22)
    g._cnt:SetFrameLevel(bar:GetFrameLevel() + 2)
    g._cnt:EnableMouse(true)
    g._cntFS = EllesmereUI.MakeFont(g._cnt, 12, nil, CMP_R, CMP_G, CMP_B, 1)
    g._cntFS:SetPoint("RIGHT", g._cnt, "RIGHT", 0, 0)
    g._cnt:SetScript("OnEnter", function()
        local rows = Take.MgrRows()
        if #rows > 0 then EllesmereUI.ShowCompareList(g._cnt, Take.Differ(#rows), rows, { head = EllesmereUI.L("Entry") }) end
    end)
    g._cnt:SetScript("OnLeave", function() EllesmereUI.HideCompareList() end)
    -- a frame that takes the mouse for a control of the page (_btn), which
    -- stays in the clipped scroll area below the cover: Editing Spec's
    -- (Take.LiftSpec), and one per button of ComparePreviewClicks
    function g._Lift()
        local f = CreateFrame("Button", nil, g)
        for _, ev in ipairs({ "OnEnter", "OnLeave", "OnClick" }) do
            f:SetScript(ev, function(_, ...)
                local btn = f._btn
                local fn = btn and btn:GetScript(ev)
                if fn then fn(btn, ...) end
            end)
        end
        f:Hide()
        return f
    end
    g._lifts = {}
    g._specBrd = g._Lift()
    g._specLine = EllesmereUI.MakeRoundedBorder(g._specBrd, 1, 1, 1, 1)
    g:Hide()
    Take._pvGuard = g
    return g
end

-- The banner for the profile shown: its name, and the line in its colour.
-- both (a custom manager both profiles have): a tab each, the one shown open to
-- the page below. The veil (Take.MakeVeil) has no colour of the side's: green
-- there says only "differs".
function Take.BannerSide(g, onB, both)
    local x, r, gr, b = 0, AccentRGB()
    local m = Take.Pv and Take.Pv.mgr
    if onB then r, gr, b = CMP_R, CMP_G, CMP_B end
    g._tab.color, g._tab.cell = { r, gr, b }, nil
    g._sw:ClearAllPoints()
    -- (in line with the names, which sit lower on tabs)
    g._pre:ClearAllPoints()
    PP.Point(g._pre, "LEFT", g._bar, "LEFT", 14, both and -4 or 0)
    local x0 = 14 + math.ceil(g._pre:GetUnboundedStringWidth() or 0) + 8
    PP.Point(g._sw, "BOTTOMLEFT", g._bar, "BOTTOMLEFT", x0, 0)
    for i, c in ipairs(g._cells) do
        local on = (i == 2) == onB
        c._other = both and not on or nil
        c:SetShown(both or on)
        if both or on then
            Take.SetPill(c._pill, i == 2 and S.bName or S.aName, 130)
            c._pill._text:SetTextColor(1, 1, 1, 1)
            c._pill._stroke:SetShown(not both)
            -- (the name starts 8 in, right of its stroke)
            local at = both and 4 or 0
            c._pill:ClearAllPoints()
            PP.Point(c._pill, "LEFT", c, "TOPLEFT", at, both and -15 or -11)
            c._pill:SetAlpha(on and 1 or 0.75)
            local w = at + (c._pill:GetWidth() or 0) + 6 + math.ceil(c._role:GetUnboundedStringWidth() or 0) + (both and 12 or 0)
            PP.Width(c, w)
            c:ClearAllPoints()
            PP.Point(c, "TOPLEFT", g._sw, "TOPLEFT", x, 0)
            x = x + w + (both and 4 or 0)
        end
        c._bg:SetColorTexture(1, 1, 1, 0)
        if both and on then g._tab.cell = c end
    end
    if both then x = x - 4 end
    PP.Width(g._sw, math.max(1, x))
    g._tab:Fit()
    g._chip:ClearAllPoints()
    PP.Point(g._chip, "LEFT", g._bar, "LEFT", x0 + x + 12, 0)
    g._txt:ClearAllPoints()
    PP.Point(g._txt, "LEFT", g._chip, "RIGHT", 12, 0)
    local at = g._imp:IsShown() and g._imp or g._back
    -- the count of a custom manager's preview left of the buttons: its number
    -- alone where the text needs the room
    local n = m and m.diff and #m.diff.list
    local s = n and (n > 0 and Take.Differ(n) or EllesmereUI.L("Only general settings differ"))
        or m and m.e.same and EllesmereUI.L("The same in both profiles") or nil
    g._cnt:SetShown(s ~= nil)
    if s then
        g._cntFS:SetTextColor(n and CMP_R or 0.63, n and CMP_G or 0.64, n and CMP_B or 0.66, 1)
        g._cntFS:SetText(s)
        local fixed = x0 + x + 12 + (g._chip:GetWidth() or 0) + 12 + 34 + g._back:GetWidth() + (g._imp:IsShown() and g._imp:GetWidth() + 8 or 0)
        if n and n > 0 and fixed + (g._txt:GetUnboundedStringWidth() or 0) + (g._cntFS:GetUnboundedStringWidth() or 0) > (g:GetWidth() or 0) then
            g._cntFS:SetText(tostring(n))
        end
        PP.Width(g._cnt, math.ceil(g._cntFS:GetUnboundedStringWidth() or 0) + 2)
        g._cnt:ClearAllPoints()
        PP.Point(g._cnt, "RIGHT", at, "LEFT", -12, 0)
        at = g._cnt
    end
    PP.Point(g._txt, "RIGHT", at, "LEFT", -10, 0)
end

-- Whether the cursor is on region where its scroll frames show it.
function Take.InSight(region)
    if not region:IsMouseOver() then return false end
    local f = region:GetParent()
    while f do
        if f:GetObjectType() == "ScrollFrame" and not f:IsMouseOver() then return false end
        f = f:GetParent()
    end
    return true
end

-- Editing Spec stays usable under the cover: a frame in the colour of the
-- profile shown takes its clicks. So do the page's ComparePreviewClicks. g nil:
-- gone.
function Take.LiftSpec(g, onB)
    if Take.specUp then
        Take.specUp = nil
        Take._pvGuard._specBrd._btn = nil
        Take._pvGuard._specBrd:Hide()
    end
    for _, f in ipairs(Take._pvGuard and Take._pvGuard._lifts or {}) do f._btn = nil; f:Hide() end
    if not g then return end
    for i, btn in ipairs(Take.Pv.clicks or {}) do
        local f = g._lifts[i] or g._Lift()
        g._lifts[i], f._btn = f, btn
        f:ClearAllPoints()
        f:SetAllPoints(btn)
        f:SetFrameLevel(g:GetFrameLevel() + 12)
        f:Show()
    end
    for btn, info in pairs(menuButtons) do
        if btn._cmpSel == info and info.group and info.folder == Take.Pv.module and info.page == Take.Pv.page and btn:IsVisible() then
            Take.specUp = { btn = btn }
            local b, r, gr, bl = g._specBrd, AccentRGB()
            b._btn = btn
            if onB then r, gr, bl = CMP_R, CMP_G, CMP_B end
            b:ClearAllPoints()
            b:SetAllPoints(btn)
            b:SetFrameLevel(g:GetFrameLevel() + 12)
            g._specLine:SetColor(r, gr, bl, 1)
            b:Show()
            return
        end
    end
end

-- A spec picked there (the page has set it): the same manager for that spec, or
-- the same entry where that spec's list has it too, else that list alone.
-- False: no preview, the page refreshes itself. again: the spec stays (the
-- picture's Raid / Party changed), the same entry at the same place.
function EllesmereUI.ComparePreviewSpec(again)
    local pv = Take.Pv
    if not (pv and pv.ready) then return false end
    local keep = again and PeekKeep.Snap()
    Take.PvDown()
    S.peekBuild = nil
    local ok
    if pv.mgr then ok = Take.PreviewManager(pv.mgr.e, pv.mgr.isB, again and pv.key or nil, pv.mgr)
    else
        for _, e in ipairs(Take.TileList() or {}) do
            if e.key == pv.key then ok = Take.PreviewTile(e); break end
        end
    end
    if not ok then EllesmereUI:RefreshPage(true) end
    if keep then PeekKeep.PutScroll(keep) end
    return true
end
-- True while the page is built for a custom manager's preview.
function EllesmereUI.ComparePreviewManager() return EllesmereUI.ComparePreviewing() and Take.Pv.mgr ~= nil end
-- The note under Editing Spec (dd) for a spec the manager's group leaves out.
function EllesmereUI.ComparePreviewUnused(parent, dd, key)
    if not EllesmereUI.ComparePreviewManager() or EllesmereUI.IS_FOREVER then return end
    local m = Take.Pv.mgr
    local grp = m.isB and m.e.b or m.e.a
    if not grp.specs or m.e.t.uses(grp.specs, key) then return end
    local fs = EllesmereUI.MakeFont(parent, 11, nil, 0.63, 0.64, 0.66, 1)
    fs:SetPoint("TOP", dd, "BOTTOM", 0, -6)
    PP.Width(fs, (dd:GetWidth() or 180) + 30)
    fs:SetWordWrap(true)
    fs:SetText((EllesmereUI.Lf("Not used: '%1$s' does not include this spec", tostring(grp.name or "?")):gsub("|", "||")))
end

-- The entries that differ between both custom managers (of one Editing Spec
-- key), as the lists show them.
function Take.MgrRows(bucket)
    local d, out = Take.Pv and Take.Pv.mgr and Take.Pv.mgr.diff, {}
    for _, x in ipairs(d and d.list or {}) do
        if bucket == nil or x.bucket == bucket then
            out[#out + 1] = { text = x.text, only = x.kind == "a" and S.aName or x.kind == "b" and S.bName or nil }
        end
    end
    return out
end

function Take.LockIcon(parent, a)
    local t = parent:CreateTexture(nil, "OVERLAY")
    t:SetTexture(EllesmereUI.MEDIA_PATH .. "icons\\eui-lock-locked.png")
    t:SetVertexColor(1, 1, 1, a)
    PP.Size(t, 9, 12)
    return t
end
-- A switch that shows its state and nothing else, over c (Take.LockRows).
function Take.GreySwitch(lk, c, on)
    local sw = lk._sw
    if not sw then
        sw = CreateFrame("Frame", nil, lk)
        lk._sw = sw
    end
    sw:SetFrameLevel(math.max(0, lk:GetFrameLevel() - 2))
    sw:ClearAllPoints()
    sw:SetAllPoints(c)
    local L = sw._L
    if not L then
        L = EllesmereUI.MakePixelLayer(sw, EllesmereUI.TogglePillFit)
        sw._L = L
        L.track, L.knob, L.pad = L._frame:CreateTexture(nil, "BACKGROUND"), L._frame:CreateTexture(nil, "ARTWORK"), 2
        L.track:SetAllPoints(L._frame)
        L.track:SetVertexColor(0.243, 0.251, 0.259, 1)
        L.knob:SetVertexColor(0.686, 0.694, 0.702, 1)
        L.apply = function()
            L.knob:ClearAllPoints()
            L.knob:SetPoint("TOPLEFT", L._frame, "TOPLEFT", L.on and L.wp - L.padPx - L.d or L.padPx, -L.padPx)
        end
    end
    L._frame:SetFrameLevel(sw:GetFrameLevel() + 1)
    L.on = on
    L:Fit()
    L.apply()
end
-- The controls of a preview look locked: a lock for a list's arrow and in a grey
-- switch, sliders and cogs pale; names and values stay as they are.
-- Take.UnlockRows gives every object its look back, unless the pool has dressed
-- it anew since.
function Take.LockRows(slots)
    local held = Take.lockHeld or {}
    Take.lockHeld = held
    local Pool = EllesmereUI._Pool
    local function Gen(o) return Pool and Pool.Gen and Pool.Gen(o) or nil end
    local function Hold(o, what, ...)
        local h = held[o]
        if not h or h.gen ~= Gen(o) then held[o] = { gen = Gen(o), what = what, o["Get" .. what](o) } end
        o["Set" .. what](o, ...)
    end
    for _, region in ipairs(slots) do
        local c, cfg = region._control, region._cfg or EllesmereUI.CompareSlotCfg(region)
        local arrow, face, knob
        for _, t in ipairs(c and { c:GetRegions() } or {}) do
            if t:GetObjectType() == "Texture" then
                local pt, rel, rp = t:GetPoint(1)
                if pt == "TOPRIGHT" and rel == c and rp == "RIGHT" then arrow = t; break end   -- MakeDropdownArrow
            end
        end
        if c and not arrow and cfg.type == "toggle" then
            -- BuildToggleControl: the knob above the track, on a pixel layer
            for _, k in ipairs({ c:GetChildren() }) do
                for _, t in ipairs({ k:GetRegions() }) do
                    if t:GetObjectType() == "Texture" and t:IsShown() and t:GetDrawLayer() == "ARTWORK" then face, knob = k, t end
                end
            end
        elseif c and not arrow and cfg.type == "slider" then
            Hold(c, "Alpha", math.min(0.3, c:GetAlpha()))
            -- its number, brighter under the veil
            for _, k in ipairs({ region:GetChildren() }) do
                if k:GetObjectType() == "EditBox" then Hold(k, "TextColor", 1, 1, 1, 0.8) end
            end
        end
        if arrow then
            local fs = I.FrameText(c)
            if fs then Hold(fs, "TextColor", 1, 1, 1, 0.8) end
        end
        if region._euiCog then Hold(region._euiCog, "Alpha", math.min(0.3, region._euiCog:GetAlpha())) end
        local on = arrow or knob
        local lk = region._euiCmpLock
        if on and not lk then
            lk = CreateFrame("Frame", nil, region)
            lk:SetAllPoints()
            lk._icon = Take.LockIcon(lk, 0.65)
            region._euiCmpLock = lk
            if Gen(region) then Pool.Attach(region, lk, "_euiCmpLock", function(h) h:Hide() end) end
        end
        if lk then lk:SetShown(on and true or false) end
        if on then
            lk:SetFrameLevel(region:GetFrameLevel() + 20)
            lk:SetAlpha(c:GetAlpha())   -- pale on a disabled setting
            lk._icon:ClearAllPoints()
            if arrow then
                Hold(arrow, "Alpha", 0)
                PP.Point(lk._icon, "CENTER", c, "RIGHT", -17, 0)
            else
                -- a grey switch in its place (the page paints its own whenever it
                -- refreshes), the lock on the side the knob is not
                local kx, fx = knob:GetCenter(), face:GetCenter()
                local right = kx and fx and kx > fx or false
                Hold(face, "Alpha", 0)
                Take.GreySwitch(lk, c, right)
                PP.Point(lk._icon, "CENTER", c, right and "LEFT" or "RIGHT", right and 12 or -12, 0)
            end
            if lk._sw then lk._sw:SetShown(not arrow) end
        end
    end
    -- the headings, too dark under the veil
    local function Heads(f)
        for _, k in ipairs({ f:GetChildren() }) do
            if k:IsShown() then
                if k._isSectionHeader and k._label then Hold(k._label, "TextColor", 1, 1, 1, 0.6) end
                Heads(k)
            end
        end
    end
    Heads(Take._pvGuard:GetParent())
    -- a tile's grey second line, readable (an entry's preview leaves A's list as it is)
    if Take.Pv.mgr then Take.EachTile(function(tile)
        local fs = tile._cmpSub
        if not fs or fs == tile._cmpTitle or held[fs] then return end
        local r, gr, b = fs:GetTextColor()
        if r and math.abs(r - 0.4) < 0.01 and math.abs(gr - 0.4) < 0.01 and math.abs(b - 0.4) < 0.01 then Hold(fs, "TextColor", 0.6, 0.6, 0.6, 1) end
    end) end
    Take.lockShown = slots
end
function Take.UnlockRows()
    local Pool = EllesmereUI._Pool
    for o, h in pairs(Take.lockHeld or {}) do
        if h.gen == (Pool and Pool.Gen and Pool.Gen(o) or nil) then o["Set" .. h.what](o, unpack(h)) end
    end
    for _, region in ipairs(Take.lockShown or {}) do
        if region._euiCmpLock then region._euiCmpLock:Hide() end
    end
    Take.lockHeld, Take.lockShown = nil, nil
    if Take.hintAt and EllesmereUI._WidgetTooltipOwner() == Take.hintAt then EllesmereUI.HideWidgetTooltip() end
    Take.hintAt = nil
end
-- A click on the locked page: the banner's "Read only" flashes, the setting
-- under the cursor says it too for two seconds.
function Take.LockHint()
    local ag = Take._pvGuard._chip._flash
    ag:Stop()
    ag:Play()
    for _, region in ipairs(Take.lockShown or {}) do
        if region:IsVisible() and Take.InSight(region) then
            local at = region._control or region
            EllesmereUI.ShowWidgetTooltip(at, EllesmereUI.L("Read only: nothing can be changed here."))
            local token = {}
            Take.hintAt, Take.hintToken = at, token
            C_Timer.After(2, function()
                if Take.hintToken ~= token or not Take.hintAt then return end
                if EllesmereUI._WidgetTooltipOwner() == at then EllesmereUI.HideWidgetTooltip() end
                Take.hintAt = nil
            end)
            return
        end
    end
end

-- What is found for an entry's tile on the view shown, nil: the same in both.
function Take.MgrDiff(mgr, key)
    local by = mgr.diff.by
    return by[key] or mgr.at and by[mgr.at .. FS .. tostring(key)] or nil
end

-- Locks the previewed page, and marks the settings of the entry shown that
-- differ between both custom managers: read from both views, no counts, no
-- import on the card.
function Take.MarkPreview()
    local pv = Take.Pv
    local m = pv and pv.mgr
    if not (pv and pv.ready) then return end
    local slots, cur = {}, nil
    CollectSlots(_G.EllesmereUIFrame, slots)
    Take.LockRows(slots)
    if not (m and m.diff) then return end
    Take.InPreview(function()
        local v = EllesmereUI.PageVariants(pv.module, pv.page)
        cur = v and v.currentKey
    end)
    local d = cur ~= nil and m.diff.by[cur]
    if not (d and d.kind == "changed") then
        for _, region in ipairs(slots) do HideMark(region) end
        return
    end
    local cfgs, vals = {}, {}
    for i = 1, #slots do cfgs[i] = EllesmereUI.CompareSlotCfg(slots[i]) end
    local isB, view, key = m.isB, m.view, pv.key
    pv.key = cur
    for _, b in ipairs({ false, true }) do
        m.isB, m.view = b, b and m.pair.b or m.pair.a
        Take.InPreview(function()
            local held = EllesmereUI.RunCompareRebinds and EllesmereUI.RunCompareRebinds()
            vals[b] = ReadCfgs(cfgs, pv.module)
            held = nil
        end)
    end
    m.isB, m.view, pv.key = isB, view, key
    -- whole: no setting of its own to import, so not "click Back first" either
    local note = isB and (m.e.imp and EllesmereUI.L("Imported only as a whole, with the button above") or m.e.why) or nil
    for i, region in ipairs(slots) do
        local diffs = vals[false] and vals[true] and RowDiffs(cfgs[i], vals[false][i], vals[true][i])
        if diffs then
            ShowMark(region, RowTitle(cfgs[i]), diffs, { acts = function(hit) return { dock = region, hit = hit, note = note, whole = true } end })
            region._euiCmpMark._setDashed(false)
        else HideMark(region) end
    end
end

-- key: the entry in B's selector; label: its name; onImport (optional): the
-- import the banner offers; group: where B keeps it, when that is not the view
-- shown. mgr: a custom manager instead of an entry (Take.PreviewManager). False
-- when no preview starts.
function EllesmereUI.ComparePreviewEntry(key, label, onImport, group, mgr)
    if not (S.active and S.passDone) or S.peeking or IsExcludedPage() then return false end
    local was = Take.Pv
    if was then
        -- another entry, picked in the selector that stays in use
        if mgr or not Take.UsableSelector() then return false end
        if was.key == key then return true end
        Take.PvDown()
        S.peekBuild = nil
    end
    Take.DropFocus()
    local module, page = EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage()
    local PV = EllesmereUI.PageVariants
    local v = PV and module and page and PV(module, page)
    -- A lists nothing here: no selection to come back to
    local empty = not v and not mgr and module and page and EllesmereUI.CompareMenuExtras(module, page) ~= nil
    local g = (v or empty or mgr) and Take.PreviewGuard()
    if not g then return false end
    Take.Pv = { key = key, module = module, page = page, onImport = onImport, group = group, empty = empty, mgr = mgr,
        tiles = not mgr and Take.TilePage() ~= nil }
    for region in pairs(marked) do HideMark(region) end
    Take.FilterNote(false)
    Spells.ClearMarks()
    S.peekBuild = true   -- the RefreshPage hook neither walks nor marks
    local ok
    if Take.Pv.tiles then
        -- the page under A, its left part under B (ComparePreviewPart)
        Take.KeepLists(function() pcall(EllesmereUI.RefreshPage, EllesmereUI, true) end)
        ok = Take.Pv.own ~= nil
        if ok then Take.RereadPv() end
    else
        ok = Take.InPreview(function()
            pcall(EllesmereUI.RefreshPage, EllesmereUI, true)
            RefreshWidgetsQuietly()
        end)
    end
    if not ok then Take.EndPreview(); return false end
    if module == CDM_FOLDER then Take.HoldIcons(EllesmereUI._cdmHeaderPreview) end
    Take.Pv.ready = true
    Take.HideSelectors(true)
    local sf, hdr = EllesmereUI._scrollFrame, EllesmereUI._contentHeader
    g:ClearAllPoints()
    g:SetPoint("TOPLEFT", (hdr and hdr:IsShown()) and hdr or sf, "TOPLEFT", 0, 0)
    g:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", 0, 0)
    g._over = nil
    g._hov:Hide()
    local what = tostring(label or key) .. (group and " (" .. group .. ")" or "")
    g._txt:SetText((what:gsub("|", "||")))
    g._imp:SetShown(onImport ~= nil)
    Take.BannerSide(g, not mgr or mgr.isB, mgr and mgr.diff ~= nil or false)
    UpdateShows()
    UpdateSelectorBadges()   -- counted while the page was built under B
    Take.HideSelectors(true)
    Take.LiftSpec(g, not mgr or mgr.isB)
    Take.MarkPreview()
    g:Show()
    g._veil:Fit()
    if Take.TilePage() then
        -- a preview picture drawn a frame later is drawn under A (StartPeek)
        local repaint = PreviewRepaint(module)
        local function Again(more)
            local pv = Take.Pv
            if not (pv and pv.key == key and pv.page == page) then return end
            Take.ScrollToTile(key)
            Take.MoreMarks()   -- no walk while the preview stands
            g._veil:Fit()
            if repaint then Take.InPreview(repaint) end
            if more then C_Timer.After(0, function() Again(false) end) end
        end
        C_Timer.After(0, function() Again(true) end)
    end
    -- the window's compare frame stays in sight over the banner's end
    if winFrame then winFrame:SetFrameLevel(g:GetFrameLevel() + 20) end
    return true
end

-- quiet: the page is built anew by the caller (a page switch, End).
function Take.EndPreview(quiet)
    local pv = Take.Pv
    if not pv then return end
    Take.PvDown()
    -- the spec and entry the page showed before
    if pv.mgr and pv.mgr.home then pcall(pv.mgr.home) end
    if quiet then
        -- a switched-away page is not kept as B built it
        pcall(EllesmereUI.InvalidateModulePageCache, EllesmereUI, pv.module)
        return
    end
    S.peekBuild = nil
    if S.active then
        S.filterPending = true
        Take.KeepLists(function() pcall(EllesmereUI.RefreshPage, EllesmereUI, true) end)
    end
end

-- The room a page without a header leaves at its top for the banner.
function EllesmereUI.ComparePreviewTop()
    local hdr = EllesmereUI._contentHeader
    return EllesmereUI.ComparePreviewing() and not (hdr and hdr:IsShown()) and 34 or 0
end

-------------------------------------------------------------------------------
--  Entries only in B on the pages that list theirs as tiles (Buff Manager,
--  Debuff Manager, Player Aura Bars): a pale tile at the list's end. A page
--  registers EllesmereUI._compareTiles[folder][page] = { entries(profile) ->
--  { key, bucket, src, name, group (inherited: its name), kind }, face(src),
--  why(e), room(bucket), rows(e) (dialog notes; { anchor = name, key }), with(e),
--  has(e), add(e), settle(e), after, keep, title, new }.
-------------------------------------------------------------------------------
Take.tilesDrawn = {}
function Take.TilePage()
    local module, page = EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage()
    local t = module and EllesmereUI._compareTiles and EllesmereUI._compareTiles[module]
    t = t and page and t[page] or nil
    return t, module, t and (module .. FS .. page)
end
-- B's entries A lacks in the view on screen (its bucket, then the groups it
-- inherits); nil while the page shows B or Compare is off.
function Take.TileList()
    local t, module, id = Take.TilePage()
    if not (t and S.active and S.passDone) or S.swapped or (S.peeking and not S.peekGone) then return nil, t, id end
    local live, copy, have, out = LiveProfileOf(module), S.copies[module], {}, {}
    if not (live and copy) then return nil, t, id end
    for _, e in ipairs(t.entries(live)) do have[e.key] = true end
    for _, e in ipairs(t.entries(copy)) do
        if not have[e.key] then
            e.why = t.why and t.why(e) or nil
            out[#out + 1] = e
        end
    end
    return out, t, id
end
function Take.TileSig(list)
    local sig = {}
    for i, e in ipairs(list or {}) do sig[i] = tostring(e.key) .. FS .. tostring(e.name) .. FS .. tostring(e.why) end
    local m = list and Take.Manager(EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage())
    if m then
        sig[#sig + 1] = m.key .. FS .. m.show .. FS .. tostring(m.only) .. FS .. tostring(m.same) .. FS .. tostring(m.why)
            .. FS .. tostring(Take.BaseIconsDiffer(m))
        -- and what its tooltip and the dots say
        for _, isB in ipairs({ false, true }) do
            for _, c in ipairs(Take.ManagerChanges(m, isB)) do sig[#sig + 1] = c.kind .. c.name .. tostring(c.key) end
        end
    end
    return table.concat(sig, PS)
end
-- B's entries on a page whose own list is empty (EllesmereUI._compareCards
-- [folder][page], DataBars): the page's empty state asks for them and draws a
-- card each; { key, text } as in the menus, none while B is shown.
function EllesmereUI.CompareCards()
    local list, id = Take.CardList()
    if id then Take.tilesDrawn[id] = Take.CardSig(list) end
    return list or {}
end
function Take.CardList()
    local module, page = EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage()
    local reg = module and page and EllesmereUI._compareCards and EllesmereUI._compareCards[module]
    if not (reg and reg[page]) then return nil end
    local id, r = module .. FS .. page, S.rows[module] and S.rows[module][page]
    if not (S.active and S.passDone) or S.swapped or S.peeking or Take.Pv then return nil, id end
    return r and r.emptyA and r.onlyB or nil, id
end
function Take.CardSig(list)
    local sig = {}
    for i, e in ipairs(list or {}) do sig[i] = tostring(e.key) .. FS .. tostring(e.text) end
    return table.concat(sig, PS)
end
-- The page is built again when the tiles it drew are not today's (the pass
-- ended, an undo, an entry added or removed by hand); once per state.
function Take.SyncTiles()
    if not S.active or not S.passDone or S.peeking or Take.Pv then return end
    local list, t, id = Take.TileList()
    local sig = list and Take.TileSig(list)
    if not t then
        list, id = Take.CardList()
        sig = Take.CardSig(list)
        -- a page with entries of its own draws no cards
        if id and not list then Take.tilesDrawn[id] = nil end
    end
    if not (id and list) then return end
    if sig == (Take.tilesDrawn[id] or "") then Take.tilesTried = nil; return end
    if Take.tilesTried == id .. sig then return end
    Take.tilesTried = id .. sig
    C_Timer.After(0, function()
        local now = tostring(EllesmereUI:GetActiveModule()) .. FS .. tostring(EllesmereUI:GetActivePage())
        if S.active and now == id and not S.peeking and not Take.Pv then EllesmereUI:RefreshPage(true) end
    end)
end
-- Compare ends: true when the page on screen shows such tiles; a page kept in
-- the cache with some is built anew at its next visit. keep: a restart.
function Take.FlushTiles(keep)
    if keep then return false end
    local id = tostring(EllesmereUI:GetActiveModule()) .. FS .. tostring(EllesmereUI:GetActivePage())
    local shown = false
    for k, sig in pairs(Take.tilesDrawn) do
        if sig ~= "" then
            if k == id then shown = true
            else pcall(EllesmereUI.InvalidateModulePageCache, EllesmereUI, k:match("^(.-)" .. FS)) end
        end
    end
    wipe(Take.tilesDrawn)
    Take.tilesTried = nil
    return shown
end

-- The entries with each one right after the one it is anchored to (e.under).
function Take.UnderTargets(list, t)
    local byKey, out, done = {}, {}, {}
    for _, e in ipairs(list) do byKey[e.key] = e end
    for _, e in ipairs(list) do
        local to = t.with and t.with(e)[1]
        e.under = to and byKey[to] and to or nil
    end
    local function Put(e)
        if done[e] then return end
        done[e], out[#out + 1] = true, e
        for _, x in ipairs(list) do if x.under == e.key then Put(x) end end
    end
    for _, e in ipairs(list) do if not e.under then Put(e) end end
    -- anchored in a circle: as they come
    for _, e in ipairs(list) do if not done[e] then e.under = nil; Put(e) end end
    return out
end
-- A profile's overrides for the current spec made on a manager's page (the
-- Debuff Manager's Base Icons: no part of the manager itself, but edited with
-- it): { fkey, val, label, meta } each. lacks: only those A does not hold.
function Take.PageOverrides(folder, page, isB, lacks)
    local Layer, out, seen = EllesmereUI.SpecOverrides_OverrideLayer, {}, {}
    local root = isB and S.bRoot or S.aRoot
    if not (Layer and root) then return out end
    local a = lacks and Layer(folder) or {}
    local b = isB and Layer(folder, root, S.bGid, true) or Layer(folder)
    for _, x in ipairs(root.specOverrides or {}) do
        if x.module == folder and x.page == page then
            local keys = {}
            for fk in pairs(x.values and x.values.default or {}) do
                -- a color recorded as one value: its channels, as the layer has them
                if x.tables and x.tables[fk] then
                    for c in ("rgba"):gmatch(".") do keys[fk .. "\30" .. c] = true end
                else
                    keys[fk] = true
                end
            end
            for fk in pairs(keys) do
                if b[fk] ~= nil and not seen[fk] and not (lacks and EllesmereUI.CompareSameDeep(a[fk], b[fk])) then
                    seen[fk] = true
                    out[#out + 1] = { fkey = fk, val = b[fk], label = tostring(x.slotLabel or x.label or "?"),
                        meta = { slotLabel = x.slotLabel, module = folder, page = page, section = x.section } }
                end
            end
        end
    end
    table.sort(out, function(p, q) return p.fkey < q.fkey end)
    return out
end

-- What e's custom manager (Take.Manager) of A or B changes against the default
-- one of the same profile (manager.changes), once per entry e.
function Take.ManagerChanges(e, isB)
    local k, m, layer = isB and "chB" or "chA", e.t, e.la
    if isB then layer = e.lb end
    if e[k] or not layer or S.swapped then return e[k] or {} end
    local live = LiveProfileOf(e.folder)
    local ok, out = Take.Try(function()
        local st = isB and S.bRoot[m.spec]
        local base = isB and (st and st.baselineLayout or m.live((S.bRoot.addons or {})[e.folder] or {})) or m.live(live)
        return m.changes(layer, base or layer, isB and e.copy or live, isB and live or nil)
    end)
    out = ok and out or {}
    table.sort(out, function(p, q)
        if p.name ~= q.name then return p.name < q.name end
        return tostring(p.key) < tostring(q.key)
    end)
    e[k] = out
    return out
end

-- Names, each once, at most three: "A, B, C and 2 more".
local function Few(list, field)
    local out, seen = {}, {}
    for _, x in ipairs(list) do
        local n = x[field]
        if not seen[n] then seen[n] = true; out[#out + 1] = n end
    end
    if #out <= 3 then return table.concat(out, ", ") end
    return EllesmereUI.Lf("%1$s and %2$d more", table.concat(out, ", ", 1, 3), #out - 3)
end
-- Whether the overrides made on e's page differ (both have one), which e.same
-- leaves out.
local function PageDiffers(e)
    if not (e.la and e.lb and e.t.page) then return false end
    if #Take.PageOverrides(e.folder, e.page, true, true) > 0 then return true end
    local own = Take.PageOverrides(e.folder, e.page, false)
    local b = own[1] and EllesmereUI.SpecOverrides_OverrideLayer(e.folder, S.bRoot, S.bGid, true) or {}
    for _, o in ipairs(own) do
        if not EllesmereUI.CompareSameDeep(o.val, b[o.fkey]) then return true end
    end
    return false
end
function Take.BaseIconsDiffer(e) return e.same and PageDiffers(e) or false end
-- How far e's custom manager (one profile's alone) is from its default one.
local function DefaultLine(e, isB)
    local n, base = { changed = 0, added = 0, removed = 0 }, false
    for _, c in ipairs(Take.ManagerChanges(e, isB)) do
        if c.key == "base" then base = true else n[c.kind] = n[c.kind] + 1 end
    end
    if e.t.page and #Take.PageOverrides(e.folder, e.page, isB) > 0 then base = true end
    local t = {}
    if n.changed > 0 then t[#t + 1] = EllesmereUI.Lf("%1$d changed", n.changed) end
    if n.added > 0 then t[#t + 1] = EllesmereUI.Lf("%1$d added", n.added) end
    if n.removed > 0 then t[#t + 1] = EllesmereUI.Lf("%1$d removed", n.removed) end
    if #t == 0 then
        return base and EllesmereUI.L("Only Base Icons differ from the default") or EllesmereUI.L("An unchanged copy of the default manager")
    end
    if base then t[#t + 1] = EllesmereUI.L("Base Icons changed") end
    return EllesmereUI.Lf("Against the default: %1$s", table.concat(t, ", "))
end

local function GoldLine(s)
    local c = Take.GOLD
    return string.format("|cff%02x%02x%02x%s|r", c[1] * 255 + 0.5, c[2] * 255 + 0.5, c[3] * 255 + 0.5, (tostring(s):gsub("|", "||")))
end
local function CmpLine(s) return string.format("|cff%02x%02x%02x%s|r", CMP_R * 255 + 0.5, CMP_G * 255 + 0.5, CMP_B * 255 + 0.5, s) end

-- What the tile's last line says of it.
local function StateLine(e)
    if e.only then return Take.OnlyTag(not e.onlyA, true) end
    if e.same then
        return Take.TipLine(Take.TIP_DIM, Take.BaseIconsDiffer(e) and EllesmereUI.L("The same, except Base Icons")
            or EllesmereUI.L("The same in both profiles"))
    end
    return CmpLine(EllesmereUI.Lf("Differs from '%1$s'", ShortName(S.bName)))
end

-- The tile's tooltip, what the tile does not say: the group in each profile,
-- how far it is from the default, why it cannot be imported. Text and footer.
function Take.ManagerTip(e)
    local t = { GoldLine(e.name) }
    local function Dim(s) t[#t + 1] = Take.TipLine(Take.TIP_DIM, s) end
    local ga, gb = e.a and tostring(e.a.name or "?"), e.b and tostring(e.b.name or "?")
    if e.only or ga == gb then Dim(EllesmereUI.Lf("Override group: %1$s", e.show))
    else
        Dim(EllesmereUI.Lf("Group in '%1$s': %2$s", ShortName(S.aName), ga))
        Dim(EllesmereUI.Lf("Group in '%1$s': %2$s", ShortName(S.bName), gb))
    end
    if e.only then t[#t + 1] = Take.TipLine(Take.TIP_NAME, DefaultLine(e, not e.onlyA)) end
    local why = e.why or e.imp and InCombatLockdown() and EllesmereUI.L("Not in combat") or nil
    if why then t[#t + 1] = Take.TipLine(Take.TIP_WARN, why) end
    return table.concat(t, "\n"), not e.only and not e.same and EllesmereUI.L("Click to view both") or EllesmereUI.L("Click to preview")
end

-- The tooltip of the gold dot on an entry's tile a custom manager changes or
-- leaves out (Take.OverrideDot), nil: none does.
function Take.ManagerDot(folder, page, key)
    local e = Take.Manager(folder, page)
    if not e or not S.passDone or S.peeking then return nil end
    local pv, t = Take.Pv, {}
    local inside = pv and pv.mgr and true or false
    for _, isB in ipairs({ false, true }) do
        local kind
        if not inside or pv.mgr.isB == isB then
            for _, c in ipairs(Take.ManagerChanges(e, isB)) do if c.key ~= nil and c.key == key then kind = c.kind end end
            if key == "base" and e.t.page and (isB and e.lb or not isB and e.la)
                and #Take.PageOverrides(folder, page, isB) > 0 then kind = "changed" end
        end
        if kind then
            t[#t + 1] = EllesmereUI.Lf("%1$s in '%2$s' by %3$s",
                GoldLine(kind == "removed" and EllesmereUI.L("Removed") or EllesmereUI.L("Overridden")),
                (ShortName(isB and S.bName or S.aName):gsub("|", "||")),
                (tostring((isB and e.b or e.a).name or "?"):gsub("|", "||")))
        end
    end
    if #t == 0 then return nil end
    if not inside then t.foot = EllesmereUI.Lf("Click '%1$s' below to preview", e.name) end
    return t
end

-- The page's custom manager for its Overrides list (BM_BuildOverrideList), nil:
-- none or not compared now, false: the page is built to show that manager.
function EllesmereUI.CompareManager()
    if Take.Pv and Take.Pv.mgr and not Take.Pv.ready then return false end
    if not (S.active and S.passDone) or S.swapped or S.peeking then return nil end
    return Take.Manager(EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage())
end

-- Its tile: gold as every override, with an edge running into the compare
-- colour while it counts; a click shows the manager. Returns the height.
function EllesmereUI.CompareManagerTile(parent, y, e, opts)
    local h, tile = EllesmereUI.BuildManagerTile(parent, y, {
        width = opts.width, fontPath = opts.fontPath, height = opts.height, textRight = -12,
        title = (e.name:gsub("|", "||")), subtitle = (e.show:gsub("|", "||")), ghost = Take.GOLD,
        iconApply = function(tex) EllesmereUI.SpecOverrides_ApplyGroupIcon(tex, (e.a or e.b).icon) end,
        onSelect = function()
            EllesmereUI.HideWidgetTooltip()
            Take.PreviewManager(e)
        end,
    })
    local pale = e.only and not e.onlyA
    if tile._cmpIcon and not pale then tile._cmpIcon:SetAlpha(1) end
    Take.DressGhost(tile, e, opts.width, h)
    Take.TileLine(tile, StateLine(e), -12)
    Take.ghosts[tile] = true
    return h
end

-- Shows a custom manager read only: the whole page built on a copy of its
-- profile with the manager in it and the spec's overrides. isB: B's (default:
-- the one that could be imported, else A's); key: the entry selected; from: the
-- preview it follows (Take.Pv.mgr), whose copies and way back it keeps. Where
-- both profiles have one, B's copy takes the numbers of A's and what differs
-- between them is found (diff: list, by key).
function Take.PreviewManager(e, isB, key, from)
    if isB == nil then isB = e.lb ~= nil and not e.same end
    local PV = EllesmereUI.PageVariants
    local v = PV and PV(e.folder, e.page)
    local mgr = { e = e, isB = isB, pair = from and from.pair, diff = from and from.diff, home = from and from.home or v and v.restore }
    if not mgr.pair then
        local live, pair = LiveProfileOf(e.folder), {}
        local function View(b)
            local view = EllesmereUI.Lite.DeepCopy(b and S.copies[e.folder] or live)
            if not b then
                for _, db in ipairs(Registry()) do
                    if db.folder == e.folder and type(db._profileDefaults) == "table" then
                        EllesmereUI.Lite.DeepMergeDefaults(view, db._profileDefaults)
                    end
                end
            end
            e.t.view(b and e.lb or e.la, view, b and (pair.a or live) or nil, e.la and e.lb and (b and e.la or e.lb) or nil)
            if b then ApplyOverrides(e.folder, view, false)
            else
                ApplyOverrides(e.folder, view, false, S.aRoot,
                    EllesmereUI.Conditions_AppliedGid and EllesmereUI.Conditions_AppliedGid() or nil)
            end
            return view
        end
        local ok = Take.Try(function()
            if e.la then pair.a = View(false) end
            if e.lb then pair.b = View(true) end
            local page = PageDiffers(e)
            if not (pair.a and pair.b) or e.same and not page then return end
            local d = { by = {}, list = e.t.diff(pair.b, pair.a) }
            -- a switch of one spec is found under that spec's view (Take.MgrDiff)
            for _, x in ipairs(d.list) do d.by[x.switch and x.bucket .. FS .. tostring(x.key) or x.key] = x end
            if page and not d.by.base then
                d.by.base = { key = "base", bucket = "allspecs", kind = "changed", text = L(e.t.page) }
                d.list[#d.list + 1] = d.by.base
            end
            table.sort(d.list, function(x, y)
                if x.text ~= y.text then return x.text < y.text end
                return tostring(x.key) < tostring(y.key)
            end)
            mgr.diff = d
        end)
        if not ok then return false end
        mgr.pair = pair
    end
    mgr.view, mgr.at = isB and mgr.pair.b or mgr.pair.a, v and v.view
    if key == nil then key = v and v.currentKey end
    return EllesmereUI.ComparePreviewEntry(key, e.name, isB and e.imp and function() Take.ImportTile(e) end or nil,
        tostring((isB and e.b or e.a).name or "?"), mgr)
end

-- The dialog's line of the custom manager B has (Take.Manager): imported
-- whole, into the group of the current spec.
function Take.ManagerSlot(e, t)
    local m, slot = e.t, { title = e.name, frame = _G.EllesmereUIFrame, items = {}, note = EllesmereUI.L("Imported whole") }
    local rows, others, g, sid, gid = {}, {}, nil, nil, nil
    local came, ovs = {}, Take.PageOverrides(e.folder, e.page, true, true)
    local part = e.sub   -- the line names the group it goes into
    if not e.why then
        g, sid = EllesmereUI.SpecOverrides_ManagerGroup(m.dm, e.sub)
        if not g then
            part = EllesmereUI.Lf("Into new group '%1$s'", e.sub)
            rows[1] = { text = EllesmereUI.L("Created for this spec only") }
            for _, x in ipairs(S.aRoot.specOverrideGroups or {}) do
                if x.name == e.sub and not rows[2] then
                    rows[2] = { warn = true, text = EllesmereUI.Lf("'%1$s' has another group of this name", S.aName or "?") }
                end
            end
        else
            local to = tostring(g.name or "?")
            part = EllesmereUI.Lf("Into group '%1$s'", to)
            if to ~= e.sub then rows[1] = { text = EllesmereUI.Lf("From group '%1$s' in '%2$s'", e.sub, S.bName or "?") } end
            for _, id in ipairs(g.specs or {}) do
                if id ~= sid then others[#others + 1] = EllesmereUI.SpecOverrides_SpecName(id) end
            end
            if #others > 0 then
                rows[#rows + 1] = { warn = true, text = EllesmereUI.Lf("Also applies to %1$s", table.concat(others, ", ")) }
            end
        end
        if e.a then
            -- A's may be another group's: a conditional's
            local here = g and e.a.id == g.id and e.a.name == g.name
            rows[#rows + 1] = { warn = true, text = here and EllesmereUI.L("Replaces this group's custom manager")
                or EllesmereUI.Lf("Takes the place of the one from '%1$s'", tostring(e.a.name or "?")) }
        end
        local names, stay, cond, had = {}, {}, {}, {}
        local pre = m.page and L(m.page) .. " " or ""
        for _, o in ipairs(ovs) do
            -- another group of the spec, or the applied conditional, holds it already
            local code = EllesmereUI.SpecOverrides_ImportOverrideBlocked(o.fkey, o.meta.section, g or { specs = { sid } })
            if code then
                o.skip = true
                if not had[o.label] then
                    local to = code == "conflict" and stay or cond
                    to[#to + 1] = pre .. L(o.label)
                end
            elseif not had[o.label] then names[#names + 1] = pre .. L(o.label) end
            had[o.label] = true
        end
        if #names > 0 then rows[#rows + 1] = { text = EllesmereUI.Lf("Also takes over: %1$s", table.concat(names, ", ")) } end
        if #stay > 0 then rows[#rows + 1] = { warn = true, text = EllesmereUI.Lf("Not taken, another group overrides it: %1$s", table.concat(stay, ", ")) } end
        if #cond > 0 then rows[#rows + 1] = { warn = true, text = EllesmereUI.Lf("Not taken: %1$s", table.concat(cond, ", ")) } end
        local new, other = m.filters(e.src, e.copy)
        for _, n in ipairs(new) do
            rows[#rows + 1] = { text = EllesmereUI.Lf("Also adds the filter '%1$s' to '%2$s'", n, S.aName or "?") }
        end
        if #other > 1 then
            for i, n in ipairs(other) do other[i] = { n = n } end
            rows[#rows + 1] = { warn = true, text = EllesmereUI.Lf("Uses your filters, which have other spells: %1$s", Few(other, "n")) }
        elseif other[1] then
            rows[#rows + 1] = { warn = true, text = EllesmereUI.Lf("Uses your filter '%1$s', which has other spells", other[1]) }
        end
    end
    local function Has()
        local now = Take.Manager(e.folder, e.page)
        return not now or now.same or false
    end
    -- The raid frames stay on the spec's own Debuff Manager while comparing: they take
    -- the changed one now, a pull could not resize their icons (_ERF_DMTipHold).
    local function Follow()
        if not (m.dm and EllesmereUI._soBaseManagers) then return end
        EllesmereUI._soDmHeld = false   -- neither a group nor none: read anew
        EllesmereUI.SpecOverrides_ApplyDm()
    end
    slot.items[1] = { part = part, a = e.a and EllesmereUI.L("Custom") or EllesmereUI.L("None"), b = EllesmereUI.L("Custom"),
        tbbKey = e.key, reason = e.why, item = true, spell = true, frame = slot.frame, kind = "toggle", val = { n = 1, true },
        -- one that replaces A's or reaches other specs is never ticked for the user
        offByDefault = (e.a or #others > 0) and true or nil, rows = #rows > 0 and rows or nil,
        get = Has, keep = t.keep,
        deepFn = function() return EllesmereUI.SpecOverrides_ManagerStores(m.dm) end,
        -- no undo once the group it made holds overrides or another layout of its own
        guard = function() return g ~= nil or gid == nil or not EllesmereUI.SpecOverrides_GroupUsed(gid, m.dm, came) end,
        stores = #ovs > 0,
        after = t.after,
        last = function()
            Take.ManagerReset()
            if gid then EllesmereUI.SpecOverrides_ManagerChanged(m.dm, gid) end
            Follow()
        end,
        -- runs only with true (undo's record passes false)
        set = function(v)
            if v ~= true or Has() then return end
            gid = EllesmereUI.SpecOverrides_ImportManager(m.dm, m.put(e.src, e.copy), e.b)
            for _, o in ipairs(gid and ovs or {}) do
                if not o.skip then
                    came[o.fkey], o.meta.group = true, EllesmereUI.SpecOverrides_GroupById(gid)
                    EllesmereUI.SpecOverrides_ImportOverride(o.fkey, o.val, o.meta)
                end
            end
            Take.ManagerReset()
            if not (gid and Has()) then return end
            local to = EllesmereUI.SpecOverrides_GroupById(gid)
            Take.mgrDone = EllesmereUI.Lf("Imported the %1$s for '%2$s'", e.name, tostring(to and to.name or "?"))
            C_Timer.After(0, function() Follow(); Take.ScrollToTile(e.key) end)
        end }
    return slot
end

-- The dialog's lines of those entries, nil on every other page.
function Take.TileSlots()
    local list, t = Take.TileList()
    if not t then return nil end
    local own = list and Take.Manager(EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage())
    local slots = own and not own.onlyA and not own.same and { Take.ManagerSlot(own, t) } or {}
    if not list or #list == 0 then return slots end
    list = Take.UnderTargets(list, t)
    -- one group for all: said once, else on each line
    local group = list[1].group
    for _, e in ipairs(list) do if e.group ~= group then group = nil end end
    local slot = { title = L(t.title), frame = _G.EllesmereUIFrame, items = {},
        note = group and EllesmereUI.Lf("Added to %1$s", group) or EllesmereUI.L("Added at the end of the list") }
    local room, wait = {}, {}
    for _, e in ipairs(list) do
        local r = t.room and t.room(e.bucket)
        if r and not e.why then
            room[e.bucket] = room[e.bucket] or r
            wait[e.bucket] = (wait[e.bucket] or 0) + 1
            if wait[e.bucket] > r then slot.note = EllesmereUI.Lf("Room for %1$d more", r) end
        end
        local rows = not e.why and t.rows and t.rows(e) or nil
        if e.group and not group and not e.why then
            rows = rows or {}
            rows[#rows + 1] = { text = EllesmereUI.Lf("Import adds it to %1$s", e.group) }
        end
        slot.items[#slot.items + 1] = { part = e.name, a = EllesmereUI.L("None"), b = L(t.new), tbbKey = e.key, reason = e.why,
            item = true, spell = true, frame = slot.frame, kind = "toggle", val = { n = 1, true },
            -- a group changes every spec that inherits it; past the maximum nothing more fits
            offByDefault = (e.group or (r and (wait[e.bucket] or 0) > r)) and true or nil,
            rows = rows, under = e.under,
            get = function() return t.has(e) end, after = t.after, keep = t.keep,
            settle = t.settle and function() t.settle(e) end or nil,
            -- runs only with true (undo's record passes false)
            set = function(v)
                if v ~= true or t.has(e) then return end
                t.add(e)
                if not t.has(e) then return end
                local module, page = EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage()
                local pv = EllesmereUI.PageVariants and EllesmereUI.PageVariants(module, page)
                if pv then pv.setter(e.key) end
                C_Timer.After(0, function() Take.ScrollToTile(e.key) end)
            end }
    end
    table.insert(slots, 1, slot)
    return slots
end

-- A tile's own import: the dialog with its line ticked and, not ticked, the
-- entries it hangs on (t.with: an anchor's target A lacks).
function Take.PreviewTile(e)
    return EllesmereUI.ComparePreviewEntry(e.key, e.name, not e.why and function() Take.ImportTile(e) end or nil, e.group)
end
function Take.ImportTile(e)
    local t = Take.TilePage()
    local only = {}
    for _, k in ipairs(t and t.with and not e.mgr and t.with(e) or {}) do only[k] = false end
    only[e.key] = true
    Take.OpenDialog(only)
end

-- What makes a built tile a ghost: corners, tint and Import (or the lock) on
-- hover, the tooltip; a click previews the entry. It rides on the pooled tile.
function Take.DressGhost(tile, e, w, h)
    local g = tile._euiCmpGhost
    if not g then
        g = CreateFrame("Frame", nil, tile)
        g._dash = {}
        g._hl = g:CreateTexture(nil, "BACKGROUND")
        g._hl:SetAllPoints(tile)
        g._hl:SetColorTexture(CMP_R, CMP_G, CMP_B, 0.08)
        g._imp = CreateFrame("Button", nil, g)
        PP.Size(g._imp, 56, 16)
        PP.Point(g._imp, "RIGHT", tile, "RIGHT", -10, 0)
        EllesmereUI.MakeStyledButton(g._imp, EllesmereUI.L("Import"), 11, Take.BTN_COLOURS, function()
            EllesmereUI.HideWidgetTooltip()
            if g._e then Take.ImportTile(g._e) end
        end)
        g._imp:HookScript("OnLeave", function() if g._leave then g._leave() end end)
        g._lock = g:CreateTexture(nil, "OVERLAY")
        g._lock:SetTexture(EllesmereUI.MEDIA_PATH .. "icons\\eui-lock-locked.png")
        PP.Size(g._lock, 9, 12)
        PP.Point(g._lock, "RIGHT", tile, "RIGHT", -20, 0)
        g._lock:SetVertexColor(Take.LOCK[1], Take.LOCK[2], Take.LOCK[3], 1)
        tile._euiCmpGhost = g
        local Pool = EllesmereUI._Pool
        if Pool and Pool.Gen and Pool.Gen(tile) then
            Pool.Attach(tile, g, "_euiCmpGhost", function(x) x._e = nil; x:Hide() end)
        end
    end
    g._e = e
    g:ClearAllPoints()
    g:SetPoint("TOPLEFT", tile, "TOPLEFT", 4, -4)
    g:SetSize(w - 8, h - 8)
    g:SetFrameLevel(tile:GetFrameLevel() + 3)
    g._imp:SetFrameLevel(g:GetFrameLevel() + 2)
    Spells.GhostFrame(g, w - 8, h - 8)
    if e.mgr and not (e.only and not e.onlyA) then
        for _, d in ipairs(g._dash) do d:Hide() end
    end
    -- a custom manager that counts: gold at the top running into the compare
    -- colour, as the mark of a row with an override
    if e.mgr and not g._edge then
        g._edge = g:CreateTexture(nil, "OVERLAY")
        PP.Width(g._edge, 2)
        local c = Take.GOLD
        if CreateColor and g._edge.SetGradient then
            g._edge:SetColorTexture(1, 1, 1, 1)
            g._edge:SetGradient("VERTICAL", CreateColor(CMP_R, CMP_G, CMP_B, 0.95), CreateColor(c[1], c[2], c[3], 0.95))
        else
            g._edge:SetColorTexture(c[1], c[2], c[3], 0.95)
        end
    end
    if g._edge then
        g._edge:ClearAllPoints()
        g._edge:SetPoint("TOPLEFT", tile, "TOPLEFT", 0, 0)
        g._edge:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 0, 0)
        g._edge:SetShown(e.mgr and not e.same or false)
    end
    local function Why() return e.why or (InCombatLockdown() and EllesmereUI.L("Not in combat")) or nil end
    local function Hover(on)
        g._hl:SetShown(on)
        g._imp:SetShown(on and not Why() and (not e.mgr or e.imp) or false)
        g._lock:SetShown(on and Why() ~= nil and (not e.mgr or e.why ~= nil))
        if not on then EllesmereUI.HideWidgetTooltip(); return end
        if e.mgr then
            local text, foot = Take.ManagerTip(e)
            EllesmereUI.ShowWidgetTooltip(tile, text, { justify = "LEFT", footer = foot })
            return
        end
        local t = { Take.TipLine(Take.TIP_NAME, e.name), Take.OnlyTag(true, true) }
        for _, s in ipairs(e.info or {}) do t[#t + 1] = Take.TipLine(Take.TIP_DIM, s) end
        if e.group then t[#t + 1] = Take.TipLine(Take.TIP_DIM, EllesmereUI.Lf("Import adds it to %1$s", e.group)) end
        if Why() then t[#t + 1] = Take.TipLine(Take.TIP_WARN, Why()) end
        t[#t + 1] = "\n" .. Take.TipLine(Take.TIP_DIM, EllesmereUI.L("Click to preview"))
        EllesmereUI.ShowWidgetTooltip(tile, table.concat(t, "\n"), { justify = "LEFT" })
    end
    local function Leave() if not tile:IsMouseOver() then Hover(false) end end
    tile:SetScript("OnEnter", function() Hover(true) end)
    tile:SetScript("OnLeave", Leave)
    g._leave = Leave
    g._hl:Hide()
    g._imp:Hide()
    g._lock:Hide()
    g:Show()
end

-- Draws the ghost tiles from y on in parent; returns the new y. opts: width,
-- fontPath, kind (only entries of it), height.
function EllesmereUI.CompareGhostTiles(parent, y, opts)
    local list, t, id = Take.TileList()
    if id and not S.swapped then Take.tilesDrawn[id] = Take.TileSig(list) end
    local mine = {}
    for _, e in ipairs(list or {}) do
        if not opts.kind or e.kind == opts.kind then mine[#mine + 1] = e end
    end
    if #mine == 0 then return y end
    -- icon and tooltip lines read B's own filters
    UnderB(function()
        for _, e in ipairs(mine) do
            local ok, icon, info = pcall(t.face, e.src, e)
            if ok then e.icon, e.info = icon, info end
        end
    end)
    for _, e in ipairs(mine) do
        local open = Take.Pv and not Take.Pv.ready and Take.Pv.key == e.key or false
        local h, tile = EllesmereUI.BuildManagerTile(parent, y, {
            width = opts.width, fontPath = opts.fontPath, height = opts.height, icon = e.icon,
            title = (e.name:gsub("|", "||")), textRight = -72, ghost = { CMP_R, CMP_G, CMP_B },
            inherited = e.group ~= nil, selected = open,
            subtitle = e.group or EllesmereUI.Lf("Only in '%1$s'", ShortName(S.bName)),
            onSelect = function()
                EllesmereUI.HideWidgetTooltip()
                Take.PreviewTile(e)
            end,
        })
        Take.DressGhost(tile, e, opts.width, h)
        Take.OnlyLine(tile, e.group ~= nil, -72)
        Take.ghosts[tile] = true
        y = y - h
    end
    return y
end

-------------------------------------------------------------------------------
--  Hooks, installed on the first start; every one is a no-op while the mode
--  is off.
-------------------------------------------------------------------------------
local hooked = false
local function InstallHooks()
    if hooked then return end
    hooked = true
    -- A page refresh follows writes that skip the widget setter (undo, redo,
    -- page reset): the shown module's raw count is recomputed too.
    -- A built page with Only differences pending is walked in the same frame
    -- (SelectPage and RefreshPage build synchronously): the rows it hides are
    -- never drawn first.
    local function onPage()
        if not S.active then return end
        local module = EllesmereUI:GetActiveModule()
        if module and (S.copies[module] or ROOT_MODULES[module]) then S.dirty[module] = true end
        if S.onlyDiff and S.filterPending then WalkNow() else RequestWalk() end
    end
    -- A new page: Only differences is applied to it, and modules written on
    -- a variant page count again.
    local function onNewPage()
        local pv = Take.Pv
        if pv then
            -- a click on the open tab or module switches nothing: this page
            -- still shows B and is built again
            Take.EndPreview(not (pv.module == EllesmereUI:GetActiveModule() and pv.page == EllesmereUI:GetActivePage()))
            S.peekBuild = nil
        end
        if S.active then
            S.filterPending = true
            for folder in pairs(S.passDirty) do
                S.passDirty[folder] = nil
                RunPass(folder)
            end
        end
        onPage()
    end
    -- An undo takes back what the import's note says.
    hooksecurefunc(EllesmereUI, "UndoLast", function()
        local banner = I.Strip()
        if banner and banner._takeNote then banner._takeNote:Hide() end
    end)
    -- A typed page search wins over Only differences: its results take the
    -- place of the note, which comes back with the filter.
    local typed = false
    if EllesmereUI.ApplyInlineSearch then
        hooksecurefunc(EllesmereUI, "ApplyInlineSearch", function(_, query)
            local now = query ~= nil and query ~= ""
            if now == typed then return end
            typed = now
            if not S.active then return end
            if now then Take.FilterNote(false)
            else S.filterPending = S.filterPending or S.onlyDiff; RequestWalk() end
        end)
    end
    if EllesmereUI.SelectModule then hooksecurefunc(EllesmereUI, "SelectModule", onNewPage) end
    if EllesmereUI.SelectPage then hooksecurefunc(EllesmereUI, "SelectPage", onNewPage) end
    if EllesmereUI.RefreshPage then
        hooksecurefunc(EllesmereUI, "RefreshPage", function(_, force)
            -- A refresh from elsewhere while a preview stands: a rebuild
            -- (undo) shows A again and ends it, a re-read is done under B.
            if Take.Pv and Take.Pv.ready then
                if force then
                    local picture = Take.Pv.picture
                    Take.PvDown()
                    Take.pvEnd = GetTime()
                    S.peekBuild = nil
                    if picture then picture() end
                elseif not S.swapped then
                    Take.RereadPv()
                    Take.HideSelectors(true)
                    Take.MarkPreview()
                end
            end
            -- The peek's own builds (StartPeek, StopPeek) walk by themselves.
            if S.peekBuild then return end
            if force then
                S.filterPending = true
                -- Undo, a page or module reset: other pages may have changed too.
                local module = S.active and EllesmereUI:GetActiveModule()
                if module then S.passDirty[module] = true end
            end
            onPage()
        end)
    end
    if EllesmereUI.SpecOverrides_Apply then
        hooksecurefunc(EllesmereUI, "SpecOverrides_Apply", RequestRestart)
    end
    -- A jump to one setting (search result, "Open Settings" notice) lands on
    -- a row Only differences may hide: the filter goes off first.
    local nav = EllesmereUI.NavigateToElementSettings
    if nav then
        EllesmereUI.NavigateToElementSettings = function(...)
            local _, module, page = ...
            local args = { n = select("#", ...), ... }
            if EllesmereUI.CompareAskLeave(module, page, function() nav(unpack(args, 1, args.n)) end) then return end
            if S.active and S.onlyDiff then
                S.onlyDiff = false
                UpdateOnlyButton()
                if EllesmereUI.SetInlineRowFilter then EllesmereUI.SetInlineRowFilter(nil) end
                Take.FilterNote(false)
            end
            return nav(...)
        end
    end
    -- Click to Edit Anything closes the panel, which would end the comparison:
    -- the key binding and /euiedit say so instead (its row is locked).
    local edit = EllesmereUI.ToggleClickToEdit
    if edit then
        EllesmereUI.ToggleClickToEdit = function(...)
            local why = EllesmereUI.CompareEditLock()
            if why then EllesmereUI.PrintError(why); return end
            return edit(...)
        end
    end
    if EllesmereUI.SpecOverrides_CondTransition then
        hooksecurefunc(EllesmereUI, "SpecOverrides_CondTransition", function()
            S.condMoved = S.active or S.building ~= nil
            RequestRestart()
        end)
    end
    -- A context change (party, instance, keybind tier) that flips only B's
    -- ladder never transitions A: B's group is resolved again on every
    -- recheck. In combat the recheck defers and its regen drain lands here.
    if EllesmereUI.Conditions_Recheck then
        hooksecurefunc(EllesmereUI, "Conditions_Recheck", function()
            if (S.active or S.building == 2) and not InCombatLockdown() and ResolveBGid() ~= S.bGid then
                RequestRestart()
            end
        end)
    end
    -- A write can reach other pages (shared keys, other selections): once
    -- the writes go quiet for a second, the written modules are counted
    -- again, so tab pills and the sidebar follow without a page change.
    local flushGen = 0
    local function RequestPassFlush()
        flushGen = flushGen + 1
        local gen = flushGen
        C_Timer.After(1, function()
            if gen ~= flushGen or not S.active then return end
            if S.peeking or EllesmereUI._sliderDragging or EllesmereUI._colorDragging then RequestPassFlush(); return end
            for folder in pairs(S.passDirty) do
                S.passDirty[folder] = nil
                RunPass(folder)
            end
        end)
    end
    -- A slider drag writes without a page refresh: every widget write
    -- re-marks, and the written module's raw differences are dropped.
    local function OnWrite()
        if not S.active then return end
        local module = EllesmereUI:GetActiveModule()
        if module and (S.copies[module] or ROOT_MODULES[module]) then S.dirty[module] = true end
        -- The live walk recounts only the page on screen; the module's
        -- other pages follow with the quiet flush (or the next page change).
        if module then S.passDirty[module] = true; RequestPassFlush() end
        RequestWalk()
    end
    if EllesmereUI._NotifySettingWrite then
        hooksecurefunc(EllesmereUI, "_NotifySettingWrite", OnWrite)
    end
    -- Checklist clicks and drops skip _NotifySettingWrite (opt-in there,
    -- opts.notifyWrites): the list widgets tell Compare directly.
    EllesmereUI.CompareWrite = OnWrite
    if EllesmereUI.SwitchProfile then
        hooksecurefunc(EllesmereUI, "SwitchProfile", function() if S.active then End() end end)
    end
    if EllesmereUI.DeleteProfile then
        hooksecurefunc(EllesmereUI, "DeleteProfile", function(name)
            if S.active and (name == S.bName or name == S.aName) then End() end
        end)
    end
    if EllesmereUI.RenameProfile then
        hooksecurefunc(EllesmereUI, "RenameProfile", function(old)
            if S.active and (old == S.bName or old == S.aName) then End() end
        end)
    end
    -- Unconditional: a start still building (S.active not yet set) ends too.
    -- Not while Unlock Mode opens (it hides the panel): compare keeps running
    -- and shows its ghosts there (Ghosts.OnUnlock ends it if the panel stays shut).
    EllesmereUI:RegisterOnHide(function()
        -- a fade-out stands still in a hidden window: the card goes at once
        HideCard()
        Take.HideDock(true)
        if not Ghosts.UnlockSession() then End(); return end
        -- The custom Buff and Debuff Manager are live meanwhile: a pull suspends
        -- Unlock Mode without telling, the frames would fight with the base ones.
        -- Only now: the page still on screen would open their editing session.
        if EllesmereUI.SpecOverrides_BaseManagers then EllesmereUI.SpecOverrides_BaseManagers(false) end
    end)
    -- Opened while a fight holds Unlock Mode back (until half a second after it):
    -- the page shows and writes the base managers again. (Unlock Mode itself
    -- hides a window opened over it.)
    EllesmereUI:RegisterOnShow(function()
        local root = _G.EllesmereUIFrame
        if (S.active or S.building) and root and root:IsShown() and not Ghosts.UnlockOpen() then Ghosts.BaseBack() end
    end)
    -- Folded to the mini window no walk runs (Walk): one when it unfolds.
    EllesmereUI:RegisterOnCollapse(function(on) if not on then RequestWalk() end end)
    if EllesmereUI.RegisterUnlockModeListener then
        EllesmereUI:RegisterUnlockModeListener("EUI_ProfileCompare", Ghosts.OnUnlock, Ghosts.OnPause)
    end
    -- A bar created in Unlock Mode registers its element late: B is read again.
    if EllesmereUI.RegisterUnlockElements then
        hooksecurefunc(EllesmereUI, "RegisterUnlockElements", Ghosts.QueueRefresh)
    end
end

-- A module (page nil) or one of its pages is locked while the mode runs
-- (EUI_NS.CompareBlocks, EllesmereUI_Panel.lua).
function EllesmereUI.CompareLocked(module, page)
    if not S.active then return false end
    local ex = Excluded(module)
    if type(ex) == "table" then return (page and ex[page]) == true end
    return ex == true
end

-- Why Click to Edit Anything cannot be entered now, or nil: the mode closes
-- the panel. One already on can still be left.
function EllesmereUI.CompareEditLock()
    if not S.active or EllesmereUI._clickToEditActive then return nil end
    return EllesmereUI.L("Click to Edit Anything can't be used while two profiles are compared. Close the comparison first.")
end

-- A jump (search result, "Open Settings") to a locked page: asks to close the
-- comparison, then go() runs. False when the page is not locked.
function EllesmereUI.CompareAskLeave(module, page, go)
    -- undo and redo jump to the row on the page they already stand on
    if EllesmereUI._undoJump then return false end
    if module and EllesmereUI._ResolveMovedPage then module, page = EllesmereUI._ResolveMovedPage(module, page) end
    if not (EllesmereUI.CompareLocked(module) or EllesmereUI.CompareLocked(module, page)) then return false end
    EllesmereUI:ShowConfirmPopup({
        title = EllesmereUI.L("Compare & Import"),
        message = EllesmereUI.L("This page can't be compared. Close the comparison to open it."),
        confirmText = EllesmereUI.L("Close & Open"),
        cancelText = EllesmereUI.L("Cancel"),
        onConfirm = function() End(); go() end,
    })
    return true
end

-------------------------------------------------------------------------------
--  Start / End
-------------------------------------------------------------------------------
-- keep: a restart (Start right after) keeps the shown counts, the row
-- filter and the expanded sections until the new pass has finished.
End = function(keep)
    S.Unwind(0)   -- a peek the game cut off
    S.peekBuilding = nil
    -- (a spec change may build the page anew first, which ends the preview)
    local previewed = Take.Pv ~= nil or (Take.pvEnd or 0) >= (S.asked or math.huge)
    Take.pvEnd, S.asked = nil, nil
    Take.EndPreview(true)
    local wasPeeking = S.peeking
    local peekBuilt = S.peekBuild
    Ov.PeekSwap(false)
    S.peeking, S.onlyInA, S.peekBuild, S.peekGone = false, false, nil, nil
    Take.Close(keep)
    if keep and previewed then Take.Say(EllesmereUI.L("The preview was closed: your spec or overrides changed.")) end
    Spells.ClearMarks()
    if EllesmereUI.SetStrike then ClearStrikes() end
    S.active, S.building, S.again = false, nil, nil
    if EllesmereUI._specOvBtnPageState then EllesmereUI._specOvBtnPageState() end
    if not keep and EllesmereUI.SpecOverrides_BaseManagers then EllesmereUI.SpecOverrides_BaseManagers(false) end
    if not keep and EllesmereUI._SO_QueueManagerSession then EllesmereUI._SO_QueueManagerSession() end
    S.token = S.token + 1
    if S.cancelPass then S.cancelPass(); S.cancelPass = nil end
    S.passDone, S.filterPending = false, false
    wipe(S.rows); wipe(S.passDirty); wipe(passQueue)
    S.listSig = nil
    wipe(S.copies); wipe(S.raw); wipe(S.rawN); wipe(S.dirty)
    S.aRoot, S.bRoot, S.bGid, S.root, S.spellB, S.smoothB, S.glows = nil, nil, nil, nil, nil, nil, nil
    S.specA, S.specB = nil, nil
    S.ovA, S.ovB, S.ovName = nil, nil, nil
    wipe(S.ovCand); wipe(S.ovCond); wipe(S.ovSig); wipe(S.peekCopies)
    if I.TourSync then I.TourSync() end
    for region in pairs(marked) do HideMark(region) end
    local banner, previewHint = I.Strip()
    if previewHint then previewHint:Hide() end
    InvalidateMenus(true)
    UpdateSelectorBadges()
    -- A restart keeps the strip in place (no layout jump) until Start shows it.
    if not keep then
        Ghosts.Hide()
        if banner then
            if EllesmereUI.SetCompareStrip then EllesmereUI.SetCompareStrip(nil) end
            banner:Hide()
        end
        WindowFrame(false)
        PushCounts(true)
        if EllesmereUI.RefreshCompareLocks then EllesmereUI.RefreshCompareLocks() end
        if EllesmereUI.SetInlineRowFilter then EllesmereUI.SetInlineRowFilter(nil) end
        Take.FilterNote(false)
        if EllesmereUI.SetCompareExpand then EllesmereUI.SetCompareExpand(false) end
    end
    -- A peek showing B's build, or tiles only in B: the page is built again.
    if Take.FlushTiles(keep) or peekBuilt then EllesmereUI:RefreshPage(true)
    elseif wasPeeking and CanFastRefresh() then EllesmereUI:RefreshPage() end
    -- Bar Glows gives up the row of the glows on no bar: at once while it is the
    -- open page, else it is built again on its next visit
    if (Spells.glowRowN or 0) > 0 then
        if EllesmereUI:GetActiveModule() ~= CDM_FOLDER or EllesmereUI:GetActivePage() ~= Spells.GLOW_PAGE then
            EllesmereUI:InvalidateModulePageCache(CDM_FOLDER)
        elseif not peekBuilt then
            local ns = EllesmereUI._ModuleNS and EllesmereUI._ModuleNS[CDM_FOLDER]
            if ns and ns.BarGlowHeaderRedraw then pcall(ns.BarGlowHeaderRedraw) end
        end
    end
    Spells.glowRowN = 0
    if wasPeeking then PeekKeep.GoldBack() end
    -- the CDM preview gives up the places it kept for B's spells
    local pf = EllesmereUI._cdmHeaderPreview
    local kept = not keep and pf and (pf._extraAsked or 0) > 0
    local repaint = (wasPeeking or kept) and PreviewRepaint(EllesmereUI:GetActiveModule())
    if repaint then pcall(repaint) end
end

Start = function(bName, keep)
    local profiles = ProfilesDB()
    local aName = EllesmereUIDB and (EllesmereUIDB.activeProfile or "Default")
    if not (profiles and aName and bName and profiles[bName]) or bName == aName then return end
    if SessionActive() then return end
    if S.active then End(keep) end
    -- (not while Unlock Mode is open: OnHide in InstallHooks)
    if EllesmereUI.SpecOverrides_BaseManagers and not Ghosts.UnlockSession() then EllesmereUI.SpecOverrides_BaseManagers(true) end
    -- A condition brought or took a custom Buff Manager: the raid frames follow
    if S.condMoved and EllesmereUI._SO_BaseFollow then EllesmereUI._SO_BaseFollow() end
    S.condMoved = nil
    -- A profile switch leaves Default Editing Mode until the next page build:
    -- A would show its spec's override values against B's defaults.
    if EllesmereUI.SpecOverrides_ResumeDefaultView then EllesmereUI.SpecOverrides_ResumeDefaultView() end
    InstallHooks()
    if I.TourStart then I.TourStart(keep) end
    S.token = S.token + 1
    S.copyGen = (S.copyGen or 0) + 1
    local token = S.token
    S.aName, S.bName = aName, bName
    S.aRoot, S.bRoot = profiles[aName], profiles[bName]

    local folders, seen = {}, {}
    for _, db in ipairs(Registry() or {}) do
        if db.folder and not seen[db.folder] and type(db.profile) == "table" then
            seen[db.folder] = true
            folders[#folders + 1] = db.folder
        end
    end
    -- Pass 1 builds every copy; pass 2 needs them all (B's Dark Mode tier
    -- reads several modules) to resolve B's conditional, then lays B's
    -- overrides over each copy.
    local build, finish = {}, {}
    for i = 1, #folders do
        local folder = folders[i]
        build[i] = function()
            if token ~= S.token then return end
            S.copies[folder] = BuildCopy(folder)
        end
        finish[i] = function()
            if token ~= S.token then return end
            ApplyOverrides(folder)
            Ov.PeekCopy(folder)
            -- once more, over B's override values
            AlignCopy(folder, S.copies[folder])
            AlignCopy(folder, S.peekCopies[folder])
        end
    end
    local function Step(fn)
        return function() if token == S.token then Take.OrEnd(fn) end end
    end
    -- A spec or condition that moves from here on is asked for once more at the
    -- end (RequestRestart): 1 while the copies are built, 2 once B's condition is read.
    S.building, S.again = 1, nil
    EllesmereUI.RunBudgeted(build, 8, Step(function()
        S.bGid = ResolveBGid()
        S.building = 2
        S.view = EllesmereUI.SpecOverrides_ViewActive
            and EllesmereUI.SpecOverrides_ViewActive() or false
        S.ovOn = Ov.OnNow()
        S.ovShow = S.view or S.ovOn
        BuildRootCopies()
        BuildSpellCopy()
        Spells.FillDefaults()
        EllesmereUI.RunBudgeted(finish, 8, Step(function()
            if not StillValid() then End(); return end
            Ov.Refresh()
            local again = S.again
            S.active, S.building, S.again = true, nil, nil
            -- Unlock Mode opened and closed while this was building
            if EllesmereUI.SpecOverrides_BaseManagers and not Ghosts.UnlockSession() then EllesmereUI.SpecOverrides_BaseManagers(true) end
            if EllesmereUI.RefreshCompareLocks then EllesmereUI.RefreshCompareLocks() end
            -- the Settings Overrides button is locked while this runs
            if EllesmereUI._specOvBtnPageState then EllesmereUI._specOvBtnPageState() end
            InvalidateMenus()
            S.filterPending = S.onlyDiff
            if EllesmereUI.SetCompareExpand then EllesmereUI.SetCompareExpand(true) end
            RunPass()
            PushCounts()
            local banner = EnsureBanner()
            if EllesmereUI.SetCompareStrip then EllesmereUI.SetCompareStrip(banner, STRIP_H) end
            WindowFrame(true)
            UpdateBanner(IsExcludedPage())
            RequestWalk()
            Ghosts.Refresh()
            if again then RequestRestart() end
        end))
    end))
end

-------------------------------------------------------------------------------
--  Picker popup: "Compare '<active>' with [profile]" plus Start. Built once.
-------------------------------------------------------------------------------
local picker, pickerChoice
-- The dropdown's lists, refilled on every open (the profile list changes).
local pickValues, pickKeys = { _noLoc = true }, {}

-- On the shared popup shell (dimmer, Escape, popup scale) in the look of
-- the house confirm popup (EllesmereUI_Popups.lua): title, dim message, a
-- dim Cancel and an accent Start (MakePopupButton). picker is the popup
-- frame; picker._close hides its dimmer.
local function BuildPicker()
    local Close
    local dimmer, f = EllesmereUI.BuildPopupShell("EUIProfileCompare", {
        w = 390, h = 196,
        onEscape = function() Close() end,
        onDimmerDown = function() Close() end,
    })
    dimmer:Hide()
    Close = function() dimmer:Hide() end
    f._dimmer, f._close = dimmer, Close
    local title = EllesmereUI.MakeFont(f, 16, "", 1, 1, 1)
    title:SetPoint("TOP", f, "TOP", 0, -20)
    title:SetText(EllesmereUI.L("Compare & Import"))
    local dim = EllesmereUI.TEXT_DIM or { r = 1, g = 1, b = 1, a = 0.7 }
    local msg = EllesmereUI.MakeFont(f, 12, nil, dim.r, dim.g, dim.b, dim.a)
    msg:SetPoint("TOP", title, "BOTTOM", 0, -10)
    msg:SetWidth(330)
    msg:SetJustifyH("CENTER")
    f._msg = msg

    local EG = EllesmereUI.ELLESMERE_GREEN or { r = 1, g = 1, b = 1 }
    local start = EllesmereUI.MakePopupButton(f, "BOTTOMLEFT", f, "BOTTOM", 8, 13,
        EG.r, EG.g, EG.b, 0.9, EG.r, EG.g, EG.b, 1, EG.r, EG.g, EG.b, 0.9, EG.r, EG.g, EG.b, 1)
    start._lbl:SetText(EllesmereUI.L("Start"))
    start:SetScript("OnClick", function()
        if not pickerChoice then return end
        local b = pickerChoice
        Close()
        Start(b)
    end)
    f._start = start
    local cancel = EllesmereUI.MakePopupButton(f, "BOTTOMRIGHT", f, "BOTTOM", -8, 13,
        1, 1, 1, 0.7, 1, 1, 1, 0.9, 1, 1, 1, 0.5, 1, 1, 1, 0.6)
    cancel._lbl:SetText(EllesmereUI.L("Cancel"))
    cancel:SetScript("OnClick", function() Close() end)
    EllesmereUI:RegisterOnHide(function() Close() end)
    return f
end

local function SetStartEnabled(on)
    if not picker then return end
    picker._start:SetAlpha(on and 1 or 0.3)
    picker._start:EnableMouse(on)
end

local function OpenPicker()
    local order, profiles = EllesmereUI.GetProfileList()
    local aName = EllesmereUI.GetActiveProfileName()
    for k in pairs(pickValues) do if k ~= "_noLoc" then pickValues[k] = nil end end
    wipe(pickKeys)
    for _, name in ipairs(order or {}) do
        if name ~= aName and profiles and profiles[name] then
            pickValues[name] = name
            pickKeys[#pickKeys + 1] = name
        end
    end
    if #pickKeys == 0 then
        EllesmereUI:ShowConfirmPopup({
            title = EllesmereUI.L("Compare & Import"),
            message = EllesmereUI.L("Create a second profile first."),
            confirmText = EllesmereUI.L("OK"),
            hideCancel = true,
            onConfirm = function() end,
        })
        return
    end
    if SessionActive() then return end
    picker = picker or BuildPicker()
    pickerChoice = nil
    picker._msg:SetText(EllesmereUI.Lf("Compare '%1$s' with:", aName))
    if not picker._dd then
        local dd, ddLbl = EllesmereUI.BuildDropdownControl(picker, 240, picker:GetFrameLevel() + 5,
            pickValues, pickKeys,
            function() return pickerChoice end,
            function(v) pickerChoice = v; SetStartEnabled(true) end)
        PP.Point(dd, "TOP", picker._msg, "BOTTOM", 0, -14)
        picker._dd, picker._ddLbl = dd, ddLbl
    elseif picker._dd._invalidateMenu then
        picker._dd._invalidateMenu()
    end
    if picker._ddLbl then picker._ddLbl:SetText(EllesmereUI.L("Choose a profile")) end
    SetStartEnabled(false)
    picker._dimmer:Show()
end

-- Read by the Settings Overrides button (EUI_SpecOverrides_Popups.lua).
function EllesmereUI.ProfileCompareActive() return S.active end

EllesmereUI.NewInternals(ns, "_profileCompare", {
    OpenPicker = OpenPicker,
    IsActive = function() return S.active end,
    End = function() if S.active then End() end end,
})

I.End, I.Start, I.StartPeek, I.StopPeek = End, Start, StartPeek, StopPeek
I.broken = false
