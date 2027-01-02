if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Profiles_Compare_Tour.lua
--
--  Compare Profiles: two short first-time tours, in the options and on the
--  map in Unlock Mode. A card points at the real control; nothing is blocked,
--  scrolled or switched. Skip and Done end one for the account.
--  Loads last: an error here leaves the comparison itself working.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._compareInternals
if not I or I.broken then return end

local PP = EllesmereUI.PanelPP
local CMP_B, CMP_G, CMP_R = I.CMP_B, I.CMP_G, I.CMP_R
local S, Take, Ghosts = I.S, I.Take, I.Ghosts
local Map, MakeBox, PaintBox = I.MapParts[1], I.MapParts[2], I.MapParts[3]

local BG_R, BG_G, BG_B = 0.05, 0.06, 0.065   -- the strip's fill
local PAD, BTN_H, ARROW, GAP, EDGE = 14, 24, 12, 12, 8
local WEAK = { __mode = "k" }

local function White(text) return EllesmereUI.COLOR_CODES.WHITE .. text .. "|r" end

-------------------------------------------------------------------------------
--  The card and the outline round its target
-------------------------------------------------------------------------------
-- seenKey: the account flag. onStep(d): Back (-1) or Next (1).
local function MakeCard(parent, level, width, seenKey, steps, onStep, again)
    local ring = CreateFrame("Frame", nil, parent)
    ring:SetFrameLevel(level)
    ring:EnableMouse(false)
    EllesmereUI.MakeRoundedBorder(ring, CMP_R, CMP_G, CMP_B, 0.95, nil, nil, nil, 2)
    ring:Hide()

    local c = CreateFrame("Frame", nil, parent)
    c:SetFrameLevel(level + 1)
    c:SetWidth(width)
    c:EnableMouse(true)
    c:Hide()
    c._ring, c._steps = ring, steps
    local bg = c:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(BG_R, BG_G, BG_B, 0.98)
    EllesmereUI.MakeRoundedBorder(c, CMP_R, CMP_G, CMP_B, 0.55, bg)

    -- The arrow: a turned square, its inner half cut off by the clip frame
    local clip = CreateFrame("Frame", nil, c)
    clip:SetFrameLevel(level + 3)
    clip:SetClipsChildren(true)
    local holder = CreateFrame("Frame", nil, clip)
    holder:SetSize(ARROW + 4, ARROW + 4)
    for i, col in ipairs({ { CMP_R * 0.55, CMP_G * 0.55, CMP_B * 0.55 }, { BG_R, BG_G, BG_B } }) do
        local t = holder:CreateTexture(nil, "ARTWORK", nil, i)
        t:SetSize(ARROW + (i == 1 and 2 or 0), ARROW + (i == 1 and 2 or 0))
        t:SetPoint("CENTER")
        t:SetColorTexture(col[1], col[2], col[3], 1)
        t:SetRotation(math.rad(45))
    end
    c._clip, c._holder = clip, holder

    c._title = EllesmereUI.MakeFont(c, 14, nil, 1, 1, 1, 1)
    c._text = EllesmereUI.MakeFont(c, 12, nil, 1, 1, 1, 0.65)
    for _, fs in ipairs({ c._title, c._text }) do
        fs:SetWidth(width - 2 * PAD)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(true)
    end
    c._title:SetPoint("TOPLEFT", c, "TOPLEFT", PAD, -PAD + 1)
    c._text:SetPoint("TOPLEFT", c._title, "BOTTOMLEFT", 0, -6)
    c._text:SetSpacing(3)

    -- The step dots, as the setup wizard's: the current one wider
    c._dots = {}
    for i = 1, steps do
        local d = c:CreateTexture(nil, "ARTWORK")
        d:SetColorTexture(1, 1, 1, 1)
        PP.Size(d, 6, 6)
        EllesmereUI.RoundBody(c, d, 3)
        c._dots[i] = d
    end
    local function Seen()
        if EllesmereUIDB then EllesmereUIDB[seenKey] = true end
        c.Away()
        again()
    end
    local function Btn(colors, click)
        local b = CreateFrame("Button", nil, c)
        b:SetFrameLevel(level + 3)
        local _, _, lbl = EllesmereUI.MakeStyledButton(b, "", 12, colors, click)
        function b.Say(text)
            lbl:SetText(text)
            PP.Size(b, math.max(58, math.ceil(lbl:GetStringWidth() or 0) + 24), BTN_H)
        end
        return b
    end
    c._fwd = Btn(EllesmereUI.COMPARE_BTN, function() if c._step == steps then Seen() else onStep(1) end end)
    c._back = Btn(EllesmereUI.WB_COLOURS, function() if c._step == steps then onStep(-1) else Seen() end end)
    c._fwd:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -PAD, PAD - 2)

    function c.Away() c:Hide(); ring:Hide() end
    -- shown again with its parent (back from Unlock Mode): the page may be new
    c:SetScript("OnShow", function() if not c._busy then again() end end)
    return c
end

-- The card's words and buttons. o: title, text, next (false: moved on by the
-- user's own click), back (false: no way back), extra (a frame under the text).
local function Fill(c, step, o)
    c._step = step
    c._title:SetText(o.title)
    c._text:SetText(o.text)
    local last = step == c._steps
    local h = PAD + (c._title:GetStringHeight() or 14) + 6 + (c._text:GetStringHeight() or 12)
    if c._extra then c._extra:SetShown(o.extra and true or false) end
    if o.extra then h = h + 8 + o.extra:GetHeight() end
    c:SetHeight(math.ceil(h + 14 + BTN_H + PAD - 2))
    c._fwd.Say(last and EllesmereUI.L("Done") or EllesmereUI.L("Next"))
    c._fwd:SetShown(o.next ~= false)
    c._back.Say(last and EllesmereUI.L("Back") or EllesmereUI.L("Skip"))
    c._back:SetShown(o.back ~= false)
    c._back:ClearAllPoints()
    if o.next ~= false then c._back:SetPoint("RIGHT", c._fwd, "LEFT", -8, 0)
    else c._back:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -PAD, PAD - 2) end
    local x = PAD
    for i, d in ipairs(c._dots) do
        local w = i == step and 16 or 6
        d:ClearAllPoints()
        PP.Size(d, w, 6)
        d:SetPoint("LEFT", c, "BOTTOMLEFT", x, PAD - 2 + BTN_H / 2)
        if i > step then d:SetColorTexture(1, 1, 1, 0.16)
        else d:SetColorTexture(CMP_R, CMP_G, CMP_B, i == step and 1 or 0.5) end
        x = x + w + 6
    end
end

-- f's left, bottom, right and top in the card's own unit, nil before a layout
local function Rect(c, f)
    local l, b, w, h = f:GetRect()
    if not l then return nil end
    local k = f:GetEffectiveScale() / c:GetEffectiveScale()
    return l * k, b * k, (l + w) * k, (b + h) * k
end

-- Outlines from..to (to defaults to from; pad outside them) and seats the card
-- on the first of sides with room inside bounds. Anchored to the outline, so
-- both follow a scroll or a drag. around: the card keeps clear of this whole
-- frame, the target's window, and starts at its left.
local function Seat(c, bounds, sides, from, to, pad, around)
    local ring = c._ring
    ring:ClearAllPoints()
    ring:SetPoint("TOPLEFT", from, "TOPLEFT", -pad, pad)
    ring:SetPoint("BOTTOMRIGHT", to or from, "BOTTOMRIGHT", pad, -pad)
    local l, b, r, t = Rect(c, ring)
    local L0, B0, R0, T0 = Rect(c, bounds)
    local al, ab, ar, at = Rect(c, around or ring)
    if not (l and L0 and al) then c.Away(); return end
    L0, B0, R0, T0 = L0 + EDGE, B0 + EDGE, R0 - EDGE, T0 - EDGE
    local w, h = c:GetWidth(), c:GetHeight()
    local room = { right = R0 - ar - GAP - w, left = al - GAP - L0 - w, below = ab - GAP - B0 - h, above = T0 - at - GAP - h }
    local side
    for _, s in ipairs(sides) do
        if room[s] >= 0 then side = s; break end
    end
    if not side then
        side = sides[1]
        for _, s in ipairs(sides) do if room[s] > room[side] then side = s end end
    end
    local clip, holder = c._clip, c._holder
    c:ClearAllPoints(); clip:ClearAllPoints(); holder:ClearAllPoints()
    if side == "right" or side == "left" then
        local top = math.max(B0 + h, math.min(T0, t))
        local mid = math.max(18, math.min(h - 18, top - (t + b) / 2))
        clip:SetSize(ARROW, ARROW * 2)
        if side == "right" then
            c:SetPoint("TOPLEFT", ring, "TOPRIGHT", ar - r + GAP, top - t)
            clip:SetPoint("RIGHT", c, "TOPLEFT", 1, -mid)
            holder:SetPoint("CENTER", clip, "RIGHT", 0, 0)
        else
            c:SetPoint("TOPRIGHT", ring, "TOPLEFT", al - l - GAP, top - t)
            clip:SetPoint("LEFT", c, "TOPRIGHT", -1, -mid)
            holder:SetPoint("CENTER", clip, "LEFT", 0, 0)
        end
    else
        local left = around and al or (l + r - w) / 2
        left = math.max(L0, math.min(R0 - w, left))
        local mid = math.max(18, math.min(w - 18, (l + r) / 2 - left))
        clip:SetSize(ARROW * 2, ARROW)
        if side == "below" then
            c:SetPoint("TOPLEFT", ring, "BOTTOMLEFT", left - l, ab - b - GAP)
            clip:SetPoint("BOTTOM", c, "TOPLEFT", mid, -1)
            holder:SetPoint("CENTER", clip, "BOTTOM", 0, 0)
        else
            c:SetPoint("BOTTOMLEFT", ring, "TOPLEFT", left - l, at - t + GAP)
            clip:SetPoint("TOP", c, "BOTTOMLEFT", mid, 1)
            holder:SetPoint("CENTER", clip, "TOP", 0, 0)
        end
    end
    c._busy = true
    ring:Show()
    c:Show()
    c._busy = false
end

-------------------------------------------------------------------------------
--  What wakes a tour: one check in the next frame however often it is asked
-------------------------------------------------------------------------------
local function Waker(fn)
    local queued = false
    return function()
        if queued then return end
        queued = true
        C_Timer.After(0, function() queued = false; fn() end)
    end
end

-- Whether f is on screen and wholly inside every scroll frame it sits in,
-- each of which wakes the tour from then on.
local scrolls = setmetatable({}, WEAK)
local function InView(f, wake)
    if not f:IsVisible() then return false end
    local _, b, _, t = Rect(f, f)
    local ok = b ~= nil
    local p = f:GetParent()
    while p do
        if p:GetObjectType() == "ScrollFrame" then
            -- a pooled one lost its hook when the pool handed it out again
            local Pool = EllesmereUI._Pool
            local gen = Pool and Pool.Gen and Pool.Gen(p) or true
            if scrolls[p] ~= gen then
                scrolls[p] = gen
                p:HookScript("OnVerticalScroll", wake)
            end
            local _, pb, _, pt = Rect(f, p)
            if not pb or ok and (t > pt + 1 or b < pb - 1) then ok = false end
        end
        p = p:GetParent()
    end
    return ok
end

local watched = setmetatable({}, WEAK)
local function Watch(f, wake)
    if watched[f] then return end
    watched[f] = true
    f:HookScript("OnShow", wake)
    f:HookScript("OnHide", wake)
end

-------------------------------------------------------------------------------
--  The options tour
-------------------------------------------------------------------------------
local card
local step, imports = 1, 0
local Wake

-- Another one-time tip of the options window goes first.
local tips = setmetatable({}, WEAK)
hooksecurefunc(EllesmereUI, "ShowTipCallout", function(tip)
    if not tips[tip] then
        tips[tip] = true
        tip:HookScript("OnHide", function() if S.active then Wake() end end)
    end
    if S.active then Wake() end
end)
local function TipUp()
    for tip in pairs(tips) do if tip:IsVisible() and tip:GetParent() == EllesmereUI._panelBody then return true end end
    return false
end

local function Counted(btn)
    local n = rawget(btn, "_cmpCount")
    return n and n:IsShown() and true or false
end

-- The module opens on a page and entry that show a marked setting at once.
local function ShowsOne(folder)
    local page = folder and EllesmereUI.ModuleOpenPage(folder)
    local r = page and S.rows[folder] and S.rows[folder][page]
    if not r or r.emptyA then return false end
    if not r.variants then return r.n > 0 end
    local v = EllesmereUI.PageVariants(folder, page)
    local e = v and v.currentKey ~= nil and r.variants[v.currentKey]
    return e and not e.onlyA and (e.n > (e.spells or 0) or #(r.sharedLabels or {}) > 0) or false
end

-- The first sidebar row with a count that is in view, one that shows a marked
-- setting at once before the others; any: one has a count.
local function SidebarRow()
    local child = EllesmereUI._addonScrollChild
    local best, top, any, bestShows
    for _, btn in ipairs(child and { child:GetChildren() } or {}) do
        if Counted(btn) then
            any = true
            Watch(btn, Wake)
            if InView(btn, Wake) then
                local shows, y = ShowsOne(btn._folder), btn:GetTop()
                if not best or shows and not bestShows or shows == bestShows and y > top then best, top, bestShows = btn, y, shows end
            end
        end
    end
    return best, any
end

-- The first tab with a count while the open one has none; open: it has one.
local function OtherTab()
    local bar, page = EllesmereUI._tabBar, EllesmereUI:GetActivePage()
    local first
    for _, btn in ipairs(bar and bar:IsVisible() and bar._tabButtons or {}) do
        if btn:IsVisible() and Counted(btn) then
            if btn._name == page then return nil, true end
            first = first or btn
        end
    end
    return first, false
end

-- The first marked setting in view, one that can be imported before a dashed
-- one; any: the page shows marks at all.
local function MarkedRow()
    local best, bestM, any
    for region in pairs(I.marked) do
        local m = region._euiCmpMark
        if m then
            Watch(m, Wake)
            if m:IsVisible() then
                any = true
                if InView(region, Wake) then
                    local better = not best
                    if best then
                        local a, b = m._dashed and 1 or 0, bestM._dashed and 1 or 0
                        local dy = region:GetTop() - best:GetTop()
                        if a ~= b then better = a < b
                        elseif math.abs(dy) > 2 then better = dy > 0
                        else better = region:GetLeft() < best:GetLeft() end
                    end
                    if better then best, bestM = region, m end
                end
            end
        end
    end
    return best, any, best and bestM._dashed
end

-- The same for the entries of a manager page's list, the profile's own before
-- one only the other has (ghost).
local function MarkedTile()
    local best, any, bestGhost
    Take.EachTile(function(tile, _, ghost)
        if not (ghost or tile._cmpHit) then return end
        any = true
        ghost = ghost and true or false
        if not InView(tile, Wake) then return end
        if not best or bestGhost and not ghost or bestGhost == ghost and tile:GetTop() > best:GetTop() then best, bestGhost = tile, ghost end
    end)
    return best, any, bestGhost
end

local function Searching()
    local box = EllesmereUI._tabBar and EllesmereUI._tabBar._searchBox
    return box and box:GetText() ~= ""
end

local function MoveOptions(d)
    step, imports = step + d, Take.imports or 0
    Wake()
end

local function Safe(text) return text .. " " .. EllesmereUI.L("Comparing alone changes no settings.") end
local function CheckOptions()
    if not EllesmereUIDB or EllesmereUIDB.compareTourSeen then
        if card then card.Away() end
        return
    end
    local body, banner = EllesmereUI._panelBody, I.Strip()
    if not (body and body:IsVisible() and banner and S.active and S.passDone) or S.same or S.peeking or Take.Pv or TipUp() then
        if card then card.Away() end
        return
    end
    card = card or MakeCard(body, body:GetFrameLevel() + 400, 270, "compareTourSeen", 3, MoveOptions, Wake)

    local excluded = I.IsExcludedPage()
    local row, rows, dashed, tile, tiles, ghost
    if not excluded then
        row, rows, dashed = MarkedRow()
        if not rows then tile, tiles, ghost = MarkedTile() end
    end
    local differs = not excluded and (rows or tiles or (S.pageCount or 0) > 0)
    if step == 1 and differs then step, imports = 2, Take.imports or 0 end
    if step == 2 and (Take.imports or 0) > imports then step = 3 end

    if step == 1 then
        local tab, open
        if not excluded then tab, open = OtherTab() end
        if open then card.Away(); return end   -- the page has them behind its own selector
        if tab then
            Fill(card, 1, { next = false, title = EllesmereUI.L("Open a tab with a number"),
                text = Safe(EllesmereUI.L("The other profile sets something differently there.")) })
            Seat(card, body, { "below" }, tab, nil, 2)
            return
        end
        local btn, any = SidebarRow()
        if btn then
            Fill(card, 1, { next = false, title = EllesmereUI.L("Open a module with a number"),
                text = Safe(EllesmereUI.L("The number shows that the other profile sets something differently there.")) })
            Seat(card, body, { "right" }, btn, nil, -2)
            return
        end
        local unlock = EllesmereUI._unlockSidebarBtn
        if not any and unlock and unlock:IsVisible() and Counted(unlock) then
            Fill(card, 1, { next = false, title = EllesmereUI.L("Open Unlock Mode"),
                text = Safe(EllesmereUI.L("Only positions and sizes differ. A map shows them there.")) })
            Seat(card, body, { "right" }, unlock, nil, -2)
            return
        end
        card.Away()
        return
    end

    local lone = false
    if step == 2 then
        if row then
            Fill(card, 2, { title = EllesmereUI.L("Hover a marked setting"), text = dashed and EllesmereUI.L("It shows the values of both profiles.")
                or EllesmereUI.L("It shows both values and a button to import the other one.") })
            -- beside it: the setting's own card opens below
            local sf = EllesmereUI._scrollFrame
            local wide = row:GetWidth() > sf:GetWidth() * 0.6
            Seat(card, body, wide and { "above", "below" } or { "right", "left" }, row, nil, 2)
            return
        end
        if rows then
            local only = banner._only
            if only and only:IsVisible() and not S.onlyDiff and not Take.FilterIdle() and not Searching() then
                Fill(card, 2, { title = EllesmereUI.L("Hover a marked setting"),
                    text = EllesmereUI.Lf("The marked ones are out of view. %1$s hides the rest.", White(EllesmereUI.L("Only differences"))) })
                Seat(card, body, { "below" }, only, nil, 5)
            else card.Away() end
            return
        end
        if tile then
            Fill(card, 2, { title = EllesmereUI.L("Open a marked entry"), text = ghost and EllesmereUI.L("Only the other profile has it. Click it for a preview.")
                or EllesmereUI.L("It differs between the profiles. Click it to see how.") })
            Seat(card, body, { "left", "right" }, tile, nil, -1)
            return
        end
        -- only spells differ here: the strip is what there is to show
        if tiles or not differs or Searching() then card.Away(); return end
        lone = true
    end

    local peek, take = banner._peek, banner._take
    if not (peek and take and peek:IsVisible() and take:IsVisible()) then card.Away(); return end
    Fill(card, 3, { back = differs and not lone, title = EllesmereUI.L("Peek, or import several"),
        text = EllesmereUI.Lf("%1$s shows the other profile's values on this page. %2$s takes over several settings at once.",
            White(EllesmereUI.L("Hold to Peek")), White(EllesmereUI.L("Import"))) })
    Seat(card, body, { "below" }, peek, take, 4)
end
Wake = Waker(CheckOptions)

-- Asked by the strip (every walk, peek and preview) and by a comparison's end.
I.TourSync = Wake
-- A new comparison starts at the first step; keep: an automatic restart.
function I.TourStart(keep)
    if not keep then step = 1 end
end

-------------------------------------------------------------------------------
--  The map's tour
-------------------------------------------------------------------------------
local mCard
local mStep, mSel, mShown = 1, nil, false
local mWake

local function MoveMap(d)
    mStep, mSel = mStep + d, Map.view.sel
    mWake()
end

local function MakeMapCard()
    local c = MakeCard(Map.panel, Map.panel:GetFrameLevel() + 12, 264, "compareMapTourSeen", 2, MoveMap, mWake)
    -- the colors of both places, as in the window's legend
    local x = CreateFrame("Frame", nil, c)
    x:SetPoint("TOPLEFT", c._text, "BOTTOMLEFT", 0, -8)
    x:SetSize(264 - 2 * PAD, 38)
    for i, style in ipairs({ "aold", "b" }) do
        local g = MakeBox(x, false)
        g:SetSize(18, 11)
        g:SetPoint("TOPLEFT", x, "TOPLEFT", 0, -(i - 1) * 20 - 2)
        PaintBox(g, style)
        local fs = EllesmereUI.MakeFont(x, 12, nil, 1, 1, 1, 0.9)
        fs:SetPoint("TOPLEFT", x, "TOPLEFT", 28, -(i - 1) * 20)
        fs:SetWidth(264 - 2 * PAD - 28)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        x[i] = fs
    end
    c._extra = x
    return c
end

local function MapAway()
    if mCard then mCard.Away() end
    Map.touring = false
end

local function CheckMap()
    if not EllesmereUIDB or EllesmereUIDB.compareMapTourSeen then MapAway(); return end
    local view = Map.view
    if not Map.up then
        MapAway()
        if view.edit then
            -- Edit Layout, by its button or a double click: that was the last step
            if mShown then EllesmereUIDB.compareMapTourSeen = true end
        else mStep, mSel, mShown = 1, nil, false end
        return
    end
    if not (S.active and Map.panel) or (Map.all or 0) == 0 then MapAway(); return end
    if not mShown then mSel = view.sel end
    if mStep == 1 then
        if view.sel == nil then mSel = nil
        elseif view.sel ~= mSel then
            -- a second click may still make it a double click (Map.Click)
            local at = Map.clicked and Map.clicked.at
            local left = at and 0.36 - (GetTime() - at) or 0
            if left > 0 then C_Timer.After(left, mWake) else mStep = 2 end
        end
    end
    mCard = mCard or MakeMapCard()
    if mStep == 1 then
        local row
        for _, r in ipairs(Map.rows) do
            if r._key and InView(r, mWake) then row = r; break end
        end
        if not row then MapAway(); return end
        for i, name in ipairs({ S.aName or "?", S.bName or "?" }) do mCard._extra[i]:SetText(EllesmereUI.Lf("Place in '%1$s'", name)) end
        Fill(mCard, 1, { extra = mCard._extra, title = EllesmereUI.L("Click an element"),
            text = EllesmereUI.L("In the list or on the map, to see where it sits in both profiles.") })
        Seat(mCard, UIParent, { "left", "right" }, row, nil, 0, Map.panel)
    else
        Fill(mCard, 2, { title = EllesmereUI.L("Move it in Edit Layout"),
            text = EllesmereUI.Lf("Positions are only shown here, not imported. %1$s brings back the normal movers.", White(EllesmereUI.L("Edit Layout"))) })
        Seat(mCard, UIParent, { "below", "left", "right" }, Map.editBtn, nil, 3, Map.panel)
    end
    mShown, Map.touring = true, true
end
mWake = Waker(CheckMap)

-- Every change of the map ends in PaintBar; Place: the window was moved.
hooksecurefunc(Map, "PaintBar", mWake)
hooksecurefunc(Map, "Place", mWake)
hooksecurefunc(Ghosts, "Hide", mWake)
