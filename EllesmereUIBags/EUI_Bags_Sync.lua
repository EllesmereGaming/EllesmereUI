if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bags_Sync.lua: the bank reads a bag setting unless that setting's section is unsynced for the bank.
local ns = select(2, ...)
local pairs, ipairs, next, type = pairs, ipairs, next, type

-- ns._bagsInternals is built by EllesmereUIBags.lua, which loads after this file.
local function BP() return ns._bagsInternals.BP() end

ns.SYNC_SECTIONS = {
    { key = "views", label = "Views", keys = {
        "bagShowPinnedItems", "bagPinnedInOneBag", "bagHidePinnedInCategories", "bagDimPinnedInOneBag",
    } },
    { key = "layout", label = "Layout", keys = {
        "bagDisplayMode", "bagScale", "bagSlotSize", "bagSlotSpacing", "bagAutoSize",
        "bagAutoSizeShrink", "bagAutoSizeMaxPct", "bagBgColor", "bagBgGradientColor",
        "bagBgGradientEnabled", "bagBgGradientDir", "bagBgOpacity", "bagSlotBgColor", "bagAnchorCorner",
    } },
    { key = "categories", label = "Categories and Grouping", keys = {
        "bagHideEmptyCategories", "bagHideEmptyInSidebar", "bagHideAddCategory", "bagSetSectionsSeparate",
        "bagHideSidebarIconsCollapsed", "bagNestByExpansion", "bagHoldLayout",
    } },
    { key = "grid", label = "Display (Grid / Compact)", keys = {
        "showItemlevelInBags", "itemlevelUseCustomColor", "itemlevelCustomColor", "itemlevelFontSize",
        "bagShowTrackRank", "bagDisplayBindType", "bagBindTypeFontSize", "bagCountFontSize",
        "bagShowSetGearName", "bagSetNameFontSize",
    } },
    { key = "list", label = "Display (List)", keys = {
        "bagListGapL", "bagListGapR", "bagListRowHeight", "bagListFontSize", "bagListRoundIcons",
        "bagListSectionValue", "bagListHideStripes", "bagListSplitArmor", "bagListSplitWeapons",
        "bagListSplitProfessions",
    } },
    { key = "extras", label = "Extras", keys = {
        "bagMergeDuplicates", "bagArmoryGroupBySlot", "bagCompactArmorySlotGroups", "bagQualityBorder",
        "bagDesaturateJunkItems", "bagShowJunkCoin", "bagShowBagsIcon", "bagShowBankIcon",
        "bagShowSortIcon", "bagShowKeyringIcon", "bagItemIconZoom", "bagSlotCountFormat", "bagSlotCountInFooter",
    } },
}

local SECTION_KEYS, SYNC_KEY_SECTION = {}, {}
for _, s in ipairs(ns.SYNC_SECTIONS) do
    SECTION_KEYS[s.key] = s.keys
    for _, key in ipairs(s.keys) do SYNC_KEY_SECTION[key] = s.key end
end

-- Hide Empty Categories' Hide in Sidebar as it applies to win (win nil: the bags' profile)
function ns.HideEmptyInSidebar(win)
    local function Get(k) if win then return win:Cfg(k) end return BP()[k] end
    if Get("bagHideEmptyCategories") == false then return false end
    local v = Get("bagHideEmptyInSidebar")
    if v == nil then return true end -- legacy until migration: unset follows the row, as before
    return v == true
end

local function KeySet(keys)
    local set = {}
    for _, key in ipairs(keys) do set[key] = true end
    return set
end

ns.BAGS_ONLY_KEYS = KeySet({
    "bagShowRecentItems", "bagRecentInOneBag", "bagShowRecentClear", "bagRecentNewOnly", "bagRecentShowGained",
    "bagCategorizeReagents", "bagReagentBadge", "bagReagentBadgeSize", "bagShowQuickIcon",
    "bagGoldCoins", "bagStackSplitter",
    "bagOpenWithCharacter", "bagAutoOpenWindows", "bagAutoCloseWindows",
})
ns.SHARED_KEYS = KeySet({
    "bagShowJunkIcon", "bagSplitSetGearBySet", "bagShowProtectIcon", "bagSortToBottom", "bagCatTitleSize",
})
ns.BANK_ONLY_KEYS = KeySet({
    "bankCategorySidebar", "bankHideTabsInSidebar", "bankHideEmptyWhenNested",
    "bagOfflineBank",
})

-- Older profiles keep the bank's own copy of these: while one is saved it rules the bank until the migration drops it.
local LEGACY_BANK_KEYS = {
    bagNestByExpansion = "bankNestByExpansion",
    bagHoldLayout = "bankHoldLayout",
    bagSetSectionsSeparate = "bankSetSectionsSeparate",
}
local function LegacyBankGet(p, key)
    if key == "bagDisplayMode" and (p.bankListView ~= nil or p.bankCompactView ~= nil) then
        return ns.BankDisplayMode(p)
    end
    local twin = LEGACY_BANK_KEYS[key]
    if twin and p[twin] ~= nil then return p[twin] end
    return p[key]
end

function ns.IsBankSynced(section)
    local ss = BP().bankSyncSections
    return not ss or ss[section] ~= false
end

local function Override(p, key)
    local section = SYNC_KEY_SECTION[key]
    if section and p.bankSyncSections and p.bankSyncSections[section] == false then
        return section, p.bankOverrides and p.bankOverrides[key]
    end
end

function ns.BankGet(key)
    local p = BP()
    local _, v = Override(p, key)
    if v ~= nil then return v end
    return LegacyBankGet(p, key)
end

function ns.BankSet(key, v)
    local p = BP()
    if Override(p, key) then
        local o = p.bankOverrides
        if not o then
            o = {}
            p.bankOverrides = o
        end
        o[key] = v
    else
        p[key] = v
    end
end

-- A synced bank still reads a saved legacy bank key, so the Bank page writes that key while it is there.
function ns.BankPageSet(key, v)
    local p = BP()
    if not Override(p, key) then
        if key == "bagDisplayMode" and (p.bankListView ~= nil or p.bankCompactView ~= nil) then
            p.bankListView = v == "list"
            p.bankCompactView = v == "compact"
            return
        end
        local twin = LEGACY_BANK_KEYS[key]
        if twin and p[twin] ~= nil then
            p[twin] = v
            return
        end
    end
    ns.BankSet(key, v)
end

function ns.BankDefaultViewAll()
    local v = BP().bankDefaultView
    if v == "all" or v == "one" then return true end -- legacy until migration: "one" opens All Items
    if v == "tabs" then return false end
end

function ns.BankDefaultViewGet()
    return ns.BankDefaultsToAll() and "all" or "tabs"
end

function ns.BankDefaultViewSet(v)
    BP().bankDefaultView = v
end

function ns.SetBankSynced(section, on)
    local p = BP()
    if not on then
        if not p.bankSyncSections then p.bankSyncSections = {} end
        p.bankSyncSections[section] = false
        return
    end
    if p.bankSyncSections then p.bankSyncSections[section] = nil end
    local o = p.bankOverrides
    if not o then return end
    for _, key in ipairs(SECTION_KEYS[section] or {}) do o[key] = nil end
end

function ns.BankOverridesInSection(section)
    local o = BP().bankOverrides
    if not o then return false end
    for key, v in pairs(o) do
        if v ~= nil and SYNC_KEY_SECTION[key] == section then return true end
    end
    return false
end

-- Category visibility, by default name in bagCategoryState: nil shows in both windows.
local SHOW_IN = {
    both = { bags = true, bank = true }, bags = { bags = true }, bank = { bank = true }, none = {},
}

local function CatName(cat)
    if type(cat) == "table" then return cat._defaultName end
    return cat
end

function ns.CategoryShow(cat)
    local name = CatName(cat)
    if not name then return "both" end
    local p = BP()
    local entry = p.bagCategoryState and p.bagCategoryState[name]
    local show = entry and entry.show
    if SHOW_IN[show] then return show end
    local dc = p.bagDisabledCategories -- legacy until migration
    if type(dc) == "table" and dc[name] then return "none" end
    return "both"
end

function ns.CategoryShownIn(cat, winKey)
    return SHOW_IN[ns.CategoryShow(cat)][winKey] == true
end

function ns.SetCategoryShow(cat, value)
    local name = CatName(cat)
    if not name or not SHOW_IN[value] then return end
    local p = BP()
    local state = p.bagCategoryState
    local entry = state and state[name]
    if value == "both" then
        if entry then
            entry.show = nil
            if next(entry) == nil then state[name] = nil end
        end
    else
        if not state then
            state = {}
            p.bagCategoryState = state
        end
        if not entry then
            entry = {}
            state[name] = entry
        end
        entry.show = value
    end
    local dc = p.bagDisabledCategories
    if type(dc) == "table" then dc[name] = nil end
end

-- Visible Categories: cat's value with it ticked or unticked in one window; the other window keeps its own
local function CategoryShowWith(cat, winKey, on)
    local s = SHOW_IN[ns.CategoryShow(cat)]
    local bags, bank = s.bags == true, s.bank == true
    if winKey == "bank" then bank = on and true or false else bags = on and true or false end
    return bags and (bank and "both" or "bags") or (bank and "bank" or "none")
end

function ns.SetCategoryShownIn(cat, winKey, on)
    ns.SetCategoryShow(cat, CategoryShowWith(cat, winKey, on))
end
