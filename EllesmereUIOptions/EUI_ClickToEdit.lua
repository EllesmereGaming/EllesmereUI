if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_ClickToEdit.lua
--  Click to Edit Anything, the engine (the resident entry points are in the
--  parent's EllesmereUI_ClickToEdit.lua). A mode of its own: every element EUI
--  shows can be hovered (an accent outline and a name tag follow the cursor)
--  and clicked, which opens its settings (owner 2026-11-28: click to open
--  settings, nothing else; Alt + click steps to what lies beneath). Entering
--  closes the options panel; a click opens it again at the item's settings,
--  where the player left it (never moved), and it stays usable while the mode
--  is on. The mouse reaches everything else as always: the only frame of the
--  mode that takes clicks
--  is a box over the hovered item, right above it in the draw order, so the
--  world, the panel and any window over an element keep their own clicks.
--
--  Elements: every Unlock Mode element (its getFrame and label) and the
--  elements the parts files register. An element's settings link is the
--  first of: the parts files' links entry for its exact key, the longest
--  links prefix it starts with, EllesmereUI._ELEMENT_SETTINGS_MAP (with the
--  Unlock Mode cog menu's prefix fallbacks CDM_, TBB_ / TBBG_ and EDM_Win),
--  a registered element's own nav. Parts: the named parts the parts files
--  register (ClickToEdit_Parts/*.lua), each a region, or a piece of a region
--  (span: a name inside a chat line). Nothing is offered that a click could
--  not take somewhere specific: an element or a part counts only while its
--  settings link names a page and a section or row (owner 2026-11-27), a
--  text part only while it shows text, and nothing is ever offered by its
--  region alone (no automatic parts; the region walk is left for /euiedit
--  audit, the coverage check).
--
--  Cost: nothing here runs before the mode is first entered (the parts files
--  only hand their tables to Register). While on, the driver's OnUpdate
--  compares the cursor and tests only when it moved; measured rects are kept
--  for 0.1 s while the cursor keeps moving, draw orders for 2 s, and nothing
--  is allocated per test but the game's mouse focus list, read only while an
--  item is under the cursor and the box is not. Leaving hides every frame,
--  clears the OnUpdate and unregisters every event. Reads only: no frame of
--  another owner is written, moved, shown or hidden, and no setting is
--  written; rects, alphas and texts that read secret are skipped.
-------------------------------------------------------------------------------
local EUI = EllesmereUI
if EUI.ClickToEdit then return end

local CTE = {}
EUI.ClickToEdit = CTE

local L = EUI.L
local IsSecret = EUI.IsSecret
local pcall, type, pairs, rawget, tostring, select = pcall, type, pairs, rawget, tostring, select
local floor = math.floor
local sort, format = table.sort, string.format

-- The key binding labels, translated now that the catalog is in.
_G.BINDING_NAME_EUI_TOGGLE_UNLOCKMODE = L("Unlock Mode")
_G.BINDING_NAME_EUI_TOGGLE_CLICKTOEDIT = L("Click to Edit Anything")

local K = {
    OWNER = "ClickToEdit",
    TTL = 0.1,         -- seconds a measured rect is reused while the cursor moves
    AUTO_CAP = 150,    -- regions the audit's walk keeps per element frame
    DEPTH = 8,         -- frame levels the audit's and the draw order's walks go down
    Z_CAP = 300,       -- frames the draw order's walk reads per element frame
    OWN_UP = 16,       -- parents walked up to place the mouse focus in an item's tree
    FRAMES_CAP = 80,   -- frames read per registered element
    LEVEL = 4000,      -- the mode's frame levels (the tag at HIGH; the screen frame and banner at FULLSCREEN)
    FADE_IN = 0.35,    -- seconds the screen frame and the card take to fade up (the windows' pace)
    -- The screen frame while the mode is on, the override glow's recipe
    -- (owner 2026-11-29): a thin line of this color round the whole screen, a
    -- soft glow from it inward (a short bright fade over a long faint one,
    -- each from GLOW_*_A at the edge to nothing GLOW_*_W units in) and the
    -- color over the whole screen at SCREEN_TINT (#0cd29d, fixed: not the
    -- accent). Still: nothing in it moves.
    SCREEN_R = 12 / 255, SCREEN_G = 210 / 255, SCREEN_B = 157 / 255,
    SCREEN_TINT = 0.04,
    SCREEN_EDGE = 2,   -- the line's thickness in pixels
    GLOW_NEAR_W = 10, GLOW_NEAR_A = 0.22,
    GLOW_FAR_W = 48, GLOW_FAR_A = 0.08,
    -- The banner card, in the options panel's units (owner 2026-11-29, the
    -- title and status chip card): the inset on every side, the room between
    -- the title and its chip, the title and the hint, the two hint lines, and
    -- the text and Exit; the chip's height, inner inset and dot; Exit's size;
    -- the default spot below the screen's top (clear of a top data bar).
    CARD_PAD = 20, CARD_CHIP_GAP = 10, CARD_HINT_GAP = 6, CARD_LINE_GAP = 3, CARD_GAP = 32,
    CARD_CHIP_H = 18, CARD_CHIP_PAD = 8, CARD_DOT = 6,
    CARD_BTN_W = 84, CARD_BTN_H = 30, CARD_TOP = -64,
    CIRCLE_MASK = "Interface\\AddOns\\EllesmereUI\\media\\portraits\\circle_mask.tga",
}

-- Unlock Mode elements that are never offered: placeholders that stand for
-- something only the game shows (owner 2026-11-27: the Battle.net toast).
local SKIP_KEYS = { ECHAT_BNToast = true }

local WEAK = { __mode = "k" }

-- What the parts files registered (Register, at their load): the elements,
-- the parts by the element key they name, those whose element is a test, and
-- the element links (by exact key, and by key prefix).
local REG = { elements = {}, byKey = {}, fnParts = {}, linkKey = {}, linkPrefix = {}, layers = {}, focus = {}, gen = 0 }

-- Session state. Records are tables of ours; nothing is written on a frame.
local S = {
    built = false, active = false, dirty = true,
    recs = {},                          -- Unlock key -> element record
    list = {},                          -- the Unlock Mode element records collected
    all = {},                           -- every element record of one test (reused)
    stack = {},                         -- items under the cursor, smallest first (reused)
    under = {},                         -- the element records under the cursor in one test (reused)
    rects = setmetatable({}, WEAK),     -- object -> measured rect
    auto = setmetatable({}, WEAK),      -- element frame -> its regions (the audit's walk)
    frameSet = setmetatable({}, WEAK),  -- element frame -> its record
    own = setmetatable({}, WEAK),       -- the engine's own frames
    gen = 0,                            -- named parts resolve again when it moves
    ep = 0,                             -- rects are measured again when it moves
    cycle = 0,
    gatherN = 0,                        -- gathers so far: function links resolve again per gather
}
local F = {}   -- the frames, built once at the first entry
local M        -- Relaxed Animations (EllesmereUI_Motion.lua), nil while off

-------------------------------------------------------------------------------
--  Registry (the parts files' contract: see the "api" notes of the engine)
-------------------------------------------------------------------------------
local function AddKeyed(key, entry)
    local t = type(key)
    if t ~= "string" and t ~= "number" then return end
    local list = REG.byKey[key]
    if not list then
        list = {}
        REG.byKey[key] = list
    end
    if list[#list] ~= entry then list[#list + 1] = entry end
end

function CTE.Register(folder, def)
    if type(folder) ~= "string" or type(def) ~= "table" then return end
    local els = def.elements
    if type(els) == "table" then
        for i = 1, #els do
            local el = els[i]
            if type(el) == "table" and el.id ~= nil and type(el.frames) == "function" then
                REG.elements[#REG.elements + 1] = { folder = folder, el = el }
            end
        end
    end
    local parts = def.parts
    if type(parts) == "table" then
        for i = 1, #parts do
            local p = parts[i]
            if type(p) == "table" and type(p.find) == "function" and p.element ~= nil then
                local entry = { folder = folder, p = p }
                local el = p.element
                if type(el) == "function" then
                    REG.fnParts[#REG.fnParts + 1] = entry
                elseif type(el) == "table" then
                    for j = 1, #el do AddKeyed(el[j], entry) end
                else
                    AddKeyed(el, entry)
                end
            end
        end
    end
    -- links: an element's own settings link, by its exact key or by a key
    -- prefix (a later Register replaces an exact key's entry); holder = true
    -- marks a frame that only holds parts (a container whose box is more
    -- than it draws: never an item itself, its parts offered as usual).
    local links = def.links
    if type(links) == "table" then
        for i = 1, #links do
            local l = links[i]
            local nav = type(l) == "table" and l.nav
            if type(nav) == "table" or type(nav) == "function" then
                local k, pre = l.key, l.prefix
                if type(k) == "string" or type(k) == "number" then
                    REG.linkKey[k] = { folder = folder, nav = nav, holder = l.holder == true }
                elseif type(pre) == "string" and pre ~= "" then
                    REG.linkPrefix[#REG.linkPrefix + 1] = { folder = folder, nav = nav, prefix = pre, holder = l.holder == true }
                end
            end
        end
    end
    -- layers: a frame an element draws outside its own tree (a layer of its
    -- own under UIParent: a secure overlay, item buttons), by element key; a
    -- frame of its tree that takes the mouse is the element's (FocusCovers).
    local layers = def.layers
    if type(layers) == "table" then
        for i = 1, #layers do
            local l = layers[i]
            local k = type(l) == "table" and l.element
            if (type(k) == "string" or type(k) == "number") and type(l.frame) == "function" then
                local list = REG.layers[k]
                if not list then
                    list = {}
                    REG.layers[k] = list
                end
                list[#list + 1] = l.frame
            end
        end
    end
    -- focus: icons the game draws whose rect reads secret (aura container
    -- buttons), found from the mouse focus instead of a rect. Each entry's
    -- match(container) answers for a frame up to two parents above the focus:
    -- nil, or { label = the element's name, part = the icon's name, nav = a
    -- nav source }. Only an answer with a specific link is offered; its box
    -- hangs from the focused button itself (nothing measured).
    local focus = def.focus
    if type(focus) == "table" then
        for i = 1, #focus do
            local f = focus[i]
            if type(f) == "table" and type(f.match) == "function" then
                REG.focus[#REG.focus + 1] = { folder = folder, match = f.match }
            end
        end
    end
    REG.gen = REG.gen + 1
end

-------------------------------------------------------------------------------
--  Measuring (read only; every widget call through pcall)
-------------------------------------------------------------------------------
local function ScaleRaw(obj)
    if obj.GetEffectiveScale then return obj:GetEffectiveScale() end
    return obj:GetParent():GetEffectiveScale()
end

-- The screen rect (cursor units) of a drawn object, and its text when asked:
-- nil while it is hidden, at alpha 0, sizeless, or reads secret. A drawn
-- object whose rect reads secret also answers true as its sixth value: a
-- font string that has held a secret text (a health percent) reads secret on
-- every rect and anchor call from then on.
-- efr: the frame of an element that says a secret alpha on it is a fade that
-- never reaches 0 (an element's secretAlpha: Raid & Party Frames' range fade,
-- which the game keeps secret for units whose identity it withholds, such as
-- follower dungeon and story raid NPCs). Under a secret alpha the object then
-- counts as drawn while every frame from it up to efr shows its own alpha
-- plainly above 0 (efr's own, the fade, excepted) and so does everything
-- above efr; otherwise a secret alpha is not drawn.
local function FadedButDrawn(obj, efr)
    local n = obj
    for _ = 1, 20 do
        if n == efr then
            local p = n:GetParent()
            if not p then return true end
            local pa = p:GetEffectiveAlpha()
            return not IsSecret(pa) and pa ~= nil and pa > 0
        end
        local own = n:GetAlpha()
        if IsSecret(own) or own == nil or own <= 0 then return false end
        n = n:GetParent()
        if not n then return false end
    end
    return false
end
local function ScreenRect(obj, wantText, efr)
    local vis = obj:IsVisible()
    if IsSecret(vis) or not vis then return nil end
    local a
    if obj.GetEffectiveAlpha then
        a = obj:GetEffectiveAlpha()
    else
        a = obj:GetAlpha()
        if IsSecret(a) or a == nil or a <= 0 then return nil end
        local p = obj:GetParent()
        a = p and p:GetEffectiveAlpha() or a
    end
    if IsSecret(a) then
        if not (efr and FadedButDrawn(obj, efr)) then return nil end
        a = 1
    end
    if a == nil or a <= 0 then return nil end
    local l, b, w, h = obj:GetRect()
    if IsSecret(l) or IsSecret(b) or IsSecret(w) or IsSecret(h) then return nil, nil, nil, nil, nil, true end
    if l == nil then return nil end
    if w <= 0 or h <= 0 then return nil end
    local s = ScaleRaw(obj)
    if IsSecret(s) or s == nil or s <= 0 then return nil end
    -- wantText true: a readable text to name the region by; "shown": only that
    -- the text shows something (an empty one, or a keybind text's range dot
    -- alone, draws nothing; a secret one is taken as shown).
    local txt
    if wantText then
        txt = obj:GetText()
        if IsSecret(txt) then
            if wantText ~= "shown" then return nil end
            txt = nil
        elseif type(txt) ~= "string" or txt == "" or txt == rawget(_G, "RANGE_INDICATOR") then
            return nil
        end
    end
    return l * s, b * s, w * s, h * s, txt
end

-- The object's rect entry, measured again once it is older than K.TTL or a
-- write moved the epoch. e.ok false = not drawn now; e.sec = drawn, but its
-- rect reads secret. An object whose measuring raised (a region of a
-- restricted tree, such as a nameplate's) raises every time: it is marked
-- dead and never measured again.
local function RectOf(obj, now, wantText, alphaOk)
    local e = S.rects[obj]
    if e then
        if e.dead or (e.ep == S.ep and now - e.at < K.TTL and e.aok == alphaOk) then return e end
    else
        e = {}
        S.rects[obj] = e
    end
    e.ep, e.at, e.aok = S.ep, now, alphaOk
    local ok, l, b, w, h, txt, sec = pcall(ScreenRect, obj, wantText, alphaOk)
    if ok and l then
        e.ok, e.l, e.b, e.r, e.t, e.area, e.txt, e.sec = true, l, b, l + w, b + h, w * h, txt, nil
    else
        e.ok, e.txt, e.sec = false, nil, (ok and sec == true) or nil
        if not ok then e.dead = true end
    end
    return e
end

local function ScaleOf(obj)
    local ok, s = pcall(ScaleRaw, obj)
    if ok and type(s) == "number" and not IsSecret(s) and s > 0 then return s end
    return UIParent:GetEffectiveScale()
end

-- An item's rect entry: a text part counts only while it shows text; a
-- piece of a region (a part with span) is the piece its latest span call
-- answered (SpanRect).
-- The frame whose secret alpha is a fade (ScreenRect's efr), for an element
-- and for every region measured as one of its parts: nil unless the element
-- declares secretAlpha.
local function SelfAlpha(rec)
    return rec and rec.alphaFrame or nil
end
local PartAlpha = SelfAlpha

local function ItemRect(item, now)
    if item.kind == "element" then return RectOf(item.frame, now, nil, SelfAlpha(item)) end
    if item.sp then return item.sp end
    return RectOf(item.region, now, item.isText and "shown" or nil, PartAlpha(item.elem, item.region))
end

-- A part that is a piece of its region (a name inside a chat line, one tab
-- of a strip): its span(region, ctx, x, y) answers the piece's rect in the
-- region's own units (those of region:GetRect()), x / y being the cursor in
-- the same units (nil: any piece, for Show and Audit), or nil when the
-- cursor is on no piece of it. Asked only while the cursor is inside the
-- region's measured rect (or the region's rect reads secret: PartUnder), once
-- per hover test. The answer, in cursor units,
-- is pr.sp (one table per part record, reused): ok false = not drawn there.
local function SpanCall(span, region, ctx, x, y)
    return span(region, ctx, x, y)
end
local function SpanRect(pr, x, y)
    local sp = pr.sp
    sp.ok = false
    local s = ScaleOf(pr.region)
    local ok, l, b, w, h = pcall(SpanCall, pr.span, pr.region, pr.elem.ctx, x and x / s, y and y / s)
    if not ok or type(l) ~= "number" or type(b) ~= "number" or type(w) ~= "number" or type(h) ~= "number" then
        return sp
    end
    if IsSecret(l) or IsSecret(b) or IsSecret(w) or IsSecret(h) or w <= 0 or h <= 0 then return sp end
    sp.l, sp.b, sp.r, sp.t = l * s, b * s, (l + w) * s, (b + h) * s
    sp.area = w * h * s * s
    if x and not (x >= sp.l and x <= sp.r and y >= sp.b and y <= sp.t) then return sp end
    sp.ok = true
    return sp
end

-- A ready span for a FontString part whose region is wider or taller than
-- its text (a label anchored edge to edge): the text's own rect, placed by
-- its justification; the whole region when a size reads secret. Nil while
-- it shows no text.
local function TextExtent(fs)
    local txt = fs:GetText()
    if not IsSecret(txt) and (type(txt) ~= "string" or txt == "" or txt == rawget(_G, "RANGE_INDICATOR")) then return nil end
    local l, b, w, h = fs:GetRect()
    if l == nil or IsSecret(l) or IsSecret(b) or IsSecret(w) or IsSecret(h) then return nil end
    local sw, sh = fs:GetStringWidth(), fs:GetStringHeight()
    if IsSecret(sw) or IsSecret(sh) or type(sw) ~= "number" or type(sh) ~= "number" then return l, b, w, h end
    if sw > 0 and sw < w then
        local jh = fs:GetJustifyH()
        if jh == "CENTER" then l = l + (w - sw) / 2 elseif jh == "RIGHT" then l = l + w - sw end
        w = sw
    end
    if sh > 0 and sh < h then
        local jv = fs:GetJustifyV()
        if jv == "TOP" then b = b + h - sh elseif jv ~= "BOTTOM" then b = b + (h - sh) / 2 end
        h = sh
    end
    return l, b, w, h
end
function CTE.TextExtent(region)
    return TextExtent(region)
end

-------------------------------------------------------------------------------
--  Settings links
-------------------------------------------------------------------------------
-- Dynamic Unlock keys and the shared map entry they resolve to (the cog
-- menu's Element Options fallbacks).
local PREFIX_KEYS = {
    { "CDM_", "CDM_" }, { "TBBG_", "TBB_" }, { "TBB_", "TBB_" }, { "EDM_Win", "EDM_Win" },
}
local function KeyPrefix(key)
    if type(key) ~= "string" then return nil end
    for i = 1, #PREFIX_KEYS do
        local p = PREFIX_KEYS[i][1]
        if key:find(p, 1, true) == 1 then return p, PREFIX_KEYS[i][2], key:sub(#p + 1) end
    end
    return nil
end

local function MapNav(key)
    local map = EUI._ELEMENT_SETTINGS_MAP
    if type(map) ~= "table" then return nil end
    local m = map[key]
    if not m then
        local _, shared = KeyPrefix(key)
        m = shared and map[shared]
    end
    if type(m) ~= "table" then return nil end
    return m.module, m.page, m.sectionName, m.highlightText, m.preSelectFn
end

-- A nav source: a table { module, page, section, highlight, preSelect } or a
-- function(ctx) returning those five (or such a table).
local function NavFrom(src, ctx)
    local t = type(src)
    if t == "table" then
        return src.module, src.page, src.section, src.highlight, src.preSelect
    elseif t == "function" then
        local ok, a, b, c, d, e = pcall(src, ctx)
        if not ok then return nil end
        if type(a) == "table" then return a.module, a.page, a.section, a.highlight, a.preSelect end
        return a, b, c, d, e
    end
    return nil
end

-- A link that lands somewhere specific: a module and a page, and a section
-- or a row on it. Only an item with one is ever offered.
local function Specific(m, p, s, h)
    return type(m) == "string" and type(p) == "string" and (s ~= nil or h ~= nil)
end

-- The longest links prefix a key starts with (plain compares, no string made).
local function PrefixLink(key)
    if type(key) ~= "string" then return nil end
    local list, best, bestLen = REG.linkPrefix, nil, 0
    for i = 1, #list do
        local lp = list[i]
        local n = #lp.prefix
        if n > bestLen and key:find(lp.prefix, 1, true) == 1 then best, bestLen = lp, n end
    end
    return best
end

-- An element's link, the first source that has one: a links entry for its
-- exact key, the longest links prefix it starts with, the Unlock Mode map
-- (with the cog menu's prefix fallbacks), a registered element's own nav.
-- Resolved once per record per click or panel show / hide (S.gen) and
-- registration, and again for a new frame or unit; a link a function answers
-- (one that may depend on what is drawn: a bar that draws nothing gets none)
-- also once per gather (S.gatherN: at most every K.TTL while the cursor
-- moves). The holder fields (a links entry's, a registered element's) ride
-- the same pass.
local function ResolveLink(rec)
    local ctx = rec.ctx
    if rec.lGen == S.gen and rec.lReg == REG.gen and rec.lFrame == rec.frame and rec.lUnit == ctx.unit
       and (not rec.lDyn or rec.lGather == S.gatherN) then return end
    rec.lGen, rec.lReg, rec.lFrame, rec.lUnit, rec.lGather = S.gen, REG.gen, rec.frame, ctx.unit, S.gatherN
    local key = rec.key
    local e = REG.linkKey[key] or PrefixLink(key)
    local m, p, s, h, pre
    local dyn = false
    if e then
        m, p, s, h, pre = NavFrom(e.nav, ctx)
        dyn = type(e.nav) == "function"
    else
        -- The map holds Unlock keys; a registered element answers its own nav.
        if rec.unlockKey then m, p, s, h, pre = MapNav(key) end
        if m == nil and rec.regEl then
            m, p, s, h, pre = NavFrom(rec.regEl.nav, ctx)
            dyn = type(rec.regEl.nav) == "function"
        end
    end
    rec.lDyn = dyn
    rec.lm, rec.lp, rec.ls, rec.lh, rec.lpre = m, p, s, h, pre
    rec.lSpecific = Specific(m, p, s, h) == true
    local el = rec.regEl
    local holder = e ~= nil and e.holder == true
    if el and not holder then
        local hv = el.holder
        if type(hv) == "function" then
            local ok, r = pcall(hv, ctx)
            holder = not ok or r == true
        else
            holder = hv == true
        end
    end
    rec.lHolder = holder
end

local function ElemNav(rec)
    ResolveLink(rec)
    return rec.lm, rec.lp, rec.ls, rec.lh, rec.lpre
end

-- A part opens its own link; an element its resolved link.
local function NavOf(item)
    if item.kind == "part" then return NavFrom(item.part.nav, item.elem.ctx) end
    if item.kind == "focus" then return NavFrom(item.info.nav, item.info) end
    return ElemNav(item)
end

-- Whether an element is offered: its link specific, and not a holder (a frame
-- that only holds parts: its own rect is more than it draws). One that is not
-- still owns its parts.
local function ElemOffered(rec)
    ResolveLink(rec)
    return rec.lSpecific and not rec.lHolder
end

-------------------------------------------------------------------------------
--  Element records
-------------------------------------------------------------------------------
local function NewRec(key, label, folder)
    local ctx = { key = key, folder = folder, label = label }
    return { kind = "element", key = key, label = label, folder = folder, ctx = ctx,
        partList = {}, namedSet = {}, partRecs = {} }
end

-- ctx.unit is the frame's own unit field when it has a plain one, read each
-- time the element is gathered (a pooled frame changes units).
local function SetFrame(rec, f)
    local u = rawget(f, "unit")
    rec.ctx.unit = (type(u) == "string" and not IsSecret(u)) and u or nil
    if rec.frame == f then return end
    if rec.frame and S.frameSet[rec.frame] == rec then S.frameSet[rec.frame] = nil end
    rec.frame = f
    rec.ctx.frame = f
    S.frameSet[f] = rec
    rec.partsGen = nil
end

local function ByKey(a, b) return tostring(a.key) < tostring(b.key) end

-- The Unlock Mode elements that have a frame now (hidden ones too: a test
-- skips what is not drawn). Runs on entry, after a write or a resume, and at
-- most every 2 s while the cursor moves (elements registered meanwhile).
local function Collect(now)
    S.dirty, S.collectAt = false, now
    local list = S.list
    for i = #list, 1, -1 do list[i] = nil end
    local reg = EUI._unlockRegisteredElements
    if type(reg) ~= "table" then return end
    for key, elem in pairs(reg) do
        if type(key) == "string" and not SKIP_KEYS[key] and type(elem) == "table" and type(elem.getFrame) == "function" then
            local okH, hidden = true, false
            if type(elem.isHidden) == "function" then okH, hidden = pcall(elem.isHidden, key) end
            if okH and hidden ~= true then
                local ok, f = pcall(elem.getFrame, key)
                if ok and type(f) == "table" and not S.own[f] then
                    local rec = S.recs[key]
                    if not rec then
                        local le = REG.linkKey[key] or PrefixLink(key)
                        local folder = elem.folder or (le and le.folder) or (MapNav(key))
                        rec = NewRec(key, elem.label or key, folder)
                        rec.unlockKey = key
                        local ctx = rec.ctx
                        local pre, _, sub = KeyPrefix(key)
                        ctx.unlockKey, ctx.prefix, ctx.sub = key, pre, sub
                        S.recs[key] = rec
                    end
                    -- An element registered again may have a new name: the hovered
                    -- one is named again too.
                    local label = elem.label or key
                    if rec.label ~= label then
                        rec.label, rec.ctx.label = label, label
                        S.hlItem = nil
                    end
                    rec.elem = elem
                    rec.ctx.elem = elem
                    SetFrame(rec, f)
                    list[#list + 1] = rec
                end
            end
        end
    end
    sort(list, ByKey)
end

-- The record of a frame a registered element shows (one per frame, kept
-- weakly for the session).
local function FrameRec(entry, f, i)
    local recs = entry.recs
    if not recs then
        recs = setmetatable({}, WEAK)
        entry.recs = recs
    end
    local rec = recs[f]
    if not rec then
        local el = entry.el
        rec = NewRec(el.id, el.label or tostring(el.id), entry.folder)
        rec.regEl = el
        rec.ctx.def = el
        recs[f] = rec
    end
    SetFrame(rec, f)
    rec.ctx.index = i
    -- secretAlpha: true when a secret alpha on the frame is a fade that never
    -- hides it, or a function of the frame answering the frame that fades so
    -- (an ancestor: a party portrait's button). ScreenRect's efr.
    local sa = rec.regEl.secretAlpha
    local fade
    if sa == true then
        fade = f
    elseif type(sa) == "function" then
        local ok, r = pcall(sa, f)
        if ok and type(r) == "table" then fade = r end
    end
    rec.alphaFrame = fade
    return rec
end

-- Every element record of this test into S.all: the Unlock Mode ones, then
-- the frames the registered elements show now. Kept as the rects are: for
-- K.TTL while the cursor moves, gathered again at once after a write.
local function Gather(now)
    if not S.dirty and S.gatherEp == S.ep and now - (S.gatherAt or 0) < K.TTL then
        return S.all, S.allN
    end
    if S.dirty or now - (S.collectAt or 0) > 2 then Collect(now) end
    local all, list = S.all, S.list
    local n = 0
    for i = 1, #list do
        n = n + 1
        all[n] = list[i]
    end
    local els = REG.elements
    for i = 1, #els do
        local entry = els[i]
        local ok, frames = pcall(entry.el.frames)
        if ok and type(frames) == "table" then
            local c = #frames
            if c > K.FRAMES_CAP then c = K.FRAMES_CAP end
            for j = 1, c do
                local f = frames[j]
                if type(f) == "table" and not S.own[f] then
                    n = n + 1
                    all[n] = FrameRec(entry, f, j)
                end
            end
        end
    end
    for i = #all, n + 1, -1 do all[i] = nil end
    S.gatherEp, S.gatherAt, S.allN = S.ep, now, n
    S.gatherN = S.gatherN + 1
    return all, n
end

-------------------------------------------------------------------------------
--  Parts
-------------------------------------------------------------------------------
local function PartMatches(p, rec)
    local el = p.element
    local t = type(el)
    if t == "string" or t == "number" then return el == rec.key end
    if t == "table" then
        for i = 1, #el do
            if el[i] == rec.key then return true end
        end
        return false
    end
    if t == "function" then
        local ok, r = pcall(el, rec.key, rec.ctx)
        return ok and r == true
    end
    return false
end

-- True when region belongs to rec's frame: rec's frame is the first element
-- frame up its parents (a part may say detached = true for a region drawn on
-- a frame of its own elsewhere).
local function GetParentOf(n) return n:GetParent() end
local function Owned(region, rec, p)
    if p.detached == true then return true end
    local n = region
    for _ = 1, 40 do
        if n == rec.frame then return true end
        if S.frameSet[n] then return false end
        local ok, parent = pcall(GetParentOf, n)
        if not ok or type(parent) ~= "table" then return false end
        n = parent
    end
    return false
end

local function ObjectType(r) return r:GetObjectType() end

-- A part counts only with a specific link of its own (never its element's:
-- a click on a text opens that text's settings), and a text part only while
-- it shows text (ItemRect).
local function TryPart(entry, rec, out, named)
    local p = entry.p
    if not Specific(NavFrom(p.nav, rec.ctx)) then return end
    local ok, region = pcall(p.find, rec.frame, rec.ctx)
    if ok and type(region) == "table" and Owned(region, rec, p) then
        local pr = rec.partRecs[p]
        if not pr then
            pr = { kind = "part", part = p, elem = rec, folder = entry.folder }
            if type(p.span) == "function" then
                pr.span = p.span
                pr.sp = { ok = false, l = 0, b = 0, r = 0, t = 0, area = 0 }
            end
            rec.partRecs[p] = pr
        end
        if pr.region ~= region then
            local okT, ot = pcall(ObjectType, region)
            pr.isText = okT and ot == "FontString"
        end
        pr.region = region
        if pr.sp then pr.sp.ok = false end
        out[#out + 1] = pr
        named[region] = true
    end
end

-- rec's named parts with a region now: every registered part for its key
-- whose find returns a region of rec's frame (the parts that name the key,
-- then those whose element is a test). Resolved again when the hovered
-- element changes or a write, a resume or a registration happened.
local function ResolveParts(rec)
    if rec.partsGen == S.gen and rec.partsReg == REG.gen then return rec.partList end
    rec.partsGen, rec.partsReg = S.gen, REG.gen
    local out, named = rec.partList, rec.namedSet
    for i = #out, 1, -1 do out[i] = nil end
    for k in pairs(named) do named[k] = nil end
    local keyed = REG.byKey[rec.key]
    if keyed then
        for i = 1, #keyed do TryPart(keyed[i], rec, out, named) end
    end
    local tests = REG.fnParts
    for i = 1, #tests do
        if PartMatches(tests[i].p, rec) then TryPart(tests[i], rec, out, named) end
    end
    return out
end

local function Pack(...) return { ... } end
local function IsForbiddenOf(f) return f:IsForbidden() end

local function Walk(frame, root, out, rec, depth)
    if #out >= K.AUTO_CAP then return end
    local okF, forbidden = pcall(IsForbiddenOf, frame)
    if not okF or forbidden then return end
    local regs = Pack(pcall(frame.GetRegions, frame))
    if regs[1] then
        for i = 2, #regs do
            local r = regs[i]
            local okT, ot = pcall(ObjectType, r)
            if okT and (ot == "FontString" or ot == "Texture") then
                out[#out + 1] = { kind = "auto", region = r, elem = rec, text = ot == "FontString", otype = ot }
                if #out >= K.AUTO_CAP then return end
            end
        end
    end
    if depth >= K.DEPTH then return end
    local kids = Pack(pcall(frame.GetChildren, frame))
    if kids[1] then
        for i = 2, #kids do
            local k = kids[i]
            if type(k) == "table" and k ~= root and not S.frameSet[k] and not S.own[k] then
                Walk(k, root, out, rec, depth + 1)
                if #out >= K.AUTO_CAP then return end
            end
        end
    end
end

-- The automatic parts of rec's frame: its own frames' font strings and
-- textures, walked once per frame for the session (another element's frame
-- and everything forbidden are left out).
local function AutoParts(rec)
    local f = rec.frame
    local list = S.auto[f]
    if list then return list end
    list = {}
    S.auto[f] = list
    Walk(f, f, list, rec, 0)
    return list
end

local function ItemName(item)
    if item.kind == "element" then return L(item.label) end
    if item.kind == "focus" then return L(item.info.label or "") .. ": " .. L(item.info.part or "") end
    return L(item.elem.label) .. ": " .. L(item.part.label or "")
end

-------------------------------------------------------------------------------
--  Visuals
-------------------------------------------------------------------------------
-- After a click or a panel show or hide: everything is measured and resolved
-- again at the next test.
local function Invalidate()
    S.gen = S.gen + 1
    S.ep = S.ep + 1
    S.dirty = true
    S.lastX, S.lastY = nil, nil
    S.top = nil
end

local function PlaceBox(f, e, pad)
    local s = UIParent:GetEffectiveScale()
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", e.l / s - pad, e.b / s - pad)
    f:SetSize((e.r - e.l) / s + 2 * pad, (e.t - e.b) / s + 2 * pad)
end

local function PaintAccent(f, fillA)
    local r, g, b = EUI.GetAccentColor()
    EUI.PP.SetBorderColor(f, r, g, b, 1)
    f.fill:SetColorTexture(r, g, b, fillA)
end

-- Draw order. The click box (F.hl, also the highlight) sits right above the
-- top of everything EUI draws under the cursor, so a window, a menu or the
-- options panel drawn over an element stays above the box and takes its own
-- clicks, and the rest of the screen (the world included) never meets it.
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
local STRATA_RANK = {}
for i = 1, #STRATA do STRATA_RANK[STRATA[i]] = i end
local HIGH_RANK = STRATA_RANK.HIGH
local MAX_LEVEL = 10000

local function StrataLevel(f) return f:GetFrameStrata(), f:GetFrameLevel() end

-- A frame's place in the draw order: its strata's rank and its level (nil
-- for one that does not answer).
local function ZRank(f)
    local ok, st, lv = pcall(StrataLevel, f)
    -- A frame the game keeps secret (an aura button) can answer a secret
    -- strata, which no table lookup takes.
    if not ok or IsSecret(st) then return nil end
    local r = STRATA_RANK[st]
    if not r or type(lv) ~= "number" or IsSecret(lv) then return nil end
    return r, lv
end

-- The top of a frame tree (its highest strata, the highest level there) into
-- z: K.Z_CAP frames and K.DEPTH levels at most, nothing forbidden. The
-- children are read as arguments, not a table: the walk allocates nothing.
local ZKids
local function ZWalk(f, z, depth)
    z.n = z.n + 1
    local r, lv = ZRank(f)
    if r and (r > z.rank or (r == z.rank and lv > z.level)) then z.rank, z.level = r, lv end
    if depth >= K.DEPTH or z.n >= K.Z_CAP then return end
    local okF, forbidden = pcall(IsForbiddenOf, f)
    if not okF or forbidden then return end
    ZKids(z, depth, pcall(f.GetChildren, f))
end
ZKids = function(z, depth, ok, ...)
    if not ok then return end
    for i = 1, select("#", ...) do
        local k = select(i, ...)
        if type(k) == "table" and not S.own[k] then
            ZWalk(k, z, depth + 1)
            if z.n >= K.Z_CAP then return end
        end
    end
end

-- The toplevel frame obj draws with (itself or a parent, K.OWN_UP up), or nil.
local function IsToplevelOf(f) return f:IsToplevel() end
local function ToplevelOf(obj)
    local p = obj
    for _ = 1, K.OWN_UP do
        local ok, top = pcall(IsToplevelOf, p)
        if ok and top == true then return p end
        local okP, q = pcall(GetParentOf, p)
        if not okP or type(q) ~= "table" or q == UIParent then return nil end
        p = q
    end
    return nil
end

-- The top of obj's tree for record t (an element, or a detached part with
-- the frame it draws on), kept 2 s per epoch: levels rarely change. Never
-- below the record's floor: a frame of its tree that took the mouse above the
-- walk's top (FocusCovers), kept for the session. A toplevel frame (a bags
-- window) draws over every frame of its strata that is not toplevel, whatever
-- the levels, so a tree that tops out in its toplevel frame's strata answers
-- the next strata up, level 0 (t.zRaised: the strata it was raised from).
local Z = { rank = 0, level = 0, n = 0 }
local function ZOf(t, obj, now)
    local r, l
    if t.zEp == S.ep and now - t.zAt < 2 then
        r, l = t.zr, t.zl
    else
        Z.rank, Z.level, Z.n = 0, 0, 0
        ZWalk(obj, Z, 0)
        t.zRaised = nil
        local top = ToplevelOf(obj)
        if top and Z.rank < #STRATA and ZRank(top) == Z.rank then
            t.zRaised = Z.rank
            Z.rank, Z.level = Z.rank + 1, 0
        end
        t.zEp, t.zAt, t.zr, t.zl = S.ep, now, Z.rank, Z.level
        r, l = Z.rank, Z.level
    end
    local fr = t.zFloorR
    if fr and (fr > r or (fr == r and t.zFloorL > l)) then return fr, t.zFloorL end
    return r, l
end

-- Whether f is root or hangs from it, K.OWN_UP parents up at most.
local function InTree(f, root)
    local p = f
    for _ = 1, K.OWN_UP do
        if p == root then return true end
        local ok, q = pcall(GetParentOf, p)
        if not ok or type(q) ~= "table" then return false end
        p = q
    end
    return false
end

-- The frame a region draws on: a frame itself, a text's, texture's or line's
-- parent.
local REGION_TYPES = { FontString = true, Texture = true, Line = true, MaskTexture = true }
local function DrawFrame(region)
    local ok, ot = pcall(ObjectType, region)
    if not (ok and REGION_TYPES[ot]) then return region end
    local okP, p = pcall(GetParentOf, region)
    if okP and type(p) == "table" then return p end
    return nil
end

-- A focus item (an aura icon): its box hangs from the button the mouse focus
-- found, nothing measured (that button's rect reads secret), at FULLSCREEN:
-- the button IS the mouse focus there, so nothing that takes the mouse covers
-- it. Its tag hangs above the box. An anchor the game refuses (auras
-- restricted) offers nothing. The box draws its edges itself (no pixel border:
-- a border's snap reads the frame's size, which reads secret here).
local function PaintFocusBox(fb)
    local r, g, b = EUI.GetAccentColor()
    fb.fill:SetColorTexture(r, g, b, 0.10)
    for i = 1, 4 do fb.edges[i]:SetColorTexture(r, g, b, 1) end
end
local function SetFocusHover(item)
    local fb, ft = F.fbox, F.ftag
    if S.fbFrame ~= item.frame then
        fb:ClearAllPoints()
        if not (pcall(fb.SetPoint, fb, "TOPLEFT", item.frame, "TOPLEFT", -1, 1)
            and pcall(fb.SetPoint, fb, "BOTTOMRIGHT", item.frame, "BOTTOMRIGHT", 1, -1)) then
            fb:ClearAllPoints()
            S.fbFrame, S.hover = nil, nil
            fb:Hide()
            ft:Hide()
            return
        end
        S.fbFrame = item.frame
    end
    if S.fbInfo ~= item.info then
        S.fbInfo = item.info
        local txt = F.ftagText
        txt:SetText(ItemName(item))
        ft:SetSize(floor(txt:GetStringWidth() + 14), floor(txt:GetStringHeight() + 8))
    end
    PaintFocusBox(fb)
    fb:Show()
    ft:Show()
end

-- The hovered item's box and name tag, at the draw order of the last test
-- (S.zr / S.zl): the box one level above it, the tag at HIGH at least.
local function SetHover(item, now)
    S.hover = item
    if not (item and item.kind == "focus") and F.fbox:IsShown() then
        F.fbox:Hide()
        F.ftag:Hide()
        S.fbFrame, S.fbInfo = nil, nil
    end
    if not item then
        S.hlItem = nil
        F.hl:Hide()
        F.tag:Hide()
        return
    end
    if item.kind == "focus" then
        S.hlItem = nil
        F.hl:Hide()
        F.tag:Hide()
        return SetFocusHover(item)
    end
    local e = ItemRect(item, now)
    if not e.ok then return end
    local hl, tag = F.hl, F.tag
    local zr, zl = S.zr, S.zl
    if zr ~= S.boxRank or zl ~= S.boxLevel then
        S.boxRank, S.boxLevel = zr, zl
        hl:SetFrameStrata(STRATA[zr])
        hl:SetFrameLevel(zl < MAX_LEVEL and zl + 1 or MAX_LEVEL)
        local tr, tl = zr, zl + 2
        if tr < HIGH_RANK then tr, tl = HIGH_RANK, K.LEVEL + 20 end
        if tr == HIGH_RANK and tl < K.LEVEL + 20 then tl = K.LEVEL + 20 end
        tag:SetFrameStrata(STRATA[tr])
        tag:SetFrameLevel(tl < MAX_LEVEL and tl or MAX_LEVEL)
    end
    -- The same item on the same rect: nothing to place or name again (two items
    -- may share one region: a part that is its element's own frame).
    if S.hlItem == item and S.hlL == e.l and S.hlB == e.b and S.hlR == e.r and S.hlT == e.t then return end
    S.hlItem, S.hlL, S.hlB, S.hlR, S.hlT = item, e.l, e.b, e.r, e.t
    PlaceBox(hl, e, 1)
    PaintAccent(hl, 0.10)
    hl:Show()
    local txt = F.tagText
    txt:SetText(ItemName(item))
    tag:SetSize(floor(txt:GetStringWidth() + 14), floor(txt:GetStringHeight() + 8))
    local s = UIParent:GetEffectiveScale()
    tag:ClearAllPoints()
    if e.t / s + tag:GetHeight() + 4 <= UIParent:GetHeight() then
        tag:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", e.l / s, e.t / s + 3)
    else
        tag:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", e.l / s, e.b / s - 3)
    end
    tag:Show()
    EUI.PaintTooltipLook(tag)
end

-------------------------------------------------------------------------------
--  The options panel while the mode is on: entering closes it; a click on an
--  item opens it at that item's settings, where the player left it (the mode
--  never moves it), and it stays usable.
-------------------------------------------------------------------------------
local function PanelShown()
    local mf = EUI._mainFrame
    return mf ~= nil and mf:IsShown() == true
end

-- The panel's visible area.
local function PanelArea()
    return EUI._clickArea or EUI._mainFrame
end

-- The mode's entry closes the panel, at once (only its opening fades under
-- Relaxed Animations).
local function ClosePanel()
    if PanelShown() then EUI:Hide() end
end

-- A show or hide of the panel changes what lies under the cursor.
local function OnPanelShow()
    if S.active then Invalidate() end
end

local function OnPanelHide()
    if PanelShown() then return end   -- hidden with its parent (the UI hidden)
    if S.active then Invalidate() end
end

-------------------------------------------------------------------------------
--  Hit testing (only when the cursor moved)
-------------------------------------------------------------------------------
local RANK = { focus = 0, part = 1, element = 2 }
local function ByArea(a, b)
    -- An element hidden under a raised window (HitTest) comes last.
    local ao, bo = a.occ == true, b.occ == true
    if ao ~= bo then return bo end
    if a.area ~= b.area then return a.area < b.area end
    return RANK[a.kind] < RANK[b.kind]
end

-- Two elements under the cursor that read the same and open the same row are
-- one item (a window's text area inside its own panel): the smaller stays.
local function SameElement(a, b)
    return a.label == b.label and a.lm == b.lm and a.lp == b.lp and a.ls == b.ls and a.lh == b.lh
end
local function DedupeStack(stack)
    local n, kept = #stack, 0
    for i = 1, n do
        local it = stack[i]
        local dup = false
        if it.kind == "element" then
            for j = 1, kept do
                local k = stack[j]
                if k.kind == "element" and SameElement(k, it) then
                    dup = true
                    break
                end
            end
        end
        if not dup then
            kept = kept + 1
            stack[kept] = it
        end
    end
    for i = n, kept + 1, -1 do stack[i] = nil end
end

-- A part's rect under the cursor this test, or nil: a piece of a region is
-- asked (span) only while the cursor is inside the region's rect, or while
-- the region is drawn but its rect reads secret (the span then places it from
-- plain inputs, the module's own layout).
local function PartUnder(pr, now, x, y)
    if pr.span then
        pr.sp.ok = false
        local e = RectOf(pr.region, now, nil, PartAlpha(pr.elem, pr.region))
        if not (e.sec or (e.ok and x >= e.l and x <= e.r and y >= e.b and y <= e.t)) then return nil end
        local sp = SpanRect(pr, x, y)
        return sp.ok and sp or nil
    end
    local e = ItemRect(pr, now)
    if e.ok and x >= e.l and x <= e.r and y >= e.b and y <= e.t then return e end
    return nil
end

-- Never under the mode: the options panel, the mode's banner, a popup of ours.
local function Excluded()
    if F.banner:IsMouseOver() or EUI.PopupShowing() then return true end
    return PanelShown() and PanelArea():IsMouseOver() == true
end

-- The record whose draw order a hovered item takes (ZOf's), the frame its
-- tree hangs from (a detached part's own frame, else its element's), and its
-- element's record.
local function ZOwner(item)
    if item.kind == "element" then return item, item.frame, item end
    local elem = item.elem
    if item.part.detached == true then
        local df = DrawFrame(item.region)
        if df then return item, df, elem end
    end
    return elem, elem and elem.frame, elem
end

-- Whether f is the hovered item's own: in its tree, or in a layer its
-- element draws outside it (a parts file's layers).
local function OwnFocus(f, root, elem)
    if type(root) == "table" and InTree(f, root) then return true end
    local list = elem and elem.key ~= nil and REG.layers[elem.key]
    if not list then return false end
    for i = 1, #list do
        local ok, lf = pcall(list[i], elem.ctx)
        if ok and type(lf) == "table" and InTree(f, lf) then return true end
    end
    return false
end

-- Whether what takes the mouse at the cursor draws above zr / zl (a window
-- or a menu over the element): then the click is its own. Asked only with an
-- item under the cursor and the box not there already (GetMouseFoci makes a
-- table). A frame of the item's own (its tree, or a layer its element draws
-- outside it) is the item, never a cover, even where the draw order's walk
-- did not reach it (K.Z_CAP frames, K.DEPTH levels: a quest title's click
-- button in Blizzard's tracker; the EUI tracker's quest overlay, on a layer
-- under UIParent): it becomes the record's floor and the box goes above it at
-- once (S.zr / S.zl). Over a raised tree (ZOf: a toplevel window) levels
-- order nothing in the strata it was raised from, so a frame of another owner
-- that holds the mouse there over the tree's root, which takes the mouse
-- itself, is drawn above it and covers.
local function MouseOn(f) return f:IsMouseEnabled() end
local function FocusCovers(zr, zl, item)
    local hl = F.hl
    -- The box holds the cursor only while it is the FIRST focus: a frame
    -- above it that passes mouse motion on makes it a motion focus too. So
    -- a new item always asks (its first ask lifts the box over such a frame
    -- of its own); the boxed item asks nothing while the box has the motion.
    if S.hlItem == item and hl:IsShown() and hl:IsMouseMotionFocus() then return false end
    local foci = GetMouseFoci()
    local f = type(foci) == "table" and foci[1] or nil
    if f == hl then return false end
    if type(f) ~= "table" or S.own[f] or f == rawget(_G, "WorldFrame") then return false end
    local r, lv = ZRank(f)
    if not r then return false end
    local t, root, elem = ZOwner(item)
    if not (r > zr or (r == zr and lv > zl)) then
        if not (t and t.zRaised == r and type(root) == "table") then return false end
        local ok, on = pcall(MouseOn, root)
        if not (ok and on == true) then return false end
        return not OwnFocus(f, root, elem)
    end
    if t and OwnFocus(f, root, elem) then
        t.zFloorR, t.zFloorL = r, lv
        S.zr, S.zl = r, lv
        return false
    end
    return true
end

-- An icon under the cursor that a parts file's focus entry claims (an aura
-- button: its rect reads secret, but it takes the mouse for its tooltip). Read
-- from every frame with the mouse focus, ours skipped: the click box passes
-- mouse motion on, so the icon is among them under it too. One record, reused.
local fitem = { kind = "focus", area = 0 }
local function FocusMatch(p)
    local list = REG.focus
    for i = 1, #list do
        local e = list[i]
        local ok, info = pcall(e.match, p)
        if ok and type(info) == "table" and Specific(NavFrom(info.nav, info)) then return e, info end
    end
    return nil
end
-- GetMouseFoci builds a table, so it is read at most once per K.TTL while the
-- cursor keeps moving (the answer kept meanwhile, as Gather keeps its list).
local function ReadFocus()
    local foci = GetMouseFoci()
    if type(foci) ~= "table" then return nil end
    for i = 1, math.min(#foci, 8) do
        local f = foci[i]
        if type(f) == "table" and not S.own[f] then
            local p = f
            for _ = 1, 2 do
                local ok, q = pcall(GetParentOf, p)
                if not ok or type(q) ~= "table" then break end
                p = q
                local e, info = FocusMatch(p)
                if e then
                    fitem.frame, fitem.info, fitem.folder = f, info, e.folder
                    return fitem
                end
            end
        end
    end
    return nil
end
local function FocusItem(now)
    if #REG.focus == 0 then return nil end
    -- The box over the icon holds it while the cursor stays on the box (it
    -- covers the icon's own rect).
    local fb = F.fbox
    if fitem.frame and S.fbFrame == fitem.frame and fb:IsShown() and fb:IsMouseMotionFocus() then return fitem end
    if S.focusEp == S.ep and now - (S.focusAt or 0) < K.TTL then return S.focusHit end
    S.focusEp, S.focusAt = S.ep, now
    S.focusHit = ReadFocus()
    return S.focusHit
end

-- The smallest drawn element under the cursor is the top one (its parts are
-- tested), offered or not; the stack holds the offered elements under the
-- cursor and the top one's parts under it, smallest first, an icon the mouse
-- focus found (FocusItem) before them all. S.zr / S.zl: the top of the draw
-- order under the cursor (every element there, and a detached part's own frame).
-- A raised window there (ZOf: a toplevel window, the bags) hides every element
-- drawn below it that is not of its own tree (a meter window beneath the
-- bags): such an element is never the top one, and comes last in the stack.
local function HitTest(x, y)
    local now = GetTime()
    local all, n = Gather(now)
    local stack, under = S.stack, S.under
    for i = #stack, 1, -1 do stack[i] = nil end
    for i = #under, 1, -1 do under[i] = nil end
    local fit = FocusItem(now)
    if fit then stack[1] = fit end
    local zr, zl = 1, 0
    local raised
    for i = 1, n do
        local rec = all[i]
        local e = RectOf(rec.frame, now, nil, SelfAlpha(rec))
        if e.ok and x >= e.l and x <= e.r and y >= e.b and y <= e.t then
            rec.area, rec.occ = e.area, false
            under[#under + 1] = rec
            if ElemOffered(rec) then stack[#stack + 1] = rec end
            local r, l = ZOf(rec, rec.frame, now)
            rec.hzr, rec.hzl = r, l
            if r > zr or (r == zr and l > zl) then zr, zl = r, l end
            if rec.zRaised and (not raised or r > raised.hzr or (r == raised.hzr and l > raised.hzl)) then
                raised = rec
            end
        end
    end
    local best, bestArea
    for i = 1, #under do
        local rec = under[i]
        if raised and rec ~= raised then
            local r, l = rec.hzr, rec.hzl
            if (r < raised.hzr or (r == raised.hzr and l < raised.hzl)) and not InTree(rec.frame, raised.frame) then
                rec.occ = true
            end
        end
        if not rec.occ and (not bestArea or rec.area < bestArea) then best, bestArea = rec, rec.area end
    end
    if best then
        if best ~= S.top then
            S.top = best
            best.partsGen = nil
        end
        local parts = ResolveParts(best)
        for i = 1, #parts do
            local pr = parts[i]
            local e = PartUnder(pr, now, x, y)
            if e then
                pr.area = e.area
                stack[#stack + 1] = pr
                if pr.part.detached == true then
                    local df = DrawFrame(pr.region)
                    if df then
                        local r, l = ZOf(pr, df, now)
                        if r > zr or (r == zr and l > zl) then zr, zl = r, l end
                    end
                end
            end
        end
    else
        S.top = nil
    end
    if #stack > 1 then
        sort(stack, ByArea)
        DedupeStack(stack)
    end
    local count = #stack
    -- The focus record is reused: another icon is another stack.
    local cf = fit and fit.frame
    if stack[1] ~= S.cycleTop or count ~= S.cycleN or cf ~= S.cycleFrame then
        S.cycle, S.cycleTop, S.cycleN, S.cycleFrame = 0, stack[1], count, cf
    end
    S.zr, S.zl = zr, zl
    local item = count > 0 and stack[(S.cycle % count) + 1] or nil
    -- A focus item IS the mouse focus: nothing covers it.
    if item and item.kind ~= "focus" and FocusCovers(zr, zl, item) then item = nil end
    SetHover(item, now)
end

-------------------------------------------------------------------------------
--  Clicks, keys and events
-------------------------------------------------------------------------------
-- A part, or a registered element, whose settings live in its module's own
-- window (the bags' customization panel) opens them there: open(ctx) answers
-- true when it did; else the options panel opens at its link.
local function OpenerOf(item)
    if item.kind == "part" then return item.part.open, item.elem.ctx end
    if item.kind == "element" then
        local def = item.ctx and item.ctx.def
        return def and def.open, item.ctx
    end
    return nil
end

-- A click opens the item's settings (the panel where the player left it).
local function OpenSettings(item)
    if not item then return end
    local open, ctx = OpenerOf(item)
    if type(open) == "function" then
        local ok, done = pcall(open, ctx)
        if ok and done == true then
            Invalidate()
            return
        end
    end
    local m, p, sec, hl, pre = NavOf(item)
    if not (m and p) then return end
    EUI:NavigateToElementSettings(m, p, sec, pre, hl)
    Invalidate()
end

-- Alt + click: the next item under the cursor (what lies beneath).
local function Cycle()
    local count = #S.stack
    if count < 2 then return end
    S.cycle = S.cycle + 1
    SetHover(S.stack[(S.cycle % count) + 1], GetTime())
end

local function OnBoxClick(_, button)
    if not S.active or button ~= "LeftButton" then return end
    if IsAltKeyDown() then return Cycle() end
    OpenSettings(S.hover)
end

local function OnUpdate()
    local x, y = GetCursorPosition()
    if x == S.lastX and y == S.lastY then return end
    S.lastX, S.lastY = x, y
    if Excluded() then return SetHover(nil) end
    HitTest(x, y)
end

-- Keys go on, Escape included, except the Escape that leaves the mode: while
-- the options panel or a popup of ours shows, Escape closes that first. The
-- leave keeps the driver's keyboard as this press set it (true: the game reads
-- the propagate flag once this handler returns, so a leave that set it back
-- passed the Escape on and the game menu opened).
local function OnKeyDown(self, key)
    if InCombatLockdown() then return end
    if not S.active or key ~= "ESCAPE" or EUI.PopupShowing() or PanelShown() then
        self:SetPropagateKeyboardInput(true)
        return
    end
    self:SetPropagateKeyboardInput(false)
    CTE.Leave(true)
end

local function OnEvent(_, event)
    if event == "PLAYER_REGEN_DISABLED" or event == "LOADING_SCREEN_ENABLED" then CTE.Leave() end
end

local function OnUnlock(active)
    if active then CTE.Leave() end
end

-- The sidebar row's on look (EllesmereUI_Panel.lua; nil until the panel's
-- first build, which paints it from EllesmereUI._clickToEditActive).
local function PaintRow()
    local paint = EUI._ClickToEditPaintRow
    if paint then paint() end
end

-------------------------------------------------------------------------------
--  Frames (built once, at the first entry)
-------------------------------------------------------------------------------
local function Box(level, fillA, kind)
    local f = CreateFrame(kind or "Frame", nil, UIParent)
    f:Hide()
    f:SetFrameStrata("HIGH")
    f:SetFrameLevel(level)
    f:EnableMouse(false)
    local fill = f:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    f.fill = fill
    local r, g, b = EUI.GetAccentColor()
    fill:SetColorTexture(r, g, b, fillA)
    EUI.PP.CreateBorder(f, r, g, b, 1, 2, "OVERLAY", 7)
    S.own[f] = true
    return f
end

-- A text that can show another player's writing (a part's name holds the
-- text it shows now: a name, a guild): the font family is its first font
-- write.
local function FamilyText(parent, size, r, g, b, a)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    EUI.SetFontFamily(fs, EUI.GetFontPath(), size, "", false)
    fs:SetTextColor(r, g, b, a)
    return fs
end

-- The banner's spot: where the player dragged it (EllesmereUIDB.clickToEditBanner:
-- point, relative point, x, y on UIParent; this screen's, never exported), else
-- near the screen's top, below a top data bar.
local function PlaceBanner(bn)
    local db = EllesmereUIDB
    local p = type(db) == "table" and db.clickToEditBanner
    bn:ClearAllPoints()
    if type(p) == "table" and type(p[1]) == "string" and type(p[2]) == "string"
        and type(p[3]) == "number" and type(p[4]) == "number" then
        bn:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        bn:SetPoint("TOP", UIParent, "TOP", 0, K.CARD_TOP)
    end
end

-- One fade of the screen glow: a strip along one edge of the screen frame,
-- the mode's color from a at the edge to nothing w units in. A side's strips
-- overlap at the corners, which glow a little brighter, as a lit edge does.
local function GlowStrip(sc, side, w, a)
    local t = sc:CreateTexture(nil, "BORDER")
    t:SetColorTexture(1, 1, 1, 1)
    local R, G, B = K.SCREEN_R, K.SCREEN_G, K.SCREEN_B
    local lit, dark = CreateColor(R, G, B, a), CreateColor(R, G, B, 0)
    if side == "TOP" or side == "BOTTOM" then
        t:SetPoint(side .. "LEFT", sc, side .. "LEFT", 0, 0)
        t:SetPoint(side .. "RIGHT", sc, side .. "RIGHT", 0, 0)
        t:SetHeight(w)
        -- VERTICAL runs from the bottom color to the top color.
        if side == "TOP" then t:SetGradient("VERTICAL", dark, lit) else t:SetGradient("VERTICAL", lit, dark) end
    else
        t:SetPoint("TOP" .. side, sc, "TOP" .. side, 0, 0)
        t:SetPoint("BOTTOM" .. side, sc, "BOTTOM" .. side, 0, 0)
        t:SetWidth(w)
        -- HORIZONTAL runs from the left color to the right color.
        if side == "LEFT" then t:SetGradient("HORIZONTAL", lit, dark) else t:SetGradient("HORIZONTAL", dark, lit) end
    end
    return t
end
local function OnBannerDragStart(self) self:StartMoving() end
local function OnBannerDragStop(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint(1)
    local db = EllesmereUIDB
    if type(db) ~= "table" or type(point) ~= "string" or type(x) ~= "number" or type(y) ~= "number" then return end
    local t = db.clickToEditBanner
    if type(t) ~= "table" then
        t = {}
        db.clickToEditBanner = t
    end
    t[1], t[2], t[3], t[4] = point, type(relPoint) == "string" and relPoint or point, x, y
end

-- The fade-up of one of the mode's frames, built once: from nothing to full
-- at each entry, whatever the motion choice (owner 2026-11-30). An animation
-- only: the frame's own alpha stays 1, so a stop leaves nothing to put back.
local function FadeIn(f)
    local g = f:CreateAnimationGroup()
    local a = g:CreateAnimation("Alpha")
    a:SetFromAlpha(0)
    a:SetToAlpha(1)
    a:SetDuration(K.FADE_IN)
    a:SetSmoothing("OUT")
    return g
end

local function Build()
    S.built = true
    local motion = EUI.Motion
    if motion and motion.setters then
        local list = motion.setters
        list[#list + 1] = function(v) M = v end
    end

    -- The driver: the cursor test (OnUpdate), Escape, the leave events. It
    -- never takes the mouse.
    local o = CreateFrame("Frame", nil, UIParent)
    o:Hide()
    o:SetFrameStrata("HIGH")
    o:SetFrameLevel(K.LEVEL)
    o:SetAllPoints(UIParent)
    o:EnableMouse(false)
    o:EnableKeyboard(true)
    o:SetPropagateKeyboardInput(true)
    o:SetScript("OnKeyDown", OnKeyDown)
    o:SetScript("OnEvent", OnEvent)
    F.overlay = o
    S.own[o] = true

    -- The click box over the hovered item, the only frame of the mode that
    -- takes clicks. Mouse motion goes on to what lies under it, so a bar
    -- shown on mouseover stays shown (out of combat only: the mode is never
    -- on in combat, and this runs at an entry).
    local hl = Box(K.LEVEL + 10, 0.10, "Button")
    hl:EnableMouse(true)
    hl:RegisterForClicks("LeftButtonUp")
    hl:SetScript("OnClick", OnBoxClick)
    hl:SetPropagateMouseMotion(true)
    F.hl = hl

    local tag = CreateFrame("Frame", nil, UIParent)
    tag:Hide()
    tag:SetFrameStrata("HIGH")
    tag:SetFrameLevel(K.LEVEL + 20)
    tag:EnableMouse(false)
    tag:SetClampedToScreen(true)
    EUI.MakeTooltipLook(tag)
    local tagText = FamilyText(tag, 11, 1, 1, 1, 1)
    tagText:SetPoint("CENTER")
    tagText:SetWordWrap(false)
    F.tag, F.tagText = tag, tagText
    S.own[tag] = true

    -- The focus box and its tag (SetFocusHover): anchored to an aura button,
    -- so nothing on them reads a size (plain edge textures, no pixel border,
    -- no tooltip look) and they never take another anchor.
    local fb = CreateFrame("Button", nil, UIParent)
    fb:Hide()
    fb:SetFrameStrata("FULLSCREEN")
    fb:SetFrameLevel(K.LEVEL + 10)
    fb:EnableMouse(true)
    fb:RegisterForClicks("LeftButtonUp")
    fb:SetScript("OnClick", OnBoxClick)
    fb:SetPropagateMouseMotion(true)
    fb.fill = fb:CreateTexture(nil, "BACKGROUND")
    fb.fill:SetAllPoints()
    local edges = {}
    for i = 1, 4 do edges[i] = fb:CreateTexture(nil, "OVERLAY") end
    edges[1]:SetPoint("TOPLEFT"); edges[1]:SetPoint("TOPRIGHT"); edges[1]:SetHeight(2)
    edges[2]:SetPoint("BOTTOMLEFT"); edges[2]:SetPoint("BOTTOMRIGHT"); edges[2]:SetHeight(2)
    edges[3]:SetPoint("TOPLEFT"); edges[3]:SetPoint("BOTTOMLEFT"); edges[3]:SetWidth(2)
    edges[4]:SetPoint("TOPRIGHT"); edges[4]:SetPoint("BOTTOMRIGHT"); edges[4]:SetWidth(2)
    fb.edges = edges
    F.fbox = fb
    S.own[fb] = true
    local ft = CreateFrame("Frame", nil, UIParent)
    ft:Hide()
    ft:SetFrameStrata("FULLSCREEN")
    ft:SetFrameLevel(K.LEVEL + 20)
    ft:EnableMouse(false)
    local ftBg = ft:CreateTexture(nil, "BACKGROUND")
    ftBg:SetAllPoints()
    ftBg:SetColorTexture(0.05, 0.05, 0.05, 0.92)
    ft:SetPoint("BOTTOMLEFT", fb, "TOPLEFT", 0, 3)
    local ftText = FamilyText(ft, 11, 1, 1, 1, 1)
    ftText:SetPoint("CENTER")
    ftText:SetWordWrap(false)
    F.ftag, F.ftagText = ft, ftText
    S.own[ft] = true

    -- The screen frame: the mode's color as a thin line round the whole screen
    -- with a soft glow inward and a faint tint over it all, above every window,
    -- never taking the mouse. Static textures: nothing runs while it shows.
    local sc = CreateFrame("Frame", nil, UIParent)
    sc:Hide()
    sc:SetFrameStrata("FULLSCREEN")
    sc:SetFrameLevel(K.LEVEL + 2)
    sc:SetAllPoints(UIParent)
    sc:EnableMouse(false)
    local tint = sc:CreateTexture(nil, "BACKGROUND")
    tint:SetAllPoints()
    tint:SetColorTexture(K.SCREEN_R, K.SCREEN_G, K.SCREEN_B, K.SCREEN_TINT)
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        GlowStrip(sc, side, K.GLOW_FAR_W, K.GLOW_FAR_A)
        GlowStrip(sc, side, K.GLOW_NEAR_W, K.GLOW_NEAR_A)
    end
    EUI.PP.CreateBorder(sc, K.SCREEN_R, K.SCREEN_G, K.SCREEN_B, 1, K.SCREEN_EDGE, "OVERLAY", 7)
    F.screen = sc
    F.screenFade = FadeIn(sc)
    S.own[sc] = true

    -- The banner: a card in the house popup style (the confirm popup's dark
    -- panel, rounded outline and button), drawn at the options panel's scale
    -- (set at each entry): the mode's name in white with an ACTIVE chip in
    -- the mode's color beside it (the chip's dot breathes), two hint lines
    -- under it, then Exit, the same inset on every side. Above the screen
    -- frame; draggable, where the player dragged it last (PlaceBanner, at
    -- each entry).
    local bn = CreateFrame("Frame", nil, UIParent)
    bn:Hide()
    bn:SetFrameStrata("FULLSCREEN")
    bn:SetFrameLevel(K.LEVEL + 30)
    bn:EnableMouse(true)
    bn:SetClampedToScreen(true)
    bn:SetMovable(true)
    bn:RegisterForDrag("LeftButton")
    bn:SetScript("OnDragStart", OnBannerDragStart)
    bn:SetScript("OnDragStop", OnBannerDragStop)
    local bg = bn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.077, 0.068, 0.058, 0.96)
    local BC = EUI.BORDER_COLOR
    EUI.MakeRoundedBorder(bn, BC.r, BC.g, BC.b, 0.15, bg)
    local R, G, B = K.SCREEN_R, K.SCREEN_G, K.SCREEN_B
    local PAD = K.CARD_PAD
    local title = EUI.MakeFont(bn, 16, nil, 1, 1, 1, 1)
    title:SetPoint("TOPLEFT", bn, "TOPLEFT", PAD, -PAD)
    title:SetText(L("Click to Edit Anything"))
    -- The status chip: the mode's color at 15% in a rounded outline of it,
    -- the dot and ACTIVE inside, centred on the title's line.
    local chip = CreateFrame("Frame", nil, bn)
    chip:SetHeight(K.CARD_CHIP_H)
    chip:SetPoint("LEFT", title, "RIGHT", K.CARD_CHIP_GAP, 0)
    local chipBg = chip:CreateTexture(nil, "BACKGROUND")
    chipBg:SetAllPoints()
    chipBg:SetColorTexture(R, G, B, 0.15)
    EUI.MakeRoundedBorder(chip, R, G, B, 0.35, chipBg, floor(K.CARD_CHIP_H / 2) - 1)
    -- The status dot: the sidebar's notification dot (a solid color through
    -- the portrait circle mask), breathing slowly while the card shows.
    local dot = CreateFrame("Frame", nil, chip)
    dot:SetSize(K.CARD_DOT, K.CARD_DOT)
    dot:SetPoint("LEFT", chip, "LEFT", K.CARD_CHIP_PAD, 0)
    local dotTex = dot:CreateTexture(nil, "OVERLAY")
    dotTex:SetAllPoints()
    dotTex:SetColorTexture(K.SCREEN_R, K.SCREEN_G, K.SCREEN_B, 1)
    local dotMask = dot:CreateMaskTexture()
    dotMask:SetTexture(K.CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    dotMask:SetAllPoints(dotTex)
    dotTex:AddMaskTexture(dotMask)
    local breath = dot:CreateAnimationGroup()
    breath:SetLooping("REPEAT")
    local dim = breath:CreateAnimation("Alpha")
    dim:SetFromAlpha(1)
    dim:SetToAlpha(0.35)
    dim:SetDuration(1)
    dim:SetOrder(1)
    dim:SetSmoothing("IN_OUT")
    local lift = breath:CreateAnimation("Alpha")
    lift:SetFromAlpha(0.35)
    lift:SetToAlpha(1)
    lift:SetDuration(1)
    lift:SetOrder(2)
    lift:SetSmoothing("IN_OUT")
    F.bannerBreath = breath
    local state = EUI.MakeFont(chip, 10, nil, R, G, B, 1)
    state:SetPoint("LEFT", dot, "RIGHT", 5, 0)
    state:SetText(L("ACTIVE"))
    chip:SetWidth(floor(K.CARD_CHIP_PAD + K.CARD_DOT + 5 + state:GetStringWidth() + K.CARD_CHIP_PAD + 0.5))
    -- The hint: what a click does, then what Alt + click does.
    local hint1 = EUI.MakeFont(bn, 12, nil, 1, 1, 1, 0.5)
    hint1:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -K.CARD_HINT_GAP)
    hint1:SetText(L("Click anything to open its settings"))
    local hint2 = EUI.MakeFont(bn, 12, nil, 1, 1, 1, 0.5)
    hint2:SetPoint("TOPLEFT", hint1, "BOTTOMLEFT", 0, -K.CARD_LINE_GAP)
    hint2:SetText(L("Alt + click reaches what is beneath"))
    -- Exit: the confirm popup's dim white button, centred on the card's
    -- right, the card's inset from its edge.
    local exit = EUI.MakePopupButton(bn, "RIGHT", bn, "RIGHT", -PAD, 0,
        1, 1, 1, 0.7, 1, 1, 1, 0.9, 1, 1, 1, 0.5, 1, 1, 1, 0.6)
    exit:SetSize(K.CARD_BTN_W, K.CARD_BTN_H)
    exit._lbl:SetText(L("Exit"))
    exit:SetScript("OnClick", function() CTE.Leave() end)
    -- The card fits the widest text line (a translation can be longer).
    local textW = title:GetStringWidth() + K.CARD_CHIP_GAP + chip:GetWidth()
    local w1, w2 = hint1:GetStringWidth(), hint2:GetStringWidth()
    if w1 > textW then textW = w1 end
    if w2 > textW then textW = w2 end
    local textH = title:GetStringHeight() + K.CARD_HINT_GAP + hint1:GetStringHeight()
        + K.CARD_LINE_GAP + hint2:GetStringHeight()
    bn:SetSize(floor(PAD + textW + K.CARD_GAP + K.CARD_BTN_W + PAD + 0.5), floor(PAD + textH + PAD + 0.5))
    F.banner = bn
    F.bannerFade = FadeIn(bn)
    S.own[bn] = true

    EUI:RegisterOnShow(OnPanelShow)
    EUI:RegisterOnHide(OnPanelHide)
end

local function Prepare()
    EUI:EnsureUnlockCore()
    if not S.built then Build() end
end

-------------------------------------------------------------------------------
--  Enter / Leave / Show / Audit
-------------------------------------------------------------------------------
function CTE.IsActive() return S.active end

-- An Unlock Mode session is open, also while a fight suspends it (it comes
-- back by itself after combat).
local function UnlockOpen()
    return EUI._unlockActive or EUI._unlockModeSessionActive
end

-- On: the options panel closes (a click on an item opens it again, at that
-- item's settings).
function CTE.Enter()
    if S.active then return true end
    if InCombatLockdown() or UnlockOpen() then
        if InCombatLockdown() then
            EUI.PrintError(L("Cannot enter Click to Edit Anything during combat."))
        else
            EUI.PrintError(L("Close Unlock Mode first."))
        end
        return false
    end
    Prepare()
    S.active = true
    EUI._clickToEditActive = true
    Invalidate()
    S.cycle, S.cycleTop, S.cycleN = 0, nil, nil
    S.boxRank, S.boxLevel = nil, nil
    -- Relaxed Animations: whatever plays lands now, so every rect is at rest.
    -- A window fading out keeps fading (settling it would call its close off).
    local all, n = Gather(GetTime())
    if M then
        for i = 1, n do
            local f = all[i].frame
            if not M.Departing(f) then pcall(M.Settle, f) end
        end
    end
    local o = F.overlay
    o:RegisterEvent("PLAYER_REGEN_DISABLED")
    o:RegisterEvent("LOADING_SCREEN_ENABLED")
    EUI:RegisterUnlockModeListener(K.OWNER, OnUnlock)
    -- A listener that ran at once (an Unlock Mode session) left already.
    if not S.active then return false end
    do
        local reg = EUI._ModuleNS
        local np = reg and reg.EllesmereUINameplates
        if np and np.NPO_CancelAuraPositionEdit then pcall(np.NPO_CancelAuraPositionEdit, true) end
    end
    ClosePanel()
    o:EnableKeyboard(true)
    o:SetPropagateKeyboardInput(true)
    o:Show()
    o:SetScript("OnUpdate", OnUpdate)
    -- The screen frame and the card fade up, with Relaxed Animations on or off.
    F.screen:Show()
    F.screenFade:Play()
    -- The card at the options panel's scale (Window Scale), read at each entry.
    F.banner:SetScale(EUI.GetPopupScale())
    PlaceBanner(F.banner)
    F.banner:Show()
    F.bannerFade:Play()
    F.bannerBreath:Play()
    PaintRow()
    return true
end

-- Every frame of the mode hidden and quiet: on every leave, and for a driver
-- an entry cut short left up, so nothing ever stays on screen. keyed: the
-- Escape press that leaves, whose own keyboard state stays (OnKeyDown).
local function Teardown(keyed)
    local o = F.overlay
    o:SetScript("OnUpdate", nil)
    o:UnregisterAllEvents()
    -- Both keyboard calls are refused in combat (a leave runs as a fight
    -- starts); the hidden driver takes no key then anyway, and the next entry
    -- sets both again.
    if not keyed and not InCombatLockdown() then
        o:EnableKeyboard(false)
        o:SetPropagateKeyboardInput(true)
    end
    o:Hide()
    S.hover, S.hlItem = nil, nil
    F.hl:Hide()
    F.tag:Hide()
    F.fbox:Hide()
    F.ftag:Hide()
    S.fbFrame, S.fbInfo = nil, nil
    F.banner:StopMovingOrSizing()   -- a leave in the middle of a drag (combat)
    -- A fade-up still playing stops, so the next entry starts clean.
    F.screenFade:Stop()
    F.bannerFade:Stop()
    F.bannerBreath:Stop()
    F.banner:Hide()
    F.screen:Hide()
    EUI:UnregisterUnlockModeListener(K.OWNER)
end

-- Exit, Escape, the key, /euiedit, combat, a loading screen, Unlock Mode
-- opening. The options panel stays as it is (open or closed). keyed: only
-- from the Escape that leaves (OnKeyDown).
function CTE.Leave(keyed)
    if not S.active then
        if S.built and F.overlay:IsShown() then Teardown() end
        return
    end
    S.active = false
    EUI._clickToEditActive = false
    Teardown(keyed == true)
    S.top = nil
    local stack = S.stack
    for i = #stack, 1, -1 do stack[i] = nil end
    PaintRow()
end

-- A region a part covers: a part's own region, or one inside a region a part
-- answers pieces of (a line of a chat window, a tab of a strip).
local function Covered(region, rec)
    local named = rec.namedSet
    local node = region
    for _ = 1, 40 do
        if named[node] then return true end
        if node == rec.frame then return false end
        local ok, parent = pcall(GetParentOf, node)
        if not ok or type(parent) ~= "table" then return false end
        node = parent
    end
    return false
end

-- /euiedit audit, the coverage check: every shown element that has no
-- specific settings link (it is never offered; a holder, which only holds
-- parts, is not listed), then the drawn regions of every shown element that
-- no part covers (element, region type, size, text).
function CTE.Audit()
    EUI:EnsureUnlockCore()
    S.dirty = true
    S.ep = S.ep + 1
    S.gen = S.gen + 1
    local now = GetTime()
    local all, n = Gather(now)
    local P = EUI.Print
    P(L("Click to Edit Anything: drawn regions no part covers"))
    local shown, total = 0, 0
    for i = 1, n do
        local rec = all[i]
        if RectOf(rec.frame, now, nil, SelfAlpha(rec)).ok then
            shown = shown + 1
            ResolveLink(rec)
            if not rec.lSpecific and not rec.lHolder then
                P(format("  %s | %s", tostring(rec.label), L("no specific settings link")))
            end
            rec.partsGen = nil
            ResolveParts(rec)
            local auto = AutoParts(rec)
            local c = 0
            for j = 1, #auto do
                local ar = auto[j]
                if not Covered(ar.region, rec) then
                    local e = RectOf(ar.region, now, ar.text, PartAlpha(rec, ar.region))
                    if e.ok then
                        c = c + 1
                        total = total + 1
                        if c <= 20 and total <= 200 then
                            P(format("  %s | %s | %dx%d | %s", tostring(rec.label), ar.otype,
                                floor(e.r - e.l + 0.5), floor(e.t - e.b + 0.5), e.txt or ""))
                        end
                    end
                end
            end
        end
    end
    P(format(L("%d elements shown, %d regions no part covers"), shown, total))
end
