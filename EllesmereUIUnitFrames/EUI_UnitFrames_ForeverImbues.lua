if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_UnitFrames_ForeverImbues.lua  (WoW Forever only)
--
--  The weapon enchants the Player Aura Bars Buffs bar's own weapon-enchant
--  cells leave out. On WoW Forever a weapon can carry an imbue (Rockbiter,
--  Windfury, a rogue's poisons: Enum.ItemEnchantType.Imbue) and a temporary
--  enchant (oils, stones) at once, while C_PaperDollInfo.
--  GetTemporaryEnchantmentInfo -- the one source those engine cells read --
--  reports one enchant per weapon: since the 1.60.1 launch the imbue, which
--  takes priority, and before it only the temporary one. C_Item.
--  GetWeaponEnchantInfo lists every enchant per weapon, so the one the engine
--  cell does not show (an oil or stone under an imbue; on an older client the
--  imbue) is drawn here as a cell of the bar's own style (AK.CreateStyledCell),
--  right after the engine's weapon-enchant cells: the buff groups open a hole
--  of that many cells there (ns.PAB_FvImbueGap -> groupSpacing), so the cell
--  is part of the engine's flow and wrapped rows stay aligned. Centered
--  growth has no fixed leading corner: there the cells sit as a line of their
--  own just before the bar (above it, or left of it for vertical growth). A
--  cell shows its weapon's icon, or the enchant's own while the game's Display
--  Temporary Enchant Icon CVar is on, as Blizzard's buff frame does.
--
--  The Player Aura Bars file calls ns.PAB_FvImbueLayout (ApplyEnchants),
--  ns.PAB_FvImbueSync (SyncEnchantEvents), ns.PAB_FvImbueCount (BuffAuraMax)
--  and ns.PAB_FvImbueGap (BuffLead); all four stay nil on every other
--  client, where this file returns at once.
--
--  Cost: nothing while the Buffs bar's weapon-enchant row is off. On: the
--  weapon events; the bar re-lays only when the number of imbues changes,
--  and the countdown text runs on the engine's duration binding.
-------------------------------------------------------------------------------
local _, ns = ...
local EllesmereUI = _G.EllesmereUI
if not (EllesmereUI and EllesmereUI.IS_FOREVER) then return end
local ET, WS = Enum.ItemEnchantType, Enum.WeaponSlot
if not (ET and ET.Imbue and WS and C_Item and C_Item.GetWeaponEnchantInfo) then return end

local IMBUE, TEMPORARY = ET.Imbue, ET.Temporary
local STYLE = "playerAuraBars_buffs" -- the default Buffs bar's style key
-- Weapons in cell order from the bar's corner: the engine's weapon-enchant
-- cells run in reverse slot order, so main hand sits next to the rest.
local WEAPONS = { WS.Ranged, WS.OffHand, WS.MainHand }
local INV = {
    [WS.MainHand] = INVSLOT_MAINHAND or 16,
    [WS.OffHand] = INVSLOT_OFFHAND or 17,
    [WS.Ranged] = INVSLOT_RANGED or 18,
}
-- Each weapon's place among the bar's declared weapon-enchant slots (main hand,
-- off hand, ranged: ENCH_INV_SLOTS in EUI_PlayerAuraBars_Bars.lua).
local DECLARED = { [WS.MainHand] = 1, [WS.OffHand] = 2, [WS.Ranged] = 3 }

local on = false
local shown = {}       -- enchants in cell order: { inv, icon, charges, endTime, total }
local numShown = 0     -- enchants the last scan found
local numLaidFrom = 0  -- numShown the last layout was built from
local numLaid = 0      -- cells the last layout placed (they come off the aura budget)
local numDeclared = 0  -- weapon-enchant slots the bar declared at its last layout
local gap = 0          -- hole the buff groups leave for the cells (ns.PAB_FvImbueGap)
local track = {}       -- weapon slot -> { id, endTime, total }
local cells = {}       -- cell index -> { f, d, dur, binding, inv }
local events

local function Readable(v)
    return v ~= nil and not issecretvalue(v)
end

local function Active(e)
    return Readable(e.hasEnchant) and e.hasEnchant and Readable(e.enchantType)
        and Readable(e.timeLeft) and e.timeLeft > 0
end

-- The enchant ID the bar's own weapon-enchant cell shows for this weapon, or nil:
-- what GetTemporaryEnchantmentInfo reports, on a slot the bar declared, with a
-- duration (the engine cells hide permanent enchants).
local function EngineEnchantID(ws)
    if DECLARED[ws] > numDeclared then return nil end
    local info = C_PaperDollInfo.GetTemporaryEnchantmentInfo(INV[ws])
    if not (info and Readable(info.hasExpirationTime) and info.hasExpirationTime) then return nil end
    return Readable(info.enchantID) and info.enchantID or nil
end

-- Fills `shown` from the weapons; returns the count. Equipment data, read on
-- the weapon events and at each layout only.
local function Scan()
    local n, now = 0, GetTime()
    local enchantIcon = C_CVar.GetCVarBool("displayTemporaryEnchantIcon")
    for _, ws in ipairs(WEAPONS) do
        local list = C_Item.GetWeaponEnchantInfo(ws)
        local imbue, temp
        if type(list) == "table" then
            for _, e in ipairs(list) do
                if Active(e) then
                    if e.enchantType == IMBUE then imbue = e
                    elseif e.enchantType == TEMPORARY then temp = e end
                end
            end
        end
        -- The engine cell's enchant: told apart by ID, else the imbue (it takes
        -- priority in what the game reports).
        local engine, covered = (imbue or temp) and EngineEnchantID(ws), nil
        if engine then
            covered = (temp and temp.enchantID == engine) and temp or imbue or temp
        end
        -- A cell here for the other one: an imbue the engine cell leaves out, or
        -- an oil or stone under the imbue it shows.
        local found
        if imbue and imbue ~= covered then
            found = imbue
        elseif temp and covered and temp ~= covered then
            found = temp
        end
        if found then
            local left = found.timeLeft / 1000
            local endTime = now + left
            local t = track[ws]
            if not t then t = {}; track[ws] = t end
            -- A new imbue, or the same one cast again (its end moved out): the
            -- swipe restarts from what is left now.
            if t.id ~= found.enchantID or endTime > (t.endTime or 0) + 1 then
                t.total = left
            end
            t.id, t.endTime = found.enchantID, endTime
            n = n + 1
            local s = shown[n]
            if not s then s = {}; shown[n] = s end
            s.inv = INV[ws]
            local icon = found.enchantIconID
            if not (enchantIcon and Readable(icon) and icon ~= 0) then
                icon = GetInventoryItemTexture("player", s.inv) or 134400
            end
            s.icon = icon
            s.charges = Readable(found.charges) and found.charges or 0
            s.endTime, s.total = endTime, t.total
        else
            track[ws] = nil
        end
    end
    numShown = n
    return n
end

local function CellEnter(self)
    local c = self.fvImbue
    local style = EllesmereUI.AuraKit.styles[STYLE]
    if not (c and c.inv) or (style and style.noTooltips) then return end
    if style and style.tooltipCombatHide and InCombatLockdown() then return end
    GameTooltip:SetOwner(self, (style and style.tooltipAnchor == "cursor") and "ANCHOR_CURSOR" or "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetInventoryItem("player", c.inv)
    GameTooltip:Show()
end

local function CellLeave()
    GameTooltip:Hide()
end

local function Cell(i, parent)
    local c = cells[i]
    if c then
        if c.f:GetParent() ~= parent then c.f:SetParent(parent) end
        return c
    end
    local AK = EllesmereUI.AuraKit
    -- The weapon-enchant init: Blizzard Style rings these cells like the
    -- engine's own weapon-enchant cells.
    local f, d = AK.CreateStyledCell(parent, STYLE, AK.EnchantCellInit)
    -- Hover shows the weapon's tooltip; clicks pass through (removing an
    -- imbue is a protected call).
    f:EnableMouse(true)
    f:SetMouseClickEnabled(false)
    f:SetScript("OnEnter", CellEnter)
    f:SetScript("OnLeave", CellLeave)
    c = { f = f, d = d }
    if C_DurationUtil and C_DurationUtil.CreateDurationTextBinding then
        c.dur = C_DurationUtil.CreateDuration()
        c.binding = C_DurationUtil.CreateDurationTextBinding()
        c.binding:SetFontString(d.duration)
        c.binding:SetDuration(c.dur)
        -- The binding's own redraw interval, put back when Decimals Below goes off.
        c.defInterval = c.binding:GetUpdateInterval()
        c.interval = c.defInterval
    end
    f.fvImbue = c
    cells[i] = c
    return c
end

-- Content only (the style pass owns size, border, fonts and anchors).
local function Paint(c, s)
    local AK = EllesmereUI.AuraKit
    local style = AK.styles[STYLE] or {}
    local d = c.d
    c.inv = s.inv
    d.icon:SetTexture(s.icon)
    d.stack:SetText(s.charges > 0 and tostring(s.charges) or "")
    d.cooldown:SetCooldown(s.endTime - s.total, s.total)
    local b = c.binding
    if b then
        c.dur:SetTimeFromEnd(s.endTime, s.total)
        local fmt = AK.GetDurationFormatter(style.durationShowSeconds, style.durationPrecisionThreshold,
            style.durationDecimalThreshold)
        if fmt then b:SetFormatter(fmt) end
        -- Decimals Below redraws faster; off, the binding's own interval again.
        local interval = style.durationUpdateInterval or c.defInterval
        if interval ~= c.interval then
            b:SetUpdateInterval(interval)
            c.interval = interval
        end
        local tc = style.durationColorCurve and AK.DurationTextColor(style.durationColorCurve)
        if tc then b:SetTextColorCurve(tc.curve, tc.property) else b:ClearTextColorCurve() end
        b:SetEnabled(true)
    end
end

local function HideFrom(first)
    for i = first, #cells do
        local c = cells[i]
        c.f:Hide()
        if c.binding then c.binding:SetEnabled(false) end
    end
end

-- ApplyEnchants, after the container took its normal anchor and line width
-- this pass: places the cells and makes room for them. `layout` is the bar's
-- group layout (element size and spacing), `anchor` the container's point.
function ns.PAB_FvImbueLayout(container, parent, cfg, grid, layout, anchor)
    if not (on and container and parent and cfg and grid and layout and anchor) then return end
    numDeclared = grid.enchSlots or 0
    Scan()
    numLaidFrom = numShown
    local n = math.min(numShown, grid.enchSlots or 0)
    local dir = cfg.growDirection or "LEFT"
    -- A column steps by the cell's height (a Cropped icon is shorter than wide).
    local vertical = dir == "UP" or dir == "DOWN" or dir == "CENTER_VERTICAL"
    local step = (vertical and layout.elementHeight or layout.elementWidth) + layout.elementSpacing
    local lineGap = layout.lineSpacing or layout.elementSpacing
    local dx, dy = 0, 0
    if dir == "LEFT" then dx = -step
    elseif dir == "RIGHT" then dx = step
    elseif dir == "DOWN" then dy = -step
    elseif dir == "UP" then dy = step
    end
    local centered = dx == 0 and dy == 0
    -- The cells sit after the engine's own enchant cells, in the hole below.
    local lead = ns.PAB_ActiveEnchantCount and ns.PAB_ActiveEnchantCount(numDeclared) or 0
    for i = 1, n do
        local c = Cell(i, parent)
        local f = c.f
        f:ClearAllPoints()
        if not centered then
            f:SetPoint(anchor, parent, anchor, (lead + i - 1) * dx, (lead + i - 1) * dy)
        elseif dir == "CENTER_VERTICAL" then
            f:SetPoint("RIGHT", parent, "LEFT", -lineGap, ((n + 1) / 2 - i) * step)
        else
            f:SetPoint("BOTTOM", parent, "TOP", (i - (n + 1) / 2) * step, lineGap)
        end
        Paint(c, shown[i])
        f:Show()
    end
    HideFrom(n + 1)
    numLaid = n
    gap = centered and 0 or n * step
end

-- Hole the buff groups open after the engine's enchant cells (groupSpacing).
function ns.PAB_FvImbueGap()
    return on and gap or 0
end

-- Cells showing, for the bar's aura budget (BuffAuraMax).
function ns.PAB_FvImbueCount()
    return on and numLaid or 0
end

local function OnEvent()
    if not on then return end
    Scan()
    if numShown ~= numLaidFrom then
        -- A cell came or went: the bar re-lays (and this file with it).
        if ns.PAB_ApplyLiveConfig then ns.PAB_ApplyLiveConfig(true) end
        return
    end
    -- Same cells, new content (a re-cast, a weapon swap between imbued
    -- weapons, charges): repaint in place.
    for i = 1, numLaid do Paint(cells[i], shown[i]) end
end

-- SyncEnchantEvents: the Buffs bar's weapon-enchant row on or off.
function ns.PAB_FvImbueSync(want)
    want = want and true or false
    if want == on then return end
    on = want
    if on then
        if not events then
            events = CreateFrame("Frame")
            events:SetScript("OnEvent", OnEvent)
        end
        events:RegisterEvent("WEAPON_ENCHANT_CHANGED")
        events:RegisterEvent("WEAPON_SLOT_CHANGED")
        events:RegisterEvent("PLAYER_ENTERING_WORLD")
    else
        if events then events:UnregisterAllEvents() end
        HideFrom(1)
        numLaid, numLaidFrom, gap = 0, 0, 0
    end
end
