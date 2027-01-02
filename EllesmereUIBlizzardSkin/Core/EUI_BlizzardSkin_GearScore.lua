if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- The common gear score formula for WoW Forever: item level, quality and slot only.
if EllesmereUI.IS_FOREVER ~= true then return end
local _, ns = ...

local IsSecret = EllesmereUI.IsSecret
local floor, max = math.floor, math.max
local MAINHAND, OFFHAND, RANGED = 16, 17, 18
local SCALE = 1.8618
local LEGENDARY = 1.3
local HUNTER_MELEE, HUNTER_RANGED = 0.3164, 5.3224

local SLOT_WEIGHT = {
    INVTYPE_HEAD = 1, INVTYPE_CHEST = 1, INVTYPE_ROBE = 1, INVTYPE_LEGS = 1,
    INVTYPE_SHOULDER = 0.75, INVTYPE_WAIST = 0.75, INVTYPE_FEET = 0.75, INVTYPE_HAND = 0.75,
    INVTYPE_NECK = 0.5625, INVTYPE_WRIST = 0.5625, INVTYPE_FINGER = 0.5625,
    INVTYPE_CLOAK = 0.5625, INVTYPE_TRINKET = 0.5625,
    INVTYPE_2HWEAPON = 2, INVTYPE_WEAPON = 1, INVTYPE_WEAPONMAINHAND = 1, INVTYPE_WEAPONOFFHAND = 1,
    INVTYPE_SHIELD = 1, INVTYPE_HOLDABLE = 1,
    INVTYPE_RANGED = 0.3164, INVTYPE_RANGEDRIGHT = 0.3164, INVTYPE_THROWN = 0.3164, INVTYPE_RELIC = 0.3164,
}

-- The epic row is the below-item-level-100 one; the 26 / 1.2 one scores epics under rares there.
local CURVE = {
    [2] = { base = 8, step = 2 },
    [3] = { base = 0.75, step = 1.8 },
    [4] = { base = 0.25, step = 1.6275 },
}

local function ItemScore(quality, level, equipLoc)
    local boost = 1
    if quality == 5 then quality, boost = 4, LEGENDARY end
    local curve, weight = CURVE[quality], SLOT_WEIGHT[equipLoc]
    if not (curve and weight) then return 0 end
    return max(0, floor((level - curve.base) / curve.step * weight * SCALE * boost))
end

-- Nil with nothing equipped; nil and true while an equipped item cannot be read yet.
function ns.GearScore(unit)
    local _, class = UnitClass(unit)
    if IsSecret(class) then return nil end
    local scores, locs = {}, {}
    local complete = true
    for slot = 1, RANGED do
        if slot ~= 4 then
            local link, id = GetInventoryItemLink(unit, slot), GetInventoryItemID(unit, slot)
            if IsSecret(link) or IsSecret(id) then return nil end
            if link then
                local _, _, quality, level, _, _, _, _, equipLoc = C_Item.GetItemInfo(link)
                if quality and level then
                    level = C_Item.GetDetailedItemLevelInfo(link) or level
                    scores[slot], locs[slot] = ItemScore(quality, level, equipLoc), equipLoc
                else
                    complete = false
                end
            elseif id then
                complete = false
            end
        end
    end
    if not complete then return nil, true end
    if not next(scores) then return nil end

    if scores[MAINHAND] and scores[OFFHAND] then
        for slot = MAINHAND, OFFHAND do
            if locs[slot] == "INVTYPE_2HWEAPON" then scores[slot] = scores[slot] * 0.5 end
        end
    end
    if class == "HUNTER" and scores[RANGED] then
        scores[RANGED] = scores[RANGED] * HUNTER_RANGED
        for slot = MAINHAND, OFFHAND do
            if scores[slot] then scores[slot] = scores[slot] * HUNTER_MELEE end
        end
    end
    local total = 0
    for _, score in pairs(scores) do total = total + score end
    return floor(total)
end

-- "line", "brackets", "replace", or nil while off.
function ns.CharSheetGearScoreMode()
    return EllesmereUIDB and EllesmereUIDB.charSheetGearScore or nil
end

-- The character sheet's big line and the small one under it; either can be nil.
-- The score names itself wherever it does not stand in the item level's place.
function ns.GearScoreSheetTexts(level, score, mode)
    local levelText = level and ("%.2f"):format(level)
    if not (score and mode) then return levelText end
    if mode == "replace" and level then return tostring(score) end
    if mode == "brackets" and level then return levelText .. " (" .. score .. ")" end
    local named = EllesmereUI.L("Gear Score:") .. " " .. score
    if not level then return named end
    return levelText, named
end
