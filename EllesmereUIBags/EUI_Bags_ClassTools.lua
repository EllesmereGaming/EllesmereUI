if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Bags_ClassTools.lua
--  WoW Forever, off by default, only your class's act: Pet Food and Lockbox marks,
--  and Old Conjured Items (marks, plus a header icon that deletes one stack a click).
--  Also lists the panel's Class Tools rows, with the shards' (EUI_Bags_Shards.lua).
-------------------------------------------------------------------------------
local ns = select(2, ...)
if not (ns and ns.GetSelection) then return end
local EUI = EllesmereUI
-- tooltip and menu greys and the warning red (the standard escapes; the soft grey made once)
local SOFT, DIM, BAD = EUI.HexColor(0.7, 0.7, 0.7), EUI.COLOR_CODES.DIM, EUI.COLOR_CODES.BAD
if not EUI.IS_FOREVER then return end

local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end
local MY_CLASS = select(2, UnitClass("player"))
local FEED_PET, PICK_LOCK = 6991, 1804
local IC_CONSUMABLE, SC_FOOD, IC_MISC = 0, 5, 15

local TOOLS = {
    { key = "pet", class = "HUNTER", field = "bagPetFoodMarks", spell = FEED_PET },
    { key = "lock", class = "ROGUE", field = "bagLockboxMarks", spell = PICK_LOCK },
    { key = "conj", class = "MAGE", field = "bagConjuredCleanup", spell = 587 },
}
local function Setting(t) return BP()[t.field] == true end
local function Active(key)
    for _, t in ipairs(TOOLS) do
        if t.key == key then return t.class == MY_CLASS and Setting(t) end
    end
end

local function Refresh()
    if EUI_Bags:IsVisible() and EUI_Bags.RefreshInventory then EUI_Bags:RefreshInventory() end
end

-- tooltip lines of a bag item
local function Lines(bag, slot)
    local tip = C_TooltipInfo.GetBagItem(bag, slot)
    return tip and tip.lines
end

-------------------------------------------------------------------------------
--  pet food: C_PetInfo.CanPetEatItem, cached per item until the pet changes
--  or the bags close
-------------------------------------------------------------------------------
local listening = false  -- the bags are open and the events are in
local eats = {}
local function PetEats(id)
    if not UnitExists("pet") then return false end
    local v = eats[id]
    if v == nil then
        v = C_PetInfo.CanPetEatItem(id) and true or false
        if listening then eats[id] = v end
    end
    return v
end

-------------------------------------------------------------------------------
--  lockboxes: "Locked" and "Requires Lockpicking (n)" on the tooltip
-------------------------------------------------------------------------------
-- ITEM_MIN_SKILL ("Requires %s (%d)", some locales "%1$s" / "%2$d") as a pattern
local REQ
do
    local f = (ITEM_MIN_SKILL or "Requires %s (%d)"):gsub("%%%d%$", "%%")
    f = f:gsub("[%(%)%.%-%+%[%]%^%$%*%?]", "%%%0")
    f = f:gsub("%%s", "(.+)")
    f = f:gsub("%%d", "(%%d+)")
    REQ = "^" .. f .. "$"
end

-- your rank in a skill by name; not in the skill list: level x 5, as lockpicking grows
local function SkillRank(name)
    if C_SkillInfo and C_SkillInfo.GetNumSkillLines then
        for i = 1, C_SkillInfo.GetNumSkillLines() do
            local info = C_SkillInfo.GetSkillLineInfo(i)
            if info and info.name == name and info.rank then return info.rank end
        end
    end
    return UnitLevel("player") * 5
end

-- nil: not a locked box; true / false: your skill opens it. a box's need is
-- read once per item (false: not a box); locked is read each time (unlocking clears it)
local boxNeed = {}
local function LockState(id, bag, slot)
    if boxNeed[id] == false then return nil end
    local lines = Lines(bag, slot)
    if not lines then return nil end
    local locked, need, skill
    for _, line in ipairs(lines) do
        local text = line.leftText
        if text == LOCKED then locked = true end
        local s, n = text and text:match(REQ)
        if s then skill, need = s, tonumber(n) end
    end
    if boxNeed[id] == nil then boxNeed[id] = (locked or need) and { need = need, skill = skill } or false end
    if not locked then return nil end
    if not need then return true end
    return SkillRank(skill) >= need
end

-------------------------------------------------------------------------------
--  old conjured items: conjured food and water below the best of its kind
--  (by the item's use spell: food, drink) carried, by required level
-------------------------------------------------------------------------------
local conjured = {}  -- itemID -> { kind, level } or false
local function Conjured(id, bag, slot)
    local v = conjured[id]
    if v ~= nil then return v end
    v = false
    local _, _, _, _, minLevel, _, _, _, _, _, _, classID, subClassID = C_Item.GetItemInfo(id)
    if classID == IC_CONSUMABLE and subClassID == SC_FOOD then
        for _, line in ipairs(Lines(bag, slot) or _emptyP) do
            if line.leftText == ITEM_CONJURED then
                local spell = C_Item.GetItemSpell(id)
                v = { kind = spell or "?", level = minLevel or 0 }
                break
            end
        end
    elseif not classID then
        return false  -- not loaded yet: read again next time
    end
    conjured[id] = v
    return v
end

local old = {}  -- itemID -> true for the current scan
local stacks = {}
local best, pool = {}, {}  -- pool: the scan's entries, reused every scan
local scanAt
local function ScanConjured()
    scanAt = GetTime()
    wipe(old)
    wipe(stacks)
    wipe(best)
    local n = 0
    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local c = info and Conjured(info.itemID, bag, slot)
            if c then
                if not best[c.kind] or c.level > best[c.kind] then best[c.kind] = c.level end
                n = n + 1
                local f = pool[n]
                if not f then f = {}; pool[n] = f end
                f.bag, f.slot, f.id, f.c = bag, slot, info.itemID, c
            end
        end
    end
    -- a protected stack (Protected Items) is never old: never offered for deletion
    for i = 1, n do
        local f = pool[i]
        if f.c.level < best[f.c.kind] and not ns.IsItemProtected(f.id) then
            old[f.id] = true
            stacks[#stacks + 1] = f
        end
    end
    return #stacks
end
-- one scan a frame, however many ask
local function ConjuredCount()
    if scanAt ~= GetTime() then ScanConjured() end
    return #stacks
end

-- one stack per click: the game blocks a second DeleteCursorItem in one press
local function DeleteOne()
    if not Active("conj") or InCombatLockdown() or GetCursorInfo() or SpellIsTargeting() then return end
    ScanConjured()
    local s = stacks[1]
    if not s then return end
    C_Container.PickupContainerItem(s.bag, s.slot)
    local kind, id = GetCursorInfo()
    if kind == "item" and id == s.id then DeleteCursorItem() end
    -- refused: put it back
    if GetCursorInfo() then ClearCursor() end
end

-------------------------------------------------------------------------------
--  the item painter: a small mark at the slot's top left
-------------------------------------------------------------------------------
local marks = setmetatable({}, { __mode = "k" })
local function Mark(btn, icon, r, g, b, desat)
    local m = marks[btn]
    if not icon then
        if m then m:Hide() end
        return
    end
    if not m then
        m = (btn._textOverlay or btn):CreateTexture(nil, "OVERLAY", nil, 6)
        m:SetSize(13, 13)
        m:SetPoint("TOPLEFT", -2, 2)
        m:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        marks[btn] = m
    end
    m:SetTexture(icon)
    m:SetDesaturated(desat == true)
    m:SetVertexColor(r or 1, g or 1, b or 1)
    m:Show()
end

local SpellIcon = C_Spell.GetSpellTexture
local function Paint(btn, data)
    local info = data and data.info
    local id = info and info.itemID
    if not id or data.bag == nil or data.slot == nil or data.slot == 0 then return Mark(btn) end
    if Active("pet") and PetEats(id) then return Mark(btn, SpellIcon(FEED_PET)) end
    if Active("lock") then
        local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(id)
        if classID == IC_MISC or info.hasLoot then
            local ok = LockState(id, data.bag, data.slot)
            if ok ~= nil then
                if ok then return Mark(btn, SpellIcon(PICK_LOCK), 0.5, 1, 0.5) end
                return Mark(btn, SpellIcon(PICK_LOCK), 1, 0.35, 0.35, true)
            end
        end
    end
    if Active("conj") and not listening then ConjuredCount() end
    if Active("conj") and old[id] then return Mark(btn, "Interface\\Buttons\\UI-GroupLoot-Pass-Up") end
    Mark(btn)
end

-------------------------------------------------------------------------------
--  old conjured items' header icon: the count; a click deletes one stack
-------------------------------------------------------------------------------
local btn
local function PaintIcon()
    if not (btn and btn:IsVisible()) then return end
    local n = ConjuredCount()
    btn.count:SetText(n > 0 and n or "")
    btn.icon:SetDesaturated(n == 0)
end

local function Tip(self)
    local n = ConjuredCount()
    local text = EllesmereUI.L("Old Conjured Items") .. SOFT
    if n > 0 then
        for _, s in ipairs(stacks) do
            text = text .. "\n" .. (C_Item.GetItemNameByID(s.id) or ("item:" .. s.id))
        end
        text = text .. "|r\n" .. BAD .. EllesmereUI.L("Click to delete one stack.") .. "|r"
    else
        text = text .. "\n" .. EllesmereUI.L("None carried.") .. "|r"
    end
    self._tip = true
    EUI.ShowWidgetTooltip(self, text)
end

local function Build()
    local b = CreateFrame("Button", nil, EUI_Bags._bagsBtn:GetParent())
    b:SetSize(24, 24)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(18, 18)
    b.icon:SetPoint("CENTER")
    b.icon:SetTexture(SpellIcon(587) or 134400)  -- conjure food
    -- a square spell icon: round it to sit inside the rim
    local mask = b:CreateMaskTexture()
    mask:SetAllPoints(b.icon)
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    b.icon:AddMaskTexture(mask)
    b.icon:SetAlpha(0.9)
    if C_Texture.GetAtlasInfo("bag-border") then
        b.rim = b:CreateTexture(nil, "OVERLAY")
        b.rim:SetAllPoints()
        b.rim:SetAtlas("bag-border")
        b.rim:SetAlpha(0.9)
    end
    b.count = b:CreateFontString(nil, "OVERLAY")
    EUI.SetScaledFont(b.count, EUI.GetFontPath("bags"), 10, EUI.GetFontOutlineFlag("bags"))
    b.count:SetPoint("BOTTOMRIGHT", 1, 0)
    b.count:SetTextColor(1, 0.25, 0.25)
    b:SetScript("OnEnter", function(self)
        self.icon:SetAlpha(1)
        if self.rim then self.rim:SetAlpha(1) end
        Tip(self)
    end)
    b:SetScript("OnLeave", function(self)
        self.icon:SetAlpha(0.9)
        if self.rim then self.rim:SetAlpha(0.9) end
        self._tip = nil
        EUI.HideWidgetTooltip()
    end)
    b:SetScript("OnClick", function(self)
        DeleteOne()
        if self._tip then Tip(self) end
    end)
    b:SetScript("OnShow", PaintIcon)
    btn = b
end

-------------------------------------------------------------------------------
--  the painter only while something is on, its events only while the bags are
--  open too
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_PET" then
        if unit ~= "player" then return end
        wipe(eats)
        Refresh()
    elseif event == "BAG_UPDATE_DELAYED" then
        ScanConjured()
        PaintIcon()
        if btn and btn._tip then Tip(btn) end
    end
end)

local function Listen(open)
    -- lockbox marks need no event of their own: the bags' own SKILL_LINES_CHANGED
    -- repaint (combat-deferred, EUI_Bags_Start.lua) runs the painter again
    local pet, conj = open and Active("pet"), open and Active("conj")
    -- a closed bag's pet changes go unheard
    if not open then wipe(eats) end
    listening = open
    if pet then events:RegisterEvent("UNIT_PET") else events:UnregisterEvent("UNIT_PET") end
    if conj then events:RegisterEvent("BAG_UPDATE_DELAYED") else events:UnregisterEvent("BAG_UPDATE_DELAYED") end
    if conj then ConjuredCount() end
end

local hooked
local function Sync()
    if Active("pet") or Active("lock") or Active("conj") then
        if not hooked then
            hooked = true
            EUI_Bags:HookScript("OnShow", function() Listen(true) end)
            EUI_Bags:HookScript("OnHide", function() Listen(false) end)
        end
        EUI_Bags.RegisterItemOverlayIcon("EUI_ClassTools", Paint)
    else
        EUI_Bags.UnregisterItemOverlayIcon("EUI_ClassTools")
    end
    Listen(EUI_Bags:IsVisible())
end

-- the header's icon, left of prev (SyncHeaderIcons); nil while off
function ns.SyncConjuredIcon(prev)
    Sync()
    local on = Active("conj")
    if on and not btn then Build() end
    if not btn then return nil end
    btn:ClearAllPoints()
    btn:SetPoint("RIGHT", prev, "LEFT", -6, 0)
    btn:SetShown(on)
    if on then PaintIcon() end
    return on and btn or nil
end

-------------------------------------------------------------------------------
--  the panel's Class Tools rows (EllesmereUIBags_Visibility.lua)
-------------------------------------------------------------------------------
local ClassTools = {}
ns.ClassTools = ClassTools

function ClassTools.Rows()
    local LABELS = {
        pet = { EllesmereUI.L("Pet Food"), EllesmereUI.L("Hunters: marks the food your current pet will eat.") },
        lock = { EllesmereUI.L("Lockboxes"),
            EllesmereUI.L("Rogues: marks locked boxes, green when your lockpicking can open them, red when it can't yet.") },
        conj = { EllesmereUI.L("Old Conjured Items"),
            EllesmereUI.L("Mages: marks conjured food and water below the best rank you carry. A header icon deletes one stack per click.") },
    }
    local rows = {}
    for _, t in ipairs(TOOLS) do
        local l = LABELS[t.key]
        rows[#rows + 1] = { label = l[1], icon = SpellIcon(t.spell) or 134400, on = Setting(t),
            dim = t.class ~= MY_CLASS, tip = l[2],
            toggle = function()
                local p = BP()
                p[t.field] = not p[t.field] or nil
                if EUI_Bags.SyncHeaderIcons then EUI_Bags:SyncHeaderIcons() else Sync() end
                Refresh()
            end }
    end
    local S = ns.Shards
    if S then
        rows[#rows + 1] = { label = EllesmereUI.L("Delete Extra Shards"), icon = C_Item.GetItemIconByID(6265) or 134075, on = S.On(),
            key = "shards", dim = not S.Usable, toggle = S.Toggle,
            tip = EllesmereUI.L("Warlocks: a header icon deletes soul shards over the amount you keep, one per click.") }
    end
    return rows
end

-- the section's Reset to Default
function ClassTools.Reset()
    local p = BP()
    for _, t in ipairs(TOOLS) do p[t.field] = nil end
    p.bagShardTrim, p.bagShardKeep, p.bagShardOnOpen = nil, nil, nil
    if EUI_Bags.SyncHeaderIcons then EUI_Bags:SyncHeaderIcons() else Sync() end
    Refresh()
end
