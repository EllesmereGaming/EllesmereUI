if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUI_RoundedCorners.lua
--
--  Shared rounded corners for bar frames (unit frames, power bars, raid and
--  party cells, swing timer, nameplates). EllesmereUI.RoundCorners(owner,
--  radius, opts):
--    owner         the frame that keeps the state and hosts the body mask;
--                  an ancestor of every body texture
--    radius        0..16, 0 removes everything this owner added; never more
--                  than (the shape's short side - 1) / 2
--    opts.style    the border style key; only Solid, Glow and Shadow round
--                  (EllesmereUI.RoundedStyleOK), any other style removes it
--    opts.roots    up to 6 frames whose Texture regions (recursively) form
--                  the body; nil slots are fine
--    opts.keep     a frame under a root whose subtree is not body (an overlay
--                  such as a text host with its backgrounds); never masked
--    opts.textures up to 9 single textures of the body; nil slots are fine
--    opts.border   the frame EllesmereUI.ApplyBorderStyle draws on (optional)
--    opts.clip     a SetClipsChildren frame to switch off while rounded
--    opts.rect     the region whose rect is the rounded shape (default owner)
--    opts.corners  the corners that round, as bits (1 top left, 2 top right,
--                  4 bottom left, 8 bottom right); nil = all, 0 = none
--                  (EllesmereUI.RoundedJoinCorners splits them between two
--                  bars that join one above the other)
--    opts.iconCorners  the corners (bits) whose caps the body hands its game
--                  icons; nil = all (a window whose header covers its top
--                  passes its bottom two)
--  EllesmereUI.RoundedIcon(tex, corners) marks a texture that shows game icon
--  art (spell, item, spec): a nine-sliced mask blanks such art, so a body
--  never gives it its mask, only one-corner caps on the corners it may meet.
--  The opts tables are only read during the call, so callers may reuse them;
--  at radius 0 no opts are needed.
--  EllesmereUI.RoundedBorderColor(border, r, g, b, a) recolors the ring of a
--  border painted without EllesmereUI.SetBorderStyleColor (which recolors it
--  on its own).
--  EllesmereUI.RoundedAttach(owner, tex) joins a texture built later, or out
--  of the roots' reach, to the owner's body for good.
--  EllesmereUI.RoundedArtChanged(tex), right after a SetTexture on a texture
--  that may be masked (a spec, spell or cast icon): while the new art, or a
--  mask's, is still loading the texture waits unmasked and takes its masks
--  back once both are in. EllesmereUI.RoundedArtForget(tex) ends that wait for
--  an owner that takes its own mask off for good.
--  EllesmereUI.RoundedSetCorners(owner, corners) moves only the round corners
--  of an owner whose other inputs (radius, style, rect, border, clip, roots,
--  textures) are those of its last RoundCorners pass, the caller's to check:
--  the pass re-fits and repaints without walking the body. It returns false,
--  and the caller runs RoundCorners, while the owner is not rounded, while a
--  body texture is left without the mask (the walk tries it again) or when no
--  corner rounds.
--  EllesmereUI.RoundedResized(owner), from an OnSizeChanged of a frame whose
--  size reaches the owner's shape or ring (a window or popup rounded before
--  the game laid it out): fits the owner again only when the corners it draws
--  differ at the sizes now; every other resize costs a few size reads.
--
--  Masks: rounded-<r>.tga / rounded-inv-<r>.tga, (2r + 1) texels square
--  (.tools/rounded-glow/make_rounded_masks.py), sliced at r texels; no larger,
--  since the client shrinks the corners of a sliced texture bigger than its
--  region. rounded-<r>-<c>.tga / rounded-inv-<r>-<c>.tga: the same with only
--  the corners in c round, the rest square.
--  Body: a texture takes at most 3 masks, so each body texture gets ONE
--  nine-sliced rounded-rect mask, hosted on the owner (an ancestor of every
--  body texture, so it reaches into SetClipsChildren frames too). The bar
--  clip in opts.clip is switched off while rounded (the inset mask does its
--  job).
--  Solid: the body mask sits inside the border strips; the border is a
--  rounded fill in the border color with the body's exact inverse (same
--  nine-slice, same anchors) cut out, so body and border meet without a gap
--  and the fill never sits behind the body. The square strips are masked out.
--  One set of these parts per border container, so a border that moves
--  between frames (nameplate Basic <-> Custom) reuses its parts.
--  Glow / Shadow: the stock nine-slice glow is faded out and redrawn round:
--  its own edge art along the sides plus round corners generated from that
--  edge art (.tools/rounded-glow/make_glow_corners.py), its peak on the
--  rounded outline. Below half the glow width a corner piece spans the whole
--  band and the sides start past it, so they never overlap.
--  Pieces drawn outside the body stay square: the Raid Frames dispel borders
--  and party portrait, the Unit Frames threat border. The Raid Frames aggro
--  border rounds as an owner of its own (no body, itself the border:
--  ns.RF_RoundThreat), its ring at its frame's radius and corners.
--  Aura and cooldown icons (EllesmereUI.RoundAuraCorners, given the border
--  style the caller drew) round on the same three styles: Solid as above,
--  Glow / Shadow with the icon masked round over the border's whole rect and
--  the glow redrawn round over the art the border drew, its backdrop or the
--  secret-safe eight-slice set (GlowOnSlices: the slices under a hide mask,
--  the numbers from what drew them, no size read).
--
--  Cost: nothing until a radius above 0 is set (no masks, no hook). On: a
--  settings pass seats the body's new textures and redraws the border only
--  when one of its inputs moved; the recolor hook is a lookup. The pixel grid
--  watcher (EllesmereUI.RegisterPxReapply) re-fits the strip width and glow
--  edge of every rounded owner after a UI scale change.
--
--  The settings controls' rounded shapes, drawn texel to pixel (see
--  "Settings controls" at the end of this file): EllesmereUI.MakePixelLayer,
--  EllesmereUI.SetPillArt / SetCircleArt (the toggle's track and knob, the
--  slider's track, fill and thumb) and EllesmereUI.MakeRoundedBorder
--  (MakeBorder's API: dropdowns and their lists, value boxes, cog boxes).
-------------------------------------------------------------------------------
if not EllesmereUI then return end

local MEDIA = "Interface\\AddOns\\EllesmereUI\\media\\rounded\\"
local GLOW_EDGE = "Interface\\AddOns\\EllesmereUI\\media\\borders\\glow-border"
local MAX_RADIUS = 16 -- rounded-1.tga .. rounded-16.tga
local ALL_CORNERS = 15
-- Glow corner art (the generator's constants match these): glow-corner-1..NA
-- for a radius of at least half the glow width E, by f = band width / radius
-- in even log steps from FMIN to 2; glow-tight-1..NB below that, by
-- k = S / E in even steps between 0.5 and 1 (S: the glow's outer corner to
-- the arc center).
local GLOW_FMIN, GLOW_NA, GLOW_NB = 0.03, 32, 12
local GLOW_LOGSTEP = math.log(2 / GLOW_FMIN) / (GLOW_NA - 1)
local STRETCHED = Enum.UITextureSliceMode.Stretched
local floor, min, max, log, exp = math.floor, math.min, math.max, math.log, math.exp
local pairs, select, pcall = pairs, select, pcall

-- Media paths by number, built on first use.
local function Paths(fmt)
    return setmetatable({}, { __index = function(t, n)
        local v = MEDIA .. fmt:format(n)
        t[n] = v
        return v
    end })
end
-- Masks by radius * 16 + round corners, built on first use.
local function MaskPaths(prefix)
    return setmetatable({}, { __index = function(t, k)
        local n, c = floor(k / 16), k % 16
        local v = c == ALL_CORNERS and ("%s%s-%d.tga"):format(MEDIA, prefix, n)
            or ("%s%s-%d-%d.tga"):format(MEDIA, prefix, n, c)
        t[k] = v
        return v
    end })
end
local ROUNDED = MaskPaths("rounded")
local ROUNDED_INV = MaskPaths("rounded-inv")
local GLOW_CORNER = Paths("glow-corner-%d.tga")
local GLOW_TIGHT = Paths("glow-tight-%d.tga")

-- dx, dy: the inward direction from each corner.
local CORNERS = {
    { p = "TOPLEFT",     tc = { 0, 1, 0, 1 }, dx = 1,  dy = -1, bit = 1 },
    { p = "TOPRIGHT",    tc = { 1, 0, 0, 1 }, dx = -1, dy = -1, bit = 2 },
    { p = "BOTTOMLEFT",  tc = { 0, 1, 1, 0 }, dx = 1,  dy = 1,  bit = 4 },
    { p = "BOTTOMRIGHT", tc = { 1, 0, 1, 0 }, dx = -1, dy = 1,  bit = 8 },
}
local STRIPS = { "_top", "_bottom", "_left", "_right" }
local STYLE_OK = { solid = true, glow = true, shadow = true }
local EMPTY = {}
-- The options page pool's table (EllesmereUI_PixelPerfect.lua makes it; the
-- options addon fills it in place): read through this file local, never the
-- public slot.
local POOL = EllesmereUI._Pool

-- Border frame -> the state of its secret-safe eight-slice set
-- (EllesmereUI_PixelPerfect.lua makes it; read-only here).
local SECRET_STATE = EllesmereUI._secretBorderState
-- The Glow / Shadow passes, defined with the glow parts below; the aura icons
-- above them call them too.
local GlowOn, GlowOff, GlowOnSlices

local state = setmetatable({}, { __mode = "k" })       -- owner -> rounding state
-- border container -> its Solid parts: a container outlives an owner's state
-- (an options page pool owner dressed again starts a new state, while its PP
-- border container stays on the same frame), so its parts are found again,
-- never made twice.
local solidsByCont = setmetatable({}, { __mode = "k" })
-- aura border frame -> its round glow parts, found again by a new state on the
-- same border (an options preview cell dressed again drops its state), never
-- made twice.
local glowsByBorder = setmetatable({}, { __mode = "k" })
local byBorder = setmetatable({}, { __mode = "k" })    -- border frame -> state
local ownTex = setmetatable({}, { __mode = "k" })      -- our pieces, never masked
-- owner -> weak set of textures joined to its body by EllesmereUI.RoundedAttach
-- (built after the owner's last pass, outside its roots' reach): seated by every
-- walk, before or after the owner first rounds.
local attached = setmetatable({}, { __mode = "k" })
local hooked = false

EllesmereUI.ROUNDED_MAX_RADIUS = MAX_RADIUS
function EllesmereUI.RoundedStyleOK(style)
    return STYLE_OK[style or "solid"] == true
end

function EllesmereUI.AuraRadiusRow(get, set, disabled)
    return { type = "slider", label = "Corner Radius", min = 0, max = MAX_RADIUS, step = 1,
        get = get, set = set, disabled = disabled }
end

-- A Corner Radius cog (EllesmereUI.BuildInlineCog). texture: the border style
-- the element draws with (nil or "" = Solid), or a function returning it,
-- read at every check (a cog whose style changes on the page, so a Border
-- Style pick needs no page rebuild). Icons round on the styles bars round on
-- (EllesmereUI.RoundedStyleOK); any other style greys it with the sentence
-- below, after the caller's own disabled. disabledTooltip: a whole "This
-- option ..." sentence or the name of a requirement, worded by requireState
-- ("disabled", the default: what must be turned off, such as "Hide Icons" or
-- a stock style's label; "enabled": what must be on; or a function).
local STYLE_REQ = "This option requires the Solid, Glow or Shadow border style."
function EllesmereUI.AuraRadiusCogCfg(texture, get, set, disabled, disabledTooltip, requireState)
    if type(texture) == "function" then
        local own, ownTip = disabled, disabledTooltip
        local function StyleOff()
            local t = texture()
            return t ~= nil and t ~= "" and not STYLE_OK[t]
        end
        disabled = function() return (own ~= nil and own()) or StyleOff() end
        disabledTooltip = function()
            if own ~= nil and own() then
                if type(ownTip) == "function" then return ownTip() end
                return ownTip
            end
            return STYLE_REQ
        end
    elseif texture and texture ~= "" and not STYLE_OK[texture] then
        disabled = function() return true end
        disabledTooltip = STYLE_REQ
    end
    return { title = "Corner Radius", tip = "Corner Radius", disabled = disabled,
        disabledTooltip = disabledTooltip, requireState = requireState or "disabled",
        rows = { EllesmereUI.AuraRadiusRow(get, set) } }
end

-- Options: appends a Corner Radius cog's Corner Radius Sides row to rows: one
-- checkbox dropdown of the four corners, a view over the round corners bits
-- (get / set read and write them; nil reads as all), so nothing saved
-- changes. Spec Overrides keeps capturing the four corner toggles it always
-- captured (captureRows: the cog registers those instead of the row), so an
-- override captured before keeps applying.
local CORNER_LABELS = { "Top Left", "Top Right", "Bottom Left", "Bottom Right" }
local CORNER_KEYS = { "tl", "tr", "bl", "br" }
local CORNER_BIT = {}
local CORNER_ITEMS = {}
for i = 1, 4 do
    CORNER_BIT[CORNER_KEYS[i]] = CORNERS[i].bit
    CORNER_ITEMS[i] = { key = CORNER_KEYS[i], label = CORNER_LABELS[i], fixed = true }
end
-- The closed dropdown's text: All, None, one side (Top, Bottom, Left,
-- Right), else the corners' names.
local SIDE_NAMES = { [3] = "Top", [12] = "Bottom", [5] = "Left", [10] = "Right" }
local function CornerSummary(m)
    if m == ALL_CORNERS then return EllesmereUI.L("All") end
    if m == 0 then return EllesmereUI.L("None") end
    if SIDE_NAMES[m] then return EllesmereUI.L(SIDE_NAMES[m]) end
    local names = {}
    for i = 1, 4 do
        if bit.band(m, CORNERS[i].bit) ~= 0 then names[#names + 1] = EllesmereUI.L(CORNER_LABELS[i]) end
    end
    return table.concat(names, ", ")
end
-- The same text for a corners bits value (nil reads as all): the Appearance
-- Bars tab's note names a Corner Radius Sides pick with it.
function EllesmereUI.RoundedCornerSummary(m)
    return CornerSummary(m or ALL_CORNERS)
end
function EllesmereUI.RoundedCornerRows(rows, get, set)
    local function On(b) return bit.band(get() or ALL_CORNERS, b) ~= 0 end
    local function Set(b, v)
        local m = get() or ALL_CORNERS
        set(v and bit.bor(m, b) or bit.band(m, ALL_CORNERS - b))
    end
    local capture = {}
    for i = 1, 4 do
        local b = CORNERS[i].bit
        capture[i] = { type = "toggle", label = CORNER_LABELS[i],
            get = function() return On(b) end, set = function(v) Set(b, v) end }
    end
    rows[#rows + 1] = { type = "reordercheck", label = "Corner Radius Sides", undo = true,
        items = CORNER_ITEMS, captureRows = capture,
        summaryLabel = function() return CornerSummary(get() or ALL_CORNERS) end,
        get = function(k) return On(CORNER_BIT[k]) end,
        set = function(k, v) Set(CORNER_BIT[k], v) end }
    return rows
end

-- Options: the Join toggle for a bar that can sit right above or below its
-- partner (a detached power bar, a nameplate cast bar). applies() returns
-- true while the toggle applies; nil = always.
function EllesmereUI.RoundedJoinRow(rows, label, tooltip, get, set, applies, need)
    rows[#rows + 1] = { type = "toggle", label = label, tooltip = tooltip,
        get = function() return get() == true end, set = set,
        disabled = applies and function() return not applies() end or nil,
        disabledTooltip = need }
    return rows
end

-- Two bars joined one above the other share one outline: the upper bar takes
-- the top corners, the lower one the bottom corners. Returns upper, lower.
function EllesmereUI.RoundedJoinCorners(corners)
    local m = corners or ALL_CORNERS
    return bit.band(m, 3), bit.band(m, 12)
end

-- Guarded: a texture takes at most 3 masks; a full one stays square.
local function AddMask(tex, m)
    return (pcall(tex.AddMaskTexture, tex, m))
end
-- Guarded the same way: the texture may no longer carry the mask.
local function RemoveMask(tex, m)
    pcall(tex.RemoveMaskTexture, tex, m)
end

local function SetRounded(obj, radius, corners, wrap)
    obj:SetTexture(ROUNDED[radius * 16 + corners], wrap, wrap)
    obj:SetTextureSliceMargins(radius, radius, radius, radius)
    obj:SetTextureSliceMode(STRETCHED)
end

local function SetHole(mask, radius, corners)
    mask:SetTexture(ROUNDED_INV[radius * 16 + corners], "CLAMPTOWHITE", "CLAMPTOWHITE")
    mask:SetTextureSliceMargins(radius, radius, radius, radius)
    mask:SetTextureSliceMode(STRETCHED)
end

-- Half a region's short side, or nil while it is unsized or secret.
local function HalfSide(region)
    local w, h = region:GetSize()
    if issecretvalue(w) or issecretvalue(h) then return nil end
    local half = min(w, h) / 2
    if half > 0 then return half end
end

-------------------------------------------------------------------------------
--  Art still loading
-------------------------------------------------------------------------------
-- A masked texture draws nothing, or a small stale image, while its own art or
-- its mask's is still loading, and nothing redraws it when the art arrives
-- (the list icons of website bug #514). Blocking load requests did not cure
-- it: the Damage Meters spec icons and the cast bar spell icons still showed
-- blank or warped under a Corner Radius (tester reports 2026-11-29 and 30).
-- So a texture waits UNMASKED until both arts are in (it draws as any texture
-- does once its art arrives), and gets its masks back then: a body texture
-- the walk finds loading (Seat), and a masked texture a caller has just given
-- new art (EllesmereUI.RoundedArtChanged: a spec or spell icon, which changes
-- long after the walk). One frame of ours, shown only while something waits.
local artWait                      -- texture -> { at = GetTime(), masks... }
local artWaitFrame
local maskState = setmetatable({}, { __mode = "k" })   -- body mask -> its owner's state
local ART_WAIT_MAX = 10            -- seconds: art that never loads gets its masks back

-- A texture given secret art (an enemy's cast icon in restricted combat) may
-- answer secret: never tested, read as loaded. So does a texture the game
-- refuses to let us read at all: a region of an aura button while auras are
-- restricted (a tint joined to a frame's body by EllesmereUI.RoundedAttach),
-- where the read raises (website report 2026-12-01: an error every frame of
-- the wait, the texture never leaving it).
local function Loading(r)
    if not r.IsObjectLoaded then return false end
    local ok, loaded = pcall(r.IsObjectLoaded, r)
    if not ok or issecretvalue(loaded) then return false end
    return not loaded
end

local function MaskOn(tex, m)
    for i = 1, tex:GetNumMaskTextures() or 0 do
        if tex:GetMaskTexture(i) == m then return true end
    end
    return false
end
-- False too while the texture cannot be read (above).
local function HasMask(tex, m)
    local ok, on = pcall(MaskOn, tex, m)
    return ok and on
end

local function ArtWaitTick(self)
    local now = GetTime()
    for tex, w in pairs(artWait) do
        -- Never in the frame the wait began: the new image draws once unmasked
        -- before the masks come back (RoundedArtChanged).
        local ready = now > w.at and not Loading(tex)
        for i = 1, #w do
            if Loading(w[i]) then ready = false end
        end
        if ready or now - w.at > ART_WAIT_MAX then
            artWait[tex] = nil
            for i = 1, #w do
                local m = w[i]
                local st = maskState[m]
                -- A body mask only while that body still holds the texture (a
                -- radius of 0, or the texture leaving the body, dropped it
                -- meanwhile); any other mask unless it is back on already.
                if (not st or (st.mask == m and st.masked[tex])) and not HasMask(tex, m)
                    and not AddMask(tex, m) and st and st.mask == m then
                    -- Refused (a restricted aura button's region): the body's
                    -- next walk seats it again.
                    st.masked[tex] = nil
                    st.missed = true
                end
            end
        end
    end
    if not next(artWait) then self:Hide() end
end

-- tex waits unmasked: every mask it carries comes off (to go back with its
-- art), and m joins them (a mask the walk would have given it now).
local function WaitArt(tex, m)
    if not artWait then
        artWait = setmetatable({}, { __mode = "k" })
        artWaitFrame = CreateFrame("Frame")
        artWaitFrame:Hide()
        artWaitFrame:SetScript("OnUpdate", ArtWaitTick)
    end
    local w = artWait[tex]
    if not w then
        w = {}
        artWait[tex] = w
    end
    w.at = GetTime()
    for i = tex:GetNumMaskTextures() or 0, 1, -1 do
        local cur = tex:GetMaskTexture(i)
        if cur then
            RemoveMask(tex, cur)
            local known = false
            for j = 1, #w do
                if w[j] == cur then known = true end
            end
            if not known then w[#w + 1] = cur end
        end
    end
    if m then
        local known = false
        for j = 1, #w do
            if w[j] == m then known = true end
        end
        if not known then w[#w + 1] = m end
    end
    artWaitFrame:Show()
end

-- The image a texture shows (its file ID, else its path), or false while it
-- cannot be read (none, or secret).
local function ArtOf(tex)
    local id = tex.GetTextureFileID and tex:GetTextureFileID()
    if id == nil and tex.GetTextureFilePath then id = tex:GetTextureFilePath() end
    if id == nil or issecretvalue(id) then return false end
    return id
end
local lastArt = setmetatable({}, { __mode = "k" })   -- texture -> the image last handed over

-------------------------------------------------------------------------------
--  Game icons in a body
-------------------------------------------------------------------------------
-- A game icon (spell, item or spec art) under a nine-sliced mask draws blank,
-- or shrunk into a corner, whether its art is loaded or not; under a whole
-- (unsliced) mask it draws. Owner's in-game tests 2026-11-30 on the Damage
-- Meters breakdown icons: the body's own corner art sliced hid them, the aura
-- icons' 64 x 64 art sliced shrank them, and the same corner art unsliced, a
-- whole aura mask and a one-corner cap all showed them. So a texture marked
-- with EllesmereUI.RoundedIcon never takes a body's mask: each rounded corner
-- of the body it may meet gives it a cap instead, a whole mask of that one
-- corner (the body's own corner art, rounded-<r>-<corner>.tga, at one texel a
-- unit, as the sliced mask draws its corners) on the body's corner, white past
-- its box, so its arc is the body's to the pixel. A texture takes at most 3
-- masks: the caller marks only the corners its icon can meet, and a body
-- hands out only the corners its opts.iconCorners names.
local iconMark = setmetatable({}, { __mode = "k" })   -- texture -> the corner bits it may meet
local CAP_BITS = { 1, 2, 4, 8 }
local CAP_POINT = { [1] = "TOPLEFT", [2] = "TOPRIGHT", [4] = "BOTTOMLEFT", [8] = "BOTTOMRIGHT" }
-- Inside a border container, the inner rect's corners (where ShapeMask puts
-- the body mask's): on the side strips.
local CAP_STRIP = { [1] = "_left", [2] = "_right", [4] = "_left", [8] = "_right" }
local CAP_STRIP_POINT = { [1] = "TOPRIGHT", [2] = "TOPLEFT", [4] = "BOTTOMRIGHT", [8] = "BOTTOMLEFT" }

local function HasBit(bits, b) return floor(bits / b) % 2 == 1 end

-- EllesmereUI.RoundedIcon(tex, corners): tex shows game icon art. corners:
-- the corner bits of a body it may meet (default all; 5, the left two, for an
-- icon at a row's left end; 10, the right two). Call it as the texture is
-- made, and again where its side can change (a cast icon moved to the bar's
-- other end): each body caps it again at its next walk.
function EllesmereUI.RoundedIcon(tex, corners)
    if not tex then return end
    iconMark[tex] = corners and floor(tonumber(corners) or ALL_CORNERS) % 16 or ALL_CORNERS
end

-- Shape and place a cap, detached (a mask carries its texture before it is added).
local function ShapeCap(st, m, b, inner, cont)
    m:SetTexture(ROUNDED[inner * 16 + b], "CLAMPTOWHITE", "CLAMPTOWHITE")
    m:SetSize(2 * inner + 1, 2 * inner + 1)
    m:ClearAllPoints()
    if cont then
        m:SetPoint(CAP_POINT[b], cont[CAP_STRIP[b]], CAP_STRIP_POINT[b], 0, 0)
    else
        m:SetPoint(CAP_POINT[b], st.rect, CAP_POINT[b], 0, 0)
    end
end

-- An icon due all four corners (an icon rounded as its own body) would need
-- four caps, past the three-mask limit: it takes ONE whole mask instead, the
-- aura icons' 64 x 64 art (round-<n>.tga, every corner round) over the body's
-- shape, its corner the nearest of the 16 to the body's radius for the shape's
-- size, as EllesmereUI.RoundAuraCorners picks it. One per state (st.whole),
-- held by the icons in st.wholeOn, reshaped detached when its shape changes.
local ICON_WHOLE = Paths("aura-masks\\round-%d.tga")

-- The whole mask's art for st now: n (1..16) from the inner radius and the
-- shape's size (the rect, less a border's strips), else the icon's own size.
local function WholeShape(st, tex)
    local inner = st.kRadius or 1
    local w, h = st.rect:GetSize()
    if issecretvalue(w) or issecretvalue(h) or not (w and h) or w + h <= 0 then
        w, h = tex:GetSize()
        if issecretvalue(w) or issecretvalue(h) or not (w and h) or w + h <= 0 then return 8 end
    end
    local e = st.kCont and (st.kEdge or 0) or 0
    local n = math.ceil(64 * inner / max(2, w + h - 4 * e))
    return min(16, max(1, n))
end

-- The whole mask takes the shape n: off every icon holding it, retextured and
-- placed (inside a border's strips, else on the shape rect), handed back.
local function ReshapeWhole(st, n)
    local m, on = st.whole, st.wholeOn
    for t in pairs(on) do RemoveMask(t, m) end
    m:SetTexture(ICON_WHOLE[n], "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    m:ClearAllPoints()
    local cont = st.kCont
    if cont then
        m:SetPoint("TOPLEFT", cont._left, "TOPRIGHT", 0, 0)
        m:SetPoint("BOTTOMRIGHT", cont._right, "BOTTOMLEFT", 0, 0)
    else
        m:SetAllPoints(st.rect)
    end
    st.wholeN, st.wholeCont = n, cont or false
    for t in pairs(on) do AddMask(t, m) end
end

-- tex takes the caps it wants from st now (each made the first time a texture
-- wants it), and gives back the others: the corners that round, that st hands
-- out and that tex may meet. All four: the whole mask in place of the caps.
local function CapIcon(st, tex)
    local mark, c = iconMark[tex], st.corners or ALL_CORNERS
    local give = st.iconCorners or ALL_CORNERS
    local caps = st.caps
    if not caps then
        caps = {}
        st.caps = caps
    end
    local want = 0
    for i = 1, 4 do
        local b = CAP_BITS[i]
        if HasBit(mark, b) and HasBit(c, b) and HasBit(give, b) then want = want + b end
    end
    local whole = want == ALL_CORNERS
    for i = 1, 4 do
        local b = CAP_BITS[i]
        local m = caps[b]
        if not whole and HasBit(want, b) then
            if not m then
                m = st.owner:CreateMaskTexture()
                m:SetBlockingLoadsRequested(true)
                ShapeCap(st, m, b, st.kRadius, st.kCont or nil)
                caps[b] = m
            end
            if not HasMask(tex, m) then AddMask(tex, m) end
        elseif m then
            RemoveMask(tex, m)
        end
    end
    local on = st.wholeOn
    if whole then
        if not st.whole then
            st.whole = st.owner:CreateMaskTexture()
            st.whole:SetBlockingLoadsRequested(true)
            on = setmetatable({}, { __mode = "k" })
            st.wholeOn = on
        end
        local n = WholeShape(st, tex)
        if st.wholeN ~= n or st.wholeCont ~= (st.kCont or false) then ReshapeWhole(st, n) end
        on[tex] = true
        if not HasMask(tex, st.whole) then AddMask(tex, st.whole) end
    elseif on and on[tex] then
        on[tex] = nil
        RemoveMask(tex, st.whole)
    end
    -- The mark these caps were cut for: a new one caps the icon again (SeatIcon).
    local capMark = st.capMark
    if not capMark then
        capMark = setmetatable({}, { __mode = "k" })
        st.capMark = capMark
    end
    capMark[tex] = mark
end

-- tex gives back every cap of st, and its whole mask.
local function UncapIcon(st, tex)
    if st.capMark then st.capMark[tex] = nil end
    local on = st.wholeOn
    if on and on[tex] then
        on[tex] = nil
        RemoveMask(tex, st.whole)
    end
    local caps = st.caps
    if not caps then return end
    for _, m in pairs(caps) do RemoveMask(tex, m) end
end

-- Every icon of st gives back its caps (the body goes square).
local function UncapAll(st)
    local icons = st.icons
    if not icons then return end
    for tex in pairs(icons) do
        UncapIcon(st, tex)
        icons[tex] = nil
    end
end

-- After a caller gives a texture that may carry masks new art (SetTexture):
-- the texture waits unmasked and takes its masks back a frame later, once its
-- art and theirs are in. A game icon marked with EllesmereUI.RoundedIcon holds
-- only whole masks (its caps), which draw a new image as any texture does: it
-- never waits. The same image again changes nothing; an image that cannot be
-- read always counts as new. Nothing for an unmasked texture. Call it right
-- after the SetTexture, before the frame draws.
function EllesmereUI.RoundedArtChanged(tex)
    if not (tex and tex.GetNumMaskTextures) or iconMark[tex] then return end
    local art = ArtOf(tex)
    if art and lastArt[tex] == art then return end
    lastArt[tex] = art or nil
    -- Waiting already: the wait starts over, a mask put back meanwhile with it.
    if artWait and artWait[tex] then return WaitArt(tex) end
    if (tex:GetNumMaskTextures() or 0) == 0 then return end
    WaitArt(tex)
end

-- An owner that takes its own mask off a texture for good (a bar that stops
-- rounding) ends the texture's wait first, so the wait never puts it back.
function EllesmereUI.RoundedArtForget(tex)
    if artWait and tex then artWait[tex] = nil end
end

-------------------------------------------------------------------------------
--  Body
-------------------------------------------------------------------------------
-- The pass being walked (MaskBody sets these; walks never nest). A seated
-- texture carries the number of the last pass that found it, so the ones
-- left with an older number have left the body. wMissed: a body texture took
-- no mask (it holds three already); every walk tries it again. wSt: the state.
local wMasked, wMask, wGen, wSkip, wKeep, wMissed, wSt

-- A marked game icon takes the body's caps, never its mask (one the body gave
-- it before the mark comes off). An icon capped by an earlier walk keeps its
-- caps unless the corners the body hands out changed (st.capDirty) or its own
-- mark did (st.capMark); one holding the whole mask is asked every walk (the
-- mask's art follows the body's size).
local function SeatIcon(tex)
    local st = wSt
    if wMasked[tex] then
        RemoveMask(tex, wMask)
        wMasked[tex] = nil
    end
    local icons = st.icons
    if not icons then
        icons = setmetatable({}, { __mode = "k" })
        st.icons = icons
    end
    local seen = icons[tex]
    icons[tex] = wGen
    if seen and not st.capDirty and st.capMark and st.capMark[tex] == iconMark[tex]
        and not (st.wholeOn and st.wholeOn[tex]) then
        return
    end
    CapIcon(st, tex)
end

local function Seat(tex)
    if iconMark[tex] then return SeatIcon(tex) end
    if wMasked[tex] then
        wMasked[tex] = wGen
    elseif Loading(tex) or Loading(wMask) then
        -- Counted as the body's; the mask goes on once both arts are in.
        wMasked[tex] = wGen
        WaitArt(tex, wMask)
    elseif AddMask(tex, wMask) then
        wMasked[tex] = wGen
    else
        wMissed = true
    end
end

local function SeatRegions(...)
    for i = 1, select("#", ...) do
        local r = select(i, ...)
        if r:GetObjectType() == "Texture" and not ownTex[r] then Seat(r) end
    end
end

local Walk
local function WalkChildren(...)
    for i = 1, select("#", ...) do Walk((select(i, ...))) end
end
-- wSkip: the border frame (handled apart); wKeep: opts.keep.
Walk = function(root)
    if root == wSkip or root == wKeep then return end
    SeatRegions(root:GetRegions())
    WalkChildren(root:GetChildren())
end

-- How far the body mask runs past a side none of whose corners round (UI
-- units of the owner; past a physical pixel at any UI scale in use).
local SQUARE_BLEED = 4

-- Shape and place the body mask: inside the border strips' inner corners (they
-- follow every re-snap and a scale-decoupled border), else the shape rect.
-- Only while detached: a mask must carry its texture before it is added.
-- With no border, a side none of whose corners round is not an edge of the
-- outline (two pieces of one outline meet there: the chat tab band over its
-- window, a joined bar), so the mask runs SQUARE_BLEED past it: a mask's own
-- edge eats into the pixel row it ends in, and two such edges at a seam left
-- a see-through line between the pieces (owner report 2026-11-30, the chat
-- tab band and the window under it). Only the sides with no rounded corner
-- move, so every rounded corner stays on the rect.
local function ShapeMask(st, m, radius, cont)
    SetRounded(m, radius, st.corners, "CLAMPTOBLACKADDITIVE")
    m:ClearAllPoints()
    if cont then
        m:SetPoint("TOPLEFT", cont._left, "TOPRIGHT", 0, 0)
        m:SetPoint("BOTTOMRIGHT", cont._right, "BOTTOMLEFT", 0, 0)
        return
    end
    local c = st.corners or ALL_CORNERS
    if c == ALL_CORNERS then
        m:SetAllPoints(st.rect)
        return
    end
    -- corner bits: 1 TL, 2 TR, 4 BL, 8 BR
    local tl, tr = c % 2 == 1, floor(c / 2) % 2 == 1
    local bl, br = floor(c / 4) % 2 == 1, floor(c / 8) % 2 == 1
    local top = (tl or tr) and 0 or SQUARE_BLEED
    local bottom = (bl or br) and 0 or SQUARE_BLEED
    local left = (tl or bl) and 0 or SQUARE_BLEED
    local right = (tr or br) and 0 or SQUARE_BLEED
    m:SetPoint("TOPLEFT", st.rect, "TOPLEFT", -left, top)
    m:SetPoint("BOTTOMRIGHT", st.rect, "BOTTOMRIGHT", right, -bottom)
end

-- A shape change detaches the mask from every body texture, reshapes it and
-- seats it again; one that no longer takes it waits for the next walk
-- (st.missed).
local function ReseatMask(st, radius, cont)
    local c = cont or false
    if st.kRadius == radius and st.kCont == c and st.kCorners == st.corners then return end
    st.kRadius, st.kCont, st.kCorners = radius, c, st.corners
    local m, masked = st.mask, st.masked
    for tex in pairs(masked) do RemoveMask(tex, m) end
    ShapeMask(st, m, radius, cont)
    for tex in pairs(masked) do
        -- A texture waiting for its art takes the mask from the wait.
        if not (artWait and artWait[tex]) and not AddMask(tex, m) then
            masked[tex] = nil
            st.missed = true
        end
    end
    -- The icons' caps follow the same shape: off every icon, reshaped, and
    -- handed out again for the corners that round now.
    local caps, icons = st.caps, st.icons
    if caps then
        if icons then
            for tex in pairs(icons) do UncapIcon(st, tex) end
        end
        for b, cm in pairs(caps) do ShapeCap(st, cm, b, radius, cont) end
        if icons then
            for tex in pairs(icons) do CapIcon(st, tex) end
        end
    end
end

local function MaskBody(st, roots, singles, radius, cont, skip, keep)
    local m = st.mask
    if not m then
        m = st.owner:CreateMaskTexture()
        -- Asked to load early, as the aura icon masks are; a texture is still
        -- seated only once the mask's art is in (Seat: the art wait above).
        m:SetBlockingLoadsRequested(true)
        st.mask = m
        maskState[m] = st
        st.kRadius = nil
    end
    ReseatMask(st, radius, cont)
    local gen = st.gen + 1
    st.gen = gen
    local masked = st.masked
    wMasked, wMask, wGen, wSkip, wKeep, wMissed, wSt = masked, m, gen, skip, keep, false, st
    for i = 1, 6 do -- fixed slots: roots may hold nils
        local root = roots[i]
        if root then Walk(root) end
    end
    for i = 1, 9 do
        local tex = singles[i]
        if tex then Seat(tex) end
    end
    local joined = attached[st.owner]
    if joined then
        for tex in pairs(joined) do Seat(tex) end
    end
    st.missed = wMissed
    wMasked, wMask, wSkip, wKeep, wSt = nil, nil, nil, nil, nil
    st.capDirty = nil
    -- Icons that left the body give back its caps.
    local icons = st.icons
    if icons then
        for tex, g in pairs(icons) do
            if g ~= gen then
                UncapIcon(st, tex)
                icons[tex] = nil
            end
        end
    end
    -- Release textures that left the body (a bar moved out, e.g. detached).
    for tex, g in pairs(masked) do
        if g ~= gen then
            RemoveMask(tex, m)
            masked[tex] = nil
        end
    end
end

-------------------------------------------------------------------------------
--  Solid: a rounded fill with the body's exact inverse cut out of it
-------------------------------------------------------------------------------
local function StripInterior(mask, cont)
    mask:ClearAllPoints()
    mask:SetPoint("TOPLEFT", cont._left, "TOPRIGHT", 0, 0)
    mask:SetPoint("BOTTOMRIGHT", cont._right, "BOTTOMLEFT", 0, 0)
end

local function Inset(mask, rect, edge)
    mask:ClearAllPoints()
    mask:SetPoint("TOPLEFT", rect, "TOPLEFT", edge, -edge)
    mask:SetPoint("BOTTOMRIGHT", rect, "BOTTOMRIGHT", -edge, edge)
end

local function SolidOff(st)
    local sd = st.solid
    if not sd or not sd.on then return end
    for i = 1, 4 do RemoveMask(sd.cont[STRIPS[i]], sd.hide) end
    sd.fill:Hide()
    if sd.auraInset then
        StripInterior(sd.hole, sd.cont)
        sd.auraInset = nil
    end
    sd.on = nil
end

local function SolidParts(st, cont)
    local sd = solidsByCont[cont]
    if sd then return sd end
    sd = { cont = cont }
    -- The fill and its hole draw their slice corners in their frame's units,
    -- as the body mask does in the owner's. A scale-decoupled container
    -- (nameplates: its strips keep whole pixels whatever the plate's scale)
    -- runs other units, so there they take a layer of their own on the border
    -- frame, at the body's scale.
    local host = cont
    if cont._scaleDecoupled then
        local parent = cont:GetParent()
        host = CreateFrame("Frame", nil, parent)
        host:SetAllPoints(cont)
        host:EnableMouse(false)
        -- Kept with its container: on a frame of the options page pool it
        -- rides that frame as the container does (EllesmereUI_PixelPerfect.lua),
        -- hidden at its reset and never handed out; SolidOn shows it again.
        local attach = POOL.Attach
        if attach then attach(parent, host) end
        sd.layer = host
    end
    local fill = host:CreateTexture(nil, "OVERLAY", nil, 7)
    ownTex[fill] = true
    sd.fill = fill
    local hole = host:CreateMaskTexture()
    if st.aura then
        fill:SetBlockingLoadsRequested(true)
        hole:SetBlockingLoadsRequested(true)
    end
    StripInterior(hole, cont)
    sd.hole = hole
    local hide = cont:CreateMaskTexture()
    if st.aura then hide:SetBlockingLoadsRequested(true) end
    hide:SetTexture(MEDIA .. "hide.tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    sd.hide = hide
    solidsByCont[cont] = sd
    return sd
end

local function PaintSolidTint(sd, cont)
    local gradient = cont._borderGradient
    if gradient then
        if sd.gradientRevision == gradient.revision then return end
        sd.fill:SetVertexColor(1, 1, 1, 1)
        sd.fill:SetGradient(gradient.direction, gradient.start, gradient.finish)
        sd.gradientRevision = gradient.revision
    else
        sd.gradientRevision = nil
        local r, g, b, a = cont._top:GetVertexColor()
        -- 12.2 CHANGE [a color read back from a region carries no capability]:
        -- a secret one is the color PP.SetBorderColor kept, or the ring keeps its own.
        if EllesmereUI.IS_122 == true and issecretvalue(r) then
            r, g, b, a = cont._tr, cont._tg, cont._tb, cont._ta
            if type(r) == "nil" then return end
        end
        sd.fill:SetVertexColor(r, g, b, a)
    end
end

function EllesmereUI.SyncRoundedSolidTint(border, cont)
    local st = byBorder[border]
    local sd = st and st.solid
    if sd and sd.on and sd.cont == cont then PaintSolidTint(sd, cont) end
end

-- radius: outer radius; inner: the body mask's radius (the hole is the same
-- nine-slice shape at the same anchors, so body and border always meet
-- without a gap, whatever size the client draws slice corners at).
local function SolidOn(st, cont, radius, inner)
    local sd = SolidParts(st, cont)
    if st.solid ~= sd then
        -- The border moved to another container: its old strips get their
        -- own look back and its fill goes.
        SolidOff(st)
        st.solid = sd
    end
    local rect = st.rect
    if sd.rect ~= rect then
        sd.fill:ClearAllPoints()
        sd.fill:SetAllPoints(rect)
        sd.hide:ClearAllPoints()
        sd.hide:SetAllPoints(rect)
        sd.rect = rect
    end
    -- The hole is reshaped only while detached (it must carry its texture
    -- before it is added).
    if st.auraInset and sd.auraInset ~= st.auraInset then
        Inset(sd.hole, rect, st.auraInset)
        sd.auraInset = st.auraInset
    end
    local corners = st.corners
    local innerKey = inner * 16 + corners
    if sd.inner ~= innerKey then
        if sd.inner then RemoveMask(sd.fill, sd.hole) end
        SetHole(sd.hole, inner, corners)
        AddMask(sd.fill, sd.hole)
        sd.inner = innerKey
    end
    if not sd.on then
        for i = 1, 4 do AddMask(cont[STRIPS[i]], sd.hide) end
        sd.on = true
    end
    if sd.radius ~= radius or sd.corners ~= corners then
        SetRounded(sd.fill, radius, corners)
        sd.radius, sd.corners = radius, corners
        sd.gradientRevision = nil
    end
    -- The layer draws where the container does.
    local layer = sd.layer
    if layer then
        layer:Show()
        local lvl = cont:GetFrameLevel()
        if layer:GetFrameLevel() ~= lvl then layer:SetFrameLevel(lvl) end
    end
    PaintSolidTint(sd, cont)
    sd.fill:Show()
end

-- The icon uses a whole 64x64 mask. An atlas subrectangle on a live aura
-- mask displaces the visible artwork as the selected cell changes.
local AURA_MASKS = Paths("aura-masks\\round-%d.tga")
function EllesmereUI.SetAuraIconMask(mask, shape)
    mask:SetTexture(AURA_MASKS[shape], "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
end
local AURA_SWIPE = MEDIA .. "aura-masks\\aura-swipe.tga"
local UV_ZERO, UV_ONE = { x = 0, y = 0 }, { x = 1, y = 1 }
local function AuraSwipeUV(inner, w, h)
    local x = min(16, max(1, math.ceil(32 * inner / max(1, w)))) - 1
    local y = min(16, max(1, math.ceil(32 * inner / max(1, h)))) - 1
    return x / 16, (x + 1) / 16, y / 16, (y + 1) / 16
end

function EllesmereUI.ApplyRoundedIconSwipe(cd, st)
    cd:ClearAllPoints()
    cd:SetAllPoints(st.mask)
    cd:SetSwipeTexture(AURA_SWIPE)
    cd:SetTexCoordRange(st.swipeStart, st.swipeEnd)
end

-- Alternate artwork and backgrounds share the icon's screen-space mask.
function EllesmereUI.MaskRoundedIconLayer(st, tex)
    if not tex or (st.layers and st.layers[tex]) then return end
    if AddMask(tex, st.mask) then
        st.layers = st.layers or setmetatable({}, { __mode = "k" })
        st.layers[tex] = true
    end
end

local function ClearAuraCorners(st, owner, icon, cd)
    if byBorder[st.rect] == st then byBorder[st.rect] = nil end
    if icon then RemoveMask(icon, st.mask) end
    if st.layers then
        for tex in pairs(st.layers) do RemoveMask(tex, st.mask) end
        wipe(st.layers)
    end
    if st.cover then RemoveMask(st.cover, st.mask); st.cover = nil end
    SolidOff(st)
    GlowOff(st)
    if cd then
        cd:ClearAllPoints()
        if st.swipeInset then Inset(cd, owner, st.swipeInset) else cd:SetAllPoints(owner) end
        cd:SetSwipeTexture("")
        cd:SetTexCoordRange(UV_ZERO, UV_ONE)
    end
    st.on = nil
end

-- The art a textured aura border draws with: the secret-safe eight-slice set
-- (the state that holds it, while it draws) or else the border's backdrop
-- (EllesmereUI.ApplyBorderStyle). Told apart by what the caller drew, never
-- by shown flags: an aura button's own children can answer secret.
local function AuraGlowArt(border)
    local sb = SECRET_STATE[border]
    if sb and sb._sbEdge then return sb end
    return nil, EllesmereUI._bdBorderData[border]
end

-- AuraKit calls this on a style pass, with public layout dimensions. Touch
-- only the icon, swipe and the border's own art. The button can own other
-- engine regions. texture: the border style the caller drew (nil = Solid).
-- Solid rounds the PP ring with the body inside it; Glow and Shadow round the
-- body over the border's whole rect and redraw the glow round on it (the
-- glow passes below); any other style stays square.
function EllesmereUI.RoundAuraCorners(owner, d, icon, cd, border, radius, w, h, texture)
    local st = d.auraRound
    local cont, edge, sb, bd
    if radius and radius > 0 and texture and texture ~= "" and texture ~= "solid" then
        if STYLE_OK[texture] then sb, bd = AuraGlowArt(border) end
        if sb or (bd and bd.backdropInfo) then edge = 0 end
    else
        cont = radius and radius > 0 and EllesmereUI.PP.GetBorders(border)
        -- The caller selects an active solid border from public style settings.
        -- Even its owned child frames can return secret visibility on a pooled aura.
        edge = cont and cont._snapEdge
        if edge and edge <= 0 then edge = nil end
    end
    if not edge then
        if st and st.on then ClearAuraCorners(st, owner, icon, cd) end
        return
    end
    local cap = max(0, (min(w, h) - 1) / 2)
    if cont and cont._scaleDecoupled then
        local scale = border:GetEffectiveScale()
        if scale > 0 then edge = edge * cont:GetEffectiveScale() / scale end
    end
    edge = min(edge, cap)
    radius = min(MAX_RADIUS, max(1, floor(radius + 0.5)), max(1, floor(cap)))
    if not st then
        st = { rect = border, corners = ALL_CORNERS, aura = true }
        if icon then
            st.mask = owner:CreateMaskTexture()
            st.mask:SetBlockingLoadsRequested(true)
        end
        d.auraRound = st
    end
    local color = cont and cont._bdColor
    if st.on and st.radius == radius and st.edge == edge and st.w == w and st.h == h and st.cont == cont then
        if color and (st.r ~= color[1] or st.g ~= color[2] or st.b ~= color[3] or st.a ~= color[4]) then
            st.solid.fill:SetVertexColor(unpack(color))
        end
    else
        local inner = max(1, floor(radius - edge + 0.5))
        st.rect, st.auraInset = border, edge
        if icon then
            if st.on then icon:RemoveMaskTexture(st.mask) end
            if st.cover then st.cover:RemoveMaskTexture(st.mask) end
            if st.layers then
                for tex in pairs(st.layers) do RemoveMask(tex, st.mask) end
            end
            local bodyW, bodyH = w - 2 * edge, h - 2 * edge
            local shape = min(16, max(1, math.ceil(64 * inner / max(2, bodyW + bodyH))))
            -- Let the next fuller mask overlap the ring's antialiased inner edge.
            -- On the diagonal, each unit of inset allows 2 + sqrt(2) units less
            -- radius before the outer arc is crossed. Use 3 on the shorter axis.
            if shape > 1 and (shape - 1) * min(bodyW, bodyH) / 32 >= radius - 3 * edge then
                shape = shape - 1
            end
            EllesmereUI.SetAuraIconMask(st.mask, shape)
            Inset(st.mask, border, edge)
            if not AddMask(icon, st.mask) then
                if st.on then ClearAuraCorners(st, owner, icon, cd) end
                return
            end
            if st.cover then st.cover:AddMaskTexture(st.mask) end
            if st.layers then
                for tex in pairs(st.layers) do AddMask(tex, st.mask) end
            end
            local left, right, top, bottom = AuraSwipeUV(inner, bodyW, bodyH)
            st.swipeStart = { x = left, y = top }
            st.swipeEnd = { x = right, y = bottom }
            if cd then EllesmereUI.ApplyRoundedIconSwipe(cd, st) end
        end
        st.on = true
        if cont then
            GlowOff(st)
            SolidOn(st, cont, radius, inner)
            if not st.poolCleanup and POOL.Gen and POOL.Gen(owner) then
                st.poolCleanup = POOL.Attach(owner, st.solid.fill, nil, function()
                    if st.on then ClearAuraCorners(st, owner, icon, cd) end
                end)
            end
        else
            SolidOff(st)
        end
        st.radius, st.edge, st.w, st.h, st.cont = radius, edge, w, h, cont
        st.dispelKey = nil
    end
    if not cont then
        -- The glow keeps its own memo (an unchanged pass lays nothing out) and
        -- takes the art's color on every pass.
        if sb then GlowOnSlices(st, border, sb, radius, w, h) else GlowOn(st, border, bd, radius) end
        local gl = st.glow
        if not (gl and gl.on) then
            ClearAuraCorners(st, owner, icon, cd)
            return
        end
        if not st.glowCleanup and POOL.Gen and POOL.Gen(owner) then
            st.glowCleanup = POOL.Attach(owner, gl.frame, nil, function()
                if st.on then ClearAuraCorners(st, owner, icon, cd) end
            end)
        end
    end
    if color then st.r, st.g, st.b, st.a = unpack(color) end
    return st
end

-- A filter's extra border shares the body's radius, with its own width and
-- tint: a PP border, or (texture) the body's own textured style.
function EllesmereUI.RoundAuraOverlay(host, body, texture)
    if body and body.on then
        EllesmereUI.RoundAuraCorners(host, host, nil, nil, host, body.radius, body.w, body.h, texture)
    elseif host.auraRound and host.auraRound.on then
        EllesmereUI.RoundAuraCorners(host, host, nil, nil, host, 0)
    end
end

-- Plain preview cells have readable layout and keep their own dressing state.
function EllesmereUI.PreviewAuraCorners(owner, icon, cd, border, radius, texture, size, swipeInset)
    local active = radius and radius > 0 and (size or 1) > 0
        and (not texture or texture == "" or STYLE_OK[texture])
    if active or (owner.auraRound and owner.auraRound.on) then
        local w, h = owner:GetSize()
        local st = EllesmereUI.RoundAuraCorners(owner, owner, icon, cd, border, active and radius or 0, w, h, texture)
        if st then st.swipeInset = swipeInset end
    end
end

-- The engine owns this ring's tint and visibility after registration.
function EllesmereUI.RoundAuraDispel(st, host, px)
    local scale = host:GetEffectiveScale()
    local edge = scale > 0 and px * EllesmereUI.PP.perfect / scale or px
    edge = min(edge, max(0, (min(st.w, st.h) - 1) / 2))
    if st.dispelKey and st.dispelEdge == edge then return end
    if not st.dispel then
        local tex = host:CreateTexture(nil, "OVERLAY")
        tex:SetAllPoints(host)
        tex:Hide()
        st.dispel = { tex }
        tex:SetBlockingLoadsRequested(true)
        st.hole = host:CreateMaskTexture()
        st.hole:SetBlockingLoadsRequested(true)
    end
    local tex, hole = st.dispel[1], st.hole
    if st.dispelEdge then tex:RemoveMaskTexture(hole) end
    SetRounded(tex, st.radius, ALL_CORNERS)
    SetHole(hole, max(1, floor(st.radius - edge + 0.5)), ALL_CORNERS)
    Inset(hole, host, edge)
    tex:AddMaskTexture(hole)
    st.dispelEdge = edge
    st.dispelKey = ("rounded:%s|%s|%s|%s"):format(st.radius, edge, st.w, st.h)
end

-------------------------------------------------------------------------------
--  Glow / Shadow: the stock glow redrawn round
-------------------------------------------------------------------------------
local GLOW_BACKDROP_PARTS = {
    "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner",
    "TopEdge", "BottomEdge", "LeftEdge", "RightEdge",
}

local function HideSquareGlow(gl)
    local bd = gl.bd
    local hidden = gl.hiddenBackdropParts
    if not hidden then hidden = {}; gl.hiddenBackdropParts = hidden end
    -- Recoloring a backdrop touches its individual slices. Keep the square
    -- art hidden while the rounded copy owns the visible border.
    for _, key in ipairs(GLOW_BACKDROP_PARTS) do
        local part = bd[key]
        if part and part:IsShown() then
            hidden[part] = true
            part:Hide()
        end
    end
end

local function RestoreSquareGlow(gl)
    local hidden = gl.hiddenBackdropParts
    if hidden then
        for part in pairs(hidden) do part:Show() end
        gl.hiddenBackdropParts = nil
    end
    if gl.bd then gl.bd:SetAlpha(1) end
end

-- An aura icon's secret-safe eight-slice set comes out from under the glow's
-- hide mask (GlowOnSlices).
local function GlowSlicesOff(gl)
    local set = gl.slices
    if not set then return end
    for _, tex in pairs(set) do RemoveMask(tex, gl.hide) end
    gl.slices = nil
end

GlowOff = function(st)
    local gl = st.glow
    if not gl or not gl.on then return end
    RestoreSquareGlow(gl)
    GlowSlicesOff(gl)
    gl.frame:Hide()
    gl.on = nil
    gl.gradientPainted = nil
    gl.cr = nil
end

local function GlowParts(st, border)
    local gl = st.glow
    if gl then return gl end
    -- An aura border's parts are kept by the border: a state made again on it
    -- (an options preview cell dressed again) takes them back.
    gl = st.aura and glowsByBorder[border]
    if gl then
        st.glow = gl
        return gl
    end
    -- On a frame of the options page pool the glow frame is pooled with it:
    -- the state that holds it is dropped once that frame is dressed again.
    -- An aura icon's glow frame is a plain one of ours, kept by its border
    -- (its owner's pool reset takes the rounding off: RoundAuraCorners
    -- attaches the frame).
    local f = st.aura and CreateFrame("Frame", nil, border) or POOL.CreateFrame("Frame", nil, border)
    f:EnableMouse(false)
    gl = { frame = f, corner = {}, edge = {} }
    -- Corner pieces: art, size, place and crop are set per shape by GlowOn.
    for i = 1, 4 do
        local t = f:CreateTexture(nil, "BORDER")
        ownTex[t] = true
        gl.corner[i] = t
    end
    -- The edge file's left cell (outer side at u = 0) on every side: rotated
    -- for top and bottom, and turned round for the right and bottom edges so
    -- their outer side faces out too.
    for i = 1, 4 do
        local t = f:CreateTexture(nil, "BORDER")
        t:SetTexture(GLOW_EDGE)
        ownTex[t] = true
        gl.edge[i] = t
    end
    local e = gl.edge
    e[1]:SetTexCoord(0, 0, 0.125, 0, 0, 1, 0.125, 1)     -- top
    e[2]:SetTexCoord(0.125, 0, 0, 0, 0.125, 1, 0, 1)     -- bottom
    e[3]:SetTexCoord(0, 0.125, 0, 1)                     -- left
    e[4]:SetTexCoord(0.125, 0, 0, 1)                     -- right
    st.glow = gl
    if st.aura then glowsByBorder[border] = gl end
    return gl
end

-- One corner piece for S (the glow's outer corner to the arc center):
-- size: the piece's side; inset: its outer corner in from the glow's; crop:
-- the share of the art shown; run: where the sides start; band: the width
-- every piece draws the glow at, centered on the outline.
local function GlowPiece(S, E, half)
    if S >= E then
        -- The band fits between the outer corner and the arc center: the
        -- nearest step's piece, sized so its outline lands on this radius
        -- round this arc center. Its band is within a few percent of the
        -- border's, and the sides take the same width, so they meet it.
        local r = S - E / 2
        local n = Clamp(floor(log(E / r / GLOW_FMIN) / GLOW_LOGSTEP + 0.5) + 1, 1, GLOW_NA)
        local fn = GLOW_FMIN * exp((n - 1) * GLOW_LOGSTEP)
        local size = r * (1 + fn / 2)
        return GLOW_CORNER[n], size, S - size, 1, S, fn * r
    end
    -- A radius under half the band: the piece spans the whole band (at most
    -- half the short side, the art cut to match), its straight parts on the
    -- sides' own line, and the sides start past it.
    local size = (half and half < E) and half or E
    return GLOW_TIGHT[Clamp(floor((S / E - 0.5) * 2 * GLOW_NB) + 1, 1, GLOW_NB)],
        size, 0, size / E, size, E
end

-- Sizes and places the corner and side pieces on f (the glow's outer rect)
-- for S, the edge size E, half the glow's short side (nil = unknown) and the
-- round corners.
local function GlowPieces(gl, f, S, E, half, corners)
    local path, size, inset, crop, run, band = GlowPiece(S, E, half)
    local sPath, sSize, sInset, sCrop, sRun
    if corners ~= ALL_CORNERS then
        local sS = E / 2
        if half and sS > half then sS = half end
        sPath, sSize, sInset, sCrop, sRun = GlowPiece(sS, E, half)
    end
    local runs = gl.runs
    if not runs then runs = {}; gl.runs = runs end
    for i = 1, 4 do
        local c, t = CORNERS[i], gl.corner[i]
        local p, sz, ins, cr = path, size, inset, crop
        runs[i] = run
        if bit.band(corners, c.bit) == 0 then
            p, sz, ins, cr = sPath, sSize, sInset, sCrop
            runs[i] = sRun
        end
        local tc = c.tc
        t:SetTexture(p)
        t:SetTexCoord(tc[1] * cr, tc[2] * cr, tc[3] * cr, tc[4] * cr)
        t:SetSize(sz, sz)
        t:ClearAllPoints()
        t:SetPoint(c.p, f, c.p, c.dx * ins, c.dy * ins)
    end
    -- The sides: band wide, centered on the outline (E / 2 in from the
    -- glow's edge), from one corner's run to the other's.
    local e, o = gl.edge, (E - band) / 2
    local top, bottom, left, right = e[1], e[2], e[3], e[4]
    top:ClearAllPoints()
    top:SetPoint("TOPLEFT", f, "TOPLEFT", runs[1], -o)
    top:SetPoint("TOPRIGHT", f, "TOPRIGHT", -runs[2], -o)
    top:SetHeight(band)
    bottom:ClearAllPoints()
    bottom:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", runs[3], o)
    bottom:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -runs[4], o)
    bottom:SetHeight(band)
    left:ClearAllPoints()
    left:SetPoint("TOPLEFT", f, "TOPLEFT", o, -runs[1])
    left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", o, runs[3])
    left:SetWidth(band)
    right:ClearAllPoints()
    right:SetPoint("TOPRIGHT", f, "TOPRIGHT", -o, -runs[2])
    right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -o, runs[4])
    right:SetWidth(band)
end

GlowOn = function(st, border, bd, radius)
    -- The edge size from the backdrop's own info (GetBackdrop copies it).
    local E = bd.backdropInfo and bd:GetEdgeSize()
    if not E or E <= 0 then GlowOff(st); return end
    local gl = GlowParts(st, border)
    local f = gl.frame
    -- An aura icon whose border moved from the eight-slice set to a backdrop.
    GlowSlicesOff(gl)
    -- A new border or backdrop: the old one gets its alpha back.
    if gl.bd ~= bd then
        if gl.bd then RestoreSquareGlow(gl) end
        gl.bd = bd
        gl.S = nil
    end
    if f:GetParent() ~= border then
        f:SetParent(border)
        gl.S = nil
    end
    -- S: from the glow's outer corner to the arc center, at most half the
    -- glow's short side. A square corner takes radius 0.
    local half = HalfSide(bd)
    local S = E / 2 + radius
    if half and S > half then S = half end
    local corners = st.corners
    local lvl = bd:GetFrameLevel()
    if gl.S ~= S or gl.E ~= E or gl.half ~= half or gl.lvl ~= lvl or gl.corners ~= corners then
        gl.S, gl.E, gl.half, gl.lvl, gl.corners = S, E, half, lvl, corners
        gl.gradientPainted = nil
        f:ClearAllPoints()
        f:SetAllPoints(bd)
        f:SetFrameLevel(lvl)
        GlowPieces(gl, f, S, E, half, corners)
    end
    local paintGradient = bd._euiBackdropGradient and EllesmereUI.PaintBackdropBorderGradient
    if paintGradient then
        gl.cr = nil
        if not gl.gradientPainted then
            gl.gradientPainted = paintGradient(bd, gl.corner, gl.edge)
            HideSquareGlow(gl)
            if not gl.gradientPainted then bd._euiBackdropGradient.painted = false end
        end
    else
        gl.gradientPainted = nil
        -- The pieces take the backdrop's color, written only when it moved
        -- (gl.cr..ca: the color last written by this branch; every other
        -- writer of the pieces drops it). A secret color is written, never
        -- compared or kept.
        local r, g, b, a = bd:GetBackdropBorderColor()
        -- 12.2 CHANGE [a color read back from a region carries no capability]:
        -- a secret one is the color EllesmereUI.SetBorderStyleColor kept.
        if EllesmereUI.IS_122 == true and issecretvalue(r) then r, g, b, a = bd._tr, bd._tg, bd._tb, bd._ta end
        local secret = issecretvalue(r) or issecretvalue(g) or issecretvalue(b) or issecretvalue(a)
        -- No color at all (12.2, before the first kept one): the pieces keep theirs.
        if type(r) == "nil" then
            gl.cr = nil
        elseif secret or gl.cr ~= r or gl.cg ~= g or gl.cb ~= b or gl.ca ~= a then
            for i = 1, 4 do
                gl.corner[i]:SetVertexColor(r, g, b, a)
                gl.edge[i]:SetVertexColor(r, g, b, a)
            end
            if secret then gl.cr = nil else gl.cr, gl.cg, gl.cb, gl.ca = r, g, b, a end
        end
    end
    bd:SetAlpha(0)
    f:Show()
    gl.on = true
end

-- Glow / Shadow on an aura icon whose border is the secret-safe eight-slice
-- set (EllesmereUI.ApplySecretSafeBorderStyle; sb: the state that holds it):
-- the slices go under one hide mask of ours, which every later re-apply of
-- the set leaves in place, and the glow is drawn round over their outer rect
-- (anchored to the corner slices, so it follows them), as GlowOn does over a
-- backdrop. Its numbers are the ones the set was drawn with (sb._sbEdge and
-- its anchor offsets) and the border's public size w, h, never a size read:
-- an aura button's rect can be secret. The set's color is read back from a
-- slice and handed on unchecked (no compare, so a secret tint passes as is).
GlowOnSlices = function(st, border, sb, radius, w, h)
    local E = sb._sbEdge
    local set = sb._secretBorderEdges
    local gl = GlowParts(st, border)
    local f = gl.frame
    -- An icon whose border moved from a backdrop to the eight-slice set.
    if gl.bd then
        RestoreSquareGlow(gl)
        gl.bd = nil
        gl.S = nil
    end
    if f:GetParent() ~= border then
        f:SetParent(border)
        gl.S = nil
    end
    if gl.slices ~= set then
        GlowSlicesOff(gl)
        local hide = gl.hide
        if not hide then
            hide = f:CreateMaskTexture()
            hide:SetBlockingLoadsRequested(true)
            hide:SetTexture(MEDIA .. "hide.tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            hide:SetAllPoints(f)
            gl.hide = hide
        end
        for _, tex in pairs(set) do AddMask(tex, hide) end
        gl.slices = set
        gl.S = nil
    end
    -- S as GlowOn's, at most half the set's outer short side.
    local half = min(w - sb._sbL + sb._sbR, h + sb._sbT - sb._sbB) / 2
    if half <= 0 then half = nil end
    local S = E / 2 + radius
    if half and S > half then S = half end
    local corners = st.corners
    local lvl = border:GetFrameLevel()
    if gl.S ~= S or gl.E ~= E or gl.half ~= half or gl.lvl ~= lvl or gl.corners ~= corners then
        gl.S, gl.E, gl.half, gl.lvl, gl.corners = S, E, half, lvl, corners
        gl.gradientPainted = nil
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", set.topLeft, "TOPLEFT", 0, 0)
        f:SetPoint("BOTTOMRIGHT", set.bottomRight, "BOTTOMRIGHT", 0, 0)
        f:SetFrameLevel(lvl)
        GlowPieces(gl, f, S, E, half, corners)
    end
    local r, g, b, a = set.top:GetVertexColor()
    -- 12.2 CHANGE [a color read back from a region carries no capability]:
    -- the pieces keep their last one then.
    if not (EllesmereUI.IS_122 == true and issecretvalue(r)) then
        for i = 1, 4 do
            gl.corner[i]:SetVertexColor(r, g, b, a)
            gl.edge[i]:SetVertexColor(r, g, b, a)
        end
    end
    gl.cr = nil
    f:Show()
    gl.on = true
end

function EllesmereUI.SyncRoundedGlowGradient(border, bd)
    local st = byBorder[border]
    local gl = st and st.glow
    if gl and gl.on and gl.bd == bd then
        gl.cr = nil
        gl.gradientPainted = EllesmereUI.PaintBackdropBorderGradient(bd, gl.corner, gl.edge)
        HideSquareGlow(gl)
        return gl.gradientPainted
    end
    return true
end

-------------------------------------------------------------------------------
--  Passes
-------------------------------------------------------------------------------
local Refit

-- Everything this owner added comes off; the state stays for the next time.
local function Clear(st)
    local m, masked = st.mask, st.masked
    for tex in pairs(masked) do RemoveMask(tex, m) end
    wipe(masked)
    UncapAll(st)
    st.kRadius = nil
    SolidOff(st)
    GlowOff(st)
    if st.border then byBorder[st.border] = nil end
    if st.clip then st.clip:SetClipsChildren(true); st.clip = nil end
    st.on = nil
    EllesmereUI.RegisterPxReapply(st.owner, nil)
end

local function OnBorderColor(borderFrame, r, g, b, a)
    local st = byBorder[borderFrame]
    if not st then return end
    a = a or 1
    local sd = st.solid
    if sd and sd.on then
        sd.gradientRevision = nil
        sd.fill:SetVertexColor(r, g, b, a)
    end
    local gl = st.glow
    if gl and gl.on then
        if gl.gradientPainted then
            HideSquareGlow(gl)
            gl.bd:SetAlpha(0)
        end
        gl.gradientPainted = nil
        gl.cr = nil
        for i = 1, 4 do
            gl.corner[i]:SetVertexColor(r, g, b, a)
            gl.edge[i]:SetVertexColor(r, g, b, a)
        end
    end
end
EllesmereUI.RoundedBorderColor = OnBorderColor

function EllesmereUI.TrackRoundedBorderColor(st, border)
    if not hooked then
        hooked = true
        hooksecurefunc(EllesmereUI, "SetBorderStyleColor", OnBorderColor)
    end
    byBorder[border] = st
end

-- The scale-dependent half of a pass: the radius the shape allows, what the
-- border draws now (Solid strips, a glow backdrop, or nothing) and the body
-- mask's radius inside the strips.
-- A radius-r mask is 2r + 1 texels square, and the client shrinks a sliced
-- texture's corners on a region smaller than the texture: the radius stays
-- at most (short side - 1) / 2, so the region always holds its mask.
-- half: half the shape's short side (nil = unknown, no cap).
local function CapRadius(radius, half)
    if half and half >= 1 then
        local cap = max(1, floor(half - 0.5))
        if radius > cap then radius = cap end
    end
    return radius
end

-- The radius a RoundCorners pass draws for radius on a w x h shape (callers
-- that fit again on a resize compare it with the one they drew).
function EllesmereUI.RoundedRadiusCap(radius, w, h)
    return CapRadius(radius, min(w, h) / 2)
end

local function Fit(st)
    local border, rect = st.border, st.rect
    local half = HalfSide(rect)
    local radius = CapRadius(st.radius, half)
    -- A border frame that is the owner itself hides along with the body, so
    -- its own shown flag says nothing (a nameplate cast bar between casts).
    local cont = border and (border == st.owner or border:IsShown())
        and EllesmereUI.PP.GetBorders(border)
    local edge = cont and cont._top and cont:IsShown()
        and cont._top:IsShown() and cont._snapEdge or 0
    local inner = radius
    if edge > 0 then
        -- Strip width in shape units (the container may run its own scale).
        local cs, rs = cont:GetEffectiveScale(), rect:GetEffectiveScale()
        if rs > 0 then edge = edge * cs / rs end
        inner = max(1, floor(radius - edge + 0.5))
        -- The inner rect holds the hole's and the body's masks the same way:
        -- past it their corners shrink or overlap and square their ends off,
        -- so a thin bar's body would poke out past the ring.
        if half then
            local cap = floor(half - edge - 0.5)
            if cap >= 1 and inner > cap then inner = cap end
        end
        st.kEdge = edge   -- the strips' width, for a whole icon mask's shape (WholeShape)
        return radius, inner, cont, nil
    end
    st.kEdge = 0
    local bd = border and EllesmereUI._bdBorderData[border]
    local glow = st.glowStyle and bd and bd:IsShown() and bd or nil
    return radius, inner, nil, glow
end

local function Paint(st, radius, inner, cont, glow)
    -- What this pass drew with (EllesmereUI.RoundedResized compares).
    st.pR, st.pI, st.pC, st.pG = radius, inner, cont or false, glow or false
    if cont then SolidOn(st, cont, radius, inner) else SolidOff(st) end
    if glow then GlowOn(st, st.border, glow, radius) else GlowOff(st) end
end

-- The owner's options page pool dress (EllesmereUI_FramePool.lua; nil for a
-- frame the pool did not make).
local function PoolDress(owner)
    local gen = POOL.Gen
    return gen and gen(owner)
end
-- A state made for an earlier pool dress of its owner is over. The pool reset
-- the regions it holds (body mask, masked textures, glow pieces) and the new
-- dress may already use them in other roles, so none of them is touched: only
-- what lives outside the pool is undone (the Solid parts on the PP-kept border
-- container, a glow backdrop or bar clip the pool does not manage, the recolor
-- entry and the pixel-grid registration), then the state goes.
local function DropStale(owner, st)
    if not st or st.poolGen == PoolDress(owner) then return st end
    if st.on then
        SolidOff(st)
        local managed = POOL.Managed
        local gl = st.glow
        if gl and gl.on and gl.bd and not (managed and managed(gl.bd)) then RestoreSquareGlow(gl) end
        local clip = st.clip
        if clip and not (managed and managed(clip)) then clip:SetClipsChildren(true) end
        EllesmereUI.RegisterPxReapply(owner, nil)
    end
    if st.border and byBorder[st.border] == st then byBorder[st.border] = nil end
    state[owner] = nil
    return nil
end

-- The pixel grid moved: the strips and the glow edge took new sizes, the
-- body textures stay the same.
Refit = function(owner)
    local st = DropStale(owner, state[owner])
    if not (st and st.on) then return end
    local radius, inner, cont, glow = Fit(st)
    ReseatMask(st, inner, cont)
    Paint(st, radius, inner, cont, glow)
end

function EllesmereUI.RoundCorners(owner, radius, opts)
    if not owner then return end
    local st = DropStale(owner, state[owner])
    radius = min(floor(tonumber(radius) or 0), MAX_RADIUS)
    opts = opts or EMPTY
    local style = opts.style or "solid"
    if radius > 0 and not STYLE_OK[style] then radius = 0 end
    local corners = opts.corners and floor(tonumber(opts.corners) or ALL_CORNERS) % 16 or ALL_CORNERS
    if corners == 0 then radius = 0 end
    if radius <= 0 then
        if st and st.on then Clear(st) end
        return
    end
    if not st then
        st = { owner = owner, masked = {}, gen = 0, poolGen = PoolDress(owner) }
        state[owner] = st
    end
    st.radius, st.corners = radius, corners
    st.glowStyle = style == "glow" or style == "shadow"
    -- The corners whose caps the body hands its game icons (opts.iconCorners,
    -- default all): a change caps every icon again at this pass's walk.
    local give = opts.iconCorners and floor(tonumber(opts.iconCorners) or ALL_CORNERS) % 16 or ALL_CORNERS
    if st.iconCorners ~= give then
        st.iconCorners = give
        st.capDirty = true
    end
    local rect = opts.rect or owner
    if st.rect ~= rect then
        st.rect = rect
        st.kRadius = nil
    end
    local border = opts.border
    if st.border ~= border then
        if st.border then byBorder[st.border] = nil end
        st.border = border
        st.kRadius = nil
    end
    if border then EllesmereUI.TrackRoundedBorderColor(st, border) end
    local clip = opts.clip
    if st.clip ~= clip then
        if st.clip then st.clip:SetClipsChildren(true) end
        if clip then clip:SetClipsChildren(false) end
        st.clip = clip
    end
    local roots = opts.roots
    if not roots then
        roots = st.ownRoots
        if not roots then
            roots = { owner }
            st.ownRoots = roots
        end
    end
    local r, inner, cont, glow = Fit(st)
    MaskBody(st, roots, opts.textures or EMPTY, inner, cont, border, opts.keep)
    Paint(st, r, inner, cont, glow)
    if not st.on then
        st.on = true
        EllesmereUI.RegisterPxReapply(owner, Refit)
    end
end

-- EllesmereUI.RoundedAttach(owner, tex): tex, a texture under owner built
-- after the owner's pass or out of its roots' reach (the Unit Frames dispel
-- overlay on its aura slots), joins owner's body for good: seated now while
-- owner is rounded, and by every later pass. Call it once, at the texture's
-- creation; a texture that leaves the body is never attached.
function EllesmereUI.RoundedAttach(owner, tex)
    if not (owner and tex) then return end
    local set = attached[owner]
    if not set then
        set = setmetatable({}, { __mode = "k" })
        attached[owner] = set
    end
    if set[tex] then return end
    set[tex] = true
    local st = state[owner]
    if iconMark[tex] then
        -- A game icon takes the caps (the body's own walk records it too).
        if st and st.on and st.kRadius then
            local icons = st.icons
            if not icons then
                icons = setmetatable({}, { __mode = "k" })
                st.icons = icons
            end
            icons[tex] = st.gen
            CapIcon(st, tex)
        end
        return
    end
    if st and st.on and st.mask and not st.masked[tex] then
        if Loading(tex) or Loading(st.mask) then
            st.masked[tex] = st.gen
            WaitArt(tex, st.mask)
        elseif AddMask(tex, st.mask) then
            st.masked[tex] = st.gen
        else
            st.missed = true
        end
    end
end

-- A RoundCorners pass with only opts.corners changed: the body keeps its
-- textures, so the mask is reshaped in place (Refit) instead of walked again.
-- A body texture left without the mask needs the walk's retry: full pass.
function EllesmereUI.RoundedSetCorners(owner, corners)
    local st = owner and DropStale(owner, state[owner])
    if not (st and st.on) or st.missed then return false end
    corners = corners and floor(tonumber(corners) or ALL_CORNERS) % 16 or ALL_CORNERS
    if corners == 0 then return false end
    st.corners = corners
    if st.border then byBorder[st.border] = st end
    Refit(owner)
    return true
end

-- A rounded owner whose shape or ring changed size. Its masks and ring pieces
-- hang from their frames by points and follow on their own; only the caps
-- move them: the radius and inner radius the shape's short side allows
-- (Fit), and a Glow / Shadow ring's corner, held to half the glow's short
-- side, whose pieces also read that half while it is under the band
-- (GlowOn, GlowPieces). So it fits again, as a pixel-grid move does (no body
-- walk), only when one of those differs from the last pass. Returns true
-- when it fit again.
function EllesmereUI.RoundedResized(owner)
    local st = owner and DropStale(owner, state[owner])
    if not (st and st.on) then return false end
    local radius, inner, cont, glow = Fit(st)
    local moved = radius ~= st.pR or inner ~= st.pI or (cont or false) ~= st.pC or (glow or false) ~= st.pG
    if not moved and glow then
        local gl = st.glow
        local E = glow.backdropInfo and glow:GetEdgeSize()
        if not (gl and gl.on and E and E > 0) then
            moved = true
        else
            local half, was = HalfSide(glow), gl.half
            local S = E / 2 + radius
            if half and S > half then S = half end
            moved = S ~= gl.S or E ~= gl.E
                or ((half and half < E) and half or false) ~= ((was and was < E) and was or false)
        end
    end
    if moved then Refit(owner) end
    return moved
end

-------------------------------------------------------------------------------
--  Settings controls: art drawn in physical pixels
-------------------------------------------------------------------------------
-- EllesmereUI.MakePixelLayer(parent, fit) returns a layer object L whose
-- _frame is a frame over the parent (its level + 1, no mouse) that ignores
-- the parent's scale and runs at one unit per physical pixel, so art on it
-- lands texel to pixel at every Window Scale. fit(L, k), k = physical pixels
-- per parent unit, sizes that art: at L:Fit() (the caller's, once its art
-- exists), as the layer is shown, and after a Window Scale change while it
-- shows; it sets a piece again only when that piece moved. L.onShow(L), when
-- set, runs after the fit on every show. Frames and regions come from the
-- options page pool where the parent is pooled; a layer the pool dresses
-- again for another use drops out.
-- Art (media/rounded/pill-<h>.tga and circle-<d>.tga, 2..48 texels,
-- .tools/rounded-glow/make_pill_art.py): EllesmereUI.SetPillArt(tex, h), a
-- stadium h px tall with round ends of radius h / 2, sliced, so drawn on a
-- pixel layer at any width; EllesmereUI.SetCircleArt(tex, d), a circle d px
-- across, unsliced, so on any frame where the region is d px square. White:
-- the color is the texture's vertex color.
local WEAK_K = { __mode = "k" }
local layers = setmetatable({}, WEAK_K)   -- layer frame -> layer object
local PILL = Paths("pill-%d.tga")
local CIRCLE = Paths("circle-%d.tga")
local ART_MIN, ART_MAX = 2, 48

function EllesmereUI.SetPillArt(tex, h)
    if h < ART_MIN then h = ART_MIN elseif h > ART_MAX then h = ART_MAX end
    local m = floor(h / 2)
    tex:SetTexture(PILL[h])
    tex:SetTextureSliceMargins(m, 0, m, 0)
    tex:SetTextureSliceMode(STRETCHED)
end

function EllesmereUI.SetCircleArt(tex, d)
    if d < ART_MIN then d = ART_MIN elseif d > ART_MAX then d = ART_MAX end
    tex:SetTexture(CIRCLE[d])
end

-- The layer's edges on whole pixels: a parent centred on its row or header
-- can sit half a pixel off the grid, which spread a 1 px outline over two.
-- Each edge moves to its nearest pixel (offsets in layer units = pixels).
local function SeatLayer(L, layer, k)
    local p = L.parent
    local l, t, r, b = p:GetLeft(), p:GetTop(), p:GetRight(), p:GetBottom()
    if not (l and t and r and b) or issecretvalue(l) or issecretvalue(t)
        or issecretvalue(r) or issecretvalue(b) then return end
    l, t, r, b = l * k, t * k, r * k, b * k
    l, t, r, b = floor(l + 0.5) - l, floor(t + 0.5) - t, floor(r + 0.5) - r, floor(b + 0.5) - b
    if L.sl == l and L.st == t and L.sr == r and L.sb == b then return end
    L.sl, L.st, L.sr, L.sb = l, t, r, b
    layer:ClearAllPoints()
    layer:SetPoint("TOPLEFT", p, "TOPLEFT", l, t)
    layer:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", r, b)
end

local function FitLayer(L)
    local layer = L._frame
    if L.gen ~= PoolDress(layer) then
        layers[layer] = nil
        return
    end
    -- A parent under a restricted anchor (a game tooltip on some owners)
    -- raises on every layout read with no flag to ask first: skip the fit,
    -- the next show tries again.
    if not pcall(L.parent.GetLeft, L.parent) then return end
    local px = EllesmereUI.PP.perfect
    if L.px ~= px then
        L.px = px
        layer:SetScale(px)
    end
    local k = L.parent:GetEffectiveScale() / px
    if k > 0 then
        SeatLayer(L, layer, k)
        L.fit(L, k)
    end
end

local function LayerOnShow(self)
    local L = layers[self]
    if not L then return end
    FitLayer(L)
    if L.onShow and layers[self] then L.onShow(L) end
end

-- A layer made under a shown parent gets no OnShow, and its caller anchors
-- the parent only after the first fit, so the seat was taken from the wrong
-- spot until the next show. New layers re-fit once, together, a frame later.
local newLayers, newQueued = {}, false
local function FitNewLayers()
    newQueued = false
    for i = 1, #newLayers do
        local L = newLayers[i]
        newLayers[i] = nil
        if layers[L._frame] == L and L._frame:IsVisible() then FitLayer(L) end
    end
end

-- Seats them at once, for a page built and shown in one frame (Compare
-- Profiles' Hold to Peek). They stay queued: a seat that is right moves nothing.
function EllesmereUI.SeatNewLayers()
    for i = 1, #newLayers do
        local L = newLayers[i]
        if layers[L._frame] == L and L._frame:IsVisible() then FitLayer(L) end
    end
end

function EllesmereUI.MakePixelLayer(parent, fit)
    local layer = POOL.CreateFrame("Frame", nil, parent)
    layer:SetIgnoreParentScale(true)
    layer:SetAllPoints(parent)
    layer:SetFrameLevel(parent:GetFrameLevel() + 1)
    layer:EnableMouse(false)
    local L = { _frame = layer, parent = parent, fit = fit, gen = PoolDress(layer), Fit = FitLayer }
    layers[layer] = L
    layer:SetScript("OnShow", LayerOnShow)
    newLayers[#newLayers + 1] = L
    if not newQueued then
        newQueued = true
        C_Timer.After(0, FitNewLayers)
    end
    return L
end

-- A Window Scale change: the shown layers re-fit once the panel settles.
local function RefitLayers()
    for layer, L in pairs(layers) do
        if layer:IsVisible() then FitLayer(L) end
    end
end
if not EllesmereUI._onScaleChanged then EllesmereUI._onScaleChanged = {} end
EllesmereUI._onScaleChanged[#EllesmereUI._onScaleChanged + 1] = RefitLayers

-- EllesmereUI.MakeRoundedBorder(parent, r, g, b, a, body, radius, clip, width) is the
-- rounded form of EllesmereUI.MakeBorder for the settings controls, with the
-- same API (_frame, :SetColor). The outline is a rounded fill with its inverse
-- cut out 1 px in, on a pixel layer, so its edge stays exactly 1 px and its
-- corners stay crisp at every Window Scale. radius (default 4) is in the
-- parent's units and is drawn in whole pixels. body (optional): the parent's
-- background texture, masked to the same shape in the parent's units (it
-- keeps the mask through SetColorTexture). clip (dropdown lists): on every
-- show, the textures in the scroll content of the parent's scroll frames take
-- a mask of the shape 1 unit in, so a row scrolled to an edge keeps the
-- corners round (once the mask's art and the texture's own have loaded:
-- ClipWhenLoaded). Only scroll content, which sits inside the list by
-- construction: a list's other children may lie outside it (a side submenu),
-- where the mask would hide them.
-- width (default 1): the edge in whole pixels, for a heavier ring (a pulse);
-- the radius keeps room for it; o:SetWidth(w) changes it later.
local OUTLINE_RADIUS = 4

-- Defined with the wait below: tex takes the hole m once m's art has loaded
-- and stays hidden until then.
local HoleWhenLoaded

local function OutlineSetColor(self, r, g, b, a)
    self._fill:SetVertexColor(r, g, b, a or 1)
end

-- o:SetCover(r, g, b): an opaque fill in the color the control sits on,
-- under the outline, over its band and the corners outside it. A control of
-- stacked layers drawn square below it then reads rounded with its edge
-- blended once, where masks on each layer let the lower ones show through.
local function OutlineSetCover(self, r, g, b)
    local cover = self.cover
    if not cover then
        cover = self._frame:CreateTexture(nil, "BORDER", nil, 6)
        cover:SetAllPoints(self._frame)
        self.cover = cover
        if self.r then HoleWhenLoaded(cover, self.hole) end
    end
    cover:SetColorTexture(r, g, b, 1)
end

-- The radius in whole pixels from the parent's scale (at most what the height
-- holds) and the body's radius in the parent's units.
local function FitOutline(o, k)
    local parent = o.parent
    local half = HalfSide(parent)
    local r = floor(o.radius * k + 0.5)
    if half then
        local cap = floor(half * k - 0.5)
        if r > cap then r = cap end
    end
    local w = o.width
    if r > MAX_RADIUS then r = MAX_RADIUS elseif r < w + 1 then r = w + 1 end
    if o.r ~= r then
        -- The hole is reshaped detached (a mask carries its texture before
        -- it is added).
        local fill, hole, cover = o._fill, o.hole, o.cover
        if o.r then
            RemoveMask(fill, hole)
            if cover then RemoveMask(cover, hole) end
        end
        o.r = r
        SetRounded(fill, r, ALL_CORNERS)
        local inner = r - w
        hole:SetTexture(ROUNDED_INV[inner * 16 + ALL_CORNERS], "CLAMPTOWHITE", "CLAMPTOWHITE")
        hole:SetTextureSliceMargins(inner, inner, inner, inner)
        hole:SetTextureSliceMode(STRETCHED)
        -- Hidden while the hole's art loads: uncut, they would draw a box.
        HoleWhenLoaded(fill, hole)
        if cover then HoleWhenLoaded(cover, hole) end
    end
    local bm = o.bodyMask
    if bm then
        local br = o.radius
        -- A wide edge raised the outline's radius (w + 1): the body takes it
        -- in the parent's units, so no body corner pokes past the ring.
        if w > 1 and r > floor(o.radius * k + 0.5) then
            local need = floor(r / k + 0.5)
            if need > br then br = need end
            if br > MAX_RADIUS then br = MAX_RADIUS end
        end
        if half then
            local cap = floor(half - 0.5)
            if br > cap then br = cap end
        end
        if br < 1 then br = 1 end
        if o.br ~= br then
            if o.br then RemoveMask(o.body, bm) end
            o.br = br
            SetRounded(bm, br, ALL_CORNERS, "CLAMPTOBLACKADDITIVE")
            if not o.off then o:MaskBody() end
        end
    end
end

-- The clip walk (walks never nest): every texture in the scroll content of
-- the parent's own scroll frames takes the inner mask once per pool dress
-- (the pool's reset takes it off a texture it hands out again). Edit boxes
-- are skipped (the engine makes some of their regions). A texture whose own
-- art is still loading (a spell icon the session has not shown yet) goes
-- without the mask, losing one an earlier show gave it, and waits in
-- artWaiting (texture -> its list) for the art: see the wait below.
local cMask, cSet, cOwner
local artWaiting
local ClipFrame
-- A row texture of a clipped list that sits clear of the list's rounded
-- corners (a spell, item or spec icon) never takes its clip mask: a masked icon
-- whose art changes or loads late draws blank until something redraws it
-- (website bug #514). The mark is a field on our own texture, cleared by the
-- options pool's reset, so a row marks its icon at every dress. Returns tex.
function EllesmereUI.SkipListClip(tex)
    if tex then tex._noListClip = true end
    return tex
end
local function ClipRegions(...)
    for i = 1, select("#", ...) do
        local reg = select(i, ...)
        -- _noListClip: an inset texture the corners never reach (a row's spell icon).
        if reg:GetObjectType() == "Texture" and not reg._noListClip then
            local g = PoolDress(reg) or 0
            if reg.IsObjectLoaded and not reg:IsObjectLoaded() then
                if cSet[reg] == g then
                    RemoveMask(reg, cMask)
                    cSet[reg] = nil
                end
                if not artWaiting then artWaiting = setmetatable({}, WEAK_K) end
                artWaiting[reg] = cOwner
            elseif cSet[reg] ~= g and AddMask(reg, cMask) then
                cSet[reg] = g
            end
        end
    end
end
local function ClipChildren(...)
    for i = 1, select("#", ...) do ClipFrame((select(i, ...))) end
end
ClipFrame = function(f)
    if f:GetObjectType() == "EditBox" then return end
    ClipRegions(f:GetRegions())
    ClipChildren(f:GetChildren())
end
local function ClipScrolls(...)
    for i = 1, select("#", ...) do
        local f = select(i, ...)
        if f:GetObjectType() == "ScrollFrame" then
            local content = f:GetScrollChild()
            if content then ClipFrame(content) end
        end
    end
end
local StartWait
local function ClipContent(o)
    cMask, cSet, cOwner = o.innerMask, o.clipped, o
    ClipScrolls(o.parent:GetChildren())
    cMask, cSet, cOwner = nil, nil, nil
    if artWaiting and next(artWaiting) then StartWait() end
end

-- The client loads texture files in the background, and a rounded mask's art
-- is first read when a session's first control of that shape shows. A texture
-- that takes a mask before the mask's art has loaded draws nothing, and nothing
-- redraws it when the art arrives: a list's checkboxes and icons stayed blank on
-- that first open until the pointer crossed them. So a list's clip walk, and a
-- card's clip and accent, wait for the art, as Blizzard's map waits for its
-- tiles: a frame of ours, shown only while something waits, finishes each once
-- its mask has loaded. Until then a texture draws unmasked (square corners).
-- The same holds for a masked texture's OWN art: a list of spell icons the
-- session had not shown yet drew most of them blank, or as a small stale
-- image, until the pointer crossed their rows. So the walk leaves a texture
-- whose art is still loading without the mask (it then draws as any texture
-- does once its art arrives), and the same frame gives it the mask once the
-- art is in, while its list is still open; a list closed meanwhile drops
-- its waits, and its next show walks it again.
local clipWait, clipWaiting, maskWaiting
local function ClipWaitTick(self)
    for o in pairs(clipWaiting) do
        if o.innerMask:IsObjectLoaded() then
            clipWaiting[o] = nil
            -- Still this layer's outline and on screen: a list closed
            -- meanwhile is walked by its next show.
            local layer = o._frame
            if layers[layer] == o and layer:IsVisible() then ClipContent(o) end
        end
    end
    for tex, w in pairs(maskWaiting) do
        if w.m:IsObjectLoaded() then
            maskWaiting[tex] = nil
            -- Not a texture the options page pool handed to another build since.
            if PoolDress(tex) == w.gen then
                AddMask(tex, w.m)
                if w.hide then tex:Show() end
            end
        end
    end
    for tex, o in pairs(artWaiting) do
        local layer = o._frame
        if layers[layer] ~= o or not layer:IsVisible() then
            artWaiting[tex] = nil
        elseif tex:IsObjectLoaded() then
            artWaiting[tex] = nil
            local g = PoolDress(tex) or 0
            if o.clipped[tex] ~= g and AddMask(tex, o.innerMask) then o.clipped[tex] = g end
        end
    end
    if not next(clipWaiting) and not next(maskWaiting) and not next(artWaiting) then self:Hide() end
end
function StartWait()
    if not clipWait then
        clipWaiting, maskWaiting = setmetatable({}, WEAK_K), setmetatable({}, WEAK_K)
        if not artWaiting then artWaiting = setmetatable({}, WEAK_K) end
        clipWait = CreateFrame("Frame")
        clipWait:Hide()
        clipWait:SetScript("OnUpdate", ClipWaitTick)
    end
    clipWait:Show()
end
local function ClipWhenLoaded(o)
    local m = o.innerMask
    if not m.IsObjectLoaded or m:IsObjectLoaded() then return ClipContent(o) end
    StartWait()
    clipWaiting[o] = true
end
-- tex takes m now if its art has loaded, else once it has.
local function MaskWhenLoaded(tex, m)
    if not m.IsObjectLoaded or m:IsObjectLoaded() then return AddMask(tex, m) end
    StartWait()
    local w = maskWaiting[tex]
    if w then w.m, w.gen = m, PoolDress(tex) else maskWaiting[tex] = { m = m, gen = PoolDress(tex) } end
end

-- An outline's fill or cover and its hole: uncut it would draw a whole box,
-- so it hides while the hole's art loads (Hide, as a texture's SetAlpha
-- writes its vertex color's alpha) and the wait shows it with the mask.
function HoleWhenLoaded(tex, m)
    if maskWaiting then maskWaiting[tex] = nil end
    MaskWhenLoaded(tex, m)
    local w = maskWaiting and maskWaiting[tex]
    if w then w.hide = true end
    tex:SetShown(not w)
end

-- The body takes its mask (a wait for an earlier shape is dropped).
local function OutlineMaskBody(self)
    local body = self.body
    if maskWaiting then maskWaiting[body] = nil end
    MaskWhenLoaded(body, self.bodyMask)
end

-- o:SetShown(on): off hides the outline and takes its mask off the body
-- (square again, a setting turned off live); on brings both back.
local function OutlineSetShown(self, on)
    self._frame:SetShown(on)
    local off = not on or nil
    if self.off == off then return end
    self.off = off
    local bm, body = self.bodyMask, self.body
    if not (bm and self.br) then return end
    if on then
        self:MaskBody()
    else
        if maskWaiting then maskWaiting[body] = nil end
        RemoveMask(body, bm)
    end
end

-- o:SetWidth(w): a new edge width in whole pixels on the same outline. The
-- hole comes off, moves w px in and is reshaped by the next fit (radius at
-- least w + 1, so w stays below EllesmereUI.ROUNDED_MAX_RADIUS).
local function OutlineSetWidth(self, w)
    if self.width == w then return end
    self.width = w
    local layer, hole = self._frame, self.hole
    if self.r then
        -- Uncut until the fit adds the hole back (HoleWhenLoaded shows them).
        RemoveMask(self._fill, hole)
        self._fill:Hide()
        if self.cover then
            RemoveMask(self.cover, hole)
            self.cover:Hide()
        end
        self.r = nil
    end
    hole:ClearAllPoints()
    hole:SetPoint("TOPLEFT", layer, "TOPLEFT", w, -w)
    hole:SetPoint("BOTTOMRIGHT", layer, "BOTTOMRIGHT", -w, w)
    self:Fit()
end

-- The outline's inner shape in the parent's units, made once: 1 unit in
-- with a radius 1 unit smaller, the same arc centres, so what it masks
-- follows the outline's corners as its sides do.
local function InnerMask(o)
    local im = o.innerMask
    if not im then
        local p = o.parent
        im = p:CreateMaskTexture()
        im:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -1)
        im:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -1, 1)
        SetRounded(im, max(1, o.radius - 1), ALL_CORNERS, "CLAMPTOBLACKADDITIVE")
        o.innerMask = im
    end
    return im
end

function EllesmereUI.MakeRoundedBorder(parent, r, g, b, a, body, radius, clip, width)
    local o = EllesmereUI.MakePixelLayer(parent, FitOutline)
    local layer = o._frame
    local fill = layer:CreateTexture(nil, "BORDER", nil, 7)
    fill:SetAllPoints(layer)
    fill:SetVertexColor(r or 0, g or 0, b or 0, a or 1)
    -- One unit is one pixel on the layer: width px in from every edge.
    local w = width or 1
    o.width = w
    local hole = layer:CreateMaskTexture()
    hole:SetPoint("TOPLEFT", layer, "TOPLEFT", w, -w)
    hole:SetPoint("BOTTOMRIGHT", layer, "BOTTOMRIGHT", -w, w)
    o._fill, o.hole, o.SetColor, o.SetCover = fill, hole, OutlineSetColor, OutlineSetCover
    o.SetShown, o.MaskBody, o.SetWidth = OutlineSetShown, OutlineMaskBody, OutlineSetWidth
    o.radius = radius or OUTLINE_RADIUS
    if body then
        local bm = parent:CreateMaskTexture()
        bm:SetAllPoints(parent)
        o.body, o.bodyMask = body, bm
    end
    if clip then
        InnerMask(o)
        o.clipped, o.onShow = setmetatable({}, WEAK_K), ClipWhenLoaded
    end
    o:Fit()
    return o
end

-- EllesmereUI.RoundBody(parent, body, radius): a background with no outline
-- (a search field, an input with no border) rounded: body takes a mask of a
-- rounded rect over its own rect, radius (default 4) in the parent's units,
-- at most what the body's short side holds (a body not laid out yet reads
-- 1 x 1 and takes the radius as given). The mask is the parent's, so body
-- is the parent's texture or a descendant's; it keeps the mask through
-- SetColorTexture. Returns the mask.
function EllesmereUI.RoundBody(parent, body, radius)
    radius = radius or OUTLINE_RADIUS
    local half = HalfSide(body)
    if half and half > 1 then
        local cap = floor(half - 0.5)
        if radius > cap then radius = cap end
    end
    if radius < 1 then return end
    local m = parent:CreateMaskTexture()
    m:SetAllPoints(body)
    SetRounded(m, radius, ALL_CORNERS, "CLAMPTOBLACKADDITIVE")
    AddMask(body, m)
    return m
end

-- EllesmereUI.MakeRoundedCard(parent, brdA, bgA, accentH, r, g, b): the
-- settings card. A fill (default 0.077, 0.068, 0.058 at bgA 0.5) under a
-- rounded 1 px white outline at brdA (0.12). accentH: a top accent edge on
-- the outline's pixel layer under its inner shape (sharp, ends follow the
-- corners); the caller colors it. Returns the outline with o.bg, o.accent
-- and o:Clip(tex), masking a texture of parent or a descendant to the
-- inside of the outline (a side strip, a hover fill).
local CARD_R, CARD_G, CARD_B = 0.077, 0.068, 0.058

local function FitCard(o, k)
    FitOutline(o, k)
    local accent, am = o.accent, o.accentMask
    if o.r and o.ar ~= o.r then
        if o.ar then RemoveMask(accent, am) end
        o.ar = o.r
        SetRounded(am, o.r - 1, ALL_CORNERS, "CLAMPTOBLACKADDITIVE")
        MaskWhenLoaded(accent, am)
    end
    local h = floor(o.accentH * k + 0.5)
    accent:SetHeight(h < 1 and 1 or h)
end

local function CardClip(o, tex)
    MaskWhenLoaded(tex, InnerMask(o))
end

function EllesmereUI.MakeRoundedCard(parent, brdA, bgA, accentH, r, g, b)
    local bg = parent:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(r or CARD_R, g or CARD_G, b or CARD_B, bgA or 0.5)
    local o = EllesmereUI.MakeRoundedBorder(parent, 1, 1, 1, brdA or 0.12, bg)
    o.bg, o.Clip = bg, CardClip
    if accentH then
        -- One unit is one pixel on the layer, as the outline's hole.
        local layer = o._frame
        local accent = layer:CreateTexture(nil, "BORDER", nil, 6)
        accent:SetPoint("TOPLEFT", layer, "TOPLEFT", 1, -1)
        accent:SetPoint("TOPRIGHT", layer, "TOPRIGHT", -1, -1)
        local am = layer:CreateMaskTexture()
        am:SetPoint("TOPLEFT", layer, "TOPLEFT", 1, -1)
        am:SetPoint("BOTTOMRIGHT", layer, "BOTTOMRIGHT", -1, 1)
        o.accent, o.accentMask, o.accentH, o.fit = accent, am, accentH, FitCard
        o:Fit()
    end
    return o
end
