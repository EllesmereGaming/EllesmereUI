if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Mail_Inbox.lua -- reads the inbox into plain tables and sorts each mail
--  into a kind: sale, buy, cancel, expired, cod or other.
-------------------------------------------------------------------------------
local ns = select(2, ...)

local Inbox = {}
ns.Inbox = Inbox

Inbox.TYPES = {
    { id = "sale",    label = EllesmereUI.L("Sales"),     badge = EllesmereUI.L("SOLD"),      color = { 0.31, 0.88, 0.65 } },
    { id = "buy",     label = EllesmereUI.L("Buys"),      badge = EllesmereUI.L("BOUGHT"),    color = { 0.47, 0.72, 1 } },
    { id = "cancel",  label = EllesmereUI.L("Cancelled"), badge = EllesmereUI.L("CANCELLED"), color = { 0.77, 0.65, 1 } },
    { id = "expired", label = EllesmereUI.L("Expired"),   badge = EllesmereUI.L("EXPIRED"),   color = { 0.95, 0.76, 0.31 } },
    { id = "other",   label = EllesmereUI.L("Other"),     badge = EllesmereUI.L("MAIL"),      color = { 0.79, 0.82, 0.85 } },
    { id = "cod",     label = EllesmereUI.L("COD"),       badge = EllesmereUI.L("COD"),       color = { 1, 0.48, 0.45 } },
}
Inbox.TYPE_BY_ID = {}
for _, t in ipairs(Inbox.TYPES) do Inbox.TYPE_BY_ID[t.id] = t end

local MAX_ATTACH = ATTACHMENTS_MAX_RECEIVE or 16

-- The auction house's invoice kinds (GetInboxInvoiceInfo). A sale whose gold
-- the auction house still holds is a sale too, flagged pending.
local INVOICE_KIND = {
    seller = "sale",
    seller_temp_invoice = "sale",
    buyer = "buy",
}

-- Auction mail without an invoice, known by Blizzard's own subject lines
-- ("Auction expired: %s"): the text before the item name.
local SUBJECT_KIND = {}
do
    local function add(fmt, kind)
        local lead = type(fmt) == "string" and fmt:match("^(.-)%%s")
        if lead and lead ~= "" then SUBJECT_KIND[#SUBJECT_KIND + 1] = { lead = lead, kind = kind } end
    end
    add(AUCTION_EXPIRED_MAIL_SUBJECT, "expired")
    add(AUCTION_REMOVED_MAIL_SUBJECT, "cancel")
end

local function KindOf(index, subject, cod)
    local invoice = GetInboxInvoiceInfo(index)
    local kind = invoice and INVOICE_KIND[invoice]
    if kind then return kind, invoice == "seller_temp_invoice" end
    if cod > 0 then return "cod" end
    for _, rule in ipairs(SUBJECT_KIND) do
        if subject:sub(1, #rule.lead) == rule.lead then return rule.kind end
    end
    return "other"
end

---One mail, or nil for an empty slot.
function Inbox.Get(index)
    local packageIcon, stationeryIcon, sender, subject, money, cod, daysLeft, numItems, wasRead, wasReturned,
        textCreated, canReply, isGM = GetInboxHeaderInfo(index)
    if not subject and not sender then return nil end
    subject, money, cod, numItems = subject or "", money or 0, cod or 0, numItems or 0
    local kind, pending = "other", false
    if not isGM then kind, pending = KindOf(index, subject, cod) end
    local m = {
        index = index, sender = sender or UNKNOWN, subject = subject, money = money, cod = cod,
        numItems = numItems, daysLeft = daysLeft or 0, wasRead = wasRead and true or false,
        type = kind, pendingSale = pending or nil, isGM = isGM and true or false,
        icon = packageIcon or stationeryIcon,
        wasReturned = wasReturned and true or false, textCreated = textCreated and true or false,
        canReply = canReply and true or false,
        -- what expiry does to it, as Blizzard's Delete / Return choice
        expiresTo = InboxItemCanDelete(index) and "deleted" or "returned",
    }
    if kind == "buy" then
        local _, _, _, bid = GetInboxInvoiceInfo(index)
        m.paid = bid or 0
    end
    if numItems > 0 then
        local list, names = {}, {}
        for a = 1, MAX_ATTACH do
            local name, itemID, texture, count, quality = GetInboxItem(index, a)
            if name then
                list[#list + 1] = { slot = a, name = name, id = itemID, texture = texture, count = count or 1, quality = quality }
                names[#names + 1] = name
            end
        end
        m.attachments, m.itemNames, m.stacks = list, names, #list
        if list[1] and list[1].texture then m.icon = list[1].texture end
    end
    -- who the mail is, across index shifts: header fields (and order, see
    -- Scan). Not daysLeft, which counts down while the mailbox is open.
    m.id = table.concat({ m.sender, subject, money, cod, numItems }, "\31")
    return m
end

---The mail `m` (from an earlier scan) as the inbox holds it now: at its own
---index if nothing moved, else found again by id; nil once it is gone. Every
---action on a mail goes through this, as the inbox shifts under deletes.
function Inbox.Current(m)
    if not m then return nil end
    local base = m.id:gsub("#%d+$", "")
    local here = Inbox.Get(m.index)
    if here and here.id == base then
        here.id = m.id
        return here
    end
    for _, o in ipairs(Inbox.Scan()) do
        if o.id == m.id then return o end
    end
end

---Anything to take without paying (COD only with allowCOD)?
function Inbox.IsOpenable(m, allowCOD)
    if m.pendingSale then return false end
    if m.cod > 0 and not allowCOD then return false end
    return m.money > 0 or m.numItems > 0
end

-- One scan serves every reader in a frame (the window, the opener's checks):
-- an inbox change wakes both. Kept until the frame ends or the inbox changes;
-- the list is shared, so readers do not change it.
local scanned, scannedAt, scannedShown, scannedTotal

local function Forget() scanned = nil end
ns:On("MAIL_INBOX_UPDATE", Forget)
ns:On("CLOSE_INBOX_ITEM", Forget)
ns:On("MAIL_SUCCESS", Forget)
ns:On("MAIL_CLOSED", Forget)

---@return table mails, number shown, number total
function Inbox.Scan()
    local now = GetTime()
    if scanned and scannedAt == now then return scanned, scannedShown, scannedTotal end
    local shown, total = GetInboxNumItems()
    local list, seen = {}, {}
    for i = 1, shown or 0 do
        local m = Inbox.Get(i)
        if m then
            -- two identical mails (the same sale twice) differ by their order
            seen[m.id] = (seen[m.id] or 0) + 1
            m.id = m.id .. "#" .. seen[m.id]
            list[#list + 1] = m
        end
    end
    scanned, scannedAt, scannedShown, scannedTotal = list, now, shown or 0, total or shown or 0
    return scanned, scannedShown, scannedTotal
end

---Free slots in general-purpose bags (profession bags take only their own).
function Inbox.FreeBagSlots()
    local free = 0
    for bag = 0, NUM_BAG_SLOTS or 4 do
        local n, family = C_Container.GetContainerNumFreeSlots(bag)
        if n and (family or 0) == 0 then free = free + n end
    end
    return free
end

-- Mail text, only for mail already read: reading it marks a mail read, and a
-- search must not do that. Cached per mail until the mailbox closes.
local bodyCache = {}
function Inbox.GetBody(m)
    if not m.wasRead then return nil end
    local body = bodyCache[m.id]
    if body == nil then
        body = GetInboxText(m.index) or ""
        bodyCache[m.id] = body
    end
    return body
end
ns:On("MAIL_CLOSED", function() wipe(bodyCache) end)

---Subject, sender, attachment names and (read) text, case-insensitive.
function Inbox.Matches(m, query)
    if not query or query == "" then return true end
    query = query:lower()
    if m.subject:lower():find(query, 1, true) or m.sender:lower():find(query, 1, true) then return true end
    for _, name in ipairs(m.itemNames or {}) do
        if name:lower():find(query, 1, true) then return true end
    end
    local body = Inbox.GetBody(m)
    return body ~= nil and body:lower():find(query, 1, true) ~= nil
end
