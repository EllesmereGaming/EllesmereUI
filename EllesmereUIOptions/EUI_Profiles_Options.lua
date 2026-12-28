if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Profiles_Options.lua -- Global Settings > Profiles (and its Presets
--  subpage). It registers nothing: the Global Settings module
--  (EUI__General_Options.lua) dispatches its builder.
-------------------------------------------------------------------------------
local _, ns = ...
local PP = EllesmereUI.PanelPP

-- Options page pool (EllesmereUI_FramePool.lua): frames made here on a pool
-- host are reset and dressed again by the next build instead of made anew;
-- elsewhere this is CreateFrame. The profiles root is kept for the session
-- (PROFILES_ROOT owns it), so everything built on it is pooled.
local CreateFrame = EllesmereUI._Pool.CreateFrame
local PoolKept, PoolBegin, PoolManaged = EllesmereUI._Pool.Kept, EllesmereUI._Pool.Begin, EllesmereUI._Pool.Managed
local PoolGen, PoolIsIdle = EllesmereUI._Pool.Gen, EllesmereUI._Pool.IsIdle
local PROFILES_ROOT = {}

-- A standalone build's lists hold its own module, and on import the ones the
-- string carries (included, by canonical folder).
local IS_STANDALONE = EllesmereUI._IS_STANDALONE
local function OwnRows(map, included)
    if not IS_STANDALONE then return map end
    local own = {}
    for _, entry in ipairs(map) do
        if EllesmereUI.IsModuleAddonLoaded(entry.folder) or included and included[entry.canon or entry.folder] then
            own[#own + 1] = entry
        end
    end
    return own
end
-- Its Include menus leave out what its module never has (no movers, no overrides).
local function OwnIncludes(rowDefs)
    for i = IS_STANDALONE and #rowDefs or 0, 1, -1 do
        local label = rowDefs[i].label
        if label == "Overrides" and not EllesmereUI._Offers("overrides")
            or label == "Unlock Mode Layout" and not EllesmereUI._Offers("movers") then table.remove(rowDefs, i) end
    end
end

-- A deferred callback's frame is still in the dress it had when the callback
-- was scheduled (gen = PoolGen(obj) then): a rebuild dresses the same pooled
-- frames again, so a callback from before it must leave them alone.
local function SameDress(obj, gen)
    return PoolGen(obj) == gen and not PoolIsIdle(obj)
end

---------------------------------------------------------------------------
--  Create New (owner 2026-11-30): a copy of the current profile, or a new
--  one set up by the setup wizard (EllesmereUI_SetupWizard.lua,
--  W.RequestNewProfile: a reload into the wizard, the profile made at its
--  Finish). The choice is a popup in the announcement look: the popup shell
--  and two cards on the style cards' shell, built once a session on its
--  first open, its two small demos playing only while it shows. Without the
--  wizard (a standalone build) Create New copies at once. The accent color
--  only on the eyebrow and the wizard card's top line, title and button
--  (owner 2026-12-01: "there is wayyy too much use of accent color"); the
--  rest is gray and white.
---------------------------------------------------------------------------
local NP_POPUP_W, NP_TOP_PAD, NP_CARDS_GAP = 680, 30, 28
local NP_CARD_W, NP_CARD_H, NP_STAGE_H = 300, 318, 132
-- The cards' stage: the card less the shell's side margins (EllesmereUI_StyleCards.lua).
local NP_STAGE_W = NP_CARD_W - 26
-- The copy card's color (its top line, title, tag and button), and the demos' ink.
local NP_GRAY = 0.78
local NP_INK = { r = 1, g = 1, b = 1 }

local function NewProfileWizard()
    local W = EllesmereUI._SetupWizard
    return W and W.RequestNewProfile or nil
end

-- True, with the Name Taken note shown, when a profile of that name exists.
local function ProfileNameTaken(name)
    local _, profiles = EllesmereUI.GetProfileList()
    if not (profiles and profiles[name]) then return false end
    EllesmereUI:ShowConfirmPopup({
        title = EllesmereUI.L("Name Taken"),
        message = EllesmereUI.Lf("A profile named \"%1$s\" already exists. Please choose a different name.", name),
        confirmText = EllesmereUI.L("OK"),
        hideCancel = true,
        onConfirm = function() end,
    })
    return true
end

-- The profile assigned to the current spec, which every login and reload loads
-- over the active one; nil when there is none.
local function CurrentSpecProfile()
    local si = C_SpecializationInfo.GetSpecialization() or 0
    local sid = si > 0 and C_SpecializationInfo.GetSpecializationInfo(si) or nil
    local assigned = sid and EllesmereUI.GetSpecProfile(sid)
    local _, profiles = EllesmereUI.GetProfileList()
    return assigned and profiles[assigned] and assigned or nil
end

-- The name prompt both ways share; onName(name) runs inside the confirm click:
-- the prompt's own, or the notice's when the spec's assigned profile will be
-- loaded instead of the new one.
local function AskProfileName(title, confirmText, onName)
    EllesmereUI:ShowInputPopup({
        title       = title,
        message     = EllesmereUI.L("Enter a name for the new profile:"),
        placeholder = EllesmereUI.L("My Profile"),
        confirmText = confirmText,
        cancelText  = EllesmereUI.L("Cancel"),
        onConfirm   = function(name)
            name = name and strtrim(name) or ""
            if name == "" or ProfileNameTaken(name) then return end
            local assigned = CurrentSpecProfile()
            if not assigned then onName(name); return end
            EllesmereUI:ShowConfirmPopup({
                title       = title,
                message     = EllesmereUI.Lf("Your current spec has an assigned profile, so \"%1$s\" will be loaded after the reload. \"%2$s\" will be saved but not loaded. Switch specs or remove the spec assignment to use it.", assigned, name),
                confirmText = EllesmereUI.L("Continue"),
                cancelText  = EllesmereUI.L("Cancel"),
                onConfirm   = function() onName(name) end,
            })
        end,
    })
end

local function CopyCurrentProfile()
    AskProfileName(EllesmereUI.L("Copy Profile"), EllesmereUI.L("Save"), function(name)
        -- The reload first, then the copy and the switch to it as its
        -- pre-reload work.
        EllesmereUI.RequestReload(EllesmereUI.L("Copy Profile"), EllesmereUI.L("Reload to finish switching to the new profile."),
            function() EllesmereUI.SaveCurrentAsProfile(name) end)
    end)
end

local function SetUpNewProfile()
    local request = NewProfileWizard()
    if not request then return end
    AskProfileName(EllesmereUI.L("New Profile"), EllesmereUI.L("Start Setup"), function(name) request(name) end)
end

-- A looping group on a holder of its own: each step { seconds, onPlay,
-- onUpdate(p) }. It plays only while its stage shows.
local function NPLoop(stage, steps, onLoop)
    local holder = _G.CreateFrame("Frame", nil, stage)
    holder:SetSize(1, 1)
    holder:SetPoint("TOPLEFT")
    local ag = holder:CreateAnimationGroup()
    ag:SetLooping("REPEAT")
    for i, st in ipairs(steps) do
        local a = ag:CreateAnimation("Animation")
        a:SetOrder(i)
        a:SetDuration(st[1])
        if st[2] then a:SetScript("OnPlay", st[2]) end
        if st[3] then
            local fn = st[3]
            a:SetScript("OnUpdate", function(self) fn(self:GetProgress() or 0) end)
        end
    end
    if onLoop then ag:SetScript("OnLoop", onLoop) end
    stage:HookScript("OnShow", function() ag:Play() end)
    stage:HookScript("OnHide", function() ag:Stop() end)
    return ag
end

local function NPTex(parent, layer, r, g, b, a, w, h, x, y)
    local t = parent:CreateTexture(nil, layer)
    t:SetColorTexture(r, g, b, a)
    PP.Size(t, w, h)
    PP.Point(t, "TOPLEFT", parent, "TOPLEFT", x, y)
    return t
end

-- A small screen with a few frames on it (frames, cast bar, action bar,
-- minimap, chat), the same on both copies.
local MINI_W, MINI_H = 104, 64
local function NPMiniScreen(stage, MakeBorder, INK, x, y, isNew)
    local f = _G.CreateFrame("Frame", nil, stage)
    f:SetFrameLevel(stage:GetFrameLevel() + 1)
    PP.Size(f, MINI_W, MINI_H)
    PP.Point(f, "TOPLEFT", stage, "TOPLEFT", x, y)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.035, 0.035, 0.04, 1)
    if isNew then
        MakeBorder(f, 1, 1, 1, 0.35, PP)
    else
        MakeBorder(f, 1, 1, 1, 0.12, PP)
    end
    local function Box(a, w, h, bx, by) NPTex(f, "ARTWORK", INK.r, INK.g, INK.b, a, w, h, bx, by) end
    Box(0.60, 26, 6, 12, -30)            -- player
    Box(0.60, 26, 6, 66, -30)            -- target
    Box(0.40, 32, 3, 36, -42)            -- cast bar
    for i = 0, 5 do Box(0.32, 7, 7, 26 + i * 9, -50) end   -- action bar
    Box(0.20, 10, 10, 88, -6)            -- minimap
    Box(0.13, 16, 12, 6, -46)            -- chat
    return f
end

-- Copy: the profile you are on, and its copy, with three dots carrying it
-- across (lit in turn, then a rest).
local function DrawCopyStage(stage, MakeBorder, font, INK, b)
    local top = math.floor((NP_STAGE_H - (MINI_H + 8 + 12)) / 2)
    local leftX = 16
    local rightX = NP_STAGE_W - 16 - MINI_W
    NPMiniScreen(stage, MakeBorder, INK, leftX, -top, false)
    NPMiniScreen(stage, MakeBorder, INK, rightX, -top, true)

    local function Label(x, a)
        local fs = stage:CreateFontString(nil, "OVERLAY")
        fs:SetFont(font, 11, "")
        fs:SetTextColor(1, 1, 1, a)
        fs:SetJustifyH("CENTER")
        fs:SetWordWrap(false)
        PP.Width(fs, MINI_W)
        PP.Point(fs, "TOPLEFT", stage, "TOPLEFT", x, -(top + MINI_H + 8))
        return fs
    end
    b.copyFrom = Label(leftX, 0.55)
    Label(rightX, 0.85):SetText(EllesmereUI.L("New Profile"))

    local gapMid = math.floor((leftX + MINI_W + rightX) / 2)
    local dotY = -(top + math.floor(MINI_H / 2) - 2)
    local dots = {}
    for i = 1, 3 do
        dots[i] = NPTex(stage, "ARTWORK", INK.r, INK.g, INK.b, 0.8, 4, 4, gapMid - 12 + (i - 1) * 8, dotY)
        dots[i]:SetAlpha(0)
    end
    NPLoop(stage, {
        { 1.2, nil, function(p)
            for i = 1, 3 do
                local d = math.abs(p * 4 - i)
                dots[i]:SetAlpha(d < 1 and (1 - d) or 0)
            end
        end },
        { 0.8, function() for i = 1, 3 do dots[i]:SetAlpha(0) end end },
    })
end

-- The setup wizard: its step dots over three small pick cards, the pick
-- moving from card to card and the step moving on each round.
local function DrawWizardStage(stage, MakeBorder, font, INK)
    local DOT, CUR, GAP, STEPS = 8, 22, 8, 3
    local total = (STEPS - 1) * (DOT + GAP) + CUR
    local dotX0 = math.floor((NP_STAGE_W - total) / 2)
    local dots = {}
    for i = 1, STEPS do
        dots[i] = stage:CreateTexture(nil, "ARTWORK")
        dots[i]:SetColorTexture(1, 1, 1, 1)
    end
    local step = 2
    local function PaintDots()
        local x = dotX0
        for i = 1, STEPS do
            local w = (i == step) and CUR or DOT
            dots[i]:ClearAllPoints()
            PP.Size(dots[i], w, DOT)
            PP.Point(dots[i], "TOPLEFT", stage, "TOPLEFT", x, -16)
            if i < step then
                dots[i]:SetColorTexture(INK.r, INK.g, INK.b, 0.45)
            elseif i == step then
                dots[i]:SetColorTexture(INK.r, INK.g, INK.b, 0.9)
            else
                dots[i]:SetColorTexture(1, 1, 1, 0.16)
            end
            x = x + w + GAP
        end
    end

    local CW, CH, CGAP = 66, 76, 12
    local cx0 = math.floor((NP_STAGE_W - (3 * CW + 2 * CGAP)) / 2)
    local cards = {}
    for i = 1, 3 do
        local c = _G.CreateFrame("Frame", nil, stage)
        c:SetFrameLevel(stage:GetFrameLevel() + 1)
        PP.Size(c, CW, CH)
        PP.Point(c, "TOPLEFT", stage, "TOPLEFT", cx0 + (i - 1) * (CW + CGAP), -38)
        NPTex(c, "BACKGROUND", 0.06, 0.06, 0.065, 1, CW, CH, 0, 0)
        local brd = MakeBorder(c, 1, 1, 1, 0.12, PP)
        NPTex(c, "BORDER", 0.03, 0.03, 0.035, 1, CW - 12, 32, 6, -6)
        -- Each card's small picture: bars, a block, a grid.
        if i == 1 then
            NPTex(c, "ARTWORK", INK.r, INK.g, INK.b, 0.55, 30, 4, 18, -14)
            NPTex(c, "ARTWORK", INK.r, INK.g, INK.b, 0.35, 30, 4, 18, -22)
        elseif i == 2 then
            NPTex(c, "ARTWORK", INK.r, INK.g, INK.b, 0.5, 18, 18, 24, -13)
        else
            for k = 0, 2 do
                NPTex(c, "ARTWORK", INK.r, INK.g, INK.b, 0.45, 6, 6, 19 + k * 10, -12)
                NPTex(c, "ARTWORK", INK.r, INK.g, INK.b, 0.25, 6, 6, 19 + k * 10, -22)
            end
        end
        NPTex(c, "ARTWORK", 1, 1, 1, 0.45, 36, 3, 6, -45)
        local btn = NPTex(c, "ARTWORK", INK.r, INK.g, INK.b, 0.1, CW - 12, 10, 6, -58)
        cards[i] = { brd = brd, btn = btn }
    end
    local function Pick(sel)
        for i = 1, 3 do
            local on = i == sel
            if on then
                cards[i].brd:SetColor(INK.r, INK.g, INK.b, 0.7)
                cards[i].btn:SetColorTexture(INK.r, INK.g, INK.b, 0.4)
            else
                cards[i].brd:SetColor(1, 1, 1, 0.12)
                cards[i].btn:SetColorTexture(INK.r, INK.g, INK.b, 0.1)
            end
        end
    end
    PaintDots()
    Pick(1)
    NPLoop(stage, {
        { 1.1, function() Pick(1) end },
        { 1.1, function() Pick(2) end },
        { 1.1, function() Pick(3) end },
    }, function()
        step = (step % STEPS) + 1
        PaintDots()
    end)
end

local npBuilt

local function BuildNewProfilePopup()
    local FONT = EllesmereUI._font or EllesmereUI.EXPRESSWAY
        or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
    local EG = EllesmereUI.ELLESMERE_GREEN
    local b = {}
    local Close
    local dimmer, popup = EllesmereUI.BuildPopupShell("EUINewProfileChoice", {
        w = NP_POPUP_W, h = 560, bump = 1.15,
        onEscape = function() Close() end,
        onDimmerDown = function() Close() end,
    })
    dimmer:Hide()
    b.dimmer = dimmer
    Close = function() dimmer:Hide() end

    local function Text(size, r, g, bl, a)
        local fs = popup:CreateFontString(nil, "OVERLAY")
        fs:SetFont(FONT, size, "")
        fs:SetTextColor(r, g, bl, a)
        return fs
    end
    local eyebrow = Text(13, EG.r, EG.g, EG.b, 0.9)
    PP.Point(eyebrow, "TOP", popup, "TOP", 0, -NP_TOP_PAD)
    eyebrow:SetText(EllesmereUI.L("NEW PROFILE"))

    local title = Text(26, 1, 1, 1, 1)
    PP.Point(title, "TOP", eyebrow, "BOTTOM", 0, -6)
    title:SetText(EllesmereUI.L("Create a New Profile"))

    local desc = Text(14, 1, 1, 1, 0.5)
    desc:SetWidth(NP_POPUP_W - 120)
    desc:SetJustifyH("CENTER")
    desc:SetWordWrap(true)
    PP.Point(desc, "TOP", title, "BOTTOM", 0, -10)
    desc:SetText(EllesmereUI.L("Start from the profile you are on now, or set up a fresh one step by step."))

    -- The cards' words reach EllesmereUI.L through the cards' shell.
    local cards = EllesmereUI.BuildStyleCards(popup, -200, {
        defs = {
            { key = "copy", r = NP_GRAY, g = NP_GRAY, b = NP_GRAY,
              title = "Copy Current Profile", tag = "EVERYTHING AS IT IS NOW",
              caption = "A new profile with every setting, layout and look of the profile you are on now.",
              draw = function(stage, _, MakeBorder, _, font) DrawCopyStage(stage, MakeBorder, font, NP_INK, b) end },
            { key = "wizard", r = EG.r, g = EG.g, b = EG.b,
              title = "Run the Setup Wizard", tag = "A FRESH START",
              caption = "A new profile from the defaults, set up step by step: style, theme and layout.",
              draw = function(stage, _, MakeBorder, _, font) DrawWizardStage(stage, MakeBorder, font, NP_INK) end },
        },
        buttonText = { copy = "Copy Profile", wizard = "Start Setup" },
        cardW = NP_CARD_W, cardH = NP_CARD_H, stageH = NP_STAGE_H,
        onPick = function(key)
            Close()
            if key == "wizard" then SetUpNewProfile() else CopyCurrentProfile() end
        end,
    })
    if not cards then return nil end
    -- The wizard card keeps the accent on its top line, title and button only.
    if cards.wizard.tag then cards.wizard.tag:SetTextColor(1, 1, 1, 0.5) end

    -- wizardOnly (the patch notes' Setup Wizard card): the copy side greyed
    -- out, its card and button taking no pick.
    function b.SetWizardOnly(on)
        cards.copy:SetState(false, not on)
        cards.copy.card:SetAlpha(on and 0.4 or 1)
    end

    local cancel = EllesmereUI.MakeActionButton(popup, FONT, EllesmereUI.L("Cancel"), 1, 1, 1,
        { w = 200, secondary = true, hoverA = 0.8 })
    cancel:SetScript("OnClick", function() Close() end)

    local footnote = Text(12, 1, 1, 1, 0.35)
    footnote:SetWidth(NP_POPUP_W - 90)
    footnote:SetJustifyH("CENTER")
    footnote:SetWordWrap(true)
    PP.Point(footnote, "TOP", cancel, "BOTTOM", 0, -12)
    footnote:SetText(EllesmereUI.L("The setup wizard reloads your UI to open, and once more when you finish. Nothing is made until then."))

    -- The profile you are on, under its small screen.
    function b.Paint()
        if b.copyFrom then b.copyFrom:SetText(EllesmereUI.GetActiveProfileName()) end
    end

    -- Height from the laid-out text (a hidden or never-rendered font string
    -- reports its unwrapped height: once shown, and again a frame later).
    local cardList = { cards.copy.card, cards.wizard.card }
    local placeOpts = { cardW = NP_CARD_W, cardH = NP_CARD_H }
    function b.Layout()
        local textH = math.ceil(eyebrow:GetStringHeight() or 13) + 6 + math.ceil(title:GetStringHeight() or 26)
            + 10 + math.ceil(desc:GetStringHeight() or 17)
        local cardsTop = NP_TOP_PAD + textH + NP_CARDS_GAP
        EllesmereUI.PlaceStyleCards(popup, -cardsTop, cardList, placeOpts)
        local below = cardsTop + NP_CARD_H + 24
        cancel:ClearAllPoints()
        PP.Point(cancel, "TOP", popup, "TOP", 0, -below)
        local h = below + 38 + 12 + math.ceil(footnote:GetStringHeight() or 12) + 20
        PP.Size(popup, NP_POPUP_W, h)
        EllesmereUI.ClampPopupToScreen(popup, NP_POPUP_W, h)
    end
    return b
end

-- Create New: the choice popup, or the copy at once without the wizard.
-- opts.wizardOnly (the patch notes' Setup Wizard card): the copy side greyed
-- out; without the wizard it opens nothing.
local function ShowNewProfilePopup(opts)
    local wizardOnly = type(opts) == "table" and opts.wizardOnly == true
    if not (NewProfileWizard() and EllesmereUI.BuildPopupShell and EllesmereUI.BuildStyleCards
            and EllesmereUI.MakeActionButton and EllesmereUI.MakeBorder) then
        if not wizardOnly then CopyCurrentProfile() end
        return
    end
    if not npBuilt then
        npBuilt = BuildNewProfilePopup()
        if not npBuilt then
            if not wizardOnly then CopyCurrentProfile() end
            return
        end
    end
    npBuilt.SetWizardOnly(wizardOnly)
    npBuilt.Paint()
    npBuilt.dimmer:Show()
    npBuilt.Layout()
    C_Timer.After(0, function()
        if npBuilt.dimmer:IsShown() then npBuilt.Layout() end
    end)
end
-- The patch notes' Setup Wizard card opens it with { wizardOnly = true }.
EllesmereUI._ShowNewProfilePopup = ShowNewProfilePopup

---------------------------------------------------------------------------
--  Profiles page
---------------------------------------------------------------------------

-- Red warning string from a decoded payload's meta vs the current client; nil when nothing mismatches. skipScale = user already accepted
-- the scale-match popup, so omit the UI-scale line (resolution line still shows).
local function BuildScaleWarning(payload, skipScale)
    if not payload or not payload.meta then return nil end
    local m = payload.meta
    local warnings = {}
    local myScale  = EllesmereUIDB and EllesmereUIDB.ppUIScale or (UIParent and UIParent:GetScale()) or 1
    local expScale = m.euiScale or m.uiScale
    if not skipScale and expScale and math.abs(myScale - expScale) > 0.02 then
        local expPct = math.floor(expScale * 100 + 0.5)
        local myPct  = math.floor(myScale  * 100 + 0.5)
        warnings[#warnings + 1] = EllesmereUI.Lf("UI Scale Issue: Profile was made at %1$d%%, yours is %2$d%%", expPct, myPct)
    end
    local sw, sh = GetPhysicalScreenSize()
    local mySW  = sw and math.floor(sw) or 0
    local mySH  = sh and math.floor(sh) or 0
    local expSW = m.screenW or 0
    local expSH = m.screenH or 0
    if expSW > 0 and expSH > 0 and (mySW ~= expSW or mySH ~= expSH) then
        warnings[#warnings + 1] = EllesmereUI.Lf("Resolution Issue: Profile was made at %1$dx%2$d, yours is %3$dx%4$d", expSW, expSH, mySW, mySH)
    end
    if #warnings == 0 then return nil end
    return EllesmereUI.L("WARNING: Frame positions may be off.") .. "\n" .. table.concat(warnings, "\n")
end

-- Between the string/preset page and the import options page: if the string carries a different UI scale, ask ONCE whether to adopt it.
-- cont(applyScale) ALWAYS runs -- true = apply the imported scale (options page then omits its UI-scale warning), false = keep the user's
-- own. ShowConfirmPopup routes ESC/click-outside to onCancel, so the page transition can never strand.
local function MaybeConfirmUIScale(payload, cont)
    local expScale = payload and payload.data
        and type(payload.data.uiScale) == "number" and payload.data.uiScale or nil
    local myScale = EllesmereUIDB and EllesmereUIDB.ppUIScale
        or (UIParent and UIParent:GetScale()) or 1
    if not expScale or math.abs(myScale - expScale) <= 0.02 then
        cont(false)
        return
    end
    local expPct = math.floor(expScale * 100 + 0.5)
    local myPct  = math.floor(myScale * 100 + 0.5)
    EllesmereUI:ShowConfirmPopup({
        title = EllesmereUI.L("UI Scale Mismatch"),
        message = EllesmereUI.Lf("This profile was made at %1$d%% UI scale; yours is %2$d%%. Change your UI scale to match the imported profile? This will show all profiles at this scale as UI Scale is not a per-profile setting, but can be changed at any time back to your original value.", expPct, myPct),
        confirmText = EllesmereUI.L("Match Scale"),
        cancelText = EllesmereUI.L("Keep Mine"),
        onConfirm = function() cont(true) end,
        onCancel = function() cont(false) end,
    })
end

-- Profile import/export module lists: shared row geometry.
local SIDE_PAD, ROW_H_A, CHK_SZ, STATUS_W = 26, 48, 18, 70
local INCLUDE_CENTER_X = -(SIDE_PAD + STATUS_W + 30 + CHK_SZ / 2)
-- The Blizzard Skins+ row: its key in a string (split literal: the standalone packager
-- must not rename it) and what a profile holds of the module on this client.
local SKINS_KEY = "Ellesmere" .. "UIDragonRiding"
local SKINS_ROW_DESC = EllesmereUI.IS_FOREVER
    and "Chat Bubbles, Disable Window Skins, and the tooltip and World Refresh Timer positions."
    or "Skyriding, Chat Bubbles, Disable Window Skins and the tooltip's position."

-- One module-list checkbox row. o: active (clickable), inactiveText +
-- inactiveColor {r,g,b,a}, visuals (repaint list), onToggle(apply) after
-- the value flips, linked() -> members, own key, display map, linkedTip(list),
-- blockedTip (hover text on inactive rows; nil = silent).
local function BuildAddonListRow(scrollChild, i, item, totalW, o)
    local EG = EllesmereUI.ELLESMERE_GREEN
    local READY_R, READY_G, READY_B = 0.196, 0.737, 0.325
    local rowFrame = CreateFrame("Frame", nil, scrollChild)
    rowFrame:SetSize(totalW, ROW_H_A)
    rowFrame:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -(i - 1) * ROW_H_A)

    local rowAlpha = (i % 2 == 0) and 0.12 or 0.06
    local rowBg = rowFrame:CreateTexture(nil, "BACKGROUND")
    rowBg:SetAllPoints()
    rowBg:SetColorTexture(0, 0, 0, rowAlpha)

    local nameFs = EllesmereUI.MakeFont(rowFrame, 13, nil, 1, 1, 1, 0.9)
    nameFs:SetPoint("TOPLEFT", rowFrame, "TOPLEFT", SIDE_PAD, -10)
    nameFs:SetPoint("RIGHT", rowFrame, "RIGHT", -(CHK_SZ + STATUS_W + SIDE_PAD * 2 + 20), 0)
    nameFs:SetJustifyH("LEFT")
    nameFs:SetWordWrap(false)
    nameFs:SetText(EllesmereUI.L(item.display))

    local descFs = EllesmereUI.MakeFont(rowFrame, 11, nil, 1, 1, 1, 0.30)
    descFs:SetPoint("TOPLEFT", nameFs, "BOTTOMLEFT", 0, -5)
    descFs:SetPoint("RIGHT", nameFs, "RIGHT", 0, 0)
    descFs:SetJustifyH("LEFT")
    descFs:SetWordWrap(false)
    descFs:SetText(EllesmereUI.L(item.desc))

    local statusFs = EllesmereUI.MakeFont(rowFrame, 11, nil, 1, 1, 1, 0.40)
    statusFs:SetPoint("RIGHT", rowFrame, "RIGHT", -SIDE_PAD, 0)
    statusFs:SetJustifyH("RIGHT")

    -- Checkbox (centered under the Include column header)
    local chkFrame = CreateFrame("Frame", nil, rowFrame)
    chkFrame:SetSize(CHK_SZ, CHK_SZ)
    chkFrame:SetPoint("CENTER", rowFrame, "RIGHT", INCLUDE_CENTER_X, 0)

    local chkBg = chkFrame:CreateTexture(nil, "BACKGROUND")
    chkBg:SetAllPoints()
    chkBg:SetColorTexture(0.114, 0.106, 0.099, 1)
    if chkBg.SetSnapToPixelGrid then chkBg:SetSnapToPixelGrid(false); chkBg:SetTexelSnappingBias(0) end

    local chkBrd = EllesmereUI.MakeRoundedBorder(chkFrame, 0.224, 0.215, 0.207, 0.6, chkBg)

    local chkMark = chkFrame:CreateTexture(nil, "ARTWORK")
    chkMark:SetPoint("TOPLEFT", chkFrame, "TOPLEFT", 3, -3)
    chkMark:SetPoint("BOTTOMRIGHT", chkFrame, "BOTTOMRIGHT", -3, 3)
    chkMark:SetColorTexture(EG.r, EG.g, EG.b, 1)
    EllesmereUI.RoundBody(chkFrame, chkMark, 1)
    if chkMark.SetSnapToPixelGrid then chkMark:SetSnapToPixelGrid(false); chkMark:SetTexelSnappingBias(0) end

    local function ApplyRowVisual()
        local on = item.getVal()
        if not o.active then
            nameFs:SetAlpha(0.30)
            descFs:SetAlpha(0.15)
            chkMark:Hide()
            chkBg:SetAlpha(0.3)
            local c = o.inactiveColor
            statusFs:SetText(o.inactiveText)
            statusFs:SetTextColor(c[1], c[2], c[3], c[4])
        elseif on then
            nameFs:SetAlpha(0.9)
            descFs:SetAlpha(0.30)
            chkMark:Show()
            chkBg:SetAlpha(1)
            chkBrd:SetColor(EG.r, EG.g, EG.b, 0.15)
            statusFs:SetText(EllesmereUI.L("Ready"))
            statusFs:SetTextColor(READY_R, READY_G, READY_B, 1)
        else
            nameFs:SetAlpha(0.50)
            descFs:SetAlpha(0.20)
            chkMark:Hide()
            chkBg:SetAlpha(1)
            chkBrd:SetColor(0.224, 0.215, 0.207, 0.6)
            statusFs:SetText(EllesmereUI.L("Skipped"))
            statusFs:SetTextColor(1, 1, 1, 0.35)
        end
    end
    ApplyRowVisual()
    o.visuals[#o.visuals + 1] = ApplyRowVisual

    local hoverTex = rowFrame:CreateTexture(nil, "ARTWORK")
    hoverTex:SetAllPoints()
    hoverTex:SetColorTexture(1, 1, 1, 0.05)
    hoverTex:Hide()

    if o.active then
        local clickBtn = CreateFrame("Button", nil, rowFrame)
        clickBtn:SetAllPoints(rowFrame)
        clickBtn:SetFrameLevel(rowFrame:GetFrameLevel() + 2)
        clickBtn:SetScript("OnClick", function()
            item.setVal(not item.getVal())
            o.onToggle(ApplyRowVisual)
        end)
        clickBtn:SetScript("OnEnter", function()
            hoverTex:Show()
            if not item.getVal() then nameFs:SetAlpha(0.75) end
            -- Linked-modules tooltip; suppressed while layout is off, since nothing couples then.
            local members, own, display = o.linked()
            if members then
                local names = {}
                for f in pairs(members) do
                    if f ~= own then
                        names[#names + 1] = EllesmereUI.L(display[f] or f)
                    end
                end
                if #names > 0 then
                    table.sort(names)
                    EllesmereUI.ShowWidgetTooltip(rowFrame, o.linkedTip(table.concat(names, ", ")))
                end
            end
        end)
        clickBtn:SetScript("OnLeave", function()
            hoverTex:Hide()
            if not item.getVal() then nameFs:SetAlpha(0.50) end
            EllesmereUI.HideWidgetTooltip()
        end)
    else
        local blockFrame = CreateFrame("Frame", nil, rowFrame)
        blockFrame:SetAllPoints()
        blockFrame:SetFrameLevel(rowFrame:GetFrameLevel() + 5)
        blockFrame:EnableMouse(true)
        if o.blockedTip then
            blockFrame:SetScript("OnEnter", function()
                hoverTex:Show()
                EllesmereUI.ShowWidgetTooltip(rowFrame, o.blockedTip)
            end)
            blockFrame:SetScript("OnLeave", function()
                hoverTex:Hide()
                EllesmereUI.HideWidgetTooltip()
            end)
        else
            blockFrame:SetScript("OnEnter", function() end)
            blockFrame:SetScript("OnLeave", function() end)
        end
    end
end

-- Done-style button hover: label and border alpha fade 0.7 -> 1 over 0.1s.
-- Returns reset(), which snaps the fade state back to idle.
local function MakeAccentFade(btn, lbl, brd)
    local EG = EllesmereUI.ELLESMERE_GREEN
    local lerp = EllesmereUI.lerp
    local progress, target = 0, 0
    local FADE = 0.1
    local function Apply(t)
        lbl:SetTextColor(EG.r, EG.g, EG.b, lerp(0.7, 1, t))
        brd:SetColor(EG.r, EG.g, EG.b, lerp(0.7, 1, t))
    end
    local function OnUpdate(self, elapsed)
        local dir = (target == 1) and 1 or -1
        progress = progress + dir * (elapsed / FADE)
        if (dir == 1 and progress >= 1) or (dir == -1 and progress <= 0) then
            progress = target; self:SetScript("OnUpdate", nil)
        end
        Apply(progress)
    end
    btn:SetScript("OnEnter", function(self) target = 1; self:SetScript("OnUpdate", OnUpdate) end)
    btn:SetScript("OnLeave", function(self) target = 0; self:SetScript("OnUpdate", OnUpdate) end)
    return function()
        progress, target = 0, 0
        Apply(0)
    end
end

-- The subpages' Back button (arrow, accent icon, hover fade) at x, y on page.
local function BuildBackButton(page, x, y, w, h, onClick)
    local EG = EllesmereUI.ELLESMERE_GREEN
    local backBtn = CreateFrame("Button", nil, page)
    PP.Size(backBtn, w, h)
    PP.Point(backBtn, "TOPLEFT", page, "TOPLEFT", x, y)
    backBtn:SetFrameLevel(page:GetFrameLevel() + 2)

    local backBg = backBtn:CreateTexture(nil, "BACKGROUND")
    backBg:SetAllPoints()
    backBg:SetColorTexture(0.077, 0.068, 0.058, 0.50)
    local backBrd = EllesmereUI.MakeRoundedBorder(backBtn, 1, 1, 1, 0.12, backBg)

    local backIcon = backBtn:CreateTexture(nil, "ARTWORK")
    backIcon:SetSize(14, 14)
    PP.Point(backIcon, "LEFT", backBtn, "LEFT", 10, 0)
    backIcon:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-left.png")
    backIcon:SetVertexColor(EG.r, EG.g, EG.b)
    backIcon:SetAlpha(0.6)
    if backIcon.SetSnapToPixelGrid then backIcon:SetSnapToPixelGrid(false); backIcon:SetTexelSnappingBias(0) end

    local backLbl = EllesmereUI.MakeFont(backBtn, 12, nil, 1, 1, 1, 0.55)
    PP.Point(backLbl, "LEFT", backIcon, "RIGHT", 6, 0)
    backLbl:SetText(EllesmereUI.L("Back"))

    backBtn:SetScript("OnEnter", function()
        backBg:SetColorTexture(0.119, 0.111, 0.104, 0.50)
        backBrd:SetColor(1, 1, 1, 0.22)
        backIcon:SetAlpha(0.85)
        backLbl:SetAlpha(0.85)
    end)
    backBtn:SetScript("OnLeave", function()
        backBg:SetColorTexture(0.077, 0.068, 0.058, 0.50)
        backBrd:SetColor(1, 1, 1, 0.12)
        backIcon:SetAlpha(0.6)
        backLbl:SetAlpha(0.55)
    end)
    backBtn:SetScript("OnClick", onClick)
    return backBtn
end

-- A profile's keybind popup: built on its first open and kept across page
-- builds; each open points it at that profile (ShowProfileKeybindPopup).
local profileKeybindPopup

function _G._EUI_BuildProfilesPage(pageName, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h
    local FONT = EllesmereUI.EXPRESSWAY
    local EG = EllesmereUI.ELLESMERE_GREEN
    local MEDIA = "Interface\\AddOns\\EllesmereUI\\media\\"

    -- Safety net: if the active profile does not match the current spec assignment (e.g. spec info was unavailable at login), correct it now.
    do
        local si = C_SpecializationInfo.GetSpecialization() or 0
        local sid = si and si > 0 and C_SpecializationInfo.GetSpecializationInfo(si) or nil
        if sid then
            local assigned = EllesmereUI.GetSpecProfile(sid)
            if assigned then
                local current = EllesmereUI.GetActiveProfileName()
                if assigned ~= current then
                    local _, profiles = EllesmereUI.GetProfileList()
                    if profiles and profiles[assigned] then
                        local fontWillChange = EllesmereUI.ProfileChangesFont(profiles[assigned])
                        local skinsWillChange = EllesmereUI.ProfileChangesWindowSkins(profiles[assigned])
                        local styleWillChange = EllesmereUI.ProfileChangesStyle(profiles[assigned])
                        EllesmereUI.SwitchProfile(assigned)
                        -- true = budgeted: manual apply (no spec change
                        -- in flight), watchdog-sliced module refresh.
                        EllesmereUI.RefreshAllAddons(true)
                        if fontWillChange or skinsWillChange or styleWillChange then
                            EllesmereUI:ShowConfirmPopup({
                                title       = EllesmereUI.L("Reload Required"),
                                message     = fontWillChange
                                    and EllesmereUI.L("Font changed. A UI reload is needed to apply the new font.")
                                    or skinsWillChange
                                    and EllesmereUI.L("Window skins changed for this profile. A UI reload is needed to apply them.")
                                    or EllesmereUI.L("Style changed for this profile. A UI reload is needed to apply it."),
                                confirmText = EllesmereUI.L("Reload Now"),
                                cancelText  = EllesmereUI.L("Later"),
                                reload      = true,
                            })
                        end
                    end
                end
            end
        end
    end

    if parent then parent._showRowDivider = false end

    -- Bypass scroll child: parent everything to scrollFrame directly
    local scrollFrame = EllesmereUI._scrollFrame
    if not scrollFrame then return 0 end

    -- One root for the session: each build dresses it again, and its previous
    -- contents reset to new first (the reset hides whatever they showed).
    local root = PoolKept(PROFILES_ROOT, "root", "Frame", scrollFrame)
    root:SetAllPoints(scrollFrame)
    root:SetFrameLevel(scrollFrame:GetFrameLevel() + 5)
    EllesmereUI._profilesRoot = root

    -- Page containers: main profiles page vs import flow
    local mainPage = CreateFrame("Frame", nil, root)
    mainPage:SetAllPoints(root)
    mainPage:SetFrameLevel(root:GetFrameLevel())

    local importPage = CreateFrame("Frame", nil, root)
    importPage:SetAllPoints(root)
    importPage:SetFrameLevel(root:GetFrameLevel())
    importPage:Hide()

    local pastePage = CreateFrame("Frame", nil, root)
    pastePage:SetAllPoints(root)
    pastePage:SetFrameLevel(root:GetFrameLevel())
    pastePage:Hide()

    local backupsPage = CreateFrame("Frame", nil, root)
    backupsPage:SetAllPoints(root)
    backupsPage:SetFrameLevel(root:GetFrameLevel())
    backupsPage:Hide()

    -- Use mainPage for all main content
    parent = mainPage
    y = -10

    -- Button colors matching dropdown border style
    local _c = EllesmereUI.WB_COLOURS
    local PROF_BTN_COLOURS = {
        _c[1],  _c[2],  _c[3],  _c[4],   _c[5],  _c[6],  _c[7],  _c[8],
        1, 1, 1, EllesmereUI.DD_BRD_A,   1, 1, 1, EllesmereUI.DD_BRD_HA,
        _c[17], _c[18], _c[19], _c[20],  _c[21], _c[22], _c[23], _c[24],
    }

    -- Accent button colors (green-tinted)
    local ACCENT_BTN_COLOURS = {
        EG.r * 0.15, EG.g * 0.15, EG.b * 0.15, 0.85,
        EG.r * 0.22, EG.g * 0.22, EG.b * 0.22, 0.95,
        EG.r, EG.g, EG.b, 0.35,
        EG.r, EG.g, EG.b, 0.65,
        EG.r, EG.g, EG.b, 0.90,
        1, 1, 1, 1,
    }

    _, h = W:Spacer(parent, y, 10);  y = y - h

    -- Shared dropdown builder (reused for profile dd and spec dd)
    local function MakeDropdown(parentFrame, w, ddH, getLabel)
        local btn = CreateFrame("Button", nil, parentFrame)
        PP.Size(btn, w, ddH)
        btn:SetFrameLevel(parentFrame:GetFrameLevel() + 2)
        local bg = btn:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_A)
        local brd = EllesmereUI.MakeRoundedBorder(btn, 1, 1, 1, EllesmereUI.DD_BRD_A, bg)
        -- The resting alpha is the text color's, the channel the hover
        -- colors below write, so a hover and leave land back on it.
        local lbl = EllesmereUI.MakeFont(btn, 13, nil, 1, 1, 1, EllesmereUI.DD_TXT_A)
        lbl:SetJustifyH("LEFT")
        lbl:SetWordWrap(false)
        lbl:SetMaxLines(1)
        lbl:SetPoint("LEFT", btn, "LEFT", 12, 0)
        local arrow = EllesmereUI.MakeDropdownArrow(btn, 12, PP)
        lbl:SetPoint("RIGHT", arrow, "LEFT", -5, 0)
        lbl:SetText(getLabel())
        local s = EllesmereUI.RD_DD_COLOURS
        btn:SetScript("OnEnter", function()
            lbl:SetTextColor(s[21], s[22], s[23], s[24])
            brd:SetColor(s[13], s[14], s[15], s[16])
            bg:SetColorTexture(s[5], s[6], s[7], s[8])
        end)
        btn:SetScript("OnLeave", function()
            lbl:SetTextColor(s[17], s[18], s[19], s[20])
            brd:SetColor(s[9], s[10], s[11], s[12])
            bg:SetColorTexture(s[1], s[2], s[3], s[4])
        end)
        btn._getLabel = getLabel
        return btn, lbl, bg, brd
    end

    -- One menu per dropdown button, kept with the button: a build that dresses
    -- the button again dresses its menu again too.
    local function MakeDropdownMenu(anchor, w)
        local menuFrame = PoolKept(anchor, "profilesMenu", "Frame", UIParent)
        menuFrame:SetFrameStrata("FULLSCREEN_DIALOG")
        menuFrame:SetFrameLevel(200)
        menuFrame:SetClampedToScreen(true)
        menuFrame:SetSize(w, 4)
        menuFrame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
        menuFrame:Hide()
        local bg = menuFrame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, 0.98)
        EllesmereUI.MakeRoundedBorder(menuFrame, 1, 1, 1, EllesmereUI.DD_BRD_A, bg, nil, true)
        menuFrame:SetScript("OnShow", function(self)
            local s = anchor:GetEffectiveScale() / UIParent:GetEffectiveScale()
            self:SetScale(s)
            self:SetScript("OnUpdate", function(m)
                if not anchor:IsMouseOver() and not m:IsMouseOver() then
                    if IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton") then m:Hide() end
                end
            end)
        end)
        menuFrame:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
        -- A child of UIParent: it closes with its button (the window, a page switch).
        anchor:HookScript("OnHide", function() menuFrame:Hide() end)
        return menuFrame
    end

    -- Hoisted so the import callback can update it
    local ddLabel

    -------------------------------------------------------------------
    --  Shared helpers
    -------------------------------------------------------------------

    local ShowImportPage  -- forward declaration (defined after import page builder)

    local function ShowProfileKeybindPopup(profileName)
        local popup = profileKeybindPopup
        if popup then
            -- Still open: closed first, cancelling a capture in progress.
            if popup._dimmer:IsShown() then popup._dimmer:Hide() end
        else
            local POPUP_W, POPUP_H = 320, 130

            local dimmer = CreateFrame("Frame", nil, UIParent)
            dimmer:SetFrameStrata("FULLSCREEN_DIALOG")
            dimmer:SetFrameLevel(100)
            dimmer:SetAllPoints(UIParent)
            dimmer:EnableMouse(true)
            dimmer:EnableMouseWheel(true)
            dimmer:SetScript("OnMouseWheel", function() end)
            dimmer:Hide()

            local dimTex = dimmer:CreateTexture(nil, "BACKGROUND")
            dimTex:SetAllPoints()
            dimTex:SetColorTexture(0, 0, 0, 0.25)

            popup = CreateFrame("Frame", nil, dimmer)
            popup:SetFrameStrata("FULLSCREEN_DIALOG")
            popup:SetFrameLevel(dimmer:GetFrameLevel() + 10)
            popup:SetSize(POPUP_W, POPUP_H)
            popup:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
            popup:EnableMouse(true)
            popup:SetClampedToScreen(true)
            popup._dimmer = dimmer
            popup._profileName = profileName

            dimmer:SetScript("OnMouseDown", function()
                if not popup:IsMouseOver() then
                    dimmer:Hide()
                end
            end)

            local popBg = popup:CreateTexture(nil, "BACKGROUND")
            popBg:SetAllPoints()
            popBg:SetColorTexture(0.077, 0.068, 0.058, 0.97)
            EllesmereUI.MakeRoundedBorder(popup, 1, 1, 1, 0.20, popBg)

            local title = EllesmereUI.MakeFont(popup, 14, nil, 1, 1, 1)
            title:SetPoint("TOP", popup, "TOP", 0, -14)
            popup._title = title

            -- Reads and writes the profile the popup was last opened for.
            local kbBtn, kbRefresh = EllesmereUI.BuildKeybindButton(popup, {
                w = 160, h = 30, font = 13,
                get = function() return EllesmereUI.GetProfileKeybind(popup._profileName) end,
                set = function(v) EllesmereUI.SetProfileKeybind(popup._profileName, v) end,
            })
            kbBtn:SetPoint("CENTER", popup, "CENTER", 0, -2)
            popup._kbRefresh = kbRefresh

            local hint = EllesmereUI.MakeFont(popup, 10, nil, 1, 1, 1, 0.35)
            hint:SetPoint("BOTTOM", popup, "BOTTOM", 0, 12)
            hint:SetText(EllesmereUI.L("Left-click to set  |  Right-click to unbind  |  Esc to close"))

            -- kbBtn's own OnHide cancels a capture in progress.
            popup:SetScript("OnHide", function()
                if popup._dimmer then popup._dimmer:Hide() end
            end)
            -- It sits on UIParent, so it closes with the panel, which closes as
            -- combat starts: a screen-wide dimmer and an armed key capture never
            -- stay up into combat.
            EllesmereUI:RegisterOnHide(function()
                if dimmer:IsShown() then dimmer:Hide() end
            end)

            EllesmereUI.PopupTakeKeys(popup, dimmer)
            popup:SetScript("OnKeyDown", function(self, kkey)
                if InCombatLockdown() then return end
                -- kbBtn takes the keyboard only while it is capturing.
                if kkey == "ESCAPE" and not kbBtn:IsKeyboardEnabled() then
                    self:SetPropagateKeyboardInput(false)
                    dimmer:Hide()
                else
                    self:SetPropagateKeyboardInput(true)
                end
            end)

            profileKeybindPopup = popup
        end

        popup._profileName = profileName
        popup._title:SetText(EllesmereUI.Lf("Keybind: %1$s", profileName))
        popup._kbRefresh()
        popup:Show()
        popup._dimmer:Show()
    end

    local function BuildErrorFlash(btn, brd)
        local flashFrame = CreateFrame("Frame", nil, btn)
        flashFrame:Hide()
        local elapsed = 0
        local FLASH_DUR = 0.7
        local lerp = EllesmereUI.lerp
        flashFrame:SetScript("OnUpdate", function(self, dt)
            elapsed = elapsed + dt
            if elapsed >= FLASH_DUR then
                self:Hide()
                brd:SetColor(1, 1, 1, EllesmereUI.DD_BRD_A)
                return
            end
            local t = elapsed / FLASH_DUR
            brd:SetColor(lerp(0.9, 1, t), lerp(0.15, 1, t), lerp(0.15, 1, t), lerp(0.7, EllesmereUI.DD_BRD_A, t))
        end)
        return function()
            elapsed = 0
            brd:SetColor(0.9, 0.15, 0.15, 0.7)
            flashFrame:Show()
        end
    end

    -------------------------------------------------------------------
    --  IMPORT PAGE BUILDER (shared by presets + import profile)
    -------------------------------------------------------------------
    -- ownBackup: a restore from the Backups page, for ImportProfile.
    ShowImportPage = function(exportString, payload, defaultName, editModeString, editModeLayoutName, applyImportedScale, ownBackup)
        -- The previous import page goes: its frames and texts are reset and
        -- dressed again below (options page pool), or dropped where the page
        -- is no pool host.
        if PoolManaged(importPage) then
            PoolBegin(importPage)
        else
            for _, child in ipairs({ importPage:GetChildren() }) do
                child:Hide()
                child:SetParent(nil)
            end
        end

        -- Optional Blizzard Edit Mode layout to apply alongside this import (preset path only; the manual paste path leaves these nil).
        importPage._editModeString     = editModeString
        importPage._editModeLayoutName = editModeLayoutName

        local scaleWarnText = BuildScaleWarning(payload, applyImportedScale)
        local includedAddons = {}
        if payload and payload.data and payload.data.addons then
            for folder in pairs(payload.data.addons) do
                includedAddons[folder] = true
            end
            -- Blizzard Skins+ also has settings on the profile root, on WoW Forever only those.
            if EllesmereUI.PayloadHasSkins(payload) then includedAddons[SKINS_KEY] = true end
        end

        -- Spec->profile assignments in the string gate the "Auto Assign to Specs" toggle (and grow the footer by one stacked row); without
        -- them the footer stays a compact single row.
        local hasSpecAssign = payload and payload.data
            and type(payload.data.assignedSpecs) == "table"
            and #payload.data.assignedSpecs > 0

        -- Does the string carry a UI scale? The adopt/keep decision was already made by MaybeConfirmUIScale before this page
        -- (applyImportedScale); this flag only gates the commit marker.
        local hasUIScale = payload and payload.data
            and type(payload.data.uiScale) == "number"

        local ADDON_DB_MAP_LOCAL = OwnRows(EllesmereUI.VisibleProfileAddons(EllesmereUI._ADDON_DB_MAP), includedAddons)
        local PAD        = EllesmereUI.CONTENT_PAD
        local totalW     = importPage:GetWidth() - PAD * 2
        local HDR_H      = 72
        local COL_HDR_H  = 28
        -- The optional Auto Assign toggle stacks below the count row.
        local nFooterStack = (hasSpecAssign and 1 or 0)
        local FOOTER_H   = 50 + nFooterStack * 24

        local ADDON_DESCS = {
            EllesmereUIActionBars        = "Modern action bars built for performance and clarity.",
            EllesmereUINameplates        = "Clean, lightweight nameplates with endless customization.",
            EllesmereUIUnitFrames        = "Simple unit frames with a modern visual style.",
            EllesmereUICooldownManager   = "A CDM replacement focused on performance, customizations and alerts.",
            EllesmereUIResourceBars      = "Custom Resource Bars with thresholds, hash lines and more.",
            EllesmereUIRaidFrames        = "Incredibly light performance, modern raid and party frames with endless flexibility.",
            EllesmereUIAuraBuffReminders = "Simple raid buff, auras, consumables and talent reminders.",
            EllesmereUIQoL               = "Lightweight quality of life tools and enhancements.",
            EllesmereUIDragonRiding      = SKINS_ROW_DESC,
            EllesmereUIBlizzardSkin       = "Clean and beautiful visual refreshes for Blizzard UI elements.",
            EllesmereUIMythicTimer       = "Mythic+ timer, targeted spell bars, and standalone cast bars.",
            EllesmereUIQuestTracker      = "A clean, updated reskin of Blizzard's Quest Tracker.",
            EllesmereUIMinimap           = "A new age minimap with clean styling and square layout options.",
            EllesmereUIDamageMeters      = "Lightweight damage meters with simple but powerful customization.",
            EllesmereUIChat              = "Modern chat enhancements with useful utilities.",
            EllesmereUIBags              = "A beautiful visual refresh of Blizzard Bags with intuitive organization.",
            EllesmereUIQuickdraw         = "Hold a key to open a menu of actions; point or scroll to choose, release to fire.",
        }

        local iy = -30

        local BACK_W, BACK_H = 80, 32
        BuildBackButton(importPage, PAD, iy, BACK_W, BACK_H, function()
            importPage:Hide()
            mainPage:Show()
        end)

        local titleFs = EllesmereUI.MakeFont(importPage, 16, nil, 1, 1, 1, 0.95)
        PP.Point(titleFs, "TOP", importPage, "TOP", 0, iy - BACK_H / 2 + 8)
        titleFs:SetText(EllesmereUI.Lf("Importing %1$s", (defaultName or EllesmereUI.L("Profile"))))
        titleFs:SetJustifyH("CENTER")

        iy = iy - BACK_H - 8

        if scaleWarnText then
            local warnFs = EllesmereUI.MakeFont(importPage, 13, nil, 0.9, 0.2, 0.2, 0.85)
            PP.Point(warnFs, "TOP", importPage, "TOP", 0, iy)
            PP.Point(warnFs, "LEFT", importPage, "LEFT", PAD, 0)
            PP.Point(warnFs, "RIGHT", importPage, "RIGHT", -PAD, 0)
            warnFs:SetText(scaleWarnText)
            warnFs:SetJustifyH("CENTER")
            warnFs:SetWordWrap(true)
            iy = iy - 48
        end

        local editBox
        do
            local INPUT_H = 30
            local INPUT_W = 300
            local nameLabel = EllesmereUI.MakeFont(importPage, 12, nil, 1, 1, 1, 0.45)
            PP.Point(nameLabel, "TOPLEFT", importPage, "TOPLEFT", PAD, iy)
            nameLabel:SetText(EllesmereUI.L("Profile Name"))
            nameLabel:SetJustifyH("LEFT")

            iy = iy - 22

            local inputFrame = CreateFrame("Frame", nil, importPage)
            PP.Size(inputFrame, INPUT_W, INPUT_H)
            PP.Point(inputFrame, "TOPLEFT", importPage, "TOPLEFT", PAD, iy)
            local iBg = inputFrame:CreateTexture(nil, "BACKGROUND")
            iBg:SetAllPoints()
            iBg:SetColorTexture(EllesmereUI.DD_BG_R, EllesmereUI.DD_BG_G, EllesmereUI.DD_BG_B, EllesmereUI.DD_BG_A)
            local inputBrd = EllesmereUI.MakeRoundedBorder(inputFrame, 1, 1, 1, EllesmereUI.DD_BRD_A, iBg)
            importPage._nameFlash = BuildErrorFlash(inputFrame, inputBrd)

            editBox = CreateFrame("EditBox", nil, inputFrame)
            editBox:SetPoint("TOPLEFT", 12, -1)
            editBox:SetPoint("BOTTOMRIGHT", -12, 1)
            editBox:SetFont(FONT, 12, EllesmereUI.GetFontOutlineFlag())
            editBox:SetTextColor(1, 1, 1, 0.9)
            editBox:SetAutoFocus(false)
            editBox:SetMaxLetters(30)
            if defaultName then editBox:SetText(defaultName) end

            local placeholder = editBox:CreateFontString(nil, "ARTWORK")
            placeholder:SetFont(FONT, 12, EllesmereUI.GetFontOutlineFlag())
            placeholder:SetTextColor(1, 1, 1, 0.25)
            placeholder:SetPoint("LEFT", editBox, "LEFT", 0, 0)
            placeholder:SetText(EllesmereUI.L("Profile name..."))

            editBox:SetScript("OnTextChanged", function(self)
                if self:GetText() == "" then placeholder:Show() else placeholder:Hide() end
                if importPage._nameError then importPage._nameError:Hide() end
            end)
            editBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
            editBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

            iy = iy - INPUT_H - 14
        end

        -- Import Addons section (mirrors per-addon export layout)
        local selectedImports = {}
        local includeLayoutImport = true     -- "Include layout" toggle (default on)
        -- "Include Overrides" is all-or-nothing: the exporter's COMPLETE
        -- override system (values + groups + custom unlock modes + BM forks) either replaces yours wholesale or none of it comes. Offered
        -- only when the string carries override data; ON for full strings (or subsets exported with Overrides included), OFF otherwise.
        local stringHasOverrides = false
        do
            local d = payload and payload.data
            if d then
                stringHasOverrides = d.specOverrides ~= nil or d.condOverrides ~= nil
                    or d.specOverrideGroups ~= nil or d.condOverrideGroups ~= nil
                    or d.specUnlockOverrides ~= nil or d.condUnlockOverrides ~= nil
                    or d.specBmOverrides ~= nil or d.condBmOverrides ~= nil
                    or d.specDmOverrides ~= nil or d.condDmOverrides ~= nil
            end
        end
        local includeOverridesImport = stringHasOverrides
            and (payload.data.overridesIncluded == true
                or (payload.data.partialImport ~= true and payload.data.overridesExcluded ~= true))
            or false
        -- "Include Window Skins": the exporter's Blizz UI Enhanced account-global bundle (Window Skins + Tooltips, Menus & Popups).
        -- Default OFF and confirmation-gated -- it overwrites the recipient's settings across ALL profiles. Grayed out when string has none.
        local stringHasBlizzSkin = (payload and payload.data
            and type(payload.data.blizzSkinGlobals) == "table") or false
        local includeWindowSkinsImport = false
        -- "Global Settings": the exporter's global appearance (fonts, custom colors, dark mode, accent, number format) and UI scale. Presence = deliberate
        -- include; this toggle is the recipient's opt-out. ON when carried, inert when the string has none.
        local stringHasGlobals = false
        do
            local d = payload and payload.data
            if d then
                stringHasGlobals = d.fonts ~= nil or d.customColors ~= nil
                    or d.darkMode ~= nil or d.euiAccent ~= nil or d.uiScale ~= nil
                    or d.numberFormat ~= nil
            end
        end
        local includeGlobalsImport = stringHasGlobals
        local autoAssignImport = false       -- "Auto Assign to Specs" toggle (default off)
        local importVisuals = {}
        local importCountFs
        local importComponents   -- canon folder -> { component member set }, set below
        local importCanImport = {}
        local CANON_DISPLAY = {}  -- canon folder -> display name (for the linked tooltip)

        local addonItems = {}
        for _, entry in ipairs(ADDON_DB_MAP_LOCAL) do
            local folder = entry.folder
            -- Payload keys are CANONICAL (suite folder names); selectedImports is keyed by canon so it matches the payload + the strip loop
            -- in both suite and standalone builds. "loaded"/"desc" stay on the LOCAL folder so only this build's installed module is checkable.
            local canon = entry.canon or folder
            local loaded = EllesmereUI.IsModuleAddonLoaded(folder)
            local inPayload = includedAddons[canon] or false
            local canImport = loaded and inPayload
            importCanImport[canon] = canImport
            CANON_DISPLAY[canon] = entry.display
            addonItems[#addonItems + 1] = {
                folder    = folder,
                canon     = canon,
                display   = entry.display,
                desc      = ADDON_DESCS[folder] or "",
                loaded    = loaded,
                inPayload = inPayload,
                canImport = canImport,
                getVal    = function() return selectedImports[canon] or false end,
                -- Hard-couple: (un)checking a module sets its whole connected component (anchor/size-match links), importable members only.
                setVal    = function(v)
                    -- Layout OFF: relationships aren't imported, so skip the hard-couple and let each linked module be picked alone.
                    local members = includeLayoutImport and importComponents and importComponents[canon]
                    if members then
                        for f in pairs(members) do
                            if importCanImport[f] then selectedImports[f] = v or nil end
                        end
                    else
                        selectedImports[canon] = v or nil
                    end
                end,
            }
            if canImport then selectedImports[canon] = true end
        end

        -- Module connectivity from the payload's layout + meta (both CANONICAL, matching selectedImports' keyspace). Drives the hard-couple
        -- above and the "linked" row affordance. stale={} -- sender already pruned dead edges.
        do
            local ul   = payload and payload.data and payload.data.unlockLayout
            local meta = payload and payload.data and payload.data.unlockLayoutMeta
            importComponents = EllesmereUI.BuildModuleComponents(
                ul, EllesmereUI.BuildImportKeyToFolder(ul, meta and meta.keyToFolder))
        end

        local function RefreshImportCount()
            if not importCountFs then return end
            local count = 0
            for _ in pairs(selectedImports) do count = count + 1 end
            importCountFs:SetText(EllesmereUI.Lf("Import will include %1$s of %2$s addons.", count, #addonItems))
        end

        local function RefreshAllImportVisuals()
            for _, fn in ipairs(importVisuals) do fn() end
            RefreshImportCount()
        end

        local SCROLL_MAX_H = 285
        local contentH = #addonItems * ROW_H_A
        local scrollH = math.min(contentH, SCROLL_MAX_H)
        local SECTION_H = HDR_H + COL_HDR_H + scrollH + 8 + FOOTER_H

        local sectionBg = CreateFrame("Frame", nil, importPage)
        sectionBg:SetFrameLevel(importPage:GetFrameLevel())
        PP.Size(sectionBg, totalW, SECTION_H)
        PP.Point(sectionBg, "TOPLEFT", importPage, "TOPLEFT", PAD, iy)
        sectionBg:EnableMouse(false)
        local sBgTex = EllesmereUI.MakeRoundedCard(sectionBg, 0.10, 0.50).bg

        local hdrFrame = CreateFrame("Frame", nil, importPage)
        PP.Size(hdrFrame, totalW, HDR_H)
        PP.Point(hdrFrame, "TOPLEFT", importPage, "TOPLEFT", PAD, iy)

        local hdrTitle = EllesmereUI.MakeFont(hdrFrame, 14, nil, 1, 1, 1, 0.9)
        PP.Point(hdrTitle, "TOPLEFT", hdrFrame, "TOPLEFT", SIDE_PAD, -20)
        hdrTitle:SetText(EllesmereUI.L("Import Addons"))
        hdrTitle:SetJustifyH("LEFT")

        local hdrDesc = EllesmereUI.MakeFont(hdrFrame, 11, nil, 1, 1, 1, 0.35)
        PP.Point(hdrDesc, "TOPLEFT", hdrTitle, "BOTTOMLEFT", 0, -9)
        PP.Point(hdrDesc, "RIGHT", hdrFrame, "RIGHT", -(160 + SIDE_PAD), 0)
        hdrDesc:SetText(EllesmereUI.L("Choose which addons to import. Any addons not included will use your active profile's settings in the new profile."))
        hdrDesc:SetJustifyH("LEFT")
        hdrDesc:SetWordWrap(true)

        local hdrDiv = hdrFrame:CreateTexture(nil, "ARTWORK")
        hdrDiv:SetColorTexture(1, 1, 1, 0.10)
        hdrDiv:SetHeight(1)
        PP.Point(hdrDiv, "BOTTOMLEFT", hdrFrame, "BOTTOMLEFT", SIDE_PAD, 0)
        PP.Point(hdrDiv, "BOTTOMRIGHT", hdrFrame, "BOTTOMRIGHT", -SIDE_PAD, 0)
        if hdrDiv.SetSnapToPixelGrid then hdrDiv:SetSnapToPixelGrid(false); hdrDiv:SetTexelSnappingBias(0) end

        do
            local LINK_GAP = 12
            local selAllBtn = CreateFrame("Button", nil, hdrFrame)
            selAllBtn:SetFrameLevel(hdrFrame:GetFrameLevel() + 2)
            local selAllLbl = selAllBtn:CreateFontString(nil, "OVERLAY")
            selAllLbl:SetFont(FONT, 12, EllesmereUI.GetFontOutlineFlag())
            selAllLbl:SetText(EllesmereUI.L("Select All"))
            selAllLbl:SetTextColor(1, 1, 1, 0.40)
            selAllLbl:SetPoint("CENTER")
            selAllBtn:SetSize(selAllLbl:GetStringWidth() + 4, 18)
            selAllBtn:SetPoint("RIGHT", hdrFrame, "RIGHT", -(STATUS_W + LINK_GAP + SIDE_PAD), 0)
            selAllBtn:SetPoint("TOP", hdrDesc, "TOP", 0, 0)

            local function IAllSelected()
                for _, item in ipairs(addonItems) do
                    if item.canImport and not item.getVal() then return false end
                end
                return true
            end
            local function RefreshISelColor()
                if IAllSelected() then
                    selAllLbl:SetTextColor(EG.r, EG.g, EG.b, 0.7)
                else
                    selAllLbl:SetTextColor(1, 1, 1, 0.40)
                end
            end

            local origRefresh = RefreshAllImportVisuals
            RefreshAllImportVisuals = function()
                origRefresh()
                RefreshISelColor()
            end

            selAllBtn:SetScript("OnEnter", function()
                if IAllSelected() then selAllLbl:SetTextColor(EG.r, EG.g, EG.b, 1)
                else selAllLbl:SetTextColor(1, 1, 1, 0.80) end
            end)
            selAllBtn:SetScript("OnLeave", function() RefreshISelColor() end)
            selAllBtn:SetScript("OnClick", function()
                for _, item in ipairs(addonItems) do
                    if item.canImport then item.setVal(true) end
                end
                RefreshAllImportVisuals()
            end)
            RefreshISelColor()

            local linkDiv = hdrFrame:CreateTexture(nil, "OVERLAY", nil, 7)
            linkDiv:SetColorTexture(1, 1, 1, 0.15)
            if linkDiv.SetSnapToPixelGrid then linkDiv:SetSnapToPixelGrid(false); linkDiv:SetTexelSnappingBias(0) end
            PP.Point(linkDiv, "LEFT", selAllBtn, "RIGHT", LINK_GAP / 2, 0)
            linkDiv:SetWidth(1)
            linkDiv:SetHeight(10)

            local deselBtn = CreateFrame("Button", nil, hdrFrame)
            deselBtn:SetFrameLevel(hdrFrame:GetFrameLevel() + 2)
            local deselLbl = deselBtn:CreateFontString(nil, "OVERLAY")
            deselLbl:SetFont(FONT, 12, EllesmereUI.GetFontOutlineFlag())
            deselLbl:SetText(EllesmereUI.L("Deselect All"))
            deselLbl:SetTextColor(1, 1, 1, 0.40)
            deselLbl:SetPoint("CENTER")
            deselBtn:SetSize(deselLbl:GetStringWidth() + 4, 18)
            PP.Point(deselBtn, "LEFT", selAllBtn, "RIGHT", LINK_GAP, 0)
            deselBtn:SetScript("OnEnter", function() deselLbl:SetTextColor(1, 1, 1, 0.80) end)
            deselBtn:SetScript("OnLeave", function() deselLbl:SetTextColor(1, 1, 1, 0.40) end)
            deselBtn:SetScript("OnClick", function()
                for _, item in ipairs(addonItems) do
                    item.setVal(false)
                end
                RefreshAllImportVisuals()
            end)
        end

        iy = iy - HDR_H

        local colHdrFrame = CreateFrame("Frame", nil, importPage)
        PP.Size(colHdrFrame, totalW, COL_HDR_H)
        PP.Point(colHdrFrame, "TOPLEFT", importPage, "TOPLEFT", PAD, iy)

        local colAddon = EllesmereUI.MakeFont(colHdrFrame, 11, nil, 1, 1, 1, 0.40)
        PP.Point(colAddon, "LEFT", colHdrFrame, "LEFT", SIDE_PAD, 0)
        colAddon:SetText(EllesmereUI.L("Addon"))
        colAddon:SetJustifyH("LEFT")

        local colStatus = EllesmereUI.MakeFont(colHdrFrame, 11, nil, 1, 1, 1, 0.40)
        PP.Point(colStatus, "RIGHT", colHdrFrame, "RIGHT", -SIDE_PAD, 0)
        colStatus:SetText(EllesmereUI.L("Status"))
        colStatus:SetJustifyH("RIGHT")

        local colInclude = EllesmereUI.MakeFont(colHdrFrame, 11, nil, 1, 1, 1, 0.40)
        PP.Point(colInclude, "CENTER", colHdrFrame, "RIGHT", INCLUDE_CENTER_X, 0)
        colInclude:SetText(EllesmereUI.L("Include"))
        colInclude:SetJustifyH("CENTER")

        iy = iy - COL_HDR_H

        -- Scrollable addon list
        local scrollClip = CreateFrame("Frame", nil, importPage)
        PP.Size(scrollClip, totalW, scrollH)
        PP.Point(scrollClip, "TOPLEFT", importPage, "TOPLEFT", PAD, iy)
        scrollClip:SetClipsChildren(true)

        local scrollFr = CreateFrame("ScrollFrame", nil, scrollClip)
        scrollFr:SetAllPoints()

        local scrollChild = CreateFrame("Frame", nil, scrollFr)
        scrollChild:SetSize(totalW, contentH)
        scrollFr:SetScrollChild(scrollChild)

        local scrollOffset = 0
        scrollClip:EnableMouseWheel(true)
        scrollClip:SetScript("OnMouseWheel", function(_, delta)
            if EllesmereUI._ShiftWheelScale(delta) then return end
            local maxScroll = math.max(0, contentH - scrollH)
            scrollOffset = math.max(0, math.min(maxScroll, scrollOffset - delta * ROW_H_A))
            scrollFr:SetVerticalScroll(scrollOffset)
        end)

        -- Addon rows
        for i, item in ipairs(addonItems) do
            BuildAddonListRow(scrollChild, i, item, totalW, {
                active = item.canImport,
                inactiveText = item.inPayload and EllesmereUI.L("Not Loaded") or EllesmereUI.L("Not Included"),
                inactiveColor = item.inPayload and { 1, 1, 1, 0.25 } or { 0.9, 0.2, 0.2, 0.7 },
                visuals = importVisuals,
                onToggle = function(apply)
                    apply()
                    RefreshAllImportVisuals()
                end,
                linked = function()
                    return includeLayoutImport and importComponents and importComponents[item.canon], item.canon, CANON_DISPLAY
                end,
                linkedTip = function(list)
                    return EllesmereUI.Lf("Linked by Anchor/Width/Height Matching to: %1$s. These import together.", list)
                end,
            })
        end

        iy = iy - scrollH

        -- Footer
        iy = iy - 8
        local footerFrame = CreateFrame("Frame", nil, importPage)
        PP.Size(footerFrame, totalW, FOOTER_H)
        PP.Point(footerFrame, "TOPLEFT", importPage, "TOPLEFT", PAD, iy)

        local footerDiv = footerFrame:CreateTexture(nil, "ARTWORK")
        footerDiv:SetColorTexture(1, 1, 1, 0.10)
        footerDiv:SetHeight(1)
        PP.Point(footerDiv, "TOPLEFT", footerFrame, "TOPLEFT", SIDE_PAD, 0)
        PP.Point(footerDiv, "TOPRIGHT", footerFrame, "TOPRIGHT", -SIDE_PAD, 0)
        if footerDiv.SetSnapToPixelGrid then footerDiv:SetSnapToPixelGrid(false); footerDiv:SetTexelSnappingBias(0) end

        importCountFs = EllesmereUI.MakeFont(footerFrame, 12, nil, 1, 1, 1, 0.40)
        -- With Auto Assign present the footer has two rows, so the count sits on the upper one; otherwise it stays vertically centered.
        if nFooterStack > 0 then
            PP.Point(importCountFs, "TOPLEFT", footerFrame, "TOPLEFT", SIDE_PAD, -16)
        else
            PP.Point(importCountFs, "LEFT", footerFrame, "LEFT", SIDE_PAD, 0)
        end
        importCountFs:SetJustifyH("LEFT")
        RefreshImportCount()

        -- Overrides / Unlock Mode Layout / Global Settings / Window Skins live in the "Include:" dropdown beside the Import button; only
        -- Auto Assign stays inline, stacked below the count row.

        -- "Auto Assign to Specs": shown only when the string carries spec->profile assignments. Off (default) leaves the recipient's
        -- assignments alone; On points each exported spec at the new profile.
        if hasSpecAssign then
            local aaBtn = CreateFrame("Button", nil, footerFrame)
            aaBtn:SetSize(180, 24)
            PP.Point(aaBtn, "TOPLEFT", importCountFs, "BOTTOMLEFT", 0, -8)
            local box = CreateFrame("Frame", nil, aaBtn)
            box:SetSize(CHK_SZ, CHK_SZ)
            box:SetPoint("LEFT", aaBtn, "LEFT", 0, 0)
            local bg = box:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints()
            bg:SetColorTexture(0.114, 0.106, 0.099, 1)
            EllesmereUI.MakeRoundedBorder(box, 0.224, 0.215, 0.207, 0.6, bg)
            local mark = box:CreateTexture(nil, "ARTWORK")
            mark:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
            mark:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
            mark:SetColorTexture(EG.r, EG.g, EG.b, 1)
            EllesmereUI.RoundBody(box, mark, 1)
            local lbl = EllesmereUI.MakeFont(aaBtn, 12, nil, 1, 1, 1, 0.6)
            lbl:SetPoint("LEFT", box, "RIGHT", 6, 0)
            lbl:SetText(EllesmereUI.L("Auto Assign to Specs"))
            local function vis() mark:SetShown(autoAssignImport) end
            vis()
            aaBtn:SetScript("OnClick", function() autoAssignImport = not autoAssignImport; vis() end)
            aaBtn:SetScript("OnEnter", function()
                EllesmereUI.ShowWidgetTooltip(aaBtn, EllesmereUI.L("Assigns this profile to the specs it was assigned to on export."))
            end)
            aaBtn:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
        end

        local IMP_BTN_W = 180
        local IMP_BTN_H = 30
        local importBtn = CreateFrame("Button", nil, footerFrame)
        PP.Size(importBtn, IMP_BTN_W, IMP_BTN_H)
        PP.Point(importBtn, "RIGHT", footerFrame, "RIGHT", -SIDE_PAD, 0)
        importBtn:SetFrameLevel(footerFrame:GetFrameLevel() + 2)

        local DB = EllesmereUI.DARK_BG
        local impBg = EllesmereUI.SolidTex(importBtn, "BACKGROUND", DB.r, DB.g, DB.b, 0.92)
        impBg:SetAllPoints()
        local impBrd = EllesmereUI.MakeRoundedBorder(importBtn, EG.r, EG.g, EG.b, 0.7, impBg)
        local impLbl = EllesmereUI.MakeFont(importBtn, 12, nil, EG.r, EG.g, EG.b)
        impLbl:SetAlpha(0.7)
        impLbl:SetPoint("CENTER")
        impLbl:SetText(EllesmereUI.L("Import Selected Addons"))

        -- "Include:" checkbox dropdown -- same four rows as the export footer (Overrides / Unlock Mode Layout / Global Settings / Window
        -- & Tooltip Skins), left of the Import button. Rows the string has no data for are inert and excluded from the summary; Window
        -- Skins keeps its confirmation gate on enable.
        do
            local ddBtn, ddLabelFS = MakeDropdown(footerFrame, 190, IMP_BTN_H, function() return "" end)
            PP.Point(ddBtn, "RIGHT", importBtn, "LEFT", -12, 0)

            local incLbl = EllesmereUI.MakeFont(footerFrame, 12, nil, 1, 1, 1, 0.6)
            PP.Point(incLbl, "RIGHT", ddBtn, "LEFT", -8, 0)
            incLbl:SetText(EllesmereUI.L("Include:"))

            local rowDefs = {
                { label = "Overrides", sum = "Overrides",
                  enabled = stringHasOverrides,
                  offTip = "This profile string does not carry any override data.",
                  tip   = "Replaces ALL of your own overrides with the sharer's.",
                  get   = function() return includeOverridesImport end,
                  set   = function() includeOverridesImport = not includeOverridesImport end },
                { label = "Unlock Mode Layout", sum = "Layout",
                  enabled = true,
                  tip   = "Off keeps your own anchor and size-match links.",
                  get   = function() return includeLayoutImport end,
                  set   = function() includeLayoutImport = not includeLayoutImport end },
                { label = "Global Settings", sum = "Globals",
                  enabled = stringHasGlobals,
                  offTip = "This profile string does not carry any global settings.",
                  tip   = "Includes fonts, colors, dark mode, accent color and UI scale.",
                  get   = function() return includeGlobalsImport end,
                  set   = function() includeGlobalsImport = not includeGlobalsImport end },
                { label = "Window & Tooltip Skins", sum = "Window Skins",
                  enabled = stringHasBlizzSkin,
                  offTip = "This profile string does not carry any Window & Tooltip Skins settings.",
                  tip   = "Account-wide: overwrites your own across ALL profiles.",
                  get   = function() return includeWindowSkinsImport end,
                  set   = function(refresh)
                      if includeWindowSkinsImport then
                          includeWindowSkinsImport = false
                          return
                      end
                      -- The answer is for this build of the import page: a build
                      -- that dresses the dropdown again before it comes drops it.
                      local ddGen = PoolGen(ddBtn)
                      EllesmereUI:ShowConfirmPopup({
                          title       = EllesmereUI.L("Overwrite Window & Tooltip Settings?"),
                          message     = EllesmereUI.L("This will replace YOUR Blizzard Skins+ settings (the Window Skins and Tooltips & Menus tabs) with the sharer's, across ALL of your profiles. Your current settings on those two tabs cannot be recovered afterward."),
                          confirmText = EllesmereUI.L("OK"),
                          cancelText  = EllesmereUI.L("Cancel"),
                          onConfirm   = function()
                              if not SameDress(ddBtn, ddGen) then return end
                              includeWindowSkinsImport = true
                              if refresh then refresh() end
                          end,
                      })
                  end },
            }
            OwnIncludes(rowDefs)

            local function Summary()
                local parts, total = {}, 0
                for _, def in ipairs(rowDefs) do
                    if def.enabled then
                        total = total + 1
                        if def.get() then parts[#parts + 1] = EllesmereUI.L(def.sum) end
                    end
                end
                if #parts == 0 then return EllesmereUI.L("Nothing Extra") end
                if #parts == total then return EllesmereUI.L("Everything") end
                return table.concat(parts, ", ")
            end
            local function RefreshSummary() ddLabelFS:SetText(Summary()) end

            local menu = MakeDropdownMenu(ddBtn, 240)
            menu:SetSize(240, #rowDefs * 26 + 8)
            local marks = {}
            local function RefreshMenu()
                for i, def in ipairs(rowDefs) do
                    marks[i]:SetShown(def.enabled and def.get())
                end
            end
            local function RefreshAll() RefreshMenu(); RefreshSummary() end
            for i, def in ipairs(rowDefs) do
                local row = CreateFrame("Button", nil, menu)
                row:SetHeight(26)
                row:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -(4 + (i - 1) * 26))
                row:SetPoint("RIGHT", menu, "RIGHT", -4, 0)
                row:SetFrameLevel(menu:GetFrameLevel() + 1)
                local hl = row:CreateTexture(nil, "ARTWORK")
                hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 1); hl:SetAlpha(0)
                local box = CreateFrame("Frame", nil, row)
                box:SetSize(CHK_SZ, CHK_SZ)
                box:SetPoint("LEFT", row, "LEFT", 6, 0)
                local bbg = box:CreateTexture(nil, "BACKGROUND"); bbg:SetAllPoints()
                bbg:SetColorTexture(0.114, 0.106, 0.099, 1)
                EllesmereUI.MakeRoundedBorder(box, 0.224, 0.215, 0.207, 0.6, bbg)
                local mark = box:CreateTexture(nil, "ARTWORK")
                mark:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
                mark:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
                mark:SetColorTexture(EG.r, EG.g, EG.b, 1)
                EllesmereUI.RoundBody(box, mark, 1)
                marks[i] = mark
                local lbl = EllesmereUI.MakeFont(row, 12, nil, 1, 1, 1, 0.7)
                lbl:SetPoint("LEFT", box, "RIGHT", 8, 0)
                lbl:SetText(EllesmereUI.L(def.label))
                if def.enabled then
                    row:SetScript("OnEnter", function()
                        hl:SetAlpha(0.05)
                        EllesmereUI.ShowWidgetTooltip(row, EllesmereUI.L(def.tip))
                    end)
                    row:SetScript("OnLeave", function()
                        hl:SetAlpha(0)
                        EllesmereUI.HideWidgetTooltip()
                    end)
                    row:SetScript("OnClick", function()
                        def.set(RefreshAll)
                        RefreshAll()
                    end)
                else
                    row:SetAlpha(0.35)
                    row:SetScript("OnEnter", function()
                        EllesmereUI.ShowWidgetTooltip(row, EllesmereUI.L(def.offTip))
                    end)
                    row:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                end
            end
            -- HookScript: MakeDropdownMenu owns OnShow (scale + outside-click close); our mark refresh rides alongside it.
            menu:HookScript("OnShow", RefreshMenu)
            ddBtn:SetScript("OnClick", function()
                RefreshSummary()
                if menu:IsShown() then menu:Hide() else RefreshMenu(); menu:Show() end
            end)
            RefreshSummary()
        end

        MakeAccentFade(importBtn, impLbl, impBrd)
        importBtn:SetScript("OnClick", function()
            -- Get profile name from the edit box
            local nameBox = importPage._nameEditBox
            local name = nameBox and strtrim(nameBox:GetText()) or ""
            if name == "" then
                if importPage._nameFlash then importPage._nameFlash() end
                if importPage._nameError then importPage._nameError:Show() end
                if nameBox then nameBox:SetFocus() end
                return
            end

            -- Block duplicate profile names. EXCEPTION: an interactive API import (ImportProfileInteractive) targeting the EXACT name the
            -- calling addon requested overwrites cleanly, like the silent API -- ImportProfile replaces the stored blob wholesale (the old
            -- same-name blob is never read, so nothing mixes) and unselected modules keep current values via merge-base-on-active. A name
            -- the USER edited into a collision keeps the protection below.
            local apiS = EllesmereUI._apiImportSession
            local apiOverwrite = apiS and apiS.state ~= "done" and apiS.name == name
            local _, existingProfiles = EllesmereUI.GetProfileList()
            if existingProfiles and existingProfiles[name] and not apiOverwrite then
                EllesmereUI:ShowConfirmPopup({
                    title = EllesmereUI.L("Name Taken"),
                    message = EllesmereUI.Lf("A profile named \"%1$s\" already exists. Please choose a different name.", name),
                    confirmText = EllesmereUI.L("OK"),
                    hideCancel = true,
                    onConfirm = function() end,
                })
                return
            end

            -- Filter on a private deep copy of the already-decoded payload: the strips below mutate it and the page must stay re-importable
            -- after a failed attempt (re-decoding would re-run the codec).
            local filteredPayload = EllesmereUI._DeepCopy(payload)
            local isPartialImport = false
            if filteredPayload and filteredPayload.data and filteredPayload.data.addons then
                local addons = filteredPayload.data.addons
                for folder in pairs(addons) do
                    if not selectedImports[folder] then
                        addons[folder] = nil
                        -- A module this client cannot import was not the player's to leave out.
                        if importCanImport[folder] then isPartialImport = true end
                    end
                end
                -- Blizzard Skins+' settings on the profile root follow its row, which a WoW Forever string has no addon data for.
                EllesmereUI.PayloadPickSkins(filteredPayload.data, selectedImports[SKINS_KEY])
                if importCanImport[SKINS_KEY] and not selectedImports[SKINS_KEY] then isPartialImport = true end
            end
            -- CDM spell allocation is top-level (the per-module loop misses it): kept ONLY when the CDM module is selected, and then every
            -- spec in the string imports as-is (no spec picker). Split literal: the standalone packager must not rename this canonical key.
            if filteredPayload and filteredPayload.data then
                if not selectedImports["Ellesmere" .. "UICooldownManager"] then
                    filteredPayload.data.cdmSpells = nil
                end
            end
            -- Spec->profile assignments: top-level, applied by ImportProfile when present. Dropped wholesale unless "Auto Assign to Specs"
            -- is on (default off leaves the recipient's assignments alone).
            if filteredPayload and filteredPayload.data and not autoAssignImport then
                filteredPayload.data.assignedSpecs = nil
            end
            -- UI scale (account-wide): applied by ImportProfile ONLY on the opt-in from MaybeConfirmUIScale. PRESENCE IS CONSENT at
            -- ImportProfile -- accepted keeps the payload's uiScale; declined or matching scales STRIP it so the user's own scale stands.
            if filteredPayload and filteredPayload.data and hasUIScale and not applyImportedScale then
                filteredPayload.data.uiScale = nil
                filteredPayload.data.applyUIScale = nil
            end
            -- Layout relationships: keep only anchor/size-match edges with BOTH endpoints in the selected modules (per-element graph filter)
            -- via the payload's keyToFolder meta. selectedImports and the meta values are both CANONICAL, so they compare directly.
            -- stale={}: the sender pruned dead edges at export and the recipient's registry is irrelevant here; the "Include layout" toggle drops the whole thing separately.
            if filteredPayload and filteredPayload.data then
                local ul = filteredPayload.data.unlockLayout
                if ul and includeLayoutImport then
                    local meta = filteredPayload.data.unlockLayoutMeta
                    -- payload meta wins; the static resolver fills gaps (and ALL keys for a meta-less string) so we never drop the layout.
                    local k2f = EllesmereUI.BuildImportKeyToFolder(ul, meta and meta.keyToFolder)
                    filteredPayload.data.unlockLayout =
                        EllesmereUI.FilterLayoutToFolders(ul, selectedImports, k2f)
                else
                    filteredPayload.data.unlockLayout = nil
                end
                -- Meta is transient -- never overlay/persist it into the profile.
                filteredPayload.data.unlockLayoutMeta = nil
            end
            -- Global appearance (fonts, customColors, darkMode, euiAccent, numberFormat) and scale ride the Include dropdown's "Global Settings" row (on
            -- by default when carried): unchecked strips them all so the merge keeps the recipient's look. Module deselection alone never
            -- strips them -- the store merge takes each key only when present.
            if filteredPayload and filteredPayload.data and not includeGlobalsImport then
                filteredPayload.data.fonts        = nil
                filteredPayload.data.customColors = nil
                filteredPayload.data.darkMode     = nil
                filteredPayload.data.numberFormat = nil
                filteredPayload.data.euiAccent    = nil
                filteredPayload.data.uiScale      = nil
                filteredPayload.data.applyUIScale = nil
            end
            if isPartialImport and filteredPayload and filteredPayload.data then
                -- Overrides (values AND forks) are governed by the Include Overrides checkbox; ImportProfile leaves out what they hold for a
                -- deselected module. partialImport gates the override legacy keep-mine default at the store merge.
                filteredPayload.data.partialImport = true
            end
            -- Unlock-layer FORKS are whole cross-module position layers, so "Include layout" must gate them exactly like unlockLayout above
            -- or the exporter's forks replace the recipient's group layouts (ApplyLayer rewrites live anchors and CDM/AB bar positions from
            -- them on the next apply). layoutExcluded tells the store merge to KEEP the recipient's forks (nil incoming must not read as wipe).
            if filteredPayload and filteredPayload.data and not includeLayoutImport then
                -- Baseline layout excluded; fork stores belong to the Include Overrides decision below, so they are not stripped here.
                filteredPayload.data.layoutExcluded = true
            end
            -- Include Overrides (all-or-nothing): checked -> stamp the marker so ImportProfile takes the exporter's whole override system
            -- even on subset strings; unchecked -> stamp the exclusion: ImportProfile keeps the recipient's overrides and uses the
            -- string's own only for the shared values they record.
            if filteredPayload and filteredPayload.data then
                if includeOverridesImport then
                    filteredPayload.data.overridesIncluded = true
                    filteredPayload.data.overridesExcluded = nil
                else
                    filteredPayload.data.overridesExcluded   = true
                    filteredPayload.data.overridesIncluded   = nil
                end
            end
            -- Include Window Skins: checked -> stamp the opt-in so ImportProfile applies the Blizz UI Enhanced account-global bundle before
            -- the reload; unchecked -> strip the bundle so nothing can apply and the recipient keeps their settings.
            if filteredPayload and filteredPayload.data then
                if includeWindowSkinsImport and stringHasBlizzSkin then
                    filteredPayload.data.applyBlizzSkinGlobals = true
                else
                    filteredPayload.data.blizzSkinGlobals      = nil
                    filteredPayload.data.applyBlizzSkinGlobals = nil
                end
            end

            local function commit()
                -- The payload table goes to ImportProfile directly (no encode-to-string round trip on already-decoded data). An
                -- interactive-API session marks itself as committing so ImportProfile's stale-session cancellation (which guards
                -- CONCURRENT silent imports) never cancels the committing one.
                local apiSession = EllesmereUI._apiImportSession
                if apiSession and apiSession.state == "done" then apiSession = nil end
                -- The import reloads the UI as it lands (an interactive-API session hands that to its caller), and only a
                -- profile payload imports (ImportProfile refuses every other type), so the outcome is known now: the reload
                -- is asked for first in the click (RequestReload; WoW Forever refused it after the import's own work) and the
                -- import below runs before the client reloads.
                if not apiSession and filteredPayload and filteredPayload.type == "full" then
                    EllesmereUI.RequestReload(EllesmereUI.L("Profile Imported"), EllesmereUI.ImportReloadMessage(filteredPayload))
                end
                if apiSession then apiSession.committing = true end
                local ok, err, status = EllesmereUI.ImportProfile(filteredPayload, name, ownBackup)
                if apiSession then apiSession.committing = nil end
                -- Apply the preset's Blizzard Edit Mode layout (if supplied) right before the reload so profile + layout land together.
                -- pcall-guarded so a Blizzard Edit Mode error cannot block the reload. No-op on the manual paste path (no stored string).
                if ok and importPage._editModeString then
                    pcall(EllesmereUI.ApplyPresetEditMode, importPage._editModeString, importPage._editModeLayoutName)
                end
                if ok and apiSession then
                    -- Interactive-API import: hand control back to the caller instead of reloading (the caller owns ReloadUI()). Finish
                    -- BEFORE hiding so the panel's OnHide decline hook sees a completed session and stays silent.
                    if status == "spec_locked" then
                        EllesmereUI.Print(EllesmereUI.Lf("\"%1$s\" was saved but cannot be loaded because this spec has an assigned profile.", name))
                    end
                    EllesmereUI._FinishApiImportSession(true)
                    if EllesmereUI._ProfilesResetToMain then pcall(EllesmereUI._ProfilesResetToMain) end
                    EllesmereUI:Hide()
                elseif ok and status == "spec_locked" then
                    EllesmereUI:ShowInfoPopup({
                        title   = EllesmereUI.L("Profile Imported"),
                        content = EllesmereUI.Lf("\"%1$s\" was saved but cannot be loaded because this spec has an assigned profile. Switch specs or remove the spec assignment to use it.", name),
                    })
                elseif not ok then
                    EllesmereUI:ShowInfoPopup({ title = EllesmereUI.L("Import Failed"), content = err or EllesmereUI.L("Unknown error") })
                end
            end

            -- CDM spell layouts (gated above) import as-is, no spec picker: they are per-profile (spellAssignments.profiles[profileName]),
            -- so only the NEW profile's store is populated (others untouched) and any spec not in the string falls back to default bars.
            commit()
        end)
        importBtn._flashError = BuildErrorFlash(importBtn, impBrd)

        -- Red error message shown directly below the button when no name is entered
        local nameErrorFs = EllesmereUI.MakeFont(footerFrame, 11, nil, 0.9, 0.2, 0.2)
        nameErrorFs:SetJustifyH("RIGHT")
        PP.Point(nameErrorFs, "TOPRIGHT", importBtn, "BOTTOMRIGHT", 0, -14)
        nameErrorFs:SetText(EllesmereUI.L("*Please enter a profile name"))
        nameErrorFs:Hide()
        importPage._nameError = nameErrorFs

        -- Store edit box reference for the import button callback
        importPage._nameEditBox = editBox

        -- Hide every other page so the import page never overlaps the one it was opened from (the main paste flow).
        mainPage:Hide()
        pastePage:Hide()
        backupsPage:Hide()
        importPage:Show()
    end

    -- Free "<name> (Restored)" names for every profile of an account
    -- payload: names (old -> new) and the new names in order. Set by the
    -- backups page below; the paste page uses it for a backup string.
    local AccountRestoreNames

    -------------------------------------------------------------------
    --  PASTE PAGE (Import Profile step 1: paste string)
    -------------------------------------------------------------------
    local function ShowPastePage()
        -- The previous paste page goes (as the import page's, above).
        if PoolManaged(pastePage) then
            PoolBegin(pastePage)
        else
            for _, child in ipairs({ pastePage:GetChildren() }) do
                child:Hide()
                child:SetParent(nil)
            end
        end

        local PAD = EllesmereUI.CONTENT_PAD
        local totalW = pastePage:GetWidth() - PAD * 2
        local py = -30

        local BACK_W, BACK_H = 80, 32
        BuildBackButton(pastePage, PAD, py, BACK_W, BACK_H, function()
            pastePage:Hide()
            mainPage:Show()
        end)

        local titleFs = EllesmereUI.MakeFont(pastePage, 16, nil, 1, 1, 1, 0.95)
        PP.Point(titleFs, "TOP", pastePage, "TOP", 0, py - BACK_H / 2 + 8)
        titleFs:SetText(EllesmereUI.L("Import Profile"))
        titleFs:SetJustifyH("CENTER")

        py = py - BACK_H - 20

        -- Big paste panel
        local PANEL_H = 200
        local panelFrame = CreateFrame("Frame", nil, pastePage)
        PP.Size(panelFrame, totalW, PANEL_H)
        PP.Point(panelFrame, "TOPLEFT", pastePage, "TOPLEFT", PAD, py)
        local panelBg = panelFrame:CreateTexture(nil, "BACKGROUND")
        panelBg:SetAllPoints()
        panelBg:SetColorTexture(0.077, 0.068, 0.058, 0.50)
        EllesmereUI.MakeRoundedBorder(panelFrame, 1, 1, 1, 0.10, panelBg)

        local pasteSF = CreateFrame("ScrollFrame", nil, panelFrame)
        pasteSF:SetPoint("TOPLEFT", 16, -12)
        pasteSF:SetPoint("BOTTOMRIGHT", -16, 12)

        local pasteBox = CreateFrame("EditBox", nil, pasteSF)
        pasteBox:SetWidth(totalW - 32)
        pasteBox:SetFont(FONT, 11, EllesmereUI.GetFontOutlineFlag())
        pasteBox:SetTextColor(1, 1, 1, 0.8)
        pasteBox:SetAutoFocus(false)
        pasteBox:SetMultiLine(true)
        pasteSF:SetScrollChild(pasteBox)

        -- Click anywhere on the panel to refocus the edit box
        panelFrame:EnableMouse(true)
        panelFrame:SetScript("OnMouseDown", function() pasteBox:SetFocus() end)

        local pastePlaceholder = pasteSF:CreateFontString(nil, "ARTWORK")
        pastePlaceholder:SetFont(FONT, 12, EllesmereUI.GetFontOutlineFlag())
        pastePlaceholder:SetTextColor(1, 1, 1, 0.20)
        pastePlaceholder:SetPoint("TOPLEFT", pasteSF, "TOPLEFT", 0, 0)
        pastePlaceholder:SetText(EllesmereUI.L("Paste your profile string here..."))

        pasteBox:SetScript("OnTextChanged", function(self)
            if self:GetText() == "" then pastePlaceholder:Show() else pastePlaceholder:Hide() end
        end)
        pasteBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        pasteBox:SetScript("OnCursorChanged", function(self, _, cursorY, _, cursorH)
            local vs = pasteSF:GetVerticalScroll()
            local h = pasteSF:GetHeight()
            local bottom = -(cursorY) + cursorH
            if bottom > vs + h then
                pasteSF:SetVerticalScroll(bottom - h)
            elseif -(cursorY) < vs then
                pasteSF:SetVerticalScroll(-(cursorY))
            end
        end)

        -- Large pastes go into a buffer (attached AFTER the handlers above so their scripts survive): the box only ever holds a short
        -- summary line, keeping paste instant with no letter-cap truncation.
        local pasteAbsorber = EllesmereUI.AttachImportPasteAbsorber(pasteBox, function()
            EllesmereUI:ShowInfoPopup({
                title   = EllesmereUI.L("Paste Interrupted"),
                content = EllesmereUI.L("The pasted string could not be read completely. Please paste it again."),
            })
        end)

        py = py - PANEL_H - 16

        -- Continue button (Done-style)
        local CONT_W, CONT_H = 160, 34
        local contBtn = CreateFrame("Button", nil, pastePage)
        PP.Size(contBtn, CONT_W, CONT_H)
        PP.Point(contBtn, "TOPRIGHT", pastePage, "TOPRIGHT", -PAD, py)
        contBtn:SetFrameLevel(pastePage:GetFrameLevel() + 2)

        local cDB = EllesmereUI.DARK_BG
        local contBg = EllesmereUI.SolidTex(contBtn, "BACKGROUND", cDB.r, cDB.g, cDB.b, 0.92)
        contBg:SetAllPoints()
        local contBrd = EllesmereUI.MakeRoundedBorder(contBtn, EG.r, EG.g, EG.b, 0.7, contBg)
        local contLbl = EllesmereUI.MakeFont(contBtn, 13, nil, EG.r, EG.g, EG.b)
        contLbl:SetAlpha(0.7)
        contLbl:SetPoint("CENTER")
        contLbl:SetText(EllesmereUI.L("Continue"))

        local contReset = MakeAccentFade(contBtn, contLbl, contBrd)
        local decodeRun
        contBtn:SetScript("OnClick", function()
            if decodeRun then return end
            local importStr = pasteAbsorber.GetText()
            if importStr == "" then return end
            -- Decode across frames: lock the button and show progress so the client stays responsive on very large strings.
            contBtn:Disable()
            contBtn:SetScript("OnUpdate", nil)
            contReset()
            contLbl:SetText(EllesmereUI.L("Processing") .. "...")
            local function Restore()
                decodeRun = nil
                contBtn:Enable()
                contLbl:SetText(EllesmereUI.L("Continue"))
                contReset()
            end
            -- The paste page this decode belongs to: once it is dressed again
            -- (reopened, or the page rebuilt), the result is dropped.
            local btnGen = PoolGen(contBtn)
            decodeRun = EllesmereUI.DecodeImportStringAsync(importStr,
                function(payload, err)
                    if not SameDress(contBtn, btnGen) then return end
                    Restore()
                    -- The user may have navigated away mid-decode; a stale run's result is simply dropped.
                    if not pastePage:IsVisible() then return end
                    if not payload then
                        EllesmereUI:ShowInfoPopup({ title = EllesmereUI.L("Import Failed"), content = err or EllesmereUI.L("Invalid import string.") })
                        return
                    end
                    -- FULL ACCOUNT string: its own flow, routed BEFORE the normal import machinery sees the payload (no module selection,
                    -- include toggles, or store merging). Typed confirmation: it overwrites account-wide settings.
                    if EllesmereUI.IsFullAccountPayload(payload) then
                        -- The paste page stays up behind the popup, so a cancel lands
                        -- on it; its box lets go of the keyboard, or it would take the
                        -- popup's first Escape.
                        pasteBox:ClearFocus()
                        -- An all-profiles backup string adds its profiles
                        -- under new names, as its restore does; an export
                        -- string (one profile) replaces the same name.
                        local names, shown
                        if #EllesmereUI.FullAccountPayloadProfiles(payload) > 1 then
                            names, shown = AccountRestoreNames(payload)
                        end
                        EllesmereUI:ShowConfirmPopup({
                            title = EllesmereUI.L("Import Full Account Data"),
                            message = (names
                                and EllesmereUI.Lf("The account-wide settings saved in this backup replace yours, including Quality of Life, HoverCast bindings, Cooldown Manager spell setups, unlock anchors, UI scale, and spec assignments. Its profiles come back as new profiles: %1$s. Your existing profiles and sync groups are not changed; restored profiles are in no sync group.", table.concat(shown, ", "))
                                or EllesmereUI.L("This string is a FULL ACCOUNT export. It replaces your account-wide settings with the sender's, including Quality of Life, HoverCast bindings, Cooldown Manager spell setups, unlock anchors, UI scale, and spec assignments -- not just a profile. Your other profiles keep their own settings, but a profile with the same name is replaced."))
                                .. ((EllesmereUI.PayloadFromOtherClient(payload) and type(payload.data) == "table"
                                    and payload.data.spellAssignments ~= nil)
                                    and ("\n\n" .. EllesmereUI.L("Its Cooldown Manager spells come from the other game client and will not be imported.")) or ""),
                            disclaimer = EllesmereUI.L("This cannot be undone. Export your own profile as a backup first.")
                                .. (EllesmereUI.ProfileBackup_Enabled()
                                    and (" " .. EllesmereUI.L("An automatic backup is usually kept on the Profiles page, but a very large account can be skipped.")) or ""),
                            typeToConfirm = "Confirm",
                            confirmText = EllesmereUI.L("Import & Reload"),
                            cancelText = EllesmereUI.L("Cancel"),
                            onConfirm = function()
                                if names then EllesmereUI.ProfileBackup_RenameAccountPayload(payload, names) end
                                EllesmereUI.ImportFullAccountData(payload)
                            end,
                        })
                        return
                    end
                    pastePage:Hide()
                    local pageGen = PoolGen(pastePage)
                    MaybeConfirmUIScale(payload, function(applyScale)
                        -- Not after a rebuild of the profiles page meanwhile.
                        if not SameDress(pastePage, pageGen) then return end
                        ShowImportPage(importStr, payload, nil, nil, nil, applyScale)
                    end)
                end,
                function(frac)
                    if not SameDress(contBtn, btnGen) then return end
                    contLbl:SetFormattedText("%s %d%%", EllesmereUI.L("Processing"), frac * 100)
                end)
        end)

        mainPage:Hide()
        pastePage:Show()
        pasteBox:SetFocus()
    end

    -------------------------------------------------------------------
    --  BACKUPS PAGE (Backups: list, restore, copy, pin, delete)
    --  The entries are written by EllesmereUI.ProfileBackup_Take and the
    --  load-time version and daily backups. Restore never overwrites: a
    --  profile backup opens the normal import page under a new name, an
    --  account backup goes through the full-account import with every
    --  profile as a new one, "Profile only" takes one profile of it.
    -------------------------------------------------------------------
    local ShowBackupsPage
    do
        local ROW_H, BTN_W, BTN_H, BTN_GAP = 64, 80, 26, 8
        -- Profile-scope resets whose onReset also clears account or character
        -- data a profile export does not carry (loadouts, sign up note, bag
        -- categories and pins).
        local PARTIAL_RESET = {
            EllesmereUIAuraBuffReminders = true,
            EllesmereUIGroupFinder       = true,
            EllesmereUIBags              = true,
        }
        -- Profile-scope resets that also clear settings of the game (their config's
        -- resetGame). Chat's is the font size, which its profile holds.
        local GAME_RESET = {
            EllesmereUINameplates   = true,
            EllesmereUIActionBars   = true,
            EllesmereUIDamageMeters = true,
            EllesmereUIQuestTracker = true,
            EllesmereUIBlizzardSkin = IS_STANDALONE,   -- the tooltip CVar its standalone build sets
        }
        local restoreRun
        -- The profile picker of one backup, or nil for the list.
        local pickEntry, pickPayload
        local listScroll = 0  -- the list keeps its place across a refresh

        local function ModuleTitle(folder)
            local title = folder and EllesmereUI:GetModuleTitle(folder)
            return title and EllesmereUI.L(title) or tostring(folder)
        end

        local function ReasonText(e)
            if e.reason == "reset" then
                return EllesmereUI.Lf("Before reset: %1$s", ModuleTitle(e.arg))
            elseif e.reason == "resetAll" then
                return EllesmereUI.L("Before Reset ALL")
            elseif e.reason == "fullImport" then
                return EllesmereUI.L("Before full account import")
            elseif e.reason == "import" then
                return EllesmereUI.L("Before import")
            elseif e.reason == "delete" then
                return EllesmereUI.L("Before delete")
            elseif e.reason == "sync" then
                return EllesmereUI.Lf("Before sync: %1$s", ModuleTitle(e.arg))
            elseif e.reason == "version" then
                return EllesmereUI.L("Before update")
            elseif e.reason == "daily" then
                return EllesmereUI.L("Daily backup")
            elseif e.reason == "manual" then
                return EllesmereUI.L("Manual backup")
            end
            return EllesmereUI.L("Backup")
        end

        -- First "<profile> (Restored)" name no profile has yet (nor taken,
        -- the names one restore hands out): the account restore has no name
        -- box, and a taken name would be replaced.
        local function FreeBackupName(base, taken)
            local _, profiles = EllesmereUI.GetProfileList()
            profiles = profiles or {}
            local name = EllesmereUI.Lf("%1$s (Restored)", base)
            local n = 2
            while profiles[name] or (taken and taken[name]) do
                name = EllesmereUI.Lf("%1$s (Restored %2$d)", base, n)
                n = n + 1
            end
            return name
        end

        local PayloadProfiles = EllesmereUI.FullAccountPayloadProfiles

        AccountRestoreNames = function(payload)
            local names, taken, shown = {}, {}, {}
            for _, n in ipairs(PayloadProfiles(payload)) do
                local new = FreeBackupName(n, taken)
                names[n] = new
                taken[new] = true
                shown[#shown + 1] = new
            end
            return names, shown
        end

        local function IndexOf(entry)
            for i, e in ipairs(EllesmereUI.ProfileBackup_List()) do
                if e == entry then return i end
            end
        end

        local function Refresh()
            if backupsPage:IsVisible() then ShowBackupsPage(true) end
        end

        local function Decode(str, onPayload)
            if InCombatLockdown() then
                EllesmereUI:ShowInfoPopup({ title = EllesmereUI.L("Restore"), content = EllesmereUI.L("Not available in combat.") })
                return
            end
            if restoreRun then return end
            local pageGen = PoolGen(backupsPage)
            restoreRun = EllesmereUI.DecodeImportStringAsync(str, function(payload, err)
                restoreRun = nil
                if not SameDress(backupsPage, pageGen) or not backupsPage:IsVisible() then return end
                if not payload then
                    EllesmereUI:ShowInfoPopup({ title = EllesmereUI.L("Import Failed"), content = err or EllesmereUI.L("Invalid import string.") })
                    return
                end
                onPayload(payload, pageGen)
            end)
        end

        -- A profile payload onto the normal import page (module picks,
        -- include toggles, taken-name rule) under a new name.
        local function OpenImport(payload, base, pageGen)
            backupsPage:Hide()
            MaybeConfirmUIScale(payload, function(applyScale)
                if not SameDress(backupsPage, pageGen) then return end
                ShowImportPage(nil, payload, FreeBackupName(base), nil, nil, applyScale, true)
            end)
        end

        local function RestoreAccount(entry, payload)
            local names, shown = AccountRestoreNames(payload)
            if #shown == 0 then return end
            EllesmereUI:ShowConfirmPopup({
                title = EllesmereUI.L("Restore Backup"),
                message = ((entry.reason == "reset")
                        and (EllesmereUI.L("This backup was made before a module reset, but restoring it puts back all account-wide settings, not only that module's.") .. "\n\n") or "")
                    .. ((#shown == 1)
                        and EllesmereUI.Lf("The account-wide settings saved in this backup replace yours, including Quality of Life, HoverCast bindings, Cooldown Manager spell setups, unlock anchors, UI scale, and spec assignments. The profile comes back as a new profile named %1$s; your existing profiles are not changed.", shown[1])
                        or EllesmereUI.Lf("The account-wide settings saved in this backup replace yours, including Quality of Life, HoverCast bindings, Cooldown Manager spell setups, unlock anchors, UI scale, and spec assignments. Its profiles come back as new profiles: %1$s. Your existing profiles and sync groups are not changed; restored profiles are in no sync group.", table.concat(shown, ", "))),
                disclaimer = EllesmereUI.ProfileBackup_Enabled()
                    and EllesmereUI.Lf("A backup of your current settings is taken first. With %1$d backups, the oldest one is removed.", EllesmereUI.ProfileBackup_Keep())
                    or EllesmereUI.L("Automatic backups are off, so no backup of your current settings is taken."),
                typeToConfirm = "Confirm",
                confirmText = EllesmereUI.L("Restore & Reload"),
                cancelText = EllesmereUI.L("Cancel"),
                onConfirm = function()
                    if InCombatLockdown() then return end
                    EllesmereUI.ProfileBackup_RenameAccountPayload(payload, names)
                    EllesmereUI.ImportFullAccountData(payload, true)
                end,
            })
        end

        local function RestoreBackup(entry)
            if entry.parts and #entry.parts > 1 then
                pickEntry, pickPayload, listScroll = entry, nil, 0
                ShowBackupsPage(true)
                return
            end
            Decode(entry.str, function(payload, pageGen)
                local base = entry.profile or payload.profileName or "Default"
                if EllesmereUI.IsFullAccountPayload(payload) then
                    RestoreAccount(entry, payload)
                    return
                end
                OpenImport(payload, base, pageGen)
            end)
        end

        -- "Profile only": one profile of an account backup, as a new profile.
        local function RestoreProfileOnly(entry)
            Decode(entry.str, function(payload, pageGen)
                if not EllesmereUI.IsFullAccountPayload(payload) then return end
                local profiles = PayloadProfiles(payload)
                if #profiles > 1 then
                    pickEntry, pickPayload, listScroll = entry, payload, 0
                    ShowBackupsPage(true)
                    return
                end
                local name = profiles[1]
                local pp = name and EllesmereUI.ProfileBackup_ProfilePayload(payload, name, entry.raw)
                if pp then OpenImport(pp, name, pageGen) end
            end)
        end

        local function DeleteBackup(entry)
            EllesmereUI:ShowConfirmPopup({
                title = EllesmereUI.L("Delete Backup"),
                message = EllesmereUI.L("Delete this backup?"),
                confirmText = EllesmereUI.L("Delete"),
                cancelText = EllesmereUI.L("Cancel"),
                onConfirm = function()
                    local i = IndexOf(entry)
                    if i then EllesmereUI.ProfileBackup_Delete(i) end
                    Refresh()
                end,
            })
        end

        -- What unpinning e costs: the row the full list then drops, which is
        -- e itself when e is older than every unpinned row.
        local function DropText(drop, e)
            if drop == e then
                return EllesmereUI.L("This backup is older than every backup in the list, so removing it from favorites deletes it.")
            end
            return EllesmereUI.Lf("The list is full, so the oldest backup is deleted: %1$s, %2$s.",
                drop.label or ReasonText(drop), date("%Y-%m-%d", drop.t or 0))
        end

        -- At the pin limit: unpin the oldest pinned backup first, then after().
        -- keep (Back up now): the second button reads Keep Favorites and runs
        -- keep() with the favorites as they are; Escape or a click outside
        -- does nothing.
        local function UnpinOldestThen(after, keep)
            local list = EllesmereUI.ProfileBackup_List()
            local old
            for i = #list, 1, -1 do
                if list[i].pinned then old = list[i]; break end
            end
            if not old then after(); return end
            local drop = EllesmereUI.ProfileBackup_UnpinDrops(IndexOf(old))
            EllesmereUI:ShowConfirmPopup({
                title = EllesmereUI.L("Favorite Backup"),
                message = EllesmereUI.Lf("You can have up to %1$d favorite backups. Remove the oldest favorite (%2$s, %3$s) from favorites?",
                    EllesmereUI.PROFILE_BACKUPS_MAX_PINNED, old.label or ReasonText(old), date("%Y-%m-%d", old.t or 0))
                    .. (drop and ("\n\n" .. DropText(drop, old)) or ""),
                confirmText = drop and EllesmereUI.L("Unfavorite & Delete") or EllesmereUI.L("Unfavorite"),
                cancelText = keep and EllesmereUI.L("Keep Favorites") or EllesmereUI.L("Cancel"),
                onConfirm = function()
                    local i = IndexOf(old)
                    if i then EllesmereUI.ProfileBackup_SetPinned(i, false) end
                    after()
                    Refresh()
                end,
                onCancel = keep,
                onDismiss = keep and function() end or nil,
            })
        end

        local function TogglePin(entry)
            local i = IndexOf(entry)
            if not i then return end
            if entry.pinned then
                local drop = EllesmereUI.ProfileBackup_UnpinDrops(i)
                if drop then
                    EllesmereUI:ShowConfirmPopup({
                        title = EllesmereUI.L("Unfavorite Backup"),
                        message = DropText(drop, entry),
                        confirmText = EllesmereUI.L("Unfavorite & Delete"),
                        cancelText = EllesmereUI.L("Cancel"),
                        onConfirm = function()
                            local j = IndexOf(entry)
                            if j then EllesmereUI.ProfileBackup_SetPinned(j, false) end
                            Refresh()
                        end,
                    })
                    return
                end
                EllesmereUI.ProfileBackup_SetPinned(i, false)
                Refresh()
            elseif EllesmereUI.ProfileBackup_PinnedCount() < EllesmereUI.PROFILE_BACKUPS_MAX_PINNED then
                EllesmereUI.ProfileBackup_SetPinned(i, true)
                Refresh()
            else
                UnpinOldestThen(function()
                    local j = IndexOf(entry)
                    if j then EllesmereUI.ProfileBackup_SetPinned(j, true) end
                end)
            end
        end

        local function BackUpNow()
            if InCombatLockdown() then
                EllesmereUI:ShowInfoPopup({ title = EllesmereUI.L("Back up now"), content = EllesmereUI.L("Not available in combat.") })
                return
            end
            local function Take()
                EllesmereUI.ProfileBackup_Take("manual", nil, "account")
                Refresh()
            end
            if EllesmereUI.ProfileBackup_PinnedCount() < EllesmereUI.PROFILE_BACKUPS_MAX_PINNED then
                Take()
            else
                -- Keep Favorites: the backup still goes in, as a normal row (no
                -- room to pin it: ProfileBackup_Take pins only below the limit).
                UnpinOldestThen(Take, Take)
            end
        end

        -- A small icon button with a tooltip. def: icon (file), color
        -- {r, g, b}, w and h (else size), alpha (resting, a plain glyph value
        -- for SetGlyphAlpha: 0.4 unless given), tip, onClick.
        local function BuildIconBtn(rowFrame, def, size)
            local btn = CreateFrame("Button", nil, rowFrame)
            PP.Size(btn, def.w or size, def.h or size)
            local tex = btn:CreateTexture(nil, "OVERLAY")
            tex:SetAllPoints()
            if tex.SetSnapToPixelGrid then tex:SetSnapToPixelGrid(false); tex:SetTexelSnappingBias(0) end
            tex:SetTexture(def.icon)
            tex:SetVertexColor(def.color[1], def.color[2], def.color[3])
            local rest = def.alpha or 0.4
            EllesmereUI.SetGlyphAlpha(btn, rest)
            btn:SetScript("OnEnter", function(self)
                EllesmereUI.SetGlyphAlpha(self, math.max(rest, 0.7))
                EllesmereUI.ShowWidgetTooltip(self, def.tip)
            end)
            btn:SetScript("OnLeave", function(self)
                EllesmereUI.SetGlyphAlpha(self, rest)
                EllesmereUI.HideWidgetTooltip()
            end)
            btn:SetScript("OnClick", def.onClick)
            return btn
        end

        local ICON_SZ, ICON_GAP, SEP_GAP, NUM_W, CAT_SZ, CHIP_H = 16, 10, 12, 38, 22, 19
        local GREY, RED, ORANGE = { 0.75, 0.75, 0.75 }, { 1, 0.38, 0.38 }, { 1, 0.55, 0.10 }
        -- Scope chips: one color per scope, apart from the kind colors.
        local ACCOUNT_C, PROFILE_C, MODULE_C = { 0.30, 0.80, 0.70 }, { 0.95, 0.55, 0.75 }, { 0.85, 0.75, 0.45 }

        -- The kind of backup as the player knows it: label,
        -- icon and color.
        local function Category(e)
            if e.reason == "manual" then
                return EllesmereUI.L("Manual"), MEDIA .. "icons\\eui-person.png", { EG.r, EG.g, EG.b }
            elseif e.reason == "daily" or e.reason == "version" then
                return EllesmereUI.L("Automatic"), MEDIA .. "icons\\eui-history.png", { 0.45, 0.70, 1 }
            end
            return EllesmereUI.L("Before change"), EllesmereUI.UNDO_ICON, { 1, 0.70, 0.30 }
        end

        -- A small rounded, tinted tag; maxW cuts a long text short. Returns
        -- its width.
        local CHIP_PAD = 8
        local function BuildChip(rowFrame, text, c, maxW)
            local chip = CreateFrame("Frame", nil, rowFrame)
            local fs = EllesmereUI.MakeFont(chip, 11, nil, c[1], c[2], c[3], 0.95)
            fs:SetPoint("LEFT", chip, "LEFT", CHIP_PAD, 0)
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(false)
            fs:SetText(text)
            local tw = fs:GetStringWidth() + 1
            if maxW and tw + CHIP_PAD * 2 > maxW then tw = math.max(8, maxW - CHIP_PAD * 2) end
            PP.Width(fs, tw)
            PP.Size(chip, tw + CHIP_PAD * 2, CHIP_H)
            local bg = chip:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(c[1], c[2], c[3], 0.18)
            EllesmereUI.RoundBody(chip, bg, 4)
            return chip, tw + CHIP_PAD * 2
        end


        -- One row. Left: number and kind icon (opts.num, opts.cat), beside
        -- the title (rename pencil after it), the chips line (chips, then
        -- meta text) and a note. Right: text buttons (defs, a def with menu
        -- opens a choice), a divider, then icon buttons (icons).
        local function BuildRow(parent, i, totalW, title, chips, meta, note, defs, icons, opts)
            chips, icons, opts = chips or {}, icons or {}, opts or {}
            local rowFrame = CreateFrame("Frame", nil, parent)
            PP.Size(rowFrame, totalW, ROW_H)
            PP.Point(rowFrame, "TOPLEFT", parent, "TOPLEFT", 0, -(i - 1) * ROW_H)
            local rowBg = rowFrame:CreateTexture(nil, "BACKGROUND")
            rowBg:SetAllPoints()
            rowBg:SetColorTexture(0, 0, 0, (i % 2 == 0) and 0.12 or 0.06)

            -- Right edge: icons, then the divider, then the text buttons.
            local x = SIDE_PAD
            for b = #icons, 1, -1 do
                local btn = BuildIconBtn(rowFrame, icons[b], ICON_SZ)
                PP.Point(btn, "RIGHT", rowFrame, "RIGHT", -(x + (ICON_SZ - (icons[b].w or ICON_SZ)) / 2), 0)
                x = x + ICON_SZ + ICON_GAP
            end
            if #icons > 0 and #defs > 0 then
                x = x - ICON_GAP + SEP_GAP
                local sep = rowFrame:CreateTexture(nil, "ARTWORK")
                sep:SetColorTexture(1, 1, 1, 0.15)
                PP.Size(sep, 1, 22)
                PP.Point(sep, "RIGHT", rowFrame, "RIGHT", -x, 0)
                x = x + 1 + SEP_GAP
            elseif #icons > 0 then
                x = x - ICON_GAP + BTN_GAP
            end
            for b = #defs, 1, -1 do
                local def = defs[b]
                local w = BTN_W
                local btn
                btn = EllesmereUI.BuildPopupButton(rowFrame, w, BTN_H, def[1], def.menu and function()
                    -- def.menu: { label, fn, tip } rows, under the button and at
                    -- least as wide as it (a click while it is open closes it).
                    local items = {}
                    for k, it in ipairs(def.menu) do
                        items[k] = { text = it[1], noLoc = true, onClick = it[2], tooltip = it[3] }
                    end
                    EllesmereUI.ShowContextMenu(btn, items, { below = true, minWidth = btn:GetWidth(), scaleToAnchor = true, closeWith = btn })
                end or def[2])
                if def.tip then
                    btn:HookScript("OnEnter", function(self) EllesmereUI.ShowWidgetTooltip(self, def.tip, def.tipFooter and { footer = def.tipFooter }) end)
                    btn:HookScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                end
                if def.menu then
                    -- Label and arrow sit together: the button is as wide
                    -- as both, the label moves left to make room.
                    local ARROW, PAD_L, PAD_R, GAP = 9, 10, 8, 5
                    for _, r in ipairs({ btn:GetRegions() }) do
                        if r:GetObjectType() == "FontString" then
                            w = math.ceil(r:GetStringWidth()) + PAD_L + GAP + ARROW + PAD_R
                            r:ClearAllPoints()
                            r:SetPoint("LEFT", btn, "LEFT", PAD_L, 0)
                            PP.Width(btn, w)
                            break
                        end
                    end
                    local arrow = btn:CreateTexture(nil, "OVERLAY")
                    PP.Size(arrow, ARROW, ARROW)
                    PP.Point(arrow, "RIGHT", btn, "RIGHT", -PAD_R, 0)
                    arrow:SetTexture(MEDIA .. "icons\\eui-arrow-down3.png")
                    arrow:SetAlpha(0.6)
                end
                PP.Point(btn, "RIGHT", rowFrame, "RIGHT", -x, 0)
                x = x + w + BTN_GAP
            end
            local textRight = -x

            -- Left: the number and the kind icon span the text lines.
            local left = SIDE_PAD
            if opts.num then
                local numFs = EllesmereUI.MakeFont(rowFrame, 15, nil, 1, 1, 1, 0.5)
                PP.Point(numFs, "LEFT", rowFrame, "TOPLEFT", left, -ROW_H / 2)
                numFs:SetJustifyH("LEFT")
                numFs:SetText("#" .. opts.num)
                left = left + NUM_W
            end
            if opts.cat then
                local cat = rowFrame:CreateTexture(nil, "ARTWORK")
                PP.Size(cat, CAT_SZ, CAT_SZ)
                PP.Point(cat, "LEFT", rowFrame, "TOPLEFT", left, -ROW_H / 2)
                if cat.SetSnapToPixelGrid then cat:SetSnapToPixelGrid(false); cat:SetTexelSnappingBias(0) end
                cat:SetTexture(opts.cat.icon)
                cat:SetVertexColor(opts.cat.color[1], opts.cat.color[2], opts.cat.color[3])
                cat:SetAlpha(0.85)
                left = left + CAT_SZ + 12
            end
            local textW = totalW + textRight - left

            local nameFs = EllesmereUI.MakeFont(rowFrame, 13, nil, 1, 1, 1, 0.9)
            PP.Point(nameFs, "TOPLEFT", rowFrame, "TOPLEFT", left, -9)
            nameFs:SetJustifyH("LEFT")
            nameFs:SetWordWrap(false)
            nameFs:SetText(title)
            -- The pencil sits right after the name; the name gives way to it.
            local nameMax = textW - (opts.onRename and (ICON_SZ + 8) or 0)
            PP.Width(nameFs, math.max(20, math.min(nameMax, nameFs:GetStringWidth() + 2)))
            if opts.onRename then
                local pen = BuildIconBtn(rowFrame, { icon = MEDIA .. "icons\\eui-edit.png", color = GREY,
                    tip = EllesmereUI.L("Rename this backup."), onClick = opts.onRename }, 12)
                PP.Point(pen, "LEFT", nameFs, "RIGHT", 6, 0)
            end

            -- Chips, then the meta text, on one line; a chip past the
            -- room left is cut short.
            local cx = 0
            for _, c in ipairs(chips) do
                local room = textW - cx
                if room < 30 then break end
                local chip, cw = BuildChip(rowFrame, c[1], c[2], room)
                PP.Point(chip, "TOPLEFT", rowFrame, "TOPLEFT", left + cx, -27)
                cx = cx + cw + 5
            end
            if meta and textW - cx > 30 then
                local metaFs = EllesmereUI.MakeFont(rowFrame, 11, nil, 1, 1, 1, 0.4)
                PP.Point(metaFs, "LEFT", rowFrame, "TOPLEFT", left + cx + (cx > 0 and 3 or 0), -27 - CHIP_H / 2)
                PP.Width(metaFs, textW - cx - 3)
                metaFs:SetJustifyH("LEFT")
                metaFs:SetWordWrap(false)
                metaFs:SetText(meta)
            end

            local noteFs = EllesmereUI.MakeFont(rowFrame, 11, nil, 1, 0.82, 0.30, 0.75)
            PP.Point(noteFs, "TOPLEFT", rowFrame, "TOPLEFT", left, -50)
            PP.Point(noteFs, "RIGHT", rowFrame, "RIGHT", textRight, 0)
            noteFs:SetJustifyH("LEFT")
            noteFs:SetWordWrap(false)
            noteFs:SetText(note or "")
        end

        local function CopyIcon(title, str)
            return { icon = MEDIA .. "icons\\eui-copy.png", color = GREY,
                tip = EllesmereUI.L("Copy the backup string, to keep it outside the game."),
                onClick = function() EllesmereUI:ShowCopyPopup(EllesmereUI.L("Backup"), title, str) end }
        end

        local function RenameBackup(entry)
            EllesmereUI:ShowInputPopup({
                title       = EllesmereUI.L("Rename Backup"),
                message     = EllesmereUI.L("Enter a name for this backup. Leave it empty for the automatic name."),
                placeholder = entry.label or ReasonText(entry),
                confirmText = EllesmereUI.L("Rename"),
                cancelText  = EllesmereUI.L("Cancel"),
                onConfirm   = function(newName)
                    newName = newName and strtrim(newName) or ""
                    entry.label = newName ~= "" and EllesmereUI.Utf8Prefix(newName, 60) or nil
                    Refresh()
                end,
            })
        end

        -- Saved size: the string length, in the units of the 1 MB backup limit.
        local function SizeText(entry)
            local len = 0
            if type(entry.parts) == "table" then
                for _, p in ipairs(entry.parts) do len = len + #(p.str or "") end
            else
                len = #(entry.str or "")
            end
            local kb = math.max(1, math.floor(len / 1000 + 0.5))
            if kb >= 1000 then
                return EllesmereUI.Lf("%1$s MB", ("%.1f"):format(len / 1000000))
            end
            return EllesmereUI.Lf("%1$s KB", tostring(kb))
        end

        local function BuildBackupRow(parent, i, entry, totalW)
            -- entry.profile: the profile active when the backup was taken.
            local profileName = entry.profile or "Default"
            local catText, catIcon, catColor = Category(entry)
            local chips = { { catText, catColor } }
            if entry.kind == "account" then
                chips[#chips + 1] = { EllesmereUI.L("Full account"), ACCOUNT_C }
                if (entry.n or 1) > 1 then
                    chips[#chips + 1] = { EllesmereUI.Lf("%1$d profiles", entry.n), GREY }
                end
                chips[#chips + 1] = { EllesmereUI.Lf("Active: %1$s", profileName), GREY }
            elseif entry.parts then
                local names = {}
                for _, p in ipairs(entry.parts) do names[#names + 1] = p.profile end
                chips[#chips + 1] = { EllesmereUI.L("Module"), MODULE_C }
                chips[#chips + 1] = { table.concat(names, ", "), GREY }
            elseif entry.reason == "reset" then
                chips[#chips + 1] = { EllesmereUI.L("Module"), MODULE_C }
                chips[#chips + 1] = { profileName, GREY }
            else
                chips[#chips + 1] = { EllesmereUI.L("Profile"), PROFILE_C }
                chips[#chips + 1] = { profileName, GREY }
            end
            chips[#chips + 1] = { SizeText(entry), GREY }
            -- A renamed backup shows its name; the reason moves into the meta text.
            local title = entry.label or ReasonText(entry)
            local meta = date("%Y-%m-%d %H:%M", entry.t or 0)
            -- (a manual one's reason is its kind chip already).
            if entry.label and entry.reason ~= "manual" then meta = ReasonText(entry) .. ", " .. meta end

            -- An account backup of another version restores only its
            -- profiles: its account stores and migration stamps are that
            -- version's, and a full restore would run the newer migrations
            -- over the current data again.
            -- The version sits beside the date; the Profile only button says why.
            local otherVer = entry.ver and entry.ver ~= EllesmereUI.VERSION
            if otherVer then meta = meta .. ", v" .. tostring(entry.ver) end
            local notes = {}
            if entry.reason == "resetAll" or (entry.reason == "reset" and entry.kind == "account") then
                notes[#notes + 1] = EllesmereUI.L("Character data and game settings are not in the backup.")
            elseif entry.reason == "reset" and PARTIAL_RESET[entry.arg] then
                notes[#notes + 1] = EllesmereUI.L("Account and character parts of this reset are not in the backup.")
            elseif entry.reason == "reset" and GAME_RESET[entry.arg] then
                notes[#notes + 1] = EllesmereUI.L("Game settings are not in the backup.")
            elseif entry.reason == "delete" then
                notes[#notes + 1] = EllesmereUI.L("Spec assignments and sync groups are not in the backup.")
            elseif entry.reason == "sync" then
                notes[#notes + 1] = EllesmereUI.L("A restored profile is not in the sync group.")
            end

            local defs = {}
            if entry.kind == "account" and otherVer then
                defs[1] = { EllesmereUI.L("Profile only"), function() RestoreProfileOnly(entry) end,
                    tip = EllesmereUI.L("Adds a profile from this backup as a new profile."),
                    tipFooter = EllesmereUI.Lf("Account-wide settings can only be restored from a backup of your current version (%1$s).", tostring(EllesmereUI.VERSION)) }
            elseif entry.kind == "account" then
                defs[1] = { EllesmereUI.L("Restore"), menu = {
                    { EllesmereUI.L("Full account"), function() RestoreBackup(entry) end,
                      EllesmereUI.L("Restores the account-wide settings and adds the backup's profiles as new profiles.") },
                    { EllesmereUI.L("Profile only"), function() RestoreProfileOnly(entry) end,
                      EllesmereUI.L("Adds one profile of the backup as a new profile. Your account-wide settings stay.") },
                } }
            else
                defs[1] = { EllesmereUI.L("Restore"), function() RestoreBackup(entry) end }
            end
            local icons = {}
            if not (entry.parts and #entry.parts > 1) then
                icons[#icons + 1] = CopyIcon(title, entry.str)
            end
            icons[#icons + 1] = {
                icon = MEDIA .. (entry.pinned and "icons\\eui-star-filled.png" or "icons\\eui-star.png"),
                w = 14, h = 14, color = entry.pinned and ORANGE or GREY, alpha = entry.pinned and 1 or nil,
                tip = entry.pinned
                    and EllesmereUI.L("Unfavorite: the backup goes back into the list and can be deleted automatically.")
                    or EllesmereUI.L("Favorite: a favorite backup is never deleted automatically."),
                onClick = function() TogglePin(entry) end }
            icons[#icons + 1] = { icon = MEDIA .. "icons\\eui-close.png", color = RED,
                tip = EllesmereUI.L("Delete this backup."), onClick = function() DeleteBackup(entry) end }
            BuildRow(parent, i, totalW, title, chips, meta, table.concat(notes, " "), defs, icons,
                { num = i, cat = { icon = catIcon, color = catColor }, onRename = function() RenameBackup(entry) end })
        end

        -- The profiles of one backup (a sync join, or "Profile only" of an
        -- account backup), each restorable on its own.
        local function BuildPickRows(parent, totalW)
            local entry, payload = pickEntry, pickPayload
            local rows = {}
            if payload then
                for _, n in ipairs(PayloadProfiles(payload)) do
                    rows[#rows + 1] = { name = n, go = function()
                        local pp = EllesmereUI.ProfileBackup_ProfilePayload(payload, n, entry.raw)
                        if pp then OpenImport(pp, n, PoolGen(backupsPage)) end
                    end }
                end
            else
                for _, p in ipairs(entry.parts or {}) do
                    rows[#rows + 1] = { name = p.profile, go = function()
                        Decode(p.str, function(pl, pageGen) OpenImport(pl, p.profile, pageGen) end)
                    end, str = p.str }
                end
            end
            for i, r in ipairs(rows) do
                BuildRow(parent, i, totalW, r.name, nil, entry.label or ReasonText(entry), nil,
                    { { EllesmereUI.L("Restore"), r.go } }, r.str and { CopyIcon(r.name, r.str) } or nil)
            end
            return #rows
        end

        -- keepPick: a refresh from the page itself; opened from outside, it
        -- starts at the list.
        ShowBackupsPage = function(keepPick)
            if not keepPick then pickEntry, pickPayload, listScroll = nil, nil, 0 end
            if PoolManaged(backupsPage) then
                PoolBegin(backupsPage)
            else
                for _, child in ipairs({ backupsPage:GetChildren() }) do
                    child:Hide()
                    child:SetParent(nil)
                end
            end
            if restoreRun and restoreRun.Cancel then restoreRun.Cancel() end
            restoreRun = nil
            -- A picker never outlives its backup.
            if pickEntry and not IndexOf(pickEntry) then pickEntry, pickPayload = nil, nil end

            local PAD = EllesmereUI.CONTENT_PAD
            local totalW = backupsPage:GetWidth() - PAD * 2
            local py = -30

            local BACK_H = 32
            BuildBackButton(backupsPage, PAD, py, 80, BACK_H, function()
                if pickEntry then
                    pickEntry, pickPayload, listScroll = nil, nil, 0
                    ShowBackupsPage(true)
                    return
                end
                backupsPage:Hide()
                mainPage:Show()
            end)

            local titleFs = EllesmereUI.MakeFont(backupsPage, 16, nil, 1, 1, 1, 0.95)
            PP.Point(titleFs, "TOP", backupsPage, "TOP", 0, py - BACK_H / 2 + 8)
            titleFs:SetText(pickEntry and EllesmereUI.L("Choose a Profile") or EllesmereUI.L("Backups"))
            titleFs:SetJustifyH("CENTER")
            -- The description is the title's subtitle: centered just below the
            -- Back button row, the next row as far below as the text is tall.
            py = py - BACK_H - 6

            local descFs = EllesmereUI.MakeFont(backupsPage, 11, nil, 1, 1, 1, 0.45)
            PP.Point(descFs, "TOP", backupsPage, "TOP", 0, py)
            PP.Width(descFs, totalW)
            descFs:SetJustifyH("CENTER")
            descFs:SetWordWrap(true)
            local on = EllesmereUI.ProfileBackup_Enabled()
            if pickEntry then
                descFs:SetText(EllesmereUI.L("Restore adds the chosen profile as a new profile. Your existing profiles are not changed."))
            else
                -- When backups are taken is the status row's tooltip, what
                -- each restore does the Restore menu's.
                descFs:SetText(EllesmereUI.Lf("Your %1$d newest backups are kept, plus up to %2$d favorites. Restoring never overwrites your profiles.",
                    EllesmereUI.ProfileBackup_Keep(), EllesmereUI.PROFILE_BACKUPS_MAX_PINNED))
            end
            py = py - math.ceil(descFs:GetStringHeight()) - 16

            if not pickEntry then
                -- One row, right-aligned: status chip, Open Settings link,
                -- Back up now. The chip's (i) is grey while automatic
                -- backups are off, accent while on; hovering it says what
                -- that state means. Over the 1 MB limit the state reads paused.
                -- Measured when the page opens; a refresh after a list edit
                -- (pin, rename, delete: none changes the size) or Back up now
                -- (which measured itself) reads the last result.
                local size, tooLarge
                if keepPick then
                    size, tooLarge = EllesmereUI.ProfileBackup_LastSize()
                else
                    size, tooLarge = EllesmereUI.ProfileBackup_ProbeSize()
                end
                local paused = on and tooLarge
                local WR, WG, WB = 0.9, 0.3, 0.3   -- the warning red of BuildLinkRow
                local tip = paused
                    and EllesmereUI.L("Account backups are skipped while your settings are over the 1 MB backup limit.")
                    or on and EllesmereUI.L("Backups are taken after an update and before a reset, an import, a profile delete or a sync.")
                    or EllesmereUI.L("No backup after an update or before a reset, import, delete or sync. Back up now still works.")

                local nowBtn = EllesmereUI.BuildPopupButton(backupsPage, 110, BTN_H, EllesmereUI.L("Back up now"), BackUpNow)
                PP.Point(nowBtn, "TOPRIGHT", backupsPage, "TOPRIGHT", -PAD, py)

                -- Open Settings as a text link in the accent color.
                local ar, ag, ab = EllesmereUI.GetAccentColor()
                local link = EllesmereUI.BuildAccentLink(backupsPage, "Open Settings", function()
                    EllesmereUI:NavigateToElementSettings(EllesmereUI.GLOBAL_KEY, "General", "BACKUPS", nil, "Enable Automatic Backups")
                end)
                PP.Point(link, "RIGHT", nowBtn, "LEFT", -14, 0)

                -- Status: (i) and the state as plain text (no box, so it never
                -- reads as a button); the frame is only the hover target.
                local CHIP_PAD = 0
                local chip = CreateFrame("Frame", nil, backupsPage)
                local info = chip:CreateTexture(nil, "ARTWORK")
                PP.Size(info, 14, 14)
                PP.Point(info, "LEFT", chip, "LEFT", CHIP_PAD, 0)
                info:SetTexture(MEDIA .. "icons\\eui-info.png")
                if paused then
                    info:SetVertexColor(WR, WG, WB)
                elseif on then
                    info:SetVertexColor(ar, ag, ab)
                else
                    info:SetVertexColor(0.75, 0.75, 0.75)
                end
                info:SetAlpha(0.85)
                if info.SetSnapToPixelGrid then info:SetSnapToPixelGrid(false); info:SetTexelSnappingBias(0) end
                local statusFs = EllesmereUI.MakeFont(chip, 12, nil, 1, 1, 1, 0.6)
                PP.Point(statusFs, "LEFT", info, "RIGHT", 6, 0)
                local statusW = 0
                if paused then
                    -- "paused" in its own string, at full alpha like the
                    -- warning line (the status text is dimmed).
                    statusFs:SetText(EllesmereUI.L("Automatic backups:"))
                    local pausedFs = EllesmereUI.MakeFont(chip, 12, nil, WR, WG, WB, 1)
                    PP.Point(pausedFs, "LEFT", statusFs, "RIGHT", 4, 0)
                    pausedFs:SetText(EllesmereUI.L("paused"))
                    statusW = 4 + pausedFs:GetStringWidth()
                else
                    statusFs:SetText(on and EllesmereUI.L("Automatic backups: on") or EllesmereUI.L("Automatic backups: off"))
                end
                PP.Size(chip, CHIP_PAD * 2 + 14 + 6 + statusFs:GetStringWidth() + statusW, 24)
                PP.Point(chip, "RIGHT", link, "LEFT", -12, 0)
                chip:EnableMouse(true)
                chip:SetScript("OnEnter", function()
                    info:SetAlpha(1)
                    EllesmereUI.ShowWidgetTooltip(info, tip)
                end)
                chip:SetScript("OnLeave", function()
                    info:SetAlpha(0.85)
                    EllesmereUI.HideWidgetTooltip()
                end)
                py = py - BTN_H - 12

                -- Over the 1 MB limit: account backups are skipped, so Back up
                -- now is off. A red line links the setting that lifts the limit.
                if tooLarge then
                    -- Right-aligned, two whole sentences (each translates on its
                    -- own): the size, then the link to the setting that lifts the
                    -- limit, in the line's own red (full alpha, lighter while
                    -- hovered) with a dashed underline.
                    local warnLink = EllesmereUI.BuildAccentLink(backupsPage, "Turn on Include All Profiles to back up anyway.", function()
                        EllesmereUI:NavigateToElementSettings(EllesmereUI.GLOBAL_KEY, "General", "BACKUPS", nil, "Include All Profiles")
                    end, { size = 11, color = { WR, WG, WB }, restAlpha = 1, hotColor = { 1, 0.5, 0.5 }, dashed = true })
                    PP.Point(warnLink, "TOPRIGHT", backupsPage, "TOPRIGHT", -PAD, py + 6)
                    local warnFs = EllesmereUI.MakeFont(backupsPage, 11, nil, WR, WG, WB, 1)
                    PP.Point(warnFs, "RIGHT", warnLink, "LEFT", -4, 0)
                    -- Rounded up, so a size just over the limit never reads as 1.0
                    local mb = ("%.1f"):format(math.ceil(size / 100000) / 10)
                    warnFs:SetText(EllesmereUI.Lf("Too large to back up (%1$s MB, limit 1 MB).", mb))
                    py = py - 24

                    nowBtn:Disable()
                    nowBtn:SetMotionScriptsWhileDisabled(true)   -- so its tooltip still shows
                    nowBtn:SetAlpha(0.4)
                    nowBtn:SetScript("OnEnter", function(self)
                        EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("Too large to back up. Turn on Include All Profiles to back up anyway."))
                    end)
                    nowBtn:SetScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
                end
            end

            local list = EllesmereUI.ProfileBackup_List()
            local viewH = math.max(ROW_H, backupsPage:GetHeight() + py - PAD)
            local scrollClip = CreateFrame("Frame", nil, backupsPage)
            PP.Size(scrollClip, totalW, viewH)
            PP.Point(scrollClip, "TOPLEFT", backupsPage, "TOPLEFT", PAD, py)
            scrollClip:SetClipsChildren(true)
            local scrollFr = CreateFrame("ScrollFrame", nil, scrollClip)
            scrollFr:SetAllPoints()
            local listFrame = CreateFrame("Frame", nil, scrollFr)
            scrollFr:SetScrollChild(listFrame)

            local count
            if pickEntry then
                count = BuildPickRows(listFrame, totalW)
            else
                count = #list
                for i, entry in ipairs(list) do
                    BuildBackupRow(listFrame, i, entry, totalW)
                end
            end
            local contentH = math.max(count, 1) * ROW_H
            listFrame:SetSize(totalW, contentH)
            EllesmereUI.MakeRoundedCard(listFrame, 0.10, 0.50)
            if count == 0 then
                local emptyFs = EllesmereUI.MakeFont(listFrame, 12, nil, 1, 1, 1, 0.40)
                PP.Point(emptyFs, "CENTER", listFrame, "CENTER", 0, 0)
                emptyFs:SetText(EllesmereUI.L("No backups yet."))
            end
            -- The shared wheel scroll and thin bar (shown only while the list
            -- overflows); listScroll keeps the place for the next build.
            local _, scrollTo = EllesmereUI.AttachSmoothScrollbar(scrollFr, {
                child = listFrame, step = ROW_H, panelWheel = true,
                onScroll = function(v) listScroll = v end,
            })
            scrollTo(math.min(listScroll, math.max(0, contentH - viewH)))

            mainPage:Hide()
            pastePage:Hide()
            importPage:Hide()
            backupsPage:Show()
        end
    end


    -------------------------------------------------------------------
    --  TOP SECTION: Import | Popular Presets | Backups | Compare (4 action cards)
    --  Exporting lives solely in the per-addon "Export Profile" section below -- all modules checked is the full export.
    -------------------------------------------------------------------
    _, h = W:Spacer(parent, y, 10);  y = y - h

    -- Popular Presets: the in-game browser is retired; presets live on the
    -- EllesmereUI website. The card opens the announcement-style popup with
    -- the copyable link (same one the Presets tab shows).
    local actionCards
    local cardSpecs = {
        { icon = MEDIA .. "icons\\import.png",
          title = EllesmereUI.L("Import Profile"), desc = EllesmereUI.L("Import a profile from string."),
          onClick = function() ShowPastePage() end },
        { icon = MEDIA .. "icons\\dark-overlay.png",
          title = EllesmereUI.L("Popular Presets"), desc = EllesmereUI.L("Browse community presets."),
          onClick = function()
              if EllesmereUI.VideoGuides then EllesmereUI.VideoGuides.Show("presets_website") end
          end },
        { icon = MEDIA .. "icons\\eui-history.png",
          title = EllesmereUI.L("Profile Backups"), desc = EllesmereUI.L("Create or restore backups."),
          pulse = true,
          onClick = function() ShowBackupsPage() end },
    }
    -- The presets are the full suite's profiles.
    if IS_STANDALONE then table.remove(cardSpecs, 2) end
    local backupsAt = #cardSpecs
    -- Compare Profiles (EUI_Profiles_Compare.lua): picks the other profile, then
    -- marks differing rows on the real pages. The standalone Friends List has
    -- account-wide settings alone, so nothing to compare.
    if not EllesmereUI._FRIENDS_ONLY then
        cardSpecs[#cardSpecs + 1] = { icon = MEDIA .. "icons\\eui-compare.png",
            title = EllesmereUI.L("Compare & Import"), desc = EllesmereUI.L("Pick settings from another profile."),
            onClick = function()
                local PC = ns._profileCompare
                if PC then PC.OpenPicker() end
            end }
    end
    y, actionCards = EllesmereUI.BuildActionCardRow(parent, y, cardSpecs, { tight = true })
    -- Global Settings > General > BACKUPS' "Go to Backups" lands here: the
    -- Backups card flashes once (one fade of the card's pulse outline).
    local backupsCard = actionCards and actionCards[backupsAt]
    EllesmereUI._ProfilesFlashBackups = function()
        if not (backupsCard and backupsCard.SetPulse and backupsCard:IsVisible()) then return end
        backupsCard:SetPulse(true)
        C_Timer.After(0.9, function() backupsCard:SetPulse(false) end)
    end

    -------------------------------------------------------------------
    --  MIDDLE SECTION: Active Profile | Assign to Spec | Create New
    -------------------------------------------------------------------
    _, h = W:Spacer(parent, y, 14);  y = y - h

    do
        local LABEL_H = 16
        local CTRL_H  = 30
        local PAD_X   = 40
        local PAD_Y   = 20
        local GAP     = 40
        local CHECK_H = 18
        local ROW_H   = PAD_Y + LABEL_H + 4 + CTRL_H + 10 + CHECK_H + 14

        local totalW = parent:GetWidth() - EllesmereUI.CONTENT_PAD * 2
        local innerW = totalW - PAD_X * 2
        local DD_W   = math.floor(innerW * 0.38)
        local BTN_W  = math.floor((innerW - DD_W - GAP * 2) / 2)

        local rowFrame = CreateFrame("Frame", nil, parent)
        PP.Size(rowFrame, totalW, ROW_H)
        PP.Point(rowFrame, "TOPLEFT", parent, "TOPLEFT", EllesmereUI.CONTENT_PAD, y)

        -- Background panel
        local rowBrd = EllesmereUI.MakeRoundedCard(rowFrame, 0.10, 0.50)
        local rowBg = rowBrd.bg

        -- "Active Profile" label
        local profLabel = EllesmereUI.MakeFont(rowFrame, 12, nil, EG.r, EG.g, EG.b, 0.7)
        PP.Point(profLabel, "TOPLEFT", rowFrame, "TOPLEFT", PAD_X, -PAD_Y)
        profLabel:SetText(EllesmereUI.L("Active Profile"))
        profLabel:SetJustifyH("LEFT")

        -- Active Profile dropdown
        local ddBtn, ddLabelFS, ddBg, ddBrd = MakeDropdown(rowFrame, DD_W, CTRL_H, function()
            return EllesmereUI.GetActiveProfileName()
        end)
        EllesmereUI._profileDDBtn = ddBtn
        ddLabel = ddLabelFS
        PP.Point(ddBtn, "TOPLEFT", profLabel, "BOTTOMLEFT", 0, -6)

        -- Profile dropdown menu with inline rename/delete/keybind
        local aS = EllesmereUI.RD_DD_COLOURS
        local menu = MakeDropdownMenu(ddBtn, DD_W)
        local X_SZ = 14
        local menuItems = {}

        local function RebuildProfileMenu()
            for _, itm in ipairs(menuItems) do itm:Hide() end
            local order, profiles = EllesmereUI.GetProfileList()
            local mH = 4
            local idx = 0
            local activeName = EllesmereUI.GetActiveProfileName()
            local specAssigned
            do
                local si = C_SpecializationInfo.GetSpecialization() or 0
                local sid = si and si > 0 and C_SpecializationInfo.GetSpecializationInfo(si) or nil
                if sid then specAssigned = EllesmereUI.GetSpecProfile(sid) end
            end
            for _, name in ipairs(order) do
                if profiles[name] then
                    idx = idx + 1
                    local itm = menuItems[idx]
                    if not itm then
                        itm = CreateFrame("Button", nil, menu)
                        itm:SetHeight(26)
                        itm:SetFrameLevel(menu:GetFrameLevel() + 1)

                        local lbl = itm:CreateFontString(nil, "OVERLAY")
                        lbl:SetFont(FONT, 13, EllesmereUI.GetFontOutlineFlag())
                        lbl:SetPoint("LEFT",  itm, "LEFT",  10, 0)
                        lbl:SetPoint("RIGHT", itm, "RIGHT", -(X_SZ * 3 + 30), 0)
                        lbl:SetJustifyH("LEFT")
                        lbl:SetTextColor(1, 1, 1, EllesmereUI.TEXT_DIM_A)
                        itm._lbl = lbl

                        local hl = itm:CreateTexture(nil, "ARTWORK")
                        hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 1); hl:SetAlpha(0)
                        itm._hl = hl

                        local xBtn = CreateFrame("Button", nil, itm)
                        xBtn:SetSize(X_SZ, X_SZ)
                        xBtn:SetPoint("RIGHT", itm, "RIGHT", -8, 0)
                        xBtn:SetFrameLevel(itm:GetFrameLevel() + 2)
                        local xIcon = xBtn:CreateTexture(nil, "OVERLAY")
                        xIcon:SetAllPoints()
                        if xIcon.SetSnapToPixelGrid then xIcon:SetSnapToPixelGrid(false); xIcon:SetTexelSnappingBias(0) end
                        xIcon:SetTexture(MEDIA .. "icons\\eui-close.png")
                        xBtn:SetAlpha(0.4)
                        itm._xBtn = xBtn

                        local editBtn = CreateFrame("Button", nil, itm)
                        editBtn:SetSize(X_SZ, X_SZ)
                        editBtn:SetPoint("RIGHT", xBtn, "LEFT", -4, 0)
                        editBtn:SetFrameLevel(itm:GetFrameLevel() + 2)
                        local editIcon = editBtn:CreateTexture(nil, "OVERLAY")
                        editIcon:SetAllPoints()
                        if editIcon.SetSnapToPixelGrid then editIcon:SetSnapToPixelGrid(false); editIcon:SetTexelSnappingBias(0) end
                        editIcon:SetTexture(MEDIA .. "icons\\eui-edit.png")
                        editBtn:SetAlpha(0.4)
                        itm._editBtn = editBtn

                        local kbBtnI = CreateFrame("Button", nil, itm)
                        kbBtnI:SetSize(X_SZ, X_SZ)
                        kbBtnI:SetPoint("RIGHT", editBtn, "LEFT", -4, 0)
                        kbBtnI:SetFrameLevel(itm:GetFrameLevel() + 2)
                        local kbIconI = kbBtnI:CreateTexture(nil, "OVERLAY")
                        kbIconI:SetAllPoints()
                        if kbIconI.SetSnapToPixelGrid then kbIconI:SetSnapToPixelGrid(false); kbIconI:SetTexelSnappingBias(0) end
                        kbIconI:SetTexture(MEDIA .. "icons\\eui-keybind-2.png")
                        kbBtnI:SetAlpha(0.4)
                        itm._kbBtn = kbBtnI

                        local function IsOverInlineBtn()
                            return xBtn:IsMouseOver() or editBtn:IsMouseOver() or kbBtnI:IsMouseOver()
                        end

                        local function SetAllInlineAlpha(a)
                            xBtn:SetAlpha(a); editBtn:SetAlpha(a); kbBtnI:SetAlpha(a)
                        end

                        itm:SetScript("OnEnter", function()
                            lbl:SetTextColor(1, 1, 1, 1)
                            hl:SetAlpha(EllesmereUI.DD_ITEM_HL_A)
                            SetAllInlineAlpha(0.8)
                        end)
                        itm:SetScript("OnLeave", function()
                            if IsOverInlineBtn() then return end
                            lbl:SetTextColor(1, 1, 1, EllesmereUI.TEXT_DIM_A)
                            hl:SetAlpha(itm._isSel and EllesmereUI.DD_ITEM_SEL_A or 0)
                            SetAllInlineAlpha(0.4)
                        end)

                        local function InlineBtnEnter(self)
                            lbl:SetTextColor(1, 1, 1, 1)
                            hl:SetAlpha(EllesmereUI.DD_ITEM_HL_A)
                            SetAllInlineAlpha(0.8)
                            self:SetAlpha(1)
                        end
                        local function InlineBtnLeave(hoveredSelf)
                            if itm:IsMouseOver() or IsOverInlineBtn() then
                                hoveredSelf:SetAlpha(0.8)
                                return
                            end
                            lbl:SetTextColor(1, 1, 1, EllesmereUI.TEXT_DIM_A)
                            hl:SetAlpha(itm._isSel and EllesmereUI.DD_ITEM_SEL_A or 0)
                            SetAllInlineAlpha(0.4)
                        end

                        xBtn:SetScript("OnEnter", function(self)
                            InlineBtnEnter(self)
                            EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("Delete"))
                        end)
                        xBtn:SetScript("OnLeave", function(self)
                            InlineBtnLeave(self)
                            EllesmereUI.HideWidgetTooltip()
                        end)
                        editBtn:SetScript("OnEnter", function(self)
                            InlineBtnEnter(self)
                            EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("Rename"))
                        end)
                        editBtn:SetScript("OnLeave", function(self)
                            InlineBtnLeave(self)
                            EllesmereUI.HideWidgetTooltip()
                        end)
                        kbBtnI:SetScript("OnEnter", function(self)
                            InlineBtnEnter(self)
                            EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L("Keybind"))
                        end)
                        kbBtnI:SetScript("OnLeave", function(self)
                            InlineBtnLeave(self)
                            EllesmereUI.HideWidgetTooltip()
                        end)
                        menuItems[idx] = itm
                    end

                    itm:SetPoint("TOPLEFT",  menu, "TOPLEFT",  1, -mH)
                    itm:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -1, -mH)
                    itm._lbl:SetText(name)
                    itm._isSel = (name == activeName)
                    itm._hl:SetAlpha(itm._isSel and 0.04 or 0)

                    local capName = name
                    local specLocked = specAssigned and specAssigned ~= capName

                    if specLocked then
                        itm._lbl:SetTextColor(1, 1, 1, 0.25)
                        itm._xBtn:Hide()
                        itm._editBtn:Hide()
                        itm._kbBtn:Hide()
                        itm:SetScript("OnClick", nil)
                        itm:SetScript("OnEnter", function()
                            EllesmereUI.ShowWidgetTooltip(itm, EllesmereUI.L("Your current spec has an assigned profile so you cannot switch to another. Please unassign to switch."))
                        end)
                        itm:SetScript("OnLeave", function()
                            EllesmereUI.HideWidgetTooltip()
                        end)
                    else
                        local iLbl, iHl, iXBtn, iEditBtn, iKbBtnL = itm._lbl, itm._hl, itm._xBtn, itm._editBtn, itm._kbBtn
                        iLbl:SetTextColor(1, 1, 1, EllesmereUI.TEXT_DIM_A)
                        iEditBtn:Show()
                        iKbBtnL:Show()
                        if capName == activeName then
                            iXBtn:Hide()
                            iEditBtn:ClearAllPoints()
                            iEditBtn:SetPoint("RIGHT", itm, "RIGHT", -8, 0)
                        else
                            iXBtn:Show()
                            iEditBtn:ClearAllPoints()
                            iEditBtn:SetPoint("RIGHT", iXBtn, "LEFT", -4, 0)
                        end
                        local function IsOverInline()
                            return iXBtn:IsMouseOver() or iEditBtn:IsMouseOver() or iKbBtnL:IsMouseOver()
                        end
                        local function SetAllAlpha(a)
                            iXBtn:SetAlpha(a); iEditBtn:SetAlpha(a); iKbBtnL:SetAlpha(a)
                        end
                        itm:SetScript("OnEnter", function()
                            iLbl:SetTextColor(1, 1, 1, 1)
                            iHl:SetAlpha(EllesmereUI.DD_ITEM_HL_A)
                            SetAllAlpha(0.8)
                        end)
                        itm:SetScript("OnLeave", function()
                            if IsOverInline() then return end
                            iLbl:SetTextColor(1, 1, 1, EllesmereUI.TEXT_DIM_A)
                            iHl:SetAlpha(itm._isSel and EllesmereUI.DD_ITEM_SEL_A or 0)
                            SetAllAlpha(0.4)
                        end)
                        itm:SetScript("OnClick", function()
                            if capName == activeName then return end
                            menu:Hide()
                            local _, profs = EllesmereUI.GetProfileList()
                            local fontWillChange = EllesmereUI.ProfileChangesFont(profs and profs[capName])
                            local skinsWillChange = EllesmereUI.ProfileChangesWindowSkins(profs and profs[capName])
                            local styleWillChange = EllesmereUI.ProfileChangesStyle(profs and profs[capName])
                            EllesmereUI.SwitchProfile(capName)
                            ddLabel:SetText(EllesmereUI.GetActiveProfileName())
                            -- true = budgeted: manual swap site,
                            -- watchdog-sliced module refresh.
                            EllesmereUI.RefreshAllAddons(true)
                            if fontWillChange or skinsWillChange or styleWillChange then
                                EllesmereUI:ShowConfirmPopup({
                                    title       = EllesmereUI.L("Reload Required"),
                                    message     = fontWillChange
                                        and EllesmereUI.L("Font changed. A UI reload is needed to apply the new font.")
                                        or skinsWillChange
                                        and EllesmereUI.L("Window skins changed for this profile. A UI reload is needed to apply them.")
                                        or EllesmereUI.L("Style changed for this profile. A UI reload is needed to apply it."),
                                    confirmText = EllesmereUI.L("Reload Now"),
                                    cancelText  = EllesmereUI.L("Later"),
                                    reload      = true,
                                })
                            else
                                -- Invalidate cached pages so per-profile lists (e.g. the CDM bar dropdown) rebuild: a live swap only
                                -- re-points db.profile, so cached pages would show the old profile until reload.
                                EllesmereUI:InvalidatePageCache()
                                EllesmereUI:RefreshPage(true)
                            end
                        end)
                        iXBtn:SetScript("OnClick", function()
                            if capName == activeName then return end
                            menu:Hide()
                            EllesmereUI:ShowConfirmPopup({
                                title       = EllesmereUI.L("Delete Profile"),
                                message     = EllesmereUI.Lf("Delete \"%1$s\"?", capName),
                                confirmText = EllesmereUI.L("Delete"),
                                cancelText  = EllesmereUI.L("Cancel"),
                                onConfirm   = function()
                                    -- Its profile key or a spec change can make it the active profile while this popup is open.
                                    if capName == EllesmereUI.GetActiveProfileName() then return end
                                    EllesmereUI.ProfileBackup_Take("delete", nil, "profile", capName)
                                    EllesmereUI.DeleteProfile(capName)
                                    ddLabel:SetText(EllesmereUI.GetActiveProfileName())
                                    EllesmereUI:InvalidatePageCache()
                                    EllesmereUI:RefreshPage(true)
                                end,
                            })
                        end)
                        iEditBtn:SetScript("OnClick", function()
                            menu:Hide()
                            EllesmereUI:ShowInputPopup({
                                title       = EllesmereUI.L("Rename Profile"),
                                message     = EllesmereUI.Lf("Enter a new name for \"%1$s\":", capName),
                                placeholder = capName,
                                confirmText = EllesmereUI.L("Rename"),
                                cancelText  = EllesmereUI.L("Cancel"),
                                onConfirm   = function(newName)
                                    newName = newName and strtrim(newName) or ""
                                    if newName == "" or newName == capName then return end
                                    if newName == "Default" then
                                        print(EllesmereUI.L("|cffff6060[EllesmereUI]|r Cannot rename to \"Default\"."))
                                        return
                                    end
                                    local _, profs = EllesmereUI.GetProfileList()
                                    if profs and profs[newName] then
                                        print(EllesmereUI.Lf("|cffff6060[EllesmereUI]|r A profile named \"%1$s\" already exists.", newName))
                                        return
                                    end
                                    EllesmereUI.RenameProfile(capName, newName)
                                    ddLabel:SetText(EllesmereUI.GetActiveProfileName())
                                    EllesmereUI:InvalidatePageCache()
                                    EllesmereUI:RefreshPage(true)
                                end,
                            })
                        end)
                        iKbBtnL:SetScript("OnClick", function()
                            menu:Hide()
                            ShowProfileKeybindPopup(capName)
                        end)
                    end

                    itm:Show()
                    mH = mH + 26
                end
            end
            menu:SetHeight(mH + 4)
        end

        local function ActiveApplyNormal()
            ddLabelFS:SetTextColor(aS[17], aS[18], aS[19], aS[20])
            ddBrd:SetColor(aS[9], aS[10], aS[11], aS[12])
            ddBg:SetColorTexture(aS[1], aS[2], aS[3], aS[4])
        end
        local function ActiveApplyHover()
            ddLabelFS:SetTextColor(aS[21], aS[22], aS[23], aS[24])
            ddBrd:SetColor(aS[13], aS[14], aS[15], aS[16])
            ddBg:SetColorTexture(aS[5], aS[6], aS[7], aS[8])
        end

        ddBtn:SetScript("OnClick", function()
            if menu:IsShown() then menu:Hide()
            else RebuildProfileMenu(); menu:Show() end
        end)
        ddBtn:SetScript("OnEnter", function() ActiveApplyHover() end)
        ddBtn:SetScript("OnLeave", function()
            if not menu:IsShown() then ActiveApplyNormal() end
        end)
        menu:HookScript("OnShow", function()
            ActiveApplyHover()
        end)
        menu:SetScript("OnHide", function(self)
            self:SetScript("OnUpdate", nil)
            if ddBtn:IsMouseOver() then ActiveApplyHover()
            else ActiveApplyNormal() end
        end)

        -- "Assign to Spec" label ("Assign to Class" on WoW Forever, which has no
        -- specs: the popup lists one row per class there)
        local specLabel = EllesmereUI.MakeFont(rowFrame, 12, nil, 1, 1, 1, 0.45)
        PP.Point(specLabel, "LEFT", profLabel, "LEFT", DD_W + GAP, 0)
        specLabel:SetText(EllesmereUI.IS_FOREVER and EllesmereUI.L("Assign to Class") or EllesmereUI.L("Assign to Spec"))
        specLabel:SetJustifyH("LEFT")

        -- Assign to Spec (Class) button
        local assignBtn = CreateFrame("Button", nil, rowFrame)
        PP.Size(assignBtn, BTN_W, CTRL_H)
        PP.Point(assignBtn, "TOPLEFT", specLabel, "BOTTOMLEFT", 0, -6)
        assignBtn:SetFrameLevel(rowFrame:GetFrameLevel() + 2)
        EllesmereUI.MakeStyledButton(assignBtn, EllesmereUI.IS_FOREVER and "Assign to Class" or "Assign to Spec", 11, PROF_BTN_COLOURS, function()
            local db = EllesmereUIDB or {}
            if not db.specProfiles then db.specProfiles = {} end
            local tempDB = { _profileSpecs = {} }
            local order, profiles = EllesmereUI.GetProfileList()
            for _, pName in ipairs(order) do tempDB._profileSpecs[pName] = {} end
            for specID, pName in pairs(db.specProfiles) do
                if tempDB._profileSpecs[pName] then
                    tempDB._profileSpecs[pName][specID] = true
                end
            end
            local curActiveName = EllesmereUI.GetActiveProfileName()
            EllesmereUI:ShowSpecAssignPopup({
                db = tempDB,
                dbKey = "_profileSpecs",
                presetKey = curActiveName,
                allPresetKeys = function()
                    local list = {}
                    for _, n in ipairs(order) do
                        if profiles[n] then list[#list + 1] = { key = n, name = n } end
                    end
                    return list
                end,
                onDone = function()
                    db.specProfiles = {}
                    for pName, specSet in pairs(tempDB._profileSpecs) do
                        for specID in pairs(specSet) do
                            db.specProfiles[specID] = pName
                        end
                    end
                    EllesmereUI:RefreshPage()
                end,
            })
        end)

        -- What a spec (class) with no assigned profile does: the answer to the
        -- one-time question of the spec handler (EllesmereUI_Profiles.lua). No
        -- RegisterWidgetRefresh here: this page counts on RefreshPage building it
        -- again, so the box re-reads its value as it shows.
        do
            local backBtn = CreateFrame("Button", nil, rowFrame)
            PP.Size(backBtn, BTN_W * 2 + GAP, CHECK_H)
            PP.Point(backBtn, "TOPLEFT", assignBtn, "BOTTOMLEFT", 0, -10)
            backBtn:SetFrameLevel(rowFrame:GetFrameLevel() + 2)
            backBtn._labelText = "Go Back to Last Unassigned Profile"
            local box, _, _, paintBox = EllesmereUI.BuildCheckboxControl(backBtn, rowFrame:GetFrameLevel() + 3)
            PP.Point(box, "LEFT", backBtn, "LEFT", 0, 0)
            local backLbl = EllesmereUI.MakeFont(backBtn, 12, nil, 1, 1, 1, 0.6)
            PP.Point(backLbl, "LEFT", box, "RIGHT", 8, 0)
            PP.Point(backLbl, "RIGHT", backBtn, "RIGHT", 0, 0)
            backLbl:SetJustifyH("LEFT")
            backLbl:SetWordWrap(false)
            backLbl:SetText(EllesmereUI.L("Go Back to Last Unassigned Profile"))

            local function GetBack() return EllesmereUIDB.unassignedSpecRule == "back" end
            local function SetBack(v) EllesmereUIDB.unassignedSpecRule = v and "back" or "stay" end
            local function Paint(hover) paintBox(GetBack(), hover) end
            Paint()
            backBtn:SetScript("OnShow", function() Paint() end)
            backBtn:SetScript("OnClick", function()
                local u = EllesmereUI._UndoBegin(backBtn, GetBack, SetBack, "toggle")
                SetBack(not GetBack())
                if u then EllesmereUI._UndoEnd(u) end
                Paint(true)
            end)
            backBtn:SetScript("OnEnter", function()
                Paint(true)
                backLbl:SetTextColor(1, 1, 1, 0.9)
                EllesmereUI.ShowWidgetTooltip(backBtn, EllesmereUI.IS_FOREVER
                    and EllesmereUI.L("At login, a class with no assigned profile goes back to the last profile you used that is assigned to no class.")
                    or EllesmereUI.L("After a spec change or a login, a spec with no assigned profile goes back to the last profile you used that is assigned to no spec."))
            end)
            backBtn:SetScript("OnLeave", function()
                Paint()
                backLbl:SetTextColor(1, 1, 1, 0.6)
                EllesmereUI.HideWidgetTooltip()
            end)
        end

        -- "New Profile" label
        local newLabel = EllesmereUI.MakeFont(rowFrame, 12, nil, 1, 1, 1, 0.45)
        PP.Point(newLabel, "LEFT", specLabel, "LEFT", BTN_W + GAP, 0)
        newLabel:SetText(EllesmereUI.L("New Profile"))
        newLabel:SetJustifyH("LEFT")

        -- "Create New": copy the current profile or run the setup wizard
        -- (ShowNewProfilePopup); without the wizard it copies, as it reads.
        local copyBtn = CreateFrame("Button", nil, rowFrame)
        PP.Size(copyBtn, BTN_W, CTRL_H)
        PP.Point(copyBtn, "TOPLEFT", newLabel, "BOTTOMLEFT", 0, -6)
        copyBtn:SetFrameLevel(rowFrame:GetFrameLevel() + 2)
        EllesmereUI.MakeStyledButton(copyBtn, NewProfileWizard() and "Create New" or "Create New (Copy)", 11,
            PROF_BTN_COLOURS, function() ShowNewProfilePopup() end)

        y = y - ROW_H
    end

    -------------------------------------------------------------------
    --  PER-ADDON EXPORT
    -------------------------------------------------------------------
    _, h = W:Spacer(parent, y, 18);  y = y - h

    if not EllesmereUI._Offers("export") then
        -- This module keeps its settings for the whole account.
        y = EllesmereUI.BuildLinkRow(parent, y, "This addon's settings are account-wide: Full Export carries them.",
            "_EUIProfiles", "Full Export")
    else
        local ADDON_DB_MAP_LOCAL = OwnRows(EllesmereUI.VisibleProfileAddons(EllesmereUI._ADDON_DB_MAP))
        local PAD        = EllesmereUI.CONTENT_PAD
        local totalW     = parent:GetWidth() - PAD * 2
        local HDR_H      = 72
        local COL_HDR_H  = 28
        -- Single footer row: count + "Include layout" + "Include Global Settings" side by side, Export button on the right.
        local FOOTER_H   = 50

        -- Short descriptions per addon folder
        local ADDON_DESCS = {
            EllesmereUIActionBars        = "Modern action bars built for performance and clarity.",
            EllesmereUINameplates        = "Clean, lightweight nameplates with endless customization.",
            EllesmereUIUnitFrames        = "Simple unit frames with a modern visual style.",
            EllesmereUICooldownManager   = "A CDM replacement focused on performance, customizations and alerts.",
            EllesmereUIResourceBars      = "Custom Resource Bars with thresholds, hash lines and more.",
            EllesmereUIRaidFrames        = "Incredibly light performance, modern raid and party frames with endless flexibility.",
            EllesmereUIAuraBuffReminders = "Simple raid buff, auras, consumables and talent reminders.",
            EllesmereUIQoL               = "Lightweight quality of life tools and enhancements.",
            EllesmereUIDragonRiding      = SKINS_ROW_DESC,
            EllesmereUIBlizzardSkin       = "Clean and beautiful visual refreshes for Blizzard UI elements.",
            EllesmereUIMythicTimer       = "Mythic+ timer, targeted spell bars, and standalone cast bars.",
            EllesmereUIQuestTracker      = "A clean, updated reskin of Blizzard's Quest Tracker.",
            EllesmereUIMinimap           = "A new age minimap with clean styling and square layout options.",
            EllesmereUIDamageMeters      = "Lightweight damage meters with simple but powerful customization.",
            EllesmereUIChat              = "Modern chat enhancements with useful utilities.",
            EllesmereUIBags              = "A beautiful visual refresh of Blizzard Bags with intuitive organization.",
            EllesmereUIQuickdraw         = "Hold a key to open a menu of actions; point or scroll to choose, release to fire.",
        }

        local SCROLL_MAX_H = 263
        local contentH = #ADDON_DB_MAP_LOCAL * ROW_H_A
        local scrollH = math.min(contentH, SCROLL_MAX_H)
        local SECTION_H = HDR_H + COL_HDR_H + scrollH + 8 + FOOTER_H

        -- Non-interactive panel behind the whole section.
        local sectionBg = CreateFrame("Frame", nil, parent)
        sectionBg:SetFrameLevel(parent:GetFrameLevel())
        PP.Size(sectionBg, totalW, SECTION_H)
        PP.Point(sectionBg, "TOPLEFT", parent, "TOPLEFT", PAD, y)
        sectionBg:EnableMouse(false)
        local sBg = EllesmereUI.MakeRoundedCard(sectionBg, 0.10, 0.50).bg

        local hdrFrame = CreateFrame("Frame", nil, parent)
        PP.Size(hdrFrame, totalW, HDR_H)
        PP.Point(hdrFrame, "TOPLEFT", parent, "TOPLEFT", PAD, y)

        local hdrTitle = EllesmereUI.MakeFont(hdrFrame, 14, nil, 1, 1, 1, 0.9)
        PP.Point(hdrTitle, "TOPLEFT", hdrFrame, "TOPLEFT", SIDE_PAD, -20)
        hdrTitle:SetText(EllesmereUI.L("Export Profile"))
        hdrTitle:SetJustifyH("LEFT")

        local hdrDesc = EllesmereUI.MakeFont(hdrFrame, 11, nil, 1, 1, 1, 0.35)
        PP.Point(hdrDesc, "TOPLEFT", hdrTitle, "BOTTOMLEFT", 0, -9)
        PP.Point(hdrDesc, "RIGHT", hdrFrame, "RIGHT", -(160 + SIDE_PAD), 0)
        hdrDesc:SetText(IS_STANDALONE and EllesmereUI.L("Copy your active profile as a string, to share it or keep it safe.")
            or EllesmereUI.L("Choose which addons to include in your exported profile. Check everything for a full profile export."))
        hdrDesc:SetJustifyH("LEFT")
        hdrDesc:SetWordWrap(true)

        local hdrDiv = hdrFrame:CreateTexture(nil, "ARTWORK")
        hdrDiv:SetColorTexture(1, 1, 1, 0.10)
        hdrDiv:SetHeight(1)
        PP.Point(hdrDiv, "BOTTOMLEFT", hdrFrame, "BOTTOMLEFT", SIDE_PAD, 0)
        PP.Point(hdrDiv, "BOTTOMRIGHT", hdrFrame, "BOTTOMRIGHT", -SIDE_PAD, 0)
        if hdrDiv.SetSnapToPixelGrid then hdrDiv:SetSnapToPixelGrid(false); hdrDiv:SetTexelSnappingBias(0) end

        -- Build addon item list
        local selectedAddons = {}
        local includeLayoutExport = true     -- "Unlock Mode Layout" include (default on)
        local includeGlobalsExport = true    -- "Global Settings" include (default on)
        -- "Overrides" include: nil = AUTO -- ON when every loaded module is checked, OFF for subsets, until the user toggles it in the
        -- Include dropdown. Resolved via EffectiveIncludeOverrides (footer block).
        local includeOverridesExport = nil
        local EffectiveIncludeOverrides
        -- "Window & Tooltip Skins": the Blizz UI Enhanced account-global bundle (Window Skins + Tooltips, Menus & Popups). Default OFF --
        -- an importer who opts in gets them across ALL of their profiles.
        local includeWindowSkinsExport = false
        local addonItems = {}
        local addonVisuals = {}
        local footerCountFs
        -- Module connectivity from the LIVE active-profile layout (LOCAL folders, matching selectedAddons' keyspace). Drives the hard-couple + affordance.
        local exportComponents = EllesmereUI.BuildModuleComponents({
            anchors     = EllesmereUIDB and EllesmereUIDB.unlockAnchors,
            widthMatch  = EllesmereUIDB and EllesmereUIDB.unlockWidthMatch,
            heightMatch = EllesmereUIDB and EllesmereUIDB.unlockHeightMatch,
        })
        local FOLDER_DISPLAY = {}
        for _, e in ipairs(ADDON_DB_MAP_LOCAL) do FOLDER_DISPLAY[e.folder] = e.display end

        for _, entry in ipairs(ADDON_DB_MAP_LOCAL) do
            local loaded = EllesmereUI.IsModuleAddonLoaded(entry.folder)
            local folder = entry.folder
            addonItems[#addonItems + 1] = {
                folder  = folder,
                display = entry.display,
                desc    = ADDON_DESCS[folder] or "",
                loaded  = loaded,
                getVal  = function() return selectedAddons[folder] or false end,
                -- Hard-couple: (un)checking a module sets its whole connected component, gated to loaded (exportable) members.
                setVal  = function(v)
                    -- Layout OFF: relationships aren't exported, so skip the hard-couple and let each linked module be picked alone.
                    local members = includeLayoutExport and exportComponents and exportComponents[folder]
                    if members then
                        for f in pairs(members) do
                            if EllesmereUI.IsModuleAddonLoaded(f) then selectedAddons[f] = v or nil end
                        end
                    else
                        selectedAddons[folder] = v or nil
                    end
                end,
            }
            if loaded then selectedAddons[folder] = true end
        end

        local function RefreshFooterCount()
            if not footerCountFs then return end
            local count = 0
            for _ in pairs(selectedAddons) do count = count + 1 end
            footerCountFs:SetText(EllesmereUI.Lf("Export will include %1$s of %2$s addons.", count, #addonItems))
        end

        local _refreshSelAllColor
        local function RefreshAllAddonVisuals()
            for _, fn in ipairs(addonVisuals) do fn() end
            RefreshFooterCount()
            if _refreshSelAllColor then _refreshSelAllColor() end
        end

        do
            local LINK_GAP = 12
            local selAllBtn = CreateFrame("Button", nil, hdrFrame)
            selAllBtn:SetFrameLevel(hdrFrame:GetFrameLevel() + 2)
            local selAllLbl = selAllBtn:CreateFontString(nil, "OVERLAY")
            selAllLbl:SetFont(FONT, 12, EllesmereUI.GetFontOutlineFlag())
            selAllLbl:SetText(EllesmereUI.L("Select All"))
            selAllLbl:SetTextColor(1, 1, 1, 0.40)
            selAllLbl:SetPoint("CENTER")
            selAllBtn:SetSize(selAllLbl:GetStringWidth() + 4, 18)
            selAllBtn:SetPoint("RIGHT", hdrFrame, "RIGHT", -(STATUS_W + LINK_GAP + SIDE_PAD), 0)
            selAllBtn:SetPoint("TOP", hdrDesc, "TOP", 0, 0)

            local function AllSelected()
                for _, item in ipairs(addonItems) do
                    if item.loaded and not item.getVal() then return false end
                end
                return true
            end

            local function RefreshSelAllColor()
                if AllSelected() then
                    selAllLbl:SetTextColor(EG.r, EG.g, EG.b, 0.7)
                else
                    selAllLbl:SetTextColor(1, 1, 1, 0.40)
                end
            end

            _refreshSelAllColor = RefreshSelAllColor
            RefreshSelAllColor()

            selAllBtn:SetScript("OnEnter", function()
                if AllSelected() then
                    selAllLbl:SetTextColor(EG.r, EG.g, EG.b, 1)
                else
                    selAllLbl:SetTextColor(1, 1, 1, 0.80)
                end
            end)
            selAllBtn:SetScript("OnLeave", function() RefreshSelAllColor() end)
            selAllBtn:SetScript("OnClick", function()
                for _, item in ipairs(addonItems) do
                    if item.loaded then item.setVal(true) end
                end
                RefreshAllAddonVisuals()
            end)

            local linkDiv = hdrFrame:CreateTexture(nil, "OVERLAY", nil, 7)
            linkDiv:SetColorTexture(1, 1, 1, 0.15)
            if linkDiv.SetSnapToPixelGrid then linkDiv:SetSnapToPixelGrid(false); linkDiv:SetTexelSnappingBias(0) end
            PP.Point(linkDiv, "LEFT", selAllBtn, "RIGHT", LINK_GAP / 2, 0)
            linkDiv:SetWidth(1)
            linkDiv:SetHeight(10)

            local deselBtn = CreateFrame("Button", nil, hdrFrame)
            deselBtn:SetFrameLevel(hdrFrame:GetFrameLevel() + 2)
            local deselLbl = deselBtn:CreateFontString(nil, "OVERLAY")
            deselLbl:SetFont(FONT, 12, EllesmereUI.GetFontOutlineFlag())
            deselLbl:SetText(EllesmereUI.L("Deselect All"))
            deselLbl:SetTextColor(1, 1, 1, 0.40)
            deselLbl:SetPoint("CENTER")
            deselBtn:SetSize(deselLbl:GetStringWidth() + 4, 18)
            PP.Point(deselBtn, "LEFT", selAllBtn, "RIGHT", LINK_GAP, 0)
            deselBtn:SetScript("OnEnter", function() deselLbl:SetTextColor(1, 1, 1, 0.80) end)
            deselBtn:SetScript("OnLeave", function() deselLbl:SetTextColor(1, 1, 1, 0.40) end)
            deselBtn:SetScript("OnClick", function()
                for _, item in ipairs(addonItems) do
                    item.setVal(false)
                end
                RefreshAllAddonVisuals()
            end)
        end

        y = y - HDR_H

        local colHdrFrame = CreateFrame("Frame", nil, parent)
        PP.Size(colHdrFrame, totalW, COL_HDR_H)
        PP.Point(colHdrFrame, "TOPLEFT", parent, "TOPLEFT", PAD, y)

        local colAddon = EllesmereUI.MakeFont(colHdrFrame, 11, nil, 1, 1, 1, 0.40)
        PP.Point(colAddon, "LEFT", colHdrFrame, "LEFT", SIDE_PAD, 0)
        colAddon:SetText(EllesmereUI.L("Addon"))
        colAddon:SetJustifyH("LEFT")

        local colStatus = EllesmereUI.MakeFont(colHdrFrame, 11, nil, 1, 1, 1, 0.40)
        PP.Point(colStatus, "RIGHT", colHdrFrame, "RIGHT", -SIDE_PAD, 0)
        colStatus:SetText(EllesmereUI.L("Status"))
        colStatus:SetJustifyH("RIGHT")

        local colInclude = EllesmereUI.MakeFont(colHdrFrame, 11, nil, 1, 1, 1, 0.40)
        PP.Point(colInclude, "CENTER", colHdrFrame, "RIGHT", INCLUDE_CENTER_X, 0)
        colInclude:SetText(EllesmereUI.L("Include"))
        colInclude:SetJustifyH("CENTER")

        y = y - COL_HDR_H

        -- Scrollable addon list (max 300px)
        local scrollClip = CreateFrame("Frame", nil, parent)
        PP.Size(scrollClip, totalW, scrollH)
        PP.Point(scrollClip, "TOPLEFT", parent, "TOPLEFT", PAD, y)
        scrollClip:SetClipsChildren(true)

        local scrollFrame = CreateFrame("ScrollFrame", nil, scrollClip)
        scrollFrame:SetAllPoints()

        local scrollChild = CreateFrame("Frame", nil, scrollFrame)
        scrollChild:SetSize(totalW, contentH)
        scrollFrame:SetScrollChild(scrollChild)

        -- Mouse wheel scrolling
        local scrollOffset = 0
        scrollClip:EnableMouseWheel(true)
        scrollClip:SetScript("OnMouseWheel", function(_, delta)
            if EllesmereUI._ShiftWheelScale(delta) then return end
            local maxScroll = math.max(0, contentH - scrollH)
            scrollOffset = math.max(0, math.min(maxScroll, scrollOffset - delta * ROW_H_A))
            scrollFrame:SetVerticalScroll(scrollOffset)
        end)

        -- Addon rows (parented to scrollChild)
        for i, item in ipairs(addonItems) do
            BuildAddonListRow(scrollChild, i, item, totalW, {
                active = item.loaded,
                inactiveText = EllesmereUI.L("Not Loaded"), inactiveColor = { 1, 1, 1, 0.25 },
                visuals = addonVisuals,
                -- Hard-couple co-toggles a whole component, so repaint EVERY row -- siblings lighting up is the "linked" affordance.
                onToggle = function() RefreshAllAddonVisuals() end,
                linked = function()
                    return includeLayoutExport and exportComponents and exportComponents[item.folder], item.folder, FOLDER_DISPLAY
                end,
                linkedTip = function(list)
                    return EllesmereUI.Lf("Linked by Anchor/Width/Height Matching to: %1$s. These export together.", list)
                end,
                blockedTip = EllesmereUI.L("Addon not loaded"),
            })
        end

        y = y - scrollH

        -- Footer (inside the background panel)
        y = y - 8

        local footerFrame = CreateFrame("Frame", nil, parent)
        PP.Size(footerFrame, totalW, FOOTER_H)
        PP.Point(footerFrame, "TOPLEFT", parent, "TOPLEFT", PAD, y)

        local footerDiv = footerFrame:CreateTexture(nil, "ARTWORK")
        footerDiv:SetColorTexture(1, 1, 1, 0.10)
        footerDiv:SetHeight(1)
        PP.Point(footerDiv, "TOPLEFT", footerFrame, "TOPLEFT", SIDE_PAD, 0)
        PP.Point(footerDiv, "TOPRIGHT", footerFrame, "TOPRIGHT", -SIDE_PAD, 0)
        if footerDiv.SetSnapToPixelGrid then footerDiv:SetSnapToPixelGrid(false); footerDiv:SetTexelSnappingBias(0) end

        footerCountFs = EllesmereUI.MakeFont(footerFrame, 12, nil, 1, 1, 1, 0.40)
        -- Selection count, top-left of the footer. The Include dropdown and Export Profile button sit right-aligned on the same row.
        PP.Point(footerCountFs, "TOPLEFT", footerFrame, "TOPLEFT", SIDE_PAD, -16)
        footerCountFs:SetJustifyH("LEFT")
        RefreshFooterCount()

        local EXPORT_BTN_W = 180
        local EXPORT_BTN_H = 30
        local exportSelBtn = CreateFrame("Button", nil, footerFrame)
        PP.Size(exportSelBtn, EXPORT_BTN_W, EXPORT_BTN_H)
        PP.Point(exportSelBtn, "RIGHT", footerFrame, "RIGHT", -SIDE_PAD, 0)
        exportSelBtn:SetFrameLevel(footerFrame:GetFrameLevel() + 2)

        -- Styled to match the Done button: green border + text, dark bg, fade hover
        local DB = EllesmereUI.DARK_BG
        local eaBg = EllesmereUI.SolidTex(exportSelBtn, "BACKGROUND", DB.r, DB.g, DB.b, 0.92)
        eaBg:SetAllPoints()
        local eaBrd = EllesmereUI.MakeRoundedBorder(exportSelBtn, EG.r, EG.g, EG.b, 0.7, eaBg)
        local eaLbl = EllesmereUI.MakeFont(exportSelBtn, 12, nil, EG.r, EG.g, EG.b)
        eaLbl:SetAlpha(0.7)
        eaLbl:SetPoint("CENTER")
        eaLbl:SetText(EllesmereUI.L("Export Profile"))

        -- "Include:" checkbox dropdown -- Overrides / Unlock Mode Layout / Global Settings, immediately left of the Export Profile button.
        -- Overrides defaults to AUTO: on when every loaded module is checked, off for subsets, until explicitly toggled. Marks recompute
        -- on every open so the auto state is current whenever the menu is visible.
        do
            local function AllLoadedSelected()
                for _, item in ipairs(addonItems) do
                    if item.loaded and not selectedAddons[item.folder] then return false end
                end
                return true
            end
            EffectiveIncludeOverrides = function()
                if includeOverridesExport ~= nil then return includeOverridesExport end
                return AllLoadedSelected()
            end

            local ddBtn, ddLabelFS = MakeDropdown(footerFrame, 190, EXPORT_BTN_H, function() return "" end)
            PP.Point(ddBtn, "RIGHT", exportSelBtn, "LEFT", -12, 0)

            local incLbl = EllesmereUI.MakeFont(footerFrame, 12, nil, 1, 1, 1, 0.6)
            PP.Point(incLbl, "RIGHT", ddBtn, "LEFT", -8, 0)
            incLbl:SetText(EllesmereUI.L("Include:"))

            -- The Window & Tooltip Skins row only exists when the Blizz UI Enhanced module is loaded (its bundle can't be built otherwise).
            local hasBlizzSkinRow = EllesmereUI.IsModuleAddonLoaded("EllesmereUIBlizzardSkin")

            local function Summary()
                local parts = {}
                local total = hasBlizzSkinRow and 4 or 3
                local hasOverrides, hasLayout = EllesmereUI._Offers("overrides"), EllesmereUI._Offers("movers")
                total = total - (hasOverrides and 0 or 1) - (hasLayout and 0 or 1)
                if hasOverrides and EffectiveIncludeOverrides() then parts[#parts + 1] = EllesmereUI.L("Overrides") end
                if hasLayout and includeLayoutExport then parts[#parts + 1] = EllesmereUI.L("Layout") end
                if includeGlobalsExport then parts[#parts + 1] = EllesmereUI.L("Globals") end
                if hasBlizzSkinRow and includeWindowSkinsExport then parts[#parts + 1] = EllesmereUI.L("Window Skins") end
                if #parts == 0 then return EllesmereUI.L("Nothing Extra") end
                if #parts == total then return EllesmereUI.L("Everything") end
                return table.concat(parts, ", ")
            end
            local function RefreshSummary() ddLabelFS:SetText(Summary()) end

            local rowDefs = {
                { label = "Overrides",
                  tip   = "On import this replaces the recipient's overrides entirely.",
                  get   = function() return EffectiveIncludeOverrides() end,
                  set   = function() includeOverridesExport = not EffectiveIncludeOverrides() end },
                { label = "Unlock Mode Layout",
                  tip   = "Off exports positions only, with no links between modules.",
                  get   = function() return includeLayoutExport end,
                  set   = function() includeLayoutExport = not includeLayoutExport end },
                { label = "Global Settings",
                  tip   = "Includes fonts, colors, dark mode, accent color and UI scale.",
                  get   = function() return includeGlobalsExport end,
                  set   = function() includeGlobalsExport = not includeGlobalsExport end },
            }
            if hasBlizzSkinRow then
                rowDefs[#rowDefs + 1] = {
                    label = "Window & Tooltip Skins",
                    tip   = "Account-wide: an importer who opts in has theirs overwritten across ALL profiles.",
                    get   = function() return includeWindowSkinsExport end,
                    set   = function() includeWindowSkinsExport = not includeWindowSkinsExport end }
            end
            OwnIncludes(rowDefs)
            local menu = MakeDropdownMenu(ddBtn, 240)
            menu:SetSize(240, #rowDefs * 26 + 8)
            local marks = {}
            local function RefreshMenu()
                for i, def in ipairs(rowDefs) do marks[i]:SetShown(def.get()) end
            end
            for i, def in ipairs(rowDefs) do
                local row = CreateFrame("Button", nil, menu)
                row:SetHeight(26)
                row:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -(4 + (i - 1) * 26))
                row:SetPoint("RIGHT", menu, "RIGHT", -4, 0)
                row:SetFrameLevel(menu:GetFrameLevel() + 1)
                local hl = row:CreateTexture(nil, "ARTWORK")
                hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 1); hl:SetAlpha(0)
                local box = CreateFrame("Frame", nil, row)
                box:SetSize(CHK_SZ, CHK_SZ)
                box:SetPoint("LEFT", row, "LEFT", 6, 0)
                local bbg = box:CreateTexture(nil, "BACKGROUND"); bbg:SetAllPoints()
                bbg:SetColorTexture(0.114, 0.106, 0.099, 1)
                EllesmereUI.MakeRoundedBorder(box, 0.224, 0.215, 0.207, 0.6, bbg)
                local mark = box:CreateTexture(nil, "ARTWORK")
                mark:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
                mark:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
                mark:SetColorTexture(EG.r, EG.g, EG.b, 1)
                EllesmereUI.RoundBody(box, mark, 1)
                marks[i] = mark
                local lbl = EllesmereUI.MakeFont(row, 12, nil, 1, 1, 1, 0.7)
                lbl:SetPoint("LEFT", box, "RIGHT", 8, 0)
                lbl:SetText(EllesmereUI.L(def.label))
                row:SetScript("OnEnter", function()
                    hl:SetAlpha(0.05)
                    EllesmereUI.ShowWidgetTooltip(row, EllesmereUI.L(def.tip))
                end)
                row:SetScript("OnLeave", function()
                    hl:SetAlpha(0)
                    EllesmereUI.HideWidgetTooltip()
                end)
                row:SetScript("OnClick", function()
                    def.set()
                    RefreshMenu()
                    RefreshSummary()
                end)
            end
            -- HookScript: MakeDropdownMenu owns OnShow (scale + outside-click close); our mark refresh rides alongside it.
            menu:HookScript("OnShow", RefreshMenu)
            ddBtn:SetScript("OnClick", function()
                RefreshSummary()
                if menu:IsShown() then menu:Hide() else RefreshMenu(); menu:Show() end
            end)
            -- Keep the AUTO-mode summary honest after module toggles.
            ddBtn:HookScript("OnEnter", RefreshSummary)
            RefreshSummary()
        end

        MakeAccentFade(exportSelBtn, eaLbl, eaBrd)
        exportSelBtn:SetScript("OnClick", function()
            local folders = {}
            local hasAny = false
            for folder in pairs(selectedAddons) do
                folders[folder] = true
                hasAny = true
            end
            if not hasAny then
                if exportSelBtn._flashError then exportSelBtn._flashError() end
                return
            end
            local activeName = EllesmereUI.GetActiveProfileName()
            -- Every loaded module checked = FULL export: pass nil folders so the string is a plain full-profile string (no subset stamps),
            -- keeping import defaults and API strings identical.
            local allSelected = true
            for _, item in ipairs(addonItems) do
                if item.loaded and not selectedAddons[item.folder] then allSelected = false; break end
            end
            local exportFolders = (not allSelected) and folders or nil
            local includeOverrides = EffectiveIncludeOverrides and EffectiveIncludeOverrides() or false
            local function finishExport(includeCDM, cdmSpecs)
                local str = EllesmereUI.ExportProfile(activeName, exportFolders, includeLayoutExport, includeCDM, cdmSpecs, includeGlobalsExport, includeOverrides, includeWindowSkinsExport)
                if str then EllesmereUI:ShowExportPopup(str) end
            end
            -- If the CDM module is selected, run the shared flow (ask -> spec picker); otherwise export straight away with no CDM spell layout.
            if folders["EllesmereUICooldownManager"] then
                EllesmereUI.RunCDMSpellExportFlow(activeName, finishExport)
            else
                finishExport(false, nil)
            end
        end)
        exportSelBtn._flashError = BuildErrorFlash(exportSelBtn, eaBrd)

        y = y - FOOTER_H
    end

    -------------------------------------------------------------------
    --  Interactive Import API hookup (EllesmereUI.ImportProfileInteractive)
    -------------------------------------------------------------------
    -- Reset the sub-page stack to the main Profiles view. The page wrapper is cached across tab switches, so a declined/replaced API
    -- session would otherwise leave its import page showing on the next visit.
    EllesmereUI._ProfilesResetToMain = function()
        importPage:Hide()
        pastePage:Hide()
        backupsPage:Hide()
        mainPage:Show()
    end

    -- Continue an API session with its decoded payload: UI-scale prompt (at most once), then the normal selection page. Registered per
    -- build (latest wins) and re-resolved from the namespace by every async continuation, so decode + scale popup land on THIS build's live frames.
    EllesmereUI._ProfilesApiProceed = function(payload)
        local s = EllesmereUI._apiImportSession
        if not s or s.state == "done" then return end
        if s.scaleAsked then
            ShowImportPage(s.str, payload, s.name, nil, nil, s.applyScale)
        else
            MaybeConfirmUIScale(payload, function(applyScale)
                s.scaleAsked = true
                s.applyScale = applyScale
                local go = EllesmereUI._ProfilesApiProceed
                if go then go(payload) end
            end)
        end
    end

    -- Enter (or re-enter) a pending API import session: decode the string once, then proceed. Called by ImportProfileInteractive after it
    -- navigates here, and self-invoked at each build end so a session survives page rebuilds.
    EllesmereUI._ProfilesConsumeApiImport = function()
        local s = EllesmereUI._apiImportSession
        if not s or s.state == "done" then return end
        EllesmereUI._EnsureApiImportCloseHook()
        s.state = "active"
        if s.payload then
            EllesmereUI._ProfilesApiProceed(s.payload)
        elseif not s.decoding then
            s.decoding = true
            EllesmereUI.DecodeImportStringAsync(s.str, function(payload, err)
                s.decoding = nil
                -- The session may have been declined or replaced while the decode was in flight; drop a stale result.
                if EllesmereUI._apiImportSession ~= s or s.state == "done" then return end
                if not payload then
                    EllesmereUI:ShowInfoPopup({
                        title   = EllesmereUI.L("Import Failed"),
                        content = err or EllesmereUI.L("Invalid import string."),
                    })
                    EllesmereUI._FinishApiImportSession(false)
                    return
                end
                s.payload = payload
                local go = EllesmereUI._ProfilesApiProceed
                if go then go(payload) end
            end)
        end
    end
    EllesmereUI._ProfilesConsumeApiImport()

    return 0
end
