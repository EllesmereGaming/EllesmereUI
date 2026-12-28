if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_SetupWizard.lua
--
--  The first-run setup wizard: one modal window a new install walks through
--  once, in the owner's order: Pick your modules, Pick your style, Pick your
--  motion, Pick your theme, Pick your layout, Pick your window skinning. It
--  replaces the module picker and the style picker (EllesmereUI_FirstInstall.lua
--  and EllesmereUI_StyleChoicePopup.lua keep their public names as aliases).
--
--  Nothing is written while the wizard shows: every step keeps its pick in the
--  wizard's own state table (never saved), and Finish & Reload asks for the
--  reload first, then applies every step in a fixed order as the reload's
--  pre-reload work (EllesmereUI.RequestReload) and stamps the first-run state.
--  The only write before that is the pending stamp at the parent's
--  ADDON_LOADED (EllesmereUIDB.setupWizardPending), so a logout, a crash or a
--  /reload mid-way brings the wizard back at the next login, from step 1.
--
--  This file holds the gate, the shell, the step registry and navigation, the
--  Modules and Style steps, the options addon's load point and Finish. The
--  other steps register from their own files, loaded right after this one:
--      local W = EllesmereUI._SetupWizard
--      if not W then return end
--      W.Register({ key, order, title, subtitle, needsOptions, available,
--                   init, build, apply })
--  build(host, state, ctx) returns a handle with any of onShow, onHide,
--  refresh (repaint from state) and canNext; ctx.W x ctx.H is the step area
--  in panel units, ctx.Changed() repaints the step dots and Next after a pick.
--
--  The wizard is unskippable: no close button, Escape and the controller's
--  Back are swallowed, the dimmer eats every click, and the options openers
--  (/eui and the rest) print a line instead of opening while it shows. The
--  cursor circle (Quality of Life) hides while it shows. Suite only: a
--  standalone build has no wizard.
--
--  A new profile (Profiles & Presets > Create New, W.RequestNewProfile): the
--  same wizard in the session after a reload, with no Modules, Motion or
--  Windows step (module states, motion and window skins are the account's, not
--  a profile's), no "Use my Blizzard Edit Mode layout" card, and Cancel in the
--  first step's Back slot.
--  Finish makes the profile with the module defaults (SaveFreshProfile), makes
--  it active, then applies the picks and the new-user seeds into it.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
if not EllesmereUI then return end

-- Standalone builds name their host addon "EUIStandalone<X>": no wizard there
-- (the build never renames the word "Standalone", so this test is rename-immune).
local EUI_HOST_ADDON = ...
local IS_STANDALONE = type(EUI_HOST_ADDON) == "string" and EUI_HOST_ADDON:find("Standalone") ~= nil
if IS_STANDALONE then return end

local W = {}
EllesmereUI._SetupWizard = W

local IS_FOREVER = EllesmereUI.IS_FOREVER == true
local OPTIONS_ADDON = "EllesmereUIOptions"

local function L(s) return EllesmereUI.L(s) end

-- Fixed sizes, in panel units: the lanes' steps build into STEP_W x STEP_H.
local POPUP_W = 940
local STEP_W, STEP_H = 880, 520
local SIDE = (POPUP_W - STEP_W) / 2
local HEAD_H, FOOT_H = 150, 84
local POPUP_H = HEAD_H + STEP_H + FOOT_H
local FADE = 0.15
local BTN_BACK_W, BTN_NEXT_W = 150, 220

-- Finish runs the steps' applies in this order (the style first: it swaps the
-- window skin slots, which the windows step then sets; the theme reads the
-- style flags the style apply wrote; the module sweep last).
local APPLY_ORDER = { "style", "theme", "windows", "layout", "motion" }
local APPLY_KNOWN = { style = true, theme = true, windows = true, layout = true, motion = true, modules = true }

local function Report(err)
    local h = geterrorhandler and geterrorhandler()
    if h then h(err) end
end

-- One call in its own pcall; an error is reported and the caller goes on.
local function Safe(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, a = pcall(fn, ...)
    if not ok then Report(a); return nil end
    return a
end

local function OptionsLoaded()
    return C_AddOns.IsAddOnLoaded(OPTIONS_ADDON) and true or false
end

-- The options addon can load this session: loaded already, or enabled.
local function OptionsLoadable()
    if OptionsLoaded() then return true end
    local s = C_AddOns.GetAddOnEnableState and C_AddOns.GetAddOnEnableState(OPTIONS_ADDON)
    return (tonumber(s) or 0) > 0
end

-------------------------------------------------------------------------------
--  Step registry
-------------------------------------------------------------------------------
local defs, defList, defSeq, seqN = {}, {}, {}, 0

local function SortDefs(a, b)
    local oa, ob = tonumber(a.order) or 99, tonumber(b.order) or 99
    if oa ~= ob then return oa < ob end
    return defSeq[a] < defSeq[b]
end

-- W.Register(def): def.key ("modules" | "style" | "motion" | "theme" |
-- "layout" | "windows"), def.order (1..6). A second register of a key
-- replaces the first.
function W.Register(def)
    if type(def) ~= "table" or type(def.key) ~= "string" or def.key == "" then return end
    local old = defs[def.key]
    if old then
        for i = #defList, 1, -1 do
            if defList[i] == old then table.remove(defList, i) end
        end
    end
    seqN = seqN + 1
    defSeq[def] = seqN
    defs[def.key] = def
    defList[#defList + 1] = def
    table.sort(defList, SortDefs)
end

-------------------------------------------------------------------------------
--  State: the picks, held here until Finish (never saved)
-------------------------------------------------------------------------------
local state = {}
local stateView = setmetatable({}, {
    __index = state,
    __newindex = function() error("EllesmereUI setup wizard: W.State() is read-only", 2) end,
})
local running = false

-- A read-only view of the picks while the wizard runs (nil otherwise).
function W.State()
    if not running then return nil end
    return stateView
end

-- ctx: built once, shared by every step. hasOptions changes once the
-- options addon loads.
local ctx

-------------------------------------------------------------------------------
--  Gate: who sees the wizard
--    "fresh"  : a new install, or one whose wizard is still pending (resume
--               after a logout or crash: from step 1, nothing remembered)
--    "resume" : the old module picker finished, the old style picker still due
--               when this build landed: from the Style step, no Modules step
--    "profile": a new profile asked for in the session before (one session:
--               a logout or crash drops the request, nothing having been made)
--    nil      : done, or an existing install (stamped as before)
--  Decided at the parent's ADDON_LOADED, while EllesmereUIDB still holds only
--  the previous session's data (child addons have not initialized yet).
-------------------------------------------------------------------------------
local newProfileName   -- the "profile" run's profile name
local function HasPriorAddonData(db)
    local profiles = db.profiles
    if type(profiles) ~= "table" then return false end
    for _, prof in pairs(profiles) do
        if type(prof) == "table" and type(prof.addons) == "table" and next(prof.addons) then
            return true
        end
    end
    return false
end

local function Decide(db)
    if type(db) ~= "table" then return "fresh" end
    -- A new profile asked for in the session before (W.RequestNewProfile).
    local np = db.setupWizardNewProfile
    db.setupWizardNewProfile = nil
    -- /euiwizard (below): one look at the wizard on any install, nothing applied.
    if db.setupWizardPreview then
        db.setupWizardPreview = nil
        return "preview"
    end
    -- Only on a set-up install (the Profiles page opens nowhere else).
    if type(np) == "string" and np ~= "" and not db.setupWizardPending and not db.styleChoicePending
        and (db.setupWizardDone or db.firstInstallPopupShown or HasPriorAddonData(db)) then
        newProfileName = np
        return "profile"
    end
    if db.setupWizardDone then return nil end
    if db.setupWizardPending then
        -- Only an account import (or a string that carried the stamp) pairs it
        -- with a finished first run: never reopen over a set-up install.
        if db.firstInstallPopupShown and not db.styleChoicePending then
            db.setupWizardPending = nil
            db.setupWizardDone = true
            return nil
        end
        return "fresh"
    end
    if db.firstInstallPopupShown then
        if db.styleChoicePending then return "resume" end
        return nil
    end
    -- WoW Forever, old flow: the style stamp written at a fresh install's first
    -- ADDON_LOADED, the module picker never closed. Still a new install.
    if db.styleChoicePending then return "fresh" end
    if HasPriorAddonData(db) then
        -- Data from a previous session: an existing install (unchanged rule).
        db.firstInstallPopupShown = true
        return nil
    end
    return "fresh"
end

local due     -- this session's decision
local renderedAtOpen

-------------------------------------------------------------------------------
--  The Modules step
-------------------------------------------------------------------------------
-- This client's sidebar roster in its groups (EllesmereUI.ADDON_GROUPS, the
-- client's hidden addons already taken out), without the always-loaded
-- entries (Party Mode: part of the parent, no switch) and folders this
-- install does not have. Built once.
local moduleGroups
local function ModuleGroups()
    if moduleGroups then return moduleGroups end
    moduleGroups = {}
    local info = EllesmereUI._addonInfoByFolder or {}
    local hidden = EllesmereUI._CLIENT_HIDDEN_ADDONS or {}
    local exists = C_AddOns.DoesAddOnExist
    for _, group in ipairs(EllesmereUI.ADDON_GROUPS or {}) do
        local rows = {}
        for _, folder in ipairs(group.members or {}) do
            local ri = info[folder]
            if ri and not ri.alwaysLoaded and not ri.comingSoon and not hidden[folder]
                and (not exists or exists(folder)) then
                rows[#rows + 1] = { folder = folder, label = ri.display or folder }
            end
        end
        if #rows > 0 then
            moduleGroups[#moduleGroups + 1] = { key = group.key, label = group.label, rows = rows }
        end
    end
    return moduleGroups
end
W.ModuleGroups = ModuleGroups

local function SetAddonEnabled(folder, enabled)
    if enabled then
        if C_AddOns.EnableAddOn then C_AddOns.EnableAddOn(folder) end
    else
        if C_AddOns.DisableAddOn then C_AddOns.DisableAddOn(folder) end
    end
end

-- Shrinks a one-line text until it fits width (down to minSize). The step
-- files share it (W.FitText).
local function FitText(fs, font, text, size, minSize, width)
    fs:SetFont(font, size, "")
    fs:SetText(text)
    local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
    if type(w) == "number" and w > width and w > 0 then
        local s = math.max(minSize, math.floor(size * width / w))
        if s < size then fs:SetFont(font, s, "") end
    end
end
W.FitText = FitText

-- One look for a note line inside a step: 13 px, half white, centred.
function W.NoteStyle(fs, font)
    fs:SetFont(font, 13, "")
    fs:SetTextColor(1, 1, 1, 0.5)
    fs:SetJustifyH("CENTER")
end

local CB_BOX_R     = EllesmereUI.CB_BOX_R     or 0.075
local CB_BOX_G     = EllesmereUI.CB_BOX_G     or 0.113
local CB_BOX_B     = EllesmereUI.CB_BOX_B     or 0.141
local CB_BRD_A     = EllesmereUI.CB_BRD_A     or 0.25
local CB_ACT_BRD_A = EllesmereUI.CB_ACT_BRD_A or 0.85

local function BuildModulesStep(host, st, cx)
    local PP, font = cx.PP, cx.font
    local groups = ModuleGroups()
    local rows, cards = {}, {}
    local handle = { rows = rows }

    local cols = math.max(1, #groups)
    local GAP = 16
    local cardW = math.floor((STEP_W - (cols - 1) * GAP) / cols)
    local LINKS_H, HEAD = 34, 50
    local maxRows = 1
    for _, g in ipairs(groups) do
        if #g.rows > maxRows then maxRows = #g.rows end
    end
    -- Rows of 40 (a name, no line under it); a roster that ever outgrows
    -- the area takes shorter rows.
    local rowH = math.min(40, math.floor((STEP_H - LINKS_H - HEAD - 14) / maxRows))
    local cardH = HEAD + maxRows * rowH + 12
    local top = math.max(0, math.floor((STEP_H - LINKS_H - cardH) / 2))

    local function PaintRow(r)
        local EG = EllesmereUI.ELLESMERE_GREEN
        local on = st.modules and st.modules[r.folder] and true or false
        r.check:SetShown(on)
        if on then
            r.boxBrd:SetColor(EG.r, EG.g, EG.b, CB_ACT_BRD_A)
        else
            r.boxBrd:SetColor(1, 1, 1, CB_BRD_A)
        end
        local lit = r.hover
        r.name:SetTextColor(1, 1, 1, on and (lit and 1 or 0.92) or (lit and 0.75 or 0.5))
    end

    local function PaintCounts()
        for _, c in ipairs(cards) do
            local n = 0
            for _, r in ipairs(c.rows) do
                if st.modules and st.modules[r.folder] then n = n + 1 end
            end
            c.count:SetText(string.format("%d / %d", n, #c.rows))
        end
    end

    local function PaintAll()
        for _, r in ipairs(rows) do PaintRow(r) end
        PaintCounts()
    end

    -- Check All | Uncheck All, centred above the cards.
    local links = CreateFrame("Frame", nil, host)
    PP.Size(links, STEP_W, 20)
    PP.Point(links, "TOP", host, "TOP", 0, -top)
    local function Link(text)
        local b = CreateFrame("Button", nil, links)
        local fs = b:CreateFontString(nil, "OVERLAY")
        fs:SetFont(font, 14, "")
        fs:SetText(text)
        fs:SetTextColor(1, 1, 1, 0.45)
        fs:SetPoint("CENTER")
        local w = fs:GetStringWidth()
        PP.Size(b, math.max(40, (type(w) == "number" and w or 60) + 6), 20)
        b:SetScript("OnEnter", function() fs:SetTextColor(1, 1, 1, 0.85) end)
        b:SetScript("OnLeave", function() fs:SetTextColor(1, 1, 1, 0.45) end)
        return b
    end
    local checkAll = Link(L("Check All"))
    local uncheckAll = Link(L("Uncheck All"))
    local div = links:CreateTexture(nil, "OVERLAY")
    div:SetColorTexture(1, 1, 1, 0.18)
    PP.Size(div, 1, 12)
    PP.Point(div, "CENTER", links, "CENTER", 0, 0)
    PP.Point(checkAll, "RIGHT", div, "LEFT", -10, 0)
    PP.Point(uncheckAll, "LEFT", div, "RIGHT", 10, 0)
    local function SetAll(on)
        for _, r in ipairs(rows) do st.modules[r.folder] = on end
        PaintAll()
        cx.Changed()
    end
    checkAll:SetScript("OnClick", function() SetAll(true) end)
    uncheckAll:SetScript("OnClick", function() SetAll(false) end)

    -- One card per sidebar group, the module rows inside.
    local nameW = cardW - 12 - 38 - 10
    for ci, g in ipairs(groups) do
        local card = CreateFrame("Frame", nil, host)
        card:SetFrameLevel(host:GetFrameLevel() + 1)
        PP.Size(card, cardW, cardH)
        PP.Point(card, "TOPLEFT", host, "TOPLEFT", (ci - 1) * (cardW + GAP), -(top + LINKS_H))
        local brd = EllesmereUI.MakeRoundedCard(card, 0.10, 1, 2, 0.098, 0.090, 0.084)
        local EG = EllesmereUI.ELLESMERE_GREEN
        if brd and brd.accent then brd.accent:SetColorTexture(EG.r, EG.g, EG.b, 0.6) end

        local hdr = card:CreateFontString(nil, "OVERLAY")
        hdr:SetTextColor(EG.r, EG.g, EG.b, 0.95)
        hdr:SetJustifyH("LEFT")
        PP.Point(hdr, "TOPLEFT", card, "TOPLEFT", 16, -18)
        FitText(hdr, font, L(g.label), 15, 11, cardW - 32 - 44)

        local count = card:CreateFontString(nil, "OVERLAY")
        count:SetFont(font, 12, "")
        count:SetTextColor(1, 1, 1, 0.35)
        PP.Point(count, "TOPRIGHT", card, "TOPRIGHT", -16, -20)

        local line = card:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(1, 1, 1, 0.06)
        PP.Size(line, cardW - 24, 1)
        PP.Point(line, "TOP", card, "TOP", 0, -(HEAD - 6))

        local c = { rows = {}, count = count }
        cards[#cards + 1] = c
        for ri, row in ipairs(g.rows) do
            local b = CreateFrame("Button", nil, card)
            b:SetFrameLevel(card:GetFrameLevel() + 2)
            PP.Size(b, cardW - 12, rowH - 4)
            PP.Point(b, "TOPLEFT", card, "TOPLEFT", 6, -(HEAD + (ri - 1) * rowH))

            local hov = b:CreateTexture(nil, "BACKGROUND")
            hov:SetAllPoints()
            hov:SetColorTexture(1, 1, 1, 0.035)
            EllesmereUI.RoundBody(b, hov, 4)
            hov:Hide()

            local box = CreateFrame("Frame", nil, b)
            box:SetFrameLevel(b:GetFrameLevel() + 1)
            PP.Size(box, 18, 18)
            PP.Point(box, "LEFT", b, "LEFT", 10, 0)
            local boxBg = box:CreateTexture(nil, "BACKGROUND")
            boxBg:SetAllPoints()
            boxBg:SetColorTexture(CB_BOX_R, CB_BOX_G, CB_BOX_B, 1)
            local boxBrd = EllesmereUI.MakeRoundedBorder(box, 1, 1, 1, CB_BRD_A, boxBg)
            local check = box:CreateTexture(nil, "ARTWORK")
            PP.Point(check, "TOPLEFT", box, "TOPLEFT", 3, -3)
            PP.Point(check, "BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
            check:SetColorTexture(EG.r, EG.g, EG.b, 1)
            EllesmereUI.RoundBody(box, check, 1)

            local name = b:CreateFontString(nil, "OVERLAY")
            name:SetJustifyH("LEFT")
            PP.Point(name, "LEFT", b, "LEFT", 38, 0)
            FitText(name, font, L(row.label), 15, 12, nameW)

            -- Bags the suite switched off for another bag addon says why on
            -- hover (the rows carry no line of their own).
            local tip
            if row.folder == "EllesmereUIBags" and EllesmereUIDB and EllesmereUIDB.bagsAutoDisabled
                and not st.resume then
                tip = L("Off: you already use another bag addon")
            end

            local r = { folder = row.folder, button = b, check = check, boxBrd = boxBrd,
                        name = name, hov = hov, tip = tip }
            rows[#rows + 1] = r
            c.rows[#c.rows + 1] = r
            b:SetScript("OnClick", function()
                st.modules[r.folder] = not st.modules[r.folder]
                PaintRow(r)
                PaintCounts()
                cx.Changed()
            end)
            b:SetScript("OnEnter", function(self)
                r.hover = true; hov:Show(); PaintRow(r)
                if r.tip then EllesmereUI.ShowWidgetTooltip(self, r.tip) end
            end)
            b:SetScript("OnLeave", function()
                r.hover = nil; hov:Hide(); PaintRow(r)
                if r.tip then EllesmereUI.HideWidgetTooltip() end
            end)
        end
    end

    handle.refresh = PaintAll
    handle.canNext = function() return true end
    PaintAll()
    return handle
end

W.Register({
    key = "modules", order = 1,
    title = "Pick your modules",
    subtitle = "Everything starts on. Turn off anything you do not need.",
    -- A user who already picked modules (the old picker) skips it, and so
    -- does a new profile: a module's on/off state is the account's (owner
    -- pick 2026-11-30); the layout step places the modules loaded now.
    available = function(st) return not st.resume and not st.newProfile end,
    init = function(st)
        local mods = {}
        local who = UnitName("player")
        for _, g in ipairs(ModuleGroups()) do
            for _, row in ipairs(g.rows) do
                if st.resume or st.newProfile then
                    mods[row.folder] = C_AddOns.IsAddOnLoaded(row.folder) and true or false
                else
                    -- As the AddOn List has it for this character: every module on
                    -- for a new install, less one the player turned off before the
                    -- first login, or Bags the suite switched off for another bag
                    -- addon (EllesmereUI_Startup.lua).
                    local s = C_AddOns.GetAddOnEnableState and C_AddOns.GetAddOnEnableState(row.folder, who)
                    mods[row.folder] = s == nil or (tonumber(s) or 0) > 0
                end
            end
        end
        st.modules = mods
    end,
    build = BuildModulesStep,
    -- Every listed module on or off, as the old picker did (takes effect at
    -- the reload).
    apply = function(st)
        for _, g in ipairs(ModuleGroups()) do
            for _, row in ipairs(g.rows) do
                local want = st.modules and st.modules[row.folder]
                if want ~= nil then SetAddonEnabled(row.folder, want) end
            end
        end
    end,
})

-------------------------------------------------------------------------------
--  The Style step: the real look cards (EllesmereUI_StyleCards.lua)
-------------------------------------------------------------------------------
local function DefaultLook() return IS_FOREVER and "forever" or "eui" end

-- Every loaded module to one look through the Style page's registry (options
-- addon). False when the options addon cannot load. The caller reloads.
-- off: BlizzStyle.ApplyAll's, for ticked modules that are off this session.
function W.ApplyLook(styleKey, off)
    if not EllesmereUI.EnsureOptionsLoaded() then return false end
    local BS = EllesmereUI.BlizzStyle
    if not (BS and BS.ApplyAll) then return false end
    BS.ApplyAll(styleKey, off)
    return true
end
EllesmereUI.ApplyFirstInstallLook = W.ApplyLook

local function BuildStyleStep(host, st, cx)
    local PP, font = cx.PP, cx.font
    local handle = {}
    local four = IS_FOREVER
    -- Three cards on retail drawn 1.2x, so the step that picks the whole look
    -- is not the smallest (the mocks are fixed drawings: scaling keeps them
    -- sharp); four fill the step's width on WoW Forever at 1x.
    local SCALE = four and 1 or 1.2
    local W_, H_ = STEP_W / SCALE, STEP_H / SCALE
    local holder = CreateFrame("Frame", nil, host)
    holder:SetScale(SCALE)
    holder:SetSize(W_, H_)
    holder:SetPoint("CENTER", host, "CENTER", 0, 0)
    local cardW = four and math.floor((STEP_W - 3 * 16) / 4) - 2 or nil
    local cardH = EllesmereUI.STYLE_CARD_H or 296
    local BADGE, NOTE_GAP, NOTE_H = 22, 20, 34
    local top = math.max(0, math.floor((H_ - (BADGE + cardH + NOTE_GAP + NOTE_H)) / 2))
    local cards
    if EllesmereUI.BuildStyleCards then
        cards = EllesmereUI.BuildStyleCards(holder, -(top + BADGE), {
            buttonText = {
                eui = "Use EllesmereUI Style",
                blizzard = "Use Blizzard Style",
                classic = "Use Classic WoW UI",
                forever = "Use WoW Forever",
            },
            -- DEFAULT over the suggestion; the pick stays lit, and a click
            -- picks and moves on.
            badgeText = "DEFAULT",
            badgeKey = DefaultLook(),
            cardW = cardW,
            onPick = function(key)
                st.style = key
                handle.refresh()
                cx.Changed()
                cx.Advance()
            end,
        })
    end

    -- The note keeps the wizard's 13 px on a 1.2x holder.
    local note = holder:CreateFontString(nil, "OVERLAY")
    W.NoteStyle(note, font)
    note:SetFont(font, 13 / SCALE, "")
    note:SetWordWrap(true)
    if note.SetMaxLines then note:SetMaxLines(2) end
    PP.Width(note, 760 / SCALE)
    PP.Point(note, "TOP", holder, "TOP", 0, -(top + BADGE + cardH + NOTE_GAP))
    note:SetText(L("Every module takes this look. You can switch any module on its own later under Appearance > Style."))

    handle.cards = cards
    function handle.refresh()
        if not cards then return end
        for key, h in pairs(cards) do
            h:SetState(key == st.style, true)
        end
    end
    handle.canNext = function() return st.style ~= nil end
    handle.refresh()
    return handle
end

W.Register({
    key = "style", order = 2,
    title = "Pick your style",
    subtitle = "Choose the look your whole UI starts with.",
    -- The look is applied by the Style page's registry in the options addon:
    -- with that addon turned off there is nothing to apply it with. (A load
    -- that fails later leaves the step in place; its apply then does nothing.)
    available = function() return not W._optionsOff end,
    -- Preselected: EllesmereUI on retail, WoW Forever on WoW Forever, whatever
    -- look renders at the open (owner 2026-11-29).
    init = function(st)
        st.style = DefaultLook()
    end,
    build = BuildStyleStep,
    apply = function(st)
        local key = st.style
        if not key then return end
        -- The look this session already renders needs no write, except on a
        -- fresh WoW Forever install, whose modules still carry the stored
        -- flags of no look until one is written (as the old picker did), and
        -- for a new profile (this session renders the profile it was made from).
        if key == renderedAtOpen and (not IS_FOREVER or st.resume) and not st.newProfile then return end
        -- The modules ticked on the Modules step that load only at the reload.
        local off = {}
        for folder, on in pairs(st.modules or off) do
            if on and not C_AddOns.IsAddOnLoaded(folder) then off[folder] = true end
        end
        W.ApplyLook(key, off)
    end,
})

-------------------------------------------------------------------------------
--  The shell (built once, at the first show)
-------------------------------------------------------------------------------
local FONT
local dimmer, popup, stepArea, waitHost, waitText, footLine
local dots, eyebrow, title, subtitle, footnote, backBtn, nextBtn = {}
local hosts, handles = {}, {}
local evf
local shown = false
local curKey, pendingKey, fromKey, waitCombat, finishing
local quietGuard = false
local scratch = {}

W._ui = { hosts = hosts, handles = handles, dots = dots }

local function AvailableAt(def)
    if def.needsOptions and W._optionsGone then return false end
    if def.available then
        local ok, res = pcall(def.available, state, ctx)
        if not ok then Report(res); return false end
        return res and true or false
    end
    return true
end
W.IsAvailable = AvailableAt

local function AvailableList(out)
    for i = #out, 1, -1 do out[i] = nil end
    for _, def in ipairs(defList) do
        if AvailableAt(def) then out[#out + 1] = def end
    end
    return out
end

-- The position of def in list, or where it would stand by its order.
local function IndexIn(list, def)
    if not def then return 1 end
    local before = 0
    for i, d in ipairs(list) do
        if d == def then return i, true end
        if SortDefs(d, def) then before = i end
    end
    return before + 1, false
end

local function SetButtonOff(btn, off)
    btn._off = off and true or false
    btn:SetAlpha(off and 0.35 or 1)
    if off then
        local leave = btn:GetScript("OnLeave")
        if leave then leave(btn) end
    end
end

local function Busy() return pendingKey ~= nil end

-- The step dots, the eyebrow, the title, Back and Next, the footnote.
local function PaintChrome()
    if not popup then return end
    local EG = EllesmereUI.ELLESMERE_GREEN
    local list = AvailableList(scratch)
    local showDef = defs[pendingKey or curKey]
    local n = #list
    local idx = IndexIn(list, showDef)
    if idx > n then idx = n end
    local last = idx >= n

    -- Dots: done ones dim accent, the current one a wider accent pill, the
    -- rest faint; centered in the shell's top bar.
    local DOT, CUR, GAP = 8, 22, 8
    local DOT_Y = -(EllesmereUI.POPUP_TOP_BAR_H - DOT) / 2
    local total = (n - 1) * (DOT + GAP) + CUR
    local x = -total / 2
    for i = 1, math.max(n, #dots) do
        local d = dots[i]
        if i <= n then
            if not d then
                d = popup:CreateTexture(nil, "ARTWORK")
                d:SetColorTexture(1, 1, 1, 1)
                EllesmereUI.PanelPP.Size(d, DOT, DOT)
                EllesmereUI.RoundBody(popup, d, 3)
                dots[i] = d
            end
            local w = (i == idx) and CUR or DOT
            d:ClearAllPoints()
            EllesmereUI.PanelPP.Size(d, w, DOT)
            EllesmereUI.PanelPP.Point(d, "TOPLEFT", popup, "TOP", x, DOT_Y)
            if i < idx then
                d:SetColorTexture(EG.r, EG.g, EG.b, 0.5)
            elseif i == idx then
                d:SetColorTexture(EG.r, EG.g, EG.b, 1)
            else
                d:SetColorTexture(1, 1, 1, 0.16)
            end
            d:Show()
            x = x + w + GAP
        elseif d then
            d:Hide()
        end
    end

    eyebrow:SetText(EllesmereUI.Lf("STEP %1$d OF %2$d", idx, n))
    if showDef then
        FitText(title, FONT, L(showDef.title or ""), 26, 18, POPUP_W - 80)
        subtitle:SetText(showDef.subtitle and L(showDef.subtitle) or "")
    end

    -- A new profile's first step: Cancel in the Back slot.
    local cancelSlot = state.newProfile ~= nil and idx <= 1
    backBtn:SetShown(idx > 1 or cancelSlot)
    backBtn._label:SetText(cancelSlot and L("Cancel") or L("Back"))
    SetButtonOff(backBtn, false)
    local label = last and L("Finish & Reload") or L("Next")
    FitText(nextBtn._label, FONT, label, 15, 11, BTN_NEXT_W - 20)
    local can = true
    local hd = curKey and handles[curKey]
    if not Busy() and hd and hd.canNext then
        local ok, res = pcall(hd.canNext)
        if not ok then Report(res) else can = res ~= false end
    end
    -- Finish cannot run in combat: greyed there, as the footnote says.
    SetButtonOff(nextBtn, Busy() or not can or (last and InCombatLockdown()))

    if last and InCombatLockdown() then
        footnote:SetText(L("You can finish once combat ends."))
    elseif last and state.newProfile then
        footnote:SetText(EllesmereUI.Lf("Finish creates the profile \"%1$s\" from your picks and reloads the UI once.",
            state.newProfile))
    elseif last then
        footnote:SetText(L("Finish applies your picks and reloads the UI once."))
    else
        footnote:SetText(L("You can change all of this later in /eui."))
    end
end

local function Changed() PaintChrome() end

-- Repaint the chrome and the shown step from the state.
function W.Refresh()
    PaintChrome()
    local hd = curKey and handles[curKey]
    if hd and hd.refresh then Safe(hd.refresh) end
end

local function Fades(host)
    if host._fadeIn then return end
    local fi = host:CreateAnimationGroup()
    local a = fi:CreateAnimation("Alpha")
    a:SetFromAlpha(0)
    a:SetToAlpha(1)
    a:SetDuration(FADE)
    a:SetSmoothing("OUT")
    fi:SetToFinalAlpha(true)
    host._fadeIn = fi
end

local function FadeIn(host)
    Fades(host)
    host:SetAlpha(1)
    host:Show()
    host._fadeIn:Play()
end

-- The step that goes hides at once (two busy steps drawn over each other
-- for the fade read as clutter); only the new one fades in.
local function HideHost(host)
    if host._fadeIn and host._fadeIn:IsPlaying() then host._fadeIn:Stop() end
    host:Hide()
    host:SetAlpha(1)
end

local function HostFor(def)
    local h = hosts[def.key]
    if not h then
        h = CreateFrame("Frame", nil, stepArea)
        h:SetAllPoints(stepArea)
        h:SetFrameLevel(stepArea:GetFrameLevel() + 1)
        h:Hide()
        hosts[def.key] = h
    end
    return h
end

-- Leaves the shown step (its handle hears onHide; its host hides).
local function LeaveCurrent()
    local old = curKey and defs[curKey]
    if not old then return end
    local hd = handles[old.key]
    if hd and hd.onHide then Safe(hd.onHide) end
    local h = hosts[old.key]
    curKey = nil
    if h then HideHost(h) end
end

local function ShowStep(def)
    if not def then return end
    if curKey == def.key and hosts[def.key] and hosts[def.key]:IsShown() then
        PaintChrome()
        return
    end
    LeaveCurrent()
    waitHost:Hide()
    curKey = def.key
    local host = HostFor(def)
    -- Built lazily, once, the first time it shows.
    if handles[def.key] == nil and def.build then
        local ok, hd = pcall(def.build, host, state, ctx)
        if not ok then
            Report(hd)
            hd = false
        end
        handles[def.key] = hd or false
    end
    local hd = handles[def.key]
    FadeIn(host)
    if hd then
        if hd.refresh then Safe(hd.refresh) end
        if hd.onShow then Safe(hd.onShow) end
    end
    PaintChrome()
end
W._ShowStep = ShowStep

-- The step after def among the available ones (by order), or nil.
local function NextAfter(def)
    local list = AvailableList(scratch)
    for _, d in ipairs(list) do
        if SortDefs(def, d) then return d end
    end
    return nil
end

local function PaintWait()
    waitText:SetText(waitCombat and L("Waiting for combat to end...") or L("Loading..."))
    waitHost:Show()
end

-- 4.3: the options addon loads once, out of combat, the first time a step
-- that needs it comes next (leaving the Style step), never at login.
local function LoadOptionsNow()
    if not shown or not pendingKey then return end
    if InCombatLockdown() then
        waitCombat = true
        PaintWait()
        PaintChrome()
        return
    end
    waitCombat = false
    quietGuard = true
    local ok, err = pcall(EllesmereUI.EnsureLoaded, EllesmereUI)
    quietGuard = false
    if not ok then Report(err) end
    W._optionsTried = true
    ctx.hasOptions = OptionsLoaded()
    if not ctx.hasOptions then W._optionsGone = true end
    local target = defs[pendingKey]
    local from = defs[fromKey]
    pendingKey = nil
    if target and AvailableAt(target) then
        ShowStep(target)
    else
        ShowStep((from and NextAfter(from)) or from)
    end
end
W._LoadOptionsNow = LoadOptionsNow

local function NeedsLoad(def)
    return def.needsOptions and not W._optionsTried
        and not (OptionsLoaded() and EllesmereUI._deferredLoaded)
end

local Finish

local function GoNext()
    if Busy() then return end
    local list = AvailableList(scratch)
    local cur = defs[curKey]
    local i = IndexIn(list, cur)
    if i >= #list then
        Finish()
        return
    end
    local nxt = list[i + 1]
    if NeedsLoad(nxt) then
        fromKey = curKey
        LeaveCurrent()
        pendingKey = nxt.key
        PaintWait()
        PaintChrome()
        -- A frame later: the moved dots and the new title draw first.
        C_Timer.After(0, LoadOptionsNow)
        return
    end
    ShowStep(nxt)
end

local function GoBack()
    if pendingKey then
        -- Waiting for the options addon (combat): back to where Next was pressed.
        pendingKey = nil
        waitCombat = false
        ShowStep(defs[fromKey])
        return
    end
    local list = AvailableList(scratch)
    local prev = list[IndexIn(list, defs[curKey]) - 1]
    if prev then
        ShowStep(prev)
    elseif state.newProfile and not finishing then
        -- A new profile's Cancel: nothing was made; no reload (this session
        -- still renders the profile it started on).
        EllesmereUI._setupWizardDue = nil
        dimmer:Hide()
        EllesmereUI.Print(EllesmereUI.COLOR_CODES.BRAND .. "EllesmereUI:|r "
            .. L("Setup closed. No profile was made."))
    end
end
W._GoNext, W._GoBack = GoNext, GoBack

-- A card step's click picks and moves on (ctx.Advance, called by the step
-- after it took the pick); Next keeps the pick, the suggestion until a card
-- is clicked. On the last step a click only picks: Finish & Reload stays the
-- Next button's.
local function Advance()
    if Busy() or not curKey then return end
    local list = AvailableList(scratch)
    local i, found = IndexIn(list, defs[curKey])
    if found and i < #list then GoNext() end
end
W._Advance = Advance

-- The QoL cursor circle reads _setupWizardActive in its visibility pass.
local function WakeCursor()
    local fn = _G._ECL_UpdateVisibility
    if fn then Safe(fn) end
end

-------------------------------------------------------------------------------
--  Options openers: from the decision at the parent's ADDON_LOADED until the
--  wizard is done (due or showing), /eui, Unlock Mode and Click to Edit print
--  a line and open nothing (the wizard ends in a reload). Installed at that
--  decision and again at the show (for an opener defined since); inert (two
--  field reads) for every other session, which never installs them.
-------------------------------------------------------------------------------
local guarded = {}
local lastNotice = -1
local function Notice()
    if quietGuard then return end
    local now = GetTime()
    if now - lastNotice < 0.5 then return end
    lastNotice = now
    EllesmereUI.Print(EllesmereUI.COLOR_CODES.BRAND .. "EllesmereUI:|r "
        .. L("Finish the setup first. The settings open once it is done."))
end

local function Guard(owner, name, tag)
    local orig = owner and owner[name]
    if type(orig) ~= "function" or guarded[tag] == orig then return end
    local wrapped = function(...)
        if EllesmereUI._setupWizardActive or EllesmereUI._setupWizardDue then
            Notice()
            return
        end
        return orig(...)
    end
    owner[name] = wrapped
    guarded[tag] = wrapped
end

local function InstallGuards()
    for _, name in ipairs({ "Show", "Toggle", "ShowModule", "NavigateToElementSettings",
            "ToggleUnlockModeKey", "ToggleUnlockMode", "OpenUnlockMode", "_openUnlockMode",
            "ToggleClickToEdit" }) do
        Guard(EllesmereUI, name, name)
    end
    if SlashCmdList then Guard(SlashCmdList, "EUIUNLOCK", "slash:EUIUNLOCK") end
end

local function OnShellHidden()
    -- UIParent hid (Alt-Z, a cinematic): the dimmer, its child, hears OnHide
    -- but is still shown and comes back with it. Only a real Hide tears down.
    if dimmer and dimmer:IsShown() then return end
    shown = false
    running = false
    if curKey then
        local hd = handles[curKey]
        if hd and hd.onHide then Safe(hd.onHide) end
    end
    if evf then evf:UnregisterAllEvents() end
    EllesmereUI._setupWizardActive = nil
    WakeCursor()
end

local function BuildShell()
    if popup then return true end
    if not (EllesmereUI.BuildPopupShell and EllesmereUI.MakeActionButton and EllesmereUI.PanelPP) then
        return false
    end
    FONT = EllesmereUI.EXPRESSWAY or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
    local PP = EllesmereUI.PanelPP
    local EG = EllesmereUI.ELLESMERE_GREEN
    -- Modal: no onEscape (Escape and the controller's Back are swallowed),
    -- no onDimmerDown (a click outside does nothing). In the EllesmereUI window
    -- look (owner 2026-11-29), the step dots in its top bar.
    dimmer, popup = EllesmereUI.BuildPopupShell("EUISetupWizard", {
        w = POPUP_W, h = POPUP_H, bump = 1.15, dimAlpha = 0.5, clamp = true, windowLook = true,
    })
    -- The dimmer is born shown: hidden here so the first Show is a show edge.
    dimmer:Hide()
    dimmer:HookScript("OnHide", OnShellHidden)
    EllesmereUI.PopupTakeKeys(popup, dimmer)
    -- The shell swallows Escape by turning propagation off on its press; the
    -- release passes keys on again, so a fight that starts after an Escape
    -- never finds the keyboard held (propagation cannot change in combat).
    popup:SetScript("OnKeyUp", function(self)
        if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
    end)

    eyebrow = popup:CreateFontString(nil, "OVERLAY")
    eyebrow:SetFont(FONT, 13, "")
    eyebrow:SetTextColor(EG.r, EG.g, EG.b, 0.9)
    PP.Point(eyebrow, "TOP", popup, "TOP", 0, -50)

    title = popup:CreateFontString(nil, "OVERLAY")
    title:SetFont(FONT, 26, "")
    title:SetTextColor(1, 1, 1, 1)
    title:SetWordWrap(false)
    PP.Point(title, "TOP", eyebrow, "BOTTOM", 0, -6)

    subtitle = popup:CreateFontString(nil, "OVERLAY")
    subtitle:SetFont(FONT, 14, "")
    subtitle:SetTextColor(1, 1, 1, 0.5)
    subtitle:SetJustifyH("CENTER")
    subtitle:SetWordWrap(true)
    if subtitle.SetMaxLines then subtitle:SetMaxLines(2) end
    PP.Width(subtitle, POPUP_W - 120)
    PP.Point(subtitle, "TOP", title, "BOTTOM", 0, -8)

    stepArea = CreateFrame("Frame", nil, popup)
    stepArea:SetFrameLevel(popup:GetFrameLevel() + 1)
    PP.Size(stepArea, STEP_W, STEP_H)
    PP.Point(stepArea, "TOPLEFT", popup, "TOPLEFT", SIDE, -HEAD_H)

    -- Shown while the options addon loads, or waits for combat to end.
    waitHost = CreateFrame("Frame", nil, stepArea)
    waitHost:SetAllPoints(stepArea)
    waitHost:Hide()
    waitText = waitHost:CreateFontString(nil, "OVERLAY")
    waitText:SetFont(FONT, 14, "")
    waitText:SetTextColor(1, 1, 1, 0.45)
    waitText:SetPoint("CENTER")

    footLine = popup:CreateTexture(nil, "ARTWORK")
    footLine:SetColorTexture(1, 1, 1, 0.06)
    PP.Size(footLine, POPUP_W - 2 * SIDE, 1)
    PP.Point(footLine, "BOTTOM", popup, "BOTTOM", 0, FOOT_H - 4)

    backBtn = EllesmereUI.MakeActionButton(popup, FONT, L("Back"), 1, 1, 1,
        { w = BTN_BACK_W, secondary = true, hoverA = 0.8 })
    PP.Point(backBtn, "BOTTOMLEFT", popup, "BOTTOMLEFT", SIDE, 24)
    nextBtn = EllesmereUI.MakeActionButton(popup, FONT, L("Next"), EG.r, EG.g, EG.b, { w = BTN_NEXT_W })
    PP.Point(nextBtn, "BOTTOMRIGHT", popup, "BOTTOMRIGHT", -SIDE, 24)
    for _, b in ipairs({ backBtn, nextBtn }) do
        local enter = b:GetScript("OnEnter")
        b:SetScript("OnEnter", function(self) if not self._off and enter then enter(self) end end)
    end
    backBtn:SetScript("OnClick", function(self) if not self._off then GoBack() end end)
    nextBtn:SetScript("OnClick", function(self) if not self._off then GoNext() end end)

    footnote = popup:CreateFontString(nil, "OVERLAY")
    footnote:SetFont(FONT, 12, "")
    footnote:SetTextColor(1, 1, 1, 0.35)
    footnote:SetJustifyH("CENTER")
    footnote:SetWordWrap(true)
    if footnote.SetMaxLines then footnote:SetMaxLines(2) end
    -- Centered on the popup and on the button row's middle, so one line or
    -- two sit level with Back and Next; as wide as the room clear of the
    -- wider button on both sides.
    PP.Width(footnote, POPUP_W - 2 * SIDE - 2 * math.max(BTN_BACK_W, BTN_NEXT_W) - 48)
    PP.Point(footnote, "CENTER", backBtn, "CENTER", POPUP_W / 2 - SIDE - BTN_BACK_W / 2, 0)

    -- Combat edges, registered only while the wizard shows: the footnote and
    -- Finish follow combat; for the fight the keys pass on (set as combat
    -- starts, before the lockdown) and the dimmer lets clicks and camera drags
    -- through to the world (a plain frame of ours: its mouse is free in
    -- combat); both are taken back when it ends, and an options load that
    -- waited goes on.
    evf = CreateFrame("Frame")
    evf:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            if not InCombatLockdown() then popup:SetPropagateKeyboardInput(true) end
            dimmer:EnableMouse(false)
        elseif event == "PLAYER_REGEN_ENABLED" then
            dimmer:EnableMouse(true)
            EllesmereUI.PopupTakeKeys(popup)
            if waitCombat and pendingKey then
                LoadOptionsNow()
                return
            end
        end
        PaintChrome()
    end)

    W._ui.dimmer, W._ui.popup, W._ui.back, W._ui.next = dimmer, popup, backBtn, nextBtn
    W._ui.eyebrow, W._ui.title, W._ui.subtitle, W._ui.footnote = eyebrow, title, subtitle, footnote
    W._ui.waitHost, W._ui.stepArea = waitHost, stepArea
    return true
end

-------------------------------------------------------------------------------
--  Show / Settle
-------------------------------------------------------------------------------
local FinishWork, ReleaseConflictCheck

-- W.Show(opts): opts.resume = from the Style step (no Modules step);
-- opts.preview = /euiwizard's look (Finish closes it, nothing applied);
-- opts.newProfile = a new profile's name (Finish makes it, then applies).
-- Opens only for the session's own decision: the retired picker names
-- (ShowFirstInstallPopup, ShowStyleChoicePopup) call it too, and on a set-up
-- install a Finish would rewrite its layout, windows and module states.
function W.Show(opts)
    opts = opts or {}
    if shown then return true end
    if not (EllesmereUI._setupWizardDue or opts.preview) then return false end
    if not defList[1] or not BuildShell() then return false end
    renderedAtOpen = EllesmereUI.RenderedLook and EllesmereUI.RenderedLook() or nil
    -- Off: the options addon is turned off (the steps that need it and the
    -- Style step are left out); Gone: it cannot load (turned off, or its load
    -- failed: the steps that need it are left out).
    W._optionsOff = not OptionsLoadable()
    W._optionsGone = W._optionsOff
    W._optionsTried = nil
    if not ctx then
        ctx = {
            W = STEP_W, H = STEP_H, font = FONT,
            EG = EllesmereUI.ELLESMERE_GREEN, PP = EllesmereUI.PanelPP,
            IS_FOREVER = IS_FOREVER, Changed = Changed, Advance = Advance,
            L = EllesmereUI.L, Lf = EllesmereUI.Lf,
        }
        W._ctx = ctx
    end
    ctx.hasOptions = OptionsLoaded()
    -- One state table for the session (built steps keep it): emptied and
    -- filled again by every step's init, in order.
    for k in pairs(state) do state[k] = nil end
    state.resume = opts.resume and true or nil
    state.preview = opts.preview and true or nil
    state.newProfile = (not state.resume and type(opts.newProfile) == "string" and opts.newProfile ~= "")
        and opts.newProfile or nil
    for _, def in ipairs(defList) do
        if def.init then Safe(def.init, state, ctx) end
    end
    local list = AvailableList(scratch)
    if not list[1] then
        -- Nothing left to ask (a resume with the options addon off and no
        -- step that works without it): done, with no window and no reload.
        -- A new profile is not made then (its caller prints why).
        if not state.preview and not state.newProfile then
            running = true
            Safe(FinishWork)
            running = false
            if state.resume then ReleaseConflictCheck() end
        end
        return false
    end
    running = true
    finishing = nil
    pendingKey, fromKey, waitCombat = nil, nil, nil
    for key, h in pairs(hosts) do h:Hide() end
    curKey = nil

    InstallGuards()
    EllesmereUI._setupWizardActive = true
    WakeCursor()

    shown = true
    dimmer:Show()
    ShowStep(list[1])
    evf:RegisterEvent("PLAYER_REGEN_DISABLED")
    evf:RegisterEvent("PLAYER_REGEN_ENABLED")
    -- Controller: the wizard has no other way on, so the pointer comes up.
    if EllesmereUI.PadNative and EllesmereUI.PadNative() and EllesmereUI.RaiseGamePadCursor then
        EllesmereUI.RaiseGamePadCursor()
    end
    -- Texts laid out behind a hidden frame measure unwrapped: once more a
    -- frame later.
    C_Timer.After(0, function() if shown then PaintChrome() end end)
    return true
end

function W.IsShown() return shown end

-- An import settled the first run (EllesmereUI_Profiles.lua): the wizard is
-- done for this install, and one showing closes with nothing written (the
-- import's caller reloads).
function W.Settle()
    local db = EllesmereUIDB
    if type(db) == "table" then
        db.setupWizardPending = nil
        db.setupWizardDone = true
        db.styleChoicePending = nil
    end
    EllesmereUI._setupWizardDue = nil
    EllesmereUI._styleChoicePending = nil
    if dimmer and dimmer:IsShown() then dimmer:Hide() end
end

-------------------------------------------------------------------------------
--  New-user seeds (owner 2026-11-30): the defaults a new install starts
--  with, written as it finishes the wizard. This list is the one place a
--  later update changes what new users get: add an entry here, never change
--  a module's own defaults for it (those reach every profile that never set
--  the key, existing users included). The owner's rules:
--    - only at the Finish of a new install, or of a new profile made through
--      the wizard (owner 2026-11-30, into that profile): never on a resume
--      or the /euiwizard preview; profiles copied or imported later, Reset
--      ALL, a module's reset and partner-installer installs keep the plain
--      module defaults
--    - after every step's apply and the module sweep, so a seed wins over a
--      wizard pick of the same setting
--    - into the active profile whatever modules were kept, so a module turned
--      on later starts with the new-user look
--  An entry: key (unique), date and why (the owner's ask), options (true: it
--  needs the options addon, loaded first), run(S, st), st the wizard's picks
--  (a seed that follows a pick reads it through a test such as W.PickedEui).
--  Each runs in its own pcall, in list order. ready(S, st), optional, runs
--  before the Theme step's switch too: it makes what that step dresses of the
--  bars the seed turns on (a theme skips a bar the profile does not have).
--  The kit S:
--    S.Module(folder, sub)    the active profile's table for a module (sub:
--                             one of its sub-tables), each made when missing
--    S.WithProfileStyles(fn)  fn with the style gates answering from the
--                             profile, as the theme step switches (fn does
--                             not run while that step's file is missing)
-------------------------------------------------------------------------------
local Seed = {}

function Seed.Module(folder, sub)
    local db = EllesmereUIDB
    if type(db.profiles) ~= "table" then db.profiles = {} end
    local name = db.activeProfile or "Default"
    if type(db.profiles[name]) ~= "table" then db.profiles[name] = {} end
    local prof = db.profiles[name]
    if type(prof.addons) ~= "table" then prof.addons = {} end
    local t = prof.addons[folder]
    if type(t) ~= "table" then
        t = {}
        prof.addons[folder] = t
    end
    if sub == nil then return t end
    if type(t[sub]) ~= "table" then t[sub] = {} end
    return t[sub]
end

function Seed.WithProfileStyles(fn)
    local scope = W.WithProfileStyles
    if scope then return scope(fn) end
end

-- The Appearance Windows tab instances (adapter ids) a new install starts
-- square (owner 2026-11-30): the radius seed below leaves them out, and the
-- Theme step puts them back to 0 under every theme but Soft
-- (EllesmereUI_SetupWizard_MotionTheme.lua).
W.SQUARE_WINDOWS = { chat = true, damagemeters = true, questtracker = true }

-- A new install that picked EllesmereUI Style on the Style step (never a
-- resume, whose seeds do not run): the seeds below that follow the pick read
-- it, and the layout step reserves the data bars' room by it.
function W.PickedEui(st)
    return st ~= nil and not st.resume and st.style == "eui"
end

-- The same for WoW Forever Style.
function W.PickedForever(st)
    return st ~= nil and not st.resume and st.style == "forever"
end

-- Action Bars' one Blizzard data bar switch (useBlizzardDataBars: the XP,
-- reputation and House Favor bars together, so the reputation bar follows the
-- XP bar) off, and no XP frame art: the XP Bar Style's EllesmereUI pick.
-- WoW Forever defaults to Blizzard's bars; retail already starts on these.
local function EuiDataBars(S, st)
    if not W.PickedEui(st) then return end
    local ab = S.Module("EllesmereUIActionBars")
    ab.useBlizzardDataBars = false
    local bars = ab.bars
    local xp = type(bars) == "table" and bars.XPBar
    if type(xp) == "table" then xp.xpArt = nil end
end

local SEEDS = {
    {
        key = "cursorOff", date = "2026-11-29",
        why = "The cursor circle starts off (the wizard brief).",
        run = function(S) S.Module("EllesmereUIQoL", "cursor").enabled = false end,
    },
    {
        key = "windowsRadius", date = "2026-11-30", options = true, freshOnly = true,
        why = "Corner Radius 6 on the Appearance Windows tab, whatever the theme; not Chat, Damage Meters or Quest Tracker.",
        -- freshOnly: the tooltip, popup and window-skin radius are account-wide
        -- (EllesmereUIDB), so a Create New profile run, whose other profiles
        -- keep their look, skips it; a fresh install or a Reset ALL run seeds
        -- it (owner 2026-12-01).
        -- Through that tab's own control, so it reaches what the tab reaches
        -- (tooltips, popups, window skins and the modules it covers) and skips
        -- what it skips (a module on another style, a reskin turned off), less
        -- W.SQUARE_WINDOWS (owner 2026-11-30: Chat, Damage Meters and the
        -- Quest Tracker start square, or at Soft's own corners). No Undo is
        -- kept.
        run = function(S)
            local Looks = EllesmereUI._Looks
            if not (Looks and Looks.SetAll) then return end
            S.WithProfileStyles(function()
                Looks.SetAll("windows", "radius", 6, W.SQUARE_WINDOWS)
                Looks.Drop()
            end)
        end,
    },
    {
        key = "questTracker", date = "2026-11-30",
        why = "Quest Tracker: Header Line Below Header at 50% opacity, and a 1 px border.",
        -- Below Header shows on the WoW Forever EUI Quest Tracker (Blizzard's
        -- tracker keeps its line at the top), with the Header Line Settings
        -- cog's Opacity at 50 (lineAlpha, 0 to 100, unset = 100). 1 px is the
        -- step itself on Solid, the unset style, whose unset color is white
        -- at 18%. cleanBorderSize: the border the Appearance theme Clean draws
        -- in this profile, in place of the module's default (none).
        run = function(S)
            local q = S.Module("EllesmereUIQuestTracker", "questTracker")
            q.topLinePos = "below"
            q.lineAlpha = 50
            q.bgBorderSize = 1
            if q.bgBorderSizePx then q.bgBorderSizePx = false end
            q.cleanBorderSize = 1
        end,
    },
    {
        key = "foreverQuestTracker", date = "2026-12-01",
        why = "WoW Forever Style picked: the EUI Quest Tracker with Background 0, Border Size 0 and Header Line None.",
        -- After the questTracker seed, which it overrides for this pick:
        -- Background is bgAlpha (0 to 1, unset 0.5), Border Size is
        -- bgBorderSize (0 = no border; its exact-pixel companion cleared),
        -- Header Line None is showTopLine false (the line's Opacity and
        -- position stay for a later pick of a line).
        run = function(S, st)
            if not W.PickedForever(st) then return end
            local q = S.Module("EllesmereUIQuestTracker", "questTracker")
            q.bgAlpha = 0
            q.bgBorderSize = 0
            if q.bgBorderSizePx then q.bgBorderSizePx = false end
            q.cleanBorderSize = nil
            q.showTopLine = false
        end,
    },
    {
        key = "restedIndicator", date = "2026-11-30",
        why = "The player frame's Rested Indicator on, its cog's Animated on, Y Offset 10.",
        -- The Unit Frames profile's restedIndicator table (EllesmereUI.RestedGet /
        -- RestedSet), which the Quality of Life and Unit Frames rows share and
        -- which wins over the old account-wide keys.
        run = function(S)
            local r = S.Module("EllesmereUIUnitFrames", "restedIndicator")
            r.showRestedIndicator = true
            r.restedIndicatorAnimated = true
            r.restedIndicatorYOffset = 10
        end,
    },
    {
        key = "euiDataBars", date = "2026-11-30",
        why = "EllesmereUI Style picked: the EllesmereUI XP and reputation bars, WoW Forever included.",
        run = EuiDataBars,
        ready = EuiDataBars,
    },
    {
        key = "euiAuraBars", date = "2026-11-30",
        why = "EllesmereUI Style picked: Player Aura Bars on, on both clients.",
        -- The switch its page's Enable button sets (ns.PAB_SetEnabled); the
        -- bars build at the Finish reload.
        run = function(S, st)
            if not W.PickedEui(st) then return end
            S.Module("EllesmereUIUnitFrames", "playerAuraBars").enabled = true
        end,
        -- The two default bars' tables, which the module makes as it first
        -- builds the bars. The switch itself stays for run: it builds them.
        ready = function(S, st)
            if not W.PickedEui(st) then return end
            local s = S.Module("EllesmereUIUnitFrames", "playerAuraBars")
            s.defaultBuffs = s.defaultBuffs or {}
            s.defaultDebuffs = s.defaultDebuffs or {}
        end,
    },
    {
        key = "foreverRetailBags", date = "2026-12-01",
        why = "EllesmereUI Style picked on WoW Forever: Action Bars' Retail Bag Skin on.",
        -- The Menu, Bags & Rep Bars row's key (EUI_ActionBars_RetailBags.lua,
        -- WoW Forever only): the bag bar in retail's look from the Finish
        -- reload, in place of the Blizzard Skins+ Bag Bar skin.
        run = function(S, st)
            if not (EllesmereUI.IS_FOREVER and W.PickedEui(st)) then return end
            S.Module("EllesmereUIActionBars").retailBagSkin = true
        end,
    },
    {
        key = "appearanceNewSeen", date = "2026-11-30",
        why = "No NEW badge on Appearance: it is new only to users who had EllesmereUI before.",
        -- The account flag the sidebar's badge reads (EllesmereUI_Panel.lua;
        -- otherwise set when Appearance is first opened, and cleared by
        -- /euiresethint).
        run = function()
            EllesmereUIDB.appearanceNewSeen = true
        end,
    },
}

-- A Create New profile run skips the freshOnly seeds (account-wide writes).
local function SeedRuns(seed, st)
    return not (seed.freshOnly and st and st.newProfile)
end

local function SeedsWantOptions(st)
    for _, seed in ipairs(SEEDS) do
        if seed.options and SeedRuns(seed, st) then return true end
    end
    return false
end

local function RunSeeds(st)
    for _, seed in ipairs(SEEDS) do
        if SeedRuns(seed, st) then Safe(seed.run, Seed, st) end
    end
end

-- The Theme step's, before its switch (EllesmereUI_SetupWizard_MotionTheme.lua).
function W.ReadySeeds(st)
    for _, seed in ipairs(SEEDS) do Safe(seed.ready, Seed, st) end
end

-------------------------------------------------------------------------------
--  Finish: one click, refused in combat. The reload is asked for first, then
--  every available step's apply runs in the fixed order as the reload's
--  pre-reload work, each in its own pcall, then the new-user seeds, then the
--  stamps.
-------------------------------------------------------------------------------

-- A profile name not in use: name, else "name 2", "name 3", ... (an import
-- between the request and Finish could have taken it).
local function FreeProfileName(name)
    local _, profiles = EllesmereUI.GetProfileList()
    if type(profiles) ~= "table" or profiles[name] == nil then return name end
    local n = 2
    while profiles[name .. " " .. n] ~= nil do n = n + 1 end
    return name .. " " .. n
end

FinishWork = function()
    if type(EllesmereUIDB) ~= "table" then EllesmereUIDB = {} end
    local db = EllesmereUIDB
    -- A new profile first, made active, so every apply and seed below writes
    -- into it. Nothing is applied when it cannot be made (the picks would
    -- land on the profile this session started on).
    if state.newProfile then
        local okMade, made = pcall(EllesmereUI.SaveFreshProfile, FreeProfileName(state.newProfile))
        if not okMade then Report(made) end
        if not (okMade and made) then
            EllesmereUI._setupWizardDue = nil
            return
        end
    end
    local list = AvailableList({})
    local byKey, wantsOptions = {}, not state.resume and SeedsWantOptions(state)
    for _, def in ipairs(list) do
        -- A step whose build raised showed nothing: its preselection, never
        -- seen, is not applied.
        if not (def.build and handles[def.key] == false) then
            byKey[def.key] = def
            if def.needsOptions or def.key == "style" then wantsOptions = true end
        end
    end
    if wantsOptions then
        Safe(EllesmereUI.EnsureOptionsLoaded)
        ctx.hasOptions = OptionsLoaded()
    end
    for _, key in ipairs(APPLY_ORDER) do
        local def = byKey[key]
        if def and def.apply then Safe(def.apply, state, ctx) end
    end
    -- A step of a key outside the six, after them, before the module sweep.
    for _, def in ipairs(list) do
        if byKey[def.key] == def and not APPLY_KNOWN[def.key] and def.apply then Safe(def.apply, state, ctx) end
    end
    local mods = byKey.modules
    if mods and mods.apply then Safe(mods.apply, state, ctx) end
    -- The new-user seeds, last, so they win over the steps' picks (not on a
    -- resume: that install had its own first session).
    if not state.resume then RunSeeds(state) end

    -- A new profile on a set-up install: the first-run stamps are not its.
    if state.newProfile then
        EllesmereUI._setupWizardDue = nil
        return
    end

    db.firstInstallPopupShown = true
    db.bagsUserChosen = true
    db.styleChoicePending = nil
    db.setupWizardPending = nil
    db.setupWizardDone = true
    db.release10IntroShown = true
    db.kickTrackerIntroShown = true
    EllesmereUI._styleChoicePending = nil
    EllesmereUI._setupWizardDue = nil
    EllesmereUI._firstInstallPending = nil
end

Finish = function()
    if finishing then return end
    if InCombatLockdown() then
        EllesmereUI.PrintError(L("The setup cannot finish during combat. Finish it once combat ends."))
        return
    end
    if state.preview then
        -- /euiwizard: a look only. Closes with nothing written.
        dimmer:Hide()
        EllesmereUI._setupWizardDue = nil
        EllesmereUI.Print(EllesmereUI.COLOR_CODES.BRAND .. "EllesmereUI:|r "
            .. L("Setup preview closed. Nothing was changed."))
        return
    end
    finishing = true
    -- The reload first in the click (WoW Forever refuses one asked for later).
    EllesmereUI.RequestReload(nil, nil, FinishWork)
end
W._Finish = Finish

-------------------------------------------------------------------------------
--  Trigger: the decision at the parent's ADDON_LOADED (before the files
--  after this one in the TOC read the handshake), the show 0.5 s after the
--  loading screen goes (8 s fallback), as the login popups do.
-------------------------------------------------------------------------------
ReleaseConflictCheck = function()
    EllesmereUI._styleChoicePending = nil
    if EllesmereUIDB and EllesmereUIDB.firstInstallPopupShown and EllesmereUI._RunConflictCheck then
        C_Timer.After(0.3, EllesmereUI._RunConflictCheck)
    end
end

-- The show is not wanted this session after all: the openers and the cursor
-- circle are free again, and a resumed install's conflict check goes on.
local function StandDown()
    EllesmereUI._setupWizardDue = nil
    if due == "resume" then ReleaseConflictCheck() end
    WakeCursor()
end

local waitFrame
local function TryShow()
    if not EllesmereUI._setupWizardDue then return end
    -- Nothing in the wizard can finish in combat, and a modal shown there would
    -- hold the screen: it waits for the fight to end (a frame registered only
    -- for that wait).
    if InCombatLockdown() then
        if not waitFrame then
            waitFrame = CreateFrame("Frame")
            waitFrame:SetScript("OnEvent", function(self)
                self:UnregisterEvent("PLAYER_REGEN_ENABLED")
                TryShow()
            end)
        end
        waitFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    if due == "preview" then
        if not W.Show({ preview = true }) then EllesmereUI._setupWizardDue = nil; WakeCursor() end
        return
    end
    if due == "profile" then
        if not W.Show({ newProfile = newProfileName }) then
            StandDown()
            EllesmereUI.PrintError(L("The setup could not open, so no profile was made."))
        end
        return
    end
    local db = EllesmereUIDB
    if type(db) ~= "table" or db.setupWizardDone then
        EllesmereUI._setupWizardDue = nil
        WakeCursor()
        return
    end
    -- A registered partner installer owns the first run: the wizard stays
    -- silent. A fresh install keeps its handshake and pending stamp (the
    -- installer's import settles both; a session with no registration brings
    -- the wizard back); a resumed one is done with the old style picker.
    if EllesmereUI._externalInstaller then
        if due == "resume" then db.styleChoicePending = nil end
        StandDown()
        return
    end
    if not W.Show({ resume = due == "resume" }) and not (EllesmereUIDB and EllesmereUIDB.setupWizardDone) then
        StandDown()
    end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, addonName)
    if event == "ADDON_LOADED" then
        if addonName ~= "EllesmereUI" then return end
        self:UnregisterEvent("ADDON_LOADED")
        due = Decide(EllesmereUIDB)
        if due == "fresh" then
            if type(EllesmereUIDB) ~= "table" then EllesmereUIDB = {} end
            EllesmereUIDB.setupWizardPending = true
            -- The first-install handshake: first-login popups stay silent and
            -- reload prompts wait (the wizard ends in its own reload).
            EllesmereUI._firstInstallPending = true
            EllesmereUI._setupWizardDue = true
        elseif due == "resume" then
            -- The auto conflict check (EllesmereUI.lua) holds on this.
            EllesmereUI._styleChoicePending = true
            EllesmereUI._setupWizardDue = true
        elseif due == "preview" or due == "profile" then
            EllesmereUI._setupWizardDue = true
        end
        if due then
            -- The openers stay shut from now until the wizard is done.
            InstallGuards()
        else
            -- Every other install never shows it: the steps, the layout sets,
            -- the module roster and the seeds go to the garbage collector
            -- (W.Show then refuses; /euiwizard reloads into a session that
            -- keeps them).
            for k in pairs(defs) do defs[k] = nil end
            for i = #defList, 1, -1 do defList[i] = nil end
            for i = #SEEDS, 1, -1 do SEEDS[i] = nil end
            W._Layout, moduleGroups = nil, nil
            EllesmereUI._LayoutSets = nil
        end
    elseif event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")
        if not due then return end
        local function Go()
            if self._go == nil then return end
            self._go = nil
            self:UnregisterEvent("LOADING_SCREEN_DISABLED")
            C_Timer.After(0.5, TryShow)
        end
        self._go = Go
        self:RegisterEvent("LOADING_SCREEN_DISABLED")
        C_Timer.After(8, Go)
    elseif event == "LOADING_SCREEN_DISABLED" then
        if self._go then self._go() end
    end
end)

-- /euiwizard: a look at the wizard on any install. It reloads into a session
-- that shows it as a preview: every step works, and Finish closes it with
-- nothing written (the flag is cleared as that session decides).
SLASH_EUISETUPWIZARD1 = "/euiwizard"
SlashCmdList.EUISETUPWIZARD = function()
    if type(EllesmereUIDB) ~= "table" then return end
    EllesmereUIDB.setupWizardPreview = true
    EllesmereUI.RequestReload()
end

-- Profiles & Presets > Create New > Run the Setup Wizard: reloads into a
-- session that runs the wizard for a new profile of this name (the steps are
-- dropped at login on a set-up install, so they need a session that keeps
-- them). Call from a click: the reload is asked for first. Nothing is made
-- until its Finish; a logout or Cancel drops the request.
function W.RequestNewProfile(name)
    if type(EllesmereUIDB) ~= "table" or type(name) ~= "string" or name == "" then return false end
    EllesmereUI.RequestReload(nil, nil, function() EllesmereUIDB.setupWizardNewProfile = name end)
    return true
end
