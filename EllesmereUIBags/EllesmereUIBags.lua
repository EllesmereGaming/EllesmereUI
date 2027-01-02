if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags.lua -- Enhanced Bags System for EllesmereUI (Midnight): sidebar category filter + flat item grid layout.
-------------------------------------------------------------------------------
if not (EllesmereUI and EllesmereUI._ModuleNS and EllesmereUI.NewInternals and EllesmereUI.PopupButtonOrder and EllesmereUI.NewCombatQueue and EllesmereUI.CreateQuantityDialog and EllesmereUI.ReleaseStaleHold and EllesmereUI.ForeverLookMajority and EllesmereUI.ForeverHeavyOK and EllesmereUI.ForeverHeavy and EllesmereUI.ForeverHeavySeat and EllesmereUI.ForeverHeavyTitle and EllesmereUI.ForeverBorder and EllesmereUI.ForeverBorderSeat and EllesmereUI.ForeverBorderPaint and EllesmereUI.CharData and EllesmereUI.CharEntry and EllesmereUI.CharGUID and EllesmereUI.Chars and EllesmereUI.CharFieldMap and EllesmereUI.ForgetCharField and EllesmereUI.ShowIconPicker and EllesmereUI.Gradient and EllesmereUI.MakeTooltipLook and EllesmereUI.ShowTooltipFrame and EllesmereUI.HideTooltipFrame and EllesmereUI.TooltipFontScale and EllesmereUI.Motion and EllesmereUI.Motion.Speed and EllesmereUI.GetActiveProfileName and EllesmereUI.HoldCountText and EllesmereUI.WriteCountText and EllesmereUI.ReleaseCountText and EllesmereUI._IsItemKnown and EllesmereUI._IsKnownItemLine and EllesmereUI._IsKnownItemTooltip and EllesmereUI._IsKnownItemsTintEnabled and EllesmereUI._RegisterKnownItemsChanged and EllesmereUI._KNOWN_ITEM_COLOR and EllesmereUI._IsUncollected and EllesmereUI._WatchCollections and EllesmereUI.GetUpgradeTrackKey and EllesmereUI.EncodeShareString and EllesmereUI.DecodeShareString and EllesmereUI._HidesUnusableTint and EllesmereUI._RegisterUnusableTintChanged and EllesmereUI.BagCategoryKey and EllesmereUI.BagCategoriesGone and EllesmereUI.CoinString) then EUI_CLIENT_BLOCKED = true; return end -- stale-parent guard (the known-recipe check, Tint Known Items and Hide Unusable Item Tint ask the parent's known-item lookup, EllesmereUI_KnownItems.lua):a partially updated install (old parent, new child) goes dormant via the line-1 failsafe instead of erroring (the stack splitter is the parent's quantity window; ReleaseStaleHold / DropHold, the sort's sound effects mute; the WoW Forever style draws the parent's Forever frames and follows its look majority; its per-character data is in the parent's roster: CharData, CharEntry, CharGUID, Chars, CharFieldMap and ForgetCharField; Change Icon opens the parent's icon picker: ShowIconPicker; the window background's Gradient paints through its Gradient; the gold summary takes the tooltip look and its show and hide through MakeTooltipLook, ShowTooltipFrame, HideTooltipFrame and TooltipFontScale; the category tip asks Motion whether Relaxed Animations is on, and the customization panel's slide and folds ask its speed: Motion.Speed; Hide on This Character keeps its marks by profile name: GetActiveProfileName; a new category takes its key from BagCategoryKey; the category rules ask the parent which items are not collected yet, _IsUncollected and _WatchCollections, and an item's upgrade track, GetUpgradeTrackKey; a shared category is a string of the parent's: EncodeShareString and DecodeShareString)
local ns = select(2, ...)
EllesmereUI._ModuleNS["EllesmereUIBags"] = ns  -- LOD options files read this module ns via the registry
ns.CombatQueue = EllesmereUI.NewCombatQueue(CreateFrame("Frame"))

EUI_Bags = CreateFrame("Frame", "EUI_MainBagFrame", UIParent)
-- its name for the shared layout code (the layout hold keys its passes by it)
EUI_Bags.key = "bags"
-- the profile keys of the settings each window keeps for itself
EUI_Bags.prefs = {
    sidebarCollapsed = "bagSidebarCollapsed", position = "bagsPosition",
    columns = "bagColumns", height = "bagHeight", listWidth = "bagListWidth",
    hold = "bagHoldLayout",
}
-- every window the shared layout code draws
ns.Windows = { EUI_Bags }
EUI_Bags:SetToplevel(true)
EUI_Bags:Hide()
-- Auto-size state: reset on close (next open sizes from its first/active tab);
-- while open it only grows, and shrinks too with Auto-Size's Shrink on. Also
-- reset by a setting that changes the layout (the options page, the
-- customization panel), before their refresh.
function EUI_Bags:ResetLayoutWidths()
    self._asCols  = nil
    self._asMaxGridW = nil
    self._asMaxH  = nil
    -- The Compact display's grow-only width (RefreshInventory)
    self._compactCols, self._compactW = nil, nil
end
EUI_Bags:HookScript("OnHide", function(self)
    -- A close ends the layout hold; a hidden UI (Alt-Z) is not a close
    if ns.Hold and not self:IsShown() then ns.Hold.Release("bags") end
    -- WoW Forever and the Compact display size every open to its content: a hidden UI (Alt-Z) is not a close, keep the size.
    if (EllesmereUI.IS_FOREVER or EUI_Bags.IsCompactMode()) and self:IsShown() then return end
    self:ResetLayoutWidths()
end)

EUI_BagsReagent = CreateFrame("Frame", "EUI_ReagentBagFrame", UIParent)
EUI_BagsReagent:Hide()

EUI_BagsWindow = CreateFrame("Frame", "EUI_BagsWindowFrame", UIParent)
EUI_BagsWindow:Hide()

-- Relaxed Animations (EllesmereUI_Motion.lua). The part files read the engine
-- from ns._motion (their harnesses load them over a stand-in ns), set only
-- while the engine offers the counts and the slot wave, so an older parent's
-- engine leaves those parts as they are. ns._motionEra moves at every turn on
-- and off: a count never starts from a value painted in an earlier on-period.
-- The bag windows fade in only: every close hides them at once (owner
-- 2026-11-30; their registrations pass closeAtOnce).
EllesmereUI.Motion.setters[#EllesmereUI.Motion.setters + 1] = function(v)
    ns._motion = v and v.Count and v.Cascade and v or nil
    ns._motionEra = (ns._motionEra or 0) + 1
end

local SLOT_SIZE, SPACING = 34, 4
local GetItemInfoInstant = C_Item.GetItemInfoInstant
local IsEquippableItem = C_Item.IsEquippableItem

-- An item's red tint may have changed: both windows repaint while they show
local function TintRetry()
    if EUI_Bags._tintRetry then EUI_Bags._tintRetry() end
    local bank = _G.EUI_BankFrame
    if bank and bank._tintRetry then bank._tintRetry() end
end

-- Red-tint usability test (shared with the bank module via EUI). Tooltip must come from
-- the real item, never GetItemByID: scaling gear's bonus IDs lower its required level, but
-- GetItemByID shows the unscaled base item's level (reads red). Prefer bag slot > link > ID; cache by link, cleared on a level-up or a skill change.
local _canUseCache = {}
local ITEM_CLASS_RECIPE, ITEM_CLASS_CONSUMABLE = Enum.ItemClass.Recipe, Enum.ItemClass.Consumable
-- A tooltip line in the game's red (with tolerance: rounding can put red just under r=1).
local function IsRed(c)
    return c and c.r > 0.9 and c.g < 0.2 and c.b < 0.2
end
-- A scanned tooltip can still be loading: the client fills it in with TOOLTIP_DATA_UPDATE.
-- Watch each scan for a short window only, re-read just those items, repaint on a change.
local WATCH_SECONDS = 2
local _tipItem = {}
local _watchEnd, _watchTimer, _rescanning = 0, false, false
local BagsItemUnusable
-- Hidden while idle: its OnUpdate is the once-a-frame re-read of what updates marked.
local _tipWatch = CreateFrame("Frame")
_tipWatch:Hide()
local _recheckIDs, _recheckAll = {}, false
local function StopWatch()
    wipe(_tipItem)
    wipe(_recheckIDs)
    _recheckAll = false
    _tipWatch:Hide()
    _tipWatch:UnregisterEvent("TOOLTIP_DATA_UPDATE")
end
local function WatchExpire()
    local left = _watchEnd - GetTime()
    if left > 0 then C_Timer.After(left, WatchExpire); return end
    _watchTimer = false
    StopWatch()
end
local function KnownTintOn()
    return EllesmereUI._IsKnownItemsTintEnabled() or false
end
local IsKnownLine = EllesmereUI._IsKnownItemLine
local HidesTint = EllesmereUI._HidesUnusableTint
-- Re-read one watched item; true if its answer changed. A rescan re-watches its new
-- dataInstanceID without extending the window.
local function Recheck(id, w)
    _tipItem[id] = nil
    if w.bagID and w.link and C_Container.GetContainerItemLink(w.bagID, w.slot) ~= w.link then
        return false
    end
    local old = _canUseCache[w.item]
    _canUseCache[w.item] = nil
    _rescanning = true
    local new = BagsItemUnusable(w.bagID, w.slot, w.link, w.itemID)
    _rescanning = false
    if KnownTintOn() then
        local newKnown = EllesmereUI._IsItemKnown(w.itemID, w.link) or false
        if newKnown ~= w.known then return true end
    end
    return new ~= old
end
-- Updates only mark what to re-read (an update that names no tooltip marks every
-- watched item); one pass a frame re-reads the marked items.
local _recheckList = {}
_tipWatch:SetScript("OnUpdate", function(self)
    self:Hide()
    if GetTime() > _watchEnd then StopWatch(); return end
    if _recheckAll then
        for wid in pairs(_tipItem) do _recheckList[#_recheckList + 1] = wid end
    else
        for wid in pairs(_recheckIDs) do _recheckList[#_recheckList + 1] = wid end
    end
    _recheckAll = false
    wipe(_recheckIDs)
    local changed = false
    for i = 1, #_recheckList do
        local wid = _recheckList[i]
        local w = _tipItem[wid]
        if w and Recheck(wid, w) then changed = true end
    end
    wipe(_recheckList)
    if not next(_tipItem) then StopWatch() end
    if not changed then return end
    TintRetry()
end)
_tipWatch:SetScript("OnEvent", function(self, _, id)
    if id then
        if not _tipItem[id] then return end
        _recheckIDs[id] = true
    else
        _recheckAll = true
    end
    self:Show()
end)
local function WatchTip(tip, item, bagID, slot, itemLink, itemID)
    local id = tip.dataInstanceID
    if not id then return end
    if not _rescanning then _watchEnd = GetTime() + WATCH_SECONDS end
    if GetTime() > _watchEnd then return end
    if not next(_tipItem) then _tipWatch:RegisterEvent("TOOLTIP_DATA_UPDATE") end
    local known = KnownTintOn() and tip.lines and EllesmereUI._IsKnownItemTooltip(tip.lines) or false
    _tipItem[id] = { item = item, bagID = bagID, slot = slot, link = itemLink, itemID = itemID, known = known }
    if not _watchTimer then
        _watchTimer = true
        C_Timer.After(WATCH_SECONDS, WatchExpire)
    end
end
function BagsItemUnusable(bagID, slot, itemLink, itemID)
    -- Hide Unusable Item Tint chosen for this character: nothing reads red, no tooltip is read.
    if HidesTint() then return false end
    local item = itemLink or itemID
    if not item then return false end
    local cached = _canUseCache[item]
    if cached ~= nil then return cached end
    local unusable = false

    -- Recipes: IsUsableItem misreads the learn requirement. The crafted item's preview
    -- comes first, so only red after the last Use line counts (anywhere if none).
    local _, _, _, _, _, classID = GetItemInfoInstant(item)
    if classID == ITEM_CLASS_RECIPE then
        local tip
        if bagID and slot then
            tip = C_TooltipInfo.GetBagItem(bagID, slot)
        elseif itemLink then
            tip = C_TooltipInfo.GetHyperlink(itemLink)
        end
        if not (tip and tip.lines) then return false end
        WatchTip(tip, item, bagID, slot, itemLink, itemID)
        local red = false
        local knownOn = KnownTintOn()
        for _, row in ipairs(tip.lines) do
            local text = row.leftText
            if knownOn and IsKnownLine(text) then
                -- known: the tint shows it, so the line is no reason for red
            elseif text and text:sub(1, #ITEM_SPELL_TRIGGER_ONUSE) == ITEM_SPELL_TRIGGER_ONUSE then
                red = false
            elseif IsRed(row.leftColor) then
                red = true
            end
        end
        -- With the known tint off a learned recipe is red (its own line, not the crafted item's).
        unusable = red or (not knownOn and EllesmereUI._IsKnownItemTooltip(tip.lines, true))
        _canUseCache[item] = unusable
        return unusable
    end

    -- No Use line: tokens are scanned only while above the player's level, consumables
    -- always (a scroll can need a skill, which GetItemInfo does not report).
    local _, _, _, _, minLevel = C_Item.GetItemInfo(item)
    if IsEquippableItem(item) or C_Item.GetItemSpell(item) or classID == ITEM_CLASS_CONSUMABLE
       or (minLevel and minLevel > UnitLevel("player")) then
        -- Only use a tooltip from the real bag slot or real item link; both carry
        -- bonus IDs, which set the item's true required level. A bare itemID lacks
        -- those and can read the wrong level requirement either way.
        local tip, reliable
        if bagID and slot then
            tip = C_TooltipInfo.GetBagItem(bagID, slot)
            reliable = true
        elseif itemLink then
            tip = C_TooltipInfo.GetHyperlink(itemLink)
            reliable = true
        end
        if tip and tip.lines then
            WatchTip(tip, item, bagID, slot, itemLink, itemID)
            local knownOn = KnownTintOn()
            for _, row in ipairs(tip.lines) do
                if IsRed(row.leftColor)
                   and not (knownOn and IsKnownLine(row.leftText))
                   and row.leftText ~= ITEM_SCRAPABLE_NOT
                   and row.leftText ~= CANNOT_UNEQUIP_COMBAT
                   and row.leftText ~= ITEM_DISENCHANT_NOT_DISENCHANTABLE then
                    unusable = true
                    break
                end
                if IsRed(row.rightColor) then
                    unusable = true
                    break
                end
            end
        end
        if not reliable then
            -- No bag slot or link yet, so don't cache a guess. A later call with
            -- real data will compute and cache the right answer.
            return unusable
        end
    end
    _canUseCache[item] = unusable
    return unusable
end
EllesmereUI._BagsItemUnusable = BagsItemUnusable  -- local EUI alias is declared further down
do
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LEVEL_UP")
    f:RegisterEvent("PLAYER_LEVEL_CHANGED")
    -- A skill rank gates recipes and some items without a level change.
    f:RegisterEvent("SKILL_LINES_CHANGED")
    -- A learned recipe turns its other copies (bank, alts' mail) into "Already known".
    f:RegisterEvent("NEW_RECIPE_LEARNED")
    f:SetScript("OnEvent", function(_, event)
        if event == "SKILL_LINES_CHANGED" and InCombatLockdown() then
            -- A rank gained in a fight (weapon and defense skill, by the dozen while
            -- leveling) can only make an item usable: the unusable answers alone go.
            for item, unusable in pairs(_canUseCache) do
                if unusable then _canUseCache[item] = nil end
            end
            return
        end
        wipe(_canUseCache)
        StopWatch()
    end)
    EllesmereUI._RegisterKnownItemsChanged(function(colorOnly)
        if not colorOnly then
            wipe(_canUseCache)
            StopWatch()
        end
        TintRetry()
    end)
    -- Hide Unusable Item Tint turned on or off for this character: the answers
    -- above stay good (the switch is asked before them), only the paint changes.
    EllesmereUI._RegisterUnusableTintChanged(function()
        TintRetry()
    end)
end
-- WoW Forever: the player's bags (1-4) that hold one kind of item only --
-- quivers, ammo pouches, soul, herb and enchanting bags, by their non-zero bag
-- family. Like the reagent bag they get their own category and sections and
-- stay out of Main Bags, the header count, OneBag's sort, Auto Split and drop
-- placement. nil on retail or with none equipped; the next call reuses the
-- set, so read it right away. Each bag's value is its bag family (a number:
-- every reader but the sort's special bag routing tests it for truth only).
-- A bag in the fifth slot (bag 5) is not in the
-- set: it keeps the reagent bag's section, sort and split paths, and the
-- header count leaves out only a quiver, ammo pouch or soul bag there
-- (families 1, 2, 4; EUI_Bags:RefreshInventory).
do
    local special = {}
    function ns.SpecialBags()
        if not EllesmereUI.IS_FOREVER then return nil end
        wipe(special)
        local any = false
        for bag = 1, 4 do
            local _, family = C_Container.GetContainerNumFreeSlots(bag)
            if family and family ~= 0 then special[bag] = family; any = true end
        end
        return any and special or nil
    end

    -- WoW Forever: the bag family of the fifth slot's bag, the one read the
    -- header count and OneBag's sort share; each applies its own rule (the
    -- count keeps families 1, 2, 4 out; the reagent routing skips any
    -- non-zero family, which the special bag routing fills instead). nil on
    -- retail.
    function ns.FifthSlotFamily()
        if not EllesmereUI.IS_FOREVER then return nil end
        local _, family = C_Container.GetContainerNumFreeSlots(5)
        return family
    end

    -- Auto Split's target bags for a stack in bag, in order: the reagent bag
    -- and a special bag split into themselves first, and no other bag's stack
    -- goes into a special bag.
    function ns.SplitTargetBags(bag)
        local sp = ns.SpecialBags()
        if not sp then
            return bag == 5 and { 5, 0, 1, 2, 3, 4 } or { 0, 1, 2, 3, 4 }
        end
        local t = (sp[bag] or bag == 5) and { bag } or {}
        for b = 0, 4 do
            if not sp[b] then t[#t + 1] = b end
        end
        return t
    end
end
-- Weak-keyed bank-deposit routing state: custom keys written onto a ContainerFrameItemButtonTemplate
-- in PreClick taint the secure execution chain -> UseContainerItem() ADDON_ACTION_FORBIDDEN.
local _bankRouted = setmetatable({}, { __mode = "k" })

local EUI = EllesmereUI
-- Profile access helper (DB created in EUI_Bags_Options.lua, loaded first per TOC)
local _emptyP = {}
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or _emptyP end

-- Uninstall EUI: Sort to Bottom flips Blizzard's own sort direction, so the
-- player's is handed back, as turning the option off does.
EUI.OnUninstall(function()
    local p = BP()
    if p.bagSortToBottom and p.bagSortBlizzRTLWas ~= nil then
        C_Container.SetSortBagsRightToLeft(p.bagSortBlizzRTLWas)
    end
end)

-- Windows of the Auto Open / Auto Close Bags dropdowns. frame: Blizzard's name.
do
    local windows = {
        { key = "merchant", label = "Merchant", frame = "MerchantFrame" },
        { key = "mail", label = "Mailbox", frame = "MailFrame" },
        { key = "bank", label = "Bank", frame = "BankFrame" },
        { key = "auction", label = "Auction House", frame = "AuctionHouseFrame" },
    }
    if not EUI.IS_FOREVER then
        windows[#windows + 1] = { key = "scrapper", label = "Scrapper", frame = "ScrappingMachineFrame" }
        windows[#windows + 1] = { key = "itemInteraction", label = "Item Interaction", frame = "ItemInteractionFrame" }
        windows[#windows + 1] = { key = "azerite", label = "Azerite Essences", frame = "AzeriteEssenceUI" }
    end
    ns.BAG_AUTO_WINDOWS = windows

    local keyByName = {}
    for _, w in ipairs(windows) do keyByName[w.frame] = w.key end
    -- nil for a window not listed
    function ns.BagAutoWindowKey(frame)
        local name = frame and frame:GetName()
        return name and keyByName[name]
    end
    -- setting: bagAutoOpenWindows or bagAutoCloseWindows, which hold false for an
    -- unselected window. A window not listed is always on.
    function ns.BagAutoWindowOn(setting, key)
        local t = BP()[setting]
        return not (key and t and t[key] == false)
    end
end

-- Frame Strata: the layer of the bags and the bank. Unset reads the retired
-- Allow Windows Over Bags toggle (off = High), so its choice carries over.
function ns.BagFrameStrata()
    local p = BP()
    return p.bagFrameStrata or (p.bagAllowWindowsOverBags == false and "HIGH" or "MEDIUM")
end

local layerUpdateFrame = CreateFrame("Frame")
function EUI_Bags:ApplyWindowLayering()
    -- The bank's purchase buttons are secure, so defer layer changes in combat.
    if InCombatLockdown() then
        layerUpdateFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    layerUpdateFrame:UnregisterEvent("PLAYER_REGEN_ENABLED")
    local strata = ns.BagFrameStrata()
    self:SetFrameStrata(strata)
    -- High starts above that layer's other windows, as the retired toggle's
    -- off state did; every other layer starts at its bottom
    self:SetFrameLevel(strata == "HIGH" and 100 or 1)
    EUI_BagsWindow:SetFrameStrata(strata)
    EUI_BagsReagent:SetFrameStrata(strata)
    local sf = self._scrollFrame
    if sf and not self._assignSelectMode and not self._pinSelectMode then
        sf:SetFrameStrata(strata)
    end
    local bank = _G.EUI_BankFrame
    if bank and bank.ApplyWindowLayering then bank:ApplyWindowLayering() end
    self:RepinIconLevels()
end

-- Item buttons hold fixed levels (ns.PinItemButton): re-pin them after anything that
-- can move a window's level, the layering above and every Raise. The category tip
-- goes back above the window with them (one nil test while it was never built).
function EUI_Bags:RepinIconLevels()
    local I = ns._bagsInternals
    ns.PinItemPool(I.itemSlots, self, "_slotPinLevel")
    ns.PinItemPool(I.reagentSlots, EUI_BagsReagent, "_slotPinLevel")
    ns.ResyncListRowLevels()
    if ns.RelevelCategoryTip then ns.RelevelCategoryTip() end
end
layerUpdateFrame:SetScript("OnEvent", function() EUI_Bags:ApplyWindowLayering() end)

-- Tracked currencies are PER CHARACTER: their input feed (Blizzard's currency
-- tab via the TokenFrame.OnTokenWatchChanged sync below) is per-character, so
-- a shared store can only bleed across characters. Stored in the character
-- roster (EllesmereUI.CharData "bagCurrency"), NEVER in the bag profile:
-- ApplyProfileData wipes db.profile wholesale on import (would erase every
-- character's currencies), and profile exports must not ship a character
-- roster (the PRIVATE_ADDON_KEYS leak class).

-- The per-character order table, seeded on this character's first use.
-- Returns nil only when the DB or the player identity is not up yet (callers
-- already handle that).
local function CurrencyOrder()
    if not EllesmereUIDB then return nil end
    local t = EllesmereUI.CharData("bagCurrency")
    if t then return t end
    t = EllesmereUI.CharData("bagCurrency", true)
    if not t then return nil end
    -- Seed once per character from the legacy shared profile table. The
    -- legacy table is deliberately never deleted: a per-character
    -- migration is never a one-shot (a character that has not logged in
    -- yet still seeds from it later), and nothing writes it any more.
    local legacy = BP().currencyOrder
    if type(legacy) == "table" then
        for cID, order in pairs(legacy) do
            if type(order) == "number" then t[cID] = order end
        end
    end
    return t
end
EUI._BagsCurrencyOrder = CurrencyOrder

-- The pin table in use. Each character has its own (Pins per Character, on
-- unless EllesmereUIDB.bagPinsPerCharacter is false): EllesmereUI.CharData
-- "bagPinned". A character reads the shared
-- pins (bagPinnedItems) until its first pin or unpin, which copies them into
-- its own table; after that the shared pins are neither read nor written for
-- it. With the option off every character reads and writes the shared pins,
-- and the copies stay as they are for when it is turned on again.
-- create: a pin action is about to write. nil then means there is no table
-- to write (the character's identity is not readable yet): callers skip.
local function PinnedItems(create)
    local db = EllesmereUIDB
    if not db then return nil end
    if db.bagPinsPerCharacter == false then
        if create and not db.bagPinnedItems then db.bagPinnedItems = {} end
        return db.bagPinnedItems
    end
    local own = EllesmereUI.CharData("bagPinned")
    if own then return own end
    if not create then return db.bagPinnedItems end
    own = EllesmereUI.CharData("bagPinned", true)
    if not own then return nil end
    local shared = db.bagPinnedItems
    if type(shared) == "table" then
        for k, v in pairs(shared) do own[k] = v end
    end
    return own
end
ns.PinnedItems = PinnedItems

-- The three bag views at the top of the sidebar, in their order, and the
-- selection index of each (selectedCategoryIndex while no group is open).
local BAG_VIEWS = { "all", "onebag", "multibag" }
local BAG_VIEW_INDEX = { all = 0, onebag = -1, multibag = -2 }

-- A view's sidebar row shows unless the sidebar's views menu hid it
-- (bagHiddenViews: { all = true, onebag = true, multibag = true }, sparse, a
-- shown view absent; in no defaults table). One of the three always shows: a
-- profile that marks all three shows All Items.
local function BagViewShown(key)
    local hidden = BP().bagHiddenViews
    if type(hidden) ~= "table" or hidden[key] ~= true then return true end
    return key == "all" and hidden.onebag == true and hidden.multibag == true
end
-- The same by selection index: false only for a view whose row is hidden
local function BagViewIndexShown(idx)
    for i = 1, #BAG_VIEWS do
        local key = BAG_VIEWS[i]
        if BAG_VIEW_INDEX[key] == idx then return BagViewShown(key) end
    end
    return true
end

-- The view the bags open on ("all"|"onebag"|"multibag"): the Default Selected
-- Bag (bagDefaultBagType, else the legacy bagDefaultOneBag bool, which imports
-- convert in ApplyProfileData before DeepMergeDefaults masks it) while its
-- sidebar row shows, else the first view that shows, in the order above. The
-- setting itself is never written here. Exposed on EUI so the bank file matches.
local function GetDefaultBagType()
    local p = BP()
    local v = p.bagDefaultBagType
    if v ~= "all" and v ~= "onebag" and v ~= "multibag" then
        v = p.bagDefaultOneBag and "onebag" or "all"
    end
    if p.bagHiddenViews == nil or BagViewShown(v) then return v end
    for i = 1, #BAG_VIEWS do
        if BagViewShown(BAG_VIEWS[i]) then return BAG_VIEWS[i] end
    end
    return "all"
end
EUI._GetBagDefaultType = GetDefaultBagType
-- Its selection index: where the bags go when the open view or category goes
function ns.OpenBagViewIndex() return BAG_VIEW_INDEX[GetDefaultBagType()] end

-- Bag display mode ("grid" | "list" | "compact"), latched on the first read
-- after the profile loads: switching needs a reload, so only one mode ever
-- builds frames in a session. nil = profile not loaded yet (nothing latched).
-- Any other saved value reads as "grid".
local _listMode
function EUI_Bags.IsListMode()
    if _listMode == nil then
        if not EUI.Lite.IsDBReady() then return nil end
        local mode = BP().bagDisplayMode
        _listMode = mode == "list"
        EUI_Bags._compactMode = mode == "compact"
    end
    return _listMode
end
-- Compact display (EllesmereUIBags_Compact.lua), on IsListMode's latch
function EUI_Bags.IsCompactMode()
    if EUI_Bags.IsListMode() == nil then return nil end
    return EUI_Bags._compactMode
end
-- Auto-Size to Fit: not offered with the List display (its rows take the
-- grip-set width), so a value saved under another display stays off there
function EUI_Bags.AutoSizeOn()
    return BP().bagAutoSize == true and not EUI_Bags.IsListMode()
end
-- Auto-Size's height cap in the bag window's own scale: the Max Height share of
-- the screen (Auto-Size cog, bagAutoSizeMaxPct), 95% when unset or screenOnly.
-- The second return is true when the player's Max Height applies, so it also
-- wins over the normal-size floor.
function EUI_Bags.AutoSizeMaxH(screenOnly)
    local sc = EUI_Bags:GetScale(); if not sc or sc <= 0 then sc = 1 end
    local pct = not screenOnly and BP().bagAutoSizeMaxPct or nil
    return (UIParent:GetHeight() / sc) * (pct or 95) / 100, pct ~= nil
end
-- Auto-Size's Shrink (its cog): the window follows the active tab down as well
-- as up while open. Off: columns and height keep their running max until close.
-- Takes the new size and the running max (nil before the first refresh). WoW
-- Forever's content fit without Auto-Size stays grow-only.
function EUI_Bags.AutoSizeNext(size, runningMax)
    if not runningMax or (BP().bagAutoSizeShrink == true and EUI_Bags.AutoSizeOn()) then return size end
    return math.max(runningMax, size)
end

local function ApplyBagScale()
    local s = BP().bagScale or 1
    if EUI_Bags then EUI_Bags:SetScale(s) end
    if EUI_BagsReagent then EUI_BagsReagent:SetScale(s) end
    if EUI_BagsWindow then EUI_BagsWindow:SetScale(s) end
    -- WoW Forever's keyring popup, once it has been opened (EUI_Bags_Keyring.lua)
    local keyring = EUI_Bags and EUI_Bags._keyringWin
    if keyring then keyring:SetScale(s) end
end

-- Window Scale moved: point offsets are in the window's own scale, so the bag
-- and bank windows' live and saved offsets are rescaled to keep them where
-- they stand (as Blizzard's EditModeSystemMixin:SetScaleOverride).
function ns.SetBagScale(s)
    local p = BP()
    -- A saved spot is in the scale it was saved at (the setting's); a window's
    -- live points are in its own scale, which a closed bank may not have taken.
    local savedR = (p.bagScale or 1) / s
    p.bagScale = s
    local function Rescale(key, f)
        local pos = p[key]
        if pos then pos.x, pos.y = pos.x * savedR, pos.y * savedR end
        if not f then return end
        local r = f:GetScale() / s
        for i = 1, f:GetNumPoints() do
            local point, rel, relPoint, x, y = f:GetPoint(i)
            f:SetPoint(point, rel, relPoint, x * r, y * r)
        end
        -- The default spot was never saved: save it, shown or not, or a reload
        -- puts it back at the new scale. In the form the corner switch asks for,
        -- so the next show keeps its corner instead of picking one again.
        if not pos and f:GetNumPoints() > 0 then
            local point, _, relPoint, x, y = f:GetPoint(1)
            p[key] = { point = point, relativePoint = relPoint, x = x, y = y, corner = ns.WindowCornerOn() or nil }
        end
        f:SetScale(s)
    end
    Rescale("bagsPosition", EUI_Bags)
    Rescale("bankPosition", _G.EUI_BankFrame)
    ApplyBagScale()
end

-- Locale-safe gear detection: GetItemInfo type strings are localized ("Armor" only on enUS), so use GetItemInfoInstant's numeric classID.
local ITEM_CLASS_WEAPON = Enum.ItemClass.Weapon  -- 2
local ITEM_CLASS_ARMOR  = Enum.ItemClass.Armor   -- 4
local function IsGearItem(itemLink)
    if not itemLink then return false end
    local _, _, _, _, _, classID = GetItemInfoInstant(itemLink)
    return classID == ITEM_CLASS_WEAPON or classID == ITEM_CLASS_ARMOR
end
-- Pin identity: bare itemID can't distinguish two different upgrade tracks
-- (e.g. Mythic vs Hero) of the same base item -- those share one itemID and
-- only differ in the bonus IDs encoded on the item LINK. The RAW link is not
-- a safe persistent key either: it also embeds linkLevel, specializationID,
-- enchant and gem fields, so the same item's link drifts on level-up, spec
-- swap or re-gem -- a raw-link pin would silently stop matching AND leak its
-- stale entry in the account-global store forever (unpin only removes the
-- current key). The pin key is therefore itemID + the bonus ID list: bonus
-- IDs carry the upgrade track (the exact thing being distinguished) and hold
-- steady across spec, level, enchants and gems. Cached per link string, the
-- same shape as the sort cache -- IsItemPinned runs per item per refresh.
-- itemID stays supported read-only as a legacy fallback: entries written
-- before the link-era fix are itemID-keyed and still match every track, same
-- as before, until the middle-click self-heal clears them.
local pinKeyCache = {}
local function NormalizePinKey(itemLink, itemID)
    if type(itemLink) ~= "string" then return itemID end
    local cached = pinKeyCache[itemLink]
    if cached then return cached end
    local key
    local payload = itemLink:match("|Hitem:([^|]*)|h")
    if payload then
        -- Split keeping empty fields. After "item:": 1 itemID, 2 enchant,
        -- 3-6 gems, 7 suffix, 8 uniqueID, 9 linkLevel, 10 specID,
        -- 11 modifiersMask, 12 itemContext, 13 numBonusIDs, 14.. bonusIDs.
        local f = {}
        for field in (payload .. ":"):gmatch("([^:]*):") do f[#f + 1] = field end
        local id = f[1]
        if id and id ~= "" then
            local n = tonumber(f[13]) or 0
            key = "p" .. id
            for i = 1, n do
                key = key .. ":" .. (f[13 + i] or "")
            end
        end
    end
    key = key or itemID
    if key then pinKeyCache[itemLink] = key end
    return key
end
local function IsItemPinned(pinnedSet, itemLink, itemID)
    if not pinnedSet then return nil end
    local nk = itemLink and NormalizePinKey(itemLink, nil)
    return (nk and pinnedSet[nk]) or (itemID and pinnedSet[itemID])
end
ns.IsItemPinned = IsItemPinned
local function GetItemLevelAtLocation(loc, itemLink)
    if loc and loc:IsValid() and C_Item.DoesItemExist(loc) then
        local level = C_Item.GetCurrentItemLevel(loc)
        if level and level > 0 then return level end
    end
    return itemLink and C_Item.GetDetailedItemLevelInfo(itemLink) or nil
end
local function GetFont() return EUI.GetFontPath("bags") end
local function SetBagFont(fs, size)
    EllesmereUI.PrimeFontShadow(fs, true)
    fs:SetFont(GetFont(), size, EUI.GetFontOutlineFlag("bags"))
end
local function GetAccentRGB()
    if EUI.GetAccentColor then return EUI.GetAccentColor() end
    return 0.047, 0.824, 0.616
end

-- win: the window (the bags when nil); each keeps its own column count
local function GetColumns(win)
    win = win or EUI_Bags
    -- Auto-size overrides the user's column count with one that keeps the base aspect ratio while fitting the active tab.
    if win._asCols and win.AutoSizeOn() then
        return win._asCols
    end
    return BP()[win.prefs.columns] or win.defaultColumns or 12
end
local function GetCatTitleSize()
    return BP().bagCatTitleSize or 11
end

-- Abbreviate a dungeon name to initials (skipping connector words); Cyrillic entries cover clients where GetMapUIInfo returns translated names.
local _dungeonAbbrCache = {}
local _skipWords = {
    ["of"] = true, ["the"] = true, ["a"] = true, ["an"] = true,
    ["из"] = true, ["за"] = true, ["в"] = true, ["на"] = true,
    ["и"] = true, ["под"] = true, ["с"] = true,
}
local function AbbrevDungeon(mapID)
    local cached = _dungeonAbbrCache[mapID]
    if cached then return cached end
    local name = C_ChallengeMode and C_ChallengeMode.GetMapUIInfo and C_ChallengeMode.GetMapUIInfo(mapID)
    if not name or name == "" then return "" end
    local abbr = ""
    -- Split on whitespace AND hyphens so "Nexus-Point Xenas" abbreviates to NPX.
    for word in name:gmatch("[^%s%-]+") do
        if not _skipWords[word:lower()] then
            -- First whole UTF-8 char (sub(1,1) would split Cyrillic; same for ASCII)
            local wordUpper = word:upper()
            local firstChar = wordUpper:match("^[%z\1-\127\194-\244][\128-\191]*")
            abbr = abbr .. (firstChar or "")
        end
    end
    -- Locale files may register EllesmereUI._dungeonAbbrevOverride (plain data) for locale-specific cuts; applied here at the single render source, not via hook.
    local ov = EllesmereUI and EllesmereUI._dungeonAbbrevOverride
    if ov and ov[abbr] then abbr = ov[abbr] end
    _dungeonAbbrCache[mapID] = abbr
    return abbr
end

-- Main-chunk locals of this file the EUI_Bags_*.lua files re-import by name;
-- each of them adds what the files behind it need.
-- categoryIndexSetters and the lists beside it: every file that reads one of
-- these values keeps its own copy and adds a setter here; each place that
-- assigns it writes through the Set<Name> function built below, which runs
-- them all.
-- broken: true while an EUI_Bags_*.lua file loads; a file that fails leaves
-- it set, and the files behind it return at their first lines.
EllesmereUI.NewInternals(ns, "_bagsInternals", {
    _bankRouted = _bankRouted, AbbrevDungeon = AbbrevDungeon, ApplyBagScale = ApplyBagScale,
    BAG_VIEW_INDEX = BAG_VIEW_INDEX, BAG_VIEWS = BAG_VIEWS, BagViewShown = BagViewShown,
    BagViewIndexShown = BagViewIndexShown,
    BagsItemUnusable = BagsItemUnusable, BP = BP, CurrencyOrder = CurrencyOrder,
    GetAccentRGB = GetAccentRGB, GetCatTitleSize = GetCatTitleSize, GetColumns = GetColumns,
    GetDefaultBagType = GetDefaultBagType, GetFont = GetFont,
    GetItemLevelAtLocation = GetItemLevelAtLocation, IsGearItem = IsGearItem,
    IsItemPinned = IsItemPinned, NormalizePinKey = NormalizePinKey, PinnedItems = PinnedItems,
    SetBagFont = SetBagFont, SLOT_SIZE = SLOT_SIZE, SPACING = SPACING,
    categoryIndexSetters = {}, groupNameSetters = {}, gearCatSetSetters = {},
    anyItemPanelOpenSetters = {}, paintedPanelOpenSetters = {}, slotMetricSetters = {},
}, {
    SetSelectedCategoryIndex = "categoryIndexSetters",
    SetSelectedGroupName = "groupNameSetters", SetGearCatSet = "gearCatSetSetters",
    SetAnyItemPanelOpen = "anyItemPanelOpenSetters",
    SetPaintedPanelOpen = "paintedPanelOpenSetters",
    SetSlotMetrics = "slotMetricSetters",
})

-- slot size and spacing come from the profile. each file that lays out slots
-- keeps its own copy (OnSlotMetrics gets { size, spacing }), and frames made
-- through SizeSlot get resized on a change
local slotFrames = setmetatable({}, { __mode = "k" })
function ns.SizeSlot(f)
    slotFrames[f] = true
    f:SetSize(SLOT_SIZE, SLOT_SIZE)
end
function ns.OnSlotMetrics(fn)
    local list = ns._bagsInternals.slotMetricSetters
    list[#list + 1] = fn
end
-- both refreshes call this first; a change made in combat waits for the next one
function ns.ApplySlotMetrics()
    local p = BP()
    -- the sliders' ranges: a hand-edited or imported 0 would divide by zero
    local size = math.min(math.max(tonumber(p.bagSlotSize) or 34, 24), 56)
    local gap = math.min(math.max(tonumber(p.bagSlotSpacing) or 4, 0), 12)
    if (size == SLOT_SIZE and gap == SPACING) or InCombatLockdown() then return end
    SLOT_SIZE, SPACING = size, gap
    ns.SLOT_SIZE, ns.SPACING = size, gap
    for f in pairs(slotFrames) do f:SetSize(size, size) end
    ns._bagsInternals.SetSlotMetrics({ size, gap })
end
