if EUI_CLIENT_BLOCKED then return end if ... == "SimpleLootCouncil" and SimpleLootCouncil and SimpleLootCouncil.EDITION == "eui" then return end if (select(2, ...)).slcInert then return end




SimpleLootCouncil = SimpleLootCouncil or {}
local addon = SimpleLootCouncil
local T = addon.Locale.Text

local UI = addon.UI or {}
addon.UI = UI

local VoterFrame = {}
UI.VoterFrame = VoterFrame

local S, L, P


local frame, ticker
local entries = {}



local view
local laidOutCount, laidOutWidth
local chimedCount = 0


local rollLogPending




local dismissedRun, dismissedMax = nil, 0



local suppressDismiss = false


local ENTRY_HEIGHT
local RESPONSE_BUTTON_H = 26

local WISH_ICON = 12

local BUTTON_INSET



local VISIBLE_CARDS, COMPACT_CARDS = 8, 2
local CARDS_PER_PAINT = 4

local SCROLL_CHANNEL

local MIN_WIDTH = 400
local scroll, toggle


local dock, scrollIn, dockLaid, dockAlert, dockSig
local laidOutVisible

local TAG_OFFSET


local timerLabel, timerText
local timerReserve, timerOn = 0, false

local titleProbe



local function PlaceTag()
    local tag = frame.Tag
    tag:ClearAllPoints()
    if not toggle then
        P.Point(tag, "RIGHT", frame.Badge, "LEFT", -S.size.GAP, 0)
        return
    end


    P.Point(tag, "RIGHT", toggle, "LEFT", -frame.CloseInset, 0)
    if timerText then
        timerText:ClearAllPoints()
        if tag:IsShown() then
            timerText:SetPoint("RIGHT", tag, "LEFT", -S.size.GAP, -1)
        else
            timerText:SetPoint("RIGHT", toggle, "LEFT", -S.size.GAP, -1)
        end
    end
end


local function Clock(seconds)
    seconds = math.max(0, math.ceil(seconds or 0))
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end



local CLOCK_EXTRA = 6


local clockWidths = {}
local function ClockTemplateWidth(label, template)
    local width = clockWidths[template]
    if not width then
        label:SetText(template)
        width = label:GetUnboundedStringWidth()
        if width > 0 then clockWidths[template] = width end
    end
    return width
end

local function UpdateNoteButton(e)
    if not e.noteButton then return end
    local hasNote = (e.noteEdit:GetText() or "") ~= ""
    e.noteButton:SetColour(hasNote and S.color.accent or nil,
        hasNote and S.color.accent or nil)
end



local function GateButtons(e)
    if not e.stripCount then return end
    local note = e.noteEdit:GetText()
    for i = 1, e.stripCount do
        local b = e.buttons[i]
        local reason = e.lockReason
        local noteMissing = not e.locked and addon.Config:NoteMissing(b.response or nil, note)
        if noteMissing then reason = S.RequiresSentence(T["A note is required for this response button"]) end
        b:SetDisabledReason(reason)
        b:SetEnabled(not e.locked and not noteMissing)
    end
end



local function KeepsNote(e)
    return addon.Config:NoteMissing(e.response, e.noteEdit:GetText())
end







local function DockTop()
    if not dock then return 0 end

    return (dock.IsCompact and not dock.IsCompact()) and 2 or 1
end

local function AnchorEntry(e, index)
    local prev = entries[index - 1]
    e:ClearAllPoints()
    if prev then
        P.Point(e, "TOPLEFT", prev, "BOTTOMLEFT", 0, -S.size.ITEM_GAP)
        P.Point(e, "TOPRIGHT", prev, "BOTTOMRIGHT", 0, -S.size.ITEM_GAP)
    else


        local top = DockTop()
        P.Point(e, "TOPLEFT", scroll.Content, "TOPLEFT", 0, -top)
        P.Point(e, "TOPRIGHT", scroll.Content, "TOPRIGHT", 0, -top)
    end
end

local function CreateEntry(parent, index)
    local e = CreateFrame("Frame", nil, parent)
    L.Above(e, parent)
    P.Size(e, nil, ENTRY_HEIGHT)

    S.RoundFill(e, S.color.responseCard, S.radius.CTRL, "BACKGROUND")
    e.border = S.RoundBorder(e, S.color.edge, "BORDER", S.radius.CTRL)

    e.icon = S.ItemIcon(e, S.size.ICON)
    P.Point(e.icon, "TOPLEFT", S.size.ROW_PAD, -S.size.ROW_PAD)



    e.clockBox = CreateFrame("Frame", nil, e)
    P.Point(e.clockBox, "TOPLEFT", e.icon, "BOTTOMLEFT", -CLOCK_EXTRA / 2, -S.size.ITEM_GAP)
    P.Point(e.clockBox, "TOPRIGHT", e.icon, "BOTTOMRIGHT", CLOCK_EXTRA / 2, -S.size.ITEM_GAP)
    P.Point(e.clockBox, "BOTTOM", e, "BOTTOM", 0, S.size.ROW_PAD)
    S.Fill(e.clockBox, S.color.inset)
    S.Border(e.clockBox, S.color.border, "BORDER")


    e.clock = S.Label(e.clockBox, S.fontNumLarge, "LEFT")


    e.timerBar = S.ProgressBar(e, 3)
    e.timerBar:SetPoint("BOTTOMLEFT", 1, 1)
    e.timerBar:SetPoint("BOTTOMRIGHT", -1, 1)


    e.name = S.Label(e, S.fontBody, "LEFT")
    P.Point(e.name, "TOPLEFT", e.icon, "TOPRIGHT", S.size.GAP, 0)
    P.Point(e.name, "TOPRIGHT", e, "TOPRIGHT", -S.size.ROW_PAD, -S.size.ROW_PAD)

    e.detail = S.Label(e, S.fontSmall, "LEFT")
    P.Point(e.detail, "TOPLEFT", e.name, "BOTTOMLEFT", 0, -2)
    P.Point(e.detail, "TOPRIGHT", e.name, "BOTTOMRIGHT", 0, -2)



    e.status = S.Label(e, S.fontBody, "RIGHT")
    P.Point(e.status, "TOPRIGHT", e, "TOPRIGHT", -S.size.GAP, -S.size.ROW_PAD)
    e.status:SetTextColor(S.Unpack(S.color.bad))
    e.status:Hide()

    e.appearance = S.Label(e, S.fontBody, "RIGHT")
    P.Point(e.appearance, "TOPRIGHT", e.status, "TOPLEFT", -S.size.GAP, 0)
    e.appearance:SetTextColor(S.Unpack(S.color.accent))
    e.appearance:SetText(T["Appearance available"])
    e.appearance:Hide()
    e.statusShown, e.warned = 0, false

    local bad = S.color.bad
    e.warnFill = S.RoundFill(e, { bad[1], bad[2], bad[3], 0.14 }, S.radius.CTRL, "BACKGROUND", 1)
    e.warnFill:Hide()




    e.buttonRow = CreateFrame("Frame", nil, e)
    P.Point(e.buttonRow, "BOTTOMRIGHT", -BUTTON_INSET, BUTTON_INSET)
    P.Size(e.buttonRow, nil, RESPONSE_BUTTON_H)


    e.buttons = {}




    e.noteComposer = CreateFrame("Frame", nil, e)
    P.Point(e.noteComposer, "BOTTOMLEFT", e.clockBox, "BOTTOMRIGHT",
        S.size.ITEM_GAP, 0)
    P.Point(e.noteComposer, "BOTTOMRIGHT", e, "BOTTOMRIGHT",
        -BUTTON_INSET, BUTTON_INSET)
    P.Size(e.noteComposer, nil, S.size.BTN_H_SM)

    e.noteDone = S.Button(e.noteComposer, T["Done"],
        { width = 62, height = S.size.BTN_H_SM, primary = true })
    P.Point(e.noteDone, "RIGHT", 0, 0)

    e.noteBox, e.noteEdit = S.EditBox(e.noteComposer, 10, S.size.BTN_H_SM)
    P.Point(e.noteBox, "TOPLEFT", 0, 0)
    P.Point(e.noteBox, "BOTTOMRIGHT", e.noteDone, "BOTTOMLEFT", -S.size.ITEM_GAP, 0)
    e.noteEdit:SetMaxLetters(addon.Config:NoteMax())



    local hint = S.Label(e.noteEdit, S.fontHint, "LEFT")
    P.Point(hint, "LEFT", 0, 0)
    hint:SetText(T["optional note"])
    e.hint = hint

    local function SaveNote(send)

        if not e.noteSessions or e.auto then return end
        local note = e.noteEdit:GetText() or ""

        if KeepsNote(e) then
            if send or not e.openedNote then return end
            note = e.openedNote
        end
        for _, session in ipairs(e.noteSessions) do
            addon.Session:SetNote(session, note, send)
        end
    end

    local function FlushNote()
        local note = e.noteEdit:GetText() or ""
        if not e.noteSessions or note == e.sentNote or KeepsNote(e) then return end
        e.noteGeneration = (e.noteGeneration or 0) + 1
        e.sentNote = note
        SaveNote(true)
    end
    e.flushNote = FlushNote

    local function SyncHint(self)
        hint:SetShown((self:GetText() or "") == "")
        UpdateNoteButton(e)
        GateButtons(e)
        if e.suppressNoteUpdate or not e.noteSessions then return end
        SaveNote(false)
        e.noteGeneration = (e.noteGeneration or 0) + 1
        local generation = e.noteGeneration
        local runId, groupKey = addon.Session:GetRunId(), e.groupKey
        C_Timer.After(0.5, function()
            if e.noteGeneration == generation and e.groupKey == groupKey
                and addon.Session:GetRunId() == runId then
                FlushNote()
            end
        end)
    end
    e.noteEdit:HookScript("OnTextChanged", SyncHint)
    e.noteEdit:HookScript("OnEditFocusGained", function() hint:Hide() end)
    e.noteEdit:HookScript("OnEditFocusLost", function(self)
        SyncHint(self)
        FlushNote()
    end)

    local function CloseComposer()

        if KeepsNote(e) and e.openedNote then e.noteEdit:SetText(e.openedNote) end
        FlushNote()
        e.noteComposer:Hide()
        e.buttonRow:Show()
    end
    e.noteDone:SetScript("OnClick", CloseComposer)
    e.noteEdit:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        CloseComposer()
    end)
    e.noteEdit:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        CloseComposer()
    end)
    e.noteComposer:Hide()

    entries[index] = e
    AnchorEntry(e, index)
    return e
end



local BUTTON_GAP = 6
local NOTE_BUTTON_WIDTH = 30



local function RemeasureAfterLayout()
    P.AfterLayout(function() addon.Callbacks:Invalidate("voter") end)
end


local function StripWidth(buttons)
    local width = 0
    for i, button in ipairs(buttons) do
        width = width + button:GetWidth() + (i > 1 and BUTTON_GAP or 0)
    end
    return width
end



local NOTE_TOOLTIP_LETTERS = 31

local function EnsureNoteButton(e)
    if e.noteButton then return e.noteButton end

    e.noteButton = S.Button(e.buttonRow, "", {
        width = NOTE_BUTTON_WIDTH, height = RESPONSE_BUTTON_H, glyph = "chat",
    })
    e.noteButton:SetScript("OnClick", function()
        e.openedNote = e.noteEdit:GetText()
        e.buttonRow:Hide()
        e.noteComposer:Show()
        e.noteEdit:SetFocus()
    end)

    e.noteButton.slcHoverIn = function(self)
        local note = e.noteEdit:GetText() or ""
        local body
        if note ~= "" then
            body = table.concat(addon.Locale.Wrap(note, NOTE_TOOLTIP_LETTERS), "\n")
        else
            body = S.Colorize(S.color.textMuted, T["Click to add a note"])
        end
        S.TextTooltip(self, S.Colorize(S.color.accent, addon.Locale.SectionTitle(T["Note"]))
            .. "\n" .. body)
    end
    e.noteButton.slcHoverOut = function() S.HideTextTooltip() end
    UpdateNoteButton(e)
    return e.noteButton
end




local REBIND_GUARD = 0.15

local function JustRebound(e)
    return e.boundAt ~= nil and GetTime() - e.boundAt < REBIND_GUARD
end

local function Respond(e, response)
    if JustRebound(e) then return end
    e.flushNote()
    local note = e.noteEdit:GetText()
    if note == "" then note = nil end

    if addon.Config:NoteMissing(response, note) then return end
    for _, session in ipairs(e.noteSessions or {}) do
        addon.Session:Respond(session, response, note)
    end
    VoterFrame:Refresh()
end


local function EnsureResponseButtons(e, responses)
    local needed = #responses + 1
    for i = 1, needed do
        if not e.buttons[i] then
            local b = S.Button(e.buttonRow, "", { height = RESPONSE_BUTTON_H })
            b:SetScript("OnClick", function() Respond(e, b.response or nil) end)
            e.buttons[i] = b
        end
    end
    for i = needed + 1, #e.buttons do e.buttons[i]:Hide() end
    local labels = { "labels" }
    for _, response in ipairs(responses) do labels[#labels + 1] = response.text end
    local sig = table.concat(labels, "\n")
    if e.labelSig ~= sig then
        e.labelSig = sig
        for i, response in ipairs(responses) do e.buttons[i]:SetLabel(response.text) end
        e.buttons[needed]:SetLabel(T["Pass"])
        RemeasureAfterLayout()
    end
    local strip = { e.noteButton }
    for i = 1, needed do strip[#strip + 1] = e.buttons[i] end
    return strip, needed
end


local function LayoutRoll(e, group)
    EnsureNoteButton(e)
    if not e.rollButton then
        e.rollButton = S.Button(e.buttonRow, T["Roll"],
            { height = RESPONSE_BUTTON_H, primary = true })


        e.rollButton:SetScript("OnClick", function()
            if JustRebound(e) then return end
            addon.Roll:Roll()
        end)
    end

    local responseStrip = EnsureResponseButtons(e, addon.Config:Responses())
    for _, button in ipairs(e.buttons) do button:Hide() end



    local label = group.rollOwed > 1
        and addon.Locale.Format(T["Roll  (%d left)"], group.rollOwed) or T["Roll"]
    local sig = "roll\n" .. label
    if e.stripSig ~= sig then
        e.stripSig = sig
        e.rollButton:ClearAllPoints()
        e.rollButton:SetPoint("RIGHT", e.buttonRow, "RIGHT", 0, 0)
        e.rollButton:SetLabel(label)


        e.noteButton:ClearAllPoints()
        e.noteButton:SetPoint("RIGHT", e.rollButton, "LEFT", -BUTTON_GAP, 0)
        RemeasureAfterLayout()
    end

    e.buttonRow:SetWidth(math.max(StripWidth({ e.noteButton, e.rollButton }),
        StripWidth(responseStrip)))
    e.rollButton:Show()
    e.noteButton:Show()

    local blocked = addon.Restrictions:IsBlocked()
    e.rollButton:SetDisabledReason(blocked
        and (addon.Restrictions:GetBlockReason()
            or S.RequiresSentence(T["Requires comms to be available."])) or nil)
    e.rollButton:SetEnabled(not blocked)
end


local function LayoutButtons(e, group)
    e.noteSessions = group.sessions
    local responses = addon.Config:Responses()
    local needed = #responses + 1

    EnsureNoteButton(e)

    local autoReason = group.auto
        and addon.Autopass.NoteText(addon.Autopass.AUTO_PREFIX .. group.auto) or nil
    e.noteButton:SetDisabledReason(autoReason)
    e.noteButton:SetEnabled(not group.auto)
    e.auto = group.auto
    e.response = group.response
    if group.auto and e.noteComposer:IsShown() then
        e.noteComposer:Hide()
        e.buttonRow:Show()
    end


    if group.rollOwed > 0 then
        LayoutRoll(e, group)
        return
    end
    if e.rollButton then e.rollButton:Hide() end

    for i = 1, needed do
        if not e.buttons[i] then
            local b = S.Button(e.buttonRow, "", { height = RESPONSE_BUTTON_H })
            b:SetScript("OnClick", function() Respond(e, b.response or nil) end)
            e.buttons[i] = b
        end
    end

    for i = needed + 1, #e.buttons do
        e.buttons[i]:Hide()
    end


    local labels = { "responses" }
    for _, response in ipairs(responses) do labels[#labels + 1] = response.text end
    local sig = table.concat(labels, "\n")
    local relabel = e.stripSig ~= sig
    e.stripSig = sig

    for i, response in ipairs(responses) do
        local b = e.buttons[i]
        b.response = i
        if relabel then b:SetLabel(response.text) end
        b:SetColour({ response.r, response.g, response.b })
        b:SetSelected(group.response == i)
        b:Show()
    end

    local pass = e.buttons[needed]
    pass.response = false
    if relabel then pass:SetLabel(T["Pass"]) end
    pass:SetColour(nil)
    pass:SetSelected(group.passed)
    pass:Show()



    local strip = { e.noteButton }
    for i = 1, needed do strip[#strip + 1] = e.buttons[i] end
    if relabel then
        local nextButton
        for i = #strip, 1, -1 do
            local b = strip[i]
            b:ClearAllPoints()
            if nextButton then
                b:SetPoint("RIGHT", nextButton, "LEFT", -BUTTON_GAP, 0)
            else
                b:SetPoint("RIGHT", e.buttonRow, "RIGHT", 0, 0)
            end
            nextButton = b
        end
        RemeasureAfterLayout()
    end

    e.buttonRow:SetWidth(StripWidth(strip))
    e.noteButton:Show()



    local blocked = addon.Restrictions:IsBlocked()
    local blockReason = blocked
        and (addon.Restrictions:GetBlockReason()
            or S.RequiresSentence(T["Requires comms to be available."]))
        or nil
    e.stripCount, e.lockReason = needed, autoReason or blockReason
    e.locked = blocked or group.auto ~= nil
    GateButtons(e)
    if blocked then
        e.hint:SetText(addon.Restrictions:GetBlockReason() or T["unavailable"])
    else
        e.hint:SetText(T["optional note"])
    end
end







local function DetailText(group, me)
    local parts = {}

    local ilvl = addon.Gear:ItemLevel(group.link)
    if ilvl then
        parts[#parts + 1] = addon.Locale.Format(T["ilvl %s"], ilvl)
    end



    if group.rollOwed > 0 then
        table.insert(parts, 1,
            S.Colorize(S.color.accent, T["The council has asked you to roll"]))
    elseif group.roll then


        table.insert(parts, 1, S.Colorize(S.color.textMuted, T["Rolled"] .. " ")
            .. S.Colorize(S.color.text, tostring(group.roll))
            .. (group.rollBy == "leader"
                and S.Colorize(S.color.textFaint, " " .. T["(assigned)"]) or ""))
    end



    return table.concat(parts, S.Colorize(S.color.textFaint, "  -  "))
end



local function WishText(group, me)
    if not addon.Wishlist then return "" end
    local parts = {}
    local pick = addon.Wishlist:For(me, group.item)

    if pick and pick.label then
        parts[#parts + 1] = S.Colorize(pick.colour or S.color.text, pick.label)
    end

    local sim = addon.Wishlist:SimFor(me, group.item)
    local gain = addon.Wishlist.FormatGain(sim)
    if gain then
        parts[#parts + 1] = S.Colorize(addon.Wishlist.GainColour(sim.pct), gain)
    end
    if #parts == 0 then return "" end
    return table.concat(parts, S.Colorize(S.color.textFaint, "  -  "))
end



local function PlaceDetail(e, wish, detail)
    if wish ~= "" then
        local icon = addon.Wishlist and addon.Wishlist:SourceIcon()
        if icon then
            wish = "|T" .. icon .. ":" .. WISH_ICON .. ":" .. WISH_ICON .. "|t" .. " " .. wish
        end
    end
    local sep = wish ~= "" and detail ~= "" and S.Colorize(S.color.textFaint, "  -  ") or ""
    e.detail:SetText(detail .. sep .. wish)
end


local function GroupItems()
    local me = addon.Player:GetFullName("player")
    local groups, order = {}, {}




    local decided = {
        RESPONDED = true,
        PASS = true,
        AWARDED = true,
    }

    for _, item in ipairs(addon.Session:GetItems()) do
        local candidate = item.candidates[me]
        local answered = candidate and decided[candidate.status]

        local owesRoll = addon.Roll and addon.Roll.OwedBy(item, me) or false

        local auto = not owesRoll and candidate and candidate.status == "PASS"
            and addon.Autopass and addon.Autopass.AutoCode(candidate.note) or nil

        if not item.awarded and not item.removed and (not answered or owesRoll or auto) then
            local key = (item.link or tostring(item.session)) .. (auto and "\nauto" or "")
            if not groups[key] then


                groups[key] = {

                    key = key,
                    link = item.link,
                    item = item,
                    sessions = {},
                    response = candidate and candidate.response or nil,

                    note = not auto and candidate and candidate.note or nil,
                    passed = candidate and candidate.status == "PASS" or false,


                    rollOwed = 0,

                    auto = auto,
                }
                order[#order + 1] = key
            end
            local group = groups[key]
            group.sessions[#group.sessions + 1] = item.session
            if owesRoll then group.rollOwed = group.rollOwed + 1 end
            if candidate and candidate.roll then
                group.roll = candidate.roll
                group.rollBy = candidate.rollBy
            end
        end
    end


    local list = {}
    for _, key in ipairs(order) do
        if not groups[key].auto then list[#list + 1] = groups[key] end
    end
    for _, key in ipairs(order) do
        if groups[key].auto then list[#list + 1] = groups[key] end
    end
    return list
end


local function AskingCount(groups)
    local asking = 0
    for _, group in ipairs(groups) do
        if not group.auto then asking = asking + 1 end
    end
    return asking
end


local function Shown()
    if dock then return dock.IsActive() end
    return frame ~= nil and frame:IsShown()
end

function VoterFrame:UpdateTimers()
    if not Shown() then return end

    local left = addon.Session:GetTimeLeft()
    local duration = addon.Session:GetTimerDuration()


    for _, e in ipairs(entries) do
        if e:IsShown() then
            e.timerBar:Hide()
            e.clockBox:Hide()
            e.clock:SetText("")
        end
    end
    if dock then return end

    local running = left and duration and duration > 0 and true or false
    if running ~= timerOn then
        timerOn = running
        P.AfterLayout(PlaceTag)
    end
    if not running then
        timerText:SetText("")
        timerLabel:SetText("")
        return
    end

    local fraction = left / duration
    if fraction <= 0 then
        timerLabel:SetText(T["TIME UP"])
        timerLabel:SetTextColor(S.Unpack(S.color.bad))
        S.PinClockWidth(timerText)
        timerText:SetText(Clock(0))
        timerText:SetTextColor(S.Unpack(S.color.bad))
        return
    end
    local closing = fraction <= 0.33
    timerLabel:SetText(closing and T["CLOSING"] or T["TIME TO RESPOND"])
    timerLabel:SetTextColor(S.Unpack(closing and S.color.warn or S.color.textFaint))
    S.PinClockWidth(timerText)
    timerText:SetText(Clock(left))
    timerText:SetTextColor(S.Unpack(closing and S.color.warn or S.color.accentPale))
end



local function OutstandingMax(groups)
    local highest = 0
    for _, group in ipairs(groups) do

        if not group.auto then
            for _, session in ipairs(group.sessions) do
                if session > highest then highest = session end
            end
        end
    end
    return highest
end


local function HideInternally()
    if not frame then return end
    suppressDismiss = true
    frame:Hide()
    suppressDismiss = false
end


local verdictRetry = false





local function PaintStatus(e, group)
    local text, warn, look, pending = nil, false, false, false
    if group.auto then
        text = T["Autopassed"]
    elseif addon.Autopass then
        local _, code, judged, appearance = addon.Autopass:WouldPass(group.link)
        pending = not judged

        if code and (appearance or not addon.db.autopass) then
            text, look, warn = addon.Autopass.CardReason(code), appearance, not appearance
        end
    end
    e.status:SetText(text or "")

    local shown = text and (look and 2 or 1) or 0


    if e.statusShown ~= shown then
        e.statusShown = shown
        e.status:SetShown(shown > 0)
        e.appearance:SetShown(shown == 2)
        e.name:ClearAllPoints()
        P.Point(e.name, "TOPLEFT", e.icon, "TOPRIGHT", S.size.GAP, 0)
        if shown > 0 then
            P.Point(e.name, "TOPRIGHT", shown == 2 and e.appearance or e.status,
                "TOPLEFT", -S.size.GAP, 0)
        else
            P.Point(e.name, "TOPRIGHT", e, "TOPRIGHT", -S.size.ROW_PAD, -S.size.ROW_PAD)
        end
    end
    if e.warned ~= warn then
        e.warned = warn
        e.warnFill:SetShown(warn)
        e.border:SetColor(warn and S.color.bad or S.color.edge)
    end
    return pending
end




local ANYONE = { item = true, award = true, run = true, roll = true }

function VoterFrame.Concerns(kind, candidate)
    if kind == nil or candidate == nil or ANYONE[kind] then return true end
    return candidate == addon.Player:GetFullName("player")
end



local function Build()
    frame = S.Window("SimpleLootCouncilVoterFrame", "voter", 620, 400,
        T["Loot response"])
    frame:RestorePosition()









    local probe = S.Label(frame, S.fontBody, "LEFT")
    probe:Hide()
    if frame.AddToggle then
        toggle = frame:AddToggle(function() VoterFrame:SetCompact(not addon.db.voterCompact) end)
        frame:SetToggleState(addon.db.voterCompact and true or false)
    end
    P.Size(frame.Badge, 1, nil)


    local strip = frame.Badge:GetParent()
    timerText = S.Label(strip, S.fontNum, "RIGHT")
    timerText:SetPoint("RIGHT", frame.Tag, "LEFT", -S.size.GAP, -1)
    timerLabel = S.Label(strip, S.fontHeading, "RIGHT")
    timerLabel:SetPoint("RIGHT", timerText, "LEFT", -6, 0)

    local function Width(font, text)
        probe:SetFontObject(font)
        probe:SetText(text)
        local width = probe:GetUnboundedStringWidth()
        return (type(width) == "number" and width > 0) and math.ceil(width) or 0
    end
    local word = math.max(Width(S.fontHeading, T["TIME TO RESPOND"]),
        Width(S.fontHeading, T["CLOSING"]), Width(S.fontHeading, T["TIME UP"]))
    timerReserve = word + 6 + Width(S.fontNum, "00:00") + S.size.GAP
    probe:SetText("")
    local refreshTitle = frame.RefreshTitle
    titleProbe = frame:CreateFontString(nil, "ARTWORK")
    titleProbe:Hide()

    frame.RefreshTitle = function()
        refreshTitle()
        laidOutCount = nil
        addon.Callbacks:Invalidate("voter")
        P.AfterLayout(PlaceTag)
    end
    PlaceTag()



    frame:HookScript("OnHide", function()
        if suppressDismiss then return end
        local prevRun, prevMax = dismissedRun, dismissedMax
        local run, highest = addon.Session:GetRunId(), OutstandingMax(GroupItems())
        dismissedRun, dismissedMax = run, highest
        addon.AutoClose:AfterHide(function(swept)
            if not swept then
                addon.Log:D("UI", "voter frame dismissed for run",
                    tostring(run), "above session", highest)
                return
            end

            if dismissedRun == run and dismissedMax == highest then
                dismissedRun, dismissedMax = prevRun, prevMax
            end
            addon.Log:D("UI", "voter frame closed by the game, not the raider - reopening")
            VoterFrame:Refresh()
        end)
    end)

    frame:HookScript("OnShow", function() addon.Callbacks:PaintNow("voter") end)
end



local function Attach(container)
    if not scroll then

        scroll = S.ScrollRegion(container,
            (P.Snap(ENTRY_HEIGHT) + P.Snap(S.size.ITEM_GAP)) / 2)
        scrollIn = nil
    end
    if scrollIn == container then return end
    scrollIn = container
    scroll:SetParent(container)
    scroll:ClearAllPoints()
    P.Point(scroll, "TOPLEFT", container, "TOPLEFT", 0, 0)
    P.Point(scroll, "BOTTOMRIGHT", container, "BOTTOMRIGHT", SCROLL_CHANNEL, 0)
    ticker:SetParent(container)
    ticker:Show()
    for i, e in ipairs(entries) do AnchorEntry(e, i) end
end



local function AskedOfMe(sessions, names, me)
    local named = names == nil
    for _, name in ipairs(names or {}) do
        named = named or addon.Player:IsSame(name, me)
    end
    if not named then return false end
    for _, session in ipairs(sessions or {}) do
        local item = addon.Session:GetItem(session)
        if item and not item.removed and not item.awarded and addon.Roll.OwedBy(item, me) then return true end
    end
    return false
end


local function Release()
    dock, dockLaid = nil, false
    if addon.UI.MLFrame then addon.UI.MLFrame:SetResponseAvailable(false) end
    HideInternally()
end

local function PaintWindow()

    local alert = dockAlert
    dockAlert = nil



    if not addon.Session:IsRunning() then
        Release()
        return
    end

    local me = addon.Player:GetFullName("player")
    local groups = GroupItems()

    if AskingCount(groups) == 0 then
        Release()
        return
    end

    local council = addon.UI.MLFrame
    local host = council and council:ResponseSeat() and council:ResponseHost() or nil
    if host then
        dock = host
        HideInternally()
        council:SetResponseAvailable(true)
        if alert then council:AlertResponse() end
        if not host.IsActive() then
            dockLaid = false
            return
        end
    elseif dock then
        dock, dockLaid = nil, false
        council:SetResponseAvailable(false)
    end




    local owed = 0
    for _, group in ipairs(groups) do owed = owed + group.rollOwed end


    if not dock and dismissedRun ~= nil and dismissedRun == addon.Session:GetRunId() then
        if owed > 0 or OutstandingMax(groups) > dismissedMax then
            dismissedRun = nil
        else
            HideInternally()
            return
        end
    end

    if dock then
        Attach(dock.pane)
    else
        if not frame then Build() end
        Attach(frame.Content)
    end


    local reopening
    if dock then reopening = not dockLaid else reopening = not frame:IsShown() end
    dockLaid = dock ~= nil
    local sig = dock and dock.Signature()
    if sig ~= dockSig then
        reopening, dockSig = true, sig
        for i, e in ipairs(entries) do AnchorEntry(e, i) end
    end

    local shown = #groups
    local widestStrip = 0
    local pending = false


    local compact = not dock and addon.db.voterCompact
    local visible = math.min(shown, compact and COMPACT_CARDS or VISIBLE_CARDS)
    local built = math.min(shown, math.max(visible, #entries + CARDS_PER_PAINT))

    for i = 1, built do
        local group = groups[i]
        local e = entries[i] or CreateEntry(scroll.Content, i)

        e.icon:SetItem(group.link)

        local name, _, quality = C_Item.GetItemInfo(group.link)
        e.icon:SetQualityBorder(quality)

        local label = name or group.link or "?"
        if #group.sessions > 1 then
            label = addon.Locale.Format(T["%s  |cffffd100x%d|r"], label, #group.sessions)
        end
        e.name:SetText(label)
        if quality then
            local r, g, b = C_Item.GetItemQualityColor(quality)
            if r then e.name:SetTextColor(r, g, b) end
        else
            e.name:SetTextColor(S.Unpack(S.color.text))
        end

        PlaceDetail(e, WishText(group, me), DetailText(group, me))
        if PaintStatus(e, group) then pending = true end



        local key = group.key or group.link or tostring(group.sessions[1])
        local sameItem = e.groupKey == key
        if not sameItem and e.groupKey then
            e.flushNote()
            e.boundAt = GetTime()
        end
        e.groupKey = key
        e.noteSessions = group.sessions
        if not sameItem then
            e.noteGeneration = (e.noteGeneration or 0) + 1
            e.sentNote = group.note or ""
            e.suppressNoteUpdate = true
            e.noteEdit:SetText(e.sentNote)
            e.suppressNoteUpdate = false
            e.noteComposer:Hide()
            e.buttonRow:Show()

            UpdateNoteButton(e)
        end
        LayoutButtons(e, group)
        widestStrip = math.max(widestStrip, e.buttonRow:GetWidth())
        e:Show()
    end


    if pending and not verdictRetry then
        verdictRetry = true
        C_Timer.After(0.5, function()
            verdictRetry = false
            addon.Callbacks:Invalidate("voter")
        end)
    end
    if built < shown then addon.Callbacks:Invalidate("voter") end

    for i = shown + 1, #entries do
        if entries[i].groupKey then entries[i].flushNote() end
        entries[i]:Hide()
        entries[i].groupKey = nil
        entries[i].noteGeneration = (entries[i].noteGeneration or 0) + 1
        entries[i].noteSessions = nil
    end



    if reopening or shown ~= laidOutCount or widestStrip ~= laidOutWidth
        or visible ~= laidOutVisible then
        laidOutCount, laidOutWidth, laidOutVisible = shown, widestStrip, visible



        local countText = addon.Locale.Format(
            addon.Locale.Plural{ one = "%d ITEM", other = "%d ITEMS" }, #groups, #groups)
        if not dock then
            frame.Title:SetText(T["Loot response"])

            frame:SetTag((toggle and not addon.db.voterCompact) and "" or countText)
            P.AfterLayout(PlaceTag)
        elseif dock.SetCount then
            dock.SetCount(countText)
        end


        local entryH, gap = P.Snap(ENTRY_HEIGHT), P.Snap(S.size.ITEM_GAP)
        local function ListHeight(n)
            return n * (entryH + gap) - gap
        end

        local cardWidth = S.size.ROW_PAD + S.size.ICON + CLOCK_EXTRA / 2 + BUTTON_GAP
            + widestStrip + S.size.ROW_PAD
        local dockContent
        if dock then


            local top, pitch = DockTop(), entryH + gap
            local space = dock.Fit(cardWidth, ListHeight(visible) + top)

            local fit = math.max(1, math.floor((space - top + gap + 2) / pitch))
            local listH = fit * pitch - gap + top
            scroll:ClearAllPoints()
            P.Point(scroll, "TOPLEFT", dock.pane, "TOPLEFT", 0, 0)
            P.Point(scroll, "TOPRIGHT", dock.pane, "TOPRIGHT", SCROLL_CHANNEL, 0)
            P.Size(scroll, nil, listH)
            dockContent = listH + math.max(0, shown - fit) * pitch
        else


            titleProbe:SetFont(frame.Title:GetFont())
            titleProbe:SetText(T["Loot response"])
            local titleWidth = titleProbe:GetUnboundedStringWidth()
            local bandWidth = (type(titleWidth) == "number" and math.ceil(titleWidth) or 0)
                + TAG_OFFSET + frame.Tag:GetWidth()
                + ((addon.Session:GetTimerDuration() or 0) > 0 and timerReserve or 0)
                + S.size.GAP * 2 + (toggle and toggle:GetWidth() or 0) + frame.Close:GetWidth()
                + S.size.PAD * 2 + 24
            local windowWidth = math.max(MIN_WIDTH, cardWidth + S.size.PAD * 2, bandWidth)
            frame:SetSizeFromTopRight(windowWidth, frame:GetHeight())
            frame.Content.slcWidth = windowWidth - S.size.PAD * 2
            frame:ClampTitle()
            P.AfterLayout(PlaceTag)


            frame:SetHeightFromTop(P.Snap(frame.HeaderHeight + S.size.PAD) + ListHeight(visible)
                + P.Snap(S.size.PAD))
        end
        scroll:SetContentHeight(dockContent or ListHeight(shown))
    end
    if not dock then
        local wasShown = frame:IsShown()
        frame:Show()

        if shown <= 0 then
            chimedCount = 0
        elseif not wasShown and shown > chimedCount then
            S.PlayNotification("responseFrame")
        end
        if shown > 0 then chimedCount = math.max(chimedCount, shown) end
    end


    if not dock and reopening and owed > 0 then
        frame:Raise()
        addon.Log:D("UI", "voter frame reopened for", owed, "owed roll(s)")
    end



    VoterFrame:UpdateTimers()
end



local function Paint()
    local started = debugprofilestop()
    local cards = #entries
    PaintWindow()
    if #entries > cards then
        addon.Log:D("UI", ("voter frame first paint with %d new card(s): %.2f ms")
            :format(#entries - cards, debugprofilestop() - started))
    end

    if rollLogPending then
        addon.Log:D("UI", "roll requested,", rollLogPending, "owed by",
            tostring(addon.Player:GetFullName("player")),
            "- window", Shown() and "shown" or "still hidden")
        rollLogPending = nil
    end
end




local measureButton
function VoterFrame:MinWidth()
    if not S then return MIN_WIDTH end
    measureButton = measureButton or S.Button(frame or UIParent, "", { height = RESPONSE_BUTTON_H })
    measureButton:Hide()
    local strip = NOTE_BUTTON_WIDTH
    local labels = {}
    for _, response in ipairs(addon.Config:Responses()) do labels[#labels + 1] = response.text end
    labels[#labels + 1] = T["Pass"]
    for _, text in ipairs(labels) do
        measureButton:SetLabel(text)
        strip = strip + BUTTON_GAP + measureButton:GetWidth()
    end
    local card = S.size.ROW_PAD + S.size.ICON + CLOCK_EXTRA / 2 + BUTTON_GAP + strip
        + S.size.ROW_PAD
    return math.max(MIN_WIDTH, card + S.size.PAD * 2)
end


function VoterFrame:ForgetLayout()
    dockLaid = false
    laidOutCount, laidOutWidth, laidOutVisible = nil, nil, nil
end

function VoterFrame:Refresh()
    if not view then return end
    addon.Callbacks:Invalidate("voter")
    addon.Callbacks:PaintNow("voter")
end





function VoterFrame:Init()
    S = addon.Style
    L = addon.Layout
    P = addon.Pixel
    SCROLL_CHANNEL = S.size.SCROLLBAR_W + S.size.SCROLLBAR_GAP
    TAG_OFFSET = S.size.TAG_GAP
    BUTTON_INSET = S.size.ROW_PAD - 2



    local _, bodyHeight = S.fontBody:GetFont()
    ENTRY_HEIGHT = S.size.ROW_PAD
        + S.size.ICON + S.size.ITEM_GAP
        + RESPONSE_BUTTON_H + S.size.ROW_PAD
        - (math.floor(tonumber(bodyHeight) or 12) + 2)



    ticker = CreateFrame("Frame", nil, UIParent)
    ticker:Hide()
    local sinceTick = 0
    ticker:SetScript("OnUpdate", function(_, elapsed)
        sinceTick = sinceTick + elapsed
        if sinceTick < 1 then return end
        sinceTick = sinceTick % 1
        VoterFrame:UpdateTimers()
    end)




    view = addon.Callbacks:RegisterView("voter", {
        interval = 0.1,
        shown = function()
            return (frame ~= nil and frame:IsShown()) or addon.Session:IsRunning()
        end,
        paint = Paint,
    })
    VoterFrame.view = view

    P.OnRescale(function() if frame then P.AfterLayout(PlaceTag) end end)


    P.OnRescale(function()
        for i, e in ipairs(entries) do
            AnchorEntry(e, i)
            e.stripSig = nil
            e.clockTemplate = nil
        end
        clockWidths = {}
        laidOutCount, laidOutWidth, laidOutVisible = nil, nil, nil
        addon.Callbacks:Invalidate("voter")
    end)

    addon.Callbacks:Register("RunStarted", function()

        dismissedRun, dismissedMax = nil, 0
        if scroll then scroll.ScrollBar:SetValue(0) end
        addon.Callbacks:Invalidate("voter")
    end)

    addon.Callbacks:Register("SessionChanged", function(session, kind, candidate)
        if VoterFrame.Concerns(kind, candidate) then
            addon.Callbacks:Invalidate("voter", session, kind, candidate)
        end
    end)



    addon.Callbacks:Register("RollRequested", function(sessions, names)
        local me = addon.Player:GetFullName("player")
        local owed = 0
        for _, item in ipairs(addon.Session:GetItems()) do
            if not item.removed and not item.awarded and addon.Roll.OwedBy(item, me) then owed = owed + 1 end
        end
        if owed > 0 then dismissedRun, dismissedMax = nil, 0 end

        dockAlert = dockAlert or AskedOfMe(sessions, names, me)



        rollLogPending = owed
        addon.Callbacks:Invalidate("voter")
    end)
    addon.Callbacks:Register("RunEnded", function()
        Release()
    end)


    local function SeatChanged() addon.Callbacks:Invalidate("voter") end
    addon.Callbacks:Register("LootMasterChanged", SeatChanged)
    addon.Callbacks:Register("CouncilChanged", SeatChanged)
    addon.Callbacks:Register("SharedConfigChanged", SeatChanged)
    addon.Callbacks:Register("RosterChanged", SeatChanged)



    addon.Restrictions:OnChange(function() addon.Callbacks:Invalidate("voter") end)

    addon.Log:I("UI", "voter frame ready")
end


function VoterFrame:SetCompact(on)
    addon.db.voterCompact = on and true or false
    if not frame then return end
    if frame.SetToggleState then frame:SetToggleState(on and true or false) end

    laidOutCount = nil
    P.AfterLayout(frame.ClampTitle)
    VoterFrame:Refresh()
end



function VoterFrame:Toggle()
    if dock and dock.IsActive() then
        addon.UI.MLFrame:Close()
        return "closed"
    end
    if not dock and frame and frame:IsShown() then
        frame:Hide()
        return "closed"
    end
    return VoterFrame:Open()
end


function VoterFrame:Open()
    if not view then return false end


    dismissedRun, dismissedMax = nil, 0
    VoterFrame:Refresh()
    if dock then return addon.UI.MLFrame:ShowResponse() end
    if not (frame and frame:IsShown()) then return false end
    frame:Raise()
    return true
end


function VoterFrame:HasQuestions()
    return addon.Session:IsRunning() and AskingCount(GroupItems()) > 0
end
