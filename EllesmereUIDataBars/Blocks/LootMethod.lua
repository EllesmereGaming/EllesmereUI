if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not EllesmereUI.IS_FOREVER then return end -- retail fixes the loot method by content, nothing to pick
-- Loot Method block (WoW Forever): the group's loot method. Left Click opens
-- the methods and the loot thresholds as a menu for the group leader, the
-- current ones lit, as the game's own menu on the player frame does.

local ADDON_NAME, ns = ...
local L = ns.L
local K = ns.BlockKit
local max, min, floor = math.max, math.min, math.floor

-- In the order of the game's own menu. enum names a field of Enum.LootMethod,
-- text the game's own string for it.
local METHODS = {
    { enum = "Freeforall",      text = "LOOT_FREE_FOR_ALL" },
    { enum = "Roundrobin",      text = "LOOT_ROUND_ROBIN" },
    { enum = "Masterlooter",    text = "MASTER_LOOTER" },
    { enum = "Group",           text = "LOOT_GROUP_LOOT" },
    { enum = "Needbeforegreed", text = "LOOT_NEED_BEFORE_GREED" },
    { enum = "Personal",        text = "DEFAULT" },
}
-- The thresholds the game's menu offers: Uncommon, Rare, Epic.
local THRESHOLDS = { 2, 3, 4 }

local function MethodName(m)
    return _G[m.text] or m.enum
end

local function ThresholdName(quality)
    return _G["ITEM_QUALITY" .. quality .. "_DESC"] or tostring(quality)
end

local function QualityColor(quality)
    if C_Item and C_Item.GetItemQualityColor then
        local r, g, b = C_Item.GetItemQualityColor(quality)
        if r then return r, g, b end
    end
    return 1, 1, 1
end

-- The group's method as its METHODS row, plus the master looter's unit while
-- there is one. Nil outside a group or while the client keeps the method secret.
local function CurrentMethod()
    local PI = C_PartyInfo
    if not (IsInGroup() and PI and PI.GetLootMethod and Enum.LootMethod) then return nil end
    local method, partyID, raidID = PI.GetLootMethod()
    if method == nil or issecretvalue(method) then return nil end
    local row
    for _, m in ipairs(METHODS) do
        if Enum.LootMethod[m.enum] == method then row = m; break end
    end
    if not row then return nil end
    local unit
    if row.enum == "Masterlooter" and not issecretvalue(partyID) and not issecretvalue(raidID) then
        if IsInRaid() then
            unit = raidID and ("raid" .. raidID)
        elseif partyID == 0 then
            unit = "player"
        elseif partyID then
            unit = "party" .. partyID
        end
    end
    return row, unit
end

local function MethodAvailable(m)
    local value = Enum.LootMethod[m.enum]
    if value == nil then return false end
    local PI = C_PartyInfo
    if PI.IsLootMethodAvailable then return PI.IsLootMethodAvailable(value) end
    return m.enum ~= "Personal"
end

local function CurrentThreshold()
    local quality = GetLootThreshold and GetLootThreshold()
    if quality == nil or issecretvalue(quality) then return nil end
    return quality
end

local function PlayerLeads()
    return IsInGroup() and UnitIsGroupLeader("player")
end

-- Master Looter names the leader, as the game's own menu does: its loot
-- entries sit only in the player's own menu. A refusal raises or answers false.
local function SetMethod(m)
    local value = Enum.LootMethod[m.enum]
    if value == nil or not C_PartyInfo.SetLootMethod then return end
    local ok, done
    if m.enum == "Masterlooter" then
        ok, done = pcall(C_PartyInfo.SetLootMethod, value, GetUnitName("player", true))
    else
        ok, done = pcall(C_PartyInfo.SetLootMethod, value)
    end
    if not ok or done == false then
        EllesmereUI.PrintError(EllesmereUI.L("Could not change the loot method."))
    end
end

local function SetThreshold(quality)
    if not (SetLootThreshold and pcall(SetLootThreshold, quality)) then
        EllesmereUI.PrintError(EllesmereUI.L("Could not change the loot threshold."))
    end
end

ns.BlockFactories.lootmethod = function(blockCfg, slot, content, barCtx)
    local inst = { cfg = blockCfg, slot = slot, content = content, ctx = barCtx }
    inst.key = K.InstKey(barCtx, blockCfg)
    function inst:Rebind(b) blockCfg, self.cfg = b, b end
    inst.events = { "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE",
        "PARTY_LEADER_CHANGED", "PARTY_LOOT_METHOD_CHANGED" }

    local mouseOver = false
    local deferKey = "lootmethod:" .. inst.key

    local button = CreateFrame("Button", nil, content)
    button:SetAllPoints()
    button:EnableMouse(true)
    button:RegisterForClicks("AnyUp")

    local icon = button:CreateTexture(nil, "OVERLAY")
    local label = button:CreateFontString(nil, "OVERLAY")
    K.AttachTextOffset(inst, label)

    local function RefreshIfAlive()
        if not inst._dead then inst:Refresh() end
    end

    local function ShowTooltip()
        -- The open menu sits where the tooltip would.
        if EllesmereUI.ContextMenuOwner() == button then return end
        local ar, ag, ab = ns.GetAccent()
        local current, looter = CurrentMethod()
        ns.Tip_Begin(button)
        if not current then
            ns.Tip_AddLine(EllesmereUI.L("Loot Method"), 1, 1, 1)
            ns.Tip_AddLine(" ")
            ns.Tip_AddLine(EllesmereUI.L("You are not in a group."), 0.6, 0.6, 0.6)
            ns.Tip_Show()
            return
        end
        ns.Tip_AddDouble(EllesmereUI.L("Loot Method"), MethodName(current), 1, 1, 1, ar, ag, ab)
        -- The surname follows the game's own "My Surname" choice.
        local who = looter and UnitExists(looter) and EllesmereUI.WithSurname(UnitName(looter))
        if who and not issecretvalue(who) then
            ns.Tip_AddDouble(MethodName(current), who, 1, 1, 1, 1, 1, 1)
        end
        -- The default (personal) method has no threshold.
        local threshold = current.enum ~= "Personal" and CurrentThreshold()
        if threshold then
            ns.Tip_AddDouble(EllesmereUI.L("Loot Threshold"), ThresholdName(threshold), 1, 1, 1, QualityColor(threshold))
        end
        ns.Tip_AddLine(" ")
        if PlayerLeads() then
            ns.Tip_AddDouble(L["LEFT_CLICK"], EllesmereUI.L("Set Loot Method"), 1, 1, 1, ar, ag, ab)
        else
            ns.Tip_AddLine(EllesmereUI.L("Only the group leader can change the loot method."), 0.6, 0.6, 0.6)
        end
        ns.Tip_Show()
    end

    -- The methods the game offers as the suite's menu, the current one lit, and
    -- the thresholds as its submenu. It opens away from the screen edge the bar
    -- sits on.
    local function ToggleMenu()
        -- A click on the open menu's own block closes it, whatever changed since.
        if EllesmereUI.ContextMenuOwner() == button then
            EllesmereUI.CloseContextMenu()
            return
        end
        local current = CurrentMethod()
        if not (current and PlayerLeads()) then return end
        local items = {}
        for _, m in ipairs(METHODS) do
            if m == current or MethodAvailable(m) then
                items[#items + 1] = { text = MethodName(m), noLoc = true, isActive = m == current,
                    onClick = function()
                        local now = CurrentMethod()
                        if m ~= now and PlayerLeads() then SetMethod(m) end
                    end }
            end
        end
        local threshold = current.enum ~= "Personal" and CurrentThreshold()
        if threshold then
            local values = {}
            for i, quality in ipairs(THRESHOLDS) do
                values[i] = { text = ThresholdName(quality), noLoc = true, isActive = quality == threshold,
                    onClick = function()
                        if quality ~= CurrentThreshold() and PlayerLeads() then SetThreshold(quality) end
                    end }
            end
            items[#items + 1] = "---"
            items[#items + 1] = { text = EllesmereUI.L("Loot Threshold"), noLoc = true, children = values }
        end
        ns.Tip_Hide(button)
        EllesmereUI.ShowContextMenu(button, items, K.MenuOpts(barCtx))
    end

    local function Recolor()
        if mouseOver then
            label:SetTextColor(ns.GetAccent())
        else
            label:SetTextColor(K.BlockColorOf(blockCfg))
        end
    end

    -- What the block last drew from the group; an event that changes neither
    -- (roster churn) only redraws an open tooltip.
    local lastMethod, lastGroup

    function inst:Refresh()
        if self._dead then return end
        local s = blockCfg.settings or {}
        local current = CurrentMethod()
        lastMethod, lastGroup = current or false, IsInGroup()
        local collapsed, hid = K.SoloCollapse(self, s, deferKey, RefreshIfAlive, button)
        if hid then mouseOver = false end
        if collapsed then return end

        local text = current and MethodName(current) or EllesmereUI.L("No Group")
        local fontSize = max(9, floor(K.CONTENT_BASE * 0.4333 + 0.5))
        local barH = barCtx.GetThickness()

        ns.SetFont(label, fontSize, barCtx.cfg)
        Recolor()
        K.SetBlockIcon(icon, blockCfg)
        icon:SetVertexColor(K.IconColorOf(blockCfg))
        -- +4: matches the bag icon of the gold and bags blocks.
        local iconSz = s.showIcon ~= false and fontSize + 4 or 0
        -- A secure overlay elsewhere on the bar protects its geometry in
        -- lockdown: only the text and colors update now, sizing waits for regen.
        if InCombatLockdown() then
            label:SetText(text)
            ns.DeferUntilOOC(deferKey, RefreshIfAlive)
            return
        end
        icon:ClearAllPoints()
        label:ClearAllPoints()
        if iconSz > 0 then
            icon:SetSize(iconSz, iconSz)
            icon:Show()
        else
            icon:Hide()
        end
        if barCtx.IsVertical() then
            local slotW = K.VSlotW(self)
            local y = 4
            if iconSz > 0 then
                icon:SetPoint("TOP", button, "TOP", 0, -y)
                y = y + iconSz + 2
            end
            label:SetText(text)
            ns.SetWrappedText(label, max(24, slotW - 8), "CENTER")
            label:SetPoint("TOP", button, "TOP", 0, -y)
            content:SetSize(slotW, max(y + ns.SnapToPixelGrid(label:GetStringHeight()) + 4, barH))
        else
            local slotW = K.HBudget(self, 160)
            ns.ResetInlineText(label, "LEFT")
            label:SetText(text)
            local x = 0
            if iconSz > 0 then
                icon:SetPoint("LEFT", button, "LEFT", 0, 0)
                x = iconSz + K.ICON_GAP - 2
            end
            label:SetPoint("LEFT", button, "LEFT", x, 0)
            local tw = ns.SnapToPixelGrid(label:GetStringWidth())
            content:SetSize(max(min(slotW, x + tw + 4), 10), barH)
        end
        K.MaybeRelayout(self)
    end

    -- Hover only recolors the label.
    button:SetScript("OnEnter", function()
        mouseOver = true
        Recolor()
        ShowTooltip()
    end)
    button:SetScript("OnLeave", function()
        mouseOver = false
        ns.Tip_Hide(button)
        Recolor()
    end)
    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "LeftButton" then ToggleMenu() end
    end)

    -- A roster change fires several events at once: one refresh on the next
    -- frame reads the method a single time, and redraws an open tooltip.
    local queued = false
    local function QueuedRefresh()
        queued = false
        if inst._dead then return end
        if (CurrentMethod() or false) ~= lastMethod or IsInGroup() ~= lastGroup then inst:Refresh() end
        if ns.Tip_IsOwned(button) then ShowTooltip() end
    end
    inst.eventFrame = K.MakeEventFrame(inst, function()
        if queued then return end
        queued = true
        C_Timer.After(0, QueuedRefresh)
    end)

    function inst:Enable()
        K.RegisterInstEvents(self)
        self:Refresh()
    end

    function inst:Disable()
        K.UnregisterInstEvents(self)
        mouseOver = false
        ns.Tip_Hide(button)
        if EllesmereUI.ContextMenuOwner() == button then EllesmereUI.CloseContextMenu() end
        content:Hide()
    end

    function inst:GetAutoLength()
        if not content:IsShown() then return 0 end
        if barCtx.IsVertical() then return max(content:GetHeight(), 30) end
        return max(content:GetWidth(), 24)
    end

    function inst:Destroy()
        self._dead = true
        self:Disable()
    end

    return inst
end
