if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
-------------------------------------------------------------------------------
--  EllesmereUIForeverEssentials_QuestRewards.lua  (WoW Forever only)
--  Most Valuable Reward: marks the quest reward choice with the highest
--  total vendor value, including quantity, in the quest window, log and map.
-------------------------------------------------------------------------------
local _, module = ...

local F = module.Feature("questRewards", {})

local function GetMode()
    local mode = F.Get("mode")
    if mode == "none" or mode == "text" or mode == "icon" then return mode end
    return F.Enabled() and "icon" or "none"
end

-- The minimap's banker icon: a money bag drawn on transparency.
local PURSE = "Interface\\Minimap\\Tracking\\Banker"

local hooked, waiter, Update
local activeBadge, accentRegistered
local badges = setmetatable({}, { __mode = "k" })

-- A choice button's item and count: its link, or its item ID while the client
-- has no link for it yet (not cached), so it still counts as missing.
local function ChoiceItem(button)
    local i = button:GetID()
    if QuestInfoFrame.questLog then
        local _, _, count, _, _, itemID = GetQuestLogChoiceInfo(i)
        return GetQuestLogItemLink("choice", i) or itemID, count or 1
    end
    local _, _, count, _, _, itemID = GetQuestItemInfo("choice", i)
    return GetQuestItemLink("choice", i) or itemID, count or 1
end

local function PaintRewardBadge(holder)
    local accent = EllesmereUI.ELLESMERE_GREEN
    holder.label:SetTextColor(accent.r, accent.g, accent.b, 0.93)
    holder.tint:SetColorTexture(accent.r, accent.g, accent.b, 0.15)
    holder.strip:SetColorTexture(accent.r, accent.g, accent.b, 0.85)
end

local function RewardBadge(button, mode)
    local holder = badges[button]
    if not holder then
        holder = CreateFrame("Frame", nil, button)
        holder.euiQuestRewardBadge = true
        holder.art = holder:CreateTexture(nil, "BACKGROUND")
        holder.art:SetAllPoints(holder)
        badges[button] = holder
    end

    if holder.mode == mode then return holder end
    holder.mode = mode

    holder:ClearAllPoints()
    if mode == "text" then
        local label = holder.label
        if not label then
            label = holder:CreateFontString(nil, "OVERLAY")
            EllesmereUI.ApplyModuleFontFamily(label, nil, 9, "blizzardSkin")
            label:SetText(EllesmereUI.L("Best Value"))
            label:SetPoint("CENTER", holder, "CENTER")
            holder.label = label

            holder.tint = holder:CreateTexture(nil, "BACKGROUND", nil, 1)
            holder.tint:SetAllPoints(holder)
            holder.strip = holder:CreateTexture(nil, "OVERLAY")
            holder.strip:SetPoint("TOPLEFT", button, "TOPLEFT")
            holder.strip:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT")
            holder.strip:SetWidth(2)
            if not accentRegistered then
                accentRegistered = true
                EllesmereUI.RegAccent({ type = "callback", fn = function()
                    if activeBadge and activeBadge.mode == "text" then PaintRewardBadge(activeBadge) end
                end })
            end
        end
        holder:SetFrameLevel(button:GetFrameLevel() + 7)
        holder:SetSize(math.ceil(label:GetStringWidth()) + 8, 11)
        holder:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", -6, 5)
        holder.art:SetColorTexture(0, 0, 0, 0.5)
        label:Show()
        holder.tint:Show()
        holder.strip:Show()
    else
        holder:SetFrameLevel(button:GetFrameLevel() + 2)
        holder:SetSize(15, 15)
        holder:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -3, 3)
        holder.art:SetTexture(PURSE)
        if holder.label then
            holder.label:Hide()
            holder.tint:Hide()
            holder.strip:Hide()
        end
    end
    return holder
end

local function SetActiveBadge(holder)
    if activeBadge == holder then return end
    if activeBadge then activeBadge:Hide() end
    activeBadge = holder
    if holder then holder:Show() end
end

local function WaitForItems()
    if not waiter then
        waiter = CreateFrame("Frame")
        waiter:SetScript("OnEvent", function(self)
            self:UnregisterAllEvents()
            if QuestInfoFrame.rewardsFrame and QuestInfoFrame.rewardsFrame:IsVisible() then
                Update()
            end
        end)
    end
    waiter:RegisterEvent("GET_ITEM_INFO_RECEIVED")
end

function Update()
    local mode = GetMode()
    if mode == "none" then return end
    local rewards = QuestInfoFrame.rewardsFrame
    if not (rewards and rewards:IsShown() and rewards.RewardButtons) then
        SetActiveBadge(nil)
        return
    end
    local best, bestValue, missing = nil, 0, false
    for _, button in ipairs(rewards.RewardButtons) do
        if button:IsShown() and button.type == "choice" and button.objectType == "item" then
            local item, count = ChoiceItem(button)
            if item then
                local sellPrice = select(11, C_Item.GetItemInfo(item))
                if not sellPrice then
                    missing = true
                elseif sellPrice * count > bestValue then
                    best, bestValue = button, sellPrice * count
                end
            end
        end
    end
    if missing then WaitForItems() end
    local holder = best and RewardBadge(best, mode)
    if holder and mode == "text" then PaintRewardBadge(holder) end
    SetActiveBadge(holder)
end

local function Apply()
    if GetMode() == "none" then
        if waiter then waiter:UnregisterAllEvents() end
        SetActiveBadge(nil)
        return
    end
    if not hooked then
        hooked = true
        -- Templates capture the original ShowRewards. The item-update event calls it directly.
        hooksecurefunc("QuestInfo_Display", Update)
        hooksecurefunc("QuestInfo_ShowRewards", Update)
    end
    local rewards = QuestInfoFrame and QuestInfoFrame.rewardsFrame
    if rewards and rewards:IsVisible() then Update() end
end

-- Options-page entry points.
EllesmereUI._QuestRewards = {
    GetMode = GetMode,
    Cfg = F.Cfg,
    Apply = Apply,
}

F.Start(Apply)
