if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Mail_Opener.lua -- empties mail of one kind (or every kind) for the
--  player, one mail per server round trip, and takes single mails for the
--  inbox rows. Fires "OPENER_CHANGED" whenever its state or totals change.
--
--  A run is a chain of rounds. Each round picks the first mail that matches
--  and fits the bags, sends one take command, and ends when the inbox reports
--  a change (or after a few seconds of silence, when that mail is skipped for
--  the rest of the run). The inbox lists at most 50 mails; when they are done
--  and the server holds more, the run asks for a refill and waits for it.
-------------------------------------------------------------------------------
local ns = select(2, ...)

local Opener = {}
ns.MailOpener = Opener

local Inbox = ns.Inbox

local SILENCE_LIMIT = 3     -- seconds without an inbox change: skip that mail
local ROUND_GAP     = 0.15  -- breath between rounds
local REFILL_EVERY  = 5     -- seconds between refill requests
local REFILL_LIMIT  = 70    -- the server refills about once a minute
local INBOX_MAX     = 50    -- the most mails the inbox lists at once

-- the current run; nil while idle
local run
-- what this mailbox visit has brought in, for the footer
local totals = { money = 0, items = 0, mails = 0 }
Opener.totals = totals
Opener.status = ""

local function Changed() ns:Fire("OPENER_CHANGED") end

local function Busy()
    return C_Mail and C_Mail.IsCommandPending and C_Mail.IsCommandPending() or false
end

-- one timer per run; arming it again replaces the last one
local function Arm(seconds, fn)
    if run.timer then run.timer:Cancel() end
    run.timer = C_Timer.NewTimer(seconds, fn)
end

local function Wanted(m)
    local kind = run.kind
    if kind == "all" then return true end
    -- the Other button also covers COD mail (which it never pays)
    if kind == "other" then return m.type == "other" or m.type == "cod" end
    return m.type == kind
end

-- the next mail to take and how: "money" (gold only) or "loot" (everything)
local function Pick()
    local keep = ns.P().keepFree or 0
    local room = Inbox.FreeBagSlots() - keep
    for _, m in ipairs(Inbox.Scan()) do
        if not run.skip[m.id] and Wanted(m) and Inbox.IsOpenable(m, false) then
            if m.numItems == 0 then return m, "money" end
            if (m.stacks or m.numItems) <= room then return m, "loot" end
            if m.money > 0 then return m, "money" end
        end
    end
end

local function End(message)
    if not run then return end
    if run.timer then run.timer:Cancel() end
    run = nil
    Opener.status = message or ""
    Changed()
end

local Round

-- How many mails like `w` (sender, subject, COD) still hold what its take
-- removes: gold ("money"), or gold or items ("loot"). A take is done when
-- this drops; the inbox also updates part way (item by item) and for other
-- reasons.
local function Holding(w)
    local n = 0
    for _, m in ipairs(Inbox.Scan()) do
        if m.sender == w.sender and m.subject == w.subject and m.cod == w.cod
            and (m.money > 0 or (w.how == "loot" and m.numItems > 0)) then
            n = n + 1
        end
    end
    return n
end

local function Refill()
    if not run then return end
    local shown, total = GetInboxNumItems()
    if not run.refillSince then
        run.refillSince, run.refillFrom = GetTime(), shown
    elseif GetTime() - run.refillSince > REFILL_LIMIT then
        local left = math.max((total or 0) - (shown or 0), 0)
        return End(EllesmereUI.Lf("Done. %d more mail(s) wait on the server.", left))
    end
    Opener.status = EllesmereUI.L("Waiting for the server to send more mail...")
    Changed()
    CheckInbox()
    Arm(REFILL_EVERY, Refill)
end

function Round()
    if not run then return end
    if Busy() then return Arm(0.1, Round) end
    local m, how = Pick()
    if not m then
        -- more on the server: it sends them only once the list has room
        local shown, total = GetInboxNumItems()
        if (total or 0) > (shown or 0) and (shown or 0) < INBOX_MAX then return Refill() end
        if run.count > 0 then
            return End(EllesmereUI.Lf("Done: opened %d mail(s).", run.count))
        end
        return End(EllesmereUI.L("Nothing to open."))
    end
    run.refillSince = nil
    run.waiting = { id = m.id, money = m.money, items = how == "loot" and m.numItems or 0,
        sender = m.sender, subject = m.subject, cod = m.cod, how = how }
    run.waiting.before = Holding(run.waiting)
    Opener.status = EllesmereUI.Lf("Opening %s...", m.subject ~= "" and m.subject or m.sender)
    Changed()
    if how == "money" then TakeInboxMoney(m.index) else AutoLootMailItem(m.index) end
    Arm(SILENCE_LIMIT, function()
        if not run then return end
        if run.waiting then run.skip[run.waiting.id] = true; run.waiting = nil end
        Round()
    end)
end

local function Count(money, items)
    totals.money = totals.money + money
    totals.items = totals.items + items
    totals.mails = totals.mails + 1
end

local function OnInboxChange()
    if not run then return end
    if run.refillSince then
        if GetInboxNumItems() ~= run.refillFrom then
            run.refillSince = nil
            Arm(ROUND_GAP, Round)
        end
        return
    end
    local w = run.waiting
    if not w then return end
    -- not done yet: wait for the next change, or the silence limit
    if Holding(w) >= w.before then return end
    run.waiting = nil
    Count(w.money, w.items)
    run.count = run.count + 1
    Arm(ROUND_GAP, Round)
end

ns:On("MAIL_INBOX_UPDATE", OnInboxChange)
ns:On("CLOSE_INBOX_ITEM", OnInboxChange)
ns:On("MAIL_SUCCESS", OnInboxChange)
ns:On("MAIL_FAILED", function()
    if not run then return end
    if run.waiting then run.skip[run.waiting.id] = true; run.waiting = nil end
    Arm(ROUND_GAP, Round)
end)
ns:On("UI_ERROR_MESSAGE", function(_, message)
    if run and (message == ERR_INV_FULL or message == ERR_ITEM_MAX_COUNT) then
        End(EllesmereUI.L("Stopped: ") .. message)
    end
end)
ns:On("MAIL_SHOW", function()
    totals.money, totals.items, totals.mails = 0, 0, 0
end)
ns:On("MAIL_CLOSED", function()
    if run then End(EllesmereUI.L("Mailbox closed.")) end
end)

---Starts emptying one kind of mail (an Inbox.TYPES id) or "all".
function Opener.Start(kind)
    if run then return end
    run = { kind = kind or "all", count = 0, skip = {} }
    Round()
end

function Opener.Stop()
    if run then End(EllesmereUI.L("Stopped.")) end
end

function Opener.IsRunning() return run ~= nil end

function Opener.Kind() return run and run.kind end

-------------------------------------------------------------------------------
--  Single mails. Take: Blizzard's Shift-click (everything, and the empty mail
--  goes). Take Only: gold, then each item, and the mail stays; the mail is
--  looked up again before each piece, as its index can move meanwhile.
-------------------------------------------------------------------------------
local keeping       -- { sender, subject, near, deadline } while taking piece by piece
local PIECE_LIMIT = 5

local function NextPiece()
    if not keeping then return end
    if GetTime() > keeping.deadline then keeping = nil; return end
    if Busy() then return C_Timer.After(0.2, NextPiece) end
    local found
    for _, m in ipairs(Inbox.Scan()) do
        if m.sender == keeping.sender and m.subject == keeping.subject and m.cod == 0 then
            if not found or math.abs(m.index - keeping.near) < math.abs(found.index - keeping.near) then
                found = m
            end
        end
    end
    local first = found and found.attachments and found.attachments[1]
    if not found or (found.money == 0 and not first) then keeping = nil; return end
    keeping.near, keeping.deadline = found.index, GetTime() + PIECE_LIMIT
    if found.money > 0 then
        TakeInboxMoney(found.index)
    else
        TakeInboxItem(found.index, first.slot)
    end
end

ns:On("MAIL_INBOX_UPDATE", function() if keeping then C_Timer.After(0.1, NextPiece) end end)
ns:On("MAIL_CLOSED", function() keeping = nil end)

---True when the row Take button deletes the emptied mail (the default).
function Opener.TakeDeletes()
    return ns.P().takeAction ~= "take"
end

---Takes one mail by hand. COD is never paid here: taking a COD item through
---the API would pay without Blizzard's confirmation.
---@param keep boolean|nil keep the emptied mail
function Opener.TakeOne(m, keep)
    if run then return end
    m = Inbox.Current(m)
    if not m or not Inbox.IsOpenable(m, false) then return end
    Count(m.money, m.numItems)
    if keep then
        keeping = { sender = m.sender, subject = m.subject, near = m.index, deadline = GetTime() + PIECE_LIMIT }
        NextPiece()
    else
        keeping = nil
        AutoLootMailItem(m.index)
    end
    Changed()
end
