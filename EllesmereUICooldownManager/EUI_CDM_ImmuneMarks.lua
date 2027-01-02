if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_CDM_ImmuneMarks.lua -- Show Immune Indicator (global, off by default).
--
--  Cooldown and utility icons whose spell does nothing to the target's creature
--  type: dimmed with a "no" sign when it cannot be cast on that type, an amber one
--  when the type is usually immune to it. Rules: EUI_CDM_ImmuneRules.lua.
-------------------------------------------------------------------------------
local _, ns = ...

local IsSecret = EllesmereUI.IsSecret
local band = bit.band

local MAX_TYPE = 15
local ALL_TYPES = 2 ^ MAX_TYPE - 1
local MARK_LEVEL = 17 -- above the glows (+16), below the raised countdown (+18)
local CELL_GAP = 2
local SIGN = "Interface\\PaperDollInfoFrame\\UI-GearManager-LeaveItem-Transparent"
local LIKELY = "Interface\\AddOns\\EllesmereUI\\media\\immune-likely.png"

local on = false
local showBlocked, showLikely = true, true
local size, dim, corner = 0.45, 0.20, "TOPRIGHT"
local listener
local shown = {}
local pass = 0
local style = 0 -- bumped by every settings read

function ns.ImmuneMasks(spellID)
    local allowed = ns.IMMUNE_TARGET_ONLY[spellID]
    local blocked = allowed and ALL_TYPES - band(ALL_TYPES, allowed) or 0
    local types = ns.IMMUNE_EFFECT_TYPES[ns.IMMUNE_EFFECT[spellID]] or 0
    return blocked, band(types, ALL_TYPES - blocked)
end

function ns.ImmuneMarkFor(blocked, probable, typeID)
    if type(typeID) ~= "number" or typeID < 1 or typeID > MAX_TYPE then return end
    local flag = 2 ^ (typeID - 1)
    if band(blocked, flag) ~= 0 then return "blocked" end
    if band(probable, flag) ~= 0 then return "immune" end
end

-- nil without a living, attackable target; the type itself may be secret.
local function TargetType()
    local exists = UnitExists("target")
    if IsSecret(exists) or not exists then return end
    local attackable = UnitCanAttack("player", "target")
    if IsSecret(attackable) or not attackable then return end
    local dead = UnitIsDeadOrGhost("target")
    if IsSecret(dead) or dead then return end
    local _, typeID = UnitCreatureType("target")
    return typeID
end

-- The launch raid bosses of WoW Forever have no damage immunities (Blizzard, 2026-12); an unknown rank counts as one.
local function TargetIsRaidBoss()
    local class = UnitClassification("target")
    return IsSecret(class) or class == "worldboss"
end

local function NewCell(clip)
    local cell = CreateFrame("Frame", nil, clip)
    cell:EnableMouse(false)
    cell.shade = cell:CreateTexture(nil, "ARTWORK")
    cell.shade:SetAllPoints()
    cell.sign = cell:CreateTexture(nil, "OVERLAY")
    cell.sign:SetTexture(SIGN)
    cell.likely = cell:CreateTexture(nil, "OVERLAY")
    cell.likely:SetTexture(LIKELY)
    return cell
end

local function PlaceSymbol(symbol, px)
    if corner == "NONE" then return end
    symbol:SetSize(px, px)
    symbol:ClearAllPoints()
    symbol:SetPoint(corner)
end

-- The mask the icon's art is cut to, nil for a square one.
local function IconMask(icon)
    local fc = ns._ecmeFC[icon]
    local round = fc.auraRound
    if round and round.on then return round.mask end
    local shape = fc.shapeApplied and fc.shapeName
    if shape and shape ~= "none" and shape ~= "cropped" then return fc.shapeMask end
    if ns.CdmBlizzIcons and ns.CdmBlizzIcons() then return ns.CdmBlizzIconMask(icon) end
end

local function SyncMask(cell, mask)
    if cell.mask == mask then return end
    if cell.mask then cell.shade:RemoveMaskTexture(cell.mask) end
    if mask then cell.shade:AddMaskTexture(mask) end
    cell.mask = mask
end

local function StyleCell(cell, kind, w, h, mask)
    -- A centered symbol has the whole icon to itself; the root enlarges it but never past the icon.
    local px = math.min(w, h) * (corner == "CENTER" and size ^ (1 / 3) or size)
    cell:SetSize(w, h)
    SyncMask(cell, mask)
    cell.shade:SetColorTexture(0, 0, 0, dim)
    PlaceSymbol(cell.sign, px)
    PlaceSymbol(cell.likely, px)
    local symbols = corner ~= "NONE"
    -- Without its sign, a likely immune spell is dimmed: nothing else would mark it.
    cell.shade:SetShown(kind == "blocked" or not symbols)
    cell.sign:SetShown(symbols and kind == "blocked")
    cell.likely:SetShown(symbols and kind == "immune")
    cell:Show()
end

local function EnsureMark(icon, fd)
    local m = fd.immuneMark
    if not m then
        local clip = CreateFrame("Frame", nil, icon)
        clip:SetAllPoints(icon)
        clip:SetClipsChildren(true)
        clip:EnableMouse(false)
        m = { clip = clip, plain = NewCell(clip) }
        m.plain:SetPoint("TOPLEFT", clip, "TOPLEFT")
        fd.immuneMark = m
    end
    m.level = icon:GetFrameLevel() + MARK_LEVEL
    m.clip:SetFrameLevel(m.level - 1)
    return m
end

-- A secret type is never read: it sets the fill of an invisible bar, and the
-- fill carries that type's cell into the clipped icon area.
local function PaintSecret(m, blocked, probable, typeID, w, h, mask)
    if not m.ruler then
        local ruler = CreateFrame("StatusBar", nil, m.clip)
        ruler:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        ruler:SetMinMaxValues(0, MAX_TYPE + 1)
        ruler:SetReverseFill(true)
        ruler:SetAlpha(0)
        ruler:EnableMouse(false)
        m.ruler, m.cells = ruler, {}
    end
    -- Same rules, size, mask, level and settings: only the type can differ.
    if m.style == style and m.blocked == blocked and m.probable == probable
       and m.w == w and m.h == h and m.mask == mask and m.cellLevel == m.level then
        m.ruler:SetValue(typeID)
        return
    end
    m.style, m.blocked, m.probable, m.w, m.h, m.mask, m.cellLevel = style, blocked, probable, w, h, mask, m.level
    local step = w + CELL_GAP
    m.ruler:SetSize((MAX_TYPE + 1) * step, h)
    m.ruler:SetPoint("TOPRIGHT", m.clip, "TOPRIGHT", CELL_GAP, 0)
    local fill = m.ruler:GetStatusBarTexture()
    for id = 1, MAX_TYPE do
        local kind = ns.ImmuneMarkFor(blocked, probable, id)
        local cell = m.cells[id]
        if kind then
            if not cell then cell = NewCell(m.clip); m.cells[id] = cell end
            StyleCell(cell, kind, w, h, mask)
            cell:SetFrameLevel(m.level)
            cell:ClearAllPoints()
            cell:SetPoint("TOPLEFT", fill, "TOPLEFT", (id - 1) * step, 0)
        elseif cell then
            cell:Hide()
        end
    end
    m.ruler:SetValue(typeID)
    m.ruler:Show()
    m.plain:Hide()
end

local function PaintPlain(m, kind, w, h, mask)
    if m.ruler and m.style then
        m.style = nil
        m.ruler:Hide()
        for _, cell in pairs(m.cells) do cell:Hide() end
    end
    StyleCell(m.plain, kind, w, h, mask)
    m.plain:SetFrameLevel(m.level)
end

local function Paint(icon, typeID, secret, boss)
    local fc, fd = ns._ecmeFC[icon], ns._hookFrameData[icon]
    if not (fc and fd) or fc.isHostedBuff or fc.replacesCd then return end
    local sid = fc.spellID
    if type(sid) ~= "number" or sid <= 0 then return end
    local live = C_SpellBook.FindSpellOverrideByID(sid)
    if live and not IsSecret(live) and live > 0 then sid = live end
    local blocked, probable = ns.ImmuneMasks(sid)
    if not showBlocked then blocked = 0 end
    if boss or not showLikely then probable = 0 end
    if blocked == 0 and probable == 0 then return end
    local kind = not secret and ns.ImmuneMarkFor(blocked, probable, typeID)
    if not secret and not kind then return end
    local w, h = icon:GetSize()
    if IsSecret(w) or IsSecret(h) or w <= 0 or h <= 0 then return end
    local m, mask = EnsureMark(icon, fd), IconMask(icon)
    if secret then
        PaintSecret(m, blocked, probable, typeID, w, h, mask)
    else
        PaintPlain(m, kind, w, h, mask)
    end
    m.clip:Show()
    m.pass = pass
    shown[m] = true
end

local function FollowsTarget(barKey, bd)
    if not bd or (bd.barType ~= "cooldowns" and bd.barType ~= "utility") then return false end
    return barKey ~= ns.FOCUSKICK_BAR_KEY or ns.GetFocusKickUnit() == "target"
end

local function Repaint()
    pass = pass + 1
    local typeID
    if on then typeID = TargetType() end
    local secret = IsSecret(typeID)
    -- 12.2 UNTAGGED [UnitCreatureType]: its ID carries no Scalar, so a bar refuses a
    -- hidden one: no marks there. Once a build grants it, delete this branch.
    if EllesmereUI.IS_122 == true and secret
       and not EllesmereUI.SecretTakes("UnitCreatureType", "Scalar", typeID) then
        typeID, secret = nil, false
    end
    if secret or typeID then
        local boss = TargetIsRaidBoss()
        for barKey, icons in pairs(ns.cdmBarIcons) do
            if FollowsTarget(barKey, ns.barDataByKey[barKey]) then
                for _, icon in ipairs(icons) do Paint(icon, typeID, secret, boss) end
            end
        end
    end
    for m in pairs(shown) do
        if m.pass ~= pass then
            m.clip:Hide()
            shown[m] = nil
        end
    end
end

-- After a placement pass: at once, which settles a repaint still queued.
local queued = false
function ns.CDM_ImmuneMarksPlaced()
    queued = false
    if on then Repaint() end
end

-- After a relayout outside that pass, and for spell overrides, which come in
-- bursts: one repaint on the next frame.
local function Flush()
    if queued then ns.CDM_ImmuneMarksPlaced() end
end
function ns.CDM_QueueImmuneMarks()
    if queued or not on then return end
    queued = true
    C_Timer.After(0, Flush)
end

function ns.RefreshImmuneMarks()
    local p = ns.ECME.db and ns.ECME.db.profile
    local c = p and p.cdmBars
    local was = on
    on = (c and c.immuneMarks) == true
    style = style + 1
    if on then
        -- Retail has only the first case, so its options do not offer the pair.
        showBlocked = not EllesmereUI.IS_FOREVER or c.immuneMarkBlocked ~= false
        showLikely = c.immuneMarkLikely ~= false
        size = (c.immuneMarkSize or 45) / 100
        dim = (c.immuneMarkDim or 20) / 100
        corner = c.immuneMarkCorner or "TOPRIGHT"
        if not listener then
            listener = CreateFrame("Frame")
            listener:SetScript("OnEvent", Repaint)
        end
        listener:RegisterEvent("PLAYER_TARGET_CHANGED")
        listener:RegisterUnitEvent("UNIT_FLAGS", "target")
        listener:RegisterUnitEvent("UNIT_FACTION", "target")
        listener:RegisterUnitEvent("UNIT_MODEL_CHANGED", "target")
    elseif listener then
        listener:UnregisterAllEvents()
    end
    if on or was then Repaint() end
end
