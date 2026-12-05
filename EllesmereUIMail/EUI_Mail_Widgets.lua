if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Mail_Widgets.lua -- the small widget kit of the mail window, built the
--  way EllesmereUI builds its own (bag window header, footer, search box,
--  buttons, checkboxes, item slots).
-------------------------------------------------------------------------------
local ns = select(2, ...)
local EUI = EllesmereUI

local UI = {}
ns.UI = UI

local MEDIA = "Interface\\AddOns\\EllesmereUI\\media\\"
local FONT_KEY = "mail"

-------------------------------------------------------------------------------
--  Font and accent
-------------------------------------------------------------------------------
---The module font (EllesmereUI's font settings) at a given size.
---The module's font and outline at `size` (a "" outline takes the drop
---shadow). A text marked by UI.Names (other players' writing) keeps a font
---family, so Cyrillic and CJK names draw in their own glyphs.
function UI.SetFont(fs, size)
    if fs._emlNames and fs:IsObjectType("EditBox") then
        -- an edit box takes the family object itself (SetFontFamily is for
        -- font strings); none on this client: the plain font
        local flags = EUI.GetFontOutlineFlag(FONT_KEY)
        local fam = EUI.GetFontFamily(EUI.GetFontPath(FONT_KEY), size, flags, flags == "")
        if fam then fs:SetFontObject(fam) else EUI.ApplyModuleFont(fs, nil, size, FONT_KEY) end
    elseif fs._emlNames then
        EUI.ApplyModuleFontFamily(fs, nil, size, FONT_KEY)
    else
        EUI.ApplyModuleFont(fs, nil, size, FONT_KEY)
    end
end

---Marks `fs` (a font string or edit box) as showing other players' writing:
---names, subjects, letters. Before its first font: a plain font fixes the
---string's face for good.
function UI.Names(fs)
    fs._emlNames = true
    return fs
end

---Re-fonts at the string's current size.
function UI.Font(fs)
    local _, size = fs:GetFont()
    UI.SetFont(fs, math.floor((size or 12) + 0.5))
end

function UI.GetAccent()
    return EUI.GetAccentColor()
end

---fn() runs whenever the accent color changes.
function UI.OnAccent(fn)
    EUI.RegAccent({ type = "callback", fn = function() fn() end })
end

---Plain-text tooltip in EllesmereUI's style on hover of `frame`; text is a
---string or a function returning one (nil = no tooltip).
function UI.Tip(frame, text)
    frame:HookScript("OnEnter", function(self)
        local t = type(text) == "function" and text(self) or text
        if t then EUI.ShowWidgetTooltip(self, t) end
    end)
    frame:HookScript("OnLeave", function() EUI.HideWidgetTooltip() end)
end

-------------------------------------------------------------------------------
--  Text
-------------------------------------------------------------------------------
---names: the text shows other players' writing (UI.Names).
function UI.Text(parent, template, text, justify, names)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    if names then UI.Names(fs) end
    UI.Font(fs)
    if text then fs:SetText(text) end
    if justify then fs:SetJustifyH(justify) end
    fs:SetWordWrap(false)
    return fs
end

-------------------------------------------------------------------------------
--  Window: movable, ESC-closable; `saved` (optional) keeps its position, size
--  and lock. Header and footer bands as on EllesmereUI's bag window.
-------------------------------------------------------------------------------
UI.HEADER_H = 35
UI.CONTENT_TOP = UI.HEADER_H + 10
UI.FOOTER_H = 28

local CLOSE_ICON = MEDIA .. "icons\\eui-close.png"

local function SavePos(f, saved)
    if not saved then return end
    local left, top = f:GetLeft(), f:GetTop()
    if not left then return end
    saved.x, saved.y = left, top
end

function UI.Window(name, width, height, title, iconTexture, saved)
    local f = CreateFrame("Frame", name, UIParent)
    f:SetSize(width, height)
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:Hide()
    f.saved = saved

    -- the top-left corner, from UIParent's bottom-left
    if saved and saved.x then
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", saved.x, saved.y)
    else
        f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116)
    end

    -- background on a holder below all content: art, then the tint (ApplyWindowLook)
    local holder = CreateFrame("Frame", nil, f)
    holder:SetAllPoints()
    holder:SetFrameLevel(f:GetFrameLevel())
    f.bgTex = holder:CreateTexture(nil, "BACKGROUND", nil, 0)
    f.bgTex:SetAllPoints()
    f.bgTint = holder:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.bgTint:SetAllPoints()

    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 0, 0)
    header:SetPoint("TOPRIGHT", 0, 0)
    header:SetHeight(UI.HEADER_H)
    header:SetFrameLevel(f:GetFrameLevel() + 1)
    header.bg = header:CreateTexture(nil, "BACKGROUND")
    header.bg:SetAllPoints()
    header.bg:SetColorTexture(0, 0, 0, 0.5)
    f.header = header

    -- the drag area sits at the header's level; controls placed in the header
    -- are raised above it so they stay clickable
    local drag = CreateFrame("Frame", nil, header)
    drag:SetAllPoints()
    drag:SetFrameLevel(header:GetFrameLevel())
    drag:EnableMouse(true)
    local function DragStart() if not f.locked then f:StartMoving() end end
    local function DragStop()
        f:StopMovingOrSizing()
        local left, top = f:GetLeft(), f:GetTop()
        if left then
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        end
        SavePos(f, f.saved)
    end
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", DragStart)
    drag:SetScript("OnDragStop", DragStop)
    -- the background moves the window too, as the bag window's: anywhere no
    -- control takes the mouse
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", DragStart)
    f:SetScript("OnDragStop", DragStop)
    f.drag = drag

    local footer = CreateFrame("Frame", nil, f)
    footer:SetPoint("BOTTOMLEFT", 0, 0)
    footer:SetPoint("BOTTOMRIGHT", 0, 0)
    footer:SetHeight(UI.FOOTER_H)
    footer.bg = footer:CreateTexture(nil, "BACKGROUND", nil, 1)
    footer.bg:SetAllPoints()
    footer.bg:SetColorTexture(0, 0, 0, 0.35)
    f.footer = footer

    f.title = UI.Text(header, "GameFontNormalLarge", title, "LEFT")
    if iconTexture then
        f.icon = header:CreateTexture(nil, "ARTWORK")
        f.icon:SetSize(20, 20)
        f.icon:SetPoint("LEFT", 10, 0)
        f.icon:SetTexture(iconTexture)
        f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        f.title:SetPoint("LEFT", f.icon, "RIGHT", 8, 0)
    else
        f.title:SetPoint("LEFT", 12, 0)
    end
    f.title:SetTextColor(1, 1, 1)
    UI.SetFont(f.title, 15)

    f.close = CreateFrame("Button", nil, header)
    f.close:SetSize(12, 12)
    f.close:SetPoint("RIGHT", -11, 0)
    f.close.icon = f.close:CreateTexture(nil, "OVERLAY")
    f.close.icon:SetAllPoints()
    f.close.icon:SetTexture(CLOSE_ICON)
    f.close.icon:SetAlpha(0.7)
    f.close:SetScript("OnEnter", function(b) b.icon:SetAlpha(1) end)
    f.close:SetScript("OnLeave", function(b) b.icon:SetAlpha(0.7) end)
    f.close:SetScript("OnClick", function() f:Hide() end)
    f.close:SetFrameLevel(drag:GetFrameLevel() + 2)

    -- Escape closes it, through EllesmereUI's one shared Escape entry
    if EllesmereUI.RegisterEscapeClose then EllesmereUI.RegisterEscapeClose(f) end
    return f
end

-------------------------------------------------------------------------------
--  Resize grip and lock, as on EllesmereUI's bag window. The size and lock
--  live in f.saved (w, h, locked).
-------------------------------------------------------------------------------
local GRIP_ICON = MEDIA .. "icons\\resize_element.png"
local LOCK_ICON = MEDIA .. "icons\\eui-lock-locked.png"
local UNLOCK_ICON = MEDIA .. "icons\\eui-lock-unlocked.png"
local GRIP_A, GRIP_HOVER = 0.4, 0.8

function UI.MakeResizable(f, minW, minH, defaultW, defaultH)
    -- f.saved is read on every write: a profile switch hands the window another table
    local function Saved()
        if not f.saved then f.saved = {} end
        return f.saved
    end
    local function save()
        local saved = Saved()
        saved.w, saved.h = math.floor(f:GetWidth() + 0.5), math.floor(f:GetHeight() + 0.5)
    end
    local saved = Saved()
    if saved.w then f:SetSize(math.max(saved.w, minW), math.max(saved.h, minH)) end
    f.minW, f.minH, f.defaultW, f.defaultH = minW, minH, defaultW, defaultH

    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(18, 18)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetFrameLevel(f:GetFrameLevel() + 50)
    local tex = grip:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()
    tex:SetDesaturated(true)
    tex:SetTexture(GRIP_ICON)
    grip:SetAlpha(GRIP_A)
    f.grip = grip

    local drag
    local function stop()
        grip:SetScript("OnUpdate", nil)
        if drag then
            drag = nil
            save()
        end
        grip:SetAlpha(grip:IsMouseOver() and GRIP_HOVER or GRIP_A)
    end
    grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        local left, top = f:GetLeft(), f:GetTop()
        if not left then return end
        -- the top-left corner stays; only the right and bottom edges move
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        local pos = Saved()
        pos.x, pos.y = left, top
        local cx, cy = GetCursorPosition()
        local es = f:GetEffectiveScale()
        drag = {
            x = cx / es, y = cy / es, w = f:GetWidth(), h = f:GetHeight(),
            maxW = UIParent:GetRight() * UIParent:GetEffectiveScale() / es - left,
            maxH = top,
        }
        grip:SetAlpha(GRIP_HOVER)
        grip:SetScript("OnUpdate", function()
            if not IsMouseButtonDown("LeftButton") then return stop() end
            local x, y = GetCursorPosition()
            local w = math.floor(drag.w + (x / es - drag.x) + 0.5)
            local h = math.floor(drag.h + (drag.y - y / es) + 0.5)
            f:SetSize(math.max(f.minW, math.min(drag.maxW, w)), math.max(f.minH, math.min(drag.maxH, h)))
        end)
    end)
    grip:SetScript("OnMouseUp", stop)
    grip:SetScript("OnHide", stop)
    grip:SetScript("OnDoubleClick", function()
        stop()
        f:SetSize(defaultW, defaultH)
        save()
    end)
    grip:SetScript("OnEnter", function(self)
        self:SetAlpha(GRIP_HOVER)
        EUI.ShowWidgetTooltip(self, EllesmereUI.L("Drag to resize. Double-click to reset."))
    end)
    grip:SetScript("OnLeave", function(self)
        if not drag then self:SetAlpha(GRIP_A) end
        EUI.HideWidgetTooltip()
    end)

    -- open lock beside the grip; closed lock alone in the corner, and the
    -- window neither resizes nor moves
    local lock = CreateFrame("Button", nil, f)
    lock:SetSize(13, 17)
    lock:SetFrameLevel(f:GetFrameLevel() + 50)
    lock.icon = lock:CreateTexture(nil, "ARTWORK")
    lock.icon:SetAllPoints()
    lock.icon:SetDesaturated(true)
    lock:SetAlpha(GRIP_A)
    f.lock = lock
    local function applyLock()
        lock.icon:SetTexture(f.locked and LOCK_ICON or UNLOCK_ICON)
        lock:ClearAllPoints()
        if f.locked then
            stop()
            grip:Hide()
            lock:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 4)
        else
            grip:Show()
            lock:SetPoint("RIGHT", grip, "LEFT", -2, 0)
        end
    end
    local function lockTip(self)
        EUI.ShowWidgetTooltip(self, f.locked and EllesmereUI.L("Locked. Click to allow moving and resizing.")
            or EllesmereUI.L("Unlocked. Click to lock size and position."))
    end
    lock:SetScript("OnEnter", function(self) self:SetAlpha(GRIP_HOVER) lockTip(self) end)
    lock:SetScript("OnLeave", function(self) self:SetAlpha(GRIP_A) EUI.HideWidgetTooltip() end)
    function f:SetLocked(v)
        f.locked = v and true or false
        Saved().locked = f.locked or nil
        applyLock()
    end
    lock:SetScript("OnClick", function(self)
        f:SetLocked(not f.locked)
        lockTip(self)
    end)
    f.locked = saved.locked and true or false
    applyLock()

    ---Takes `saved` (another profile's, or a reset one) as the window's own:
    ---its size, position and lock, the defaults where it has none.
    function f:UseSaved(t)
        f.saved = t
        local s = Saved()
        f:SetSize(math.max(s.w or f.defaultW, f.minW), math.max(s.h or f.defaultH, f.minH))
        f:ClearAllPoints()
        if s.x then
            f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", s.x, s.y)
        else
            f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116)
        end
        f.locked = s.locked and true or false
        applyLock()
    end
    return grip
end

-------------------------------------------------------------------------------
--  Window look, as the bag window: scale, strata, background color (with an
--  optional gradient) and opacity. The
--  art follows the bags (Blizzard's rock in their WoW Forever style).
-------------------------------------------------------------------------------
local ROCK = "Interface\\FrameGeneral\\UI-Background-Rock"
local MODERN_ART = MEDIA .. "modern_blizz.png"
UI.DEFAULT_TINT = { r = 0, g = 0, b = 0, a = 0.25 }

local function BagsForeverLook()
    if not EUI.IS_FOREVER then return false end
    local p = EUI._bagsDB and EUI._bagsDB.profile
    local pick = p and p.useForeverStyle
    if pick == nil then return EUI.ForeverLookMajority() and true or false end
    return pick == true
end

function UI.ApplyWindowLook(f, look)
    -- scale around the top-left corner, so the window does not jump
    local scale = look.scale or 1
    if math.abs(f:GetScale() - scale) > 0.001 then
        local left, top, old = f:GetLeft(), f:GetTop(), f:GetScale()
        f:SetScale(scale)
        if left and top and f.saved then
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / scale, top * old / scale)
            f.saved.x, f.saved.y = left * old / scale, top * old / scale
        end
    end
    f:SetFrameStrata(look.strata or "HIGH")
    local o = (look.opacity or 100) / 100
    if BagsForeverLook() then
        f.bgTex:SetTexture(ROCK)
        f.bgTex:SetVertexColor(0.55, 0.55, 0.55)
    else
        f.bgTex:SetTexture(MODERN_ART)
        f.bgTex:SetVertexColor(1, 1, 1)
    end
    f.bgTex:SetAlpha(o)
    -- the tint on top takes the Background Color; with the gradient on, it
    -- runs from that color to the Gradient color, as the bags draw theirs
    local c = look.color or UI.DEFAULT_TINT
    if look.gradient then
        local gc = look.gradientColor
        EUI.Gradient.Solid(f.bgTint, look.gradientDir or "HORIZONTAL", c.r, c.g, c.b, c.a,
            gc and gc.r or 0.20, gc and gc.g or 0.20, gc and gc.b or 0.80, gc and gc.a or c.a)
    else
        EUI.Gradient.Solid(f.bgTint, nil, c.r, c.g, c.b, c.a)
    end
    f.bgTint:SetAlpha(o)
end

-------------------------------------------------------------------------------
--  Buttons: EllesmereUI's MakeStyledButton look; StyleBox gives the same box
--  to buttons that lay out their own text.
-------------------------------------------------------------------------------
---EllesmereUI's button box (fill, PanelPP border, hover) without a label.
function UI.StyleBox(b, colours)
    local c = colours or EUI.WB_COLOURS
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(c[1], c[2], c[3], c[4])
    local PP = EUI.PanelPP
    PP.CreateBorder(b, c[9], c[10], c[11], c[12], 1, "BORDER", 7)
    local function paint(hover)
        local o = (hover and b:IsEnabled()) and 4 or 0
        bg:SetColorTexture(c[1 + o], c[2 + o], c[3 + o], c[4 + o])
        PP.SetBorderColor(b, c[9 + o], c[10 + o], c[11 + o], c[12 + o])
    end
    b:HookScript("OnEnter", function() paint(true) end)
    b:HookScript("OnLeave", function() paint(false) end)
    return bg
end

---The primary button colours: EllesmereUI's fill with an accent border and
---label. Refilled in place on accent changes (the hover scripts read the table).
local function PrimaryColours(t)
    local c = EUI.WB_COLOURS
    local r, g, b = UI.GetAccent()
    t = t or {}
    for i = 1, 8 do t[i] = c[i] end
    t[9], t[10], t[11], t[12] = r, g, b, 0.55
    t[13], t[14], t[15], t[16] = r, g, b, 0.95
    t[17], t[18], t[19], t[20] = r, g, b, 0.85
    t[21], t[22], t[23], t[24] = math.min(r + 0.15, 1), math.min(g + 0.15, 1), math.min(b + 0.15, 1), 1
    return t
end

---Text button. variant "primary" = accent border and label, for a view's main
---action. :SetText/:GetText, :SetEnabled (disabled = faded, unclickable).
function UI.Button(parent, text, width, height, onClick, variant)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 100, height or 22)
    local click = onClick and function() onClick(b) end or nil
    local primary = variant == "primary"
    local colours = primary and PrimaryColours() or EUI.WB_COLOURS
    local _, border, lbl = EUI.MakeStyledButton(b, text or "", primary and 13 or 12, colours, click)
    if primary then
        UI.OnAccent(function()
            PrimaryColours(colours)
            lbl:SetTextColor(colours[17], colours[18], colours[19], colours[20])
            if border and border.SetColor then border:SetColor(colours[9], colours[10], colours[11], colours[12]) end
        end)
    end
    b.label = lbl
    function b:SetText(t) lbl:SetText(t) end
    function b:GetText() return lbl:GetText() end
    function b:GetFontString() return lbl end
    local nativeSetEnabled = b.SetEnabled
    function b:SetEnabled(on)
        nativeSetEnabled(self, on and true or false)
        self:SetAlpha(on and 1 or 0.4)
    end
    function b:Enable() self:SetEnabled(true) end
    function b:Disable() self:SetEnabled(false) end
    return b
end

---Flat tabs with an accent underline, in a window header. onSelect(id) on click.
function UI.Tabs(parent, defs, onSelect)
    local bar = { buttons = {} }
    local prev
    for i, def in ipairs(defs) do
        local b = CreateFrame("Button", nil, parent)
        b:SetHeight(UI.HEADER_H)
        b.text = UI.Text(b, "GameFontNormal", def.label)
        UI.SetFont(b.text, 13)
        b.text:SetPoint("CENTER")
        b:SetWidth(b.text:GetStringWidth() + 24)
        b.line = b:CreateTexture(nil, "OVERLAY")
        b.line:SetHeight(2)
        b.line:SetPoint("BOTTOMLEFT", 4, 0)
        b.line:SetPoint("BOTTOMRIGHT", -4, 0)
        b.line:SetColorTexture(1, 1, 1, 1)
        b:SetScript("OnClick", function() bar:Select(def.id) onSelect(def.id) end)
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 2, 0) end
        b.id = def.id
        b:SetFrameLevel(parent:GetFrameLevel() + 3)
        bar.buttons[i] = b
        prev = b
    end
    function bar:Select(id)
        local r, g, bl = UI.GetAccent()
        for _, b in ipairs(self.buttons) do
            local on = b.id == id
            b.line:SetVertexColor(r, g, bl)
            b.line:SetShown(on)
            b.text:SetTextColor(on and 1 or 0.55, on and 1 or 0.58, on and 1 or 0.62)
        end
        self.selected = id
    end
    function bar:SetPoint(...) self.buttons[1]:SetPoint(...) end
    UI.OnAccent(function() if bar.selected then bar:Select(bar.selected) end end)
    return bar
end

---Checkbox drawn like EllesmereUI's options checkbox: dark box, faint border;
---on, the border takes the accent and an accent square fills the box. The
---button spans box and label; c:Refresh() re-reads get().
function UI.Check(parent, label, get, set)
    local BOX = 18
    local c = CreateFrame("Button", nil, parent)
    c:SetHeight(BOX + 4)

    local box = CreateFrame("Frame", nil, c)
    box:SetSize(BOX, BOX)
    box:SetPoint("LEFT", 0, 0)
    local boxR, boxG, boxB = EUI.CB_BOX_R, EUI.CB_BOX_G, EUI.CB_BOX_B
    local brdA, actBrdA = EUI.CB_BRD_A, EUI.CB_ACT_BRD_A
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    local PP = EUI.PanelPP
    PP.CreateBorder(box, 1, 1, 1, brdA, 1, "BORDER", 7)
    local check = box:CreateTexture(nil, "ARTWORK")
    check:SetPoint("TOPLEFT", 3, -3)
    check:SetPoint("BOTTOMRIGHT", -3, 3)

    c.label = UI.Text(c, "GameFontHighlight", label, "LEFT")
    UI.SetFont(c.label, 12)
    c.label:SetPoint("LEFT", box, "RIGHT", 8, 0)
    c:SetWidth(BOX + 8 + math.ceil(c.label:GetStringWidth()) + 2)

    local hovering = false
    local function Paint()
        local on = get() and true or false
        local r, g, b = UI.GetAccent()
        check:SetColorTexture(r, g, b, 1)
        check:SetShown(on)
        local a = (on or hovering) and 1 or 0.8
        bg:SetColorTexture(boxR, boxG, boxB, on and 1 or a)
        if on then
            PP.SetBorderColor(box, r, g, b, actBrdA * 4)
        else
            PP.SetBorderColor(box, 1, 1, 1, brdA * 4 * a)
        end
        c.label:SetTextColor(a, a, a, on and 1 or a)
    end
    c:SetScript("OnClick", function()
        if c.disabled then return end
        set(not get())
        Paint()
    end)
    ---Greyed out and unclickable; the tooltip says why.
    function c:SetDisabled(flag, reason)
        self.disabled = flag and true or false
        self:SetAlpha(flag and 0.35 or 1)
        self.disabledReason = reason
    end
    c:SetScript("OnEnter", function(self)
        hovering = true
        Paint()
        if self.disabled and self.disabledReason then EUI.ShowWidgetTooltip(self, self.disabledReason) end
    end)
    c:SetScript("OnLeave", function()
        hovering = false
        Paint()
        EUI.HideWidgetTooltip()
    end)
    c.Refresh = Paint
    c.GetChecked = function() return get() and true or false end
    UI.OnAccent(Paint)
    Paint()
    return c
end

-------------------------------------------------------------------------------
--  Inputs: EllesmereUI's bag search look (near-black fill, thin grey border)
-------------------------------------------------------------------------------
---Thin pixel border; returns a method-style setter:
---frame.SetBorderColor = UI.Border(...), then frame:SetBorderColor(r, g, b, a).
function UI.Border(frame, r, g, b, a)
    local PP = EUI.PanelPP
    PP.CreateBorder(frame, r, g, b, a, 1, "OVERLAY", 7)
    return function(_, ...) PP.SetBorderColor(frame, ...) end
end

function UI.StyleInput(f)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(0.02, 0.02, 0.02, 1)
    UI.Border(f, 0.25, 0.25, 0.25, 1)
end

---Single-line input; optional dim placeholder.
function UI.Input(parent, width, numeric, placeholder)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetSize(width, 22)
    e:SetAutoFocus(false)
    e:SetFontObject("ChatFontNormal")
    e.fontSize = 12 -- the autocomplete ghost text matches it
    -- typed names and subjects can be in any alphabet
    if not numeric then UI.Names(e) end
    UI.SetFont(e, e.fontSize)
    e:SetTextInsets(6, 6, 0, 0)
    if numeric then e:SetNumeric(true) end
    UI.StyleInput(e)
    if placeholder then
        e.placeholder = UI.Text(e, "GameFontDisableSmall", placeholder, "LEFT")
        UI.SetFont(e.placeholder, 11)
        e.placeholder:SetPoint("LEFT", 6, 0)
        e.placeholder:SetTextColor(0.4, 0.4, 0.4)
        e:SetScript("OnTextChanged", function(self) self.placeholder:SetShown(self:GetText() == "") end)
    end
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return e
end

---Search box as EllesmereUI's bag search: placeholder, "x" clear button while
---there is text, Esc clears. onChange(text) on every change.
function UI.SearchBox(parent, width, placeholderText, onChange)
    local search = CreateFrame("EditBox", nil, parent)
    search:SetSize(width, 22)
    search:SetAutoFocus(false)
    search:SetFontObject("ChatFontNormal")
    UI.SetFont(search, 12)
    search:SetTextInsets(5, 26, 0, 0)
    UI.StyleInput(search)

    local placeholder = UI.Text(search, "GameFontDisableSmall", placeholderText or EllesmereUI.L("Search..."), "LEFT")
    UI.SetFont(placeholder, 11)
    placeholder:SetPoint("LEFT", search, "LEFT", 5, 0)
    placeholder:SetTextColor(0.4, 0.4, 0.4)
    search.placeholder = placeholder

    local clear = CreateFrame("Button", nil, search)
    clear:SetSize(22, 22)
    clear:SetPoint("RIGHT", search, "RIGHT", 0, 0)
    clear.tex = UI.Text(clear, "GameFontHighlight", "x", "CENTER")
    UI.SetFont(clear.tex, 14)
    clear.tex:SetPoint("CENTER", 0, 1)
    clear.tex:SetTextColor(0.8, 0.8, 0.8)
    clear:SetScript("OnEnter", function(b) b.tex:SetTextColor(1, 1, 1) end)
    clear:SetScript("OnLeave", function(b) b.tex:SetTextColor(0.8, 0.8, 0.8) end)
    clear:Hide()
    clear:SetScript("OnClick", function() search:SetText("") search:ClearFocus() end)
    search.clear = clear

    search:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    search:SetScript("OnTextChanged", function(self)
        local text = self:GetText()
        placeholder:SetShown(text == "")
        clear:SetShown(text ~= "")
        if onChange then onChange(text) end
    end)
    return search
end

---Gold, silver and copper boxes, each followed by its coin, like Blizzard's
---money input. Tab / Shift-Tab move between boxes. onChange(copper) per edit.
local COIN = {
    gold = "Interface\\MoneyFrame\\UI-GoldIcon",
    silver = "Interface\\MoneyFrame\\UI-SilverIcon",
    copper = "Interface\\MoneyFrame\\UI-CopperIcon",
}
function UI.MoneyInput(parent, onChange)
    local m = CreateFrame("Frame", nil, parent)
    m:SetSize(212, 22)
    local order = {}
    local prev
    for _, def in ipairs({ { "gold", 72, 7 }, { "silver", 34, 2 }, { "copper", 34, 2 } }) do
        local key, width, maxLetters = def[1], def[2], def[3]
        local e = CreateFrame("EditBox", nil, m)
        e:SetSize(width, 22)
        e:SetAutoFocus(false)
        e:SetNumeric(true)
        e:SetMaxLetters(maxLetters)
        e:SetJustifyH("RIGHT")
        e:SetFontObject("ChatFontNormal")
        UI.SetFont(e, 12)
        e:SetTextInsets(4, 4, 0, 0)
        UI.StyleInput(e)
        if prev then e:SetPoint("LEFT", prev.icon, "RIGHT", 8, 0) else e:SetPoint("LEFT", 0, 0) end
        e.icon = m:CreateTexture(nil, "ARTWORK")
        e.icon:SetSize(13, 13)
        e.icon:SetPoint("LEFT", e, "RIGHT", 3, 0)
        e.icon:SetTexture(COIN[key])
        e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        e:SetScript("OnTextChanged", function() if onChange then onChange(m:GetCopper()) end end)
        m[key] = e
        order[#order + 1] = e
        prev = e
    end
    for i, e in ipairs(order) do
        e:SetScript("OnTabPressed", function()
            local step = IsShiftKeyDown() and -1 or 1
            local nextBox = order[(i - 1 + step) % #order + 1]
            nextBox:SetFocus()
            nextBox:HighlightText()
        end)
    end
    function m:GetCopper()
        local g = tonumber(self.gold:GetText()) or 0
        local s = tonumber(self.silver:GetText()) or 0
        local c = tonumber(self.copper:GetText()) or 0
        return g * 10000 + s * 100 + c
    end
    function m:SetCopper(v)
        v = math.max(math.floor(v or 0), 0)
        local g, s, c = math.floor(v / 10000), math.floor(v / 100) % 100, v % 100
        self.gold:SetText(g > 0 and tostring(g) or "")
        self.silver:SetText(s > 0 and tostring(s) or "")
        self.copper:SetText(c > 0 and tostring(c) or "")
    end
    function m:Clear() self:SetCopper(0) end
    return m
end

-------------------------------------------------------------------------------
--  List: pooled fixed-height rows over a data array, wheel scrolling, a thin
--  thumb. UI.List(parent, rowHeight, createRow(row), updateRow(row, item, i))
-------------------------------------------------------------------------------
function UI.List(parent, rowHeight, createRow, updateRow)
    local list = CreateFrame("Frame", nil, parent)
    list.rows, list.data, list.offset = {}, {}, 0
    list:EnableMouseWheel(true)
    -- rows keep their height: the last one is cut at the bottom edge
    list:SetClipsChildren(true)

    local thumb = list:CreateTexture(nil, "OVERLAY")
    thumb:SetWidth(3)
    thumb:SetColorTexture(1, 1, 1, 0.35)
    thumb:SetPoint("TOPRIGHT")

    local function fullCount()
        return math.max(math.floor(list:GetHeight() / rowHeight), 1)
    end

    function list:Refresh()
        local full = fullCount()
        local n = math.max(math.ceil(self:GetHeight() / rowHeight), 1)
        local maxOffset = math.max(#self.data - full, 0)
        self.offset = math.min(math.max(self.offset, 0), maxOffset)
        -- scrolled to the end: the last item sits on the bottom edge and the
        -- top row is the one cut, so no blank part-row is left under it
        local gap = self:GetHeight() - full * rowHeight
        local first, top = self.offset, 0
        if self.offset > 0 and self.offset == maxOffset and gap > 0.5 then
            first, top = self.offset - 1, rowHeight - gap
        end
        for i = 1, n do
            local row = self.rows[i]
            if not row then
                row = CreateFrame("Button", nil, self)
                row:SetPoint("RIGHT", -6, 0)
                row.hl = row:CreateTexture(nil, "BACKGROUND")
                row.hl:SetAllPoints()
                row.hl:SetColorTexture(1, 1, 1, 0.04)
                row.hl:Hide()
                row:SetScript("OnEnter", function(r) r.hl:Show() end)
                row:SetScript("OnLeave", function(r) r.hl:Hide() end)
                row.sep = row:CreateTexture(nil, "BACKGROUND")
                row.sep:SetHeight(1)
                row.sep:SetPoint("BOTTOMLEFT")
                row.sep:SetPoint("BOTTOMRIGHT")
                row.sep:SetColorTexture(1, 1, 1, 0.05)
                createRow(row)
                self.rows[i] = row
            end
            row:SetHeight(rowHeight)
            row:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight + top)
            local item = self.data[first + i]
            if item then
                row.item = item
                updateRow(row, item, first + i)
                row:Show()
            else
                row.item = nil
                row:Hide()
            end
        end
        for i = n + 1, #self.rows do self.rows[i]:Hide() end
        if #self.data > full then
            local h = self:GetHeight()
            thumb:SetHeight(math.max(h * full / #self.data, 12))
            thumb:SetPoint("TOPRIGHT", 0, -(h - thumb:GetHeight()) * (self.offset / maxOffset))
            thumb:Show()
        else
            thumb:Hide()
        end
    end

    function list:SetData(data)
        self.data = data or {}
        self:Refresh()
    end

    list:SetScript("OnMouseWheel", function(self, delta)
        self.offset = self.offset - delta * 3
        self:Refresh()
    end)
    list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
    return list
end

-------------------------------------------------------------------------------
--  Item slot: dark square, icon, stack count, rarity border.
--  b:SetItem(texture, count, itemID, quality)
-------------------------------------------------------------------------------
---Border colour for an item quality: Uncommon and up, as Blizzard's buttons.
function UI.QualityColor(quality)
    if not quality or quality < 2 then return nil end
    local r, g, b = C_Item.GetItemQualityColor(quality)
    if r then return r, g, b end
end

function UI.ItemSlot(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(0.02, 0.02, 0.02, 1)
    b.SetBorderColor = UI.Border(b, 0.25, 0.25, 0.25, 1)
    -- icon and hover right inside the 1px border, as the bag slots
    b.icon = b:CreateTexture(nil, "OVERLAY", nil, 1)
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.count = UI.Text(b, "NumberFontNormal", "", "RIGHT")
    b.count:SetDrawLayer("OVERLAY", 2)
    b.count:SetPoint("BOTTOMRIGHT", -3, 3)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints(b.icon)
    b.hl:SetColorTexture(1, 1, 1, 0.12)
    function b:SetItem(texture, count, itemID, quality)
        if not texture and itemID then texture = C_Item.GetItemIconByID(itemID) end
        self.icon:SetTexture(texture)
        self.count:SetText((count or 1) > 1 and count or "")
        if not quality and itemID then quality = C_Item.GetItemQualityByID(itemID) end
        local r, g, bl = UI.QualityColor(texture and quality)
        if r then self:SetBorderColor(r, g, bl, 1) else self:SetBorderColor(0.25, 0.25, 0.25, 1) end
    end
    return b
end

-------------------------------------------------------------------------------
--  Misc
-------------------------------------------------------------------------------
function UI.Separator(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetHeight(1)
    t:SetColorTexture(1, 1, 1, 0.08)
    return t
end

---Small coloured type badge ("SOLD", "BOUGHT", ...).
function UI.Badge(parent)
    local b = CreateFrame("Frame", nil, parent)
    b:SetSize(64, 16)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.text = UI.Text(b, "GameFontNormalTiny", "", "CENTER")
    b.text:SetPoint("CENTER")
    function b:Set(label, r, g, bl)
        self.text:SetText(label)
        self.text:SetTextColor(r, g, bl)
        self.bg:SetColorTexture(r, g, bl, 0.15)
    end
    return b
end

---Money with coin icons; short drops the copper from amounts of a gold or more.
function UI.Money(copper, short)
    if not copper then return "|cff808080-|r" end
    copper = math.floor(copper + 0.5)
    local neg = copper < 0
    if neg then copper = -copper end
    if short and copper >= 10000 then copper = copper - copper % 100 end
    local s = C_CurrencyInfo.GetCoinTextureString(copper)
    return neg and ("-" .. s) or s
end
