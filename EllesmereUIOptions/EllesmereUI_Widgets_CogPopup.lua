if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_Widgets_CogPopup.lua
--  BuildCogPopup, the shared cog settings popup. Reads BuildColorSwatch, so
--  it loads after EllesmereUI_Widgets_Color.lua.
--  DEFERRED: body runs on first EllesmereUI:EnsureLoaded() call, not at load.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
EllesmereUI._deferredInits[#EllesmereUI._deferredInits + 1] = function()
-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host (a kept popup and every frame it hands out) are reset and dressed again
-- by the next build instead of made anew; elsewhere this is CreateFrame.
local CreateFrame = EllesmereUI._Pool.CreateFrame
local PoolKept, PoolOwned = EllesmereUI._Pool.Kept, EllesmereUI._Pool.Owned
-- Deferred work on a pooled frame stops once the frame was reset (dressed
-- again for another use): its generation moved on, or it waits idle.
local PoolGen, PoolIsIdle = EllesmereUI._Pool.Gen, EllesmereUI._Pool.IsIdle
local PP = EllesmereUI.PanelPP
local SolidTex = EllesmereUI.SolidTex
local MakeFont = EllesmereUI.MakeFont
local MakeDropdownArrow = EllesmereUI.MakeDropdownArrow
local EXPRESSWAY = EllesmereUI.EXPRESSWAY
local ELLESMERE_GREEN = EllesmereUI.ELLESMERE_GREEN
local BORDER_COLOR = EllesmereUI.BORDER_COLOR
local WI = EllesmereUI._widgetInternals
local PixelizeSliderCfg = WI.PixelizeSliderCfg
local ResolveDisabledTip = EllesmereUI.ResolveDisabledTip
local DDText = EllesmereUI.DDText
local BuildSliderCore = EllesmereUI.BuildSliderCore
local BuildDropdownControl = EllesmereUI.BuildDropdownControl
local BuildToggleControl = EllesmereUI.BuildToggleControl
local BuildColorSwatch = EllesmereUI.BuildColorSwatch

-- One hidden font string measures the labels of every popup (made on the first).
local measureFS
-- Every popup made while the settings panel exists closes when the panel hides:
-- ONE OnHide hook on the panel (installed with the first popup) over a weak set
-- of the popups, hidden in the order they were made.
local panelPopups = setmetatable({}, { __mode = "k" })  -- popup -> order made
local panelPopupN, panelHooked = 0, false
local hideList = {}
local function PopupOrder(a, b) return panelPopups[a] < panelPopups[b] end
local function HidePanelPopups()
    local n = 0
    for pf in pairs(panelPopups) do
        if pf:IsShown() then n = n + 1; hideList[n] = pf end
    end
    if n > 1 then table.sort(hideList, PopupOrder) end
    for i = 1, n do
        local pf = hideList[i]
        hideList[i] = nil
        if pf:IsShown() then pf:Hide() end
    end
end
-- Escape in the options window closes the newest open cog popup first.
function EllesmereUI._HideNewestPanelPopup()
    local newest, order
    for pf, o in pairs(panelPopups) do
        if pf:IsShown() and (not order or o > order) then newest, order = pf, o end
    end
    if not newest then return false end
    newest:Hide()
    return true
end

-------------------------------------------------------------------------------
--  BuildCogPopup -- reusable cog settings popup with consistent layout
--  opts = { title = "Popup Title", rows = {
--      { type="slider", label="Distance", min=-50, max=50, step=1, get=fn, set=fn },
--      { type="toggle", label="Show Health Percent", get=fn, set=fn }, } }
--  Returns: popupFrame, showFn(anchorBtn)
--  The popup frame is kept per anchor button and set of shown rows (the options
--  page pool), not per call: one anchor button opens one live popup. Two popups
--  built from separate calls and opened from the same button would share the
--  frame, the later open dressing it for its own rows.
--
--  Sections, in place of opts.rows:
--  opts.sections = { { title = "Slot", rows = { ... }, hidden = fn, stackLast = true }, ... }
--  opts.columnsFrom (2): from this many shown sections on, each shown section
--      takes a column of its own, its title (accent) on top, side by side with
--      a 1px divider between columns, opts.maxColumns (4) per band and further
--      sections in a band below. Each column measures its own labels and sizes
--      its sliders as a one-column popup does (opts.minWidth applies per column).
--  Below columnsFrom the shown sections' rows stack in one column with no
--      titles, stackLast sections after the others: the popup an opts.rows
--      popup with those rows would be.
--  A section shows while its hidden (if any) returns false and one of its rows
--  shows. Rows take every field they take in opts.rows. The popup is clamped to
--  the screen.
-------------------------------------------------------------------------------
-- The one rule for a cog row that is a plain setting: its accessor, or nil.
-- Spec Overrides capture it below, Compare Profiles on the page and in its
-- hidden build (BuildInlineCog, EllesmereUI.CompareCogChecklists). readOnly: a
-- row without a setter counts too. row.cmpAsks, row.cmpUsed, row.cmpShared: Compare's own.
local NOT_PLAIN = { button = true, reorder = true, reordercheck = true, checkdropdown = true }
function EllesmereUI._CogRowAccessor(row, readOnly)
    if row.noCapture or not row.get or not (row.set or readOnly) or NOT_PLAIN[row.type] then return nil end
    return { type = row.type, text = row.label, getValue = row.get, setValue = row.set,
        min = row.min, max = row.max, step = row.step, values = row.values, order = row.order,
        hasAlpha = row.hasAlpha, cmpAsks = row.cmpAsks, cmpUsed = row.cmpUsed, cmpShared = row.cmpShared }
end

-- fn(accessor, row) for every setting opts.captureRegion holds; a captureRows
-- entry comes with the popup row it stands for.
function EllesmereUI._EachCogCapture(rows, fn)
    for _, row in ipairs(rows) do
        for _, one in ipairs(row.captureRows and not row.noCapture and row.captureRows or { row }) do
            local acc = EllesmereUI._CogRowAccessor(one)
            if acc then fn(acc, row) end
        end
    end
end

local function BuildCogPopup(opts)
    -- Every row the popup can show: opts.rows, or the rows of every section in order.
    local allRows = opts.rows
    if opts.sections then
        allRows = {}
        for _, sec in ipairs(opts.sections) do
            for _, row in ipairs(sec.rows) do allRows[#allRows + 1] = row end
        end
    end
    -- Spec Overrides capture: a cog's settings belong to its hosting slot -- ONE setting, captured whole. When the call site passes captureRegion (the DualRow half-region the cog sits in), every row with get/set joins that slot's capture group.
    -- row.noCapture opts a single row out (same flag DualRow honors): a popup can mix capturing rows with rows that must not capture (settings stored per palette rather than under a flat key).
    -- row.captureRows: plain rows captured in place of a row the capture cannot hold (a checkbox dropdown
    -- that is a view over settings captured before as toggles: Corner Radius Sides, EllesmereUI_RoundedCorners.lua).
    if opts.captureRegion and EllesmereUI.AddCaptureAccessor and allRows then
        EllesmereUI._EachCogCapture(allRows, function(acc, row)
            -- Grouping kept so the Spec Overrides page mirrors the slot 1:1 with a real inline cog.
            acc.fromCog, acc.cogTitle = true, opts.title
            acc.cmpRow = row   -- Compare Profiles marks this popup row
            EllesmereUI.AddCaptureAccessor(opts.captureRegion, acc)
        end)
    end

    local SIDE_PAD         = 14
    local TOP_PAD          = 14
    local TITLE_H          = 11
    local TITLE_GAP        = 10
    local GAP              = 10
    local ROW_H            = 24
    local DROPDOWN_ROW_H   = 30
    local TOGGLE_ROW_H     = 28
    local INPUT_W          = 34
    local SLIDER_INPUT_GAP = 8
    local LABEL_SLIDER_GAP = 12
    local MIN_POPUP_W      = 180
    local POPUP_INPUT_A    = 0.55

    local TG_W = 32; local TG_H = 16; local KNOB_SZ = 12; local KNOB_PAD = 2

    local popupFrame, popupOwner
    -- row.hidden (a function): the row is left out while it returns true. A
    -- popup with such rows builds one frame per set of shown rows (cached, so
    -- a flip back reuses it) and swaps to the matching one when a change made
    -- inside it flips a row; a popup without them builds once, as always.
    -- A section's hidden takes part the same way.
    local dynamic = false
    if allRows then
        for _, row in ipairs(allRows) do
            if row.hidden then dynamic = true; break end
        end
    end
    if opts.sections and not dynamic then
        for _, sec in ipairs(opts.sections) do
            if sec.hidden then dynamic = true; break end
        end
    end
    local variants = dynamic and {} or nil
    local function HiddenSig()
        if not dynamic then return "" end
        local sig = ""
        if opts.sections then
            for si, sec in ipairs(opts.sections) do
                if sec.hidden and sec.hidden() then
                    sig = sig .. "s" .. si .. ","
                else
                    for ri, row in ipairs(sec.rows) do
                        if row.hidden and row.hidden() then sig = sig .. si .. "." .. ri .. "," end
                    end
                end
            end
            return sig
        end
        for i, row in ipairs(opts.rows) do
            if row.hidden and row.hidden() then sig = sig .. i .. "," end
        end
        return sig
    end
    local SwapVariant  -- set below showFn; the refresh pass calls it

    -- Spec Overrides auto-capture: cog row writes attribute to the cog's anchor button, which sits inside the host slot's region.
    -- The slot is read before the setter runs: a setter that rebuilds the page may dress that button again for another slot.
    -- The notifying setter is this popup's own, on a row of its own over the caller's (popupRows): a row table a
    -- caller keeps across builds is never wrapped again, so no earlier build's setter runs, notifies or stays alive.
    -- Made by the first CreatePopup (most cogs a page builds are never opened).
    local popupRows, popupRowsMade
    local function PopupRows()
        if popupRowsMade then return popupRows end
        popupRowsMade = true
        if not allRows then return nil end
        local function Notified(fn)
            return function(...)
                local f = popupOwner or opts.captureRegion
                local snap = EllesmereUI._SOAttribution(f)
                fn(...)
                EllesmereUI._NotifySettingWrite(f, snap)
            end
        end
        for _, row in ipairs(allRows) do
            local wrapped
            if row.set then
                wrapped = { set = Notified(row.set) }
            elseif row.type == "togglecolor" then
                -- A toggle + swatch row writes through setToggle and setColor,
                -- so the plain set wrapper above never saw it and its writes
                -- reached no Spec Overrides capture.
                wrapped = {}
                if row.setToggle then wrapped.setToggle = Notified(row.setToggle) end
                if row.setColor then wrapped.setColor = Notified(row.setColor) end
            end
            if wrapped then
                popupRows = popupRows or {}
                popupRows[row] = setmetatable(wrapped, { __index = row })
            end
        end
        return popupRows
    end

    -- anchorBtn: the button the popup opens from. The popup is kept per anchor
    -- button and set of shown rows (sig): opened again after the page rebuilt,
    -- the same frame is reset and dressed again here instead of made anew.
    -- (CreatePopup sits near Lua 5.1's 60-upvalue limit: new popup state goes
    -- into a table, not into more upvalues.)
    local function CreatePopup(sig, anchorBtn)
        local rowWidgets = {}  -- per-row refresh info
        -- The rows this frame shows (all of them without row.hidden), each with
        -- this popup's notifying setter (popupRows), and the columns they fill:
        -- col = { measure = the rows its width is measured from, title,
        -- first, last = its rows' range in rows }; colStart[i] = the column
        -- rows[i] starts. A rows popup is one column with no title.
        local rows, cols, colStart = {}, {}, {}
        local notifying = PopupRows()
        local multi = false  -- one column per shown section
        if not opts.sections then
            for _, row in ipairs(opts.rows) do
                if not (dynamic and row.hidden and row.hidden()) then
                    rows[#rows + 1] = (notifying and notifying[row]) or row
                end
            end
            cols[1] = { measure = opts.rows }
        else
            local shown = {}
            for _, sec in ipairs(opts.sections) do
                if not (sec.hidden and sec.hidden()) then
                    for _, row in ipairs(sec.rows) do
                        if not (row.hidden and row.hidden()) then shown[#shown + 1] = sec; break end
                    end
                end
            end
            multi = #shown > 0 and #shown >= (opts.columnsFrom or 2)
            if not multi then
                -- One column: stackLast sections after the others.
                local order = {}
                for _, sec in ipairs(shown) do
                    if not sec.stackLast then order[#order + 1] = sec end
                end
                for _, sec in ipairs(shown) do
                    if sec.stackLast then order[#order + 1] = sec end
                end
                shown = order
                cols[1] = { measure = {} }
            end
            for _, sec in ipairs(shown) do
                local col = cols[1]
                if multi then
                    col = { measure = sec.rows, title = sec.title, first = #rows + 1 }
                    cols[#cols + 1] = col
                    colStart[#rows + 1] = col
                else
                    for _, row in ipairs(sec.rows) do col.measure[#col.measure + 1] = row end
                end
                for _, row in ipairs(sec.rows) do
                    if not (row.hidden and row.hidden()) then
                        rows[#rows + 1] = (notifying and notifying[row]) or row
                    end
                end
                col.last = #rows
            end
        end
        if not multi then
            colStart[1] = cols[1]
            cols[1].first, cols[1].last = 1, #rows
        end
        -- Measure slider labels to find maxLblW: per column, each sizing its
        -- sliders and its width as a one-column popup does
        local tmpFS = measureFS
        if not tmpFS then
            tmpFS = UIParent:CreateFontString(nil, "OVERLAY")
            measureFS = tmpFS
        end
        tmpFS:SetFont(EXPRESSWAY or "Fonts\\FRIZQT__.TTF", 11, "")
        tmpFS:Show()
        local COG_DD_W = 130
        for _, col in ipairs(cols) do
            local maxLblW = 0
            -- Widest label + dropdown pair (a dropdown or checkbox-list row may ask
            -- for a wider control with row.ddWidth; every other row uses COG_DD_W).
            local maxDDNeed = COG_DD_W
            for _, row in ipairs(col.measure) do
                if row.type == "slider" or row.type == "input" then
                    tmpFS:SetText(EllesmereUI.L(row.label))
                    local w = tmpFS:GetStringWidth()
                    if w > maxLblW then maxLblW = w end
                elseif row.type == "dropdown" or row.type == "segmented" or row.type == "reordercheck" or row.type == "checkdropdown" then
                    tmpFS:SetText(EllesmereUI.L(row.label))
                    local w = tmpFS:GetStringWidth() + (((row.type == "dropdown" or row.type == "reordercheck" or row.type == "checkdropdown") and row.ddWidth) or COG_DD_W)
                    if w > maxDDNeed then maxDDNeed = w end
                elseif row.type == "toggle" or row.type == "colorpicker" or row.type == "multiswatch" or row.type == "button" or row.type == "togglecolor" then
                    -- A long label must not run under the right-aligned switch or swatches, or past a button's edges.
                    tmpFS:SetText(EllesmereUI.L(row.label))
                    local control = TG_W
                    if row.type == "colorpicker" then
                        control = 20
                    elseif row.type == "togglecolor" then
                        -- The swatch, and the eye beside it when the row has one.
                        control = TG_W + 28 + (row.eye and 28 or 0)
                    elseif row.type == "multiswatch" then
                        control = #(row.swatches or {}) * 28
                    elseif row.type == "button" then
                        control = 16
                    end
                    local w = tmpFS:GetStringWidth() + control
                    if w > maxDDNeed then maxDDNeed = w end
                end
            end
            if maxLblW < 10 then maxLblW = 60 end

            local SLIDER_LEFT = SIDE_PAD + maxLblW + LABEL_SLIDER_GAP
            local TARGET_W = opts.minWidth or 260
            local SLIDER_W = math.max(80, TARGET_W - SLIDER_LEFT - SLIDER_INPUT_GAP - INPUT_W - SIDE_PAD)
            local POPUP_W = math.max(opts.minWidth or MIN_POPUP_W, SLIDER_LEFT + SLIDER_W + SLIDER_INPUT_GAP + INPUT_W + SIDE_PAD)
            -- Widen for dropdown rows (label + gap + dropdown + padding)
            local ddNeeded = SIDE_PAD + maxDDNeed + LABEL_SLIDER_GAP + SIDE_PAD
            if ddNeeded > POPUP_W then POPUP_W = ddNeeded end
            if opts.minWidth and opts.minWidth > POPUP_W then POPUP_W = opts.minWidth end
            -- Stretch the track to fill a widened popup so no gap opens between the slider and its value box. Gated on minWidth so un-widened cog popups keep their original slider width.
            if opts.minWidth then
                SLIDER_W = math.max(SLIDER_W, POPUP_W - SLIDER_LEFT - SLIDER_INPUT_GAP - INPUT_W - SIDE_PAD)
            end
            -- A column also fits its title, in whole units (its divider sits on them).
            if multi then
                if col.title then
                    tmpFS:SetText(EllesmereUI.L(col.title))
                    local tw = SIDE_PAD + tmpFS:GetStringWidth() + SIDE_PAD
                    if tw > POPUP_W then POPUP_W = tw end
                end
                POPUP_W = math.ceil(POPUP_W)
            end
            col.sliderLeft, col.sliderW, col.w = SLIDER_LEFT, SLIDER_W, POPUP_W
        end
        tmpFS:Hide()
        local SLIDER_LEFT, SLIDER_W, POPUP_W = cols[1].sliderLeft, cols[1].sliderW, cols[1].w

        local function RowH(row)
            if row.type == "toggle" or row.type == "segmented" or row.type == "togglecolor" then
                return TOGGLE_ROW_H
            elseif row.type == "dropdown" or row.type == "reorder" or row.type == "reordercheck" or row.type == "checkdropdown" then
                return DROPDOWN_ROW_H
            elseif row.type == "button" then
                return ROW_H + 4
            end
            return ROW_H
        end
        -- Column titles: their height and the gap under them; the gap between bands.
        local HDR_H, HDR_GAP, BAND_GAP = 12, 6, GAP * 2
        local totalH = TOP_PAD + TITLE_H + TITLE_GAP
        local contentBottom  -- columns: the last band's bottom
        if not multi then
            cols[1].y = -totalH
            for i, row in ipairs(rows) do
                if i > 1 then totalH = totalH + GAP end
                totalH = totalH + RowH(row)
            end
        else
            -- Bands of up to opts.maxColumns columns side by side, a 1px divider
            -- between columns: a band is as tall as its tallest column, the
            -- popup as wide as its widest band.
            local perBand = math.max(1, opts.maxColumns or 4)
            local x, band = 0, nil
            POPUP_W = 0
            for ci, col in ipairs(cols) do
                local h = col.title and (HDR_H + HDR_GAP) or 0
                for i = col.first, col.last do
                    if i > col.first then h = h + GAP end
                    h = h + RowH(rows[i])
                end
                if (ci - 1) % perBand == 0 then
                    if band then totalH = totalH + band.h + BAND_GAP end
                    band = { y = -totalH, h = 0 }
                    x = 0
                else
                    x = x + 1  -- the divider
                end
                col.x, col.y, col.band = x, band.y, band
                x = x + col.w
                if x > POPUP_W then POPUP_W = x end
                if h > band.h then band.h = h end
            end
            totalH = totalH + band.h
            contentBottom = -totalH
        end
        totalH = totalH + TOP_PAD

        -- Footer (optional unlock mode link or action button)
        local FOOTER_H = 0
        if opts.footer and opts.footer.unlockKey then
            FOOTER_H = 42  -- 2 lines of small text + padding
            totalH = totalH + FOOTER_H
        elseif opts.footer and opts.footer.buttonText then
            FOOTER_H = 34  -- centered button + padding
            totalH = totalH + FOOTER_H
        end

        local pf, isNew = PoolKept(anchorBtn, "cog:" .. (sig or ""), "Frame", EllesmereUI.OverlayParent())
        pf:SetSize(POPUP_W, totalH)
        pf:SetFrameStrata(opts.frameStrata or "DIALOG"); pf:SetFrameLevel(opts.frameLevel or 200)
        pf:EnableMouse(true); pf:Hide()
        -- Spec Overrides auto-capture: edits inside this popup attribute to the slot whose cog opened it.
        pf._euiOptionsPopup = true
        -- Controller cursor: the popup blocks what is under it but is not a stop itself.
        EllesmereUI.PadHint(pf, "nodepass")

        -- Match panel scale so the popup matches scrollable-area widgets
        local ppScale = EllesmereUI.GetPopupScale() or 1
        pf:SetScale(ppScale)
        if isNew and EllesmereUI._popupFrames then
            EllesmereUI._popupFrames[#EllesmereUI._popupFrames + 1] = { popup = pf }
        end

        local bg = SolidTex(pf, "BACKGROUND", 0.077, 0.068, 0.058, opts.bgAlpha or 0.95)
        bg:SetAllPoints()
        EllesmereUI.MakeRoundedBorder(pf, BORDER_COLOR.r, BORDER_COLOR.g, BORDER_COLOR.b, 0.15, bg)

        local titleFS = MakeFont(pf, TITLE_H, "", 1, 1, 1)
        titleFS:SetAlpha(0.7)
        titleFS:SetPoint("TOP", pf, "TOP", 0, -TOP_PAD)
        titleFS:SetText(EllesmereUI.L(opts.title or ""))

        -- A sections popup can be wide: it stays on screen.
        if opts.sections then pf:SetClampedToScreen(true) end
        -- The frame each column's rows anchor to: the popup itself for one
        -- column; per column, a frame whose top-left sits at the column's
        -- origin on the popup's top edge, with the dividers between columns
        -- (and across the popup between bands).
        if multi then
            local prevBand
            for _, col in ipairs(cols) do
                local a = CreateFrame("Frame", nil, pf)
                a:SetPoint("TOPLEFT", pf, "TOPLEFT", col.x, 0)
                a:SetSize(col.w, totalH)
                col.anchor = a
                if prevBand then
                    local div = SolidTex(pf, "BORDER", BORDER_COLOR.r, BORDER_COLOR.g, BORDER_COLOR.b, 0.15)
                    PP.DisablePixelSnap(div)
                    if col.band == prevBand then
                        PP.Point(div, "TOPLEFT", pf, "TOPLEFT", col.x - 1, col.y)
                        PP.Size(div, 1, col.band.h)
                    else
                        PP.Point(div, "TOPLEFT", pf, "TOPLEFT", 1, col.y + BAND_GAP / 2)
                        PP.Size(div, POPUP_W - 2, 1)
                    end
                end
                prevBand = col.band
            end
        else
            cols[1].anchor = pf
        end

        local curY = -(TOP_PAD + TITLE_H + TITLE_GAP)
        -- The column the rows below are built in: its frame and width.
        local ca, COL_W = pf, POPUP_W
        -- A dropdown-height row's disabled overlay (row.disabled set): dims the row,
        -- blocks it and explains the lock; the refresh shows it while disabled.
        local function RowDisabledOverlay(row, y)
            if not row.disabled then return nil end
            local dis = CreateFrame("Frame", nil, pf)
            dis:SetPoint("TOPLEFT", ca, "TOPLEFT", 1, y)
            dis:SetPoint("TOPRIGHT", ca, "TOPRIGHT", -1, y)
            dis:SetHeight(DROPDOWN_ROW_H)
            dis:SetFrameLevel(pf:GetFrameLevel() + 10)
            dis:EnableMouse(true)
            local disTex = SolidTex(dis, "OVERLAY", 0.077, 0.068, 0.058, 0.70)
            disTex:SetAllPoints()
            dis:SetScript("OnEnter", function(self)
                local tip = ResolveDisabledTip(row)
                if tip and EllesmereUI.ShowWidgetTooltip then
                    EllesmereUI.ShowWidgetTooltip(self, tip)
                end
            end)
            dis:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
            return dis
        end
        -- Compare Profiles: per row a tint and bar, shown by the refresh
        -- while the row's setting differs (EllesmereUI.CompareCogRows)
        local cmpBands = {}
        pf._cmpBands = cmpBands
        for i, row in ipairs(rows) do
            local col = colStart[i]
            if col then
                -- A column's first row: the column's frame, widths, top and title.
                ca, COL_W, SLIDER_LEFT, SLIDER_W, curY = col.anchor, col.w, col.sliderLeft, col.sliderW, col.y
                if col.title then
                    local hdr = MakeFont(pf, 11, nil, ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b)
                    hdr:SetText(EllesmereUI.L(col.title))
                    hdr:SetPoint("TOPLEFT", ca, "TOPLEFT", SIDE_PAD, curY)
                    EllesmereUI.RegAccent({ type = "callback", obj = hdr, fn = function(r, g, b) hdr:SetTextColor(r, g, b) end })
                    curY = curY - HDR_H - HDR_GAP
                end
            elseif i > 1 then curY = curY - GAP end
            local rowTop = curY

            if row.type == "slider" then
                local srow = PixelizeSliderCfg(row)
                local lbl = MakeFont(pf, 11, nil, 1, 1, 1); lbl:SetAlpha(0.6)
                lbl:SetText(EllesmereUI.L(row.label))
                lbl:SetPoint("LEFT", ca, "TOPLEFT", SIDE_PAD, curY - ROW_H / 2 - 1)

                if row.tooltip then
                    local hitFrame = CreateFrame("Frame", nil, pf)
                    hitFrame:SetPoint("TOPLEFT", lbl, "TOPLEFT", -2, 2)
                    hitFrame:SetPoint("BOTTOMRIGHT", lbl, "BOTTOMRIGHT", 2, -2)
                    hitFrame:SetFrameLevel(pf:GetFrameLevel() + 3)
                    hitFrame:EnableMouse(true)
                    hitFrame:SetScript("OnEnter", function()
                        EllesmereUI.ShowWidgetTooltip(lbl, row.tooltip)
                    end)
                    hitFrame:SetScript("OnLeave", function()
                        EllesmereUI.HideWidgetTooltip()
                    end)
                end

                local track, valBox, updateVisual = BuildSliderCore(pf, SLIDER_W, 4, 12, INPUT_W, ROW_H, 11, POPUP_INPUT_A,
                    srow.min, srow.max, srow.step, srow.get, srow.set, true)
                track:SetPoint("LEFT", ca, "TOPLEFT", SLIDER_LEFT, curY - ROW_H / 2)
                valBox:ClearAllPoints()
                valBox:SetPoint("RIGHT", ca, "TOPRIGHT", -SIDE_PAD, curY - ROW_H / 2)

                local sliderDis
                if row.disabled then
                    sliderDis = CreateFrame("Frame", nil, pf)
                    sliderDis:SetPoint("TOPLEFT", ca, "TOPLEFT", 1, curY)
                    sliderDis:SetPoint("TOPRIGHT", ca, "TOPRIGHT", -1, curY)
                    sliderDis:SetHeight(ROW_H)
                    sliderDis:SetFrameLevel(pf:GetFrameLevel() + 10)
                    sliderDis:EnableMouse(true)
                    local disTex = SolidTex(sliderDis, "OVERLAY", 0.077, 0.068, 0.058, 0.70)
                    disTex:SetAllPoints()
                    sliderDis:SetScript("OnEnter", function(self)
                        local tip = ResolveDisabledTip(row)
                        if tip and EllesmereUI.ShowWidgetTooltip then
                            EllesmereUI.ShowWidgetTooltip(self, tip)
                        end
                    end)
                    sliderDis:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                end

                rowWidgets[#rowWidgets + 1] = { type = "slider", updateVisual = updateVisual, get = srow.get, disOverlay = sliderDis, disCheck = row.disabled }
                curY = curY - ROW_H

            elseif row.type == "toggle" then
                local lbl = MakeFont(pf, 11, nil, 1, 1, 1); lbl:SetAlpha(0.6)
                lbl:SetText(EllesmereUI.L(row.label))
                lbl:SetPoint("LEFT", ca, "TOPLEFT", SIDE_PAD, curY - TOGGLE_ROW_H / 2 - 1)

                if row.tooltip then
                    local hitFrame = CreateFrame("Frame", nil, pf)
                    hitFrame:SetPoint("TOPLEFT", lbl, "TOPLEFT", -2, 2)
                    hitFrame:SetPoint("BOTTOMRIGHT", lbl, "BOTTOMRIGHT", 2, -2)
                    hitFrame:SetFrameLevel(pf:GetFrameLevel() + 3)
                    hitFrame:EnableMouse(true)
                    hitFrame:SetScript("OnEnter", function()
                        EllesmereUI.ShowWidgetTooltip(lbl, row.tooltip)
                    end)
                    hitFrame:SetScript("OnLeave", function()
                        EllesmereUI.HideWidgetTooltip()
                    end)
                end

                local cogToggle, _, cogSnap = BuildToggleControl(pf, pf:GetFrameLevel() + 2, row.get, function(v) row.set(v) end, { sizeRatio = 0.8, noAnim = true })
                cogToggle:SetPoint("RIGHT", ca, "TOPRIGHT", -SIDE_PAD, curY - TOGGLE_ROW_H / 2)

                local function UpdateToggleVisual() cogSnap() end
                UpdateToggleVisual()
                cogToggle:SetScript("OnClick", function()
                    local cur = row.get()
                    local u = EllesmereUI._UndoBegin(pf, row.get, row.set, "toggle", nil, nil, row.undoDeep)
                    row.set(not cur)
                    if u then EllesmereUI._UndoEnd(u) end
                    UpdateToggleVisual()
                    if pf._refresh then pf._refresh() end
                end)

                local toggleDis
                if row.disabled then
                    toggleDis = CreateFrame("Frame", nil, pf)
                    toggleDis:SetPoint("TOPLEFT", ca, "TOPLEFT", 1, curY)
                    toggleDis:SetPoint("TOPRIGHT", ca, "TOPRIGHT", -1, curY)
                    toggleDis:SetHeight(TOGGLE_ROW_H)
                    toggleDis:SetFrameLevel(pf:GetFrameLevel() + 10)
                    toggleDis:EnableMouse(true)
                    local disTex = SolidTex(toggleDis, "OVERLAY", 0.077, 0.068, 0.058, 0.70)
                    disTex:SetAllPoints()
                    toggleDis:SetScript("OnEnter", function(self)
                        local tip = ResolveDisabledTip(row)
                        if tip and EllesmereUI.ShowWidgetTooltip then
                            EllesmereUI.ShowWidgetTooltip(self, tip)
                        end
                    end)
                    toggleDis:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                end

                rowWidgets[#rowWidgets + 1] = { type = "toggle", updateVisual = UpdateToggleVisual, disOverlay = toggleDis, disCheck = row.disabled }
                curY = curY - TOGGLE_ROW_H
            elseif row.type == 'dropdown' then
                local lbl = MakeFont(pf, 11, nil, 1, 1, 1); lbl:SetAlpha(0.6)
                lbl:SetText(EllesmereUI.L(row.label))
                lbl:SetPoint('LEFT', ca, 'TOPLEFT', SIDE_PAD, curY - DROPDOWN_ROW_H / 2 - 1)

                -- Cog-popup dropdowns render 10% smaller than the panel dropdowns.
                local DD_SCALE = 0.9
                local ddBtn, ddLbl = BuildDropdownControl(pf, row.ddWidth or COG_DD_W, pf:GetFrameLevel() + 2, row.values, row.order, row.get, function(v)
                    row.set(v)
                    if pf._refresh then pf._refresh() end
                end, row.itemDisabled)
                ddBtn:SetScale(DD_SCALE)
                ddBtn:ClearAllPoints()
                -- Offsets divided by DD_SCALE so the scaled control still lands flush-right and vertically centered: SetScale multiplies a frame's own anchor offsets by its scale.
                ddBtn:SetPoint('RIGHT', ca, 'TOPRIGHT', -SIDE_PAD / DD_SCALE, (curY - DROPDOWN_ROW_H / 2) / DD_SCALE)
                ddBtn._undoDeep = row.undoDeep
                if row.tooltip then ddBtn._ttText = row.tooltip; ddBtn._ttOpts = row.tooltipOpts end
                -- Propagate popup scale and the 10% reduction to the lazily-built menu so the open list matches the shrunk control.
                ddBtn:HookScript('OnClick', function(self)
                    if self._ddMenu then
                        if not self._ddMenu._cogScaled then
                            self._ddMenu:SetScale(ppScale * DD_SCALE)
                            self._ddMenu._cogScaled = true
                        end
                        -- Keep the menu above the cog popup: BuildDropdownMenu creates it at FULLSCREEN_DIALOG 200, which sits BEHIND a popup that is itself FULLSCREEN_DIALOG.
                        self._ddMenu:SetFrameStrata(pf:GetFrameStrata())
                        self._ddMenu:SetFrameLevel(pf:GetFrameLevel() + 30)
                    end
                end)

                -- Disabled overlay, mirroring slider/input handling
                local ddDis = RowDisabledOverlay(row, curY)

                rowWidgets[#rowWidgets + 1] = { type = 'dropdown', btn = ddBtn, lbl = ddLbl, get = row.get, values = row.values, refresh = ddBtn._ddRefresh, disOverlay = ddDis, disCheck = row.disabled }
                curY = curY - DROPDOWN_ROW_H
            elseif row.type == 'reordercheck' then
                local lbl = MakeFont(pf, 11, nil, 1, 1, 1); lbl:SetAlpha(0.6)
                lbl:SetText(EllesmereUI.L(row.label))
                lbl:SetPoint('LEFT', ca, 'TOPLEFT', SIDE_PAD, curY - DROPDOWN_ROW_H / 2 - 1)

                local items = row.items
                if type(items) == "function" then items = items() end
                local ddBtn, refresh
                ddBtn, refresh = EllesmereUI.BuildReorderCBDropdown(
                    pf, row.ddWidth or COG_DD_W, pf:GetFrameLevel() + 2, items or {},
                    row.get,
                    function(k, v, order)
                        row.set(k, v, order)
                        if pf._refresh then pf._refresh() end
                    end,
                    {
                        hint = row.hint,
                        hint2 = row.hint2,
                        grip = row.grip,
                        openOrder = row.openOrder,
                        tail = row.tail,
                        onTail = function(k)
                            if row.onTail then row.onTail(k, ddBtn) end
                        end,
                        tailSelected = row.tailSelected,
                        summaryLabel = row.summaryLabel,
                        setOrder = row.setOrder and function(keys) row.setOrder(keys) end,
                        -- The row's undo (BuildReorderCBDropdown's opts).
                        undo = row.undo, undoDeep = row.undoDeep, undoAfter = row.undoAfter,
                    })
                local DD_SCALE = 0.9
                ddBtn:SetScale(DD_SCALE)
                ddBtn:ClearAllPoints()
                ddBtn:SetPoint('RIGHT', ca, 'TOPRIGHT', -SIDE_PAD / DD_SCALE, (curY - DROPDOWN_ROW_H / 2) / DD_SCALE)
                ddBtn:HookScript('OnClick', function(self)
                    if self._ddMenu then
                        self._ddMenu:SetFrameStrata(pf:GetFrameStrata())
                        self._ddMenu:SetFrameLevel(pf:GetFrameLevel() + 30)
                    end
                end)
                local rcDis = RowDisabledOverlay(row, curY)

                rowWidgets[#rowWidgets + 1] = { type = 'reordercheck', btn = ddBtn, refresh = refresh, disOverlay = rcDis, disCheck = row.disabled }
                curY = curY - DROPDOWN_ROW_H
            elseif row.type == 'checkdropdown' then
                local lbl = MakeFont(pf, 11, nil, 1, 1, 1); lbl:SetAlpha(0.6)
                lbl:SetText(EllesmereUI.L(row.label))
                lbl:SetPoint('LEFT', ca, 'TOPLEFT', SIDE_PAD, curY - DROPDOWN_ROW_H / 2 - 1)

                local ddBtn, refresh = EllesmereUI.BuildVisOptsCBDropdown(
                    pf, row.ddWidth or COG_DD_W, pf:GetFrameLevel() + 2,
                    row.items,
                    row.get,
                    function(k, v)
                        row.set(k, v)
                        if pf._refresh then pf._refresh() end
                    end,
                    function()
                        if row.onChanged then row.onChanged() end
                        if pf._refresh then pf._refresh() end
                    end,
                    row.maxVisibleItems, row.searchable, row.closeButton, row.onMenuClosed,
                    {
                        emptyLabel = row.emptyLabel,
                        noAllLabel = row.noAllLabel,
                        countLabel = row.countLabel,
                        summaryFn  = row.summaryFn,
                        undo       = row.undo,
                        undoDeep   = row.undoDeep,
                        undoAfter  = row.undoAfter,
                    })
                local DD_SCALE = 0.9
                ddBtn:SetScale(DD_SCALE)
                ddBtn:ClearAllPoints()
                ddBtn:SetPoint('RIGHT', ca, 'TOPRIGHT', -SIDE_PAD / DD_SCALE, (curY - DROPDOWN_ROW_H / 2) / DD_SCALE)
                if row.tooltip then ddBtn._ttText = row.tooltip; ddBtn._ttOpts = row.tooltipOpts end
                ddBtn:HookScript('OnClick', function(self)
                    if self._ddMenu then
                        self._ddMenu:SetFrameStrata(pf:GetFrameStrata())
                        self._ddMenu:SetFrameLevel(pf:GetFrameLevel() + 30)
                    end
                end)
                local cbDis = RowDisabledOverlay(row, curY)

                rowWidgets[#rowWidgets + 1] = { type = 'checkdropdown', btn = ddBtn, refresh = refresh, dynamicItems = type(row.items) == "function", disOverlay = cbDis, disCheck = row.disabled }
                curY = curY - DROPDOWN_ROW_H
            elseif row.type == 'segmented' then
                local lbl = MakeFont(pf, 11, nil, 1, 1, 1); lbl:SetAlpha(0.6)
                lbl:SetText(EllesmereUI.L(row.label))
                lbl:SetPoint('LEFT', ca, 'TOPLEFT', SIDE_PAD, curY - TOGGLE_ROW_H / 2 - 1)

                local seg, _seg2, segRefresh = EllesmereUI.BuildSegmentedControl({
                    parent     = pf,
                    keys       = row.keys,
                    labels     = row.labels,
                    autoWidth  = true,
                    square     = true,
                    height     = 22,
                    getChecked = function(key) return row.get() == key end,
                    onToggle   = function(key)
                        row.set(key)
                        if pf._refresh then pf._refresh() end
                    end,
                    -- One value per row, like the cog's toggles.
                    undo       = true,
                })
                seg:ClearAllPoints()
                seg:SetPoint('RIGHT', ca, 'TOPRIGHT', -SIDE_PAD, curY - TOGGLE_ROW_H / 2)

                local segDis
                if row.disabled then
                    segDis = CreateFrame("Frame", nil, pf)
                    segDis:SetPoint("TOPLEFT", ca, "TOPLEFT", 1, curY)
                    segDis:SetPoint("TOPRIGHT", ca, "TOPRIGHT", -1, curY)
                    segDis:SetHeight(TOGGLE_ROW_H)
                    segDis:SetFrameLevel(pf:GetFrameLevel() + 10)
                    segDis:EnableMouse(true)
                    local disTex = SolidTex(segDis, "OVERLAY", 0.077, 0.068, 0.058, 0.70)
                    disTex:SetAllPoints()
                    segDis:SetScript("OnEnter", function(self)
                        local tip = ResolveDisabledTip(row)
                        if tip and EllesmereUI.ShowWidgetTooltip then
                            EllesmereUI.ShowWidgetTooltip(self, tip)
                        end
                    end)
                    segDis:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                end

                rowWidgets[#rowWidgets + 1] = { type = 'segmented', seg = seg, refresh = segRefresh, disOverlay = segDis, disCheck = row.disabled }
                curY = curY - TOGGLE_ROW_H
            elseif row.type == 'colorpicker' then
                local lbl = MakeFont(pf, 11, nil, 1, 1, 1); lbl:SetAlpha(0.6)
                lbl:SetText(EllesmereUI.L(row.label))
                lbl:SetPoint('LEFT', ca, 'TOPLEFT', SIDE_PAD, curY - ROW_H / 2 - 1)

                if row.tooltip then
                    local hitFrame = CreateFrame("Frame", nil, pf)
                    hitFrame:SetPoint("TOPLEFT", lbl, "TOPLEFT", -2, 2)
                    hitFrame:SetPoint("BOTTOMRIGHT", lbl, "BOTTOMRIGHT", 2, -2)
                    hitFrame:SetFrameLevel(pf:GetFrameLevel() + 3)
                    hitFrame:EnableMouse(true)
                    hitFrame:SetScript("OnEnter", function()
                        EllesmereUI.ShowWidgetTooltip(lbl, row.tooltip)
                    end)
                    hitFrame:SetScript("OnLeave", function()
                        EllesmereUI.HideWidgetTooltip()
                    end)
                end

                local cpSwatch, cpUpdate = BuildColorSwatch(pf, pf:GetFrameLevel() + 2,
                    function() return row.get() end,
                    function(r, g, b, a)
                        row.set(r, g, b, a)
                        if pf._refresh then pf._refresh() end
                    end,
                    row.hasAlpha, 20)
                cpSwatch:ClearAllPoints()
                cpSwatch:SetPoint('RIGHT', ca, 'TOPRIGHT', -SIDE_PAD, curY - ROW_H / 2)

                -- Disabled: blocking overlays on label + swatch (inline swatch pattern)
                local cpSwBlock, cpLblBlock
                if row.disabled then

                    cpSwBlock = CreateFrame("Frame", nil, cpSwatch)
                    cpSwBlock:SetAllPoints()
                    cpSwBlock:SetFrameLevel(cpSwatch:GetFrameLevel() + 10)
                    cpSwBlock:EnableMouse(true)
                    cpSwBlock:SetScript("OnEnter", function()
                        local tip = ResolveDisabledTip(row)
                        if tip and EllesmereUI.ShowWidgetTooltip then
                            EllesmereUI.ShowWidgetTooltip(cpSwatch, tip)
                        end
                    end)
                    cpSwBlock:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)

                    cpLblBlock = CreateFrame("Frame", nil, pf)
                    cpLblBlock:SetPoint("TOPLEFT", lbl, "TOPLEFT", -2, 2)
                    cpLblBlock:SetPoint("BOTTOMRIGHT", lbl, "BOTTOMRIGHT", 2, -2)
                    cpLblBlock:SetFrameLevel(pf:GetFrameLevel() + 10)
                    cpLblBlock:EnableMouse(true)
                    cpLblBlock:SetScript("OnEnter", function()
                        local tip = ResolveDisabledTip(row)
                        if tip and EllesmereUI.ShowWidgetTooltip then
                            EllesmereUI.ShowWidgetTooltip(lbl, tip)
                        end
                    end)
                    cpLblBlock:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                end

                rowWidgets[#rowWidgets + 1] = { type = 'colorpicker', updateSwatch = cpUpdate, swatch = cpSwatch, lbl = lbl, swBlock = cpSwBlock, lblBlock = cpLblBlock, disCheck = row.disabled }

                if row.disabled then
                    local initDis = type(row.disabled) == "function" and row.disabled() or row.disabled
                    cpSwatch:SetAlpha(initDis and 0.3 or 1)
                    -- Label dims by alpha rather than the dark row overlay the other
                    -- types use: that overlay would tint the swatch's own color.
                    lbl:SetAlpha(initDis and 0.2 or 0.6)
                    if cpSwBlock then if initDis then cpSwBlock:Show() else cpSwBlock:Hide() end end
                    if cpLblBlock then if initDis then cpLblBlock:Show() else cpLblBlock:Hide() end end
                end

                curY = curY - ROW_H
            elseif row.type == "togglecolor" then
                local lbl = MakeFont(pf, 11, nil, 1, 1, 1); lbl:SetAlpha(0.6)
                lbl:SetText(EllesmereUI.L(row.label))
                lbl:SetPoint("LEFT", ca, "TOPLEFT", SIDE_PAD, curY - TOGGLE_ROW_H / 2 - 1)

                if row.tooltip then
                    local hitFrame = CreateFrame("Frame", nil, pf)
                    hitFrame:SetPoint("TOPLEFT", lbl, "TOPLEFT", -2, 2)
                    hitFrame:SetPoint("BOTTOMRIGHT", lbl, "BOTTOMRIGHT", 2, -2)
                    hitFrame:SetFrameLevel(pf:GetFrameLevel() + 3)
                    hitFrame:EnableMouse(true)
                    hitFrame:SetScript("OnEnter", function()
                        EllesmereUI.ShowWidgetTooltip(lbl, row.tooltip)
                    end)
                    hitFrame:SetScript("OnLeave", function()
                        EllesmereUI.HideWidgetTooltip()
                    end)
                end

                local getToggle = row.getToggle or row.get
                local setToggle = row.setToggle or row.set
                local getColor = row.getColor
                local setColor = row.setColor

                local cogToggle, _, cogSnap = BuildToggleControl(pf, pf:GetFrameLevel() + 2,
                    getToggle,
                    function(v)
                        if setToggle then setToggle(v) end
                    end, { sizeRatio = 0.8, noAnim = true })
                cogToggle:SetPoint("RIGHT", ca, "TOPRIGHT", -SIDE_PAD, curY - TOGGLE_ROW_H / 2)

                local cpSwatch, cpUpdate = BuildColorSwatch(pf, pf:GetFrameLevel() + 2,
                    getColor,
                    function(r, g, b, a)
                        if setColor then setColor(r, g, b, a) end
                        if pf._refresh then pf._refresh() end
                    end,
                    row.hasAlpha, 20)
                cpSwatch:ClearAllPoints()
                cpSwatch:SetPoint("RIGHT", cogToggle, "LEFT", -8, 0)

                -- An eye left of the swatch (row.eye): the row's own preview
                -- switch. The caller owns the state -- get reads it, set writes it
                -- -- and this only draws the eye and reports the click. Above the
                -- row's disabled overlay (+10), so the eye answers for itself:
                -- row.eye.enabled and its disabledTooltip (a string or a function).
                local eyeRefresh
                if row.eye then
                    local eyeBtn = CreateFrame("Button", nil, pf)
                    eyeBtn:SetSize(20, 20)
                    eyeBtn:SetFrameLevel(pf:GetFrameLevel() + 11)
                    eyeBtn:SetPoint("RIGHT", cpSwatch, "LEFT", -8, 0)
                    local eyeTex = eyeBtn:CreateTexture(nil, "OVERLAY")
                    eyeTex:SetAllPoints()
                    eyeRefresh = function()
                        local on = row.eye.get and row.eye.get()
                        -- The art is named the other way round: the "invisible" file is the open eye.
                        eyeTex:SetTexture(on and EllesmereUI.EYE_INVISIBLE_ICON or EllesmereUI.EYE_VISIBLE_ICON)
                        local live = not (row.eye.enabled and not row.eye.enabled())
                        EllesmereUI.SetGlyphAlpha(eyeBtn, live and 0.4 or 0.15)
                    end
                    eyeRefresh()
                    eyeBtn:SetScript("OnClick", function()
                        if row.eye.enabled and not row.eye.enabled() then return end
                        if row.eye.set then row.eye.set(not (row.eye.get and row.eye.get())) end
                        eyeRefresh()
                        if pf._refresh then pf._refresh() end
                    end)
                    eyeBtn:SetScript("OnEnter", function(self)
                        if row.eye.enabled and not row.eye.enabled() then
                            local tip = row.eye.disabledTooltip
                            if type(tip) == "function" then tip = tip() end
                            if tip then
                                EllesmereUI.ShowWidgetTooltip(self, tip, { width = 175 })
                            end
                            return
                        end
                        EllesmereUI.SetGlyphAlpha(self, 0.7)
                        if row.eye.tooltip then
                            EllesmereUI.ShowWidgetTooltip(self, row.eye.tooltip, { width = 155 })
                        end
                    end)
                    eyeBtn:SetScript("OnLeave", function(self)
                        eyeRefresh()
                        EllesmereUI.HideWidgetTooltip()
                    end)
                end

                local function UpdateVisuals()
                    cogSnap()
                    local on = getToggle and getToggle()
                    cpSwatch:SetAlpha(on and 1.0 or 0.3)
                    cpUpdate()
                    if eyeRefresh then eyeRefresh() end
                end
                UpdateVisuals()

                cogToggle:SetScript("OnClick", function()
                    local cur = getToggle and getToggle()
                    local nxt = not cur
                    if setToggle then
                        local u = EllesmereUI._UndoBegin(pf, getToggle, setToggle, "toggle")
                        setToggle(nxt)
                        if u then EllesmereUI._UndoEnd(u) end
                    end
                    UpdateVisuals()
                    if pf._refresh then pf._refresh() end
                end)

                local origSwatchClick = cpSwatch:GetScript("OnClick")
                cpSwatch:SetScript("OnClick", function(self, ...)
                    local on = getToggle and getToggle()
                    if not on and setToggle then
                        local u = EllesmereUI._UndoBegin(pf, getToggle, setToggle, "toggle")
                        setToggle(true)
                        if u then EllesmereUI._UndoEnd(u) end
                        UpdateVisuals()
                    end
                    if origSwatchClick then origSwatchClick(self, ...) end
                end)

                local tcDis
                if row.disabled then
                    tcDis = CreateFrame("Frame", nil, pf)
                    tcDis:SetPoint("TOPLEFT", ca, "TOPLEFT", 1, curY)
                    tcDis:SetPoint("TOPRIGHT", ca, "TOPRIGHT", -1, curY)
                    tcDis:SetHeight(TOGGLE_ROW_H)
                    tcDis:SetFrameLevel(pf:GetFrameLevel() + 10)
                    tcDis:EnableMouse(true)
                    local disTex = SolidTex(tcDis, "OVERLAY", 0.077, 0.068, 0.058, 0.70)
                    disTex:SetAllPoints()
                    tcDis:SetScript("OnEnter", function(self)
                        local tip = ResolveDisabledTip(row)
                        if tip and EllesmereUI.ShowWidgetTooltip then
                            EllesmereUI.ShowWidgetTooltip(self, tip)
                        end
                    end)
                    tcDis:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                    local initDis = type(row.disabled) == "function" and row.disabled() or row.disabled
                    if initDis then tcDis:Show() else tcDis:Hide() end
                end

                rowWidgets[#rowWidgets + 1] = {
                    type = "togglecolor",
                    updateVisual = UpdateVisuals,
                    disOverlay = tcDis,
                    disCheck = row.disabled
                }
                curY = curY - TOGGLE_ROW_H
            elseif row.type == 'multiswatch' then
                -- Cog-row form of the main-page multiSwatch slot: label + N swatches right-to-left from the right edge; click one or the other, the inactive one dims. Same swatch spec: getValue/setValue/hasAlpha/tooltip/onClick (original picker click stashed on _eabOrigClick)/refreshAlpha.
                local lbl = MakeFont(pf, 11, nil, 1, 1, 1); lbl:SetAlpha(0.6)
                lbl:SetText(EllesmereUI.L(row.label))
                lbl:SetPoint('LEFT', ca, 'TOPLEFT', SIDE_PAD, curY - ROW_H / 2 - 1)

                local MSW_GAP = 8
                local mswX = -SIDE_PAD
                local mswUpdates, mswAlphas = {}, {}
                local mswSwatches = row.swatches or {}
                for i = #mswSwatches, 1, -1 do
                    local sc = mswSwatches[i]
                    local swatch, updateSwatch = BuildColorSwatch(pf, pf:GetFrameLevel() + 2,
                        sc.getValue,
                        function(r, g, b, a)
                            local f = popupOwner or opts.captureRegion
                            local snap = EllesmereUI._SOAttribution(f)
                            if sc.setValue then sc.setValue(r, g, b, a) end
                            EllesmereUI._NotifySettingWrite(f, snap)
                            if pf._refresh then pf._refresh() end
                        end,
                        sc.hasAlpha, 20, sc.bindPicker)
                    swatch:ClearAllPoints()
                    swatch:SetPoint('RIGHT', ca, 'TOPRIGHT', mswX, curY - ROW_H / 2)
                    mswX = mswX - 20 - MSW_GAP
                    if sc.onClick then
                        swatch._eabOrigClick = swatch:GetScript('OnClick')
                        local click = EllesmereUI._UndoSwatchClick(pf, mswSwatches, i)
                        swatch:SetScript('OnClick', function(self, ...)
                            local f = popupOwner or opts.captureRegion
                            local snap = EllesmereUI._SOAttribution(f)
                            click(self, ...)
                            EllesmereUI._NotifySettingWrite(f, snap)
                            if pf._refresh then pf._refresh() end
                        end)
                    end
                    if sc.tooltip then
                        swatch:HookScript('OnEnter', function()
                            EllesmereUI.ShowWidgetTooltip(swatch, sc.tooltip)
                        end)
                        swatch:HookScript('OnLeave', function()
                            EllesmereUI.HideWidgetTooltip()
                        end)
                    end
                    mswUpdates[#mswUpdates + 1] = updateSwatch
                    if sc.refreshAlpha then
                        mswAlphas[#mswAlphas + 1] = { sw = swatch, fn = sc.refreshAlpha }
                        swatch:SetAlpha(sc.refreshAlpha())
                    end
                end

                -- Row-level disabled overlay, as on the slider/input rows
                local mswDis
                if row.disabled then
                    mswDis = CreateFrame("Frame", nil, pf)
                    mswDis:SetPoint("TOPLEFT", ca, "TOPLEFT", 1, curY)
                    mswDis:SetPoint("TOPRIGHT", ca, "TOPRIGHT", -1, curY)
                    mswDis:SetHeight(ROW_H)
                    mswDis:SetFrameLevel(pf:GetFrameLevel() + 10)
                    mswDis:EnableMouse(true)
                    local disTex = SolidTex(mswDis, "OVERLAY", 0.077, 0.068, 0.058, 0.70)
                    disTex:SetAllPoints()
                    mswDis:SetScript("OnEnter", function(self)
                        local tip = ResolveDisabledTip(row)
                        if tip and EllesmereUI.ShowWidgetTooltip then
                            EllesmereUI.ShowWidgetTooltip(self, tip)
                        end
                    end)
                    mswDis:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                    local initDis = type(row.disabled) == "function" and row.disabled() or row.disabled
                    if initDis then mswDis:Show() else mswDis:Hide() end
                end

                rowWidgets[#rowWidgets + 1] = { type = 'multiswatch', updates = mswUpdates, alphaFns = mswAlphas, disOverlay = mswDis, disCheck = row.disabled }
                curY = curY - ROW_H
            elseif row.type == 'input' then
                local lbl = MakeFont(pf, 11, nil, 1, 1, 1); lbl:SetAlpha(0.6)
                lbl:SetText(EllesmereUI.L(row.label))
                lbl:SetPoint("LEFT", ca, "TOPLEFT", SIDE_PAD, curY - ROW_H / 2 - 1)

                if row.tooltip then
                    local hitFrame = CreateFrame("Frame", nil, pf)
                    hitFrame:SetPoint("TOPLEFT", lbl, "TOPLEFT", -2, 2)
                    hitFrame:SetPoint("BOTTOMRIGHT", lbl, "BOTTOMRIGHT", 2, -2)
                    hitFrame:SetFrameLevel(pf:GetFrameLevel() + 3)
                    hitFrame:EnableMouse(true)
                    hitFrame:SetScript("OnEnter", function()
                        EllesmereUI.ShowWidgetTooltip(lbl, row.tooltip)
                    end)
                    hitFrame:SetScript("OnLeave", function()
                        EllesmereUI.HideWidgetTooltip()
                    end)
                end

                local inputW = row.inputWidth or 80
                local SAVE_W = 34
                local SAVE_GAP = 4

                -- commitOnBlur: no Save button, commit on Enter and focus loss (matches the threshold EditBoxes). Otherwise an explicit Save button sits right of the input.
                local commitOnBlur = row.commitOnBlur
                local EG = ELLESMERE_GREEN
                local saveBtn, saveBg, saveLbl
                if not commitOnBlur then
                    saveBtn = CreateFrame("Button", nil, pf)
                    saveBtn:SetSize(SAVE_W, ROW_H - 4)
                    saveBtn:SetPoint("RIGHT", ca, "TOPRIGHT", -SIDE_PAD, curY - ROW_H / 2)
                    saveBtn:SetFrameLevel(pf:GetFrameLevel() + 3)
                    saveBg = SolidTex(saveBtn, "BACKGROUND", EG.r, EG.g, EG.b, 0.85)
                    saveBg:SetAllPoints()
                    EllesmereUI.RoundBody(saveBtn, saveBg)
                    saveLbl = MakeFont(saveBtn, 10, nil, 1, 1, 1)
                    saveLbl:SetAlpha(0.9)
                    saveLbl:SetText(EllesmereUI.L("Save"))
                    saveLbl:SetPoint("CENTER")
                    saveBtn:SetScript("OnEnter", function()
                        saveBg:SetColorTexture(EG.r + (1 - EG.r) * 0.25, EG.g + (1 - EG.g) * 0.25, EG.b + (1 - EG.b) * 0.25, 0.95)
                        saveLbl:SetAlpha(1)
                    end)
                    saveBtn:SetScript("OnLeave", function() saveBg:SetColorTexture(EG.r, EG.g, EG.b, 0.85); saveLbl:SetAlpha(0.9) end)
                end

                local box = CreateFrame("EditBox", nil, pf)
                box:SetSize(inputW, ROW_H - 4)
                if commitOnBlur then
                    box:SetPoint("RIGHT", ca, "TOPRIGHT", -SIDE_PAD, curY - ROW_H / 2)
                else
                    box:SetPoint("RIGHT", saveBtn, "LEFT", -SAVE_GAP, 0)
                end
                box:SetAutoFocus(false)
                box:SetFont(EXPRESSWAY or "Fonts\\FRIZQT__.TTF", 11, "")
                box:SetTextColor(1, 1, 1, POPUP_INPUT_A)
                box:SetJustifyH(row.inputJustify or "CENTER")
                if row.inputJustify == "LEFT" then box:SetTextInsets(6, 6, 0, 0) end
                local boxBg = SolidTex(box, "BACKGROUND", 0.12, 0.12, 0.12, 0.8)
                boxBg:SetAllPoints()
                EllesmereUI.RoundBody(box, boxBg)
                box:SetText(row.get and row.get() or "")
                -- Left-aligned text that overflows shows its start, not its end.
                if row.inputJustify == "LEFT" then box:SetCursorPosition(0) end

                local _committing = false  -- guard ClearFocus -> OnEditFocusLost reentry
                local function ApplyInput()
                    if _committing then return end
                    _committing = true
                    box:ClearFocus()
                    if row.set then row.set(box:GetText()) end
                    if pf._refresh then pf._refresh() end
                    -- Brief white flash on the save button as confirmation
                    if saveBg then
                        saveBg:SetColorTexture(1, 1, 1, 0.9)
                        saveLbl:SetText(EllesmereUI.L("Saved"))
                        local g = PoolGen(saveBg)
                        C_Timer.After(0.4, function()
                            if PoolGen(saveBg) ~= g or PoolIsIdle(saveBg) then return end
                            saveBg:SetColorTexture(EG.r, EG.g, EG.b, 0.85)
                            saveLbl:SetText(EllesmereUI.L("Save"))
                        end)
                    end
                    _committing = false
                end

                box:SetScript("OnEnterPressed", function(self) ApplyInput() end)
                box:SetScript("OnEscapePressed", function(self)
                    -- Cancel: guard + restore BEFORE ClearFocus -- in commitOnBlur mode ClearFocus fires OnEditFocusLost, which would otherwise SAVE the discarded text.
                    _committing = true
                    self:SetText(row.get and row.get() or "")
                    if row.inputJustify == "LEFT" then self:SetCursorPosition(0) end
                    self:ClearFocus()
                    _committing = false
                end)
                if commitOnBlur then
                    box:SetScript("OnEditFocusLost", function() ApplyInput() end)
                else
                    saveBtn:SetScript("OnClick", function() ApplyInput() end)
                end

                local inputDis
                if row.disabled then
                    inputDis = CreateFrame("Frame", nil, pf)
                    inputDis:SetPoint("TOPLEFT", ca, "TOPLEFT", 1, curY)
                    inputDis:SetPoint("TOPRIGHT", ca, "TOPRIGHT", -1, curY)
                    inputDis:SetHeight(ROW_H)
                    inputDis:SetFrameLevel(pf:GetFrameLevel() + 10)
                    inputDis:EnableMouse(true)
                    local disTex = SolidTex(inputDis, "OVERLAY", 0.077, 0.068, 0.058, 0.70)
                    disTex:SetAllPoints()
                    inputDis:SetScript("OnEnter", function(self)
                        local tip = ResolveDisabledTip(row)
                        if tip and EllesmereUI.ShowWidgetTooltip then
                            EllesmereUI.ShowWidgetTooltip(self, tip)
                        end
                    end)
                    inputDis:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                end

                rowWidgets[#rowWidgets + 1] = { type = 'input', box = box, get = row.get, disOverlay = inputDis, disCheck = row.disabled, saveBg = saveBg, leftJustify = row.inputJustify == "LEFT" }
                curY = curY - ROW_H

            elseif row.type == 'button' then
                local BTN_ROW_H = ROW_H + 4
                local btn = CreateFrame("Button", nil, pf)
                PP.Size(btn, COL_W - SIDE_PAD * 2, BTN_ROW_H)
                PP.Point(btn, "TOP", ca, "TOPLEFT", COL_W / 2, curY)
                btn:SetFrameLevel(pf:GetFrameLevel() + 2)
                local btnBg = SolidTex(btn, "BACKGROUND", 0.18, 0.18, 0.18, 0.85)
                btnBg:SetAllPoints()
                local btnLbl = MakeFont(btn, 11, nil, 1, 1, 1)
                btnLbl:SetAlpha(0.7)
                btnLbl:SetPoint("CENTER")
                btnLbl:SetText(EllesmereUI.L(row.label))
                btn:SetScript("OnEnter", function() btnBg:SetColorTexture(0.25, 0.25, 0.25, 0.85); btnLbl:SetAlpha(1) end)
                btn:SetScript("OnLeave", function() btnBg:SetColorTexture(0.18, 0.18, 0.18, 0.85); btnLbl:SetAlpha(0.7) end)
                btn:SetScript("OnClick", function()
                    if row.action then row.action() end
                    if pf._refresh then pf._refresh() end
                end)
                rowWidgets[#rowWidgets + 1] = { type = 'button' }
                curY = curY - BTN_ROW_H

            elseif row.type == 'reorder' then
                -- Full-width dropdown button opening a drag-to-reorder menu (hint label + draggable rows), matching the raid/party "Sort By" reorder section.
                local RR_W = COL_W - SIDE_PAD * 2
                local ddBtn = CreateFrame("Button", nil, pf)
                ddBtn:SetSize(RR_W, DROPDOWN_ROW_H - 2)
                ddBtn:SetPoint("TOP", ca, "TOPLEFT", COL_W / 2, curY - 1)
                ddBtn:SetFrameLevel(pf:GetFrameLevel() + 2)
                local rBg = SolidTex(ddBtn, "BACKGROUND", EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_A)
                rBg:SetAllPoints()
                local rBrd = EllesmereUI.MakeRoundedBorder(ddBtn, 1, 1, 1, EllesmereUI.DD_BRD_A, rBg)
                local rLbl = MakeFont(ddBtn, 12, nil, 1, 1, 1)
                rLbl:SetAlpha(EllesmereUI.DD_TXT_A)
                rLbl:SetJustifyH("LEFT"); rLbl:SetWordWrap(false); rLbl:SetMaxLines(1)
                rLbl:SetPoint("LEFT", ddBtn, "LEFT", 8, 0)
                rLbl:SetText(EllesmereUI.L(row.label))
                local rArrow = MakeDropdownArrow(ddBtn, 12, PP)
                rLbl:SetPoint("RIGHT", rArrow, "LEFT", -5, 0)
                ddBtn:SetScript("OnEnter", function()
                    rBg:SetColorTexture(EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_HA)
                    rBrd:SetColor(1, 1, 1, EllesmereUI.DD_BRD_HA)
                    rLbl:SetAlpha(EllesmereUI.DD_TXT_HA)
                end)
                ddBtn:SetScript("OnLeave", function()
                    rBg:SetColorTexture(EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_A)
                    rBrd:SetColor(1, 1, 1, EllesmereUI.DD_BRD_A)
                    rLbl:SetAlpha(EllesmereUI.DD_TXT_A)
                end)

                -- Menu is FULLSCREEN_DIALOG so it floats above the popup; it
                -- belongs to the popup (hidden with it, dressed again with it).
                local MH = 26
                local FONT = (EllesmereUI.GetFontPath()) or "Fonts\\FRIZQT__.TTF"
                local menu = PoolOwned(pf, "reorder", "Frame", EllesmereUI.OverlayParent())
                menu:SetFrameStrata("FULLSCREEN_DIALOG")
                menu:SetFrameLevel(220)
                menu:SetClampedToScreen(true)
                menu:SetWidth(RR_W)
                menu:Hide()
                -- Controller cursor: Cancel clicks the button (it toggles the list closed).
                if EllesmereUI.PadCP() then menu.CloseButton = ddBtn end
                local mBg2 = SolidTex(menu, "BACKGROUND", EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, 0.98)
                mBg2:SetAllPoints()
                local mBrd2 = EllesmereUI.MakeRoundedBorder(menu, 1, 1, 1, EllesmereUI.DD_BRD_A, mBg2, nil, true)
                menu:SetPoint("TOPLEFT", ddBtn, "BOTTOMLEFT", 0, -2)
                ddBtn._ddMenu = menu  -- popup click-outside ignores menu interaction

                -- Declared before OnShow so its OnUpdate can suppress the click-away dismiss while a row is being dragged.
                local dragRow, dsY, isDragging = nil, nil, false

                menu:SetScript("OnShow", function(self)
                    self:SetScale(ddBtn:GetEffectiveScale() / UIParent:GetEffectiveScale())
                    -- Seat the list, then its outline: the outline's layer fit on its own show, before this scale.
                    EllesmereUI.SeatDropdownMenu(self)
                    mBrd2:Fit()
                    self:SetScript("OnUpdate", function(m)
                        if isDragging then return end  -- never dismiss mid-drag
                        if not ddBtn:IsMouseOver() and not m:IsMouseOver() then
                            if IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") then m:Hide() end
                        end
                    end)
                end)
                menu:SetScript("OnHide", function(self)
                    self:SetScript("OnUpdate", nil)
                    -- Controller cursor: back onto the button (a no-op once the popup hid it too).
                    if EllesmereUI.PadCursorShown() then EllesmereUI.PadFocus(ddBtn) end
                end)

                local mY = -2
                local ht = menu:CreateFontString(nil, "OVERLAY")
                ht:SetFont(FONT, 10, "")
                ht:SetPoint("TOPLEFT", menu, "TOPLEFT", 10, mY - 4)
                ht:SetTextColor(1, 1, 1, 0.25)
                ht:SetText(EllesmereUI.L(row.hint or "Drag to Reorder"))
                mY = mY - 18

                -- Height cap: rows live on a scroll child. Menus longer than
                -- row.maxVisible rows clamp to that many and mousewheel-scroll;
                -- the drag math below is scroll-child-relative, so reordering
                -- keeps working while scrolled. No maxVisible = full height,
                -- scrolling never engages (exact legacy behavior).
                local scroller = CreateFrame("ScrollFrame", nil, menu)
                scroller:SetPoint("TOPLEFT", menu, "TOPLEFT", 0, mY)
                scroller:SetPoint("TOPRIGHT", menu, "TOPRIGHT", 0, mY)
                scroller:SetFrameLevel(menu:GetFrameLevel() + 1)
                local sChild = CreateFrame("Frame", nil, scroller)
                scroller:SetScrollChild(sChild)
                local maxScroll = 0
                menu:EnableMouseWheel(true)
                menu:SetScript("OnMouseWheel", function(_, delta)
                    if maxScroll <= 0 then return end
                    local nv = (scroller:GetVerticalScroll() or 0) - delta * MH * 2
                    if nv < 0 then nv = 0 elseif nv > maxScroll then nv = maxScroll end
                    scroller:SetVerticalScroll(nv)
                end)

                local cbBaseY = 0
                local rowFrames, rowPool = {}, {}
                local insLine = sChild:CreateTexture(nil, "OVERLAY", nil, 7)
                insLine:SetHeight(2)
                local EG2 = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }
                insLine:SetColorTexture(EG2.r, EG2.g, EG2.b, 0.9)
                insLine:Hide()

                local function PersistOrder()
                    local keys = {}
                    for _, rf in ipairs(rowFrames) do keys[#keys + 1] = rf._key end
                    if row.set then row.set(keys) end
                    if EllesmereUI.CompareWrite then EllesmereUI.CompareWrite() end   -- Compare Profiles
                end

                -- Runs on the pressed row only, from mouse down to mouse up.
                local function DragUpdate(self)
                    if not dsY then return end
                    local _, cy = GetCursorPosition()
                    if not isDragging then
                        if math.abs(cy - dsY) < 3 then return end
                        isDragging = true
                        self:SetFrameLevel(menu:GetFrameLevel() + 10); self:SetAlpha(0.8)
                        for _, r2 in ipairs(rowFrames) do
                            if r2._lbl then r2._lbl:SetTextColor(0.75, 0.75, 0.75, 1) end
                        end
                    end
                    local sc = menu:GetEffectiveScale()
                    local cY = cy / sc
                    local mT = sChild:GetTop() or 0
                    local iI = #rowFrames
                    for ri, r2 in ipairs(rowFrames) do
                        if r2 ~= self and r2._baseY then
                            local rm = mT + r2._baseY - MH / 2
                            if cY > rm then iI = ri; break end
                            iI = ri + 1
                        end
                    end
                    iI = math.max(1, math.min(iI, #rowFrames + 1))
                    local lnY = (iI <= 1) and (cbBaseY + 1) or (cbBaseY - (iI - 1) * MH + 1)
                    insLine:ClearAllPoints()
                    insLine:SetPoint("TOPLEFT", sChild, "TOPLEFT", 8, lnY)
                    insLine:SetPoint("TOPRIGHT", sChild, "TOPRIGHT", -8, lnY)
                    insLine:Show()
                    self:ClearAllPoints()
                    self:SetPoint("TOPLEFT", sChild, "TOPLEFT", 1, cY - mT)
                    self:SetPoint("TOPRIGHT", sChild, "TOPRIGHT", -1, cY - mT)
                end

                local function MakeRow()
                    local rf = CreateFrame("Button", nil, sChild)
                    rf:SetHeight(MH)
                    rf:SetFrameLevel(menu:GetFrameLevel() + 2)

                    local rl = rf:CreateFontString(nil, "OVERLAY")
                    rl:SetFont(FONT, 13, "")
                    rl:SetPoint("LEFT", rf, "LEFT", 20, 0)
                    rl:SetJustifyH("LEFT")
                    rl:SetTextColor(0.75, 0.75, 0.75, 1)
                    rf._lbl = rl

                    local grip = rf:CreateFontString(nil, "OVERLAY")
                    grip:SetFont(FONT, 10, "")
                    grip:SetPoint("LEFT", rf, "LEFT", 8, 0)
                    grip:SetText("=")
                    grip:SetTextColor(1, 1, 1, 0.2)

                    local rHL = rf:CreateTexture(nil, "ARTWORK")
                    rHL:SetAllPoints(); rHL:SetColorTexture(1, 1, 1, 0)

                    rf:SetScript("OnEnter", function()
                        if isDragging then return end
                        rl:SetTextColor(1, 1, 1, 1); rHL:SetColorTexture(1, 1, 1, 0.04)
                    end)
                    rf:SetScript("OnLeave", function()
                        if isDragging then return end
                        rl:SetTextColor(0.75, 0.75, 0.75, 1); rHL:SetColorTexture(1, 1, 1, 0)
                    end)

                    rf:SetScript("OnMouseDown", function(self, b)
                        if b ~= "LeftButton" then return end
                        local _, cy = GetCursorPosition()
                        dsY = cy; dragRow = self
                        self:SetScript("OnUpdate", DragUpdate)
                    end)

                    rf:SetScript("OnMouseUp", function(self, b)
                        if b ~= "LeftButton" or dragRow ~= self then return end
                        self:SetScript("OnUpdate", nil)
                        dsY = nil; dragRow = nil
                        if not isDragging then return end
                        isDragging = false; insLine:Hide()
                        self:SetFrameLevel(menu:GetFrameLevel() + 2); self:SetAlpha(1)
                        local _, cy = GetCursorPosition()
                        local sc = menu:GetEffectiveScale(); cy = cy / sc
                        local mT = sChild:GetTop() or 0
                        local from = self._cbIndex
                        local iI = #rowFrames
                        for ri, r2 in ipairs(rowFrames) do
                            if r2 ~= self and r2._baseY then
                                local rm = mT + r2._baseY - MH / 2
                                if cy > rm then iI = ri; break end
                                iI = ri + 1
                            end
                        end
                        iI = math.max(1, math.min(iI, #rowFrames + 1))
                        if from < iI then iI = iI - 1 end
                        local to = math.max(1, math.min(iI, #rowFrames))
                        if from ~= to then
                            local mv = table.remove(rowFrames, from)
                            table.insert(rowFrames, to, mv)
                            PersistOrder()
                        end
                        for ri = 1, #rowFrames do
                            local r2 = rowFrames[ri]
                            r2._cbIndex = ri
                            local ry = cbBaseY - (ri - 1) * MH
                            r2._baseY = ry
                            r2:ClearAllPoints()
                            r2:SetPoint("TOPLEFT", sChild, "TOPLEFT", 1, ry)
                            r2:SetPoint("TOPRIGHT", sChild, "TOPRIGHT", -1, ry)
                        end
                    end)
                    return rf
                end

                -- row.items() is read again on every open: a cached popup must
                -- not keep a list that changed since (the stats shown right
                -- now, a tracked spell list). An unchanged list keeps its rows.
                local itemSig
                local function Populate()
                    local items = (row.items and row.items()) or {}
                    local sig = ""
                    for _, it in ipairs(items) do
                        sig = sig .. tostring(it.key) .. "\n" .. tostring(it.label) .. "\n"
                    end
                    if sig == itemSig then return end
                    itemSig = sig
                    wipe(rowFrames)
                    for ci, it in ipairs(items) do
                        local rf = rowPool[ci] or MakeRow()
                        rowPool[ci] = rf
                        local ry = cbBaseY - (ci - 1) * MH
                        rf._baseY, rf._cbIndex, rf._key = ry, ci, it.key
                        rf._lbl:SetText(it.label)
                        rf:ClearAllPoints()
                        rf:SetPoint("TOPLEFT", sChild, "TOPLEFT", 1, ry)
                        rf:SetPoint("TOPRIGHT", sChild, "TOPRIGHT", -1, ry)
                        rf:Show()
                        rowFrames[ci] = rf
                    end
                    for i = #items + 1, #rowPool do rowPool[i]:Hide() end
                    local visN = #items
                    if row.maxVisible and row.maxVisible > 0 and visN > row.maxVisible then
                        visN = row.maxVisible
                    end
                    local listH, visH = #items * MH, visN * MH
                    scroller:SetHeight(math.max(visH, 1))
                    sChild:SetSize(RR_W, math.max(listH, 1))
                    scroller:SetVerticalScroll(0)
                    maxScroll = math.max(0, listH - visH)
                    menu:SetHeight(20 + visH + 4)
                end
                Populate()
                EllesmereUI.TrackOverlay(menu)

                ddBtn:SetScript("OnClick", function()
                    if menu:IsShown() then
                        menu:Hide()
                    else
                        Populate()
                        menu:Show()
                    end
                    -- Controller cursor: into the opened list.
                    if EllesmereUI.PadCursorShown() and menu:IsShown() then EllesmereUI.PadFocus(menu) end
                end)

                -- Disabled overlay: dim + block + hide menu
                local reorderDis
                if row.disabled then
                    reorderDis = CreateFrame("Frame", nil, pf)
                    reorderDis:SetPoint("TOPLEFT", ca, "TOPLEFT", 1, curY)
                    reorderDis:SetPoint("TOPRIGHT", ca, "TOPRIGHT", -1, curY)
                    reorderDis:SetHeight(DROPDOWN_ROW_H)
                    reorderDis:SetFrameLevel(pf:GetFrameLevel() + 12)
                    reorderDis:EnableMouse(true)
                    local disTex = SolidTex(reorderDis, "OVERLAY", 0.077, 0.068, 0.058, 0.70)
                    disTex:SetAllPoints()
                    reorderDis:SetScript("OnEnter", function(self)
                        local tip = ResolveDisabledTip(row)
                        if tip and EllesmereUI.ShowWidgetTooltip then EllesmereUI.ShowWidgetTooltip(self, tip) end
                    end)
                    reorderDis:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                    local initDis = type(row.disabled) == "function" and row.disabled() or row.disabled
                    if initDis then reorderDis:Show() else reorderDis:Hide() end
                end

                rowWidgets[#rowWidgets + 1] = { type = 'reorder', btn = ddBtn, menu = menu, disOverlay = reorderDis, disCheck = row.disabled }
                curY = curY - DROPDOWN_ROW_H
            end
            if rowTop > curY then
                -- the caller's row under this popup's notifying wrapper
                local mt = getmetatable(row)
                local orig = mt and notifying and notifying[mt.__index] == row and mt.__index or row
                cmpBands[#cmpBands + 1] = { row = orig, ca = ca, top = rowTop, bottom = curY }
            end
        end
        -- Columns: the footer goes under the last band.
        if multi then curY = contentBottom end

        if opts.footer and opts.footer.unlockKey then
            local footerY = curY - 10
            local line1 = MakeFont(pf, 12, nil, 0x78/255, 0x7b/255, 0x81/255)
            line1:SetText(EllesmereUI.L("Reposition freely with"))
            line1:SetPoint("TOP", pf, "TOPLEFT", POPUP_W / 2, footerY)

            local unlockBtn = CreateFrame("Button", nil, pf)
            unlockBtn:SetSize(80, 14)
            unlockBtn:SetPoint("TOP", line1, "BOTTOM", 0, -5)
            local _ugr, _ugg, _ugb = ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b
            local _uhr = _ugr + (1 - _ugr) * 0.25
            local _uhg = _ugg + (1 - _ugg) * 0.25
            local _uhb = _ugb + (1 - _ugb) * 0.25
            local unlockFS = MakeFont(unlockBtn, 13, nil, _ugr, _ugg, _ugb)
            unlockFS:SetAlpha(0.9)
            unlockFS:SetText(EllesmereUI.L("Unlock Mode"))
            unlockFS:SetPoint("CENTER")
            unlockBtn:SetScript("OnClick", function()
                pf:Hide()
                EllesmereUI.OpenUnlockModeAt(opts.footer.unlockKey)
            end)
            unlockBtn:SetScript("OnEnter", function(self)
                unlockFS:SetTextColor(_uhr, _uhg, _uhb)
                unlockFS:SetAlpha(1)
            end)
            unlockBtn:SetScript("OnLeave", function(self)
                unlockFS:SetTextColor(_ugr, _ugg, _ugb)
                unlockFS:SetAlpha(0.9)
            end)
        elseif opts.footer and opts.footer.buttonText and opts.footer.buttonAction then
            local footerY = curY - 6
            local btn = CreateFrame("Button", nil, pf)
            PP.Size(btn, opts.footer.buttonWidth or 160, 22)
            PP.Point(btn, "TOP", pf, "TOPLEFT", POPUP_W / 2, footerY)
            btn:SetFrameLevel(pf:GetFrameLevel() + 2)
            local btnBg = SolidTex(btn, "BACKGROUND", 0.18, 0.18, 0.18, 0.85)
            btnBg:SetAllPoints()
            local btnBrd = EllesmereUI.MakeRoundedBorder(btn, 1, 1, 1, 0.15, btnBg)
            local btnLbl = MakeFont(btn, 11, nil, 1, 1, 1)
            btnLbl:SetAlpha(0.8)
            btnLbl:SetPoint("CENTER")
            btnLbl:SetText(EllesmereUI.L(opts.footer.buttonText))
            btn:SetScript("OnEnter", function(self)
                btnBg:SetColorTexture(0.25, 0.25, 0.25, 0.85)
                btnBrd:SetColor(1, 1, 1, 0.3)
                btnLbl:SetAlpha(1)
                if opts.footer.buttonTooltip and EllesmereUI.ShowWidgetTooltip then
                    EllesmereUI.ShowWidgetTooltip(self, opts.footer.buttonTooltip)
                end
            end)
            btn:SetScript("OnLeave", function()
                btnBg:SetColorTexture(0.18, 0.18, 0.18, 0.85)
                btnBrd:SetColor(1, 1, 1, 0.15)
                btnLbl:SetAlpha(0.8)
                if opts.footer.buttonTooltip and EllesmereUI.HideWidgetTooltip then
                    EllesmereUI.HideWidgetTooltip()
                end
            end)
            btn:SetScript("OnClick", function()
                -- A footer action writes settings (a color reset): captured by
                -- Spec Overrides as the rows' and swatches' writes are.
                local f = popupOwner or opts.captureRegion
                local snap = EllesmereUI._SOAttribution(f)
                opts.footer.buttonAction()
                EllesmereUI._NotifySettingWrite(f, snap)
                if pf._refresh then pf._refresh() end
            end)
        end
        -- Re-read every get function and update visuals
        pf._refresh = function()
            for _, rw in ipairs(rowWidgets) do
                if rw.type == "slider" then
                    if rw.disOverlay and rw.disCheck then
                        local dis
                        if type(rw.disCheck) == "function" then dis = rw.disCheck() else dis = rw.disCheck end
                        if dis then rw.disOverlay:Show() else rw.disOverlay:Hide() end
                    end
                    if rw.updateVisual and rw.get then rw.updateVisual(rw.get()) end
                elseif rw.type == "toggle" then
                    if rw.disOverlay and rw.disCheck then
                        local dis
                        if type(rw.disCheck) == "function" then dis = rw.disCheck() else dis = rw.disCheck end
                        if dis then rw.disOverlay:Show() else rw.disOverlay:Hide() end
                    end
                    if rw.updateVisual then rw.updateVisual() end
                elseif rw.type == 'togglecolor' then
                    if rw.disOverlay and rw.disCheck then
                        local dis
                        if type(rw.disCheck) == "function" then dis = rw.disCheck() else dis = rw.disCheck end
                        if dis then rw.disOverlay:Show() else rw.disOverlay:Hide() end
                    end
                    if rw.updateVisual then rw.updateVisual() end
                elseif rw.type == 'colorpicker' then
                    if rw.disCheck then
                        local dis
                        if type(rw.disCheck) == "function" then dis = rw.disCheck() else dis = rw.disCheck end
                        if rw.swatch then rw.swatch:SetAlpha(dis and 0.3 or 1) end
                        if rw.lbl then rw.lbl:SetAlpha(dis and 0.2 or 0.6) end
                        if rw.swBlock then if dis then rw.swBlock:Show() else rw.swBlock:Hide() end end
                        if rw.lblBlock then if dis then rw.lblBlock:Show() else rw.lblBlock:Hide() end end
                    end
                    if rw.updateSwatch then rw.updateSwatch() end
                elseif rw.type == 'dropdown' then
                    if rw.disOverlay and rw.disCheck then
                        local dis
                        if type(rw.disCheck) == "function" then dis = rw.disCheck() else dis = rw.disCheck end
                        if dis then rw.disOverlay:Show() else rw.disOverlay:Hide() end
                    end
                    if rw.lbl and rw.get and rw.values then
                        rw.lbl:SetText(EllesmereUI.L(DDText(rw.values[rw.get()]) or tostring(rw.get())))
                        if rw.refresh then rw.refresh() end
                    end
                elseif rw.type == 'input' then
                    if rw.disOverlay and rw.disCheck then
                        local dis
                        if type(rw.disCheck) == "function" then dis = rw.disCheck() else dis = rw.disCheck end
                        if dis then rw.disOverlay:Show() else rw.disOverlay:Hide() end
                    end
                    if rw.box and rw.get and not rw.box:HasFocus() then
                        rw.box:SetText(rw.get())
                        if rw.leftJustify then rw.box:SetCursorPosition(0) end
                    end
                    -- Re-apply save button color for the current theme
                    if rw.saveBg then
                        rw.saveBg:SetColorTexture(ELLESMERE_GREEN.r, ELLESMERE_GREEN.g, ELLESMERE_GREEN.b, 0.85)
                    end
                elseif rw.type == 'segmented' then
                    if rw.disOverlay and rw.disCheck then
                        local dis
                        if type(rw.disCheck) == "function" then dis = rw.disCheck() else dis = rw.disCheck end
                        if dis then rw.disOverlay:Show() else rw.disOverlay:Hide() end
                    end
                    if rw.refresh then rw.refresh() end
                elseif rw.type == 'multiswatch' then
                    if rw.disOverlay and rw.disCheck then
                        local dis
                        if type(rw.disCheck) == "function" then dis = rw.disCheck() else dis = rw.disCheck end
                        if dis then rw.disOverlay:Show() else rw.disOverlay:Hide() end
                    end
                    if rw.updates then
                        for i = 1, #rw.updates do rw.updates[i]() end
                    end
                    if rw.alphaFns then
                        for i = 1, #rw.alphaFns do
                            local a = rw.alphaFns[i]
                            a.sw:SetAlpha(a.fn())
                        end
                    end
                elseif rw.type == 'reorder' then
                    if rw.disOverlay and rw.disCheck then
                        local dis
                        if type(rw.disCheck) == "function" then dis = rw.disCheck() else dis = rw.disCheck end
                        if dis then
                            rw.disOverlay:Show()
                            if rw.menu then rw.menu:Hide() end
                        else
                            rw.disOverlay:Hide()
                        end
                    end
                elseif rw.type == 'reordercheck' or rw.type == 'checkdropdown' then
                    if rw.disOverlay then
                        local dis = rw.disCheck
                        if type(dis) == "function" then dis = dis() end
                        rw.disOverlay:SetShown(dis and true or false)
                        if dis and rw.btn._ddMenu then rw.btn._ddMenu:Hide() end
                    end
                    if rw.refresh then rw.refresh(rw.dynamicItems) end
                end
            end
            local diff = EllesmereUI.CompareCogRows and EllesmereUI.CompareCogRows(pf._owner)
            for _, b in ipairs(pf._cmpBands) do
                local on = diff and diff[b.row] or false
                if on and not b.tint then   -- drawn on the row's first difference
                    local c = EllesmereUI.COMPARE_RGB or { 12/255, 210/255, 157/255 }
                    b.tint = SolidTex(pf, "BORDER", c[1], c[2], c[3], 0.08)
                    b.tint:SetPoint("TOPLEFT", b.ca, "TOPLEFT", 1, b.top)
                    b.tint:SetPoint("BOTTOMRIGHT", b.ca, "TOPRIGHT", -1, b.bottom)
                    b.bar = SolidTex(pf, "OVERLAY", c[1], c[2], c[3], 0.95)
                    b.bar:SetPoint("TOPLEFT", b.ca, "TOPLEFT", 3, b.top)
                    b.bar:SetPoint("BOTTOMRIGHT", b.ca, "TOPLEFT", 5, b.bottom)
                end
                if b.tint then b.tint:SetShown(on); b.bar:SetShown(on) end
            end
            -- A change made inside flipped a row.hidden: the matching frame takes over.
            if dynamic and pf:IsShown() and HiddenSig() ~= pf._sig then SwapVariant() end
        end

        -- True while a dropdown menu opened from inside this popup is shown and moused over. Exposed so external close-logic (e.g. a parent menu driving this popup as a flyout with its own _clickOutside disabled) stays open when a clicked dropdown list extends below the popup's own rect.
        pf._anyDropdownHovered = function()
            for _, rw in ipairs(rowWidgets) do
                if (rw.type == 'dropdown' or rw.type == 'reorder' or rw.type == 'reordercheck' or rw.type == 'checkdropdown') and rw.btn and rw.btn._ddMenu
                   and rw.btn._ddMenu:IsShown() and rw.btn._ddMenu:IsMouseOver() then
                    return true
                end
                -- A cog popup a dropdown row opened beside this one (btn._sidePopup).
                local sp = rw.btn and rw.btn._sidePopup
                if sp and sp:IsShown() and (sp:IsMouseOver() or sp._anyDropdownHovered()) then
                    return true
                end
            end
            return false
        end

        -- Click-outside-to-close; also closes when scrolled out of view
        local wasDown = false
        pf._clickOutside = function(self)
            local down = IsMouseButtonDown("LeftButton")
            if down and not wasDown then
                if not self:IsMouseOver() and not (popupOwner and popupOwner:IsMouseOver()) and not pf._anyDropdownHovered() then
                    self:Hide()
                end
            end
            wasDown = down

            -- Close when the anchor button scrolls out of the visible area
            if popupOwner then
                local scrollFrame = EllesmereUI._scrollFrame
                if scrollFrame then
                    if popupOwner._inScrollChild == nil then
                        local scrollChild = scrollFrame.GetScrollChild and scrollFrame:GetScrollChild()
                        local found = false
                        if scrollChild then
                            local p = popupOwner:GetParent()
                            while p do
                                if p == scrollChild then found = true; break end
                                p = p:GetParent()
                            end
                        end
                        popupOwner._inScrollChild = found
                    end
                    if popupOwner._inScrollChild then
                        local sfTop = scrollFrame:GetTop()
                        local sfBot = scrollFrame:GetBottom()
                        local btnBot = popupOwner:GetBottom()
                        if sfTop and sfBot and btnBot then
                            if btnBot < sfBot or btnBot > sfTop then self:Hide() end
                        end
                    end
                end
            end
        end

        pf:SetScript("OnHide", function(self)
            self:SetScript("OnUpdate", nil)
            local owner = popupOwner
            popupOwner = nil; pf._owner = nil
            -- Dim the anchor back to cog idle alpha; skipped via noOwnerDim when the anchor isn't a cog (e.g. a preview icon) and must not fade.
            -- A hand-built glyph button goes back to its idle alpha through SetGlyphAlpha.
            if owner and owner._euiCogState then owner._euiCogState()
            elseif owner and not opts.noOwnerDim then
                if owner._glyphA then EllesmereUI.SetGlyphAlpha(owner, 0.4) else owner:SetAlpha(0.4) end
            end
            -- Controller cursor: back onto the cog (not for the hover-opened popups,
            -- where it stays free; a no-op once the cog is hidden).
            if owner and not opts.noOwnerDim and EllesmereUI.PadCursorShown() then
                EllesmereUI.PadFocus(owner)
            end
        end)

        -- Close when the main EllesmereUI frame hides (HidePanelPopups)
        if EllesmereUI._mainFrame and not panelPopups[pf] then
            panelPopupN = panelPopupN + 1
            panelPopups[pf] = panelPopupN
            if not panelHooked then
                panelHooked = true
                EllesmereUI._mainFrame:HookScript("OnHide", HidePanelPopups)
            end
        end

        -- Every dress (a no-op once tracked): a popup first made before the
        -- controller overlay layer existed is tracked once it sits on it.
        EllesmereUI.TrackOverlay(pf)
        popupFrame = pf
        pf._sig = sig
        if variants then variants[sig] = pf end
        return pf
    end

    -- showFn: toggle popup anchored to a button. Wrapped in a callable table so callers can access showFn._popupFrame.
    local showFn = setmetatable({}, { __call = function(self, anchorBtn)
        if dynamic then
            -- The frame for the rows shown right now (built on first need).
            local cur = popupFrame
            local want = variants[HiddenSig()] or CreatePopup(HiddenSig(), anchorBtn)
            popupFrame = cur
            if popupFrame ~= want then
                if popupFrame and popupFrame:IsShown() then popupFrame:Hide() end
                popupFrame = want
            end
            self._popupFrame = popupFrame
        elseif not popupFrame then CreatePopup(nil, anchorBtn); self._popupFrame = popupFrame end

        -- Toggle off if same anchor clicked while visible
        if popupOwner == anchorBtn and popupFrame:IsShown() then
            popupFrame:Hide(); return
        end
        local prevOwner = popupOwner
        popupOwner = anchorBtn; popupFrame._owner = anchorBtn
        if prevOwner and prevOwner ~= anchorBtn and prevOwner._euiCogState then prevOwner._euiCogState() end

        -- Refresh all widget visuals from get functions
        popupFrame._refresh()

        -- Anchor below the cog icon and animate downward (opts.openUp: above it, animating upward)
        local up = opts.openUp
        popupFrame:ClearAllPoints()
        if up then popupFrame:SetPoint("BOTTOM", anchorBtn, "TOP", 0, 5)
        else popupFrame:SetPoint("TOP", anchorBtn, "BOTTOM", 0, -5) end
        popupFrame:SetAlpha(0)
        popupFrame:Show()
        local elapsed = 0
        local anchorGen = PoolGen(anchorBtn)
        popupFrame:SetScript("OnUpdate", function(self, dt)
            -- The anchor was dressed again mid-slide (page reuse): the popup
            -- stays where it is, fully shown.
            if PoolGen(anchorBtn) ~= anchorGen or PoolIsIdle(anchorBtn) then
                self:SetAlpha(1)
                self:SetScript("OnUpdate", self._clickOutside)
                return
            end
            elapsed = elapsed + dt
            local t = math.min(elapsed / 0.15, 1)
            self:SetAlpha(t)
            self:ClearAllPoints()
            if up then self:SetPoint("BOTTOM", anchorBtn, "TOP", 0, 5 - (8 * (1 - t)))
            else self:SetPoint("TOP", anchorBtn, "BOTTOM", 0, -5 + (8 * (1 - t))) end
            if t >= 1 then self:SetScript("OnUpdate", self._clickOutside) end
        end)
        if anchorBtn._euiCogState then anchorBtn._euiCogState() end
        -- Controller cursor: Cancel clicks the anchor again (a second click on the same
        -- anchor closes the popup), and the cursor moves into the popup. Not for the
        -- hover-opened popups (noOwnerDim: the anchor is a menu row, not a cog), where
        -- the cursor must stay free to walk past the row.
        if EllesmereUI.PadCP() and not opts.noOwnerDim then
            popupFrame.CloseButton = anchorBtn.Click and anchorBtn or nil
            if EllesmereUI.PadCursorShown() then EllesmereUI.PadFocus(popupFrame) end
        end
    end })

    -- Open, a change made inside flipped a row.hidden: the frame for the new
    -- set of rows takes the same anchor, without the open animation.
    SwapVariant = function()
        local owner = popupOwner
        if not (dynamic and owner) then return end
        local old = popupFrame
        local want = variants[HiddenSig()] or CreatePopup(HiddenSig(), owner)
        popupFrame = old
        if want == old then return end
        if old then old:Hide() end  -- its OnHide lets go of the owner
        popupFrame = want
        showFn._popupFrame = want
        popupOwner = owner; want._owner = owner
        want._refresh()
        want:ClearAllPoints()
        if opts.openUp then want:SetPoint("BOTTOM", owner, "TOP", 0, 5)
        else want:SetPoint("TOP", owner, "BOTTOM", 0, -5) end
        want:SetAlpha(1)
        want:Show()
        want:SetScript("OnUpdate", want._clickOutside)
        if owner._euiCogState then owner._euiCogState() end
        if EllesmereUI.PadCP() and not opts.noOwnerDim then
            want.CloseButton = owner.Click and owner or nil
            if EllesmereUI.PadCursorShown() then EllesmereUI.PadFocus(want) end
        end
    end

    return popupFrame, showFn
end

EllesmereUI.BuildCogPopup       = BuildCogPopup
end  -- end deferred init
