if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags_OfflineView.lua
--  offline bank views (data from EllesmereUIBags_Offline.lua):
--    * bags: an alt button, then "Name's Inventory". picking an alt shows
--      their bags and the sidebar counts/filters their stuff. bank in the
--      bags sidebar (selection -3) shows their bank or the warbank.
--    * bank window: same button and "Name's Bank". an alt's bank shows over
--      the live one, with their tabs over the live sidebar. Away from a banker
--      it opens on the saved banks alone (ns.ToggleSavedBank, an option).
--
--  each view is a panel over the window's item area. the bags lay out no live
--  items under it, the bank's just fade out (alpha only, the secure buttons
--  never move). the bags call ns.OfflinePanel after every refresh, the bank
--  hooks its RefreshInventory, and a paint only happens when something it shows moved.
--  our item buttons are display only and never touch a real slot, so it's all
--  safe in combat. hover for tooltips, shift-click links, ctrl-click previews,
--  and the window's search filters it too.
-------------------------------------------------------------------------------
local EUI = EllesmereUI
-- the dim grey of an alt's "(Alt)" title mark, made once
local ALT_GREY = EUI.HexColor(0.6, 0.6, 0.6)
local ns = select(2, ...)
local Offline = ns.Offline
local I = ns._bagsInternals
if not (Offline and I) then return end  -- a bags file didn't load

local GetItemInfo, GetItemInfoInstant = C_Item.GetItemInfo, C_Item.GetItemInfoInstant
local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end

-- the bags' slot size and spacing (their sliders; OnSlotMetrics below)
local SLOT_SIZE, SPACING = I.SLOT_SIZE, I.SPACING
local BAR_H, PAD = 24, 10  -- same height as the sidebar header
local ITEM_CLASS_WEAPON, ITEM_CLASS_ARMOR = Enum.ItemClass.Weapon, Enum.ItemClass.Armor
local BANK_VIEW = -3
ns.OFFLINE_BANK_VIEW = BANK_VIEW

local function GetFont() return EUI.GetFontPath("bags") end
local SetFont = ns.SetBagFont
local Hex = Offline.ClassHex

-------------------------------------------------------------------------------
--  views: one per window. v.key is the picked alt (nil = this character),
--  v.mode is what the panel shows ("bags" | "bank" | nil).
-------------------------------------------------------------------------------
-- title text per window (functions so they read the current locale)
local bagsView = { win = EUI_Bags, viewTab = "bank", slots = {}, heads = {}, tabs = {},
    plain = function() return EllesmereUI.L("Inventory") end,
    word = function(name) return EllesmereUI.Lf("%1$s's Inventory", name) end }
local bankView = { win = _G.EUI_BankFrame, viewTab = "bank", slots = {}, heads = {}, tabs = {},
    plain = function() return EllesmereUI.L("Bank") end,
    word = function(name) return EllesmereUI.Lf("%1$s's Bank", name) end }
local views = { bagsView, bankView }
local moneyN = 0

-- a new slot size: header lines take the new inset (the next paint lays out the rest)
ns.OnSlotMetrics(function(m)
    SLOT_SIZE, SPACING = m[1], m[2]
    for _, v in ipairs(views) do
        for _, f in ipairs(v.heads) do
            f.line:ClearAllPoints()
            f.line:SetPoint("LEFT", f._label, "RIGHT", 6, 0)
            f.line:SetPoint("RIGHT", -SPACING, 0)
        end
    end
end)

local function ShownKey(v) return v.key or Offline.CurrentKey() end

-- v.viewTab: "bank" | "warband" (all tabs, by category), "onebank" |
-- "onewarband" (all tabs, one block), "tabsbank" | "tabswarband" (a section a
-- tab) or "bank:2" | "warband:1" (one tab). Returns bank, tab, one, tabs
local function TabKind(v)
    local key = v.viewTab
    local one, tabs = key:sub(1, 3) == "one", key:sub(1, 4) == "tabs"
    if one then key = key:sub(4) elseif tabs then key = key:sub(5) end
    local kind, i = key:match("^(%a+):?(%d*)$")
    return kind or "bank", tonumber(i), one, tabs
end

-- whose per-character item filings a Syndicator key ("Name-Realm") reads: nil
-- for this character; an alt's roster GUID, from the one roster entry of that
-- name and realm (retail: name + realmKey; WoW Forever keeps the ruleset and
-- the full name there, so the name alone, or its first word); none or more
-- than one: the key itself, which no GUID-keyed entry matches (shared filings
-- only, never another character's)
local function RosterKey(key)
    if not key or key == Offline.CurrentKey() then return nil end
    local name, realm = key:match("^([^-]+)%-(.+)$")
    local chars = name and EUI.Chars()
    if not chars then return key end
    local forever, found = EUI.IS_FOREVER == true, nil
    for guid, e in pairs(chars) do
        if type(e) == "table" and type(e.name) == "string"
           and (e.name == name or (forever and e.name:match("^(%S+)") == name))
           and (forever or e.realmKey == realm) then
            if found then return key end
            found = guid
        end
    end
    return found or key
end

-- whose item assignments sort a view: the shown character's; the warband
-- tabs, shared by all, sort as the live warband view (this character's)
local function OfflineOwner(v)
    if v.mode == "bank" and TabKind(v) == "warband" then return nil end
    return RosterKey(ShownKey(v))
end

-- drop a pick that doesn't resolve anymore (option off, forgotten, source changed)
local function AltKey(v)
    if not v.key then return nil end
    if not Offline.Enabled() or v.key == Offline.CurrentKey() or not Offline.Char(v.key) then
        v.key = nil
        return nil
    end
    return v.key
end

-- the alt whose bags are showing (nil if it's this character)
function ns.OfflineAlt() return AltKey(bagsView) end

local Gold  -- below
-- the bags footer while an alt shows: their saved currencies and gold
-- (nil when it's this character)
function ns.OfflineAltFooter()
    if not AltKey(bagsView) then return nil end
    local c = Offline.Char(bagsView.key)
    return type(c.currency) == "table" and c.currency or _emptyP, Gold({ key = bagsView.key })
end

-- the search the game has applied (both windows share it), lower-cased
local function Query()
    return (EUI_Bags._appliedSearch or ""):lower()
end

local Paint, PaintSide, SyncSide, SyncBank  -- forward

-- the window follows items that took another height (was: the one before)
local function Follow(v, was)
    if v.fitH == was then return end
    if v == bagsView then ns.FitBagsToOffline(v.fitH) else ns.FitWindowWidth(v.win) end
end

local function Repaint(v)
    if v.scroll then v.scroll:SetVerticalScroll(0) end
    local was = v.fitH
    Paint(v, true)
    Follow(v, was)
end

-- rebuild the window around a new pick
local function Rebuild(v)
    if v.scroll then v.scroll:SetVerticalScroll(0) end
    if v == bagsView then
        if EUI_Bags:IsVisible() then EUI_Bags:RefreshInventory() end
    else
        SyncBank()
    end
end

-------------------------------------------------------------------------------
--  the title: an alt button, then "Name's Inventory" (or "Name's Bank") for
--  whoever's showing.
-------------------------------------------------------------------------------
-- delete an alt's saves, asked first. either window showing them goes back
-- to this character
local function AskForget(c)
    EUI:ShowConfirmPopup({
        title       = "Delete Saved Data",
        message     = EllesmereUI.Lf("Delete %1$s's saved data from Syndicator? It is saved again the next time you log in on that character.", c.name),
        confirmText = "Delete",
        cancelText  = "Cancel",
        outsidePanel = true,
        onConfirm   = function()
            Offline.Forget(c.key)
            for _, w in ipairs(views) do
                if w.key == c.key then w.key = nil; Rebuild(w) end
            end
        end,
    })
end

-- realm headers (only with more than one realm), each alt with an x to delete it
local function OpenPicker(v, owner)
    local items, realm = {}, nil
    local chars, realms = Offline.Characters(), {}
    for _, c in ipairs(chars) do realms[c.realm] = true end
    local manyRealms = next(realms) ~= nil and next(realms, next(realms)) ~= nil
    local function Off() return true end
    local shown = ShownKey(v)
    for _, c in ipairs(chars) do
        if manyRealms and c.realm ~= realm then
            realm = c.realm
            items[#items + 1] = { text = realm, noLoc = true, isDisabled = Off }
        end
        items[#items + 1] = { text = Hex(c.class) .. c.name .. "|r", noLoc = true, isActive = shown == c.key,
            onClick = function()
                v.key = not c.current and c.key or nil
                Rebuild(v)
            end,
            onRemove = not c.current and function() AskForget(c) end or nil,
            removeTip = EllesmereUI.L("Delete saved data") }
    end
    if #chars < 2 then
        items[#items + 1] = { text = EllesmereUI.L("No other characters saved yet."), noLoc = true, isDisabled = Off }
    end
    EUI.ShowContextMenu(owner, items, { below = true, fontKey = "bags", closeWith = owner })
end

-- a small square icon button, the alt button's look (also the bags' visibility
-- button). icon: a texture path; atlas: forever's icon when it has one
function ns.SmallIconButton(parent, icon, atlas, tip, onClick)
    local forever = ns.BagsForever()
    local scale = parent:GetParent()._foreverBagFrameScale or 1
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(20 * scale, 20 * scale)

    local bg
    if forever and C_Texture.GetAtlasInfo("common-button-tertiary-square-normal") then
        button:SetNormalAtlas("common-button-tertiary-square-normal")
        if C_Texture.GetAtlasInfo("common-button-tertiary-square-pressed") then
            button:SetPushedAtlas("common-button-tertiary-square-pressed")
        end
        if C_Texture.GetAtlasInfo("common-button-tertiary-square-hover") then
            button:SetHighlightAtlas("common-button-tertiary-square-hover")
        end
    else
        bg = button:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(1, 1, 1, 0.06)
        EUI.MakeBorder(button, 1, 1, 1, 0.15, EUI.PP)
    end

    local tex = button:CreateTexture(nil, "OVERLAY")
    if forever and atlas and C_Texture.GetAtlasInfo(atlas) then
        tex:SetAtlas(atlas)
        tex:SetDesaturated(true)
        tex:SetSize(15 * scale, 13 * scale)
    else
        tex:SetTexture(icon)
        tex:SetSize(14 * scale, 14 * scale)
    end
    if forever then tex:SetVertexColor(1, 0.86, 0.63) end
    tex:SetPoint("CENTER")
    tex:SetAlpha(0.8)
    button.icon = tex

    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", function(self)
        tex:SetAlpha(1)
        if bg then bg:SetColorTexture(1, 1, 1, 0.14) end
        EUI.ShowWidgetTooltip(self, tip())
    end)
    button:SetScript("OnLeave", function()
        tex:SetAlpha(0.8)
        if bg then bg:SetColorTexture(1, 1, 1, 0.06) end
        EUI.HideWidgetTooltip()
    end)
    return button
end

local function CreatePickerButton(v, header)
    return ns.SmallIconButton(header, "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-person.png",
        "socialqueuing-icon-group", function() return EllesmereUI.L("Choose an alt") end,
        function(self) OpenPicker(v, self) end)
end

-- title: the window's title font string, count: the item count next to it
local function SyncTitle(v, title, count)
    if not (title and count) then return end
    local on = Offline.Enabled()
    if on and not v.pick then
        v.pick = { btn = CreatePickerButton(v, title:GetParent()) }
    end
    local p = v.pick
    if p then p.btn:SetShown(on) end
    -- the customization brush leads, the alt button after it. in the forever style
    -- the brush has its own place beside the search box
    local hdr = title:GetParent()
    local cog = ns.CustomizeButton and ns.CustomizeButton(hdr)
    -- runs on every refresh: one kept list per view, never a new table
    local lead = v.lead
    if not lead then lead = {}; v.lead = lead end
    lead[1], lead[2] = nil, nil
    if cog and not hdr._foreverTitleY then lead[1] = cog end
    if on then lead[#lead + 1] = p.btn end
    if on then
        -- this character's from the game: reading it from Syndicator would rebuild its lists
        local c = v.key and Offline.Char(v.key)
        local name = (c and c.name) or UnitName("player") or ""
        local class = (c and c.class) or select(2, UnitClass("player"))
        local text = v.word(Hex(class) .. name .. "|r")
        -- an alt gets a dim "(Alt)" in front, the grey of the slot count
        if AltKey(v) then text = ALT_GREY .. EllesmereUI.L("(Alt)") .. "|r " .. text end
        title:SetText(text)
    else
        title:SetText(v.plain())
    end
    if hdr._foreverTitleY then
        local x = 55
        for _, btn in ipairs(lead) do
            btn:ClearAllPoints()
            btn:SetPoint("LEFT", hdr, "TOPLEFT", x, hdr._foreverControlsY)
            x = x + 28
        end
        title:SetPoint("LEFT", hdr, "TOPLEFT", x, hdr._foreverTitleY)
        return
    end

    count:ClearAllPoints()
    -- the buttons take the title's spot (bags shift it for the sidebar arrow), the title goes after
    local pt, rel, relPt, x, y = title:GetPoint(1)
    if rel ~= cog and not (p and rel == p.btn) then v.titleBase = { pt, rel, relPt, x, y } end
    local base = v.titleBase
    if not lead[1] then
        if base then
            title:ClearAllPoints()
            title:SetPoint(unpack(base))
        end
        count:SetPoint("LEFT", title, "RIGHT", 8, 0)
        return
    end
    local prev
    for _, btn in ipairs(lead) do
        btn:ClearAllPoints()
        if prev then
            btn:SetPoint("LEFT", prev, "RIGHT", 4, 0)
        else
            btn:SetPoint("LEFT", base[2], base[3], base[4], base[5])
        end
        prev = btn
    end
    title:ClearAllPoints()
    title:SetPoint("LEFT", prev, "RIGHT", 8, 0)
    count:SetPoint("LEFT", title, "RIGHT", 8, 0)
end

local Place  -- below
-- closing a window goes back to this character
EUI_Bags:HookScript("OnHide", function()
    if EUI_Bags:IsShown() then return end
    bagsView.key = nil
    if bagsView.mode then Place(bagsView, nil) end
end)

-------------------------------------------------------------------------------
--  the panel: a bar (bank/warband, gold) over a scrolling grid
-------------------------------------------------------------------------------
local function TabButton(v, text, key)
    local b = CreateFrame("Button", nil, v.bar)
    b:SetHeight(BAR_H)
    b.text = b:CreateFontString(nil, "OVERLAY")
    SetFont(b.text, 12)
    b.text:SetPoint("CENTER")
    b.text:SetText(text)
    b:SetWidth(b.text:GetStringWidth() + 16)
    b.line = b:CreateTexture(nil, "OVERLAY")
    b.line:SetPoint("BOTTOMLEFT", 6, 0)
    b.line:SetPoint("BOTTOMRIGHT", -6, 0)
    b.line:SetHeight(2)
    b.key = key
    b:SetScript("OnClick", function() v.viewTab = key; Repaint(v) end)
    b:SetScript("OnEnter", function(self) if v.viewTab ~= self.key then self.text:SetTextColor(1, 1, 1) end end)
    b:SetScript("OnLeave", function(self) if v.viewTab ~= self.key then self.text:SetTextColor(0.6, 0.6, 0.6) end end)
    return b
end

-- The bags' offline Bank: a view button (All Items, Combined, All Tabs) sets the
-- view of the bank it shows, each remembered on its own (bagOfflineBankViews:
-- "bank" / "warband" -> "all" | "onebag" | "multibag"; BankLayout reads it)
local function ViewButton(v, text, key)
    local b = TabButton(v, text, key)
    b:SetScript("OnClick", function()
        local p = BP()
        if type(p.bagOfflineBankViews) ~= "table" then p.bagOfflineBankViews = {} end
        p.bagOfflineBankViews[TabKind(v)] = key
        Repaint(v)
    end)
    -- the bar has no room for the live bank's names of these views: on hover
    local names = key == "onebag" and { bank = "OneBank", warband = "OneWarbank" }
        or key == "multibag" and { bank = "All Bank Tabs", warband = "All Warbank Tabs" }
    b:SetScript("OnEnter", function(self)
        if not self.on then self.text:SetTextColor(1, 1, 1) end
        if names then EUI.ShowWidgetTooltip(self, EllesmereUI.L(names[TabKind(v)])) end
    end)
    b:SetScript("OnLeave", function(self)
        if not self.on then self.text:SetTextColor(0.6, 0.6, 0.6) end
        EUI.HideWidgetTooltip()
    end)
    return b
end

local function PaintTabs(v)
    local r, g, b = EUI.GetAccentColor()
    local kind = TabKind(v)
    for _, t in ipairs(v.tabs) do
        local on = t.key == kind
        t.text:SetTextColor(on and 1 or 0.6, on and 1 or 0.6, on and 1 or 0.6)
        t.line:SetColorTexture(r, g, b, 1)
        t.line:SetShown(on)
        -- the bank window lists the tabs in its sidebar instead
        t:SetShown(v.mode == "bank" and not v.side and (t.key ~= "warband" or Offline.HasWarband()))
    end
end

local function Build(v)
    if v.panel then return end
    local win = v.win
    -- above the window's item buttons so they never show through
    local panel = CreateFrame("Frame", nil, win)
    panel:SetFrameLevel(win:GetFrameLevel() + 40)
    panel:EnableMouse(true)
    panel:Hide()
    v.panel = panel

    local bar = CreateFrame("Frame", nil, panel)
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar:SetHeight(BAR_H)
    local bbg = bar:CreateTexture(nil, "BACKGROUND", nil, 2)
    bbg:SetAllPoints()
    bbg:SetColorTexture(0, 0, 0, 0.25)
    local px = EUI.PP.mult
    local sep = bar:CreateTexture(nil, "ARTWORK")
    sep:SetHeight(px)
    sep:SetPoint("BOTTOMLEFT")
    sep:SetPoint("BOTTOMRIGHT")
    sep:SetColorTexture(0.15, 0.15, 0.15, 1)
    v.bar = bar

    local prev
    for _, d in ipairs({ { EllesmereUI.L("Bank"), "bank" }, { EllesmereUI.L("Warband"), "warband" } }) do
        local t = TabButton(v, d[1], d[2])
        if prev then t:SetPoint("LEFT", prev, "RIGHT", 0, 0) else t:SetPoint("LEFT", 6, 0) end
        v.tabs[#v.tabs + 1] = t
        prev = t
    end
    -- the bags' offline Bank: the shown bank's view, after the bank buttons
    -- (PaintViews places them after the last one that shows)
    if v == bagsView then
        v.views = {}
        local views = { { EllesmereUI.L("All Items"), "all" }, { EllesmereUI.L("Combined"), "onebag" },
            { EllesmereUI.L("All Tabs"), "multibag" } }
        for _, d in ipairs(views) do
            local t = ViewButton(v, d[1], d[2])
            if prev then t:SetPoint("LEFT", prev, "RIGHT", 0, 0) else t:SetPoint("LEFT", 6, 0) end
            v.views[#v.views + 1] = t
            prev = t
        end
    end

    -- gold looks like the bags footer's (SmallMoneyFrameTemplate, 11pt)
    moneyN = moneyN + 1
    local name = "EUI_OfflineMoneyFrame" .. moneyN
    local money = CreateFrame("Frame", name, bar, "SmallMoneyFrameTemplate")
    MoneyFrame_SetType(money, "STATIC")
    for _, suffix in ipairs({ "GoldButton", "SilverButton", "CopperButton" }) do
        local btn = _G[name .. suffix]
        local txt = btn and btn:GetFontString()
        if txt then SetFont(txt, 11) end
    end
    for _, c in pairs({ money:GetChildren() }) do c:EnableMouse(false) end
    v.money, v.moneyName = money, name
    -- hover says whose gold it is; shown only with the gold (PaintGold)
    local moneyHit = CreateFrame("Frame", nil, bar)
    v.moneyHit = moneyHit
    moneyHit:SetPoint("TOPLEFT", money, "TOPLEFT", -5, 5)
    moneyHit:SetPoint("BOTTOMRIGHT", money, "BOTTOMRIGHT", 5, -5)
    moneyHit:SetFrameLevel(money:GetFrameLevel() + 10)
    moneyHit:EnableMouse(true)
    moneyHit:SetScript("OnEnter", function(self)
        local text
        if v.mode == "bank" and TabKind(v) == "warband" then
            text = EllesmereUI.L("Warband Currency")
        else
            local c = v.key and Offline.Char(v.key)
            text = EllesmereUI.Lf("%1$s's Currency", (c and c.name) or UnitName("player") or "")
        end
        EUI.ShowWidgetTooltip(self, text)
    end)
    moneyHit:SetScript("OnLeave", function() EUI.HideWidgetTooltip() end)

    local scroll = CreateFrame("ScrollFrame", nil, panel)
    scroll:SetPoint("TOPLEFT", 0, -BAR_H)
    scroll:SetPoint("BOTTOMRIGHT")
    scroll:EnableMouseWheel(true)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)
    -- the bags' own scrollbar (wheel, thumb, controller steps)
    local track, _, updateThumb = ns.AttachGridScrollbar(panel, scroll, true, true)
    track:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -1, 0)
    track:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", -1, 0)
    v.scroll, v.child, v.track, v.updateThumb = scroll, child, track, updateThumb
    -- the window may take its height after the panel's paint (a content fit)
    scroll:SetScript("OnScrollRangeChanged", updateThumb)
    v.empty = panel:CreateFontString(nil, "OVERLAY")
    SetFont(v.empty, 12)
    v.empty:SetPoint("TOPLEFT", scroll, "TOPLEFT", PAD + 6, -PAD - 4)
    v.empty:SetPoint("RIGHT", scroll, "RIGHT", -PAD, 0)
    v.empty:SetJustifyH("LEFT")
    v.empty:SetTextColor(0.6, 0.6, 0.6)

    -- only a tooltip one of its slots opened
    panel:SetScript("OnHide", function()
        local owner = GameTooltip:GetOwner()
        if owner and owner._offlineView == v then GameTooltip:Hide() end
    end)
end

-------------------------------------------------------------------------------
--  item buttons (display only)
-------------------------------------------------------------------------------
local function SlotOnEnter(self)
    if not self.str then return end
    ns.SetInsetBorderColor(self, 1, 1, 1, 1)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(self.str)
    GameTooltip:Show()
end
local function SlotOnLeave(self)
    if self.str then ns.SetInsetBorderColor(self, self._r, self._g, self._b, 1) end
    GameTooltip:Hide()
end
local function SlotOnClick(self)
    local s = self.str
    if not s then return end
    -- items saved as strings get their full link back from the item cache
    local link = s:find("|H", 1, true) and s or select(2, GetItemInfo(s))
    if link then HandleModifiedItemClick(link) end
end

local function MakeSlot(v, parent)
    local b = CreateFrame("Button", nil, parent)
    b._offlineView = v
    ns.SizeSlot(b)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.Count = b:CreateFontString(nil, "OVERLAY")
    b.Count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.Level = b:CreateFontString(nil, "OVERLAY")
    b.Level:SetPoint("TOPLEFT", 1, -1)
    -- fonts up front: an empty slot clears these before any item has set them
    EUI.ApplyIconTextFont(b.Count, GetFont(), BP().bagCountFontSize or 11, "bags")
    b.Level:SetFont(GetFont(), BP().itemlevelFontSize or 12, EUI.SlugFlag("OUTLINE, SLUG"))
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    ns.CreateInsetBorder(b, true)
    b:SetScript("OnEnter", SlotOnEnter)
    b:SetScript("OnLeave", SlotOnLeave)
    b:SetScript("OnClick", SlotOnClick)
    return b
end

local function Slot(v, i)
    local b = v.slots[i]
    if not b then
        b = MakeSlot(v, v.child)
        v.slots[i] = b
    end
    return b
end

local function Head(v, i)
    local f = v.heads[i]
    if f then return f end
    f = CreateFrame("Frame", nil, v.child)
    f:SetHeight(20)
    f._label = f:CreateFontString(nil, "OVERLAY")
    f._label:SetPoint("LEFT")
    f._label:SetTextColor(0.7, 0.7, 0.7)
    local px = EUI.PP.mult
    f.line = f:CreateTexture(nil, "ARTWORK")
    f.line:SetHeight(px)
    f.line:SetPoint("LEFT", f._label, "RIGHT", 6, 0)
    f.line:SetPoint("RIGHT", -SPACING, 0)
    f.line:SetColorTexture(0.7, 0.7, 0.7, 0.2)
    if ns.BagsForever() then ns.SetForeverBagSectionColors(f._label, f.line) end
    v.heads[i] = f
    return f
end

-------------------------------------------------------------------------------
--  content
-------------------------------------------------------------------------------
-- the containers behind the view and the list they come from (its revision
-- says when they changed). nil when Syndicator has nothing for it yet
local function Containers(v)
    local list
    local kind, i = TabKind(v)
    if v.mode == "bank" and kind == "warband" then
        list = Offline.Warband().tabs
    else
        local c = Offline.Char(ShownKey(v))
        if not c then return nil end
        list = v.mode == "bags" and c.bags or c.bank
    end
    if #list == 0 then return nil end
    -- one tab picked in the bank window's sidebar: the view keeps one wrapper so the memo holds
    if i and v.mode == "bank" and list[i] then
        local one = v.one or {}
        v.one, one[1] = one, list[i]
        return one, list
    end
    return list, list
end

-- category edits bump this, so the memo and a paint know the grouping moved.
-- the hooks go in with the first classify (nothing to keep up before that)
local catGen = 0
local catHooked = false
local function BumpCat() catGen = catGen + 1 end
local function WatchCategories()
    catHooked = true
    local CM = _G.EUI_CategoryManager
    for _, m in ipairs({ "InitCategories", "SaveState", "RenameCategory", "ReorderCategory", "GroupCategories",
        "AddToGroup", "UngroupCategory", "DisbandGroup", "RenameGroup", "AddCustomCategory", "RemoveCustomCategory",
        "AssignItem", "UnassignItem", "ToggleJunk", "OnJunkChanged", "OnEquipmentSetsChanged", "SetCategoryPerCharacter",
        "OnVirtualAnswersChanged" }) do
        if CM and type(CM[m]) == "function" then hooksecurefunc(CM, m, BumpCat) end
    end
end

-- the settings classifying reads (disabled categories, split set gear, and
-- the filing inputs the category manager counts: rules, blacklists, Hide on
-- This Character) as one string, for the memo and the signature
local function DisabledKey()
    local p = BP()
    local CM = _G.EUI_CategoryManager
    local dis = (p.bagSplitSetGearBySet and "split|" or "") .. (CM and CM.filingRev or 0) .. "|"
    for k in pairs(p.bagDisabledCategories or _emptyP) do dis = dis .. k .. "," end
    return dis
end

-- item ids asked for and not answered yet (each repaints the views when it
-- lands); an id the game says it can't load is given up on, so nothing waits on it
local pending, failed = {}, {}

-- name, quality, icon for a saved string (pets and keystones are full links)
local function Info(s, id)
    local name, _, q, _, _, _, _, _, _, icon
    if s:sub(1, 5) == "item:" then
        name, _, q, _, _, _, _, _, _, icon = GetItemInfo(s)
    else
        name = s:match("%[(.-)%]")
        _, _, q, _, _, _, _, _, _, icon = GetItemInfo(id)
        local species, _, breed = s:match("|Hbattlepet:(%d+):(%d+):(%d+)")
        if species and C_PetJournal then
            local _, petIcon = C_PetJournal.GetPetInfoBySpeciesID(tonumber(species))
            icon, q = petIcon or icon, tonumber(breed) or q
        end
    end
    return name, q, icon
end

-- every saved item as a display entry with its bags category; kept until the
-- list, its revision, the categories or the disabled set change, so the
-- sidebar counts and repaints share it. a pass still waiting on item data
-- runs again. bags: it's a bags list, so the 6th container is the reagent bag.
-- src: the saved list it came from (a one-tab view wraps one of its tabs).
-- owner: the roster key whose item assignments apply
local passes = setmetatable({}, { __mode = "k" })
local function Classified(list, bags, src, owner)
    if not catHooked then WatchCategories() end
    local rev, dis = Offline.ListRev(src or list), DisabledKey()
    local separateReagentBag = bags and BP().bagCategorizeReagents ~= true
    -- a one-tab view reuses its wrapper for every tab, so it's keyed on the tab itself
    local key = list
    if src and src ~= list then key = list[1] end
    local pass = key and passes[key]
    if pass and pass.rev == rev and pass.cat == catGen and pass.dis == dis
        and pass.bags == bags and pass.separateReagentBag == separateReagentBag and pass.owner == owner
        and not pass.waiting then
        return pass.items, pass.used, pass.total
    end
    local items, used, total, wait = {}, 0, 0, false
    local mgr = _G.EUI_CategoryManager
    local cats = mgr and mgr:GetCategories()
    -- the reagent bag once, not per item, and the settings filing reads
    local reagent
    for i, cat in ipairs(cats or {}) do
        if bags and cat.isReagentBag then reagent = i end
    end
    if cats then mgr:BeginFiling(not bags) end
    for pos, t in ipairs(type(list) == "table" and list or {}) do
        if type(t) == "table" then
            total = total + (t.size or 0)
            local inReagent = pos == 6 and reagent or nil
            local reagentShortcut = not separateReagentBag and inReagent or nil
            for slot, str in pairs(type(t.items) == "table" and t.items or {}) do
                used = used + 1
                local id = Offline.ItemID(str)
                local name, q, icon = Info(str, id)
                if q == nil and id and not failed[id] then
                    wait = true
                    if not pending[id] then
                        pending[id] = true
                        C_Item.RequestLoadItemDataByID(id)
                    end
                end
                local idx = 0
                if separateReagentBag and inReagent then
                    idx = inReagent
                elseif cats then
                    idx = mgr:ClassifyItem(str, id, nil, nil, q or 1, nil, owner)
                end
                name = name or ""
                local _, _, _, _, instIcon, classID = GetItemInfoInstant(id or str)
                items[#items + 1] = {
                    str = str, id = id, name = name, lower = name:lower(), q = q or 1,
                    bag = pos, slot = slot, icon = icon or instIcon, cat = idx, reagent = reagentShortcut,
                    n = (t.counts and t.counts[slot]) or 1,
                    gear = classID == ITEM_CLASS_WEAPON or classID == ITEM_CLASS_ARMOR,
                }
            end
        end
    end
    if cats then mgr:EndFiling() end
    if key then
        passes[key] = { rev = rev, cat = catGen, dis = dis, bags = bags, owner = owner,
            separateReagentBag = separateReagentBag, waiting = wait,
            items = items, used = used, total = total }
    end
    return items, used, total
end

-- the classified items, cut down to the search and the filter's categories
local function Collect(list, bags, query, filter, reagent, src, owner)
    local all, used, total = Classified(list, bags, src, owner)
    if query == "" and not (filter or reagent) then return all, used, total end
    local items = {}
    for _, it in ipairs(all) do
        if (query == "" or it.lower:find(query, 1, true)) and (not filter or filter[it.cat])
            and (not reagent or it.reagent == reagent) then
            items[#items + 1] = it
        end
    end
    return items, used, total
end

-- sidebar counts for the alt's bags
function ns.OfflineCounts()
    local c = Offline.Char(bagsView.key)
    local counts, total = {}, 0
    for _, it in ipairs((Classified(c and c.bags, true, nil, RosterKey(bagsView.key)))) do
        counts[it.cat] = (counts[it.cat] or 0) + 1
        if it.reagent and it.reagent ~= it.cat then
            counts[it.reagent] = (counts[it.reagent] or 0) + 1
        end
        total = total + 1
    end
    return counts, total
end

-- the bags sidebar selection as a category filter (nil = everything)
local function Filter(v)
    if v.mode ~= "bags" then return nil end
    local sel, group = ns.GetSelection()
    local mgr = _G.EUI_CategoryManager
    if group and mgr then
        local f = {}
        for _, mi in ipairs(mgr:GetGroupMembers(group) or {}) do f[mi] = true end
        return f
    end
    if sel and sel > 0 then
        local cat = BP().bagCategorizeReagents == true and mgr and mgr:GetCategories()[sel]
        if cat and cat.isReagentBag then return nil, sel end
        return { [sel] = true }
    end
end

-- groups in the bags' own category order
local function Group(items, categoryIndex)
    local cats = _G.EUI_CategoryManager and _G.EUI_CategoryManager:GetCategories() or {}
    local by = {}
    for _, it in ipairs(items) do
        local idx = categoryIndex or it.cat
        local g = by[idx]
        if not g then g = { idx = idx, name = cats[idx] and cats[idx].name or EllesmereUI.L("Items"), items = {} }; by[idx] = g end
        g.items[#g.items + 1] = it
    end
    local groups = {}
    for _, g in pairs(by) do groups[#groups + 1] = g end
    table.sort(groups, function(a, b) return a.idx < b.idx end)
    for _, g in ipairs(groups) do
        table.sort(g.items, function(a, b)
            if a.q ~= b.q then return a.q > b.q end
            if a.name ~= b.name then return a.name < b.name end
            return a.str < b.str
        end)
    end
    return groups
end

-- The offline bank's view in the bags window ("all" | "onebag" | "multibag"):
-- for kind ("bank" | "warband"), the one its bar's view buttons picked; else
-- the one picked on the Bank page, else the view the bags open on (their
-- Default Selected Bag), read live so it follows that setting.
local function Layout(v) return v == "all" or v == "onebag" or v == "multibag" end
local function BankLayout(kind)
    local per = BP().bagOfflineBankViews
    local v = kind and type(per) == "table" and per[kind]
    if Layout(v) then return v end
    v = BP().bagOfflineBankType
    if Layout(v) then return v end
    return EUI._GetBagDefaultType and EUI._GetBagDefaultType() or "all"
end
Offline.BankLayout = BankLayout

-- the view buttons: shown with the bank, the shown bank's view lit, placed
-- after the last bank button that shows
local function PaintViews(v)
    if not v.views then return end
    local show = v.mode == "bank"
    local layout = BankLayout((TabKind(v)))
    local r, g, b = EUI.GetAccentColor()
    local last
    for _, t in ipairs(v.tabs) do
        if t:IsShown() then last = t end
    end
    for i, t in ipairs(v.views) do
        t.on = t.key == layout
        t.text:SetTextColor(t.on and 1 or 0.6, t.on and 1 or 0.6, t.on and 1 or 0.6)
        t.line:SetColorTexture(r, g, b, 1)
        t.line:SetShown(t.on)
        t:SetShown(show)
        if i == 1 then
            t:ClearAllPoints()
            if last then t:SetPoint("LEFT", last, "RIGHT", 16, 0) else t:SetPoint("LEFT", v.bar, "LEFT", 6, 0) end
        end
    end
end

local function BankSlotGroups(list, items, layout, showEmpty)
    local groups, empties = {}, {}
    if showEmpty then
        for bag, tab in ipairs(list) do
            if tab then
                for slot = 1, tab.size do
                    if not tab.items[slot] then empties[#empties + 1] = { bag = bag, slot = slot } end
                end
            end
        end
    end
    if layout == "onebag" then
        return { { items = ns.BagSectionSlots(items, empties) } }
    end
    for bag, tab in ipairs(list) do
        if tab then
            local slots, used = ns.BagSectionSlots(items, empties, bag)
            if #slots > 0 then
                local name = tab.name and tab.name ~= "" and tab.name or EllesmereUI.Lf("Tab %1$d", bag)
                groups[#groups + 1] = { items = slots, used = used, size = tab.size, name = name }
            end
        end
    end
    return groups
end

-- onebag (-1) and multibag (-2) for an alt's bags: slot order with empty slots,
-- like the live views; a search shows just the matches. list[1] is the backpack,
-- list[6] the reagent bag
local function AltSlotGroups(list, items, multi, showEmpty)
    local empties = {}
    if showEmpty then
        for bag, t in ipairs(list) do
            if type(t) == "table" then
                for slot = 1, t.size or 0 do
                    if not (type(t.items) == "table" and t.items[slot]) then empties[#empties + 1] = { bag = bag, slot = slot } end
                end
            end
        end
    end
    local groups = {}
    local function Add(name, size, bag, include)
        local slots, used = ns.BagSectionSlots(items, empties, bag, include)
        if #slots > 0 then groups[#groups + 1] = { items = slots, used = used, size = size, name = name } end
    end
    if multi then
        for bag, t in ipairs(list) do
            if type(t) == "table" then
                local name = bag == 1 and EllesmereUI.L("Backpack") or bag == 6 and EllesmereUI.L("Reagent Bag")
                    or t.bag or EllesmereUI.Lf("Bag %d", bag - 1)
                Add(name, t.size or 0, bag)
            end
        end
    else
        local size = 0
        for bag = 1, 5 do size = size + (type(list[bag]) == "table" and list[bag].size or 0) end
        Add(EllesmereUI.L("Main Bags"), size, nil, function(bag) return bag <= 5 end)
        if type(list[6]) == "table" then Add(EllesmereUI.L("Reagent Bag"), list[6].size or 0, 6) end
    end
    return groups
end

local function PaintSlot(b, it)
    if not it.str then
        b.str = nil
        b:EnableMouse(false)
        local bg = ns.GetBagSlotBackground(b)
        bg:Show()
        ns.PaintSlotBackground(bg, 0.6)
        b.icon:SetTexture(nil)
        b.Count:Hide()
        b.Level:Hide()
        -- the live MultiBag's empty slot look
        ns.SetInsetBorderColor(b, 0.15, 0.15, 0.15, 0.5)
        b:Show()
        return
    end
    local z = BP().bagItemIconZoom or 0.08
    if b._emptyBg then b._emptyBg:Hide() end
    b:EnableMouse(true)
    b.Count:Show()
    b.Level:Show()
    b.str = it.str
    b.icon:SetTexture(it.icon or 134400)
    b.icon:SetTexCoord(z, 1 - z, z, 1 - z)
    EUI.ApplyIconTextFont(b.Count, GetFont(), BP().bagCountFontSize or 11, "bags")
    local n = it._mergedCount or it.n
    b.Count:SetText(n > 1 and n or "")
    b.Level:SetFont(GetFont(), BP().itemlevelFontSize or 12, EUI.SlugFlag("OUTLINE, SLUG"))
    local lvl = it.gear and BP().showItemlevelInBags ~= false and C_Item.GetDetailedItemLevelInfo(it.str)
    if lvl and lvl > 1 then
        b.Level:SetText(lvl)
        local _, link = GetItemInfo(it.str)
        b.Level:SetTextColor(ns.ItemLevelColor(link, it.q))
    else
        b.Level:SetText("")
    end
    b._r, b._g, b._b = ns.QualityBorderColor(it.q)
    ns.SetInsetBorderColor(b, b._r, b._g, b._b, 1)
    b:Show()
end

-- the bar's gold: its right edge on the window's own gold readout (goldRefHidden: a
-- readout that keeps its spot while it is hidden)
local function PaintGold(v, gold)
    local money, bar = v.money, v.bar
    -- the bags footer shows the alt's own gold, so the bar only shows the warbank's
    if v == bagsView and not (v.mode == "bank" and TabKind(v) == "warband") then gold = nil end
    money:ClearAllPoints()
    local ref = v.goldRef and v.goldRef()
    local dx = -10
    if ref and (v.goldRefHidden or ref:IsShown()) and ref:GetRight() and bar:GetRight() then dx = ref:GetRight() - bar:GetRight() end
    money:SetPoint("RIGHT", bar, "RIGHT", dx, 0)
    if type(gold) == "number" then
        MoneyFrame_Update(v.moneyName, gold)
        -- whole gold with separators, as the bags footer shows it
        local goldBtn = _G[v.moneyName .. "GoldButton"]
        local txt = goldBtn and goldBtn:GetFontString()
        if txt and gold >= 10000 then
            local text = BreakUpLargeNumbers(math.floor(gold / 10000))
            txt:SetText(money.colorblind and text .. GOLD_AMOUNT_SYMBOL or text)
        end
        money:Show()
        v.moneyHit:Show()
    else
        money:Hide()
        v.moneyHit:Hide()
    end
end

-- the gold for whoever's showing: none for this character (the window's footer
-- shows it), live for the warbank, Syndicator's for an alt
Gold = function(v)
    local GL = EUI.GetGoldLedger()
    if v.mode == "bank" and TabKind(v) == "warband" then return GL.WarbandMoney() end
    local key = ShownKey(v)
    if key == Offline.CurrentKey() then return nil end
    local c = Offline.Char(key)
    return c and c.money
end

-- The bags window follows the bags' Compact display; the bank window, the bank's
-- (each window's per-session latch, so an offline view never runs ahead of a reload).
local function CompactOn(v)
    return v.win.IsCompactMode() == true
end

-- The groups as the Compact display (EllesmereUIBags_Compact.lua): each a
-- block in bands, its label above its first column. Returns the bottom y.
local cSize, cLabelW, cText, cLi = {}, {}, {}, {}
local function PaintCompact(v, groups, cols, x, y, paint)
    v.compactOut = v.compactOut or ns.CompactNewOut()
    v.compactLabels = v.compactLabels or {}
    local out, pool = v.compactOut, v.compactLabels
    local titleSize = BP().bagCatTitleSize or 11
    local n, k = #groups, 0
    for g = 1, n do
        local grp = groups[g]
        cSize[g] = #grp.items
        if grp.name then
            k = k + 1
            local text = grp.name .. " (" .. (grp.used or #grp.items) .. (grp.size and (" / " .. grp.size) or "") .. ")"
            cText[g], cLi[g] = text, k
            cLabelW[g] = ns.CompactMeasureLabel(ns.CompactLabel(pool, k, v.child), text, titleSize)
        else
            cText[g], cLi[g], cLabelW[g] = false, false, 0
        end
    end
    ns.CompactHideLabels(pool, k + 1)
    if n == 0 then return y end
    local bandH = ns.CompactBandHeight(titleSize)
    local _, _, bottomY = ns.CompactPack(cSize, cLabelW, n, cols, bandH, y, out)
    local ci = 0
    for g = 1, n do
        local li = cLi[g]
        if li then
            ns.CompactShowLabel(pool[li], v.child, x + out.groupX[g], out.groupY[g], out.labelRoom[g], bandH,
                cText[g], cLabelW[g], nil, 0, out.groupW[g])
        end
        for _, item in ipairs(groups[g].items) do
            ci = ci + 1
            paint(item, 0, 0, x + out.cellX[ci], out.cellY[ci])
        end
    end
    return bottomY
end

-------------------------------------------------------------------------------
--  All Items: the Grid pass itself (ns.RenderGridView), on a window of the
--  view's own that only displays: plain buttons, no "+" cells, nothing pinned,
--  recent or held. Groups, sub-sections and folding are the live windows'
-------------------------------------------------------------------------------
-- merging follows the open item panels (mail, bank, vendor), as in the bags
local panelOpen = false
I.anyItemPanelOpenSetters[#I.anyItemPanelOpenSetters + 1] = function(on) panelOpen = on end

local function GridWindow(v)
    local w = v.grid
    if w then return w end
    w = CreateFrame("Frame", nil, v.child)
    w:SetAllPoints(v.child)
    w.key, w.readOnly = "offline", true
    w._itemSlots, w._catHeaders, w._expSubHeaders, w._emptyPads, w._compactLabels = {}, {}, {}, {}, {}
    w.GetSelection = function() return 0, nil end
    w.IsCompactMode = function() return CompactOn(v) end
    w.PaintItem = PaintSlot
    w.Repaint = function() Paint(v) end
    -- each button in a holder, which the pass places and hides
    w.MakeSlot = function()
        local holder = CreateFrame("Frame", nil, w)
        ns.SizeSlot(holder)
        local b = MakeSlot(v, holder)
        b:SetAllPoints(holder)
        return b
    end
    v.grid = w
    return w
end

-- a saved item as the Grid pass reads one (the saved fields stay for
-- PaintSlot); kept on the item, which lasts until it is classified again. bag:
-- clear of the live bags' numbers, but the reagent bag keeps its own
local function GridItem(it, bags)
    local d = it.gridItem
    if not d then
        d = { str = it.str, icon = it.icon, n = it.n, gear = it.gear, q = it.q, name = it.name,
            itemLink = it.str, categoryIndex = it.cat, _isGear = it.gear,
            bag = bags and it.bag == 6 and 5 or 100 + it.bag, slot = it.slot,
            info = { itemID = it.id, stackCount = it.n, quality = it.q } }
        it.gridItem = d
    end
    return d
end

local function BySlot(a, b)
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

-- draws the items; returns the bottom y
local function PaintGrid(v, items, cols)
    local w, list = GridWindow(v), {}
    for i, it in ipairs(items) do list[i] = GridItem(it, v.mode == "bags") end
    table.sort(list, BySlot)
    w.showsBank = v.mode ~= "bags"
    I.ReleaseAllSlotTables(w)
    w:Show()
    return ns.RenderGridView(w, list, list, _emptyP, w, cols, cols * (SLOT_SIZE + SPACING), PAD, false, nil)
end

-- the settings the Grid pass lays out by, as one string (tables by their entries)
local GRID_KEYS = { "bagNestByExpansion", "bagNestByExpansionOverride", "bagGearSlotOverride", "bagSplitGroupsByCategory",
    "bagSplitGroupOverride", "bagArmoryGroupBySlot", "bagCompactSubSections", "bagCompactArmorySlotGroups",
    "bagFillRowPads", "bagCategoryHeaders", "bagHeaderCounts", "bagHeaderIcons", "bagSectionsFolded", "bagHiddenInAllItems", "bagCategoryColor", "bagCategorySort", "bagGroupIcon",
    "bagMergeDuplicates", "bankViewOrder", "bankHiddenViews" }
local function GridKey()
    local p, out = BP(), { tostring(panelOpen) }
    local function Add(x)
        if type(x) ~= "table" then out[#out + 1] = tostring(x); return end
        for k, e in pairs(x) do
            out[#out + 1] = tostring(k)
            Add(e)
        end
    end
    for _, k in ipairs(GRID_KEYS) do
        out[#out + 1] = "/"
        Add(p[k])
    end
    return table.concat(out, ",")
end

-- everything the grid draws from; the same signature twice means nothing moved.
-- gold is painted on its own, outside it
local function Signature(v, list, src, query)
    local p = BP()
    local sel, group = ns.GetSelection()
    local r, g, b = EUI.GetAccentColor()
    local dis = DisabledKey()
    local color = p.itemlevelUseCustomColor and p.itemlevelCustomColor or _emptyP
    return strjoin("|", tostring(v.mode), tostring(list), list and list[1] and tostring(list[1]) or "",
        Offline.ListRev(src), query, v.viewTab, tostring(sel),
        tostring(group), math.floor(v.panel:GetWidth() + 0.5), SLOT_SIZE, SPACING, catGen, GetFont(),
        tostring(p.bagItemIconZoom), tostring(p.bagCountFontSize), tostring(p.itemlevelFontSize),
        tostring(color.r), tostring(color.g), tostring(color.b),
        tostring(p.showItemlevelInBags), tostring(p.bagQualityBorder), tostring(p.bagCatTitleSize),
        tostring(p.bankSidebarCollapsed), tostring(p.bankHideTabsInSidebar), tostring(p.bankCategorySidebar),
        tostring(p.bagOfflineBankShowEmpty), BankLayout((TabKind(v))),
        tostring(ns.BankDefaultsToOne()), tostring(v.mode == "bags" and p.bagCategorizeReagents == true), dis, r, g, b,
        tostring(CompactOn(v)), GridKey())
end

-- the panel's bottom edge sits on the window's footer
local function AnchorBottom(v, bottom)
    v.panel:SetPoint("BOTTOMRIGHT", v.win, "BOTTOMRIGHT", ns.BagsForever() and -7 or -1, bottom)
end

-- the slot count in the window header, or the bags' footer under Slot Count in
-- Footer (the live refresh keeps resetting it)
local function PaintCount(v)
    local count = v.count and v.count()
    if count and v.countText then
        v.painting = true
        if v == bagsView then
            -- in the footer, a text with another line count changes the footer's
            -- height: lay it out again (only when the text changed) and keep the
            -- panel's bottom on the footer's top
            local fc = EUI_Bags.Footer and EUI_Bags.Footer.itemCount
            local relayout = BP().bagSlotCountInFooter == true and BP().bagHideSlotCount ~= true
                and not (fc and fc:IsShown() and fc:GetText() == v.countText)
            EUI_Bags:SetItemCount(v.countText)
            if relayout then
                I.SyncBagFrameToFooter()
                AnchorBottom(v, EUI_Bags.Footer:GetHeight())
            end
        else
            count:SetText(v.countText)
        end
        v.painting = false
    end
end

-- force: paint even if the signature didn't change (item data landed)
Paint = function(v, force)
    if not (v.panel and v.panel:IsShown()) then return end
    local query = Query()
    local filter, reagent = Filter(v)
    local list, src = Containers(v)
    -- gold on the bar, every time (cheap; it changes on every loot)
    local sig = Signature(v, list, src, query)
    if not force and sig == v.sig then
        PaintGold(v, Gold(v))
        PaintCount(v)
        return
    end
    if v.side and SyncSide(v) then
        list, src = Containers(v)
        sig = Signature(v, list, src, query)
    end
    v.sig = sig
    PaintTabs(v)
    PaintViews(v)
    PaintGold(v, Gold(v))

    local width = v.panel:GetWidth()
    -- As many columns as the window's own grid. A List window's width holds no
    -- room for this scrollbar, so its room comes off here. The panel's width is
    -- measured between two edges, so it can read a hair low.
    local avail = width + (ns.BagsForever() and 7 or 1) - (PAD + 5) * 2
    if v.win.IsListMode() then avail = avail - ns.ScrollbarRoom() end
    local cols = math.max(math.floor((avail + SPACING) / (SLOT_SIZE + SPACING) + 0.01), 1)
    v.child:SetWidth(math.max(width, 1))
    local titleSize = BP().bagCatTitleSize or 11

    local items, used, total = Collect(list, v.mode == "bags", query, filter, reagent, src, OfflineOwner(v))
    local y, shown, nh, nItems = -6, 0, 0, 0
    local gridUp = false
    local sel, selGroup = ns.GetSelection()
    local slotView = v.mode == "bags" and (sel == -1 or sel == -2)
    if list then
        local _, _, one, tabs = TabKind(v)
        local layout = v.mode == "bank" and (v == bagsView and BankLayout((TabKind(v))) or tabs and "multibag")
        local groups
        if slotView then
            groups = AltSlotGroups(list, items, sel == -2, query == "")
        elseif layout == "multibag" or layout == "onebag" then
            -- (the bank window's own All Tabs view has its empty slots)
            groups = BankSlotGroups(list, items, layout, (tabs or BP().bagOfflineBankShowEmpty) and query == "")
        elseif #items > 0 and (v.mode == "bags" and sel == 0 and not selGroup or v.mode == "bank" and not one) then
            -- All Items: as the live windows lay it out
            gridUp, nItems, groups = true, #items, _emptyP
            y = PaintGrid(v, items, cols)
        else
            groups = Group(items, reagent)
        end
        if v == bankView and v.mode == "bank" and one then
            local all = {}
            for _, g in ipairs(groups) do
                for _, it in ipairs(g.items) do all[#all + 1] = it end
            end
            groups = { { items = all } }
        end
        local function PaintSavedSlot(item, col, row, x, top)
            shown = shown + 1
            if item.str then nItems = nItems + 1 end
            local button = Slot(v, shown)
            ns.PlaceGridSlot(button, col, row, x, top)
            PaintSlot(button, item)
        end
        local compact = CompactOn(v) and not gridUp
        if compact then
            y = PaintCompact(v, groups, cols, PAD + 5, y, PaintSavedSlot)
            groups = _emptyP
        elseif v.compactLabels then
            ns.CompactHideLabels(v.compactLabels, 1)
        end
        for _, g in ipairs(groups) do
            local header, label
            if g.name then
                nh = nh + 1
                header = Head(v, nh)
                SetFont(header._label, titleSize)
                -- a container's section counts as the live MultiBag's: (used / size)
                label = g.name .. " (" .. (g.used or #g.items) .. (g.size and (" / " .. g.size) or "") .. ")"
            end
            y = ns.RenderBagSection(v.child, header, label, g.items, cols, PAD + 5, y, PaintSavedSlot)
        end
    end
    if not list and v.compactLabels then ns.CompactHideLabels(v.compactLabels, 1) end
    if v.grid and not gridUp then v.grid:Hide() end
    for i = shown + 1, #v.slots do v.slots[i]:Hide() end
    for i = nh + 1, #v.heads do v.heads[i]:Hide() end
    v.child:SetHeight(math.max(-y, 1))
    v.updateThumb()

    -- nothing saved yet, so say how to fill it
    local empty
    if not list then
        if v.mode == "bags" then
            empty = EllesmereUI.L("This character's bags haven't been saved yet. Log in on this character once.")
        elseif TabKind(v) == "warband" then
            empty = EllesmereUI.L("The warband bank hasn't been saved yet. Open it once at a banker.")
        else
            empty = EllesmereUI.L("This character's bank hasn't been saved yet. Visit a banker on this character.")
        end
    elseif nItems == 0 and not (slotView and shown > 0) then
        empty = query ~= "" and EllesmereUI.L("No items match your search.") or EllesmereUI.L("No Items")
    end
    v.empty:SetText(empty or "")
    v.empty:SetShown(empty ~= nil)
    -- what a content-fit window sizes to: the bar and the items under it (room
    -- for two lines of the empty text when there are none)
    local contentH = math.max(-y, 1)
    v.fitH = BAR_H + (empty and math.max(contentH, 56) or contentH) + 10

    -- slots in the window header
    local text = ""
    if list and filter then
        text = EllesmereUI.Lf("%d Items", nItems)
    elseif list then
        text = EllesmereUI.Lf("%d / %d Slots", used, total)
    end
    v.countText = text
    if v.side then PaintSide(v) end
    PaintCount(v)
end

-- item data landing, or the store changing under an open view
-- force: item data landed (the signature can't see that)
local function RunSoon(v)
    v.repaint = false
    local f = v.force
    v.force = nil
    if not (v.panel and v.panel:IsVisible()) then return end
    -- an alt's sidebar counts come from these same items: just the sidebar, not a full refresh
    if v == bagsView and AltKey(v) then I.BuildSidebarButtons(EUI_Bags, ns.OfflineCounts()) end
    local fitH = v.fitH
    Paint(v, f)
    Follow(v, fitH)
end
local function Soon(v, force)
    if force then v.force = true end
    if v.repaint then return end
    v.repaint = true
    if not v.soon then v.soon = function() RunSoon(v) end end
    C_Timer.After(0.2, v.soon)
end
-- only the ids a view asked for repaint it
local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, _, id, ok)
    if not pending[id] then return end
    pending[id] = nil
    if not ok then failed[id] = true end
    for _, v in ipairs(views) do if v.panel and v.panel:IsVisible() then Soon(v, true) end end
end)
local function SyncEvents()
    for _, v in ipairs(views) do
        if v.panel and v.panel:IsVisible() then ev:RegisterEvent("GET_ITEM_INFO_RECEIVED"); return end
    end
    ev:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
end
-- a change repaints only the views showing whoever changed (nil: all of them)
local function Shows(v, key)
    if not key then return true end
    if key == "warband" then return v.mode == "bank" end
    return ShownKey(v) == key
end
Offline.OnChange(function(_, key)
    for _, v in ipairs(views) do
        if v.panel and v.panel:IsVisible() and Shows(v, key) then Soon(v) end
    end
end)

-- the window's own content under the panel: faded out, never hidden or moved
local function Cover(v, on)
    if v.covered == on then return end
    v.covered = on
    for _, f in pairs(v.under and v.under() or {}) do f:SetAlpha(on and 0 or 1) end
end

-- show the panel over a window's item area, or hide it
Place = function(v, mode, left, top, bottom)
    v.mode = mode
    Cover(v, mode ~= nil)
    if v.side then v.side:SetShown(mode ~= nil) end
    if not mode then
        if v.panel then v.panel:Hide() end
        v.sig = nil
        SyncEvents()
        return
    end
    Build(v)
    local win = v.win
    v.panel:ClearAllPoints()
    v.panel:SetPoint("TOPLEFT", win, "TOPLEFT", left, -top)
    AnchorBottom(v, bottom)
    v.panel:SetFrameLevel(win:GetFrameLevel() + 40)
    if not v.panel:IsShown() then v.track.PadSync(EUI.PadInUse()) end
    v.panel:Show()
    SyncEvents()
    Paint(v)
end

-------------------------------------------------------------------------------
--  bags: hooked into the bags refresh
-------------------------------------------------------------------------------
bagsView.count = function() return EUI_Bags.Header and EUI_Bags.Header.itemCount end
-- the list display's column bar too, or its labels show through the panel's bar
bagsView.under = function() return { EUI_Bags._scrollFrame, EUI_Bags._scrollTrack, ns.ListHeaderBar(EUI_Bags) } end
bagsView.goldRef = function() return EUI_Bags.Money end

-- the scroll frame shown over a window's own items, nil while none is up
function ns.OfflineScroll(win)
    for _, v in ipairs(views) do
        if v.win == win and v.mode then return v.scroll end
    end
end

-- an alt or bank is up in the bags: no live items under it, so select modes stay off
function ns.OfflineUp() return bagsView.mode ~= nil end
-- an alt's bank is up over the live bank: the live slots under it are not the ones shown
function ns.BankOfflineUp() return bankView.mode ~= nil end
-- Click to Edit Anything reads the alt buttons (nil until built): the bags' and the bank's
function ns.AltButtons() return bagsView.pick and bagsView.pick.btn, bankView.pick and bankView.pick.btn end

-- runs after every bags refresh: covers the item area while bank is picked or
-- an alt is showing, hidden otherwise. sidebarW is the sidebar's width.
-- returns the height the panel's content takes while it is up (nil otherwise)
function ns.OfflinePanel(sidebarW)
    local hdr = EUI_Bags.Header
    -- off: nothing to do unless it was on earlier and needs tidying up
    SyncTitle(bagsView, hdr and hdr.title, hdr and hdr.itemCount)
    if not Offline.Enabled() then
        if bagsView.mode then Place(bagsView, nil) end
        return
    end
    local mode
    if ns.GetSelection() == BANK_VIEW then
        mode = "bank"
    elseif AltKey(bagsView) then
        mode = "bags"
    end
    local top = (hdr and hdr:GetHeight() or 35) + 1
    local bottom = EUI_Bags.Footer and EUI_Bags.Footer:GetHeight() or 30
    Place(bagsView, mode, sidebarW or 0, top, bottom)
    return mode and bagsView.fitH or nil
end

-------------------------------------------------------------------------------
--  bank window: an alt's bank over the live one
-------------------------------------------------------------------------------
local EUI_Bank = bankView.win
if EUI_Bank then
    bankView.count = function() return EUI_Bank._headerItemCount end
    bankView.goldRef = function() return EUI_Bank._warbandGoldText end
    -- hidden where there is no warband bank, and still anchored clear of the resize grip
    bankView.goldRefHidden = true
    bankView.under = function()
        return { EUI_Bank._scrollFrame, EUI_Bank._scrollTrack, EUI_Bank._sidebarSF, ns.ListHeaderBar(EUI_Bank) }
    end

    -- the alt's tabs over the live sidebar list (header and arrow stay live), styled the same
    local ROW_H, ROW_PAD, ICON = 26, 2, 18
    local rows = {}
    local function Row(i)
        if rows[i] then return rows[i] end
        local b = CreateFrame("Button", nil, bankView.side)
        b:SetHeight(ROW_H)
        local px = EUI.PP.mult
        b.ind = b:CreateTexture(nil, "OVERLAY")
        b.ind:SetWidth(px * 2)
        b.ind:SetPoint("TOPLEFT")
        b.ind:SetPoint("BOTTOMLEFT")
        b.bg = b:CreateTexture(nil, "BACKGROUND", nil, 2)
        b.bg:SetAllPoints()
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetSize(ICON, ICON)
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        b.label = b:CreateFontString(nil, "OVERLAY")
        SetFont(b.label, 11)
        b.label:SetJustifyH("LEFT")
        b.label:SetWordWrap(false)
        b.label:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
        b.label:SetPoint("RIGHT", b, "RIGHT", -30, 0)
        b.count = b:CreateFontString(nil, "OVERLAY")
        SetFont(b.count, 10)
        b.count:SetJustifyH("RIGHT")
        b.count:SetTextColor(0.5, 0.5, 0.5)
        b.count:SetPoint("RIGHT", -6, 0)
        b:SetScript("OnClick", function(self)
            bankView.viewTab = self.key
            Repaint(bankView)
        end)
        b:SetScript("OnEnter", function(self)
            if not self.on then self.bg:SetColorTexture(1, 1, 1, 0.06) end
            if BP().bankSidebarCollapsed then EUI.ShowWidgetTooltip(self, self.name .. " (" .. self.n .. ")") end
        end)
        b:SetScript("OnLeave", function(self)
            if not self.on then self.bg:SetColorTexture(1, 1, 1, 0) end
            EUI.HideWidgetTooltip()
        end)
        rows[i] = b
        return b
    end

    local function Used(t)
        local n = 0
        for _ in pairs(type(t) == "table" and type(t.items) == "table" and t.items or {}) do n = n + 1 end
        return n
    end

    -- the rows (v.sideRows): the bank window's own, its shown views in their order,
    -- each bank's tabs under one of them. A view that shows no longer gives way
    -- to the first; returns whether it did
    local VIEW_TABS = { ["bank:all"] = "bank", ["bank:one"] = "onebank", ["bank:tabs"] = "tabsbank",
        ["bank:wall"] = "warband", ["bank:wone"] = "onewarband", ["bank:wtabs"] = "tabswarband" }
    SyncSide = function(v)
        local c, entries, found = Offline.Char(ShownKey(v)), {}, false
        local function Add(e)
            entries[#entries + 1] = e
            found = found or e.key == v.viewTab
        end
        for _, view in ipairs(ns.SavedBankViews(Offline.HasWarband())) do
            local tabs, kind, bagKey = c and c.bank, "bank", "CharacterBankTab_"
            if view.warband then tabs, kind, bagKey = Offline.Warband().tabs, "warband", "AccountBankTab_" end
            local total = 0
            for _, t in ipairs(tabs or _emptyP) do total = total + Used(t) end
            Add({ key = VIEW_TABS[view.key], name = view.name, icon = view.icon, n = total })
            if view.tabs and not (BP().bankHideTabsInSidebar and BP().bankCategorySidebar) then
                for i, t in ipairs(tabs or _emptyP) do
                    if type(t) == "table" then
                        local bagID = Enum.BagIndex[bagKey .. i]
                        Add({ key = kind .. ":" .. i, nested = true,
                            name = (t.name and t.name ~= "") and t.name or EllesmereUI.Lf("Tab %1$d", i),
                            icon = ns.BankTabIcon(bagID, t.icon) or t.icon or view.icon, n = Used(t) })
                    end
                end
            end
        end
        v.sideRows = entries
        if found or not entries[1] then return false end
        v.viewTab = entries[1].key
        return true
    end

    PaintSide = function(v)
        local side, entries = v.side, v.sideRows
        local collapsed = BP().bankSidebarCollapsed
        local w = side:GetWidth()
        local r, g, b = EUI.GetAccentColor()
        local y = 0
        for i, e in ipairs(entries) do
            local row = Row(i)
            row.key, row.name, row.n = e.key, e.name, e.n
            row.on = e.key == v.viewTab
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", side, "TOPLEFT", 0, y)
            row:SetWidth(w)
            ns.AnchorBagSidebarIcon(row.icon, collapsed, 8 + (e.nested and 10 or 0))
            row.icon:SetTexture(EllesmereUI.ClientIcon(e.icon))
            row.icon:SetAlpha(row.on and 1 or 0.75)
            row.label:SetShown(not collapsed)
            row.count:SetShown(not collapsed)
            row.label:SetText(e.name)
            row.label:SetTextColor(1, 1, 1, row.on and 1 or 0.75)
            row.count:SetText(e.n)
            row.ind:SetColorTexture(r, g, b, 1)
            row.ind:SetShown(row.on)
            row.bg:SetColorTexture(r, g, b, row.on and 0.1 or 0)
            if not row.on then row.bg:SetColorTexture(1, 1, 1, 0) end
            row:Show()
            y = y - ROW_H - ROW_PAD
        end
        for i = #entries + 1, #rows do rows[i]:Hide() end
    end

    SyncBank = function()
        if not EUI_Bank:IsShown() then return end
        if not Offline.Enabled() then
            -- the title row still places the customization cog
            SyncTitle(bankView, EUI_Bank._headerTitle, EUI_Bank._headerItemCount)
            if bankView.mode then Place(bankView, nil); ns.FitWindowWidth(EUI_Bank) end
            return
        end
        SyncTitle(bankView, EUI_Bank._headerTitle, EUI_Bank._headerItemCount)
        local sf, list = EUI_Bank._scrollFrame, EUI_Bank._sidebarSF
        -- the shared item area comes with the bank's first refresh, after its
        -- OnShow: that refresh syncs again (the RefreshInventory hook)
        if not sf then return end
        if not bankView.side and list then
            bankView.side = CreateFrame("Frame", nil, EUI_Bank)
            bankView.side:EnableMouse(true)
            bankView.side:Hide()
        end
        if bankView.side then
            bankView.side:ClearAllPoints()
            bankView.side:SetPoint("TOPLEFT", list, "TOPLEFT")
            bankView.side:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT")
            bankView.side:SetFrameLevel(EUI_Bank:GetFrameLevel() + 40)
        end
        -- between the window's header and footer, right of the sidebar
        local _, _, _, left, top = sf:GetPoint(1)
        local _, _, _, _, bottom = sf:GetPoint(2)
        -- the list display's column bar sits above the scroll area: cover it too so it can't be clicked
        local bar = ns.ListHeaderBar(EUI_Bank)
        if bar and bar:IsShown() then
            local _, _, _, _, barTop = bar:GetPoint(1)
            if barTop then top = barTop end
        end
        Place(bankView, (AltKey(bankView) or EUI_Bank._savedOnly) and "bank" or nil, left or 0, -(top or -30), bottom or 30)
        ns.FitWindowWidth(EUI_Bank)
    end

    hooksecurefunc(EUI_Bank, "RefreshInventory", SyncBank)
    EUI_Bank:HookScript("OnShow", SyncBank)
    EUI_Bank:HookScript("OnHide", function()
        if EUI_Bank:IsShown() then return end
        bankView.key, bankView.viewTab = nil, "bank"
        if bankView.mode then Place(bankView, nil) end
    end)
    -- the live bank keeps resetting the slot count while an alt's showing
    if EUI_Bank._headerItemCount then
        hooksecurefunc(EUI_Bank._headerItemCount, "SetText", function(fs)
            if bankView.painting or bankView.mode ~= "bank" or not bankView.countText then return end
            bankView.painting = true
            fs:SetText(bankView.countText)
            bankView.painting = false
        end)
    end
else
    SyncBank = function() end
end

-- option toggled: off leaves the bank view for the view the bags open on and
-- goes back to this character; either way the bank sidebar switches layout
function Offline.SyncButton()
    if not Offline.Enabled() then
        bagsView.key, bankView.key = nil, nil
    end
    if ns.GetSelection() == BANK_VIEW and (not Offline.Enabled() or Offline.BankInWindow()) then
        I.SetSelectedCategoryIndex(ns.OpenBagViewIndex())
    end
    if EUI_Bank and EUI_Bank._savedOnly and not Offline.BankInWindow() then EUI_Bank:Hide() end
    if EUI_Bags:IsVisible() then EUI_Bags:RefreshInventory() end
    if EUI_Bank and EUI_Bank:IsShown() then EUI_Bank:RefreshBank() else SyncBank() end
end
