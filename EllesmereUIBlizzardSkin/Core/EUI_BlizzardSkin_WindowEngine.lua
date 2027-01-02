if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_BlizzardSkin_WindowEngine.lua
--  Shared engine for the Blizzard Window Skins system: style-aware window
--  shells (EllesmereUI atlas style vs Modern flat color), the primitive
--  skinners every window pack builds from, and per-window boot orchestration
--  for load-on-demand Blizzard addons.
--
--  The window picker controls whether the pack runs. The engine's "modern"
--  theme token means a Custom Color background, including migrated windows.
--
--  Safety rules (hard requirements, see CLAUDE.md):
--   - Per-frame state lives in a weak-keyed EXTERNAL table (FFD); we never
--     write custom keys onto Blizzard frames.
--   - Visual-only: SetAlpha(0) on textures. Never Hide/Show/SetParent a
--     Blizzard frame, never EnableMouse walks, never SetScript on Blizzard
--     frames (HookScript/hooksecurefunc only). The one frame write besides:
--     Relaxed Animations' Blizzard Windows fade sets a shell window's own
--     alpha as it shows (the parent engine's ArriveBlizzard, below Shell).
--   - No reads of protected/secret data anywhere in the skin path.
--   - Each window pack is pcall-isolated: one window breaking can never stop
--     the others from skinning.
--   - Zero cost when a window is off: hooks install only for enabled windows.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EUI = EllesmereUI
local issecretvalue = issecretvalue or function() return false end

local WSkin = {}
ns.WSkin = WSkin

-- Weak-keyed external state (prevents tainting Blizzard frames) ---------------
local FFD, GetFFD = EllesmereUI.NewFrameData()
WSkin.GetFFD = GetFFD
WSkin.FFD = FFD

-- A content subtree with nothing of ours inside (WSkin.ExemptWalk): every
-- discovery sweep (ButtonsIn, ScrollBarsIn, ControlsIn, PagingIn) and every
-- art sweep skips it and everything under it.
local function WalkExempt(frame)
    local d = FFD[frame]
    return d ~= nil and d.walkExempt == true
end

-- Completion is separate from reentrancy: a failed setup can retry, while
-- a synchronous hook cannot enter the same control's unfinished setup.
local setupInProgress = setmetatable({}, { __mode = "k" })
function WSkin.CompleteSetup(frame, key, apply, ...)
    local d = GetFFD(frame)
    if d[key] or setupInProgress[frame] then return end
    setupInProgress[frame] = true
    local ok, err = pcall(apply, frame, d, ...)
    setupInProgress[frame] = nil
    if not ok then error(err, 0) end
    d[key] = true
end

-------------------------------------------------------------------------------
--  Theme tokens. Matches the dungeons-and-raids reskin so every window reads
--  as one family. Accent tracks the user's live accent color.
-------------------------------------------------------------------------------
local Theme = {}
WSkin.Theme = Theme
local function ResolveTheme()
    local EG = (EUI and EUI.ELLESMERE_GREEN) or { r = 0.047, g = 0.824, b = 0.616 }
    Theme.accR, Theme.accG, Theme.accB = EG.r or 0.047, EG.g or 0.824, EG.b or 0.616
    -- Neutral dark grays (no color cast): panel/button/dropdown fill and the
    -- darker nested-inset variant.
    Theme.bgR, Theme.bgG, Theme.bgB, Theme.bgA = 0.08, 0.08, 0.08, 0.92
    Theme.insetR, Theme.insetG, Theme.insetB, Theme.insetA = 0.04, 0.04, 0.04, 0.85
    Theme.brdR, Theme.brdG, Theme.brdB, Theme.brdA = 0.2, 0.2, 0.2, 1
    Theme.fontPath = (EUI.GetFontPath("blizzardSkin")) or STANDARD_TEXT_FONT
    Theme.fontFlag = (EUI.GetFontOutlineFlag("blizzardSkin")) or ""
    -- Drop shadow only in no-outline mode, honoring the user's shadow toggle.
    Theme.fontShadow = (Theme.fontFlag == "")
        and (not (EUI and EUI.GetFontUseShadow) or EUI.GetFontUseShadow("blizzardSkin"))
end
WSkin.ResolveTheme = ResolveTheme

local function SolidTex(parent, layer, r, g, b, a, sublevel)
    local t = parent:CreateTexture(nil, layer, nil, sublevel)
    t:SetColorTexture(r, g, b, a)
    return t
end
WSkin.SolidTex = SolidTex

local function AddBorder(frame, r, g, b, a, layer, sublevel)
    if GetFFD(frame).border then return end
    local PP = EUI and (EUI.PanelPP or EUI.PP)
    if PP and PP.CreateBorder then
        -- BORDER/-7 strips with the container demoted to the skinned frame's own
        -- level: at equal frame levels regions interleave by draw layer, so text
        -- and content on the frame render above the border (at the default +1
        -- container level, frame level beats every layer and the border covers
        -- bar text -- XP/reputation bar labels). Demotion is window-engine-only
        -- on purpose: every other CreateBorder consumer keeps the +1 contract.
        -- layer/sublevel put the strips lower still, for a frame sitting at its
        -- parent's level under art the parent draws (flag carrier panels).
        local c = PP.CreateBorder(frame, r or Theme.brdR, g or Theme.brdG, b or Theme.brdB, a or Theme.brdA, 1, layer or "BORDER", sublevel or -7)
        if c and c.SetFrameLevel then c:SetFrameLevel(frame:GetFrameLevel()) end
        GetFFD(frame).border = true
    end
end
WSkin.AddBorder = AddBorder

-------------------------------------------------------------------------------
--  Modern style storage. The enable booleans + style names live in the options
--  system; the engine only resolves the ONE global Modern backdrop color
--  (default #111111 at 97% opacity).
-------------------------------------------------------------------------------
local MODERN_FALLBACK = { r = 0.067, g = 0.067, b = 0.067, a = 0.97 }
function WSkin.GetModernBG()
    local db = EllesmereUIDB
    local c = db and db.blizzWindowModernDefault
    if not (c and c.r) then c = MODERN_FALLBACK end
    return c.r or MODERN_FALLBACK.r, c.g or MODERN_FALLBACK.g,
           c.b or MODERN_FALLBACK.b, c.a or MODERN_FALLBACK.a
end

function WSkin.GetStyle(winKey)
    local style = EUI.GetBlizzWindowStyle(winKey)
    if style == "eui" and EUI.BlizzWindowCustomBackground(winKey)
       and (type(winKey) ~= "string" or winKey:sub(1, 3) ~= "tp:") then return "modern" end
    return style
end

-------------------------------------------------------------------------------
--  FadeRegions: alpha-out every direct texture region on a frame (+ NineSlice).
--  `keep` is a set of texture objects to leave alone. Visual-only, no Hide().
-------------------------------------------------------------------------------
-- Walks GetRegions' returns directly: every global Restrip (each loot open,
-- mail and calendar updates) runs this for every registered frame, so it must
-- not allocate.
-- Plain textures only: a mask answers IsObjectType("Texture") too, and the
-- Corner Radius masks on a window or a control (RoundShell, RoundControl)
-- are regions of the frame (every region test in the skins reads
-- GetObjectType for this).
local function FadeTextures(keep, ...)
    for i = 1, select("#", ...) do
        local r = (select(i, ...))
        if r and r.IsObjectType and r:GetObjectType() == "Texture" and not (keep and keep[r]) then
            r:SetAlpha(0)
        end
    end
end
local function FadeRegions(frame, keep)
    if not frame or frame:IsForbidden() then return end
    FadeTextures(keep, frame:GetRegions())
    if frame.NineSlice then FadeRegions(frame.NineSlice, keep) end
end
WSkin.FadeRegions = FadeRegions

-- NineSlice pieces get re-shown/re-laid-out by Blizzard on some updates; alpha
-- each named piece as well as the container so a relayout cannot resurrect it.
local NINESLICE_PIECES = {
    "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
    "TopEdge", "BottomEdge", "LeftEdge", "RightEdge", "Center",
}
local function FadeNineSlice(nsl)
    if not nsl then return end
    FadeRegions(nsl)
    for _, k in ipairs(NINESLICE_PIECES) do
        local p = nsl[k]
        if p and p.SetAlpha then p:SetAlpha(0) end
    end
    if nsl.SetAlpha then nsl:SetAlpha(0) end
end
WSkin.FadeNineSlice = FadeNineSlice

-- A BackdropTemplate frame's nine pieces (regions on the frame itself) hidden,
-- for a backdrop whose shell fade does not hold. Only a new SetBackdrop shows
-- them again, so the caller runs this from its show pass as well.
function WSkin.HideBackdrop(frame)
    if not frame or frame:IsForbidden() then return end
    for i = 1, #NINESLICE_PIECES do
        local p = frame[NINESLICE_PIECES[i]]
        if p and p.Hide then p:Hide() end
    end
end

-------------------------------------------------------------------------------
--  Restrip registry: frames Blizzard repaints get re-faded on demand. Every
--  texture the engine itself created is protected via the frame's FFD entry.
-------------------------------------------------------------------------------
local _restrip = {}
local _windowRestrips = {}
local registrationWindow

-- Attribute registrations to a window while running its setup or a late
-- control callback. Restore the previous owner even when a callback fails.
function WSkin.WindowCallback(winKey, fn)
    return function(...)
        if WSkin.GetStyle(winKey) == "off" then return end
        local previous = registrationWindow
        registrationWindow = winKey
        local ok, err = pcall(fn, ...)
        registrationWindow = previous
        if not ok then error(err, 0) end
    end
end

local function Register(frame, keep)
    if not frame then return end
    _restrip[frame] = keep or true
    if registrationWindow then
        local frames = _windowRestrips[registrationWindow]
        if not frames then
            frames = {}
            _windowRestrips[registrationWindow] = frames
        end
        frames[frame] = true
    end
end
WSkin.Register = Register

local PROTECT_KEYS = { "bg", "bgOverlay", "modernBg", "hover", "selBar", "rightShade", "fill", "x", "topBar", "bottomBar", "arrow", "caret" }
-- The keep set of a frame registered without one, refilled for each frame: a
-- global Restrip runs on many window shows over every registered frame, so it
-- allocates nothing (FadeRegions reads the set only during its own call).
local restripKeep = {}
local function Restrip(winKey)
    local frames = winKey and _windowRestrips[winKey] or _restrip
    if winKey and not _windowRestrips[winKey] then return end
    for frame in pairs(frames) do
        local keep = _restrip[frame]
        if frame and not frame:IsForbidden() then
            local k = (type(keep) == "table") and keep or nil
            local d = FFD[frame]
            if d then
                if not k then
                    wipe(restripKeep)
                    k = restripKeep
                end
                for i = 1, #PROTECT_KEYS do
                    local t = d[PROTECT_KEYS[i]]
                    if t then k[t] = true end
                end
            end
            FadeRegions(frame, k)
        end
    end
end
WSkin.Restrip = Restrip

-------------------------------------------------------------------------------
--  Style-aware window shell. Creates BOTH backdrop variants on the frame and
--  shows the one matching the window's current style:
--    eui    -> modern_blizz atlas (cover-fit) + black 0.62 overlay
--    modern -> flat user color + opacity
--  All shells register here so RefreshStyles() can live-swap and recolor.
-------------------------------------------------------------------------------
local _shells = {}   -- winKey -> { frame = f } (strong: permanent frames)

-------------------------------------------------------------------------------
--  Corner Radius of the window skins (EllesmereUIDB.blizzWinCornerRadius,
--  account-wide, unset = square). EllesmereUI.RoundCorners on the shell frame
--  with only the shell's own layers masked (no roots, so no Blizzard texture
--  is walked): the backdrops, the title and bottom bars, the atlas border's
--  texture and the layers its file declared (WSkin.ShellRoundLayers). A shell
--  rounds only when the engine knows every layer it draws at the corners: a
--  WSkin.Shell with its atlas border, or an adopted shell that declared its
--  layers. The bag windows stay as they are, and so do other addons' shells
--  (the friends windows round: the Social UI window and WoW Forever's legacy
--  friends window, owner 2026-11-30). The engine's buttons, checkboxes and
--  page arrows round too (Rounded controls, below). A window whose card has
--  its own configured border
--  (the Loot Window) hands that border in (d.roundBorder / d.roundStyle) and
--  its ring rounds on a style that rounds. Runs on a style pass only (shell
--  build, RefreshStyles); nothing is made while the radius is unset on a
--  shell never rounded. A window whose Blizzard content reaches some of its
--  corners (the World Map's map canvas, which no mask of ours may touch)
--  rounds only the others (WSkin.ShellSquareUnder, read again on every size
--  change and show): that content would show past the arc.
-------------------------------------------------------------------------------
local ROUND_SKIP = { keyring = true, bagbar = true, worldmap = true }
local _roundOpts = { roots = {} }

-- always: a shell that rounds under a key ROUND_SKIP lists, because it named
-- the content that reaches its corners (WSkin.ShellSquareUnder: the World Map).
local function ShellRadius(winKey, always)
    if not winKey then return 0 end
    if not always and (ROUND_SKIP[winKey] or winKey:sub(1, 3) == "tp:") then return 0 end
    local v = EllesmereUIDB and tonumber(EllesmereUIDB.blizzWinCornerRadius)
    if not v or v <= 0 then return 0 end
    return v
end

-- The shell's corners its named content does not reach, as RoundCorners'
-- corner bits (1 top left, 2 top right, 4 bottom left, 8 bottom right). A
-- corner stays square while a corner of the content sits outside the arc of
-- radius r (insets measured in the shell's units); unreadable rects round no
-- corner.
local function Outside(dx, dy, r)
    if dx >= r or dy >= r then return false end
    if dx < 0 then dx = 0 end
    if dy < 0 then dy = 0 end
    local ax, ay = r - dx, r - dy
    return ax * ax + ay * ay > r * r
end
local function FreeCorners(frame, region, r)
    local fs, rs = frame:GetEffectiveScale(), region:GetEffectiveScale()
    local fl, fr, ft, fb = frame:GetLeft(), frame:GetRight(), frame:GetTop(), frame:GetBottom()
    local l, rt, t, b = region:GetLeft(), region:GetRight(), region:GetTop(), region:GetBottom()
    if not (fs and rs and fl and fr and ft and fb and l and rt and t and b) then return 0 end
    if issecretvalue(fl) or issecretvalue(l) or issecretvalue(fs) or issecretvalue(rs) then return 0 end
    if fs <= 0 then return 0 end
    local k = rs / fs   -- the content's units in the shell's
    l, rt, t, b = l * k, rt * k, t * k, b * k
    local corners = 15
    if Outside(l - fl, ft - t, r) then corners = corners - 1 end
    if Outside(fr - rt, ft - t, r) then corners = corners - 2 end
    if Outside(l - fl, b - fb, r) then corners = corners - 4 end
    if Outside(fr - rt, b - fb, r) then corners = corners - 8 end
    return corners
end

-- Fills the shell's fixed layer slots (nil allowed: RoundCorners reads up to
-- nine) and reports whether any slot moved since the last pass.
local function ShellLayers(d, border)
    local list = d.roundTex
    if not list then list = {}; d.roundTex = list end
    local extra = d.roundExtra
    local a1, a2, a3, a4, a5 = d.bg, d.bgOverlay, d.modernBg, d.topBar, d.bottomBar
    -- The atlas border is masked with the body while it draws the window's
    -- edge; a card's own configured border takes its place.
    local a6 = (not border) and d.atlasBorderTex or nil
    local a7, a8, a9 = extra and extra[1], extra and extra[2], extra and extra[3]
    local moved = list[1] ~= a1 or list[2] ~= a2 or list[3] ~= a3 or list[4] ~= a4 or list[5] ~= a5
        or list[6] ~= a6 or list[7] ~= a7 or list[8] ~= a8 or list[9] ~= a9
    list[1], list[2], list[3], list[4], list[5] = a1, a2, a3, a4, a5
    list[6], list[7], list[8], list[9] = a6, a7, a8, a9
    return list, moved
end

-- A shell's ring (a frame of ours) -> the shell it rounds with. The ring is
-- fitted to its size at the pass (a Glow / Shadow ring caps its corners at
-- half its short side), and a shell is often skinned before Blizzard lays it
-- out (the Game Menu sizes itself to its buttons on show): the ring kept the
-- corners of the small frame, nearly square around the rounded body. Each
-- ring is hooked once, whichever shells it serves in turn; a resize fits the
-- shell again only while that ring is its rounded one, and only when the
-- corners change at the new size (EUI.RoundedResized).
local ringShell = setmetatable({}, { __mode = "k" })
local function RingResized(ring)
    local frame = ringShell[ring]
    local d = frame and FFD[frame]
    if d and d.rounded and d.roundRing == ring then EUI.RoundedResized(frame) end
end

local function RoundShell(frame, d)
    if not (frame and d) or frame:IsForbidden() then return end
    local avoid = d.roundAvoid
    local radius = d.roundShell and ShellRadius(d.shellKey, avoid ~= nil) or 0
    local corners
    if radius > 0 and avoid then
        local square = d.roundSquareWhen
        corners = (square and square()) and 0 or FreeCorners(frame, avoid, radius)
    end
    if radius <= 0 or corners == 0 then
        if d.rounded then
            EUI.RoundCorners(frame, 0)
            d.rounded, d.roundKey, d.roundCorners = nil, nil, nil
        end
        return
    end
    -- A configured border rounds its ring on its own style.
    local border = d.roundBorder
    local style = border and d.roundStyle or "solid"
    local list, moved = ShellLayers(d, border)
    -- The pass repeats on every style refresh (a Modern color drag refreshes
    -- each frame) and every size change of a shell with named content: an
    -- unchanged radius, ring, style, corner set and layer set does nothing.
    if d.rounded and not moved and d.roundKey == radius and d.roundRing == border
        and d.roundStyleKey == style and d.roundCorners == corners then return end
    _roundOpts.textures, _roundOpts.border, _roundOpts.style, _roundOpts.corners = list, border, style, corners
    _roundOpts.rect = d.shellRect
    EUI.RoundCorners(frame, radius, _roundOpts)
    _roundOpts.textures, _roundOpts.border, _roundOpts.corners, _roundOpts.rect = nil, nil, nil, nil
    d.rounded, d.roundKey, d.roundRing, d.roundStyleKey, d.roundCorners = true, radius, border, style, corners
    if border then
        if not ringShell[border] then border:HookScript("OnSizeChanged", RingResized) end
        ringShell[border] = frame
    end
end

-- A shell whose Blizzard content reaches some of its corners (region: the
-- World Map's map canvas, which moves with the quest log panel and fills the
-- window when maximized) rounds only the corners that content leaves free,
-- read again as the shell or the content changes size and as the shell shows.
-- squareWhen (optional): true keeps every corner square (the map maximized,
-- owner 2026-11-30: "when not fullscreened"). Nothing runs while the radius
-- is unset but the early exit.
function WSkin.ShellSquareUnder(frame, region, squareWhen)
    if not (frame and region) or frame:IsForbidden() then return end
    local d = GetFFD(frame)
    if d.roundAvoid then return end
    d.roundAvoid, d.roundSquareWhen = region, squareWhen
    local function Recheck()
        if d.roundShell and (d.rounded or ShellRadius(d.shellKey, true) > 0) then RoundShell(frame, d) end
    end
    frame:HookScript("OnSizeChanged", Recheck)
    frame:HookScript("OnShow", Recheck)
    region:HookScript("OnSizeChanged", Recheck)
    RoundShell(frame, d)
end

-- A shell's own pass, run in full: the loot pack calls it right after its
-- configured border is drawn again (a new color, size or style redraws the
-- square ring the rounded one stands in for).
function WSkin.RoundShell(frame)
    local d = frame and FFD[frame]
    if not d then return end
    d.roundKey = nil
    RoundShell(frame, d)
end

-- An adopted shell (WSkin.AdoptShell without WSkin.Shell) whose file draws
-- more layers at the window's corners declares them here, up to three
-- textures of its own on the shell frame, and then rounds with the others
-- (once it carries the atlas border: WSkin.AtlasBorder on the same frame).
function WSkin.ShellRoundLayers(frame, a, b, c)
    if not frame then return end
    local d = GetFFD(frame)
    local extra = d.roundExtra
    if not extra then extra = {}; d.roundExtra = extra end
    extra[1], extra[2], extra[3] = a, b, c
    if d.atlasBorderTex and not d.roundShell then
        d.roundShell = true
        WSkin.HandShellRing(d)
    end
    RoundShell(frame, d)
end

-------------------------------------------------------------------------------
--  Rounded controls (owner 2026-11-30): the engine's buttons (WSkin.Button)
--  round, their fill and hover alone, under their Pixels border, whose own
--  art turns the corner (ButtonBorder below), unless Rounded Buttons is off
--  (owner 2026-12-01: an option to turn it off; ButtonsRound). While the Window Skins Corner Radius is above
--  0, its checkboxes (WSkin.Checkbox) and page arrows (WSkin.PageButton)
--  round too. All at a radius of their own (CONTROL_RADIUS) whatever the
--  windows' radius, through EllesmereUI.RoundCorners on the control; a
--  checkbox's or page arrow's PP border is the Solid ring (the ring's parts
--  sit on the border container, a frame of ours). The box is the control, or
--  the frame of ours its border rides (a checkbox's borderInset host,
--  WSkin.ControlBox). A checkbox fill inset from its box takes a mask of its
--  own instead (CHECK_FILL_RADIUS). A window Border Style drawn on a control
--  in place of its PP edge (PaintWindowBorder) is its ring then, rounded on a
--  style that rounds. For checkboxes and page arrows nothing is made while the
--  radius is 0; RefreshStyles walks them only when the radius crosses 0.
-------------------------------------------------------------------------------
local CONTROL_RADIUS, CHECK_FILL_RADIUS = 4, 2
local _controls = setmetatable({}, { __mode = "k" })   -- control -> true
local controlsRound                                      -- nil until first read
local buttonsRound                                       -- nil until first read
local _ctlTex = {}
local _ctlOpts = { roots = {}, textures = _ctlTex }

local function ControlsRound()
    local v = EllesmereUIDB and tonumber(EllesmereUIDB.blizzWinCornerRadius)
    return v ~= nil and v > 0
end

-- Rounded Buttons (Tooltips & Menus > BLIZZARD POPUPS & MENUS; owner
-- 2026-12-01): the buttons round unless it is off (roundedButtons = false),
-- whatever the windows' radius. The popups' buttons read the same key.
local function ButtonsRound()
    return not (EllesmereUIDB and EllesmereUIDB.roundedButtons == false)
end

-- A checkbox fill inset from its box: one mask of its own over the fill and
-- the hover, made at the first rounded pass, then put on and off.
local function InsetFillMask(ctl, d, on)
    local m = d.ctlFillMask
    if not m then
        if not (on and d.bg) then return end
        m = EUI.RoundBody(ctl, d.bg, CHECK_FILL_RADIUS)
        if not m then return end
        d.ctlFillMask, d.ctlFillOn = m, true
        if d.hover then pcall(d.hover.AddMaskTexture, d.hover, m) end
        return
    end
    if d.ctlFillOn == on then return end
    d.ctlFillOn = on
    local method = on and "AddMaskTexture" or "RemoveMaskTexture"
    if d.bg then pcall(d.bg[method], d.bg, m) end
    if d.hover then pcall(d.hover[method], d.hover, m) end
end

local function RoundControl(ctl, d)
    if controlsRound == nil then controlsRound = ControlsRound() end
    if buttonsRound == nil then buttonsRound = ButtonsRound() end
    -- A button: by Rounded Buttons, and no ring (its border is the Pixels art).
    local button = d.btnBorder ~= nil
    local on
    if button then on = buttonsRound else on = controlsRound end
    if not (on or d.ctlRounded) or ctl:IsForbidden() then return end
    local box = d.ctlBox or ctl
    local inset = d.ctlFillInset
    -- Empty roots: no Blizzard region of the control is ever masked.
    if not inset then _ctlTex[1], _ctlTex[2] = d.bg, d.hover end
    _ctlOpts.rect = box
    if not button then _ctlOpts.border, _ctlOpts.style = d.ctlRing or box, d.ctlRingStyle end
    EUI.RoundCorners(ctl, on and CONTROL_RADIUS or 0, _ctlOpts)
    _ctlOpts.rect, _ctlOpts.border, _ctlOpts.style = nil, nil, nil
    _ctlTex[1], _ctlTex[2] = nil, nil
    InsetFillMask(ctl, d, on and inset ~= nil)
    d.ctlRounded = on or nil
end

local function TrackControl(ctl, d)
    _controls[ctl] = true
    RoundControl(ctl, d)
end

local function RefreshControls()
    local on = ControlsRound()
    if on == controlsRound then return end
    controlsRound = on
    for ctl in pairs(_controls) do
        local d = FFD[ctl]
        -- a button rounds whatever the windows' radius
        if d and not d.btnBorder then RoundControl(ctl, d) end
    end
end

-- A control whose border a pack moved onto a frame of ours (box): the fill
-- moved with it, or, on a checkbox, sits fillInset inside it (0 = spans it).
-- A button's Pixels border moves onto the box here (nil = back to the button).
function WSkin.ControlBox(ctl, box, fillInset)
    local d = ctl and FFD[ctl]
    if not (d and _controls[ctl]) then return end
    d.ctlBox = box
    if d.ctlCheck then d.ctlFillInset = (fillInset and fillInset > 0) and fillInset or nil end
    local border = d.btnBorder
    if border then WSkin.PixelSnap(border, box or ctl) end
    RoundControl(ctl, d)
end

-- The window Border Style's ring on a control (nil: back to its PP edge).
local function HandControlRing(host, d, border, style)
    if not _controls[host] then return end
    style = border and style or nil
    if d.ctlRing == border and d.ctlRingStyle == style then return end
    d.ctlRing, d.ctlRingStyle = border, style
    RoundControl(host, d)
end

-------------------------------------------------------------------------------
--  Whole-pixel button borders (owner 2026-12-01: the popup and window buttons'
--  borders drew soft, a pixel larger on two sides). Blizzard places and sizes
--  its buttons in UI units, which fall between physical pixels at most UI
--  scales, so a border frame spanning its button drew its 1 px line across
--  two pixels. WSkin.PixelSnap(frame, host) anchors a frame of ours to its
--  host with each edge moved to the nearest physical pixel (half a pixel at
--  most), and does it again a frame after the frame shows or changes size (a
--  window's show, Blizzard's layout of a popup) or the pixel grid moves. Only
--  our frame is anchored: the host is read, never moved. A host moved while
--  shown, without a size change (a window dragged), is snapped at its next
--  show.
-------------------------------------------------------------------------------
local QueueSnap
do
    local _snapHost = setmetatable({}, { __mode = "k" })   -- frame of ours -> host
    local _snapLast = setmetatable({}, { __mode = "k" })   -- frame -> { l, b, r, t } offsets written
    local _snapDue = {}
    local _snapDriver

    local function NearestPx(v) return math.floor(v + 0.5) end

    local function SnapNow(frame, host)
        if frame:IsForbidden() or host:IsForbidden() then return end
        if InCombatLockdown() and frame:IsProtected() then return end
        local perfect = EUI.PP and EUI.PP.perfect
        local ok, l, b, w, h = pcall(host.GetRect, host)
        local hs, fs = host:GetEffectiveScale(), frame:GetEffectiveScale()
        local last = _snapLast[frame]
        if not (ok and l and b and w and h and perfect and perfect > 0 and hs and fs)
           or issecretvalue(l) or issecretvalue(b) or issecretvalue(w) or issecretvalue(h)
           or issecretvalue(hs) or issecretvalue(fs) or hs <= 0 or fs <= 0 then
            -- Unreadable: span the host as before.
            if last then
                _snapLast[frame] = nil
                frame:ClearAllPoints()
                frame:SetAllPoints(host)
            end
            return
        end
        local k, u = hs / perfect, hs / fs   -- pixels per host unit; one host unit in frame units
        local r, t = l + w, b + h
        local dl = (NearestPx(l * k) / k - l) * u
        local db = (NearestPx(b * k) / k - b) * u
        local dr = (NearestPx(r * k) / k - r) * u
        local dt = (NearestPx(t * k) / k - t) * u
        if last and last[1] == dl and last[2] == db and last[3] == dr and last[4] == dt then return end
        if not last then last = {}; _snapLast[frame] = last end
        last[1], last[2], last[3], last[4] = dl, db, dr, dt
        frame:ClearAllPoints()
        frame:SetPoint("BOTTOMLEFT", host, "BOTTOMLEFT", dl, db)
        frame:SetPoint("TOPRIGHT", host, "TOPRIGHT", dr, dt)
    end

    local function SnapDue()
        _snapDriver:Hide()
        for frame in pairs(_snapDue) do
            _snapDue[frame] = nil
            local host = _snapHost[frame]
            if host and frame:IsVisible() then SnapNow(frame, host) end
        end
    end

    QueueSnap = function(frame)
        if not _snapHost[frame] then return end
        _snapDue[frame] = true
        if not _snapDriver then
            _snapDriver = CreateFrame("Frame")
            _snapDriver:Hide()
            _snapDriver:SetScript("OnUpdate", SnapDue)
        end
        _snapDriver:Show()
    end

    function WSkin.PixelSnap(frame, host)
        if not (frame and host) then return end
        local was = _snapHost[frame]
        if was ~= host then
            if was == nil then
                frame:HookScript("OnShow", QueueSnap)
                frame:HookScript("OnSizeChanged", QueueSnap)
            end
            _snapHost[frame], _snapLast[frame] = host, nil
            frame:ClearAllPoints()
            frame:SetAllPoints(host)
        end
        QueueSnap(frame)
    end
end

-- Tabs whose bottoms fall between physical pixels (WoW Forever's stacked
-- Collections side tabs, PR #3760): each tab's accent underline (WSkin.Tab's)
-- one physical pixel tall, its bottom lifted under a pixel onto the grid, where
-- an unsnapped 1 px line between two pixels blends away. The caller runs it
-- where it places or switches its tabs; only a changed height or lift is
-- written, and a tab whose position cannot be read is left as it is.
local _ulSnapped = setmetatable({}, { __mode = "k" })   -- underline -> { height, lift }
function WSkin.SnapTabUnderlines(tabs)
    local perfect = EUI.PP and EUI.PP.perfect
    if not (perfect and perfect > 0) then return end
    for _, t in ipairs(tabs) do
        local d = FFD[t]
        local u = d and d.underline
        if u and not t:IsForbidden() then
            local es, bottom = t:GetEffectiveScale(), t:GetBottom()
            if es and bottom and not issecretvalue(es) and not issecretvalue(bottom) and es > 0.1 and es < 10 then
                local px = perfect / es
                local phys = bottom / px
                local lift = (math.ceil(phys - 0.001) - phys) * px
                if lift < 0 then lift = 0 end
                local last = _ulSnapped[u]
                if not (last and last[1] == px and last[2] == lift) then
                    if not last then last = {}; _ulSnapped[u] = last end
                    last[1], last[2] = px, lift
                    u:SetHeight(px)
                    u:ClearAllPoints()
                    u:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 0, lift)
                    u:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", 0, lift)
                end
            end
        end
    end
end

-------------------------------------------------------------------------------
--  The window buttons' border (owner 2026-11-30: "switch our window skins
--  button borders to be pixels and size 14 and opacity 25", the look he gave
--  the popup buttons): every WSkin.Button draws the Pixels border style at its
--  Thin step (12 units: 14 px at his UI scale, the size his slider showed) in
--  the style's own gray at 25%, as the popup buttons' configured border does
--  with those settings. It sits on a frame of ours BUTTON_BORDER.level over
--  the button, so the button's fill and hover draw under it. Fixed: no setting
--  reaches it. A pack recolors it with WSkin.ButtonBorderColor (no color =
--  back to the default), fades the frame WSkin.ButtonBorder returns, moves it
--  with WSkin.ControlBox and hides it with WSkin.ButtonBorderShown. A UI scale
--  change applies it again (the pixel grid watcher), so its art stays on whole
--  pixels.
-------------------------------------------------------------------------------
local BUTTON_BORDER = { style = "pixels", step = 1, key = "thin", gray = 0.57, alpha = 0.25, level = 2 }
local _btnBorderColor = setmetatable({}, { __mode = "k" })   -- border frame -> { r, g, b, a } of a pack

-- Rounded Buttons off: the Pixels art with square corners (its own art turns
-- the corner, so a square fill under it changed nothing to see). The apply
-- shows the frame, so a border a pack hid stays hidden.
local function PaintButtonBorder(border)
    local B, c = BUTTON_BORDER, _btnBorderColor[border]
    local r, g, b, a = B.gray, B.gray, B.gray, B.alpha
    if c then r, g, b, a = c[1], c[2], c[3], c[4] end
    if buttonsRound == nil then buttonsRound = ButtonsRound() end
    local style = buttonsRound and B.style or EUI.SquareBorderStyle(B.style)
    local hidden = not border:IsShown()
    EUI.ApplyBorderStyle(border, B.step, r, g, b, a, style, nil, nil, nil, nil, "blizzardSkin", B.key)
    if hidden then border:Hide() end
    -- a pixel grid change (this runs again then) moves every pixel edge
    QueueSnap(border)
end

local function ButtonBorder(btn, d)
    if d.btnBorder then return end
    local border = CreateFrame("Frame", nil, btn)
    WSkin.PixelSnap(border, btn)
    border:SetFrameLevel(btn:GetFrameLevel() + BUTTON_BORDER.level)
    d.btnBorder = border
    -- a later WSkin.AddBorder on the button draws no second edge
    d.border = true
    PaintButtonBorder(border)
    EUI.RegisterPxReapply(border, PaintButtonBorder)
end

function WSkin.ButtonBorder(btn)
    local d = btn and FFD[btn]
    return d and d.btnBorder
end

function WSkin.ButtonBorderColor(btn, r, g, b, a)
    local border = WSkin.ButtonBorder(btn)
    if not border then return end
    local c = _btnBorderColor[border]
    if r == nil then
        if not c then return end
        _btnBorderColor[border] = nil
        local B = BUTTON_BORDER
        r, g, b, a = B.gray, B.gray, B.gray, B.alpha
    else
        a = a or 1
        if c and c[1] == r and c[2] == g and c[3] == b and c[4] == a then return end
        if not c then
            c = {}
            _btnBorderColor[border] = c
        end
        c[1], c[2], c[3], c[4] = r, g, b, a
    end
    EUI.SetBorderStyleColor(border, r, g, b, a)
end

function WSkin.ButtonBorderShown(btn, shown)
    local border = WSkin.ButtonBorder(btn)
    if border then border:SetShown(shown and true or false) end
end

-- Rounded Buttons changed: every button made so far rounds again or goes
-- square at once, its fill and hover and its border's corners (nothing when
-- the answer did not change).
function WSkin.RefreshButtonRounding()
    local on = ButtonsRound()
    if on == buttonsRound then return end
    buttonsRound = on
    for ctl in pairs(_controls) do
        local d = FFD[ctl]
        if d and d.btnBorder then
            RoundControl(ctl, d)
            PaintButtonBorder(d.btnBorder)
        end
    end
end
EUI._RefreshButtonRounding = WSkin.RefreshButtonRounding

local function ApplyShellStyle(winKey)
    local entry = _shells[winKey]
    if not entry then return end
    -- a window's own background color/opacity: the backdrop fades with the
    -- opacity, the tint takes the color (EUI._ShellLooks[winKey] returns both)
    local look = EUI and EUI._ShellLooks and EUI._ShellLooks[winKey]
    local tint, opacity
    if look then tint, opacity = look() end
    opacity = (opacity or 100) / 100
    for frame in pairs(entry) do
        local d = FFD[frame]
        if d then
            local style = WSkin.GetStyle(winKey)
            if style == "modern" then
                if d.bg then d.bg:SetAlpha(0) end
                if d.bgOverlay then d.bgOverlay:SetAlpha(0) end
                if d.modernBg then
                    local r, g, b, a = WSkin.GetModernBG()
                    if tint then r, g, b, a = tint.r, tint.g, tint.b, tint.a or a end
                    d.modernBg:SetColorTexture(r, g, b, a)
                    -- Re-raise the region alpha too: a foreign restrip pass may
                    -- have zeroed it (color alpha and region alpha multiply).
                    d.modernBg:SetAlpha(opacity)
                end
            else
                if d.bg then d.bg:SetAlpha(opacity) end
                -- Region alpha is show/hide only; the darken strength lives in
                -- the overlay's color alpha (they multiply).
                if d.bgOverlay then
                    if tint then
                        d.bgOverlay:SetColorTexture(tint.r, tint.g, tint.b, tint.a or 0.62)
                        d.overlayTinted = true
                    elseif d.overlayTinted then
                        -- only over our own tint: an adopted overlay keeps its file's color
                        d.bgOverlay:SetColorTexture(0, 0, 0, 0.62)
                        d.overlayTinted = nil
                    end
                    d.bgOverlay:SetAlpha(opacity)
                end
                if d.modernBg then d.modernBg:SetColorTexture(0, 0, 0, 0) end
            end
            RoundShell(frame, d)
        end
    end
end

-- Outside painters that follow a window's style (retail's friends window)
-- repaint on the same live refresh as the shells.
local _styleCallbacks = {}
function WSkin.OnStylesChanged(fn)
    _styleCallbacks[#_styleCallbacks + 1] = fn
end

local windowBorders = {}
function WSkin.IsModeTabBorderStyle(style)
    return style ~= nil and (EUI._pixelArtBorders[style] or EUI.RoundedStyleOK(style))
end

-- The Window Skins Corner Radius rounds the window border's ring in place of
-- the atlas edge (RoundShell: on a style that rounds; nothing while the radius
-- is unset). Only a ring on the window's own edge (not an inset one); a ring
-- a card hands in itself (the Loot Window's own border) is left alone.
local function HandRoundBorder(d, border, style)
    local body = d.windowBorderBody
    local bd = body and FFD[body]
    if not (bd and bd.roundShell) then return end
    if border then
        bd.roundBorder, bd.roundStyle, bd.roundFromWindow = border, style, true
    elseif bd.roundFromWindow then
        bd.roundBorder, bd.roundStyle, bd.roundFromWindow = nil, nil, nil
    else
        return
    end
    WSkin.RoundShell(body)
end

local function PaintWindowBorder(host, d)
    if host:IsForbidden() then return end
    local db = EllesmereUIDB
    local dock = d.windowDock
    local style = db and db.blizzWinBorderTexture
    if d.windowModeTab and not WSkin.IsModeTabBorderStyle(style) then style = nil end
    if not style and not d.windowCustomBorder and not d.windowDividers then return end
    local owner = host
    if d.windowTopLeft and d.windowBottomRight then
        if not d.windowBorderInset then
            d.windowBorderInset = CreateFrame("Frame", nil, host)
            d.windowBorderInset:SetPoint("TOPLEFT", d.windowTopLeft)
            d.windowBorderInset:SetPoint("BOTTOMRIGHT", d.windowBottomRight)
        end
        owner = d.windowBorderInset
    end
    if style then
        local pixelArt = EUI._pixelArtBorders[style]
        local opacity = (d.windowItemQuality or (d.windowOpaqueBorder and WSkin.IsModeTabBorderStyle(style))) and 1 or nil
        local pixelSampling = pixelArt and (d.windowModeTab or d.windowDividers ~= nil or d.windowPixelSampling)
        local border, size, key, color, px, texture, alpha = EUI._applyBlizzardConfiguredBorder(owner, "blizzWin", 1,
            d.windowBorderTint, opacity, d.windowModeTab and pixelArt, pixelSampling)
        if not border then return end
        if d.windowDefaultEdge then d.windowDefaultEdge:Hide() end
        local body = FFD[d.windowBorderBody] or d
        if db.blizzWinBorderBehind and d.windowBorderBody then
            local level = math.max(0, d.windowBorderBody:GetFrameLevel() - 1)
            local backdrop = d.windowLeftPaneBg
            if backdrop then level = math.max(level, backdrop:GetParent():GetFrameLevel() + 1) end
            border:SetFrameLevel(level)
        elseif body.atlasBorderFrame == host then
            border:SetFrameLevel(host:GetFrameLevel())
        end
        d.windowCustomBorder = border
        if d.windowModeTab then
            EUI.SetBorderStyleColor(border, color.r, color.g, color.b, opacity)
        end
        if d.windowDividers then d.windowDividers(border, texture, size, key, color, px, dock, alpha) end
        HandRoundBorder(d, owner == host and border or nil, style)
        HandControlRing(host, d, owner == host and border or nil, style)
    else
        EUI._hideBlizzardConfiguredBorder(owner)
        if d.windowDefaultEdge then d.windowDefaultEdge:Show() end
        d.windowCustomBorder = nil
        if d.windowDividers then d.windowDividers(host, nil, nil, nil, nil, nil, dock) end
        HandRoundBorder(d, nil)
        HandControlRing(host, d, nil)
    end
end

function WSkin.SetWindowBorderDetails(frame, leftBg, paintDividers, opaque)
    local host = GetFFD(frame).atlasBorderFrame
    local d = host and windowBorders[host]
    if not d then return end
    d.windowLeftPaneBg, d.windowDividers = leftBg, paintDividers
    d.windowOpaqueBorder = opaque
    if InCombatLockdown() then
        ns.CombatQueue.Defer("WindowSkinBorders", WSkin.RefreshBorders)
    else
        PaintWindowBorder(host, d)
    end
end

-- The client keeps both panels independently sized; only the skin spans them.
function WSkin.SetWindowBorderDock(frame, dock)
    local host = GetFFD(frame).atlasBorderFrame
    local d = host and windowBorders[host]
    if not d then return end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("CharacterSheetBorderDock", function()
            WSkin.SetWindowBorderDock(frame, dock and dock:IsVisible() and dock or nil)
        end)
        return
    end
    if d.windowDock == dock then return end
    d.windowDock = dock
    host:ClearAllPoints()
    if dock then
        d.windowUndockedLevel = d.windowUndockedLevel or host:GetFrameLevel()
        host:SetPoint("TOPLEFT", frame)
        host:SetPoint("BOTTOMRIGHT", dock)
        host:SetFrameLevel(math.max(d.windowUndockedLevel, dock:GetFrameLevel() + 1))
    else
        host:SetAllPoints(frame)
        host:SetFrameLevel(d.windowUndockedLevel)
        d.windowUndockedLevel = nil
    end
    PaintWindowBorder(host, d)
    return true
end

function WSkin.IsEmbeddedDropdownMenu(menu)
    local d = FFD[menu]
    return d and d.embeddedDropdownMenu
end

function WSkin.RegisterWindowBorder(host, defaultEdge, body, topLeft, bottomRight, paintDividers, pixelSampling)
    if windowBorders[host] then return end
    local d = GetFFD(host)
    d.windowDefaultEdge, d.windowBorderBody = defaultEdge, body
    d.windowTopLeft, d.windowBottomRight = topLeft, bottomRight
    d.windowDividers = paintDividers
    d.windowPixelSampling = pixelSampling
    windowBorders[host] = d
    if not (EllesmereUIDB and EllesmereUIDB.blizzWinBorderTexture) then return end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("WindowSkinBorders", WSkin.RefreshBorders)
    else
        PaintWindowBorder(host, d)
    end
end

-- A shell is marked round (roundShell) after its atlas border registered, and
-- that registration painted a configured ring which HandRoundBorder skipped
-- (the body was not round yet): the body then rounded with no ring and a
-- Solid, Glow or Shadow ring kept square corners. Paint the ring again once
-- the mark is set, so it is handed in as it is on a live border change.
function WSkin.HandShellRing(d)
    local host = d.atlasBorderFrame
    local hd = host and windowBorders[host]
    if not (hd and EllesmereUIDB and EllesmereUIDB.blizzWinBorderTexture) then return end
    if InCombatLockdown() then
        ns.CombatQueue.Defer("WindowSkinBorders", WSkin.RefreshBorders)
    else
        PaintWindowBorder(host, hd)
    end
end

function WSkin.RegisterWindowIconBorder(host, defaultEdge, tint, modeTab, pixelSampling)
    local d = GetFFD(host)
    d.windowItemQuality = tint ~= nil
    d.windowBorderTint = tint
    d.windowModeTab = modeTab
    d.windowOpaqueBorder = true
    WSkin.RegisterWindowBorder(host, defaultEdge, nil, nil, nil, nil, pixelSampling)
end

function WSkin.SetWindowBorderTint(host, color)
    local d = windowBorders[host]
    if not d or (not color and not d.windowBorderTint) then return end
    d.windowBorderTint = color
    if InCombatLockdown() then
        ns.CombatQueue.Defer("WindowSkinBorders", WSkin.RefreshBorders)
    else
        PaintWindowBorder(host, d)
    end
end

function WSkin.UsesPixelBorders()
    local db = EllesmereUIDB
    return db ~= nil and EUI._pixelArtBorders[db.blizzWinBorderTexture] == true
end

local pixelBordersApplied = false
function WSkin.RefreshBorders()
    if InCombatLockdown() then
        ns.CombatQueue.Defer("WindowSkinBorders", WSkin.RefreshBorders)
        return
    end
    for host, d in pairs(windowBorders) do PaintWindowBorder(host, d) end
    if WSkin.RefreshLootWindowBorder then WSkin.RefreshLootWindowBorder() end
    local pixelBorders = WSkin.UsesPixelBorders()
    if pixelBordersApplied ~= pixelBorders then
        pixelBordersApplied = pixelBorders
        WSkin.RefreshLooks()
    end
end

-- Re-resolve every registered shell (style switches + Modern color edits apply
-- live; no reload). Exposed on EllesmereUI so the options page can call it.
function WSkin.RefreshStyles()
    for winKey in pairs(_shells) do ApplyShellStyle(winKey) end
    RefreshControls()
    for _, fn in ipairs(_styleCallbacks) do pcall(fn) end
end
if EUI then EUI._WSkinRefreshStyles = WSkin.RefreshStyles end

-- Attach the style system to a frame that ALREADY has an atlas shell built.
-- Pass the shell's atlas texture + black overlay explicitly when they live in
-- another file's own state table (Character Sheet, Inspect, LFG shell).
function WSkin.AdoptShell(winKey, frame, atlasTex, overlayTex)
    if not frame then return end
    local d = GetFFD(frame)
    d.shellKey = winKey
    if atlasTex then d.bg = atlasTex end
    if overlayTex then d.bgOverlay = overlayTex end
    if not d.modernBg then
        d.modernBg = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
        d.modernBg:SetColorTexture(0, 0, 0, 0)
        d.modernBg:SetAllPoints(d.shellRect or frame)
    end
    local entry = _shells[winKey]
    if not entry then entry = {}; _shells[winKey] = entry end
    entry[frame] = true
    ApplyShellStyle(winKey)
end

-- The house atlas occupies a subrectangle. Other backdrops use their full image.
function WSkin.CoverFit(tex, w, h, aspect)
    if issecretvalue(w) or issecretvalue(h) or not w or not h or w <= 0 or h <= 0 then return end
    local left, right, top, bottom = 0, 1, 0, 1
    if not aspect then
        aspect, left, bottom = 561 / 433, 0.25, 0.75
    end
    local ratio = w / h
    if ratio > aspect then
        local trim = (bottom - top) * (1 - aspect / ratio) / 2
        top, bottom = top + trim, bottom - trim
    else
        local trim = (right - left) * (1 - ratio / aspect) / 2
        left, right = left + trim, right - trim
    end
    tex:SetTexCoord(left, right, top, bottom)
end

function WSkin.FitBackdropOnResize(frame, tex, aspect)
    local function Fit(_, w, h)
        WSkin.CoverFit(tex, w, h, aspect)
    end
    frame:HookScript("OnSizeChanged", Fit)
    Fit(frame, frame:GetSize())
end

-- Relaxed Animations, the Blizzard Windows category (EllesmereUI_Motion.lua):
-- a shell window fades in as it shows. The engine's table while the feature is
-- on (nil while off). The show hooks go on at the feature's first turn on (and
-- on each window shelled after it), never before; once on, a hook asks the
-- engine, which refuses while the category is off. Toasts animate themselves
-- and take none.
local Motion
local motionShells = setmetatable({}, { __mode = "k" })  -- shell window -> true
local NO_SHOW_FADE = { loottoast = true, bnettoast = true, shardtransfer = true }
local function ShellShown(frame)
    local m = Motion
    if m then m.ArriveBlizzard(frame) end
end
local function HookShellFade(frame)
    local d = GetFFD(frame)
    if d.fadeHook then return end
    d.fadeHook = true
    frame:HookScript("OnShow", ShellShown)
end
-- The click bounces of tabs and buttons (WSkin.AddButtonClickAnimation /
-- AddBottomTabClickAnimation) belong to the same category: their hooks wait
-- here until the feature first turns on.
local pendingBounces = {}
EllesmereUI.Motion.setters[#EllesmereUI.Motion.setters + 1] = function(v)
    Motion = v
    if v and v.ArriveBlizzard then
        for f in pairs(motionShells) do HookShellFade(f) end
    end
    if v then
        for i = #pendingBounces, 1, -1 do
            local install = pendingBounces[i]
            pendingBounces[i] = nil
            install()
        end
    end
end

-- Full shell build for a window pack: fade Blizzard art, lay both backdrop
-- variants, border it, apply the current style. opts.noBorder skips the frame
-- border (for frames whose rect extends past their visible panel). opts.rect: a
-- frame the backdrops, border and rounding cover in place of the window's own rect.
function WSkin.Shell(winKey, frame, opts)
    if not frame or frame:IsForbidden() then return end
    local d = GetFFD(frame)
    if opts and opts.rect then d.shellRect = opts.rect end
    local rect = d.shellRect or frame
    if not NO_SHOW_FADE[winKey] and not motionShells[frame] then
        motionShells[frame] = true
        if Motion and Motion.ArriveBlizzard then HookShellFade(frame) end
    end
    local keep = {}
    for _, key in ipairs(PROTECT_KEYS) do
        if d[key] then keep[d[key]] = true end
    end
    FadeRegions(frame, keep)
    Register(frame, true)
    if not d.bg then
        local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        bg:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png")
        bg:SetAllPoints(rect)
        d.bg = bg
        local overlay = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
        overlay:SetColorTexture(0, 0, 0, 0.62)
        overlay:SetAllPoints(rect)
        d.bgOverlay = overlay

        WSkin.FitBackdropOnResize(rect, bg)

        -- Black top bar behind the window title. Sits above both style backdrops
        -- (-8/-7/-6) and below all content and the border overlay. opts.noTopBar skips
        -- it for shells with no title row of their own (loot toasts and other small
        -- popups), where a 25px bar would just be a dark stripe across the top.
        if not (opts and opts.noTopBar) then
            local topBar = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
            topBar:SetColorTexture(0, 0, 0, 0.5)
            topBar:SetPoint("TOPLEFT", rect)
            topBar:SetPoint("TOPRIGHT", rect)
            topBar:SetHeight(25)
            d.topBar = topBar
        end
        -- Matching bar along the BOTTOM, opt-in via opts.bottomBar (pass a
        -- number for a height other than the top bar's 25). For windows that
        -- carry a footer strip -- a currency row, a total, an action bar --
        -- so it reads as a deliberate band rather than content floating on
        -- the backdrop. Same layer and color as the top bar, so the two match.
        local bb = opts and opts.bottomBar
        if bb then
            local bottomBar = frame:CreateTexture(nil, "BACKGROUND", nil, -5)
            bottomBar:SetColorTexture(0, 0, 0, 0.5)
            bottomBar:SetPoint("BOTTOMLEFT", rect)
            bottomBar:SetPoint("BOTTOMRIGHT", rect)
            bottomBar:SetHeight(type(bb) == "number" and bb or 25)
            d.bottomBar = bottomBar
        end
    end
    if not (opts and opts.noBorder) then
        WSkin.AtlasBorder(frame)
        -- Every layer this shell draws at the corners is the engine's own
        -- (the 1px line a missing atlas falls back to stays square).
        if d.atlasBorderTex and not d.roundShell then
            d.roundShell = true
            WSkin.HandShellRing(d)
        end
    end
    WSkin.AdoptShell(winKey, frame)
end

-- Window border: AdventureMap_TopBorder is a complete window-frame atlas
-- (1002x668, transparent middle). It stretches to the window's size and lays
-- over the backdrop, replacing the 1px line border on shells. Falls back to
-- the 1px border if the atlas is ever missing.
local BORDER_ATLAS = "AdventureMap_TopBorder"
function WSkin.AtlasBorder(frame, body)
    if not frame or frame:IsForbidden() then return end
    local d = GetFFD(frame)
    if d.atlasBorder then return end
    d.atlasBorder = true
    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(BORDER_ATLAS)
    local ov = CreateFrame("Frame", nil, frame)
    ov:SetAllPoints(d.shellRect or frame)
    ov:SetFrameLevel(frame:GetFrameLevel() + 6)
    d.atlasBorderFrame = ov
    local edge
    if info then
        edge = ov:CreateTexture(nil, "OVERLAY", nil, 7)
        edge:SetAtlas(BORDER_ATLAS)
        edge:SetAllPoints(ov)
        d.atlasBorderTex = edge
    else
        AddBorder(ov)
        edge = (EUI.PanelPP or EUI.PP).GetBorders(ov)
    end
    WSkin.RegisterWindowBorder(ov, edge, body or frame)
end

-------------------------------------------------------------------------------
--  Primitive skinners. All idempotent (guarded via FFD), all visual-only.
-------------------------------------------------------------------------------

-- Flat solid panel. opts.noBg = strip only; opts.inset = darker nested fill;
-- opts.noBorder = skip border; opts.shade = translucent black content wash.
function WSkin.Panel(frame, opts)
    if not frame or frame:IsForbidden() then return end
    opts = opts or {}
    local d = GetFFD(frame)
    local keep = {}
    if d.bg then keep[d.bg] = true end
    FadeRegions(frame, keep)
    Register(frame, true)
    if not d.bg and not opts.noBg then
        local r, g, b, a = Theme.bgR, Theme.bgG, Theme.bgB, Theme.bgA
        if opts.inset then r, g, b, a = Theme.insetR, Theme.insetG, Theme.insetB, Theme.insetA end
        if opts.shade then r, g, b, a = 0, 0, 0, 0.25 end
        local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -6)
        bg:SetColorTexture(r, g, b, a)
        bg:SetAllPoints(frame)
        d.bg = bg
    end
    if not opts.noBorder then AddBorder(frame) end
end

-- Strip an InsetFrameTemplate child (Bg + rounded NineSlice box) so it blends
-- into the shell instead of showing a nested box.
function WSkin.Inset(inset)
    if not inset or inset:IsForbidden() then return end
    FadeRegions(inset)
    if inset.Bg then inset.Bg:SetAlpha(0) end
    if inset.NineSlice then FadeNineSlice(inset.NineSlice) end
    Register(inset, true)
end

-- size (optional): the size to set; otherwise the string keeps its own (12 if none).
-- A string already on one of our font families keeps it (WSkin.FontFamily), so a
-- region walk never pins a name text that took a family.
function WSkin.Font(fs, r, g, b, size)
    if not fs or not fs.GetFont or (fs.IsForbidden and fs:IsForbidden()) then return end
    local fo = fs.GetFontObject and fs:GetFontObject()
    if fo and EUI._fontFamilySet[fo] then return WSkin.FontFamily(fs, r, g, b, size) end
    local _, cur = fs:GetFont()
    if cur and issecretvalue(cur) then return end
    -- 12.0.7: shadows only render from a FontObject, never from instance
    -- SetShadowOffset. Prime BEFORE SetFont (SetFont then restores the face).
    EUI.PrimeFontShadow(fs, Theme.fontShadow)
    fs:SetFont(Theme.fontPath, size or cur or 12, Theme.fontFlag or "")
    if r then fs:SetTextColor(r, g, b or r) end
end

-- WSkin.Font for a text that shows other players' writing (names, group titles,
-- comments): the house font as a font family, which draws the scripts that font
-- lacks. A string given a family takes every later font write through here,
-- never through WSkin.Font (a plain SetFont pins the face for good).
function WSkin.FontFamily(fs, r, g, b, size)
    if not fs or not fs.GetFont or (fs.IsForbidden and fs:IsForbidden()) then return end
    local _, cur = fs:GetFont()
    if cur and issecretvalue(cur) then return end
    EUI.SetFontFamily(fs, Theme.fontPath, size or cur or 12, Theme.fontFlag or "", Theme.fontShadow)
    if r then fs:SetTextColor(r, g, b or r) end
end

-- Force a FontString readable-white without touching its font file.
function WSkin.White(fs, r, g, b)
    if fs and fs.SetTextColor then fs:SetTextColor(r or 1, g or 1, b or 1) end
end

local STRATA_ORDER = {
    BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5,
    FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8,
}

local function TopLayer(strata, level, owner)
    local layer = owner:GetFrameStrata()
    if (STRATA_ORDER[layer] or 0) > (STRATA_ORDER[strata] or 0) then strata = layer end
    return strata, math.max(level, owner:GetFrameLevel())
end

local function BorderLayer(border)
    local strata, level = border:GetFrameStrata(), border:GetFrameLevel()
    local strips = EUI.PP.GetBorders(border)
    if strips and strips:IsShown() then strata, level = TopLayer(strata, level, strips) end
    local backdrop = EUI._bdBorderData[border]
    if backdrop and backdrop:IsShown() then strata, level = TopLayer(strata, level, backdrop) end
    return strata, level
end
WSkin.WindowBorderLayer = BorderLayer

local function PaintHorizontalCompanion(line, style, thickness, pixel)
    local pixels = EUI._pixelArtBorders[style]
    local wrap = pixels and "CLAMPTOBLACKADDITIVE" or nil
    line:SetTexture(EUI.GetBorderCompanion(style, "sepH"), wrap, wrap, pixels and "NEAREST" or nil)
    local phase = 0
    if pixels then
        -- Seat the bright texel on a pixel center rather than its shaded neighbor.
        local height = math.max(1, math.floor(thickness / pixel + 0.5))
        local stroke = 26.5 / 32
        phase = (math.floor(stroke * height) + 0.5) / height - stroke
        line:SetSnapToPixelGrid(true)
        line:SetTexelSnappingBias(0)
    end
    line:SetTexCoord(0, 1, 1 + phase, phase)
end

WSkin.PaintHorizontalBorderDivider = PaintHorizontalCompanion

local accentBorderHooked
function WSkin.BuildWindowDividers(frame, topBar, right, backgrounds, positionTabs)
    if not topBar then return end
    if not accentBorderHooked then
        accentBorderHooked = true
        EUI.RegAccent({ type = "callback", fn = function()
            if EllesmereUIDB and EllesmereUIDB.blizzWinBorderColorMode == "accent" then
                WSkin.RefreshBorders()
            end
        end })
    end
    local PP = EUI.PP
    local header = CreateFrame("Frame", nil, frame)
    header:SetAllPoints(frame)
    local horizontal = header:CreateTexture(nil, "OVERLAY")
    local seam = right and CreateFrame("Frame", nil, right)
    local vertical = seam and seam:CreateTexture(nil, "OVERLAY")

    local border, style, size, key, color, px, dock
    local dockSeam, dockLine
    local function Paint()
        if not border then return end
        if InCombatLockdown() then
            ns.CombatQueue.Defer(header, Paint)
            return
        end
        local es = frame:GetEffectiveScale()
        local db = EllesmereUIDB
        local pixelArt = EUI._pixelArtBorders[style]
        local geometryStyle = pixelArt and "pixels" or style
        local filter = pixelArt and "NEAREST" or nil
        local borderStrata, borderLevel = BorderLayer(border)
        if positionTabs then positionTabs(style, size, key, px, dock, borderStrata, borderLevel) end
        local strata, level = borderStrata, borderLevel
        if backgrounds then
            for _, bg in pairs(backgrounds) do
                strata, level = TopLayer(strata, level, bg:GetParent())
            end
        end
        if dock then strata, level = TopLayer(strata, level, dock) end
        if not style then
            header:SetFrameStrata(borderStrata)
            -- Leave one level for the vertical seam below the atlas shadow.
            header:SetFrameLevel(borderLevel - (seam and 2 or 1))
        else
            header:SetFrameStrata(strata)
            header:SetFrameLevel(level + (dock and 4 or 2))
        end
        if size == 0 then
            horizontal:Hide()
            if vertical then vertical:Hide() end
            if dockSeam then dockSeam:Hide() end
            return
        end

        local thick = EUI.BorderCompanionThickness(geometryStyle, size, px, es)
        local art = thick and thick > 0
        local solid = style == "solid" and PP.GetBorders(border)
        local pixel = (PP.perfect or 1) / (es and es > 0 and es or 1)
        local left, rightInset, top, bottom, dockBottom = 0, 0, 0, 0, 0
        local lead, join
        if art then
            local edge, ox, oy, sx, sy = EUI.BorderPlacement(size, geometryStyle,
                db.blizzWinBorderOffsetX, db.blizzWinBorderOffsetY,
                db.blizzWinBorderShiftX, db.blizzWinBorderShiftY, "blizzardSkin", key, px, nil, es)
            -- Inner edge of the opaque stroke in the 28 sampled texels.
            local ink = edge * 16 / 28
            -- Round towards the border at the left and bottom joins so the
            -- antialiased inner texel meets the separator on the pixel grid.
            left = math.floor((ink - ox + sx) / pixel) * pixel
            rightInset = PP.SnapForES(ink - ox - sx, es)
            top = math.ceil((ink - oy - sy) / pixel) * pixel
            bottom = math.floor((ink - oy + sy) / pixel) * pixel
            dockBottom = math.ceil((ink - oy + sy) / pixel) * pixel
            lead = PP.SnapForES(thick * 6 / 32, es)
            join = PP.SnapForES(thick * 4 / 32, es)
            PaintHorizontalCompanion(horizontal, style, thick, pixel)
        else
            thick = pixel * (style == "solid" and (px or size) or 1)
            if not style then left, rightInset, top, bottom, dockBottom = pixel, pixel, pixel, pixel, pixel end
            lead, join = PP.SnapForES(thick / 2, es), 0
            horizontal:SetColorTexture(1, 1, 1, 1)
            horizontal:SetTexCoord(0, 1, 0, 1)
        end
        horizontal:SetSnapToPixelGrid(not solid)
        horizontal:ClearAllPoints()
        if solid then
            horizontal:SetPoint("LEFT", solid._left, "RIGHT", -pixel, 0)
            if dock then
                horizontal:SetPoint("RIGHT", topBar, "RIGHT")
            else
                horizontal:SetPoint("RIGHT", solid._right, "LEFT", pixel, 0)
            end
            horizontal:SetPoint("BOTTOM", topBar, "BOTTOM", 0, -lead)
        else
            horizontal:SetPoint("BOTTOMLEFT", topBar, "BOTTOMLEFT", left - pixel, -lead)
            horizontal:SetPoint("BOTTOMRIGHT", topBar, "BOTTOMRIGHT", dock and 0 or pixel - rightInset, -lead)
        end
        horizontal:SetHeight(thick)
        horizontal:Show()

        local r, g, b = 0.25, 0.25, 0.25
        if color then r, g, b = color.r, color.g, color.b end
        horizontal:SetVertexColor(r, g, b, 1)
        if not seam then return end
        seam:SetFrameStrata(header:GetFrameStrata())
        seam:SetFrameLevel(header:GetFrameLevel() + 1)
        vertical:SetSnapToPixelGrid(not solid)
        if pixelArt then vertical:SetTexelSnappingBias(0) end
        seam:ClearAllPoints()
        seam:SetPoint("TOP", horizontal, "BOTTOM", 0, join)
        seam:SetPoint("LEFT", right, "LEFT", 0, 0)
        if solid then
            seam:SetPoint("BOTTOM", solid._bottom, "TOP", 0, -pixel)
        else
            seam:SetPoint("BOTTOM", frame, "BOTTOM", 0, bottom - pixel)
        end
        seam:SetWidth(thick)
        if art then
            EUI.PlaceBorderDividerV(vertical, seam, true, true, style, size, px, es, filter)
        else
            vertical:SetColorTexture(1, 1, 1, 1)
            vertical:SetTexCoord(0, 1, 0, 1)
            vertical:ClearAllPoints()
            vertical:SetPoint("TOP", seam, "TOPLEFT", 0, 0)
            vertical:SetPoint("BOTTOM", seam, "BOTTOMLEFT", 0, 0)
            vertical:SetWidth(thick)
            vertical:Show()
        end
        vertical:SetVertexColor(r, g, b, 1)
        if dock then
            if not dockSeam then
                dockSeam = CreateFrame("Frame", nil, frame)
                dockLine = dockSeam:CreateTexture(nil, "OVERLAY")
            end
            dockSeam:SetFrameStrata(style and strata or borderStrata)
            dockSeam:SetFrameLevel(style and level + 3 or borderLevel - 1)
            dockSeam:SetWidth(thick)
            dockSeam:ClearAllPoints()
            local offset = 0
            if pixelArt then
                -- The mirrored companion's inner stroke begins six texels from its lead.
                local stroke = PP.SnapForES(thick * 6 / 32, es)
                local overhang = PP.SnapForES(thick * 2 / EUI.GetBorderCompanion(style, "sepSize"), es)
                offset = stroke - overhang
            end
            dockSeam:SetPoint("LEFT", frame, "RIGHT", offset, 0)
            if solid then
                dockSeam:SetPoint("TOP", solid._top, "BOTTOM")
                dockSeam:SetPoint("BOTTOM", solid._bottom, "TOP")
            else
                local extension = pixelArt and 2 * pixel or 0
                dockSeam:SetPoint("TOP", frame, "TOP", 0, -top + extension)
                dockSeam:SetPoint("BOTTOM", frame, "BOTTOM", 0, dockBottom - extension)
            end
            dockLine:SetSnapToPixelGrid(not solid)
            if pixelArt then dockLine:SetTexelSnappingBias(0) end
            if art then
                EUI.PlaceBorderDividerV(dockLine, dockSeam, true, true, style, size, px, es, filter)
            else
                dockLine:ClearAllPoints()
                dockLine:SetAllPoints(dockSeam)
                dockLine:SetColorTexture(1, 1, 1, 1)
                dockLine:SetTexCoord(0, 1, 0, 1)
                dockLine:Show()
            end
            dockLine:SetVertexColor(r, g, b, 1)
        end
        if dockSeam then dockSeam:SetShown(dock ~= nil) end
    end
    EUI.RegisterPxReapply(header, Paint)
    return function(outer, texture, step, thickness, tint, exact, attachment)
        border, style, size, key, color, px, dock = outer, texture, step, thickness, tint, exact, attachment
        Paint()
    end, header
end

function WSkin.CenteredWindowHeader(frame, topBar, title, opts)
    title:ClearAllPoints()
    local inset = opts and opts.titleInset
    if inset then
        title:SetPoint("LEFT", topBar, "LEFT", inset, 0)
        title:SetPoint("RIGHT", topBar, "RIGHT", -inset, 0)
    else
        title:SetPoint("CENTER", topBar, "CENTER")
    end
    title:SetJustifyH("CENTER")
    if EUI.IS_FOREVER or (opts and opts.styledDivider) then
        local paint, divider = WSkin.BuildWindowDividers(frame, topBar)
        WSkin.SetWindowBorderDetails(frame, nil, paint, true)
        return divider
    end
    if opts and opts.fallbackDivider then
        local line = SolidTex(GetFFD(frame).atlasBorderFrame, "OVERLAY", 1, 1, 1, 1)
        line:SetPoint("LEFT", topBar, "BOTTOMLEFT")
        line:SetPoint("RIGHT", topBar, "BOTTOMRIGHT")
        WSkin.SetWindowBorderDetails(frame, nil, function(_, _, size, _, color, px)
            line:SetShown(size ~= 0)
            line:SetHeight((px or 1) * EUI.PP.perfect / frame:GetEffectiveScale())
            if color then line:SetVertexColor(color.r, color.g, color.b)
            else line:SetVertexColor(0.25, 0.25, 0.25) end
        end, true)
        return line
    end
end

function WSkin.FlatRowHighlight(button, highlight)
    if not highlight then return end
    highlight:SetColorTexture(1, 1, 1, 0.08)
    highlight:SetBlendMode("BLEND")
    highlight:ClearAllPoints()
    highlight:SetAllPoints(button)
end

-- Generic action button -> flat dark block with a subtle white hover.
-- keepKeys preserves named regions (e.g. {"Icon"}).
local function ApplyButton(btn, d, keepKeys)
    local keep = {}
    if d.bg then keep[d.bg] = true end
    if d.hover then keep[d.hover] = true end
    if keepKeys then
        for _, k in ipairs(keepKeys) do
            local r = btn[k]; if r then keep[r] = true end
        end
    end
    FadeRegions(btn, keep)
    for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
        local fn = btn[getter]
        local t = fn and fn(btn)
        if t and not keep[t] then t:SetAlpha(0) end
    end
    for _, k in ipairs({ "Left", "Middle", "Right", "LeftSeparator", "RightSeparator" }) do
        local r = btn[k]; if r and not keep[r] and r.SetAlpha then r:SetAlpha(0) end
    end

    local fill = d.bg
    if not fill then
        fill = btn:CreateTexture(nil, "BACKGROUND")
        d.bg = fill
    end
    fill:SetColorTexture(Theme.bgR, Theme.bgG, Theme.bgB, Theme.bgA)
    fill:SetAllPoints(btn)
    ButtonBorder(btn, d)

    -- Under the border frame, and rounded with the fill (RoundControl).
    local hover = d.hover
    if not hover then
        hover = btn:CreateTexture(nil, "HIGHLIGHT")
        d.hover = hover
    end
    hover:SetColorTexture(1, 1, 1, 0.05)
    hover:SetAllPoints(btn)

    -- Label font stays Blizzard's (color-only text policy).
    Register(btn, keep)
    TrackControl(btn, d)
end

function WSkin.Button(btn, keepKeys)
    if not btn or btn:IsForbidden() then return end
    WSkin.CompleteSetup(btn, "skinned", ApplyButton, keepKeys)
end

-- Force a button's label white (color only, font untouched). Many action
-- buttons render their enabled text in Blizzard gold; this is opt-in per call
-- (WSkin.Button leaves labels alone). Buttons re-apply their font object when
-- re-enabled, so re-white on every OnEnable as well as now.
function WSkin.WhiteButtonLabel(btn)
    if not btn or (btn.IsForbidden and btn:IsForbidden()) then return end
    local lab = btn.Text or (btn.GetFontString and btn:GetFontString())
    if not lab then return end
    WSkin.White(lab)
    local d = GetFFD(btn)
    if not d.whiteHook then
        d.whiteHook = true
        if btn.HookScript then btn:HookScript("OnEnable", function() WSkin.White(lab) end) end
    end
end

-- Like WhiteButtonLabel, but the label mirrors the native enabled/disabled states:
-- white when clickable, gray when not (a plain white label leaves a disabled button
-- reading as active, since our color write overrides the disabled-font gray).
function WSkin.StateButtonLabel(btn)
    if not btn or (btn.IsForbidden and btn:IsForbidden()) then return end
    local lab = btn.Text or (btn.GetFontString and btn:GetFontString())
    if not lab then return end
    local d = GetFFD(btn)
    if d.stateHook then return end
    d.stateHook = true
    local function reflect()
        if btn:IsEnabled() then WSkin.White(lab) else lab:SetTextColor(0.5, 0.5, 0.5) end
    end
    if btn.HookScript then
        btn:HookScript("OnEnable", reflect)
        btn:HookScript("OnDisable", reflect)
    end
    reflect()
end

-- Search / input box -> near-black block, border, art gone.
-- opts.padInput = widen left + inset the text; opts.noBorder = skip border.
function WSkin.EditBox(eb, opts)
    if not eb or eb:IsForbidden() then return end
    local d = GetFFD(eb)
    if d.bg then return end
    FadeRegions(eb)
    for _, k in ipairs({ "Left", "Right", "Middle", "Mid" }) do
        local r = eb[k]; if r and r.SetAlpha then r:SetAlpha(0) end
    end
    if opts and opts.padInput and EllesmereUI._WSkinPadInput then EllesmereUI._WSkinPadInput(eb) end
    local fill = SolidTex(eb, "BACKGROUND", 0.02, 0.02, 0.02, 1)
    fill:SetAllPoints(eb)
    d.bg = fill
    -- Same border as WSkin.Button (theme defaults).
    if not (opts and opts.noBorder) then AddBorder(eb) end
end

-- Checkbox -> dark block + accent tick. opts.stockCheck leaves the checkmark
-- color to Blizzard (windows where check tint carries meaning, e.g. the
-- addon list's enabled states). opts.hover: a white hover wash of that alpha
-- over the box (the highlight texture is cleared).
function WSkin.Checkbox(cb, opts)
    if not cb or cb:IsForbidden() then return end
    local d = GetFFD(cb)
    if d.skinned then return end
    d.skinned = true
    if cb.SetNormalTexture then cb:SetNormalTexture("") end
    if cb.SetPushedTexture then cb:SetPushedTexture("") end
    if cb.SetHighlightTexture then cb:SetHighlightTexture("") end
    -- Some checkbox templates draw the box border as a separate region rather
    -- than the Normal texture, so fade every existing texture except the
    -- checkmark before laying down our own flat box. (No-op for plain
    -- checkboxes: they carry nothing beyond Normal/Pushed/Highlight/Checked.)
    local checked = cb.GetCheckedTexture and cb:GetCheckedTexture()
    local dchecked = cb.GetDisabledCheckedTexture and cb:GetDisabledCheckedTexture()
    local regions = { cb:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r and r ~= checked and r ~= dchecked
           and r.IsObjectType and r:GetObjectType() == "Texture" then
            r:SetAlpha(0)
        end
    end
    local fill = SolidTex(cb, "BACKGROUND", 0.02, 0.02, 0.02, 1)
    fill:SetPoint("TOPLEFT", 4, -4)
    fill:SetPoint("BOTTOMRIGHT", -4, 4)
    d.bg = fill
    if opts and opts.hover then
        local hover = SolidTex(cb, "HIGHLIGHT", 1, 1, 1, opts.hover)
        hover:SetPoint("TOPLEFT", 4, -4)
        hover:SetPoint("BOTTOMRIGHT", -4, 4)
        d.hover = hover
    end
    -- Border rides the checkbox frame by default; when the frame is larger
    -- than its visible box (opts.borderInset), put the border on an inset
    -- child so it hugs the actual box instead of sitting proud of it.
    local bi = opts and opts.borderInset
    if bi and bi > 0 then
        local bh = CreateFrame("Frame", nil, cb)
        bh:SetPoint("TOPLEFT", bi, -bi)
        bh:SetPoint("BOTTOMRIGHT", -bi, bi)
        bh:SetFrameLevel(cb:GetFrameLevel() + 1)
        AddBorder(bh, 0.25, 0.25, 0.25, 1)
        d.borderHost = bh
    else
        AddBorder(cb, 0.25, 0.25, 0.25, 1)
    end
    if checked and not (opts and opts.stockCheck) then
        checked:SetVertexColor(Theme.accR, Theme.accG, Theme.accB, 1)
    end
    -- Rounded with the windows: the box is the border's frame; the fill sits
    -- 4 inside the checkbox, so inside a box smaller than that it spans it.
    d.ctlCheck, d.ctlBox = true, d.borderHost
    local fillInset = 4 - ((bi and bi > 0) and bi or 0)
    d.ctlFillInset = fillInset > 0 and fillInset or nil
    TrackControl(cb, d)
end

-- Modern dropdown / legacy selector -> flat block. Nil-guarded per template.
function WSkin.Dropdown(dd)
    if not dd or dd:IsForbidden() then return end
    local d = GetFFD(dd)
    if d.skinned then return end
    d.skinned = true
    FadeRegions(dd)
    local name = dd.GetName and dd:GetName()
    if name then
        for _, suffix in ipairs({ "Left", "Middle", "Right" }) do
            local r = _G[name .. suffix]; if r and r.SetAlpha then r:SetAlpha(0) end
        end
    end
    if dd.Background then dd.Background:SetAlpha(0) end
    if dd.Texture then dd.Texture:SetAlpha(0) end
    local fill = SolidTex(dd, "BACKGROUND", Theme.bgR, Theme.bgG, Theme.bgB, Theme.bgA)
    fill:SetAllPoints(dd)
    d.bg = fill
    AddBorder(dd, 0.25, 0.25, 0.25, 1)
    -- Slight lighten on hover.
    local hover = SolidTex(dd, "HIGHLIGHT", 1, 1, 1, 0.05)
    hover:SetAllPoints(dd)
    d.hover = hover
    -- Our own arrow on the right (Blizzard's is faded with the rest).
    -- Sized to the atlas's native 62x44 aspect.
    local arrow = dd:CreateTexture(nil, "OVERLAY")
    arrow:SetAtlas("Azerite-PointingArrow")
    arrow:SetSize(14, 10)
    arrow:SetPoint("RIGHT", dd, "RIGHT", -6, 0)
    d.arrow = arrow
    -- Label recolored white; the font itself stays Blizzard's.
    local label = dd.Text or (dd.GetFontString and dd:GetFontString())
    if label then WSkin.White(label) end
end

-- AH-style click-to-sort header bar over a list's HeaderContainer: a 50% near-
-- black strip spanning the LIST's own width and riding the header row, column
-- 3-slice art flattened to invisible plates with white labels and a
-- full-strip-height hover. Re-run from the list's refresh / OnShow hook since
-- columns pool and rebuild. No wash dependency (unlike the AH pack's own
-- wash-relative seating) -- the strip spans the list rect directly.
function WSkin.SortHeaderBar(list)
    local hc = list and list.HeaderContainer
    if not hc then return end
    local sd = GetFFD(list)
    if not sd.strip then
        local sTex = list:CreateTexture(nil, "BACKGROUND", nil, 1)
        sTex:SetColorTexture(0.02, 0.02, 0.02, 0.5)
        sTex:SetHeight(24)
        sd.strip = sTex
        sd.fill = sTex   -- protected key so a Restrip never fades our own strip
    end
    sd.strip:SetAlpha(1)
    local ll0, lr0 = list:GetLeft(), list:GetRight()
    local hl0 = hc:GetLeft()
    if ll0 and lr0 and hl0 then
        sd.strip:ClearAllPoints()
        sd.strip:SetPoint("TOPLEFT", hc, "TOPLEFT", ll0 - hl0, 2)
        sd.strip:SetPoint("TOPRIGHT", hc, "TOPLEFT", lr0 - hl0, 2)
    end
    local children = { hc:GetChildren() }
    for i = 1, #children do
        local col = children[i]
        if col and col.GetObjectType and col:GetObjectType() == "Button" then
            local hd = GetFFD(col)
            if not hd.bg then
                for _, k2 in ipairs({ "Left", "Middle", "Right" }) do
                    local t2 = col[k2]
                    if t2 and t2.SetTexture then t2:SetTexture("") end
                end
                -- Blizzard's sort arrow stays: it shows and flips on the sorted column.
                WSkin.FadeRegions(col, col.Arrow and { [col.Arrow] = true })
                local bg = SolidTex(col, "BACKGROUND", 0.02, 0.02, 0.02, 0)
                bg:SetPoint("TOPLEFT", 1, -1)
                bg:SetPoint("BOTTOMRIGHT", -1, 1)
                hd.bg = bg
                local hov = SolidTex(col, "HIGHLIGHT", 1, 1, 1, 0.1)
                hov:SetAllPoints(col)
                hd.hover = hov
            end
            local fs = col.GetFontString and col:GetFontString()
            if fs then WSkin.White(fs) end
            local strip = sd.strip
            if hd.hover and strip and strip.GetTop then
                local st, sbot = strip:GetTop(), strip:GetBottom()
                local ct, cbot = col:GetTop(), col:GetBottom()
                if st and sbot and ct and cbot then
                    hd.hover:ClearAllPoints()
                    hd.hover:SetPoint("TOPLEFT", col, "TOPLEFT", 0, st - ct)
                    hd.hover:SetPoint("BOTTOMRIGHT", col, "BOTTOMRIGHT", 0, sbot - cbot)
                end
            end
        end
    end
end

-- MinimalScrollBar -> strip track/arrows; the thumb becomes a slim 5px white
-- strip centered in the thumb's hit area (the house scrollbar look).
-- keepSteppers leaves the up/down arrows as Blizzard draws them; only the
-- track art and the thumb change, in place.
function WSkin.ScrollBar(sb, keepSteppers)
    if not sb or sb:IsForbidden() then return end
    local d = GetFFD(sb)
    if d.skinned then return end
    d.skinned = true
    if not keepSteppers then
        for _, k in ipairs({ "Back", "Forward" }) do
            local b = sb[k]
            if b then
                FadeRegions(b)
                if b.Texture then b.Texture:SetAlpha(0) end
            end
        end
    end
    local track = sb.Track
    if track then FadeRegions(track) end
    local thumb = (track and track.Thumb) or (sb.GetThumb and sb:GetThumb())
    if thumb and not GetFFD(thumb).bg then
        FadeRegions(thumb)
        local t = SolidTex(thumb, "ARTWORK", 1, 1, 1, 0.3)
        t:SetPoint("TOP", thumb, "TOP", 0, 0)
        t:SetPoint("BOTTOM", thumb, "BOTTOM", 0, 0)
        t:SetWidth(4)
        GetFFD(thumb).bg = t
    end
end

-- Recursively flatten any MinimalScrollBar under a frame. Shallow + one-time
-- (guarded per bar); used at skin time only, never in per-update hooks.
function WSkin.ScrollBarsIn(frame, depth)
    depth = depth or 0
    if not frame or depth > 7 or frame:IsForbidden() then return end
    local children = { frame:GetChildren() }
    for i = 1, #children do
        local child = children[i]
        if child and not WalkExempt(child) and not WSkin.IsForeignFrame(child, frame) then
            if child.Track and (child.Back or child.Forward) then WSkin.ScrollBar(child) end
            WSkin.ScrollBarsIn(child, depth + 1)
        end
    end
end

-- Close (X) button -> strip art, draw the house close glyph.
function WSkin.CloseButton(btn)
    if not btn or btn:IsForbidden() then return end
    local d = GetFFD(btn)
    if d.x then return end
    if btn.SetNormalTexture then btn:SetNormalTexture("") end
    if btn.SetPushedTexture then btn:SetPushedTexture("") end
    if btn.SetHighlightTexture then btn:SetHighlightTexture("") end
    if btn.SetDisabledTexture then btn:SetDisabledTexture("") end
    FadeRegions(btn)
    local x = btn:CreateTexture(nil, "OVERLAY")
    x:SetAtlas("uitools-icon-close")
    x:SetSize(14, 14)
    x:SetPoint("CENTER", -2, 0)
    x:SetVertexColor(1, 1, 1, 0.75)
    d.x = x
    btn:HookScript("OnEnter", function() if d.x then d.x:SetVertexColor(1, 1, 1, 1) end end)
    btn:HookScript("OnLeave", function() if d.x then d.x:SetVertexColor(1, 1, 1, 0.75) end end)
end

-- Active-filter reset "X": strips Blizzard's glyph, draws house
-- uitools-icon-close above the dropdown border (white 0.9->1 on hover).
-- `host` = the dropdown it rides (frame-level layering); idempotent via FFD.x.
-- The window packs' filter dropdowns and the Group Finder's search filter.
function WSkin.FilterResetX(rb, host)
    if not rb or rb:IsForbidden() then return end
    local rd = GetFFD(rb)
    if rd.x then return end
    local regions = { rb:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r and r.IsObjectType and r:GetObjectType() == "Texture" then r:SetAlpha(0) end
    end
    for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture" }) do
        local t = rb[g] and rb[g](rb)
        if t and t.SetAlpha then t:SetAlpha(0) end
    end
    if host then rb:SetFrameLevel(host:GetFrameLevel() + 5) end
    local x = rb:CreateTexture(nil, "OVERLAY", nil, 7)
    x:SetAtlas("uitools-icon-close", false)
    x:SetSize(10, 10)
    x:SetPoint("CENTER", rb, "CENTER", 0, 0)
    x:SetVertexColor(1, 1, 1, 0.9)
    rd.x = x
    rb:HookScript("OnEnter", function() x:SetVertexColor(1, 1, 1, 1) end)
    rb:HookScript("OnLeave", function() x:SetVertexColor(1, 1, 1, 0.9) end)
end

-- Refresh button -> strip its art and draw the house white UI-RefreshButton
-- glyph (desaturated, white at 0.9, full on hover). The Group Finder, Auction
-- House, crafting orders and WoW Forever Looking For Group refresh buttons.
function WSkin.RefreshGlyph(rb)
    if not rb or rb:IsForbidden() then return end
    local d = GetFFD(rb)
    if d.refreshGlyph then return end
    if not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("UI-RefreshButton")) then return end
    local regions = { rb:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r and r.IsObjectType and r:GetObjectType() == "Texture" then r:SetAlpha(0) end
    end
    for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
        local t = rb[g] and rb[g](rb)
        if t and t.SetAlpha then t:SetAlpha(0) end
    end
    local glyph = rb:CreateTexture(nil, "OVERLAY")
    glyph:SetAtlas("UI-RefreshButton", false)
    glyph:SetSize(16, 16)
    glyph:SetPoint("CENTER")
    glyph:SetDesaturated(true)
    glyph:SetVertexColor(1, 1, 1, 0.9)
    d.refreshGlyph = glyph
    rb:HookScript("OnEnter", function() glyph:SetVertexColor(1, 1, 1, 1) end)
    rb:HookScript("OnLeave", function() glyph:SetVertexColor(1, 1, 1, 0.9) end)
end

-- Page-nav / arrow button -> flat block with a house arrow texture
-- (falls back to a text glyph for unmapped characters).
local PAGE_ARROWS = {
    ["<"] = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-left.png",
    [">"] = "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-arrow-right.png",
}
function WSkin.PageButton(btn, ch, size)
    if not btn or btn:IsForbidden() then return end
    local d = GetFFD(btn)
    if d.block then return end
    d.block = true
    for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
        local fn = btn[g]; local t = fn and fn(btn)
        if t and t.SetAlpha then t:SetAlpha(0) end
    end
    local bg = SolidTex(btn, "BACKGROUND", Theme.bgR, Theme.bgG, Theme.bgB, Theme.bgA)
    bg:SetAllPoints(btn)
    d.bg = bg
    AddBorder(btn)
    local tex = PAGE_ARROWS[ch]
    if tex then
        local arrow = btn:CreateTexture(nil, "OVERLAY")
        arrow:SetTexture(tex)
        local s = size or 14
        arrow:SetSize(s, s)
        arrow:SetPoint("CENTER")
        arrow:SetAlpha(0.9)
        d.arrow = arrow
    else
        local fs = btn:CreateFontString(nil, "OVERLAY")
        fs:SetFont(Theme.fontPath, size or 14, Theme.fontFlag or "")
        fs:SetPoint("CENTER")
        fs:SetText(ch)
        fs:SetTextColor(1, 1, 1, 0.9)
        d.arrow = fs
    end
    local hover = SolidTex(btn, "HIGHLIGHT", 1, 1, 1, 0.1)
    hover:SetAllPoints(btn)
    d.hover = hover
    -- Disabled (can't page further) -> whole block at half opacity.
    local function reflect()
        btn:SetAlpha(btn:IsEnabled() and 1 or 0.5)
    end
    btn:HookScript("OnEnable", reflect)
    btn:HookScript("OnDisable", reflect)
    reflect()
    TrackControl(btn, d)
end

-- Find PrevPageButton/NextPageButton anywhere shallow under a frame.
function WSkin.PagingIn(frame, depth)
    depth = depth or 0
    if not frame or depth > 8 or not frame.GetChildren or frame:IsForbidden() then return end
    if WalkExempt(frame) or (depth > 0 and WSkin.IsForeignFrame(frame)) then return end
    if frame.PrevPageButton then WSkin.PageButton(frame.PrevPageButton, "<") end
    if frame.NextPageButton then WSkin.PageButton(frame.NextPageButton, ">") end
    local children = { frame:GetChildren() }
    for i = 1, #children do
        WSkin.PagingIn(children[i], depth + 1)
    end
end

-- 1px black frame around a texture region (squared icons).
function WSkin.BorderRegion(parent, region)
    if not (parent and region) then return end
    local d = GetFFD(region)
    if d.bordered then return end
    d.bordered = true
    local function line()
        local t = parent:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(0, 0, 0, 1)
        return t
    end
    local t, b, l, r = line(), line(), line(), line()
    t:SetPoint("TOPLEFT", region, "TOPLEFT", -1, 1);        t:SetPoint("TOPRIGHT", region, "TOPRIGHT", 1, 1);        t:SetHeight(1)
    b:SetPoint("BOTTOMLEFT", region, "BOTTOMLEFT", -1, -1); b:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", 1, -1); b:SetHeight(1)
    l:SetPoint("TOPLEFT", region, "TOPLEFT", -1, 1);        l:SetPoint("BOTTOMLEFT", region, "BOTTOMLEFT", -1, -1);  l:SetWidth(1)
    r:SetPoint("TOPRIGHT", region, "TOPRIGHT", 1, 1);       r:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", 1, -1); r:SetWidth(1)
end

function WSkin.SetIconCrop(icon, inset)
    return pcall(icon.SetTexCoord, icon, inset, 1 - inset, inset, 1 - inset)
end

-------------------------------------------------------------------------------
--  SQUARE QUALITY BORDERS for item tiles.
--
--  Blizzard's own quality ring, `IconBorder`, is ROUNDED. Every pack that
--  squares an icon therefore strips it -- it defeats the square crop
--  underneath and reads as the "border that keeps coming back" -- and until
--  now nothing replaced it, which left reward tiles with no rarity cue at all.
--
--  This draws the same 1px square edge the LOOT WINDOW already ships:
--  PP.CreateBorder, whose strips are integer physical thickness and immune to
--  pixel snapping, so no side can round away to 0 at a fractional UI scale.
--  A plain 4-texture border does round away, which is why this does not simply
--  extend WSkin.BorderRegion above.
--
--  The COLOR is read back off Blizzard's ring rather than re-derived from an
--  itemID. Deriving it would mean C_Item quality lookups on items whose data
--  may not be cached yet -- an async load, a second source of truth, and a
--  guaranteed drift from whatever Blizzard decided. The ring already holds the
--  answer: shown iff the quality has a color, vertex-colored to it.
-------------------------------------------------------------------------------

-- Uncommon and up ONLY, matched to what the loot window already shipped so the
-- surfaces cannot drift apart. Poor and common rings are achromatic (grey,
-- white) while every quality from green up is saturated, so a CHROMA test
-- sorts them with no item-quality lookup at all. Returns nil for "no rarity to
-- show", which the caller renders as the ordinary black edge.
local QUALITY_CHROMA = 0.1
function WSkin.RingQuality(ring)
    if not (ring and ring.IsShown and ring.GetVertexColor) then return end
    -- SHOWN, not alpha: the packs alpha these rings to 0 to hide the rounded
    -- art, and Blizzard drives visibility with SetShown. Testing alpha here
    -- would read our own edit and call every item common.
    if not ring:IsShown() then return end
    local r, g, b = ring:GetVertexColor()
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return end
    if (math.max(r, g, b) - math.min(r, g, b)) <= QUALITY_CHROMA then return end
    return r, g, b
end

-- Tiles whose border follows Blizzard's ring, so the hook below knows which
-- buttons are its business. Weak: a pooled tile going away takes its entry.
local _qTiles = setmetatable({}, { __mode = "k" })
local _qHooked = false

local function PaintQuality(btn)
    local host = _qTiles[btn]
    if not host then return end
    local PP = EUI and (EUI.PanelPP or EUI.PP)
    if not (PP and PP.SetBorderColor) then return end
    -- The border stays up on an EMPTY slot, black, and that is deliberate.
    --
    -- It was briefly hidden when the icon was (Blizzard hides an item button's
    -- icon when the slot is empty), on the theory that a grid of empty outlined
    -- boxes looked broken. The opposite turned out to be true in game: those
    -- boxes ARE the slot -- they show where an item can be dropped -- and with
    -- them gone the trade window read as having no item slots at all. Empty is
    -- black, filled is the rarity.
    local r, g, b = WSkin.RingQuality(btn.IconBorder)
    -- No rarity -> BLACK, not hidden: every other icon in the suite carries a
    -- 1px black edge, so a common drop should look like the rest of them
    -- rather than like a tile that lost its border.
    PP.SetBorderColor(host, r or 0, g or 0, b or 0, 1)
end

-- Runs inside Blizzard's call stack, from bag and bank updates as well as ours.
-- The registry test comes FIRST so an unrelated item button costs one weak
-- table lookup and nothing else, and the paint is pcall'd so a throw here can
-- never surface as an error inside their update.
--
-- Painting immediately is correct, unlike the widget-bar covers: hooksecurefunc
-- runs AFTER the original, and SetItemButtonQuality has already shown and
-- vertex-colored the ring by the time it returns, so there is nothing to wait
-- for.
local function OnItemButtonQuality(btn)
    if not _qTiles[btn] then return end
    pcall(PaintQuality, btn)
end

-- Give `icon` a square 1px border on `owner`, colored by item quality.
--
-- With no explicit color the border FOLLOWS Blizzard's ring, repainting
-- whenever SetItemButtonQuality touches the button -- which is what makes
-- pooled tiles correct without any pack having to guess when Blizzard
-- repopulates them. Pass r,g,b for surfaces that have no ring to read
-- (the loot roll popups carry quality in an ATLAS NAME instead).
function WSkin.QualityBorder(owner, icon, r, g, b)
    if not (owner and icon) then return end
    -- Same hazard as every other frame-creating helper here: CreateFrame on a
    -- forbidden owner THROWS, and callers are pcall-isolated per WINDOW, so an
    -- unguarded throw takes out the rest of that window's pass rather than one
    -- icon's border.
    if owner.IsForbidden and owner:IsForbidden() then return end
    if icon.IsForbidden and icon:IsForbidden() then return end
    local PP = EUI and (EUI.PanelPP or EUI.PP)
    if not (PP and PP.CreateBorder) then
        -- Older EllesmereUI without the pixel-perfect border API: fall back to
        -- the plain black edge rather than leaving the tile with nothing.
        WSkin.BorderRegion(owner, icon)
        return
    end
    local d = GetFFD(owner)
    local host = d.qBorder
    if not host then
        -- Its OWN frame, anchored to the ICON rather than the button: the
        -- button rect is larger than its icon on most of these templates, and
        -- PP.CreateBorder spans whatever frame it is handed.
        host = CreateFrame("Frame", nil, owner)
        -- ONE PIXEL OUTSIDE the icon, not on its edge. Sitting exactly on the
        -- rect put the strips on the same pixels the icon draws, so the icon
        -- won and the border looked like it was being clipped through --
        -- visible on any icon with light content at the edge. Outset by 1 it
        -- rings the icon and nothing can overlap it.
        host:SetPoint("TOPLEFT", icon, "TOPLEFT", -1, 1)
        host:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 1, -1)
        -- ...and well clear of the button's own layers. Item buttons stack
        -- icon, overlays, quest markers and an alert frame, and some templates
        -- raise their own level (trade calls RaiseFrameLevelByTwo).
        if owner.GetFrameLevel then
            host:SetFrameLevel(owner:GetFrameLevel() + 6)
        end
        PP.CreateBorder(host, 0, 0, 0, 1, 1, "OVERLAY", 7)
        d.qBorder = host
    end
    if r then
        _qTiles[owner] = nil
        if PP.SetBorderColor then PP.SetBorderColor(host, r, g, b, 1) end
        return host
    end
    _qTiles[owner] = host

    -- TWO ways Blizzard sets a quality, and one of them the global hook below
    -- cannot see.
    --
    -- The global SetItemButtonQuality delegates to `button:SetItemButtonQuality`
    -- whenever the button has that method -- so a caller that invokes the
    -- METHOD directly never passes through the global at all. MerchantFrame is
    -- exactly that caller (`self.ItemButton:SetItemButtonQuality(...)`), which
    -- is why a vendor tile would otherwise sit on a stale color forever while
    -- quest rewards and loot worked fine.
    --
    -- Hooking the instance covers both routes at once: the global's own
    -- delegation lands here too. Marked in FFD, since a pooled tile is
    -- re-skinned on every pass and must not stack hooks.
    if type(owner.SetItemButtonQuality) == "function" and not d.qMethodHook then
        d.qMethodHook = true
        pcall(hooksecurefunc, owner, "SetItemButtonQuality", OnItemButtonQuality)
    end
    -- Still needed for buttons with NO method, where the global does the work
    -- itself (SetItemButtonQuality_Base).
    if not _qHooked and type(_G.SetItemButtonQuality) == "function" then
        _qHooked = true
        hooksecurefunc("SetItemButtonQuality", OnItemButtonQuality)
    end
    PaintQuality(owner)
    return host
end

-- One quest-style reward tile: drop the parchment name plate and every ring
-- stacked on the icon, white the name, square the icon and give it the rarity
-- border.
--
-- Lives here rather than in a pack because THREE places need the identical
-- treatment -- the NPC quest window, the map/quest-log rewards frame, and the
-- lazy-creation hook on QuestInfo_GetRewardButton -- and WindowPacks has no
-- headroom for another file-scope local.
--
-- NameFrame is the box round the name; IconBorder is the ROUNDED quality ring,
-- stripped because it defeats the square crop, with its color read back onto
-- the square border by SquareIcon's `quality` flag.
local REWARD_TILE_ART = { "NameFrame", "IconBorder", "IconOverlay",
                          "IconOverlay2", "IconBorder2" }
function WSkin.QuestRewardTile(btn)
    if not btn or (btn.IsForbidden and btn:IsForbidden()) then return end
    -- parentKey OR global name. LargeItemButtonTemplate declares these with
    -- both (`name="$parentNameFrame" parentKey="NameFrame"`), but the small
    -- quest template and the trade window's own tiles declare the same art
    -- with NO parentKey -- and a lookup that only tries the key silently finds
    -- nothing and leaves the plate up.
    local n = btn.GetName and btn:GetName()
    for i = 1, #REWARD_TILE_ART do
        local k = REWARD_TILE_ART[i]
        local t = btn[k] or (n and _G[n .. k])
        if t and t.SetAlpha and t.IsObjectType and t:GetObjectType() == "Texture" then
            t:SetAlpha(0)
        end
    end
    if btn.Name and btn.Name.SetTextColor then btn.Name:SetTextColor(1, 1, 1) end
    WSkin.SquareIcon(btn.Icon, btn, true)
end

-- Every reward tile under `frame`, named or not.
--
-- RewardButtons alone is NOT enough. A /framestack over the "may have
-- additional rewards" tile shows it as `MapQuestInfoRewardsFrame.<hex>` -- an
-- ANONYMOUS child. QuestInfo_GetRewardButton NAMES the buttons it creates
-- ($parentQuestInfoItem1...), so an unnamed tile did not come from there and
-- is never in RewardButtons; it comes from one of the frame's own pools.
--
-- So the named list is walked first and then the CHILDREN, with anything
-- carrying a reward tile's shape treated as one. Every probe is pcall'd: a
-- quest rewards frame can hold widget-backed children whose field access
-- throws, and one of those must not take the pass down.
local function LooksLikeRewardTile(f)
    return (f.NameFrame ~= nil) or (f.Icon ~= nil)
end
-- Children as a TABLE, passed BY ARGUMENT to pcall. The obvious spelling,
-- pcall(function() return { f:GetChildren() } end), allocates a fresh CLOSURE
-- on every call -- the exact thing this file's own KidsOf helpers exist to
-- avoid, and this runs on every quest display.
local function RewardKids(f)
    return { f:GetChildren() }
end
function WSkin.QuestRewardTiles(frame)
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return end
    local rb = frame.RewardButtons
    if rb then
        for i = 1, #rb do WSkin.QuestRewardTile(rb[i]) end
    end
    if not frame.GetChildren then return end
    local okKids, kids = pcall(RewardKids, frame)
    if not okKids or not kids then return end
    for i = 1, #kids do
        local ch = kids[i]
        local okShape, isTile = pcall(LooksLikeRewardTile, ch)
        if okShape and isTile then WSkin.QuestRewardTile(ch) end
    end
end

-- Item button icons. The newer item button code (WoW Forever's today; retail's
-- may follow) undoes a one-time square in two ways, both handled here so every
-- SquareIcon caller, ours and the skinning API's, gets the same square icon:
--  - ItemButtonMixin:PostOnLoad rounds the icon's corners with the button's own
--    Mask (the normal and pushed textures' too). A corner rounding, not a shape,
--    so SquareIcon drops it (Unround) and squares the icon as on retail.
--  - SetItemButtonTexture resets the icon's tex coords on every call. SquareIcon
--    records the button's own icon (Keep) and post-hooks the setter, global and
--    method (QualityBorder's two routes), to square it again once the coords read
--    full. An atlas (the empty slot art) keeps its own coords, and on a client
--    whose setter keeps the crop the hook only reads it.
-- Weak: a pooled button going away takes its entry; the hook tests the registry
-- first, so an unrelated item button costs one table lookup.
local ItemCrop = { tiles = setmetatable({}, { __mode = "k" }), insets = setmetatable({}, { __mode = "k" }), hooked = false }

-- The texture SetItemButtonTexture paints: Blizzard's GetItemButtonIconTexture,
-- which errors on an unnamed button without an icon key.
function ItemCrop.OwnIcon(btn)
    local n = btn.GetName and btn:GetName()
    return btn.Icon or btn.icon or (n and _G[n .. "IconTexture"])
end

-- Remove `only` from tex's masks, or every mask when `only` is nil.
function ItemCrop.DropMasks(tex, only)
    if not (tex and tex.GetNumMaskTextures and tex.RemoveMaskTexture) then return end
    for i = tex:GetNumMaskTextures(), 1, -1 do
        local m = tex:GetMaskTexture(i)
        if m and (not only or m == only) then tex:RemoveMaskTexture(m) end
    end
end

-- The stock rounding only: an item button's own Mask as the icon's one mask.
-- Any other mask is a shape, and the icon stays native.
function WSkin.RemoveStockItemMask(btn, icon)
    if btn.IsForbidden and btn:IsForbidden() then return end
    local m = btn.Mask
    if not (m and type(btn.SetItemButtonTexture) == "function" and icon.GetNumMaskTextures
            and icon:GetNumMaskTextures() == 1 and icon:GetMaskTexture(1) == m) then
        return
    end
    ItemCrop.DropMasks(icon, m)
    ItemCrop.DropMasks(btn.GetNormalTexture and btn:GetNormalTexture(), m)
    ItemCrop.DropMasks(btn.GetPushedTexture and btn:GetPushedTexture(), m)
end

function ItemCrop.OnTexture(btn)
    local icon = ItemCrop.tiles[btn]
    if not icon then return end
    local l, _, _, _, r = icon:GetTexCoord()
    if l == 0 and r == 1 then WSkin.SetIconCrop(icon, ItemCrop.insets[btn] or 0.08) end
end

function ItemCrop.Keep(btn, icon)
    if ItemCrop.tiles[btn] == icon then return end
    if (btn.IsForbidden and btn:IsForbidden()) or ItemCrop.OwnIcon(btn) ~= icon then return end
    ItemCrop.tiles[btn] = icon
    local d = GetFFD(btn)
    if type(btn.SetItemButtonTexture) == "function" and not d.cropMethodHook then
        d.cropMethodHook = true
        pcall(hooksecurefunc, btn, "SetItemButtonTexture", ItemCrop.OnTexture)
    end
    -- Buttons with no method (quest reward tiles) go through the global alone.
    if not ItemCrop.hooked and type(_G.SetItemButtonTexture) == "function" then
        ItemCrop.hooked = true
        hooksecurefunc("SetItemButtonTexture", ItemCrop.OnTexture)
    end
end

-- An item button's own icon cropped at the caller's inset (the character and
-- inspect sheets' Icon Zoom) with no border of ours: the stock rounding goes
-- and the crop is kept through SetItemButtonTexture, as SquareIcon does at its
-- fixed inset. A later call changes the inset.
function WSkin.KeepIconCrop(btn, icon, inset)
    if not (btn and icon and icon.SetTexCoord) then return end
    WSkin.RemoveStockItemMask(btn, icon)
    ItemCrop.insets[btn] = inset
    ItemCrop.Keep(btn, icon)
    WSkin.SetIconCrop(icon, inset)
end

-- Square an icon texture (crop the baked bevel) and optionally border it.
--
-- `quality` true asks for the rarity-colored border above instead of the plain
-- black one. Routed through here rather than called alongside it so the MASK
-- GUARDS below stay the single authority: a masked icon renders as a shape,
-- and a square border drawn round it is exactly as wrong as a square crop.
-- An item button's own icon is the exception both ways (ItemCrop above): its
-- stock corner rounding goes, and its crop survives SetItemButtonTexture. The
-- button is `parent`, else the icon's own parent.
--
-- Returns true when the crop actually happened, so a caller that needs to
-- border a masked-icon surface itself can tell whether it may.
function WSkin.SquareIcon(icon, parent, quality)
    if not icon or not icon.SetTexCoord then return end
    local btn = parent or (icon.GetParent and icon:GetParent())
    if btn then WSkin.RemoveStockItemMask(btn, icon) end
    -- A texture with a MaskTexture rejects SetTexCoord outright (hard Lua
    -- error, e.g. the special first-catch loot toast masks its icon). Leave
    -- masked icons fully native -- no crop, and no square border drawn
    -- around what the mask renders as a shape.
    if icon.GetNumMaskTextures and icon:GetNumMaskTextures() > 0 then return end
    -- The count sees only AddMaskTexture masks; a legacy SetMask() mask is
    -- invisible to it and still rejects SetTexCoord (field: fishing loot
    -- toast on a build that already carried the count guard). The call
    -- itself is the only reliable probe -- on rejection the icon stays
    -- native, same as the counted case.
    if not WSkin.SetIconCrop(icon, 0.08) then return end
    if btn then ItemCrop.Keep(btn, icon) end
    if parent and quality then
        WSkin.QualityBorder(parent, icon)
    elseif parent then
        WSkin.BorderRegion(parent, icon)
    end
    return true
end

-- The house item slot (bag, bank and inventory buttons of the ItemButton family;
-- the public skinning API's S.ItemButton): the icon square-cropped on a dark
-- plate, a square 1px border in the item's rarity color (black when common or
-- empty; it follows SetItemButtonQuality, QualityBorder above) and a flat hover.
-- Faded: the slot frame art (NormalTexture) and the round quality ring
-- (IconBorder, whose color drives the square border). Every mask goes, so a
-- round template squares too: the icon's, the normal and pushed textures' and
-- the overlays' that sit on the icon. Everything functional stays as it is:
-- count, cooldown, the search, context and profession overlays, the quest, junk
-- and upgrade marks, the new item glow, the pushed art.
-- opts.icon: the icon texture when it is not the button's Icon / icon /
-- <name>IconTexture. A re-call repaints the rarity border and nothing else.
local ITEM_SLOT_OVERLAYS = { "searchOverlay", "ItemContextOverlay", "IconOverlay", "IconOverlay2" }
function WSkin.ItemButton(btn, opts)
    if not btn or (btn.IsForbidden and btn:IsForbidden()) then return end
    local icon = (opts and opts.icon) or ItemCrop.OwnIcon(btn)
    if not (icon and icon.SetTexCoord) then return end
    local d = GetFFD(btn)
    if not d.itemSlot then
        d.itemSlot = true
        local nt = btn.GetNormalTexture and btn:GetNormalTexture()
        ItemCrop.DropMasks(icon)
        ItemCrop.DropMasks(nt)
        ItemCrop.DropMasks(btn.GetPushedTexture and btn:GetPushedTexture())
        for i = 1, #ITEM_SLOT_OVERLAYS do ItemCrop.DropMasks(btn[ITEM_SLOT_OVERLAYS[i]]) end
        if nt then nt:SetAlpha(0) end
        if btn.IconBorder and btn.IconBorder.SetAlpha then btn.IconBorder:SetAlpha(0) end
        if not Theme.insetR then ResolveTheme() end
        local plate = btn:CreateTexture(nil, "BACKGROUND", nil, -7)
        plate:SetColorTexture(Theme.insetR, Theme.insetG, Theme.insetB, 1)
        plate:SetAllPoints(icon)
        local ht = btn.GetHighlightTexture and btn:GetHighlightTexture()
        if ht then
            ht:SetColorTexture(1, 1, 1, 0.08)
            ht:ClearAllPoints()
            ht:SetAllPoints(icon)
        end
    end
    WSkin.SquareIcon(icon, btn, true)
end

-- Remove a PortraitFrameTemplate's corner portrait.
function WSkin.RemovePortrait(frame)
    if not frame then return end
    local pc = frame.PortraitContainer
    if pc then
        FadeRegions(pc)
        Register(pc, true)
        if pc.portrait and pc.portrait.SetAlpha then pc.portrait:SetAlpha(0) end
    end
    if frame.portrait and frame.portrait.SetAlpha then frame.portrait:SetAlpha(0) end
end

-------------------------------------------------------------------------------
--  Tabs. One shared PanelTemplates hook keeps selection state fresh across all
--  skinned tabs (bottom tabs and TabSystem top tabs both flow through here).
-------------------------------------------------------------------------------
local _skinnedTabs = setmetatable({}, { __mode = "k" })

local TAB_BG      = { 0.068, 0.056, 0.052 }
local TAB_BG_DARK = { 0.03, 0.03, 0.03 }

local function TabIsSelected(tab)
    -- FFD override first: windows with nonstandard tab systems (auction house
    -- displayMode) sync selection into FFD themselves -- never onto the Blizzard tab.
    local od = FFD[tab]
    if od and od.selOverride ~= nil then return od.selOverride end
    -- The tab system's selectedTabID is authoritative. Pool-rebuilt tab rows
    -- (housing content tabs) can carry a stale isSelected=false after their
    -- system re-inits them, so the per-button flag is only a fallback.
    local parent = tab:GetParent()
    if parent and parent.selectedTabID ~= nil and tab.tabID ~= nil then
        return parent.selectedTabID == tab.tabID
    end
    if tab.isSelected ~= nil then return tab.isSelected and true or false end
    -- The tabs' owner: the parent, or the window named by WSkin.Tab's opts.owner
    -- where the tabs sit in a group frame that carries no selection.
    local owner = od and od.tabOwner or parent
    if owner and PanelTemplates_GetSelectedTab and tab.GetID then
        local ok, s = pcall(PanelTemplates_GetSelectedTab, owner)
        if ok and s ~= nil then return s == tab:GetID() end
    end
    return false
end

local function PaintTabLabel(d, selected)
    if d.label then d.label:SetTextColor(1, 1, 1, (selected or d.labelHovered) and 1 or 0.5) end
end

function WSkin.SetTabLabelHovered(tab, hovered)
    local d = FFD[tab]
    if not (d and d.label) or d.labelHovered == hovered then return end
    d.labelHovered = hovered
    d.label:SetAlpha(hovered and 1 or 0.90)
    PaintTabLabel(d, TabIsSelected(tab))
end

local function UpdateTabVisual(tab)
    local d = FFD[tab]
    if not d or not d.underline then return end
    local sel = TabIsSelected(tab)
    PaintTabLabel(d, sel)
    d.underline:SetShown(sel and WSkin.AccentBarShown())
    -- darkActive tabs deepen the fill when selected instead of the additive
    -- lighten wash.
    if d.activeHL then d.activeHL:SetShown(sel and not d.darkActive) end
    if d.bg and d.darkActive then
        local c = sel and TAB_BG_DARK or TAB_BG
        d.bg:SetColorTexture(c[1], c[2], c[3], 1)
    end
    if d.paintSelection then d.paintSelection(sel) end
end

local function UpdateAllTabs()
    for tab in pairs(_skinnedTabs) do
        if not tab:IsForbidden() then UpdateTabVisual(tab) end
    end
end
WSkin.UpdateAllTabs = UpdateAllTabs

-- Visual selection only; nil returns to the native tab system's selection.
-- Keep the override outside the frame so Blizzard's tab state stays untouched.
function WSkin.SetTabSelection(tab, selected)
    if not tab or tab:IsForbidden() then return end
    GetFFD(tab).selOverride = selected
    UpdateTabVisual(tab)
end

local _tabHooked = false
local function EnsureTabHooks()
    if _tabHooked then return end
    _tabHooked = true
    if PanelTemplates_SetTab then hooksecurefunc("PanelTemplates_SetTab", UpdateAllTabs) end
    if PanelTemplates_UpdateTabs then hooksecurefunc("PanelTemplates_UpdateTabs", UpdateAllTabs) end
end

-- Tab -> the dungeons-and-raids tab pattern, copied exactly: native art
-- cleared permanently (SetTexture, so tabs never need a re-strip pass), flat
-- dark block, our own 11px label mirroring Blizzard's text, a faint additive
-- wash + a pixel-perfect full-width accent underline on the active tab.
-- Works for PanelTabButtonTemplate and TabSystem buttons.
function WSkin.Tab(tab, opts)
    if not tab or tab:IsForbidden() then return end
    local d = GetFFD(tab)
    if opts and opts.darkActive then d.darkActive = true end
    if opts and opts.paintSelection then d.paintSelection = opts.paintSelection end
    if opts and opts.owner then d.tabOwner = opts.owner end
    if d.bg then
        UpdateTabVisual(tab)
        if d.label and d.blizLabel and d.blizLabel.GetText then
            d.label:SetText(d.blizLabel:GetText() or "")
        end
        return
    end
    d.skinned = true   -- keeps the generic ButtonsIn sweep off skinned tabs
    -- TabSystem windows swap tabs with no PanelTemplates call, and keybind /
    -- programmatic swaps never click a tab either -- every one of those paths funnels
    -- through the system's SetTabVisuallySelected (it is also the writer of the
    -- selectedTabID field TabIsSelected reads). Hook it once per tab system so the
    -- underline tracks selection from every path (field report: swapping PlayerSpells
    -- tabs via keybind while the frame was open left the underline on the old tab).
    local sys = tab:GetParent()
    if sys and not sys:IsForbidden()
        and type(sys.SetTabVisuallySelected) == "function" then
        local sd = GetFFD(sys)
        if not sd.visSelHooked then
            sd.visSelHooked = true
            hooksecurefunc(sys, "SetTabVisuallySelected", UpdateAllTabs)
        end
    end
    -- Icon tabs carry their label in Icon; retain its clipping mask as well.
    local regions = { tab:GetRegions() }
    for j = 1, #regions do
        local r = regions[j]
        if r and r ~= tab.Icon and r ~= tab.IconMask and r:GetObjectType() == "Texture" then
            r:SetTexture("")
            if r.SetAtlas then r:SetAtlas("") end
        end
    end
    for _, k in ipairs({ "Left", "Middle", "Right", "LeftDisabled", "MiddleDisabled", "RightDisabled" }) do
        if tab[k] and tab[k].SetTexture then tab[k]:SetTexture("") end
    end
    local hl = tab.GetHighlightTexture and tab:GetHighlightTexture()
    if hl then hl:SetTexture("") end

    d.bg = SolidTex(tab, "BACKGROUND", 0.068, 0.056, 0.052, 1)
    d.bg:SetAllPoints()

    local activeHL = tab:CreateTexture(nil, "ARTWORK", nil, -6)
    activeHL:SetAllPoints()
    activeHL:SetColorTexture(1, 1, 1, 0.02)
    activeHL:SetBlendMode("ADD")
    activeHL:Hide()
    d.activeHL = activeHL

    local blizLabel = tab.Text or (tab.GetFontString and tab:GetFontString())
    local labelText = (opts and opts.text) or (blizLabel and blizLabel.GetText and blizLabel:GetText()) or ""
    if blizLabel and blizLabel.SetTextColor then blizLabel:SetTextColor(0, 0, 0, 0) end
    if tab.SetPushedTextOffset then tab:SetPushedTextOffset(0, 0) end

    local label = tab:CreateFontString(nil, "OVERLAY")
    label:SetFont(Theme.fontPath, 11, Theme.fontFlag or "")
    label:SetPoint("CENTER", tab, "CENTER", 0, 0)
    label:SetText(labelText)
    d.label = label
    d.blizLabel = blizLabel
    -- Mirror the live Blizzard text onto our label. Read it back off the (hidden)
    -- original after each write so dynamic updates land -- some labels carry a trailing
    -- count like "Public Orders (4)" set via SetFormattedText or a direct
    -- FontString:SetText, neither of which routes through the button's SetText.
    local function SyncLabel()
        if d.label and d.blizLabel and d.blizLabel.GetText then
            d.label:SetText(d.blizLabel:GetText() or "")
        end
    end
    if tab.SetText then hooksecurefunc(tab, "SetText", SyncLabel) end
    if blizLabel then
        hooksecurefunc(blizLabel, "SetText", SyncLabel)
        if blizLabel.SetFormattedText then hooksecurefunc(blizLabel, "SetFormattedText", SyncLabel) end
    end

    local underline = tab:CreateTexture(nil, "OVERLAY", nil, 6)
    if EUI and EUI.PanelPP and EUI.PanelPP.DisablePixelSnap then
        EUI.PanelPP.DisablePixelSnap(underline)
        underline:SetHeight(EUI.PanelPP.mult or 1)
    else
        underline:SetHeight(1)
    end
    underline:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0)
    underline:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
    -- Color resolves from the Global Options accent-bar setting; the engine's
    -- looks refresh (not per-texture accent registration) keeps it current.
    local ur, ug, ub = WSkin.AccentBarColor()
    underline:SetColorTexture(ur, ug, ub, 1)
    underline:Hide()
    d.underline = underline

    _skinnedTabs[tab] = true
    EnsureTabHooks()
    -- TabSystem buttons do not flow through PanelTemplates_SetTab; refresh all
    -- skinned tabs one frame after any tab click.
    if tab:IsObjectType("Button") then
        tab:HookScript("OnClick", function()
            if C_Timer then C_Timer.After(0, UpdateAllTabs) else UpdateAllTabs() end
        end)
    end
    UpdateTabVisual(tab)
end

-- Click bounces: Relaxed Animations' Blizzard Windows category. Nothing is
-- hooked until the feature first turns on (pendingBounces, above), a hook
-- plays only while the category is picked, and a bounce's frames and groups
-- are made at its first play. A group only ever goes on a frame of ours,
-- never on a Blizzard tab or button.
local BOTTOM_TAB_GROWTH = 0.10

local function BounceOn()
    local m = Motion
    return m ~= nil and m.On("blizzwindows")
end

local function WhenMotion(install)
    if Motion then install() else pendingBounces[#pendingBounces + 1] = install end
end

local function SetClickBounceTiming(press, release)
    press:SetDuration(0.065)
    press:SetSmoothing("OUT")
    press:SetOrder(1)
    release:SetDuration(0.12)
    release:SetSmoothing("IN_OUT")
    release:SetOrder(2)
end

local function CreateScaleBounce(target, origin, x, y)
    local animation = target:CreateAnimationGroup()
    local press = animation:CreateAnimation("Scale")
    press:SetTarget(target)
    press:SetOrigin(origin, 0, 0)
    press:SetScaleFrom(1, 1)
    press:SetScaleTo(x, y)
    local release = animation:CreateAnimation("Scale")
    release:SetTarget(target)
    release:SetOrigin(origin, 0, 0)
    release:SetScaleFrom(x, y)
    release:SetScaleTo(1, 1)
    SetClickBounceTiming(press, release)
    return animation
end

-- visual: the frame that bounces, a frame of ours (button itself only when
-- the button is ours).
function WSkin.AddButtonClickAnimation(button, visual)
    if button:IsForbidden() or button:IsProtected() then return end
    visual = visual or button
    local animation
    local function Play()
        if not BounceOn() or not visual:IsVisible() then return end
        if not animation then animation = CreateScaleBounce(visual, "CENTER", 0.94, 0.94) end
        animation:Stop()
        animation:Play()
    end
    WhenMotion(function()
        button:HookScript("OnClick", Play)
        visual:HookScript("OnHide", function() if animation then animation:Stop() end end)
    end)
end

-- Frames of ours that draw a skinned tab's art (the WoW Forever tab borders):
-- they live under the tab's bounce frame once it exists, so they bounce with
-- the tab. Parent: the frame a new one is made on.
function WSkin.TabArtParent(tab)
    local d = FFD[tab]
    return d and d.bounceHost or tab
end
local function Reparent(frame, parent)
    local strata, level = frame:GetFrameStrata(), frame:GetFrameLevel()
    frame:SetParent(parent)
    frame:SetFrameStrata(strata)
    frame:SetFrameLevel(level)
end
function WSkin.AddTabArtFrame(tab, frame)
    local d = GetFFD(tab)
    local kids = d.artKids
    if not kids then kids = {}; d.artKids = kids end
    kids[#kids + 1] = frame
    if d.bounceHost then Reparent(frame, d.bounceHost) end
end

-- The tab's bounce frame: ours, over the tab at its level, holding the tab's
-- fill, highlight, label and underline (WSkin.Tab's, all ours) and the art
-- frames above. Built at the first bounce. Two motions on it: a scale from
-- the top, or, while the accent underline shows, a taller frame (the
-- underline keeps a crisp one-pixel stroke).
local function BuildTabBounce(tab, art, padding)
    local host = CreateFrame("Frame", nil, tab)
    host:SetFrameLevel(tab:GetFrameLevel())
    host:SetPoint("TOPLEFT", tab)
    host:SetPoint("BOTTOMRIGHT", tab)
    art.bounceHost = host
    for _, k in ipairs({ "bg", "activeHL", "label", "underline" }) do
        local r = art[k]
        if r then r:SetParent(host) end
    end
    art.bg:SetAllPoints(host)
    art.activeHL:SetAllPoints(host)
    art.label:ClearAllPoints()
    if padding then
        art.label:SetPoint("LEFT", host, "LEFT", padding, 0)
    else
        art.label:SetPoint("CENTER", host, "CENTER")
    end
    art.underline:ClearAllPoints()
    art.underline:SetPoint("BOTTOMLEFT", host)
    art.underline:SetPoint("BOTTOMRIGHT", host)
    local kids = art.artKids
    if kids then
        for i = 1, #kids do Reparent(kids[i], host) end
    end

    local scale = CreateScaleBounce(host, "TOP", 1, 1 + BOTTOM_TAB_GROWTH)
    local grow = host:CreateAnimationGroup()
    local press = grow:CreateAnimation()
    local release = grow:CreateAnimation()
    SetClickBounceTiming(press, release)
    local height = 0
    local function Grow(progress)
        host:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, -height * BOTTOM_TAB_GROWTH * progress)
    end
    press:SetScript("OnUpdate", function(self) Grow(self:GetSmoothProgress()) end)
    release:SetScript("OnUpdate", function(self) Grow(1 - self:GetSmoothProgress()) end)
    local function Reset() Grow(0) end
    grow:SetScript("OnFinished", Reset)
    grow:SetScript("OnStop", Reset)
    return scale, grow, function() height = tab:GetHeight() end
end

function WSkin.AddBottomTabClickAnimation(tab, padding, useOnClick)
    if tab:IsForbidden() or tab:IsProtected() then return end
    local art = GetFFD(tab)
    local scale, grow, measure, playing
    local function StopBounce()
        if playing then playing:Stop() end
    end
    local function PlayBounce()
        if not BounceOn() or not tab:IsVisible() or not art.label then return end
        if not scale then scale, grow, measure = BuildTabBounce(tab, art, padding) end
        StopBounce()
        if art.underline:IsShown() then
            measure()
            playing = grow
        else
            playing = scale
        end
        playing:Play()
    end
    WhenMotion(function()
        if useOnClick then
            -- Panel tabs disable themselves on selection during the native click.
            tab:HookScript("OnClick", function(_, button)
                if button == "LeftButton" then PlayBounce() end
            end)
        else
            tab:HookScript("OnMouseUp", function(_, button, upInside)
                if button == "LeftButton" and upInside then PlayBounce() end
            end)
        end
        tab:HookScript("OnHide", StopBounce)
    end)
end

-- Force a row of skinned tabs to a uniform one-physical-pixel seam. Each Blizzard tab
-- template bakes in its own transparent art padding + anchor offsets, so once the art
-- is replaced by an edge-to-edge flat block the raw frame gaps (2-5px on some
-- templates) show through as inconsistent spacing. Re-chain each tab to the previous
-- tab's right edge + 1px, matching the tight seam a TabSystem produces. The first tab
-- keeps Blizzard's seat; because the chain is relative, it reflows automatically when
-- Blizzard resizes a tab. `tabs` is an ordered (left-to-right) array;
-- nil/missing/hidden entries are skipped so a conditionally-hidden tab (group finder,
-- encounter journal) never leaves a gap in the chain.
function WSkin.NormalizeTabRow(tabs)
    if not tabs then return end
    -- One physical pixel in the TAB's own coordinate space. Blizzard windows
    -- run at UIParent scale, NOT the EUI options-panel scale, so PanelPP.mult
    -- is the wrong multiplier -- it lands the gap between 1 and 2 physical
    -- pixels and rounds inconsistently. PP.perfect (= 1 physical pixel at
    -- scale 1) divided by the tab's effective scale is exact at any scale.
    local PP = EUI and EUI.PP
    -- Shave a few px off every skinned tab's height, ONCE per tab (guarded in
    -- the WSkin FFD so repeated re-skins never shrink it cumulatively). Applied
    -- here so every window's bottom tab row gets the same shorter profile.
    local TAB_TRIM_H = 2
    local prev
    for i = 1, #tabs do
        local t = tabs[i]
        if t and t.IsForbidden and not t:IsForbidden()
           and (not t.IsShown or t:IsShown()) then
            local d = GetFFD(t)
            if not d.heightTrimmed and t.SetHeight and t.GetHeight then
                d.heightTrimmed = true
                local h = t:GetHeight() or 0
                if h > TAB_TRIM_H then t:SetHeight(h - TAB_TRIM_H) end
            end
            if prev then
                local gap = (PP and PP.mult) or 1
                local es = t.GetEffectiveScale and t:GetEffectiveScale()
                -- Bound-check es: a corrupted near-zero scale (left behind by
                -- another addon) would blow this up into a huge, wrong gap.
                if PP and PP.perfect and es and es > 0.1 and es < 10 then
                    gap = PP.perfect / es
                end
                t:ClearAllPoints()
                t:SetPoint("LEFT", prev, "RIGHT", gap, 0)
            end
            prev = t
        end
    end
end

-- Flatten every Button child of a TabSystemTemplate.
function WSkin.TabSystem(tsys, opts)
    if not tsys then return end
    -- Programmatic tab switches (SetTab) never pass through the
    -- PanelTemplates hooks or a tab's OnClick; repaint on them directly.
    local d = GetFFD(tsys)
    if tsys.SetTab and not d.setTabHook then
        d.setTabHook = true
        hooksecurefunc(tsys, "SetTab", UpdateAllTabs)
    end
    local children = { tsys:GetChildren() }
    for i = 1, #children do
        local child = children[i]
        if child and child.GetObjectType and child:GetObjectType() == "Button" then
            WSkin.Tab(child, opts)
        end
    end
end

-------------------------------------------------------------------------------
--  Global look settings (Blizzard Window Skins -> Global Options). Central
--  EllesmereUIDB keys, nil = defaults: accent bar shown + accent colored, bar
--  fills accent at full opacity, links accent colored. Accent-mode elements
--  re-resolve from the LIVE accent color; a RegAccent callback keeps them in
--  sync on accent changes, and RefreshLooks() applies option edits live.
-------------------------------------------------------------------------------
local function LiveAccent()
    local EG = EUI and EUI.ELLESMERE_GREEN
    if EG then return EG.r or 0.047, EG.g or 0.824, EG.b or 0.616 end
    return 0.047, 0.824, 0.616
end

function WSkin.AccentBarShown()
    if WSkin.UsesPixelBorders() then return false end
    local c = EllesmereUIDB and EllesmereUIDB.blizzWinAccentBar
    return not (c and c.enabled == false)
end

-- Custom mode with no stored color resolves to WHITE -- the same fallback
-- the custom swatch displays. (Requiring a stored color made a fresh switch
-- to custom silently fall back to accent until the picker first saved one.)
function WSkin.AccentBarColor()
    local c = EllesmereUIDB and EllesmereUIDB.blizzWinAccentBar
    if c and c.useCustom then
        local col = c.color
        if col then return col.r or 1, col.g or 1, col.b or 1 end
        return 1, 1, 1
    end
    return LiveAccent()
end

function WSkin.BarFillColor()
    local c = EllesmereUIDB and EllesmereUIDB.blizzWinBarFill
    local a = (c and c.alpha) or 0.95
    if c and c.useCustom then
        local col = c.color
        if col then return col.r or 1, col.g or 1, col.b or 1, a end
        return 1, 1, 1, a
    end
    local r, g, b = LiveAccent()
    return r * 0.8, g * 0.8, b * 0.8, a
end

function WSkin.LinkColorEnabled()
    local c = EllesmereUIDB and EllesmereUIDB.blizzWinLinks
    return not (c and c.enabled == false)
end

function WSkin.LinkColor()
    local c = EllesmereUIDB and EllesmereUIDB.blizzWinLinks
    if c and c.useCustom then
        local col = c.color
        if col then return col.r or 1, col.g or 1, col.b or 1 end
        return 1, 1, 1
    end
    return LiveAccent()
end

function WSkin.LinkColorHex()
    local r, g, b = WSkin.LinkColor()
    return string.format("%02x%02x%02x",
        math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- Bar fills (flat accent progress bars) + tab underlines owned by files
-- outside the engine register here so option edits and accent changes
-- recolor them without a reload.
local _fillBars = setmetatable({}, { __mode = "k" })
local _fillTextures = setmetatable({}, { __mode = "k" })
local _extUnderlines = setmetatable({}, { __mode = "k" })
local _lookCallbacks = {}

local flatFill = "Interface\\Buttons\\WHITE8X8"
local barTextures
local function BarTexture()
    local fill = EllesmereUIDB and EllesmereUIDB.blizzWinBarFill
    local key = fill and fill.texture
    if not key or key == "none" then return end
    if not barTextures then barTextures = EUI.BuildBarTextureTables() end
    return EUI.ResolveTexturePath(barTextures, key, nil)
end

-- Native and third-party bars can supply their own artwork. Keep that
-- region intact so clearing the texture choice restores even an atlas.
local function PaintStatusFill(bar, flat, path, r, g, b, a)
    if flat then
        bar:SetStatusBarTexture(path or flatFill)
    elseif bar.SetStatusBarTexture and bar.GetStatusBarTexture then
        local d = FFD[bar]
        local current = (path or (d and d.windowFillOverride)) and bar:GetStatusBarTexture()
        if path and current then
            d = d or GetFFD(bar)
            if not d.windowFillOverride then
                d.windowFillOverride = bar:CreateTexture(nil, "ARTWORK")
            end
            d.windowFillOverride:SetTexture(path)
            if current ~= d.windowFillOverride then
                d.windowOriginalFill = current
                bar:SetStatusBarTexture(d.windowFillOverride)
                d.windowFillOverride:Show()
            end
        elseif current and d and current == d.windowFillOverride then
            bar:SetStatusBarTexture(d.windowOriginalFill)
            d.windowFillOverride:Hide()
            d.windowOriginalFill = nil
        end
    end
    bar:SetStatusBarColor(r, g, b, a)
end

function WSkin.ApplyBarFill(bar, flat)
    if not bar or not bar.SetStatusBarColor then return end
    _fillBars[bar] = flat or false
    PaintStatusFill(bar, flat, BarTexture(), WSkin.BarFillColor())
end

local function PaintFillTexture(tex, path, r, g, b, a, keepColor)
    tex:SetTexture(path or flatFill)
    if not keepColor then tex:SetVertexColor(r, g, b, a) end
end

-- Some fills, such as reputation, get their color from the standing they show.
function WSkin.ApplyBarFillTexture(tex, keepColor)
    _fillTextures[tex] = keepColor or false
    local r, g, b, a = WSkin.BarFillColor()
    PaintFillTexture(tex, BarTexture(), r, g, b, a, keepColor)
end

function WSkin.RegisterAccentUnderline(tex)
    if tex then _extUnderlines[tex] = true end
end

function WSkin.OnLooksChanged(fn)
    _lookCallbacks[#_lookCallbacks + 1] = fn
end

function WSkin.RefreshLooks()
    local ur, ug, ub = WSkin.AccentBarColor()
    for tab in pairs(_skinnedTabs) do
        local d = FFD[tab]
        if d and d.underline then d.underline:SetColorTexture(ur, ug, ub, 1) end
        if not tab:IsForbidden() then UpdateTabVisual(tab) end
    end
    for tex in pairs(_extUnderlines) do
        tex:SetColorTexture(ur, ug, ub, 1)
    end
    local br, bgr, bb, ba = WSkin.BarFillColor()
    local path = BarTexture()
    for bar, flat in pairs(_fillBars) do
        if not bar:IsForbidden() then PaintStatusFill(bar, flat, path, br, bgr, bb, ba) end
    end
    for tex, keepColor in pairs(_fillTextures) do
        if not tex:IsForbidden() then PaintFillTexture(tex, path, br, bgr, bb, ba, keepColor) end
    end
    for _, fn in ipairs(_lookCallbacks) do pcall(fn) end
end
if EUI then EUI._WSkinRefreshLooks = WSkin.RefreshLooks end
EUI.RegAccent({ type = "callback", fn = function() WSkin.RefreshLooks() end })

-------------------------------------------------------------------------------
--  Targeted art sweeps. Used at SKIN TIME (or debounced repaint hooks), never
--  per-frame-update. Depth-capped; icons/models/our textures always survive.
-------------------------------------------------------------------------------
-- Content subtrees a window pack wants left alone (backgrounds that ARE the
-- content, e.g. the Adventure Guide Tutorials pane). Every recursive art
-- sweep skips an exempt frame and everything under it.
function WSkin.ExemptArt(frame)
    if frame then GetFFD(frame).artExempt = true end
end
-- A content subtree with nothing of ours inside, often hundreds of pooled
-- frames (the talent tree's buttons, edges and gates): skipped by the art
-- sweeps AND the discovery sweeps (ButtonsIn, ScrollBarsIn, ControlsIn,
-- PagingIn), so a window's re-skin on every show never walks it. Only for a
-- subtree that holds no three-slice button, scroll bar, search box, dropdown
-- or page button (check Blizzard's templates first).
function WSkin.ExemptWalk(frame)
    if frame then
        local d = GetFFD(frame)
        d.artExempt = true
        d.walkExempt = true
    end
end
function WSkin.IsArtExempt(frame)
    local d = FFD[frame]
    return d and d.artExempt or false
end

-- Frame provenance: is this frame Blizzard's, or was it parented into the window by
-- another addon? Every recursive DISCOVERY sweep (art fades, button flattening,
-- control/scrollbar/paging finds) skips foreign frames and their whole subtree, so
-- third-party panels riding a Blizzard window keep their own look. Explicit primitive
-- calls (WSkin.Button(frame), Panel, ...) stay ungated: naming a frame is opting in.
--
-- The signal: Blizzard's secure code leaves SECURE references behind -- a named frame's
-- global, or the parentKey slot on its parent -- while frames created by any addon
-- leave tainted ones. issecurevariable reads taint without spreading it, so the whole
-- check is side-effect free. Frames with no name and no reference on their parent
-- (pooled list rows) stay treated as Blizzard's. Both confirmed verdicts cache for the
-- session: foreign, and Blizzard's by a secure reference (a secure name or parent key
-- never turns insecure). A frame with no reference is asked again (it could gain an
-- addon-written reference key after we first see it), but at most once per frame
-- (GetTime): a window's re-skin runs several sweeps in one frame, and every one of them
-- used to walk the same parent tables again.
local _foreign = setmetatable({}, { __mode = "k" })
local _blizzard = setmetatable({}, { __mode = "k" })
local _plainAt = setmetatable({}, { __mode = "k" })   -- frame -> GetTime() of its last no-reference answer

function WSkin.IsForeignFrame(frame, parent)
    if _foreign[frame] then return true end
    if _blizzard[frame] then return false end
    local now = GetTime()
    if _plainAt[frame] == now then return false end
    local name = frame.GetName and frame:GetName()
    if name and _G[name] == frame then
        if issecurevariable(name) then
            _blizzard[frame] = true
            return false
        end
        _foreign[frame] = true
        return true
    end
    parent = parent or (frame.GetParent and frame:GetParent())
    if not parent then return false end
    local insecureRef = false
    for k, v in pairs(parent) do
        if type(k) == "string" and not issecretvalue(v) and v == frame then
            if issecurevariable(parent, k) then
                _blizzard[frame] = true
                return false
            end
            insecureRef = true
        end
    end
    if insecureRef then
        _foreign[frame] = true
        return true
    end
    _plainAt[frame] = now
    return false
end

local BG_ART_KEYS = {
    "CustomBG", "InfoBackground", "BackgroundTexture", "DungeonBackground",
    "Background", "background", "Bg", "bg", "WaterMark", "Watermark",
    "BackgroundOverlay", "Backplate", "CategoriesBG", "BackgroundTile",
    "TopFiligree", "BottomFiligree", "FilligreeOverlay",
    "BorderTopLeft", "BorderTopMiddle", "BorderTopRight",
    "BorderLeftMiddle", "BorderRightMiddle",
    "BorderBottomLeft", "BorderBottomMiddle", "BorderBottomRight",
}
function WSkin.FadeKeyedArt(frame, depth)
    depth = depth or 0
    if not frame or depth > 6 or frame:IsForbidden() then return end
    if WSkin.IsArtExempt(frame) then return end
    if depth > 0 and WSkin.IsForeignFrame(frame) then return end
    for _, key in ipairs(BG_ART_KEYS) do
        local t = frame[key]
        if t and t.IsObjectType and t:GetObjectType() == "Texture" then t:SetAlpha(0) end
    end
    if not frame.GetChildren then return end
    local children = { frame:GetChildren() }
    for i = 1, #children do
        WSkin.FadeKeyedArt(children[i], depth + 1)
    end
end

local ART_KEYWORDS = {
    "background", "corner", "parchment", "watermark", "shadow",
    "divider", "nineslice", "wood", "metal", "modelbackground",
    "-bg", "bg-", "frametexture", "sheen", "plaque", "tile",
    "marble", "stone", "filigree",
}
local function texIsIcon(hay)
    return hay and (hay:find("interface\\icons", 1, true) or hay:find("interface/icons", 1, true))
end
local function texHay(tex)
    local atlas = tex.GetAtlas and tex:GetAtlas()
    if atlas and not issecretvalue(atlas) then return atlas:lower() end
    local file = tex.GetTexture and tex:GetTexture()
    if type(file) == "string" then return file:lower() end
    return nil
end
WSkin.TexHay = texHay
WSkin.TexIsIcon = texIsIcon

-- Alpha decorative art under a frame by keyword, keeping icons and our own
-- textures. Depth-capped; call at skin time or from debounced hooks only.
function WSkin.FadeArtIn(frame, depth)
    depth = depth or 0
    if not frame or depth > 9 or not frame.GetRegions or frame:IsForbidden() then return end
    if WSkin.IsArtExempt(frame) then return end
    if depth > 0 and WSkin.IsForeignFrame(frame) then return end
    local mybg = FFD[frame] and FFD[frame].bg
    local regions = { frame:GetRegions() }
    for i = 1, #regions do
        local r = regions[i]
        if r and r ~= mybg and r.IsObjectType and r:GetObjectType() == "Texture" and (r:GetAlpha() or 0) > 0 then
            local hay = texHay(r)
            if hay and not texIsIcon(hay) then
                for _, kw in ipairs(ART_KEYWORDS) do
                    if hay:find(kw, 1, true) then r:SetAlpha(0); break end
                end
            end
        end
    end
    local children = { frame:GetChildren() }
    for i = 1, #children do
        WSkin.FadeArtIn(children[i], depth + 1)
    end
end

-- Flatten classic 3-slice buttons (Left+Middle+Right) under a frame. Never
-- touches icon buttons. One-time per button; call at skin time.
function WSkin.ButtonsIn(frame, depth)
    depth = depth or 0
    if not frame or depth > 9 or not frame.GetChildren or frame:IsForbidden() then return end
    local children = { frame:GetChildren() }
    for i = 1, #children do
        local child = children[i]
        if child and not WalkExempt(child) and not WSkin.IsForeignFrame(child, frame) then
            if child.GetObjectType and child:GetObjectType() == "Button"
               and not GetFFD(child).skinned and not GetFFD(child).x
               and child.Left and child.Middle and child.Right then
                WSkin.Button(child)
            end
            WSkin.ButtonsIn(child, depth + 1)
        end
    end
end

-- Search boxes and filter/sort dropdowns are created with a parentKey and no
-- global name, so they are found by their parent's field name. EditBoxes get
-- the input treatment, everything else the flat dropdown block + house arrow.
local CONTROL_KEYS = {
    "SearchBox", "searchBox", "FilterDropdown", "FilterButton",
    "TypeDropdown", "Dropdown", "ClassDropdown", "WeaponDropdown",
}
function WSkin.ControlsIn(frame, depth)
    depth = depth or 0
    if not frame or depth > 9 or not frame.GetChildren or frame:IsForbidden() then return end
    if WalkExempt(frame) or (depth > 0 and WSkin.IsForeignFrame(frame)) then return end
    for _, key in ipairs(CONTROL_KEYS) do
        local el = frame[key]
        if el and el.IsObjectType and el.GetObjectType then
            if el:IsObjectType("EditBox") then WSkin.EditBox(el) else WSkin.Dropdown(el) end
        end
    end
    local children = { frame:GetChildren() }
    for i = 1, #children do
        WSkin.ControlsIn(children[i], depth + 1)
    end
end

-- Common chrome for a framed panel: close button, search/filter controls,
-- page nav, scroll bars.
function WSkin.CommonChrome(frame, prefix, explicitControls)
    if frame.CloseButton then WSkin.CloseButton(frame.CloseButton) end
    -- Newer templates hang the X off the title bar (or name it ClosePanelButton)
    -- instead of putting it on the frame -- the loot window is one of them, and
    -- it kept Blizzard's red X until these two paths were added.
    if frame.TitleContainer and frame.TitleContainer.CloseButton then
        WSkin.CloseButton(frame.TitleContainer.CloseButton)
    end
    if frame.ClosePanelButton then WSkin.CloseButton(frame.ClosePanelButton) end
    if prefix then
        local cb = _G[prefix .. "CloseButton"]
        if cb then WSkin.CloseButton(cb) end
    end
    if not explicitControls then
        WSkin.ControlsIn(frame)
        WSkin.PagingIn(frame)
        WSkin.ScrollBarsIn(frame)
    end
    -- Re-center the title: PortraitFrameTemplate anchors it relative to the
    -- (removed) portrait + close button, so it lands a few px off the frame's
    -- true center. Center it on the shell top bar instead. One-shot.
    local d = GetFFD(frame)
    if not d.titleCentered and d.topBar then
        local title = (frame.TitleContainer and frame.TitleContainer.TitleText)
            or frame.TitleText
            or (prefix and _G[prefix .. "TitleText"])
        if title and title.ClearAllPoints then
            d.titleCentered = true
            title:ClearAllPoints()
            title:SetPoint("CENTER", d.topBar, "CENTER", 0, 0)
            if title.SetJustifyH then title:SetJustifyH("CENTER") end
        end
    end
end

-- One-time re-skin hook on a frame's Show (visual repaint catch-all).
function WSkin.HookShow(frame, fn)
    local d = GetFFD(frame)
    if d.showHook then return end
    d.showHook = true
    frame:HookScript("OnShow", fn)
end

-- An explicit house state toggles only the rim; the caller owns the native art.
function WSkin.SideTab(tab, useHouseStyle)
    if not tab then return end
    local st = tab.SelectedTexture
    if not st then return end
    local d = GetFFD(tab)
    local house = useHouseStyle ~= false
    if not house and not d.tabBorder then return end
    if not d.tabBorder then
        local b = tab:CreateTexture(nil, "OVERLAY", nil, -1)
        b:SetAtlas("common-sidetab-hover")
        b:SetAllPoints(st)
        b:SetVertexColor(0, 0, 0)
        d.tabBorder = b
    end
    d.tabBorder:SetShown(house)
    if useHouseStyle == nil then
        if tab.Background then tab.Background:SetAlpha(0) end
        if tab.TabGlow then tab.TabGlow:SetVertexColor(1, 1, 1, 0) end
        st:SetVertexColor(0.90, 0.90, 0.92)
    end
end

-- Debounce: collapse many hook fires in one frame into a single pass.
function WSkin.Debounce(fn)
    if registrationWindow then fn = WSkin.WindowCallback(registrationWindow, fn) end
    local pending = false
    return function()
        if pending then return end
        pending = true
        if C_Timer then
            C_Timer.After(0, function() pending = false; fn() end)
        else
            pending = false
            fn()
        end
    end
end

-------------------------------------------------------------------------------
--  Whole-pixel placement (owner report 2026-11-30: the quest window's Accept
--  and Decline borders drew soft and a little larger than Gossip's Goodbye).
--  Blizzard places its windows in UI units, which fall between physical pixels
--  at any UI scale but the pixel-perfect one, so a button placed by unit
--  offsets from a window's corner lands between pixels too, and every 1 px
--  line on it (its border, its rounded ring) draws across two pixels.
--  WSkin.PixelPlace(region, window, w, h, side, bottom, left) puts a w x h
--  region `side` in from the window's bottom right corner (bottom left with
--  `left`) and `bottom` up, its edges and size rounded to whole physical
--  pixels from where the window is, and places it again a frame after the
--  window shows or changes size (Blizzard positions a panel after its show).
--  A later call for the same region replaces its spec (a new width).
-------------------------------------------------------------------------------
local _pixelPlaced = setmetatable({}, { __mode = "k" })   -- window -> { region -> spec }

local function RoundPx(v) return math.floor(v + 0.5) end

local function PlaceOnPixels(region, window, s)
    if region:IsForbidden() then return end
    local corner = s.left and "BOTTOMLEFT" or "BOTTOMRIGHT"
    local ox, oy, w, h = s.left and s.side or -s.side, s.bottom, s.w, s.h
    local perfect = EUI.PP and EUI.PP.perfect
    local we, re = window:GetEffectiveScale(), region:GetEffectiveScale()
    local edge = s.left and window:GetLeft() or window:GetRight()
    local base = window:GetBottom()
    if perfect and perfect > 0 and we and re and edge and base
       and not issecretvalue(edge) and not issecretvalue(base)
       and not issecretvalue(we) and not issecretvalue(re) and we > 0 and re > 0 then
        local kw, kr = we / perfect, re / perfect   -- physical pixels per unit
        local ex, ey = edge * kw, base * kw         -- the window's corner, in pixels
        ox = (RoundPx(ex + ox * kr) - ex) / kr
        oy = (RoundPx(ey + oy * kr) - ey) / kr
        w, h = RoundPx(w * kr) / kr, RoundPx(h * kr) / kr
    end
    region:SetSize(w, h)
    region:ClearAllPoints()
    region:SetPoint(corner, window, corner, ox, oy)
end

function WSkin.PixelPlace(region, window, w, h, side, bottom, left)
    if not (region and window) or region:IsForbidden() or window:IsForbidden() then return end
    local placed = _pixelPlaced[window]
    if not placed then
        placed = setmetatable({}, { __mode = "k" })
        _pixelPlaced[window] = placed
        local again = WSkin.Debounce(function()
            if not window:IsVisible() then return end
            for r, s in pairs(placed) do PlaceOnPixels(r, window, s) end
        end)
        window:HookScript("OnShow", again)
        window:HookScript("OnSizeChanged", again)
    end
    local s = placed[region]
    if not s then s = {}; placed[region] = s end
    s.w, s.h, s.side, s.bottom, s.left = w, h, side, bottom, left and true or false
    PlaceOnPixels(region, window, s)
end

-------------------------------------------------------------------------------
--  Per-window boot. Packs register { key, addons = {...}, apply = fn } and the
--  engine applies them when their Blizzard addon loads (or at login for ones
--  already loaded). Gated on the window style ("off" = never runs) and
--  pcall-isolated so one pack can never break another.
-------------------------------------------------------------------------------
local _windows = {}

local function WindowOn(winKey)
    return WSkin.GetStyle(winKey) ~= "off"
end

local function TryApply(entry)
    if not WindowOn(entry.key) then return end
    if not Theme.fontPath then ResolveTheme() end
    local ok, err = pcall(entry.apply)
    if not ok and err then
        -- Surface through the normal error pipeline (respects scriptErrors)
        -- without stopping the other window packs.
        geterrorhandler()(err)
    end
end

function WSkin.RegisterWindow(entry)
    _windows[#_windows + 1] = entry
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:RegisterEvent("ADDON_LOADED")
boot:SetScript("OnEvent", function(_, event, name)
    if event == "PLAYER_LOGIN" then
        ResolveTheme()
        for _, entry in ipairs(_windows) do
            -- Immediate windows (no LoD addon) and any LoD addon that is
            -- already loaded get skinned now.
            local ready = true
            if entry.addons then
                for addon in pairs(entry.addons) do
                    if not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(addon)) then
                        ready = false
                        break
                    end
                end
            end
            if ready then TryApply(entry) end
        end
        WSkin.RefreshStyles()
    elseif event == "ADDON_LOADED" then
        for _, entry in ipairs(_windows) do
            if entry.addons and entry.addons[name] then TryApply(entry) end
        end
    end
end)
