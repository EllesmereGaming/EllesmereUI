if EUI_CLIENT_BLOCKED then return end
local _, ns = ...
if not EllesmereUI.IS_FOREVER or not C_SwingTimer then return end

if select(2, UnitClass("player")) ~= "HUNTER" then return end

local distances = { 10, 15, 20, 25, 30, 35, 40, 45 }
local items = {
    [10] = { 17626, 10699, 17689 }, [15] = { 4559 },
    [20] = { 10645, 1191, 4388 }, [25] = { 13289 },
    [30] = { 7734, 17202, 835, 2091 }, [35] = { 18904, 1399, 1402 },
    [40] = { 4945, 8348 }, [45] = { 221316 },
}
local labels = { MELEE = "Melee", DEAD = "Dead zone", MAX = "Max range",
    SNIPER = "Sniper Shot", OOR = "Out of range" }
local distanceKey = {}
for _, yards in ipairs(distances) do
    distanceKey[yards] = "Y" .. yards
    labels[distanceKey[yards]] = yards .. " yd"
end
ns.ST_RangeLabels = labels

local function Plain(value)
    if not issecretvalue(value) then return value end
end

local function KnownRange(spell)
    if not Plain(C_SpellBook.IsSpellKnown(spell)) then return end
    return Plain(C_Spell.IsSpellInRange(spell, "target"))
end

local spells = { 75, 1310785 } -- Auto Shot, Sniper Shot

local function Measure()
    if not Plain(UnitCanAttack("player", "target")) then return end
    local dead = UnitIsDeadOrGhost("target")
    if issecretvalue(dead) or dead then return end
    if Plain(C_SwingTimer.IsTargetWithinSwingRange(Enum.PlayerSwingType.MainHand)) then return "MELEE" end

    local bound, previousBandKnown
    -- The attackable-target check above also permits hostile item checks in combat.
    for _, yards in ipairs(distances) do
        local tested = false
        for _, id in ipairs(items[yards]) do
            local within = Plain(C_Item.IsItemInRange(id, "target"))
            if within then bound = yards; break end
            if within == false then tested = true end
        end
        if bound then break end
        previousBandKnown = tested
    end
    if bound and bound <= 35 then
        if bound <= 20 and KnownRange(75) == false then return "DEAD" end
        local key = distanceKey[bound]
        if previousBandKnown == false then return key, "<= " .. labels[key] end
        return key
    end
    local checked = bound ~= nil
    for _, spell in ipairs(spells) do
        local within = KnownRange(spell)
        if within ~= nil then checked = true end
        if within then
            local band = spell == 1310785 and "SNIPER" or "MAX"
            if bound then
                local label = labels[distanceKey[bound]]
                return band, previousBandKnown and label or "<= " .. label
            end
            local info = C_Spell.GetSpellInfo(spell)
            local limit = info and Plain(info.maxRange)
            return band, limit and limit > 0 and ("<= " .. limit .. " yd") or "-"
        end
    end
    if checked or not InCombatLockdown() then return "OOR" end
end

local readout, applyStyle
local unlockKey = "ERB_RangeBand"
local function place(cfg)
    if not readout then return end
    if EllesmereUI._TryOverrideAnchor and EllesmereUI._TryOverrideAnchor(unlockKey, readout) then return end
    readout:ClearAllPoints()
    readout:SetPoint(cfg.rangePoint or "CENTER", UIParent, cfg.rangeRelPoint or "CENTER",
        cfg.rangeX or 1, cfg.rangeY or -24.5)
end

function ns.ST_MakeRangeUnlockElement(MK, settings)
    return MK({
        key = unlockKey, label = "Hunter Range Indicator", group = "Resource Bars", order = 509,
        getFrame = function() return readout end,
        getSize = function() local c = settings(); return c.rangeWidth or 110, c.rangeHeight or 25 end,
        isHidden = function()
            local c = settings()
            return not c.showRangeBands
        end,
        savePos = function(_, point, relPoint, x, y)
            if not point then return end
            local c = settings()
            c.rangePoint, c.rangeRelPoint = point, relPoint or point
            c.rangeX, c.rangeY = x, y
            if not EllesmereUI._unlockActive then place(c) end
        end,
        loadPos = function()
            local c = settings()
            return { point = c.rangePoint or "CENTER", relPoint = c.rangeRelPoint or "CENTER",
                x = c.rangeX or 1, y = c.rangeY or -24.5 }
        end,
        clearPos = function()
            local c = settings()
            c.rangePoint, c.rangeRelPoint, c.rangeX, c.rangeY = nil, nil, 1, -24.5
        end,
        applyPos = function() place(settings()) end,
        setWidth = function(_, w)
            local c = settings()
            c.rangeWidth = math.max(30, math.min(800, w))
            if readout then readout:SetWidth(c.rangeWidth) end
        end,
        setHeight = function(_, h)
            local c = settings()
            c.rangeHeight = math.max(8, math.min(100, h))
            if readout then readout:SetHeight(c.rangeHeight) end
        end,
    })
end

function ns.ST_ShowRangeBands(enabled, config)
    if enabled and not readout then
        for _, distance in ipairs(distances) do
            for _, item in ipairs(items[distance]) do C_Item.RequestLoadItemDataByID(item) end
        end
        readout = CreateFrame("Frame", "ERB_TargetRangeBandFrame", UIParent)
        local badge = ns.ST_CreateRangeRow(readout)
        badge:Hide()
        local ticker, previous, previousText
        local currentConfig
        local refresh
        applyStyle = function(cfg)
            currentConfig = cfg
            if not EllesmereUI._unlockActive or not readout:GetPoint() then place(cfg) end
            local w, h = cfg.rangeWidth or 110, cfg.rangeHeight or 25
            readout:SetSize(w, h)
            readout:SetFrameStrata(cfg.frameStrata or "MEDIUM")
            ns.ST_StyleRangeRow(badge, cfg, w, h)
            previous = nil
            badge:Hide()
            if readout:IsShown() then refresh() end
        end
        refresh = function()
            local band, text = Measure()
            if not band and EllesmereUI._unlockActive then band = "Y35" end
            text = text or labels[band]
            if band == previous and text == previousText then return end
            previous, previousText = band, text
            if band then
                badge._tag:SetText(text)
                ns.ST_UpdateRangeColor(badge, currentConfig, band)
                badge:Show()
            else
                badge:Hide()
            end
        end
        local function stopTicker()
            if ticker then ticker:Cancel(); ticker = nil end
        end
        local function reset()
            previous = nil
            badge:Hide()
            refresh()
            if UnitExists("target") then
                if not ticker then ticker = C_Timer.NewTicker(0.05, refresh) end
            else
                stopTicker()
            end
        end
        readout:SetScript("OnShow", function(self)
            self:RegisterEvent("PLAYER_TARGET_CHANGED")
            reset()
        end)
        readout:SetScript("OnHide", function(self) stopTicker(); self:UnregisterAllEvents() end)
        readout:SetScript("OnEvent", reset)
        readout:Hide()
    end
    if enabled then applyStyle(config) end
    if readout then readout:SetShown(enabled == true) end
end
