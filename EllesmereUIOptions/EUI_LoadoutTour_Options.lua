if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_LoadoutTour_Options.lua  --  The Loadout Manager page's guided tour
--
--  Points a box at each of the page's controls, which the page's builders
--  keep in ns.LoadoutTourAnchors. A step opens its section, waits for the
--  rebuild and scrolls its control into view. If the control isn't there,
--  it points at the section's header.
--
--  Done or Skip marks the tour as seen. Combat, closing the panel or
--  leaving the page ends it unseen.
-------------------------------------------------------------------------------
local ADDON_NAME = "EllesmereUIAuraBuffReminders"
local ns = EllesmereUI._ModuleNS[ADDON_NAME]
if not (ns and ns.Loadouts and ns.LoadoutRules and ns.LoadoutSections) then return end

local MODULE = ADDON_NAME
local PAGE_NAME = "Loadout Manager"
local BOX_W, ARROW = 360, 16
local BG_R, BG_G, BG_B = 0.077, 0.068, 0.058 -- same as the tip callout
local BTN_W, BTN_H, PAD = 64, 22, 12
-- Room kept above a control scrolled into view.
local SCROLL_MARGIN = 60
-- Room kept between the box and the content's sides.
local EDGE = 8

-- A new token cancels a step still waiting on a rebuild.
local T = { token = 0 }
local Tour = {}
local Place -- forward, defined below
ns.LoadoutTour = Tour

local function Ready()
    return EllesmereUI:IsShown() and not EllesmereUI._panelCollapsed
        and EllesmereUI:GetActiveModule() == MODULE
        and EllesmereUI:GetActivePage() == PAGE_NAME
        and EllesmereUI._panelBody and EllesmereUI._scrollFrame and true or false
end

function Tour.Running() return T.running and true or false end

-- A rotated square whose inner half the box edge clips.
local function ArrowTex(holder, layer, sub, size, r, g, b, a)
    local t = holder:CreateTexture(nil, layer, nil, sub)
    t:SetSize(size, size)
    t:SetPoint("CENTER")
    t:SetColorTexture(r, g, b, a)
    t:SetRotation(math.rad(45))
    if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false); t:SetTexelSnappingBias(0) end
end
local function BuildArrow(box, up)
    local accent = EllesmereUI.ELLESMERE_GREEN
    local clip = CreateFrame("Frame", nil, box)
    clip:SetFrameLevel(box:GetFrameLevel() + 10)
    clip:SetClipsChildren(true)
    clip:SetSize(ARROW * 2, ARROW)
    local holder = CreateFrame("Frame", nil, clip)
    holder:SetFrameLevel(clip:GetFrameLevel() + 1)
    holder:SetSize(ARROW + 4, ARROW + 4)
    if up then
        clip:SetPoint("BOTTOM", box, "TOP", 0, -1)
        holder:SetPoint("CENTER", clip, "BOTTOM", 0, 0)
    else
        clip:SetPoint("TOP", box, "BOTTOM", 0, 1)
        holder:SetPoint("CENTER", clip, "TOP", 0, 0)
    end
    ArrowTex(holder, "ARTWORK", 7, ARROW + 2, accent.r, accent.g, accent.b, 0.18)
    ArrowTex(holder, "OVERLAY", 6, ARROW, BG_R, BG_G, BG_B, 1)
    clip:Hide()
    return clip
end

local function Button(box, text, onClick)
    local b = CreateFrame("Button", nil, box)
    b:SetSize(BTN_W, BTN_H)
    local _, _, lbl = EllesmereUI.MakeStyledButton(b, text, 11, EllesmereUI.RB_COLOURS, onClick)
    b._lbl = lbl
    return b
end

local function BuildBox()
    local accent = EllesmereUI.ELLESMERE_GREEN
    local box = CreateFrame("Frame", nil, EllesmereUI._panelBody)
    -- Above the page's content, but below the dropdown lists so an open
    -- list covers the box.
    box:SetFrameStrata("DIALOG")
    box:SetFrameLevel(400)
    box:SetWidth(BOX_W)
    box:EnableMouse(true)
    box:Hide()
    local bg = EllesmereUI.SolidTex(box, "BACKGROUND", BG_R, BG_G, BG_B, 1)
    bg:SetAllPoints()
    EllesmereUI.MakeRoundedBorder(box, accent.r, accent.g, accent.b, 0.25, bg)
    box._up = BuildArrow(box, true)
    box._down = BuildArrow(box, false)

    local msg = EllesmereUI.MakeFont(box, 12, nil, 1, 1, 1, 0.85)
    msg:SetPoint("TOP", box, "TOP", 0, -17)
    msg:SetWidth(BOX_W - 30)
    msg:SetJustifyH("CENTER")
    msg:SetSpacing(6)
    box._msg = msg

    box._skip = Button(box, "Skip", function() Tour.Stop(true) end)
    box._skip:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", PAD + 2, PAD)
    box._next = Button(box, "Next", function() Tour.Go(T.index + 1) end)
    box._next:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -(PAD + 2), PAD)
    box._back = Button(box, "Back", function() Tour.Go(T.index - 1) end)
    box._back:SetPoint("RIGHT", box._next, "LEFT", -6, 0)

    local count = EllesmereUI.MakeFont(box, 11, nil, 1, 1, 1, 0.45)
    count:SetPoint("CENTER", box, "BOTTOMLEFT", BOX_W / 2, PAD + BTN_H / 2)
    box._count = count

    -- Closing or folding the panel hides the box, which ends the tour
    -- unseen.
    box:SetScript("OnHide", function()
        if T.running and not T.hiding then Tour.Stop(false) end
    end)
    -- The box follows its control while the page scrolls.
    EllesmereUI._scrollFrame:HookScript("OnVerticalScroll", function()
        if T.running then Place() end
    end)
    T.box = box
    return box
end

-- Falls back to the section's header. With neither, the box centres.
local function Anchor(step)
    local anchors = ns.LoadoutTourAnchors
    if not anchors then return nil end
    local a = anchors[step.anchor]
    if a and a.IsVisible and a:IsVisible() then return a end
    a = anchors["section:" .. step.section]
    if a and a.IsVisible and a:IsVisible() then return a end
    return nil
end

-- Whether the whole anchor is visible.
local function OnScreen(a)
    if not (a and a.IsVisible and a:IsVisible()) then return false end
    local sf = EllesmereUI._scrollFrame
    local top, bottom, at, ab = sf:GetTop(), sf:GetBottom(), a:GetTop(), a:GetBottom()
    return (top and bottom and at and ab and ab >= bottom - 1 and at <= top + 1) and true or false
end

-- Leaves the page alone when the anchor already shows with room for the box.
local function ScrollTo(a)
    local sf = EllesmereUI._scrollFrame
    local child = sf and sf:GetScrollChild()
    if not (a and child and EllesmereUI.SmoothScrollTo) then return end
    local s, cs, as = sf:GetEffectiveScale(), child:GetEffectiveScale(), a:GetEffectiveScale()
    local top, bottom = sf:GetTop(), sf:GetBottom()
    local ct, at, ab = child:GetTop(), a:GetTop(), a:GetBottom()
    if not (top and bottom and ct and at and ab) then return end
    -- In the scroll frame's units.
    top, bottom = top * s, bottom * s
    ct, at, ab = ct * cs, at * as, ab * as
    local need = ((T.box and T.box:GetHeight() or 120) + ARROW) * s
    if at <= top + 1 and ab >= bottom - 1 and (ab - need >= bottom or at + need <= top) then return end
    EllesmereUI.SmoothScrollTo((ct - at) / s - SCROLL_MARGIN)
end

-- Centres the box when its control is out of view.
function Place()
    local box, step = T.box, T.steps and T.steps[T.index]
    if not (T.running and box and step) then return end
    if not Ready() then return end

    local text = EllesmereUI.L(step.text)
    if T.index > 1 and not ns.Loadouts.DB().enabled then
        text = text .. "\n\n" .. EllesmereUI.L("Enable Loadout Manager under GENERAL to use this.")
    end
    box._msg:SetText(text)
    box._count:SetText(EllesmereUI.Lf("%d of %d", T.index, #T.steps))
    local last = T.index == #T.steps
    box._next._lbl:SetText(last and EllesmereUI.L("Done") or EllesmereUI.L("Next"))
    box._back:SetShown(T.index > 1)
    local h = math.ceil(17 + box._msg:GetStringHeight() + 16 + BTN_H + PAD)
    EllesmereUI.PanelPP.Size(box, BOX_W, h)

    box:ClearAllPoints()
    box._up:Hide()
    box._down:Hide()
    local sf = EllesmereUI._scrollFrame
    local a = Anchor(step)
    if a and OnScreen(a) then
        local gap = ARROW - 2
        -- The Enable switch sits at the right edge, so the box
        -- shifts to stay inside the content while its arrow stays on
        -- the control.
        local dx = 0
        local ax = a:GetCenter()
        local l, r = sf:GetLeft(), sf:GetRight()
        if ax and l and r then
            -- In the scroll frame's units, then the box's.
            local sfs = sf:GetEffectiveScale()
            local half = BOX_W / 2 * box:GetEffectiveScale() / sfs
            ax = ax * a:GetEffectiveScale() / sfs
            if ax - half < l + EDGE then dx = l + EDGE - (ax - half) end
            if ax + half > r - EDGE then dx = r - EDGE - (ax + half) end
            dx = dx * sfs / box:GetEffectiveScale()
            local most = BOX_W / 2 - ARROW - 12
            dx = math.max(-most, math.min(most, dx))
        end
        if a:GetBottom() - gap - h >= sf:GetBottom() then
            box:SetPoint("TOP", a, "BOTTOM", dx, -gap)
            box._up:ClearAllPoints()
            box._up:SetPoint("BOTTOM", box, "TOP", -dx, -1)
            box._up:Show()
        else
            box:SetPoint("BOTTOM", a, "TOP", dx, gap)
            box._down:ClearAllPoints()
            box._down:SetPoint("TOP", box, "BOTTOM", -dx, 1)
            box._down:Show()
        end
    else
        box:SetPoint("CENTER", sf, "CENTER", 0, 0)
    end
    if not box:IsShown() then EllesmereUI.ShowTipCallout(box) end
end

-- A page still building has no anchors yet. MaybeStart shows the step once
-- it is built.
local function ShowStep(token)
    if T.token ~= token or not T.running then return end
    if not Ready() then return end
    local step = T.steps[T.index]
    local a = Anchor(step)
    T.awaitBuild = not a or nil
    Place()
    if a then ScrollTo(a) end
end

-- Opens the step's section first, which rebuilds the page.
function Tour.Go(i)
    if not T.running then return end
    if i > #T.steps then return Tour.Stop(true) end
    if i < 1 then i = 1 end
    T.index = i
    T.token = T.token + 1
    ns.LoadoutSections.Open(T.steps[i].section)
    local token = T.token
    -- The rebuilt page has no positions to point at until next frame.
    C_Timer.After(0, function() ShowStep(token) end)
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function() Tour.Stop(false) end)

-- force runs it even once seen. If the page isn't up yet, its build starts
-- the tour.
function Tour.Start(force, fromStep)
    if InCombatLockdown() or EllesmereUI._prebuilding then return end
    if not force and EllesmereUIDB and EllesmereUIDB.loadoutTourSeen then return end
    if not Ready() then
        if force then T.pending, T.pendingStep = true, fromStep end
        return
    end
    T.pending, T.pendingStep = nil, nil
    T.steps = ns.LoadoutRules.PageTourSteps(EllesmereUI.IS_FOREVER == true)
    if not T.box then BuildBox() end
    local wasRunning = T.running
    T.running = true
    events:RegisterEvent("PLAYER_REGEN_DISABLED")
    -- While the manager is off the page only has GENERAL. This rebuild
    -- adds the sections the tour points at.
    if not wasRunning and not ns.Loadouts.DB().enabled then EllesmereUI:RefreshPage(true) end
    Tour.Go(math.max(1, math.min(tonumber(fromStep) or 1, #T.steps)))
end

-- quiet means the page is being left, so we don't rebuild it here.
function Tour.Stop(markSeen, quiet)
    T.pending, T.pendingStep = nil, nil
    if not T.running then return end
    T.running = nil
    T.token = T.token + 1
    events:UnregisterEvent("PLAYER_REGEN_DISABLED")
    if markSeen and EllesmereUIDB then EllesmereUIDB.loadoutTourSeen = true end
    if T.box then
        T.hiding = true
        T.box:Hide()
        T.hiding = nil
    end
    -- The other sections go away again while the manager is off. A page
    -- that isn't showing drops them when it comes back.
    if not ns.Loadouts.DB().enabled then
        if not quiet and EllesmereUI:GetActiveModule() == MODULE and EllesmereUI:GetActivePage() == PAGE_NAME then
            EllesmereUI:RefreshPage(true)
        else
            T.stale = true
        end
    end
end

-- Runs after each build or return of the page. A running tour points at the
-- new controls. Otherwise a pending or first-time tour starts.
function Tour.MaybeStart()
    if EllesmereUI._prebuilding or not Ready() then return end
    if T.running then
        if T.awaitBuild then return ShowStep(T.token) end
        return Place()
    end
    if T.stale then
        T.stale = nil
        if not ns.Loadouts.DB().enabled then return EllesmereUI:RefreshPage(true) end
    end
    if InCombatLockdown() then return end
    if T.pending then return Tour.Start(true, T.pendingStep) end
    if EllesmereUIDB and EllesmereUIDB.loadoutTourSeen then return end
    Tour.Start(false)
end

-- The panel has no positions to point at until the frame after it opens.
EllesmereUI:RegisterOnShow(function()
    if EllesmereUI:GetActiveModule() == MODULE then C_Timer.After(0, Tour.MaybeStart) end
end)
EllesmereUI:RegisterOnHide(function() Tour.Stop(false) end)

-- Leaving for another page ends the tour unseen.
hooksecurefunc(EllesmereUI, "SelectPage", function()
    if T.running and EllesmereUI:GetActivePage() ~= PAGE_NAME then Tour.Stop(false, true) end
end)
