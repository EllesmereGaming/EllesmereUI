if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_DamageMeters_Apply.lua
--
--  The ns functions that push a changed setting to every window.
--  Reads the earlier Damage Meters files through ns and ns._dmInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._dmInternals
-- EllesmereUIDamageMeters.lua or an earlier EUI_DamageMeters_*.lua file
-- failed to load.
if not I or I.broken then return end
I.broken = true

local EUI = EllesmereUI

local DB, GetHeaderH, ICON_ALPHA = I.DB, I.GetHeaderH, I.ICON_ALPHA
local _windows = I._windows
local ApplyHeaderButtonsHoverVisibility = I.ApplyHeaderButtonsHoverVisibility
local LayoutHeaderButtons, GetAccentRGB = I.LayoutHeaderButtons, I.GetAccentRGB
local PhysicalPixels, SetDMFont = I.PhysicalPixels, I.SetDMFont

-- ns exports (loop over all windows)
ns.RefreshMeter = function()
    ns.DMInvalidateAppearance()
    local cfg = DB()
    for _, w in ipairs(_windows) do
        if cfg.barSeparators or cfg.iconSeparator or w._decorSync then ns.DMSetWindowBorderLayer(w, cfg) end
        w.Refresh()
    end
end

-- Re-lay out every row after a UI scale change. The row stride is derived from
-- the frame's effective scale, so a new scale invalidates the cached row
-- anchors; busting _barCacheKey makes the next refresh re-anchor them. Rows are
-- otherwise only re-anchored on a settings change or from the in-combat ticker,
-- so out of combat the old grid would survive until the next fight. Deliberately
-- not _EDM_Apply (a full re-apply of every window): the core scale slider calls
-- this on every drag step.
ns.Rescale = function()
    ns.DMInvalidateAppearance()
    for _, w in ipairs(_windows) do
        w._barCacheKey = nil
        w.Refresh()
        if w.sourceOpen and w.RefreshBreakdown then w.RefreshBreakdown() end
    end
    if ns.ApplySpellHistory then ns.ApplySpellHistory() end
end
-- Called by the core right after PP.SetUIScale, alongside the other modules' re-apply hooks
_G._EDM_Rescale = ns.Rescale

-- Bust per-class color caches and repaint when global custom class colors change, so bars/text
-- recolor live without a /reload (color is cached keyed only on classFile, which the palette edit doesn't change).
ns.RefreshColors = function()
    for _, w in ipairs(_windows) do
        w._stickyClassCache = false; w._stickySpecCache = nil
        -- The key bust re-seeds every populated row's color memo (the full-rebuild pass).
        w._barCacheKey = nil
        w.Refresh()
    end
    -- A class colored window border, or a Gradient whose end follows the
    -- class color, takes the new class color.
    local c = DB()
    if c.windowBorderColorMode == "class"
        or (c.windowBorderGradientEnabled and c.windowBorderGradientEndMode == "class") then
        ns.ApplyWindowBorder()
    end
    if ns.RefreshBarHistoryRows then ns.RefreshBarHistoryRows() end
end
-- Exposed on the shared table so the parent addon's ApplyColorsToOUF can repaint damage meters when global custom class colors change
EllesmereUI._DM_RefreshColors = ns.RefreshColors

-- Rounded corners on a window (EllesmereUI_RoundedCorners.lua; Corner Radius,
-- windowCornerRadius, unset = square): every texture inside the window frame
-- (background, header, rows, pinned row, breakdown, home page, row
-- decorations) is masked to the window border's box, and the border is drawn
-- round on the styles that round. The stock looks keep their art, and a
-- border drawn below the header (Include Headerbar off) keeps the window
-- square. Runs on the window's settings passes; a part built later inside a
-- rounded window (home page, breakdown rows, a row decoration) flags
-- ns._dmRoundStale, and the window's next refresh masks it (DMRoundSettle).
-- Nothing until a radius is set.
local WIN_OPTS = {}
function ns.DMWindowCorners(w, cfg)
    cfg = cfg or DB()
    local radius = tonumber(cfg.windowCornerRadius) or 0
    if radius <= 0 and not w._dmWinRound then return end
    local size = tonumber(cfg.windowBorderSize) or 0
    local style = size > 0 and (cfg.windowBorderTexture or "solid") or "solid"
    if radius > 0 and (ns.DMBlizz() or (size > 0 and (cfg.windowBorderIncludeHeader == false
        or not EUI.RoundedStyleOK(style)))) then
        radius = 0
    end
    if radius <= 0 then
        if w._dmWinRound then
            w._dmWinRound = nil
            EUI.RoundCorners(w.frame, 0)
        end
        return
    end
    local target = size > 0 and w.windowBorderTarget or nil
    WIN_OPTS.border, WIN_OPTS.rect, WIN_OPTS.style = target, target, style
    -- The rows' icons sit under the header, so they meet only the window's
    -- bottom corners: an icon then holds its row's two left caps and the
    -- window's bottom-left one (a texture takes at most three masks).
    WIN_OPTS.iconCorners = 12
    EUI.RoundCorners(w.frame, radius, WIN_OPTS)
    WIN_OPTS.border, WIN_OPTS.rect = nil, nil
    w._dmWinRound = true
end

-- Masks what was built inside the rounded windows since their last pass.
function ns.DMRoundSettle()
    ns._dmRoundStale = nil
    local cfg
    for _, w in ipairs(_windows) do
        if w._dmWinRound then
            cfg = cfg or DB()
            ns.DMWindowCorners(w, cfg)
        end
    end
end

-- A Name Format change (the Left Text cog; on WoW Forever also Forever
-- Essentials). The row and pinned-row name memos are keyed on the raw name, so
-- they are dropped before the repaint; the breakdown rows and hover headers are
-- rebuilt on every refresh and show. A hidden window catches up when it shows.
ns.RefreshNames = function()
    for _, w in ipairs(_windows) do
        local pool = w.rowPool
        if pool then
            for i = 1, #pool do pool[i]._cachedSrcName = nil end
        end
        w._stickyNameCache = nil
        w.Refresh()
    end
end

ns.ApplyBorder = function()
    ns.DMInvalidateAppearance()
    for _, w in ipairs(_windows) do
        if w.rowPool then
            for _, bar in ipairs(w.rowPool) do
                if bar.ApplyBorder then bar.ApplyBorder() end
            end
        end
        if w.stickyPlayer and w.stickyPlayer.ApplyBorder then
            w.stickyPlayer.ApplyBorder()
        end
        -- A rounded window masks the row borders built just now.
        if w._dmWinRound then ns.DMWindowCorners(w) end
        ns.DMRefreshRowDecor(w)
    end
end

ns.ApplyBarBg = function()
    for _, w in ipairs(_windows) do
        if w.rowPool then
            for _, bar in ipairs(w.rowPool) do
                if bar.ApplyBg then bar.ApplyBg() end
            end
        end
        if w.stickyPlayer and w.stickyPlayer.ApplyBg then
            w.stickyPlayer.ApplyBg()
        end
    end
end

ns.ApplyBarTextOffsets = function()
    for _, w in ipairs(_windows) do
        if w.rowPool then
            for _, bar in ipairs(w.rowPool) do
                if bar.ApplyTextOffsets then bar.ApplyTextOffsets() end
            end
        end
        if w.stickyPlayer and w.stickyPlayer.ApplyTextOffsets then
            w.stickyPlayer.ApplyTextOffsets()
        end
    end
end

ns.ApplyBackground = function()
    local cfg = DB()
    local r, g, b, a = cfg.bgR or 0, cfg.bgG or 0, cfg.bgB or 0, cfg.bgAlpha or 0.75
    for _, w in ipairs(_windows) do
        if w.frame and w.frame._bg then ns.DMPaintWindowBg(w.frame._bg, r, g, b, a, true, cfg.bgTexture) end
        if w.sourceFrame and w.sourceFrame._bg then ns.DMPaintWindowBg(w.sourceFrame._bg, r, g, b, a, nil, cfg.bgTexture) end
    end
    -- Under Classic WoW UI the header tint is shaded from the window color.
    if ns.DMClassic() then ns.ApplyHeader() end
end

-- onlyIdx (optional): that window alone (the staggered login build styles
-- each new window once, instead of every window built so far again).
ns.ApplyWindowBorder = function(onlyIdx)
    ns.DMInvalidateAppearance()
    local cfg = DB()
    -- Stock-style windows carry their own frame art (the stock panel, the
    -- classic tooltip edge), no EUI border.
    local size = ns.DMBlizz() and 0 or (tonumber(cfg.windowBorderSize) or 0)
    local texture = cfg.windowBorderTexture or "solid"
    -- Exact size (nil = the legacy step path); a stock style forces size 0, no px.
    local px = size > 0 and EUI.BorderPx(cfg.windowBorderSizePx, size, texture) or nil
    -- Custom, Class Colored or Accent Colored (windowBorderColorMode, unset =
    -- Custom). An accent border, or a Gradient whose end follows the accent,
    -- follows a live accent change: the callback is registered the first time
    -- either is used, and returns at once while neither is.
    local r, g, b, a = ns.DMWindowBorderRGB(cfg)
    if not ns._dmWinAccentHooked and (cfg.windowBorderColorMode == "accent"
        or (cfg.windowBorderGradientEnabled and cfg.windowBorderGradientEndMode == "accent")) then
        ns._dmWinAccentHooked = true
        EUI.RegAccent({ type = "callback", fn = function()
            local c = DB()
            if c.windowBorderColorMode == "accent"
                or (c.windowBorderGradientEnabled and c.windowBorderGradientEndMode == "accent") then
                ns.ApplyWindowBorder()
            end
        end })
    end
    local includeHeader = cfg.windowBorderIncludeHeader ~= false
    local offsetX = texture ~= "solid" and (tonumber(cfg.windowBorderOffsetX) or 0) or 0
    local offsetY = texture ~= "solid" and (tonumber(cfg.windowBorderOffsetY) or 0) or 0
    -- The border's Gradient (windowBorderGradientEnabled / Dir / Color, off by
    -- default): from the border color to the gradient's color through the
    -- style's own painter (none for a style without one, or with no border:
    -- flat). The restyle keeps a painted gradient, and the painter repaints
    -- only when a color, the direction or the geometry changed.
    local paint = size > 0 and cfg.windowBorderGradientEnabled and EUI.GetBorderGradientPainter(texture) or nil
    local gc = cfg.windowBorderGradientColor
    local gR, gG, gB = gc and gc.r or 0.20, gc and gc.g or 0.20, gc and gc.b or 0.80
    -- Its End mode (windowBorderGradientEndMode: "class" / "accent", unset =
    -- the picked color): the player's class or accent color as the end.
    local gMode = paint and cfg.windowBorderGradientEndMode
    if gMode then gR, gG, gB = EUI.GradientEndColor(gMode, nil, nil, gR, gG, gB) end
    local gDir = cfg.windowBorderGradientDir == "VERTICAL" and "VERTICAL" or "HORIZONTAL"

    for i, w in ipairs(_windows) do
        local target = w.windowBorderTarget
        if target and w.frame and w.header and (not onlyIdx or i == onlyIdx) then
            local relayered = ns.DMSetWindowBorderLayer(w, cfg)
            target:ClearAllPoints()
            if includeHeader then
                target:SetPoint("TOPLEFT", w.frame, "TOPLEFT", -offsetX, offsetY)
            else
                target:SetPoint("TOPLEFT", w.header, "BOTTOMLEFT", -offsetX, offsetY)
            end
            target:SetPoint("BOTTOMRIGHT", w.frame, "BOTTOMRIGHT", offsetX, -offsetY)
            -- Offsets are represented by the target geometry itself, which also makes them work for the solid four-strip border implementation
            EUI.ApplyBorderStyle(target, size, r, g, b, a, texture, nil, nil, nil, nil, nil, nil, nil, px, paint)
            if paint then paint(target, r, g, b, gR, gG, gB, a, gDir) end
            if cfg.hdrBottomSeparator or w._headerSeparator then ns.DMApplyHeaderSeparator(w) end
            ns.DMWindowCorners(w, cfg)
            -- The row decorations read no window border setting but its level.
            if relayered then ns.DMRefreshRowDecor(w) end
        end
    end
    -- Border reach counts in size matching (each window's getMatchPad reads
    -- these settings): re-push a window's matches when it moved (deferred).
    if EUI.MatchPadChanged then
        for i = 1, #_windows do
            if not onlyIdx or i == onlyIdx then EUI.MatchPadChanged("EDM_Win" .. i) end
        end
    end
end

ns.ApplyHeader = function()
    local cfg = DB()
    local hc = cfg.hdrBgColor; local hR = hc and hc.r or 0x1B/255; local hG = hc and hc.g or 0x1B/255; local hB = hc and hc.b or 0x1B/255
    local hA = cfg.hdrBgAlpha or 1
    local tR, tG, tB
    if cfg.hdrTextUseAccent ~= false then tR, tG, tB = ns.DMTitleRGB()
    else local c = cfg.hdrTextColor; tR = c and c.r or 1; tG = c and c.g or 1; tB = c and c.b or 1 end
    local hdrFS = cfg.hdrFontSize or 11
    local hdrH = GetHeaderH()
    local iconSz = ns.DMHdrIconSize(cfg)
    for _, w in ipairs(_windows) do
        if w.header then
            w.header:SetHeight(hdrH)
            if w.header._hdrBg then ns.DMPaintHeaderBg(w.header._hdrBg, hR, hG, hB, hA) end
            if w.header._bottomBorder and not ns.DMClassicSeparator(w.header._bottomBorder, PhysicalPixels(1)) then
                local size = cfg.hdrBottomBorderSize or 0
                local color = cfg.hdrBottomBorderColor or {}
                w.header._bottomBorder:SetHeight(PhysicalPixels(size))
                w.header._bottomBorder:SetColorTexture(color.r or 0, color.g or 0, color.b or 0, color.a or 1)
                w.header._bottomBorder:SetShown(size > 0 and not ns.DMBlizz())
            end
        end
        if w.frame and w.frame._bg then
            w.frame._bg:ClearAllPoints()
            w.frame._bg:SetPoint("TOPLEFT", w.frame, "TOPLEFT", 0, -hdrH)
            w.frame._bg:SetPoint("BOTTOMRIGHT", w.frame, "BOTTOMRIGHT", 0, 0)
        end
        if w.titleText then
            SetDMFont(w.titleText, hdrFS)
            w.titleText:SetTextColor(tR, tG, tB, 1)
            local txOX, txOY = cfg.hdrTextOffX or 0, cfg.hdrTextOffY or 0
            w.titleText:ClearAllPoints()
            w.titleText:SetPoint("LEFT", w.header, "LEFT", 6 + txOX, txOY + ns.DMHdrLift(cfg.hdrHeight))
        end
        if w.timerText then
            SetDMFont(w.timerText, hdrFS)
        end
        LayoutHeaderButtons(w, cfg, iconSz)
        -- Close icon is 2px larger than other icons
        if w._closeIconTex then
            w._closeIconTex:ClearAllPoints()
            w._closeIconTex:SetSize(iconSz + 2, iconSz + 2)
            w._closeIconTex:SetPoint("CENTER", w.winActionBtn, "CENTER", 0, 0)
        end

        ApplyHeaderButtonsHoverVisibility(w, cfg)
        w._fitFull = nil
        if w.FitTitle then w.FitTitle() end
    end
    ns.ApplyWindowBorder()
end

ns.ApplyIconColor = function()
    local cfg = DB()
    local r, g, b
    if cfg.iconColorUseAccent then r, g, b = GetAccentRGB()
    else local c = cfg.iconColor; r = c and c.r or 1; g = c and c.g or 1; b = c and c.b or 1 end
    for _, w in ipairs(_windows) do
        for _, icon in ipairs(w.hdrIcons) do
            -- Stock-style art carries its own colors.
            if not icon._hdrArt then icon:SetVertexColor(r, g, b, ICON_ALPHA) end
        end
    end
end

ns.ApplyIconBorder = function()
    local cfg = DB()
    -- The breakdown rows round again at their next refresh (an icon border
    -- built or dropped here changes what their rounding keeps).
    ns.DMRowCornersRedo()
    for _, w in ipairs(_windows) do
        if w.rowPool then
            for _, bar in ipairs(w.rowPool) do
                if bar.ApplyIconBorder then bar.ApplyIconBorder() end
                -- A rounded row masks an icon border built just now.
                if bar._dmRound then ns.DMRowCorners(bar, cfg) end
            end
        end
        local sp = w.stickyPlayer
        if sp and sp.ApplyIconBorder then
            sp.ApplyIconBorder()
            if sp._dmRound then ns.DMRowCorners(sp, cfg) end
        end
        if w._dmWinRound then ns.DMWindowCorners(w, cfg) end
    end
end

I.broken = false
