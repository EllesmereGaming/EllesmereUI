if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- Optional row decorations use window overlays with their own viewport clips.
local _, ns = ...
local I = ns._dmInternals
if not I or I.broken then return end
I.broken = true

local EUI, PP = EllesmereUI, EllesmereUI.PP
local GetAccentRGB = I.GetAccentRGB
local cached, generation = nil, 0
local EMPTY = {}

-- The window border's color by its mode (windowBorderColorMode: unset = the
-- Custom Color, "class" = the player's class color, "accent" = the accent);
-- the alpha is always the Custom Color's.
function ns.DMWindowBorderRGB(c)
    local color = c.windowBorderColor or EMPTY
    local a = color.a or 1
    local mode = c.windowBorderColorMode
    if mode == "class" then
        local _, classFile = UnitClass("player")
        local cc = classFile and EUI.GetClassColor(classFile)
        if cc then return cc.r, cc.g, cc.b, a end
    elseif mode == "accent" then
        local r, g, b = GetAccentRGB()
        return r, g, b, a
    end
    return color.r or 0, color.g or 0, color.b or 0, a
end

-- Rounded corners on a meter row (EllesmereUI_RoundedCorners.lua; Corner
-- Radius, barCornerRadius, unset = square): the row's track, fill, icon, icon
-- border and highlight, inside its border. Called by the row's border pass
-- and its layout pass (a settings change, or a row shown again), never per
-- value. The stock looks keep square rows, and so does a drawn border that
-- follows the fill (its strips ride secret geometry). barH: the row's height
-- when the caller has it. Nothing until a radius is set.
local ROW_OPTS = {}
function ns.DMRowCorners(bar, c, barH)
    local radius = tonumber(c.barCornerRadius) or 0
    if radius <= 0 and not bar._dmRound then return end
    -- Bar Separators standing in for the border keep the rows square (owner
    -- pick 2026-11-27: as with that style and the separators off).
    local separators = c.barSeparators and ns.DMUseBarSeparators(c)
    local drawn = (c.borderSize or 0) > 0 and not separators
    local style = drawn and (c.borderTexture or "solid") or "solid"
    if radius > 0 and (ns.DMBlizz() or separators or (drawn and (c.borderFollowFill or not EUI.RoundedStyleOK(style)))) then
        radius = 0
    end
    if radius > 0 then
        -- A radius-r mask needs a row at least 2r + 1 tall.
        local cap = math.floor(((barH or bar.row:GetHeight()) - 1) / 2)
        if radius > cap then radius = cap end
    end
    if radius <= 0 then
        if bar._dmRound then
            bar._dmRound = nil
            EUI.RoundCorners(bar.row, 0)
        end
        return
    end
    ROW_OPTS.border = drawn and bar._borderFrame or nil
    ROW_OPTS.style = style
    -- A textured icon border (Glow, Shadow, ...) draws past the icon: it stays
    -- outside the body mask, which would cut it at the row's rect. A Solid one
    -- sits inside the icon and rounds with the row.
    local itex = c.customIconBorder and (c.iconBorderTexture or "solid") or "solid"
    ROW_OPTS.keep = itex ~= "solid" and bar._iconBorderFrame or nil
    EUI.RoundCorners(bar.row, radius, ROW_OPTS)
    ROW_OPTS.border, ROW_OPTS.keep = nil, nil
    bar._dmRound = true
end

-- The breakdown window's rows (W.spellPool) lay out again on every meter
-- refresh while it is open; their rounding (a full RoundCorners pass: fit and
-- walk) runs again only when an input moved: a settings pass (roundGen, bumped
-- by ns.DMInvalidateAppearance and ns.DMRowCornersRedo), the row's height, or
-- the fill's texture path (a new path can make a new fill texture). The stamps
-- live on the bar, a frame of ours (the 10.0 audit, owner 2026-12-01).
local roundGen = 0
function ns.DMRowCornersIfMoved(bar, c, barH)
    if not (c.barCornerRadius or bar._dmRound) then return end
    local path = bar.fill and bar.fill._dmTexPath
    if bar._rcGen == roundGen and bar._rcH == barH and bar._rcPath == path then return end
    bar._rcGen, bar._rcH, bar._rcPath = roundGen, barH, path
    ns.DMRowCorners(bar, c, barH)
end

-- A pass that changes what a row's rounding reads without a settings
-- invalidation (the icon border pass builds or drops a row's icon border).
function ns.DMRowCornersRedo()
    roundGen = roundGen + 1
end

function ns.DMInvalidateAppearance()
    roundGen = roundGen + 1
    if cached then cached, generation = nil, generation + 1 end
end

function ns.DMUseBarSeparators(c)
    return c.barSeparators and not c.borderFollowFill and not ns.DMBlizz()
        and (c.borderSize or 0) > 0 and EUI.GetBorderCompanion(c.borderTexture, "sepH") ~= nil
end

function ns.DMUsesRowSeparators(c)
    return ns.DMUseBarSeparators(c) or (c.iconSeparator and (c.iconStyle or "spec") ~= "none"
        and not ns.DMBlizz() and (c.borderSize or 0) > 0 and EUI.GetBorderCompanion(c.borderTexture, "sepV") ~= nil)
end

-- Returns true when the window border moved to another level (the row
-- decorations take their level from it).
function ns.DMSetWindowBorderLayer(w, c)
    local level = w.header:GetFrameLevel() + 4
    if c.windowBorderBehind then level = math.max(0, w.frame:GetFrameLevel() - 1)
    elseif ns.DMUsesRowSeparators(c) then level = w.header:GetFrameLevel() + 10 end
    if w.windowBorderTarget:GetFrameLevel() ~= level then
        w.windowBorderTarget:SetFrameLevel(level)
        if w._headerSeparator then
            w._headerSeparator:SetFrameLevel(level + 2)
            w._headerSeparator.art:SetFrameLevel(level + 3)
        end
        return true
    end
    return false
end

function ns.DMRefreshRowDecor(window)
    local c = ns.EDM.DB()
    if c.barSeparators or c.iconSeparator or c.showPlayerMarker or window._decorSync then
        ns.DMSetWindowBorderLayer(window, c)
        window.Refresh()
    end
end

function ns.DMPrepareValueGradient(window, sources, count)
    local range = window._valueGradientRange
    if not range then range = {}; window._valueGradientRange = range end
    range.count, range.low, range.high, range.key = count, nil, nil, nil
    local kind = window.curDMType
    if kind == "threat" or kind == Enum.DamageMeterType.Deaths then return end
    local perSecond = ns.EDM.DB().numberFormat == 0 and kind ~= Enum.DamageMeterType.Interrupts
        and kind ~= Enum.DamageMeterType.Dispels
    range.key = perSecond and "amountPerSecond" or "totalAmount"
    for i = 1, count do
        local value = sources[i][range.key]
        -- Secret sessions use the API's existing rank order instead of reading amounts.
        if (issecretvalue and issecretvalue(value)) or type(value) ~= "number" then
            range.low, range.high = nil, nil
            return
        end
        range.low = range.low and math.min(range.low, value) or value
        range.high = range.high and math.max(range.high, value) or value
    end
end

function ns.DMPaintValueGradient(bar, window, src, index)
    local t
    if window.curDMType == "threat" then
        local value = src.threatScaled
        t = not (issecretvalue and issecretvalue(value)) and type(value) == "number" and value / 100 or 0
    else
        local range = window._valueGradientRange
        t = range.count > 1 and (index - 1) / (range.count - 1) or 0
        local value = range.key and src[range.key]
        if range.low and not (issecretvalue and issecretvalue(value)) and type(value) == "number" then
            t = range.high > range.low and (range.high - value) / (range.high - range.low) or 0
        end
    end
    t = math.max(0, math.min(1, t)) * 2
    -- Painted only when the color moves; the row's other color passes clear
    -- the memo (a full rebuild, DMPaintRowText without the gradient).
    if bar._gradT == t then return end
    bar._gradT = t
    bar.amount:SetTextColor(math.min(1, t), math.min(1, 2 - t), 0)
end

-- A row's text colors, a list row's and the pinned row's: Left Text (rank and
-- name) and Right Text (the value), `index` its rank in the list. A custom color
-- is painted when it differs from the row's own; the other modes drop that memo.
function ns.DMPaintRowText(bar, window, c, src, index)
    local classFile = src.classFilename
    if c.leftTextUseClassColor then
        bar._leftTextR = nil
        local cc = classFile and RAID_CLASS_COLORS[classFile] and EUI.GetClassColor(classFile)
        local lr, lg, lb = cc and cc.r or 1, cc and cc.g or 1, cc and cc.b or 1
        bar.label:SetTextColor(lr, lg, lb)
        bar.pos:SetTextColor(lr, lg, lb)
    else
        local tc = c.leftTextColor
        local lr, lg, lb = tc and tc.r or 1, tc and tc.g or 1, tc and tc.b or 1
        if lr ~= bar._leftTextR or lg ~= bar._leftTextG or lb ~= bar._leftTextB then
            bar._leftTextR, bar._leftTextG, bar._leftTextB = lr, lg, lb
            bar.label:SetTextColor(lr, lg, lb)
            bar.pos:SetTextColor(lr, lg, lb)
        end
    end
    if c.rightTextUseThreatGradient then
        bar._rightTextR = nil
        ns.DMPaintValueGradient(bar, window, src, index)
        return
    end
    bar._gradT = nil
    if c.rightTextUseClassColor then
        bar._rightTextR = nil
        local cc = classFile and RAID_CLASS_COLORS[classFile] and EUI.GetClassColor(classFile)
        local rr, rg, rb = cc and cc.r or 1, cc and cc.g or 1, cc and cc.b or 1
        bar.amount:SetTextColor(rr, rg, rb)
    else
        local tc = c.rightTextColor
        local rr, rg, rb = tc and tc.r or 1, tc and tc.g or 1, tc and tc.b or 1
        if rr ~= bar._rightTextR or rg ~= bar._rightTextG or rb ~= bar._rightTextB then
            bar._rightTextR, bar._rightTextG, bar._rightTextB = rr, rg, rb
            bar.amount:SetTextColor(rr, rg, rb)
        end
    end
end

local function Style(c)
    if cached and cached.cfg == c then return cached end
    local pixels = not ns.DMBlizz() and (c.borderSize or 0) > 0
        and EUI.GetBorderCompanion(c.borderTexture, "sepH") ~= nil
    cached = { cfg = c, bars = ns.DMUseBarSeparators(c),
        icons = c.iconSeparator and pixels and (c.iconStyle or "spec") ~= "none",
        marker = c.showPlayerMarker }
    return cached
end

local function NewTexture(host, sub, art)
    local tex = (art or host.art):CreateTexture(nil, "OVERLAY", nil, sub or 0)
    PP.DisablePixelSnap(tex)
    -- A rounded window masks the new texture at its next refresh (ns.DMRoundSettle).
    ns._dmRoundStale = true
    return tex
end

-- Parks a host (hidden, out of the UI-scale pass). Returns at once when it is
-- parked already: the marker-only mode parks every other row's host each refresh.
local function HideRowDecor(host)
    if host.active == false and host.shownAs == false then return end
    host.active, host.shownAs, host.placed = false, false, nil
    host:Hide()
    if host.iconHost then host.iconHost:Hide() end
    EUI.RegisterPxReapply(host, nil)
end

-- Follows the row. Re-anchors only when the scroll, the row metrics, the row
-- count, the viewport height or the pin state moved since the last placement
-- (host.placed); slot, icon and style changes clear it (ReapplyRowDecor).
local function PositionRowDecor(host)
    local w, bar = host.window, host.bar
    local visible = (host.active and bar.row:IsShown() and w.viewport:IsShown()) and true or false
    if host.shownAs ~= visible then
        host.shownAs = visible
        host:SetShown(visible)
        if host.iconHost then host.iconHost:SetShown(visible) end
    end
    if not visible then return end
    local es = host:GetEffectiveScale()
    local h, _, stride = ns._RowMetrics(host.style.cfg.barHeight or 18, host.style.cfg.barSpacing or 2, es)
    local scroll = host.slot > 0 and w.viewport:GetVerticalScroll() or 0
    local count, viewH = w.visibleCount or 0, w.viewport:GetHeight()
    local atTop = w.stickyAtTop == true
    local pinBottom = host.slot > 0 and not atTop and w.stickyPlayer.row:IsShown()
    if host.placed and host.pEs == es and host.pH == h and host.pStride == stride and host.pScroll == scroll
        and host.pCount == count and host.pViewH == viewH and host.pAtTop == atTop
        and host.pPinBottom == pinBottom then
        return false
    end
    host.placed, host.pEs, host.pH, host.pStride, host.pScroll = true, es, h, stride, scroll
    host.pCount, host.pViewH, host.pAtTop, host.pPinBottom = count, viewH, atTop, pinBottom
    local joinBottom = host.style.icons and pinBottom
        and host.slot == math.ceil((scroll + viewH) / stride) or false
    local joinChanged = host.joinBottom ~= joinBottom
    host.joinBottom = joinBottom
    -- Keep the end separator when the whole list fits without scrolling.
    host.lineVisible = host.style.bars and (host.slot <= 0
        or (host.slot < count and host.slot * stride < scroll + viewH)
        or (host.slot == count and count * stride <= viewH))
    if host.line then host.line:SetShown(host.lineVisible) end
    local clip = host.slot <= 0 and w.frame or w.viewport
    host:ClearAllPoints()
    host:SetAllPoints(clip)
    host.art:ClearAllPoints()
    if host.slot <= 0 then
        host.art:SetAllPoints(bar.row)
    else
        local y = scroll - (host.slot - 1) * stride
        host.art:SetPoint("TOPLEFT", w.viewport, "TOPLEFT", 0, y)
        host.art:SetPoint("TOPRIGHT", w.viewport, "TOPRIGHT", 0, y)
        host.art:SetHeight(h)
    end
    host.fill:ClearAllPoints()
    host.fill:SetPoint("TOPLEFT", host.art, "TOPLEFT", host.iconShown and h or 0, 0)
    host.fill:SetPoint("BOTTOMRIGHT", host.art, "BOTTOMRIGHT", 0, 0)
    if host.iconHost then
        host.iconHost:ClearAllPoints()
        host.iconHost:SetPoint("TOPLEFT", clip, "TOPLEFT", 0, host.slot > 0 and w.stickyAtTop and PP.perfect / es or 0)
        -- Let the scrolling dividers reach the one-pixel rail above a bottom-pinned row.
        local bottom = pinBottom and -PP.perfect / es or 0
        host.iconHost:SetPoint("BOTTOMRIGHT", clip, "BOTTOMRIGHT", 0, bottom)
    end
    return joinChanged
end

local function PlaceRow(host)
    local c = host.style.cfg
    local row, fill = host.art, host.fill
    local es = host:GetEffectiveScale()
    local h, gap = ns._RowMetrics(c.barHeight or 18, c.barSpacing or 2, es)
    local key, step = c.borderTexture, c.borderSize or 0
    local px = EUI.BorderPx(c.borderSizePx, step, key)
    local thick = EUI.BorderCompanionThickness(key, step, px, es)
    local r, g, b, a = c.borderR or 0, c.borderG or 0, c.borderB or 0, c.borderA or 1
    if host.style.bars then
        if not host.line then host.line = NewTexture(host) end
        local tex = host.line
        local lead = PP.SnapForES(thick * 2 / EUI.GetBorderCompanion(key, "sepSize"), es)
        tex:SetTexture(EUI.GetBorderCompanion(key, "sepH"))
        tex:SetVertexColor(r, g, b, a)
        tex:ClearAllPoints()
        if host.slot == -1 then
            tex:SetTexCoord(0, 1, 0, 1)
            tex:SetPoint("TOPLEFT", row, "TOPLEFT", 0, lead)
            tex:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, lead)
        else
            local y = PP.SnapForES(-(host.slot == 0 and 0 or gap / 2) - lead, es)
            tex:SetTexCoord(0, 1, 1, 0)
            tex:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, y)
            tex:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, y)
        end
        tex:SetHeight(thick)
        tex:SetShown(host.lineVisible)
    elseif host.line then
        host.line:Hide()
    end
    if host.style.icons and host.iconShown then
        if not host.iconLine then
            -- A sibling clip escapes the scroll frame's flattened render order.
            host.iconHost = CreateFrame("Frame", nil, host.window.frame)
            host.iconHost:SetClipsChildren(true)
            host.iconHost:EnableMouse(false)
            host.iconHost:SetFrameStrata(host.strata)
            host.iconHost:SetFrameLevel(host.level + 1)
            host.iconArt = CreateFrame("Frame", nil, host.iconHost)
            host.iconArt:SetAllPoints(row)
            host.iconArt:EnableMouse(false)
            host.iconArt:SetFrameStrata(host.strata)
            host.iconArt:SetFrameLevel(host.level + 2)
            host.iconLine = NewTexture(host, 1, host.iconArt)
            -- The new clip takes the host's shown state and anchors.
            host.shownAs, host.placed = nil, nil
            PositionRowDecor(host)
        end
        local tex = host.iconLine
        EUI.PlaceBorderDividerV(tex, fill, false, false, key, step, px, es)
        local top, bottom = 0, 0
        -- Pinned rows have a separate rail; the scrolling row trims shorten their divider.
        if host.style.bars and host.slot > 0 then
            if host.slot > 1 then top = math.max(0, thick / 32 - gap / 2) end
            bottom = math.max(0, thick * 3 / 32 - gap / 2)
        end
        top = PP.SnapForES(top, es)
        if host.slot > 0 and (host.slot ~= 1 or host.pinTop) then
            top = top - PP.perfect / es
        elseif host.slot == -1 then
            top = top + PP.perfect / es
        end
        bottom = PP.SnapForES(bottom, es)
        if host.joinBottom then bottom = bottom - PP.perfect / es end
        if host.slot == 0 then bottom = bottom + PP.perfect / es end
        if top + bottom >= h then
            tex:Hide()
        else
            local lead = PP.SnapForES(thick * 2 / EUI.GetBorderCompanion(key, "sepSize"), es)
            tex:SetPoint("TOPLEFT", fill, "TOPLEFT", -lead, -top)
            tex:SetPoint("BOTTOMLEFT", fill, "BOTTOMLEFT", -lead, bottom)
        end
        tex:SetVertexColor(r, g, b, a)
    elseif host.iconLine then
        host.iconLine:Hide()
    end
    if host.own and host.style.marker then
        if not host.marker then
            host.marker = NewTexture(host, 2)
            host.marker:SetPoint("TOPLEFT", fill, "TOPLEFT")
            host.marker:SetPoint("BOTTOMLEFT", fill, "BOTTOMLEFT")
            host.marker:SetWidth(2)
            host.marker:SetColorTexture(1, 1, 1, 0.95)
        end
        host.marker:Show()
    elseif host.marker then
        host.marker:Hide()
    end
end

-- A full re-placement (a new slot, icon or style, a pin flip, a new pixel grid).
local function ReapplyRowDecor(host)
    host.placed = nil
    PositionRowDecor(host)
    PlaceRow(host)
end

local function SyncRowDecor(host, enabled)
    if not enabled then HideRowDecor(host); return end
    local pinTop = host.window.stickyAtTop == true
    if host.active and host.pinTop ~= pinTop then
        host.pinTop = pinTop
        ReapplyRowDecor(host)
    elseif PositionRowDecor(host) then PlaceRow(host) end
end

function ns.DMSyncRowDecor(w)
    local c = ns.EDM.DB()
    local enabled = c.barSeparators or c.iconSeparator or c.showPlayerMarker
    for _, bar in ipairs(w.rowPool) do
        -- A parked host has nothing to follow.
        local host = bar._decor
        if host and (host.active or not enabled) then SyncRowDecor(host, enabled) end
    end
    if w.stickyPlayer._decor then SyncRowDecor(w.stickyPlayer._decor, enabled) end
    w._decorSync = enabled or nil
end

function ns.DMApplyRowDecor(bar, window, src, slot)
    local c, host = ns.EDM.DB(), bar._decor
    if not (c.barSeparators or c.iconSeparator or c.showPlayerMarker) then
        if host then HideRowDecor(host) end
        return
    end
    local style = Style(c)
    local own = style.marker and ns._IsOwnRow(src) or false
    if not style.bars and not style.icons and not own then
        if host then HideRowDecor(host) end
        return
    end
    if not host then
        host = CreateFrame("Frame", nil, window.frame)
        host:SetClipsChildren(true)
        host:EnableMouse(false)
        host.art = CreateFrame("Frame", nil, host)
        host.art:EnableMouse(false)
        host.fill = CreateFrame("Frame", nil, host.art)
        host.fill:EnableMouse(false)
        host.bar, host.window, bar._decor = bar, window, host
    end
    -- Shared levels keep every icon divider above every bar divider, including pinned rows.
    local rowLevel = window.stickyPlayer and window.stickyPlayer.row:GetFrameLevel() or window.frame:GetFrameLevel() + 8
    local level = math.max(window.windowBorderTarget:GetFrameLevel() + 4, rowLevel + 7)
    local scale, iconShown = host:GetEffectiveScale(), bar.classIcon:IsShown()
    local strata = window.frame:GetFrameStrata()
    local pinTop = window.stickyAtTop == true
    if host:IsShown() and host.gen == generation and host.style == style and host.slot == slot
        and host.own == own and host.iconShown == iconShown and host.level == level and host.scale == scale
        and host.strata == strata and host.pinTop == pinTop then
        if PositionRowDecor(host) then PlaceRow(host) end
        return
    end
    host.gen, host.style, host.slot, host.own = generation, style, slot, own
    host.iconShown, host.level, host.scale, host.strata = iconShown, level, scale, strata
    host.pinTop = pinTop
    host.active, window._decorSync = true, true
    host:SetFrameStrata(strata)
    host:SetFrameLevel(level)
    host.art:SetFrameStrata(strata)
    host.art:SetFrameLevel(level + 1)
    if host.iconArt then
        host.iconHost:SetFrameStrata(strata)
        host.iconHost:SetFrameLevel(level + 1)
        host.iconArt:SetFrameStrata(strata)
        host.iconArt:SetFrameLevel(level + 2)
    end
    ReapplyRowDecor(host)
    EUI.RegisterPxReapply(host, (style.icons or (style.bars and c.borderSizePx)) and ReapplyRowDecor or nil)
end

local function PlaceHeader(host)
    local w, c = host.window, ns.EDM.DB()
    local es = host:GetEffectiveScale()
    local key, step = c.windowBorderTexture, c.windowBorderSize
    local px = EUI.BorderPx(c.windowBorderSizePx, step, key)
    local thick = EUI.BorderCompanionThickness(key, step, px, es)
    local lead = PP.SnapForES(thick * 2 / EUI.GetBorderCompanion(key, "sepSize"), es)
    local tex = host.line
    tex:SetTexture(EUI.GetBorderCompanion(key, "sepH"))
    tex:SetTexCoord(0, 1, 1, 0)
    tex:SetVertexColor(ns.DMWindowBorderRGB(c))
    tex:ClearAllPoints()
    tex:SetPoint("BOTTOMLEFT", w.header, "BOTTOMLEFT", 0, -lead)
    tex:SetPoint("BOTTOMRIGHT", w.header, "BOTTOMRIGHT", 0, -lead)
    tex:SetHeight(thick)
end

function ns.DMApplyHeaderSeparator(w)
    local c, host = ns.EDM.DB(), w._headerSeparator
    local enabled = c.hdrBottomSeparator and not ns.DMBlizz() and c.windowBorderIncludeHeader ~= false
        and (c.windowBorderSize or 0) > 0 and EUI.GetBorderCompanion(c.windowBorderTexture, "sepH") ~= nil
    if not enabled then
        if host then
            host:Hide()
            EUI.RegisterPxReapply(host, nil)
            if not ns.DMBlizz() then w.header._bottomBorder:SetShown((c.hdrBottomBorderSize or 0) > 0) end
        end
        return
    end
    if not host then
        host = CreateFrame("Frame", nil, w.frame)
        host:SetAllPoints(w.frame)
        host:SetClipsChildren(true)
        host:EnableMouse(false)
        host.art = CreateFrame("Frame", nil, host)
        host.art:SetAllPoints(w.header)
        host.art:EnableMouse(false)
        host.line = NewTexture(host)
        host.window, w._headerSeparator = w, host
    end
    host:SetFrameStrata(w.frame:GetFrameStrata())
    host:SetFrameLevel(w.windowBorderTarget:GetFrameLevel() + 2)
    host.art:SetFrameLevel(host:GetFrameLevel() + 1)
    w.header._bottomBorder:Hide()
    host:Show()
    PlaceHeader(host)
    EUI.RegisterPxReapply(host, c.windowBorderSizePx and PlaceHeader or nil)
end

I.broken = false
