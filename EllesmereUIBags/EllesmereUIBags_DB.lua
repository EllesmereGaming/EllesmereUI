if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EllesmereUIBags_DB.lua
--  Bags profile database + login-time seeding. Lives in the resident module
--  (first in the TOC, the options file's old slot) so the DB exists from login
--  regardless of the LoadOnDemand options surface. NewDB stays at Bags
--  file-execution time: the suite-safe window (after the parent's SVs) and, in
--  standalone builds, the pre-SV window the Lite re-root queue handles.
-------------------------------------------------------------------------------
local BAGS_DEFAULTS = {
    profile = {
        bagScale              = 1,
        bagItemIconZoom       = 0.08,
        bagSlotSize           = 34,      -- item slot size, bags and bank
        bagSlotSpacing        = 4,       -- gap between slots
        bagColumns            = 12,
        bagAutoSize           = false,
        bagHoldLayout         = false,
        bagAnchorCorner       = true,    -- Anchor to Nearest Corner (the Window Scale cog), bags and bank
        bagCatTitleSize       = 11,
        bagCountFontSize      = 11,
        bagSlotCountFormat    = "used_total",
        bagSlotCountInFooter  = false,
        itemlevelFontSize     = 12,
        showItemlevelInBags   = true,
        bagShowTrackRank      = false,
        itemlevelUseCustomColor = false,
        bagHideEmptyCategories = true,
        bagCategorizeReagents = false,
        bagSplitSetGearBySet  = false,
        bagSetSectionsSeparate = false,  -- bags: each set its own section
        bankSetSectionsSeparate = true,  -- legacy bank twin of bagSetSectionsSeparate; a new profile saves false
        bagShowSetGearName    = false,
        bagSetNameFontSize    = 9,
        bagMergeDuplicates    = true,    -- every display
        bagSidebarCollapsed   = false,
        bagHideSidebarIconsCollapsed = false, -- on: collapsed = no icon strip, the expand arrow sits by the title
        bankSidebarCollapsed  = false,
        bagShowPinnedItems    = true,
        -- Profiles saved before these defaults carry their own value of
        -- bagShowRecentItems, bagHidePinnedInCategories and bagDefaultBagType
        -- (EllesmereUI_Migration.lua: bags_hide_pinned_existing_off_v1, and on
        -- WoW Forever bags_forever_defaults_existing_v1).
        bagShowRecentItems    = EllesmereUI.IS_FOREVER ~= true,   -- off on WoW Forever
        bagPinnedInOneBag     = true,
        bagHidePinnedInCategories = true,
        bagDimPinnedInOneBag  = false,   -- Dim Items in All Bags / All Bank Tabs (the Pinned Items cog)
        bagRecentInOneBag     = false,
        bagShowRecentClear    = false,
        bagRecentNewOnly      = false,   -- Recent Items: only items not carried before (gear, mail, trade always)
        bagRecentShowGained   = false,   -- Recent Items: one entry per stackable with the amount picked up
        -- Top Bar Icons: the header's Show Bags, Junk Marker, Quick Actions, Sort and Keyring icons
        bagShowBagsIcon       = true,
        bagShowBankIcon       = true,
        bagShowJunkIcon       = true,    -- the Junk Marker: header coin, Junk category, Sell Junk at merchants
        bagShowQuickIcon      = false,   -- Quick Actions: dim all but items a spell works on; click or Alt-click casts it
        bagShowProtectIcon    = false,   -- Protected Items, the whole feature; click (in its mode) or Ctrl-right-click protects an item
        bagShowSortIcon       = true,
        bagShowKeyringIcon    = true,    -- WoW Forever only: opens the keyring above the icon
        bagSortToBottom       = false,
        -- Show Coins: the coins the gold summary shows, "gold" | "silver" (gold and silver) |
        -- "copper" (all three); Gold and Silver on WoW Forever
        bagGoldCoins          = (EllesmereUI.IS_FOREVER == true) and "silver" or "gold",
        -- "all" | "multibag"; All Bags on WoW Forever
        bagDefaultBagType     = (EllesmereUI.IS_FOREVER == true) and "multibag" or "all",
        bagNestByExpansion    = false,
        bankNestByExpansion   = false,
        bankCategorySidebar   = false,
        bankHideTabsInSidebar = false,
        bankHideEmptyWhenNested = false,
        bankHoldLayout        = false,
        bankListView          = false,  -- reload to apply
        bankCompactView       = false,  -- reload to apply; bankListView wins when both are set
        bagArmoryGroupBySlot  = false,
        bagCompactArmorySlotGroups = false,
        bagHideAddCategory    = false,
        bagBgOpacity          = 100,     -- background opacity for bags and bank (bagBgColor / bagSlotBgColor: nil = default)
        bagWindowLocked       = false,   -- footer lock icon: no resizing or moving
        bankWindowLocked      = false,
        bagOpenWithCharacter  = false,
        -- bagFrameStrata has no default: unset reads the retired
        -- bagAllowWindowsOverBags (ns.BagFrameStrata)
        bagStackSplitter      = false,
        bagDesaturateJunkItems = false,  -- Junk Item Visuals: grey items and Junk Marker junk, every display
        bagShowJunkCoin       = false,   -- Junk Item Visuals: the coin badge on junk (Grid and Compact)
        bagReagentBadge       = "none",  -- Reagent Bag Icon: badge style key on reagent bag items (Grid, Compact and List), see BAG_REAGENT_BADGES
        bagReagentBadgeSize   = 12,      -- Reagent Bag Icon cog: the badge size (8..24; List view draws it at 10/12)
        bagQualityBorder      = true,    -- Quality Item Border, every display
        bagDisplayBindType    = false,
        bagBindTypeFontSize   = 11,
        bagDisplayMode        = "grid",  -- "grid" | "list" | "compact" (reload to apply)
        bagListRoundIcons     = false,
        bagListSplitArmor     = false,
        bagListSplitWeapons   = false,
        bagListSplitProfessions = false,
        bagListGapL           = 15,
        bagListGapR           = 23,
        bagListFontSize       = 11,
        bagListRowHeight      = 24,
        bagListHideStripes    = false,
        bagListSectionValue   = false,
        bankSyncSections      = {},      -- { [section] = false }: that section is unsynced for the bank; nil = follows the bags
        bankOverrides         = {},      -- the bank's own values, keyed by bag key, for its unsynced sections
    },
}
-- No bag settings saved in the active profile yet (unknown before SavedVariables load)
local function ProfileUnsaved()
    local root = EllesmereUIDB
    local prof = root and root.profiles and root.profiles[root.activeProfile or "Default"]
    local t = prof and prof.addons and prof.addons.EllesmereUIBags
    return t == nil or next(t) == nil
end
local freshProfile = EllesmereUI.Lite.IsDBReady() and ProfileUnsaved()
local db = EllesmereUI.Lite.NewDB("EllesmereUIBagsDB", BAGS_DEFAULTS)
EllesmereUI._bagsDB = db

-- legacy until migration: values a new profile starts with where an older profile keeps a default
function EllesmereUI._BagsSeedNewProfile(p)
    if p.bagHideEmptyInSidebar == nil then p.bagHideEmptyInSidebar = false end
    p.bankSetSectionsSeparate = false
end

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self)
    self:UnregisterEvent("PLAYER_LOGIN")

    if not EllesmereUIDB then EllesmereUIDB = {} end
    local p = db.profile

    -- The bank grouping dropdowns were replaced by two toggles. Convert the
    -- short-lived string keys once, then drop them.
    if p.bankGroupBy ~= nil then
        if p.bankGroupBy == "expansion" then p.bankNestByExpansion = true end
        p.bankGroupBy = nil
        p.bankSubGroupBy = nil
    end

    if freshProfile and EllesmereUIDB.bagDefaultGroupsSeeded == nil then
        EllesmereUI._BagsSeedNewProfile(p)
    end

    -- Housing and Quest Items start hidden; seeded after the groups, which only seed an empty state
    local seedHidden = EllesmereUIDB.bagDisabledCategoriesSeeded == nil
    EllesmereUIDB.bagDisabledCategoriesSeeded = true

    -- Default category groups and order
    if not EllesmereUIDB.bagDefaultGroupsSeeded then
        EllesmereUIDB.bagDefaultGroupsSeeded = true
        -- Only seed if user has no existing customization
        if not p.bagCategoryState and not p.bagCategoryOrder then
            p.bagCategoryState = {
                ["Weapons / Trinkets"] = { groupName = "The Armory", groupNameCustom = true },
                ["Armor"]              = { groupName = "The Armory", groupNameCustom = true },
                ["Item Set Gear"]      = { groupName = "The Armory", groupNameCustom = true },
                ["Consumables"]        = { groupName = "Adventure Prep", groupNameCustom = true },
                ["Gear Enhancements"]  = { groupName = "Adventure Prep", groupNameCustom = true },
            }
            p.bagCategoryOrder = {
                "Pinned Items",
                "Recent Items",
                "Weapons / Trinkets",
                "Armor",
                "Item Set Gear",
                "Consumables",
                "Gear Enhancements",
                "Trade Goods",
                "Professions",
                "Reagent Bag",
                "Miscellaneous",
                "Quest Items",
                "Housing",
            }
            -- Re-init categories with the new state
            if _G.EUI_CategoryManager then
                _G.EUI_CategoryManager:InitCategories()
            end
        end
    end
    if seedHidden then
        local state = p.bagCategoryState or {}
        p.bagCategoryState = state
        for _, name in ipairs({ "Housing", "Quest Items" }) do
            state[name] = state[name] or {}
            state[name].show = "none"
        end
    end
    -- Migrate old numeric-keyed disabled categories to name-keyed
    if p.bagDisabledCategories and _G.EUI_CategoryManager then
        local dc = p.bagDisabledCategories
        local cats = _G.EUI_CategoryManager:GetCategories()
        local migrated = {}
        local changed = false
        for k, v in pairs(dc) do
            if type(k) == "number" then
                if cats[k] then migrated[cats[k]._defaultName] = v end
                changed = true
            else
                migrated[k] = v
            end
        end
        if changed then p.bagDisabledCategories = migrated end
    end
end)
