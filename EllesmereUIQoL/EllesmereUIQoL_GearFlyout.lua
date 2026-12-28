if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  Equipment Flyout item levels -- Blizzard's gear flyout (hover a character-
--  sheet slot -> popup of same-slot bag/equipped items) only shows icons; when
--  enabled, overlays each button with the item's level, colored by quality. Hooks
--  EquipmentFlyout_UpdateItems (after every flyout shape is populated) and reads EllesmereUIDB
--  live, so the toggle applies to the next flyout with no reload. Toggle: EllesmereUIDB.flyoutItemLevels (Quality of Life -> UI).
--  EllesmereUIDB.flyoutItemStats adds the stat letters (EllesmereUI.GetItemStatLetters)
--  centred along the bottom edge; flyoutItemStatsTertiary == true adds Leech/Avoidance/Speed.
-------------------------------------------------------------------------------
do
    local function FlyoutEnabled()
        return EllesmereUIDB and EllesmereUIDB.flyoutItemLevels
    end

    -- Item level + quality + link from a decoded bag/slot pair. Prefers the ItemLocation API (exact, no caching); falls back to the item link.
    local function LevelFromSlot(isBags, bag, slot)
        if isBags then
            if ItemLocation then
                local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
                if loc and loc:IsValid() and C_Item.DoesItemExist(loc) then
                    return C_Item.GetCurrentItemLevel(loc), C_Item.GetItemQuality(loc), C_Item.GetItemLink(loc)
                end
            end
            local link = C_Container and C_Container.GetContainerItemLink(bag, slot)
            if link then
                return C_Item.GetDetailedItemLevelInfo(link), select(3, C_Item.GetItemInfo(link)), link
            end
            return
        end
        -- Equipped inventory slot.
        if ItemLocation then
            local loc = ItemLocation:CreateFromEquipmentSlot(slot)
            if loc and loc:IsValid() and C_Item.DoesItemExist(loc) then
                return C_Item.GetCurrentItemLevel(loc), C_Item.GetItemQuality(loc), C_Item.GetItemLink(loc)
            end
        end
        local link = GetInventoryItemLink("player", slot)
        if link then
            local quality = GetInventoryItemQuality and GetInventoryItemQuality("player", slot)
            return C_Item.GetDetailedItemLevelInfo(link), quality or select(3, C_Item.GetItemInfo(link)), link
        end
    end

    -- Item level + quality + link for a flyout button. Handles all three flyout
    -- shapes: modern buttons storing an ItemLocation object; retail packed location
    -- via EquipmentManager_GetLocationData; older clients via EquipmentManager_UnpackLocation.
    local function ButtonItemInfo(button, useItemLocation)
        if useItemLocation and button.GetItemLocation then
            local ok, loc = pcall(button.GetItemLocation, button)
            if ok and loc and loc.IsValid and loc:IsValid() and C_Item.DoesItemExist(loc) then
                return C_Item.GetCurrentItemLevel(loc), C_Item.GetItemQuality(loc), C_Item.GetItemLink(loc)
            end
        end

        local location = button.location
        if not location or type(location) ~= "number" then return end
        if EQUIPMENTFLYOUT_FIRST_SPECIAL_LOCATION
            and location >= EQUIPMENTFLYOUT_FIRST_SPECIAL_LOCATION then
            return
        end

        if EquipmentManager_GetLocationData then
            local ld = EquipmentManager_GetLocationData(location)
            if not ld or ld.slot == nil then return end
            return LevelFromSlot(ld.isBags, ld.bag, ld.slot)
        elseif EquipmentManager_UnpackLocation then
            local _, _, bags, voidStorage, slot, bag = EquipmentManager_UnpackLocation(location)
            if voidStorage then return end
            return LevelFromSlot(bags, bag, slot)
        end
    end

    -- Item-level FontStrings live in an external weak-keyed table, NOT on the
    -- button: flyout buttons are Blizzard-owned (secure item-equipping path), so a
    -- custom key would taint execution. Creating the FontString as a child is fine; only the reference stays off the frame table.
    local _flyoutFS = setmetatable({}, { __mode = "k" })  -- [button] = fontstring

    -- Lazily attach (and return) the item-level FontString for a flyout button.
    local function EnsureText(button)
        local fs = _flyoutFS[button]
        if not fs then
            local font = EllesmereUI._font
                or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
            local flag = EllesmereUI.SlugFlag("OUTLINE, SLUG")
            fs = button:CreateFontString(nil, "OVERLAY", nil, 7)
            fs:SetFont(font, 12, flag)
            fs:SetPoint("TOP", button, "TOP", 0, -2)
            fs:SetJustifyH("CENTER")
            _flyoutFS[button] = fs
        end
        return fs
    end

    -- Stat letters ("MH", tertiaries smaller behind them: "L") centred along
    -- the button's bottom edge, kept off the button like the item level above.
    local _flyoutStatFS = setmetatable({}, { __mode = "k" })  -- [button] = fontstring
    local _flyoutTerFS  = setmetatable({}, { __mode = "k" })  -- [button] = fontstring

    local function EnsureStatText(button)
        local fs = _flyoutStatFS[button]
        if not fs then
            local font = EllesmereUI._font
                or "Interface\\AddOns\\EllesmereUI\\media\\fonts\\EUI Highway.ttf"
            local flag = EllesmereUI.SlugFlag("OUTLINE, SLUG")
            fs = button:CreateFontString(nil, "OVERLAY", nil, 7)
            fs:SetFont(font, 11, flag)
            fs:SetTextColor(1, 1, 1, 1)
            local ter = button:CreateFontString(nil, "OVERLAY", nil, 7)
            ter:SetFont(font, 8, flag)
            ter:SetPoint("BOTTOMLEFT", fs, "BOTTOMRIGHT", 1, 0)
            ter:SetTextColor(0.94, 0.66, 0.94, 1)
            _flyoutStatFS[button] = fs
            _flyoutTerFS[button] = ter
        end
        return fs, _flyoutTerFS[button]
    end

    -- Built for a button the first time its item has letters to show. True
    -- while the item's data is still on the way (paint again).
    local function PaintStats(button, link, withTertiary)
        local fs, ter = _flyoutStatFS[button], _flyoutTerFS[button]
        if link and not fs then
            local sec, tert, pending = EllesmereUI.GetItemStatLetters(link)
            if sec == "" and (tert == "" or not withTertiary) then return pending end
            fs, ter = EnsureStatText(button)
        end
        if fs then return EllesmereUI.PaintStatLetters(fs, ter, link, withTertiary, button) end
    end

    -- The item link at a flyout button, read with no tables built: the
    -- button's ItemLocation, else its numeric location decoded with the bit
    -- layout EquipmentManager_GetLocationData uses. Nil for an empty or special
    -- location.
    local band, rshift, lshift = bit.band, bit.rshift, bit.lshift
    local function ButtonLink(button, useItemLocation)
        if useItemLocation and button.GetItemLocation then
            local ok, loc = pcall(button.GetItemLocation, button)
            if ok and loc and loc.IsValid and loc:IsValid() and C_Item.DoesItemExist(loc) then
                return C_Item.GetItemLink(loc)
            end
        end
        local location = button.location
        if type(location) ~= "number" or location < 0 then return end
        if EQUIPMENTFLYOUT_FIRST_SPECIAL_LOCATION
            and location >= EQUIPMENTFLYOUT_FIRST_SPECIAL_LOCATION then
            return
        end
        local slot = location
        local isBank = band(location, ITEM_INVENTORY_LOCATION_BANK) ~= 0
        if band(location, ITEM_INVENTORY_LOCATION_PLAYER) ~= 0 then
            slot = slot - ITEM_INVENTORY_LOCATION_PLAYER
        elseif isBank then
            slot = slot - ITEM_INVENTORY_LOCATION_BANK
        end
        if band(location, ITEM_INVENTORY_LOCATION_BAGS) ~= 0 then
            slot = slot - ITEM_INVENTORY_LOCATION_BAGS
            local bag = rshift(slot, ITEM_INVENTORY_BAG_BIT_OFFSET)
            slot = slot - lshift(bag, ITEM_INVENTORY_BAG_BIT_OFFSET)
            if isBank then bag = bag + ITEM_INVENTORY_BANK_BAG_OFFSET end
            return C_Container.GetContainerItemLink(bag, slot)
        end
        return GetInventoryItemLink("player", slot)
    end

    -- What each button shows (weak-keyed, off the button like its texts): the
    -- link and the settings it was painted for. Blizzard runs the whole flyout
    -- again every frame while a slot's flyout is pinned open, so a button whose
    -- item and settings are unchanged keeps its paint; a paint still waiting on
    -- item data is redone.
    local _flyoutPaint = setmetatable({}, { __mode = "k" })  -- [button] = state

    local function PaintButton(button, useItemLocation)
        local showIlvl = FlyoutEnabled() and true or false
        -- Stat letters are retail-only (their rows are not built on WoW Forever).
        local showStats = not EllesmereUI.IS_FOREVER and EllesmereUIDB
            and EllesmereUIDB.flyoutItemStats and true or false
        local withTertiary = EllesmereUIDB and EllesmereUIDB.flyoutItemStatsTertiary == true or false
        local link
        if (showIlvl or showStats) and button:IsShown() then
            link = ButtonLink(button, useItemLocation)
        end
        local m = _flyoutPaint[button]
        if m and not m.pending and m.link == link and m.ilvl == showIlvl
            and m.stats == showStats and m.ter == withTertiary then
            return
        end
        if not m then m = {}; _flyoutPaint[button] = m end
        m.link, m.ilvl, m.stats, m.ter, m.pending = link, showIlvl, showStats, withTertiary, false

        local fs = _flyoutFS[button]
        if not link then
            if fs then fs:SetText("") end
            PaintStats(button, nil, withTertiary)
            return
        end

        local ilvl, quality = ButtonItemInfo(button, useItemLocation)
        m.pending = PaintStats(button, showStats and link or nil, withTertiary) and true or false
        if not showIlvl then
            if fs then fs:SetText("") end
            return
        end
        fs = EnsureText(button)
        if ilvl and ilvl > 0 then
            fs:SetText(ilvl)
            -- Match the character sheet: custom color > upgrade/crafted track > rarity.
            local c
            if EllesmereUI.GetItemLevelColor then
                c = EllesmereUI.GetItemLevelColor(link, quality)
            elseif quality and ITEM_QUALITY_COLORS then
                c = ITEM_QUALITY_COLORS[quality]
            end
            if c then
                fs:SetTextColor(c.r, c.g, c.b, 1)
            else
                fs:SetTextColor(1, 1, 1, 1)
            end
        else
            fs:SetText("")
            -- No level yet while the item's data is still on the way.
            if not C_Item.GetItemInfo(link) then m.pending = true end
        end
    end

    local function RefreshFlyoutItemLevels()
        local flyout = EquipmentFlyoutFrame
        if not flyout or not flyout.buttons then return end
        local source = flyout.button
        local parent = source and source:GetParent()
        local settings = parent and parent.flyoutSettings
        local useItemLocation = settings and settings.useItemLocation == true
        for _, button in ipairs(flyout.buttons) do
            PaintButton(button, useItemLocation)
        end
    end

    local function InstallHook()
        if not EquipmentFlyout_UpdateItems then return end
        -- Item-upgrade flyouts use ItemLocation objects and bypass
        -- EquipmentFlyout_DisplayButton entirely. They also leave that ItemLocation
        -- on pooled buttons when an ordinary numeric-location flyout reuses them.
        -- Refresh after the shared update and follow the active flyout's mode, so
        -- both paths repaint instead of inheriting the other's item or overlay.
        hooksecurefunc("EquipmentFlyout_UpdateItems", RefreshFlyoutItemLevels)
    end

    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        InstallHook()
    end)
end

-- The options rows of the flyout (EUI_BlizzardSkin_Options.lua) ask for this.
EllesmereUI._gearFlyout = true
