if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- EUI_Bags_Sync.lua: the bank reads a bag setting unless that setting's section is unsynced for the bank.
local ns = select(2, ...)
local pairs, ipairs = pairs, ipairs

-- ns._bagsInternals is built by EllesmereUIBags.lua, which loads after this file.
local function BP() return ns._bagsInternals.BP() end

ns.SYNC_SECTIONS = {
    { key = "layout", label = "Layout" },
    { key = "categories", label = "Categories and Grouping" },
    { key = "grid", label = "Display (Grid / Compact)" },
    { key = "list", label = "Display (List)" },
    { key = "extras", label = "Extras" },
}

local SECTION_KEYS = {
    layout = {
        "bagDisplayMode", "bagScale", "bagSlotSize", "bagSlotSpacing", "bagAutoSize",
        "bagAutoSizeShrink", "bagAutoSizeMaxPct", "bagBgColor", "bagBgGradientColor",
        "bagBgGradientEnabled", "bagBgGradientDir", "bagBgOpacity", "bagSlotBgColor", "bagAnchorCorner",
    },
    categories = {
        "bagShowPinnedItems", "bagPinnedInOneBag", "bagHidePinnedInCategories", "bagDimPinnedInOneBag",
        "bagHideEmptyCategories", "bagHideAddCategory", "bagSetSectionsSeparate",
        "bagCatTitleSize", "bagHideSidebarIconsCollapsed", "bagNestByExpansion", "bagHoldLayout",
    },
    grid = {
        "showItemlevelInBags", "itemlevelUseCustomColor", "itemlevelCustomColor", "itemlevelFontSize",
        "bagShowTrackRank", "bagDisplayBindType", "bagBindTypeFontSize", "bagCountFontSize",
        "bagShowSetGearName", "bagSetNameFontSize",
    },
    list = {
        "bagListGapL", "bagListGapR", "bagListRowHeight", "bagListFontSize", "bagListRoundIcons",
        "bagListSectionValue", "bagListHideStripes", "bagListSplitArmor", "bagListSplitWeapons",
        "bagListSplitProfessions",
    },
    extras = {
        "bagMergeDuplicates", "bagArmoryGroupBySlot", "bagCompactArmorySlotGroups", "bagQualityBorder",
        "bagDesaturateJunkItems", "bagShowJunkCoin", "bagShowBagsIcon", "bagShowBankIcon",
        "bagShowSortIcon", "bagShowKeyringIcon", "bagItemIconZoom", "bagSlotCountFormat", "bagSlotCountInFooter",
    },
}

local SYNC_KEY_SECTION = {}
for section, keys in pairs(SECTION_KEYS) do
    for _, key in ipairs(keys) do SYNC_KEY_SECTION[key] = section end
end

local function KeySet(keys)
    local set = {}
    for _, key in ipairs(keys) do set[key] = true end
    return set
end

ns.BAGS_ONLY_KEYS = KeySet({
    "bagShowRecentItems", "bagRecentInOneBag", "bagShowRecentClear", "bagRecentNewOnly", "bagRecentShowGained",
    "bagCategorizeReagents", "bagReagentBadge", "bagReagentBadgeSize", "bagShowQuickIcon",
    "bagSeparateReagentSlots", "bagSeparateFifthSlot", "bagGoldCoins", "bagStackSplitter",
    "bagOpenWithCharacter", "bagAutoOpenWindows", "bagAutoCloseWindows",
})
ns.SHARED_KEYS = KeySet({ "bagShowJunkIcon", "bagSplitSetGearBySet", "bagShowProtectIcon", "bagSortToBottom" })
ns.BANK_ONLY_KEYS = KeySet({
    "bankGroupByCategory", "bankCategorySidebar", "bankHideTabsInSidebar", "bankHideEmptyWhenNested",
    "bagOfflineBank", "bagOfflineBankType", "bagOfflineBankShowEmpty",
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

-- Default Bank View: All Items is One Bank with the legacy bankGroupByCategory on, until the migration.
function ns.BankDefaultViewOne()
    local v = BP().bankDefaultView
    if v == "all" or v == "one" then return true end
    if v == "tabs" then return false end
end

function ns.BankDefaultViewGet()
    if not ns.BankDefaultsToOne() then return "tabs" end
    return BP().bankGroupByCategory == true and "all" or "one"
end

function ns.BankDefaultViewSet(v)
    local p = BP()
    p.bankDefaultView = v
    if v == "all" then p.bankGroupByCategory = true elseif v == "one" then p.bankGroupByCategory = false end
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
    for key in pairs(SYNC_KEY_SECTION) do
        if SYNC_KEY_SECTION[key] == section then o[key] = nil end
    end
end

function ns.BankOverridesInSection(section)
    local o = BP().bankOverrides
    if not o then return false end
    for key, v in pairs(o) do
        if v ~= nil and SYNC_KEY_SECTION[key] == section then return true end
    end
    return false
end
