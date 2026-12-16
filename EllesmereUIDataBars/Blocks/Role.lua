if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-- Group Role block: the role the player holds in the group.
-- Left Click opens the roles as a menu, the current one lit, wherever the
-- game's own Set Role menu would allow a change.

local ADDON_NAME, ns = ...
local L = ns.L
local K = ns.BlockKit
local max, min, floor = math.max, math.min, math.floor

-- The suite's role art ships with Raid Frames: loaded by path, no addon dependency.
local ROLE_MEDIA = "Interface\\AddOns\\EllesmereUIRaidFrames\\Media\\"
-- enum names a field of Enum.LFGRole; the last row clears the role.
local ROLES = {
    { key = "TANK",    icon = "tank-modern.png",   enum = "Tank" },
    { key = "HEALER",  icon = "healer-modern.png", enum = "Healer" },
    { key = "DAMAGER", icon = "dps-modern.png",    enum = "Damage" },
    { key = "NONE" },
}
local ROLE_ICON = {}
for _, r in ipairs(ROLES) do ROLE_ICON[r.key] = r.icon end

local function RoleName(key)
    if key == "TANK" then return EllesmereUI.L("Tank") end
    if key == "HEALER" then return EllesmereUI.L("Healer") end
    if key == "DAMAGER" then return EllesmereUI.L("DPS") end
    return EllesmereUI.L("No Role")
end

-- The player's assigned role, "NONE" outside a group or while the client
-- keeps the role secret. Read from the group, not EllesmereUI.UnitEffectiveRole:
-- on retail that answers the spec's role, which a role set here never changes.
local function PlayerRole()
    local role = UnitGroupRolesAssigned("player")
    if issecretvalue(role) then return "NONE" end
    if role == "TANK" or role == "HEALER" or role == "DAMAGER" then return role end
    return "NONE"
end

-- The game's own rule for Set Role on the player (UnitPopupSelectRoleButtonMixin).
local function CanSetRole()
    if not (UnitSetRoleEnum and Enum.LFGRole and IsInGroup()) then return false end
    if CanShowSetRoleButton and not CanShowSetRoleButton() then return false end
    if C_Scenario and C_Scenario.IsInScenario and C_Scenario.IsInScenario() then return false end
    if OverrideLFGSetRoleRestriction and OverrideLFGSetRoleRestriction() then return true end
    if HasLFGRestrictions and HasLFGRestrictions() then return false end
    return true
end

-- Which roles the class may take, by ROLES key. An answer the client withholds
-- allows every role: the server still refuses one the class cannot fill.
local function AllowedRoles(out)
    local tank, healer, dps = true, true, true
    if not (AreClassRolesSoftSuggestions and AreClassRolesSoftSuggestions()) and UnitGetAvailableRoles then
        local t, h, d = UnitGetAvailableRoles("player")
        if t ~= nil and not issecretvalue(t) then tank, healer, dps = t, h, d end
    end
    out.TANK, out.HEALER, out.DAMAGER, out.NONE = tank, healer, dps, true
    return out
end

local MENU_BELOW, MENU_ABOVE = { below = true }, { above = true }
local function Refused() return true end

local function SetRole(role)
    local value = nil
    if role.enum then
        value = Enum.LFGRole[role.enum]
        if value == nil then return end
    end
    if not pcall(UnitSetRoleEnum, "player", value) then
        EllesmereUI.PrintError(EllesmereUI.L("Could not change role."))
    end
end

ns.BlockFactories.role = function(blockCfg, slot, content, barCtx)
    local inst = { cfg = blockCfg, slot = slot, content = content, ctx = barCtx }
    inst.key = K.InstKey(barCtx, blockCfg)
    inst.events = { "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE",
        "PLAYER_ROLES_ASSIGNED", "ROLE_CHANGED_INFORM" }

    local mouseOver = false
    local allowed = {}
    local deferKey = "role:" .. inst.key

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
        ns.Tip_Begin(button)
        ns.Tip_AddDouble(EllesmereUI.L("Group Role"), RoleName(PlayerRole()), 1, 1, 1, ar, ag, ab)
        ns.Tip_AddLine(" ")
        if CanSetRole() then
            ns.Tip_AddDouble(L["LEFT_CLICK"], EllesmereUI.L("Set Role"), 1, 1, 1, ar, ag, ab)
        elseif IsInGroup() then
            ns.Tip_AddLine(EllesmereUI.L("Roles cannot be changed in this group."), 0.6, 0.6, 0.6)
        else
            ns.Tip_AddLine(EllesmereUI.L("Join a group to set a role."), 0.6, 0.6, 0.6)
        end
        ns.Tip_Show()
    end

    -- The roles as the suite's menu: the current one lit, one the class cannot
    -- fill greyed out. It opens away from the screen edge the bar sits on.
    local function ToggleMenu()
        if not CanSetRole() then return end
        local current = PlayerRole()
        AllowedRoles(allowed)
        local items = {}
        for i, r in ipairs(ROLES) do
            items[i] = { text = RoleName(r.key), noLoc = true, isActive = r.key == current,
                isDisabled = not allowed[r.key] and Refused or nil,
                onClick = function()
                    if r.key ~= PlayerRole() and CanSetRole() then SetRole(r) end
                end }
        end
        ns.Tip_Hide(button)
        local opts = nil
        if not barCtx.IsVertical() then
            opts = barCtx.IsBarAtTop() and MENU_BELOW or MENU_ABOVE
        end
        EllesmereUI.ShowContextMenu(button, items, opts)
    end

    function inst:Refresh()
        if self._dead then return end
        local s = blockCfg.settings or {}
        -- Hide When Solo: outside a group the block collapses (GetAutoLength
        -- reports 0, so the solver drops the slot). Show/Hide wait out lockdown.
        local collapsed = s.hideSolo == true and not IsInGroup()
        if content:IsShown() == collapsed then
            if InCombatLockdown() then
                ns.DeferUntilOOC(deferKey, RefreshIfAlive)
            elseif collapsed then
                content:Hide()
                mouseOver = false
            else
                content:Show()
            end
        end
        if collapsed then
            ns.Tip_Hide(button)
            K.MaybeRelayout(self)
            return
        end

        local role = PlayerRole()
        local fontSize = max(9, floor(K.CONTENT_BASE * 0.4333 + 0.5))
        local iconSz = min(fontSize + 8, max(14, floor(K.CONTENT_BASE * 0.72 + 0.5)))
        local barH = barCtx.GetThickness()

        ns.SetFont(label, fontSize, barCtx.cfg)
        label:SetText(RoleName(role))
        if mouseOver then
            label:SetTextColor(ns.GetAccent())
        else
            label:SetTextColor(K.BlockColorOf(blockCfg))
        end
        local file = ROLE_ICON[role]
        local showIcon = s.showIcon ~= false and file ~= nil
        -- _edbIconTex is the tag Click to Edit finds a block's icon by.
        if showIcon and icon._edbIconTex ~= file then
            icon._edbIconTex = file
            icon:SetTexture(ROLE_MEDIA .. file)
        end

        -- A secure overlay elsewhere on the bar protects its geometry in
        -- lockdown: only the text and art update now, sizing waits for regen.
        if InCombatLockdown() then
            ns.DeferUntilOOC(deferKey, RefreshIfAlive)
            return
        end

        icon:ClearAllPoints()
        label:ClearAllPoints()
        if barCtx.IsVertical() then
            local width = K.VSlotW(self)
            local y = 4
            if showIcon then
                icon:SetSize(iconSz, iconSz)
                icon:SetPoint("TOP", button, "TOP", 0, -y)
                icon:Show()
                y = y + iconSz + 2
            else
                icon:Hide()
            end
            ns.SetWrappedText(label, max(24, width - 8), "CENTER")
            label:SetPoint("TOP", button, "TOP", 0, -y)
            y = y + ns.SnapToPixelGrid(label:GetStringHeight()) + 4
            content:SetSize(width, max(barH, y))
        else
            ns.ResetInlineText(label, "LEFT")
            local x = 0
            if showIcon then
                icon:SetSize(iconSz, iconSz)
                icon:SetPoint("LEFT", button, "LEFT", 0, 0)
                icon:Show()
                x = iconSz + K.ICON_GAP
            else
                icon:Hide()
            end
            label:SetPoint("LEFT", button, "LEFT", x, 0)
            content:SetSize(max(10, x + ns.SnapToPixelGrid(label:GetStringWidth()) + 4), barH)
        end
        K.MaybeRelayout(self)
    end

    button:SetScript("OnEnter", function()
        mouseOver = true
        inst:Refresh()
        ShowTooltip()
    end)
    button:SetScript("OnLeave", function()
        mouseOver = false
        ns.Tip_Hide(button)
        inst:Refresh()
    end)
    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "LeftButton" then ToggleMenu() end
    end)

    -- A roster change fires several events at once: one refresh on the next
    -- frame reads the role a single time, and redraws an open tooltip.
    local queued = false
    local function QueuedRefresh()
        queued = false
        if inst._dead then return end
        inst:Refresh()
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
