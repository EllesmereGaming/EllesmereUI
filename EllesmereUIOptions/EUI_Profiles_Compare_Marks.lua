if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Profiles_Compare_Marks.lua
--
--  Compare Profiles: the marker on a row, its card and the strip in
--  the module header.
--  Loads after EUI_Profiles_Compare.lua; reads ns._compareInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._compareInternals
-- EUI_Profiles_Compare.lua or an earlier part of it failed to load.
if not I or I.broken then return end
I.broken = true

local PP = EllesmereUI.PanelPP
local CMP_B, CMP_G, CMP_R, FS, PS = I.CMP_B, I.CMP_G, I.CMP_R, I.FS, I.PS
local ROOT_MODULES, S = I.ROOT_MODULES, I.S

-------------------------------------------------------------------------------
--  The marker: the slot lightly tinted (Take.TINT), a 2px bar inside its left
--  edge. Its own frame field (_euiCmpMark), one level under the gold override
--  border so both stay visible; the tint is a texture of the slot itself, under
--  its controls. On a pooled region it rides on the region like SetSlotMark's
--  marks (hidden at the region's reset, re-levelled at its next dress).
-------------------------------------------------------------------------------
local ShowCard, HideCard   -- forward (the docked card, below)
local Take = {}            -- take values from B (filled by the later files too)
-- Text for a font string: pipes shown as typed, except a label's own colour
-- pair around plain text (a class name), which keeps its colour.
function Take.Esc(s)
    s = tostring(s or ""):gsub("|", "||")
    return (s:gsub("||c(%x%x%x%x%x%x%x%x)([^|]*)||r", "|c%1%2|r"))
end
local StrikeSlot           -- forward (below HideMark)
local function ShortName(name)
    name = tostring(name or "?")
    if #name <= 14 then return name end
    -- Cut on a whole UTF-8 character.
    return (name:sub(1, 13):gsub("[\192-\255][\128-\191]*$", "")) .. "..."
end

-- The take button's hover gate (EllesmereUI_Widgets_ApplyToAll.lua's
-- pattern): a dropdown list opened from the slot keeps its button after the
-- cursor left for the list, until the list closes; one hidden frame checks
-- each frame while any is held.
do
    local held = {}   -- release fn -> list frame
    local function Tick(self)
        local any = false
        for release, list in pairs(held) do
            if list:IsShown() then
                any = true
            else
                held[release] = nil
                release()
            end
        end
        if not any then self:Hide() end
    end
    function Take.OpenList()
        local dd = EllesmereUI._openDropdownMenu
        if dd and dd:IsShown() then return dd end
    end
    function Take.HoldUntilClosed(release, list)
        held[release] = list
        if not Take.heldFrame then
            Take.heldFrame = CreateFrame("Frame")
            Take.heldFrame:Hide()
            Take.heldFrame:SetScript("OnUpdate", Tick)
        end
        Take.heldFrame:Show()
    end
    -- Opaque, so it covers the end of a long label; outline and text in the
    -- compare colour.
    Take.TINT = { 0.04, 0.08 }   -- a marked slot's tint: at rest, hovered
    Take.PV_ROW = { 0.10, 0.16 } -- the same in a custom manager's preview
    Take.GREY_EDGE = { 0x6f / 255, 0x80 / 255, 0x7a / 255 }
    Take.CMP_RGB = { CMP_R, CMP_G, CMP_B }
    -- also EllesmereUI.COMPARE_BTN (a page's own Import buttons)
    Take.BTN_COLOURS = {
        0.05, 0.06, 0.065, 0.96,  0.07, 0.08, 0.085, 0.98,
        CMP_R, CMP_G, CMP_B, 0.55,  CMP_R, CMP_G, CMP_B, 0.95,
        CMP_R, CMP_G, CMP_B, 0.9,  CMP_R, CMP_G, CMP_B, 1,
    }
    EllesmereUI.COMPARE_BTN = Take.BTN_COLOURS
end
-- The tint's place: the whole slot, under its controls. region._cmpBox (a
-- segmented switch in a host of its own): on that opaque box alone, rounded
-- as it is, and the edge stands left of it.
local function SeatTint(region, m)
    local box, host = rawget(region, "_cmpBox"), m._hovHost
    host:ClearAllPoints()
    host:SetAllPoints(box or region)
    host:SetFrameLevel(region:GetFrameLevel() + (box and 26 or 0))
    if box and not m._tintBox then
        m._tintBox = host:CreateTexture(nil, "BACKGROUND", nil, 7)
        m._tintBox:SetAllPoints()
        EllesmereUI.RoundBody(host, m._tintBox)
    end
    m._tintSlot:SetShown(not box)
    if m._tintBox then m._tintBox:SetShown(box ~= nil) end
    m._tint = box and m._tintBox or m._tintSlot
end
local function EnsureMark(region)
    local m = region._euiCmpMark
    if m then
        if m._stale then
            m._stale = nil
            m:SetFrameLevel(region:GetFrameLevel() + 28)
            m._hit:SetFrameLevel(region:GetFrameLevel() + 27)
            SeatTint(region, m)
        end
        return m
    end
    m = CreateFrame("Frame", nil, region)
    m:SetAllPoints()
    m:SetFrameLevel(region:GetFrameLevel() + 28)
    -- A marked slot is lightly tinted (Take.TINT: at rest, hovered), in the
    -- edge's colour (compare, gold, or grey when nothing can be imported): on a
    -- frame of its own at the slot's level (under its controls), since a
    -- texture of the slot itself is the pool's to reset and hand out again.
    local hovHost = CreateFrame("Frame", nil, region)
    hovHost:EnableMouse(false)
    hovHost:Hide()
    m._tintSlot = hovHost:CreateTexture(nil, "BACKGROUND", nil, 7)
    m._tintSlot:SetAllPoints()
    m._hovHost = hovHost
    SeatTint(region, m)
    function m._shade(hovered)
        if hovered ~= nil then m._hovered = hovered or nil end
        local hov = m._tint
        local c = m._dashed and Take.GREY_EDGE or m._gold and (EllesmereUI._SPECOV_GOLD or Take.GOLD) or Take.CMP_RGB
        local a = (Take.Pv and Take.Pv.mgr and Take.PV_ROW or Take.TINT)[m._hovered and 2 or 1]
        -- grey or gold runs into the compare colour (left to right): still reads as a difference
        if CreateColor and hov.SetGradient then
            local t = (m._dashed or m._gold) and Take.CMP_RGB or c
            hov:SetColorTexture(1, 1, 1, 1)
            hov:SetGradient("HORIZONTAL", CreateColor(c[1], c[2], c[3], a), CreateColor(t[1], t[2], t[3], a))
        else
            hov:SetColorTexture(c[1], c[2], c[3], a)
        end
    end
    -- The edge: a 2px line inside the slot's left edge (gold when only
    -- override lines can be imported); dashed grey (4 on, 3 off) when
    -- nothing of the slot can be imported (Take.MarkDashes after the walk).
    local bar = m:CreateTexture(nil, "OVERLAY", nil, 6)
    bar:SetColorTexture(CMP_R, CMP_G, CMP_B, 0.95)
    PP.Point(bar, "TOPLEFT", m, "TOPLEFT", 3, -5)
    PP.Point(bar, "BOTTOMLEFT", m, "BOTTOMLEFT", 3, 5)
    PP.Width(bar, 2)
    local dash = {}
    for i = 1, 6 do
        local t = m:CreateTexture(nil, "OVERLAY", nil, 6)
        t:SetColorTexture(Take.GREY_EDGE[1], Take.GREY_EDGE[2], Take.GREY_EDGE[3], 1)
        PP.Point(t, "TOPLEFT", m, "TOPLEFT", 3, -5 - (i - 1) * 7)
        PP.Size(t, 2, 4)
        t:Hide()
        dash[i] = t
    end
    function m._setDashed(on, gold)
        local g = gold and (EllesmereUI._SPECOV_GOLD or { 0.78, 0.65, 0.35 })
        -- gold (or grey dashes) at the top running into the compare colour at the bottom,
        -- as the tint runs left to right
        if g and CreateColor and bar.SetGradient then
            bar:SetColorTexture(1, 1, 1, 1)
            bar:SetGradient("VERTICAL", CreateColor(CMP_R, CMP_G, CMP_B, 0.95), CreateColor(g[1], g[2], g[3], 0.95))
        elseif g then
            bar:SetColorTexture(g[1], g[2], g[3], 0.95)
        elseif CreateColor and bar.SetGradient then
            bar:SetColorTexture(1, 1, 1, 1)
            local c = CreateColor(CMP_R, CMP_G, CMP_B, 0.95)
            bar:SetGradient("VERTICAL", c, c)
        else
            bar:SetColorTexture(CMP_R, CMP_G, CMP_B, 0.95)
        end
        m._gold = (gold and not on) or nil
        bar:SetShown(not on)
        local ge = Take.GREY_EDGE
        for i = 1, #dash do
            local t = (i - 1) / (#dash - 1)
            dash[i]:SetColorTexture(ge[1] + (CMP_R - ge[1]) * t, ge[2] + (CMP_G - ge[2]) * t, ge[3] + (CMP_B - ge[3]) * t, 1)
            -- a switch's box is lower than a row: four dashes reach its foot
            dash[i]:SetShown(on and (i <= 4 or not rawget(region, "_cmpBox")) or false)
        end
        m._dashed = on or nil
        m._shade()
    end
    -- Hover gate: a motion-only frame over the slot gives its enter and
    -- leave edges; clicks and motion pass through it to the controls beneath
    -- (EllesmereUI_Widgets_ApplyToAll.lua's pattern). While the slot is
    -- hovered, its card docks under it (ShowCard with the slot's imports);
    -- the card keeps itself open while the cursor is on it.
    local hit = CreateFrame("Frame", nil, region)
    hit:SetAllPoints()
    hit:SetFrameLevel(region:GetFrameLevel() + 27)
    hit:SetMouseClickEnabled(false)
    EllesmereUI.PadHint(hit, "nodeignore")
    local function OpenCard(on)
        if not (on and m._diffs) then
            if Take.cardOwner == region then HideCard() end
            return
        end
        -- docked also with nothing to import (its footer says why), as wide as the row's half
        -- (m._acts: a row whose import is not its own setting, Spells.MarkGlows)
        local acts = m._acts and m._acts(hit) or Take.CardActs(region, m._diffs, hit) or { dock = region, hit = hit }
        -- (a grid's cell is too narrow for it: as wide as its text)
        if rawget(region, "_cmpCell") then acts.slim = true else acts.exact = true end
        ShowCard(region, m._diffs, Take.WithNote(not acts.whole and Take.Footer(m._acts and m or region, true, acts.locked) or nil, acts), acts)
        m._shade(true)
        Take.cardOnHide = function() m._shade(false) end
    end
    -- hovered: the cursor is on the slot. foreign: a list already open as the
    -- cursor came in (another slot's). holding: this slot's list keeps it.
    local hovered, foreign, holding = false, nil, false
    local function Release()
        holding = false
        if hovered or hit:IsMouseOver() or Take.CardOver() then return end
        OpenCard(false)
    end
    hit:SetScript("OnEnter", function()
        hovered = true
        if not holding then foreign = Take.OpenList() end
        OpenCard(true)
    end)
    hit:SetScript("OnLeave", function()
        hovered = false
        -- onto the docked card: still the slot
        if Take.cardDock == region and Take.CardOver() then return end
        local list = Take.OpenList()
        if list and list ~= foreign then
            holding = true
            Take.HoldUntilClosed(Release, list)
            return
        end
        OpenCard(false)
    end)
    hit:SetPropagateMouseClicks(true)
    hit:SetPropagateMouseMotion(true)
    m._hit, m._openCard = hit, OpenCard
    region._euiCmpMark = m
    local Pool = EllesmereUI._Pool
    if Pool and Pool.Gen and Pool.Gen(region) then
        Pool.Attach(region, m, "_euiCmpMark", function(h)
            h._stale = true
            if h._hovHost then h._hovHost:Hide() end
            if h._setDashed then h._setDashed(false) end
            if h._struck then h._struck = nil; StrikeSlot(region, false) end
        end)
        Pool.Attach(region, hit, nil, function() end)
        Pool.Attach(region, hovHost, nil, function() end)
    end
    return m
end

-- Every region with a shown mark, so the end of the mode clears cached
-- (hidden) pages too, not only the one on screen.
local marked = setmetatable({}, { __mode = "k" })

-- A slot whose every difference is unset in B exists only in A: while
-- Hold to Peek shows B, its label is struck through (EllesmereUI.SetStrike)
-- and its control pale. Outside the peek the page shows A, where it exists.
local function FrameText(c)
    if not (c and c.GetRegions) then return nil end
    for _, r in ipairs({ c:GetRegions() }) do
        if r.GetObjectType and r:GetObjectType() == "FontString" and r:IsShown() then return r end
    end
end

-- Every font string the page strikes, so the end of a peek clears them all,
-- also one a refresh replaced as the control's shown text since.
local struckFS = setmetatable({}, { __mode = "k" })
local function Strike(fs, on)
    EllesmereUI.SetStrike(fs, on)
    struckFS[fs] = on or nil
end
local function ClearStrikes()
    for fs in pairs(struckFS) do EllesmereUI.SetStrike(fs, false) end
    wipe(struckFS)
end

-- A struck slot is also greyed and takes no clicks: a mouse catcher over the
-- slot, under the marker's badge (its card still shows on hover).
local function LockSlot(region, on)
    local c = region._control
    if c and c.SetAlpha then
        if on then
            if not region._euiCmpDim then region._euiCmpDim = c:GetAlpha() end
            c:SetAlpha(0.35)
        elseif region._euiCmpDim then
            c:SetAlpha(region._euiCmpDim)
            region._euiCmpDim = nil
        end
    end
    local blk = region._euiCmpBlock
    if on and not blk then
        blk = CreateFrame("Frame", nil, region)
        blk:SetAllPoints()
        blk:EnableMouse(true)
        region._euiCmpBlock = blk
        -- on a pooled region it rides like the marker (kept across resets)
        local Pool = EllesmereUI._Pool
        if Pool and Pool.Gen and Pool.Gen(region) then
            Pool.Attach(region, blk, "_euiCmpBlock", function(h) h:Hide() end)
        end
    end
    if blk then
        blk:SetFrameLevel(region:GetFrameLevel() + 20)
        blk:SetShown(on and true or false)
    end
end

StrikeSlot = function(region, on)
    if not EllesmereUI.SetStrike then return end
    LockSlot(region, on)
    if region._label then Strike(region._label, on) end
end

-- The Spec Overrides info badge (EUI_SpecOverrides_Borders.lua, region
-- _specOvHover, TOPLEFT 3, -3) sits on the compare edge (x 3 to 5): while
-- the slot is marked it moves right of it, unmarked it is back.
function Take.SeatOvBadge(region, marked)
    local b = rawget(region, "_specOvHover")
    if not (b and b.SetPoint) then return end
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", region, "TOPLEFT", marked and 7 or 3, -3)
end

local function HideMark(region)
    local m = region._euiCmpMark
    if m then
        Take.SeatOvBadge(region, false)
        m:Hide()
        m._hit:Hide()
        m._hovHost:Hide()
        m._openCard(false)
        m._diffs = nil
        if m._struck then m._struck = nil; StrikeSlot(region, false) end
    end
    marked[region] = nil
end

-- The cog rows that differ on the marked slot the cog anchor sits in:
-- { [row] = true } (the accessor's cmpRow, set by the cog builders), or nil.
function EllesmereUI.CompareCogRows(anchor)
    if not (S.active and anchor) then return nil end
    local f, set = anchor, nil
    for _ = 1, 6 do
        local m = type(f) == "table" and rawget(f, "_euiCmpMark")
        if m and m:IsShown() and m._diffs then
            for _, d in ipairs(m._diffs) do
                local row = d.accRef and d.accRef.cmpRow
                if row then set = set or {}; set[row] = true end
            end
            return set
        end
        f = f and f.GetParent and f:GetParent()
        if not f then return nil end
    end
end

-- diffs: { { part, a, b }, ... } in the slot's accessor order.
-- own (Spells.MarkGlows): { bar, key, acts }, a row imported with its button.
local function ShowMark(region, title, diffs, own)
    local m = EnsureMark(region)
    m._diffs, m._title = diffs, title
    own = own or {}
    m._acts, m._cmpSpellBar, m._cmpSpellKey = own.acts, own.bar, own.key
    m._hit:Show()
    m:Show()
    Take.SeatOvBadge(region, true)
    m._shade(false)
    m._hovHost:Show()
    -- a slot marked again under the cursor (a refresh) gets no new enter (not one
    -- the search hides, nor one a popup lies over)
    if m._hit:IsVisible() and m._hit:IsMouseMotionFocus() then m._openCard(true) end
    marked[region] = true
    local gone, slotGone = #diffs > 0, false
    for i = 1, #diffs do
        if diffs[i].slotGone then slotGone = true end
        -- an element of the region's list (_cmpItems) never strikes its host
        if diffs[i].item or not diffs[i].bGone then gone = false end
    end
    gone = gone or slotGone
    m._gone = gone or nil
    local want = gone and S.peeking or false
    if want or m._struck then StrikeSlot(region, want) end
    m._struck = want or nil
end

local SWATCH = 10   -- a colour value's swatch in the docked card
-- The active profile (A) in the live theme accent (ELLESMERE_GREEN is
-- updated in place on an accent change), read at paint time.
local function AccentRGB()
    local c = EllesmereUI.ELLESMERE_GREEN
    if c and c.r then return c.r, c.g, c.b end
    return 1, 1, 1
end

-- A swatch rounded like the colour picker's (a rounded outline over the
-- fill): .brd the frame to place and show, .fill the colour.
function Take.Swatch(parent, size)
    local brd = CreateFrame("Frame", nil, parent)
    PP.Size(brd, size, size)
    local fill = brd:CreateTexture(nil, "ARTWORK")
    fill:SetAllPoints()
    if EllesmereUI.MakeRoundedBorder then EllesmereUI.MakeRoundedBorder(brd, 1, 1, 1, 1, fill) end
    return { brd = brd, fill = fill }
end

-- A prefix two or more lines in a row share ("Right Slot Settings:"): once
-- as a head line (head, on the first), the lines show the rest (short).
-- name(row): the line's whole name.
function Take.Prefix(rows, name)
    local k = 1
    while k <= #rows do
        local pre, e = name(rows[k]):match("^(.-): .+$"), k
        while pre and rows[e + 1] and name(rows[e + 1]):match("^(.-): .+$") == pre do e = e + 1 end
        if e > k then
            rows[k].head = pre
            for q = k, e do rows[q].short = name(rows[q]):sub(#pre + 3) end
        end
        k = e + 1
    end
end

-- acts (a marked slot's card, docked under acts.dock): acts.take[i] imports
-- diffs[i] (a button at the end of its line), acts.all imports every one
-- (a button in the footer, acts.allN of them); acts.exact: as wide as the
-- slot (a row's half). A docked card is a frame of its own (Take.ShowDock);
-- it takes the mouse and stays open while the cursor is on it or on acts.hit.
Take.BTN_W, Take.BTN_H, Take.cardBtns = 64, 18, {}
-- Import all: dark text on a filled compare colour.
Take.BTN_FILLED = {
    CMP_R, CMP_G, CMP_B, 0.9,  CMP_R, CMP_G, CMP_B, 1,
    CMP_R, CMP_G, CMP_B, 0.9,  CMP_R, CMP_G, CMP_B, 1,
    4/255, 20/255, 15/255, 1,  4/255, 20/255, 15/255, 1,
}
Take.BACK_A = 0.9   -- the docked card's backing under the tooltip look
function Take.CardButton(text, colours)
    local b = CreateFrame("Button", nil, Take.dock)
    PP.Size(b, Take.BTN_W, Take.BTN_H)
    b:SetFrameLevel(Take.dock:GetFrameLevel() + 2)
    local _, _, lbl = EllesmereUI.MakeStyledButton(b, text, 12, colours or Take.BTN_COLOURS, function()
        local fn = b._fn
        HideCard()
        if fn then fn() end
    end)
    b._lbl = lbl
    b:HookScript("OnLeave", function() if Take.cardGate then Take.cardGate() end end)
    return b
end

-- A card's footer with the note of its acts (what its button does).
function Take.WithNote(foot, acts)
    if not (acts and acts.note) then return foot end
    foot = foot or {}
    foot[#foot + 1] = { acts.note, 0.7, 0.7, 0.72 }
    return foot
end

-- The docked card: a rounded card (the house tooltip look, a compare-colour
-- edge on top) under its slot, one 25px line per difference (setting | A's
-- value -> B's value | Import), a footer with the reasons on the left and
-- Import all on the right. It fades in and out over 0.15s, as the Apply to
-- All link does (EllesmereUI_Widgets_ApplyToAll.lua, HOVER_DUR); hovered
-- again while fading out, it turns back.
do
    local PAD, ROW, NAME_W, GAP, ARROW, FADE = 10, 25, 160, 8, 10, 0.15
    local HEAD, IND = 18, 8   -- a shared prefix's head line; its lines' indent
    local MAX_ROWS = 10       -- more lines: "and N more in Import" (the strip's dialog)
    local NAME_RGB = { 0xcf / 255, 0xd5 / 255, 0xd8 / 255 }
    local ARROW_RGB = { 0x56 / 255, 0x62 / 255, 0x5e / 255 }
    local f, sep
    local lines, foots, conts, locks = {}, {}, {}, {}
    local LOCK_W, LOCK_H = 9, 12
    local LOCK_RGB = { 0xa7 / 255, 0xb0 / 255, 0xb4 / 255 }
    local CONT = 16   -- a list's further lines under its row

    local function Fade(self, elapsed)
        local to = self._leaving and 0 or 1
        local a = self:GetAlpha() + (to == 1 and 1 or -1) * elapsed / FADE
        if (to == 1 and a >= 1) or (to == 0 and a <= 0) then
            self:SetAlpha(to)
            self:SetScript("OnUpdate", nil)
            if to == 0 then self._leaving = nil; self:Hide() end
            return
        end
        self:SetAlpha(a)
    end
    -- a card fading out takes no clicks
    local function Mouse(on)
        f:EnableMouse(on)
        for _, b in ipairs(Take.cardBtns) do b:EnableMouse(on) end
        if Take.cardAll then Take.cardAll:EnableMouse(on) end
    end

    local function Swatch() return Take.Swatch(f, SWATCH) end
    local function Line(i)
        local ln = lines[i]
        if ln then return ln end
        ln = {
            name = EllesmereUI.MakeFont(f, 12, nil, NAME_RGB[1], NAME_RGB[2], NAME_RGB[3], 1),
            a = EllesmereUI.MakeFont(f, 12, nil, 1, 1, 1, 1),
            b = EllesmereUI.MakeFont(f, 12, nil, CMP_R, CMP_G, CMP_B, 1),
            arrow = f:CreateTexture(nil, "ARTWORK"),
            eq = EllesmereUI.MakeFont(f, 12, nil, ARROW_RGB[1], ARROW_RGB[2], ARROW_RGB[3], 1),
            aSw = Swatch(), bSw = Swatch(),
        }
        ln.eq:SetText("=")
        ln.eq:SetJustifyH("CENTER")
        ln.eq:SetWidth(ARROW)
        for _, fs in ipairs({ ln.name, ln.a, ln.b }) do
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(false)
        end
        ln.arrow:SetTexture(EllesmereUI.MEDIA_PATH .. "icons\\eui-arrow-long-right.png")
        ln.arrow:SetVertexColor(ARROW_RGB[1], ARROW_RGB[2], ARROW_RGB[3], 1)
        PP.Size(ln.arrow, ARROW, ARROW)
        lines[i] = ln
        return ln
    end
    local function ShowLine(ln, on)
        for _, r in ipairs({ ln.name, ln.a, ln.b, ln.arrow, ln.aSw.brd, ln.aSw.fill, ln.bSw.brd, ln.bSw.fill }) do
            r:SetShown(on)
        end
        ln.eq:Hide()
        if ln.lock and not on then ln.lock:Hide() end
        if ln.hit and not on then ln.hit:Hide() end
        if not on and EllesmereUI.SetStrike then
            EllesmereUI.SetStrike(ln.name, false)
            EllesmereUI.SetStrike(ln.b, false)
        end
    end
    -- a further line of an order (aList / bList), in its value's colour
    local function Cont(i)
        local fs = conts[i]
        if not fs then
            fs = EllesmereUI.MakeFont(f, 12, nil, 1, 1, 1, 1)
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(false)
            conts[i] = fs
        end
        return fs
    end
    -- An order is never cut: its entries continue on lines of the cell's width.
    local function Chunks(fs, list, maxW, esc)
        local out, cur = {}, nil
        for i = 1, #list do
            local s = esc(list[i]) .. (i < #list and "," or "")
            local try = cur and (cur .. " " .. s) or s
            fs:SetText(try)
            if cur and (fs:GetUnboundedStringWidth() or 0) > maxW then
                out[#out + 1] = cur
                cur = s
            else
                cur = try
            end
        end
        out[#out + 1] = cur or ""
        return out
    end
    local function Foot(i)
        local fs = foots[i]
        if not fs then
            fs = EllesmereUI.MakeFont(f, 12, nil, 1, 1, 1, 1)
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(true)
            foots[i] = fs
        end
        return fs
    end

    local function Build()
        f = CreateFrame("Frame", nil, EllesmereUI._panelBody or UIParent)
        f:SetFrameStrata("TOOLTIP")
        f:SetFrameLevel(150)   -- under the shared tooltip (200), which its lines show
        f:SetClampedToScreen(true)
        -- the house tooltip look (skin, outline, radius) plus the compare-colour strip
        EllesmereUI.MakeTooltipLook(f)
        f._strip = f:CreateTexture(nil, "ARTWORK", nil, 7)
        f._strip:SetColorTexture(CMP_R, CMP_G, CMP_B, 1)
        PP.Point(f._strip, "TOPLEFT", f, "TOPLEFT", 0, -1)
        PP.Point(f._strip, "TOPRIGHT", f, "TOPRIGHT", 0, -1)
        PP.Height(f._strip, 1)
        -- a backing under the look: the card reads over busy rows whatever
        -- the tooltip opacity (Take.BACK_A over it)
        f._back = f:CreateTexture(nil, "BACKGROUND", nil, -8)
        f._back:SetAllPoints()
        sep = f:CreateTexture(nil, "ARTWORK")
        sep:SetColorTexture(0x17 / 255, 0x30 / 255, 0x2a / 255, 1)
        f:SetScript("OnLeave", function() if Take.cardGate then Take.cardGate() end end)
        -- A click anywhere off the card (a cog, another control) closes it,
        -- as Blizzard's colour picker does: listened to only while shown.
        f:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
        f:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
        f:SetScript("OnEvent", function(self)
            if self._leaving then return end
            local inside
            if DoesAncestryIncludeAny and GetMouseFoci then inside = DoesAncestryIncludeAny(self, GetMouseFoci())
            else inside = self:IsMouseOver() end
            if not inside then HideCard() end
        end)
        f:Hide()
        Take.dock = f
    end

    -- a value cell's own colour (d.aTint / d.bTint with an rgb), or nil
    local function TintOf(d, isB)
        local t = isB and d.bTint or d.aTint
        return t and t[1] and t or nil
    end

    -- The card's lines, locked ones last (stable): a Base line and its
    -- override line move as one; a group is locked when it has a lock and
    -- no button.
    function Take.LockedLast(rows)
        local first, last = {}, {}
        local q = 1
        while q <= #rows do
            local r, nx = rows[q], rows[q + 1]
            local e = (nx and (nx.d.baseOwn == r.d or nx.d.base == r.d)) and q + 1 or q
            local lock, act = false, false
            for k = q, e do
                lock = lock or rows[k].lock ~= nil
                act = act or rows[k].act ~= nil
            end
            local to = (lock and not act) and last or first
            for k = q, e do to[#to + 1] = rows[k] end
            q = e + 1
        end
        for _, r in ipairs(last) do first[#first + 1] = r end
        return first
    end

    function Take.ShowDock(owner, diffs, footer, acts)
        if not f then Build() end
        local acR, acG, acB = AccentRGB()
        local esc = Take.Esc
        local take = acts.take or {}
        local rows, anyBtn = {}, false
        local locked = acts.locked or {}
        local idx, moved, anyLock = {}, {}, false
        for i, d in ipairs(diffs) do
            idx[d] = i
            if d.baseOwn then moved[d.baseOwn] = true end
        end
        local function Add(d, i)
            -- in one profile only (d.only): one cell naming it, no arrow
            local lock = i and locked[i] or nil
            local r = { esc(d.cardPart or d.part),
                esc(d.onlyText or d.aList and table.concat(d.aList, ", ") or d.a),
                d.onlyText and "" or esc(d.bList and table.concat(d.bList, ", ") or d.b),
                d = d, act = i and take[i], eq = d.eq, lock = lock, bR = d.bR, bG = d.bG, bB = d.bB }
            local bs = d.rm and (d.baseOwn or d.base)
            if lock == EllesmereUI.Lf("Only in '%1$s'", S.aName or "?") and d.bGone and not d.onlyText then
                -- locked as only in A (B has none): that in B's place, no arrow
                r[3], r.bOnly, r.bR = esc(EllesmereUI.Lf("Only in '%1$s'", ShortName(S.aName))), true, nil
            elseif d.ovr and d.rm then
                -- B holds no override: its import leaves A's base value (as the dialog)
                r[3] = bs and (esc(bs.a) .. " |cff8a8a91" .. esc(EllesmereUI.L("(base)")) .. "|r") or esc(EllesmereUI.L("Base value"))
                r.rmB, r.bR, r.bG, r.bB = true, bs and bs.aR, bs and bs.aG, bs and bs.aB
            end
            rows[#rows + 1] = r
            if i and take[i] then anyBtn = true end
            if lock then anyLock = true end
        end
        for i, d in ipairs(diffs) do
            -- an override line: its Base line right over it (Feedback 8)
            if d.baseOwn then Add(d.baseOwn, idx[d.baseOwn])
            elseif d.base then Add(d.base) end
            if not moved[d] then Add(d, i) end
        end
        rows = Take.LockedLast(rows)
        -- past MAX_ROWS: the rest is counted (an equal Base line is no
        -- difference) and left to the dialog; a Base line keeps its override
        local moreN = 0
        -- locked lines go first, from the end, so every line Import all
        -- counts keeps its place (not one of a Base/override pair)
        for q = #rows, 1, -1 do
            if #rows <= MAX_ROWS then break end
            local r = rows[q]
            local paired = r.eq or r.d.baseOwn or r.d.base or (rows[q + 1] and rows[q + 1].d.baseOwn == r.d)
            if r.lock and not r.act and not paired then
                table.remove(rows, q)
                moreN = moreN + 1
            end
        end
        if moreN > 0 then
            anyLock = false
            for _, r in ipairs(rows) do anyLock = anyLock or r.lock ~= nil end
        end
        if #rows > MAX_ROWS then
            local cut = MAX_ROWS
            if rows[cut].d.eq or rows[cut + 1].d.baseOwn == rows[cut].d then cut = cut - 1 end
            anyBtn, anyLock = false, false
            for q = #rows, 1, -1 do
                if q > cut then
                    if not rows[q].eq then moreN = moreN + 1 end
                    rows[q] = nil
                else
                    anyBtn = anyBtn or rows[q].act ~= nil
                    anyLock = anyLock or rows[q].lock ~= nil
                end
            end
        end
        local btnW = anyBtn and (Take.BTN_W + GAP) or anyLock and (LOCK_W + GAP) or 0
        Take.Prefix(rows, function(x) return x[1] end)
        -- natural widths of the names and of A's and B's cells (a colour's swatch before its text)
        local nat, valMax, nameNat = {}, 0, 0
        for i, r in ipairs(rows) do
            local ln = Line(i)
            ln.name:SetWidth(0); ln.name:SetText(r.short or r[1])
            nameNat = math.max(nameNat, (ln.name:GetUnboundedStringWidth() or 0) + (r.short and IND or 0))
            ln.a:SetWidth(0); ln.a:SetText(r[2])
            ln.b:SetWidth(0); ln.b:SetText(r[3])
            local d = r.d
            local aw = (ln.a:GetUnboundedStringWidth() or 0) + (not d.onlyText and d.aR and (SWATCH + 4) or 0)
            local bw = (ln.b:GetUnboundedStringWidth() or 0) + (r.bR and (SWATCH + 4) or 0)
            nat[i] = { aw, bw }
            valMax = math.max(valMax, aw + bw + (r.bOnly and 6 or ARROW + 12))
        end
        local cardAll = Take.cardAll
        local allW = 0
        if acts.all then
            if not cardAll then
                cardAll = Take.CardButton("", Take.BTN_FILLED)
                Take.cardAll = cardAll
            end
            if cardAll._lbl then cardAll._lbl:SetText(acts.allText or EllesmereUI.Lf("Import all (%1$d)", acts.allN or 0)) end
            allW = cardAll._lbl and (cardAll._lbl:GetStringWidth() or 0) + 24 or 110
        end
        local nFoot = footer and #footer or 0
        local w
        if acts.exact then
            w = acts.dock:GetWidth() or 0
        else
            -- (a lone line, a glow's: its name whole)
            w = PAD + math.min(nameNat, acts.slim and #rows == 1 and 260 or NAME_W) + GAP + math.min(valMax, 260) + btnW + PAD
            for i = 1, nFoot do
                local fs = Foot(i)
                fs:SetWidth(0)
                fs:SetText(footer[i][1])
                w = math.max(w, math.min(fs:GetUnboundedStringWidth() or 0, 260) + 2 * PAD + (allW > 0 and allW + GAP or 0))
            end
            if allW > 0 then w = math.max(w, allW + 2 * PAD) end
            if acts.title then
                local tfs = Cont(1)
                tfs:SetWidth(0); tfs:SetText(esc(acts.title))
                w = math.max(w, math.min(tfs:GetUnboundedStringWidth() or 0, 260) + 2 * PAD)
            end
            if not acts.slim then w = math.max(w, acts.dock:GetWidth() or 0) end
        end
        -- lines: name | A -> B | button, centred on their 25px row
        -- names as wide as the longest, values first when both do not fit
        -- (the names keep 40% of the room)
        local avail = math.max(0, w - 2 * PAD - btnW - GAP)
        local nameW = math.max(1, math.floor(math.min(nameNat, math.max(avail - valMax, avail * 0.4)) + 0.5))
        local xv = PAD + nameW + GAP
        local valW = math.max(0, w - PAD - btnW - xv)
        local nBtn, top, nCont = 0, 4, 0
        local y = top
        if acts.title then
            nCont = 1
            local tfs = Cont(1)
            tfs:SetText(esc(acts.title))
            tfs:SetTextColor(1, 1, 1, 1)
            tfs:ClearAllPoints()
            tfs:SetPoint("LEFT", f, "TOPLEFT", PAD, -(y + 2 + HEAD / 2))
            tfs:SetWidth(math.max(1, w - 2 * PAD))
            tfs:Show()
            y = y + HEAD + 2
        end
        for i, r in ipairs(rows) do
            local ln, d = Line(i), r.d
            if r.head then
                nCont = nCont + 1
                local hfs = Cont(nCont)
                hfs:SetText(r.head)
                -- grey as the dialog's section heads: a head, not a line without values
                hfs:SetTextColor(0x8a / 255, 0x8a / 255, 0x92 / 255, 1)
                hfs:ClearAllPoints()
                hfs:SetPoint("LEFT", f, "TOPLEFT", PAD, -(y + HEAD / 2))
                hfs:SetWidth(math.max(1, w - 2 * PAD))
                hfs:Show()
                y = y + HEAD
            end
            local yc = -(y + ROW / 2)
            local ind = r.short and IND or 0
            ShowLine(ln, true)
            ln.name:SetText(r.short or r[1])
            ln.name:ClearAllPoints()
            ln.name:SetPoint("LEFT", f, "TOPLEFT", PAD + ind, yc)
            ln.name:SetWidth(math.max(1, nameW - ind))
            local gold = EllesmereUI._SPECOV_GOLD or { 0.78, 0.65, 0.35 }
            if r.lock then
                ln.name:SetTextColor(LOCK_RGB[1], LOCK_RGB[2], LOCK_RGB[3], 1)
            elseif d.ovr then
                ln.name:SetTextColor(gold[1], gold[2], gold[3], 1)
            else
                ln.name:SetTextColor(NAME_RGB[1], NAME_RGB[2], NAME_RGB[3], 1)
            end
            -- both cells fit, else the shorter keeps its width and the
            -- longer is cut (both cut at half when neither fits)
            local aw, bw = nat[i][1], nat[i][2]
            local room = math.max(0, valW - ARROW - 12)
            if d.onlyText then
                aw, bw = math.min(aw, valW), 0
            elseif aw + bw > room then
                local half = room / 2
                if aw <= half then bw = room - aw
                elseif bw <= half then aw = room - bw
                else aw, bw = half, half end
            end
            -- an order too long for its cell: lines of the cell's width
            local chunks = { r[2], r[3] }
            if d.aList and nat[i][1] + nat[i][2] > room then
                -- the first cell as wide as its widest line, at most half: the
                -- arrow follows it and the other cell gets the rest
                local ca = Chunks(ln.a, d.aList, math.max(room / 2, room - nat[i][2]), esc)
                aw = 0
                for _, t in ipairs(ca) do
                    ln.a:SetText(t)
                    aw = math.max(aw, ln.a:GetUnboundedStringWidth() or 0)
                end
                aw = math.min(aw, math.max(room / 2, room - nat[i][2]))
                bw = room - aw
                chunks = { ca, Chunks(ln.b, d.bList or {}, bw, esc) }
            end
            local more = 0
            local x = xv
            for k = 1, 2 do
                local fs, sw = k == 1 and ln.a or ln.b, k == 1 and ln.aSw or ln.bSw
                local cr = not d.onlyText and (k == 1 and d.aR or k == 2 and r.bR)
                local cw = k == 1 and aw or bw
                local ind = cr and (SWATCH + 4) or 0
                if cr then
                    sw.brd:ClearAllPoints()
                    sw.brd:SetPoint("LEFT", f, "TOPLEFT", x, yc)
                    if k == 1 then sw.fill:SetColorTexture(d.aR, d.aG, d.aB, 1)
                    else sw.fill:SetColorTexture(r.bR, r.bG, r.bB, 1) end
                else
                    sw.brd:Hide(); sw.fill:Hide()
                end
                local list = chunks[k]
                fs:SetText(type(list) == "table" and list[1] or list)
                fs:ClearAllPoints()
                fs:SetPoint("LEFT", f, "TOPLEFT", x + ind, yc)
                fs:SetWidth(math.max(1, cw - ind + 1))
                local t = TintOf(d, k == 2)
                local cr2, cg2, cb2
                if d.only == "a" or r.lock then cr2, cg2, cb2 = LOCK_RGB[1], LOCK_RGB[2], LOCK_RGB[3]
                elseif k == 2 and r.rmB then cr2, cg2, cb2 = 1, 1, 1
                elseif d.only == "b" then cr2, cg2, cb2 = CMP_R, CMP_G, CMP_B
                elseif t then cr2, cg2, cb2 = t[1], t[2], t[3]
                elseif k == 1 and d.ovr then cr2, cg2, cb2 = gold[1], gold[2], gold[3]
                elseif k == 1 then cr2, cg2, cb2 = acR, acG, acB
                else cr2, cg2, cb2 = CMP_R, CMP_G, CMP_B end
                fs:SetTextColor(cr2, cg2, cb2, 1)
                if type(list) == "table" then
                    for c = 2, #list do
                        nCont = nCont + 1
                        local cfs = Cont(nCont)
                        cfs:SetText(list[c])
                        cfs:SetTextColor(cr2, cg2, cb2, 1)
                        cfs:ClearAllPoints()
                        cfs:SetPoint("LEFT", f, "TOPLEFT", x + ind, yc - (c - 1) * CONT)
                        cfs:SetWidth(math.max(1, cw - ind + 1))
                        cfs:Show()
                    end
                    more = math.max(more, #list - 1)
                end
                x = x + cw + 6
                if k == 1 then
                    ln.arrow:ClearAllPoints()
                    ln.arrow:SetPoint("LEFT", f, "TOPLEFT", x, yc)
                    ln.eq:ClearAllPoints()
                    ln.eq:SetPoint("LEFT", f, "TOPLEFT", x, yc)
                    x = x + (r.bOnly and 0 or ARROW + 6)
                end
            end
            -- an equal Base line (eq): "=" in the arrow's place
            ln.arrow:SetShown(not d.onlyText and not r.eq and not r.bOnly)
            ln.eq:SetShown(r.eq and true or false)
            -- the card strikes nothing: B's missing value reads None / Default
            if EllesmereUI.SetStrike then
                EllesmereUI.SetStrike(ln.b, false)
                EllesmereUI.SetStrike(ln.name, false)
            end
            if r.lock and not ln.lock then
                ln.lock = f:CreateTexture(nil, "ARTWORK")
                ln.lock:SetTexture(EllesmereUI.MEDIA_PATH .. "icons\\eui-lock-locked.png")
                ln.lock:SetVertexColor(LOCK_RGB[1], LOCK_RGB[2], LOCK_RGB[3], 1)
                PP.Size(ln.lock, LOCK_W, LOCK_H)
            end
            if ln.lock then
                ln.lock:ClearAllPoints()
                PP.Point(ln.lock, "RIGHT", f, "TOPRIGHT", -PAD, yc)
                ln.lock:SetShown(r.lock and true or false)
            end
            -- a line with a detail of its own (d.tip): its tooltip on hover
            if d.tip and not ln.hit then
                ln.hit = CreateFrame("Frame", nil, f)
                ln.hit:EnableMouse(true)
                if ln.hit.SetMouseClickEnabled then ln.hit:SetMouseClickEnabled(false) end
                ln.hit:SetScript("OnEnter", function(self)
                    if ln._tip and EllesmereUI.ShowWidgetTooltip then EllesmereUI.ShowWidgetTooltip(self, ln._tip, { justify = "LEFT" }) end
                end)
                ln.hit:SetScript("OnLeave", function() if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end end)
            end
            if ln.hit then
                ln._tip = d.tip and (Take.TipLine(Take.TIP_NAME, d.cardPart or d.part) .. "\n" .. d.tip) or nil
                ln.hit:ClearAllPoints()
                PP.Point(ln.hit, "LEFT", f, "TOPLEFT", PAD, yc)
                PP.Size(ln.hit, math.max(1, w - 2 * PAD - (r.act and 70 or 0)), ROW)
                ln.hit:SetShown(d.tip and true or false)
            end
            if r.act then
                nBtn = nBtn + 1
                local b = Take.cardBtns[nBtn]
                if not b then b = Take.CardButton(EllesmereUI.L("Import")); Take.cardBtns[nBtn] = b end
                b._fn = r.act
                b:ClearAllPoints()
                PP.Point(b, "RIGHT", f, "TOPRIGHT", -PAD, yc)
                b:Show()
            end
            y = y + ROW + more * CONT
        end
        f._moreText = moreN > 0 and EllesmereUI.Lf("and %1$d more in Import", moreN) or nil
        if f._moreText then
            nCont = nCont + 1
            local mfs = Cont(nCont)
            mfs:SetText(f._moreText)
            mfs:SetTextColor(LOCK_RGB[1], LOCK_RGB[2], LOCK_RGB[3], 1)
            mfs:ClearAllPoints()
            mfs:SetPoint("LEFT", f, "TOPLEFT", PAD, -(y + HEAD / 2))
            mfs:SetWidth(math.max(1, w - 2 * PAD))
            mfs:Show()
            y = y + HEAD
        end
        for i = #rows + 1, #lines do ShowLine(lines[i], false) end
        for i = nCont + 1, #conts do conts[i]:Hide() end
        for i = nBtn + 1, #Take.cardBtns do Take.cardBtns[i]:Hide(); Take.cardBtns[i]._fn = nil end
        -- footer: a hairline, the reasons left, Import all right
        local h = y + 2
        if nFoot > 0 or allW > 0 then
            sep:ClearAllPoints()
            PP.Point(sep, "TOPLEFT", f, "TOPLEFT", 1, -h)
            PP.Size(sep, w - 2, 1)
            sep:Show()
            local y, textW = h + 1 + PAD, w - 2 * PAD - (allW > 0 and allW + GAP or 0)
            for i = 1, nFoot do
                local fs, e = Foot(i), footer[i]
                -- a reason (nothing to import): grey, after a lock
                local ind = e.lock and (LOCK_W + 5) or 0
                local lk = locks[i]
                if e.lock and not lk then
                    lk = f:CreateTexture(nil, "ARTWORK")
                    lk:SetTexture(EllesmereUI.MEDIA_PATH .. "icons\\eui-lock-locked.png")
                    lk:SetVertexColor(LOCK_RGB[1], LOCK_RGB[2], LOCK_RGB[3], 1)
                    PP.Size(lk, LOCK_W, LOCK_H)
                    locks[i] = lk
                end
                if lk then
                    lk:ClearAllPoints()
                    PP.Point(lk, "TOPLEFT", f, "TOPLEFT", PAD, -y)
                    lk:SetShown(e.lock and true or false)
                end
                fs:SetText(e[1])
                if e.lock then fs:SetTextColor(LOCK_RGB[1], LOCK_RGB[2], LOCK_RGB[3], 1)
                else fs:SetTextColor(e[2] or 1, e[3] or 1, e[4] or 1, 1) end
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + ind, -y)
                fs:SetWidth(math.max(1, textW - ind))
                fs:Show()
                y = y + math.max(fs:GetStringHeight() or 14, e.lock and LOCK_H or 0) + 3
            end
            local textH = nFoot > 0 and (y - 3 - (h + 1 + PAD)) or 0
            local footH = math.max(textH, allW > 0 and (Take.BTN_H + 4) or 0)
            if allW > 0 then
                PP.Size(cardAll, allW, Take.BTN_H + 4)
                cardAll._fn = acts.all
                cardAll:ClearAllPoints()
                PP.Point(cardAll, "RIGHT", f, "TOPRIGHT", -PAD, -(h + 1 + PAD + footH / 2))
                cardAll:Show()
            end
            h = h + 1 + PAD + footH + PAD
        else
            sep:Hide()
            h = h + 2
        end
        for i = nFoot + 1, #foots do foots[i]:Hide() end
        for i = 1, #locks do if i > nFoot or not footer[i].lock then locks[i]:Hide() end end
        if allW == 0 and cardAll then cardAll:Hide(); cardAll._fn = nil end
        f:SetSize(w, h)
        f:ClearAllPoints()
        -- flush under the slot (1px over it: no gap for the cursor)
        f:SetPoint("TOPLEFT", acts.dock, "BOTTOMLEFT", 0, 1)
        f._leaving = nil
        if not f:IsShown() then f:SetAlpha(0); f:Show() end
        -- painted on every show (a settings change shows on the next card);
        -- the strip's mask spans the card, so its ends follow the corners
        if EllesmereUI.PaintTooltipLook then EllesmereUI.PaintTooltipLook(f) end
        if EllesmereUI.GetTooltipBg then
            local br, bgc, bb = EllesmereUI.GetTooltipBg()
            f._back:SetColorTexture(br, bgc, bb, Take.BACK_A)
        end
        local r = EllesmereUI.TooltipLookRadius and math.floor(EllesmereUI.TooltipLookRadius(f) + 0.5) or 0
        if r ~= f._stripR and EllesmereUI.RoundBody then
            if f._stripM then
                f._strip:RemoveMaskTexture(f._stripM); f._back:RemoveMaskTexture(f._stripM); f._stripM = nil
            end
            f._stripR = r
            local m = r > 0 and EllesmereUI.RoundBody(f, f._strip, r)
            if m then m:ClearAllPoints(); m:SetAllPoints(f); f._back:AddMaskTexture(m); f._stripM = m end
        end
        Mouse(true)
        if f:GetAlpha() < 1 then f:SetScript("OnUpdate", Fade) end
        Take.cardDock, Take.cardHit, Take.cardOwner = acts.dock, acts.hit, owner
    end

    -- now: at once (another card takes over), else a fade-out
    function Take.HideDock(now)
        if not (f and f:IsShown()) then return end
        if now then
            f._leaving = nil
            f:SetScript("OnUpdate", nil)
            f:Hide()
            return
        end
        if f._leaving then return end
        f._leaving = true
        Mouse(false)
        f:SetScript("OnUpdate", Fade)
    end
    function Take.DockOver()
        return f and f:IsShown() and not f._leaving and f:IsMouseOver() and true or false
    end
end
ShowCard = function(owner, diffs, footer, acts)
    if Take.cardOnHide then local f = Take.cardOnHide; Take.cardOnHide = nil; f() end
    Take.ShowDock(owner, diffs, footer, acts)
end

HideCard = function()
    Take.HideDock()
    Take.cardDock, Take.cardHit, Take.cardOwner = nil, nil, nil
    if Take.cardOnHide then local f = Take.cardOnHide; Take.cardOnHide = nil; f() end
end

-- Whether the cursor is on the docked card (or one of its buttons).
function Take.CardOver()
    return Take.cardDock ~= nil and Take.DockOver()
end
-- The docked card closes once the cursor is on neither it nor its slot.
function Take.cardGate()
    if not Take.cardDock then return end
    if Take.CardOver() or (Take.cardHit and Take.cardHit:IsMouseOver()) then return end
    HideCard()
end


-- The sidebar's card (EllesmereUI.ShowCompareList, called by Panel): the
-- module, a Tab | Rows head, a hairline and a count circle per tab, selector
-- entries indented under their tab behind a tree corner with their count or
-- "only in". rows = { { text, n, only, sub }, ... }; a row without n and
-- only is a plain line (Unlock Mode's positions). Own frame and pools, so
-- the badge card keeps its cells.
do
    local list, cells, pills, trees, seps
    local PAD, GAP, MAIN_H, SUB_H, TREE_W = 8, 18, 24, 18, 14
    local MAX = 25   -- more rows: "and N more"
    local function Cell(i)
        local fs = cells[i]
        if not fs then
            fs = EllesmereUI.MakeFont(list, 11, nil, 1, 1, 1, 0.85)
            fs:SetWordWrap(false)
            cells[i] = fs
        end
        -- Pooled: a cell may have been a fixed-width left cell last time.
        fs:SetWidth(0)
        fs:SetJustifyH("LEFT")
        fs:Show()
        return fs
    end
    local function Pill(i)
        local p = pills[i]
        if not p then
            p = EllesmereUI.MakeCompareCountPill(list)
            pills[i] = p
        end
        p:Show()
        return p
    end
    -- A tree corner: a 1 px stem down from the row above and a 1 px arm to the text.
    local function Tree(i)
        local t = trees[i]
        if not t then
            t = { v = list:CreateTexture(nil, "ARTWORK"), h = list:CreateTexture(nil, "ARTWORK") }
            t.v:SetColorTexture(1, 1, 1, 0.3)
            t.h:SetColorTexture(1, 1, 1, 0.3)
            trees[i] = t
        end
        t.v:Show(); t.h:Show()
        return t
    end
    local function Sep(i)
        local t = seps[i]
        if not t then
            t = list:CreateTexture(nil, "ARTWORK")
            t:SetColorTexture(1, 1, 1, 0.1)
            seps[i] = t
        end
        t:Show()
        return t
    end

    -- opts (optional): head = the left column's head (default "Tab"),
    -- up = above its owner, right edges flush (the selector's badge)
    function EllesmereUI.ShowCompareList(owner, title, rows, opts)
        -- past MAX: entries under a tab go first, from the end, then tabs
        local full, more = rows, #rows - MAX
        if more > 0 then
            rows = {}
            for i, row in ipairs(full) do rows[i] = row end
            for _, sub in ipairs({ true, false }) do
                for i = #rows, 1, -1 do
                    if #rows <= MAX then break end
                    if not sub or rows[i].sub then table.remove(rows, i) end
                end
            end
        end
        if not list then
            list = CreateFrame("Frame", nil, EllesmereUI._panelBody or UIParent)
            list:SetFrameStrata("TOOLTIP")
            list:SetFrameLevel(200)
            EllesmereUI.MakeTooltipLook(list)
            cells, pills, trees, seps = {}, {}, {}, {}
        end
        local nc, np, nt, ns = 0, 0, 0, 0
        local function NextCell(text, r, g, b, a)
            nc = nc + 1
            local fs = Cell(nc)
            fs:SetText((tostring(text or ""):gsub("|", "||")))
            fs:SetTextColor(r, g, b, a)
            return fs
        end
        local titleFS = NextCell(title, 1, 1, 1, 1)
        local headL = NextCell(opts and opts.head or EllesmereUI.L("Tab"), 1, 1, 1, 0.45)
        local headR = NextCell(EllesmereUI.L("Rows"), 1, 1, 1, 0.45)
        local D = EllesmereUI.COMPARE_COUNT_D or 20
        local col1, col2 = headL:GetStringWidth() or 0, math.max(D, headR:GetStringWidth() or 0)
        local laid = {}
        for i = 1, #rows do
            local row = rows[i]
            local fs = NextCell(row.text, 1, 1, 1, row.sub and 0.7 or 0.9)
            local ind = row.sub and TREE_W or 0
            col1 = math.max(col1, math.min(fs:GetStringWidth() or 0, 220) + ind)
            local right
            if row.only then
                -- the profile's own colour: A the accent, B the compare colour
                local r, g, b = CMP_R, CMP_G, CMP_B
                if row.only == S.aName then r, g, b = AccentRGB() end
                right = NextCell(EllesmereUI.Lf("Only in '%1$s'", ShortName(row.only)), r, g, b, 1)
            elseif row.note then
                right = NextCell(row.note, 1, 1, 1, 0.6)
            elseif row.n and row.sub then
                right = NextCell(tostring(row.n), 1, 1, 1, 0.85)
            end
            if right then col2 = math.max(col2, right:GetStringWidth() or 0) end
            laid[i] = { fs = fs, right = right, ind = ind }
        end
        local w = math.max(PAD * 2 + col1 + GAP + col2, (titleFS:GetStringWidth() or 0) + PAD * 2)
        local xR = w - PAD
        titleFS:ClearAllPoints()
        titleFS:SetPoint("TOPLEFT", list, "TOPLEFT", PAD, -PAD)
        local y = -PAD - 16
        headL:ClearAllPoints(); headL:SetPoint("TOPLEFT", list, "TOPLEFT", PAD, y)
        headR:ClearAllPoints(); headR:SetPoint("TOPRIGHT", list, "TOPLEFT", xR, y)
        headR:SetJustifyH("RIGHT")
        y = y - 15
        for i = 1, #rows do
            local row, l = rows[i], laid[i]
            local h = row.sub and SUB_H or MAIN_H
            if not row.sub then
                ns = ns + 1
                local sep = Sep(ns)
                sep:ClearAllPoints()
                PP.Point(sep, "TOPLEFT", list, "TOPLEFT", PAD, y - 1)
                PP.Size(sep, w - 2 * PAD, 1)
                y = y - 3
            end
            local mid = y - h / 2
            l.fs:ClearAllPoints()
            l.fs:SetPoint("LEFT", list, "TOPLEFT", PAD + l.ind, mid)
            l.fs:SetWidth(col1 - l.ind + 1)
            if row.sub then
                nt = nt + 1
                local t = Tree(nt)
                t.v:ClearAllPoints(); t.h:ClearAllPoints()
                PP.Point(t.v, "TOP", list, "TOPLEFT", PAD + 4, y + 3)
                PP.Size(t.v, 1, h / 2 + 3)
                PP.Point(t.h, "LEFT", list, "TOPLEFT", PAD + 4, mid)
                PP.Size(t.h, TREE_W - 7, 1)
            end
            -- Counts (circles and plain) centre in a column as wide as a
            -- circle at the right edge; words end at the edge.
            local xC = xR - D / 2
            if l.right then
                l.right:ClearAllPoints()
                if row.only or row.note then
                    l.right:SetPoint("RIGHT", list, "TOPLEFT", xR, mid)
                else
                    l.right:SetPoint("CENTER", list, "TOPLEFT", xC, mid)
                end
            elseif row.n and not row.sub then
                np = np + 1
                local p = Pill(np)
                p:SetCount(tostring(row.n))
                p:ClearAllPoints()
                p:SetPoint("CENTER", list, "TOPLEFT", xC, mid)
            end
            y = y - h
        end
        if more > 0 then
            local fs = NextCell(EllesmereUI.Lf("and %1$d more", more), 1, 1, 1, 0.45)
            fs:ClearAllPoints()
            fs:SetPoint("LEFT", list, "TOPLEFT", PAD, y - SUB_H / 2)
            y = y - SUB_H
        end
        for i = nc + 1, #cells do cells[i]:Hide() end
        for i = np + 1, #pills do pills[i]:Hide() end
        for i = nt + 1, #trees do trees[i].v:Hide(); trees[i].h:Hide() end
        for i = ns + 1, #seps do seps[i]:Hide() end
        list:SetSize(w, -y + PAD - 2)
        list:ClearAllPoints()
        if opts and opts.up then list:SetPoint("BOTTOMRIGHT", owner, "TOPRIGHT", 0, 4)
        else list:SetPoint("TOPLEFT", owner, "TOPRIGHT", 10, 6) end
        list:SetClampedToScreen(true)
        list:Show()
        if EllesmereUI.PaintTooltipLook then EllesmereUI.PaintTooltipLook(list) end
    end

    function EllesmereUI.HideCompareList()
        if list then list:Hide() end
    end
end

-------------------------------------------------------------------------------
--  Strip: one line in the module header, in the description's place,
--  placed by EllesmereUI.SetCompareStrip (Panel): "Comparing", a pill per profile
--  (a dot on the one the page shows, B while peeking), Only differences,
--  Hold to Peek and Close. A "Preview: <profile>" hint sits at
--  the top right of the content header when the page has one.
-------------------------------------------------------------------------------
local STRIP_H, STRIP_BOX_H, NAME_MAX_W = 40, 40, 170
local banner, bannerText, previewHint
local Ghosts = {}   -- Unlock Mode ghosts, filled in EUI_Profiles_Compare_Map.lua

-- The house button (MakeStyledButton, the look of the page buttons).
local function BannerButton(parent, w, text, onClick)
    local btn = CreateFrame("Button", nil, parent)
    PP.Size(btn, w, 28)
    btn:SetFrameLevel(parent:GetFrameLevel() + 2)
    local _, brd, lbl = EllesmereUI.MakeStyledButton(btn, text, 13, EllesmereUI.WB_COLOURS, onClick)
    btn._brd, btn._lbl = brd, lbl
    return btn
end

-- A Hold to Peek button glows in the compare colour while held (outline and
-- label); release puts back its hover or rest look. btn._brd/_lbl from
-- MakeStyledButton.
local function PeekGlow(btn, on)
    if not (btn._brd and btn._lbl) then return end
    if not btn._glowHooked then
        btn._glowHooked = true
        local function Keep(self) if self._held then PeekGlow(self, true) end end
        btn:HookScript("OnEnter", Keep)
        btn:HookScript("OnLeave", Keep)
    end
    btn._held = on
    if on then
        btn._brd:SetColor(CMP_R, CMP_G, CMP_B, 1)
        btn._lbl:SetTextColor(CMP_R, CMP_G, CMP_B, 1)
        return
    end
    local c, o = EllesmereUI.WB_COLOURS, btn:IsMouseOver() and 4 or 0
    btn._brd:SetColor(c[9 + o], c[10 + o], c[11 + o], c[12 + o])
    btn._lbl:SetTextColor(c[17 + o], c[18 + o], c[19 + o], c[20 + o])
end

-- Only differences: a row (an options-page member) stays while one of its
-- slots carries a shown mark (EllesmereUI.SetInlineRowFilter, Panel), a
-- checkbox grid's row while one of its cells does. _cmpKeep: a page's own
-- selector among its rows, always there.
local function RowShowsDiff(member)
    if rawget(member, "_cmpKeep") then Take.keepH = member:GetHeight(); return true end
    for _, r in ipairs({ member, member._leftRegion or false, member._midRegion or false,
                         member._rightRegion or false }) do
        local m = r and r._euiCmpMark
        if m and m:IsShown() then return true end
    end
    for _, c in ipairs({ member:GetChildren() }) do
        local m = rawget(c, "_cmpCell") and c._euiCmpMark
        if m and m:IsShown() then return true end
    end
    return false
end

-- Modules whose options file registers a panel preview repaint
-- (EllesmereUI._comparePreview[folder]): a peek shows B there too. The hint
-- never claims B for a preview that keeps A: a module may name the pages
-- whose preview follows (EllesmereUI._comparePreviewPages[folder]).
local function PreviewRepaint(module)
    local t = EllesmereUI._comparePreview
    local fn = t and module and t[module]
    local only = fn and EllesmereUI._comparePreviewPages
    only = only and only[module]
    if only and not only[EllesmereUI:GetActivePage()] then return nil end
    return fn or nil
end

-- A note in the look of the strip's profile names: a 2px stroke left of the
-- text, no fill. n:SetTextWidth(w) sizes it round its text.
function Take.StrokeNote(parent, size)
    local n = CreateFrame("Frame", nil, parent)
    PP.Height(n, 18)
    local stroke = n:CreateTexture(nil, "OVERLAY")
    PP.Point(stroke, "TOPLEFT", n, "TOPLEFT", 0, 0)
    PP.Point(stroke, "BOTTOMLEFT", n, "BOTTOMLEFT", 0, 0)
    PP.Width(stroke, 2)
    stroke:SetColorTexture(CMP_R, CMP_G, CMP_B, 1)
    n._stroke = stroke
    n._text = EllesmereUI.MakeFont(n, size or 12, nil, CMP_R, CMP_G, CMP_B, 1)
    n._text:SetPoint("LEFT", n, "LEFT", 8, 0)
    n._text:SetWordWrap(false)
    n._text:SetJustifyH("LEFT")
    function n:SetTextWidth(w) PP.Width(self, math.ceil(w) + 8) end
    return n
end

local function UpdatePreviewHint()
    if not previewHint then return end
    local hdr = EllesmereUI._contentHeader
    if not (S.active and hdr and hdr:IsShown() and hdr:GetHeight() > 2) then
        previewHint:Hide()
        return
    end
    local onB = S.peeking and PreviewRepaint(EllesmereUI:GetActiveModule()) and true
    previewHint._name = onB and S.bName or S.aName or "?"
    -- as in the strip: A's name white on the accent, B's in the compare colour
    local r, g, b = AccentRGB()
    if onB then r, g, b = CMP_R, CMP_G, CMP_B end
    previewHint._stroke:SetColorTexture(r, g, b, 1)
    local hex = onB and string.format("%02x%02x%02x", r * 255 + 0.5, g * 255 + 0.5, b * 255 + 0.5) or "ffffff"
    previewHint._text:SetWidth(0)
    previewHint._text:SetText(EllesmereUI.Lf("Preview: %1$s", "|cff" .. hex .. previewHint._name:gsub("|", "||") .. "|r"))
    local w = math.min(math.ceil(previewHint._text:GetUnboundedStringWidth() or 0), NAME_MAX_W + 50)
    previewHint._text:SetWidth(w)
    previewHint:SetTextWidth(w)
    previewHint:ClearAllPoints()
    previewHint:SetPoint("TOPRIGHT", hdr, "TOPRIGHT", -12, -8)
    previewHint:SetFrameLevel(hdr:GetFrameLevel() + 40)
    previewHint:Show()
end

-- A profile's name in the strip: a 2px stroke left of it (A in the accent,
-- B in the compare colour, B's text too), cut to NAME_MAX_W, or shorter when
-- the strip has no room (FitBox; full name in the tooltip); the profile the page does not show is dimmed.
local function SetProfilePill(p, name, shown)
    p._name = name or "?"
    p._text:SetWidth(0)
    p._text:SetText(p._name)
    local w = math.min(p._text:GetStringWidth() or 0, NAME_MAX_W)
    p._textW = w
    p._text:SetWidth(w)
    PP.Width(p, w + 8)
    p._shown = shown and true or nil
    local r, g, b = AccentRGB()
    p._stroke:SetColorTexture(p._isB and CMP_R or r, p._isB and CMP_G or g, p._isB and CMP_B or b, 1)
    if p._isB then p._text:SetTextColor(CMP_R, CMP_G, CMP_B, 1)
    else p._text:SetTextColor(1, 1, 1, 1) end
    p:SetAlpha(shown and 1 or 0.55)
end

local function UpdateShows()
    if not banner then return end
    -- a preview shows B's, but for A's own custom manager
    local pv = Take.Pv
    local onB = S.peeking or pv and (not pv.mgr or pv.mgr.isB) or false
    SetProfilePill(banner._pillA, S.aName, not onB)
    SetProfilePill(banner._pillB, S.bName, onB)
    if banner.FitBox then banner.FitBox() end
    UpdatePreviewHint()
    if I.TourSync then I.TourSync() end
end

-- Only differences: a switch in the house toggle's size (a pill track with a
-- round knob, in the compare colour while on) and its label; the whole width
-- clicks. Not BuildToggleControl: that one reports a setting write and an
-- undo step, and this writes no setting.
local function BannerToggle(parent, text)
    local btn = CreateFrame("Button", nil, parent)
    PP.Height(btn, 32)
    local track = EllesmereUI.MakePill(btn, 20)
    track:SetPillWidth(40)
    track:SetPoint("LEFT", btn, "LEFT", 0, 0)
    local knob = EllesmereUI.MakePill(track._top, 16)
    btn._track, btn._knob = track, knob
    local lbl = EllesmereUI.MakeFont(btn, 13, nil, 1, 1, 1, 0.9)
    lbl:SetPoint("LEFT", track, "RIGHT", 8, 0)
    lbl:SetText(text)
    PP.Width(btn, 40 + 8 + (lbl:GetStringWidth() or 100) + 2)
    btn:SetScript("OnEnter", function() lbl:SetTextColor(1, 1, 1, 1) end)
    btn:SetScript("OnLeave", function() lbl:SetTextColor(1, 1, 1, 0.9) end)
    return btn
end

-- A page that draws its own layout (config.noSearchPages: the manager pages):
-- the row filter does not reach it, so Only differences is locked there.
function Take.FilterIdle()
    local tb = EllesmereUI._tabBar
    return tb and tb._searchOff and true or false
end

local function UpdateOnlyButton()
    local btn = banner and banner._only
    if not btn then return end
    local idle = Take.FilterIdle()
    local on = S.onlyDiff and not idle
    btn:SetAlpha(idle and 0.38 or 1)
    if on then
        btn._track:SetFill(CMP_R, CMP_G, CMP_B, 0.55)
        btn._knob:SetFill(1, 1, 1, 1)
    else
        btn._track:SetFill(0.2, 0.2, 0.22, 1)
        btn._knob:SetFill(0.67, 0.67, 0.67, 1)
    end
    btn._knob:ClearAllPoints()
    PP.Point(btn._knob, "LEFT", btn._track, "LEFT", on and 22 or 2, 0)
end

-- left-aligned; textFn's second value is the footer (smaller, dimmer)
local function HoverTip(f, textFn)
    f:EnableMouse(true)
    if f.SetMouseClickEnabled then f:SetMouseClickEnabled(false) end
    f:SetScript("OnEnter", function(self)
        if not EllesmereUI.ShowWidgetTooltip then return end
        local text, foot = textFn()
        EllesmereUI.ShowWidgetTooltip(self, text, { justify = "LEFT", footer = foot })
    end)
    f:SetScript("OnLeave", function()
        if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
    end)
end

local function ProfilePill(parent, isB)
    local p = CreateFrame("Frame", nil, parent)
    PP.Height(p, 18)
    p._isB = isB
    local stroke = p:CreateTexture(nil, "OVERLAY")
    PP.Point(stroke, "TOPLEFT", p, "TOPLEFT", 0, 0)
    PP.Point(stroke, "BOTTOMLEFT", p, "BOTTOMLEFT", 0, 0)
    PP.Width(stroke, 2)
    p._stroke = stroke
    local fs = EllesmereUI.MakeFont(p, 13, nil, 1, 1, 1, 1)
    fs:SetWordWrap(false)
    fs:SetJustifyH("LEFT")
    fs:SetPoint("LEFT", p, "LEFT", 8, 0)
    p._text = fs
    HoverTip(p, function() return p._name or "" end)
    return p
end

local function EnsureBanner()
    if banner then return banner end
    banner = CreateFrame("Frame", nil, EllesmereUI._panelBody or UIParent)
    banner:SetSize(800, STRIP_H)
    -- The box starts near the header's left edge and ends before the notch
    -- in the header art's line (measured in game: at about 905 of 1005).
    local LEFT, RIGHT = 12, 105
    local box = CreateFrame("Frame", nil, banner)
    PP.Point(box, "TOPLEFT", banner, "TOPLEFT", LEFT, 0)
    PP.Height(box, STRIP_BOX_H)
    -- One row, every control after the last; the box is only as wide as its
    -- content and ends before the header art's notch at the latest (FitBox).
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.06, 0.065, 0.92)
    EllesmereUI.MakeRoundedBorder(box, CMP_R, CMP_G, CMP_B, 0.55, bg)
    banner._box = box
    bannerText = EllesmereUI.MakeFont(box, 14, nil, CMP_R, CMP_G, CMP_B, 1)
    bannerText:SetPoint("LEFT", box, "LEFT", 14, 0)
    bannerText:SetText(EllesmereUI.L("Comparing"))
    HoverTip(box, function()
        return EllesmereUI.Lf("Comparing '%1$s' with '%2$s'", S.aName or "?", S.bName or "?"),
            EllesmereUI.L("Hover a marked setting to see and import values. Positions are listed at Unlock Mode in the sidebar.")
                .. "\n" .. EllesmereUI.L("Closing this window ends the comparison.")
    end)
    local pillA = ProfilePill(box, false)
    pillA:SetPoint("LEFT", bannerText, "RIGHT", 12, 0)
    local vs = EllesmereUI.MakeFont(box, 13, nil, 1, 1, 1, 0.45)
    vs:SetPoint("LEFT", pillA, "RIGHT", 10, 0)
    vs:SetText(EllesmereUI.L("with"))
    local pillB = ProfilePill(box, true)
    pillB:SetPoint("LEFT", vs, "RIGHT", 10, 0)
    banner._pillA, banner._pillB = pillA, pillB

    local close = BannerButton(box, 90, EllesmereUI.L("Close"), function() I.End() end)
    banner._close = close

    -- Press and hold: the page shows B while the button is down. Every
    -- release path (mouse up anywhere, the banner hiding) shows A again.
    local peek = BannerButton(box, 120, EllesmereUI.L("Hold to Peek"))
    peek:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        if Take.Pv then return end   -- the page shows B already
        PeekGlow(peek, true)
        I.StartPeek()
    end)
    peek:SetScript("OnMouseUp", function(_, button)
        if button ~= "LeftButton" then return end   -- another one, clicked while this is held
        PeekGlow(peek, false)
        I.StopPeek()
    end)
    peek:SetScript("OnHide", function() PeekGlow(peek, false); I.StopPeek() end)
    peek:HookScript("OnEnter", function(self)
        if EllesmereUI.ShowWidgetTooltip then
            EllesmereUI.ShowWidgetTooltip(self, Take.Pv and EllesmereUI.L("Not available during a preview. Click Back first.")
                or EllesmereUI.L("Shows the other profile's values on this page while held."),
                { justify = "LEFT", footer = not Take.Pv and EllesmereUI.L("Nothing is changed.") or nil })
        end
    end)
    peek:HookScript("OnLeave", function()
        if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
    end)
    banner._peek = peek

    -- Import B's values on this page (Take.OpenDialog): icon, text and the
    -- page's difference count; dimmed at 0.
    local function Empty()
        return S.passDone and (S.pageCount or 0) == 0 and not (Take.HasList and Take.HasList())
    end
    local take = BannerButton(box, 32, EllesmereUI.L("Import"), function() if not Empty() then Take.OpenDialog() end end)
    local ico = take:CreateTexture(nil, "OVERLAY")
    PP.Size(ico, 16, 16)
    PP.Point(ico, "LEFT", take, "LEFT", 9, 0)
    take._lbl:ClearAllPoints()
    take._lbl:SetPoint("LEFT", ico, "RIGHT", 5, 0)
    local function Tint(hover)
        ico:SetVertexColor(1, 1, 1, hover and 1 or 0.9)
        if take._brd then
            local c, o = EllesmereUI.WB_COLOURS, hover and 4 or 0
            take._brd:SetColor(1, 1, 1, math.max(c and c[12 + o] or 0, 0.4))
        end
    end
    -- the page's count after the text, inside the button (UpdateBanner
    -- widens it): no room above the strip, no shape to centre a number in
    take._n = EllesmereUI.MakeFont(take, 12, nil, CMP_R, CMP_G, CMP_B, 1)
    take._n:SetPoint("LEFT", take._lbl, "RIGHT", 6, 0)
    take._n:Hide()
    take._ico = ico
    take:HookScript("OnEnter", function() Tint(true) end)
    take:HookScript("OnLeave", function() Tint(false) end)
    -- the Profiles page's import icon: eui-download.png is drawn at 25 % alpha
    ico:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\import.png")
    Tint(false)
    PP.Point(take, "LEFT", peek, "RIGHT", 8, 0)
    take:HookScript("OnEnter", function(self)
        if EllesmereUI.ShowWidgetTooltip then
            local why = Take.Why and Take.Why() or Empty() and EllesmereUI.L("Nothing to import on this page") or nil
            EllesmereUI.ShowWidgetTooltip(self, why or EllesmereUI.Lf("Import values from '%1$s'...", S.bName or "?"),
                { justify = "LEFT", footer = not why and Take.HasList and Take.HasList()
                    and EllesmereUI.L("Includes this bar's spells and their order") or nil })
        end
    end)
    take:HookScript("OnLeave", function()
        if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
    end)
    banner._take = take

    local only = BannerToggle(box, EllesmereUI.L("Only differences"))
    PP.Point(only, "LEFT", pillB, "RIGHT", 18, 0)
    PP.Point(peek, "LEFT", only, "RIGHT", 16, 0)
    only:SetScript("OnClick", function()
        if Take.FilterIdle() then return end
        S.onlyDiff = not S.onlyDiff
        UpdateOnlyButton()
        S.filterPending = true
        I.RequestWalk()
    end)
    only:HookScript("OnEnter", function(self)
        if EllesmereUI.ShowWidgetTooltip then
            EllesmereUI.ShowWidgetTooltip(self, Take.FilterIdle() and EllesmereUI.L("Not available on this page")
                or EllesmereUI.L("Hides every row that is the same in both profiles."), { justify = "LEFT" })
        end
    end)
    only:HookScript("OnLeave", function()
        if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
    end)
    banner._only = only
    UpdateOnlyButton()

    -- Close follows the last shown control; the box ends 9 px after it. Past
    -- its room (or with the only-in-B hint past the window's edge) the names
    -- give way, the longer one first, down to 60 px each.
    function banner.FitBox()
        local shown = peek:IsShown()
        close:ClearAllPoints()
        local tShown = shown and take:IsShown()
        if shown then PP.Point(close, "LEFT", tShown and take or peek, "RIGHT", 8, 0)
        else PP.Point(close, "LEFT", pillB, "RIGHT", 18, 0) end
        local function W(f) return f:GetWidth() or 0 end
        local w = 14 + (bannerText:GetStringWidth() or 0) + 12 + W(pillA) + 10
            + (vs:GetStringWidth() or 0) + 10 + W(pillB) + 18 + W(close) + 9
        if shown then w = w + W(only) + 16 + W(peek) + 8 end
        if tShown then w = w + W(take) + 8 end
        local a, b = pillA._textW or 0, pillB._textW or 0
        w = w - W(pillA) - W(pillB) + a + b + 16
        local hint = banner._onlyBHint
        local over = math.ceil(w) + LEFT + RIGHT - W(banner)
        if hint and hint:IsShown() then over = math.max(over, over - RIGHT + 10 + W(hint) + 12) end
        if over > 0 then
            local room = math.max(a + b - over, 0)
            local cap = math.max(60, math.floor(math.max(room / 2, room - math.min(a, b))))
            w = w - a - b
            a, b = math.min(a, cap), math.min(b, cap)
            w = w + a + b
        end
        pillA._text:SetWidth(a); PP.Width(pillA, a + 8)
        pillB._text:SetWidth(b); PP.Width(pillB, b + 8)
        box:SetWidth(math.ceil(w))
    end

    previewHint = Take.StrokeNote(banner)
    previewHint._text:SetTextColor(1, 1, 1, 0.55)
    HoverTip(previewHint, function()
        return EllesmereUI.Lf("The preview shows '%1$s'.", previewHint._name or "?")
    end)
    -- A page whose selector lists nothing in A: B's entries (names in the tip).
    local obh = Take.StrokeNote(banner)
    obh:SetPoint("LEFT", box, "RIGHT", 10, 0)
    HoverTip(obh, function() return obh._tip, obh._tipFoot end)
    obh:Hide()
    banner._onlyBHint = obh
    previewHint:Hide()
    banner:Hide()
    return banner
end

-- Unlock Mode anchors that differ, by name (the Unlock Mode row's tooltip).
local function AnchorNames(raw)
    local names, seen = {}, {}
    local pat = "^_EUIGlobal" .. FS .. "unlockLayout" .. PS .. "anchors" .. PS .. "([^" .. PS .. "]+)"
    for fkey in pairs(raw or {}) do
        local n = fkey:match(pat)
        if n and not seen[n] then seen[n] = true; names[#names + 1] = n end
    end
    table.sort(names)
    return names
end

-- The strip shows no counts (sidebar, tabs and badges carry them); excluded
-- pages drop Hold to Peek and Only differences.
local function UpdateBanner(excluded)
    if not banner then return end
    UpdateShows()
    if banner._peek then banner._peek:SetShown(not excluded) end
    local note = banner._takeNote
    if note and note:IsShown() and note._page ~= EllesmereUI:GetActivePage() then note:Hide() end
    if banner._only then banner._only:SetShown(not excluded); UpdateOnlyButton() end
    if banner._take then
        local take, n = banner._take, S.pageCount or 0
        take:SetShown(not excluded and not ROOT_MODULES[EllesmereUI:GetActiveModule() or ""])
        take:SetAlpha(n > 0 and 1 or 0.45)
        take._n:SetText(n > 99 and "99+" or tostring(n))
        take._n:SetShown(n > 0)
        PP.Width(take, math.ceil(9 + 16 + 5 + (take._lbl:GetUnboundedStringWidth() or 0)
            + (n > 0 and 6 + (take._n:GetUnboundedStringWidth() or 0) or 0) + 9))
    end
    local h = banner._onlyBHint
    local module, page = EllesmereUI:GetActiveModule(), EllesmereUI:GetActivePage()
    local r = h and not excluded and S.rows[module or ""] and S.rows[module][page or ""]
    r = r and r.emptyA and r or nil
    if r then
        local names = {}
        for i, e in ipairs(r.onlyB) do
            if i > 12 then names[i] = EllesmereUI.Lf("and %1$d more", #r.onlyB - 12); break end
            names[i] = e.text
        end
        h._tip = Take.OnlyTag(true, true) .. "\n" .. table.concat(names, "\n")
        h._tipFoot = #r.onlyB == 1 and EllesmereUI.L("1 entry") or EllesmereUI.Lf("%1$d entries", #r.onlyB)
        h._text:SetText(EllesmereUI.Lf("%1$d only in '%2$s'", #r.onlyB, ShortName(S.bName)))
        h._text:SetTextColor(CMP_R, CMP_G, CMP_B, 1)
    elseif h then
        -- Beside a page that is not compared (the start is on one): what to do
        -- next. Two equal profiles say so on every page.
        local rest = S.passDone and S.same and S.unshown
        local text = rest and EllesmereUI.L("No differences to show, but some saved values differ.")
            or S.passDone and S.same and EllesmereUI.L("No differences found")
            or excluded and (S.passDone and EllesmereUI.L("Open a module on the left: the numbers show where the profiles differ.")
                or EllesmereUI.L("Counting differences...")) or nil
        h._tip, h._tipFoot = rest and EllesmereUI.Lf("They differ in: %1$s", table.concat(rest, ", "))
            or EllesmereUI.L("Closing this window ends the comparison."), nil
        h._text:SetText(text or "")
        h._text:SetTextColor(S.passDone and CMP_R or 1, S.passDone and CMP_G or 1, S.passDone and CMP_B or 1, S.passDone and 1 or 0.55)
        r = text
    end
    if h then
        h:SetTextWidth(h._text:GetUnboundedStringWidth() or 0)
        h:SetShown(r and true or false)
    end
    if banner.FitBox then banner.FitBox() end   -- after the hint: it takes room
end

function I.Strip() return banner, previewHint end
I.AccentRGB, I.AnchorNames, I.ClearStrikes = AccentRGB, AnchorNames, ClearStrikes
I.EnsureBanner, I.FrameText, I.Ghosts = EnsureBanner, FrameText, Ghosts
I.HideCard, I.HideMark, I.HoverTip, I.marked = HideCard, HideMark, HoverTip, marked
I.NAME_MAX_W, I.PreviewRepaint, I.ProfilePill = NAME_MAX_W, PreviewRepaint, ProfilePill
I.RowShowsDiff, I.ShortName, I.ShowCard = RowShowsDiff, ShortName, ShowCard
I.ShowMark, I.Strike, I.StrikeSlot, I.STRIP_H = ShowMark, Strike, StrikeSlot, STRIP_H
I.Take, I.UpdateBanner, I.UpdateOnlyButton = Take, UpdateBanner, UpdateOnlyButton
I.UpdateShows = UpdateShows
I.broken = false
