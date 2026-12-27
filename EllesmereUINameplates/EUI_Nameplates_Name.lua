if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
-------------------------------------------------------------------------------
--  EUI_Nameplates_Name.lua
--
--  NameplateFrame: name, classification, Quest Objective Text, faction, raid
--  icon, target and hover extras.
--  Reads the earlier nameplate files through ns and ns._npInternals.
-------------------------------------------------------------------------------
local _, ns = ...
local I = ns._npInternals
-- EllesmereUINameplates.lua or an earlier nameplate file failed to load.
if not I or I.broken then return end
I.broken = true

local ipairs, type = ipairs, type
local PP = EllesmereUI.PP
local UnitName = UnitName
local UnitIsUnit = UnitIsUnit
local UnitClassification = UnitClassification
local GetRaidTargetIndex, SetRaidTargetIconTexture = GetRaidTargetIndex, SetRaidTargetIconTexture

local defaults, GetNPOutline, HP_BAR_SLOTS = I.defaults, I.GetNPOutline, I.HP_BAR_SLOTS
local SetFSFont, EstimateHealthTextWidth = I.SetFSFont, I.EstimateHealthTextWidth
local GetAuraSlotOffsets, GetClassificationSlot = I.GetAuraSlotOffsets, I.GetClassificationSlot
local GetDebuffYOffset, GetHealthBarWidth = I.GetDebuffYOffset, I.GetHealthBarWidth
local GetHideEnemyNameWhileCasting = I.GetHideEnemyNameWhileCasting
local GetNameYOffset, GetRaidMarkerPos = I.GetNameYOffset, I.GetRaidMarkerPos
local GetRaidMarkerSize, GetRareEliteIconSize = I.GetRaidMarkerSize, I.GetRareEliteIconSize
local GetShowCastIcon, GetShowClassPower = I.GetShowCastIcon, I.GetShowClassPower
local GetSideAuraXOffset, GetSlotOffsets = I.GetSideAuraXOffset, I.GetSlotOffsets
local GetTextSlot, GetTextSlotOffsets = I.GetTextSlot, I.GetTextSlotOffsets
local GetTextSlotSize, IsBorderEnabled = I.GetTextSlotSize, I.IsBorderEnabled
local PositionArrowsOutsideAuras, EnsureArrows = I.PositionArrowsOutsideAuras, I.EnsureArrows
local EnsureGlow, EnsureTargetHighlight = I.EnsureGlow, I.EnsureTargetHighlight
local EnsureClassPowerPips = I.EnsureClassPowerPips
local GetClassPowerTopPush = I.GetClassPowerTopPush
local HideClassPowerOnPlate = I.HideClassPowerOnPlate
local UpdateClassPowerOnPlate, NameplateFrame = I.UpdateClassPowerOnPlate, I.NameplateFrame

local classPowerType
I.classPowerTypeSetters[#I.classPowerTypeSetters + 1] = function(v) classPowerType = v end
local p
I.profileSetters[#I.profileSetters + 1] = function(v) p = v end
-- Relaxed Animations (EllesmereUI_Motion.lua); nil while the feature is off.
local M
EllesmereUI.Motion.setters[#EllesmereUI.Motion.setters + 1] = function(v) M = v end

function NameplateFrame:UpdateName()
    local unit = self.unit
    if not unit then return end
    if self.nameplate then
        local actualUnit = self.nameplate.namePlateUnitToken
        if actualUnit and actualUnit ~= unit then
            self.unit = actualUnit
            unit = actualUnit
            -- Occupant changed: nil the absorb lean-gate flag so the next health
            -- paint takes the full absorb path for the new unit; the cached max
            -- belongs to the old unit, drop it too.
            self._absorbHidden = nil
            -- Color Casting Enemies remembers the mob, not the plate.
            if self._castSeen ~= nil then ns.NP_ResetCastKind(self) end
            -- Repaint target/hover styling for the new occupant so the old one's
            -- paint cannot stick; mirrors the UpdateHealthValues swap.
            -- ApplyTarget re-owns the shared target-plate cache as a side effect.
            -- The new occupant's type scale first: ApplyTarget ends in ApplyScale.
            if ns._typeScaleOn then self:UpdateTypeScale() end
            ns.ClearHoverExtras(self)
            self:ApplyTarget()
            self._maxHPValid = nil
            if ns._npTgtTexts or self._totEv then self:SyncToT(actualUnit) end
        end
    end
    -- Standalone level renders on its own FontString and can share the plate with a
    -- name-family slot. Refreshed here (plate acquire/unit swap) so pooled reuse never stales.
    -- Plain text: its color is the slot's Text Coloring mode (font string color).
    if self.levelText and self.levelText:IsShown() then
        self.levelText:SetText(ns.GetUnitLevelText(unit))
    end
    -- Classic WoW UI: the level in the vanilla border's plate.
    if self._classicLevel then ns.NP_UpdateClassicLevel(self) end
    -- WoW Forever: the level in the box right of the bar.
    if self._fvLevelBox then ns.NP_UpdateForeverLevel(self) end
    -- The slotted name-family variant decides what renders: name or a level+name
    -- combo (in the slot's materialized part colors). A nil slot keeps the plain-name
    -- write (RefreshNamePosition hides it).
    local slot = ns.FindNameSlot()
    local el = slot and GetTextSlot(slot) or "enemyName"
    local name = EllesmereUI.WithSurname(UnitName(unit))
    if type(name) == "string" then
        name = ns.NP_FormatName(name, slot, unit)  -- the slot's Name Format
        ns.SetNameElementText(self.name, el, name, unit, slot, el == "nameLevel" and self._nameCapW or nil)
        -- Debuff coloring's Color Name copies follow the text (RefreshNamePosition
        -- passes it on too).
        if p and p.nameRaidMarkerEnabled == true then
            self:RefreshNamePosition(true)
        elseif ns.DebuffColors_NameChanged then
            ns.DebuffColors_NameChanged(self)
        end
    end
    -- Custom texts: name, level and target follow the unit.
    self:PaintCustomTexts()
    self:SyncClassPowerPush()
end
-- Name | Level: the text again for a new name box (UpdateNameWidth), with its name cut
-- to fit; the debuff color copy follows it.
function NameplateFrame:WriteNameLevelText(slot)
    local unit = self.unit
    local name = EllesmereUI.WithSurname(UnitName(unit))
    if type(name) ~= "string" then return end
    ns.SetNameElementText(self.name, "nameLevel", ns.NP_FormatName(name, slot, unit), unit, slot, self._nameCapW)
    if ns.DebuffColors_NameChanged then ns.DebuffColors_NameChanged(self) end
end
-- Places an icon of a Core Positions slot (the raid marker, the Elite/Rare and Quest
-- indicators, the Quest Objective Text, the faction badge; sz: its height) by the slot's
-- own rule: centred
-- above the bar at Top, beside the bar at Left and Right (past the cast icon where the two
-- meet), on the bar's top corners (lift: the raid marker sits on the corner, the indicators
-- 2 up; above the corner's Top Left / Top Right text while it shows one), under the cast bar
-- at Bottom.
-- The Core Positions chain (ns.NP_CoreChain) places the first shown element of a shared
-- slot with it too.
local function PlaceNativeSlotIcon(plate, f, pos, xOff, yOff, lift, sz)
    local cpPush = GetClassPowerTopPush(plate)
    f:ClearAllPoints()
    if pos == "top" then
        PP.Point(f, "BOTTOM", plate.health, "TOP", xOff, GetDebuffYOffset() + cpPush + yOff)
    elseif pos == "left" then
        local iconPush = ns.NP_SideIconPush(plate, "left", yOff, sz)
        PP.Point(f, "RIGHT", plate.health, "LEFT", -GetSideAuraXOffset() - iconPush + xOff, yOff)
    elseif pos == "right" then
        local iconPush = ns.NP_SideIconPush(plate, "right", yOff, sz)
        PP.Point(f, "LEFT", plate.health, "RIGHT", GetSideAuraXOffset() + iconPush + xOff, yOff)
    elseif pos == "topleft" then
        PP.Point(f, "BOTTOMLEFT", plate.health, "TOPLEFT", xOff,
            lift + cpPush + ns.NP_TopCornerLift("topleft") + yOff)
    elseif pos == "topright" then
        PP.Point(f, "BOTTOMRIGHT", plate.health, "TOPRIGHT", xOff,
            lift + cpPush + ns.NP_TopCornerLift("topright") + yOff)
    elseif pos == "bottom" then
        -- Below the cast bar, centered (the aura slots' "bottom" convention).
        PP.Point(f, "TOP", plate.cast, "BOTTOM", xOff, -2 + yOff)
    end
end
local function PlaceIndependentSlotIcon(plate, f, pos, xOff, yOff, lift, sz)
    if not plate._npIndependentPositions then
        return PlaceNativeSlotIcon(plate, f, pos, xOff, yOff, lift, sz)
    end
    local kind = f == plate.raidFrame and "raidMarker" or f == plate.classFrame and "rareIndicator"
        or f == plate.questFrame and "questIndicator" or f == plate.questTextFrame and "questText"
        or f == plate.factionFrame and "factionIndicator" or nil
    local E, db = ns.NP_ElementPositions, ns.NP_GetProfile()
    if not E.Anchors.PlaceRegion(plate, f, kind, db) then
        E.PlaceCoreIndicator(plate.health, f, E.ActiveCoreSlot(db, kind) or pos, kind, db, lift)
    end
end

local PlaceSlotIcon = PlaceNativeSlotIcon
ns.NP_PlaceSlotIcon = PlaceNativeSlotIcon
function ns.NP_SetIndependentSlotIcons(active)
    PlaceSlotIcon = active and PlaceIndependentSlotIcon or PlaceNativeSlotIcon
    ns.NP_PlaceSlotIcon = PlaceSlotIcon
end
-- Whether the player is in a dungeon, raid, battleground or arena: there each Core Positions
-- quest and rare element shows only while its own Show In Instances allows it.
local function InInstance()
    local _, iType = GetInstanceInfo()
    return iType == "party" or iType == "raid" or iType == "pvp" or iType == "arena"
end
-- The Elite/Rare Indicator (plate.classFrame: the elite and rare marks) and the Quest
-- Indicator (plate.questFrame: the quest icon on a quest mob, built on first show) are two
-- elements of one slot. Each shows while its box is checked and, in an instance, its Show In
-- Instances is on, at its own size (_npSz: the chain, the name width and the faction badge
-- read it). A mob that is both shows both: the slot's chain (ns.NP_CoreChain) lays them out
-- side by side in the slot's order.
local function EliteRareAtlas(unit)
    local c = UnitClassification(unit)
    -- Classic WoW UI carries elite rank in the plate's own art, so the indicator marks
    -- RARITY alone there: a plain elite shows nothing, and a rare elite takes the rare mark
    -- rather than the elite one.
    if ns.NP_Classic() then
        if c == "rare" or c == "rareelite" then return "nameplates-icon-rareelite" end
        return nil
    end
    if c == "elite" or c == "worldboss" then return "nameplates-icon-elite-gold" end
    if c == "rareelite" then return "nameplates-icon-elite-silver" end
    if c == "rare" then return "nameplates-icon-rareelite" end
    return nil
end
-- The indicator a riding faction badge (Rare/Quest + Faction) stacks behind: the elite/rare
-- mark, else the quest icon; nil while neither shows.
function ns.NP_RideFrame(plate)
    local f = plate.classFrame
    if f:IsShown() then return f end
    f = plate.questFrame
    if f and f:IsShown() then return f end
    return nil
end
function NameplateFrame:UpdateClassification()
    if not self.unit then return end
    local slot = GetClassificationSlot()
    local qf = self.questFrame
    if slot == "none" then
        self.classFrame:Hide()
        if qf then qf:Hide() end
        self:UpdateNameWidth()
        return
    end
    local inInstance = InInstance()
    local cxOff, cyOff = GetAuraSlotOffsets("classification")
    -- Quest Indicator. Off: no quest scan.
    if ns.NP_QuestIconOn() and (not inInstance or ns.NP_ShowInInstances("quest"))
        and ns.IsQuestMob(self.unit) then
        if not qf then
            -- The Elite/Rare Indicator's tier, born in the plate's aspect holder like the
            -- other slot icons (PlatePool, coreHost), so a Core Positions chain can anchor
            -- it to an aura row.
            qf = CreateFrame("Frame", nil, self.coreHost or self)
            qf:SetFrameStrata(ns.GetSlotRaiseStrata(slot) and "HIGH" or "MEDIUM")
            qf:SetFrameLevel(self.health:GetFrameLevel() + 3)
            local icon = qf:CreateTexture(nil, "ARTWORK")
            icon:SetAllPoints()
            icon:SetAtlas("Crosshair_Quest_64")
            self.questFrame = qf
        end
        local sz = ns.NP_ElementSize("quest")
        qf._npSz = sz
        PP.Size(qf, sz, sz)
        PlaceSlotIcon(self, qf, slot, cxOff, cyOff, 2, sz)
        qf:Show()
    elseif qf then
        qf:Hide()
    end
    -- Elite/Rare Indicator (the WoW Forever look starts with it off, NP_SeedForever).
    local atlas
    if not (p and p.classificationHideRare) and (not inInstance or ns.NP_ShowInInstances("rare")) then
        atlas = EliteRareAtlas(self.unit)
    end
    local cf = self.classFrame
    if atlas then
        -- The texture keeps its art across pool recycles, so the memo never goes stale.
        if cf._npAtlas ~= atlas then
            self.class:SetAtlas(atlas)
            cf._npAtlas = atlas
        end
        local sz = GetRareEliteIconSize()
        cf._npSz = sz
        PP.Size(cf, sz, sz)
        PlaceSlotIcon(self, cf, slot, cxOff, cyOff, 2, sz)
        cf:Show()
    else
        cf:Hide()
    end
    self:UpdateNameWidth()
end
-- "Rare/Quest + Faction": the faction badge's step-aside depends on whether an
-- indicator shows, and some passes (quest objective refreshes) redraw only the
-- indicators, so re-place the badge after every classification pass. The Quest
-- Objective Text follows every classification pass too (quest refreshes, plate setup).
NameplateFrame._UpdateClassificationBase = NameplateFrame.UpdateClassification
function NameplateFrame:UpdateClassification()
    self:_UpdateClassificationBase()
    if p and p.classificationIncludeFaction then self:UpdateFaction() end
    local slot = GetClassificationSlot()
    -- Its own chain pass is this one's when the two share the slot.
    self:UpdateQuestText(slot)
    -- Elements sharing the slot follow the indicators' show, hide and move, and the two
    -- indicators stand side by side where a mob shows both.
    if ns.NP_CoreChain then ns.NP_CoreChain(self, slot) end
end

-- Quest Objective Text: a Core Positions element of its own (its slot ns.NP_GetQuestTextSlot).
-- On a quest mob it shows the objective's progress (2/6, 40%) as plain verified text; with no
-- readable count it shows the quest icon instead, unless the Quest Indicator is on (one quest
-- icon per plate). Frames: plate.questTextFrame (built on first show, so nothing exists for a
-- player who never turns it on), plate.questText and plate.questTextIcon; the frame is sized
-- to what it shows (_npW x _npSz) and placed like the slot's icons. The text is measured on a
-- font string of the module's own, outside every plate, and only when the text, its size, its
-- font or its outline moved. chainedBy: the slot whose chain pass follows this call.
local QT = {}
local function QuestTextMeasure(text, size, font, outline)
    local fs = QT.fs
    if not fs then
        local host = CreateFrame("Frame", nil, UIParent)
        host:Hide()
        fs = host:CreateFontString(nil, "OVERLAY")
        QT.fs = fs
    end
    if QT.size ~= size or QT.font ~= font or QT.outline ~= outline then
        SetFSFont(fs, size, outline)
        QT.size, QT.font, QT.outline = size, font, outline
    end
    fs:SetText(text)
    local w, h = fs:GetStringWidth(), fs:GetStringHeight()
    if not (w and w > 0) then w = size * 0.6 * #text end
    if not (h and h > 0) then h = size end
    return math.ceil(w), math.ceil(h)
end
local function QuestTextTypeIconHide(self)
    local f = self.questTextFrame
    local icon = self.questTextTypeIcon
    if icon and icon:IsShown() then icon:Hide() end
    if f and f._qtTypeIconOn then
        self.questText:ClearAllPoints()
        self.questText:SetPoint("CENTER", f, "CENTER", 0, 0)
        f._qtTypeIconOn = nil
    end
end
-- The objective type icon's art per Icon Style: texture and per-side crop. A missing entry
-- is the quest atlas.
local QT_TYPE_ART = {
    blizzard = {
        monster = { "Interface\\Icons\\INV_Sword_04", 0 },
        item    = { "Interface\\Icons\\INV_Misc_Bag_08", 0 },
    },
    eui = {
        monster = { "Interface\\AddOns\\EllesmereUI\\media\\icons\\eui-skull.png", 0.125 },
        item    = { "Interface\\AddOns\\EllesmereUI\\media\\micromenu\\menu-bags.png", 0 },
        generic = { "Interface\\AddOns\\EllesmereUI\\media\\micromenu\\menu-quests.png", 0 },
    },
}
function ns.NP_QuestTypeIconArt(tex, art, style)
    local a = (QT_TYPE_ART[style] or QT_TYPE_ART.blizzard)[art]
    if a then
        local c = a[2]
        tex:SetTexture(a[1])
        tex:SetTexCoord(c, 1 - c, c, 1 - c)
    else
        -- SetAtlas keeps an earlier SetTexCoord (the skull's crop) unless told to reset it.
        tex:SetTexCoord(0, 1, 0, 1)
        tex:SetAtlas("Crosshair_Quest_64", false, nil, true)
    end
end
-- The objective type icon beside the count: its size follows the text size and Icon Scale, 2 px
-- right of the count (left of it when left is true). Returns the element's width and height, the
-- count's x offset from the frame's centre, the icon's left edge from the centre and the icon's
-- size. The options preview lays its sample out with the same function.
function ns.NP_QuestTypeIconLayout(counterW, counterH, fontSize, scale, left)
    local iconSize = math.max(8, math.floor(fontSize * 0.8 * scale / 100 + 0.5))
    local gap = 2
    local w, h = counterW + gap + iconSize, math.max(counterH, iconSize)
    if left then
        return w, h, (iconSize + gap) / 2, -w / 2, iconSize
    end
    return w, h, -((iconSize + gap) / 2), (counterW + gap - iconSize) / 2, iconSize
end
-- Hides the frame; the name width, the target arrows and the slot's other elements follow.
local function QuestTextHide(self, chainedBy)
    if self.questTextTypeIcon then QuestTextTypeIconHide(self) end
    local f = self.questTextFrame
    if not (f and f:IsShown()) then return end
    f:Hide()
    local last = self._qtSlot
    self:UpdateNameWidth()
    if last == "left" or last == "right" then PositionArrowsOutsideAuras(self) end
    if ns.NP_CoreChain and last and last ~= chainedBy then ns.NP_CoreChain(self, last) end
end
function NameplateFrame:UpdateQuestText(chainedBy)
    local slot = ns.NP_GetQuestTextSlot()
    local unit = self.unit
    if slot == "none" or not unit then
        QuestTextHide(self, chainedBy)
        return
    end
    if (InInstance() and not ns.NP_ShowInInstances("questtext")) or not ns.IsQuestMob(unit) then
        QuestTextHide(self, chainedBy)
        return
    end
    local text = ns.GetQuestObjectiveText(unit)
    local iconSz
    if not text then
        -- No readable count or percent: the quest icon, unless the Quest Indicator draws it.
        if ns.NP_QuestIconOn() then
            QuestTextHide(self, chainedBy)
            return
        end
        iconSz = ns.NP_ElementSize("quest", nil, slot)
    end
    local f = self.questTextFrame
    if not f then
        -- The faction badge's tier, born in the plate's aspect holder like the other slot
        -- icons (PlatePool, coreHost), so a Core Positions chain can anchor it to an aura row.
        f = CreateFrame("Frame", nil, self.coreHost or self)
        f:SetFrameStrata(ns.GetSlotRaiseStrata(slot) and "HIGH" or "MEDIUM")
        f:SetFrameLevel(self.health:GetFrameLevel() + 2)
        f:Hide()
        local fs = f:CreateFontString(nil, "OVERLAY")
        fs:SetPoint("CENTER", f, "CENTER", 0, 0)
        fs:SetJustifyH("CENTER")
        fs:SetJustifyV("MIDDLE")
        fs:SetWordWrap(false)
        fs:SetTextColor(1, 1, 1, 1)
        local icon = f:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        icon:SetAtlas("Crosshair_Quest_64")
        icon:Hide()
        self.questText, self.questTextIcon, self.questTextFrame = fs, icon, f
    end
    local w, h
    if text then
        local size, font, outline = ns.NP_QuestTextSize(), ns.GetFont(), GetNPOutline()
        local fs = self.questText
        -- Paint and measure only when the text or its font moved (the text is a verified
        -- plain string: SetFormattedText's "%s" is the secret-safe text path all the same).
        if f._qtText ~= text or f._qtSize ~= size or f._qtFont ~= font or f._qtOutline ~= outline then
            SetFSFont(fs, size, outline)
            fs:SetFormattedText("%s", text)
            f._qtW, f._qtH = QuestTextMeasure(text, size, font, outline)
            f._qtText, f._qtSize, f._qtFont, f._qtOutline = text, size, font, outline
        end
        w, h = f._qtW, f._qtH
        if p and p.showQuestObjectiveTypeIcon == true then
            local typeIcon = self.questTextTypeIcon
            if not typeIcon then
                typeIcon = f:CreateTexture(nil, "ARTWORK")
                typeIcon:SetAtlas("Crosshair_Quest_64")
                self.questTextTypeIcon = typeIcon
            end
            local objectiveType = ns.GetQuestObjectiveType(unit)
            local art = objectiveType == "monster" and "monster"
                or (objectiveType == "item" and "item" or "generic")
            local style = p.questObjectiveTypeIconStyle or "blizzard"
            if f._qtTypeIconArt ~= art or f._qtTypeIconStyle ~= style then
                ns.NP_QuestTypeIconArt(typeIcon, art, style)
                f._qtTypeIconArt, f._qtTypeIconStyle = art, style
            end
            local left = p.questObjectiveTypeIconSide == "left"
            local fullW, fullH, textX, iconX, iconSize = ns.NP_QuestTypeIconLayout(f._qtW, f._qtH, size,
                p.questObjectiveTypeIconScale or 100, left)
            -- Laid out again only when the count's width, the icon's size or its side moved.
            if not f._qtTypeIconOn or f._qtTypeIconCounterW ~= f._qtW or f._qtTypeIconW ~= iconSize
                or f._qtTypeIconLeft ~= left then
                fs:ClearAllPoints()
                fs:SetPoint("CENTER", f, "CENTER", textX, 0)
                typeIcon:ClearAllPoints()
                typeIcon:SetSize(iconSize, iconSize)
                typeIcon:SetPoint("LEFT", f, "CENTER", iconX, 0)
                f._qtTypeIconOn = true
                f._qtTypeIconCounterW, f._qtTypeIconW, f._qtTypeIconLeft = f._qtW, iconSize, left
            end
            typeIcon:Show()
            w, h = fullW, fullH
        elseif self.questTextTypeIcon then
            QuestTextTypeIconHide(self)
        end
        self.questTextIcon:Hide()
        fs:Show()
    else
        if self.questTextTypeIcon then QuestTextTypeIconHide(self) end
        w, h = iconSz, iconSz
        self.questText:Hide()
        self.questTextIcon:Show()
    end
    local lastW, lastSlot, wasShown = f._npW, self._qtSlot, f:IsShown()
    f._npW, f._npSz = w, h
    PP.Size(f, w, h)
    local xOff, yOff = GetSlotOffsets(slot)
    PlaceSlotIcon(self, f, slot, xOff, yOff, 2, h)
    self._qtSlot = slot
    f:Show()
    if not wasShown or lastW ~= w or lastSlot ~= slot then self:UpdateNameWidth() end
    -- A side slot pushes the target arrows out, like the classification icon.
    if (not wasShown or lastSlot ~= slot or lastW ~= w)
        and (slot == "left" or slot == "right" or lastSlot == "left" or lastSlot == "right") then
        PositionArrowsOutsideAuras(self)
    end
    -- Elements sharing the slot follow its show and move (and close up where it left).
    if ns.NP_CoreChain then
        if wasShown and lastSlot and lastSlot ~= slot and lastSlot ~= chainedBy then
            ns.NP_CoreChain(self, lastSlot)
        end
        if slot ~= chainedBy then ns.NP_CoreChain(self, slot) end
    end
end
-- Faction badge (Horde/Alliance): a Core Positions slot element, placed exactly like
-- the Rare/Quest indicator above. Which badge (if any) comes from ns.NP_FactionBadge,
-- shared with the friendly plates.
-- artOnly (the plate's own UNIT_FACTION): a badge already up in this slot only
-- needs its art checked; every layout input moves through a layout caller.
function NameplateFrame:UpdateFaction(artOnly)
    local slot = ns.NP_GetFactionSlot()
    local unit = self.unit
    -- Zero cost while the slot is None: no badge frame, no events.
    if unit and slot ~= "none" then
        -- Faction and PvP flag changes both arrive as UNIT_FACTION (the one event
        -- Blizzard's own unit frames repaint their PvP badge on).
        if self._factionEv ~= unit then
            self:RegisterUnitEvent("UNIT_FACTION", unit)
            self._factionEv = unit
        end
        if not self.factionFrame then
            -- Same indicator tier as the classification icon, one level below it, so
            -- a stacked Rare/Quest + Faction pair draws Rare/Quest on top. Born in the
            -- plate's aspect holder like the other slot icons (PlatePool, coreHost), so a
            -- Core Positions chain can anchor it to an aura row.
            local f = CreateFrame("Frame", nil, self.coreHost or self)
            f:SetFrameStrata(ns.GetSlotRaiseStrata(slot) and "HIGH" or "MEDIUM")
            f:SetFrameLevel(self.health:GetFrameLevel() + 2)
            f:Hide()
            -- The frame is the slot box; the art sits centred in it at its own
            -- proportions (EllesmereUI.FitFactionArt below).
            self.faction = f:CreateTexture(nil, "ARTWORK")
            self.faction:SetPoint("CENTER")
            self.factionFrame = f
        end
    elseif self._factionEv then
        self:UnregisterEvent("UNIT_FACTION")
        self._factionEv = nil
    end
    local atlas, dim
    if unit and slot ~= "none" then atlas, dim = ns.NP_FactionBadge(unit) end
    if not atlas then
        if self.factionFrame and self.factionFrame:IsShown() then
            self.factionFrame:Hide()
            self:UpdateNameWidth()
            -- A side-slot badge had pushed the target arrows out: pull them back in.
            if self._facSlot == "left" or self._facSlot == "right" then
                PositionArrowsOutsideAuras(self)
            end
            -- Elements sharing the slot close up.
            if ns.NP_CoreChain then ns.NP_CoreChain(self, slot) end
        end
        return
    end
    -- Repaint only when the art or the dim changes (inputs: faction, Icon Style, honor
    -- badge, dim). The texture keeps its art across pool recycles, so the memo never
    -- goes stale.
    local style = ns.NP_GetFactionStyle()
    local badge = EllesmereUI.FactionBadgeFor(style, unit)
    if self._facArt ~= atlas or self._facStyle ~= style or self._facBadge ~= badge then
        EllesmereUI.SetFactionArt(self.faction, style, atlas, badge)
        self._facArt, self._facStyle, self._facBadge = atlas, style, badge
    end
    if self._facDim ~= dim then
        self.faction:SetDesaturated(dim)
        self.faction:SetAlpha(dim and 0.6 or 1)
        self._facDim = dim
    end
    if artOnly and self._facSlot == slot and self.factionFrame:IsShown() then return end
    local fxOff, fyOff = GetSlotOffsets(slot)
    local sz = ns.NP_GetFactionIconSize()
    self.factionFrame._npSz = sz
    PP.Size(self.factionFrame, sz, sz)
    EllesmereUI.FitFactionArt(self.faction, sz)
    -- "Rare/Quest + Faction" with an indicator showing too (the elite/rare mark, else
    -- the quest icon): the faction badge stacks behind it, overlapping by 40% of the
    -- icon's current size (the indicators are a frame level above, so they draw on
    -- top); up, or down in the Bottom slot so it clears the cast bar.
    local ride = p and p.classificationIncludeFaction and ns.NP_RideFrame(self)
    if self._npIndependentPositions then
        PlaceSlotIcon(self, self.factionFrame, slot, fxOff, fyOff, 2, sz)
    elseif ride then
        local step = math.floor((ride._npSz or GetRareEliteIconSize()) * 0.6 + 0.5)
        if slot == "bottom" then step = -step end
        if ns.NP_CoreChained and ns.NP_CoreChained(slot) then
            -- Other elements share the slot: the pair is one member of its chain, so the
            -- badge rides the indicator wherever the chain puts it.
            self.factionFrame:ClearAllPoints()
            PP.Point(self.factionFrame, "BOTTOMLEFT", ride, "BOTTOMLEFT", 0, step)
        else
            PlaceSlotIcon(self, self.factionFrame, slot, fxOff, fyOff + step, 2, sz)
        end
    else
        PlaceSlotIcon(self, self.factionFrame, slot, fxOff, fyOff, 2, sz)
    end
    local wasShown = self.factionFrame:IsShown()
    local lastSlot = self._facSlot
    self._facSlot = slot
    self.factionFrame:Show()
    if not wasShown or lastSlot ~= slot then self:UpdateNameWidth() end
    -- A side-slot badge pushes the target arrows out, like the classification icon:
    -- re-flank them when it appears or moves into or out of a side slot.
    if (not wasShown or lastSlot ~= slot)
        and (slot == "left" or slot == "right" or lastSlot == "left" or lastSlot == "right") then
        PositionArrowsOutsideAuras(self)
    end
    -- Elements sharing the slot follow the badge's show and move.
    if ns.NP_CoreChain then ns.NP_CoreChain(self, slot) end
end
-- Whether a Core Positions slot sits at the Top name's height: Top or a top corner (Left,
-- Right and Bottom sit off the name's row). The options preview asks the same.
function ns.NP_OnNameRow(slot)
    return slot == "top" or slot == "topleft" or slot == "topright"
end
local OnNameRow = ns.NP_OnNameRow
-- The room a name has in the Top slot: the bar minus the raid marker, the Elite/Rare and
-- Quest indicators, the Quest Objective Text and the faction badge while they show on the name's
-- row, and minus the wider Top Left / Top Right text on each side (the name is centred
-- between them). The Top Custom text naming the unit takes it too (AddCustomText, then
-- UpdateNameWidth keeps it current).
local function TopNameWidth(self, barW)
    local nameW = barW - 2 * math.max(ns.NP_TopCornerTextWidth("textSlotTopLeft"),
        ns.NP_TopCornerTextWidth("textSlotTopRight"))
    if OnNameRow(GetRaidMarkerPos()) and self.raidFrame:IsShown() then
        nameW = nameW - 2 * (GetRaidMarkerSize() - 2) - 7
    end
    if OnNameRow(GetClassificationSlot()) then
        if self.classFrame:IsShown() then
            nameW = nameW - ((self.classFrame._npSz or GetRareEliteIconSize()) + 4)
        end
        local qi = self.questFrame
        if qi and qi:IsShown() then nameW = nameW - ((qi._npSz or GetRareEliteIconSize()) + 4) end
    end
    local qf = self.questTextFrame
    if qf and qf:IsShown() and OnNameRow(ns.NP_GetQuestTextSlot()) then
        nameW = nameW - ((qf._npW or 0) + 4)
    end
    -- Stacked behind an indicator ("Rare/Quest + Faction") it takes no extra width;
    -- alone it reserves its own.
    local stacked = p and p.classificationIncludeFaction and ns.NP_RideFrame(self)
    if self.factionFrame and self.factionFrame:IsShown() and not stacked
        and OnNameRow(ns.NP_GetFactionSlot()) then
        nameW = nameW - (ns.NP_GetFactionIconSize() + 4)
    end
    return nameW
end
ns.NP_TopNameWidth = TopNameWidth
function NameplateFrame:UpdateNameWidth()
    local barW = GetHealthBarWidth()
    -- Width % scales the computed (bar-derived) width; 100 = historical behaviour.
    local pct = (p and p.enemyNameWidthPct) or defaults.enemyNameWidthPct
    local nameSlot = ns.FindNameSlot()
    local nameMarkerReserve = self._nameRaidMarkerShown == true
        and (((p and p.nameRaidMarkerSize) or defaults.nameRaidMarkerSize or 14) + 3) or 0
    local cap   -- the name's box (nil: auto-sized)
    if nameSlot == "textSlotTop" then
        -- Above the bar: reserve a fixed slot for the inline raid marker.
        local nameW = TopNameWidth(self, barW) - nameMarkerReserve
        cap = math.max(nameW * pct / 100, 20)
        PP.Width(self.name, cap)
    elseif nameSlot == "textSlotBottomLeft" or nameSlot == "textSlotBottomRight"
        or nameSlot == "textSlotTopLeft" or nameSlot == "textSlotTopRight" then
        -- On a corner of the bar the name never truncates: no width box (auto-sized).
        self.name:SetWidth(0)
    elseif nameSlot then
        -- Inside the bar: estimate how much space health text occupies in
        -- opposing slots, then give the name everything that remains.
        local usedWidth = 0
        for _, key in ipairs(ns._npBarTextKeys) do
            if key ~= nameSlot then
                local el = GetTextSlot(key)
                if el == "custom" then
                    usedWidth = usedWidth + ns.NP_CustomWidth(key)
                elseif el ~= "none" and not ns.IsNameElement(el) then
                    usedWidth = usedWidth + EstimateHealthTextWidth(el)
                end
            end
        end
        local nameW = barW - usedWidth - nameMarkerReserve
        cap = math.max(nameW * pct / 100, 20)
        PP.Width(self.name, cap)
    else
        -- Name not in any slot, use minimal width
        PP.Width(self.name, math.max(barW * pct / 100, 20))
    end
    -- Name | Level cuts its name to fit the box (ns.NP_FitNameBeforeLevel): a new box
    -- writes that text again.
    if cap ~= self._nameCapW then
        self._nameCapW = cap
        if nameSlot and self.unit and GetTextSlot(nameSlot) == "nameLevel" then
            self:WriteNameLevelText(nameSlot)
        end
    end
    if self._cuTopName then
        local fs = self.customTop
        fs:SetWidth(math.max(TopNameWidth(self, barW) * ((p and p.textSlotTopWidthPct) or 100) / 100, 20))
        ns.ReflowFontString(fs)
    end
end
function NameplateFrame:ApplyNameVisibility()
    -- Zero cost when off: the name's shown state is owned by RefreshNamePosition;
    -- only override it (hide while the cast bar is up) when the feature is on.
    if not GetHideEnemyNameWhileCasting() then return end
    local hasNameSlot = ns.FindNameSlot() ~= nil
    local shown = hasNameSlot and not self.cast:IsShown()
    self.name:SetShown(shown)
    if self.nameRaidFrame then self.nameRaidFrame:SetShown(shown and self._nameRaidMarkerShown == true) end
    if ns.DebuffColors_NameChanged then ns.DebuffColors_NameChanged(self, true) end
end
-- The full-size cast icon (a cast-bar child) occupies its side-slot space only while a cast is
-- up, so its push is gated on the cast bar being shown (see ns.NP_FullIconPush). On every cast
-- show/hide, re-anchor the side elements it pushes (classification icon, faction badge, raid
-- marker, the side aura rows) and the target arrows, so they track the icon instead of sitting
-- shoved out by a phantom gap. Zero cost unless the full-size icon is enabled.
function NameplateFrame:RefreshCastIconSideReserve()
    if not (GetShowCastIcon() and ns.GetCastIconFullSize()) then return end
    self:UpdateClassification()
    if not (p and p.classificationIncludeFaction) then self:UpdateFaction() end
    self:UpdateRaidIcon()
    if ns.NPC_PlaceSideRows then ns.NPC_PlaceSideRows(self) end
    PositionArrowsOutsideAuras(self)
end

function NameplateFrame:RefreshNamePosition(localOnly)
    local nameSlot = ns.FindNameSlot()
    local nameYOff = GetNameYOffset()
    local nameMarkerShown
    local nameMarkerSize = (p and p.nameRaidMarkerSize) or defaults.nameRaidMarkerSize or 14
    if self.nameRaidFrame then
        local idx
        if p and p.nameRaidMarkerEnabled == true and nameSlot and self.unit then
            idx = GetRaidTargetIndex and GetRaidTargetIndex(self.unit)
        end
        if type(idx) == "nil" then
            self._nameRaidMarkerShown = nil
            self.nameRaidFrame:Hide()
        else
            SetRaidTargetIconTexture(self.nameRaid, idx)
            PP.Size(self.nameRaidFrame, nameMarkerSize, nameMarkerSize)
            self._nameRaidMarkerShown = true
            self.nameRaidFrame:Show()
            nameMarkerShown = true
        end
    end
    local nameMarkerReserve = nameMarkerShown and (nameMarkerSize + 3) or 0
    local nameStrata = (p and nameSlot and p[nameSlot .. "Strata"]) or "MEDIUM"
    self:UpdateNameWidth()
    self.name:ClearAllPoints()
    if nameSlot == "textSlotLeft" then
        local txOff, tyOff = GetTextSlotOffsets("textSlotLeft")
        SetFSFont(self.name, GetTextSlotSize("textSlotLeft"), GetNPOutline())
        self.name:SetParent(ns.SlotTextHost(self, nameSlot, nameStrata))
        PP.Point(self.name, "LEFT", self.health, "LEFT", 4 + txOff + nameMarkerReserve, tyOff)
        self.name:SetJustifyH("LEFT")
        self.name:Show()
    elseif nameSlot == "textSlotCenter" then
        local txOff, tyOff = GetTextSlotOffsets("textSlotCenter")
        SetFSFont(self.name, GetTextSlotSize("textSlotCenter"), GetNPOutline())
        self.name:SetParent(ns.SlotTextHost(self, nameSlot, nameStrata))
        self.name:SetPoint("CENTER", self.health, "CENTER", txOff + (nameMarkerReserve * 0.5), tyOff)
        self.name:SetJustifyH("CENTER")
        self.name:Show()
    elseif nameSlot == "textSlotRight" then
        local txOff, tyOff = GetTextSlotOffsets("textSlotRight")
        SetFSFont(self.name, GetTextSlotSize("textSlotRight"), GetNPOutline())
        self.name:SetParent(ns.SlotTextHost(self, nameSlot, nameStrata))
        PP.Point(self.name, "RIGHT", self.health, "RIGHT", -2 + txOff, tyOff)
        self.name:SetJustifyH("RIGHT")
        self.name:Show()
    elseif nameSlot == "textSlotBottomLeft" or nameSlot == "textSlotBottomRight"
        or nameSlot == "textSlotTopLeft" or nameSlot == "textSlotTopRight" then
        local txOff, tyOff = GetTextSlotOffsets(nameSlot)
        local slot = HP_BAR_SLOTS[(nameSlot == "textSlotBottomLeft" and 4) or (nameSlot == "textSlotBottomRight" and 5)
            or (nameSlot == "textSlotTopLeft" and 6) or 7]
        SetFSFont(self.name, GetTextSlotSize(nameSlot), GetNPOutline())
        self.name:SetParent(ns.SlotTextHost(self, nameSlot, nameStrata))
        self:PlaceSlotText(self.name, slot, txOff + ((slot.justify == "LEFT") and nameMarkerReserve or 0), tyOff)
        self.name:SetJustifyH(slot.justify)
        self.name:Show()
    elseif nameSlot == "textSlotTop" then
        local txOff, tyOff = GetTextSlotOffsets("textSlotTop")
        SetFSFont(self.name, GetTextSlotSize("textSlotTop"), GetNPOutline())
        self.name:SetParent(ns.SlotTextHost(self, "textSlotTop", nameStrata))
        local cpPush = GetClassPowerTopPush(self)
        PP.Point(self.name, "BOTTOM", self.health, "TOP", txOff + (nameMarkerReserve * 0.5), 4 + nameYOff + cpPush + tyOff)
        self.name:SetJustifyH("CENTER")
        self.name:Show()
    else
        -- Name not assigned to any slot
        self.name:Hide()
    end
    -- Apply name wrap here (not only at creation) so the cog toggle takes effect on the next
    -- settings refresh. Off = single line + ellipsis, on = up to two lines; reflow re-lays out.
    local nameWrap = defaults.enemyNameWrap
    if p and p.enemyNameWrap ~= nil then nameWrap = p.enemyNameWrap end
    if nameSlot == "textSlotBottomLeft" or nameSlot == "textSlotBottomRight"
        or nameSlot == "textSlotTopLeft" or nameSlot == "textSlotTopRight" then
        nameWrap = false
    end
    self.name:SetWordWrap(nameWrap)
    self.name:SetNonSpaceWrap(false)
    self.name:SetMaxLines(nameWrap and 2 or 1)
    ns.ReflowFontString(self.name)
    self:ApplyNameVisibility()
    local nameRaid = self.nameRaidFrame
    if nameRaid and self._nameRaidMarkerShown and self.name:IsShown() then
        PP.Size(nameRaid, nameMarkerSize, nameMarkerSize)
        -- Follows the name's host so the marker rides the slot's strata; the
        -- host's own SetFrameStrata (SlotTextHost) resets child frames, so
        -- re-assert AFTER parenting.
        nameRaid:SetParent(ns.SlotTextHost(self, nameSlot, nameStrata))
        nameRaid:SetFrameStrata(nameStrata)
        nameRaid:SetFrameLevel(901)
        nameRaid:ClearAllPoints()
        nameRaid:SetPoint("RIGHT", self.name, "LEFT", -3, 0)
        nameRaid:Show()
    elseif nameRaid then
        nameRaid:Hide()
    end
    -- Debuff coloring's Color Name copies follow the name's host, font and wrapping.
    if ns.DebuffColors_NameChanged then ns.DebuffColors_NameChanged(self) end
    -- The top corner texts sit at the name's height: they follow the class power
    -- push with it (a target change runs this on the target's plate).
    if ns._npTopCornerUsed then self:AnchorTopCornerTexts() end
    if localOnly then return end
    -- The class power push this plate's elements are placed with (SyncClassPowerPush).
    local cpPush = GetClassPowerTopPush(self)
    if cpPush ~= (self._cpTopPush or 0) then
        self._cpTopPush = cpPush
        self:AnchorTopText(cpPush)
        self:UpdateRaidIcon()
    end
    self:UpdateClassification()
    if not (p and p.classificationIncludeFaction) then self:UpdateFaction() end
end
-- Class power on top: only the target's elements above the bar are raised over the pips, so
-- a plate placed with another push (a target gained or lost, a recycled plate) places them
-- again. Run on a target change and by UpdateName, which every new unit passes through.
function NameplateFrame:SyncClassPowerPush()
    if GetClassPowerTopPush(self) ~= (self._cpTopPush or 0) then self:RefreshNamePosition() end
end
function NameplateFrame:UpdateRaidIcon()
    if not self.unit then return end
    local pos = GetRaidMarkerPos()
    if pos == "none" then
        self.raidFrame:Hide()
        self:UpdateNameWidth()
        return
    end
    -- type() is taint-safe: returns "nil"/"number" without reading the secret value
    local idx = GetRaidTargetIndex and GetRaidTargetIndex(self.unit)
    if type(idx) == "nil" then
        self.raidFrame:Hide()
        self:UpdateNameWidth()
        -- Elements sharing the slot close up.
        if ns.NP_CoreChain then ns.NP_CoreChain(self, pos) end
        return
    end
    SetRaidTargetIconTexture(self.raid, idx)
    local sz = GetRaidMarkerSize()
    self.raidFrame._npSz = sz
    PP.Size(self.raidFrame, sz, sz)
    local rxOff, ryOff = GetAuraSlotOffsets("raidMarker")
    PlaceSlotIcon(self, self.raidFrame, pos, rxOff, ryOff, 0, sz)
    self.raidFrame:Show()
    self:UpdateNameWidth()
    -- Elements sharing the slot follow the marker's show and move.
    if ns.NP_CoreChain then ns.NP_CoreChain(self, pos) end
end
function NameplateFrame:ApplyTarget()
    if not self.unit then return end
    -- A waiting minor enemy (NameplateFrame:AurasWait) binds its auras once targeted.
    if self._aurasWait then self:CheckWaitingAuras() end
    local isTarget = UnitIsUnit(self.unit, "target")
    local flip = (self._isTarget == true) ~= (isTarget == true)
    -- The hash line is painted by the health pass from this cached flag, so a
    -- flip queues one coalesced repaint (only while the line is enabled).
    if flip and p and p.hashLineEnabled then
        self:MarkHealthDirty()
    end
    self._isTarget = isTarget  -- cached for hot-path hash line check
    -- The Threat Gap shows on the target's plate only: a flip repaints its text.
    if flip and ns._npTgapOn then ns.NP_UpdateThreatPct(self, self.unit) end
    -- Cache ownership lives here so EVERY painter keeps it coherent:
    -- SetUnit's deferred setup (pending-watcher promotion), the UpdateHealthValues
    -- token swap and PLAYER_TARGET_CHANGED all funnel through this method. Gaining
    -- target claims the slot; a recycled plate that lost target frees it, so a
    -- stale entry can never skip the un-paint on the next target change.
    if isTarget then
        ns._cachedTargetPlate = self
    elseif ns._cachedTargetPlate == self then
        ns._cachedTargetPlate = nil
    end
    -- EllesmereUI: background glow around the plate, tinted + faded with the
    -- target Glow Color/Opacity (re-applied on show so live edits update).
    if isTarget and ns.GetTargetGlowEllesmereUI() then
        EnsureGlow(self)
        ns.NP_FitGlow(self, ns.GetHealthBarHeight())
        if self.glowTextures then
            local gc = ns.GetTargetGlowColor()
            local ga = ns.GetTargetGlowAlpha()
            for _, t in ipairs(self.glowTextures) do t:SetVertexColor(gc.r, gc.g, gc.b, ga) end
        end
        -- Relaxed Animations: on a target gain the glow fades in from hidden; a glow
        -- the hover effect already shows only takes the target color.
        if M and flip and not self.glow:IsShown() then
            self.glow:Show()
            M.Arrive(self.glow, "element")
        else
            self.glow:Show()
        end
    elseif self.glow then
        self.glow:Hide()
    end
    -- Border Size: resize the health border while targeted. tbsz stays nil unless the effect is
    -- on AND a size was snapshotted. Runs BEFORE Border Color so a rebuilt custom border gets
    -- its target tint right after. Restore is one-shot via self._targetBorderSized.
    local tbsz
    if isTarget and ns.GetTargetGlowBorderSize() then tbsz = ns.GetTargetBorderSizeValue() end
    if tbsz then
        if ns.IsCustomBorderEnabled() then
            ns.ApplyCustomBorderStyle(self, tbsz)
        elseif PP and IsBorderEnabled() then
            PP.SetBorderSize(self.health, tbsz)
        end
        self._targetBorderSized = true
    elseif self._targetBorderSized then
        self._targetBorderSized = nil
        self:ApplyBorder()
    end
    -- Border Color: recolor the health bar border with the custom target color
    if isTarget and ns.GetTargetGlowBorderColor() then
        if PP then
            local bc = ns.GetTargetBorderColor()
            -- The effect's Gradient (one field read while it is off); where it cannot
            -- draw, the flat color below.
            if p and p.targetBorderGradientEnabled
                and ns.NP_PaintFxBorderGradient(self, bc, ns.GetTargetBorderGradient()) then
                -- (drawn by the border engine)
            elseif ns.IsCustomBorderEnabled() then
                -- Custom border replaces the simple one; recolor with the target color,
                -- lazy-creating it if this plate is targeted before its first ApplyBorder ran.
                if not self._customBorder then ns.ApplyCustomBorderStyle(self) end
                if self._customBorder and EllesmereUI.SetBorderStyleColor then
                    EllesmereUI.SetBorderStyleColor(self._customBorder, bc.r, bc.g, bc.b, 1)
                end
            else
                ns.NP_BasicBorderColor(self, bc.r, bc.g, bc.b, 1)
            end
            self._hbThreatTint = nil
        end
        -- Use Target Border Color on the custom spell icon border (the else branch's
        -- ApplyBorderColor restores it). One field read while off.
        if p and p.castIconCustomBorder then ns.ApplyCastIconBorder(self) end
    else
        self:ApplyBorderColor()
    end
    -- If this plate is wrapping its border around the cast bar, the color just set landed on
    -- the HIDDEN health border: re-sync the visible unified border. One field read unless live.
    -- (Custom wrap: re-syncs the lower piece and seam to the size and color just set.)
    if self._wrapActive or self._cbWrapActive then self:UpdateBorderWrap() end
    -- Blizzard Style: stock selection ring / deselected overlay. The classic
    -- plate marks its target through the EUI effects above alone.
    if ns.NP_Style() == "blizzard" then ns.NP_ApplyBlizzSelection(self, isTarget) end
    -- Highlight: translucent wash across the health bar (color + opacity are
    -- configurable; re-applied on show so live edits and pooled textures update)
    if isTarget and ns.GetTargetGlowHighlight() then
        EnsureTargetHighlight(self)
        local c = ns.GetTargetHighlightColor()
        self.targetHighlight:SetColorTexture(c.r, c.g, c.b, ns.GetTargetHighlightAlpha())
        self.targetHighlight:Show()
    elseif self.targetHighlight then
        self.targetHighlight:Hide()
    end
    if p and p.showTargetArrows then
        if isTarget then
            EnsureArrows(self)
            local sc = p.targetArrowScale or 1.0
            local st = ns.ResolveTargetArrowStyle(p)
            self.leftArrow:SetTexture(ns.TARGET_ARROW_DIR .. st.l .. ".png")
            self.rightArrow:SetTexture(ns.TARGET_ARROW_DIR .. st.r .. ".png")
            local acr, acg, acb = ns.GetTargetArrowColor(p)
            self.leftArrow:SetVertexColor(acr, acg, acb)
            self.rightArrow:SetVertexColor(acr, acg, acb)
            local aw, ah = math.floor(st.w * sc + 0.5), math.floor(16 * sc + 0.5)
            PP.Size(self.leftArrow,  aw, ah)
            PP.Size(self.rightArrow, aw, ah)
            self.leftArrow:Show()
            self.rightArrow:Show()
            PositionArrowsOutsideAuras(self)
        elseif self.leftArrow then
            self.leftArrow:Hide()
            self.rightArrow:Hide()
        end
    elseif self.leftArrow then
        self.leftArrow:Hide()
        self.rightArrow:Hide()
    end
    -- Class power pips: show on target, hide on others
    if GetShowClassPower() and classPowerType then
        if isTarget then
            EnsureClassPowerPips(self)
            UpdateClassPowerOnPlate(self)
        else
            HideClassPowerOnPlate(self)
        end
    end
    self:ApplyScale()
end
function NameplateFrame:ApplyMouseover()
    if not self.unit then return end
    if UnitExists("mouseover") and UnitIsUnit(self.unit, "mouseover") then
        ns.ShowHoverEffect(self)
        ns.ApplyHoverExtras(self)
        ns._currentMouseoverPlate = self
        if ns._EnsureMouseoverTicker then ns._EnsureMouseoverTicker() end
    else
        ns.HideHoverEffect(self)
        ns.ClearHoverExtras(self)
    end
end

-- Hover Effect extra channels (EUI Glow / Border Color / Border Size --
-- mirrors ApplyTarget's branches; the Highlight channel lives inside
-- ShowHoverEffect). TARGET PRECEDENCE per shared visual: while this plate is
-- the target and the TARGET effect drives the same channel, hover leaves it
-- alone -- and ApplyTarget runs after every target change, so the target
-- state always reasserts over a stale hover write.
function ns.ApplyHoverExtras(plate)
    if not plate or not plate.unit or not plate.health then return end
    local isTarget = plate._isTarget
    local any = false
    local wrapSync = false  -- one cast bar wrap re-sync at the end, after size and color
    -- EUI Glow (shared self.glow visual).
    if ns.GetHoverGlowEllesmereUI() and not (isTarget and ns.GetTargetGlowEllesmereUI()) then
        EnsureGlow(plate)
        -- Friendly plates take this path too: fit to the plate's own bar height
        ns.NP_FitGlow(plate, plate.ApplyTarget == NameplateFrame.ApplyTarget
            and ns.GetHealthBarHeight() or ns.GetFriendlyHealthBarHeight())
        if plate.glowTextures then
            local gc = ns.GetHoverGlowColor()
            local ga = ns.GetHoverGlowAlpha()
            for _, t in ipairs(plate.glowTextures) do t:SetVertexColor(gc.r, gc.g, gc.b, ga) end
        end
        plate.glow:Show()
        any = true
    end
    -- Border Size (a target-sized border wins; restore is ClearHoverExtras').
    if ns.GetHoverGlowBorderSize() and not plate._targetBorderSized then
        local hbsz = ns.GetHoverBorderSizeValue()
        if hbsz then
            if ns.IsCustomBorderEnabled() then
                ns.ApplyCustomBorderStyle(plate, hbsz)
            elseif PP and IsBorderEnabled() then
                PP.SetBorderSize(plate.health, hbsz)
            end
            -- The resize drew the base color (custom rebuild) or the last clean one
            -- (re-snap) over a Threat Colors tint: put it back unless a hover or target
            -- border color paints this border instead.
            if plate._threatBdOn and not ns.GetHoverGlowBorderColor()
                and not (isTarget and ns.GetTargetGlowBorderColor()) then
                plate:ApplyBorderColor()
            end
            plate._hoverBorderSized = true
            any = true
            -- The custom wrap copies the size its border is drawn at. Not the Basic
            -- wrap: it re-applies the base size and would undo the hover size.
            if plate._cbWrapActive then wrapSync = true end
        end
    end
    -- Border Color (the target color wins).
    if ns.GetHoverGlowBorderColor() and not (isTarget and ns.GetTargetGlowBorderColor()) then
        if PP then
            local bc = ns.GetHoverBorderColor()
            -- The effect's Gradient, on enemy plates (the enemy mixin's ApplyTarget;
            -- friendly plates keep the flat color): one field read while it is off.
            if p and p.hoverBorderGradientEnabled and plate.ApplyTarget == NameplateFrame.ApplyTarget
                and ns.NP_PaintFxBorderGradient(plate, bc, ns.GetHoverBorderGradient()) then
                -- (drawn by the border engine)
            elseif ns.IsCustomBorderEnabled() then
                if not plate._customBorder then ns.ApplyCustomBorderStyle(plate) end
                if plate._customBorder and EllesmereUI.SetBorderStyleColor then
                    EllesmereUI.SetBorderStyleColor(plate._customBorder, bc.r, bc.g, bc.b, 1)
                end
            else
                ns.NP_BasicBorderColor(plate, bc.r, bc.g, bc.b, 1)
            end
            plate._hbThreatTint = nil
            any = true
            -- A friendly plate's ApplyTarget has no border color of its own to fall back
            -- on: this flag tells it to repaint the base color on the way out.
            plate._fxBorderTinted = true
        end
        if plate._wrapActive or plate._cbWrapActive then wrapSync = true end
    end
    if wrapSync then plate:UpdateBorderWrap() end
    if any then plate._hoverFxOn = true end
end

-- One-shot restore of every shared channel to the target/base state: the
-- hover-sized border resets explicitly (ApplyTarget only restores its OWN
-- sizing flag), then ApplyTarget's else-branches reset glow/border color.
-- Early-out keeps the no-extras case (the shipped default) zero-cost.
function ns.ClearHoverExtras(plate)
    if not plate or not plate._hoverFxOn then return end
    plate._hoverFxOn = nil
    if plate._hoverBorderSized then
        plate._hoverBorderSized = nil
        plate:ApplyBorder()
    end
    plate:ApplyTarget()
end

I.broken = false
