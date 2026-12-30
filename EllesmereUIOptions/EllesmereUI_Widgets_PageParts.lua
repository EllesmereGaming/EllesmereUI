if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_Widgets_PageParts.lua
--  Shared page parts: unlock placeholder, max duration and sound dropdown
--  data, the Global Settings rows and module card, and the manager-page
--  parts. Read at load by the Fonts and Textures options files, so it
--  loads before them.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
-- Page reuse: the frames this file builds go through the options frame pool
-- (EllesmereUI_FramePool.lua, loaded first in this addon), which hands a kept
-- page its previous build's frames back reset to new; on any other parent it
-- creates as before.
local CreateFrame = EllesmereUI._Pool.CreateFrame

-------------------------------------------------------------------------------
--  BuildUnlockPlaceholder
--  Reusable overlay that mirrors the unlock mode mover style. Shows accent-colored text (default "Move in
--  Unlock Mode") and opens unlock mode on click.
--  opts = {
--      parent   = frame,          -- parent frame to overlay
--      text     = "...",          -- optional, defaults to "Move in Unlock Mode"
--      level    = number,         -- optional frame level override
--      onClick  = function,       -- optional custom click handler (default: toggle unlock mode)
--  }
--  Returns the placeholder frame.
-------------------------------------------------------------------------------
function EllesmereUI.BuildUnlockPlaceholder(opts)
    local parent = opts.parent
    local eg = EllesmereUI.ELLESMERE_GREEN
    local ar, ag, ab = eg.r, eg.g, eg.b

    local f = CreateFrame("Button", nil, parent)
    f:SetAllPoints(parent)
    if opts.level then
        f:SetFrameLevel(opts.level)
    else
        f:SetFrameLevel(parent:GetFrameLevel() + 10)
    end
    f:EnableMouse(true)
    f:RegisterForClicks("LeftButtonUp")

    -- Dark background matching unlock mode movers
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.103, 0.095, 0.088, 0.95)
    f._bg = bg

    -- Accent border at 60% alpha
    f._brd = EllesmereUI.MakeBorder(f, ar, ag, ab, 0.6)

    -- White centered label matching unlock mode mover style
    local fontPath = (EllesmereUI.GetFontPath("extras"))
        or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
    local label = f:CreateFontString(nil, "OVERLAY")
    label:SetFont(fontPath, 10, "OUTLINE, SLUG")
    label:SetText(EllesmereUI.L(opts.text or "Move in Unlock Mode"))
    label:SetTextColor(1, 1, 1, 0.9)
    label:SetPoint("CENTER")
    f._label = label

    -- Hover: accent text + brighten border
    local brd = f._brd
    f:SetScript("OnEnter", function()
        label:SetTextColor(ar, ag, ab, 1)
        if brd then brd:SetColor(ar, ag, ab, 0.85) end
    end)
    f:SetScript("OnLeave", function()
        label:SetTextColor(1, 1, 1, 0.9)
        if brd then brd:SetColor(ar, ag, ab, 0.6) end
    end)

    -- Click: open unlock mode (or custom handler)
    f:SetScript("OnClick", opts.onClick or function()
        if EllesmereUI.ToggleUnlockMode then
            EllesmereUI:ToggleUnlockMode()
        end
    end)

    return f
end

-- Debuff "Max Duration" dropdown spec for a DualRow slot: Unlimited (nil, the
-- consumer adds nothing to its candidate filters) or Custom, which opens the
-- standard input popup for a whole number of seconds and then reads back as
-- "Custom (Ns)". get/set move the stored seconds (nil = unlimited); apply
-- re-drives the display. Shared by the Raid Frames Debuff Manager (base grid
-- and grid tiles) and Player Aura Bars debuff bars.
function EllesmereUI.MaxDurationDropdown(get, set, apply)
    local L = EllesmereUI.L
    local cur = get()
    local cleared   -- the seconds an Unlimited pick cleared, for its undo
    local values = {
        unlimited = L("Unlimited"),
        custom = cur and (L("Custom") .. " (" .. tostring(cur) .. "s)") or (L("Custom") .. "..."),
    }
    -- The prompt's undo step: picking Custom writes nothing, its confirm does.
    local function StepGet() return get() or "unlimited" end
    local function StepSet(v)
        set(v ~= "unlimited" and v or nil)
        if apply then apply() end
        EllesmereUI:RefreshPage(true)
    end
    return {
        type = "dropdown", text = "Max Duration",
        tooltip = "Hides debuffs whose full duration is longer.",
        values = values, order = { "unlimited", "custom" },
        getValue = function() return get() and "custom" or "unlimited" end,
        -- Compare Profiles reads and writes the seconds themselves: both on the
        -- card, and an import needs no input
        cmpCfg = { type = "dropdown", text = "Max Duration",
            values = setmetatable({ unlimited = values.unlimited }, { __index = function(_, k)
                return type(k) == "number" and L("Custom") .. " (" .. tostring(k) .. "s)" or nil
            end }),
            getValue = function() return get() or "unlimited" end,
            setValue = function(v)
                set(type(v) == "number" and v or nil)
                if apply then apply() end
                EllesmereUI:RefreshPage(true)
            end },
        setValue = function(v)
            if v == "unlimited" then
                if get() ~= nil then
                    cleared = get()
                    set(nil)
                    if apply then apply() end
                end
                EllesmereUI:RefreshPage(true)
                return
            end
            -- Undo replays "custom": the seconds come back, no prompt.
            if cleared and EllesmereUI._UndoReplaying() then
                set(cleared)
                if apply then apply() end
                EllesmereUI:RefreshPage(true)
                return
            end
            local now = get()
            EllesmereUI:ShowInputPopup({
                title = L("Max Duration"),
                message = L("Enter the maximum debuff duration in seconds:"),
                placeholder = now and tostring(now) or "30",
                confirmText = L("Apply"),
                cancelText = L("Cancel"),
                onConfirm = function(text)
                    local n = tonumber(text or "")
                    if n and n > 0 then
                        n = math.floor(n)
                        if n ~= get() then
                            local mf = _G.EllesmereUIFrame
                            local u = EllesmereUI._UndoInputBegin(nil, mf, StepGet, StepSet, "dropdown", values)
                            if u then u.label = "Max Duration" end
                            set(n)
                            if apply then apply() end
                            -- The panel may have been closed under the prompt: nothing
                            -- is recorded while it is closed, so the history goes instead.
                            if mf:IsShown() then EllesmereUI._UndoInputEnd(u) else EllesmereUI._UndoWipe() end
                        end
                    end
                    EllesmereUI:RefreshPage(true)
                end,
                onCancel = function() EllesmereUI:RefreshPage(true) end,
            })
        end,
    }
end

-- Sound dropdown data for a DualRow slot or a cog row: a fresh values table
-- (a click-to-preview speaker icon on every playable row) and the order list.
-- paths / names / order are a catalogue from BuildAlertSoundTables(); left out,
-- they are the Quality of Life alert-sound catalogue (just "None" while it is
-- absent). A path is a sound file or a SoundKit id.
-- Sound preview icon for every sound picker and play button. WoW Forever has no
-- common-icon-sound atlases; its dropdown speaker stands in for both states.
EllesmereUI.SOUND_ICON_ATLAS = C_Texture.GetAtlasInfo("common-icon-sound")
    and "common-icon-sound" or "common-dropdown-icon-sound-on"
EllesmereUI.SOUND_ICON_PRESSED_ATLAS = C_Texture.GetAtlasInfo("common-icon-sound-pressed")
    and "common-icon-sound-pressed" or EllesmereUI.SOUND_ICON_ATLAS

function EllesmereUI.BuildSoundDropdownValues(paths, names, order)
    paths = paths or EllesmereUI._groupDeathSoundPaths or {}
    names = names or EllesmereUI._groupDeathSoundNames or { none = "None" }
    order = order or EllesmereUI._groupDeathSoundOrder or { "none" }
    local values = {}
    for k, v in pairs(names) do values[k] = v end
    values._menuOpts = {
        itemHeight = 26,
        maxTextWidthPct = 0.8,
        searchable = true,
        iconAtlas = function(key)
            if key == "none" or not paths[key] then return nil end
            return EllesmereUI.SOUND_ICON_ATLAS
        end,
        iconPressedAtlas = function(key)
            if key == "none" or not paths[key] then return nil end
            return EllesmereUI.SOUND_ICON_PRESSED_ATLAS
        end,
        iconOnClick = function(key) EllesmereUI.PlaySoundPath(paths[key]) end,
        iconTooltip = function() return "Preview Sound" end,
    }
    return values, order
end

-------------------------------------------------------------------------------
--  Appearance > Text, Bars and Windows: shared row helpers and module card
-------------------------------------------------------------------------------

-- Fresh table per call: DualRow configs must never be shared across rows.
function EllesmereUI.BlankRowCfg() return { type = "label", text = "" } end

function EllesmereUI.ModuleNS(folder) return EllesmereUI._ModuleNS and EllesmereUI._ModuleNS[folder] end

-- The status colors of the rows that compare a setting with a shared one
-- (the Glows rows, the Appearance Per module rows): grey (not compared),
-- green (matches), amber (differs).
EllesmereUI.STATUS_COLORS = {
    grey  = { 0.5, 0.5, 0.5 },
    green = { 0.05, 0.82, 0.62 },
    amber = { 0.88, 0.69, 0.31 },
}

-- A round 8 px status dot on parent in r, g, b (the caller places the frame).
-- Returns the frame and its texture (SetColorTexture repaints it).
local DOT_MASK = "Interface\\AddOns\\EllesmereUI\\media\\portraits\\circle_mask.tga"
function EllesmereUI.MakeStatusDot(parent, r, g, b)
    local PP = EllesmereUI.PanelPP
    local dot = CreateFrame("Frame", nil, parent)
    PP.Size(dot, 8, 8)
    local tex = dot:CreateTexture(nil, "OVERLAY")
    tex:SetAllPoints()
    tex:SetColorTexture(r, g, b, 1)
    local mask = dot:CreateMaskTexture()
    mask:SetTexture(DOT_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(tex)
    tex:AddMaskTexture(mask)
    return dot, tex
end

local function StatusTipEnter(hit)
    local tip = hit._tip
    if type(tip) == "function" then tip = tip() end
    if tip and tip ~= "" then EllesmereUI.ShowWidgetTooltip(hit, tip) end
end
local function StatusTipLeave() EllesmereUI.HideWidgetTooltip() end

-- Custom link row: label on the left, an Open Settings button on the right,
-- jumping to the module page that owns a selection-bound settings family.
-- opts.warn: the label in the warning red, for a setting there that overrides
-- this page. opts.status: a dim line left of the button (row:SetStatus(text)
-- writes it again). opts.dot ({ r, g, b }, with status): a short status word
-- in that color with a round dot left of it, the Glows rows' look, and
-- opts.statusTip its hover text (a string, or a function read at hover);
-- row:SetStatus(text, dot, tip) repaints all three (the Appearance Per module
-- rows). opts.onClick: the button's click in place of the jump (a target
-- read at the click). Returns the next y and the row; row:Relink(label,
-- module, page, section, highlight) aims the same row at another setting.
function EllesmereUI.BuildLinkRow(parent, y, label, module, page, section, highlight, opts)
    local PP = EllesmereUI.PanelPP
    local ROW_H = 40
    local row = CreateFrame("Frame", nil, parent)
    PP.Size(row, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, ROW_H)
    PP.Point(row, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y)
    row._skipRowDivider = true
    EllesmereUI.RowBg(row, parent)

    local lbl = EllesmereUI.MakeFont(row, 13, nil, 1, 1, 1)
    lbl:SetAlpha(0.9)
    lbl:SetPoint("LEFT", row, "LEFT", 20, 0)
    lbl:SetText(EllesmereUI.L(label))
    if opts and opts.warn then lbl:SetTextColor(0.9, 0.3, 0.3) end

    local btn = CreateFrame("Button", nil, row)
    PP.Size(btn, 122, 26)
    btn:SetPoint("RIGHT", row, "RIGHT", -20, 0)
    btn:SetFrameLevel(row:GetFrameLevel() + 2)
    local onClick = opts and opts.onClick
    EllesmereUI.MakeStyledButton(btn, "Open Settings", 11, EllesmereUI.WB_COLOURS, function()
        if onClick then onClick() return end
        EllesmereUI:NavigateToElementSettings(module, page, section, nil, highlight)
    end)
    function row:Relink(l, m, p, s, h)
        lbl:SetText(EllesmereUI.L(l))
        module, page, section, highlight = m, p, s, h
    end

    if opts and opts.status ~= nil and opts.dot then
        -- The word as wide as its text, the dot left of it; the hover over
        -- both shows the tip.
        local st = EllesmereUI.MakeFont(row, 12, nil, 1, 1, 1, 1)
        st:SetPoint("RIGHT", btn, "LEFT", -16, 0)
        st:SetJustifyH("RIGHT")
        st:SetWordWrap(false)
        local dot, dotTex = EllesmereUI.MakeStatusDot(row, 1, 1, 1)
        PP.Point(dot, "RIGHT", st, "LEFT", -8, 0)
        local hit = CreateFrame("Frame", nil, row)
        hit:SetPoint("TOPLEFT", dot, "LEFT", -4, 10)
        hit:SetPoint("BOTTOMRIGHT", st, "RIGHT", 4, -10)
        hit:SetFrameLevel(row:GetFrameLevel() + 2)
        hit:SetScript("OnEnter", StatusTipEnter)
        hit:SetScript("OnLeave", StatusTipLeave)
        function row:SetStatus(text, c, tip)
            c = c or EllesmereUI.STATUS_COLORS.grey
            st:SetText(text or "")
            st:SetTextColor(c[1], c[2], c[3], 1)
            dotTex:SetColorTexture(c[1], c[2], c[3], 1)
            hit._tip = tip
            hit:EnableMouse(tip ~= nil)
        end
        row:SetStatus(opts.status, opts.dot, opts.statusTip)
    elseif opts and opts.status ~= nil then
        local st = EllesmereUI.MakeFont(row, 12, nil, 1, 1, 1, 0.45)
        st:SetPoint("RIGHT", btn, "LEFT", -16, 0)
        st:SetPoint("LEFT", lbl, "RIGHT", 16, 0)
        st:SetJustifyH("RIGHT")
        st:SetWordWrap(false)
        st:SetText(opts.status)
        function row:SetStatus(text) st:SetText(text or "") end
    end

    return y - ROW_H, row
end

-- A row of action cards across the page (icon, title, a short description;
-- the whole card is the click). cards[i] = { icon, title, desc, onClick,
-- accent, hero, iconSize, sizeAlso, pulse } -- accent { r, g, b } tints the icon
-- (and a box's top edge), the theme accent when nil; iconSize (px) draws art
-- that fills more of its canvas smaller, centred in the same slot (the text
-- never moves). By default the cards are equal boxes side by side across
-- opts.width (a fraction of the content width, centred). opts.inline lays
-- them out in ONE line instead: plain text buttons with a thin divider
-- between items, each as wide as its text (sizeAlso { title, desc } also fits
-- the other text a card can switch to), the texts shrinking together when the
-- line would not fit opts.width, centred; a hero card there is a button in
-- the equal cards' boxed look. opts.slots (equal cards): the row is that many
-- columns, the cards filling the first ones, so a grid's last row keeps its
-- card width and lines up on the left. opts.footer (px, inline) leaves that much free
-- under the line for the caller (a link). opts.columns (inline) wraps the
-- items into lines of that many, each column as wide as its widest item (the
-- others centred in it), so the dividers line up; the footer sits under the first line. Returns the new y and the card
-- buttons (in cards order); card:SetCardContent(icon, title, desc) swaps all
-- three in place. An equal card built with pulse = true also takes
-- card:SetPulse(on): a breathing accent outline for an action that wants
-- attention now, animated only while the card shows.
local function BuildInlineRow(parent, y, cards, availW, fullW, footer, cols)
    local PP = EllesmereUI.PanelPP
    local L  = EllesmereUI.L
    local ROW_H, ICON, DIV_GAP, DIV_H = 60, 26, 24, 40
    local TITLE_SZ, DESC_SZ, DESC_GAP = 13, 11, 4
    -- Plain items, and the boxed hero in the equal cards' values (left pad,
    -- icon-to-text gap, right pad, alphas, outline).
    local GAP, ICON_A, TITLE_A, DESC_A = 14, 0.75, 0.9, 0.45
    local BOX_L, BOX_GAP, BOX_R, BOX_ICON_A, BOX_DESC_A, BOX_BRD_A = 24, 20, 14, 0.6, 0.35, 0.12
    local LINE_GAP = 6
    local n = #cards
    cols = math.min(cols or n, n)
    local lines = math.ceil(n / cols)
    local blockH = lines * ROW_H + (lines - 1) * LINE_GAP + (footer or 0)
    local rowFrame = CreateFrame("Frame", nil, parent)

    -- Build each item and measure its text: the wider of its two lines, over
    -- every text it can show.
    local parts, built = {}, {}
    for i = 1, n do
        local spec = cards[i]
        local boxed = spec.hero and true or false
        local p = { boxed = boxed,
            padL = boxed and BOX_L or 0, gap = boxed and BOX_GAP or GAP, padR = boxed and BOX_R or 0,
            iconA = boxed and BOX_ICON_A or ICON_A, descA = boxed and BOX_DESC_A or DESC_A }
        local card = CreateFrame("Button", nil, rowFrame)
        card:SetFrameLevel(rowFrame:GetFrameLevel() + 2)
        local icon = card:CreateTexture(nil, "ARTWORK")
        if icon.SetSnapToPixelGrid then icon:SetSnapToPixelGrid(false); icon:SetTexelSnappingBias(0) end
        icon:SetAlpha(p.iconA)
        local titleFs = EllesmereUI.MakeFont(card, TITLE_SZ, nil, 1, 1, 1, TITLE_A)
        titleFs:SetJustifyH("LEFT")
        titleFs:SetWordWrap(false)
        local descFs = EllesmereUI.MakeFont(card, DESC_SZ, nil, 1, 1, 1, p.descA)
        descFs:SetJustifyH("LEFT")
        descFs:SetWordWrap(true)
        descFs:SetMaxLines(2)
        function card:SetCardContent(iconPath, cardTitle, cardDesc)
            icon:SetTexture(iconPath)
            titleFs:SetText(L(cardTitle))
            descFs:SetText(L(cardDesc))
        end
        local w = 0
        local function Measure(t, d)
            titleFs:SetText(L(t))
            descFs:SetText(L(d))
            w = math.max(w, math.ceil(titleFs:GetStringWidth()), math.ceil(descFs:GetStringWidth()))
        end
        if spec.sizeAlso then Measure(spec.sizeAlso[1], spec.sizeAlso[2]) end
        Measure(spec.title, spec.desc)
        card:SetCardContent(spec.icon, spec.title, spec.desc)
        p.card, p.icon, p.titleFs, p.descFs, p.textW = card, icon, titleFs, descFs, w
        p.fixed = p.padL + ICON + p.gap + p.padR
        parts[i] = p
        built[i] = card
    end

    -- Each column: its widest item, and the most its items need beside text.
    local colW, colFixed = {}, {}
    for i = 1, n do
        local c, p = (i - 1) % cols + 1, parts[i]
        colW[c] = math.max(colW[c] or 0, p.fixed + p.textW)
        colFixed[c] = math.max(colFixed[c] or 0, p.fixed)
    end
    local fixed, sumText = (cols - 1) * (DIV_GAP * 2 + 1), 0
    for c = 1, cols do
        fixed = fixed + colFixed[c]
        sumText = sumText + colW[c] - colFixed[c]
    end
    local scale = 1
    if sumText > 0 and fixed + sumText > availW then
        scale = math.max(0, availW - fixed) / sumText
    end
    local totalW = (cols - 1) * (DIV_GAP * 2 + 1)
    for c = 1, cols do
        colW[c] = colFixed[c] + math.floor((colW[c] - colFixed[c]) * scale)
        totalW = totalW + colW[c]
    end
    for i = 1, n do
        local p = parts[i]
        p.textW = math.min(math.floor(p.textW * scale), colW[(i - 1) % cols + 1] - p.fixed)
    end
    PP.Size(rowFrame, totalW, blockH)
    PP.Point(rowFrame, "TOPLEFT", parent, "TOPLEFT",
        EllesmereUI.CONTENT_PAD + math.floor((fullW - totalW) / 2), y)

    local x, lineY = 0, 0
    for i = 1, n do
        local spec, p = cards[i], parts[i]
        local card, icon, titleFs, descFs, boxed = p.card, p.icon, p.titleFs, p.descFs, p.boxed
        local c = (i - 1) % cols + 1
        if c == 1 and i > 1 then
            x = 0
            lineY = lineY - ROW_H - LINE_GAP - (i == cols + 1 and (footer or 0) or 0)
        end
        if c > 1 then
            local div = rowFrame:CreateTexture(nil, "ARTWORK")
            div:SetColorTexture(1, 1, 1, 0.10)
            div:SetWidth(1)
            div:SetHeight(DIV_H)
            PP.Point(div, "TOPLEFT", rowFrame, "TOPLEFT", x + DIV_GAP, lineY - math.floor((ROW_H - DIV_H) / 2))
            x = x + DIV_GAP * 2 + 1
        end
        local w = p.fixed + p.textW
        PP.Size(card, w, ROW_H)
        PP.Point(card, "TOPLEFT", rowFrame, "TOPLEFT", x + math.floor((colW[c] - w) / 2), lineY)
        x = x + colW[c]

        local iconSz = spec.iconSize or ICON
        icon:SetSize(iconSz, iconSz)
        PP.Point(icon, "LEFT", card, "LEFT", p.padL + math.floor((ICON - iconSz) / 2), 0)
        PP.Point(titleFs, "TOPLEFT", card, "LEFT", p.padL + ICON + p.gap, ICON / 2 + 2)
        titleFs:SetWidth(p.textW)
        PP.Point(descFs, "TOPLEFT", titleFs, "BOTTOMLEFT", 0, -DESC_GAP)
        descFs:SetWidth(p.textW)

        -- The equal cards' box: dark fill, thin outline, an accent top edge.
        local bg, brd, accentLine
        if boxed then
            brd = EllesmereUI.MakeRoundedCard(card, BOX_BRD_A, 0.50, 2)
            bg, accentLine = brd.bg, brd.accent
        end
        -- The accent is read at paint time, so an accent change repaints it.
        local function Paint(hover)
            local ac = spec.accent or EllesmereUI.ELLESMERE_GREEN
            icon:SetVertexColor(ac.r, ac.g, ac.b)
            if boxed then
                accentLine:SetColorTexture(ac.r, ac.g, ac.b, 0.6)
                if hover then bg:SetColorTexture(0.119, 0.111, 0.104, 0.50)
                else bg:SetColorTexture(0.077, 0.068, 0.058, 0.50) end
                brd:SetColor(1, 1, 1, hover and (BOX_BRD_A + 0.10) or BOX_BRD_A)
            end
        end
        Paint(false)
        if not spec.accent then
            EllesmereUI.RegisterWidgetRefresh(function() Paint(card:IsMouseOver()) end)
        end
        -- The labels' resting alpha is their text color's (MakeFont), so the
        -- hover moves that alpha, never the region's: a leave puts back exactly
        -- the look a new card has.
        card:SetScript("OnEnter", function()
            Paint(true)
            icon:SetAlpha(boxed and (BOX_ICON_A + 0.25) or 1)
            titleFs:SetTextColor(1, 1, 1, 1)
            if not boxed then descFs:SetTextColor(1, 1, 1, DESC_A + 0.15) end
        end)
        card:SetScript("OnLeave", function()
            Paint(false)
            icon:SetAlpha(p.iconA)
            titleFs:SetTextColor(1, 1, 1, TITLE_A)
            descFs:SetTextColor(1, 1, 1, p.descA)
        end)
        if spec.onClick then card:SetScript("OnClick", spec.onClick) end
    end
    return y - blockH, built
end

function EllesmereUI.BuildActionCardRow(parent, y, cards, opts)
    local PP = EllesmereUI.PanelPP
    local L  = EllesmereUI.L
    local n = #cards
    local fullW = parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2
    local totalW = (opts and opts.width) and math.floor(fullW * opts.width) or fullW
    if opts and opts.inline then
        return BuildInlineRow(parent, y, cards, totalW, fullW, opts.footer, opts.columns)
    end

    local CARD_H, CARD_GAP = 66, 14
    local M = { icon = 26, iconX = 24, title = 13, titleGap = 20, titleY = 2,
                desc = 11, descGap = 4, descA = 0.35, pad = 14 }
    -- opts.tight: less room round the icon, so four cards keep one-line texts
    if opts and opts.tight then M.iconX, M.titleGap, M.pad = 16, 14, 6 end
    local left = EllesmereUI.CONTENT_PAD + math.floor((fullW - totalW) / 2)
    -- opts.slots: the row is that many equal columns, the cards filling the
    -- first ones from the left (a grid's short last row keeps its card width).
    local slots = math.max(n, (opts and opts.slots) or n)
    local cardW = math.floor((totalW - CARD_GAP * (slots - 1)) / slots)

    local rowFrame = CreateFrame("Frame", nil, parent)
    PP.Size(rowFrame, totalW, CARD_H)
    PP.Point(rowFrame, "TOPLEFT", parent, "TOPLEFT", left, y)

    local built = {}
    for i = 1, n do
        local spec = cards[i]
        local ac = spec.accent or EllesmereUI.ELLESMERE_GREEN
        local card = CreateFrame("Button", nil, rowFrame)
        PP.Size(card, cardW, CARD_H)
        PP.Point(card, "TOPLEFT", rowFrame, "TOPLEFT", (i - 1) * (cardW + CARD_GAP), 0)
        card:SetFrameLevel(rowFrame:GetFrameLevel() + 2)

        local BRD_A = 0.12
        -- Card look with the accent top edge (EllesmereUI_RoundedCorners.lua).
        local brd = EllesmereUI.MakeRoundedCard(card, BRD_A, 0.50, 2)
        local bg = brd.bg
        brd.accent:SetColorTexture(ac.r, ac.g, ac.b, 0.6)

        local ICON_A, TITLE_A = 0.6, 0.9
        local icon = card:CreateTexture(nil, "ARTWORK")
        icon:SetVertexColor(ac.r, ac.g, ac.b)
        icon:SetAlpha(ICON_A)
        if icon.SetSnapToPixelGrid then icon:SetSnapToPixelGrid(false); icon:SetTexelSnappingBias(0) end

        -- Icon on the left, title and description to its right.
        local iconSz = spec.iconSize or M.icon
        icon:SetSize(iconSz, iconSz)
        PP.Point(icon, "LEFT", card, "LEFT", M.iconX + math.floor((M.icon - iconSz) / 2), 0)
        local titleFs = EllesmereUI.MakeFont(card, M.title, nil, 1, 1, 1, TITLE_A)
        -- Off the icon slot, not the icon, so every card's text lines up.
        PP.Point(titleFs, "TOPLEFT", card, "LEFT", M.iconX + M.icon + M.titleGap, M.icon / 2 + M.titleY)
        PP.Point(titleFs, "RIGHT", card, "RIGHT", -M.pad, 0)
        titleFs:SetJustifyH("LEFT")
        titleFs:SetWordWrap(false)
        local descFs = EllesmereUI.MakeFont(card, M.desc, nil, 1, 1, 1, M.descA)
        PP.Point(descFs, "TOPLEFT", titleFs, "BOTTOMLEFT", 0, -M.descGap)
        PP.Point(descFs, "RIGHT", card, "RIGHT", -M.pad, 0)
        descFs:SetJustifyH("LEFT")
        -- Two lines at most: a narrow card is short of room in longer languages.
        descFs:SetWordWrap(true)
        descFs:SetMaxLines(2)

        function card:SetCardContent(iconPath, cardTitle, cardDesc)
            icon:SetTexture(iconPath)
            titleFs:SetText(L(cardTitle))
            descFs:SetText(L(cardDesc))
        end
        card:SetCardContent(spec.icon, spec.title, spec.desc)

        -- spec.disabled (a function, as the widget rows take it) dims the card to
        -- 0.3 and drops its click while it answers true; spec.disabledTooltip
        -- (with rawTooltip / requireState) shows on hover through
        -- ResolveDisabledTip. Re-read on every page refresh, and by
        -- card:RefreshDisabled() for a page that refreshes on events of its own.
        local off = false
        function card:RefreshDisabled()
            off = spec.disabled ~= nil and spec.disabled() and true or false
            card:SetAlpha(off and 0.3 or 1)
        end
        if spec.disabled then
            card:RefreshDisabled()
            EllesmereUI.RegisterWidgetRefresh(function() card:RefreshDisabled() end)
        end

        -- The pulse outline is built with the card whenever it is asked for,
        -- so a kept page hands it back in order; it stays hidden until
        -- SetPulse turns it on, and its fade plays only while it shows.
        local pulse
        if spec.pulse then
            pulse = CreateFrame("Frame", nil, card)
            pulse:SetAllPoints(card)
            pulse:SetFrameLevel(card:GetFrameLevel() + 3)
            pulse:EnableMouse(false)
            pulse:Hide()
            pulse._ring = EllesmereUI.MakeRoundedBorder(pulse, ac.r, ac.g, ac.b, 1, nil, nil, nil, 2)
            local breathe = pulse:CreateAnimationGroup()
            breathe:SetLooping("BOUNCE")
            local fade = breathe:CreateAnimation("Alpha")
            fade:SetFromAlpha(1)
            fade:SetToAlpha(0.2)
            fade:SetDuration(0.9)
            fade:SetSmoothing("IN_OUT")
            pulse:SetScript("OnShow", function() breathe:Play() end)
            pulse:SetScript("OnHide", function() breathe:Stop() end)
        end
        function card:SetPulse(on)
            if not pulse then return end
            if on then
                local live = spec.accent or EllesmereUI.ELLESMERE_GREEN
                pulse._ring:SetColor(live.r, live.g, live.b, 1)
            end
            pulse:SetShown(on and true or false)
        end

        -- The title's resting alpha is its text color's (as BuildInlineRow's).
        card:SetScript("OnEnter", function()
            if off then
                local tip = EllesmereUI.ResolveDisabledTip(spec)
                if tip then EllesmereUI.ShowWidgetTooltip(card, tip) end
                return
            end
            bg:SetColorTexture(0.119, 0.111, 0.104, 0.50)
            brd:SetColor(1, 1, 1, BRD_A + 0.10)
            titleFs:SetTextColor(1, 1, 1, 1)
            icon:SetAlpha(ICON_A + 0.25)
        end)
        card:SetScript("OnLeave", function()
            if spec.disabled then EllesmereUI.HideWidgetTooltip() end
            bg:SetColorTexture(0.077, 0.068, 0.058, 0.50)
            brd:SetColor(1, 1, 1, BRD_A)
            titleFs:SetTextColor(1, 1, 1, TITLE_A)
            icon:SetAlpha(ICON_A)
        end)
        if spec.onClick then
            local onClick = spec.onClick
            card:SetScript("OnClick", spec.disabled and function(...)
                if not off then onClick(...) end
            end or onClick)
        end
        built[i] = card
    end
    return y - CARD_H, built
end

-- Note row: a dim aside (inside a card when its module is disabled, under a
-- row). opts.banner: the section banner look (row background, brighter text,
-- up to two lines), for a note the player must read before the rows below.
-- opts.warn: a warning, one centred line in the warning red (BuildLinkRow's),
-- a size larger than the aside, for a note at the top of a page.
-- opts.button: { text, onClick }, a styled button at the banner's right end
-- (the label stops short of it): the Appearance look tabs' style banner and
-- its Open Style. The button is as wide as its label needs, 122 at least.
-- Banner only: opts.icon, a 16 px icon at the banner's left with the label
-- after it (the info icon of a page's top notes); opts.color { r, g, b, a },
-- the label's and the icon's color in place of white at 0.6 (the warning red
-- for a banner that warns); opts.maxLines (2), the lines the label may wrap
-- to, the banner 14 taller per line past two; opts.size, the label's font size
-- in place of 12; opts.onClick, the whole banner is the click (a pointer to
-- another page, its link words in the accent inside the text): the label and
-- icon at full strength while hovered.
-- text may be a function returning the (translated) line,
-- read at build and again on every page refresh: a line that names live state
-- (the Appearance look tabs' active theme). The search prebuild never calls it.
function EllesmereUI.BuildNoteRow(parent, y, text, opts)
    local banner = opts and opts.banner
    local warn = opts and opts.warn
    local button = banner and opts.button
    local maxLines = banner and math.max(2, opts.maxLines or 2) or 1
    local ROW_H = banner and (40 + (maxLines - 2) * 14) or 34
    -- The search prebuild only indexes rows: same y advance, no frames.
    if EllesmereUI._prebuilding then return y - ROW_H end
    local PP = EllesmereUI.PanelPP
    local row = CreateFrame("Frame", nil, parent)
    PP.Size(row, parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2, ROW_H)
    PP.Point(row, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y)
    row._skipRowDivider = true
    if banner then EllesmereUI.RowBg(row, parent) end
    local lbl = EllesmereUI.MakeFont(row, (banner and opts.size) or (warn and 13 or 12), nil, 1, 1, 1)
    local live = type(text) == "function"
    local function Paint()
        if live then lbl:SetText(text() or "") else lbl:SetText(EllesmereUI.L(text)) end
    end
    if live then EllesmereUI.RegisterWidgetRefresh(Paint) end
    if warn then
        lbl:SetTextColor(0.9, 0.3, 0.3)
        lbl:SetPoint("CENTER", row, "CENTER", 0, 0)
        Paint()
        return y - ROW_H
    end
    lbl:SetAlpha(banner and 0.6 or 0.45)
    local textLeft = 20
    local ico
    if banner then
        local col = opts.color
        if col then
            lbl:SetTextColor(col.r, col.g, col.b)
            lbl:SetAlpha(col.a or 0.6)
        end
        if opts.icon then
            ico = row:CreateTexture(nil, "ARTWORK")
            PP.Size(ico, 16, 16)
            PP.Point(ico, "LEFT", row, "LEFT", 20, 0)
            PP.DisablePixelSnap(ico)
            ico:SetTexture(opts.icon)
            ico:SetVertexColor(col and col.r or 1, col and col.g or 1, col and col.b or 1, lbl:GetAlpha())
            textLeft = 20 + 16 + 10
        end
    end
    lbl:SetPoint("LEFT", row, "LEFT", textLeft, 0)
    local rightPad = 20
    if button then
        local btn = CreateFrame("Button", nil, row)
        PP.Size(btn, 122, 26)
        btn:SetPoint("RIGHT", row, "RIGHT", -20, 0)
        btn:SetFrameLevel(row:GetFrameLevel() + 2)
        local _, _, btnLbl = EllesmereUI.MakeStyledButton(btn, button.text, 11, EllesmereUI.WB_COLOURS, button.onClick)
        local bw = math.max(122, math.ceil(btnLbl:GetStringWidth() or 0) + 28)
        if bw > 122 then PP.Size(btn, bw, 26) end
        rightPad = 20 + bw + 18
    end
    if banner then
        lbl:SetPoint("RIGHT", row, "RIGHT", -rightPad, 0)
        lbl:SetJustifyH("LEFT")
        lbl:SetWordWrap(true)
        lbl:SetMaxLines(maxLines)
        local onClick = opts.onClick
        if onClick then
            local rest, col = lbl:GetAlpha(), opts.color
            local function Hot(on)
                local a = on and 1 or rest
                lbl:SetAlpha(a)
                -- the icon's strength is its vertex alpha (set above)
                if ico then ico:SetVertexColor(col and col.r or 1, col and col.g or 1, col and col.b or 1, a) end
            end
            row:EnableMouse(true)
            row:SetScript("OnEnter", function() Hot(true) end)
            row:SetScript("OnLeave", function() Hot(false) end)
            row:SetScript("OnMouseUp", function(self, mouseButton)
                if mouseButton == "LeftButton" and self:IsMouseOver() then onClick(self) end
            end)
        end
    end
    Paint()
    return y - ROW_H
end

-- A text link in the accent: the text is the click (a hit rect a little past
-- it), resting at 0.7 of the accent and full while hovered, and it follows a
-- live accent change. opts: size (12), color ({ r, g, b } in place of the
-- accent: the error red { 1, 0.3, 0.3 } for a delete), tip (a hover tooltip),
-- onEnter / onLeave (run after its own), restAlpha (0.7: the text's alpha at
-- rest), hotColor ({ r, g, b } while hovered, in place of the color at full),
-- dashed (a dashed underline in the color, lighter while hovered: a link inside
-- a line of text of the same color). The caller places it; link.fs is its
-- text. Returns nil during the search prebuild.
function EllesmereUI.BuildAccentLink(parent, text, onClick, opts)
    if EllesmereUI._prebuilding then return end
    opts = opts or {}
    local EG, col = EllesmereUI.ELLESMERE_GREEN, opts.color
    local link = CreateFrame("Button", nil, parent)
    link:SetFrameLevel(parent:GetFrameLevel() + 2)
    local fs = EllesmereUI.MakeFont(link, opts.size or 12)
    fs:SetText(EllesmereUI.L(text))
    fs:SetPoint("CENTER")
    link:SetSize(math.ceil(fs:GetStringWidth()) + 2, (opts.size or 12) + 4)
    link:SetHitRectInsets(-3, -3, -4, -4)
    link.fs = fs
    local dashes
    if opts.dashed then
        local PP = EllesmereUI.PanelPP
        local DASH, GAP = 3, 2
        local lineW = math.floor(fs:GetStringWidth())
        dashes = {}
        for dx = 0, lineW - DASH, DASH + GAP do
            local dash = link:CreateTexture(nil, "ARTWORK")
            PP.Size(dash, DASH, 1)
            PP.Point(dash, "TOPLEFT", fs, "BOTTOMLEFT", dx, -1)
            dashes[#dashes + 1] = dash
        end
    end
    local hot = false
    local function Paint()
        local a = hot and 1 or (opts.restAlpha or 0.7)
        local r, g, b
        if col then r, g, b = col[1], col[2], col[3] else r, g, b = EG.r, EG.g, EG.b end
        local hc = hot and opts.hotColor
        if hc then fs:SetTextColor(hc[1], hc[2], hc[3], 1) else fs:SetTextColor(r, g, b, a) end
        if dashes then
            for i = 1, #dashes do dashes[i]:SetColorTexture(r, g, b, hot and 0.6 or 1) end
        end
    end
    Paint()
    link:SetScript("OnEnter", function(self)
        hot = true; Paint()
        if opts.tip then EllesmereUI.ShowWidgetTooltip(self, opts.tip) end
        if opts.onEnter then opts.onEnter(self) end
    end)
    link:SetScript("OnLeave", function(self)
        hot = false; Paint()
        if opts.tip then EllesmereUI.HideWidgetTooltip() end
        if opts.onLeave then opts.onLeave(self) end
    end)
    link:SetScript("OnClick", function(self)
        if opts.tip then EllesmereUI.HideWidgetTooltip() end
        onClick(self)
    end)
    EllesmereUI.RegisterWidgetRefresh(Paint)
    return link
end

local MC_ARROW_DOWN = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-down3.png"
local MC_ARROW_UP   = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-up3.png"
local MC_HEADER_H   = 54
local MC_CARD_GAP   = 14

-- One expandable module card (adapted from the Window Skins card). opts:
-- enabled, expanded (session table keyed by tile.key), descW,
-- glyph(hdr, enabled) builds the left glyph, headerDD(hdr) -> dd or nil,
-- searchDesc: what search indexes (and the header's section name carries) in
-- place of tile.desc, for a card whose description is live (a count);
-- noSearch: the header is no search entry (a card that holds no settings);
-- onDelete: a trash button left of the arrow that removes the whole card
-- (the caller confirms), deleteTip its tooltip.
-- links: in place of the trash, text links left of the arrow
-- ({ text, onClick, tip, color } each, BuildAccentLink), the last nearest
-- the arrow, with a divider between them.
-- A disabled module's card is inert: dimmed header, tag and tooltip only.
-- Sets tile._hdr and tile._descFS (the header and its description line)
-- before tile.buildContent runs, for content that updates the header.
function EllesmereUI.BuildModuleCard(parent, y, W, tile, opts)
    local PP = EllesmereUI.PanelPP
    local EG = EllesmereUI.ELLESMERE_GREEN
    local L  = EllesmereUI.L
    local enabled = opts.enabled
    local expanded = enabled and opts.expanded[tile.key]
    local cardTop = y
    local brd

    -- Explicit size + single TOPLEFT anchor (the widget contract; see the
    -- Window Skins card for why a second point would zero the width).
    -- The index pass makes no frame: tile._hdr and tile._descFS stay nil there.
    local cardW = parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2
    local hdr = not EllesmereUI._prebuilding and CreateFrame("Button", nil, parent) or nil
    if hdr then
        PP.Size(hdr, cardW, MC_HEADER_H)
        PP.Point(hdr, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y)
        hdr:SetFrameLevel(parent:GetFrameLevel() + 3)
    end

    -- The header is its own pseudo-section, so searching the module name
    -- lands on the card; each page's deep-link pre-hook expands cards first.
    local sDesc = opts.searchDesc
    if sDesc == nil then sDesc = tile.desc or "" end
    local searchName = tile.display .. " " .. sDesc
    if hdr and not opts.noSearch then
        hdr._isSectionHeader = true
        hdr._sectionName = searchName
        local searchNameLoc = L(tile.display) .. " " .. L(sDesc)
        if searchNameLoc ~= searchName then hdr._sectionNameLoc = searchNameLoc end
    end
    if EllesmereUI._RegisterSearchEntry and not opts.noSearch then
        local titleLoc = L(tile.display)
        local descSearch = sDesc
        local descLoc = L(sDesc)
        if descLoc ~= descSearch then descSearch = descSearch .. " " .. descLoc end
        EllesmereUI._RegisterSearchEntry(tile.display,
            titleLoc ~= tile.display and titleLoc or nil,
            descSearch,
            EllesmereUI._buildingModule, EllesmereUI._buildingPage,
            searchName, nil, nil, true)
    end

    -- The index pass reads the header entry and an open card's rows; the rest is chrome.
    if not hdr then
        y = y - MC_HEADER_H
        if expanded then y = tile.buildContent(parent, y - 8, W, tile) - 8 end
        return y - MC_CARD_GAP
    end

    -- The header hover fill sits on the card (built below), inside its corners.
    local hbg

    opts.glyph(hdr, enabled)

    local title = EllesmereUI.MakeFont(hdr, 14, nil, 1, 1, 1, 0.9)
    PP.Point(title, "TOPLEFT", hdr, "TOPLEFT", 50, -12)
    title:SetText(L(tile.display))

    local desc = EllesmereUI.MakeFont(hdr, 11, nil, 1, 1, 1, 0.42)
    PP.Point(desc, "TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    desc:SetWidth(opts.descW)
    desc:SetJustifyH("LEFT")
    desc:SetWordWrap(false)
    desc:SetText(L(tile.desc or ""))
    tile._hdr, tile._descFS = hdr, desc

    if not enabled then
        title:SetAlpha(0.4)
        desc:SetAlpha(0.22)
    end

    local chev
    if enabled then
        chev = hdr:CreateTexture(nil, "OVERLAY")
        PP.Size(chev, 16, 16)
        PP.Point(chev, "RIGHT", hdr, "RIGHT", -16, 0)
        chev:SetTexture(expanded and MC_ARROW_UP or MC_ARROW_DOWN)
        chev:SetAlpha(0.45)
        if expanded then chev:SetVertexColor(EG.r, EG.g, EG.b) end
    end

    local dd = enabled and opts.headerDD and opts.headerDD(hdr)

    local strip
    -- The title's resting alpha is its text color's (MakeFont), so the hover
    -- moves that alpha: a leave puts back exactly the look a new card has.
    local function ApplyHeaderHover()
        hbg:SetColorTexture(1, 1, 1, 0.05)
        title:SetTextColor(1, 1, 1, 1)
        if chev then chev:SetAlpha(0.85) end
        if brd then brd:SetColor(1, 1, 1, 0.22) end
    end
    local function ClearHeaderHover()
        if hdr:IsMouseOver() then return end
        hbg:SetColorTexture(0, 0, 0, 0)
        title:SetTextColor(1, 1, 1, 0.9)
        if chev then chev:SetAlpha(0.45) end
        if brd then brd:SetColor(1, 1, 1, expanded and 0.16 or 0.12) end
    end
    if enabled then
        hdr:SetScript("OnEnter", ApplyHeaderHover)
        hdr:SetScript("OnLeave", ClearHeaderHover)
        if dd then
            dd:HookScript("OnEnter", ApplyHeaderHover)
            dd:HookScript("OnLeave", ClearHeaderHover)
        end
        hdr:SetScript("OnClick", function()
            opts.expanded[tile.key] = not opts.expanded[tile.key]
            EllesmereUI:RefreshPage(true)
        end)
        -- The trash, in the manager tiles' look (Player Aura Bars' sidebar);
        -- it keeps the header lit while the pointer is on it.
        if opts.onDelete then
            local del = CreateFrame("Button", nil, hdr)
            PP.Size(del, 16, 16)
            PP.Point(del, "RIGHT", chev, "LEFT", -10, 0)
            del:SetFrameLevel(hdr:GetFrameLevel() + 2)
            local delTex = del:CreateTexture(nil, "OVERLAY")
            delTex:SetAllPoints()
            EllesmereUI.SetDeleteIcon(delTex)
            delTex:SetDesaturated(true)
            delTex:SetVertexColor(0.75, 0.75, 0.75)
            del:SetAlpha(0.5)
            del:SetScript("OnEnter", function(self)
                self:SetAlpha(0.9)
                ApplyHeaderHover()
                if opts.deleteTip then EllesmereUI.ShowWidgetTooltip(self, opts.deleteTip) end
            end)
            del:SetScript("OnLeave", function(self)
                self:SetAlpha(0.5)
                ClearHeaderHover()
                EllesmereUI.HideWidgetTooltip()
            end)
            del:SetScript("OnClick", function()
                EllesmereUI.HideWidgetTooltip()
                opts.onDelete()
            end)
        elseif opts.links then
            -- Right to left from the arrow; they keep the header lit too.
            local prev, gap = chev, 12
            for i = #opts.links, 1, -1 do
                local spec = opts.links[i]
                local link = EllesmereUI.BuildAccentLink(hdr, spec.text, spec.onClick,
                    { tip = spec.tip, color = spec.color, onEnter = ApplyHeaderHover, onLeave = ClearHeaderHover })
                PP.Point(link, "RIGHT", prev, "LEFT", -gap, 0)
                prev, gap = link, 6
                if i > 1 then
                    local bar = EllesmereUI.MakeFont(hdr, 12, nil, 1, 1, 1, 0.25)
                    bar:SetText("|")
                    PP.Point(bar, "RIGHT", link, "LEFT", -6, 0)
                    prev = bar
                end
            end
        end
    else
        local tag = EllesmereUI.MakeFont(hdr, 11, nil, 1, 1, 1)
        tag:SetAlpha(0.3)
        PP.Point(tag, "RIGHT", hdr, "RIGHT", -16, 0)
        tag:SetText(L("Module Disabled"))
        hdr:SetScript("OnEnter", function(self)
            EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.Lf("Enable %1$s to edit these settings.", L(tile.display)))
        end)
        hdr:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
    end

    y = y - MC_HEADER_H

    if expanded then
        local div = hdr:CreateTexture(nil, "ARTWORK")
        div:SetColorTexture(1, 1, 1, 0.07)
        div:SetHeight(1)
        PP.Point(div, "BOTTOMLEFT", hdr, "BOTTOMLEFT", 1, 0)
        PP.Point(div, "BOTTOMRIGHT", hdr, "BOTTOMRIGHT", -1, 0)
        PP.DisablePixelSnap(div)

        y = y - 8
        y = tile.buildContent(parent, y, W, tile)
        y = y - 8
    end

    -- Card background + border spanning header and expanded content (header
    -- child so inline search re-flows it with the header; see WS card notes).
    local bg = CreateFrame("Frame", nil, hdr)
    bg:SetFrameLevel(parent:GetFrameLevel())
    PP.Size(bg, cardW, cardTop - y)
    PP.Point(bg, "TOPLEFT", hdr, "TOPLEFT", 0, 0)
    brd = EllesmereUI.MakeRoundedCard(bg, expanded and 0.16 or 0.12)
    hbg = bg:CreateTexture(nil, "BACKGROUND", nil, 1)
    hbg:SetAllPoints(hdr)
    hbg:SetColorTexture(0, 0, 0, 0)
    brd:Clip(hbg)

    strip = bg:CreateTexture(nil, "ARTWORK")
    brd:Clip(strip)
    strip:SetWidth(2)
    if enabled then
        strip:SetColorTexture(EG.r, EG.g, EG.b, 0.7)
    else
        strip:SetColorTexture(1, 1, 1, 0.10)
    end
    PP.Point(strip, "TOPLEFT", hdr, "TOPLEFT", 1, -1)
    PP.Point(strip, "BOTTOMLEFT", hdr, "BOTTOMLEFT", 1, 1)
    if strip.SetSnapToPixelGrid then strip:SetSnapToPixelGrid(false); strip:SetTexelSnappingBias(0) end
    -- The accent parts follow a live accent change (it refreshes the shown page).
    if enabled then
        EllesmereUI.RegisterWidgetRefresh(function()
            strip:SetColorTexture(EG.r, EG.g, EG.b, 0.7)
            if chev and expanded then chev:SetVertexColor(EG.r, EG.g, EG.b) end
        end)
    end

    return y - MC_CARD_GAP
end

-------------------------------------------------------------------------------
--  Manager-page parts (Buff Manager, Debuff Manager, Player Aura Bars)
-------------------------------------------------------------------------------
-- A list's control while Compare previews an entry of the other profile (the
-- preview's cover takes its clicks) or peeks at one it lacks: pale.
function EllesmereUI.DimInPreview(btn, alpha)
    if EllesmereUI.ComparePreviewing and (EllesmereUI.ComparePreviewing() or EllesmereUI.ComparePeekGone()) then
        btn:SetAlpha(alpha or 0.35)
    end
end

-- Sidebar tile. opts: width, fontPath, title, subtitle | subtitleFn, icon | iconFn
-- (the Fn forms re-read on every page widget refresh) | iconApply(tex) (paints
-- the icon itself, no crop), statusDot ({ r, g, b }: 8px dot, top right, left of
-- the toggle pill when shown), posText, selected,
-- enabled, showToggle, dimmed, inheritedTooltip, tooltip (a plain hover
-- tooltip, source text: the tooltip translates it),
-- onSelect(), onToggle(newState), onDelete(), onEdit(), onContext(tile),
-- height (66), textRight (-52), titleUnclamped, editSize (16), editTooltip,
-- editSnap (keep pixel snapping on the pencil), inherited (the look of an
-- inherited tile without its tooltip), ghost (its colour). Returns height, tile.
function EllesmereUI.BuildManagerTile(parentFrame, y, opts)
    local fontPath = opts.fontPath
    local PP = EllesmereUI.PanelPP
    local TILE_H = opts.height or 66
    local IR, IG, IB = 0.55, 0.72, 1
    local G = opts.ghost   -- Compare: an entry only in the other profile, in its colour
    local tile = CreateFrame("Button", nil, parentFrame)
    tile:SetSize(opts.width, TILE_H)
    tile:SetPoint("TOPLEFT", parentFrame, "TOPLEFT", 0, y)
    tile:SetFrameLevel(parentFrame:GetFrameLevel() + 1)

    local bg = tile:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    if G and opts.selected then bg:SetColorTexture(G[1], G[2], G[3], 0.13)
    else bg:SetColorTexture(1, 1, 1, opts.selected and 0.06 or 0) end

    if opts.selected then
        local accent = tile:CreateTexture(nil, "ARTWORK", nil, 2)
        accent:SetSize(2, TILE_H)
        accent:SetPoint("TOPLEFT", tile, "TOPLEFT", 0, 0)
        if G then
            accent:SetColorTexture(G[1], G[2], G[3], 1)
        elseif opts.inheritedTooltip then
            accent:SetColorTexture(IR, IG, IB, 1)
        else
            local ac = EllesmereUI.ELLESMERE_GREEN
            accent:SetColorTexture(ac.r, ac.g, ac.b, 1)
        end
    elseif opts.inheritedTooltip or opts.inherited then
        local edge = tile:CreateTexture(nil, "ARTWORK", nil, 2)
        edge:SetSize(2, TILE_H)
        edge:SetPoint("TOPLEFT", tile, "TOPLEFT", 0, 0)
        if G then edge:SetColorTexture(G[1], G[2], G[3], 0.45)
        else edge:SetColorTexture(IR, IG, IB, 0.45) end
    end

    local textX = 12
    local titleY = -10
    -- A status dot beside the toggle pill pushes the text further in.
    local textRight = opts.textRight or ((opts.showToggle and opts.statusDot) and -60 or -52)

    if opts.icon or opts.iconFn or opts.iconApply then
        local ICON_SZ = 36
        local iconFrame = CreateFrame("Frame", nil, tile)
        iconFrame:SetSize(ICON_SZ, ICON_SZ)
        iconFrame:SetPoint("TOPLEFT", tile, "TOPLEFT", 8, -8)
        iconFrame:SetFrameLevel(tile:GetFrameLevel() + 1)
        local iconTex = iconFrame:CreateTexture(nil, "ARTWORK")
        iconTex:SetAllPoints()
        if opts.iconApply then
            opts.iconApply(iconTex)
        else
            iconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            iconTex:SetTexture(opts.iconFn and opts.iconFn() or opts.icon)
        end
        if opts.iconFn then
            EllesmereUI.RegisterWidgetRefresh(function() iconTex:SetTexture(opts.iconFn()) end)
        end
        if G and not opts.selected then iconTex:SetAlpha(0.38) end
        tile._cmpIcon = iconTex   -- pale beside a struck name (Compare)
        local iconBdr = CreateFrame("Frame", nil, iconFrame)
        iconBdr:SetAllPoints()
        iconBdr:SetFrameLevel(iconFrame:GetFrameLevel() + 1)
        PP.CreateBorder(iconBdr, 0, 0, 0, 0.6, 1)
        textX = 8 + ICON_SZ + 8
        titleY = -8
    end

    local title = tile:CreateFontString(nil, "OVERLAY")
    title:SetFont(fontPath, 13, "")
    title:SetPoint("TOPLEFT", tile, "TOPLEFT", textX, titleY)
    if not opts.posText and not opts.titleUnclamped then
        title:SetPoint("RIGHT", tile, "RIGHT", textRight, 0)
    end
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText(opts.title or "")
    if opts.inheritedTooltip then
        title:SetTextColor(IR, IG, IB)
    elseif G then
        title:SetTextColor(G[1], G[2], G[3])
    else
        title:SetTextColor(1, 1, 1)
    end

    if opts.posText then
        local posFS = tile:CreateFontString(nil, "OVERLAY")
        posFS:SetPoint("LEFT", title, "RIGHT", 4, 0)
        posFS:SetPoint("RIGHT", tile, "RIGHT", textRight, 0)
        posFS:SetFont(fontPath, 11, "")
        posFS:SetJustifyH("LEFT")
        posFS:SetWordWrap(false)
        posFS:SetText(opts.posText)
        posFS:SetTextColor(0.75, 0.75, 0.75, 0.65)
    end

    tile._cmpTitle, tile._cmpSub = title, title   -- Compare: struck; its "Only in" line goes under
    if opts.subtitle or opts.subtitleFn then
        local sub = tile:CreateFontString(nil, "OVERLAY")
        tile._cmpSub = sub
        sub:SetFont(fontPath, 11, "")
        sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
        sub:SetPoint("RIGHT", tile, "RIGHT", textRight, 0)
        sub:SetJustifyH("LEFT")
        sub:SetWordWrap(false)
        sub:SetText(opts.subtitleFn and opts.subtitleFn() or opts.subtitle)
        if opts.inheritedTooltip or opts.inherited then
            sub:SetTextColor(IR, IG, IB, G and opts.selected and 1 or 0.55)
        elseif G then
            sub:SetTextColor(G[1], G[2], G[3], 0.6)
        else
            sub:SetTextColor(0.4, 0.4, 0.4)
        end
        -- Re-read on every non-force RefreshPage (a full rebuild would close
        -- an open checkbox dropdown in the detail pane).
        if opts.subtitleFn then
            EllesmereUI.RegisterWidgetRefresh(function() sub:SetText(opts.subtitleFn()) end)
        end
    end

    local tipText = opts.inheritedTooltip or opts.tooltip
    tile:SetScript("OnEnter", function()
        if not opts.selected then bg:SetColorTexture(1, 1, 1, 0.04) end
        if tipText then
            EllesmereUI.ShowWidgetTooltip(tile, tipText)
        end
    end)
    tile:SetScript("OnLeave", function()
        bg:SetColorTexture(1, 1, 1, opts.selected and 0.06 or 0)
        if tipText then
            EllesmereUI.HideWidgetTooltip()
        end
    end)
    tile:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    tile:SetScript("OnClick", function(self, btn)
        if btn == "RightButton" then
            if opts.onContext then opts.onContext(tile) end
            return
        end
        if opts.onSelect then opts.onSelect() end
    end)

    if opts.showToggle then
        local toggleH = 16
        local toggleBtn = CreateFrame("Button", nil, tile)
        toggleBtn:SetSize(32, toggleH)
        toggleBtn:SetPoint("TOPRIGHT", tile, "TOPRIGHT", -8, -8)
        toggleBtn:SetFrameLevel(tile:GetFrameLevel() + 2)
        -- Inherited rows: the pill is the per-spec control and stays
        -- full-brightness when the row dims.
        if opts.inheritedTooltip and toggleBtn.SetIgnoreParentAlpha then
            toggleBtn:SetIgnoreParentAlpha(true)
        end
        -- Pill and knob on a pixel layer, as the settings toggle draws them.
        local on = opts.enabled and true or false
        local L = EllesmereUI.MakePixelLayer(toggleBtn, EllesmereUI.TogglePillFit)
        local toggleBg = L._frame:CreateTexture(nil, "BACKGROUND")
        toggleBg:SetAllPoints(L._frame)
        local toggleKnob = L._frame:CreateTexture(nil, "ARTWORK")
        L.track, L.knob, L.pad = toggleBg, toggleKnob, 2
        L.apply = function()
            local pad = L.padPx
            toggleKnob:ClearAllPoints()
            toggleKnob:SetPoint("TOPLEFT", L._frame, "TOPLEFT", on and (L.wp - pad - L.d) or pad, -pad)
        end
        L:Fit()
        if on then
            local acr, acg, acb = EllesmereUI.ResolveActiveAccent()
            toggleBg:SetVertexColor(acr, acg, acb, 1)
            toggleKnob:SetVertexColor(1, 1, 1, 1)
        else
            toggleBg:SetVertexColor(0.25, 0.25, 0.25, 1)
            toggleKnob:SetVertexColor(0.5, 0.5, 0.5, 1)
        end
        toggleBtn:SetScript("OnClick", function()
            if opts.onToggle then opts.onToggle(not opts.enabled) end
        end)
        EllesmereUI.DimInPreview(toggleBtn)
    end

    local delBtn
    if opts.onDelete then
        delBtn = CreateFrame("Button", nil, tile)
        delBtn:SetSize(16, 16)
        delBtn:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -8, 6)
        delBtn:SetFrameLevel(tile:GetFrameLevel() + 2)
        local delTex = delBtn:CreateTexture(nil, "OVERLAY")
        delTex:SetAllPoints()
        EllesmereUI.SetDeleteIcon(delTex)
        delTex:SetDesaturated(true)
        delTex:SetVertexColor(0.75, 0.75, 0.75)
        delBtn:SetAlpha(0.5)
        delBtn:SetScript("OnEnter", function(self) self:SetAlpha(0.9) end)
        delBtn:SetScript("OnLeave", function(self) self:SetAlpha(0.5) end)
        delBtn:SetScript("OnClick", function() opts.onDelete() end)
        EllesmereUI.DimInPreview(delBtn, 0.2)
    end

    -- Rename pencil beside the trash.
    if opts.onEdit then
        local editSize = opts.editSize or 16
        local editBtn = CreateFrame("Button", nil, tile)
        editBtn:SetSize(editSize, editSize)
        if delBtn then
            editBtn:SetPoint("RIGHT", delBtn, "LEFT", -4, 0)
        else
            editBtn:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -8, 6)
        end
        editBtn:SetFrameLevel(tile:GetFrameLevel() + 2)
        local editTex = editBtn:CreateTexture(nil, "OVERLAY")
        editTex:SetAllPoints()
        if not opts.editSnap and editTex.SetSnapToPixelGrid then
            editTex:SetSnapToPixelGrid(false); editTex:SetTexelSnappingBias(0)
        end
        editTex:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-edit.png")
        editBtn:SetAlpha(0.5)
        local tip = opts.editTooltip
        editBtn:SetScript("OnEnter", function(self)
            self:SetAlpha(0.9)
            if tip then EllesmereUI.ShowWidgetTooltip(self, tip) end
        end)
        editBtn:SetScript("OnLeave", function(self)
            self:SetAlpha(0.5)
            if tip then EllesmereUI.HideWidgetTooltip() end
        end)
        editBtn:SetScript("OnClick", function() opts.onEdit() end)
        EllesmereUI.DimInPreview(editBtn, 0.2)
    end

    local sep = tile:CreateTexture(nil, "ARTWORK")
    sep:SetHeight(1)
    sep:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 0, 0)
    sep:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", 0, 0)
    sep:SetColorTexture(1, 1, 1, 0.04)

    if opts.statusDot then
        local dot = tile:CreateTexture(nil, "ARTWORK")
        PP.Size(dot, 8, 8)
        -- Left of the toggle pill when the tile has one.
        PP.Point(dot, "TOPRIGHT", tile, "TOPRIGHT", opts.showToggle and -46 or -12, -14)
        dot:SetTexture("Interface\\Common\\CommonMaskCircle")
        dot:SetVertexColor(opts.statusDot[1], opts.statusDot[2], opts.statusDot[3], 1)
    end

    if opts.dimmed then tile:SetAlpha(0.55) end

    return TILE_H, tile
end

-- Full-page cover over a manager page (override-session notice or the PAB
-- enable prompt). opts: fontPath, width, title, text, sub, buttonLabel.
-- Returns ov, btn (btn only with buttonLabel; the caller sets its OnClick).
function EllesmereUI.BuildActivationOverlay(outerRoot, opts)
    local fontPath = opts.fontPath
    local ov = CreateFrame("Frame", nil, outerRoot)
    ov:SetAllPoints(outerRoot)
    ov:SetFrameLevel(outerRoot:GetFrameLevel() + 60)
    ov:EnableMouse(true)
    ov._searchIgnore = true
    local bg = ov:CreateTexture(nil, "OVERLAY")
    bg:SetAllPoints()
    bg:SetColorTexture(17/255, 15/255, 12/255, 0.98)
    local title = ov:CreateFontString(nil, "OVERLAY")
    title:SetFont(fontPath, 15, "")
    title:SetPoint("CENTER", ov, "CENTER", 0, 60)
    title:SetTextColor(1, 1, 1, 0.9)
    title:SetText(opts.title)
    local body = ov:CreateFontString(nil, "OVERLAY")
    body:SetFont(fontPath, 13, "")
    body:SetPoint("TOP", title, "BOTTOM", 0, -14)
    body:SetWidth(math.floor(opts.width * 0.7))
    body:SetJustifyH("CENTER")
    body:SetTextColor(1, 1, 1, 0.56)
    body:SetText(opts.text or "")
    local sub
    if opts.sub then
        sub = ov:CreateFontString(nil, "OVERLAY")
        sub:SetFont(fontPath, 12, "")
        sub:SetPoint("TOP", body, "BOTTOM", 0, -8)
        sub:SetWidth(math.floor(opts.width * 0.7))
        sub:SetJustifyH("CENTER")
        sub:SetTextColor(1, 1, 1, 0.45)
        sub:SetText(opts.sub)
    end
    if not opts.buttonLabel then return ov end
    local btn = CreateFrame("Button", nil, ov)
    btn:SetSize(240, 28)
    btn:SetPoint("TOP", sub or body, "BOTTOM", 0, -22)
    local bg = EllesmereUI.SolidTex(btn, "BACKGROUND", 0.10, 0.10, 0.11, 0.9)
    bg:SetAllPoints(btn)
    local brd = EllesmereUI.MakeRoundedBorder(btn, 1, 1, 1, 0.22, bg)
    local lbl = EllesmereUI.MakeFont(btn, 12, nil, 1, 1, 1, 0.85)
    lbl:SetPoint("CENTER")
    lbl:SetText(opts.buttonLabel)
    local eg = EllesmereUI.ELLESMERE_GREEN
    btn:SetScript("OnEnter", function() brd:SetColor(eg.r, eg.g, eg.b, 0.9) end)
    btn:SetScript("OnLeave", function() brd:SetColor(1, 1, 1, 0.22) end)
    return ov, btn
end

-- Filter-editor popup button (dark bg, 1px border, accent border on hover).
function EllesmereUI.BuildPopupButton(parent, w, h, label, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(w, h)
    btn:SetFrameLevel(parent:GetFrameLevel() + 2)
    local bg = EllesmereUI.SolidTex(btn, "BACKGROUND", 0, 0, 0, 0.5); bg:SetAllPoints()
    local brd = EllesmereUI.MakeRoundedBorder(btn, 1, 1, 1, 0.25, bg)
    local lbl = EllesmereUI.MakeFont(btn, 12, nil, 1, 1, 1)
    lbl:SetAlpha(0.6)
    lbl:SetPoint("CENTER")
    lbl:SetText(EllesmereUI.L(label))
    local ar, ag, ab = EllesmereUI.GetAccentColor()
    btn:SetScript("OnEnter", function() lbl:SetAlpha(0.9); brd:SetColor(ar, ag, ab, 0.6) end)
    btn:SetScript("OnLeave", function() lbl:SetAlpha(0.6); brd:SetColor(1, 1, 1, 0.25) end)
    btn:SetScript("OnClick", onClick)
    return btn
end

-------------------------------------------------------------------------------
--  Rested Indicator row
--  The player frame's rest marker (ZZZ text, or Blizzard's animated rest
--  icon), drawn by Unit Frames from settings that follow profiles
--  (EllesmereUI.RestedGet / RestedSet, defined by Unit Frames; the
--  account-wide keys while that module is off). Quality of Life's
--  EXTRAS row and its mirror in the Unit Frames player EXTRAS are this one
--  toggle and cog, so both pages show the same settings, whichever of the
--  two modules is loaded.
--  RestedIndicatorCfg()            -> a fresh toggle config for a DualRow slot
--  BuildRestedIndicatorCog(region) -> its inline cog on that slot's region
-------------------------------------------------------------------------------
local function RestPlayerFrame() return _G["EllesmereUIUnitFrames_Player"] end
local function RestUpdate()
    local pf = RestPlayerFrame()
    if pf and pf._restUpdate then pf._restUpdate() end
end
local function RestPlace()
    local pf = RestPlayerFrame()
    if pf and pf._restPlace then pf._restPlace() end
end
local function RestGet(key)
    if EllesmereUI.RestedGet then return EllesmereUI.RestedGet(key) end
    return EllesmereUIDB and EllesmereUIDB[key]
end
local function RestSet(key, v)
    if EllesmereUI.RestedSet then
        EllesmereUI.RestedSet(key, v)
        return
    end
    if not EllesmereUIDB then EllesmereUIDB = {} end
    EllesmereUIDB[key] = v
end
local function RestOff()
    return RestGet("showRestedIndicator") ~= true
end

function EllesmereUI.RestedIndicatorCfg()
    return { type="toggle", text="Rested Indicator",
      getValue=function()
        return RestGet("showRestedIndicator") == true
      end,
      setValue=function(v)
        RestSet("showRestedIndicator", v)
        RestUpdate()
        EllesmereUI:RefreshPage()
      end }
end

-- Anchor, Animated, Size, X / Y Offset; greyed while the indicator is off.
function EllesmereUI.BuildRestedIndicatorCog(region)
    return EllesmereUI.BuildInlineCog(region, {
        title = "Rested Indicator",
        rows = {
            { type="dropdown", label="Anchor",
              values={ health="Health Bar", portrait="Portrait" }, order={ "health", "portrait" },
              tooltip="Falls back to the health bar without a portrait.",
              get=function() return RestGet("restedIndicatorAnchor") or "health" end,
              set=function(v)
                  RestSet("restedIndicatorAnchor", v)
                  RestPlace()
              end },
            { type="toggle", label="Animated",
              get=function() return RestGet("restedIndicatorAnimated") == true end,
              set=function(v)
                  RestSet("restedIndicatorAnimated", v)
                  RestUpdate()
              end },
            { type="slider", label="Size", min=12, max=64, step=1,
              disabled=function() return RestGet("restedIndicatorAnimated") ~= true end,
              disabledTooltip="Animated",
              get=function() return RestGet("restedIndicatorAnimatedSize") or 24 end,
              set=function(v)
                  RestSet("restedIndicatorAnimatedSize", v)
                  RestPlace()
              end },
            { type="slider", label="X Offset", min=-50, max=50, step=1,
              get=function() return RestGet("restedIndicatorXOffset") or 0 end,
              set=function(v)
                  RestSet("restedIndicatorXOffset", v)
                  RestPlace()
              end },
            { type="slider", label="Y Offset", min=-50, max=50, step=1,
              get=function() return RestGet("restedIndicatorYOffset") or 0 end,
              set=function(v)
                  RestSet("restedIndicatorYOffset", v)
                  RestPlace()
              end },
        },
        gap = 9, disabled = RestOff, disabledTooltip = "Rested Indicator",
    })
end
