if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Mail_Window.lua -- the mailbox window: Inbox (quick-open per mail kind,
--  the mail list, a mail read in a popup or in place) and Send.
--
--  Blizzard's MailFrame stays open under a hidden parent (MailUI.TakeOver),
--  so the mailbox session and the bags behave as with the default window.
--  Nothing here clicks Blizzard's tabs or shows its
--  inbox or send frames: right-click attaching only needs the client told
--  that the send screen is up (SetSendMailShowing), which Blizzard resets on
--  its own; a hook puts it back while our Send page shows.
-------------------------------------------------------------------------------
local ns = select(2, ...)
local EUI = EllesmereUI

local UI, Inbox, Opener, Send, Book = ns.UI, ns.Inbox, ns.MailOpener, ns.MailSend, ns.AddressBook
local Money = UI.Money

local MailUI = {}
ns.MailUI = MailUI

local WIDTH, HEIGHT = 720, 550
local MIN_WIDTH, MIN_HEIGHT = 380, 330  -- the inbox's floor; the Send page asks for more (LayoutNameButtons)
-- Narrow layout below this window width: the title gives way to the tabs,
-- the quick buttons take two rows, inbox columns drop while the subject is
-- squeezed, and the Send page stacks its attachments under the message.
local NARROW_W = 600
local SUBJECT_MIN = 150       -- the inbox subject column keeps at least this
-- the inbox columns given up first as the window narrows
local DROP_ORDER = { "type", "items", "take", "gold", "left" }
local ROW_PAD = 6           -- inbox rows start this far in (room for the open-mail bar)
local GOLD_W = 96
local MINI_ICONS = 5          -- attachment icons per list row
local MAX_RECEIVE = ATTACHMENTS_MAX_RECEIVE or 16
local POPUP_W, POPUP_H = 380, 470
local INVOICE_W, INVOICE_LINE = 280, 18
local LETTER_ICON = "Interface\\Icons\\INV_Letter_15"

local RED = "|cffff7b72"
local DIM = "|cff6e7781"
local GREY = "|cff8b949e"

-- optional inbox columns, in menu order
MailUI.COLUMNS = {
    { id = "type",  label = EllesmereUI.L("Type") },
    { id = "items", label = EllesmereUI.L("Items") },
    { id = "gold",  label = EllesmereUI.L("Gold") },
    { id = "left",  label = EllesmereUI.L("Time Left") },
    { id = "take",  label = EllesmereUI.L("Take Button") },
}
local QUICK = {
    { id = "all",     label = EllesmereUI.L("Open All") },
    { id = "sale",    label = EllesmereUI.L("Sales") },
    { id = "buy",     label = EllesmereUI.L("Buys") },
    { id = "cancel",  label = EllesmereUI.L("Cancelled") },
    { id = "expired", label = EllesmereUI.L("Expired") },
    { id = "other",   label = EllesmereUI.L("Other") },
}

local frame, tabs, popup
local pages = {}
local detailMail
local quietHide = false     -- hiding our window without closing the mailbox
local refreshQueued = false

local function P() return ns.P() end

local function InGroup(groupId, m)
    if groupId == "all" then return true end
    if groupId == "other" then return m.type == "other" or m.type == "cod" end
    return m.type == groupId
end

-------------------------------------------------------------------------------
--  Blizzard's mailbox: open but never seen, as Bags does with BankFrame
-------------------------------------------------------------------------------
local hooked = false

local function WantSendShowing()
    return frame and frame:IsShown() and tabs.selected == "send" or false
end

local function InstallHooks()
    if hooked then return end
    hooked = true
    -- the client forgets the send screen whenever Blizzard's mailbox thinks
    -- its inbox is up; keep it while our Send page shows
    hooksecurefunc("SetSendMailShowing", function(on)
        if not on and WantSendShowing() then SetSendMailShowing(true) end
    end)
end

-- MailFrame goes under a hidden parent, once, while it is hidden: it still
-- counts as shown, so the mailbox session (MailFrame_Show, its CloseMail
-- check, the bags, the inbox) runs as with Blizzard's window, but it is never
-- seen and takes no clicks. MailFrame has no OnShow, and its OnHide (CloseMail)
-- never runs unseen: our window ends the session itself (CloseMail on hide).
-- Its panel layout also names no area, so ShowUIPanel shows it plainly and
-- it holds no panel slot (a profession or the character pane stays put).
local hiddenParent
local takenOver, waiting = false, false
function MailUI.TakeOver()
    if takenOver then return end
    if not MailFrame then
        -- Blizzard's mailbox loads on demand: before its first show
        if EventUtil and EventUtil.ContinueOnAddOnLoaded and not waiting then
            waiting = true
            EventUtil.ContinueOnAddOnLoaded("Blizzard_MailFrame", function()
                waiting = false
                MailUI.TakeOver()
            end)
        end
        return
    end
    if MailFrame:IsShown() then
        -- a /reload at an open mailbox: that session ends (the mailbox opens
        -- again with a click), and the frame is taken once it has hidden
        if not waiting then
            waiting = true
            MailFrame:HookScript("OnHide", function()
                waiting = false
                C_Timer.After(0, MailUI.TakeOver)
            end)
        end
        CloseMail()
        return
    end
    takenOver = true
    hiddenParent = CreateFrame("Frame")
    hiddenParent:Hide()
    MailFrame:SetParent(hiddenParent)
    MailFrame:SetAttribute("UIPanelLayout-defined", true)
    MailFrame:SetAttribute("UIPanelLayout-area", nil)
end

-------------------------------------------------------------------------------
--  Shared bits
-------------------------------------------------------------------------------
local QueueRefresh -- below

---"Returns to sender in 3 days" / "Deleted in 5 hours".
local function ExpiryText(m)
    local d = m.daysLeft or 0
    local when
    if d >= 1 then
        local n = math.floor(d)
        when = n == 1 and EllesmereUI.L("1 day") or EllesmereUI.Lf("%d days", n)
    else
        local n = math.max(math.floor(d * 24), 0)
        if n < 1 then when = EllesmereUI.L("less than an hour")
        elseif n == 1 then when = EllesmereUI.L("1 hour")
        else when = EllesmereUI.Lf("%d hours", n) end
    end
    if m.expiresTo == "returned" then return EllesmereUI.Lf("Returns to sender in %s", when) end
    return EllesmereUI.Lf("Deleted in %s", when)
end

---Attachment tooltip, by link (works with Blizzard's mail window unseen).
local function ShowInboxItemTooltip(owner, index, slot)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local link = GetInboxItemLink(index, slot)
    if link then GameTooltip:SetHyperlink(link) else GameTooltip:SetInboxItem(index, slot) end
    GameTooltip:Show()
end

local ShowDetail -- below

---Row click, as Blizzard's inbox: the mail auto-loot modifier (Shift by
---default) takes everything; COD is never paid that way. A plain click reads.
local function RowClick(m)
    if not m then return end
    if IsModifiedClick("MAILAUTOLOOTTOGGLE") then
        if m.cod > 0 then return end
        if Inbox.IsOpenable(m, false) and not Opener.IsRunning() then
            Opener.TakeOne(m)
            return
        end
    end
    ShowDetail(m)
end

-------------------------------------------------------------------------------
--  Inbox page
-------------------------------------------------------------------------------
local function CreateQuickButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(48)
    UI.StyleBox(b)
    b.label = UI.Text(b, "GameFontNormal", "", "LEFT")
    b.label:SetPoint("TOPLEFT", 8, -7)
    b.label:SetTextColor(1, 1, 1)
    b.count = UI.Text(b, "GameFontHighlightSmall", "", "LEFT")
    b.count:SetPoint("TOPLEFT", b.label, "BOTTOMLEFT", 0, -3)
    b.count:SetTextColor(0.6, 0.63, 0.67)
    b.gold = UI.Text(b, "GameFontHighlightSmall", "", "LEFT")
    b.gold:SetPoint("TOPLEFT", b.count, "BOTTOMLEFT", 0, -2)
    -- three lines centred as a block, whether the third shows or not
    function b:LayoutText()
        local line = self.count:GetStringHeight()
        if not line or line <= 0 then line = 10 end
        local h = self.label:GetStringHeight() + 3 + line + 2 + line
        self.label:SetPoint("TOPLEFT", 8, -math.floor((self:GetHeight() - h) / 2 + 0.5))
    end
    return b
end

local CreateDetail -- below

local function CreateInboxPage(parent)
    local page = CreateFrame("Frame", nil, parent)
    page:SetPoint("TOPLEFT", 10, -UI.CONTENT_TOP)
    page:SetPoint("BOTTOMRIGHT", -10, UI.FOOTER_H + 8)

    -- quick-open buttons under the list, sharing the width in whole pixels
    page.quick = {}
    for i, def in ipairs(QUICK) do
        local b = CreateQuickButton(page)
        b.label:SetText(def.label)
        b:SetScript("OnClick", function() Opener.Start(def.id) end)
        b.groupId = def.id
        page.quick[i] = b
    end
    -- one row of six; two rows of three on a narrow window
    page.quickRows = 1
    local function LayoutQuick(width)
        local gap, total = 6, #QUICK
        local rows = width < NARROW_W - 20 and 2 or 1
        local n = math.ceil(total / rows)
        local avail = math.floor(width + 0.5) - gap * (n - 1)
        local bw, extra = math.floor(avail / n), avail % n
        for i, b in ipairs(page.quick) do
            local col, row = (i - 1) % n, math.floor((i - 1) / n)
            local x = col * (bw + gap) + math.min(col, extra)
            b:ClearAllPoints()
            b:SetWidth(bw + (col < extra and 1 or 0))
            b:SetPoint("BOTTOMLEFT", x, (rows - 1 - row) * (48 + gap))
        end
        page.quickRows = rows
    end
    LayoutQuick(WIDTH - 20)

    -- columns: the right-hand ones sit at fixed distances from the right edge,
    -- so extra width goes to the subject; hidden ones give their room back
    -- page.cols: the columns shown, the chosen ones less those a narrow
    -- window drops (DROP_ORDER) to keep SUBJECT_MIN for the subject
    page.layoutVer = 0
    -- the right-hand columns' widths; they sit in the chosen order, placed
    -- from the right edge leftwards
    local COL_W = { items = 110, gold = GOLD_W, left = 34, take = 80 }
    local function Order()
        local order, seen = {}, {}
        for _, id in ipairs(P().columnOrder or {}) do
            if COL_W[id] and not seen[id] then order[#order + 1] = id; seen[id] = true end
        end
        for _, id in ipairs({ "items", "gold", "left", "take" }) do
            if not seen[id] then order[#order + 1] = id end
        end
        return order
    end
    local function Place(cols)
        local lay = {}
        local order = Order()
        local x = -4
        for i = #order, 1, -1 do
            local id = order[i]
            if cols[id] then lay[id] = x - COL_W[id]; x = lay[id] - 4 end
        end
        lay.subjectRight = x - 4
        lay.iconX = ROW_PAD + (cols.type and 70 or 0)
        lay.subjectLeft = lay.iconX + 26
        return lay
    end
    function page.ComputeLayout(width)
        width = width or page:GetWidth()
        if not width or width <= 0 then width = WIDTH - 20 end
        local cols = {}
        for k, v in pairs(P().columns) do cols[k] = v end
        local lay = Place(cols)
        for _, id in ipairs(DROP_ORDER) do
            if width - 6 + lay.subjectRight - lay.subjectLeft >= SUBJECT_MIN then break end
            if cols[id] then
                cols[id] = false
                lay = Place(cols)
            end
        end
        page.cols, page.lay = cols, lay
        page.layoutVer = page.layoutVer + 1
    end
    page.ComputeLayout()

    local bar = CreateFrame("Frame", nil, page)
    bar:SetPoint("TOPLEFT", 0, 2)
    bar:SetPoint("TOPRIGHT", 0, 2)
    bar:SetHeight(18)
    page.headerBar = bar
    local function HeaderText(text, justify)
        return UI.Text(bar, "GameFontDisableSmall", text, justify or "LEFT")
    end
    bar.type = HeaderText(EllesmereUI.L("TYPE"))
    bar.type:SetPoint("TOPLEFT", ROW_PAD, -2)
    bar.type:SetWidth(70)
    bar.subject = HeaderText(EllesmereUI.L("SUBJECT"))
    bar.items = HeaderText(EllesmereUI.L("ITEMS"))
    bar.items:SetWidth(110)
    bar.gold = HeaderText(EllesmereUI.L("GOLD"), "RIGHT")
    bar.gold:SetWidth(GOLD_W)
    bar.left = HeaderText(EllesmereUI.L("LEFT"), "RIGHT")
    bar.left:SetWidth(34)
    local sep = UI.Separator(bar)
    sep:SetPoint("TOPLEFT", 0, -16)
    sep:SetPoint("TOPRIGHT", 0, -16)
    -- the rows end 6px short of the list edge (scroll thumb); the headers match
    function page.LayoutHeaders()
        local lay = page.lay
        bar.type:SetShown(page.cols.type and true or false)
        bar.subject:ClearAllPoints()
        bar.subject:SetPoint("TOPLEFT", lay.subjectLeft, -2)
        bar.subject:SetPoint("TOPRIGHT", bar, "TOPRIGHT", lay.subjectRight - 6, -2)
        for _, id in ipairs({ "items", "gold", "left" }) do
            local fs = bar[id]
            fs:ClearAllPoints()
            if lay[id] then fs:SetPoint("TOPLEFT", bar, "TOPRIGHT", lay[id] - 6, -2) end
            fs:SetShown(lay[id] ~= nil)
        end
    end
    page.LayoutHeaders()

    local function LayoutRow(row)
        local lay = page.lay
        row.layoutVer = page.layoutVer
        row.icon:ClearAllPoints()
        row.icon:SetPoint("LEFT", lay.iconX, 0)
        row.subject:ClearAllPoints()
        row.subject:SetPoint("TOPLEFT", lay.subjectLeft, -3)
        row.subject:SetPoint("TOPRIGHT", row, "TOPRIGHT", lay.subjectRight, -3)
        for k, s in ipairs(row.mini) do
            s:ClearAllPoints()
            s:SetPoint("LEFT", row, "RIGHT", (lay.items or 0) + (k - 1) * 22, 0)
        end
        row.more:ClearAllPoints()
        row.more:SetPoint("LEFT", row, "RIGHT", (lay.items or 0) + (MINI_ICONS - 1) * 22 + 2, 0)
        row.gold:ClearAllPoints()
        row.gold:SetPoint("LEFT", row, "RIGHT", lay.gold or 0, 0)
        row.left:ClearAllPoints()
        row.left:SetPoint("LEFT", row, "RIGHT", lay.left or 0, 0)
        -- the button at the right of its column's room
        row.take:ClearAllPoints()
        row.take:SetPoint("RIGHT", row, "RIGHT", (lay.take or 0) + COL_W.take, 0)
    end

    page.list = UI.List(page, 32, function(row)
        -- the mail being read: an accent bar and tint (two identical mails
        -- tell apart which one is open)
        row.selBg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        row.selBg:SetAllPoints()
        row.selBg:Hide()
        row.selBar = row:CreateTexture(nil, "ARTWORK")
        row.selBar:SetPoint("TOPLEFT")
        row.selBar:SetPoint("BOTTOMLEFT")
        row.selBar:SetWidth(2)
        row.selBar:Hide()
        row.badge = UI.Badge(row)
        row.badge:SetPoint("LEFT", ROW_PAD, 0)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(22, 22)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.subject = UI.Text(row, "GameFontHighlight", "", "LEFT", true)
        row.sender = UI.Text(row, "GameFontDisableSmall", "", "LEFT", true)
        row.sender:SetPoint("TOPLEFT", row.subject, "BOTTOMLEFT", 0, -2)
        row.sender:SetPoint("TOPRIGHT", row.subject, "BOTTOMRIGHT", 0, -2)
        -- attachments as small icons with their own tooltips; a click reads the mail
        row.mini = {}
        for k = 1, MINI_ICONS do
            local s = UI.ItemSlot(row, 20)
            UI.SetFont(s.count, 9)
            s.count:SetPoint("BOTTOMRIGHT", 0, 0)
            s:SetScript("OnEnter", function(self)
                row.hl:Show()
                local m = row.item
                if m and self.slot then ShowInboxItemTooltip(self, m.index, self.slot) end
            end)
            s:SetScript("OnLeave", function() row.hl:Hide() GameTooltip:Hide() end)
            s:SetScript("OnClick", function() RowClick(row.item) end)
            row.mini[k] = s
        end
        row.more = UI.Text(row, "GameFontDisableSmall", "", "LEFT")
        row.gold = UI.Text(row, "GameFontHighlightSmall", "", "RIGHT")
        row.gold:SetWidth(GOLD_W)
        row.left = UI.Text(row, "GameFontHighlightSmall", "", "RIGHT")
        row.left:SetWidth(34)
        -- the time left tells what happens when it runs out
        row.leftHit = CreateFrame("Button", nil, row)
        row.leftHit:SetPoint("TOPLEFT", row.left, "TOPLEFT", 0, 6)
        row.leftHit:SetPoint("BOTTOMRIGHT", row.left, "BOTTOMRIGHT", 0, -6)
        row.leftHit:SetScript("OnEnter", function(self)
            row.hl:Show()
            if row.item then EUI.ShowWidgetTooltip(self, ExpiryText(row.item)) end
        end)
        row.leftHit:SetScript("OnLeave", function() row.hl:Hide() EUI.HideWidgetTooltip() end)
        row.leftHit:SetScript("OnClick", function() RowClick(row.item) end)
        row.take = UI.Button(row, EllesmereUI.L("Take"), 56, 20, function()
            local m = row.item
            if not m then return end
            if m.type == "cod" then MailUI.PayCOD(m) return end
            Opener.TakeOne(m, not Opener.TakeDeletes())
        end)
        UI.Tip(row.take, function()
            local m = row.item
            if not m then return end
            if m.type == "cod" then return EllesmereUI.L("Pay the C.O.D. and take the items") end
            return Opener.TakeDeletes() and EllesmereUI.L("Take everything and delete the mail") or EllesmereUI.L("Take everything")
        end)
        row:RegisterForClicks("LeftButtonUp")
        row:SetScript("OnClick", function(r) RowClick(r.item) end)
    end, function(row, m)
        if row.layoutVer ~= page.layoutVer then LayoutRow(row) end
        local open = detailMail ~= nil and detailMail.id == m.id
        if open then
            local r, g, b = UI.GetAccent()
            row.selBg:SetColorTexture(r, g, b, 0.10)
            row.selBar:SetColorTexture(r, g, b, 1)
        end
        row.selBg:SetShown(open)
        row.selBar:SetShown(open)
        local cols = page.cols
        local t = Inbox.TYPE_BY_ID[m.type]
        row.badge:Set(m.pendingSale and EllesmereUI.L("PENDING") or t.badge, unpack(t.color))
        row.badge:SetShown(cols.type)
        row.gold:SetShown(cols.gold)
        row.left:SetShown(cols.left)
        row.leftHit:SetShown(cols.left)
        row.icon:SetTexture(m.icon)
        row.icon:SetDesaturated(m.wasRead) -- read mail goes grey, as in Blizzard's inbox
        row.subject:SetText(m.subject ~= "" and m.subject or EllesmereUI.L("(no subject)"))
        row.sender:SetText(m.sender)
        local att = m.attachments or {}
        -- more than fit: the last spot becomes "+N"
        local icons = #att > MINI_ICONS and (MINI_ICONS - 1) or #att
        for k, s in ipairs(row.mini) do
            local a = cols.items and k <= icons and att[k]
            if a then
                s.slot = a.slot
                s:SetItem(a.texture, a.count, a.id, a.quality)
                s:Show()
            else
                s.slot = nil
                s:Hide()
            end
        end
        row.more:SetText(cols.items and #att > MINI_ICONS and ("+" .. (#att - icons)) or "")
        if m.cod > 0 then
            row.gold:SetText(RED .. EllesmereUI.L("COD") .. "|r " .. Money(m.cod, true))
        else
            row.gold:SetText(m.money > 0 and Money(m.money, true) or (DIM .. "-|r"))
        end
        local d = m.daysLeft
        row.left:SetText(d >= 1 and (math.floor(d) .. EllesmereUI.L("d")) or (math.max(math.floor(d * 24), 0) .. EllesmereUI.L("h")))
        if d < 3 then row.left:SetTextColor(1, 0.48, 0.45) else row.left:SetTextColor(0.55, 0.58, 0.62) end
        local c = m.wasRead and 0.77 or 1
        row.subject:SetTextColor(c, c, c)
        row.take:SetText(m.type == "cod" and EllesmereUI.L("Pay") or EllesmereUI.L("Take"))
        -- nothing to take (a plain letter): no button
        local takeable = m.type == "cod" or Inbox.IsOpenable(m, false)
        row.take:SetShown(cols.take and takeable)
        row.take:SetEnabled(m.type == "cod" or not Opener.IsRunning())
    end)
    page.list:SetPoint("TOPLEFT", 0, -18)
    page.empty = UI.Text(page.list, "GameFontNormalLarge", EllesmereUI.L("No mail"), "CENTER")
    page.empty:SetPoint("CENTER", 0, 8)
    page.empty:SetTextColor(0.55, 0.58, 0.62)
    UI.SetFont(page.empty, 16)
    page.empty:Hide()
    local lsep = UI.Separator(page)
    -- without the quick buttons the list takes their room
    function page.ApplyQuick()
        local show = P().showQuick
        for _, b in ipairs(page.quick) do b:SetShown(show) end
        local bottom = show and (page.quickRows * 54 + 2) or 0
        page.list:SetPoint("BOTTOMRIGHT", 0, bottom)
        lsep:ClearAllPoints()
        lsep:SetPoint("BOTTOMLEFT", 0, bottom - 2)
        lsep:SetPoint("BOTTOMRIGHT", 0, bottom - 2)
        lsep:SetShown(show)
    end
    page.ApplyQuick()

    -- run from the window's size changes, whichever tab shows (a hidden
    -- page gets none of its own)
    function page.Relayout()
        local w = parent:GetWidth() - 20
        local rows = page.quickRows
        LayoutQuick(w)
        if rows ~= page.quickRows then page.ApplyQuick() end
        page.ComputeLayout(w)
        page.LayoutHeaders()
        page.list:Refresh()
    end

    -- footer band: what this visit collected, the opener's progress, Stop
    local foot = CreateFrame("Frame", nil, page)
    foot:SetAllPoints(parent.footer)
    page.collected = UI.Text(foot, "GameFontHighlightSmall", "", "LEFT")
    page.collected:SetPoint("LEFT", 10, 0)
    UI.SetFont(page.collected, 11)
    page.stop = UI.Button(page, EllesmereUI.L("Stop"), 56, 20, function() Opener.Stop() end)
    page.stop:SetPoint("LEFT", page.collected, "RIGHT", 10, 0)

    CreateDetail(page)
    return page
end

-------------------------------------------------------------------------------
--  One mail: invoice, text, attachments, actions; in a popup beside the
--  window (as Blizzard's Open Mail) or over the list
-------------------------------------------------------------------------------
-- The mail being read, as the inbox holds it now (nil once it is gone).
local function LiveDetail()
    return detailMail and Inbox.Current(detailMail)
end

local function FindSame(mails, old)
    local best
    for _, m in ipairs(mails) do
        -- the very mail (identical ones differ by their order in the id)
        if m.id == old.id then return m end
    end
    for _, m in ipairs(mails) do
        if m.sender == old.sender and m.subject == old.subject then
            if m.index == old.index then return m end
            best = best or m
        end
    end
    return best
end

local function CloseDetail()
    detailMail = nil
    local page = pages.inbox
    if page then
        page.detail:Hide()
        page.list:Show()
        page.headerBar:Show()
        page.list:Refresh() -- the open mark goes
    end
    if popup then popup:Hide() end
end

local function UsePopup() return P().popup ~= false end

local function GetPopup()
    if popup then return popup end
    popup = UI.Window("EllesmereUIMailOpenMail", POPUP_W, POPUP_H, EllesmereUI.L("Mail"), LETTER_ICON)
    popup:SetParent(frame)
    popup:SetClampedToScreen(false)
    popup.drag:EnableMouse(false) -- moves with the mail window
    popup.footer:Hide()
    popup.close:SetScript("OnClick", CloseDetail)
    popup:SetScript("OnHide", function() if detailMail then CloseDetail() end end)
    return popup
end

-- right of the window, or left of it where the screen ends
local function PlacePopup(p)
    p:ClearAllPoints()
    local right, scale = frame:GetRight(), frame:GetEffectiveScale()
    local screen = UIParent:GetRight() * UIParent:GetEffectiveScale()
    if right and (right + POPUP_W + 6) * scale > screen then
        p:SetPoint("TOPRIGHT", frame, "TOPLEFT", -6, 0)
    else
        p:SetPoint("TOPLEFT", frame, "TOPRIGHT", 6, 0)
    end
    local look = P().look
    UI.ApplyWindowLook(p, { scale = 1, opacity = look.opacity, strata = look.strata, color = look.color,
        gradient = look.gradient, gradientDir = look.gradientDir, gradientColor = look.gradientColor })
    p:SetFrameLevel(frame:GetFrameLevel() + 10)
end

local function DockDetail(d, inPopup)
    d:ClearAllPoints()
    d.badge:ClearAllPoints()
    if inPopup then
        local p = GetPopup()
        d:SetParent(p)
        d:SetPoint("TOPLEFT", 12, -(UI.HEADER_H + 8))
        d:SetPoint("BOTTOMRIGHT", -12, 4)
        d:SetFrameLevel(p:GetFrameLevel() + 5)
        d.back:Hide()
        d.badge:SetPoint("TOPLEFT", 0, -4)
    else
        local page = pages.inbox
        d:SetParent(page)
        d:SetPoint("TOPLEFT", page.list, "TOPLEFT", 0, 18)
        d:SetPoint("BOTTOMRIGHT", page.list, "BOTTOMRIGHT")
        d:SetFrameLevel(page.list:GetFrameLevel() + 5)
        d.back:Show()
        d.badge:SetPoint("LEFT", d.back, "RIGHT", 10, 0)
    end
end

---The auction invoice as a tally: label left, amount right, the auction
---house cut in red, a rule, the total. Returns its height (0 = no invoice).
local function LayoutInvoice(d, index)
    local inv = d.invoice
    for _, l in ipairs(inv.lines) do l.label:Hide() l.value:Hide() end
    inv.rule:Hide()
    local kind, itemName, playerName, bid, _, deposit, cut = GetInboxInvoiceInfo(index)
    if not kind then inv:Hide() return 0 end

    local n, y = 0, 0
    local function Line(label, value, red, total)
        n = n + 1
        local l = inv.lines[n]
        if not l then
            l = { label = UI.Text(inv, "GameFontHighlight", "", "LEFT"), value = UI.Text(inv, "GameFontHighlight", "", "RIGHT") }
            l.value:SetWidth(INVOICE_W - 120)
            inv.lines[n] = l
        end
        l.label:ClearAllPoints()
        l.label:SetPoint("TOPLEFT", 0, -y)
        l.value:ClearAllPoints()
        l.value:SetPoint("TOPRIGHT", 0, -y)
        l.label:SetText(label)
        if total then l.label:SetTextColor(1, 0.82, 0) else l.label:SetTextColor(0.55, 0.58, 0.62) end
        l.value:SetText(value)
        if red then l.value:SetTextColor(1, 0.42, 0.42) else l.value:SetTextColor(1, 1, 1) end
        l.label:Show() l.value:Show()
        y = y + INVOICE_LINE
    end
    local function Rule()
        y = y + 2
        inv.rule:ClearAllPoints()
        inv.rule:SetPoint("TOPLEFT", 0, -y)
        inv.rule:SetPoint("TOPRIGHT", 0, -y)
        inv.rule:Show()
        y = y + 6
    end

    if itemName then Line(EllesmereUI.L("Item"), itemName) end
    if kind == "seller" or kind == "seller_temp_invoice" then
        if playerName then Line(EllesmereUI.L("Buyer"), playerName) end
        y = y + 6
        if bid then Line(EllesmereUI.L("Sale price"), Money(bid)) end
        if deposit and deposit > 0 then Line(EllesmereUI.L("Deposit"), Money(deposit)) end
        if cut and cut > 0 then Line(EllesmereUI.L("Auction House cut"), "-" .. Money(cut), true) end
        if bid then
            Rule()
            Line(kind == "seller_temp_invoice" and EllesmereUI.L("Amount pending") or EllesmereUI.L("Amount received"),
                Money(bid + (deposit or 0) - (cut or 0)), false, true)
        end
    elseif kind == "buyer" then
        if playerName then Line(EllesmereUI.L("Seller"), playerName) end
        if bid then
            Rule()
            Line(EllesmereUI.L("Amount paid"), Money(bid), false, true)
        end
    end
    inv:SetHeight(y)
    inv:Show()
    return y
end

local function UpdateDetail(m)
    local d = pages.inbox.detail
    detailMail = m
    local t = Inbox.TYPE_BY_ID[m.type]
    d.badge:Set(m.pendingSale and EllesmereUI.L("PENDING") or t.badge, unpack(t.color))
    d.subject:SetText(m.subject ~= "" and m.subject or EllesmereUI.L("(no subject)"))
    d.sender:SetText(m.sender .. "  " .. DIM .. "-|r  " .. ExpiryText(m))

    -- reading the text marks the mail read, as opening it in Blizzard's window
    local body, _, _, isTakeable, isInvoice = GetInboxText(m.index)
    local invoiceH = LayoutInvoice(d, m.index)
    d.body:ClearAllPoints()
    if invoiceH > 0 then
        d.body:SetPoint("TOPLEFT", d.invoice, "BOTTOMLEFT", 0, -14)
    else
        d.body:SetPoint("TOPLEFT", d.sender, "BOTTOMLEFT", 0, -14)
    end
    d.body:SetPoint("RIGHT", -10, 0)
    if body and body ~= "" then
        d.body:SetText(body)
    else
        d.body:SetText(invoiceH > 0 and "" or (DIM .. EllesmereUI.L("(no text)") .. "|r"))
    end

    if m.cod > 0 then
        d.money:SetText(RED .. EllesmereUI.L("COD") .. "|r " .. Money(m.cod))
    else
        d.money:SetText("")
    end

    -- bottom block, built upwards from the action buttons: attachment rows,
    -- the enclosed gold, the label, the COD line
    local y = 40
    -- a permanent copy of the letter, while the text can be taken
    local letter = isTakeable and not isInvoice and not m.textCreated and body and body ~= "" and true or false
    d.letter:SetShown(letter)
    if letter then
        d.letter:ClearAllPoints()
        d.letter:SetPoint("BOTTOMLEFT", 0, y)
    end
    local x0 = letter and 40 or 0
    local width = d:GetWidth()
    if not width or width <= 0 then width = UsePopup() and (POPUP_W - 24) or 560 end
    local perRow = math.max(1, math.floor((width - x0 + 4) / 40))
    local present = {}
    for a = 1, MAX_RECEIVE do
        local name, itemID, texture, count, quality = GetInboxItem(m.index, a)
        if name then
            d.slots[a]:SetItem(texture, count, itemID, quality)
            present[#present + 1] = d.slots[a]
        else
            d.slots[a]:Hide()
        end
    end
    local rows = math.max(1, math.ceil(#present / perRow))
    for k, slot in ipairs(present) do
        local r, c = math.floor((k - 1) / perRow), (k - 1) % perRow
        slot:ClearAllPoints()
        slot:SetPoint("BOTTOMLEFT", x0 + c * 40, y + (rows - 1 - r) * 40)
        slot:Show()
    end
    if #present > 0 or letter then y = y + rows * 40 end
    local hasGold = m.cod == 0 and m.money > 0
    if hasGold then
        d.gold.slot.icon:SetTexture(C_CurrencyInfo.GetCoinIcon(m.money))
        d.gold.amount:SetText(Money(m.money))
        d.gold:ClearAllPoints()
        d.gold:SetPoint("BOTTOMLEFT", 0, y)
        d.gold:Show()
        y = y + 40
    else
        d.gold:Hide()
    end
    local block = #present > 0 or letter or hasGold
    if block then
        d.attachLabel:ClearAllPoints()
        d.attachLabel:SetPoint("BOTTOMLEFT", 0, y)
        if #present > 0 then
            d.attachLabel:SetText(EllesmereUI.Lf("ATTACHMENTS - %d", #present))
        else
            d.attachLabel:SetText(hasGold and EllesmereUI.L("ATTACHMENTS") or EllesmereUI.L("LETTER"))
        end
        y = y + 16
    end
    d.attachLabel:SetShown(block)
    d.money:ClearAllPoints()
    if d.money:GetText() ~= "" then
        y = y + 6
        d.money:SetPoint("BOTTOMLEFT", 0, y)
        y = y + d.money:GetStringHeight()
    end
    d.body:SetPoint("BOTTOM", d, "BOTTOM", 0, y + 12)

    d.takeAll:SetShown(Inbox.IsOpenable(m, false))
    d.takeAll:SetEnabled(not Opener.IsRunning())
    d.cod:SetShown(m.cod > 0)
    -- reply and return only for mail from players
    local fromPlayer = (m.type == "other" or m.type == "cod") and not m.isGM and not m.pendingSale
    d.reply:SetShown(fromPlayer and m.canReply)
    local canDelete = InboxItemCanDelete(m.index)
    d.returnBtn:SetShown(fromPlayer and not canDelete)
    -- only empty mail can be deleted here: nothing is lost by accident
    d.delete:SetShown(canDelete and m.money == 0 and m.numItems == 0)
end

ShowDetail = function(m)
    local page = pages.inbox
    local inPopup = UsePopup()
    DockDetail(page.detail, inPopup)
    if inPopup then
        page.list:Show()
        page.headerBar:Show()
        PlacePopup(popup)
        popup:Show()
    else
        page.list:Hide()
        page.headerBar:Hide()
    end
    page.detail:Show()
    UpdateDetail(m)
    page.list:Refresh() -- the open mark moves to this mail
end

local function CreateDetailSlot(parent, a)
    local b = UI.ItemSlot(parent, 36)
    b:SetScript("OnEnter", function(self)
        if detailMail then ShowInboxItemTooltip(self, detailMail.index, a) end
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function()
        -- one item from a COD mail would be paid for without a prompt
        local m = LiveDetail()
        if m and m.cod == 0 then TakeInboxItem(m.index, a) end
    end)
    return b
end

CreateDetail = function(page)
    local d = CreateFrame("Frame", nil, page)
    d:EnableMouse(true)
    d:Hide()
    page.detail = d

    d.back = UI.Button(d, EllesmereUI.L("Back"), 64, 20, CloseDetail)
    d.back:SetPoint("TOPLEFT", 0, -2)
    d.badge = UI.Badge(d)

    d.subject = UI.Text(d, "GameFontNormalLarge", "", "LEFT", true)
    d.subject:SetPoint("TOPLEFT", 0, -32)
    d.subject:SetPoint("RIGHT", 0, 0)
    d.subject:SetTextColor(1, 1, 1)
    d.sender = UI.Text(d, "GameFontDisableSmall", "", "LEFT", true)
    d.sender:SetPoint("TOPLEFT", d.subject, "BOTTOMLEFT", 0, -4)

    d.slots = {}
    for a = 1, MAX_RECEIVE do d.slots[a] = CreateDetailSlot(d, a) end

    d.letter = UI.ItemSlot(d, 36)
    d.letter:SetItem("Interface\\Icons\\INV_Misc_Note_01")
    d.letter:Hide()
    UI.Tip(d.letter, MAIL_LETTER_TOOLTIP)
    d.letter:SetScript("OnClick", function()
        if detailMail then TakeInboxTextItem(detailMail.index) end
    end)

    -- the gold as an attachment: a coin slot, "Enclosed amount" and the whole
    -- sum beside it; a click takes it
    d.gold = CreateFrame("Button", nil, d)
    d.gold:SetSize(220, 36)
    d.gold:Hide()
    d.gold.slot = UI.ItemSlot(d.gold, 36)
    d.gold.slot:SetPoint("LEFT")
    d.gold.slot:EnableMouse(false)
    d.gold.label = UI.Text(d.gold, "GameFontDisableSmall", EllesmereUI.L("Enclosed amount"), "LEFT")
    d.gold.label:SetPoint("TOPLEFT", d.gold.slot, "TOPRIGHT", 8, -3)
    d.gold.amount = UI.Text(d.gold, "GameFontHighlight", "", "LEFT")
    d.gold.amount:SetPoint("BOTTOMLEFT", d.gold.slot, "BOTTOMRIGHT", 8, 3)
    local hl = d.gold:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(d.gold.slot.icon)
    hl:SetColorTexture(1, 1, 1, 0.12)
    UI.Tip(d.gold, EllesmereUI.L("Click to take the gold"))
    d.gold:SetScript("OnClick", function()
        local m = LiveDetail()
        if m and m.cod == 0 and m.money > 0 then TakeInboxMoney(m.index) end
    end)
    d.attachLabel = UI.Text(d, "GameFontDisableSmall", "", "LEFT")
    d.money = UI.Text(d, "GameFontHighlight", "", "LEFT")
    d.money:SetWordWrap(true)

    d.invoice = CreateFrame("Frame", nil, d)
    d.invoice:SetPoint("TOPLEFT", d.sender, "BOTTOMLEFT", 0, -14)
    d.invoice:SetSize(INVOICE_W, 1)
    d.invoice.lines = {}
    d.invoice.rule = d.invoice:CreateTexture(nil, "ARTWORK")
    d.invoice.rule:SetHeight(1)
    d.invoice.rule:SetColorTexture(1, 1, 1, 0.25)
    d.invoice:Hide()

    d.body = UI.Text(d, "GameFontHighlight", "", "LEFT", true)
    d.body:SetJustifyV("TOP")
    d.body:SetWordWrap(true)
    d.body:SetSpacing(2)

    -- Take All keeps the mail being read
    d.takeAll = UI.Button(d, EllesmereUI.L("Take All"), 90, 22, function()
        if detailMail then Opener.TakeOne(detailMail, true) end
    end)
    d.takeAll:SetPoint("BOTTOMLEFT", 0, 6)
    d.cod = UI.Button(d, EllesmereUI.L("Pay COD..."), 90, 22, function() if detailMail then MailUI.PayCOD(detailMail) end end)
    d.cod:SetPoint("BOTTOMLEFT", 0, 6)
    d.reply = UI.Button(d, EllesmereUI.L("Reply"), 80, 22, function()
        if detailMail then MailUI.Reply(detailMail.sender, detailMail.subject) end
    end)
    d.reply:SetPoint("BOTTOMLEFT", 98, 6)
    d.returnBtn = UI.Button(d, EllesmereUI.L("Return"), 80, 22, function()
        local m = LiveDetail()
        if m then ReturnInboxItem(m.index) end
        CloseDetail()
    end)
    d.returnBtn:SetPoint("BOTTOMLEFT", 186, 6)
    d.delete = UI.Button(d, EllesmereUI.L("Delete"), 80, 22, function()
        local m = LiveDetail()
        if m then DeleteInboxItem(m.index) end
        CloseDetail()
    end)
    d.delete:SetPoint("BOTTOMRIGHT", 0, 6)

end

-- The header's mail count, shown on the inbox while it fits between the tabs
-- and the search box.
local function FitInfo()
    local info = frame and frame.info
    if not info then return end
    local last = tabs.buttons[#tabs.buttons]
    -- the search box's left edge from its width (just set) and the close button
    local close = frame.close:GetLeft()
    local left, right = last and last:GetRight(), close and (close - 14 - frame.search:GetWidth())
    local fits = left and right and (right - 12 - left - 12) >= info:GetStringWidth()
    info:SetShown(tabs.selected ~= "send" and (fits or not left) and true or false)
end

local function MailCount(n)
    return n == 1 and EllesmereUI.L("1 mail") or EllesmereUI.Lf("%d mails", n)
end

local function RefreshInbox()
    local page = pages.inbox
    local mails, shown, total = Inbox.Scan()
    local running = Opener.IsRunning()

    for _, b in ipairs(page.quick) do
        local count, gold, items, paid = 0, 0, 0, 0
        for _, m in ipairs(mails) do
            if InGroup(b.groupId, m) and Inbox.IsOpenable(m, false) then
                count = count + 1
                gold = gold + m.money
                items = items + m.numItems
                paid = paid + (m.paid or 0)
            end
        end
        b.count:SetText(MailCount(count))
        -- gold to collect; else what the purchases cost, in red; else the items
        if gold > 0 then
            b.gold:SetText("+" .. Money(gold, true))
            b.gold:SetTextColor(1, 1, 1)
        elseif paid > 0 then
            b.gold:SetText("-" .. Money(paid, true))
            b.gold:SetTextColor(1, 0.42, 0.42)
        else
            b.gold:SetText(items > 0 and EllesmereUI.Lf("%d items", items) or "")
            b.gold:SetTextColor(1, 1, 1)
        end
        b:LayoutText()
        local a = count > 0 and 1 or 0.4
        b.label:SetAlpha(a) b.count:SetAlpha(a) b.gold:SetAlpha(a)
        b:SetEnabled(count > 0 and not running)
    end

    page.stop:SetShown(running)
    local t = Opener.totals
    local collected = EllesmereUI.Lf("Collected %s - %d items - %d mails", Money(t.money, true), t.items, t.mails)
    local status = Opener.status
    page.collected:SetText(status ~= "" and (status .. "  " .. DIM .. "-|r  " .. collected) or collected)

    local query = strtrim(frame.search:GetText() or "")
    local visible = mails
    if query ~= "" then
        visible = {}
        for _, m in ipairs(mails) do
            if Inbox.Matches(m, query) then visible[#visible + 1] = m end
        end
        frame.info:SetText(EllesmereUI.Lf("%d of %d match", #visible, #mails))
    elseif total > shown then
        frame.info:SetText(EllesmereUI.Lf("%d of %d shown", shown, total))
    else
        frame.info:SetText(MailCount(shown))
    end
    FitInfo()
    page.list:SetData(visible)
    page.empty:SetText(query ~= "" and EllesmereUI.L("No mail matches your search") or EllesmereUI.L("No mail"))
    page.empty:SetShown(#visible == 0)
    if detailMail and page.detail:IsShown() then
        local same = FindSame(mails, detailMail)
        if same then UpdateDetail(same) else CloseDetail() end
    end
end

-------------------------------------------------------------------------------
--  Send page
-------------------------------------------------------------------------------
local function CreateSendSlot(parent, index)
    local b = UI.ItemSlot(parent, 40)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then Send.ClearSlot(index) else Send.ClickSlot(index) end
    end)
    b:SetScript("OnReceiveDrag", function() Send.ClickSlot(index) end)
    b:SetScript("OnDragStart", function() Send.ClickSlot(index) end)
    b:SetScript("OnEnter", function(self)
        if not GetSendMailItem(index) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetSendMailItem(index)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local NAME_BUTTONS = 8
-- the Send page's rows of name buttons (Quick Name Buttons), in their first order
local NAME_ROWS = { "alts", "recent", "friends" }

local function CreateSendPage(parent)
    local page = CreateFrame("Frame", nil, parent)
    page:Hide()
    page:SetPoint("TOPLEFT", 10, -UI.CONTENT_TOP)
    page:SetPoint("BOTTOMRIGHT", -10, UI.FOOTER_H + 8)

    local function Label(text, x, y)
        local fs = UI.Text(page, "GameFontDisableSmall", text, "LEFT")
        fs:SetPoint("TOPLEFT", x, y)
        return fs
    end

    Label(EllesmereUI.L("RECIPIENT"), 2, 0)
    page.to = UI.Input(page, 192, false)
    page.to:SetPoint("TOPLEFT", 2, -16)
    Book.AttachAutocomplete(page.to)
    page.bookButton = UI.Button(page, "", 24, 22, function()
        Book.Toggle(page, page.to, function(name) page.to:SetText(name) page.to:ClearFocus() end, page.bookButton)
    end)
    page.bookButton:SetPoint("LEFT", page.to, "RIGHT", 4, 0)
    local icon = page.bookButton:CreateTexture(nil, "OVERLAY")
    icon:SetSize(16, 16)
    icon:SetPoint("CENTER")
    icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    UI.Tip(page.bookButton, EllesmereUI.L("Recipient book: recent recipients, alts, friends and guild"))

    page.subjectLabel = Label(EllesmereUI.L("SUBJECT (optional)"), 250, 0)
    -- filled from the attachments as they change (RefreshSend), as Blizzard's
    page.subject = UI.Input(page, 300, false)
    page.subject:SetPoint("TOPLEFT", 250, -16)
    page.subject:SetPoint("RIGHT", page, "RIGHT", -4, 0)

    -- alt and recent name buttons: as many as fit; wider where names carry a
    -- surname. A row with no names is left out, and the page closes up: the
    -- rest of it hangs from page.lower.
    page.nameFit = NAME_BUTTONS
    -- the rows in the order Quick Name Buttons sets; a row it does not list
    -- yet goes last
    local function RowOrder()
        local cfg = P().nameRows
        local order, seen = {}, {}
        for _, id in ipairs(cfg and cfg.order or {}) do
            if page.rows[id] and not seen[id] then order[#order + 1] = id; seen[id] = true end
        end
        for _, id in ipairs(NAME_ROWS) do
            if not seen[id] then order[#order + 1] = id end
        end
        return order
    end
    function page.LayoutNameButtons()
        local bw = EUI.IS_FOREVER and 124 or 80  -- WoW Forever names carry a surname
        page.nameFit = math.max(1, math.min(NAME_BUTTONS, math.floor((page:GetWidth() + 6) / (bw + 6))))
        local y = -48
        for _, id in ipairs(RowOrder()) do
            local r = page.rows[id]
            local label, buttons, shown = r.label, r.buttons, r.shown
            label:SetShown(shown)
            if shown then
                label:SetPoint("TOPLEFT", 2, y)
                for i = 1, NAME_BUTTONS do
                    local b = buttons[i]
                    b:SetWidth(bw)
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", 2 + (i - 1) * (bw + 6), y - 16)
                end
                y = y - 44
            end
        end
        page.lower:SetPoint("TOPLEFT", 0, y - 4)
        page.lower:SetPoint("TOPRIGHT", 0, y - 4)
        page.rowsY = y
        -- the window's width decides (the page's own size lags while it is hidden)
        local narrow = page:GetParent():GetWidth() < NARROW_W
        -- the recipient box gives up width to the subject on a narrow page
        local toW = narrow and math.max(math.floor((page:GetParent():GetWidth() - 20 - 58) / 2), 100) or 192
        page.to:SetWidth(toW)
        page.subjectLabel:SetPoint("TOPLEFT", toW + 58, 0)
        page.subject:SetPoint("TOPLEFT", toW + 58, -16)
        -- below the message: the attachments beside it, or under it when narrow
        if page.box then
            page.box:SetPoint("TOPRIGHT", page.lower, "TOPRIGHT", narrow and -4 or -304, -16)
            page.attachLabel:ClearAllPoints()
            if narrow then
                page.attachLabel:SetPoint("TOPLEFT", page.lower, "TOPLEFT", 2, -112)
            else
                page.attachLabel:SetPoint("TOPLEFT", page.lower, "TOPRIGHT", -284, 0)
            end
            for i, b in ipairs(page.slots) do
                local col, row = (i - 1) % 6, math.floor((i - 1) / 6)
                b:ClearAllPoints()
                if narrow then
                    b:SetPoint("TOPLEFT", page.lower, "TOPLEFT", 2 + col * 46, -130 - row * 46)
                else
                    b:SetPoint("TOPLEFT", page.lower, "TOPRIGHT", -284 + col * 46, -18 - row * 46)
                end
            end
            -- the amount and the Send button; on a narrow page the Send Money /
            -- C.O.D. switch goes under the amount
            page.amountTop:SetPoint("TOPLEFT", page.lower, "TOPLEFT", 0, narrow and -228 or -122)
            page.sendMoneyCheck:ClearAllPoints()
            if narrow then
                page.sendMoneyCheck:SetPoint("TOPLEFT", page.amount, "BOTTOMLEFT", 0, -8)
            else
                page.sendMoneyCheck:SetPoint("LEFT", page.amount, "RIGHT", 24, 0)
            end
            page.sendButton:SetPoint("TOPLEFT", page.amountTop, "TOPLEFT", 2, narrow and -86 or -56)
        end
        page.FitWindow()
    end
    -- The window keeps room for the whole Send page, down to the Send button.
    -- The narrow layout is taller, so the width gives way to the height rather
    -- than the other way round: a window too short for it stops at NARROW_W
    -- while resizing (no jump), and a narrow one keeps the narrow layout's
    -- height. Run from the window's own size changes too, whichever tab shows.
    function page.FitWindow()
        local win = page:GetParent()
        local rest = UI.CONTENT_TOP + (4 - (page.rowsY or -48)) + UI.FOOTER_H + 8 + 6
        local wideH = math.max(MIN_HEIGHT, rest + 122 + 56 + 26)
        local narrowH = math.max(MIN_HEIGHT, rest + 228 + 86 + 26)
        local narrow = win:GetWidth() < NARROW_W
        win.minH = narrow and narrowH or wideH
        win.minW = win:GetHeight() >= narrowH and MIN_WIDTH or NARROW_W
        -- a size from elsewhere (a profile, a reset): grown to fit
        if win:GetHeight() < win.minH then win:SetHeight(win.minH) end
        if narrow ~= page.narrow then
            page.narrow = narrow
            page.LayoutNameButtons()
        end
    end
    local function NameButtons()
        local list = {}
        for i = 1, NAME_BUTTONS do
            local b = UI.Button(page, "", 80, 20)
            -- a name in any alphabet: a label of ours in a font family (the
            -- styled button's own label already has its one face)
            local name = UI.Text(b, "GameFontHighlight", "", "CENTER", true)
            UI.SetFont(name, 12)
            name:SetPoint("LEFT", 4, 0)
            name:SetPoint("RIGHT", -4, 0)
            b.label:Hide()
            function b:SetText(t) name:SetText(t) end
            function b:GetText() return name:GetText() end
            function b:GetFontString() return name end
            b:SetScript("OnClick", function(self) page.to:SetText(self.name) end)
            list[i] = b
        end
        return list
    end
    page.rows = {
        alts    = { label = Label(EllesmereUI.L("ALTS"), 2, -48), buttons = NameButtons(), shown = false },
        recent  = { label = Label(EllesmereUI.L("RECENT"), 2, -92), buttons = NameButtons(), shown = false },
        friends = { label = Label(EllesmereUI.L("FRIENDS"), 2, -136), buttons = NameButtons(), shown = false },
    }
    page.lower = CreateFrame("Frame", nil, page)
    page.lower:SetHeight(1)
    page.LayoutNameButtons()
    page:SetScript("OnSizeChanged", function()
        local before = page.nameFit
        page.LayoutNameButtons()
        if page.nameFit ~= before and page:IsShown() then QueueRefresh() end
    end)

    page.attachLabel = UI.Text(page, "GameFontDisableSmall", "", "LEFT")
    page.attachLabel:SetPoint("TOPLEFT", page.lower, "TOPRIGHT", -284, 0)
    page.slots = {}
    for i = 1, Send.MAX_ATTACH do
        local b = CreateSendSlot(page, i)
        local col, row = (i - 1) % 6, math.floor((i - 1) / 6)
        b:SetPoint("TOPLEFT", page.lower, "TOPRIGHT", -284 + col * 46, -18 - row * 46)
        page.slots[i] = b
    end

    Label(EllesmereUI.L("MESSAGE"), 2, 0):SetPoint("TOPLEFT", page.lower, "TOPLEFT", 2, 0)
    local box = CreateFrame("Frame", nil, page)
    box:SetPoint("TOPLEFT", page.lower, "TOPLEFT", 2, -16)
    box:SetPoint("TOPRIGHT", page.lower, "TOPRIGHT", -304, -16)
    box:SetHeight(88)
    UI.StyleInput(box)
    page.box = box
    local sf = CreateFrame("ScrollFrame", nil, box)
    sf:SetPoint("TOPLEFT", 6, -5)
    sf:SetPoint("BOTTOMRIGHT", -6, 5)
    local body = CreateFrame("EditBox", nil, sf)
    body:SetMultiLine(true)
    body:SetAutoFocus(false)
    body:SetFontObject("ChatFontNormal")
    UI.SetFont(UI.Names(body), 12)
    body:SetWidth(382)
    body:SetMaxLetters(500)
    box:SetScript("OnSizeChanged", function(_, w) body:SetWidth(math.max(w - 14, 50)) end)
    sf:SetScrollChild(body)
    body:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    body:SetScript("OnTextChanged", function(self) ScrollingEdit_OnTextChanged(self, sf) end)
    -- the caret kept in view as it moves (no per-frame update)
    body:SetScript("OnCursorChanged", function(_, _, y, _, h)
        local top, height = sf:GetVerticalScroll(), sf:GetHeight()
        local caretTop = -y
        if caretTop < top then
            sf:SetVerticalScroll(caretTop)
        elseif caretTop + h > top + height then
            sf:SetVerticalScroll(math.max(caretTop + h - height, 0))
        end
    end)
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() body:SetFocus() end)
    page.body = body

    -- one amount with a Send Money / C.O.D. switch, as Blizzard's send screen
    page.amountTop = CreateFrame("Frame", nil, page)
    page.amountTop:SetSize(1, 1)
    page.amountTop:SetPoint("TOPLEFT", page.lower, "TOPLEFT", 0, -122)
    Label(EllesmereUI.L("AMOUNT"), 2, 0):SetPoint("TOPLEFT", page.amountTop, "TOPLEFT", 2, 0)
    page.amount = UI.MoneyInput(page, function() if page.UpdateCost then page.UpdateCost() end end)
    page.amount:SetPoint("TOPLEFT", page.amountTop, "TOPLEFT", 2, -16)
    page.moneyMode = "money"
    local function ModeCheck(text, mode)
        return UI.Check(page, text, function() return page.moneyMode == mode end, function()
            page.moneyMode = mode
            page.sendMoneyCheck:Refresh()
            page.codCheck:Refresh()
            page.UpdateCost()
        end)
    end
    page.sendMoneyCheck = ModeCheck(EllesmereUI.L("Send Money"), "money")
    page.sendMoneyCheck:SetPoint("LEFT", page.amount, "RIGHT", 24, 0)
    page.codCheck = ModeCheck(EllesmereUI.L("C.O.D."), "cod")
    page.codCheck:SetPoint("LEFT", page.sendMoneyCheck, "RIGHT", 18, 0)

    page.sendButton = UI.Button(page, EllesmereUI.L("Send"), 120, 26, function()
        local amount = page.amount:GetCopper()
        local cod = page.moneyMode == "cod" and amount or 0
        local money = page.moneyMode == "cod" and 0 or amount
        page.to:AcceptSuggestion() -- the name shown is the name sent
        local ok, err = Send.Send(page.to:GetText(), page.subject:GetText(), money, cod, page.body:GetText())
        page.result:SetText(ok and EllesmereUI.L("Sending...") or (RED .. err .. "|r"))
    end, "primary")
    page.sendButton:SetPoint("TOPLEFT", page.amountTop, "TOPLEFT", 2, -56)
    page.clearButton = UI.Button(page, EllesmereUI.L("Clear"), 80, 26, function()
        Send.ClearAll()
        page.to:SetText("")
        page.to:ClearFocus()
        page.subject:SetText("")
        page.body:SetText("")
        page.amount:Clear()
        page.result:SetText("")
    end)
    page.clearButton:SetPoint("LEFT", page.sendButton, "RIGHT", 8, 0)
    page.result = UI.Text(page, "GameFontHighlightSmall", "", "LEFT")
    page.result:SetPoint("LEFT", page.clearButton, "RIGHT", 12, 0)

    -- postage (and the total when sending gold) on the footer band
    local foot = CreateFrame("Frame", nil, page)
    foot:SetAllPoints(parent.footer)
    page.cost = UI.Text(foot, "GameFontHighlightSmall", "", "LEFT")
    page.cost:SetPoint("LEFT", 10, 0)
    UI.SetFont(page.cost, 11)
    function page.UpdateCost()
        local postage = Send.Postage()
        local sending = page.moneyMode == "money" and page.amount:GetCopper() or 0
        local short = postage + sending > GetMoney()
        local label = short and RED or GREY
        local text = label .. EllesmereUI.L("Postage") .. "|r  " .. Money(postage)
        if sending > 0 then text = text .. "     " .. label .. EllesmereUI.L("Total") .. "|r  " .. Money(postage + sending) end
        page.cost:SetText(text)
    end

    page.LayoutNameButtons() -- the narrow / wide placement, now that every piece exists
    return page
end

local function SetNameButtons(buttons, names, fit)
    for i, b in ipairs(buttons) do
        local entry = i <= fit and names[i]
        if entry then
            b.name = entry.name
            b:SetText(Book.ClassColorName(entry.name, entry.class))
            b:Show()
        else
            b:Hide()
        end
    end
end

local function RefreshSend()
    local page = pages.send
    page.UpdateCost()
    -- each row can be turned off (the address book lists the same names);
    -- one with no names is left out
    local cfg = P().nameRows or {}
    local names = {}
    for _, id in ipairs(NAME_ROWS) do
        local on = cfg[id]
        if on == nil then on = id ~= "friends" end
        names[id] = on and Book.Section(id) or {}
        page.rows[id].shown = #names[id] > 0
    end
    page.LayoutNameButtons()
    for _, id in ipairs(NAME_ROWS) do
        local r = page.rows[id]
        SetNameButtons(r.buttons, names[id], r.shown and page.nameFit or 0)
    end
    for i, b in ipairs(page.slots) do
        local a = Send.GetAttachment(i)
        b:SetItem(a and a.texture, a and a.count or 0, a and a.id, a and a.quality)
    end
    local attached = Send.NumAttachments()
    -- the subject follows the attachments while it is empty or still the one
    -- they gave; a subject the player typed stays
    local itemSubject = Send.ItemSubject()
    local typed = page.subject:GetText() or ""
    if (typed == "" or typed == page.itemSubject) and typed ~= itemSubject then
        page.subject:SetText(itemSubject)
    end
    page.itemSubject = itemSubject
    page.attachLabel:SetText(EllesmereUI.Lf("ATTACHMENTS - %d / %d", attached, Send.MAX_ATTACH))

    -- C.O.D. needs an item, and a server that offers it: the server says so
    -- (C_Mail.IsCODEnabled; off on WoW Forever for now), so turning it on
    -- there needs no update here. A client without that call: Blizzard's own
    -- C.O.D. button hidden means off.
    local codOff
    if C_Mail and C_Mail.IsCODEnabled then
        codOff = not C_Mail.IsCODEnabled()
    else
        codOff = SendMailCODButton and not SendMailCODButton:IsShown()
    end
    local reason
    if codOff then
        reason = COD_DISABLED or EllesmereUI.L("Cash on Delivery is currently disabled.")  -- Blizzard's own string where the client has it
    elseif attached == 0 then
        reason = EllesmereUI.L("Attach an item to send C.O.D.")
    end
    page.codCheck:SetDisabled(reason ~= nil, reason)
    if reason and page.moneyMode == "cod" then
        page.moneyMode = "money"
        page.sendMoneyCheck:Refresh()
        page.codCheck:Refresh()
    end
end

-------------------------------------------------------------------------------
--  Window
-------------------------------------------------------------------------------
local function Refresh()
    refreshQueued = false
    if not frame or not frame:IsShown() then return end
    if tabs.selected == "send" then RefreshSend() else RefreshInbox() end
end

QueueRefresh = function()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.05, Refresh)
end

local function SelectTab(id)
    tabs:Select(id)
    pages.inbox:SetShown(id == "inbox")
    pages.send:SetShown(id == "send")
    frame.search:SetShown(id == "inbox")
    FitInfo()
    if id ~= "send" then Book.Hide() end
    -- right-click on a bag item attaches only while the client thinks the send screen is up
    SetSendMailShowing(id == "send")
    Refresh()
end

local function ApplyLook()
    if not frame then return end
    UI.ApplyWindowLook(frame, P().look)
    if popup and popup:IsShown() then PlacePopup(popup) end
end

local function CreateWindow()
    frame = UI.Window("EllesmereUIMailFrame", WIDTH, HEIGHT, EllesmereUI.L("Mailbox"), LETTER_ICON, P().window)
    UI.MakeResizable(frame, MIN_WIDTH, MIN_HEIGHT, WIDTH, HEIGHT)

    tabs = UI.Tabs(frame.header, { { id = "inbox", label = EllesmereUI.L("Inbox") }, { id = "send", label = EllesmereUI.L("Send") } }, SelectTab)
    tabs:SetPoint("LEFT", frame.title, "RIGHT", 16, 0)

    frame.search = UI.SearchBox(frame.header, 170, EllesmereUI.L("Search..."), QueueRefresh)
    frame.search:SetPoint("RIGHT", frame.close, "LEFT", -14, 0)
    frame.search:SetFrameLevel(frame.header:GetFrameLevel() + 3)
    -- narrow: the tabs take the title's place, the search box what is left
    local function FitHeader()
        local narrow = frame:GetWidth() < NARROW_W
        frame.title:SetShown(not narrow)
        tabs:SetPoint("LEFT", narrow and (frame.icon or frame.header) or frame.title, "RIGHT", narrow and 10 or 16, 0)
    end
    -- the search box takes the room between the tabs and the close button,
    -- once their places are laid out (see the resize hook below)
    local function FitSearch()
        local last = tabs.buttons[#tabs.buttons]
        local left, right = last:GetRight(), frame.close:GetLeft()
        if left and right then
            frame.search:SetWidth(math.max(80, math.min(170, right - 14 - left - 12)))
        end
    end
    frame:HookScript("OnSizeChanged", FitHeader)
    -- the window's minimum size follows the Send page, even while it is hidden
    local function FitPages()
        if pages.inbox then pages.inbox.Relayout() end
        if pages.send then pages.send.FitWindow() end
    end
    frame:HookScript("OnSizeChanged", FitPages)
    frame:HookScript("OnShow", FitPages)
    frame:HookScript("OnShow", FitHeader)
    frame:HookScript("OnShow", function() C_Timer.After(0, function() FitSearch() FitInfo() end) end)
    frame.info = UI.Text(frame.header, "GameFontDisableSmall", "", "RIGHT")
    frame.info:SetPoint("RIGHT", frame.search, "LEFT", -12, 0)
    -- the mail count gives way to the tabs and the search box on narrow windows
    -- measured a frame later: the tabs and the search box only take their
    -- new places once this resize is laid out
    local fitQueued
    frame:HookScript("OnSizeChanged", function()
        if fitQueued then return end
        fitQueued = true
        C_Timer.After(0, function() fitQueued = false FitSearch() FitInfo() end)
    end)

    pages.inbox = CreateInboxPage(frame)
    pages.send = CreateSendPage(frame)

    frame:HookScript("OnShow", ApplyLook)
    UI.OnAccent(ApplyLook)
    ApplyLook()

    frame:SetScript("OnHide", function()
        SetSendMailShowing(false)
        Opener.Stop()
        CloseDetail()
        Book.Hide()
        if quietHide then return end
        -- closing our window closes the mailbox
        if ns.IsMailOpen() then CloseMail() end
    end)
end

local function HideQuietly()
    if frame and frame:IsShown() then
        quietHide = true
        frame:Hide()
        quietHide = false
    end
end

function MailUI.Show()
    if not frame then CreateWindow() end
    InstallHooks()
    frame:Show()
    SelectTab("inbox") -- a mailbox always opens at the inbox, as Blizzard's
end

---Pays a C.O.D. mail after a confirmation, as Blizzard's own C.O.D. prompt:
---taking an item from it pays the charge, and the rest is then free.
function MailUI.PayCOD(m)
    local first = m and m.cod > 0 and m.attachments and m.attachments[1]
    if not first then return end
    EllesmereUI:ShowConfirmPopup({
        title       = EllesmereUI.L("Pay C.O.D."),
        message     = EllesmereUI.Lf("Pay %s to %s and take the attached items?", Money(m.cod), m.sender),
        confirmText = EllesmereUI.L("Pay"),
        cancelText  = EllesmereUI.L("Cancel"),
        onConfirm   = function()
            -- the mail may have moved meanwhile: the same one (and charge), found again
            local same = Inbox.Current(m)
            local item = same and same.cod == m.cod and same.attachments and same.attachments[1]
            if item then TakeInboxItem(same.index, item.slot) end
        end,
    })
end

---The Send page, addressed back to `to`.
function MailUI.Reply(to, subject)
    if not frame then return end
    SelectTab("send")
    pages.send.to:SetText(to or "")
    subject = subject or ""
    if subject ~= "" and not subject:lower():find("^re:") then subject = "RE: " .. subject end
    pages.send.subject:SetText(subject)
end

ns:On("MAIL_SHOW", MailUI.Show)
ns:On("MAIL_CLOSED", HideQuietly)
ns:On("MAIL_INBOX_UPDATE", QueueRefresh)
ns:On("BAG_UPDATE_DELAYED", QueueRefresh)
ns:On("PLAYER_MONEY", QueueRefresh)
ns:Listen("OPENER_CHANGED", QueueRefresh)
ns:Listen("SEND_CHANGED", QueueRefresh)
ns:Listen("SEND_RESULT", function(ok, message)
    if not frame then return end
    local page = pages.send
    page.result:SetText((ok and "|cff4fe0a6" or RED) .. message .. "|r")
    if ok then
        page.subject:SetText("")
        page.body:SetText("")
        page.amount:Clear()
    end
    QueueRefresh()
end)

-------------------------------------------------------------------------------
--  Settings (the options page calls these through ns.Apply / MailUI)
-------------------------------------------------------------------------------
---True when this column is the only one shown (it cannot go).
function MailUI.IsLastColumn(id)
    local cols = P().columns
    if not cols[id] then return false end
    for _, c in ipairs(MailUI.COLUMNS) do
        if c.id ~= id and cols[c.id] then return false end
    end
    return true
end

function MailUI.SetColumn(id, on)
    if not on and MailUI.IsLastColumn(id) then return end
    P().columns[id] = on and true or false
    MailUI.Apply()
end

---Profile change, reset or an option: everything re-read.
function MailUI.Apply()
    Book.Invalidate() -- the sort order may have changed
    if not frame then return end
    if frame.saved ~= P().window then frame:UseSaved(P().window) end
    local page = pages.inbox
    page.ComputeLayout()
    page.LayoutHeaders()
    page.ApplyQuick()
    if detailMail then CloseDetail() end
    ApplyLook()
    QueueRefresh()
end

function MailUI.ResetWindow()
    local p = P()
    p.window.w, p.window.h, p.window.x, p.window.y = nil, nil, nil, nil
    if frame then frame:UseSaved(p.window) end
end
