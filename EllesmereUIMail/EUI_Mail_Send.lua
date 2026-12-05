if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Mail_Send.lua -- sending mail. Attachments stay in the game's own
--  send-mail state (ClickSendMailItemButton / GetSendMailItem), so a
--  right-click on a bag item attaches it as usual.
--  Fires "SEND_CHANGED" (attachments) and "SEND_RESULT"(ok, message).
-------------------------------------------------------------------------------
local ns = select(2, ...)

local Send = {}
ns.MailSend = Send

Send.MAX_ATTACH = ATTACHMENTS_MAX_SEND or 12

local RECENT_MAX = 8
local ANSWER_LIMIT = 8   -- seconds to wait for the server's verdict

local outgoing -- { to, timer } while the server decides

local function Settle(ok, message)
    if not outgoing then return end
    if outgoing.timer then outgoing.timer:Cancel() end
    local to = outgoing.to
    outgoing = nil
    if ok then
        ns:Fire("SEND_RESULT", true, EllesmereUI.Lf("Sent to %s.", to))
    else
        ns:Fire("SEND_RESULT", false, message or EllesmereUI.L("Sending failed."))
    end
end

function Send.GetAttachment(slot)
    local name, itemID, texture, count, quality = GetSendMailItem(slot)
    if not name then return nil end
    return { name = name, id = itemID, texture = texture, count = count or 1, quality = quality }
end

local function FirstAttachment()
    for i = 1, Send.MAX_ATTACH do
        local a = Send.GetAttachment(i)
        if a then return a end
    end
end

---The subject the attachments give, as Blizzard's send screen fills it: the
---first item's name and count ("Linen Cloth (20)"), or "" with none.
function Send.ItemSubject()
    local first = FirstAttachment()
    if not first then return "" end
    return first.count > 1 and (first.name .. " (" .. first.count .. ")") or first.name
end

function Send.NumAttachments()
    local n = 0
    for i = 1, Send.MAX_ATTACH do
        if GetSendMailItem(i) then n = n + 1 end
    end
    return n
end

---Click on an attachment slot: drops the cursor item there, or picks the attached item up.
function Send.ClickSlot(slot) ClickSendMailItemButton(slot) end

---Back to the bags.
function Send.ClearSlot(slot) ClickSendMailItemButton(slot, true) end

function Send.ClearAll()
    for i = 1, Send.MAX_ATTACH do
        if GetSendMailItem(i) then ClickSendMailItemButton(i, true) end
    end
end

---Postage as the game charges it for the mail as it stands.
function Send.Postage()
    return GetSendMailPrice() or 0
end

---@return boolean ok, string|nil reason it was not sent
function Send.Send(to, subject, money, cod, body)
    if outgoing then return false, EllesmereUI.L("Already sending.") end
    to = to and strtrim(to) or ""
    if to == "" then return false, EllesmereUI.L("Enter a recipient.") end
    money, cod = money or 0, cod or 0
    local first = FirstAttachment()
    if cod > 0 and not first then return false, EllesmereUI.L("COD needs at least one attached item.") end
    if cod > 0 and money > 0 then return false, EllesmereUI.L("Use either money or COD, not both.") end
    if not first and money <= 0 then return false, EllesmereUI.L("Nothing to send.") end
    if money + Send.Postage() > GetMoney() then return false, EllesmereUI.L("Not enough money (including postage).") end
    subject = subject and strtrim(subject) or ""
    if subject == "" then
        if first then
            subject = Send.ItemSubject()
        else
            subject = C_CurrencyInfo.GetCoinText(money)
        end
    end
    SetSendMailMoney(money)
    SetSendMailCOD(cod)
    outgoing = { to = to }
    -- the server answers with MAIL_SEND_SUCCESS, MAIL_FAILED or an error line;
    -- if none arrives, give up rather than stay busy
    outgoing.timer = C_Timer.NewTimer(ANSWER_LIMIT, function() Settle(false, EllesmereUI.L("No answer from the server.")) end)
    SendMail(to, subject, body or "")
    return true
end

-------------------------------------------------------------------------------
--  Recent recipients, per character (the EllesmereUI character roster)
-------------------------------------------------------------------------------
function Send.GetRecent()
    local d = EllesmereUI.CharData("mail")
    return d and d.recent or {}
end

local function Remember(name)
    local d = EllesmereUI.CharData("mail", true)
    if not d then return end
    local list = d.recent or {}
    d.recent = list
    local lower = name:lower()
    for i = #list, 1, -1 do
        if list[i]:lower() == lower then table.remove(list, i) end
    end
    table.insert(list, 1, name)
    for i = #list, RECENT_MAX + 1, -1 do list[i] = nil end
end

ns:On("MAIL_SEND_INFO_UPDATE", function() ns:Fire("SEND_CHANGED") end)
ns:On("MAIL_SEND_SUCCESS", function()
    if not outgoing then return end
    Remember(outgoing.to)
    Settle(true)
    ns:Fire("SEND_CHANGED")
end)
ns:On("MAIL_FAILED", function() Settle(false, EllesmereUI.L("The server refused the mail.")) end)
-- The error lines that answer a send ("Cannot find player", "You can't send
-- mail to yourself", too little money, ...); any other one (out of range, not
-- enough energy) arriving meanwhile says nothing about the mail. Names this
-- client lacks are left out.
local SEND_ERRORS = {
    "ERR_MAIL_TARGET_NOT_FOUND", "ERR_MAIL_TO_SELF", "ERR_MAIL_REACHED_CAP", "ERR_MAIL_DATABASE_ERROR",
    "ERR_MAIL_BOUND_ITEM", "ERR_MAIL_CONJURED_ITEM", "ERR_MAIL_QUEST_ITEM", "ERR_MAIL_WRAPPED_COD",
    "ERR_MAIL_TOO_MANY_ATTACHMENTS", "ERR_MAIL_ATTACHMENT_INVALID", "ERR_MAIL_INVALID_ATTACHMENT_SLOT",
    "ERR_MAIL_LIMITED_DURATION_ITEM", "ERR_MAIL_COD_TOO_MUCH", "ERR_MAIL_INVALID_ATTACHMENT",
    "ERR_MAIL_SEND_DISABLED", "ERR_NOT_ENOUGH_MONEY", "ERR_PLAYER_WRONG_FACTION", "ERR_MAIL_TARGET_IS_TRIAL",
}
local sendErrors
local function IsSendError(message)
    if not sendErrors then
        sendErrors = {}
        for _, key in ipairs(SEND_ERRORS) do
            local text = _G[key]
            if type(text) == "string" then sendErrors[text] = true end
        end
    end
    return sendErrors[message] or false
end

ns:On("UI_ERROR_MESSAGE", function(_, message)
    if outgoing and type(message) == "string" and IsSendError(message) then Settle(false, message) end
end)
ns:On("MAIL_CLOSED", function()
    if outgoing and outgoing.timer then outgoing.timer:Cancel() end
    outgoing = nil
end)
