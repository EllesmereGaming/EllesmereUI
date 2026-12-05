if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Mail_AddressBook.lua -- recipients for the Send page: recent names,
--  alts (the EllesmereUI character roster), friends and guild members in one
--  filterable list, plus inline name completion for the To box.
--  Book.Toggle(anchor, onPick) opens it under anchor; a click calls onPick(name).
-------------------------------------------------------------------------------
local ns = select(2, ...)
local EUI = EllesmereUI

local Book = {}
ns.AddressBook = Book

local UI = ns.UI

-------------------------------------------------------------------------------
--  Names
-------------------------------------------------------------------------------
---This character's full name, as mail addresses it.
function Book.MyName()
    local first, surname = (UnitNameUnmodified or UnitName)("player")
    return EUI.WithSurname(first, surname, true)
end

function Book.ClassColorName(name, class)
    local c = class and RAID_CLASS_COLORS[class]
    return c and ("|c%s%s|r"):format(c.colorStr, name) or name
end

-- The recipients themselves come from EllesmereUI.MailContacts (shared with
-- the Blizzard Skins+ Alt List): the character roster, the guild, Battle.net
-- friends' characters, and how far mail reaches each.
local MC = EUI.MailContacts

-- The order the player picked for the book (MailContacts.Sorter: "recent",
-- "level" or "name").
local function SortKind() return ns.P().bookSort or "recent" end

-- The alts, built (Book.Alts reads them through the kept lists).
local function BuildAlts()
    local out = {}
    local me, ctx = EUI.CharGUID(), MC.ReachContext()
    local hidden = MC.Hidden()
    for guid, e in pairs(MC.Roster()) do
        if guid ~= me and not (hidden and hidden[guid]) and (not EUI.IS_FOREVER or e.realmKey == ctx.own) then
            local target, _, limited = MC.Reach(e, ctx)
            if not (EUI.IS_FOREVER and limited) then
                out[#out + 1] = { name = target, realmKey = e.realmKey, class = e.class, level = e.level,
                    seen = e.seen or 0, limited = limited or nil, guid = guid }
            end
        end
    end
    table.sort(out, MC.Sorter(SortKind()))
    return out
end

local guildPool = {}  -- the guild entries' tables, reused from list to list

-- The book's sections, in order: id and title.
Book.SECTIONS = {
    { id = "recent",  label = EllesmereUI.L("Recent") },
    { id = "alts",    label = EllesmereUI.L("Alts") },
    { id = "friends", label = EllesmereUI.L("Friends") },
    { id = "guild",   label = EllesmereUI.L("Guild") },
}

local function Gather(id)
    if id == "recent" then
        -- last sent first, as kept
        local list = {}
        for _, name in ipairs(ns.MailSend.GetRecent()) do list[#list + 1] = { name = name, alt = true } end
        return list
    end
    if id == "alts" then
        local list = BuildAlts()
        for _, a in ipairs(list) do a.alt = true end
        return list
    end
    local now = time()
    local list = {}
    if id == "friends" then
        -- the character friend list (retail; WoW Forever has none)
        for i = 1, C_FriendList.GetNumFriends() or 0 do
            local f = C_FriendList.GetFriendInfoByIndex(i)
            local name = type(f) == "table" and EUI.PlainString(f.name)
            if name then
                local online = f.connected == true
                list[#list + 1] = { name = Ambiguate(name, "mail"),
                    class = EUI.ClassTokenFromLocalized(EUI.PlainString(f.className)),
                    level = type(f.level) == "number" and not EUI.IsSecret(f.level) and f.level or nil,
                    online = online, seen = online and now or 0 }
            end
        end
        -- WoW Forever: Battle.net friends' characters seen in this game, those mail reaches
        if EUI.IS_FOREVER then
            local bnet, ctx = {}, MC.ReachContext()
            MC.GatherFriends(bnet, now)
            for key, e in pairs(bnet) do
                local target, _, limited = MC.Reach(e, ctx)
                if not limited then
                    list[#list + 1] = { name = target, class = e.class, level = e.level, online = e.seen == now, seen = e.seen,
                        friendKey = key }
                end
            end
        end
    else
        local members = {}
        MC.GatherGuild(members, guildPool, EUI.CharGUID(), now)
        for _, e in pairs(members) do
            -- an online member is seen now
            list[#list + 1] = { name = e.target, class = e.class, level = e.level, online = e.seen == now, seen = e.seen }
        end
    end
    table.sort(list, MC.Sorter(SortKind()))
    return list
end

-- Every section's entries, gathered once and kept until something they come
-- from changes (Book.Invalidate): typing a name or a filter reads only these.
local cached

---Drops the kept lists: the guild, friends, recent recipients, a removed
---character or the sort order changed.
function Book.Invalidate() cached = nil end

local function Lists()
    if cached then return cached end
    local lists, known = {}, {}
    for _, s in ipairs(Book.SECTIONS) do
        lists[s.id] = Gather(s.id)
        for _, e in ipairs(lists[s.id]) do
            if e.class and not known[e.name] then known[e.name] = e end
        end
    end
    -- a recent recipient met again among the alts, friends or guild: its class and level
    for _, e in ipairs(lists.recent) do
        local k = known[e.name]
        if k then e.class, e.level = k.class, k.level end
    end
    cached = lists
    return lists
end

---This account's other characters that mail reaches, in the book's order:
---any on this realm or a connected one, either faction; another realm
---(Warbound items only) is listed dimmed (limited). WoW Forever: the same
---ruleset and faction only. The Alt List's ignored characters stay out.
function Book.Alts() return Lists().alts end

---One section's entries ("recent", "alts", "friends" or "guild"), in the
---book's order; recent recipients carry the class met elsewhere in the book.
function Book.Section(id) return Lists()[id] or {} end

---Flat list for the popup: section headers ({ header, id, count, online })
---followed by their entries ({ name, class, level, online, alt, limited }).
---only: one section's id, or nil for all of them.
function Book.Collect(filter, only)
    filter = filter and filter:lower() or ""
    local me = Book.MyName()
    local lists = Lists()
    local seen, out = {}, {}
    for _, s in ipairs(Book.SECTIONS) do
        if not only or only == s.id then
            local kept, online = {}, 0
            for _, e in ipairs(lists[s.id]) do
                if e.name and e.name ~= me and not seen[e.name]
                    and (filter == "" or e.name:lower():find(filter, 1, true)) then
                    seen[e.name] = true
                    kept[#kept + 1] = e
                    if e.online then online = online + 1 end
                end
            end
            if #kept > 0 then
                out[#out + 1] = { header = s.label:upper(), id = s.id, count = #kept, online = online }
                for _, e in ipairs(kept) do out[#out + 1] = e end
            end
        end
    end
    return out
end

-------------------------------------------------------------------------------
--  Popup: the sections on the left (All, Recent, Alts, Friends, Guild), the
--  name filter and the list on the right
-------------------------------------------------------------------------------
local POPUP_W, SIDE_W = 380, 90
local ICON_SIZE = 14
local NAME_X = 8 + ICON_SIZE + 5

-- EllesmereUI's class icons (the Alt List's and the friends tiles' art); no
-- icon for a name whose class is unknown (a recent recipient never met).
local ICON_SPRITE = EUI.FriendsKit.ClassIconSprite("modern")
local function ClassIcon(tex, class)
    local coords = class and EUI.CLASS_ICON_SPRITE_COORDS[class]
    if not coords then tex:Hide() return end
    tex:SetTexture(ICON_SPRITE)
    tex:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    tex:Show()
end

local popup, onPickFn
local RowMenu -- below

local function Refresh()
    if popup and popup:IsShown() then
        popup.list:SetData(Book.Collect(popup.search:GetText(), popup.only))
    end
end

local function Pick(name)
    if onPickFn then onPickFn(name) end
    popup:Hide()
end

local function PaintSide()
    local r, g, b = UI.GetAccent()
    for _, btn in ipairs(popup.side) do
        local on = btn.id == popup.only
        btn.bar:SetColorTexture(r, g, b, 1)
        btn.bar:SetShown(on)
        btn.sel:SetShown(on)
        local c = on and 1 or (btn:IsMouseOver() and 0.85 or 0.6)
        btn.text:SetTextColor(c, c, c)
    end
end

local function CreateSide()
    local side = CreateFrame("Frame", nil, popup)
    side:SetPoint("TOPLEFT", 1, -1)
    side:SetPoint("BOTTOMLEFT", 1, 1)
    side:SetWidth(SIDE_W)
    local bg = side:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0.03)
    local edge = side:CreateTexture(nil, "ARTWORK")
    edge:SetWidth(1)
    edge:SetPoint("TOPRIGHT")
    edge:SetPoint("BOTTOMRIGHT")
    edge:SetColorTexture(1, 1, 1, 0.08)
    popup.sideFrame = side

    popup.side = {}
    local defs = { { label = EllesmereUI.L("All") } }
    for _, s in ipairs(Book.SECTIONS) do defs[#defs + 1] = { id = s.id, label = s.label } end
    for i, def in ipairs(defs) do
        local btn = CreateFrame("Button", nil, side)
        btn:SetHeight(22)
        btn:SetPoint("TOPLEFT", 0, -8 - (i - 1) * 22)
        btn:SetPoint("TOPRIGHT", -1, -8 - (i - 1) * 22)
        btn.id = def.id
        btn.sel = btn:CreateTexture(nil, "BACKGROUND", nil, 2)
        btn.sel:SetAllPoints()
        btn.sel:SetColorTexture(1, 1, 1, 0.06)
        btn.bar = btn:CreateTexture(nil, "ARTWORK")
        btn.bar:SetWidth(2)
        btn.bar:SetPoint("TOPLEFT")
        btn.bar:SetPoint("BOTTOMLEFT")
        btn.text = UI.Text(btn, "GameFontHighlight", def.label, "LEFT")
        UI.SetFont(btn.text, 12)
        btn.text:SetPoint("LEFT", 10, 0)
        btn:SetScript("OnEnter", PaintSide)
        btn:SetScript("OnLeave", PaintSide)
        btn:SetScript("OnClick", function()
            popup.only = btn.id
            PaintSide()
            popup.list.offset = 0
            Refresh()
        end)
        popup.side[i] = btn
    end
    UI.OnAccent(function() if popup:IsShown() then PaintSide() end end)
end

-- Right-click on an alt, or (WoW Forever) a Battle.net friend's character:
-- forget one that was deleted or moved; the game never says so. Shared with
-- the Blizzard Skins+ Alt List, which leaves it out as well.
RowMenu = function(row, e)
    if not (e.guid or e.friendKey) then return end
    EUI.ShowContextMenu(row, {
        { text = "Remove Character",
          tooltip = e.guid and "Forgets a deleted or moved character until you next log into it."
              or "Forgets this character until it is seen online again.",
          onClick = function()
              if e.friendKey then
                  if MC.ForgetFriend(e.friendKey) then Book.Invalidate() Refresh() end
                  return
              end
              EUI:ShowConfirmPopup({
                  title       = "Remove Character",
                  message     = EllesmereUI.Lf("Remove %s from your alts? It comes back when you next log into it.", e.name),
                  confirmText = "Remove",
                  cancelText  = "Cancel",
                  onConfirm   = function()
                      if MC.RemoveChar(e.guid) then
                          Book.Invalidate()
                          Refresh()
                          ns:Fire("SEND_CHANGED") -- the Send page's alt buttons
                      end
                  end,
              })
          end },
    })
end

-- A click outside the book closes it. Left alone: the book itself, the
-- button that toggles it (its own click does), and whatever sits above it
-- (the right-click menu, the Remove confirmation).
local STRATA_RANK = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5,
    FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
local toggleButton

local function Within(f, root)
    while f do
        if f == root then return true end
        f = f:GetParent()
    end
    return false
end

local function ClickedOutside()
    local foci = GetMouseFoci and GetMouseFoci()
    local f = foci and foci[1]
    if not f and GetMouseFocus then f = GetMouseFocus() end
    if not f or f == WorldFrame then return true end
    if Within(f, popup) or (toggleButton and Within(f, toggleButton)) then return false end
    local mine, theirs = STRATA_RANK[popup:GetFrameStrata()] or 0, STRATA_RANK[f:GetFrameStrata()] or 0
    return theirs <= mine
end

local function CreatePopup()
    popup = CreateFrame("Frame", nil, UIParent)
    popup:SetScript("OnEvent", function(self, event)
        if event == "GLOBAL_MOUSE_DOWN" and ClickedOutside() then self:Hide() end
    end)
    popup:SetWidth(POPUP_W)
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:EnableMouse(true)
    popup:SetClampedToScreen(true)
    popup:Hide()
    UI.StyleInput(popup)
    CreateSide()

    popup.search = UI.SearchBox(popup, POPUP_W - SIDE_W - 16, EllesmereUI.L("Filter names..."), Refresh)
    popup.search:SetPoint("TOPLEFT", popup.sideFrame, "TOPRIGHT", 8, -7)
    popup.search:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -8, -8) -- fills the book, whatever its width
    -- Esc in the filter closes the book, not the mailbox
    popup.search:SetScript("OnEscapePressed", function() popup:Hide() end)
    popup.search:SetScript("OnEnterPressed", function()
        for _, e in ipairs(popup.list.data) do
            if not e.header then Pick(e.name) return end
        end
    end)

    popup.list = UI.List(popup, 20, function(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(ICON_SIZE, ICON_SIZE)
        row.icon:SetPoint("LEFT", 8, 0)
        row.name = UI.Text(row, "GameFontHighlight", "", "LEFT", true)
        row.name:SetPoint("LEFT", NAME_X, 0)
        row.name:SetPoint("RIGHT", -60, 0)
        row.info = UI.Text(row, "GameFontDisableSmall", "", "RIGHT")
        row.info:SetPoint("RIGHT", -22, 0)
        row.info:SetWidth(36)
        -- online: EllesmereUI's friends orb at the right edge (offline rows are dimmed)
        row.orb = row:CreateTexture(nil, "OVERLAY")
        row.orb:SetSize(14, 14)
        row.orb:SetPoint("RIGHT", -4, 0)
        if EUI.FriendsKit and EUI.FriendsKit.StatusOrbArt then
            EUI.FriendsKit.StatusOrbArt(row.orb)
        else
            row.orb:SetColorTexture(1, 1, 1, 1)
            row.orb:SetSize(6, 6)
        end
        row.orb:SetVertexColor(0.2, 1, 0.2, 1)
        row.orb:Hide()
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnClick", function(r, button)
            local e = r.item
            if not e or e.header then return end
            if button == "RightButton" then RowMenu(r, e) return end
            Pick(e.name)
        end)
    end, function(row, e)
        if e.header then
            row:EnableMouse(false)
            row.icon:Hide()
            row.name:ClearAllPoints()
            row.name:SetPoint("LEFT", 4, 0)
            row.name:SetPoint("RIGHT", -6, 0)
            local plain = e.id == "alts" or e.id == "recent"
            local count = plain and tostring(e.count) or EllesmereUI.Lf("%d / %d online", e.online, e.count)
            row.name:SetText(("|cff8b949e%s|r  |cff5a6270%s|r"):format(e.header, count))
            row.name:SetAlpha(1)
            row.info:SetText("")
            row.orb:Hide()
            return
        end
        row:EnableMouse(true)
        row.name:ClearAllPoints()
        row.name:SetPoint("LEFT", NAME_X, 0)
        row.name:SetPoint("RIGHT", -60, 0)
        ClassIcon(row.icon, e.class)
        -- your own alts are not "online"; the logged-in one is you
        row.orb:SetShown(e.online and not e.alt and true or false)
        row.icon:SetAlpha(((e.online or e.alt) and not e.limited) and 1 or 0.55)
        row.name:SetText(Book.ClassColorName(e.name, e.class))
        -- offline, or (another realm) Warbound items only: dimmed
        row.name:SetAlpha(((e.online or e.alt) and not e.limited) and 1 or 0.55)
        local level = e.level and e.level > 0 and ("|cff8b949e" .. e.level .. "|r") or ""
        row.info:SetText(level)
    end)
    popup.list:SetPoint("TOPLEFT", popup.sideFrame, "TOPRIGHT", 6, -37)
    popup.list:SetPoint("BOTTOMRIGHT", -4, 6)

    popup:SetScript("OnShow", function()
        -- fresh online states; the list redraws when they arrive
        if IsInGuild() then C_GuildInfo.GuildRoster() end
        C_FriendList.ShowFriends()
        popup.search:SetText("")
        PaintSide()
        Refresh()
        popup.search:SetFocus()
        popup:RegisterEvent("GLOBAL_MOUSE_DOWN") -- clicks outside close it (ClickedOutside)
    end)
    popup:SetScript("OnHide", function(self) self:UnregisterEvent("GLOBAL_MOUSE_DOWN") end)
end

---Opens the book docked in `page` (the Send page), or closes it when open:
---flush with the left edge of `top` (the recipient box), from under it to
---the page's bottom, above the page's own controls.
---@param button Frame|nil the button that toggles the book (its clicks are its own)
function Book.Toggle(page, top, onPick, button)
    if not popup then CreatePopup() end
    toggleButton = button
    if popup:IsShown() then popup:Hide() return end
    onPickFn = onPick
    popup:SetParent(page) -- hides with its window
    popup:SetFrameStrata(page:GetFrameStrata())
    popup:SetFrameLevel(page:GetFrameLevel() + 30)
    popup:ClearAllPoints()
    -- under the recipient box and flush with its left edge, in the page's own units
    local bottom, pageTop = top:GetBottom(), page:GetTop()
    local left, pageLeft = top:GetLeft(), page:GetLeft()
    local x = (left and pageLeft) and (left - pageLeft) or 0
    local y = (bottom and pageTop) and (bottom - pageTop - 6) or -44
    -- a narrow page: the book no wider than the room from the recipient box to the page edge
    popup:SetWidth(math.min(POPUP_W, math.max(page:GetWidth() - x, 240)))
    popup:SetPoint("TOPLEFT", page, "TOPLEFT", x, y)
    popup:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", x, 0)
    popup:Show()
end

function Book.Hide() if popup then popup:Hide() end end
function Book.IsShown() return popup and popup:IsShown() or false end

local function Changed()
    Book.Invalidate()
    Refresh()
end
ns:On("GUILD_ROSTER_UPDATE", Changed)
ns:On("FRIENDLIST_UPDATE", Changed)
-- a new recent recipient
ns:On("MAIL_SEND_SUCCESS", Book.Invalidate)
-- each visit starts from fresh lists
ns:On("MAIL_SHOW", Book.Invalidate)
-- WoW Forever: a Battle.net friend entering this game is remembered (the shared store)
ns:On("BN_FRIEND_INFO_CHANGED", function(index)
    if not EUI.IS_FOREVER or not index or InCombatLockdown() then return end
    EUI.MailContacts.RememberFriend(C_BattleNet.GetFriendAccountInfo(index), time())
    Changed()
end)

-------------------------------------------------------------------------------
--  Name completion: the rest of the first known name that starts with what
--  was typed, drawn dim behind the typed text. Tab, Enter or leaving the box
--  accepts it; edit:AcceptSuggestion() lets the Send button take it too.
-------------------------------------------------------------------------------
function Book.Complete(prefix)
    if not prefix or prefix == "" then return nil end
    local p = prefix:lower()
    for _, e in ipairs(Book.Collect("")) do
        if not e.header and e.name:lower():sub(1, #p) == p then return e.name end
    end
end

function Book.AttachAutocomplete(edit)
    -- the whole name in grey under the box's own text, from the same spot:
    -- typed letters cover their grey copies, the rest shows after them
    local ghost = UI.Names(edit:CreateFontString(nil, "BACKGROUND", nil, 7))
    ghost:SetTextColor(0.45, 0.45, 0.45)
    ghost:Hide()
    local suggestion, madeFor

    local function hide()
        suggestion, madeFor = nil, nil
        ghost:Hide()
    end

    local function update()
        local text = edit:GetText() or ""
        local full = text ~= "" and Book.Complete(text) or nil
        if not full or #full <= #text then return hide() end
        madeFor, suggestion = text, full
        UI.SetFont(ghost, edit.fontSize or 12)
        ghost:ClearAllPoints()
        ghost:SetPoint("LEFT", edit, "LEFT", edit:GetTextInsets() or 0, 0)
        ghost:SetText(text .. full:sub(#text + 1))
        ghost:Show()
    end

    function edit:AcceptSuggestion()
        if not suggestion then return end
        local full = suggestion
        hide()
        self:SetText(full)
        self:SetCursorPosition(#full)
    end

    edit:HookScript("OnTextChanged", function(self, userInput)
        if userInput then
            update()
        elseif suggestion and (self:GetText() or "") ~= madeFor then
            hide() -- set from code (picked from the book, cleared after sending)
        end
    end)
    -- cursor moved back into the text: the suggestion no longer fits
    edit:HookScript("OnCursorChanged", function(self)
        if suggestion and self:GetCursorPosition() < #(self:GetText() or "") then hide() end
    end)
    edit:HookScript("OnEditFocusLost", function(self) self:AcceptSuggestion() end)
    edit:SetScript("OnTabPressed", function(self) self:AcceptSuggestion() end)
    edit:SetScript("OnEnterPressed", function(self) self:AcceptSuggestion() self:ClearFocus() end)
end
