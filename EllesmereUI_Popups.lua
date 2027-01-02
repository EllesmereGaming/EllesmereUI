if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_Popups.lua
--  Popup scale helper, announcement shell and buttons, reload helpers, the
--  confirm / info / input popups, and the link to copy. Loads right after
--  EllesmereUI.lua.
-------------------------------------------------------------------------------
local EllesmereUI = _G.EllesmereUI
-- Private namespace shared with the other parent files: Relaxed Animations' M
-- (EllesmereUI_Motion.lua) is read from it at the call (EUI_NS._motion, set by
-- EllesmereUI_Panel.lua's setter; nil while the feature is off).
local _, EUI_NS = ...
EUI_NS = EUI_NS.__euiCoreNS or EUI_NS  -- standalone builds: the core's own table (EllesmereUI.lua)

local PanelPP         = EllesmereUI.PanelPP
local MakeFont        = EllesmereUI.MakeFont
local MakeBorder      = EllesmereUI.MakeBorder
local SolidTex        = EllesmereUI.SolidTex
local lerp            = EllesmereUI.lerp
local ELLESMERE_GREEN = EllesmereUI.ELLESMERE_GREEN
local BORDER_COLOR    = EllesmereUI.BORDER_COLOR
local TEXT_DIM        = EllesmereUI.TEXT_DIM

-------------------------------------------------------------------------------
--  Popup Scale Helper -- pixel-perfect base scale * user panel scale, so popups grow/shrink with the main panel when the scale slider moves.
-------------------------------------------------------------------------------
local _popupFrames = {}   -- { popup, dimmer } pairs to update on scale change
EllesmereUI._popupFrames = _popupFrames

local function GetPopupScale()
    local physW = (GetPhysicalScreenSize())
    local baseScale = GetScreenWidth() / physW
    local userScale = (EllesmereUIDB and EllesmereUIDB.panelScale) or 1.0
    return baseScale * userScale
end
EllesmereUI.GetPopupScale = GetPopupScale

-- Reference density for dialog popups: 1440p at 0.64 UI scale (the suite's design reference),
-- where popups render at 768/(1440*0.64) = 0.8333 physical px/unit. Applied as a CONSTANT it
-- pins that size on every display, fixing both defects of the old squared scale: size no longer
-- moves INVERSELY with UI scale, nor grows QUADRATICALLY with the Window Scale slider; px/unit
-- is 0.8333 * panelScale. THE INVARIANT: every popup occupies the same screen fraction it does
-- at 1440p/0.64 -- screen-height fraction = (units * POPUP_REF_DENSITY * panelScale) / physH,
-- which holds exactly when panelScale == physH/1440 (what the Startup seed and the
-- panel_scale_highdpi_reset_v3 migration set it to). Do NOT "fix" this constant to 1.0: that
-- normalizes every display to 1 px/unit, 20% larger than the reference. Deliberate deviation:
-- the seed is FLOORED at 1, so below 1440p the fraction runs larger than reference (1080p by
-- 33%); enforcing it there would seed 0.75 and shrink the options panel a quarter for the
-- largest resolution segment (accepted trade). On the namespace, not a file local: 200-local cap.
EllesmereUI.POPUP_REF_DENSITY = 768 / (1440 * 0.64)

-- Scale a dialog sets on ITSELF, atop the dimmer that already carries GetPopupScale(). mult =
-- the dialog's own relative bump (1, or 1.15 for intro popups); ALWAYS route through this so the reference density lives in exactly one place.
function EllesmereUI.PopupBump(mult)
    return (mult or 1) * EllesmereUI.POPUP_REF_DENSITY
end

-- Dialog popups sit on a dimmer GetPopupScale has ALREADY scaled, so a dialog that also
-- SetScale(ppScale)s itself renders at ppScale SQUARED (baseScale = 768/(physH*uiScale) means
-- panelScale^2 * baseScale px/unit): oversizing popups everywhere, and (uiScale in the
-- denominator) BIGGER as UI scale drops. Dialogs take their scale ONCE from the dimmer and set
-- only their own relative bump, so px/unit == panelScale, exactly matching the options panel.
-- Units are easy to get wrong: GetEffectiveScale() is NOT physical px/unit. WoW maps the UI
-- through a 768-tall virtual space, so px/unit = GetEffectiveScale() * physH/768; baseScale is
-- then exactly 1 at the pixel-perfect uiScale (768/physH) on every resolution, which collapses
-- the corrected formula to panelScale.
-- _popupFrames entries come in TWO shapes, and the shape decides where the scale belongs (see
-- RefreshPopupScales): { popup = p } -- unscaled parent, popup carries the scale; { popup = p,
-- dimmer = d } -- scaled dimmer, popup carries only its bump. The raid-frame manager popups and
-- the nameplate filter panel are the former and were never doubled, why GetPopupScale itself is unchanged.

-- Hard ceiling for modal setup popups: they sit on a full-screen dimmer that eats every click
-- behind it, so one overflowing the display puts its buttons off-screen with no way back to the
-- game menu. Measured, not derived: GetEffectiveScale reports what the frame really renders at,
-- including every stacked parent scale, so this holds whatever the upstream scale math does (only ever shrinks).
function EllesmereUI.ClampPopupToScreen(popup, w, h)
    if not popup or not w or not h or w <= 0 or h <= 0 then return end
    local es = popup:GetEffectiveScale()
    if type(es) ~= "number" or es <= 0 then return end
    local pw, ph = GetPhysicalScreenSize()
    if type(pw) ~= "number" or type(ph) ~= "number" or pw <= 0 or ph <= 0 then return end
    local fit = math.min((pw * 0.92) / (w * es), (ph * 0.92) / (h * es))
    if fit >= 1 then return end
    popup:SetScale(popup:GetScale() * fit)
end

-- The dimmers of this file's popups (each built once; on the namespace, not a
-- file local: 200-local cap), read by EllesmereUI.PopupShowing.
EUI_NS.popupDimmers = {}

-- True while one of our popups shows (a confirm, info or input popup, or a
-- popup shell): a mode of ours that takes Escape leaves that key to it.
function EllesmereUI.PopupShowing()
    local list = EUI_NS.popupDimmers
    for i = 1, #list do
        if list[i]:IsShown() then return true end
    end
    return false
end

-- For a popup that opens by itself: true while one of our popups shows, and fn
-- runs a frame after that one closes (fn asks again: the close may have opened
-- another). False when none shows; fn is not kept then. Second return: true when
-- one showing only offers a reload (reload = true and no work of its own).
do
    local waiting, hooked = {}, {}
    local function RunWaiting()
        local fns = waiting
        waiting = {}
        for fn in pairs(fns) do fn() end
    end
    local function DimmerHidden()
        if next(waiting) then C_Timer.After(0, RunWaiting) end
    end
    function EllesmereUI.WaitForPopups(fn)
        local list = EUI_NS.popupDimmers
        local shown, offersReload = false, false
        for i = 1, #list do
            local dimmer = list[i]
            if dimmer:IsShown() then
                shown = true
                offersReload = offersReload or dimmer._asksReload == true
                if not hooked[dimmer] then
                    hooked[dimmer] = true
                    dimmer:HookScript("OnHide", DimmerHidden)
                end
            end
        end
        if shown then waiting[fn] = true end
        return shown, offersReload
    end
end

-- The height of the top bar a window-look shell draws (BuildPopupShell's windowLook),
-- in panel units, as Blizzard Skins+' window shell draws its own.
EllesmereUI.POPUP_TOP_BAR_H = 25

-- Announcement popup shell: full-screen dimmer (name.."Dimmer") and a centred panel
-- (name.."Popup") with a rounded 1 px outline (popup._brd) and Escape handling. opts: w, h;
-- bump (PopupBump mult; nil = caller scales both frames later); strata; dimAlpha; bg {r,g,b};
-- edge {r,g,b,a}; clamp (ClampPopupToScreen); onEscape (nil = Escape is only swallowed);
-- onDimmerDown; windowLook (true: the EllesmereUI window look over the fill -- the stone
-- backdrop, its dark wash and a black top bar POPUP_TOP_BAR_H tall, popup._topBar).
-- Other keys propagate. Returns dimmer, popup.
function EllesmereUI.BuildPopupShell(name, opts)
    local strata = opts.strata or "FULLSCREEN_DIALOG"
    local dimmer = CreateFrame("Frame", name .. "Dimmer", UIParent)
    EUI_NS.popupDimmers[#EUI_NS.popupDimmers + 1] = dimmer
    dimmer:SetFrameStrata(strata)
    dimmer:SetAllPoints(UIParent)
    dimmer:EnableMouse(true)
    dimmer:EnableMouseWheel(true)
    dimmer:SetScript("OnMouseWheel", function() end)
    if opts.onDimmerDown then dimmer:SetScript("OnMouseDown", opts.onDimmerDown) end
    if opts.bump then dimmer:SetScale(GetPopupScale()) end
    local dimTex = dimmer:CreateTexture(nil, "BACKGROUND")
    dimTex:SetAllPoints()
    dimTex:SetColorTexture(0, 0, 0, opts.dimAlpha or 0.35)

    local popup = CreateFrame("Frame", name .. "Popup", dimmer)
    if opts.bump then popup:SetScale(EllesmereUI.PopupBump(opts.bump)) end
    popup:SetFrameStrata(strata)
    popup:SetFrameLevel(dimmer:GetFrameLevel() + 10)
    PanelPP.Size(popup, opts.w, opts.h)
    if opts.clamp then EllesmereUI.ClampPopupToScreen(popup, opts.w, opts.h) end
    popup:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    popup:EnableMouse(true)

    local c = opts.bg or { 0.077, 0.068, 0.058 }
    local bg = popup:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(c[1], c[2], c[3], 1)

    -- The outline sits on a pixel layer: whole physical pixels at every later scale.
    local e = opts.edge or { 1, 1, 1, 0.15 }
    popup._brd = EllesmereUI.MakeRoundedBorder(popup, e[1], e[2], e[3], e[4], bg)

    -- The window look: what Blizzard Skins+' window shell lays on an EllesmereUI
    -- window (its stone backdrop under a 62% black wash, a black top bar at 50%),
    -- the backdrop's texture coords as the confirm popup's. The three share one
    -- rounded mask of the outline's shape; the fill stays under them.
    if opts.windowLook then
        local back = popup:CreateTexture(nil, "BACKGROUND", nil, 1)
        -- Loaded before it draws: a masked texture whose file is still loading
        -- can draw blank.
        back:SetBlockingLoadsRequested(true)
        back:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png")
        back:SetTexCoord(0.25, 1, 0, 0.75)
        back:SetAllPoints()
        local wash = popup:CreateTexture(nil, "BACKGROUND", nil, 2)
        wash:SetColorTexture(0, 0, 0, 0.62)
        wash:SetAllPoints()
        local top = popup:CreateTexture(nil, "BACKGROUND", nil, 3)
        top:SetColorTexture(0, 0, 0, 0.5)
        top:SetPoint("TOPLEFT")
        top:SetPoint("TOPRIGHT")
        PanelPP.Height(top, EllesmereUI.POPUP_TOP_BAR_H)
        local m = EllesmereUI.RoundBody(popup, back)
        wash:AddMaskTexture(m)
        top:AddMaskTexture(m)
        popup._topBar = top
    end

    local onEscape = opts.onEscape
    -- EnableKeyboard and SetPropagateKeyboardInput are protected in combat:
    -- a shell built there never takes the keyboard, and in combat a shown one
    -- stands aside (keys reach the game, its buttons still answer).
    if not InCombatLockdown() then
        popup:EnableKeyboard(true)
        popup:SetPropagateKeyboardInput(true)
    end
    popup:SetScript("OnKeyDown", function(self, key)
        if InCombatLockdown() then return end
        self:SetPropagateKeyboardInput(key ~= "ESCAPE")
        if key == "ESCAPE" and onEscape then onEscape() end
    end)
    -- Controller Back takes the Escape route (swallowed when there is none). It
    -- counts only when a controller is in use at the show, so the keyboard path
    -- never changes. The dimmer is born shown: with a controller it is hidden
    -- first so the caller's Show() is a real show edge.
    if EllesmereUI.RegisterEscapeClose then
        if EllesmereUI.PadInUse() then dimmer:Hide() end
        EllesmereUI.RegisterEscapeClose(dimmer, {
            padOnly = true,
            modal = not onEscape,
            onEscape = onEscape and function() onEscape() end or nil,
        })
    end
    -- Controller cursor: the panel is a blocker, not a stop.
    EllesmereUI.PadHint(popup, "nodepass")
    return dimmer, popup
end

-- Announcement action button, 38 tall: primary is bright, secondary dim. opts: w;
-- secondary; hoverA (secondary border alpha on hover); hoverRGB {r,g,b} (secondary
-- hovers to that color instead, border alpha 0.95); square (the square outline,
-- for a window that is square by design). The caller anchors it.
function EllesmereUI.MakeActionButton(parent, font, text, r, g, b, opts)
    local secondary, hoverRGB = opts.secondary, opts.hoverRGB
    local btn = CreateFrame("Button", nil, parent)
    btn:SetFrameLevel(parent:GetFrameLevel() + 2)
    PanelPP.Size(btn, opts.w, 38)
    local bbg = btn:CreateTexture(nil, "BACKGROUND")
    bbg:SetAllPoints()
    bbg:SetColorTexture(0.077, 0.068, 0.058, 0.92)
    local brd
    if opts.square then
        brd = MakeBorder(btn, r, g, b, secondary and 0.35 or 0.9, PanelPP)
    else
        brd = EllesmereUI.MakeRoundedBorder(btn, r, g, b, secondary and 0.35 or 0.9, bbg)
    end
    local lbl = btn:CreateFontString(nil, "OVERLAY")
    lbl:SetFont(font, 15, "")
    PanelPP.Point(lbl, "CENTER", btn, "CENTER", 0, 0)
    lbl:SetTextColor(r, g, b, secondary and 0.55 or 0.9)
    lbl:SetText(text)
    btn:SetScript("OnEnter", function()
        if secondary and hoverRGB then
            lbl:SetTextColor(hoverRGB[1], hoverRGB[2], hoverRGB[3], 1)
            brd:SetColor(hoverRGB[1], hoverRGB[2], hoverRGB[3], 0.95)
        else
            lbl:SetTextColor(r, g, b, 1)
            brd:SetColor(r, g, b, secondary and opts.hoverA or 1)
        end
    end)
    btn:SetScript("OnLeave", function()
        lbl:SetTextColor(r, g, b, secondary and 0.55 or 0.9)
        brd:SetColor(r, g, b, secondary and 0.35 or 0.9)
    end)
    -- The label, for a popup that changes its font later (the Talent Conditions
    -- picker takes its opener's module font).
    btn._label = lbl
    return btn
end

-- Fading popup button (confirm and input popups): 125x27; text and border lerp from the
-- default to the hover colors over 0.1s. Exposes btn._lbl, btn._resetAnim and
-- btn._setColors (new colors, same argument order as the defaults below).
-- square (optional): the square outline, for a window that is square by design.
function EllesmereUI.MakePopupButton(parent, anchorPoint, anchorTo, anchorRef, xOff, yOff, defR, defG, defB, defA, hovR, hovG, hovB, hovA, bDefR, bDefG, bDefB, bDefA, bHovR, bHovG, bHovB, bHovA, square)
    local FADE_DUR = 0.1
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(125, 27)
    btn:SetPoint(anchorPoint, anchorTo, anchorRef, xOff, yOff)
    btn:SetFrameLevel(parent:GetFrameLevel() + 2)

    local bg = SolidTex(btn, "BACKGROUND", 0, 0, 0, 0.5)
    bg:SetAllPoints()
    local brd
    if square then
        brd = MakeBorder(btn, bDefR, bDefG, bDefB, bDefA)
    else
        brd = EllesmereUI.MakeRoundedBorder(btn, bDefR, bDefG, bDefB, bDefA, bg)
    end

    local lbl = MakeFont(btn, 12, nil, defR, defG, defB)
    lbl:SetAlpha(defA)
    lbl:SetPoint("CENTER")

    local progress, target = 0, 0
    local function Apply(t)
        lbl:SetTextColor(lerp(defR, hovR, t), lerp(defG, hovG, t), lerp(defB, hovB, t), lerp(defA, hovA, t))
        brd:SetColor(lerp(bDefR, bHovR, t), lerp(bDefG, bHovG, t), lerp(bDefB, bHovB, t), lerp(bDefA, bHovA, t))
    end

    local function OnUpdate(self, elapsed)
        local dir = (target == 1) and 1 or -1
        progress = progress + dir * (elapsed / FADE_DUR)
        if (dir == 1 and progress >= 1) or (dir == -1 and progress <= 0) then
            progress = target
            self:SetScript("OnUpdate", nil)
        end
        Apply(progress)
    end

    btn:SetScript("OnEnter", function(self) target = 1; self:SetScript("OnUpdate", OnUpdate) end)
    btn:SetScript("OnLeave", function(self) target = 0; self:SetScript("OnUpdate", OnUpdate) end)

    btn._lbl = lbl
    btn._resetAnim = function() progress = 0; target = 0; Apply(0); btn:SetScript("OnUpdate", nil) end
    -- Replaces the default and hover colors and repaints at the current hover progress.
    btn._setColors = function(...)
        defR, defG, defB, defA, hovR, hovG, hovB, hovA,
            bDefR, bDefG, bDefB, bDefA, bHovR, bHovG, bHovB, bHovA = ...
        lbl:SetAlpha(defA)
        Apply(progress)
    end
    return btn
end

-- One order for the two buttons of every popup: Cancel left and confirm right, the
-- other way round with Confirm Button on Left. Returns left, right; a popup built
-- once asks at each opening.
function EllesmereUI.PopupButtonOrder(cancel, confirm)
    if EllesmereUIDB and EllesmereUIDB.confirmButtonOnLeft then return confirm, cancel end
    return cancel, confirm
end

-- The usual pair: side by side around the popup's middle, y above its bottom edge.
function EllesmereUI.PlacePopupButtons(popup, cancel, confirm, gap, y)
    local left, right = EllesmereUI.PopupButtonOrder(cancel, confirm)
    left:ClearAllPoints()
    right:ClearAllPoints()
    left:SetPoint("BOTTOMRIGHT", popup, "BOTTOM", -gap / 2, y)
    right:SetPoint("BOTTOMLEFT", popup, "BOTTOM", gap / 2, y)
end

-- The confirm and the input popup: the pair, or a single button in the middle.
local function LayoutPopupButtons(popup, hideCancel, gap, y)
    local cancel, confirm = popup._cancelBtn, popup._confirmBtn
    cancel:SetShown(not hideCancel)
    if hideCancel then
        confirm:ClearAllPoints()
        confirm:SetPoint("BOTTOM", popup, "BOTTOM", 0, y)
    else
        EllesmereUI.PlacePopupButtons(popup, cancel, confirm, gap, y)
    end
end

-- Re-apply the scale to the frame that OWNS it. A popup registered with a dimmer takes its
-- scale from that dimmer and carries only its bump, so writing GetPopupScale() onto the popup
-- here would restore the squared double-scale on the first slider change; scaling the dimmer also keeps it from holding its creation-time scale forever while the popup rescales underneath it.
local function RefreshPopupScales()
    local s = GetPopupScale()
    for _, entry in ipairs(_popupFrames) do
        if entry.dimmer then
            entry.dimmer:SetScale(s)
        elseif entry.popup then
            entry.popup:SetScale(s)
        end
    end
end

-- Register so popups rescale when the user adjusts the panel scale slider
if not EllesmereUI._onScaleChanged then EllesmereUI._onScaleChanged = {} end
EllesmereUI._onScaleChanged[#EllesmereUI._onScaleChanged + 1] = RefreshPopupScales

-------------------------------------------------------------------------------
--  Custom Confirmation Popup  (matches EllesmereUI aesthetic)
--  Usage:  EllesmereUI:ShowConfirmPopup({ title, message, confirmText, cancelText, onConfirm, onCancel })
--          confirmClick = a Blizzard button the confirm clicks securely; confirmGate() false skips it.
--          profileBound = true: a question about the current profile's settings asked outside the settings window
--          outsidePanel = true: any other question asked outside it (by the game, an event or a window of its own)
-------------------------------------------------------------------------------
local confirmPopup

-- Helper: wire Escape key to dismiss a popup via its dimmer
-- Keyboard for a popup of ours: `frame` takes the keys, `host` (its dimmer,
-- when it has one) shows and hides it. EnableKeyboard and
-- SetPropagateKeyboardInput are protected in combat, so the frame takes the
-- keyboard now and each time the host shows, only out of combat, passing keys
-- on by default; its OnKeyDown returns first in combat (keys reach the game,
-- Escape stands aside, the buttons still answer). It lets go when the host
-- hides out of combat, so a popup shown again in combat holds no keyboard
-- (an Escape that closed it left propagation off).
-- A host is hooked once for as long as its hooks last, the frame it brings up
-- read at the show: a host the options frame pool keeps whole between opens
-- (a named dimmer whose OnShow / OnHide survive its resets) would otherwise
-- gather a pair of hooks per open; a pooled host's reset drops them, so its next
-- dress hooks again. keysHooked holds the pool generation the hooks were made
-- in (true for a host the pool does not manage).
local keysFrame = setmetatable({}, { __mode = "k" })
local keysHooked = setmetatable({}, { __mode = "k" })
-- The hand-built popups the settings window's shortcuts stand down for: every
-- host given to PopupTakeKeys, and the dimmer of a modal popup that takes no
-- keyboard through it (_ModalPopup).
local modalHosts = setmetatable({}, { __mode = "k" })
function EllesmereUI._ModalPopup(host) modalHosts[host] = true end
-- True while one of them is on screen (except: a host left out of the answer).
function EllesmereUI._ModalPopupShowing(except)
    for host in pairs(modalHosts) do
        if host ~= except and host:IsVisible() then return true end
    end
    return false
end
local function TakeKeys(frame)
    if not frame or InCombatLockdown() then return end
    frame:EnableKeyboard(true)
    frame:SetPropagateKeyboardInput(true)
end
local function KeysHostShown(host) TakeKeys(keysFrame[host]) end
local function KeysHostHidden(host)
    local frame = keysFrame[host]
    if frame and not InCombatLockdown() then frame:EnableKeyboard(false) end
end
local function KeysHooked(host)
    local mark = keysHooked[host]
    if mark == nil then return false end
    if mark == true then return true end
    local pool = EllesmereUI._Pool
    if pool.Gen and pool.Gen(host) == mark then return true end
    return pool.ScriptsKept and pool.ScriptsKept(host, "OnShow") or false
end
function EllesmereUI.PopupTakeKeys(frame, host)
    if host then
        keysFrame[host] = frame
        modalHosts[host] = true
        if not KeysHooked(host) then
            host:HookScript("OnShow", KeysHostShown)
            host:HookScript("OnHide", KeysHostHidden)
            local pool = EllesmereUI._Pool
            keysHooked[host] = (pool and pool.Gen and pool.Gen(host)) or true
        end
    end
    TakeKeys(frame)
end

local function WirePopupEscape(popup, dimmer)
    -- EnableKeyboard and SetPropagateKeyboardInput are protected in combat:
    -- the popup takes the keyboard only while shown out of combat, passing
    -- keys on by default, and in combat it stands aside (keys reach the
    -- game, Escape does not close it, its buttons still answer).
    local function TakeKeys(on)
        if InCombatLockdown() then return end
        popup:EnableKeyboard(on)
        if on then popup:SetPropagateKeyboardInput(true) end
    end
    popup:SetScript("OnKeyDown", function(self, key)
        if InCombatLockdown() then return end
        if key == "ESCAPE" then
            if popup._modal then
                -- Modal popups swallow Escape: the user must click a button.
                self:SetPropagateKeyboardInput(false)
                return
            end
            self:SetPropagateKeyboardInput(false)
            dimmer:Hide()
            if popup._onCancel then popup._onCancel() end
        else
            self:SetPropagateKeyboardInput(true)
        end
    end)
    -- Release keyboard capture when the popup is dismissed
    dimmer:HookScript("OnHide", function() TakeKeys(false) end)
    dimmer:HookScript("OnShow", function()
        TakeKeys(true)
        -- Relaxed Animations: the popup fades in as it opens, dropping into place
        -- with its dimmer (closing stays instant).
        local M = EUI_NS._motion
        if M then M.Arrive(dimmer, "menu") end
    end)
    if dimmer:IsShown() then TakeKeys(true) end
    -- Controller Back takes the same route as Escape (modal popups swallow it).
    -- It counts only when a controller is in use at the show, so the keyboard
    -- path never changes.
    if EllesmereUI.RegisterEscapeClose then
        EllesmereUI.RegisterEscapeClose(dimmer, {
            padOnly = true,
            modal = function() return popup._modal end,
            onEscape = function()
                dimmer:Hide()
                if popup._onCancel then popup._onCancel() end
            end,
        })
    end
    -- Controller cursor: the panel is a blocker, not a stop.
    EllesmereUI.PadHint(popup, "nodepass")
end

-- Checkbox row of the confirm and input popups (opts.checkbox): a box with an
-- accent tick and a label, hidden until a show asks for it. A click flips
-- popup._cbChecked.
local function MakePopupCheckbox(popup, width)
    local EG = ELLESMERE_GREEN
    local cbRow = CreateFrame("Button", nil, popup)
    cbRow:SetSize(width, 18)
    cbRow:SetFrameLevel(popup:GetFrameLevel() + 2)

    local cbBox = CreateFrame("Frame", nil, cbRow)
    cbBox:SetSize(14, 14)
    cbBox:SetPoint("LEFT", cbRow, "LEFT", 0, 0)
    cbBox:SetFrameLevel(cbRow:GetFrameLevel() + 1)
    local cbBoxBg = SolidTex(cbBox, "BACKGROUND", 0.103, 0.095, 0.088, 1)
    cbBoxBg:SetAllPoints()
    EllesmereUI.MakeRoundedBorder(cbBox, BORDER_COLOR.r, BORDER_COLOR.g, BORDER_COLOR.b, 0.25, cbBoxBg)
    local cbCheck = SolidTex(cbBox, "ARTWORK", EG.r, EG.g, EG.b, 1)
    cbCheck:SetPoint("TOPLEFT", 3, -3)
    cbCheck:SetPoint("BOTTOMRIGHT", -3, 3)
    EllesmereUI.RoundBody(cbBox, cbCheck, 1)
    cbCheck:Hide()

    local cbLabel = MakeFont(cbRow, 11, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
    cbLabel:SetPoint("LEFT", cbBox, "RIGHT", 6, 0)

    popup._cbChecked = false
    cbRow:SetScript("OnClick", function()
        popup._cbChecked = not popup._cbChecked
        if popup._cbChecked then cbCheck:Show() else cbCheck:Hide() end
    end)
    cbRow:Hide()
    popup._cbRow = cbRow
    popup._cbCheck = cbCheck
    popup._cbLabel = cbLabel
end

-- Shows the checkbox row unchecked with its label, centred y above the
-- popup's bottom edge.
local function ShowPopupCheckbox(popup, label, y)
    local EG = ELLESMERE_GREEN
    popup._cbChecked = false
    popup._cbCheck:SetColorTexture(EG.r, EG.g, EG.b, 1)
    popup._cbCheck:Hide()
    popup._cbLabel:SetText(EllesmereUI.L(label))
    popup._cbRow:SetWidth(14 + 6 + popup._cbLabel:GetStringWidth())
    popup._cbRow:ClearAllPoints()
    popup._cbRow:SetPoint("BOTTOM", popup, "BOTTOM", 0, y)
    popup._cbRow:Show()
end

-- Choice row of the input popup (opts.choices { { value, label } }, opts.choice
-- the one picked first): a button per choice, the picked one (popup._choice)
-- in the accent. Made on first use, centered y under the input.
local function ShowPopupChoices(popup, choices, choice, y)
    local row = popup._choiceRow
    if not row then
        row = CreateFrame("Frame", nil, popup)
        row:SetHeight(22)
        row:SetFrameLevel(popup:GetFrameLevel() + 2)
        row._btns = {}
        row._paint = function()
            local acc = ELLESMERE_GREEN
            for _, b in ipairs(row._btns) do
                if b._value ~= nil and b._value == popup._choice then
                    b._bg:SetColorTexture(acc.r, acc.g, acc.b, 0.35)
                    b._label:SetTextColor(1, 1, 1, 1)
                else
                    b._bg:SetColorTexture(0, 0, 0, 0.35)
                    b._label:SetTextColor(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
                end
            end
        end
        popup._choiceRow = row
    end
    popup._choice = choice
    local x = 0
    for i, c in ipairs(choices) do
        local b = row._btns[i]
        if not b then
            b = CreateFrame("Button", nil, row)
            b:SetHeight(22)
            b._bg = SolidTex(b, "BACKGROUND", 0, 0, 0, 0.35)
            b._bg:SetAllPoints()
            b._label = MakeFont(b, 11, nil, 1, 1, 1, 1)
            b._label:SetPoint("CENTER")
            b:SetScript("OnClick", function(self)
                popup._choice = self._value
                row._paint()
            end)
            row._btns[i] = b
        end
        b._value = c.value
        b._label:SetText(c.label)
        local w = math.ceil(b._label:GetStringWidth()) + 16
        b:SetWidth(w)
        b:ClearAllPoints()
        b:SetPoint("LEFT", row, "LEFT", x, 0)
        b:Show()
        x = x + w + 4
    end
    for i = #choices + 1, #row._btns do
        row._btns[i]:Hide()
        row._btns[i]._value = nil
    end
    row:SetWidth(math.max(1, x - 4))
    row:ClearAllPoints()
    row:SetPoint("TOP", popup._inputFrame, "BOTTOM", 0, y)
    row:Show()
    row._paint()
end

local function CreateConfirmPopup()
    if confirmPopup then return confirmPopup end

    local POPUP_W, POPUP_H = 390, 176

    -- Full-screen dimming overlay
    local dimmer = CreateFrame("Frame", "EUIConfirmDimmer", UIParent)
    EUI_NS.popupDimmers[#EUI_NS.popupDimmers + 1] = dimmer
    dimmer:SetFrameStrata("FULLSCREEN_DIALOG")
    dimmer:SetFrameLevel(100)  -- above unlock mode movers (level ~21)
    dimmer:SetAllPoints(UIParent)
    dimmer:EnableMouse(true)
    dimmer:EnableMouseWheel(true)
    dimmer:SetScript("OnMouseWheel", function() end)
    dimmer:Hide()

    local dimTex = SolidTex(dimmer, "BACKGROUND", 0, 0, 0, 0.25)
    dimTex:SetAllPoints()

    -- Popup frame
    local popup = CreateFrame("Frame", "EUIConfirmPopup", dimmer)
    popup:SetSize(POPUP_W, POPUP_H)
    popup:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:SetFrameLevel(dimmer:GetFrameLevel() + 10)

    -- Popups render at default UI scale (dimmer stays at 1 to cover the full screen).

    -- Background: flat dark default, optional stone atlas for modern style
    local popBgFlat = SolidTex(popup, "BACKGROUND", 0.077, 0.068, 0.058, 1)
    popBgFlat:SetAllPoints()
    local popBgAtlas = popup:CreateTexture(nil, "BACKGROUND")
    popBgAtlas:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png")
    popBgAtlas:SetTexCoord(0.25, 1, 0, 0.75)
    popBgAtlas:SetAllPoints()
    popBgAtlas:Hide()
    local popBgOverlay = popup:CreateTexture(nil, "BACKGROUND", nil, 1)
    popBgOverlay:SetColorTexture(0, 0, 0, 0.6)
    popBgOverlay:SetAllPoints()
    popBgOverlay:Hide()
    popup._popBgFlat = popBgFlat
    popup._popBgAtlas = popBgAtlas
    popup._popBgOverlay = popBgOverlay

    popup._brd = EllesmereUI.MakeRoundedBorder(popup, BORDER_COLOR.r, BORDER_COLOR.g, BORDER_COLOR.b, 0.15, popBgFlat)
    EllesmereUI.RoundBody(popup, popBgAtlas)
    EllesmereUI.RoundBody(popup, popBgOverlay)

    -- Title
    local title = MakeFont(popup, 16, "", 1, 1, 1)
    title:SetPoint("TOP", popup, "TOP", 0, -20)
    popup._title = title

    -- Message
    local msg = MakeFont(popup, 12, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
    msg:SetPoint("TOP", title, "BOTTOM", 0, -10)
    msg:SetWidth(POPUP_W - 60)
    msg:SetJustifyH("CENTER")
    msg:SetWordWrap(true)
    msg:SetSpacing(4)
    popup._msg = msg

    -- Disclaimer (smaller, italic, below message)
    local disc = popup:CreateFontString(nil, "OVERLAY")
    disc:SetFont(EllesmereUI.EXPRESSWAY, 11, "")
    disc:SetTextColor(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a * 0.7)
    disc:SetPoint("TOP", msg, "BOTTOM", 0, -8)
    disc:SetWidth(POPUP_W - 60)
    disc:SetJustifyH("CENTER")
    disc:SetWordWrap(true)
    disc:Hide()
    popup._disclaimer = disc

    -- Scale/resolution mismatch warning (red, below disclaimer)
    local scaleWarn = MakeFont(popup, 10, nil, 1, 0.2, 0.2, 1)
    scaleWarn:SetWidth(POPUP_W - 40)
    scaleWarn:SetJustifyH("CENTER")
    scaleWarn:SetWordWrap(true)
    scaleWarn:SetSpacing(2)
    scaleWarn:Hide()
    popup._scaleWarnLabel = scaleWarn
    popup._baseH = POPUP_H

    -- Button dimensions
    local BTN_GAP = 16
    local BTN_Y = 13

    -- Cancel button -- dim white style (placed at each opening)
    local EG = ELLESMERE_GREEN
    local cancelBtn = EllesmereUI.MakePopupButton(popup,
        "BOTTOMRIGHT", popup, "BOTTOM", -(BTN_GAP / 2), BTN_Y,
        1, 1, 1, 0.7,                                         -- default text
        1, 1, 1, 0.9,                                         -- hovered text
        1, 1, 1, 0.5,                                         -- default border
        1, 1, 1, 0.6                                           -- hovered border
    )

    -- Confirm button -- green style
    local confirmBtn = EllesmereUI.MakePopupButton(popup,
        "BOTTOMLEFT", popup, "BOTTOM", BTN_GAP / 2, BTN_Y,
        EG.r, EG.g, EG.b, 0.9,        -- default text
        EG.r, EG.g, EG.b, 1,           -- hovered text
        EG.r, EG.g, EG.b, 0.9,         -- default border
        EG.r, EG.g, EG.b, 1            -- hovered border
    )

    popup._cancelBtn  = cancelBtn
    popup._confirmBtn = confirmBtn

    -- Optional checkbox (above buttons, centered)
    MakePopupCheckbox(popup, POPUP_W - 60)

    -- Close on dimmer click outside the popup; modal popups ignore dimmer clicks.
    popup:EnableMouse(true)
    dimmer:SetScript("OnMouseDown", function()
        if popup._modal then return end
        if not popup:IsMouseOver() then
            dimmer:Hide()
            if popup._onCancel then popup._onCancel() end
        end
    end)

    -- Close on Escape
    WirePopupEscape(popup, dimmer)

    popup._dimmer = dimmer
    confirmPopup = popup
    return popup
end

-- Repaints the cached popup's accent parts (the confirm button and the checkbox
-- tick) with the current accent; the popup itself is built once and reused.
local function InvalidateConfirmPopup()
    local popup = confirmPopup
    if not popup then return end
    local EG = ELLESMERE_GREEN
    popup._confirmBtn._setColors(
        EG.r, EG.g, EG.b, 0.9,   EG.r, EG.g, EG.b, 1,
        EG.r, EG.g, EG.b, 0.9,   EG.r, EG.g, EG.b, 1)
    popup._cbCheck:SetColorTexture(EG.r, EG.g, EG.b, 1)
end
EllesmereUI._InvalidateConfirmPopup = InvalidateConfirmPopup

-- Reload the UI from our own code: the reload is asked for at once, then the
-- caller's optional pre-reload `work` runs. WoW Forever lets addon code reload
-- only inside a click or keypress (in or out of combat), never from an event
-- or a timer, so every caller runs from one: a button, a confirm popup or a
-- slash command. It also refused a reload asked for late in the click, after
-- the confirm popup had closed and the caller's work had run (build 70425),
-- so the reload comes before anything else the click does. The client
-- reloads only once the click's code has finished, so `work` still runs and
-- is saved. Code that may run from an event asks with a confirm popup
-- (reload = true), whose click reloads. `title` and `message` name the reload
-- for its callers; nothing shows them.
function EllesmereUI.RequestReload(title, message, work)
    ReloadUI()
    if work then work() end
end

-- Asked from the settings window: it shows, and the caller is not one that asks
-- outside it (outsidePanel), which may do so while the window is open beside it.
local function IsPanelPrompt(opts)
    local mf = EllesmereUI._mainFrame
    return not (opts and opts.outsidePanel) and mf ~= nil and mf:IsShown()
end

-- A confirm or input popup writes into the profile that is live at its answer.
-- One asked from the settings window, or marked by its caller (profileBound),
-- is taken down unanswered when another profile comes in (SwitchProfile). One
-- that only informs (hideCancel) or has to be answered (modal) stays. The spec
-- picker (ShowSpecAssignPopup) also asks about account-wide things, so it goes
-- only where its caller marked it.
local function IsProfileBound(opts)
    if opts.hideCancel or opts.modal then return false end
    return opts.profileBound or IsPanelPrompt(opts)
end

-- As CloseConfirmPopup: none of a question's callbacks run.
function EllesmereUI._DropProfileQuestions()
    local confirm, input = confirmPopup, EllesmereUI._inputPopup
    local specs = _G.EUISpecAssignPopup
    if confirm and confirm._profileBound then confirm._dimmer:Hide() end
    if input and input._profileBound then input._dimmer:Hide() end
    if specs and specs._profileBound then specs._dimmer:Hide() end
    -- The Settings Overrides cards are the outgoing profile's groups: a click on one
    -- would edit it with the incoming profile's settings.
    local cards = EllesmereUI._specOvCardsPopup
    if cards then cards:Hide() end
end

-- A prompt with a text box asked from the settings window goes when combat
-- closes that window (the main file's combat handler), as if cancelled: the box
-- would keep the keys in the fight. A hand-built window with a text box joins by
-- marking its frame on every show (opts.outsidePanel as above); it is only hidden.
local panelWindows = {}
function EllesmereUI._MarkPanelPrompt(frame, opts)
    panelWindows[frame] = IsPanelPrompt(opts) or nil
end

function EllesmereUI._CancelPanelPrompts()
    local function Cancel(popup)
        if not (popup and popup._panelPrompt and popup._dimmer:IsShown()) then return end
        popup._dimmer:Hide()
        if popup._onCancel then popup._onCancel() end
    end
    Cancel(confirmPopup)
    Cancel(EllesmereUI._inputPopup)
    for frame in pairs(panelWindows) do
        panelWindows[frame] = nil
        frame:Hide()
    end
end

function EllesmereUI:ShowConfirmPopup(opts)
    -- reload = true: confirming reloads the UI from the click (RequestReload),
    -- the caller's own onConfirm, if it has one, running after the reload is
    -- asked for as its pre-reload work. The caller's table is left as is.
    local asksReload = opts.reload and not opts.onConfirm or false
    if opts.reload then
        local o = {}
        for k, v in pairs(opts) do o[k] = v end
        o.reload = nil
        local work = opts.onConfirm
        o.onConfirm = function(checked)
            EllesmereUI.RequestReload(nil, nil, work and function() work(checked) end)
        end
        opts = o
    end
    -- Force-close any widget tooltip so it doesn't linger behind the popup
    if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
    local popup = CreateConfirmPopup()
    popup._dimmer._asksReload = asksReload
    popup._profileBound = not asksReload and IsProfileBound(opts)
    popup._dimmer:SetFrameLevel(opts.frameLevel or 100)

    -- Background style: flat (default) or modern Blizzard stone
    local modern = opts.modernBlizz
    popup._popBgFlat:SetShown(not modern)
    popup._popBgAtlas:SetShown(modern == true)
    popup._popBgOverlay:SetShown(modern == true)

    popup._title:SetText(EllesmereUI.L(opts.title or "Confirm"))
    popup._msg:SetText(EllesmereUI.L(opts.message or "Are you sure?"))
    if opts.disclaimer then
        popup._disclaimer:SetText(EllesmereUI.L(opts.disclaimer))
        popup._disclaimer:Show()
    else
        popup._disclaimer:SetText("")
        popup._disclaimer:Hide()
    end

    -- Scale/resolution mismatch warning (red)
    local scaleWarnH = 0
    if opts.scaleWarning and opts.scaleWarning ~= "" then
        popup._scaleWarnLabel:ClearAllPoints()
        if opts.disclaimer and opts.disclaimer ~= "" then
            popup._scaleWarnLabel:SetPoint("TOP", popup._disclaimer, "BOTTOM", 0, -14)
        else
            popup._scaleWarnLabel:SetPoint("TOP", popup._msg, "BOTTOM", 0, -14)
        end
        popup._scaleWarnLabel:SetText(EllesmereUI.L(opts.scaleWarning))
        popup._scaleWarnLabel:Show()
        scaleWarnH = 16
    else
        popup._scaleWarnLabel:SetText("")
        popup._scaleWarnLabel:Hide()
    end
    -- Optional checkbox
    local cbH = 0
    if opts.checkbox then
        ShowPopupCheckbox(popup, opts.checkbox, 13 + 27 + 10)
        cbH = 28
    else
        popup._cbRow:Hide()
    end

    -- The base height affords roughly three message lines; a longer message or a
    -- disclaimer grows the popup by the measured overflow, so no text runs under
    -- the buttons. A secret metric (tainted M+ execution) counts as no overflow.
    local isv = issecretvalue
    local textH = popup._msg:GetStringHeight() or 0
    if isv and isv(textH) then textH = 0 end
    if opts.disclaimer then
        local discH = popup._disclaimer:GetStringHeight() or 0
        if isv and isv(discH) then discH = 0 end
        textH = textH + discH + 8
    end
    local overflowH = math.max(0, textH - 44)

    -- Optional type-to-confirm gate (lazy, like the macro overlay): the user must type the given
    -- word (case-insensitive) before confirm accepts clicks. NOT supported with confirmMacro/confirmClick (secure overlay clicks cannot be gated).
    local typeH = 0
    popup._typeGateOn = nil
    popup._padGate = nil
    -- Controller: the word cannot be typed, so the gate becomes a second press of confirm.
    local padGate = opts.typeToConfirm and EllesmereUI.PadInUse()
    if opts.typeToConfirm and not padGate then
        if not popup._typeRow then
            local row = CreateFrame("Frame", nil, popup)
            row:SetSize(220, 26)
            row:SetFrameLevel(popup:GetFrameLevel() + 2)
            local tLbl = MakeFont(row, 12, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
            tLbl:SetPoint("LEFT", row, "LEFT", 0, 0)
            local box = CreateFrame("EditBox", nil, row)
            box:SetSize(110, 26)
            box:SetPoint("RIGHT", row, "RIGHT", 0, 0)
            box:SetAutoFocus(false)
            box:SetFont(EllesmereUI.EXPRESSWAY or "Fonts\\FRIZQT__.TTF", 13, "")
            box:SetTextColor(1, 1, 1, 1)
            box:SetTextInsets(8, 8, 0, 0)
            box:SetMaxLetters(24)
            SolidTex(box, "BACKGROUND", 0.10, 0.10, 0.11, 0.9)
            EllesmereUI.MakeRoundedBorder(box, 1, 1, 1, 0.12)
            box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
            box:SetScript("OnTextChanged", function(self)
                if not popup._typeGateOn then return end
                local ok = strlower(strtrim(self:GetText() or "")) == popup._typeWant
                popup._typeGateOk = ok
                popup._confirmBtn:SetAlpha(ok and 1 or 0.3)
            end)
            box:SetScript("OnEnterPressed", function(self)
                -- The confirm runs first in the keypress, as a click on it
                -- would (a reload it asks for comes first), then the focus clears.
                if popup._typeGateOk then
                    local click = popup._confirmBtn:GetScript("OnClick")
                    if click then click(popup._confirmBtn) end
                end
                self:ClearFocus()
            end)
            row._label = tLbl
            row._box = box
            popup._typeRow = row
        end
        local row = popup._typeRow
        popup._typeGateOn = true
        popup._typeGateOk = false
        popup._typeWant = strlower(strtrim(tostring(opts.typeToConfirm)))
        row._label:SetText(string.format(EllesmereUI.L('Type "%s" to enable:'), tostring(opts.typeToConfirm)))
        row._box:SetText("")
        row:SetWidth(row._label:GetStringWidth() + 10 + 110)
        row:ClearAllPoints()
        row:SetPoint("BOTTOM", popup, "BOTTOM", 0, 13 + 27 + 10 + cbH)
        row:Show()
        typeH = 36
    elseif popup._typeRow then
        popup._typeRow._box:ClearFocus()
        popup._typeRow:Hide()
    end
    if padGate then
        local lbl = popup._padGateLbl
        if not lbl then
            lbl = MakeFont(popup, 12, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
            lbl:SetWidth(popup:GetWidth() - 60)
            lbl:SetJustifyH("CENTER")
            popup._padGateLbl = lbl
        end
        popup._typeGateOn = true
        popup._typeGateOk = false
        popup._padGate = true
        lbl:ClearAllPoints()
        lbl:SetPoint("BOTTOM", popup, "BOTTOM", 0, 13 + 27 + 10 + cbH + 6)
        lbl:SetText(EllesmereUI.Lf('Press "%1$s" twice to continue.', EllesmereUI.L(opts.confirmText or "Confirm")))
        lbl:Show()
        typeH = 36
    elseif popup._padGateLbl then
        popup._padGateLbl:Hide()
    end
    popup._panelPrompt = popup._typeGateOn and not padGate and IsPanelPrompt(opts)

    popup:SetHeight((popup._baseH or 176) + overflowH + scaleWarnH + cbH + typeH)
    -- A popup shown again keeps its layer seat: refit for the new height.
    popup._brd:Fit()
    popup._cancelBtn._lbl:SetText(EllesmereUI.L(opts.cancelText or "Cancel"))
    popup._confirmBtn._lbl:SetText(EllesmereUI.L(opts.confirmText or "Confirm"))
    -- onDismiss: called on escape/click-outside. Falls back to onCancel if not provided.
    popup._onCancel = opts.onDismiss or opts.onCancel or nil
    popup._modal = opts.modal and true or false
    -- This show's handle (returned below, for CloseConfirmPopup).
    local handle = {}
    popup._handle = handle

    LayoutPopupButtons(popup, opts.hideCancel, 16, 13)
    -- Controller cursor: its cancel press backs out through the visible Cancel,
    -- which is also its first stop, only when Cancel is what Escape does (not
    -- for a modal popup, which needs an answer, nor when onDismiss differs).
    if EllesmereUI.PadCP() then
        local backIsCancel = not (opts.hideCancel or opts.modal or opts.onDismiss)
        popup.CloseButton = backIsCancel and popup._cancelBtn or nil
        EllesmereUI.PadHint(popup._cancelBtn, "nodepriority", backIsCancel and 1 or false)
    end

    -- Reset hover states
    popup._cancelBtn._resetAnim()
    popup._confirmBtn._resetAnim()
    -- confirmDisabled: the confirm stays visible but dark and inert (the
    -- popup is pooled, so both states are re-asserted on every show).
    local confirmOff = opts.confirmDisabled and true or false
    popup._confirmBtn:SetAlpha((popup._typeGateOn or confirmOff) and 0.3 or 1)
    popup._confirmBtn:EnableMouse(not confirmOff)

    popup._cancelBtn:SetScript("OnClick", function()
        popup._dimmer:Hide()
        if opts.onCancel then opts.onCancel() end
    end)

    -- Action overlay: a protected action (confirmMacro: a macro text; confirmClick:
    -- a click on a Blizzard button) needs a hardware event routed through
    -- InsecureActionButtonTemplate, which acts only out of combat.
    if opts.confirmMacro or opts.confirmClick then
        if not popup._macroOverlay then
            local ov = CreateFrame("Button", "EUIConfirmMacroOverlay", popup._confirmBtn, "InsecureActionButtonTemplate")
            ov:SetAllPoints(popup._confirmBtn)
            ov:SetFrameLevel(popup._confirmBtn:GetFrameLevel() + 5)
            -- Mouse-up clicks only, and the attribute says so: left unset, the
            -- secure click handler follows the key-down CVar (on by default)
            -- and acts on the press, which an up-only button never delivers.
            ov:RegisterForClicks("AnyUp")
            ov:SetAttribute("useOnKeyDown", false)
            -- Forward hover visuals to the real button underneath
            ov:SetScript("OnEnter", function() popup._confirmBtn:GetScript("OnEnter")(popup._confirmBtn) end)
            ov:SetScript("OnLeave", function() popup._confirmBtn:GetScript("OnLeave")(popup._confirmBtn) end)
            -- confirmGate false: the action is dropped for this click. Cleared
            -- first, so a gate that raises leaves no action armed.
            ov:SetScript("PreClick", function(self)
                self:SetAttribute("type", nil)
                if not self._gate or self._gate() then self:SetAttribute("type", self._type) end
            end)
            -- Stored callback, not a new hook per ShowConfirmPopup call (they accumulate).
            ov:HookScript("OnClick", function()
                popup._dimmer:Hide()
                if ov._postAction then ov._postAction() end
            end)
            popup._macroOverlay = ov
        end
        local ov = popup._macroOverlay
        ov._type = opts.confirmMacro and "macro" or "click"
        ov:SetAttribute("macrotext", opts.confirmMacro)
        ov:SetAttribute("clickbutton", opts.confirmClick)
        ov._gate = opts.confirmGate
        ov._postAction = opts.onConfirm
        ov:Show()
        -- Hide the normal confirm click so it doesn't double-fire
        popup._confirmBtn:SetScript("OnClick", nil)
    else
        if popup._macroOverlay then
            popup._macroOverlay:Hide()
        end
        popup._confirmBtn:SetScript("OnClick", function()
            if opts.confirmDisabled then return end
            if popup._typeGateOn and not popup._typeGateOk then
                -- Controller gate: the first press arms, the second confirms.
                if popup._padGate then
                    popup._typeGateOk = true
                    popup._padArmT = GetTime()
                    popup._confirmBtn:SetAlpha(1)
                    popup._padGateLbl:SetText(EllesmereUI.L("Press again to confirm."))
                end
                return
            end
            -- Controller gate: a double tap or a bounced press is not a second press.
            if popup._padGate and GetTime() - (popup._padArmT or 0) < 0.5 then return end
            -- The callback runs before the popup closes, as Blizzard's own
            -- popups do, so a reload it asks for comes first in the click
            -- (RequestReload). The popup then closes only while it still
            -- shows this request: the callback may have opened the next one.
            if opts.onConfirm then opts.onConfirm(popup._cbChecked) end
            if popup._handle == handle then popup._dimmer:Hide() end
        end)
    end

    -- Counter-scale the popup to the options panel (same formula as its root frame, which may not exist yet); the dimmer stays at 1 so it still covers the full screen.
    popup:SetScale(GetPopupScale())


    popup._dimmer:Show()
    -- Controller cursor: move it into the popup (the safe button is its first stop).
    EllesmereUI.PadFocus(popup)
    return handle
end

-- Closes the confirm popup only while it still shows the request whose handle
-- ShowConfirmPopup returned (the popup is shared, so never another caller's
-- dialog), without running any of its callbacks.
function EllesmereUI:CloseConfirmPopup(handle)
    local popup = confirmPopup
    if handle and popup and popup._handle == handle then popup._dimmer:Hide() end
end

-- There is no beta-reset welcome popup or wipe gate (EllesmereUI:ShowWelcomePopup does not exist); manual reset lives in Global Settings > Reset.

-------------------------------------------------------------------------------
--  Scrollable Info Popup  (read-only content with custom scroll + close button)
--  Usage:  EllesmereUI:ShowInfoPopup({ title, content, width, height })
--          content is a plain string; the popup handles word-wrap and scrolling.
-------------------------------------------------------------------------------
local infoPopup

local function CreateInfoPopup()
    if infoPopup then return infoPopup end

    local POPUP_W, POPUP_H = 400, 310

    -- Dimmer
    local dimmer = CreateFrame("Frame", "EUIInfoDimmer", UIParent)
    EUI_NS.popupDimmers[#EUI_NS.popupDimmers + 1] = dimmer
    dimmer:SetFrameStrata("FULLSCREEN_DIALOG")
    dimmer:SetAllPoints(UIParent)
    dimmer:EnableMouse(true)
    dimmer:EnableMouseWheel(true)
    dimmer:SetScript("OnMouseWheel", function() end)
    dimmer:Hide()

    local dimTex = SolidTex(dimmer, "BACKGROUND", 0, 0, 0, 0.25)
    dimTex:SetAllPoints()

    -- Popup frame
    local popup = CreateFrame("Frame", "EUIInfoPopup", dimmer)
    popup:SetSize(POPUP_W, POPUP_H)
    popup:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:SetFrameLevel(dimmer:GetFrameLevel() + 10)
    popup:EnableMouse(true)

    local popBg = SolidTex(popup, "BACKGROUND", 0.077, 0.068, 0.058, 1)
    popBg:SetAllPoints()
    EllesmereUI.MakeRoundedBorder(popup, BORDER_COLOR.r, BORDER_COLOR.g, BORDER_COLOR.b, 0.15, popBg)

    -- Title
    local title = MakeFont(popup, 15, "", 1, 1, 1)
    title:SetPoint("TOP", popup, "TOP", 0, -20)
    popup._title = title

    -- Scroll frame
    local sf = CreateFrame("ScrollFrame", nil, popup)
    sf:SetPoint("TOPLEFT", popup, "TOPLEFT", 28, -50)
    sf:SetPoint("BOTTOMRIGHT", popup, "BOTTOMRIGHT", -20, 52)
    sf:SetFrameLevel(popup:GetFrameLevel() + 1)
    sf:EnableMouseWheel(true)

    local sc = CreateFrame("Frame", nil, sf)
    sc:SetWidth(sf:GetWidth() or (POPUP_W - 48))
    sc:SetHeight(1)
    sf:SetScrollChild(sc)

    -- Content FontString
    local contentFS = sc:CreateFontString(nil, "OVERLAY")
    contentFS:SetFont(EllesmereUI.EXPRESSWAY, 11, "")
    contentFS:SetTextColor(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, 0.80)
    contentFS:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, 0)
    contentFS:SetWidth((POPUP_W - 48) - 10)
    contentFS:SetJustifyH("LEFT")
    contentFS:SetWordWrap(true)
    contentFS:SetSpacing(3)
    popup._contentFS = contentFS

    local _, scrollTo = EllesmereUI.AttachSmoothScrollbar(sf)

    -- Close button
    local closeBtn = CreateFrame("Button", nil, popup)
    closeBtn:SetSize(100, 26)
    closeBtn:SetPoint("BOTTOM", popup, "BOTTOM", 0, 16)
    closeBtn:SetFrameLevel(popup:GetFrameLevel() + 2)
    EllesmereUI.MakeStyledButton(closeBtn, "Close", 11,
        EllesmereUI.RB_COLOURS, function() dimmer:Hide() end)
    -- Controller cursor: its cancel press closes through this button.
    if EllesmereUI.PadCP() then popup.CloseButton = closeBtn end

    -- Click dimmer to close
    dimmer:SetScript("OnMouseDown", function()
        if not popup:IsMouseOver() then dimmer:Hide() end
    end)

    -- Escape to close
    WirePopupEscape(popup, dimmer)

    -- Reset scroll on hide
    dimmer:HookScript("OnHide", function() scrollTo(0) end)

    popup._dimmer = dimmer
    popup._scrollFrame = sf
    popup._scrollChild = sc
    infoPopup = popup
    return popup
end

function EllesmereUI:ShowInfoPopup(opts)
    if EllesmereUI.HideWidgetTooltip then EllesmereUI.HideWidgetTooltip() end
    local popup = CreateInfoPopup()

    popup._title:SetText(EllesmereUI.L(opts.title or "Information"))
    popup._contentFS:SetText(EllesmereUI.L(opts.content) or "")

    -- Resize scroll child to fit content after a frame
    C_Timer.After(0.01, function()
        local h = popup._contentFS:GetStringHeight() or 100
        popup._scrollChild:SetHeight(h + 10)
    end)

    popup._dimmer:Show()
    -- Controller cursor: move it into the popup.
    EllesmereUI.PadFocus(popup)
end

-------------------------------------------------------------------------------
--  Custom Input Popup  (matches EllesmereUI aesthetic, with EditBox)
--  Usage:  EllesmereUI:ShowInputPopup({ title, message, placeholder, confirmText, cancelText, onConfirm, onCancel })
--          onConfirm receives the entered text as its first argument. A copy box for
--          a link: initialText + selectText (starts selected) + hideCancel (one button)
--          + allowEmpty (that button still closes it once the text is cut or deleted).
--          infoTooltip (string or function) adds a hover info badge left of the input;
--          infoTooltipOpts go to ShowWidgetTooltip, anchored to the popup frame.
--          preview(text) returns a preview line (under the input, below previewLabel,
--          in previewColor) and a hint line. complete(text, cursor) returns
--          items { text, label, desc, detail }, from, to: a suggestion list under the input
--          (Up/Down select, Tab inserts, Esc closes it). messageSize sets the message size,
--          messageColor { r, g, b[, a] } its color (a red note). warning adds an
--          orange line under the input, redWarning a red one below it. numeric takes digits
--          only. validate(text) runs on a confirm: a message it returns shows in red under
--          the input and keeps the popup open. checkbox (a label) adds a box above the
--          buttons, unchecked on each show; onConfirm then receives its state second.
--          money swaps the text box for gold/silver/copper boxes, onConfirm
--          then gets the total in copper. choices { { value, label } } adds a row
--          of buttons under the input, one picked (choice first); onConfirm then
--          receives the picked value third. outsidePanel = true: the caller is not
--          part of the settings window, so the popup stays when combat closes it
--          and when the profile changes (profileBound = true: that takes it down).
-------------------------------------------------------------------------------
local MONEY_ICONS = {
    "Interface\\MoneyFrame\\UI-GoldIcon",
    "Interface\\MoneyFrame\\UI-SilverIcon",
    "Interface\\MoneyFrame\\UI-CopperIcon",
}
-- Shown in place of the icons in Colorblind Mode
local MONEY_LETTERS = { GOLD_AMOUNT_SYMBOL, SILVER_AMOUNT_SYMBOL, COPPER_AMOUNT_SYMBOL }

-- opts.money: three number boxes with coin icons in the input frame (built on
-- first use). tab / shift-tab jumps between them.
local function BuildMoneyRow(popup)
    if popup._moneyRow then return end
    local row = CreateFrame("Frame", nil, popup._inputFrame)
    row:SetAllPoints()
    row:SetFrameLevel(popup._inputFrame:GetFrameLevel() + 1)
    local boxes, widths = {}, { 100, 36, 36 }
    local x = 12
    for i = 1, 3 do
        local eb = CreateFrame("EditBox", nil, row)
        eb:SetPoint("TOPLEFT", row, "TOPLEFT", x, -1)
        eb:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", x, 1)
        eb:SetWidth(widths[i])
        eb:SetFont(EllesmereUI.EXPRESSWAY, 11, "")
        eb:SetTextColor(1, 1, 1, 0.9)
        eb:SetJustifyH("RIGHT")
        eb:SetAutoFocus(false)
        eb:SetNumeric(true)
        eb:SetMaxLetters(i == 1 and 7 or 2)
        local zero = eb:CreateFontString(nil, "ARTWORK")
        zero:SetFont(EllesmereUI.EXPRESSWAY, 11, "")
        zero:SetTextColor(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a * 0.5)
        zero:SetPoint("RIGHT")
        zero:SetText("0")
        eb:SetScript("OnTextChanged", function(self) zero:SetShown((self:GetText() or "") == "") end)
        eb:SetScript("OnEnterPressed", function() popup._tryConfirm() end)
        eb:SetScript("OnEscapePressed", function()
            popup._dimmer:Hide()
            if popup._onCancel then popup._onCancel() end
        end)
        eb:SetScript("OnTabPressed", function()
            boxes[(i - 1 + (IsShiftKeyDown() and 2 or 1)) % 3 + 1]:SetFocus()
        end)
        local coin = row:CreateTexture(nil, "ARTWORK")
        coin:SetSize(13, 13)
        coin:SetPoint("LEFT", eb, "RIGHT", 4, 0)
        coin:SetTexture(MONEY_ICONS[i])
        local letter = row:CreateFontString(nil, "ARTWORK")
        letter:SetFont(EllesmereUI.EXPRESSWAY, 11, "")
        letter:SetTextColor(1, 1, 1, 0.9)
        letter:SetPoint("LEFT", eb, "RIGHT", 4, 0)
        letter:SetText(MONEY_LETTERS[i])
        eb._coin, eb._letter = coin, letter
        boxes[i] = eb
        x = x + widths[i] + 4 + 13 + 14
    end
    popup._moneyRow, popup._moneyBoxes = row, boxes
    -- silver and copper past 99 count as 99
    popup._moneyValue = function()
        local function N(eb) return tonumber(eb:GetText()) or 0 end
        return N(boxes[1]) * 10000 + math.min(N(boxes[2]), 99) * 100 + math.min(N(boxes[3]), 99)
    end
end

function EllesmereUI:ShowInputPopup(opts)
    if not self._inputPopup then
        local POPUP_W, POPUP_H = 390, 194

        local dimmer = CreateFrame("Frame", "EUIInputDimmer", UIParent)
        EUI_NS.popupDimmers[#EUI_NS.popupDimmers + 1] = dimmer
        dimmer:SetFrameStrata("FULLSCREEN_DIALOG")
        dimmer:SetAllPoints(UIParent)
        dimmer:EnableMouse(true)
        dimmer:EnableMouseWheel(true)
        dimmer:SetScript("OnMouseWheel", function() end)
        dimmer:Hide()

        local dimTex = SolidTex(dimmer, "BACKGROUND", 0, 0, 0, 0.25)
        dimTex:SetAllPoints()

        local popup = CreateFrame("Frame", "EUIInputPopup", dimmer)
        popup:SetSize(POPUP_W, POPUP_H)
        popup:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
        popup:SetFrameStrata("FULLSCREEN_DIALOG")
        popup:SetFrameLevel(dimmer:GetFrameLevel() + 10)

        local popBgFlat = SolidTex(popup, "BACKGROUND", 0.077, 0.068, 0.058, 1)
        popBgFlat:SetAllPoints()
        local popBgAtlas = popup:CreateTexture(nil, "BACKGROUND")
        popBgAtlas:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png")
        popBgAtlas:SetTexCoord(0.25, 1, 0, 0.75)
        popBgAtlas:SetAllPoints()
        popBgAtlas:Hide()
        local popBgOverlay = popup:CreateTexture(nil, "BACKGROUND", nil, 1)
        popBgOverlay:SetColorTexture(0, 0, 0, 0.6)
        popBgOverlay:SetAllPoints()
        popBgOverlay:Hide()
        popup._popBgFlat = popBgFlat
        popup._popBgAtlas = popBgAtlas
        popup._popBgOverlay = popBgOverlay

        popup._brd = EllesmereUI.MakeRoundedBorder(popup, BORDER_COLOR.r, BORDER_COLOR.g, BORDER_COLOR.b, 0.15, popBgFlat)
        EllesmereUI.RoundBody(popup, popBgAtlas)
        EllesmereUI.RoundBody(popup, popBgOverlay)

        local title = MakeFont(popup, 16, "", 1, 1, 1)
        title:SetPoint("TOP", popup, "TOP", 0, -20)
        popup._title = title

        -- Optional info badge left of the input (opts.infoTooltip): hover text only.
        local info = CreateFrame("Frame", nil, popup)
        PanelPP.Size(info, 14, 14)
        info:SetFrameLevel(popup:GetFrameLevel() + 3)
        info:EnableMouse(true)
        local infoIco = info:CreateTexture(nil, "OVERLAY")
        infoIco:SetAllPoints()
        infoIco:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-info.png")
        infoIco:SetVertexColor(1, 1, 1, 0.6)
        info:SetScript("OnEnter", function(self)
            infoIco:SetVertexColor(1, 1, 1, 1)
            if self._tip then
                self._tipShown = true
                EllesmereUI.ShowWidgetTooltip(self._tipOpts and popup or self, self._tip, self._tipOpts)
            end
        end)
        local function InfoLeave(self)
            infoIco:SetVertexColor(1, 1, 1, 0.6)
            if self._tipShown then
                self._tipShown = nil
                EllesmereUI.HideWidgetTooltip()
            end
        end
        info:SetScript("OnLeave", InfoLeave)
        -- Closing the popup under the cursor: drop the tooltip without relying on OnLeave.
        info:SetScript("OnHide", InfoLeave)
        info:Hide()
        popup._info = info

        local msg = MakeFont(popup, 12, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
        msg:SetPoint("TOP", title, "BOTTOM", 0, -8)
        msg:SetWidth(POPUP_W - 60)
        msg:SetJustifyH("CENTER")
        msg:SetWordWrap(true)
        msg:SetSpacing(4)
        popup._msg = msg

        local INPUT_W, INPUT_H = 270, 28
        local inputFrame = CreateFrame("Frame", nil, popup)
        inputFrame:SetSize(INPUT_W, INPUT_H)
        inputFrame:SetPoint("TOP", msg, "BOTTOM", 0, -12)
        inputFrame:SetFrameLevel(popup:GetFrameLevel() + 2)

        local iBg = SolidTex(inputFrame, "BACKGROUND", 0, 0, 0, 0.5)
        iBg:SetAllPoints()
        local iBrd = EllesmereUI.MakeRoundedBorder(inputFrame, 1, 1, 1, 0.2, iBg)

        -- Red flash animation for empty-input validation
        local FLASH_DUR = 0.7
        local flashElapsed = 0
        local flashing = false
        local flashFrame = CreateFrame("Frame", nil, inputFrame)
        flashFrame:Hide()
        flashFrame:SetScript("OnUpdate", function(self, elapsed)
            flashElapsed = flashElapsed + elapsed
            if flashElapsed >= FLASH_DUR then
                flashing = false
                self:Hide()
                iBrd:SetColor(1, 1, 1, 0.2)
                return
            end
            local t = flashElapsed / FLASH_DUR
            local r = lerp(0.9, 1, t)
            local g = lerp(0.15, 1, t)
            local b = lerp(0.15, 1, t)
            local a = lerp(0.7, 0.2, t)
            iBrd:SetColor(r, g, b, a)
        end)

        popup._flashEmpty = function()
            flashElapsed = 0
            flashing = true
            iBrd:SetColor(0.9, 0.15, 0.15, 0.7)
            flashFrame:Show()
            popup._focusInput()
        end

        local editBox = CreateFrame("EditBox", nil, inputFrame)
        editBox:SetPoint("TOPLEFT", 12, -1)
        editBox:SetPoint("BOTTOMRIGHT", -12, 1)
        editBox:SetFont(EllesmereUI.EXPRESSWAY, 11, "")
        editBox:SetTextColor(1, 1, 1, 0.9)
        editBox:SetAutoFocus(false)
        editBox:SetMaxLetters(30)

        local placeholder = editBox:CreateFontString(nil, "ARTWORK")
        placeholder:SetFont(EllesmereUI.EXPRESSWAY, 11, "")
        placeholder:SetTextColor(TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a * 0.5)
        placeholder:SetPoint("LEFT", editBox, "LEFT", 0, 0)
        popup._placeholder = placeholder

        editBox:SetScript("OnTextChanged", function(self)
            local text = self:GetText() or ""
            if text == "" then placeholder:Show() else placeholder:Hide() end
            if popup._statusShown then
                popup._statusShown = nil
                popup._statusLabel:SetText("")
            end
            if popup._maxCount then
                local count = strlenutf8 and strlenutf8(text) or #text
                popup._countLabel:SetText(count .. "/" .. popup._maxCount)
            end
            if popup._preview then popup._updatePreview(text) end
            if popup._complete then popup._updateSuggest(text) end
        end)
        -- Suggestion list keys (opts.complete): Up/Down move the selection, Tab
        -- inserts it. Same arrow handling as the panel's global search box.
        editBox:SetScript("OnTabPressed", function()
            if popup._suggest then popup._acceptSuggest() end
        end)
        editBox:SetScript("OnArrowPressed", function(_, key)
            if not popup._suggest then return end
            if key == "UP" then popup._stepSuggest(-1) elseif key == "DOWN" then popup._stepSuggest(1) end
        end)
        popup._editBox = editBox

        -- Optional warning text (shown below the input field)
        local warnLabel = MakeFont(popup, 10, nil, 1, 0.65, 0.2, 0.85)
        warnLabel:SetPoint("TOP", inputFrame, "BOTTOM", 0, -8)
        warnLabel:SetWidth(POPUP_W - 40)
        warnLabel:SetJustifyH("CENTER")
        warnLabel:SetWordWrap(true)
        warnLabel:SetSpacing(2)
        warnLabel:Hide()
        popup._warnLabel = warnLabel
        popup._inputFrame = inputFrame  -- store so reuse block can anchor against it
        PanelPP.Point(info, "RIGHT", inputFrame, "LEFT", -8, 0)

        -- A message from opts.validate, right under the input (each show anchors
        -- it); it clears when the text changes.
        local statusLabel = MakeFont(popup, 11, nil, 1, 0.3, 0.3, 1)
        statusLabel:SetWidth(POPUP_W - 40)
        statusLabel:SetJustifyH("CENTER")
        statusLabel:SetWordWrap(false)
        popup._statusLabel = statusLabel

        -- Optional checkbox (above the buttons, centred)
        MakePopupCheckbox(popup, POPUP_W - 60)

        -- Optional scale/resolution mismatch warning (red, shown below the orange warning)
        local scaleWarnLabel = MakeFont(popup, 10, nil, 1, 0.2, 0.2, 1)
        scaleWarnLabel:SetWidth(POPUP_W - 40)
        scaleWarnLabel:SetJustifyH("CENTER")
        scaleWarnLabel:SetWordWrap(true)
        scaleWarnLabel:SetSpacing(2)
        scaleWarnLabel:Hide()
        popup._scaleWarnLabel = scaleWarnLabel

        -- Optional extra button (shown above the input field, e.g. "Add Current Zone")
        local EXTRA_BTN_W, EXTRA_BTN_H = 160, 28
        local extraBtn = CreateFrame("Button", nil, popup)
        extraBtn:SetSize(EXTRA_BTN_W, EXTRA_BTN_H)
        extraBtn:SetPoint("TOP", inputFrame, "BOTTOM", 0, -6)
        extraBtn:SetFrameLevel(popup:GetFrameLevel() + 2)
        local extraBg = SolidTex(extraBtn, "BACKGROUND", 0, 0, 0, 0.5)
        extraBg:SetAllPoints()
        EllesmereUI.MakeRoundedBorder(extraBtn, 1, 1, 1, 0.25, extraBg)
        local extraLbl = MakeFont(extraBtn, 12, nil, 1, 1, 1)
        extraLbl:SetAlpha(0.6)
        extraLbl:SetPoint("CENTER")
        do
            local FADE_DUR = 0.1
            local progress, target = 0, 0
            local function Apply(t)
                extraLbl:SetTextColor(1, 1, 1, lerp(0.6, 0.9, t))
            end
            local function OnUpdate(self, elapsed)
                local dir = (target == 1) and 1 or -1
                progress = progress + dir * (elapsed / FADE_DUR)
                if (dir == 1 and progress >= 1) or (dir == -1 and progress <= 0) then
                    progress = target; self:SetScript("OnUpdate", nil)
                end
                Apply(progress)
            end
            extraBtn:SetScript("OnEnter", function(self) target = 1; self:SetScript("OnUpdate", OnUpdate) end)
            extraBtn:SetScript("OnLeave", function(self) target = 0; self:SetScript("OnUpdate", OnUpdate) end)
            extraBtn._resetAnim = function() progress = 0; target = 0; Apply(0); extraBtn:SetScript("OnUpdate", nil) end
        end
        extraBtn:Hide()
        popup._extraBtn = extraBtn
        popup._extraLbl = extraLbl

        local BTN_GAP = 16
        local BTN_Y = 18

        local EG = ELLESMERE_GREEN
        local cancelBtn = EllesmereUI.MakePopupButton(popup,
            "BOTTOMRIGHT", popup, "BOTTOM", -(BTN_GAP / 2), BTN_Y,
            1, 1, 1, 0.7,   1, 1, 1, 0.9,
            1, 1, 1, 0.5,   1, 1, 1, 0.6
        )
        local confirmBtn = EllesmereUI.MakePopupButton(popup,
            "BOTTOMLEFT", popup, "BOTTOM", BTN_GAP / 2, BTN_Y,
            EG.r, EG.g, EG.b, 0.9,   EG.r, EG.g, EG.b, 1,
            EG.r, EG.g, EG.b, 0.9,   EG.r, EG.g, EG.b, 1
        )

        popup._cancelBtn  = cancelBtn
        popup._confirmBtn = confirmBtn
        popup._btnGap, popup._btnY = BTN_GAP, BTN_Y

        popup:EnableMouse(true)
        dimmer:SetScript("OnMouseDown", function()
            if not popup:IsMouseOver() then
                dimmer:Hide()
                if popup._onCancel then popup._onCancel() end
            end
        end)

        WirePopupEscape(popup, dimmer)

        -- The one confirm path (the confirm button and Enter). A message from
        -- opts.validate keeps the popup open. The callback runs before the
        -- popup closes, so a reload it asks for comes first in the click or
        -- keypress (RequestReload); the popup closes only while it still shows
        -- the same request (the callback may have opened the next one).
        popup._tryConfirm = function()
            -- money boxes: total in copper, has to be more than zero
            if popup._money then
                local copper = popup._moneyValue()
                if copper <= 0 then popup._flashEmpty(); return end
                local shown, cb = popup._handle, popup._onConfirmCb
                if cb then cb(copper) end
                if popup._handle == shown then dimmer:Hide() end
                return
            end
            local txt = editBox:GetText()
            if not txt or (txt == "" and not popup._allowEmpty) then
                popup._flashEmpty()
                return
            end
            local err = popup._validate and popup._validate(txt)
            if err then
                popup._statusLabel:SetText(EllesmereUI.L(err))
                popup._statusShown = true
                popup._flashEmpty()
                return
            end
            if popup._closePicker then popup._closePicker() end
            local shown, cb = popup._handle, popup._onConfirmCb
            if cb then
                local choice = popup._choiceRow and popup._choiceRow:IsShown() and popup._choice
                if choice ~= nil and choice ~= false then
                    cb(txt, popup._cbRow:IsShown() and popup._cbChecked or nil, choice)
                elseif popup._cbRow:IsShown() then
                    cb(txt, popup._cbChecked)
                else
                    cb(txt)
                end
            end
            if popup._handle == shown then dimmer:Hide() end
        end
        confirmBtn:SetScript("OnClick", popup._tryConfirm)

        editBox:SetScript("OnEnterPressed", function()
            if popup._multiline then return end
            -- An open suggestion list takes Enter like Tab.
            if popup._suggest then popup._acceptSuggest(); return end
            popup._tryConfirm()
        end)
        editBox:SetScript("OnEscapePressed", function()
            -- An open suggestion list closes first.
            if popup._suggest then popup._closeSuggest(); return end
            dimmer:Hide()
            if popup._onCancel then popup._onCancel() end
        end)

        popup._focusInput = function()
            local box = popup._money and popup._moneyBoxes[1] or popup._editBox
            box:SetFocus()
            return box
        end

        popup._dimmer = dimmer
        self._inputPopup = popup
    end

    local popup = self._inputPopup

    -- Create-once singleton: its creation-time frame level loses to any FULLSCREEN_DIALOG
    -- frame born later (popup dimmers ~1-11, dropdown menus at 200), which then draws OVER
    -- this modal; re-raise on every show (descendants shift with the parent, keeping relative offsets).
    popup._dimmer:SetFrameLevel(300)

    -- Background style: flat (default) or modern Blizzard stone
    local modern = opts.modernBlizz
    popup._popBgFlat:SetShown(not modern)
    popup._popBgAtlas:SetShown(modern == true)
    popup._popBgOverlay:SetShown(modern == true)

    popup._title:SetText(EllesmereUI.L(opts.title or "Enter Name"))
    popup._info._tip = opts.infoTooltip
    popup._info._tipOpts = opts.infoTooltipOpts
    popup._info:SetShown(opts.infoTooltip ~= nil)
    -- Optional color swatch left of the input (opts.swatch = { get, onClick,
    -- tooltip }), built on its first use. It is painted from get() -> r, g, b
    -- as the popup shows and each time the caller's onClick(swatch, repaint)
    -- calls repaint(). The caller opens the color picker, and an open one
    -- closes with the popup: before a confirm runs its callback, and when the
    -- popup is dismissed (so the picker's own cancel comes first).
    local sw = opts.swatch
    if sw and not popup._swatch then
        local swatch = CreateFrame("Button", nil, popup)
        PanelPP.Size(swatch, 20, 20)
        PanelPP.Point(swatch, "RIGHT", popup._inputFrame, "LEFT", -8, 0)
        swatch:SetFrameLevel(popup:GetFrameLevel() + 3)
        local fill = SolidTex(swatch, "ARTWORK", 1, 1, 1, 1)
        fill:SetAllPoints()
        EllesmereUI.MakeRoundedBorder(swatch, 1, 1, 1, 0.9, fill)
        popup._paintSwatch = function()
            local o = popup._swatchOpts
            if not o then return end
            local r, g, b = o.get()
            fill:SetColorTexture(r or 1, g or 1, b or 1, 1)
        end
        popup._closePicker = function()
            local picker = popup._swatchOpts and EllesmereUI._colorPickerPopup
            if picker and picker:IsShown() then picker:Hide() end
        end
        swatch:SetScript("OnClick", function(self)
            local o = popup._swatchOpts
            if o and o.onClick then o.onClick(self, popup._paintSwatch) end
        end)
        swatch:SetScript("OnEnter", function(self)
            local o = popup._swatchOpts
            if o and o.tooltip then
                self._tipShown = true
                EllesmereUI.ShowWidgetTooltip(self, EllesmereUI.L(o.tooltip))
            end
        end)
        local function SwatchLeave(self)
            if self._tipShown then
                self._tipShown = nil
                EllesmereUI.HideWidgetTooltip()
            end
        end
        swatch:SetScript("OnLeave", SwatchLeave)
        swatch:SetScript("OnHide", SwatchLeave)
        popup._dimmer:HookScript("OnHide", popup._closePicker)
        popup._swatch = swatch
    end
    popup._swatchOpts = sw
    if popup._swatch then
        popup._swatch:SetShown(sw ~= nil)
        if sw then popup._paintSwatch() end
        -- The info badge steps left of a shown swatch
        popup._info:ClearAllPoints()
        PanelPP.Point(popup._info, "RIGHT", sw and popup._swatch or popup._inputFrame, "LEFT", -8, 0)
    end
    popup._msg:SetText(EllesmereUI.L(opts.message or ""))
    popup._placeholder:SetText(EllesmereUI.L(opts.placeholder or "Enter name..."))
    popup._cancelBtn._lbl:SetText(EllesmereUI.L(opts.cancelText or "Cancel"))
    popup._confirmBtn._lbl:SetText(EllesmereUI.L(opts.confirmText or "Save"))
    LayoutPopupButtons(popup, opts.hideCancel, popup._btnGap, popup._btnY)
    popup._selectText = opts.selectText == true
    popup._onCancel = opts.onDismiss or opts.onCancel or nil
    popup._onConfirmCb = opts.onConfirm or nil
    -- This show's request: a confirm closes the popup only while it still shows it.
    popup._handle = {}
    popup._profileBound = IsProfileBound(opts)
    popup._panelPrompt = IsPanelPrompt(opts)
    popup._allowEmpty = opts.allowEmpty == true
    popup._multiline = opts.multiline == true
    popup._validate = opts.validate
    popup._money = opts.money == true
    if popup._money then
        BuildMoneyRow(popup)
        local blind = C_CVar.GetCVarBool("colorblindMode")
        for _, eb in ipairs(popup._moneyBoxes) do
            eb:SetText("")
            eb._coin:SetShown(not blind)
            eb._letter:SetShown(blind)
        end
    end
    if popup._moneyRow then popup._moneyRow:SetShown(popup._money) end
    popup._editBox:SetShown(not popup._money)
    popup._statusShown = nil
    popup._statusLabel:SetText("")

    popup._editBox:SetNumeric(opts.numeric == true)
    popup._editBox:SetMaxLetters(opts.maxLetters or 30)
    popup._editBox:SetMultiLine(popup._multiline)
    popup._editBox:SetJustifyV(popup._multiline and "TOP" or "MIDDLE")
    popup._inputFrame:SetHeight(opts.inputHeight or 28)
    popup._editBox:ClearAllPoints()
    popup._editBox:SetPoint("TOPLEFT", popup._inputFrame, "TOPLEFT", 12, popup._multiline and -8 or -1)
    -- A multi-line box keeps the letter count inside its bottom-right corner,
    -- under the text; a single-line box has no room under its text, so its
    -- count sits beside its right edge and the box keeps its full height.
    local countInside = opts.showCount and popup._multiline
    popup._editBox:SetPoint("BOTTOMRIGHT", popup._inputFrame, "BOTTOMRIGHT", -12, countInside and 18 or 1)
    popup._placeholder:ClearAllPoints()
    if popup._multiline then
        popup._placeholder:SetPoint("TOPLEFT", popup._editBox, "TOPLEFT", 0, -1)
    else
        popup._placeholder:SetPoint("LEFT", popup._editBox, "LEFT", 0, 0)
    end
    if opts.showCount and not popup._countLabel then
        popup._countLabel = MakeFont(popup._inputFrame, 9, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
    end
    popup._maxCount = opts.showCount and (opts.maxLetters or 0) or nil
    if popup._countLabel then
        popup._countLabel:SetShown(popup._maxCount and popup._maxCount > 0)
        popup._countLabel:ClearAllPoints()
        if countInside then
            popup._countLabel:SetPoint("BOTTOMRIGHT", popup._inputFrame, "BOTTOMRIGHT", -8, 5)
        else
            popup._countLabel:SetPoint("LEFT", popup._inputFrame, "RIGHT", 8, 0)
        end
    end
    popup._msg:SetFont(EllesmereUI.EXPRESSWAY, opts.messageSize or 12, "")
    local mc = opts.messageColor or TEXT_DIM
    popup._msg:SetTextColor(mc.r, mc.g, mc.b, mc.a or 1)
    -- Optional preview block under the input (opts.preview), centred, one line
    -- each at a fixed height so typing never re-lays out the popup; the
    -- suggestion list (opts.complete) floats over it.
    local belowH = 0
    popup._preview, popup._complete = opts.preview, opts.complete
    if (opts.preview or opts.complete) and not popup._previewValue then
        local inputW = popup._inputFrame:GetWidth()
        local div = SolidTex(popup, "ARTWORK", 1, 1, 1, 0.1)
        PanelPP.Size(div, inputW, 1)
        PanelPP.Point(div, "TOP", popup._inputFrame, "BOTTOM", 0, -10)
        local label = MakeFont(popup, 10, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
        label:SetPoint("TOP", div, "BOTTOM", 0, -6)
        local value = MakeFont(popup, 12, nil, 1, 1, 1, 1)
        value:SetPoint("TOP", label, "BOTTOM", 0, -3)
        value:SetWidth(popup:GetWidth() - 40)
        value:SetJustifyH("CENTER")
        value:SetWordWrap(false)
        local hint = MakeFont(popup, 10, nil, 1, 0.65, 0.2, 0.85)
        hint:SetPoint("TOP", value, "BOTTOM", 0, -4)
        hint:SetWidth(popup:GetWidth() - 40)
        hint:SetJustifyH("CENTER")
        hint:SetWordWrap(false)
        popup._previewDiv, popup._previewLabelFS, popup._previewValue, popup._hintLabel = div, label, value, hint
        popup._updatePreview = function(text)
            local line, note = popup._preview(text)
            value:SetText(line or "")
            hint:SetText(note or "")
        end

        -- Suggestion list: up to ROWS entries (the window follows the
        -- selection or the mouse wheel), each with its description and the
        -- sample on the right, a scrollbar when more entries exist, and a key
        -- legend.
        local ROWS, ROW_H = 6, 16
        local dd = CreateFrame("Frame", nil, popup)
        dd:SetFrameLevel(popup:GetFrameLevel() + 20)
        dd:SetPoint("TOPLEFT", popup._inputFrame, "BOTTOMLEFT", 0, -2)
        dd:SetWidth(inputW)
        -- Full height up front: the outline's body mask (shared by the rows) is
        -- shaped once here and keeps that radius for every later row count.
        dd:SetHeight(ROWS * ROW_H + 21)
        dd:EnableMouse(true)
        local ddBg = SolidTex(dd, "BACKGROUND", 0.04, 0.035, 0.03, 0.97)
        ddBg:SetAllPoints()
        dd._brd = EllesmereUI.MakeRoundedBorder(dd, 1, 1, 1, 0.2, ddBg)
        local rows = {}
        for i = 1, ROWS do
            local row = CreateFrame("Button", nil, dd)
            row:SetHeight(ROW_H)
            row:SetPoint("TOPLEFT", dd, "TOPLEFT", 1, -1 - (i - 1) * ROW_H)
            row:SetPoint("TOPRIGHT", dd, "TOPRIGHT", -1, -1 - (i - 1) * ROW_H)
            row._sel = SolidTex(row, "BACKGROUND", 1, 1, 1, 0.18)
            row._sel:SetAllPoints()
            -- The list's shape: the first row keeps its round corners.
            row._sel:AddMaskTexture(dd._brd.bodyMask)
            row._bar = SolidTex(row, "ARTWORK", 1, 1, 1, 1)
            row._bar:AddMaskTexture(dd._brd.bodyMask)
            row._bar:SetPoint("TOPLEFT"); row._bar:SetPoint("BOTTOMLEFT")
            PanelPP.Width(row._bar, 2)
            row._key = MakeFont(row, 11, nil, 1, 1, 1, 0.9)
            row._key:SetPoint("LEFT", row, "LEFT", 8, 0)
            row._detail = MakeFont(row, 10, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
            row._detail:SetPoint("RIGHT", row, "RIGHT", -8, 0)
            row._desc = MakeFont(row, 10, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
            row._desc:SetPoint("LEFT", row, "LEFT", 104, 0)
            row._desc:SetPoint("RIGHT", row._detail, "LEFT", -8, 0)
            row._desc:SetJustifyH("LEFT")
            row._desc:SetWordWrap(false)
            row:SetScript("OnClick", function(self)
                local sg = popup._suggest
                if sg then sg.sel = sg.offset + self._index; popup._acceptSuggest() end
            end)
            rows[i] = row
        end
        -- Scrollbar in the house look (AttachSmoothScrollbar's alphas), sized
        -- to the row window, on its own frame so it draws above the rows.
        local bar = CreateFrame("Frame", nil, dd)
        bar:SetFrameLevel(dd:GetFrameLevel() + 5)
        bar:SetPoint("TOPRIGHT", dd, "TOPRIGHT", -2, -2)
        PanelPP.Size(bar, 3, ROWS * ROW_H - 2)
        local track = SolidTex(bar, "ARTWORK", 1, 1, 1, 0.02)
        track:SetAllPoints()
        local thumb = SolidTex(bar, "OVERLAY", 1, 1, 1, 0.27)
        PanelPP.Width(thumb, 3)
        local legend = MakeFont(dd, 10, nil, TEXT_DIM.r, TEXT_DIM.g, TEXT_DIM.b, TEXT_DIM.a)
        legend:SetText(EllesmereUI.L("Up/Down: select   Tab/Enter: insert   Esc: close"))
        local legendDiv = SolidTex(dd, "ARTWORK", 1, 1, 1, 0.1)
        legendDiv:SetHeight(1)
        dd:Hide()
        popup._suggestDD = dd

        local function Render()
            local sg, EGC = popup._suggest, EllesmereUI.ELLESMERE_GREEN
            local n = math.min(#sg.items, ROWS)
            for i = 1, ROWS do
                local row, item = rows[i], sg.items[sg.offset + i]
                if i <= n and item then
                    row._index = i
                    row._key:SetText(item.label)
                    row._desc:SetText(item.desc or "")
                    row._detail:SetText(item.detail or "")
                    local on = sg.offset + i == sg.sel
                    if on then
                        row._sel:SetColorTexture(EGC.r, EGC.g, EGC.b, 0.18)
                        row._bar:SetColorTexture(EGC.r, EGC.g, EGC.b, 1)
                    end
                    row._sel:SetShown(on)
                    row._bar:SetShown(on)
                    row:Show()
                else
                    row:Hide()
                end
            end
            local total = #sg.items
            local more = total > ROWS
            track:SetShown(more)
            thumb:SetShown(more)
            if more then
                local trackH = ROWS * ROW_H - 2
                local thumbH = math.max(12, trackH * ROWS / total)
                thumb:SetHeight(thumbH)
                thumb:ClearAllPoints()
                thumb:SetPoint("TOPRIGHT", track, "TOPRIGHT", 0,
                    -math.floor((trackH - thumbH) * sg.offset / (total - ROWS) + 0.5))
            end
            legendDiv:ClearAllPoints()
            legendDiv:SetPoint("TOPLEFT", dd, "TOPLEFT", 1, -1 - n * ROW_H)
            legendDiv:SetPoint("TOPRIGHT", dd, "TOPRIGHT", -1, -1 - n * ROW_H)
            legend:ClearAllPoints()
            legend:SetPoint("TOPLEFT", legendDiv, "BOTTOMLEFT", 7, -4)
            dd:SetHeight(n * ROW_H + 21)
            dd._brd:Fit()
            dd:Show()
        end
        -- A click outside the list closes it (the panel search's pattern):
        -- listened to only while the list is shown.
        local clickOff = CreateFrame("Frame")
        clickOff:SetScript("OnEvent", function()
            if not dd:IsMouseOver() and not popup._editBox:IsMouseOver() then popup._closeSuggest() end
        end)
        dd:SetScript("OnShow", function() clickOff:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
        dd:SetScript("OnHide", function() clickOff:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
        -- The wheel moves the window only; the selection stays and the arrow
        -- keys bring it back into view.
        dd:EnableMouseWheel(true)
        dd:SetScript("OnMouseWheel", function(_, delta)
            local sg = popup._suggest
            if not sg then return end
            local off = math.max(0, math.min(#sg.items - ROWS, sg.offset - delta))
            if off ~= sg.offset then sg.offset = off; Render() end
        end)

        popup._closeSuggest = function()
            popup._suggest = nil
            dd:Hide()
        end
        popup._stepSuggest = function(d)
            local sg = popup._suggest
            local n = #sg.items
            sg.sel = (sg.sel - 1 + d) % n + 1
            if sg.sel <= sg.offset then sg.offset = sg.sel - 1
            elseif sg.sel > sg.offset + ROWS then sg.offset = sg.sel - ROWS end
            Render()
        end
        popup._acceptSuggest = function()
            local sg, eb = popup._suggest, popup._editBox
            local item = sg.items[sg.sel]
            local text = eb:GetText() or ""
            local new = text:sub(1, sg.from - 1) .. item.text .. text:sub(sg.to + 1)
            popup._closeSuggest()
            eb:SetText(new)
            eb:SetFocus()
            eb:SetCursorPosition(sg.from - 1 + #item.text)
            popup._updateSuggest(new)
        end
        popup._updateSuggest = function(text)
            local items, from, to = popup._complete(text, popup._editBox:GetCursorPosition())
            if not items then popup._closeSuggest(); return end
            popup._suggest = { items = items, from = from, to = to, sel = 1, offset = 0 }
            Render()
        end
    end
    if popup._previewValue then
        local pv = opts.preview ~= nil
        popup._previewDiv:SetShown(pv)
        popup._previewLabelFS:SetShown(pv)
        popup._previewValue:SetShown(pv)
        popup._hintLabel:SetShown(pv)
        popup._closeSuggest()
        if pv then
            popup._previewLabelFS:SetText(opts.previewLabel or "")
            local c = opts.previewColor
            popup._previewValue:SetTextColor(c and c.r or 1, c and c.g or 1, c and c.b or 1, 1)
            belowH = 32
        end
    end
    local initText = opts.initialText or ""
    popup._editBox:SetText(initText)
    if opts.preview then popup._updatePreview(initText) end
    if popup._maxCount then
        local count = strlenutf8 and strlenutf8(initText) or #initText
        popup._countLabel:SetText(count .. "/" .. popup._maxCount)
    end
    if initText == "" then popup._placeholder:Show() else popup._placeholder:Hide() end

    popup._cancelBtn._resetAnim()
    popup._confirmBtn._resetAnim()

    -- Optional choice row under the input (and a preview block). It takes the
    -- space the popup leaves under the input, so the popup grows by less.
    local choiceH = 0
    if opts.choices then
        ShowPopupChoices(popup, opts.choices, opts.choice, -8 - belowH)
        belowH = belowH + 30
        choiceH = -30
    elseif popup._choiceRow then
        popup._choiceRow:Hide()
    end

    -- The validate status line sits under the input (and a preview block); the
    -- blocks below it move down by its height.
    local statusH = opts.validate and 16 or 0
    popup._statusLabel:ClearAllPoints()
    popup._statusLabel:SetPoint("TOP", popup._inputFrame, "BOTTOM", 0, -6 - belowH)
    belowH = belowH + statusH

    -- Extra button (e.g. "Add Current Zone")
    local extraH = 0
    if opts.extraButton then
        popup._extraLbl:SetText(opts.extraButton.text or "Extra")
        popup._extraBtn._resetAnim()
        popup._extraBtn:SetScript("OnClick", function()
            if opts.extraButton.onClick then opts.extraButton.onClick(popup._editBox) end
        end)
        -- Below the preview block when there is one.
        popup._extraBtn:ClearAllPoints()
        popup._extraBtn:SetPoint("TOP", popup._inputFrame, "BOTTOM", 0, -6 - belowH)
        popup._extraBtn:Show()
        extraH = 26
    else
        popup._extraBtn:Hide()
    end

    -- Optional checkbox above the buttons
    local cbH = 0
    if opts.checkbox then
        ShowPopupCheckbox(popup, opts.checkbox, popup._btnY + 27 + 10)
        cbH = 28
    else
        popup._cbRow:Hide()
    end

    -- Optional warning text below the input field
    local warnH = 0
    if opts.warning and opts.warning ~= "" then
        popup._warnLabel:ClearAllPoints()
        popup._warnLabel:SetPoint("TOP", popup._inputFrame, "BOTTOM", 0, -18 - belowH)
        popup._warnLabel:SetText(opts.warning)
        popup._warnLabel:Show()
        warnH = 24
    else
        popup._warnLabel:SetText("")
        popup._warnLabel:Hide()
    end

    -- Optional red warning (redWarning; scaleWarning, its first use, a
    -- scale/resolution mismatch), below the orange one
    local scaleWarnH = 0
    local redWarning = opts.redWarning or opts.scaleWarning
    if redWarning and redWarning ~= "" then
        popup._scaleWarnLabel:ClearAllPoints()
        if opts.warning and opts.warning ~= "" then
            popup._scaleWarnLabel:SetPoint("TOP", popup._warnLabel, "BOTTOM", 0, -14)
        else
            popup._scaleWarnLabel:SetPoint("TOP", popup._inputFrame, "BOTTOM", 0, -18 - belowH)
        end
        popup._scaleWarnLabel:SetText(EllesmereUI.L(redWarning))
        popup._scaleWarnLabel:Show()
        scaleWarnH = 30
    else
        popup._scaleWarnLabel:SetText("")
        popup._scaleWarnLabel:Hide()
    end

    popup:SetHeight(194 + math.max(0, (opts.inputHeight or 28) - 28) + extraH + warnH + scaleWarnH + belowH + cbH + choiceH)
    popup._brd:Fit()

    popup._cancelBtn:SetScript("OnClick", function()
        popup._dimmer:Hide()
        if opts.onCancel then opts.onCancel() end
    end)
    -- Controller cursor: its cancel press backs out through Cancel only when
    -- Cancel shows and is what Escape does (onDismiss differs from it).
    if EllesmereUI.PadCP() then
        popup.CloseButton = (not (opts.onDismiss or opts.hideCancel)) and popup._cancelBtn or nil
    end

    popup._dimmer:Show()
    C_Timer.After(0.05, function()
        local box = popup._focusInput()
        if popup._selectText then box:HighlightText() end
    end)
end

-------------------------------------------------------------------------------
--  Quantity window (the Bags stack splitter, Blizzard Skins+' Merchant Bulk
--  Buy): a small window over a button with a title, a close button,
--  - [amount] + and "/ max", an optional text line and a row of action
--  buttons. Amounts are whole steps from one step up to the max (0 while not
--  even one step fits); Shift on -/+ moves by the range's shiftStep when set.
--  Built once per caller, dressed by opts.skin, refilled on every use:
--    d:SetRange(step, max[, shiftStep]), d:SetValue(n), d:Current(),
--    d:Open(owner[, xOffset]), d:FocusInput(); d._eb, d._extra, d._buttons[key].
--    d._title, d._minus and d._plus are available for visual layout.
--  opts: name, width, height, title, editWidth, maxLetters, extraLine, maxFormat,
--    buttons = { { key, label, width, height, point ("BOTTOMLEFT", "BOTTOM" or
--    "BOTTOMRIGHT"), onClick, tooltip (text, or a function read on every
--    hover), tooltipOpts (ShowWidgetTooltip's opts), primary } }, onEnter, onChange(n),
--    onShow, onHide, skin = { frame(d), font(fs, size), button(parent, w, h,
--    label) -> button, editBox(eb), close(btn) }.
-------------------------------------------------------------------------------
function EllesmereUI.CreateQuantityDialog(opts)
    local skin = opts.skin
    local d = CreateFrame("Frame", opts.name, UIParent)
    d:SetFrameStrata("DIALOG")
    d:SetSize(opts.width, opts.height)
    d:SetClampedToScreen(true)
    d:EnableMouse(true)
    d:EnableMouseWheel(true)
    d:Hide()
    d._step, d._max = 1, 1
    skin.frame(d)

    local title = d:CreateFontString(nil, "OVERLAY")
    skin.font(title, 13)
    title:SetPoint("TOPLEFT", d, "TOPLEFT", 10, -9)
    title:SetTextColor(1, 1, 1, 0.9)
    title:SetText(opts.title)

    local close = CreateFrame("Button", nil, d)
    skin.close(close)
    close:SetScript("OnClick", function() d:Hide() end)
    -- Controller cursor: Cancel finds the window's close button.
    if EllesmereUI.PadCP() then d.CloseButton = close end

    local eb = CreateFrame("EditBox", nil, d)
    local function Clamped(n)
        if d._max < d._step then return 0 end
        return Clamp(math.floor(n / d._step) * d._step, d._step, d._max)
    end
    function d:Current() return Clamped(eb:GetNumber() or 0) end
    function d:SetValue(n)
        n = Clamped(n)
        eb:SetText(tostring(n))
        eb:SetCursorPosition(#eb:GetText())
        if opts.onChange then opts.onChange(n) end
    end
    function d:SetRange(step, top, shiftStep)
        d._step, d._max, d._shiftStep = math.max(step or 1, 1), top, shiftStep
        if opts.maxFormat then
            d._maxLbl:SetFormattedText(opts.maxFormat, top)
        else
            d._maxLbl:SetText("/ " .. top)
        end
    end
    local function Nudge(dir)
        d:SetValue(d:Current() + dir * ((IsShiftKeyDown() and d._shiftStep) or d._step))
    end

    local minus = skin.button(d, 22, 22, "-")
    minus:SetPoint("TOPLEFT", d, "TOPLEFT", 10, -30)
    minus:SetScript("OnClick", function() Nudge(-1) end)

    eb:SetSize(opts.editWidth or 56, 22)
    eb:SetPoint("LEFT", minus, "RIGHT", 4, 0)
    eb:SetAutoFocus(false)
    eb:SetNumeric(true)
    eb:SetMaxLetters(opts.maxLetters or 5)
    eb:SetTextColor(1, 1, 1, 1)
    eb:SetJustifyH("CENTER")
    eb:SetTextInsets(4, 4, 0, 0)
    skin.editBox(eb)
    eb:SetScript("OnTextChanged", function(self, userInput)
        if not userInput then return end
        if self:GetNumber() > d._max then
            d:SetValue(d._max)
        elseif opts.onChange then
            opts.onChange(d:Current())
        end
    end)
    eb:SetScript("OnEditFocusLost", function()
        if d:IsShown() then d:SetValue(d:Current()) end
    end)
    eb:SetScript("OnEnterPressed", function() if opts.onEnter then opts.onEnter() end end)
    eb:SetScript("OnEscapePressed", function() d:Hide() end)
    -- Controller cursor: the -/+ buttons cover the amount, so no on-screen
    -- keyboard for this box.
    EllesmereUI.PadHint(eb, "hidekeyboard")
    d._eb = eb

    local plus = skin.button(d, 22, 22, "+")
    plus:SetPoint("LEFT", eb, "RIGHT", 4, 0)
    plus:SetScript("OnClick", function() Nudge(1) end)

    local maxLbl = d:CreateFontString(nil, "OVERLAY")
    skin.font(maxLbl, 12)
    maxLbl:SetPoint("LEFT", plus, "RIGHT", 8, 0)
    maxLbl:SetTextColor(0.7, 0.7, 0.7, 1)
    d._maxLbl = maxLbl

    if opts.extraLine then
        local line = d:CreateFontString(nil, "OVERLAY")
        skin.font(line, 12)
        line:SetPoint("TOPLEFT", minus, "BOTTOMLEFT", 0, -9)
        line:SetPoint("RIGHT", d, "RIGHT", -10, 0)
        line:SetJustifyH("LEFT")
        line:SetWordWrap(false)
        line:SetTextColor(1, 1, 1, 0.9)
        d._extra = line
    end

    d._buttons = {}
    for _, spec in ipairs(opts.buttons) do
        local b = skin.button(d, spec.width, spec.height, spec.label)
        local p = spec.point
        b:SetPoint(p, d, p, (p == "BOTTOMLEFT" and 10) or (p == "BOTTOMRIGHT" and -10) or 0, 10)
        b:SetScript("OnClick", spec.onClick)
        if spec.tooltip then
            b:HookScript("OnEnter", function() EllesmereUI.ShowWidgetTooltip(b, spec.tooltip, spec.tooltipOpts) end)
            b:HookScript("OnLeave", function() EllesmereUI.HideWidgetTooltip() end)
        end
        d._buttons[spec.key] = b
        if spec.primary then d._primary = b end
    end

    d:SetScript("OnMouseWheel", function(_, delta) Nudge(delta > 0 and 1 or -1) end)
    d:SetScript("OnShow", function() if opts.onShow then opts.onShow() end end)
    d:SetScript("OnHide", function()
        eb:ClearFocus()
        if opts.onHide then opts.onHide() end
    end)
    EllesmereUI.RegisterEscapeClose(d)

    function d:Open(owner, xOffset)
        d:ClearAllPoints()
        d:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", xOffset or -4, 6)
        d:Show()
    end
    -- Keyboard on the amount, or, with a controller cursor on screen, the
    -- cursor on the primary button (focus would raise the on-screen keyboard).
    function d:FocusInput()
        if EllesmereUI.PadCursorShown() then
            EllesmereUI.PadFocus(d._primary)
        else
            eb:SetFocus()
            eb:HighlightText()
        end
    end
    d._title, d._minus, d._plus = title, minus, plus
    return d
end

EllesmereUI.QuantityDialogHasLayoutControls = true

-- Blizzard's StackSplitFrame when it is open on owner and ours to take over:
-- returns its max. Not when a key is still held in it (its OnHide replays key
-- releases through RunBinding, which must not run from our code), nor under
-- WoW Forever's Gamepad interface style (the popup is part of the controller
-- navigation).
function EllesmereUI.StackSplitFor(owner)
    local ssf = StackSplitFrame
    if not ssf or not ssf:IsShown() or ssf.owner ~= owner then return nil end
    if ssf.down and next(ssf.down) then return nil end
    if EllesmereUI.PadGamepadUI() then return nil end
    return ssf.maxStack or 0
end

-- Takes Blizzard's StackSplitFrame away once StackSplitFor said yes: Hide
-- only, no field writes on Blizzard's popup. Its OnHide runs under this call
-- and writes owner.hasStackSplit = 0 onto the button it was open on.
function EllesmereUI.TakeStackSplit()
    StackSplitFrame:Hide()
end
-- The 3D portrait performance warning, shown until confirmed once (account-
-- wide, EllesmereUIDB.dismissed3DWarning). Returns true when it asked
-- (onConfirm runs on Enable, Cancel refreshes the page), false when it was
-- already dismissed and the caller applies the pick itself. The one copy:
-- Unit Frames and Raid & Party Frames options both ask through it.
-- undo (optional) { frame, after }: Enable records onConfirm as one options
-- undo step over the profile on that row (the click itself wrote nothing).
function EllesmereUI.Ask3DPortraits(onConfirm, undo)
    if EllesmereUIDB and EllesmereUIDB.dismissed3DWarning then return false end
    local undoDo = undo and EllesmereUI._UndoDo
    EllesmereUI:ShowConfirmPopup({
        title       = "3D Portraits",
        message     = "3D portraits may cause a slight loss in performance efficiency. Do you want to enable them?",
        confirmText = "Enable",
        cancelText  = "Cancel",
        undoOwnStep = undoDo and true or nil,
        onConfirm   = function()
            if not EllesmereUIDB then EllesmereUIDB = {} end
            EllesmereUIDB.dismissed3DWarning = true
            if undoDo then
                undoDo(undo.frame, nil, nil, true, undo.after, onConfirm)
            else
                onConfirm()
            end
        end,
        onCancel    = function() EllesmereUI:RefreshPage() end,
    })
    return true
end

-------------------------------------------------------------------------------
--  EllesmereUI.BuildCopyLink(parent, opts): a link to copy, the way the 12.1
--  launch video showed one. A dark well holds a read-only box with the URL in
--  link blue: a click selects all of it, and typing, pasting or cutting puts
--  it back. A hint under the well turns into a copied note in the accent on
--  Ctrl+C. opts.badge adds a play badge left of the well. opts: width (the
--  well's, 400), font, create (the CreateFrame to use: an options page passes
--  its pool's), gen (a pooled box's generation reader, so a select deferred a
--  frame skips a box dressed again since), onEscape (Escape in the box; else
--  it only lets go of the keyboard). Returns { well, hint, badge, SetURL(url),
--  height } (height: the well, the gap and the hint). Built once per caller
--  build; SetURL fills it and resets the hint.
-------------------------------------------------------------------------------
function EllesmereUI.BuildCopyLink(parent, opts)
    opts = opts or {}
    local Make = opts.create or CreateFrame
    local FONT = opts.font or EllesmereUI._font or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
    local EG = EllesmereUI.ELLESMERE_GREEN
    local link = { height = 34 + 8 + 12 }

    local well = Make("Frame", nil, parent)
    well:SetFrameLevel(parent:GetFrameLevel() + 2)
    PanelPP.Size(well, opts.width or 400, 34)
    local wbg = well:CreateTexture(nil, "BACKGROUND")
    wbg:SetAllPoints()
    wbg:SetColorTexture(0.045, 0.035, 0.027, 1)
    -- Neutral border: the link-blue text carries the "this is the link" read.
    EllesmereUI.MakeRoundedBorder(well, 1, 1, 1, 0.22, wbg)
    link.well = well

    local hint = parent:CreateFontString(nil, "OVERLAY")
    hint:SetFont(FONT, 11, "")
    hint:SetJustifyH("CENTER")
    PanelPP.Point(hint, "TOP", well, "BOTTOM", 0, -8)
    link.hint = hint
    local function Hint()
        hint:SetText(EllesmereUI.L("Click the link, then Ctrl+C to copy it"))
        hint:SetTextColor(1, 1, 1, 0.45)
    end

    if opts.badge then
        local badge = Make("Frame", nil, parent)
        badge:SetFrameLevel(parent:GetFrameLevel() + 3)
        PanelPP.Size(badge, 44, 44)
        PanelPP.Point(badge, "RIGHT", well, "LEFT", -16, 0)
        local chip = badge:CreateTexture(nil, "BACKGROUND")
        chip:SetAllPoints()
        chip:SetColorTexture(0.062, 0.050, 0.039, 0.95)
        local badgeBrd = MakeBorder(badge, EG.r, EG.g, EG.b, 0.85, PanelPP)
        EllesmereUI.RegAccent({ type = "callback", obj = badge,
            fn = function(r, g, b) badgeBrd:SetColor(r, g, b, 0.85) end })
        -- A right-pointing play triangle: the right edge of a color texture
        -- pulled to its vertical middle.
        local tri = badge:CreateTexture(nil, "ARTWORK")
        tri:SetColorTexture(1, 1, 1, 0.95)
        PanelPP.Size(tri, 16, 18)
        tri:SetVertexOffset(3, 0, -9)
        tri:SetVertexOffset(4, 0, 9)
        PanelPP.Point(tri, "CENTER", badge, "CENTER", 2, 0)
        link.badge = badge
    end

    local eb = Make("EditBox", nil, well)
    eb:SetAllPoints(well)
    eb:SetMultiLine(false)
    eb:SetAutoFocus(false)
    eb:SetFont(FONT, 13, "")
    eb:SetJustifyH("CENTER")
    eb:SetTextInsets(12, 12, 0, 0)
    eb:SetTextColor(0.55, 0.75, 1.0, 1)   -- link blue
    local gen = opts.gen
    eb:SetScript("OnMouseUp", function(self)
        -- Next frame, unless the box was dressed again or put away by then: a
        -- hidden box must not take the keyboard.
        local g = gen and gen(self)
        C_Timer.After(0, function()
            if (gen and gen(self) ~= g) or not self:IsVisible() then return end
            self:SetFocus(); self:HighlightText()
        end)
    end)
    eb:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    eb:SetScript("OnChar", function(self)
        self:SetText(self._readOnly or ""); self:HighlightText()
    end)
    eb:SetScript("OnTextChanged", function(self, userInput)
        if userInput then self:SetText(self._readOnly or ""); self:HighlightText() end
    end)
    eb:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        if opts.onEscape then opts.onEscape() end
    end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnKeyDown", function(self, key)
        if key == "C" and IsControlKeyDown() then
            hint:SetText(EllesmereUI.L("Link copied - paste it into your browser"))
            hint:SetTextColor(EG.r, EG.g, EG.b, 0.9)
        end
    end)

    function link.SetURL(url)
        eb._readOnly = url or ""
        eb:SetText(eb._readOnly)
        eb:SetCursorPosition(0)
        Hint()
    end
    link.SetURL("")
    return link
end
