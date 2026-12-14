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
        "bagHideEmptyCategories", "bagHideEmptyInSidebar", "bagHideAddCategory", "bagSplitSetGearBySet",
        "bagSetSectionsSeparate", "bagHideSidebarIconsCollapsed", "bagHoldLayout",
        "bagDefaultGroupBy", "bagCategoryGroupBy", "bagGroupGroupBy",
    } },
    { key = "grid", label = "Display (Grid / Compact)", keys = {
        "showItemlevelInBags", "itemlevelUseCustomColor", "itemlevelCustomColor",
        "bagShowTrackRank", "bagDisplayBindType", "bagShowSetGearName",
    } },
    { key = "list", label = "Display (List)", keys = {
        "bagListGapL", "bagListGapR", "bagListRowHeight", "bagListRoundIcons",
        "bagListSectionValue", "bagListHideStripes",
    } },
    { key = "extras", label = "Extras", keys = {
        "bagMergeDuplicates", "bagCompactArmorySlotGroups", "bagQualityBorder",
        "bagDesaturateJunkItems", "bagShowJunkCoin", "bagShowBagsIcon", "bagShowBankIcon",
        "bagShowSortIcon", "bagShowKeyringIcon", "bagItemIconZoom", "bagSlotCountFormat", "bagSlotCountInFooter",
    } },
}

local SECTION_KEYS, SYNC_KEY_SECTION = {}, {}
for _, s in ipairs(ns.SYNC_SECTIONS) do
    SECTION_KEYS[s.key] = s.keys
    for _, key in ipairs(s.keys) do SYNC_KEY_SECTION[key] = s.key end
end

-- Hide Empty Categories' Hide in Sidebar as it applies to win
function ns.HideEmptyInSidebar(win)
    return win:Cfg("bagHideEmptyCategories") ~= false and win:Cfg("bagHideEmptyInSidebar") == true
end

ns.BAGS_ONLY_KEYS = {}
for _, key in ipairs({
    "bagShowRecentItems", "bagRecentInOneBag", "bagShowRecentClear", "bagRecentNewOnly", "bagRecentShowGained",
    "bagReagentBadge", "bagReagentBadgeSize", "bagShowQuickIcon",
    "bagGoldCoins", "bagStackSplitter", "bagHideBagsInSidebar",
    "bagOpenWithCharacter", "bagAutoOpenWindows", "bagAutoCloseWindows",
}) do ns.BAGS_ONLY_KEYS[key] = true end

function ns.IsBankSynced(section)
    local ss = BP().bankSyncSections
    return not ss or ss[section] ~= false
end

-- An unsynced key the bags had no value for; BankGet reads it as nil
local UNSET = "<unset>"

local function Override(p, key)
    local section = SYNC_KEY_SECTION[key]
    if section and p.bankSyncSections and p.bankSyncSections[section] == false then
        return section, p.bankOverrides and p.bankOverrides[key]
    end
end

local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end

-- What a cleared key holds in an unsynced section: its default, else unset
local function ClearedValue(key)
    local db = EllesmereUI._bagsDB
    local d = db and db._profileDefaults
    d = d and d[key]
    if d == nil then return UNSET end
    return Copy(d)
end

function ns.BankGet(key)
    local p = BP()
    local _, v = Override(p, key)
    if v == UNSET then return nil end
    if v ~= nil then return v end
    return p[key]
end

function ns.BankSet(key, v)
    local p = BP()
    if Override(p, key) then
        local o = p.bankOverrides
        if not o then
            o = {}
            p.bankOverrides = o
        end
        if v == nil then v = ClearedValue(key) end
        o[key] = v
    else
        p[key] = v
    end
end

function ns.BankDefaultsToAll()
    return BP().bankDefaultView == "all"
end

function ns.BankDefaultViewGet()
    return ns.BankDefaultsToAll() and "all" or "tabs"
end

function ns.BankDefaultViewSet(v)
    BP().bankDefaultView = v
end

-- An empty map reads the same as none
local function Norm(v)
    if type(v) == "table" and next(v) == nil then return nil end
    return v
end

local function Same(a, b)
    a, b = Norm(a), Norm(b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not Same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

local function SnapshotSection(p, section)
    local o = type(p.bankOverrides) == "table" and p.bankOverrides or {}
    p.bankOverrides = o
    for _, key in ipairs(SECTION_KEYS[section] or {}) do
        if o[key] == nil then
            local v = p[key]
            if v == nil then v = UNSET end
            o[key] = Copy(v)
        end
    end
    if not next(o) then p.bankOverrides = nil end
end

-- Fills what an unsynced section lacks; the migration runs before this file loads and cannot.
function ns.CompleteBankSnapshots(p)
    local ss = p.bankSyncSections
    if type(ss) ~= "table" then return end
    for section in pairs(SECTION_KEYS) do
        if ss[section] == false then SnapshotSection(p, section) end
    end
end

function ns.SetBankSynced(section, on)
    local p = BP()
    if not on then
        if not p.bankSyncSections then p.bankSyncSections = {} end
        p.bankSyncSections[section] = false
        SnapshotSection(p, section)
        return
    end
    if p.bankSyncSections then p.bankSyncSections[section] = nil end
    local o = p.bankOverrides
    if not o then return end
    for _, key in ipairs(SECTION_KEYS[section] or {}) do o[key] = nil end
end

function ns.BankOverridesInSection(section)
    local p = BP()
    local o = p.bankOverrides
    if not o then return false end
    for key, v in pairs(o) do
        if v == UNSET then v = nil end
        if SYNC_KEY_SECTION[key] == section and not Same(v, p[key]) then return true end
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
