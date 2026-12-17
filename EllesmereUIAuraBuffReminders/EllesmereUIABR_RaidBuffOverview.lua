if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
if not EllesmereUI or EllesmereUI.IS_FOREVER then return end
-------------------------------------------------------------------------------
--  EllesmereUIABR_RaidBuffOverview.lua
--  Raid Buff Overview (retail; RAID BUFF OVERVIEW, off by default): one icon
--  per raid buff with how many group members carry it ("18/20"), and the
--  members missing it on hover.
--
--  Counts are read out of combat only; in combat the row keeps its last counts
--  dimmed (or hides). A buff that reads secret under the aura restriction is
--  hidden until the restriction lifts. Offline, dead and out-of-range members
--  are left out of the totals. The icons take the DISPLAY section's look.
--  The buff the player can cast is cast by a click on its icon: a secure
--  button of its own over the icon, placed out of combat and hidden in combat.
--  Nothing listens while the option is off.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._abrInternals
if not I or I.broken then return end

local EABR, RAID_BUFFS, isSecret = I.EABR, I.RAID_BUFFS, I.isSecret
local _unitInRange = I._unitInRange
local floor, max, format = math.floor, math.max, string.format

local GAP = 4
local TIP_NAMES = 12
local FROZEN_ALPHA = 0.45

local ev = CreateFrame("Frame")
local frame
local icons = {}
local stats = {}        -- [buffIndex] = { have, total, caster, missing = { unit, ... } }
local unread = {}       -- [buffIndex] = true while the buff reads secret
local state = {}        -- [unit] = { [buffIndex] = true / false }, nil = not counted
local class = {}        -- [unit] = class token of a connected member
local dirty = {}
local units, slot = nil, {}
local started, enabled, active, watching = false, false, false, false
local flushPending, rosterDirty, frozen, combat = false, false, false, false
local blocked, liftHooked = false, false
local castBtn
local layoutMask, layoutW, layoutH, layoutCast, layoutShown, posPending
local CombatQueue = EllesmereUI.NewCombatQueue(CreateFrame("Frame"))
local tipLines = {}
local TIP_OPTS = { anchorPoint = "TOP", anchorTo = "BOTTOM", anchorY = -4, justify = "LEFT" }
local playerClass = select(2, UnitClass("player"))
local applied = {}

local function P()
    local db = _G._EABR_AceDB
    return db and db.profile and db.profile.raidOverview
end

local function D()
    local db = _G._EABR_AceDB
    return db and db.profile and db.profile.display
end

local function Tokens()
    if units then return units end
    units = { party = { "player" }, raid = {} }
    for i = 1, 4 do units.party[i + 1] = "party" .. i end
    for i = 1, 40 do units.raid[i] = "raid" .. i end
    return units
end

local function ReadSecrecy()
    blocked = false
    local restricted = EllesmereUI.AuraKit.AurasRestricted()
    for k = 1, #RAID_BUFFS do
        local hidden = false
        if restricted then
            local ids = RAID_BUFFS[k].buffIDs
            for i = 1, #ids do
                if not EABR.IsRuntimeNonSecret(ids[i]) then hidden = true; break end
            end
        end
        unread[k] = hidden or nil
        if hidden then blocked = true end
    end
end

local function HasAny(unit, ids)
    for i = 1, #ids do
        local ok, aura = pcall(C_UnitAuras.GetUnitAuraBySpellID, unit, ids[i])
        if ok and aura ~= nil then return true end
    end
    return false
end

local function Counted(unit)
    return not UnitIsDeadOrGhost(unit) and _unitInRange(unit)
end

local function ReadUnit(unit)
    local st = state[unit]
    if not (UnitExists(unit) and UnitIsConnected(unit)) then
        class[unit] = nil
        if st then wipe(st) end
        return
    end
    local _, token = UnitClass(unit)
    class[unit] = (token ~= nil and not isSecret(token)) and token or nil
    if not st then st = {}; state[unit] = st end
    wipe(st)
    if not Counted(unit) then return end
    for k = 1, #RAID_BUFFS do
        local buff = RAID_BUFFS[k]
        if not unread[k] and EABR.UnitBenefits(unit, buff.benefit) then
            st[k] = HasAny(unit, buff.buffIDs)
        end
    end
end

local function CollectUnits()
    wipe(slot)
    local t = Tokens()
    local list, n
    if IsInRaid() then
        list, n = t.raid, GetNumGroupMembers()
    elseif IsInGroup() then
        list, n = t.party, GetNumSubgroupMembers() + 1
    else
        list, n = t.party, 1
    end
    for i = 1, n do slot[list[i]] = true end
    for unit in pairs(state) do
        if not slot[unit] then wipe(state[unit]); class[unit] = nil end
    end
end

local function Tally()
    for k = 1, #RAID_BUFFS do
        local s = stats[k]
        if not s then s = { missing = {} }; stats[k] = s end
        s.have, s.total, s.caster = 0, 0, false
        wipe(s.missing)
        local want = RAID_BUFFS[k].class
        for unit in pairs(slot) do
            if class[unit] == want then s.caster = true end
            local v = state[unit] and state[unit][k]
            if v ~= nil then
                s.total = s.total + 1
                if v then s.have = s.have + 1 else s.missing[#s.missing + 1] = unit end
            end
        end
    end
end

local function ApplyPosition()
    if not frame then return end
    local p = P()
    local pos = p and p.pos
    local cx, cy = (pos and pos.centerX) or 0, (pos and pos.centerY) or 260
    local PP = EllesmereUI.PP
    if PP and PP.SnapCenterForDim then
        cx = PP.SnapCenterForDim(cx, frame:GetWidth())
        cy = PP.SnapCenterForDim(cy, frame:GetHeight())
    end
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", cx, cy)
end

local function ShowTip(self)
    local s = stats[self.index]
    if not s then return end
    local buff = RAID_BUFFS[self.index]
    wipe(tipLines)
    tipLines[1] = "|cffffffff" .. _G._EABR_SpellName(buff.castSpell, buff.name) .. "|r"
    if not s.caster then
        tipLines[2] = "|cff999999" .. EllesmereUI.L("No one in the group can cast this.") .. "|r"
    elseif #s.missing == 0 then
        tipLines[2] = "|cff4dff66" .. EllesmereUI.L("Everyone has it.") .. "|r"
    else
        tipLines[2] = "|cffffd133" .. EllesmereUI.L("Missing:") .. "|r"
        local shown = 0
        for i = 1, #s.missing do
            if shown == TIP_NAMES then break end
            local unit = s.missing[i]
            local name = UnitName(unit)
            if name ~= nil and not isSecret(name) then
                local c = class[unit] and EllesmereUI.GetClassColor(class[unit])
                if c then
                    name = format("|cff%02x%02x%02x%s|r", floor(c.r * 255 + 0.5), floor(c.g * 255 + 0.5), floor(c.b * 255 + 0.5), name)
                end
                tipLines[#tipLines + 1] = name
                shown = shown + 1
            end
        end
        if #s.missing > shown then
            tipLines[#tipLines + 1] = "|cff999999" .. EllesmereUI.Lf("+%d more", #s.missing - shown) .. "|r"
        end
    end
    local footer
    if frozen then footer = EllesmereUI.L("Paused in combat.") end
    if self == castBtn then
        footer = footer and (footer .. "\n" .. EllesmereUI.L("Click to cast.")) or EllesmereUI.L("Click to cast.")
    end
    TIP_OPTS.footer = footer
    EllesmereUI.ShowWidgetTooltip(self, table.concat(tipLines, "\n"), TIP_OPTS)
end

local function HideTip()
    EllesmereUI.HideWidgetTooltip()
end

local function CastIndex()
    for k = 1, #RAID_BUFFS do
        local buff = RAID_BUFFS[k]
        if buff.class == playerClass and I.Known(buff.castSpell) then return k end
    end
end

local function BuildCast()
    local holder = CreateFrame("Frame", nil, UIParent)
    RegisterStateDriver(holder, "visibility", "[combat] hide; show")
    castBtn = CreateFrame("Button", "EllesmereUIRaidBuffOverviewCast", holder, "SecureActionButtonTemplate")
    castBtn:SetFrameStrata("MEDIUM")
    castBtn:SetFrameLevel(20)
    castBtn:RegisterForClicks("LeftButtonDown", "LeftButtonUp")
    castBtn:SetAttribute("type1", "spell")
    castBtn:SetAttribute("unit1", "player")
    local hl = castBtn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.12)
    castBtn:SetScript("OnEnter", function(self)
        local d = D()
        if not d or d.showTooltips ~= false then ShowTip(self) end
    end)
    castBtn:SetScript("OnLeave", HideTip)
end

local function PlaceCast()
    if InCombatLockdown() then
        CombatQueue.Defer("cast", PlaceCast)
        return
    end
    local k = active and frame and frame:IsShown() and CastIndex()
    local b = k and icons[k]
    local x, y
    if b and b:IsShown() then x, y = b.icon:GetCenter() end
    if not x then
        if castBtn then castBtn:Hide() end
        return
    end
    if not castBtn then BuildCast() end
    local s = b.icon:GetEffectiveScale() / UIParent:GetEffectiveScale()
    castBtn.index = k
    castBtn:SetAttribute("spell1", RAID_BUFFS[k].castSpell)
    castBtn:SetSize(b.icon:GetWidth() * s, b.icon:GetHeight() * s)
    castBtn:ClearAllPoints()
    castBtn:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * s, y * s)
    castBtn:Show()
end

local function MakeIcon(k)
    local b = CreateFrame("Frame", nil, frame)
    b.index = k
    local f = CreateFrame("Frame", nil, b)
    f:SetPoint("TOP", b, "TOP", 0, 0)
    f._icon = f:CreateTexture(nil, "ARTWORK")
    f._icon:SetAllPoints()
    f._icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f._icon:SetTexture(I.Tex(RAID_BUFFS[k].castSpell))
    b.icon = f
    b.count = EABR.GetIconTextOverlay(f):CreateFontString(nil, "OVERLAY")
    b:SetScript("OnEnter", ShowTip)
    b:SetScript("OnLeave", HideTip)
    icons[k] = b
    return b
end

local function Build()
    if frame then return end
    frame = CreateFrame("Frame", "EllesmereUIRaidBuffOverview", UIParent)
    frame:SetFrameStrata("MEDIUM")
    frame:Hide()
    for k = 1, #RAID_BUFFS do MakeIcon(k) end
    EABR._overviewIcons = icons
end

local function Metrics(p)
    local d = D()
    local w = (p and p.iconSize) or 32
    local h = w
    if d and d.iconShape and d.iconShape ~= "none" then w, h = ns.IconDimensions(w, d) end
    local fontSize = (p and p.countSize) or max(9, floor(w * 0.36 + 0.5))
    if p and p.countPos == "center" then return w, h, fontSize, w, h end
    return w, h, fontSize, w + 10, h + 2 + fontSize
end

local function Style()
    local d = D()
    local p = P()
    local w, h, fontSize, cellW, cellH = Metrics(p)
    local centered = p and p.countPos == "center"
    local font = I.ResolveFontPath(p and p.countFont)
    local ox, oy = (p and p.countX) or 0, (p and p.countY) or 0
    local tips = not d or d.showTooltips ~= false
    for k = 1, #icons do
        local b = icons[k]
        b:SetSize(cellW, cellH)
        b:EnableMouse(tips)
        b.icon:SetSize(w, h)
        EABR.ApplyIconBorder(b.icon, false)
        I.SetABRFont(b.count, font, fontSize)
        b.count:ClearAllPoints()
        if centered then
            b.count:SetPoint("CENTER", b.icon, "CENTER", ox, oy)
        else
            b.count:SetPoint("TOP", b.icon, "BOTTOM", ox, oy - 2)
        end
    end
    layoutMask = nil
end

local COLOR_FULL = { r = 0.3, g = 1, b = 0.4 }
local COLOR_PART = { r = 1, g = 0.82, b = 0.2 }
local COLOR_NONE = { r = 1, g = 0.3, b = 0.3 }

local function Render()
    local p = P()
    local _, _, _, cellW, cellH = Metrics(p)
    local n, mask = 0, 0
    for k = 1, #icons do
        local b, s = icons[k], stats[k]
        local show = s and s.total > 0 and not unread[k] and (s.caster or p.showUnavailable)
        if show and p.hideComplete and s.caster and s.have >= s.total then show = false end
        if show then
            n = n + 1
            mask = mask + 2 ^ k
            b.count:SetText(s.have .. "/" .. s.total)
            if not s.caster then
                b.icon._icon:SetDesaturated(true)
                b:SetAlpha(0.5)
                b.count:SetTextColor(0.6, 0.6, 0.6)
            else
                b.icon._icon:SetDesaturated(false)
                b:SetAlpha(1)
                local c
                if s.have >= s.total then
                    c = p.colorFull or COLOR_FULL
                elseif s.have == 0 then
                    c = p.colorNone or COLOR_NONE
                else
                    c = p.colorPart or COLOR_PART
                end
                b.count:SetTextColor(c.r, c.g, c.b)
            end
        end
        b:SetShown(show and true or false)
    end
    local moved = mask ~= layoutMask or cellW ~= layoutW or cellH ~= layoutH
    if moved then
        layoutMask, layoutW, layoutH = mask, cellW, cellH
        local i = 0
        for k = 1, #icons do
            local b = icons[k]
            if b:IsShown() then
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", frame, "TOPLEFT", i * (cellW + GAP), 0)
                i = i + 1
            end
        end
        frame:SetSize(max(1, n) * (cellW + GAP) - GAP, cellH)
        posPending = true
    end
    if posPending and not EllesmereUI._unlockActive then
        posPending = false
        moved = true
        ApplyPosition()
    end
    local shown = n > 0 and not (frozen and p.hideInCombat)
    frame:SetAlpha(frozen and FROZEN_ALPHA or 1)
    frame:SetShown(shown)
    local cast = CastIndex()
    if moved or shown ~= layoutShown or cast ~= layoutCast then
        layoutShown, layoutCast = shown, cast
        PlaceCast()
    end
end

local function Flush()
    flushPending = false
    if not active then
        wipe(dirty)
        rosterDirty = false
        return
    end
    local wasFrozen = frozen
    frozen = combat
    if frozen then
        if not wasFrozen then Render() end
        return
    end
    local wasBlocked = blocked
    ReadSecrecy()
    if rosterDirty or wasFrozen or blocked ~= wasBlocked then
        rosterDirty = false
        wipe(dirty)
        CollectUnits()
        for unit in pairs(slot) do ReadUnit(unit) end
    else
        for unit in pairs(dirty) do
            if slot[unit] then ReadUnit(unit) end
        end
        wipe(dirty)
    end
    Tally()
    Render()
end

local function Schedule()
    if not flushPending then
        flushPending = true
        C_Timer.After(0.2, Flush)
    end
end

local function OnLift()
    if active and blocked then Schedule() end
end

local function Watch(on)
    if on == watching then return end
    watching = on
    if on then
        ev:RegisterEvent("UNIT_AURA")
        ev:RegisterEvent("UNIT_CONNECTION")
        ev:RegisterEvent("UNIT_IN_RANGE_UPDATE")
        ev:RegisterEvent("UNIT_PHASE")
    else
        ev:UnregisterEvent("UNIT_AURA")
        ev:UnregisterEvent("UNIT_CONNECTION")
        ev:UnregisterEvent("UNIT_IN_RANGE_UPDATE")
        ev:UnregisterEvent("UNIT_PHASE")
    end
end

local function WantActive(p)
    local showIn = p.showIn or "group"
    if showIn == "always" then return true end
    if showIn == "raid" then return IsInRaid() end
    return IsInGroup()
end

local function SetActive(on)
    if on == active then return end
    active = on
    if on then
        Build()
        Style()
        if not liftHooked then
            liftHooked = true
            EllesmereUI.AuraKit.OnRestrictionLift(OnLift)
        end
        ev:RegisterEvent("PLAYER_REGEN_DISABLED")
        ev:RegisterEvent("PLAYER_REGEN_ENABLED")
        ev:RegisterEvent("READY_CHECK")
        ev:RegisterEvent("CHALLENGE_MODE_START")
        combat = InCombatLockdown()
        Watch(not combat)
        frozen = true
        rosterDirty = true
        Flush()
    else
        ev:UnregisterEvent("PLAYER_REGEN_DISABLED")
        ev:UnregisterEvent("PLAYER_REGEN_ENABLED")
        ev:UnregisterEvent("READY_CHECK")
        ev:UnregisterEvent("CHALLENGE_MODE_START")
        Watch(false)
        if frame then frame:Hide() end
        layoutMask, layoutShown = nil, false
        PlaceCast()
    end
end

local function Sync()
    local p = P()
    local on = p and p.enabled == true or false
    if on ~= enabled then
        enabled = on
        if on then
            ev:RegisterEvent("GROUP_ROSTER_UPDATE")
        else
            ev:UnregisterEvent("GROUP_ROSTER_UPDATE")
            SetActive(false)
            return
        end
    end
    if not on then return end
    local d = D()
    local shape, crop = d and d.iconShape, d and d.iconCropPercent
    local tips = d and d.showTooltips
    local restyle = applied.iconSize ~= p.iconSize or applied.countPos ~= p.countPos
        or applied.shape ~= shape or applied.crop ~= crop
        or applied.font ~= p.countFont or applied.size ~= p.countSize
        or applied.x ~= p.countX or applied.y ~= p.countY or applied.tips ~= tips
    local repaint = restyle or applied.showIn ~= p.showIn or applied.hideComplete ~= p.hideComplete
        or applied.showUnavailable ~= p.showUnavailable or applied.hideInCombat ~= p.hideInCombat
        or applied.full ~= p.colorFull or applied.part ~= p.colorPart or applied.none ~= p.colorNone
    if applied.pos ~= p.pos then
        applied.pos = p.pos
        posPending = true
        repaint = true
    end
    applied.iconSize, applied.showIn, applied.hideComplete = p.iconSize, p.showIn, p.hideComplete
    applied.showUnavailable, applied.hideInCombat, applied.countPos = p.showUnavailable, p.hideInCombat, p.countPos
    applied.shape, applied.crop, applied.tips = shape, crop, tips
    applied.font, applied.size, applied.x, applied.y = p.countFont, p.countSize, p.countX, p.countY
    applied.full, applied.part, applied.none = p.colorFull, p.colorPart, p.colorNone
    local want = WantActive(p)
    if want ~= active then
        SetActive(want)
    elseif active and repaint then
        if restyle then Style() end
        Render()
    end
end

local function RegisterUnlock()
    if not EllesmereUI.RegisterUnlockElements or not EllesmereUI.MakeUnlockElement then return end
    EllesmereUI:RegisterUnlockElements({
        EllesmereUI.MakeUnlockElement({
            key = "EABR_RaidBuffOverview",
            label = "Raid Buff Overview",
            group = "AuraBuff Reminders",
            order = 601,
            noAnchorTarget = true,
            noResize = true,
            isHidden = function()
                local p = P()
                return not p or not p.enabled
            end,
            getFrame = function()
                if not frame and enabled then Build() end
                return frame
            end,
            getSize = function()
                local w, h = frame and frame:GetWidth() or 0, frame and frame:GetHeight() or 0
                if w > 1 and h > 1 then return w, h end
                local _, _, _, cellW, cellH = Metrics(P())
                return #RAID_BUFFS * (cellW + GAP) - GAP, cellH
            end,
            savePos = function(_, _, _, x, y)
                local p = P(); if not p then return end
                p.pos = { centerX = x, centerY = y }
                if not EllesmereUI._unlockActive then ApplyPosition(); PlaceCast() end
            end,
            loadPos = function()
                local p = P()
                if p and p.pos then
                    return { point = "CENTER", relPoint = "CENTER", x = p.pos.centerX, y = p.pos.centerY }
                end
            end,
            clearPos = function()
                local p = P(); if p then p.pos = nil end
            end,
            applyPos = function()
                ApplyPosition()
                PlaceCast()
            end,
        }),
    })
end

ev:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_AURA" or event == "UNIT_IN_RANGE_UPDATE" then
        if not slot[unit] then return end
        dirty[unit] = true
        Schedule()
    elseif event == "UNIT_CONNECTION" then
        if not slot[unit] then return end
        rosterDirty = true
        Schedule()
    elseif event == "GROUP_ROSTER_UPDATE" then
        local p = P()
        local want = p and WantActive(p) or false
        if want ~= active then
            SetActive(want)
        elseif active then
            rosterDirty = true
            Schedule()
        end
    elseif event == "PLAYER_REGEN_DISABLED" then
        combat = true
        Watch(false)
        Flush()
    elseif event == "PLAYER_REGEN_ENABLED" then
        combat = false
        Watch(true)
        Schedule()
    elseif event == "UNIT_PHASE" or event == "READY_CHECK" or event == "CHALLENGE_MODE_START" then
        rosterDirty = true
        Schedule()
    elseif event == "PLAYER_ENTERING_WORLD" then
        if not started then
            started = true
            ev:UnregisterEvent("PLAYER_ENTERING_WORLD")
            if _G._EABR_RequestRefresh then hooksecurefunc("_EABR_RequestRefresh", Sync) end
            RegisterUnlock()
            Sync()
        end
    end
end)
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
