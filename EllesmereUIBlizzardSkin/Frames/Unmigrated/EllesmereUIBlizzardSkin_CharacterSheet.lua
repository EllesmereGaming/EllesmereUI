if EUI_CLIENT_BLOCKED then return end -- pre-12.1 client failsafe (EllesmereUI_ClientGate.lua)
--------------------------------------------------------------------------------
--  Themed Character Sheet
--------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local L = _G.EllesmereUI and _G.EllesmereUI.L or function(k) return k end
local skinned = false
local issecretvalue = issecretvalue or function() return false end

-- External weak-keyed lookup table for frame state (prevents tainting Blizzard frames)
local FFD, GetFFD = EllesmereUI.NewFrameData()
ns.CS_FrameData = FFD -- Click to Edit Anything reads the slot labels (read only)

-- The Character Sheet card's style: "blizzard" for Blizz Default, else "eui"
-- (EllesmereUI and Modern skin the sheet alike). Account-wide, swapped with
-- the whole-UI look (EllesmereUI.SwapWindowSkinStyle), and latched on the
-- first read for the session, which comes at PLAYER_LOGIN after the look is
-- reconciled (a change reloads). Blizz Default is Blizzard's own character
-- frame with the EllesmereUI stats section inside its stats pane and the
-- item level / enchant / upgrade-track text beside its slots; on WoW Forever
-- it keeps the item text beside the slots of Blizzard's Forever sheet
-- (EllesmereUIBlizzardSkin_CharacterSheetForever.lua). The card's Off stops
-- all of it (the callers' enable-key gates).
function ns.CharSheetStyle()
    local v = ns._csStyle
    if v == nil then
        if not EllesmereUIDB then return "eui" end
        local styles = EllesmereUIDB.blizzWindowSkinStyles
        v = (type(styles) == "table" and styles.charsheet == "blizzard") and "blizzard" or "eui"
        ns._csStyle = v
    end
    return v
end
function ns.CharSheetStock() return ns.CharSheetStyle() ~= "eui" end
-- WoW Forever: the Show Average Item Level toggles (on unless false); retail always on.
local function AvgIlvlOn(key)
    return not (EllesmereUI.IS_FOREVER and EllesmereUIDB and EllesmereUIDB[key] == false)
end
function ns.CharSheetShowAvgIlvl() return AvgIlvlOn("charSheetShowAvgIlvl") end
function ns.InspectShowAvgIlvl() return AvgIlvlOn("inspectShowAvgIlvl") end
-- Blizz Default on WoW Forever: the slot text on Blizzard's Forever sheet.
-- False off Forever.
function ns.CharSheetForever()
    return EllesmereUI.IS_FOREVER == true and ns.CharSheetStock()
end
-- Stock styles' "Blizzard UI Color" (on unless turned off): every stat
-- category in Blizzard's yellow in place of its own color. nil when it does
-- not apply (always under the EllesmereUI look).
-- Stock styles: Blizzard's stats pane parked off-screen (method calls, never
-- Hide) so the EllesmereUI stats section, a child of the pane anchored over
-- its InsetRight slot, replaces its list while the pane's own Show/Hide
-- keeps driving visibility. Idempotent (compare-gated on the parked point).
function ns.CharSheetParkStatsPane()
    local pane, cf = _G.CharacterStatsPane, _G.CharacterFrame
    if not (pane and cf) then return end
    if pane:GetNumPoints() == 1 then
        local _, rel, _, _, y = pane:GetPoint(1)
        if rel == cf and y == -10000 then return end
    end
    pane:ClearAllPoints()
    pane:SetPoint("TOPLEFT", cf, "BOTTOMLEFT", 0, -10000)
end
function ns.CharSheetBlizzColor()
    if not ns.CharSheetStock() then return nil end
    -- WoW Forever has no control for it: always on under Blizz Default there.
    if not EllesmereUI.IS_FOREVER and EllesmereUIDB and EllesmereUIDB.charSheetBlizzColors == false then return nil end
    local c = ns._csBlizzYellow
    if not c then
        local n = _G.NORMAL_FONT_COLOR
        c = { r = n and n.r or 1, g = n and n.g or 0.82, b = n and n.b or 0 }
        ns._csBlizzYellow = c
    end
    return c
end

-- Same reading as the Chat sidebar icon and the DataBars block: the LOWEST
-- percent across equipped slots 1-18 (the weakest item), floored.
local function GetDurabilityPercent()
    local lowest = 100
    for slotId = 1, 18 do
        local cur, mx = GetInventoryItemDurability(slotId)
        if cur and mx and mx > 0 then
            local pct = cur / mx * 100
            if pct < lowest then lowest = pct end
        end
    end
    return math.floor(lowest)
end

local function GetDurabilityTextColor(pct)
    if pct > 50 then
        return (100 - pct) / 50, 1, 0
    end
    return 1, pct / 50, 0
end

local function FormatDurabilityText(pct, showLabel)
    if showLabel then
        return L("Durability") .. ": " .. pct .. "%"
    end
    return pct .. "%"
end
-- Shared with the Forever sheet.
ns.GetDurabilityPercent = GetDurabilityPercent
ns.GetDurabilityTextColor = GetDurabilityTextColor
ns.FormatDurabilityText = FormatDurabilityText

-- "gear" = the 16 slots with ilvl/enchants/sockets.
-- "all"  = gear + shirt + tabard (cosmetic), for full-character loops.
local EUI_GEAR_SLOTS = {
    "CharacterHeadSlot", "CharacterNeckSlot", "CharacterShoulderSlot", "CharacterBackSlot",
    "CharacterChestSlot", "CharacterWaistSlot",   "CharacterLegsSlot",     "CharacterFeetSlot",
    "CharacterWristSlot","CharacterHandsSlot",   "CharacterFinger0Slot",  "CharacterFinger1Slot",
    "CharacterTrinket0Slot","CharacterTrinket1Slot","CharacterMainHandSlot","CharacterSecondaryHandSlot",
}
local EUI_ALL_SLOTS = {
    "CharacterHeadSlot", "CharacterNeckSlot", "CharacterShoulderSlot", "CharacterBackSlot",
    "CharacterChestSlot", "CharacterShirtSlot",  "CharacterTabardSlot",  "CharacterWristSlot",
    "CharacterHandsSlot","CharacterWaistSlot",   "CharacterLegsSlot",     "CharacterFeetSlot",
    "CharacterTrinket0Slot","CharacterTrinket1Slot","CharacterFinger0Slot","CharacterFinger1Slot",
    "CharacterMainHandSlot","CharacterSecondaryHandSlot",
}

-- Prefer EquipmentManager_EquipSet over raw C_EquipmentSet (cleaner from insecure code). Callers must combat-guard.
local function EUI_EquipSet(setID)
    if not setID then return end
    if EquipmentManager_EquipSet then
        EquipmentManager_EquipSet(setID)
    else
        C_EquipmentSet.UseEquipmentSet(setID)
    end
end

-- C_TooltipInfo scanning. NEVER create a scanning GameTooltipTemplate from Lua (CLAUDE.md reference_tooltip_template_taint).
local function EUI_ScanInventoryItem(slotID, unit)
    if not (C_TooltipInfo and C_TooltipInfo.GetInventoryItem) then return nil end
    local data = C_TooltipInfo.GetInventoryItem(unit or "player", slotID)
    if not data then return nil end
    if TooltipUtil and TooltipUtil.SurfaceArgs then
        TooltipUtil.SurfaceArgs(data)
    end
    return data
end

-- Upgrade track lookup lives in EllesmereUI.lua so Bags shares it; hot-path alias.
local EUI_GetUpgradeTrack = EllesmereUI.GetUpgradeTrack

-- Language-agnostic: line-type match (Enum.TooltipDataLineType.ItemEnchantmentPermanent / 15)
-- first, else a pattern from the localized ENCHANTED_TOOLTIP_LINE. Cached by enchantID per session.
local _enchantNameCache = {}
local _ENCHANT_LINE_TYPE = (Enum and Enum.TooltipDataLineType
    and (Enum.TooltipDataLineType.ItemEnchantmentPermanent
         or Enum.TooltipDataLineType.ItemEnchant))
    or 15

-- Pattern from ENCHANTED_TOOLTIP_LINE: escape magic chars, %s becomes the capture.
local _ENCHANT_PATTERN
do
    local fmt = ENCHANTED_TOOLTIP_LINE
    if fmt then
        local head, tail = fmt:match("^(.-)%%s(.*)$")
        if head then
            local function esc(s)
                return (s:gsub("([%(%)%.%[%]%^%$%*%+%-%?%%])", "%%%1"))
            end
            _ENCHANT_PATTERN = "^" .. esc(head) .. "(.+)" .. esc(tail) .. "$"
        end
    end
end

local function _stripLineEscapes(s)
    if not s then return "" end
    -- Keep |A:...|a atlas escapes (renderer shows the icon, hides the text); strip only colors + leading +/&.
    s = s:gsub("|cn.-:(.-)|r", "%1")         -- new-style color escapes
    s = s:gsub("|c%x%x%x%x%x%x%x%x", "")     -- classic color open
    s = s:gsub("|r", "")                     -- color close
    s = s:gsub("^%s*[%+&]%s*", "")           -- leading + or &
    return s
end

local function EUI_GetEnchantText(slotID, unit)
    if not slotID then return "" end
    local link = GetInventoryItemLink(unit or "player", slotID)
    if not link then return "" end

    -- Item link format: "item:<itemID>:<enchantID>:..."
    local enchantID = tonumber(link:match("item:%d+:(%d+)"))
    if not enchantID or enchantID == 0 then return "" end

    local cached = _enchantNameCache[enchantID]
    if cached ~= nil then return cached end

    local data = EUI_ScanInventoryItem(slotID, unit)
    if not (data and data.lines) then return "" end

    for _, line in ipairs(data.lines) do
        local raw = _stripLineEscapes(line.leftText or "")
        local matched
        if line.type == _ENCHANT_LINE_TYPE then
            matched = raw
        elseif _ENCHANT_PATTERN then
            matched = raw:match(_ENCHANT_PATTERN)
        else
            matched = raw:match("^Enchanted:%s*(.+)$")
        end
        if matched and matched ~= "" then
            matched = matched:gsub("^Enchant%s+[^-]+%s*-%s*", "")
            _enchantNameCache[enchantID] = matched
            return matched
        end
    end

    -- Deliberately not cached. A scan can come back empty because the item's data has
    -- not arrived yet, and the sheet already re-reads on GET_ITEM_INFO_RECEIVED for
    -- exactly that -- caching the empty answer made the miss permanent and threw that
    -- refresh away, leaving an enchanted item flagged as missing for the session.
    return ""
end

EllesmereUI.GetEnchantText  = EUI_GetEnchantText

-- Shared with the inspect sheet (loads after this file) through ns.
-- Slots that can have enchants in current expansion.
local ENCHANT_SLOTS = {
    [INVSLOT_HEAD] = true,
    [INVSLOT_SHOULDER] = true,
    [INVSLOT_BACK] = false,
    [INVSLOT_CHEST] = true,
    [INVSLOT_WRIST] = false,
    [INVSLOT_LEGS] = true,
    [INVSLOT_FEET] = true,
    [INVSLOT_FINGER1] = true,
    [INVSLOT_FINGER2] = true,
    [INVSLOT_MAINHAND] = true,
    -- INVSLOT_OFFHAND deliberately absent: whether it can be enchanted depends on
    -- what's equipped there (weapon vs. shield/held item), checked dynamically below.
}

-- Enchant label parts for one slot: iconOnly keeps the |A:...|a atlas escapes
-- (red icon when missing), tooltipText is the readable name. Only flags
-- missing enchants at level 90+: leveling gear churn would fire it constantly.
function ns.ParseEnchantLabel(enchantText, slotID, itemLink, unit)
    local canHaveEnchant = ENCHANT_SLOTS[slotID]
    if slotID == INVSLOT_OFFHAND and itemLink then
        local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(itemLink)
        canHaveEnchant = (classID == Enum.ItemClass.Weapon)
    end
    local lvl = UnitLevel(unit)
    local atEnchantLevel = lvl and not (issecretvalue and issecretvalue(lvl)) and lvl >= 90 or false
    local isMissing  = atEnchantLevel and canHaveEnchant and itemLink and (enchantText == "" or not enchantText)
    local hasEnchant = enchantText and enchantText ~= ""

    local iconOnly, tooltipText
    if isMissing then
        -- Same hex atlas enchanted items show, tinted red (#e54949 =
        -- 229, 73, 73 in the atlas-escape color fields).
        iconOnly    = "|A:Professions-ChatIcon-Quality-Tier5:14:14:0:0:229:73:73|a"
        tooltipText = "Enchant missing"
    elseif hasEnchant then
        -- Concatenate every |A:...|a atlas escape, drop everything else.
        local icons = {}
        for atlas in enchantText:gmatch("|A:[^|]+|a") do
            icons[#icons + 1] = atlas
        end
        iconOnly    = table.concat(icons, "")
        tooltipText = enchantText:gsub("|A:[^|]+|a", ""):gsub("^%s+", ""):gsub("%s+$", "")
        -- Strip any "prefix - " (e.g. "Enchant Weapon - ") so the tooltip
        -- shows just the enchant's readable name.
        tooltipText = tooltipText:gsub("^.-%s*%-%s*", "")
    end
    return iconOnly, tooltipText, isMissing, hasEnchant
end

-- Mythic+ score color: highest threshold that the score meets wins.
local MP_COLOR_BRACKETS = {
    { 3850, "ff8000" }, { 3695, "f9753f" }, { 3575, "f16961" },
    { 3455, "e75e7f" }, { 3335, "db529c" }, { 3215, "cc47b9" },
    { 3095, "b83dd6" }, { 2965, "9c3eed" }, { 2845, "715be5" },
    { 2725, "2c6dde" }, { 2565, "3b7fcd" }, { 2445, "5292b9" },
    { 2325, "5ca6a4" }, { 2205, "5fba8d" }, { 2085, "5cce75" },
    { 1965, "50e258" }, { 1845, "35f72d" }, { 1725, "3eff26" },
    { 1600, "5eff43" }, { 1475, "74ff58" }, { 1350, "88ff6b" },
    { 1225, "98ff7d" }, { 1100, "a8ff8d" }, { 975,  "b6ff9e" },
    { 850,  "c3ffae" }, { 725,  "cfffbd" }, { 600,  "dbffcd" },
    { 475,  "e7ffdd" }, { 350,  "f2ffec" }, { 225,  "fdfffc" },
    { 200,  "ffffff" },
}
function ns.GetMPScoreHex(score)
    for i = 1, #MP_COLOR_BRACKETS do
        if score >= MP_COLOR_BRACKETS[i][1] then
            return MP_COLOR_BRACKETS[i][2]
        end
    end
    return "ffffff"
end

-- Sheet backdrop: modern_blizz atlas + 0.62 black overlay. The atlas covers the
-- frame without distorting: native aspect 561x433, and on resize the tex coords
-- are recomputed centered, cropping the overflow. Returns bg, overlay.
function ns.SheetBackdrop(frame)
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetTexture("Interface\\AddOns\\EllesmereUI\\media\\modern_blizz.png")
    bg:SetAllPoints(frame)
    bg:SetAlpha(1)
    local overlay = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    overlay:SetColorTexture(0, 0, 0, 0.62)
    overlay:SetAllPoints(frame)

    ns.WSkin.FitBackdropOnResize(frame, bg)
    return bg, overlay
end

-- Empty-socket atlas map (key names come from GetItemStats return keys).
local EUI_EMPTY_SOCKET_ATLAS = {
    EMPTY_SOCKET_META       = "socket-meta",
    EMPTY_SOCKET_RED        = "socket-red",
    EMPTY_SOCKET_YELLOW     = "socket-yellow",
    EMPTY_SOCKET_BLUE       = "socket-blue",
    EMPTY_SOCKET_HYDRAULIC  = "socket-hydraulic",
    EMPTY_SOCKET_COGWHEEL   = "socket-cogwheel",
    EMPTY_SOCKET_PRISMATIC  = "socket-prismatic",
    EMPTY_SOCKET_PUNCHCARDRED    = "socket-punchcardred",
    EMPTY_SOCKET_PUNCHCARDYELLOW = "socket-punchcardyellow",
    EMPTY_SOCKET_PUNCHCARDBLUE   = "socket-punchcardblue",
    EMPTY_SOCKET_DOMINATION = "socket-domination",
    EMPTY_SOCKET_CYPHER     = "socket-cypher",
    EMPTY_SOCKET_PRIMORDIAL = "socket-primordial",
    EMPTY_SOCKET_TINKER     = "socket-tinker",
}

-- Gem socket icons: one pass over GetItemStats + C_Item.GetItemGem (no tooltip). A gem whose
-- own item data is not loaded yet (GetItemGem is empty until then, GetItemGemID is not) gets
-- no icon, and its socket is not drawn as empty. Third return: true while there is one.
local function EUI_BuildSocketIconRow(itemLink)
    local row = {}
    local gemLinks = {}
    if not itemLink or not C_Item or not C_Item.GetItemGem or not C_Item.GetItemStats then
        return row, gemLinks, false
    end

    local stats = C_Item.GetItemStats(itemLink)
    local totalSockets = 0
    local firstAtlas
    if stats then
        for key, count in pairs(stats) do
            local atlas = EUI_EMPTY_SOCKET_ATLAS[key]
            if atlas and count and count > 0 then
                totalSockets = totalSockets + count
                firstAtlas = firstAtlas or atlas
            end
        end
    end

    local nLoading = 0
    for i = 1, 4 do
        local _, gemLink = C_Item.GetItemGem(itemLink, i)
        if gemLink then
            gemLinks[#gemLinks + 1] = gemLink
            local icon = C_Item.GetItemIconByID(gemLink)
            if not icon then
                icon = select(5, C_Item.GetItemInfoInstant(gemLink))
            end
            row[#row + 1] = { icon = icon or 134400, isAtlas = false }
        elseif C_Item.GetItemGemID(itemLink, i) then
            nLoading = nLoading + 1
        end
    end

    -- EMPTY_SOCKET_* counts total sockets; subtract filled for empty atlas rows.
    if firstAtlas then
        local emptyCount = math.max(0, totalSockets - #gemLinks - nLoading)
        if emptyCount > 0 then
            for _ = 1, emptyCount do
                row[#row + 1] = { icon = firstAtlas, isAtlas = true }
            end
        end
    end

    return row, gemLinks, nLoading > 0
end

-- Default the themed sheet + its sub-displays on first install. Keys are stamped
-- only when nil, so a user who explicitly turned something off keeps that choice.
do
    local defaultStamp = CreateFrame("Frame")
    defaultStamp:RegisterEvent("ADDON_LOADED")
    defaultStamp:SetScript("OnEvent", function(self, _, addon)
        if addon ~= "EllesmereUI" then return end
        self:UnregisterAllEvents()
        if not EllesmereUIDB then EllesmereUIDB = {} end
        local defaults = {
            themedCharacterSheet         = true,
            showMythicRating             = false,
            showItemLevel                = true,
            showUpgradeTrack             = true,
            showEnchants                 = true,
            showGems                     = true,
            showStatCategory_Attributes  = true,
            showStatCategory_Attack      = true,
            showStatCategory_Defense     = true,
            showStatCategory_SecondaryStats = true,
            showStatCategory_Tertiary    = true,
            showStatCategory_Crests      = true,
            showStatCategory_PvP         = true,
            showAdjustedStats            = false,
            showManaStat                 = false,
            showCharSheetDurability      = false,
            charSheetSeasonPanel         = true,
            charSheetHideSlotFlyoutArrows = false,
            charSheetDurabilityLocation  = "model",
            charSheetDurabilityShowLabel = true,
            highlightSecondaryItems      = false,
            highlightTertiaryItems       = false,
        }
        for k, v in pairs(defaults) do
            if EllesmereUIDB[k] == nil then
                EllesmereUIDB[k] = v
            end
        end
    end)
end

-- Lightweight pre-skin: chrome hides, bg, inset. Safe while CharacterFrame is hidden (before first open); running it mid-OnShow blocks the Rep/Currency ScrollBox data render.
local _preSkinned = false
local function PreSkinCharacterSheet()
    if _preSkinned then return end
    _preSkinned = true

    local frame = CharacterFrame
    if not frame then _preSkinned = false; return end

    if CharacterFrame.NineSlice then CharacterFrame.NineSlice:Hide() end
    if frame.Background then frame.Background:Hide() end
    if frame.TitleBg then frame.TitleBg:Hide() end
    if frame.TopTileStreaks then frame.TopTileStreaks:Hide() end
    if frame.Portrait then frame.Portrait:Hide() end
    if CharacterFramePortrait then CharacterFramePortrait:Hide() end
    if CharacterModelFrameBackgroundOverlay then CharacterModelFrameBackgroundOverlay:Hide() end
    if CharacterModelFrameBackgroundTopLeft then CharacterModelFrameBackgroundTopLeft:Hide() end
    if CharacterModelFrameBackgroundBotLeft then CharacterModelFrameBackgroundBotLeft:Hide() end
    if CharacterModelFrameBackgroundTopRight then CharacterModelFrameBackgroundTopRight:Hide() end
    if CharacterModelFrameBackgroundBotRight then CharacterModelFrameBackgroundBotRight:Hide() end
    if CharacterFrameInsetRight then
        if CharacterFrameInsetRight.NineSlice then CharacterFrameInsetRight.NineSlice:Hide() end
        CharacterFrameInsetRight:ClearAllPoints()
        CharacterFrameInsetRight:SetPoint("TOPLEFT", frame, "TOPLEFT", 10000, -10000)
    end
    if CharacterFrameInset and CharacterFrameInset.NineSlice then
        for _, edge in ipairs({"TopEdge", "BottomEdge", "LeftEdge", "RightEdge", "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner"}) do
            if CharacterFrameInset.NineSlice[edge] then
                CharacterFrameInset.NineSlice[edge]:Hide()
            end
        end
        CharacterFrameInset.NineSlice:SetAlpha(0)
    end
    local FRAME_BG_R, FRAME_BG_G, FRAME_BG_B = 0.03, 0.045, 0.05
    if CharacterFrameInset then
        if CharacterFrameInset.AbsBg then
            CharacterFrameInset.AbsBg:SetColorTexture(FRAME_BG_R, FRAME_BG_G, FRAME_BG_B, 1)
        end
        if CharacterFrameInset.Bg then
            CharacterFrameInset.Bg:SetColorTexture(0.02, 0.02, 0.025, 1)
            CharacterFrameInset.Bg:SetAlpha(0)
        end
    end
    if CharacterModelScene then
        CharacterModelScene:SetAlpha(0)
        CharacterModelScene:EnableMouse(false)
        if CharacterModelScene.EnableMouseWheel then
            CharacterModelScene:EnableMouseWheel(false)
        end
        if CharacterModelScene.ControlFrame then
            CharacterModelScene.ControlFrame:SetAlpha(0)
            CharacterModelScene.ControlFrame:EnableMouse(false)
        end
    end
    local regions = { frame:GetRegions() }
    for i = 1, #regions do
        local region = regions[i]
        if region and region:GetObjectType() == "Texture" then
            region:SetAlpha(0)
        end
    end
    local bg, bgOverlay = ns.SheetBackdrop(frame)
    GetFFD(frame).bg = bg
    GetFFD(frame).bgOverlay = bgOverlay
    if ns.WSkin and ns.WSkin.AdoptShell then
        ns.WSkin.AdoptShell("charsheet", frame, bg, bgOverlay)
    end
    if ns.WSkin and ns.WSkin.AtlasBorder then ns.WSkin.AtlasBorder(frame) end

    -- PlayerModel: SetUnit("player") natively follows shapeshift forms and Dracthyr Visage. Backdrop + hover glow live on a sibling frame (the 3D model draws on top).
    -- Its level (and the text overlays' after it) comes from CharacterFrame's own, never a fixed
    -- number: the sheet backdrop is that frame's BACKGROUND layer, its inset shares the level, and
    -- the window's level at login varies. Children keep the offset when the window is raised.
    if not GetFFD(frame).modelScene then
        local myModel = CreateFrame("PlayerModel", "EUI_CharSheet_ModelScene", frame)
        myModel:SetFrameLevel(frame:GetFrameLevel() + 3)
        if CharacterHeadSlot then
            myModel:SetPoint("TOPLEFT",  CharacterHeadSlot,  "TOPRIGHT", 0, 0)
        end
        if CharacterHandsSlot then
            myModel:SetPoint("TOPRIGHT", CharacterHandsSlot, "TOPLEFT",  0, 0)
        end
        if CharacterMainHandSlot then
            myModel:SetPoint("BOTTOM",   CharacterMainHandSlot, "TOP",   0, 0)
        else
            myModel:SetPoint("BOTTOM",   frame, "BOTTOM", 0, 60)
        end
        myModel:EnableMouse(true)
        myModel:EnableMouseWheel(true)

        -- Custom model background (our frame, no taint risk)
        local bgFrame = CreateFrame("Frame", nil, frame)
        bgFrame:SetFrameLevel(math.max(1, myModel:GetFrameLevel() - 1))
        bgFrame:SetPoint("TOPLEFT", CharacterHeadSlot, "TOPLEFT", -8, 10)
        bgFrame:SetPoint("BOTTOMRIGHT", myModel, "BOTTOMRIGHT", 0, -18)
        local bgTex = bgFrame:CreateTexture(nil, "BACKGROUND")
        bgTex:SetAllPoints(bgFrame)
        bgTex:SetTexture("Interface\\AddOns\\EllesmereUIBlizzardSkin\\Media\\character-bg.png")
        bgTex:SetAlpha(1)

        GetFFD(frame).modelBg      = bgTex
        GetFFD(frame).modelBgFrame = bgFrame

        myModel:SetUnit("player")
        local zoomLevel = 0  -- 0 = full body, 1 = tight portrait
        myModel:SetPortraitZoom(zoomLevel)

        GetFFD(frame).modelScene = myModel  -- key name kept for older refs
        GetFFD(frame).modelActor = myModel

        -- LMB drag rotates, RMB drag pans, wheel zooms.
        local ROTATE_SPEED = 0.012
        local PAN_SPEED    = 0.01
        local ZOOM_STEP    = 0.1

        local mouseOverlay = CreateFrame("Frame", nil, myModel)
        mouseOverlay:SetAllPoints(myModel)
        mouseOverlay:SetFrameLevel(myModel:GetFrameLevel() + 5)
        mouseOverlay:EnableMouse(true)
        mouseOverlay:EnableMouseWheel(true)
        mouseOverlay:RegisterForDrag("LeftButton", "RightButton")

        local dragMode
        local lastX, lastY

        local function _dragOnUpdate(self)
            if not dragMode then
                self:SetScript("OnUpdate", nil)
                return
            end
            if dragMode == "rotate" and not IsMouseButtonDown("LeftButton") then
                dragMode = nil; self:SetScript("OnUpdate", nil); return
            elseif dragMode == "pan" and not IsMouseButtonDown("RightButton") then
                dragMode = nil; self:SetScript("OnUpdate", nil); return
            end

            local cx, cy = GetCursorPosition()
            local scale = self:GetEffectiveScale()
            local x, y = cx / scale, cy / scale
            local dx, dy = x - lastX, y - lastY
            lastX, lastY = x, y

            if dragMode == "rotate" then
                myModel:SetFacing((myModel:GetFacing() or 0) + dx * ROTATE_SPEED)
            elseif dragMode == "pan" then
                -- Model:SetPosition(forward, side, up); depth is fixed, so panning slides in screen space only.
                if myModel.GetPosition and myModel.SetPosition then
                    local px, py, pz = myModel:GetPosition()
                    myModel:SetPosition(px or 0, (py or 0) + dx * PAN_SPEED, (pz or 0) + dy * PAN_SPEED)
                end
            end
        end

        mouseOverlay:SetScript("OnMouseDown", function(self, button)
            local cx, cy = GetCursorPosition()
            local scale = self:GetEffectiveScale()
            lastX, lastY = cx / scale, cy / scale
            if button == "LeftButton" then
                dragMode = "rotate"
            elseif button == "RightButton" then
                dragMode = "pan"
            end
            self:SetScript("OnUpdate", _dragOnUpdate)
        end)
        mouseOverlay:SetScript("OnMouseUp", function(self)
            dragMode = nil
            self:SetScript("OnUpdate", nil)
        end)
        mouseOverlay:SetScript("OnHide", function(self)
            dragMode = nil
            self:SetScript("OnUpdate", nil)
        end)

        -- SetUnit loads asynchronously and the widget drops its camera while hidden; recentre once the model is in.
        myModel:SetScript("OnModelLoaded", function(self)
            self:RefreshCamera()
            self:SetPortraitZoom(zoomLevel)
            self:SetPosition(0, 0, 0)
        end)

        mouseOverlay:SetScript("OnMouseWheel", function(_, delta)
            zoomLevel = math.max(0, math.min(1, zoomLevel + delta * ZOOM_STEP))
            myModel:SetPortraitZoom(zoomLevel)
        end)


        -- SetUnit handles form transitions; re-bind on equipment change so new gear shows.
        local function _refreshPlayerModel()
            if GetFFD(frame).modelScene and GetFFD(frame).modelScene.SetUnit then
                GetFFD(frame).modelScene:SetUnit("player")
            end
        end
        GetFFD(frame).refreshPlayerModel = _refreshPlayerModel

        -- SetUnit forces a full 3D model reload, and the model draws nothing until
        -- it has loaded a few frames later. So a change while the sheet is closed
        -- only marks the model stale (UPDATE_SHAPESHIFT_FORM storms in combat),
        -- and a show re-binds only a stale model: an unchanged one is there at
        -- once instead of popping in after the window. A model built while the
        -- sheet is hidden counts as stale for the first show.
        local modelStale = not frame:IsShown()
        local refresh = CreateFrame("Frame")
        refresh:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
        refresh:RegisterEvent("TRANSMOGRIFY_UPDATE")
        refresh:RegisterEvent("UNIT_MODEL_CHANGED")
        refresh:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
        refresh:RegisterEvent("PLAYER_ENTERING_WORLD")
        refresh:SetScript("OnEvent", function(_, event, unit)
            if event == "UNIT_MODEL_CHANGED" and unit and unit ~= "player" then return end
            if not (frame and frame:IsShown()) then
                modelStale = true
                return
            end
            _refreshPlayerModel()
        end)

        if frame.HookScript then
            frame:HookScript("OnShow", function()
                if modelStale and GetFFD(frame).refreshPlayerModel then
                    modelStale = false
                    GetFFD(frame).refreshPlayerModel()
                end
            end)
        end
    end

    if CharacterFrameTitleText then
        CharacterFrameTitleText:ClearAllPoints()
        CharacterFrameTitleText:SetPoint("TOP", frame, "TOP", 0, -6)
        CharacterFrameTitleText:SetJustifyH("CENTER")
    end
    if CharacterLevelText and CharacterFrameTitleText then
        CharacterLevelText:ClearAllPoints()
        CharacterLevelText:SetPoint("TOP", CharacterFrameTitleText, "BOTTOM", 0, -5)
        CharacterLevelText:SetJustifyH("CENTER")
    end

    if CharacterFrameInset and CharacterFrameInset.NineSlice then
        for _, edge in ipairs({"TopEdge", "BottomEdge", "LeftEdge", "RightEdge", "TopLeftCorner", "TopRightCorner", "BottomLeftCorner", "BottomRightCorner"}) do
            if CharacterFrameInset.NineSlice[edge] then
                CharacterFrameInset.NineSlice[edge]:Hide()
            end
        end
        CharacterFrameInset.NineSlice:SetAlpha(0)
    end
    if CharacterFrameInset and CharacterFrameInset.Bg then
        CharacterFrameInset.Bg:SetAlpha(0)
    end


    if frame.PaperDollFrame then
        if frame.PaperDollFrame.InnerBorder then
            for _, name in ipairs({"Top", "Bottom", "Left", "Right", "TopLeft", "TopRight", "BottomLeft", "BottomRight"}) do
                if frame.PaperDollFrame.InnerBorder[name] then
                    frame.PaperDollFrame.InnerBorder[name]:Hide()
                end
            end
        end
    end

    for _, name in ipairs({"TopLeft", "TopRight", "BottomLeft", "BottomRight", "Top", "Bottom", "Left", "Right", "Bottom2"}) do
        if _G["PaperDollInnerBorder" .. name] then
            _G["PaperDollInnerBorder" .. name]:Hide()
        end
    end

    if PaperDollItemsFrame then PaperDollItemsFrame:Hide() end

    if _G["CharacterSecondaryHandSlot.26129b81ae0"] then
        _G["CharacterSecondaryHandSlot.26129b81ae0"]:Hide()
    end


    -- Hide the SlotFrame wrappers -- we reposition the inner slot buttons directly.
    if _G.CharacterBackSlotFrame then _G.CharacterBackSlotFrame:Hide() end
    if _G.CharacterChestSlotFrame then _G.CharacterChestSlotFrame:Hide() end
    if _G.CharacterFeetSlotFrame then _G.CharacterFeetSlotFrame:Hide() end
    if _G.CharacterFinger0SlotFrame then _G.CharacterFinger0SlotFrame:Hide() end
    if _G.CharacterFinger1SlotFrame then _G.CharacterFinger1SlotFrame:Hide() end
    if _G.CharacterHandsSlotFrame then _G.CharacterHandsSlotFrame:Hide() end
    if _G.CharacterHeadSlotFrame then _G.CharacterHeadSlotFrame:Hide() end
    if _G.CharacterLegsSlotFrame then _G.CharacterLegsSlotFrame:Hide() end
    if _G.CharacterMainHandSlotFrame then _G.CharacterMainHandSlotFrame:Hide() end
    if _G.CharacterNeckSlotFrame then _G.CharacterNeckSlotFrame:Hide() end
    if _G.CharacterSecondaryHandSlotFrame then _G.CharacterSecondaryHandSlotFrame:Hide() end
    if _G.CharacterShirtSlotFrame then _G.CharacterShirtSlotFrame:Hide() end
    if _G.CharacterShoulderSlotFrame then _G.CharacterShoulderSlotFrame:Hide() end
    if _G.CharacterTabardSlotFrame then _G.CharacterTabardSlotFrame:Hide() end
    if _G.CharacterTrinket0SlotFrame then _G.CharacterTrinket0SlotFrame:Hide() end
    if _G.CharacterTrinket1SlotFrame then _G.CharacterTrinket1SlotFrame:Hide() end
    if _G.CharacterWaistSlotFrame then _G.CharacterWaistSlotFrame:Hide() end
    if _G.CharacterWristSlotFrame then _G.CharacterWristSlotFrame:Hide() end

    -- Grid layout via SetPoint only. Never reparent -- slots are secure and reparenting would taint the paper-doll.
    if CharacterFrameBg then CharacterFrameBg:Show() end

    local slotNames = {
        "CharacterHeadSlot", "CharacterNeckSlot", "CharacterShoulderSlot", "CharacterBackSlot",
        "CharacterChestSlot", "CharacterShirtSlot", "CharacterTabardSlot", "CharacterWristSlot",
        "CharacterHandsSlot", "CharacterWaistSlot", "CharacterLegsSlot", "CharacterFeetSlot",
        "CharacterTrinket0Slot", "CharacterTrinket1Slot", "CharacterFinger0Slot", "CharacterFinger1Slot",
        "CharacterMainHandSlot", "CharacterSecondaryHandSlot"
    }

    for _, slotName in ipairs(slotNames) do
        local slot = _G[slotName]
        if slot then
            slot:Show()
            local parent = slot:GetParent()
            if parent then
                parent:Show()
            end
        end
    end

    local gridCols = 2
    local cellWidth = 280
    local cellHeight = 41
    local gridStartX = 14
    local gridStartY = -60

    local slotGridMap = {
        CharacterHeadSlot = {col = 0, row = 0},
        CharacterNeckSlot = {col = 0, row = 1},
        CharacterShoulderSlot = {col = 0, row = 2},
        CharacterBackSlot = {col = 0, row = 3},
        CharacterChestSlot = {col = 0, row = 4},
        CharacterShirtSlot = {col = 0, row = 5},
        CharacterTabardSlot = {col = 0, row = 6},
        CharacterWristSlot = {col = 0, row = 7},
        CharacterHandsSlot = {col = 1, row = 0},
        CharacterWaistSlot = {col = 1, row = 1},
        CharacterLegsSlot = {col = 1, row = 2},
        CharacterFeetSlot = {col = 1, row = 3},
        CharacterFinger0Slot = {col = 1, row = 4},
        CharacterFinger1Slot = {col = 1, row = 5},
        CharacterTrinket0Slot = {col = 1, row = 6},
        CharacterTrinket1Slot = {col = 1, row = 7},
    }

    for slotName, gridPos in pairs(slotGridMap) do
        local slot = _G[slotName]
        if slot then
            slot:ClearAllPoints()
            local xOffset = gridStartX + (gridPos.col * cellWidth)
            local yOffset = gridStartY - (gridPos.row * cellHeight)
            slot:SetPoint("TOPLEFT", CharacterFrame, "TOPLEFT", xOffset, yOffset)
        end
    end

    -- Weapons live in the bottom strip, outside the 2-column grid.
    _G.CharacterMainHandSlot:ClearAllPoints()
    _G.CharacterMainHandSlot:SetPoint("BOTTOMLEFT", CharacterFrame, "BOTTOMLEFT", 128, 10)
    _G.CharacterSecondaryHandSlot:ClearAllPoints()
    _G.CharacterSecondaryHandSlot:SetPoint("TOPLEFT", _G.CharacterMainHandSlot, "TOPRIGHT", 12, 0)



    -- The weapon slots' ornamented frame art: the slot's <name>Frame texture and
    -- the edge texture anchored to it, found by identity (a client that adds a
    -- region to item buttons moves their place in GetRegions). Shifting texcoords
    -- off-atlas is cheaper than SetTexture("") and survives Blizzard re-applying the atlas.
    local function HideWeaponSlotArt(slot)
        local frameTex = slot and _G[slot:GetName() .. "Frame"]
        if not frameTex then return end
        frameTex:SetTexCoord(.8, .8, .8, .8, .8, .8, .8, .8)
        local regions = { slot:GetRegions() }
        for i = 1, #regions do
            local r = regions[i]
            if r ~= frameTex and r:GetObjectType() == "Texture" and r:GetNumPoints() > 0
                    and select(2, r:GetPoint(1)) == frameTex then
                r:SetTexCoord(.8, .8, .8, .8, .8, .8, .8, .8)
            end
        end
    end
    HideWeaponSlotArt(_G.CharacterMainHandSlot)
    HideWeaponSlotArt(_G.CharacterSecondaryHandSlot)

    -- Strip icon borders and crop icon texcoords so icons fill the slot cleanly.
    local slotsToHide = {
        "CharacterBackSlot", "CharacterChestSlot", "CharacterFeetSlot",
        "CharacterFinger0Slot", "CharacterFinger1Slot", "CharacterHandsSlot",
        "CharacterHeadSlot", "CharacterLegsSlot", "CharacterMainHandSlot",
        "CharacterNeckSlot", "CharacterSecondaryHandSlot", "CharacterShirtSlot",
        "CharacterShoulderSlot", "CharacterTabardSlot", "CharacterTrinket0Slot",
        "CharacterTrinket1Slot", "CharacterWaistSlot", "CharacterWristSlot"
    }

    for _, slotName in ipairs(slotsToHide) do
        local slot = _G[slotName]
        if slot then
            slot:Show()
            if slot.IconBorder then
                slot.IconBorder:SetTexCoord(.8,.8,.8,.8,.8,.8,.8,.8)
            end
            local iconTexture = _G[slotName .. "IconTexture"]
            if iconTexture then
                local z = (EllesmereUIDB and EllesmereUIDB.charSheetIconZoom) or 0.07
                ns.WSkin.KeepIconCrop(slot, iconTexture, z)
            end
            local normalTexture = _G[slotName .. "NormalTexture"]
            if normalTexture then
                normalTexture:Hide()
            end
        end
    end

    -- Re-apply: the loop above includes the weapon slots and clobbers them.
    HideWeaponSlotArt(_G.CharacterMainHandSlot)
    HideWeaponSlotArt(_G.CharacterSecondaryHandSlot)

    local slotNames = {
        "CharacterHeadSlot", "CharacterNeckSlot", "CharacterShoulderSlot", "CharacterBackSlot",
        "CharacterChestSlot", "CharacterShirtSlot", "CharacterTabardSlot", "CharacterWristSlot",
        "CharacterHandsSlot", "CharacterWaistSlot", "CharacterLegsSlot", "CharacterFeetSlot",
        "CharacterTrinket0Slot", "CharacterTrinket1Slot", "CharacterFinger0Slot", "CharacterFinger1Slot",
        "CharacterMainHandSlot", "CharacterSecondaryHandSlot"
    }
    for _, slotName in ipairs(slotNames) do
        local slot = _G[slotName]
        if slot then
            slot:Show()
            if GetFFD(slot).slotBg then
                GetFFD(slot).slotBg:SetBlendMode("BLEND")
            end
        end
    end

    -- Scale fully owned by Blizzard (SetScale on secure panels taints UIParentPanelManager execution context).
    frame:SetFrameStrata("HIGH")
    -- The equipment set icon picker inherits HIGH from PaperDollFrame, but its template
    -- keeps the icon grid clickable only by sitting one strata above the rest of the popup.
    -- Restore that gap, or the popup's BG and BorderBox cover the grid.
    local gearPopup = _G.GearManagerPopupFrame
    if gearPopup and gearPopup.IconSelector then
        gearPopup.IconSelector:SetFrameStrata("DIALOG")
    end

    -- Frame size is entirely Blizzard's -- no SetWidth/SetHeight or OnUpdate enforcers on the secure frame; our layout fits inside native dimensions.
    if CharacterFrameInset then
        CharacterFrameInset:SetClipsChildren(false)
    end
    GetFFD(frame).sizeCheckDone = true
end

local function SkinCharacterSheet()
    if skinned then return end
    skinned = true

    -- Blizz Default (the stock styles below): Blizzard's own frame,
    -- chrome, tabs, slots, model and sidebar panes stay untouched. Only the
    -- stats section (inside Blizzard's stats pane) and the slot text (beside
    -- Blizzard's slots) are built; every art pass below is skipped.
    if not ns.CharSheetStock() then PreSkinCharacterSheet() end

    local frame = CharacterFrame
    if not frame then return end

    local FRAME_BG_R, FRAME_BG_G, FRAME_BG_B = 0.03, 0.045, 0.05

    local closeBtn = frame.CloseButton or _G.CharacterFrameCloseButton
    if closeBtn and not ns.CharSheetStock() and ns.WSkin and ns.WSkin.CloseButton then
        ns.WSkin.CloseButton(closeBtn)
    end

    local fontPath = EllesmereUI.GetFontPath("blizzardSkin") or STANDARD_TEXT_FONT
    local EG = EllesmereUI.ELLESMERE_GREEN or { r = 0.51, g = 0.784, b = 1 }

    do
        -- Stock styles: Blizzard's own model scene, with the label on a
        -- PaperDollFrame child (hides with the Character tab) above the scene's
        -- level and below its rotate/zoom controls (32px tall at TOP -10).
        local stock = ns.CharSheetStock()
        local modelScene = GetFFD(frame).modelScene or (stock and _G.CharacterModelScene)
        if modelScene and not GetFFD(frame).durabilityModelLabel then
            local durOverlay = CreateFrame("Frame", nil, stock and _G.PaperDollFrame or frame)
            durOverlay:SetFrameLevel(modelScene:GetFrameLevel() + 10)
            durOverlay:EnableMouse(false)
            GetFFD(frame).durabilityOverlay = durOverlay

            local durabilityModelLabel = durOverlay:CreateFontString(nil, "OVERLAY")
            durabilityModelLabel:SetFont(fontPath, 12, "")
            durabilityModelLabel:SetPoint("TOP", modelScene, "TOP", 0, stock and -46 or -8)
            GetFFD(frame).durabilityModelLabel = durabilityModelLabel
        end
        if not GetFFD(frame).durabilityFooterLabel then
            local durabilityFooterLabel = frame:CreateFontString(nil, "OVERLAY")
            durabilityFooterLabel:SetFont(fontPath, 12, "")
            GetFFD(frame).durabilityFooterLabel = durabilityFooterLabel
        end
    end

    local charTabs = {}
    for i = 1, 3 do
        local tab = _G["CharacterFrameTab" .. i]
        if tab and not ns.CharSheetStock() then
            charTabs[#charTabs + 1] = tab
            local regions = { tab:GetRegions() }
            for j = 1, #regions do
                local region = regions[j]
                if region and region:GetObjectType() == "Texture" then
                    region:SetTexture("")
                    if region.SetAtlas then region:SetAtlas("") end
                end
            end
            if tab.Left then tab.Left:SetTexture("") end
            if tab.Middle then tab.Middle:SetTexture("") end
            if tab.Right then tab.Right:SetTexture("") end
            if tab.LeftDisabled then tab.LeftDisabled:SetTexture("") end
            if tab.MiddleDisabled then tab.MiddleDisabled:SetTexture("") end
            if tab.RightDisabled then tab.RightDisabled:SetTexture("") end
            local hl = tab:GetHighlightTexture()
            if hl then hl:SetTexture("") end

            if not GetFFD(tab).bg then
                GetFFD(tab).bg = tab:CreateTexture(nil, "BACKGROUND")
                GetFFD(tab).bg:SetAllPoints()
                GetFFD(tab).bg:SetColorTexture(0.068, 0.056, 0.052, 1)
            end

            if not GetFFD(tab).activeHL then
                local activeHL = tab:CreateTexture(nil, "ARTWORK", nil, -6)
                activeHL:SetAllPoints()
                activeHL:SetColorTexture(1, 1, 1, 0.02)
                activeHL:SetBlendMode("ADD")
                activeHL:Hide()
                GetFFD(tab).activeHL = activeHL
            end

            -- Replace Blizzard's label with our own so font/size are under our control.
            local blizLabel = tab:GetFontString()
            local labelText = blizLabel and blizLabel:GetText() or ("Tab " .. i)
            if blizLabel then blizLabel:SetTextColor(0, 0, 0, 0) end
            tab:SetPushedTextOffset(0, 0)

            if not GetFFD(tab).label then
                local label = tab:CreateFontString(nil, "OVERLAY")
                label:SetFont(fontPath, 9, "")
                label:SetPoint("CENTER", tab, "CENTER", 0, 0)
                label:SetJustifyH("CENTER")
                label:SetText(labelText)
                GetFFD(tab).label = label
                hooksecurefunc(tab, "SetText", function(_, newText)
                    if newText and label then label:SetText(newText) end
                end)
            end

            if not GetFFD(tab).underline then
                local underline = tab:CreateTexture(nil, "OVERLAY", nil, 6)
                if EllesmereUI and EllesmereUI.PanelPP and EllesmereUI.PanelPP.DisablePixelSnap then
                    EllesmereUI.PanelPP.DisablePixelSnap(underline)
                    underline:SetHeight(EllesmereUI.PanelPP.mult or 1)
                else
                    underline:SetHeight(1)
                end
                underline:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0)
                underline:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 0)
                underline:SetColorTexture(EG.r or 0.51, EG.g or 0.784, EG.b or 1, 1)
                EllesmereUI.RegAccent({ type = "solid", obj = underline, a = 1 })
                underline:Hide()
                GetFFD(tab).underline = underline
            end
        end
    end
    -- Uniform one-physical-pixel seam between bottom tabs, as in every other themed window (raw CharacterFrameTab frames sit further apart).
    if ns.WSkin and ns.WSkin.NormalizeTabRow and #charTabs > 0 then ns.WSkin.NormalizeTabRow(charTabs) end

    local function UpdateTabVisuals()
        for i = 1, 3 do
            local tab = _G["CharacterFrameTab" .. i]
            if tab then
                -- PanelTemplates_GetSelectedTab is unreliable here -- Blizzard updates frame.selectedTab before the template helper agrees.
                local isActive = (frame.selectedTab or 1) == i
                if GetFFD(tab).label then
                    GetFFD(tab).label:SetTextColor(1, 1, 1, isActive and 1 or 0.5)
                end
                if GetFFD(tab).underline then
                    GetFFD(tab).underline:SetShown(isActive)
                end
                if GetFFD(tab).activeHL then
                    GetFFD(tab).activeHL:SetShown(isActive)
                end
            end
        end
    end

    -- Faint background on the Reputation + Currency panes, idempotent. Anchored to the inner
    -- ScrollBox so it stays in the list area and never bleeds over the tab chrome.
    local function _ensureTabBg(pane)
        if not pane or GetFFD(pane).bg then return end
        local anchor = pane.ScrollBox or pane.scrollFrame or pane
        local tex = pane:CreateTexture(nil, "BACKGROUND", nil, -7)
        tex:SetColorTexture(0, 0, 0, 0.1)
        tex:SetPoint("TOPLEFT",     anchor, "TOPLEFT",     10, -10)
        tex:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -10,  0)
        GetFFD(pane).bg = tex
    end
    if not ns.CharSheetStock() then
        _ensureTabBg(_G.ReputationFrame)
        _ensureTabBg(_G.TokenFrame)
    end

    -- Tab visibility dispatcher: hook each sub-pane's OnShow (Blizzard drives visibility, we react)
    -- instead of intercepting PanelTemplates_SetTab. Pane OnShow runs inside the secure ShowSubFrame
    -- path, where explicit :Show()/:Hide() (even on our own named frames) flags as a protected call; SetShown does not, so every toggle below uses SetShown.
    -- Stock styles need none of it: everything they build is parented under
    -- PaperDollFrame / CharacterStatsPane, so Blizzard's own tab and sidebar
    -- code shows and hides it, and no Blizzard slot is ever shown or hidden.
    local function ApplyTabVisibility(isCharacterTab)
        if ns.CharSheetStock() then return end
        UpdateTabVisuals()

        if GetFFD(frame).themedSlots then
            for _, slotName in ipairs(GetFFD(frame).themedSlots) do
                local slot = _G[slotName]
                if slot then
                    slot:SetShown(isCharacterTab)
                end
            end
        end

        -- The slot texts and their hover frames follow the tab through their
        -- shared overlay only: each one's own shown state is what its setting
        -- and the slot's item call for.
        if GetFFD(frame).textOverlayFrame then GetFFD(frame).textOverlayFrame:SetShown(isCharacterTab) end

        for _, btnName in ipairs({"EUI_CharSheet_Stats", "EUI_CharSheet_Titles", "EUI_CharSheet_Equipment"}) do
            local btn = _G[btnName]
            if btn then btn:SetShown(isCharacterTab) end
        end

        if GetFFD(frame).modelBgFrame     then GetFFD(frame).modelBgFrame:SetShown(isCharacterTab)     end
        -- The Stats and Titles panels follow Blizzard's sidebar pane they stand
        -- in for (see SyncTopButtons); off every other tab.
        local statsPane = _G.CharacterStatsPane
        local titlesPane = _G.PaperDollFrame and _G.PaperDollFrame.TitleManagerPane
        if GetFFD(frame).statsPanel then
            GetFFD(frame).statsPanel:SetShown(isCharacterTab and (statsPane == nil or statsPane:IsShown()))
        end
        if GetFFD(frame).titlesPanel then
            GetFFD(frame).titlesPanel:SetShown(isCharacterTab and titlesPane ~= nil and titlesPane:IsShown())
        end
        if GetFFD(frame).iLvlText         then GetFFD(frame).iLvlText:SetShown(isCharacterTab)         end
        if GetFFD(frame).sidebarBgFrame   then GetFFD(frame).sidebarBgFrame:SetShown(isCharacterTab)   end
        -- Takes the stat sections with it: a section's own shown state is its
        -- category setting, which the layout pass reads.
        if GetFFD(frame).scrollFrame      then GetFFD(frame).scrollFrame:SetShown(isCharacterTab)      end
        if GetFFD(frame).scrollBar        then GetFFD(frame).scrollBar:SetShown(isCharacterTab)        end
        if GetFFD(frame).socketContainer  then GetFFD(frame).socketContainer:SetShown(isCharacterTab)  end

        if GetFFD(frame).modelScene   then GetFFD(frame).modelScene:SetShown(isCharacterTab)   end
        if GetFFD(frame).modelBgFrame then GetFFD(frame).modelBgFrame:SetShown(isCharacterTab) end
        if EllesmereUI._updateCharSheetDurability then EllesmereUI._updateCharSheetDurability() end
    end

    local function _hookPaneOnShow(pane, isChar)
        if not pane then return end
        pane:HookScript("OnShow", function()
            _ensureTabBg(_G.ReputationFrame)
            _ensureTabBg(_G.TokenFrame)
            ApplyTabVisibility(isChar)
        end)
    end
    if not ns.CharSheetStock() then
        _hookPaneOnShow(_G.PaperDollFrame,  true)
        _hookPaneOnShow(_G.ReputationFrame, false)
        _hookPaneOnShow(_G.TokenFrame,      false)
    end


    ApplyTabVisibility((frame.selectedTab or 1) == 1)

    local statsPanel
    if ns.CharSheetStock() then
        -- Stock styles: a child of Blizzard's stats pane (parked off-screen at
        -- login, see the init below) laid over the pane's own InsetRight slot,
        -- so the stats sidebar tab, Collapse/Expand and the Titles/Equipment
        -- sidebar tabs show and hide it natively. InsetRight keeps its own
        -- inset background, so no backdrop of ours.
        local pane = _G.CharacterStatsPane
        -- The login pass parks the pane only when the sheet skin was on at
        -- login; a skin turned on mid-session (reload declined) parks it here.
        ns.CharSheetParkStatsPane()
        local inset = frame.InsetRight or _G.CharacterFrameInsetRight
        statsPanel = CreateFrame("Frame", "EUI_CharSheet_StatsPanel", pane or frame)
        statsPanel:SetPoint("TOPLEFT",     inset or frame, "TOPLEFT",     3, -3)
        statsPanel:SetPoint("BOTTOMRIGHT", inset or frame, "BOTTOMRIGHT", -3, 2)
        statsPanel:SetFrameLevel((pane or frame):GetFrameLevel() + 5)
    else
    -- Stats panel: fixed-width column pinned down the right of the sheet.
    statsPanel = CreateFrame("Frame", "EUI_CharSheet_StatsPanel", frame)
    statsPanel:SetWidth(190)
    statsPanel:SetPoint("TOPLEFT",    frame, "TOPLEFT",    345, -60)
    statsPanel:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 345,  40)
    statsPanel:SetFrameLevel(50)

    -- Sidebar background lives on frame (not statsPanel) so it stays visible across Character/Titles/Equipment panels.
    local sidebarBgFrame = CreateFrame("Frame", nil, frame)
    sidebarBgFrame:SetFrameLevel(statsPanel:GetFrameLevel() - 1)
    sidebarBgFrame:SetPoint("TOPLEFT", statsPanel, "TOPLEFT", -51, 10)
    sidebarBgFrame:SetPoint("BOTTOMRIGHT", statsPanel, "BOTTOMRIGHT", 0, -10)
    local statsBg = sidebarBgFrame:CreateTexture(nil, "BACKGROUND")
    statsBg:SetColorTexture(0, 0, 0, 0.2)
    statsBg:SetAllPoints()
    GetFFD(frame).statsBg = statsBg
    GetFFD(frame).sidebarBgFrame = sidebarBgFrame
    end

    local INVTYPE_TO_SLOT = {
        INVTYPE_HEAD = {slot = 1, name = "Head"},
        INVTYPE_NECK = {slot = 2, name = "Neck"},
        INVTYPE_SHOULDER = {slot = 3, name = "Shoulder"},
        INVTYPE_CHEST = {slot = 5, name = "Chest"},
        -- Cloth robes report INVTYPE_ROBE instead of INVTYPE_CHEST -- same slot.
        INVTYPE_ROBE = {slot = 5, name = "Chest"},
        INVTYPE_WAIST = {slot = 6, name = "Waist"},
        INVTYPE_LEGS = {slot = 7, name = "Legs"},
        INVTYPE_FEET = {slot = 8, name = "Feet"},
        INVTYPE_WRIST = {slot = 9, name = "Wrist"},
        INVTYPE_HAND = {slot = 10, name = "Hands"},
        INVTYPE_FINGER = {slots = {11, 12}, name = "Ring"},
        INVTYPE_TRINKET = {slots = {13, 14}, name = "Trinket"},
        -- A cloak's equip-location string is INVTYPE_CLOAK, never INVTYPE_BACK.
        -- "Cloak" (not "Back") so this doesn't collide with the "Back" nav-button
        -- key elsewhere in the catalog; matches EUI_UpgradeCalc.lua's slotNames[15].
        INVTYPE_CLOAK = {slot = 15, name = "Cloak"},
        -- One-hand weapons report INVTYPE_WEAPONMAINHAND / INVTYPE_WEAPONOFFHAND;
        -- INVTYPE_MAINHAND / INVTYPE_OFFHAND do not exist and match no item. An
        -- ambiguous one-hander (INVTYPE_WEAPON) can go in either slot.
        INVTYPE_WEAPON = {slots = {16, 17}, name = "Weapon"},
        INVTYPE_WEAPONMAINHAND = {slot = 16, name = "Main Hand"},
        INVTYPE_WEAPONOFFHAND = {slot = 17, name = "Off Hand"},
        -- Caster off-hands (tomes/orbs); the slot mapping is what lets them reach
        -- the allow.offhand gate in IsItemUsableBySpec.
        INVTYPE_HOLDABLE = {slot = 17, name = "Off Hand"},
        -- Bows/guns/crossbows/wands report these equip locations even though they
        -- physically equip into the main-hand slot.
        INVTYPE_RANGEDRIGHT = {slot = 16, name = "Main Hand"},
        INVTYPE_RANGED = {slot = 16, name = "Main Hand"},
        INVTYPE_RELIC = {slot = 18, name = "Relic"},
        INVTYPE_BODY = {slot = 4, name = "Body"},
        INVTYPE_SHIELD = {slot = 17, name = "Shield"},
        INVTYPE_2HWEAPON = {slot = 16, name = "Two-Hand"},
    }

    -- Item level of the equipped item. GetItemInfo's cached itemLevel can be wrong for a
    -- specific instance (upgrade-track pieces); prefer ItemLocation (exact, uncached) then GetDetailedItemLevelInfo -- same precedence as EllesmereUIQoL.lua.
    local function GetEquippedItemLevel(slot)
        if ItemLocation then
            local loc = ItemLocation:CreateFromEquipmentSlot(slot)
            if loc and loc:IsValid() and C_Item.DoesItemExist(loc) then
                return C_Item.GetCurrentItemLevel(loc) or 0
            end
        end
        local itemLink = GetInventoryItemLink("player", slot)
        if itemLink then
            return C_Item.GetDetailedItemLevelInfo(itemLink) or 0
        end
        return 0
    end

    ---------------------------------------------------------------------------
    -- Spec-aware "better item" filter: hardcoded allowlist of weapon subclasses +
    -- shield/offhand usability per spec, so a higher-ilvl but unusable piece (a
    -- shield for Ret, a 2H polearm for Prot) never counts as an upgrade.
    --
    -- Weapon subclass IDs (Enum.ItemWeaponSubclass):
    --   0  Axe1H     1  Axe2H       2  Bow       3  Gun
    --   4  Mace1H    5  Mace2H      6  Polearm   7  Sword1H
    --   8  Sword2H   9  Warglaive   10 Staff     13 Fist
    --   15 Dagger    18 Crossbow    19 Wand
    ---------------------------------------------------------------------------
    local W_AXE1H, W_AXE2H   = 0, 1
    local W_BOW, W_GUN       = 2, 3
    local W_MACE1H, W_MACE2H = 4, 5
    local W_POLEARM          = 6
    local W_SWORD1H, W_SWORD2H = 7, 8
    local W_WARGLAIVE        = 9
    local W_STAFF            = 10
    local W_FIST             = 13
    local W_DAGGER           = 15
    local W_CROSSBOW         = 18
    local W_WAND             = 19

    -- Armor subclasses
    local A_MISC, A_CLOTH, A_LEATHER, A_MAIL, A_PLATE = 0, 1, 2, 3, 4
    local A_SHIELD = 6

    -- Class -> top armor proficiency. Lower tiers are ignored since wearing
    -- below-proficiency armor is never an upgrade for these specs.
    local CLASS_ARMOR = {
        PALADIN = A_PLATE, DEATHKNIGHT = A_PLATE, WARRIOR = A_PLATE,
        HUNTER  = A_MAIL,  SHAMAN      = A_MAIL,  EVOKER  = A_MAIL,
        DRUID   = A_LEATHER, MONK = A_LEATHER, ROGUE = A_LEATHER, DEMONHUNTER = A_LEATHER,
        MAGE    = A_CLOTH, PRIEST      = A_CLOTH, WARLOCK = A_CLOTH,
    }

    -- Per-spec weapon + shield/offhand usability.
    local SPEC_EQUIP = {
        -- Death Knight
        [250] = { weapons = { [W_AXE2H]=1, [W_MACE2H]=1, [W_SWORD2H]=1, [W_POLEARM]=1 } }, -- Blood
        [251] = { weapons = { [W_AXE1H]=1, [W_MACE1H]=1, [W_SWORD1H]=1 } },                 -- Frost (DW 1H)
        [252] = { weapons = { [W_AXE2H]=1, [W_MACE2H]=1, [W_SWORD2H]=1, [W_POLEARM]=1 } }, -- Unholy
        -- Demon Hunter
        [577] = { weapons = { [W_WARGLAIVE]=1, [W_AXE1H]=1, [W_SWORD1H]=1, [W_FIST]=1 } }, -- Havoc
        [581] = { weapons = { [W_WARGLAIVE]=1, [W_AXE1H]=1, [W_SWORD1H]=1, [W_FIST]=1 } }, -- Vengeance
        -- Devourer: daggers and off-hands are a guess; better one hint too many than one too few.
        [1480] = { weapons = { [W_WARGLAIVE]=1, [W_AXE1H]=1, [W_SWORD1H]=1, [W_FIST]=1, [W_DAGGER]=1 }, offhand=true }, -- Devourer
        -- Druid
        [102] = { weapons = { [W_STAFF]=1, [W_POLEARM]=1, [W_MACE2H]=1, [W_DAGGER]=1, [W_MACE1H]=1 }, offhand=true }, -- Balance
        [103] = { weapons = { [W_STAFF]=1, [W_POLEARM]=1, [W_MACE2H]=1, [W_FIST]=1 } },                               -- Feral
        [104] = { weapons = { [W_STAFF]=1, [W_POLEARM]=1, [W_MACE2H]=1 } },                                           -- Guardian
        [105] = { weapons = { [W_STAFF]=1, [W_MACE2H]=1, [W_POLEARM]=1, [W_MACE1H]=1, [W_DAGGER]=1 }, offhand=true }, -- Resto
        -- Hunter
        [253] = { weapons = { [W_BOW]=1, [W_GUN]=1, [W_CROSSBOW]=1 } },           -- BM
        [254] = { weapons = { [W_BOW]=1, [W_GUN]=1, [W_CROSSBOW]=1 } },           -- MM
        [255] = { weapons = { [W_POLEARM]=1, [W_SWORD2H]=1, [W_AXE2H]=1 } },      -- Survival
        -- Mage
        [62]  = { weapons = { [W_STAFF]=1, [W_DAGGER]=1, [W_SWORD1H]=1, [W_WAND]=1 }, offhand=true }, -- Arcane
        [63]  = { weapons = { [W_STAFF]=1, [W_DAGGER]=1, [W_SWORD1H]=1, [W_WAND]=1 }, offhand=true }, -- Fire
        [64]  = { weapons = { [W_STAFF]=1, [W_DAGGER]=1, [W_SWORD1H]=1, [W_WAND]=1 }, offhand=true }, -- Frost
        -- Monk
        [268] = { weapons = { [W_STAFF]=1, [W_POLEARM]=1, [W_FIST]=1, [W_AXE1H]=1, [W_MACE1H]=1, [W_SWORD1H]=1 }, offhand=true }, -- Brewmaster
        [269] = { weapons = { [W_FIST]=1, [W_AXE1H]=1, [W_MACE1H]=1, [W_SWORD1H]=1, [W_STAFF]=1, [W_POLEARM]=1 }, offhand=true }, -- Windwalker
        [270] = { weapons = { [W_STAFF]=1, [W_FIST]=1, [W_AXE1H]=1, [W_MACE1H]=1, [W_SWORD1H]=1 }, offhand=true },                -- Mistweaver
        -- Paladin
        [65]  = { weapons = { [W_MACE1H]=1, [W_SWORD1H]=1, [W_AXE1H]=1 }, shield=true, offhand=true }, -- Holy
        [66]  = { weapons = { [W_MACE1H]=1, [W_SWORD1H]=1, [W_AXE1H]=1 }, shield=true },               -- Prot
        [70]  = { weapons = { [W_MACE2H]=1, [W_SWORD2H]=1, [W_AXE2H]=1, [W_POLEARM]=1,
                              [W_MACE1H]=1, [W_SWORD1H]=1, [W_AXE1H]=1 } },                           -- Ret (2H or DW 1H)
        -- Priest
        [256] = { weapons = { [W_STAFF]=1, [W_WAND]=1, [W_DAGGER]=1, [W_MACE1H]=1 }, offhand=true }, -- Disc
        [257] = { weapons = { [W_STAFF]=1, [W_WAND]=1, [W_DAGGER]=1, [W_MACE1H]=1 }, offhand=true }, -- Holy
        [258] = { weapons = { [W_STAFF]=1, [W_WAND]=1, [W_DAGGER]=1, [W_MACE1H]=1 }, offhand=true }, -- Shadow
        -- Rogue
        [259] = { weapons = { [W_DAGGER]=1 } },                                                                 -- Assassination
        [260] = { weapons = { [W_SWORD1H]=1, [W_MACE1H]=1, [W_AXE1H]=1, [W_FIST]=1, [W_DAGGER]=1 } },           -- Outlaw
        [261] = { weapons = { [W_DAGGER]=1 } },                                                                 -- Subtlety
        -- Shaman
        [262] = { weapons = { [W_STAFF]=1, [W_MACE1H]=1, [W_AXE1H]=1, [W_DAGGER]=1 }, shield=true, offhand=true }, -- Elemental
        [263] = { weapons = { [W_MACE1H]=1, [W_AXE1H]=1, [W_FIST]=1 } },                                           -- Enhancement (DW 1H)
        [264] = { weapons = { [W_STAFF]=1, [W_MACE1H]=1, [W_AXE1H]=1, [W_DAGGER]=1 }, shield=true, offhand=true }, -- Resto
        -- Warlock
        [265] = { weapons = { [W_STAFF]=1, [W_WAND]=1, [W_DAGGER]=1, [W_SWORD1H]=1 }, offhand=true }, -- Affliction
        [266] = { weapons = { [W_STAFF]=1, [W_WAND]=1, [W_DAGGER]=1, [W_SWORD1H]=1 }, offhand=true }, -- Demonology
        [267] = { weapons = { [W_STAFF]=1, [W_WAND]=1, [W_DAGGER]=1, [W_SWORD1H]=1 }, offhand=true }, -- Destruction
        -- Warrior
        [71]  = { weapons = { [W_AXE2H]=1, [W_MACE2H]=1, [W_SWORD2H]=1, [W_POLEARM]=1 } },                 -- Arms
        [72]  = { weapons = { [W_AXE1H]=1, [W_MACE1H]=1, [W_SWORD1H]=1,
                              [W_AXE2H]=1, [W_MACE2H]=1, [W_SWORD2H]=1, [W_POLEARM]=1 } },                 -- Fury
        [73]  = { weapons = { [W_AXE1H]=1, [W_MACE1H]=1, [W_SWORD1H]=1 }, shield=true },                   -- Prot
        -- Evoker
        [1467] = { weapons = { [W_STAFF]=1, [W_POLEARM]=1, [W_MACE1H]=1, [W_SWORD1H]=1, [W_DAGGER]=1, [W_FIST]=1 }, offhand=true },
        [1468] = { weapons = { [W_STAFF]=1, [W_POLEARM]=1, [W_MACE1H]=1, [W_SWORD1H]=1, [W_DAGGER]=1, [W_FIST]=1 }, offhand=true },
        [1473] = { weapons = { [W_STAFF]=1, [W_POLEARM]=1, [W_MACE1H]=1, [W_SWORD1H]=1, [W_DAGGER]=1, [W_FIST]=1 }, offhand=true },
    }

    -- Returns true if the given item is appropriate for the player's current spec.
    -- Only weapons, shields, and armor are gated; rings/trinkets/necks/cloaks pass.
    local function IsItemUsableBySpec(itemLink, equipLoc, classID, subclassID)
        local specIndex = C_SpecializationInfo.GetSpecialization()
        local specID = specIndex and C_SpecializationInfo.GetSpecializationInfo(specIndex)
        local allow = specID and SPEC_EQUIP[specID]
        if not allow then return true end  -- unknown spec: don't filter

        -- Weapons (classID 2): subclass must be in the spec's allowed set.
        if classID == 2 then
            return allow.weapons and allow.weapons[subclassID] == 1 or false
        end

        -- Armor (classID 4): shields and holdable offhands are spec-gated;
        -- other armor pieces must match the class's top armor proficiency.
        if classID == 4 then
            if subclassID == A_SHIELD then
                return allow.shield == true
            end
            if equipLoc == "INVTYPE_HOLDABLE" then
                return allow.offhand == true
            end
            -- Tabards, shirts, cloaks (Misc) are always allowed.
            if subclassID == A_MISC or equipLoc == "INVTYPE_TABARD" or equipLoc == "INVTYPE_BODY" or equipLoc == "INVTYPE_CLOAK" then
                return true
            end
            local _, playerClass = UnitClass("player")
            local topArmor = CLASS_ARMOR[playerClass]
            if topArmor and subclassID ~= topArmor then
                return false
            end
        end

        return true
    end

    -- Cached scan of bag items that are upgrades over equipped gear. Dirtied by the
    -- iLvlUpdateFrame handler below (PLAYER_EQUIPMENT_CHANGED, BAG_UPDATE etc) and by CharacterFrame OnShow, only while the sheet is open.
    local _betterCache = nil
    local _betterDirty = true

    local _ComputeBetterInventoryItems  -- defined below

    local function GetBetterInventoryItems()
        if _betterDirty or not _betterCache then
            _betterCache = _ComputeBetterInventoryItems()
            _betterDirty = false
        end
        return _betterCache
    end

    _ComputeBetterInventoryItems = function()
        local betterItems = {}
        local canDualWield = CanDualWield()

        -- A 2H main-hand leaves slot 17 empty, so GetEquippedItemLevel(17)=0 and any
        -- off-hand/holdable/shield in bags reads as a false upgrade. Suppress slot-17
        -- comparisons while off-hand is truly empty (Titan's Grip keeps a real item there, comparing normally).
        local offHandBlocked = false
        do
            local mhLink = GetInventoryItemLink("player", 16)
            if mhLink and GetInventoryItemLink("player", 17) == nil then
                local _, _, _, mhEquipLoc = C_Item.GetItemInfoInstant(mhLink)
                if mhEquipLoc == "INVTYPE_2HWEAPON"
                    or mhEquipLoc == "INVTYPE_RANGED"
                    or mhEquipLoc == "INVTYPE_RANGEDRIGHT" then
                    offHandBlocked = true
                end
            end
        end

        -- Check all bag slots (0 = backpack, 1-4 = bag slots, 5 = reagent
        -- bag -- included since it can hold any item, not just reagents).
        for bagSlot = 0, 5 do
            local bagSize = C_Container.GetContainerNumSlots(bagSlot)
            for slotIndex = 1, bagSize do
                local itemLink = C_Container.GetContainerItemLink(bagSlot, slotIndex)
                if itemLink then
                    local itemName, _, itemRarity, _, _, _, _, _, equipSlot, itemIcon = C_Item.GetItemInfo(itemLink)
                    -- ItemLocation first (exact, uncached); GetItemInfo's cached itemLevel
                    -- can be stale for a specific instance.
                    local itemLevel
                    if ItemLocation then
                        local loc = ItemLocation:CreateFromBagAndSlot(bagSlot, slotIndex)
                        if loc and loc:IsValid() and C_Item.DoesItemExist(loc) then
                            itemLevel = C_Item.GetCurrentItemLevel(loc)
                        end
                    end
                    -- The inner parentheses keep one value: tonumber would read the second return as the number base.
                    itemLevel = tonumber(itemLevel) or tonumber((C_Item.GetDetailedItemLevelInfo(itemLink)))

                    -- Weapons/armor only, matched via GetItemInfoInstant's locale-independent
                    -- classID/subclassID (Weapon=2, Armor=4) -- GetItemInfo's itemType/itemSubType
                    -- are localized display strings and would filter out non-English clients.
                    -- GetItemInfoInstant returns: 1 itemID, 2 itemType, 3 itemSubType, 4 itemEquipLoc, 5 iconFileID, 6 classID, 7 subClassID.
                    local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemLink)
                    if itemLevel and itemName and (classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor) and equipSlot then
                        -- Spec-aware usability filter (skip shields on Ret, etc.)
                        if not IsItemUsableBySpec(itemLink, equipSlot, classID, subclassID) then
                            -- skip: not usable by current spec
                        else
                            local slotInfo = INVTYPE_TO_SLOT[equipSlot]
                            if slotInfo then
                                local isBetter = false
                                local compareSlots = slotInfo.slots or {slotInfo.slot}
                                local offHandWeaponBlocked = not canDualWield
                                    and (equipSlot == "INVTYPE_WEAPON" or equipSlot == "INVTYPE_WEAPONOFFHAND")

                                for _, slot in ipairs(compareSlots) do
                                    -- A one-hander cannot replace a shield/held item without dual wield.
                                    if not (slot == 17 and (offHandBlocked or offHandWeaponBlocked)) then
                                        local equippedLevel = GetEquippedItemLevel(slot)
                                        if itemLevel > equippedLevel then
                                            isBetter = true
                                            break
                                        end
                                    end
                                end

                                if isBetter then
                                    table.insert(betterItems, {
                                        name = itemName,
                                        level = itemLevel,
                                        rarity = itemRarity or 1,
                                        icon = itemIcon,
                                        slot = slotInfo.name
                                    })
                                end
                            end
                        end
                    end
                end
            end
        end

        -- Keep only the single highest-ilvl candidate per slot
        local bestPerSlot = {}
        for _, item in ipairs(betterItems) do
            local cur = bestPerSlot[item.slot]
            if not cur or item.level > cur.level then
                bestPerSlot[item.slot] = item
            end
        end
        local deduped = {}
        for _, item in pairs(bestPerSlot) do
            deduped[#deduped + 1] = item
        end

        table.sort(deduped, function(a, b) return a.level > b.level end)

        return deduped
    end

    -- M+ Score display (single inline FontString above itemlevel), colored via |cff...|r escapes based on score brackets.
    local mythicRatingLabel = statsPanel:CreateFontString(nil, "OVERLAY")
    mythicRatingLabel:SetFont(fontPath, 12, "")
    -- Positioned below iLvlText once that FontString exists (see below).
    mythicRatingLabel:SetTextColor(0.8, 0.8, 0.8, 1)
    mythicRatingLabel:SetText(L("M+ Score:"))
    GetFFD(frame).mythicRatingLabel = mythicRatingLabel

    -- Alias for call sites that test the value FontString; the label hosts both parts.
    GetFFD(frame).mythicRatingValue = mythicRatingLabel

    -- Itemlevel display: sits just below the 3 tab buttons, inside the panel.
    local iLvlText = statsPanel:CreateFontString(nil, "OVERLAY")
    iLvlText:SetFont(fontPath, 18, "")
    -- buttonHeight(25) + 3 gap; the stock styles have no button row (Blizzard's
    -- own sidebar tabs sit above the pane).
    iLvlText:SetPoint("TOP", statsPanel, "TOP", 0, ns.CharSheetStock() and -8 or -(25 + 3))
    do
        -- Stock styles' "Blizzard UI Color" puts the item level in Blizzard's yellow.
        local blz = ns.CharSheetBlizzColor()
        if blz then iLvlText:SetTextColor(blz.r, blz.g, blz.b, 1) else iLvlText:SetTextColor(0.6, 0.2, 1, 1) end
    end
    GetFFD(frame).iLvlText = iLvlText  -- Store for tab visibility control

    -- PvP Item Level: sits directly below the iLvl text when enabled.
    local pvpIlvlText = statsPanel:CreateFontString(nil, "OVERLAY")
    pvpIlvlText:SetFont(fontPath, 12, "")
    pvpIlvlText:SetTextColor(0.8, 0.8, 0.8, 1)
    pvpIlvlText:SetPoint("TOP", iLvlText, "BOTTOM", 0, -4)
    pvpIlvlText:Hide()
    GetFFD(frame).pvpIlvlText = pvpIlvlText

    -- M+ Score sits below PvP ilvl (or iLvl if PvP is hidden).
    mythicRatingLabel:SetPoint("TOP", pvpIlvlText, "BOTTOM", 0, -4)

    local durabilityHeaderLabel = statsPanel:CreateFontString(nil, "OVERLAY")
    durabilityHeaderLabel:SetFont(fontPath, 12, "")
    durabilityHeaderLabel:Hide()
    GetFFD(frame).durabilityHeaderLabel = durabilityHeaderLabel

    local function GetDurabilityHeaderAnchor()
        local ffd = GetFFD(frame)
        if ffd.mythicRatingLabel and ffd.mythicRatingLabel:IsShown() then
            return ffd.mythicRatingLabel
        end
        if ffd.pvpIlvlText and ffd.pvpIlvlText:IsShown() then
            return ffd.pvpIlvlText
        end
        return ffd.iLvlText
    end

    local function AnchorDurabilityFooterLabel(footerLabel)
        if not footerLabel then return end
        footerLabel:ClearAllPoints()
        local socketPanel = _G.EUI_CharSheet_SocketPanel
        local seasonPanel = _G.EUI_CharSheet_SeasonPanel
        if socketPanel and socketPanel:IsShown() then
            footerLabel:SetPoint("RIGHT", socketPanel, "LEFT", -8, 0)
        elseif seasonPanel and seasonPanel:IsShown() then
            footerLabel:SetPoint("RIGHT", seasonPanel, "LEFT", -8, 0)
        else
            footerLabel:SetPoint("RIGHT", frame, "BOTTOMRIGHT", -10, 6)
        end
    end

    -- Labels are created once above (model/footer at skin time, header just
    -- above); the ffd handle is stable, so no per-call lookups or closures.
    local durFfd = GetFFD(frame)
    local function HideAllDurabilityLabels()
        if durFfd.durabilityModelLabel then durFfd.durabilityModelLabel:Hide() end
        if durFfd.durabilityHeaderLabel then durFfd.durabilityHeaderLabel:Hide() end
        if durFfd.durabilityFooterLabel then durFfd.durabilityFooterLabel:Hide() end
        if durFfd.durabilityOverlay then durFfd.durabilityOverlay:Hide() end
    end

    -- Zero cost while off or closed: the durability event is registered only
    -- while the feature is enabled AND the sheet is shown (OnShow/OnHide +
    -- the options toggle re-sync); the OnShow pass paints the first value.
    local durEvents
    local UpdateDurabilityDisplay
    local function SyncDurabilityEvents()
        local want = EllesmereUIDB and EllesmereUIDB.showCharSheetDurability and frame:IsShown()
        if want then
            if not durEvents then
                durEvents = CreateFrame("Frame")
                durEvents:SetScript("OnEvent", function() UpdateDurabilityDisplay() end)
            end
            durEvents:RegisterEvent("UPDATE_INVENTORY_DURABILITY")
            -- Self-repair items recalculate alerts without firing the durability
            -- event (Blizzard's DurabilityFrame itself rides the alert event).
            durEvents:RegisterEvent("UPDATE_INVENTORY_ALERTS")
        elseif durEvents then
            durEvents:UnregisterEvent("UPDATE_INVENTORY_DURABILITY")
            durEvents:UnregisterEvent("UPDATE_INVENTORY_ALERTS")
        end
    end

    UpdateDurabilityDisplay = function()
        SyncDurabilityEvents()
        -- Stock styles: the labels ride Blizzard's own panes (the stats pane,
        -- the PaperDollFrame overlay), whose tab code shows and hides them.
        if not (EllesmereUIDB and EllesmereUIDB.showCharSheetDurability)
            or not (ns.CharSheetStock() or (PaperDollFrame and PaperDollFrame:IsShown())) then
            HideAllDurabilityLabels()
            return
        end

        local modelLabel = durFfd.durabilityModelLabel
        local headerLabel = durFfd.durabilityHeaderLabel
        local footerLabel = durFfd.durabilityFooterLabel
        local overlay = durFfd.durabilityOverlay
        local location = EllesmereUIDB.charSheetDurabilityLocation or "model"
        -- Blizzard's own frame has no free footer strip: the stock styles show
        -- a Frame Footer pick in the stats header instead.
        if location == "footer" and ns.CharSheetStock() then location = "header" end
        local showLabel = EllesmereUIDB.charSheetDurabilityShowLabel ~= false
        local pct = GetDurabilityPercent()
        local r, g, b = GetDurabilityTextColor(pct)
        local text = FormatDurabilityText(pct, showLabel)

        HideAllDurabilityLabels()

        if location == "header" and headerLabel then
            local anchor = GetDurabilityHeaderAnchor()
            if anchor then
                headerLabel:ClearAllPoints()
                headerLabel:SetPoint("TOP", anchor, "BOTTOM", 0, -4)
            end
            headerLabel:SetText(text)
            headerLabel:SetTextColor(r, g, b, 1)
            headerLabel:Show()
        elseif location == "footer" and footerLabel then
            AnchorDurabilityFooterLabel(footerLabel)
            footerLabel:SetText(text)
            footerLabel:SetTextColor(r, g, b, 1)
            footerLabel:Show()
        elseif modelLabel then
            modelLabel:SetText(text)
            modelLabel:SetTextColor(r, g, b, 1)
            modelLabel:Show()
            if overlay then overlay:Show() end
        end
    end

    EllesmereUI._updateCharSheetDurability = UpdateDurabilityDisplay

    -- SkinCharacterSheet runs once (guarded), so these hooks install once.
    frame:HookScript("OnShow", UpdateDurabilityDisplay)
    frame:HookScript("OnHide", SyncDurabilityEvents)

    UpdateDurabilityDisplay()

    -- Button overlay for itemlevel tooltip
    local iLvlButton = CreateFrame("Button", nil, statsPanel)
    iLvlButton:SetPoint("TOPLEFT",     iLvlText, "TOPLEFT",     -10, 4)
    iLvlButton:SetPoint("BOTTOMRIGHT", iLvlText, "BOTTOMRIGHT", 10, -4)
    iLvlButton:SetFrameLevel(statsPanel:GetFrameLevel() + 3)
    iLvlButton:EnableMouse(true)
    iLvlButton:SetScript("OnEnter", function(self)
        local betterItems = GetBetterInventoryItems()

        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L("Equipped Item Level"), 0.6, 0.2, 1, 1)

        if #betterItems > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(
                string.format(L("You have %d better item%s in inventory"), #betterItems, #betterItems == 1 and "" or "s"),
                0.2, 1, 0.2
            )
            GameTooltip:AddLine(" ")

            -- Show up to 10 items with icons and slots (slot on right side)
            local maxShow = math.min(#betterItems, 10)
            for i = 1, maxShow do
                local item = betterItems[i]
                local leftText = string.format("|T%s:16|t  %s (iLvl %d)", item.icon, item.name, item.level)
                GameTooltip:AddDoubleLine(leftText, L(item.slot), 1, 1, 1, 0.7, 0.7, 0.7)
            end

            if #betterItems > 10 then
                GameTooltip:AddLine(
                    string.format(L("  ... and %d more"), #betterItems - 10),
                    0.7, 0.7, 0.7
                )
            end
        else
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L("No better items in inventory"), 0.7, 0.7, 0.7, true)
        end

        -- Calculate minimum width based on longest item text
        local maxWidth = 250
        if #betterItems > 0 then
            local maxShow = math.min(#betterItems, 10)
            for i = 1, maxShow do
                local item = betterItems[i]
                local text = string.format("%s (iLvl %d) - %s", item.name, item.level, L(item.slot))
                -- Rough estimate: ~6 pixels per character + icon space
                local estimatedWidth = #text * 6 + 30
                if estimatedWidth > maxWidth then
                    maxWidth = estimatedWidth
                end
            end
        end
        GameTooltip:SetMinimumWidth(maxWidth)
        GameTooltip:Show()
    end)
    iLvlButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    local function UpdateItemLevelDisplay()
        local avgItemLevel, avgItemLevelEquipped, avgItemLevelPvP = GetAverageItemLevel()
        local avgFormatted = format("%.2f", avgItemLevel)
        local avgEquippedFormatted = format("%.2f", avgItemLevelEquipped)

        -- Show "/ max" only when a spec-usable upgrade sits in bags and max != equipped
        -- (equal is redundant; with no usable upgrade, max reflects unequipable items).
        if avgEquippedFormatted ~= avgFormatted and #GetBetterInventoryItems() > 0 then
            iLvlText:SetText(format("%s / %s", avgEquippedFormatted, avgFormatted))
        else
            iLvlText:SetText(avgEquippedFormatted)
        end

        -- Stock styles: the parent panes drive visibility (see durability).
        local isCharTab = ns.CharSheetStock() or (PaperDollFrame and PaperDollFrame:IsShown())
        local showPvP = EllesmereUIDB and EllesmereUIDB.showPvpItemLevel
        local pvpVisible = false
        if showPvP and avgItemLevelPvP and avgItemLevelPvP > 0 and GetFFD(frame).pvpIlvlText then
            GetFFD(frame).pvpIlvlText:SetText(EllesmereUI.Lf("PvP iLvl: |cff00cc66%d|r", math.floor(avgItemLevelPvP)))
            GetFFD(frame).pvpIlvlText:SetShown(isCharTab)
            pvpVisible = isCharTab
        elseif GetFFD(frame).pvpIlvlText then
            GetFFD(frame).pvpIlvlText:Hide()
        end

        -- Re-anchor M+ Score: below PvP ilvl when visible, below iLvl when not
        if GetFFD(frame).mythicRatingLabel then
            GetFFD(frame).mythicRatingLabel:ClearAllPoints()
            local anchor = pvpVisible and pvpIlvlText or iLvlText
            GetFFD(frame).mythicRatingLabel:SetPoint("TOP", anchor, "BOTTOM", 0, -4)
        end

        -- M+ Score if enabled. PaperDollFrame:IsShown() is the truth-source for the
        -- active sub-pane (selectedTab is unreliable on the initial open path).
        if EllesmereUIDB and EllesmereUIDB.showMythicRating and GetFFD(frame).mythicRatingLabel then
            local mythicRating = C_ChallengeMode.GetOverallDungeonScore()
            if mythicRating and mythicRating > 0 then
                local score = math.floor(mythicRating)
                local hex = ns.GetMPScoreHex(score)
                GetFFD(frame).mythicRatingLabel:SetText(L("M+ Score:") .. string.format(" |cff%s%d|r", hex, score))
                GetFFD(frame).mythicRatingLabel:SetShown(isCharTab)
            else
                GetFFD(frame).mythicRatingLabel:Hide()
            end
        elseif GetFFD(frame).mythicRatingLabel then
            GetFFD(frame).mythicRatingLabel:Hide()
        end

        if EllesmereUI._updateCharSheetDurability then
            EllesmereUI._updateCharSheetDurability()
        end
    end

    -- Event-driven refresh of the stats panel (ilvl + M+ score); zero cost when idle:
    -- inventory/spec/challenge-mode changes, registered only while the sheet is
    -- open (the OnShow pass below repaints whatever changed while it was closed).
    local iLvlUpdateFrame = CreateFrame("Frame")
    local _ILVL_EVENTS = {
        "PLAYER_EQUIPMENT_CHANGED", "UNIT_INVENTORY_CHANGED", "BAG_UPDATE",
        "PLAYER_SPECIALIZATION_CHANGED", "CHALLENGE_MODE_COMPLETED", "PLAYER_AVG_ITEM_LEVEL_UPDATE",
        -- GetItemInfo returns nil for uncached bag items; without this event such an
        -- item drops out of the better-items scan permanently (nothing else re-dirties it).
        "GET_ITEM_INFO_RECEIVED",
    }
    frame:HookScript("OnShow", function()
        for _, ev in ipairs(_ILVL_EVENTS) do iLvlUpdateFrame:RegisterEvent(ev) end
    end)
    frame:HookScript("OnHide", function() iLvlUpdateFrame:UnregisterAllEvents() end)
    -- The build runs inside the first OnShow, after that open's hooks fired.
    if frame:IsShown() then
        for _, ev in ipairs(_ILVL_EVENTS) do iLvlUpdateFrame:RegisterEvent(ev) end
    end
    local _betterItemsRefreshTimer
    local function QueueBetterItemsRefresh()
        if _betterItemsRefreshTimer then
            _betterItemsRefreshTimer:Cancel()
            _betterItemsRefreshTimer = nil
        end
        _betterItemsRefreshTimer = C_Timer.NewTimer(0.12, function()
            _betterItemsRefreshTimer = nil
            if not (frame and frame:IsShown()) then return end
            _betterDirty = true
            UpdateItemLevelDisplay()
        end)
    end
    -- One repaint per frame: a gear change storms several of these events.
    local QueueItemLevelDisplay = ns.WSkin.Debounce(function()
        if frame:IsShown() then UpdateItemLevelDisplay() end
    end)
    iLvlUpdateFrame:SetScript("OnEvent", function(_, event, unit)
        if event == "UNIT_INVENTORY_CHANGED" and unit ~= "player" then return end
        if event == "GET_ITEM_INFO_RECEIVED" then
            -- Gate on sheet-open BEFORE queueing: this event storms during normal play,
            -- and the cancel-and-recreate timer would still allocate every call while closed.
            if frame and frame:IsShown() then
                QueueBetterItemsRefresh()
            end
            return
        end
        if not (frame and frame:IsShown()) then return end
        _betterDirty = true
        QueueItemLevelDisplay()
    end)
    -- Each open scans the bags once even when the text needs no scan: that asks the
    -- game for item data not loaded yet, so the tooltip's first hover lists it all.
    frame:HookScript("OnShow", function()
        _betterDirty = true
        GetBetterInventoryItems()
        UpdateItemLevelDisplay()
    end)
    GetBetterInventoryItems()
    UpdateItemLevelDisplay()

    -- Store callback for option changes (M+ rating and PvP ilvl)
    EllesmereUI._updateMythicRatingDisplay = function()
        UpdateItemLevelDisplay()
        if EllesmereUI._updateScrollHeaderOffset then
            EllesmereUI._updateScrollHeaderOffset()
        end
    end
    EllesmereUI._updatePvpIlvlDisplay = EllesmereUI._updateMythicRatingDisplay

    -- Scroll frame starts below button+iLvl+M+ header, fills to bottom-right (right
    -- padding clears scrollbar). HEADER_H = button(25)+iLvl(18)+M+(12)+gaps(~14);
    -- the stock styles have no button row and start the iLvl 20px higher. They
    -- also sit flush in Blizzard's inset, so the rows get a left margin matching
    -- the 12px the scrollbar reserves on the right.
    local HEADER_H = ns.CharSheetStock() and 55 or 75
    local scrollFrame = CreateFrame("ScrollFrame", "EUI_CharSheet_ScrollFrame", statsPanel)
    scrollFrame:SetPoint("TOPLEFT", statsPanel, "TOPLEFT", ns.CharSheetStock() and 12 or 0, -HEADER_H)
    scrollFrame:SetPoint("BOTTOMRIGHT", statsPanel, "BOTTOMRIGHT", -12, 2)
    scrollFrame:SetFrameLevel(statsPanel:GetFrameLevel() + 1)
    GetFFD(frame).scrollFrame = scrollFrame

    -- Scroll child: no anchors (the scroll frame positions it internally); width
    -- tracks the scroll frame whenever the panel resizes.
    local scrollChild = CreateFrame("Frame", "EUI_CharSheet_ScrollChild", scrollFrame)
    scrollChild:SetWidth(200)  -- temporary; resized by OnSizeChanged below
    scrollFrame:SetScrollChild(scrollChild)
    scrollFrame:HookScript("OnSizeChanged", function(self, w)
        if w and w > 0 then scrollChild:SetWidth(w) end
    end)
    -- Apply once in case OnSizeChanged doesn't fire before first paint.
    if scrollFrame:GetWidth() and scrollFrame:GetWidth() > 0 then
        scrollChild:SetWidth(scrollFrame:GetWidth())
    end

    -- Custom thin scrollbar pinned to owner's right edge; thumb responds to wheel +
    -- drag. Opts: trackOwner, topInset/bottomInset, rightInset. Returns the track.
    local function AttachCustomScrollbar(scrollFrame, scrollChild, opts)
        opts = opts or {}
        local trackOwner  = opts.trackOwner  or scrollFrame
        local rightInset  = opts.rightInset  or -2
        local topInset    = opts.topInset    or 0
        local bottomInset = opts.bottomInset or 0
        local SCROLLBAR_W, SCROLLBAR_ALPHA, SCROLL_STEP_PX, THUMB_MIN_H = 3, 0.2, 20, 20

        local track = CreateFrame("Frame", nil, trackOwner)
        track:SetWidth(SCROLLBAR_W)
        track:SetPoint("TOPRIGHT",    trackOwner, "TOPRIGHT",    rightInset, topInset)
        track:SetPoint("BOTTOMRIGHT", trackOwner, "BOTTOMRIGHT", rightInset, bottomInset)
        track:SetFrameLevel(scrollFrame:GetFrameLevel() + 2)
        track:Hide()

        local thumb = CreateFrame("Button", nil, track)
        thumb:SetWidth(SCROLLBAR_W)
        thumb:SetHeight(THUMB_MIN_H)
        thumb:EnableMouse(true)
        local thumbTex = thumb:CreateTexture(nil, "ARTWORK")
        thumbTex:SetColorTexture(1, 1, 1, SCROLLBAR_ALPHA)
        thumbTex:SetAllPoints()

        local function _info()
            local contentH = scrollChild:GetHeight() or 0
            local viewH    = scrollFrame:GetHeight() or 0
            return contentH, viewH, math.max(0, contentH - viewH)
        end

        local function UpdateThumb()
            local contentH, viewH, maxScroll = _info()
            if contentH <= 0 or viewH <= 0 or maxScroll <= 0 then
                track:Hide(); return
            end
            track:Show()
            local ext     = math.min(1, viewH / contentH)
            local pct     = math.max(0, math.min(1, scrollFrame:GetVerticalScroll() / maxScroll))
            local trackH  = track:GetHeight()
            local thumbH  = math.max(THUMB_MIN_H, trackH * ext)
            thumb:SetHeight(thumbH)
            local maxTravel = math.max(0, trackH - thumbH)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOP", track, "TOP", 0, -(pct * maxTravel))
        end
        track._update = UpdateThumb

        scrollFrame:HookScript("OnVerticalScroll", UpdateThumb)
        scrollFrame:HookScript("OnSizeChanged",    UpdateThumb)
        scrollChild:HookScript("OnSizeChanged",    UpdateThumb)

        local function refreshVerticalScroll()
            local _, _, maxScroll = _info()
            -- Unconditional on maxScroll so it still clamps after a collapse disables scrolling.
            local newScroll = math.max(0, math.min(maxScroll, scrollFrame:GetVerticalScroll()))
            scrollFrame:SetVerticalScroll(newScroll)
        end
        track._refreshVerticalScroll = refreshVerticalScroll

        scrollFrame:EnableMouseWheel(true)
        scrollFrame:SetScript("OnMouseWheel", function(_, delta)
            local _, _, maxScroll = _info()
            if maxScroll <= 0 then return end
            local newScroll = math.max(0, math.min(maxScroll, scrollFrame:GetVerticalScroll() - delta * SCROLL_STEP_PX))
            scrollFrame:SetVerticalScroll(newScroll)
        end)

        -- Drag state + handler. OnUpdate installs only during an active drag (else
        -- every visible scrollbar would run it every frame, ~120 calls/sec idle).
        local drag = { active = false, startY = 0, startScroll = 0 }
        local function _dragThumbOnUpdate(self)
            if not drag.active then
                self:SetScript("OnUpdate", nil)
                return
            end
            if not IsMouseButtonDown("LeftButton") then
                drag.active = false
                self:SetScript("OnUpdate", nil)
                return
            end
            local _, _, maxScroll = _info()
            if maxScroll <= 0 then return end
            local _, y = GetCursorPosition()
            y = y / UIParent:GetEffectiveScale()
            local dy = drag.startY - y
            local trackH    = track:GetHeight()
            local maxTravel = math.max(1, trackH - thumb:GetHeight())
            scrollFrame:SetVerticalScroll(
                math.max(0, math.min(maxScroll, drag.startScroll + (dy / maxTravel) * maxScroll)))
        end
        thumb:SetScript("OnMouseDown", function(self, button)
            if button ~= "LeftButton" then return end
            local _, y = GetCursorPosition()
            drag.active = true
            drag.startY = y / UIParent:GetEffectiveScale()
            drag.startScroll = scrollFrame:GetVerticalScroll()
            self:SetScript("OnUpdate", _dragThumbOnUpdate)
        end)
        thumb:SetScript("OnMouseUp", function(self, button)
            if button == "LeftButton" then
                drag.active = false
                self:SetScript("OnUpdate", nil)
            end
        end)
        -- No OnHide handler: the stock styles host the stats list under
        -- Blizzard's stats pane, whose Hide runs inside the sidebar switch
        -- (a handler there taints the Equipment Manager rows built next).
        -- The drag OnUpdate already ends itself once the button is up.

        return track
    end

    -- Stats scrollbar
    local scrollTrack = AttachCustomScrollbar(scrollFrame, scrollChild, {
        trackOwner = statsPanel,
        topInset   = -HEADER_H,
    })
    GetFFD(frame).scrollBar              = scrollTrack
    GetFFD(frame).updateScrollThumb      = scrollTrack._update
    GetFFD(frame).refreshVerticalScroll  = scrollTrack._refreshVerticalScroll

    -- Re-anchor scroll frame/track top edge to PvP iLvl + M+ Score visibility;
    -- each hidden line collapses 16px so the stat sections start higher.
    EllesmereUI._updateScrollHeaderOffset = function()
        local showMP = EllesmereUIDB and EllesmereUIDB.showMythicRating
        if showMP and C_ChallengeMode and C_ChallengeMode.GetOverallDungeonScore then
            local score = C_ChallengeMode.GetOverallDungeonScore()
            if not score or score <= 0 then showMP = false end
        end
        local showPvP = EllesmereUIDB and EllesmereUIDB.showPvpItemLevel
        if showPvP and GetAverageItemLevel then
            local _, _, pvp = GetAverageItemLevel()
            if not pvp or pvp <= 0 then showPvP = false end
        end
        -- HEADER_H includes M+'s line; each hidden line collapses 16px, each extra adds 16px.
        local h = HEADER_H
        if not showMP then h = h - 16 end
        if showPvP then h = h + 16 end
        local durLoc = EllesmereUIDB and EllesmereUIDB.charSheetDurabilityLocation or "model"
        if durLoc == "footer" and ns.CharSheetStock() then durLoc = "header" end
        local showDurHeader = EllesmereUIDB and EllesmereUIDB.showCharSheetDurability
            and durLoc == "header"
        if showDurHeader then h = h + 16 end
        scrollFrame:ClearAllPoints()
        scrollFrame:SetPoint("TOPLEFT",     statsPanel, "TOPLEFT",     ns.CharSheetStock() and 12 or 0,  -h)
        scrollFrame:SetPoint("BOTTOMRIGHT", statsPanel, "BOTTOMRIGHT", -12, 2)
        scrollTrack:ClearAllPoints()
        scrollTrack:SetPoint("TOPRIGHT",    statsPanel, "TOPRIGHT",    -2, -h)
        scrollTrack:SetPoint("BOTTOMRIGHT", statsPanel, "BOTTOMRIGHT", -2,  0)
        if GetFFD(frame).updateScrollThumb then GetFFD(frame).updateScrollThumb() end
    end
    EllesmereUI._updateScrollHeaderOffset()

    local function GetCrestValue(currencyID)
        if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
            local info = C_CurrencyInfo.GetCurrencyInfo(currencyID)
            if info then
                return info.quantity or 0
            end
        end
        return 0
    end

    -- SEASON UPDATE: the crest currency ids and their caps (season 2 Mistcrests),
    -- with the Crests stat rows below. Fallback only: GetCrestMaxValue prefers
    -- the API's live seasonal max.
    local crestMaxValues = {
        [3446] = 400,  -- Myth
        [3445] = 400,  -- Hero
        [3444] = 700,  -- Champion
        [3443] = 700,  -- Veteran
        [3442] = 700,  -- Adventurer
    }

    -- Crest max: prefer the API's seasonal max, fall back to the table above.
    local function GetCrestMaxValue(currencyID)
        local currencyInfo = C_CurrencyInfo.GetCurrencyInfo(currencyID)
        if currencyInfo and currencyInfo.maxQuantity then
            return currencyInfo.maxQuantity
        end
        return crestMaxValues[currencyID] or 3000
    end

    local function ShouldShowStat(statShowWhen)
        if not statShowWhen then return true end  -- Show by default if no condition

        if statShowWhen == "brewmaster" then
            local specIndex = C_SpecializationInfo.GetSpecialization()
            if specIndex then
                local specId = (C_SpecializationInfo.GetSpecializationInfo(specIndex))
                return specId == 268  -- Brewmaster Monk
            end
            return false
        end

        return true
    end

    -- Per-crest visibility: each crest stat carries a showCrestKey, toggled
    -- individually from the options cog. Absent DB key means visible.
    local function ShouldShowCrest(stat)
        if not stat or not stat.showCrestKey then return true end
        return not (EllesmereUIDB
            and EllesmereUIDB["showCrest_" .. stat.showCrestKey] == false)
    end

    -- Opt-in stat rows: always created, visibility gated only, so toggles apply
    -- without /reload. Default hidden (DB flag must be explicitly true); showIf
    -- adds a live capability check on top of that choice.
    local function ShouldShowOptionalStat(stat)
        if not stat then return true end
        if stat.showKey and not (EllesmereUIDB and EllesmereUIDB[stat.showKey] == true) then
            return false
        end
        if stat.showIf and not stat.showIf() then return false end
        return true
    end

    -- Max mana pool. Reads 0 for classes with none (Warrior, Rogue, DK, DH), gating the Mana row -- the same check PaperDollFrame uses for alternate mana.
    local function PlayerMaxMana()
        return UnitPowerMax("player", Enum.PowerType.Mana) or 0
    end

    local function GetFilteredAttributeStats()
        local spec = C_SpecializationInfo.GetSpecialization()
        local primaryStatIndex = 4  -- default Intellect

        if spec then
            -- Get primary stat directly from spec info (6th return value)
            local _, _, _, _, _, primaryStat = C_SpecializationInfo.GetSpecializationInfo(spec)
            primaryStatIndex = primaryStat or 4
        end

        local primaryStatNames = { "Strength", "Agility", "Stamina", "Intellect" }
        local primaryStat = primaryStatNames[primaryStatIndex]

        -- Fixed order: Primary, Stamina, Health, Mana. Mana always stays in the list
        -- (row count must stay stable -- RefreshAttributeStats pairs rows to this
        -- list by index on a spec change); visibility is handled separately.
        return {
            { name = primaryStat, func = function() return UnitStat("player", primaryStatIndex) end, statIndex = primaryStatIndex, tooltip = (primaryStatIndex == 1 and L("Increases melee attack power")) or (primaryStatIndex == 2 and L("Increases dodge chance and melee attack power")) or (primaryStatIndex == 4 and L("Increase the magnitude of your attacks and Abilities")) or L("Primary stat") },
            { name = "Stamina", func = function() return UnitStat("player", 3) end, statIndex = 3, tooltip = L("Increases health") },
            { name = "Health", func = function() return UnitHealthMax("player") end, tooltip = L("The amount of damage you can take") },
            { name = "Mana", func = PlayerMaxMana, showKey = "showManaStat",
              showIf = function() return PlayerMaxMana() > 0 end,
              tooltip = L("The size of your mana pool") },
        }
    end

    -- Default category colors
    local DEFAULT_CATEGORY_COLORS = {
        Attributes = { r = 0.047, g = 0.824, b = 0.616 },
        ["Secondary Stats"] = { r = 0.471, g = 0.255, b = 0.784 },
        ["Tertiary Stats"] = { r = 0.859, g = 0.325, b = 0.855 },
        Attack = { r = 1, g = 0.353, b = 0.122 },
        Defense = { r = 0.247, g = 0.655, b = 1 },
        Crests = { r = 1, g = 0.784, b = 0.341 },
        PvP = { r = 0.671, g = 0.431, b = 0.349 },
    }

    local function GetCategoryColor(title)
        local blizz = ns.CharSheetBlizzColor()
        if blizz then return blizz end
        local useCustom = EllesmereUIDB and EllesmereUIDB.statCategoryUseColor and EllesmereUIDB.statCategoryUseColor[title]
        if useCustom then
            local custom = EllesmereUIDB and EllesmereUIDB.statCategoryColors and EllesmereUIDB.statCategoryColors[title]
            if custom then return custom end
        end
        return DEFAULT_CATEGORY_COLORS[title] or { r = 1, g = 1, b = 1 }
    end

    local function GetStatSectionsOrder()
        local defaultOrder = {
            {
                title = "Attributes",
                colorKey = "Attributes",
                color = GetCategoryColor("Attributes"),
                stats = GetFilteredAttributeStats()
            },
            {
                title = "Secondary",
                colorKey = "Secondary Stats",
                settingKey = "SecondaryStats",
                color = GetCategoryColor("Secondary Stats"),
                stats = {
                    { name = "Critical Strike", func = function() return (EllesmereUI.PlayerCritChance()) end, format = "%.2f%%", rawFunc = function() local _, critCR = EllesmereUI.PlayerCritChance(); return GetCombatRating(critCR) or 0 end },
                    { name = "Haste", func = function() return UnitSpellHaste("player") or 0 end, format = "%.2f%%", rawFunc = function() return GetCombatRating(CR_HASTE_MELEE) or 0 end },
                    { name = "Mastery", func = function() return GetMasteryEffect() or 0 end, format = "%.2f%%", rawFunc = function() return GetCombatRating(CR_MASTERY) or 0 end },
                    { name = "Versatility", func = function()
                        local rating = GetCombatRatingBonus(CR_VERSATILITY_DAMAGE_DONE) or 0
                        local base = GetVersatilityBonus(CR_VERSATILITY_DAMAGE_DONE) or 0
                        if issecretvalue(rating) or issecretvalue(base) then return rating end
                        return rating + base
                    end, format = "%.2f%%", rawFunc = function() return GetCombatRating(CR_VERSATILITY_DAMAGE_DONE) or 0 end },
                }
            },
            {
                title = "Tertiary",
                colorKey = "Tertiary Stats",
                settingKey = "Tertiary",
                color = GetCategoryColor("Tertiary Stats"),
                stats = {
                    -- GetLifesteal/GetAvoidance/GetSpeed return TOTAL percent (incl.
                    -- talent/racial bonuses); GetCombatRatingBonus is rating-only and
                    -- misses e.g. Shadow Priest's +2% innate leech talent.
                    { name = "Leech",     func = function() return GetLifesteal() or 0 end, format = "%.2f%%", rawFunc = function() return GetCombatRating(CR_LIFESTEAL) or 0 end },
                    { name = "Avoidance", func = function() return GetAvoidance() or 0 end, format = "%.2f%%", rawFunc = function() return GetCombatRating(CR_AVOIDANCE) or 0 end },
                    { name = "Speed",     func = function() return GetSpeed()     or 0 end, format = "%.2f%%", rawFunc = function() return GetCombatRating(CR_SPEED)     or 0 end },
                }
            },
            {
                title = "Attack",
                colorKey = "Attack",
                color = GetCategoryColor("Attack"),
                stats = {
                    { name = "Spell Power", func = function() return GetSpellBonusDamage(7) end, tooltip = L("Increases the power of your spells and abilities") },
                    { name = "Attack Speed", func = function() return UnitAttackSpeed("player") or 0 end, format = "%.2f", tooltip = L("Seconds between two attacks") },
                }
            },
            {
                title = "Defense",
                colorKey = "Defense",
                color = GetCategoryColor("Defense"),
                stats = {
                    { name = "Armor", func = function() local base, effectiveArmor = UnitArmor("player") return effectiveArmor end, tooltip = L("Reduces physical damage taken") },
                    { name = "Dodge", func = function() return GetDodgeChance() or 0 end, format = "%.2f%%", tooltip = L("Chance to avoid melee attacks") },
                    { name = "Parry", func = function() return GetParryChance() or 0 end, format = "%.2f%%", tooltip = L("Chance to deflect melee attacks") },
                    { name = "Block", func = function() return GetBlockChance() or 0 end, format = "%.2f%%", tooltip = L("Chance to block incoming attacks with a shield") },
                    { name = "Stagger Effect", func = function() return C_PaperDollInfo.GetStaggerPercentage("player") or 0 end, format = "%.2f%%", showWhen = "brewmaster", tooltip = L("Converts damage into a delayed effect") },
                }
            },
            {
                title = "Crests",
                colorKey = "Crests",
                color = GetCategoryColor("Crests"),
                -- SEASON UPDATE: the season's crest currency ids, highest tier first.
                stats = {
                    { name = "Myth", showCrestKey = "Myth", func = function() return GetCrestValue(3446) end, format = "%d", currencyID = 3446 },
                    { name = "Hero", showCrestKey = "Hero", func = function() return GetCrestValue(3445) end, format = "%d", currencyID = 3445 },
                    { name = "Champion", showCrestKey = "Champion", func = function() return GetCrestValue(3444) end, format = "%d", currencyID = 3444 },
                    { name = "Veteran", showCrestKey = "Veteran", func = function() return GetCrestValue(3443) end, format = "%d", currencyID = 3443 },
                    { name = "Adventurer", showCrestKey = "Adventurer", func = function() return GetCrestValue(3442) end, format = "%d", currencyID = 3442 },
                }
            },
            {
                title = "PvP",
                colorKey = "PvP",
                settingKey = "PvP",
                color = GetCategoryColor("PvP"),
                stats = {
                    {
                        name = "Honor Level",
                        format = "%s",
                        func = function()
                            return tostring(UnitHonorLevel and UnitHonorLevel("player") or 0)
                        end,
                    },
                    {
                        name = "Honor",
                        format = "%s",
                        func = function()
                            local cur = (UnitHonor and UnitHonor("player")) or 0
                            local max = (UnitHonorMax and UnitHonorMax("player")) or 0
                            return BreakUpLargeNumbers(cur) .. "/" .. BreakUpLargeNumbers(max)
                        end,
                    },
                    {
                        name = "Conquest",
                        format = "%d",
                        currencyID = 1602,
                        func = function()
                            if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
                                local info = C_CurrencyInfo.GetCurrencyInfo(1602)
                                return (info and info.quantity) or 0
                            end
                            return 0
                        end,
                    },
                }
            }
        }

        if EllesmereUIDB and EllesmereUIDB.statSectionsOrder then
            local orderedSections = {}
            for _, title in ipairs(EllesmereUIDB.statSectionsOrder) do
                for _, section in ipairs(defaultOrder) do
                    if section.title == title then
                        table.insert(orderedSections, section)
                        break
                    end
                end
            end
            return #orderedSections == #defaultOrder and orderedSections or defaultOrder
        end
        return defaultOrder
    end

    -- Stat hover highlight (opt-in per category): the equipped slots whose item
    -- stats grant the hovered stat glow, in the socket panel's slot-spotlight
    -- style. Keys are the ITEM_MOD_* tokens C_Item.GetItemStats returns
    -- (locale-independent; the socket panel's GetGemStatText reads the same
    -- ones). One glow frame per slot, built on first use and reused.
    local STAT_NAME_TO_ITEM_MOD = {
        -- Secondary stats
        ["Critical Strike"] = "ITEM_MOD_CRIT_RATING_SHORT",
        ["Haste"]           = "ITEM_MOD_HASTE_RATING_SHORT",
        ["Mastery"]         = "ITEM_MOD_MASTERY_RATING_SHORT",
        ["Versatility"]     = "ITEM_MOD_VERSATILITY",
        -- Tertiary stats
        ["Leech"]           = "ITEM_MOD_CR_LIFESTEAL_SHORT",
        ["Avoidance"]       = "ITEM_MOD_CR_AVOIDANCE_SHORT",
        ["Speed"]           = "ITEM_MOD_CR_SPEED_SHORT",
    }
    local statGlows, statGlowsLit = {}, false
    local function StopStatHighlights()
        if not statGlowsLit then return end
        statGlowsLit = false
        for _, f in pairs(statGlows) do
            if f:IsShown() then
                EllesmereUI.Glows.StopGlow(f)
                f:Hide()
            end
        end
    end
    local function StartStatHighlights(statName)
        StopStatHighlights()
        local modKey = STAT_NAME_TO_ITEM_MOD[statName]
        if not modKey then return end
        for _, slotName in ipairs(EUI_GEAR_SLOTS) do
            local slot = _G[slotName]
            local slotID = slot and slot:GetID()
            local link = slotID and GetInventoryItemLink("player", slotID)
            local stats = link and C_Item.GetItemStats(link)
            local val = stats and stats[modKey]
            if type(val) == "number" and val > 0 then
                local f = statGlows[slotID]
                if not f then
                    f = CreateFrame("Frame", nil, CharacterFrame)
                    f:SetAllPoints(slot)
                    statGlows[slotID] = f
                end
                f:SetFrameStrata(slot:GetFrameStrata())
                f:SetFrameLevel(slot:GetFrameLevel() + 5)
                f:Show()
                local w, h = slot:GetWidth(), slot:GetHeight()
                if not w or w < 1 then w = 37 end
                if not h or h < 1 then h = w end
                EllesmereUI.Glows.StartGlow(f, 6, w, 1, 1, 1, nil, h)
                statGlowsLit = true
            end
        end
    end

    local statSections = GetStatSectionsOrder()

    GetFFD(frame).statsPanel = statsPanel
    GetFFD(frame).statsValues = {}  -- Will be filled as sections are created
    GetFFD(frame).statsSections = {}  -- Store sections for collapse/expand
    GetFFD(frame).lastSpec = C_SpecializationInfo.GetSpecialization()  -- Track current spec

    -- Rebuild the Attributes rows when the spec changed.
    local function RefreshAttributeStats()
        local currentSpec = C_SpecializationInfo.GetSpecialization()
        if currentSpec == GetFFD(frame).lastSpec then return end

        GetFFD(frame).lastSpec = currentSpec

        for sectionIdx, sectionData in ipairs(GetFFD(frame).statsSections) do
            if sectionData.sectionTitle == "Attributes" then
                local newStats = GetFilteredAttributeStats()

                local labelIndex = 0
                for _, stat in ipairs(sectionData.stats) do
                    if stat.label then
                        labelIndex = labelIndex + 1

                        if newStats[labelIndex] then
                            -- Shown state respects the section's collapsed flag: a spec switch
                            -- refreshes row data while collapsed but must not force it visible.
                            stat.label:SetText(L(newStats[labelIndex].name))
                            stat.label:SetShown(not sectionData.isCollapsed)
                            stat.button.stat = newStats[labelIndex]

                            if stat.value then
                                for _, statsValueEntry in ipairs(GetFFD(frame).statsValues) do
                                    if statsValueEntry.value == stat.value then
                                        statsValueEntry.func = newStats[labelIndex].func
                                        statsValueEntry.format = newStats[labelIndex].format or "%d"
                                        local newValue = newStats[labelIndex].func()
                                        if newValue ~= nil then
                                            local fmt = statsValueEntry.format
                                            if fmt:find("%%") then
                                                stat.value:SetText(format(fmt, newValue))
                                            else
                                                stat.value:SetText(format(fmt, newValue))
                                            end
                                        end
                                        break
                                    end
                                end
                                stat.value:SetShown(not sectionData.isCollapsed)
                            end
                        else
                            stat.label:Hide()
                            if stat.value then stat.value:Hide() end
                        end
                    elseif stat.divider then
                        -- Show dividers only between visible stats, and only when the section isn't collapsed.
                        stat.divider:SetShown(not sectionData.isCollapsed and labelIndex < #newStats)
                    end
                end

                GetFFD(frame).recalculateSections()
                break
            end
        end
    end

    -- Refresh row visibility against the showWhen / crest / opt-in filters, and
    -- close the shown rows up so a filtered one leaves no gap.
    local function RefreshStatsVisibility()
        local currentSpec = C_SpecializationInfo.GetSpecialization()

        for _, sectionData in ipairs(GetFFD(frame).statsSections) do
            -- Collapsed sections keep all rows hidden regardless of per-stat filters (collapse/expand owns visibility).
            if not sectionData.isCollapsed then
                local visibleCount = 0
                for si = 1, #sectionData.stats do
                    local stat = sectionData.stats[si]
                    local rowY = -22 - visibleCount * 16
                    if stat.label and (stat.showWhen or stat.showCrestKey or stat.showKey) then
                        local shouldShow = ShouldShowStat(stat.showWhen)
                                       and ShouldShowCrest(stat)
                                       and ShouldShowOptionalStat(stat)
                        stat.label:SetShown(shouldShow)
                        if stat.value then stat.value:SetShown(shouldShow) end
                        if stat.button then stat.button:SetShown(shouldShow) end
                        -- Hide/show the divider that follows this stat
                        local nextEntry = sectionData.stats[si + 1]
                        if nextEntry and nextEntry.divider then
                            nextEntry.divider:SetShown(shouldShow)
                        end
                        if shouldShow then visibleCount = visibleCount + 1 end
                    elseif stat.label then
                        visibleCount = visibleCount + 1
                    end
                    -- A filtered row takes the next shown row's place unseen; the divider hangs from the label and value.
                    if stat.label and stat.rowY ~= rowY then
                        stat.rowY = rowY
                        local container = sectionData.container
                        stat.label:SetPoint("TOPLEFT", container, "TOPLEFT", 0, rowY)
                        stat.value:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, rowY)
                        stat.button:SetPoint("TOPLEFT", container, "TOPLEFT", 0, rowY)
                        stat.button:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, rowY)
                    end
                end
                -- Recalculate section height based on visible stats
                sectionData.height = 22 + (visibleCount * 16)
            end
        end
        GetFFD(frame).recalculateSections()
        -- A row just re-shown was skipped by the last UpdateAllStats pass, so its value
        -- is stale/unset; repopulate here (toggle/spec/collapse paths only, never the
        -- event path). Guarded since the build calls this before UpdateAllStats is
        -- published, but the build's own pass covers that case.
        if EllesmereUI._refreshStatFormats then EllesmereUI._refreshStatFormats() end
    end
    EllesmereUI._refreshStatsVisibility = RefreshStatsVisibility

    -- Event-driven primary-stat + stat-visibility refresh. Fires only on spec
    -- / talent changes and once on panel open: no row filter reads stats,
    -- ratings or gear (those repaint values only, through the stat-value set
    -- below), so the storming events never take this re-layout path.
    local specUpdateFrame = CreateFrame("Frame")
    local _SPEC_EVENTS = {
        "PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED",
    }
    specUpdateFrame:SetScript("OnEvent", function()
        -- Coalesced with the stat-value events into one flush per frame (the
        -- queue is published below, once UpdateAllStats exists).
        local queue = GetFFD(frame).queueStats
        if queue then queue(true); return end
        RefreshAttributeStats()
        RefreshStatsVisibility()
    end)
    -- Same dynamic-registration trick as statsEventFrame below.
    frame:HookScript("OnShow", function()
        for _, ev in ipairs(_SPEC_EVENTS) do specUpdateFrame:RegisterEvent(ev) end
    end)
    frame:HookScript("OnHide", function()
        specUpdateFrame:UnregisterAllEvents()
        -- A close mid-hover never fires the stat row's OnLeave
        StopStatHighlights()
    end)
    -- The build runs inside the first OnShow, after that open's hooks fired.
    if frame:IsShown() then
        for _, ev in ipairs(_SPEC_EVENTS) do specUpdateFrame:RegisterEvent(ev) end
    end
    frame:HookScript("OnShow", function()
        RefreshAttributeStats()
        RefreshStatsVisibility()
        if EllesmereUI._updateStatCategoryVisibility then
            EllesmereUI._updateStatCategoryVisibility()
        end
        -- Deferred re-layout: scroll child bounds may not be finalized on the OnShow
        -- frame, causing sections to stack on first open.
        C_Timer.After(0, function()
            RefreshStatsVisibility()
            if EllesmereUI._updateStatCategoryVisibility then
                EllesmereUI._updateStatCategoryVisibility()
            end
        end)
    end)

    -- Show/hide whole stat categories per their DB setting.
    local function UpdateStatCategoryVisibility()
        if not GetFFD(frame).statsSections or #GetFFD(frame).statsSections == 0 then return end

        for _, sectionData in ipairs(GetFFD(frame).statsSections) do
            local settingKey = "showStatCategory_" .. (sectionData.settingKey or sectionData.sectionTitle:gsub(" ", ""))
            local shouldShow = not (EllesmereUIDB and EllesmereUIDB[settingKey] == false)

            if shouldShow then
                sectionData.container:Show()
            else
                sectionData.container:Hide()
                sectionData.container:ClearAllPoints()
                sectionData.container:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, 10000)
            end
        end
        GetFFD(frame).recalculateSections()
    end
    EllesmereUI._updateStatCategoryVisibility = UpdateStatCategoryVisibility

    local function RecalculateSectionPositions()
        -- Collect visible sections so first/last are known once hidden ones are out
        local visible = {}
        for _, sectionData in ipairs(GetFFD(frame).statsSections) do
            if sectionData.container:IsShown() then
                visible[#visible + 1] = sectionData
            end
        end

        local yOffset = 0
        for idx, sectionData in ipairs(visible) do
            local sectionHeight = sectionData.isCollapsed and 16 or sectionData.height
            sectionData.container:ClearAllPoints()
            sectionData.container:SetPoint("TOPLEFT",  scrollChild, "TOPLEFT",  0, yOffset)
            sectionData.container:SetPoint("TOPRIGHT", scrollChild, "TOPRIGHT", 0, yOffset)
            sectionData.container:SetHeight(sectionHeight)
            yOffset = yOffset - sectionHeight - 6

            -- Gray out first-up and last-down; restore hover scripts on enabled arrows
            local upBtn, downBtn = sectionData.upBtn, sectionData.downBtn
            local alpha = sectionData._arrowAlpha or 0.35
            local hover = sectionData._arrowHover or 1
            if upBtn then
                if idx == 1 then
                    upBtn:SetAlpha(0.25)
                    upBtn:SetScript("OnEnter", nil)
                    upBtn:SetScript("OnLeave", nil)
                    upBtn:EnableMouse(false)
                else
                    upBtn:SetAlpha(alpha)
                    upBtn:EnableMouse(true)
                    upBtn:SetScript("OnEnter", function(self) self:SetAlpha(hover) end)
                    upBtn:SetScript("OnLeave", function(self) self:SetAlpha(alpha) end)
                end
            end
            if downBtn then
                if idx == #visible then
                    downBtn:SetAlpha(0.25)
                    downBtn:SetScript("OnEnter", nil)
                    downBtn:SetScript("OnLeave", nil)
                    downBtn:EnableMouse(false)
                else
                    downBtn:SetAlpha(alpha)
                    downBtn:EnableMouse(true)
                    downBtn:SetScript("OnEnter", function(self) self:SetAlpha(hover) end)
                    downBtn:SetScript("OnLeave", function(self) self:SetAlpha(alpha) end)
                end
            end
        end
        scrollChild:SetHeight(-yOffset)
        if GetFFD(frame).refreshVerticalScroll then GetFFD(frame).refreshVerticalScroll() end
    end
    GetFFD(frame).recalculateSections = RecalculateSectionPositions

    -- Create sections in scroll child
    local yOffset = 0
    for sectionIdx, section in ipairs(statSections) do
        local sectionContainer = CreateFrame("Frame", nil, scrollChild)
        sectionContainer:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, yOffset)
        sectionContainer:SetPoint("TOPRIGHT", scrollChild, "TOPRIGHT", 0, yOffset)
        sectionContainer:SetWidth(260)

        -- Title + bar container spans the full section width so the left bar starts
        -- flush with stat labels and the right bar ends flush with stat values.
        local titleContainer = CreateFrame("Button", nil, sectionContainer)
        titleContainer:SetPoint("TOPLEFT",  sectionContainer, "TOPLEFT",  0, 0)
        titleContainer:SetPoint("TOPRIGHT", sectionContainer, "TOPRIGHT", 0, 0)
        titleContainer:SetHeight(16)
        titleContainer:RegisterForClicks("LeftButtonUp")

        local sectionTitle = titleContainer:CreateFontString(nil, "OVERLAY")
        sectionTitle:SetFont(fontPath, 11, "")
        sectionTitle:SetTextColor(section.color.r, section.color.g, section.color.b, 1)
        sectionTitle:SetPoint("CENTER", titleContainer, "CENTER", 0, 0)
        sectionTitle:SetText(L(section.title))

        -- Physical-pixel-perfect 1px dividers, same technique as PP.CreateBorder:
        -- disable engine snap, height = one physical pixel in effective-scale units.
        local PP_SEC = EllesmereUI and EllesmereUI.PanelPP
        local PP_CORE = EllesmereUI and EllesmereUI.PP
        local function _snapSecLine(tex)
            if PP_SEC and PP_SEC.DisablePixelSnap then PP_SEC.DisablePixelSnap(tex) end
            local perfect = (PP_CORE and PP_CORE.perfect) or (PP_SEC and PP_SEC.mult) or 1
            local es = titleContainer.GetEffectiveScale and titleContainer:GetEffectiveScale() or 1
            local onePixel = (es and es > 0) and (perfect / es) or (PP_SEC and PP_SEC.mult) or 1
            tex:SetHeight(onePixel)
        end

        local leftBar = titleContainer:CreateTexture(nil, "ARTWORK")
        leftBar:SetColorTexture(section.color.r, section.color.g, section.color.b, 0.8)
        leftBar:SetPoint("LEFT", titleContainer, "LEFT", 0, 0)
        leftBar:SetPoint("RIGHT", sectionTitle, "LEFT", -6, 0)
        _snapSecLine(leftBar)

        local rightBar = titleContainer:CreateTexture(nil, "ARTWORK")
        rightBar:SetColorTexture(section.color.r, section.color.g, section.color.b, 0.8)
        rightBar:SetPoint("LEFT", sectionTitle, "RIGHT", 6, 0)
        rightBar:SetPoint("RIGHT", titleContainer, "RIGHT", 0, 0)
        _snapSecLine(rightBar)

        -- Re-snap once after layout settles: GetEffectiveScale needs final parent
        -- positions, not ready on first build.
        titleContainer._barResnap = { leftBar, rightBar }
        local _ticks = 0
        titleContainer:SetScript("OnUpdate", function(self)
            _ticks = _ticks + 1
            _snapSecLine(leftBar)
            _snapSecLine(rightBar)
            if _ticks >= 2 then self:SetScript("OnUpdate", nil) end
        end)

        local statYOffset = -22

        -- Section data for collapse/expand. Collapsed state persists across sessions
        -- in EllesmereUIDB.charSheetCollapsedSections, keyed by settingKey.
        local _collapseKey = section.settingKey or section.title:gsub(" ", "")
        local _savedCollapsed = false
        if EllesmereUIDB and EllesmereUIDB.charSheetCollapsedSections then
            _savedCollapsed = EllesmereUIDB.charSheetCollapsedSections[_collapseKey] == true
        end
        local sectionData = {
            title = titleContainer,
            container = sectionContainer,
            stats = {},
            isCollapsed = _savedCollapsed,
            height = 0,
            sectionTitle = section.title,  -- display name (used for reordering)
            -- Stable SavedVariables key; falls back to the title, spaces stripped.
            settingKey  = section.settingKey or section.title:gsub(" ", ""),
            colorKey = section.colorKey or section.title,  -- DB key for custom color
            titleFS = sectionTitle,
            leftBar = leftBar,
            rightBar = rightBar,
        }
        table.insert(GetFFD(frame).statsSections, sectionData)

        -- Stats in section. Every row is built, filtered ones too:
        -- RefreshStatsVisibility hides those and shows them once they qualify.
        for statIdx, stat in ipairs(section.stats) do
            do
                local label = sectionContainer:CreateFontString(nil, "OVERLAY")
                label:SetFont(fontPath, 10, "")
                label:SetTextColor(0.7, 0.7, 0.7, 0.8)
                label:SetPoint("TOPLEFT", sectionContainer, "TOPLEFT", 0, statYOffset)
                label:SetText(L(stat.name))

                local value = sectionContainer:CreateFontString(nil, "OVERLAY")
                value:SetFont(fontPath, 10, "")
                -- "Blizzard UI Color" colors only the titles; values take the label grey.
                if ns.CharSheetBlizzColor() then
                    value:SetTextColor(0.7, 0.7, 0.7, 0.8)
                else
                    value:SetTextColor(section.color.r, section.color.g, section.color.b, 1)
                end
                value:SetPoint("TOPRIGHT", sectionContainer, "TOPRIGHT", 0, statYOffset)
                value:SetJustifyH("RIGHT")
                value:SetText("0")

                -- Tooltip overlay button spanning the full row width (label edge to
                -- value edge) so hovering anywhere on the line fires it.
                local valueButton = CreateFrame("Button", nil, sectionContainer)
                valueButton:SetPoint("TOPLEFT", sectionContainer, "TOPLEFT", 0, statYOffset)
                valueButton:SetPoint("TOPRIGHT", sectionContainer, "TOPRIGHT", 0, statYOffset)
                valueButton:SetHeight(16)
                valueButton:EnableMouse(true)
                -- The definition the tooltip describes; RefreshAttributeStats
                -- replaces it when a spec change renames the row.
                valueButton.stat = stat

                valueButton:SetScript("OnEnter", function()
                    local stat = valueButton.stat
                    local specIndex = C_SpecializationInfo.GetSpecialization()
                    local role = specIndex and GetSpecializationRole(specIndex) or nil

                    local statValue = stat.func()
                    if issecretvalue(statValue) then return end
                    GameTooltip:SetOwner(valueButton, "ANCHOR_RIGHT")

                    -- Read the title's CURRENT color (section.color is build-time and
                    -- stays stale until /reload; the title FontString is live-updated
                    -- by EllesmereUI._refreshCharacterSheetColors) so a swatch change matches instantly.
                    local scR, scG, scB = sectionTitle:GetTextColor()

                    local displayValue = statValue
                    if stat.format then
                        displayValue = string.format(stat.format, statValue)
                    else
                        displayValue = tostring(statValue)
                    end

                    local titleLine = L(stat.name) .. " " .. displayValue

                    -- Currency (Crests)
                    if stat.currencyID then
                        local currencyInfo = C_CurrencyInfo.GetCurrencyInfo(stat.currencyID)
                        if currencyInfo then
                            local earned = currencyInfo.totalEarned or 0
                            local maximum = currencyInfo.maxQuantity or 0
                            -- Only the crest rows are crests; a maximum of 0 is no cap.
                            GameTooltip:AddLine(stat.showCrestKey and (L(stat.name) .. L(" Crests")) or L(stat.name), scR, scG, scB, 1)
                            GameTooltip:AddLine(maximum > 0 and string.format("%d / %d", earned, maximum) or tostring(earned), 1, 1, 1, true)
                        end
                    -- Secondary stats with raw rating
                    elseif stat.rawFunc then
                        local percentValue = stat.func()
                        local rawValue = stat.rawFunc()
                        GameTooltip:AddLine(
                            string.format(L("%s %.2f%% (%d rating)"), L(stat.name), percentValue, rawValue),
                            scR, scG, scB, true  -- category color (live)
                        )
                        local description = ""
                        if stat.name == "Critical Strike" then
                            description = string.format(L("Increases your chance to critically hit by %.2f%%."), percentValue)
                        elseif stat.name == "Haste" then
                            description = string.format(L("Increases attack and casting speed by %.2f%%."), percentValue)
                        elseif stat.name == "Mastery" then
                            -- Pull the spec's real mastery spell description instead of a generic line.
                            if specIndex and C_Spell and C_Spell.GetSpellDescription then
                                local spells = C_SpecializationInfo.GetSpecializationMasterySpells(specIndex)
                                local masterySpell, masterySpell2 = spells[1], spells[2]
                                if masterySpell then
                                    description = C_Spell.GetSpellDescription(masterySpell) or ""
                                    if masterySpell2 then
                                        local d2 = C_Spell.GetSpellDescription(masterySpell2)
                                        if d2 and d2 ~= "" then
                                            description = description .. "\n" .. d2
                                        end
                                    end
                                end
                            end
                            if description == "" then
                                description = string.format(L("Increases the effectiveness of your Mastery by %.2f%%."), percentValue)
                            end
                        elseif stat.name == "Versatility" then
                            description = string.format(L("Increases damage and healing done by %.2f%% and reduces damage taken by %.2f%%."), percentValue, percentValue / 2)
                        elseif stat.name == "Leech" then
                            description = string.format(L("Heals for %.2f%% of damage and healing done."), percentValue)
                        elseif stat.name == "Avoidance" then
                            description = string.format(L("Reduces damage taken from area attacks by %.2f%%."), percentValue)
                        elseif stat.name == "Speed" then
                            description = string.format(L("Increases movement speed by %.2f%%."), percentValue)
                        end
                        GameTooltip:AddLine(description, 1, 1, 1, true)

                        if stat.name == "Critical Strike" and GetCritChanceProvidesParryEffect() then
                            local _, critCR = EllesmereUI.PlayerCritChance()
                            local critToParry = GetCombatRatingBonusForCombatRatingValue(CR_PARRY, GetCombatRating(critCR))
                            GameTooltip:AddLine(" ")
                            GameTooltip:AddLine(string.format(L("Increases parry chance by %.2f%%."), critToParry), 1, 1, 1, true)
                        end

                        -- Diminishing returns breakdown (opt-in via Stat Display)
                        if EllesmereUIDB and EllesmereUIDB.showAdjustedStats
                           and not issecretvalue(rawValue) and EllesmereUI.GetStatDR then
                            local adjusted, wasted, penalty, nextPenalty, nextThreshold =
                                EllesmereUI.GetStatDR(stat.name, rawValue)
                            if adjusted then
                                GameTooltip:AddLine(" ")
                                GameTooltip:AddLine(string.format(L("Adjusted Rating: %s"),
                                    BreakUpLargeNumbers(math.floor(adjusted + 0.5))),
                                    scR, scG, scB, true)
                                GameTooltip:AddLine(string.format(L("Wasted Rating: %s"),
                                    BreakUpLargeNumbers(math.floor(wasted + 0.5))),
                                    scR, scG, scB, true)
                                GameTooltip:AddLine(string.format(L("Penalty Percentage: %d%%"), penalty),
                                    scR, scG, scB, true)
                                if nextThreshold then
                                    local nextRating = math.floor(nextThreshold + 0.5)
                                    local needed = nextRating - math.floor(rawValue + 0.5)
                                    if needed < 0 then needed = 0 end
                                    GameTooltip:AddLine(string.format(L("Next %d%% Penalty At: %s (+%s)"),
                                        nextPenalty, BreakUpLargeNumbers(nextRating),
                                        BreakUpLargeNumbers(needed)),
                                        scR, scG, scB, true)
                                end
                            end
                        end
                    -- Attributes
                    elseif stat.statIndex then
                        local base, _, posBuff, negBuff = UnitStat("player", stat.statIndex)
                        -- base from UnitStat is wrong, so calculate it like the default UI does
                        base = base - posBuff - negBuff
                        local statLabel = stat.name

                        if stat.name == "Strength" then
                            statLabel = L("Strength")
                        elseif stat.name == "Agility" then
                            statLabel = L("Agility")
                        elseif stat.name == "Intellect" then
                            statLabel = L("Intellect")
                        elseif stat.name == "Stamina" then
                            statLabel = L("Stamina")
                        end

                        local bonus = (posBuff or 0) + (negBuff or 0)
                        local statLine = statLabel .. " " .. statValue
                        if bonus ~= 0 then
                            statLine = statLine .. " (" .. base .. (bonus > 0 and "+" or "") .. bonus .. ")"
                        end
                        GameTooltip:AddLine(statLine, scR, scG, scB, true)
                        GameTooltip:AddLine(L(stat.tooltip), 1, 1, 1, true)

                        -- Tanks: extra line for Strength (parry) / Agility (dodge).
                        if role == "TANK" then
                            if stat.name == "Strength" then
                                if GetParryChanceFromAttribute then
                                    local parryFromStr = GetParryChanceFromAttribute()

                                    if parryFromStr and parryFromStr > 0 then
                                        GameTooltip:AddLine(" ")
                                        GameTooltip:AddLine(string.format(L("Increases parry chance by %.2f%%."), parryFromStr), 1, 1, 1, true)
                                        GameTooltip:AddLine(L("|cff888888(Before diminishing returns)|r"), 1, 1, 1, true)
                                    end
                                end
                            elseif stat.name == "Agility" then
                                if GetDodgeChanceFromAttribute then
                                    local dodgeChanceStr = GetDodgeChanceFromAttribute()

                                    if dodgeChanceStr and dodgeChanceStr > 0 then
                                        GameTooltip:AddLine(" ")
                                        GameTooltip:AddLine(string.format(L("Increases dodge chance by %.2f%%."), dodgeChanceStr), 1, 1, 1, true)
                                        GameTooltip:AddLine(L("|cff888888(Before diminishing returns)|r"), 1, 1, 1, true)
                                    end
                                end
                            end
                        end
                    -- Generic stats (Attack, Defense, etc.)
                    else
                        GameTooltip:AddLine(titleLine, scR, scG, scB, true)
                        if stat.tooltip then
                            GameTooltip:AddLine(L(stat.tooltip), 1, 1, 1, true)
                        end

                        if stat.name == "Armor" then
                            local _, effectiveArmor = UnitArmor("player")
                            local armorReduction = 0

                            -- Reduction against an evenly matched enemy
                            if C_PaperDollInfo and C_PaperDollInfo.GetArmorEffectiveness then
                                armorReduction = (C_PaperDollInfo.GetArmorEffectiveness(effectiveArmor, UnitLevel("player")) or 0) * 100
                            end
                            if armorReduction > 0 then
                                GameTooltip:AddLine(" ")
                                GameTooltip:AddLine(string.format(L("Physical damage reduction: %.2f%%"), armorReduction), 1, 1, 1, true)
                                GameTooltip:AddLine(L("|cff888888(Against an evenly matched enemy)|r"), 1, 1, 1, true)
                            end

                            -- Reduction against target: return can be SECRET when target combat
                            -- data is secret; issecretvalue-guard before any compare (comparing throws).
                            if C_PaperDollInfo and C_PaperDollInfo.GetArmorEffectivenessAgainstTarget then
                                local targetEff = C_PaperDollInfo.GetArmorEffectivenessAgainstTarget(effectiveArmor)
                                if targetEff and not issecretvalue(targetEff) and targetEff > 0 then
                                    GameTooltip:AddLine(string.format(L("(Against Current Target: %.2f%%)"), targetEff * 100), 1, 1, 1, true)
                                end
                            end
                        elseif stat.name == "Block" then
                            local shieldBlockArmor = GetShieldBlock();
                            local armorReduction = 0

                            -- Reduction against an evenly matched enemy
                            if C_PaperDollInfo and C_PaperDollInfo.GetArmorEffectiveness then
                                armorReduction = (C_PaperDollInfo.GetArmorEffectiveness(shieldBlockArmor, UnitLevel("player")) or 0) * 100
                            end
                            if armorReduction > 0 then
                                GameTooltip:AddLine(" ")
                                GameTooltip:AddLine(string.format(L("Physical damage reduction: %.2f%%"), armorReduction), 1, 1, 1, true)
                                GameTooltip:AddLine(L("|cff888888(Against an evenly matched enemy)|r"), 1, 1, 1, true)
                            end

                            -- Reduction against target; same SECRET guard as Armor.
                            if C_PaperDollInfo and C_PaperDollInfo.GetArmorEffectivenessAgainstTarget then
                                local targetEff = C_PaperDollInfo.GetArmorEffectivenessAgainstTarget(shieldBlockArmor)
                                if targetEff and not issecretvalue(targetEff) and targetEff > 0 then
                                    GameTooltip:AddLine(string.format(L("(Against Current Target: %.2f%%)"), targetEff * 100), 1, 1, 1, true)
                                end
                            end
                        end
                    end

                    GameTooltip:Show()
                    -- Glow the equipped items that grant this stat (opt-in per category)
                    local hk = section and section.settingKey
                    if EllesmereUIDB and ((hk == "SecondaryStats" and EllesmereUIDB.highlightSecondaryItems)
                        or (hk == "Tertiary" and EllesmereUIDB.highlightTertiaryItems)) then
                        StartStatHighlights(stat.name)
                    end
                end)

                valueButton:SetScript("OnLeave", function()
                    GameTooltip:Hide()
                    StopStatHighlights()
                end)

                table.insert(GetFFD(frame).statsValues, {
                    value = value,
                    func = stat.func,
                    rawFunc = stat.rawFunc,
                    format = stat.format or "%d",
                    categoryKey = section.settingKey,
                })

                -- Store for collapse/expand (showWhen etc kept for later visibility checks)
                table.insert(sectionData.stats, {label = label, value = value, button = valueButton, showWhen = stat.showWhen, showCrestKey = stat.showCrestKey, showKey = stat.showKey, showIf = stat.showIf, rowY = statYOffset})

                -- Thin leader between label and value, vertically centered on
                -- the row and physical-pixel-perfect.
                do
                    local divider = sectionContainer:CreateTexture(nil, "OVERLAY")
                    divider:SetColorTexture(1, 1, 1, 0.06)
                    local PP = EllesmereUI and EllesmereUI.PP
                    if PP then
                        if PP.DisablePixelSnap then PP.DisablePixelSnap(divider) end
                        divider:SetHeight(PP.mult or 1)
                    else
                        divider:SetHeight(1)
                    end
                    divider:SetPoint("LEFT",  label, "RIGHT",  10, 0)
                    divider:SetPoint("RIGHT", value, "LEFT",  -10, 0)
                    table.insert(sectionData.stats, {divider = divider})
                end

                statYOffset = statYOffset - 16
            end
        end

        sectionData.height = -statYOffset

        local function _applyCollapsedState()
            for _, stat in ipairs(sectionData.stats) do
                if sectionData.isCollapsed then
                    if stat.label then stat.label:Hide() end
                    if stat.value then stat.value:Hide() end
                    if stat.button then stat.button:Hide() end
                    if stat.divider then stat.divider:Hide() end
                else
                    if stat.label then stat.label:Show() end
                    if stat.value then stat.value:Show() end
                    if stat.button then stat.button:Show() end
                    if stat.divider then stat.divider:Show() end
                end
            end
        end

        -- Restore saved collapsed state immediately (before first layout).
        if sectionData.isCollapsed then
            _applyCollapsedState()
        end

        titleContainer:SetScript("OnClick", function()
            sectionData.isCollapsed = not sectionData.isCollapsed
            _applyCollapsedState()
            -- Expand above shows every row unconditionally, including ones showWhen/
            -- showCrestKey correctly hid (e.g. Brewmaster's Stagger Effect); re-apply
            -- the real filter here (also recalculates layout, no separate call needed).
            RefreshStatsVisibility()

            -- Persist across sessions.
            if EllesmereUIDB then
                EllesmereUIDB.charSheetCollapsedSections = EllesmereUIDB.charSheetCollapsedSections or {}
                EllesmereUIDB.charSheetCollapsedSections[_collapseKey] = sectionData.isCollapsed or nil
            end
        end)

        -- Up/Down reorder arrows: up on LEFT edge, down on RIGHT, dividers between
        -- arrows and centered label. Always visible; first-up/last-down grayed + click-inert.
        do
            local arrowSize = 12
            local MEDIA = "Interface\\AddOns\\EllesmereUI\\media\\"
            local DIV_ICON_ALPHA = 1
            local DIV_ICON_HOVER = 1

            local function SaveOrder()
                if not EllesmereUIDB then EllesmereUIDB = {} end
                EllesmereUIDB.statSectionsOrder = {}
                for _, sec in ipairs(GetFFD(frame).statsSections) do
                    table.insert(EllesmereUIDB.statSectionsOrder, sec.sectionTitle)
                end
            end

            local upBtn = CreateFrame("Button", nil, titleContainer)
            upBtn:SetSize(arrowSize, arrowSize)
            upBtn:SetPoint("LEFT", titleContainer, "LEFT", 0, 0)
            upBtn:SetFrameLevel(titleContainer:GetFrameLevel() + 2)
            local upIcon = upBtn:CreateTexture(nil, "OVERLAY")
            upIcon:SetAllPoints()
            upIcon:SetTexture(MEDIA .. "icons\\eui-arrow-up3.png")
            upIcon:SetVertexColor(section.color.r, section.color.g, section.color.b, 1)
            upBtn:SetAlpha(DIV_ICON_ALPHA)

            local downBtn = CreateFrame("Button", nil, titleContainer)
            downBtn:SetSize(arrowSize, arrowSize)
            downBtn:SetPoint("RIGHT", titleContainer, "RIGHT", 0, 0)
            downBtn:SetFrameLevel(titleContainer:GetFrameLevel() + 2)
            local downIcon = downBtn:CreateTexture(nil, "OVERLAY")
            downIcon:SetAllPoints()
            downIcon:SetTexture(MEDIA .. "icons\\eui-arrow-down3.png")
            downIcon:SetVertexColor(section.color.r, section.color.g, section.color.b, 1)
            downBtn:SetAlpha(DIV_ICON_ALPHA)

            -- Anchor the divider lines to hug the arrows
            leftBar:ClearAllPoints()
            leftBar:SetPoint("LEFT",  upBtn,        "RIGHT", 6, 0)
            leftBar:SetPoint("RIGHT", sectionTitle, "LEFT", -6, 0)
            rightBar:ClearAllPoints()
            rightBar:SetPoint("LEFT",  sectionTitle, "RIGHT", 6, 0)
            rightBar:SetPoint("RIGHT", downBtn,      "LEFT", -6, 0)

            -- Swaps the category with the next one shown above (-1) or below (1):
            -- the ones turned off in between keep their places in the order.
            local function MoveSection(dir)
                local sections = GetFFD(frame).statsSections
                for i, sec in ipairs(sections) do
                    if sec == sectionData then
                        local j = i + dir
                        while sections[j] and not sections[j].container:IsShown() do j = j + dir end
                        if not sections[j] then return end
                        sections[i], sections[j] = sections[j], sections[i]
                        SaveOrder()
                        GetFFD(frame).recalculateSections()
                        return
                    end
                end
            end
            upBtn:SetScript("OnClick", function() MoveSection(-1) end)
            downBtn:SetScript("OnClick", function() MoveSection(1) end)

            -- Stored so RecalculateSectionPositions can gray out boundary arrows
            sectionData.upBtn   = upBtn
            sectionData.downBtn = downBtn
            sectionData.upIcon  = upIcon
            sectionData.downIcon = downIcon
            sectionData._arrowAlpha = DIV_ICON_ALPHA
            sectionData._arrowHover = DIV_ICON_HOVER
        end

        sectionContainer:SetHeight(sectionData.height)
        yOffset = yOffset - sectionData.height - 6
    end

    scrollChild:SetHeight(-yOffset)

    if not (EllesmereUIDB and EllesmereUIDB.statSectionsOrder) then
        if not EllesmereUIDB then EllesmereUIDB = {} end
        EllesmereUIDB.statSectionsOrder = {}
        for _, sec in ipairs(GetFFD(frame).statsSections) do
            table.insert(EllesmereUIDB.statSectionsOrder, sec.sectionTitle)
        end
    end

    -- Initial visibility. RefreshStatsVisibility also settles the filtered rows
    -- (built unconditionally so toggles apply without /reload) before first OnShow.
    RefreshStatsVisibility()
    UpdateStatCategoryVisibility()
    -- Deferred pass: some settings (e.g. section visibility) may not be initialized yet.
    C_Timer.After(0, function()
        RefreshStatsVisibility()
        UpdateStatCategoryVisibility()
    end)

    -- Repaint every stat row.
    local function UpdateAllStats()
        local secondaryRaw  = EllesmereUIDB and EllesmereUIDB.showSecondaryRaw
        local tertiaryRaw   = EllesmereUIDB and EllesmereUIDB.showTertiaryRaw
        local secondaryBoth = EllesmereUIDB and EllesmereUIDB.showSecondaryBoth
        local tertiaryBoth  = EllesmereUIDB and EllesmereUIDB.showTertiaryBoth
        for _, statEntry in ipairs(GetFFD(frame).statsValues) do
            -- Filtered-off rows stay in the list but off-screen; querying/formatting
            -- them wastes cycles on a path firing many times/sec. Test the row's OWN
            -- shown flag, not IsVisible() (false during the pre-panel-up build pass,
            -- which would leave every row reading "0" until the next event -- RefreshStatsVisibility repopulates).
            if statEntry.value and statEntry.value:IsShown() then
                local isSec = (statEntry.categoryKey == "SecondaryStats")
                local isTer = (statEntry.categoryKey == "Tertiary")
                local useBoth = statEntry.rawFunc and ((isSec and secondaryBoth) or (isTer and tertiaryBoth))
                local useRaw  = (not useBoth) and ((isSec and secondaryRaw) or (isTer and tertiaryRaw))
                if useBoth then
                    local rawResult = statEntry.rawFunc()
                    local pctResult = statEntry.func and statEntry.func()
                    if rawResult ~= nil and pctResult ~= nil then
                        statEntry.value:SetText(format("%d (%.2f%%)", rawResult, pctResult))
                    else
                        statEntry.value:SetText("0")
                    end
                else
                    local fn  = (useRaw and statEntry.rawFunc) or statEntry.func
                    local fmt = useRaw and "%d" or statEntry.format
                    local result = fn and fn()
                    if result ~= nil then
                        statEntry.value:SetText(format(fmt, result))
                    else
                        statEntry.value:SetText("0")
                    end
                end
            end
        end
    end
    EllesmereUI._refreshStatFormats = UpdateAllStats

    UpdateAllStats()

    -- Event-driven stat refresh: every stat the sheet displays updates on one of these events. Never poll this from an OnUpdate.
    local statsEventFrame = CreateFrame("Frame")
    local _STATS_EVENTS = {
        "UNIT_STATS", "COMBAT_RATING_UPDATE", "PLAYER_EQUIPMENT_CHANGED",
        "UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER", "UNIT_SPELL_HASTE",
        "UNIT_MAXPOWER", "UNIT_MAXHEALTH", "UNIT_RESISTANCES", "UNIT_ATTACK_SPEED",
        "MASTERY_UPDATE", "SPEED_UPDATE", "LIFESTEAL_UPDATE", "AVOIDANCE_UPDATE",
        "SPELL_POWER_CHANGED", "PLAYER_DAMAGE_DONE_MODS",
        "PLAYER_SPECIALIZATION_CHANGED",
        "HONOR_XP_UPDATE", "HONOR_LEVEL_UPDATE", "CURRENCY_DISPLAY_UPDATE",
    }
    -- One repaint per frame for this set and the spec set above: a stat
    -- change storms several events in one frame. A spec-side event also
    -- re-filters the rows, which repaints every row itself.
    do
        local flush = { pending = false, spec = false }
        flush.run = function()
            flush.pending = false
            local spec = flush.spec
            flush.spec = false
            if not frame:IsShown() then return end
            if spec then
                RefreshAttributeStats()
                RefreshStatsVisibility()
            elseif (frame.selectedTab or 1) == 1 then
                UpdateAllStats()
            end
        end
        GetFFD(frame).queueStats = function(spec)
            if spec then flush.spec = true end
            if flush.pending then return end
            flush.pending = true
            C_Timer.After(0, flush.run)
        end
    end
    statsEventFrame:SetScript("OnEvent", function(_, _, unit)
        -- Only a unit TOKEN filters: CURRENCY_DISPLAY_UPDATE passes a currency
        -- id, HONOR_LEVEL_UPDATE a boolean, PLAYER_EQUIPMENT_CHANGED a slot.
        if type(unit) == "string" and unit ~= "player" then return end
        GetFFD(frame).queueStats(false)
    end)
    -- Register only while the sheet is open: UNIT_STATS/COMBAT_RATING_UPDATE fire many times a second in combat, and dispatch alone is a measurable idle cost.
    frame:HookScript("OnShow", function()
        for _, ev in ipairs(_STATS_EVENTS) do statsEventFrame:RegisterEvent(ev) end
    end)
    frame:HookScript("OnHide", function()
        statsEventFrame:UnregisterAllEvents()
    end)
    -- The build runs inside the first OnShow, after that open's hooks fired.
    if frame:IsShown() then
        for _, ev in ipairs(_STATS_EVENTS) do statsEventFrame:RegisterEvent(ev) end
    end
    -- Refresh once on open, in case no event fired since the last close.
    frame:HookScript("OnShow", function()
        if frame and (frame.selectedTab or 1) == 1 then
            UpdateAllStats()
        end
    end)

    -- Rarity-colored border on a slot, replacing Blizzard's icon chrome.
    local function ApplyCustomSlotBorder(slotName)
        local slot = _G[slotName]
        if not slot then return end

        if slot.IconBorder then
            slot.IconBorder:Hide()
        end

        if slot.IconOverlay then
            slot.IconOverlay:Hide()
        end
        if slot.IconOverlay2 then
            slot.IconOverlay2:Hide()
        end

        if slot.icon then
            local z = (EllesmereUIDB and EllesmereUIDB.charSheetIconZoom) or 0.07
            ns.WSkin.KeepIconCrop(slot, slot.icon, z)
        end

        local normalTexture = _G[slotName .. "NormalTexture"]
        if normalTexture then
            normalTexture:Hide()
        end

        local itemLink = GetInventoryItemLink("player", slot:GetID())
        local borderR, borderG, borderB = 0.4, 0.4, 0.4  -- Default dark gray
        if itemLink then
            local _, _, rarity = C_Item.GetItemInfo(itemLink)
            if rarity then
                borderR, borderG, borderB = C_Item.GetItemQualityColor(rarity)
            end
        end

        -- Add border directly on the slot with item color (2px thickness)
        if EllesmereUI and EllesmereUI.PanelPP then
            EllesmereUI.PanelPP.CreateBorder(slot, borderR, borderG, borderB, 1, 2, "OVERLAY", 1)
            local bdrFrame = EllesmereUI.PanelPP.GetBorders(slot)
            if bdrFrame then bdrFrame:SetFrameLevel(slot:GetFrameLevel()) end
        end
    end

    -- Apply custom rarity borders to all item slots
    local itemSlots = {
        "CharacterHeadSlot", "CharacterNeckSlot", "CharacterShoulderSlot",
        "CharacterChestSlot", "CharacterWaistSlot", "CharacterLegsSlot",
        "CharacterFeetSlot", "CharacterWristSlot", "CharacterHandsSlot",
        "CharacterFinger0Slot", "CharacterFinger1Slot",
        "CharacterTrinket0Slot", "CharacterTrinket1Slot",
        "CharacterBackSlot", "CharacterMainHandSlot", "CharacterSecondaryHandSlot",
        "CharacterShirtSlot", "CharacterTabardSlot"
    }

    GetFFD(frame).themedSlots = itemSlots

    -- The top-row labels, the Titles panel, the relocated Equipment Manager
    -- pane and the Upgrades tab are the EllesmereUI sheet's own sidebar; the
    -- stock styles keep Blizzard's sidebar tabs and panes where they are.
    if not ns.CharSheetStock() then
    -- Top-row labels for the right column (Character, Titles, Equipment Manager)
    local buttonWidth = 64
    local buttonHeight = 25
    local buttonSpacing = -6
    -- Center buttons in right column (right column is ~268px wide starting at x=420)
    local totalButtonWidth = (buttonWidth * 3) + (buttonSpacing * 2)
    local rightColumnWidth = 268
    local startX = 425 + (rightColumnWidth - totalButtonWidth) / 2
    local startY = -60  -- Position near bottom of frame, but within bounds

    local topButtonRegistry = {}
    local function _paintTopButton(btn)
        local text = btn._text
        if not text then return end
        if btn._active then
            local EG = EllesmereUI.ELLESMERE_GREEN or { r = 0.51, g = 0.784, b = 1 }
            text:SetTextColor(EG.r, EG.g, EG.b, 1)
        elseif btn._disabled then
            text:SetTextColor(1, 1, 1, 0.25)
        elseif btn._hover then
            text:SetTextColor(1, 1, 1, 1)
        else
            text:SetTextColor(1, 1, 1, 0.6)
        end
    end
    -- Mirrors Blizzard's sidebar state onto the labels and our panels: the
    -- shown pane's label is active and its stand-in panel (b._panel) shows, a
    -- disabled tab's label dims. Blizzard refreshes its tab state on every
    -- sheet open and pane switch, and this rides that refresh as a secure
    -- post-hook. The panels stay in OUR tree, never under Blizzard's panes:
    -- a pane's Show/Hide would run their scripts inside Blizzard's sidebar
    -- switch and taint the Equipment Manager rows it builds next.
    local function SyncTopButtons()
        for _, b in ipairs(topButtonRegistry) do
            local pane = GetPaperDollSideBarFrame and GetPaperDollSideBarFrame(b._paneIndex)
            b._active = (pane and pane:IsShown()) == true
            b._disabled = (b._tab and not b._tab:IsEnabled()) == true
            _paintTopButton(b)
            if b._panel then b._panel:SetShown(b._active) end
        end
    end
    EllesmereUI.RegAccent({ type = "callback", fn = function()
        for _, b in ipairs(topButtonRegistry) do _paintTopButton(b) end
    end })

    -- Labels only: each click lands on Blizzard's own sidebar tab seated over
    -- the label (below), so a pane switch is a real click on Blizzard's button
    -- and its panes build untainted (the gear flyout's Ignore This Slot and
    -- the set rows depend on it). Never click the tabs from our code.
    local function CreateEUIButton(name, label, paneIndex)
        local btn = CreateFrame("Frame", "EUI_CharSheet_" .. name, frame)
        btn:SetSize(buttonWidth, buttonHeight)
        btn:SetPoint("TOPLEFT", frame, "TOPLEFT", startX, startY)

        local text = btn:CreateFontString(nil, "OVERLAY")
        text:SetFont(fontPath, 10, "")
        -- Anchor TOP (not CENTER) so the text sits flush with the top of the panel
        -- section instead of floating ~12px down inside a tall button.
        text:SetPoint("TOP", btn, "TOP", 0, 0)
        text:SetText(label)
        btn._text = text
        btn._active = false
        btn._hover = false
        btn._paneIndex = paneIndex
        btn._tab = _G["PaperDollSidebarTab" .. paneIndex]
        _paintTopButton(btn)

        table.insert(topButtonRegistry, btn)
        return btn
    end

    CreateEUIButton("Stats", L("Character"), 1)._panel = statsPanel

    -- Titles panel (same position and size as stats panel); SyncTopButtons
    -- shows it while Blizzard's Titles pane is the shown sidebar.
    local titlesPanel = CreateFrame("Frame", "EUI_CharSheet_TitlesPanel", frame)
    titlesPanel:SetWidth(190)
    titlesPanel:SetPoint("TOPLEFT", statsPanel, "TOPLEFT", 0, 0)
    titlesPanel:SetPoint("BOTTOMLEFT", statsPanel, "BOTTOMLEFT", 0, 0)
    titlesPanel:SetFrameLevel(50)
    titlesPanel:Hide()
    GetFFD(frame).titlesPanel = titlesPanel

    -- Titles panel has no backdrop of its own; it uses the shared statsBg.

    local titlesSearchBox = CreateFrame("EditBox", "EUI_CharSheet_TitlesSearchBox", titlesPanel)
    titlesSearchBox:SetSize(180, 24)
    titlesSearchBox:SetPoint("TOPLEFT", titlesPanel, "TOPLEFT", 0, -30)
    titlesSearchBox:SetAutoFocus(false)
    titlesSearchBox:SetMaxLetters(20)

    local searchBg = titlesSearchBox:CreateTexture(nil, "BACKGROUND")
    searchBg:SetColorTexture(0, 0, 0, 0.5)
    searchBg:SetAllPoints()

    titlesSearchBox:SetTextColor(1, 1, 1, 1)
    titlesSearchBox:SetFont(fontPath, 10, "")
    titlesSearchBox:SetTextInsets(4, 4, 0, 0)

    local hintText = titlesSearchBox:CreateFontString(nil, "OVERLAY")
    hintText:SetFont(fontPath, 10, "")
    hintText:SetText(L("Search titles..."))
    hintText:SetTextColor(0.6, 0.6, 0.6, 0.7)
    hintText:SetPoint("LEFT", titlesSearchBox, "LEFT", 4, 0)

    -- Clear "x" (visible only when the search box has text). Invisible click
    -- target sits on top of the glyph so it can be clicked to clear.
    local clearX = titlesSearchBox:CreateFontString(nil, "OVERLAY")
    clearX:SetFont(fontPath, 11, "")
    clearX:SetText("x")
    clearX:SetTextColor(0.7, 0.7, 0.7, 1)
    clearX:SetPoint("RIGHT", titlesSearchBox, "RIGHT", -4, 0)
    clearX:Hide()

    local clearHit = CreateFrame("Button", nil, titlesSearchBox)
    clearHit:SetSize(14, 14)
    clearHit:SetPoint("CENTER", clearX, "CENTER", 0, 0)
    clearHit:Hide()
    clearHit:SetScript("OnClick", function()
        titlesSearchBox:SetText("")
        titlesSearchBox:ClearFocus()
    end)


    local titlesScrollFrame = CreateFrame("ScrollFrame", "EUI_CharSheet_TitlesScrollFrame", titlesPanel)
    titlesScrollFrame:SetPoint("TOPLEFT", titlesPanel, "TOPLEFT", 0, -65)
    titlesScrollFrame:SetPoint("BOTTOMRIGHT", titlesPanel, "BOTTOMRIGHT", 0, 0)
    titlesScrollFrame:EnableMouseWheel(true)

    local titlesScrollChild = CreateFrame("Frame", "EUI_CharSheet_TitlesScrollChild", titlesScrollFrame)
    titlesScrollChild:SetWidth(180)
    titlesScrollFrame:SetScrollChild(titlesScrollChild)

    -- Custom scrollbar (same shape as the stats scrollbar).
    AttachCustomScrollbar(titlesScrollFrame, titlesScrollChild, {
        trackOwner = titlesPanel,
        topInset   = -65,   -- matches titlesScrollFrame's top anchor offset
    })

    local titleButtons = {}  -- Persistent button registry (hoisted so click handlers can repaint without rebuild)
    local selectedTitleIndex = nil

    -- Repaints only the previous + new selection (O(1) instead of O(n) over
    -- the full title list). Falls back to a full sweep when prev is unset.
    local function PaintTitleSelection(newIndex)
        local prev = selectedTitleIndex
        selectedTitleIndex = newIndex
        local EG = EllesmereUI.ELLESMERE_GREEN or { r = 0.51, g = 0.784, b = 1 }
        if prev ~= nil then
            local oldData = titleButtons[prev]
            if oldData and oldData.bg then
                oldData.bg:SetColorTexture(1, 1, 1, 0.04)
            end
            local newData = titleButtons[newIndex]
            if newData and newData.bg then
                newData.bg:SetColorTexture(EG.r, EG.g, EG.b, 0.5)
            end
        else
            for idx, btnData in pairs(titleButtons) do
                if idx == newIndex then
                    btnData.bg:SetColorTexture(EG.r, EG.g, EG.b, 0.5)
                else
                    btnData.bg:SetColorTexture(1, 1, 1, 0.04)
                end
            end
        end
    end

    -- Physical-pixel-snapped tile step: 24px tile + 2px gap, aligned to PP.mult
    local _PP_MULT   = (EllesmereUI and EllesmereUI.PanelPP and EllesmereUI.PanelPP.mult) or 1
    local TILES_TILE_H    = 24
    local TILES_TILE_GAP  = math.max(_PP_MULT, math.floor(2 / _PP_MULT + 0.5) * _PP_MULT)
    local TILES_TILE_STEP = TILES_TILE_H + TILES_TILE_GAP

    local _titlesBuilt = false
    local _titlesOrder = {}  -- cached alphabetical index order; rebuilt with the button list

    -- One-time factory: reusable button with once-bound scripts. Data travels via
    -- btn._titleIndex / btn._titleName, so scripts never close over per-title state.
    local function _createTitleButton(titleIndex)
        local btn = CreateFrame("Button", nil, titlesScrollChild)
        btn:SetWidth(180)
        btn:SetHeight(TILES_TILE_H)

        btn._bg = btn:CreateTexture(nil, "BACKGROUND")
        btn._bg:SetColorTexture(1, 1, 1, 0.05)
        btn._bg:SetAllPoints()

        btn._hover = btn:CreateTexture(nil, "ARTWORK")
        btn._hover:SetColorTexture(1, 1, 1, 0.1)
        btn._hover:SetAllPoints()
        btn._hover:Hide()

        btn._text = btn:CreateFontString(nil, "OVERLAY")
        btn._text:SetFont(fontPath, 11, "")
        btn._text:SetTextColor(1, 1, 1, 1)
        btn._text:SetPoint("LEFT", btn, "LEFT", 10, 0)

        btn._titleIndex = titleIndex
        btn:SetScript("OnEnter", function(self) self._hover:Show() end)
        btn:SetScript("OnLeave", function(self) self._hover:Hide() end)
        btn:SetScript("OnClick", function(self)
            SetCurrentTitle(self._titleIndex)
            PaintTitleSelection(self._titleIndex)
        end)
        return btn
    end

    -- Build every known title button ONCE. No rebuild on search keystrokes.
    local function BuildTitlesList()
        if _titlesBuilt then return end
        _titlesBuilt = true

        -- "No Title": titleId -1 clears the title (1+ are real titles). 0 is a
        -- silent no-op and leaves the server-saved title in place across logins.
        local noTitleBtn = _createTitleButton(-1)
        noTitleBtn._text:SetText(L("No Title"))
        titleButtons[-1] = { btn = noTitleBtn, bg = noTitleBtn._bg }

        for titleIndex = 1, GetNumTitles() do
            if IsTitleKnown(titleIndex) then
                local titleName = GetTitleName(titleIndex)
                if titleName then
                    local btn = _createTitleButton(titleIndex)
                    btn._titleName = titleName
                    btn._text:SetText(titleName)
                    titleButtons[titleIndex] = { btn = btn, bg = btn._bg }
                end
            end
        end

        -- Sort alphabetically, "No Title" (-1) pinned first. Title names carry a "%s"
        -- player-name placeholder (prefix/suffix) plus spaces; strip both so the sort
        -- key is the meaningful word ("%s the Kingslayer" -> "the kingslayer"). Computed once, never per keystroke.
        local function SortKey(idx)
            local name = titleButtons[idx].btn._titleName or ""
            name = name:gsub("%%s", " "):gsub("^%s+", ""):gsub("%s+$", "")
            return name:lower()
        end
        wipe(_titlesOrder)
        for idx in pairs(titleButtons) do _titlesOrder[#_titlesOrder + 1] = idx end
        table.sort(_titlesOrder, function(a, b)
            if a == -1 then return true end
            if b == -1 then return false end
            return SortKey(a) < SortKey(b)
        end)
    end

    -- Filter: show/hide + reposition visible buttons by current search text.
    local function FilterTitlesList()
        BuildTitlesList()

        local searchText = (titlesSearchBox:GetText() or ""):lower()
        local yOffset = 0

        for _, idx in ipairs(_titlesOrder) do
            local btnData = titleButtons[idx]
            local btn = btnData.btn
            local name = (idx == -1) and L("No Title") or (btn._titleName or "")
            local visible = (searchText == "")
                or (idx == -1)   -- keep "No Title" always visible
                or name:lower():find(searchText, 1, true)
            if visible then
                btn:ClearAllPoints()
                btn:SetPoint("TOPLEFT", titlesScrollChild, "TOPLEFT", 0, yOffset)
                btn:Show()
                yOffset = yOffset - TILES_TILE_STEP
            else
                btn:Hide()
            end
        end

        PaintTitleSelection(GetCurrentTitle())
        titlesScrollChild:SetHeight(-yOffset)
        titlesScrollFrame:SetVerticalScroll(0)
    end

    -- Alias: some call sites say RefreshTitlesList().
    local RefreshTitlesList = FilterTitlesList

    -- Learning a title invalidates the build cache: an open list fills again at
    -- once, a closed one at its next show. The event is rare enough that one
    -- full rebuild on that edge is fine.
    local _titlesInvalidator = CreateFrame("Frame")
    _titlesInvalidator:RegisterEvent("KNOWN_TITLES_UPDATE")
    _titlesInvalidator:SetScript("OnEvent", function()
        _titlesBuilt = false
        wipe(_titlesOrder)
        for idx, data in pairs(titleButtons) do
            if data.btn then data.btn:Hide() end
            titleButtons[idx] = nil
        end
        if titlesPanel:IsVisible() then RefreshTitlesList() end
    end)

    titlesSearchBox:SetScript("OnTextChanged", function(self)
        if (self:GetText() or "") ~= "" then
            clearX:Show(); clearHit:Show()
        else
            clearX:Hide(); clearHit:Hide()
        end
        RefreshTitlesList()
    end)

    titlesSearchBox:SetScript("OnEditFocusGained", function()
        if titlesSearchBox:GetText() == "" then
            hintText:Hide()
        end
    end)

    titlesSearchBox:SetScript("OnEditFocusLost", function()
        if titlesSearchBox:GetText() == "" then
            hintText:Show()
        end
    end)

    -- Escape clears focus (and is consumed -- do NOT propagate, that would
    -- send every typed character to action bar bindings too).
    titlesSearchBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    RefreshTitlesList()

    GetFFD(frame).titlesPanel:HookScript("OnShow", function()
        titlesSearchBox:SetText("")
        RefreshTitlesList()
    end)

    CreateEUIButton("Titles", L("Titles"), 2)._panel = titlesPanel
    CreateEUIButton("Equipment", L("Equipment"), 3)

    -- Labels chain from the stats panel's TOPLEFT and span its full width.
    -- Frame level is raised above the stats panel so statsBg doesn't cover them.
    -- Each label's Blizzard sidebar tab is seated over it one level up, with
    -- the tab's own art faded out (Blizzard re-shows those regions on every
    -- tab refresh, so alpha is the channel); hovering the tab paints the label.
    -- The tab keeps its native tooltip, which also says why a dimmed label's
    -- pane is unavailable.
    local SIDEBAR_TAB_ART = { "TabBg", "Icon", "Hider", "Highlight" }
    for i, btn in ipairs(topButtonRegistry) do
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", statsPanel, "TOPLEFT",
            (i - 1) * (buttonWidth + buttonSpacing), 0)
        btn:SetFrameLevel(statsPanel:GetFrameLevel() + 2)
        local tab = btn._tab
        if tab then
            tab:ClearAllPoints()
            tab:SetAllPoints(btn)
            tab:SetFrameLevel(btn:GetFrameLevel() + 1)
            for _, key in ipairs(SIDEBAR_TAB_ART) do
                local region = tab[key]
                if region then region:SetAlpha(0) end
            end
            tab:HookScript("OnEnter", function() btn._hover = true; _paintTopButton(btn) end)
            tab:HookScript("OnLeave", function() btn._hover = false; _paintTopButton(btn) end)
        end
    end
    hooksecurefunc("PaperDollFrame_UpdateSidebarTabs", SyncTopButtons)
    SyncTopButtons()

    -- Blizzard's Equipment Manager pane moves into the column under the
    -- labels. Its list is never resized or measured from here: a size change
    -- runs the list's update (and so its row build) in the caller's context,
    -- and the rows must only ever be built by Blizzard's own code. Its native
    -- button row + list (354px) is taller than the column, so the WHOLE pane
    -- is scaled to fit instead: every frame inside keeps its own width and
    -- height, so no size handler runs. Offsets on the pane are in its units.
    local emPane = _G.PaperDollFrame and _G.PaperDollFrame.EquipmentManagerPane
    if emPane then
        local EM_PANE_SCALE = 0.85
        emPane:SetScale(EM_PANE_SCALE)
        emPane:ClearAllPoints()
        emPane:SetPoint("TOPLEFT", statsPanel, "TOPLEFT", 0, -27 / EM_PANE_SCALE)
        emPane:SetFrameLevel(statsPanel:GetFrameLevel() + 1)
        if emPane.ScrollBox then
            emPane.ScrollBox:ClearAllPoints()
            emPane.ScrollBox:SetPoint("TOPLEFT", emPane, "TOPLEFT", 0, -23)
        end

        -- Equip / Save and the scroll bar trade Blizzard's red panel-button
        -- and trim art for the house look. Art is faded and our textures and
        -- borders are added beside it; no field, size or script of Blizzard's
        -- is written, so the pane's own code runs as before.
        local WS = ns.WSkin
        if WS then
            local emButtons = { emPane.EquipSet or _G.PaperDollFrameEquipSet,
                                emPane.SaveSet or _G.PaperDollFrameSaveSet }
            for _, b in ipairs(emButtons) do WS.Button(b) end
            -- Labels: white while enabled, gray while not, painted after
            -- Blizzard's own update. Never from the buttons' OnEnable /
            -- OnDisable: the update toggles them before it writes the set
            -- list, so a hook there would run inside it. The flyout's Ignore
            -- This Slot enables Save outside the update; that label keeps
            -- Blizzard's color until the next update.
            local function PaintEMLabels()
                if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end
                for _, b in ipairs(emButtons) do
                    local lab = b.Text or b:GetFontString()
                    if lab then
                        if b:IsEnabled() then WS.White(lab) else lab:SetTextColor(0.5, 0.5, 0.5) end
                    end
                end
            end
            hooksecurefunc("PaperDollEquipmentManagerPane_Update", PaintEMLabels)
            PaintEMLabels()
            local sb = emPane.ScrollBar
            if sb then
                WS.ScrollBar(sb)
                -- WowTrimScrollBar keeps its trough on a child frame that
                -- WS.ScrollBar does not reach.
                if sb.Background then WS.FadeRegions(sb.Background) end
            end
        end

        -- Blizzard seats the button row flush on the list, with the slack
        -- above it. Lift the row by its own anchor so the gap splits evenly;
        -- a button chained to its sibling follows it. Moving the buttons
        -- leaves the list's size alone.
        local EM_BUTTON_LIFT = 8
        local equipBtn = emPane.EquipSet or _G.PaperDollFrameEquipSet
        local saveBtn = emPane.SaveSet or _G.PaperDollFrameSaveSet
        for _, b in ipairs({ equipBtn, saveBtn }) do
            local anchors, chained = {}, false
            for i = 1, b:GetNumPoints() do
                local a = { b:GetPoint(i) }
                if a[2] == equipBtn or a[2] == saveBtn then chained = true end
                anchors[i] = a
            end
            if not chained and #anchors > 0 then
                b:ClearAllPoints()
                for _, a in ipairs(anchors) do
                    b:SetPoint(a[1], a[2], a[3], a[4], a[5] + EM_BUTTON_LIFT)
                end
            end
        end

        -- The list and the button row fill the column like the other panes.
        -- Their widths change only through a restricted Execute: a list resize
        -- runs the list's update, and its rows must only ever be built by
        -- Blizzard's own code, which a restricted snippet keeps untainted. A
        -- restricted handle reaches an unprotected frame only out of combat, so
        -- a sheet skinned in combat widens when the fight ends. A frame with
        -- access constraints or forbidden aspects is left alone: the snippet
        -- would pass forbidden on to every frame it referenced.
        local list = emPane.ScrollBox
        if list and equipBtn and saveBtn then
            -- Pane units; the scroll bar keeps its 8 px gap and 8 px width.
            local listW = math.floor(statsPanel:GetWidth() / EM_PANE_SCALE) - 16
            local function WidenEquipmentPane()
                for _, f in ipairs({ list, equipBtn, saveBtn }) do
                    if f:HasAccessConstraints() or f:HasAnyForbiddenAspects() then return end
                end
                local sizer = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
                SecureHandlerSetFrameRef(sizer, "list", list)
                SecureHandlerSetFrameRef(sizer, "equip", equipBtn)
                SecureHandlerSetFrameRef(sizer, "save", saveBtn)
                sizer:SetAttribute("listW", listW)
                sizer:SetAttribute("btnW", math.floor(listW / 2))
                SecureHandlerExecute(sizer, [[
                    self:GetFrameRef("list"):SetWidth(self:GetAttribute("listW"))
                    self:GetFrameRef("equip"):SetWidth(self:GetAttribute("btnW"))
                    self:GetFrameRef("save"):SetWidth(self:GetAttribute("btnW"))
                ]])
            end
            if InCombatLockdown() then
                ns.CombatQueue.Defer("CharSheetEquipmentWidth", WidenEquipmentPane)
            else
                WidenEquipmentPane()
            end
        end
    end

    -- Gear set rows trade Blizzard's stat-strip art for the sheet's flat
    -- look. A post-hook on Blizzard's row initializer, so it re-applies after
    -- every (re)build; it touches regions only, never the row's own fields.
    local SET_ROW_ART = { "BgTop", "BgMiddle", "BgBottom" }
    hooksecurefunc("PaperDollEquipmentManagerPane_InitButton", function(button)
        if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end
        for i = 1, #SET_ROW_ART do
            local region = button[SET_ROW_ART[i]]
            if region then region:SetAlpha(0) end
        end
        -- Blizzard stripes every other row; every row gets the same faint
        -- tile instead, matching the Titles list.
        local stripe = button.Stripe
        if stripe then
            stripe:SetColorTexture(1, 1, 1, 1)
            stripe:SetAlpha(0.04)
            stripe:Show()
        end
        local EG = EllesmereUI.ELLESMERE_GREEN or { r = 0.51, g = 0.784, b = 1 }
        local selected = button.SelectedBar
        if selected then
            selected:SetColorTexture(EG.r, EG.g, EG.b, 1)
            selected:SetBlendMode("BLEND")
            selected:SetAlpha(0.2)
        end
        local hover = button.HighlightBar
        if hover then
            hover:SetColorTexture(1, 1, 1, 1)
            hover:SetBlendMode("BLEND")
            hover:SetAlpha(0.08)
        end
        local label = button.text
        if label then
            label:SetFont(fontPath, 11, "")
            -- The name runs to the check mark, so the widened rows show
            -- longer names.
            label:SetPoint("RIGHT", button, "RIGHT", -24, 0)
            -- Gold set names read white here; red (items missing) and the
            -- green New Set label stay as Blizzard colors them.
            if button.setID then
                local _, _, _, _, _, _, _, numLost = C_EquipmentSet.GetEquipmentSetInfo(button.setID)
                if (numLost or 0) == 0 then label:SetTextColor(1, 1, 1, 1) end
            end
        end
    end)

    -- Calc tab is created lazily by ApplyCharSheetCalcTab when showCalcButton is on.
    if EllesmereUI.ApplyCharSheetCalcTab then
        EllesmereUI.ApplyCharSheetCalcTab()
    end
    end -- not ns.CharSheetStock()

    -- Left column slots (show itemlevel on right)
    local leftColumnSlots = {
        "CharacterHeadSlot", "CharacterNeckSlot", "CharacterShoulderSlot",
        "CharacterBackSlot", "CharacterChestSlot", "CharacterShirtSlot",
        "CharacterTabardSlot", "CharacterWristSlot"
    }

    -- Right column slots (show itemlevel on left)
    local rightColumnSlots = {
        "CharacterHandsSlot", "CharacterWaistSlot", "CharacterLegsSlot",
        "CharacterFeetSlot", "CharacterFinger0Slot", "CharacterFinger1Slot",
        "CharacterTrinket0Slot", "CharacterTrinket1Slot"
    }

    local fontPath = EllesmereUI.GetFontPath("blizzardSkin") or STANDARD_TEXT_FONT

    -- Create overlay frame for text labels (above model, transparent, no mouse input).
    -- Stock styles: a PaperDollFrame child (hides with the Character tab) above
    -- Blizzard's model scene and below its slot frame (PaperDollItemsFrame, 100).
    local textOverlayFrame
    if ns.CharSheetStock() then
        local scene = _G.CharacterModelScene
        textOverlayFrame = CreateFrame("Frame", "EUI_CharSheet_TextOverlay", _G.PaperDollFrame or frame)
        textOverlayFrame:SetFrameLevel((scene and scene:GetFrameLevel() or 50) + 10)
    else
        textOverlayFrame = CreateFrame("Frame", "EUI_CharSheet_TextOverlay", frame)
        -- Above the model, whose level PreSkin sets from CharacterFrame's.
        local model = GetFFD(frame).modelScene
        textOverlayFrame:SetFrameLevel((model and model:GetFrameLevel() or frame:GetFrameLevel()) + 10)
    end
    textOverlayFrame:EnableMouse(false)
    textOverlayFrame:Show()
    GetFFD(frame).textOverlayFrame = textOverlayFrame

    -- Top-left eyeball toggle: temporarily hides all item slot text (item level,
    -- upgrade track, enchants) by alpha-ing the shared overlay. Session-only.
    -- Not on the stock styles: that corner is Blizzard's portrait.
    if not ns.CharSheetStock() then
        local EYE_VISIBLE   = EllesmereUI.EYE_VISIBLE_ICON
        local EYE_INVISIBLE = EllesmereUI.EYE_INVISIBLE_ICON
        local hidden = false
        local eyeBtn = CreateFrame("Button", "EUI_CharSheet_TextEyeBtn", frame)
        eyeBtn:SetSize(20, 20)
        eyeBtn:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -6)
        eyeBtn:SetFrameLevel(frame:GetFrameLevel() + 20)
        eyeBtn:SetAlpha(0.4)
        local eyeTex = eyeBtn:CreateTexture(nil, "OVERLAY")
        eyeTex:SetAllPoints()
        eyeTex:SetTexture(EYE_VISIBLE)
        local function OnEnter(self)
            self:SetAlpha(0.8)
            EllesmereUI.ShowWidgetTooltip(self, hidden and "Show Item Text" or "Hide Item Text", { width = 135 })
        end
        eyeBtn:SetScript("OnClick", function(self)
            hidden = not hidden
            eyeTex:SetTexture(hidden and EYE_INVISIBLE or EYE_VISIBLE)
            if GetFFD(frame).textOverlayFrame then
                GetFFD(frame).textOverlayFrame:SetAlpha(hidden and 0 or 1)
            end
            if self:IsMouseOver() then OnEnter(self) end
        end)
        eyeBtn:SetScript("OnEnter", OnEnter)
        eyeBtn:SetScript("OnLeave", function(self)
            self:SetAlpha(0.4)
            EllesmereUI.HideWidgetTooltip()
        end)
        GetFFD(frame).textEyeBtn = eyeBtn
    end

    -- Label offsets from the slot edge. The stock styles keep Blizzard's
    -- bronze slot frames, which reach about 8px past each slot, so their
    -- labels sit further out; they also keep Blizzard's own slot borders.
    do
    local LX = ns.CharSheetStock() and 22 or 15   -- item level (centre)
    local EX = ns.CharSheetStock() and 12 or 5    -- enchant (near edge)
    -- Stat letter labels in the slot icon's bottom-left corner ("MH", the
    -- tertiaries smaller above them: "L"), built for a slot the first time
    -- Stat Letters has an item there (nothing at all while the option is off).
    -- They sit on the icon, so their frame is above the slots and the gem
    -- icons (100); the stock styles' slots live in PaperDollItemsFrame (100)
    -- and sit above that. A child of the text overlay, so the eye toggle hides
    -- them with the other item text.
    local statLetterFrame
    GetFFD(frame).statLetterLabels = function(slot)
        local d = GetFFD(slot)
        if d.statLetterLabel then return d.statLetterLabel, d.statLetterTerLabel end
        if not statLetterFrame then
            statLetterFrame = CreateFrame("Frame", nil, textOverlayFrame)
            local headSlot = _G.CharacterHeadSlot
            statLetterFrame:SetFrameLevel(math.max(100, headSlot and headSlot:GetFrameLevel() or 0) + 10)
            statLetterFrame:EnableMouse(false)
        end
        local flag = EllesmereUI.SlugFlag("OUTLINE, SLUG")
        local statLabel = statLetterFrame:CreateFontString(nil, "OVERLAY")
        statLabel:SetFont(fontPath, 11, flag)
        statLabel:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 4, 2)
        statLabel:SetTextColor(1, 1, 1, 0.95)
        local terLabel = statLetterFrame:CreateFontString(nil, "OVERLAY")
        terLabel:SetFont(fontPath, 9, flag)
        terLabel:SetPoint("BOTTOMLEFT", statLabel, "TOPLEFT", 0, 0)
        terLabel:SetTextColor(0.94, 0.66, 0.94, 0.95)
        d.statLetterLabel, d.statLetterTerLabel = statLabel, terLabel
        return statLabel, terLabel
    end
    for _, slotName in ipairs(itemSlots) do
        if not ns.CharSheetStock() then ApplyCustomSlotBorder(slotName) end

        -- Shirt/tabard: skin the border but never show item level / upgrade track /
        -- enchant text -- no stats worth showing, and the labels clutter the model.
        local skipLabels = (slotName == "CharacterShirtSlot" or slotName == "CharacterTabardSlot")

        -- Create itemlevel labels
        local slot = _G[slotName]
        if slot and not GetFFD(slot).itemLevelLabel and not skipLabels then
            local itemLevelSize = EllesmereUIDB and EllesmereUIDB.charSheetItemLevelSize or 11
            local label = textOverlayFrame:CreateFontString(nil, "OVERLAY")
            label:SetFont(fontPath, itemLevelSize, "")
            label:SetTextColor(1, 1, 1, 0.8)
            label:SetJustifyH("CENTER")

            -- Placed on the outer side of the slot's column.
            if tContains(leftColumnSlots, slotName) then
                label:SetPoint("CENTER", slot, "RIGHT", LX, 10)
            elseif tContains(rightColumnSlots, slotName) then
                label:SetPoint("CENTER", slot, "LEFT", -LX, 10)
            elseif slotName == "CharacterMainHandSlot" then
                label:SetPoint("CENTER", slot, "LEFT", -LX, 10)
            elseif slotName == "CharacterSecondaryHandSlot" then
                label:SetPoint("CENTER", slot, "RIGHT", LX, 10)
            end

            GetFFD(slot).itemLevelLabel = label
        end

        -- Create enchant labels
        if slot and not GetFFD(slot).enchantLabel and not skipLabels then
            local enchantSize = EllesmereUIDB and EllesmereUIDB.charSheetEnchantSize or 9
            local enchantLabel = textOverlayFrame:CreateFontString(nil, "OVERLAY")
            enchantLabel:SetFont(fontPath, enchantSize, "")
            enchantLabel:SetTextColor(1, 1, 1, 0.8)

            -- Below the itemlevel, justified toward the icon so a width-capped
            -- enchant name hugs its slot: left column left-aligned, right column
            -- right-aligned (weapon slots follow their anchor side).
            if tContains(leftColumnSlots, slotName) then
                enchantLabel:SetPoint("LEFT", slot, "RIGHT", EX, -5)
                enchantLabel:SetJustifyH("LEFT")
            elseif tContains(rightColumnSlots, slotName) then
                enchantLabel:SetPoint("RIGHT", slot, "LEFT", -EX, -5)
                enchantLabel:SetJustifyH("RIGHT")
            elseif slotName == "CharacterMainHandSlot" then
                enchantLabel:SetPoint("RIGHT", slot, "LEFT", -EX, -5)
                enchantLabel:SetJustifyH("RIGHT")
            elseif slotName == "CharacterSecondaryHandSlot" then
                enchantLabel:SetPoint("LEFT", slot, "RIGHT", EX, -5)
                enchantLabel:SetJustifyH("LEFT")
            else
                enchantLabel:SetJustifyH("CENTER")
            end

            local hoverFrame = CreateFrame("Frame", nil, textOverlayFrame)
            hoverFrame:SetSize(20, 20)
            hoverFrame:SetFrameLevel(textOverlayFrame:GetFrameLevel() + 20)
            if tContains(leftColumnSlots, slotName) then
                hoverFrame:SetPoint("LEFT", slot, "RIGHT", EX, -5)
            elseif tContains(rightColumnSlots, slotName) then
                hoverFrame:SetPoint("RIGHT", slot, "LEFT", -EX, -5)
            elseif slotName == "CharacterMainHandSlot" then
                hoverFrame:SetPoint("RIGHT", slot, "LEFT", -EX, -5)
            elseif slotName == "CharacterSecondaryHandSlot" then
                hoverFrame:SetPoint("LEFT", slot, "RIGHT", EX, -5)
            end
            hoverFrame:EnableMouse(true)
            hoverFrame:Hide()

            GetFFD(slot).enchantLabel     = enchantLabel
            GetFFD(slot).enchantHoverFrame = hoverFrame
        end

        -- Create upgrade track labels (positioned relative to itemlevel)
        if slot and not GetFFD(slot).upgradeTrackLabel and GetFFD(slot).itemLevelLabel then
            local upgradeTrackSize = EllesmereUIDB and EllesmereUIDB.charSheetUpgradeTrackSize or 11
            local upgradeTrackLabel = textOverlayFrame:CreateFontString(nil, "OVERLAY")
            upgradeTrackLabel:SetFont(fontPath, upgradeTrackSize, "")
            upgradeTrackLabel:SetTextColor(1, 1, 1, 0.6)
            upgradeTrackLabel:SetJustifyH("CENTER")

            -- Beside the itemlevel label, on the model-facing side of the column.
            if tContains(leftColumnSlots, slotName) then
                upgradeTrackLabel:SetPoint("LEFT", GetFFD(slot).itemLevelLabel, "RIGHT", 3, 0)
            elseif tContains(rightColumnSlots, slotName) then
                upgradeTrackLabel:SetPoint("RIGHT", GetFFD(slot).itemLevelLabel, "LEFT", -3, 0)
            elseif slotName == "CharacterMainHandSlot" then
                upgradeTrackLabel:SetPoint("RIGHT", GetFFD(slot).itemLevelLabel, "LEFT", -3, 0)
            elseif slotName == "CharacterSecondaryHandSlot" then
                upgradeTrackLabel:SetPoint("LEFT", GetFFD(slot).itemLevelLabel, "RIGHT", 3, 0)
            end

            GetFFD(slot).upgradeTrackLabel = upgradeTrackLabel
        end
    end
    end -- label offsets

    local function UpdateSlotBorders()
        for _, slotName in ipairs(itemSlots) do
            local slot = _G[slotName]
            if slot then
                local itemLink = GetInventoryItemLink("player", slot:GetID())
                local borderR, borderG, borderB = 0.4, 0.4, 0.4  -- Default dark gray
                if itemLink then
                    local rarity = C_Item.GetItemQualityByID(itemLink)
                    if rarity then
                        borderR, borderG, borderB = C_Item.GetItemQualityColor(rarity)
                    end
                end
                if EllesmereUI and EllesmereUI.PanelPP then
                    EllesmereUI.PanelPP.SetBorderColor(slot, borderR, borderG, borderB, 1)
                end
            end
        end
    end

    -- Shared pulse ticker: every slot needing the red "missing enchant" pulse uses this one OnUpdate. Zero cost when empty (ticker self-hides).
    -- Parented to the Character tab, so the OnUpdate stops whenever the sheet
    -- (or that tab) closes, even while a flagged slot is still in the set.
    local missingEnchantSlots = {}
    local pulseTicker = CreateFrame("Frame", nil, _G.PaperDollFrame or frame)
    pulseTicker:Hide()
    pulseTicker:SetScript("OnUpdate", function()
        -- 1.5s sin cycle between alpha 0.25 and 1.0
        local t = GetTime()
        local alpha = 0.25 + 0.75 * (0.5 + 0.5 * math.sin(t * math.pi / 0.75))
        for slot in pairs(missingEnchantSlots) do
            local ov = GetFFD(slot).missingEnchBorder
            if ov then ov:SetAlpha(alpha) end
        end
    end)

    -- Missing Gem Border (charSheetGearAlerts, off unless true): an empty socket
    -- pulses the same border in amber; a missing enchant keeps red and wins.
    local function PaintSlotAlert(slot)
        local d = GetFFD(slot)
        local gem = not d.enchMissing and (d.emptySockets or 0) > 0
            and EllesmereUIDB and EllesmereUIDB.charSheetGearAlerts == true
        local missing = d.enchMissing or gem
        if missing then
            if not GetFFD(slot).missingEnchBorder then
                local overlay = CreateFrame("Frame", nil, slot)
                overlay:SetAllPoints(slot)
                overlay:SetFrameLevel(slot:GetFrameLevel())
                if EllesmereUI and EllesmereUI.PanelPP then
                    EllesmereUI.PanelPP.CreateBorder(overlay, 0.898, 0.286, 0.286, 1, 2, "OVERLAY", 1)  -- #e54949
                    local enchBdr = EllesmereUI.PanelPP.GetBorders(overlay)
                    if enchBdr then enchBdr:SetFrameLevel(slot:GetFrameLevel()) end
                end
                GetFFD(slot).missingEnchBorder = overlay
            end
            if EllesmereUI and EllesmereUI.PanelPP then
                if gem then
                    EllesmereUI.PanelPP.SetBorderColor(GetFFD(slot).missingEnchBorder, 0.898, 0.639, 0.227, 1)  -- #e5a33a
                else
                    EllesmereUI.PanelPP.SetBorderColor(GetFFD(slot).missingEnchBorder, 0.898, 0.286, 0.286, 1)
                end
            end
            GetFFD(slot).missingEnchBorder:Show()
            missingEnchantSlots[slot] = true
            if not pulseTicker:IsShown() then pulseTicker:Show() end
        else
            if GetFFD(slot).missingEnchBorder then GetFFD(slot).missingEnchBorder:Hide() end
            missingEnchantSlots[slot] = nil
            if not next(missingEnchantSlots) then pulseTicker:Hide() end
        end
    end
    local function SetSlotMissingEnchant(slot, missing)
        GetFFD(slot).enchMissing = missing
        PaintSlotAlert(slot)
    end
    -- Expose so UpdateSlotInfo can drive it from the existing isMissing flag,
    -- and UpdateSocketIcons from its empty-socket count.
    GetFFD(frame).setSlotMissingEnchant = SetSlotMissingEnchant
    GetFFD(frame).paintSlotAlert = PaintSlotAlert

    -- Repaint borders on inventory/equipment/item-load changes. GetItemInfo can return nil on freshly-linked items; GET_ITEM_INFO_RECEIVED lands the repaint.
    -- The stock styles keep Blizzard's own quality borders: none of this.
    if not ns.CharSheetStock() then
    local inventoryFrame = CreateFrame("Frame")
    -- Registered only while the sheet is open (GET_ITEM_INFO_RECEIVED storms
    -- from bags, loot and the auction house); the open repaint below catches
    -- up anything that changed while it was closed.
    local function WatchInventory(on)
        if on then
            inventoryFrame:RegisterEvent("UNIT_INVENTORY_CHANGED")
            inventoryFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
            inventoryFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
        else
            inventoryFrame:UnregisterAllEvents()
        end
    end
    inventoryFrame:SetScript("OnEvent", function(self, event, arg1)
        if event == "UNIT_INVENTORY_CHANGED" and arg1 ~= "player" then return end
        if not (frame and frame:IsShown()) then return end
        UpdateSlotBorders()
    end)
    frame:HookScript("OnShow", function() WatchInventory(true) end)
    frame:HookScript("OnHide", function() WatchInventory(false) end)
    -- The build runs inside the first OnShow, after that open's hooks fired.
    if frame:IsShown() then WatchInventory(true) end
    -- Paint once on panel open in case events fired before we hooked up.
    frame:HookScript("OnShow", UpdateSlotBorders)
    end -- not ns.CharSheetStock()

    -- Gem icons inside the slots, and their socket watcher: the EllesmereUI
    -- sheet only (the stock styles keep Blizzard's own slots untouched).
    -- RefreshAllSocketIcons is read again after the block, hence out here.
    local RefreshAllSocketIcons
    if not ns.CharSheetStock() then
    local globalSocketContainer = CreateFrame("Frame", "EUI_CharSheet_SocketContainer", frame)
    globalSocketContainer:SetFrameLevel(100)
    local isCharacterTab = (frame.selectedTab or 1) == 1
    if isCharacterTab then
        globalSocketContainer:Show()
    else
        globalSocketContainer:Hide()
    end
    GetFFD(frame).socketContainer = globalSocketContainer

    -- Gem layout: gems sit INSIDE the gear icon, anchored bottom-right and stacking
    -- leftward for multiples, inset 2 physical pixels from the slot's 1px border.
    local PP_GEM     = EllesmereUI.PanelPP
    local GEM_PP_MULT = (PP_GEM and PP_GEM.mult) or 1
    local GEM_SIZE   = 15
    local GEM_PAD    = GEM_PP_MULT           -- 1 physical-pixel gap between stacked gems
    local GEM_INSET_X = 2 * GEM_PP_MULT      -- 2 physical pixels from slot's right edge
    local GEM_INSET_Y = 2 * GEM_PP_MULT      -- 2 physical pixels from slot's bottom edge

    -- Gem border color by rarity: rare+ gold, uncommon silver.
    local function GemBorderColor(rarity)
        if (rarity or 0) >= 3 then
            return 1.00, 0.82, 0.00, 1  -- gold
        end
        return 0.75, 0.75, 0.75, 1       -- silver
    end

    -- Each socket is a small Frame (not a raw texture) so it can carry a 1px pixel-perfect border.
    local function GetOrCreateSocketIcons(slot, side, slotIndex)
        if GetFFD(slot).charSocketsIcons then return GetFFD(slot).charSocketsIcons end

        GetFFD(slot).charSocketsIcons = {}   -- list of icon textures (gem art)
        GetFFD(slot).charSocketsFrames = {}  -- list of parent frames (borders live here)
        GetFFD(slot).charSocketsBtns = GetFFD(slot).charSocketsIcons  -- alias for callers
        GetFFD(slot).gemLinks = {}

        for i = 1, 2 do  -- max 2 gems displayed per slot
            local gemFrame = CreateFrame("Frame", nil, globalSocketContainer)
            gemFrame:SetSize(GEM_SIZE, GEM_SIZE)
            gemFrame:EnableMouse(true)
            gemFrame:Hide()

            local icon = gemFrame:CreateTexture(nil, "ARTWORK")
            icon:SetAllPoints(gemFrame)

            -- 2px pixel-perfect border, recolored per-gem in UpdateSocketIcons.
            PP_GEM.CreateBorder(gemFrame, 1, 1, 1, 1, 2, "OVERLAY", 1)
            local gemBdr = PP_GEM.GetBorders(gemFrame)
            if gemBdr then gemBdr:SetFrameLevel(gemFrame:GetFrameLevel()) end

            GetFFD(slot).charSocketsFrames[i] = gemFrame
            GetFFD(slot).charSocketsIcons[i]  = icon
        end

        GetFFD(slot).charSocketsSide = side
        GetFFD(slot).charSocketsSlotIndex = slotIndex

        return GetFFD(slot).charSocketsIcons
    end

    local function UpdateSocketIcons(slotName)
        local slot = _G[slotName]
        if not slot then return end

        local slotIndex = slot:GetID()
        local side = tContains(leftColumnSlots, slotName) and "RIGHT" or "LEFT"

        local socketIcons = GetOrCreateSocketIcons(slot, side, slotIndex)

        local invLink = GetInventoryItemLink("player", slotIndex)
        local gemsEnabled = not (EllesmereUIDB and EllesmereUIDB.showGems == false)
        local alerts = EllesmereUIDB and EllesmereUIDB.charSheetGearAlerts == true
        local paintAlert = GetFFD(frame).paintSlotAlert
        if not invLink or not (gemsEnabled or alerts) then
            for _, gemFrame in ipairs(GetFFD(slot).charSocketsFrames or {}) do
                gemFrame:Hide()
            end
            GetFFD(slot).emptySockets = 0
            if paintAlert then paintAlert(slot) end
            return
        end

        local socketTextures, gemLinks, loading = EUI_BuildSocketIconRow(invLink)

        -- Empty sockets as the icon row draws them: none while gem data hydrates.
        local empty = 0
        for _, entry in ipairs(socketTextures) do
            if entry.isAtlas then empty = empty + 1 end
        end
        GetFFD(slot).emptySockets = empty
        if paintAlert then paintAlert(slot) end

        if loading then
            local iid = GetInventoryItemID("player", slotIndex)
            if iid and iid > 0 and C_Item and C_Item.RequestLoadItemDataByID then
                C_Item.RequestLoadItemDataByID(iid)
            end
        end

        -- Gems hidden (Item Details) with Missing Gem Border on: counted, not drawn.
        if not gemsEnabled then
            for _, gemFrame in ipairs(GetFFD(slot).charSocketsFrames or {}) do
                gemFrame:Hide()
            end
            return
        end

        -- TOOLTIP_DATA_UPDATE / GET_ITEM_INFO_RECEIVED drive QueueSocketRefresh until every gem is loaded (never scrape a tooltip).

        GetFFD(slot).gemLinks = gemLinks

        -- Position and show gem frames inside the slot's bottom-right, with extra gems stacking leftward.
        if #socketTextures > 0 then
            local gemFrames = GetFFD(slot).charSocketsFrames or {}
            for i, icon in ipairs(socketIcons) do
                local gemFrame = gemFrames[i]
                if socketTextures[i] and gemFrame then
                    local entry = socketTextures[i]
                    if entry.isAtlas then
                        -- Empty socket: prefer Blizzard's socket atlas, never a bright
                        -- fallback fill.
                        if icon.SetAtlas then icon:SetAtlas(nil) end
                        icon:SetTexture(nil)
                        if icon.SetVertexColor then icon:SetVertexColor(1, 1, 1, 1) end
                        if icon.SetAtlas and entry.icon then
                            icon:SetColorTexture(0, 0, 0, 0)
                            icon:SetAtlas(entry.icon)
                        else
                            if icon.SetAtlas then icon:SetAtlas(nil) end
                            icon:SetColorTexture(0.22, 0.22, 0.26, 0.85)
                        end
                    else
                        -- Clear atlas/color-texture mode before applying a fileID, or the frame
                        -- shows only the PP border after a prior empty-socket atlas paint.
                        if icon.SetAtlas then icon:SetAtlas(nil) end
                        icon:SetColorTexture(0, 0, 0, 0)
                        icon:SetTexture(nil)
                        if icon.SetVertexColor then icon:SetVertexColor(1, 1, 1, 1) end
                        icon:SetTexture(entry.icon)
                    end

                    gemFrame:ClearAllPoints()
                    gemFrame:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT",
                        -GEM_INSET_X,
                        GEM_INSET_Y + (i - 1) * (GEM_SIZE + GEM_PAD))

                    -- Resolve gem rarity for border color.
                    local gemLink = GetFFD(slot).gemLinks and GetFFD(slot).gemLinks[i]
                    local rarity = 2
                    if gemLink then
                        local _, _, r = C_Item.GetItemInfo(gemLink)
                        if r then rarity = r end
                    end
                    local r, g, b, a = GemBorderColor(rarity)
                    PP_GEM.SetBorderColor(gemFrame, r, g, b, a)

                    gemFrame:Show()

                    gemFrame:SetScript("OnEnter", function(self)
                        if GetFFD(slot).gemLinks[i] then
                            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                            GameTooltip:SetHyperlink(GetFFD(slot).gemLinks[i])
                            GameTooltip:Show()
                        end
                    end)
                    gemFrame:SetScript("OnLeave", function()
                        GameTooltip:Hide()
                    end)
                elseif gemFrame then
                    gemFrame:Hide()
                end
            end
        else
            for _, gemFrame in ipairs(GetFFD(slot).charSocketsFrames or {}) do
                gemFrame:Hide()
            end
        end
    end

    RefreshAllSocketIcons = function()
        for _, slotName in ipairs(itemSlots) do
            UpdateSocketIcons(slotName)
        end
    end
    EllesmereUI._refreshGemsVisibility = RefreshAllSocketIcons

    -- Hard reset a slot's gem art, called on PLAYER_EQUIPMENT_CHANGED before the debounced
    -- refresh so old gem icons can never linger (e.g. a gemmed ring swapped for an empty-socket one).
    local function ClearSlotGems(slot)
        if not slot then return end
        GetFFD(slot).gemLinks = {}
        if GetFFD(slot).charSocketsFrames then
            for _, gemFrame in ipairs(GetFFD(slot).charSocketsFrames) do
                gemFrame:Hide()
            end
        end
        if GetFFD(slot).charSocketsIcons then
            for _, icon in ipairs(GetFFD(slot).charSocketsIcons) do
                icon:SetTexture(nil)
                if icon.SetAtlas then icon:SetAtlas(nil) end
            end
        end
    end

    -- Map inventory slot IDs to slot button names, so we can clear the exact changed slot without scanning all 18.
    local _invSlotToName = {}
    for _, slotName in ipairs(itemSlots) do
        local b = _G[slotName]
        if b and b.GetID then
            local id = b:GetID()
            if id and id > 0 then _invSlotToName[id] = slotName end
        end
    end

    local function CharSheetGemsActive()
        if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return false end
        if EllesmereUIDB and EllesmereUIDB.showGems == false then return false end
        return true
    end

    local _equippedItemIDs = {}
    local function RefreshEquippedItemIDs()
        wipe(_equippedItemIDs)
        for _, slotName in ipairs(itemSlots) do
            local sl = _G[slotName]
            if sl and sl.GetID then
                local iid = GetInventoryItemID("player", sl:GetID())
                if iid and iid > 0 then
                    _equippedItemIDs[iid] = true
                end
            end
        end
    end
    RefreshEquippedItemIDs()

    -- Equipment/item-load hooks: TRAILING debounce so a burst of GET_ITEM_INFO_RECEIVED
    -- yields one refresh after data settles (a leading debounce fires once on stale links right after /reload).
    local _socketRefreshTimer
    local function QueueSocketRefresh()
        if _socketRefreshTimer then
            _socketRefreshTimer:Cancel()
            _socketRefreshTimer = nil
        end
        _socketRefreshTimer = C_Timer.NewTimer(0.12, function()
            _socketRefreshTimer = nil
            if frame and frame:IsShown() and (frame.selectedTab or 1) == 1 then
                RefreshAllSocketIcons()
            end
        end)
    end

    local socketWatcher = CreateFrame("Frame")
    socketWatcher:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    socketWatcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    -- Hydration (2 global): must hear item load while Character is closed after
    -- /reload. UNIT_INVENTORY_CHANGED + SOCKET_INFO_UPDATE (2 OnShow-only) below.
    if CharSheetGemsActive() then
        socketWatcher:RegisterEvent("TOOLTIP_DATA_UPDATE")
        socketWatcher:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    end
    socketWatcher:SetScript("OnEvent", function(_, event, arg1)
        if not CharSheetGemsActive() then return end
        if event == "UNIT_INVENTORY_CHANGED" and arg1 ~= "player" then return end
        if event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
            RefreshEquippedItemIDs()
        end
        if event == "GET_ITEM_INFO_RECEIVED" and (not arg1 or not _equippedItemIDs[arg1]) then
            return
        end
        -- Clear the changed slot's stale gem art BEFORE the debounced refresh, or old icons can survive until /reload on cached gem data.
        if event == "PLAYER_EQUIPMENT_CHANGED" and arg1 then
            local slotName = _invSlotToName[arg1]
            if slotName then ClearSlotGems(_G[slotName]) end
        end
        -- No refresh work while the sheet is closed (the cache/clear-slot work above still runs).
        if not frame:IsShown() or (frame.selectedTab or 1) ~= 1 then
            return
        end
        QueueSocketRefresh()
    end)

    frame:HookScript("OnShow", function()
        -- Non-hydration high-frequency events: only while the sheet is visible.
        socketWatcher:RegisterEvent("UNIT_INVENTORY_CHANGED")
        socketWatcher:RegisterEvent("SOCKET_INFO_UPDATE")
        -- Sockets and the container only matter on the Character tab.
        local isCharacterTab = (frame.selectedTab or 1) == 1
        if isCharacterTab then
            RefreshEquippedItemIDs()
            RefreshAllSocketIcons()
            QueueSocketRefresh()
            globalSocketContainer:Show()
        else
            globalSocketContainer:Hide()
        end
    end)

    frame:HookScript("OnHide", function()
        socketWatcher:UnregisterEvent("UNIT_INVENTORY_CHANGED")
        socketWatcher:UnregisterEvent("SOCKET_INFO_UPDATE")
        if _socketRefreshTimer then
            _socketRefreshTimer:Cancel()
            _socketRefreshTimer = nil
        end
        globalSocketContainer:Hide()
        if GetFFD(frame).scrollBar then GetFFD(frame).scrollBar:Hide() end
    end)
    end -- not ns.CharSheetStock()


    -- Enchant/upgrade-track scanning goes through EUI_ScanInventoryItem
    -- (C_TooltipInfo). NEVER create a scanning tooltip frame from Lua.

    -- Cache item info (ID, level, upgrade track) to update when items change
    local itemCache = {}

    -- Update one slot's item level, enchant and upgrade-track labels. Returns false when
    -- the item's data had not fully arrived (no quality, no item level, or an enchant id
    -- on the link whose name the scan could not read yet), so the caller retries the slot.
    -- An unenchanted item is complete: a missing enchant is an answer, not a failed read.
    local function UpdateSlotInfo(slotName)
        local slot = _G[slotName]
        if not slot then return true end

        -- No tab check here: equipment events fire on every tab, and the text
        -- overlay hides the labels off the Character tab (ApplyTabVisibility;
        -- under the stock styles Blizzard's own tab code, as PaperDollFrame's child).

        local itemLink = GetInventoryItemLink("player", slot:GetID())
        local itemLevel = ""
        local enchantText = ""
        local upgradeTrackText = ""
        local upgradeTrackColor = { r = 1, g = 1, b = 1 }
        local itemQuality = nil
        local slotID = slot:GetID()

        if itemLink then
            -- GetItemInfo's itemLevel is the cached base level, wrong for upgrade-track
            -- pieces (shows 219 for a 334 item); read the equipped instance instead.
            local _, _, quality = C_Item.GetItemInfo(itemLink)
            local ilvl = GetEquippedItemLevel(slotID)
            itemLevel = (ilvl and ilvl > 0) and ilvl or ""
            itemQuality = quality

            -- Enchant via C_TooltipInfo; upgrade track via C_Item (no tooltip).
            enchantText = EUI_GetEnchantText(slot:GetID())
            upgradeTrackText, upgradeTrackColor = EUI_GetUpgradeTrack(itemLink)
        end

        -- Item-level display color, resolved once. Shared with the enchant name text when
        -- Enchants is set to Text, so both read in the same color.
        local ilvlColor = EllesmereUI.GetItemLevelColor(itemLink, itemQuality, upgradeTrackText, upgradeTrackColor)

        if GetFFD(slot).itemLevelLabel then
            local showItemLevel = (not EllesmereUIDB) or (EllesmereUIDB.showItemLevel ~= false)

            if showItemLevel then
                GetFFD(slot).itemLevelLabel:SetText(tostring(itemLevel) or "")
                GetFFD(slot).itemLevelLabel:Show()
                GetFFD(slot).itemLevelLabel:SetTextColor(ilvlColor.r, ilvlColor.g, ilvlColor.b, 0.9)
            else
                GetFFD(slot).itemLevelLabel:Hide()
            end
        end

        -- Enchant label: keep inline |A:...|a atlas escapes so quality icons render, strip
        -- the readable text, and park the full original text behind a hover tooltip.
        if GetFFD(slot).enchantLabel then
            local showEnchants = (not EllesmereUIDB) or (EllesmereUIDB.showEnchants ~= false)
            local iconOnly, tooltipText, isMissing, hasEnchant =
                ns.ParseEnchantLabel(enchantText, slotID, itemLink, "player")

            -- Enchants set to Text: render the readable name (item-level colored) instead of the
            -- icon. Missing-enchant warning always keeps its red icon; no-enchant falls back to icon.
            local showNames = EllesmereUIDB and EllesmereUIDB.charSheetEnchantNames
            local useName = showNames and hasEnchant and tooltipText and tooltipText ~= ""
            local labelText = useName and tooltipText or iconOnly

            if showEnchants and labelText and labelText ~= "" then
                GetFFD(slot).enchantLabel:SetText(labelText)
                local enchFontSize = (EllesmereUIDB and EllesmereUIDB.charSheetEnchantSize) or 9
                if useName then
                    -- Names always render outlined (slug unless Never Show Slug) for legibility over the model.
                    GetFFD(slot).enchantLabel:SetFont(fontPath, enchFontSize, EllesmereUI.SlugFlag("OUTLINE, SLUG"))
                    -- Item-level color, blended 50% toward white so the name reads
                    -- softer than the ilvl number.
                    GetFFD(slot).enchantLabel:SetTextColor(
                        ilvlColor.r + (1 - ilvlColor.r) * 0.5,
                        ilvlColor.g + (1 - ilvlColor.g) * 0.5,
                        ilvlColor.b + (1 - ilvlColor.b) * 0.5, 0.9)
                    -- Cap the name at 45% of the gap between equipment columns (left icons'
                    -- right edge -> right icons' left edge) so a long enchant never bleeds
                    -- over the model or into the far column; overflow ellipsizes, full name
                    -- stays on the tooltip. textOverlayFrame shares the slots' effective scale, so the delta is already in width units.
                    local maxW
                    local leftRef, rightRef = _G.CharacterHeadSlot, _G.CharacterHandsSlot
                    if leftRef and rightRef then
                        local lr, rl = leftRef:GetRight(), rightRef:GetLeft()
                        if lr and rl and rl > lr then maxW = (rl - lr) * 0.45 end
                    end
                    GetFFD(slot).enchantLabel:SetWordWrap(false)
                    GetFFD(slot).enchantLabel:SetWidth(maxW or 0)
                else
                    -- Icon mode: no outline (the label's creation default), white
                    -- tint so a prior name-mode color never bleeds onto the atlas
                    -- icons, and clear the width cap.
                    GetFFD(slot).enchantLabel:SetFont(fontPath, enchFontSize, "")
                    GetFFD(slot).enchantLabel:SetTextColor(1, 1, 1, 0.8)
                    GetFFD(slot).enchantLabel:SetWidth(0)
                end
                GetFFD(slot).enchantLabel:Show()

                if GetFFD(slot).enchantHoverFrame then
                    GetFFD(slot).enchantHoverFrame:Show()
                    GetFFD(slot).enchantHoverFrame:SetScript("OnEnter", function(self)
                        if not tooltipText or tooltipText == "" then return end
                        EllesmereUI.ShowWidgetTooltip(self, tooltipText)
                    end)
                    GetFFD(slot).enchantHoverFrame:SetScript("OnLeave", function()
                        EllesmereUI.HideWidgetTooltip()
                    end)
                end
            else
                GetFFD(slot).enchantLabel:Hide()
                if GetFFD(slot).enchantHoverFrame then GetFFD(slot).enchantHoverFrame:Hide() end
            end

            -- Pulsing red border for missing enchants, driven by the same isMissing
            -- flag so it stays in sync with the icon swap.
            if GetFFD(frame).setSlotMissingEnchant then
                GetFFD(frame).setSlotMissingEnchant(slot, isMissing == true)
            end
        end

        if GetFFD(slot).upgradeTrackLabel then
            local showUpgradeTrack = (not EllesmereUIDB) or (EllesmereUIDB.showUpgradeTrack ~= false)

            if showUpgradeTrack then
                GetFFD(slot).upgradeTrackLabel:SetText(upgradeTrackText ~= "" and ("(" .. upgradeTrackText .. ")") or "")
                GetFFD(slot).upgradeTrackLabel:Show()

                local displayColor
                if EllesmereUIDB and EllesmereUIDB.charSheetUpgradeTrackUseColor and EllesmereUIDB.charSheetUpgradeTrackColor then
                    displayColor = EllesmereUIDB.charSheetUpgradeTrackColor
                else
                    -- Track's own rarity color by default.
                    displayColor = upgradeTrackColor
                end

                GetFFD(slot).upgradeTrackLabel:SetTextColor(displayColor.r, displayColor.g, displayColor.b, 0.8)
            else
                GetFFD(slot).upgradeTrackLabel:Hide()
            end
        end

        -- Stat letters (off unless true; the tertiaries only when their own key
        -- is true too). Not on the shirt or tabard, nor on WoW Forever, whose
        -- sheet has its own stat text and no options row.
        local lettersPending = false
        local wantLetters = itemLink and not EllesmereUI.IS_FOREVER
            and EllesmereUIDB and EllesmereUIDB.charSheetItemStats == true
            and slotName ~= "CharacterShirtSlot" and slotName ~= "CharacterTabardSlot"
        local statLabel, terLabel = GetFFD(slot).statLetterLabel, GetFFD(slot).statLetterTerLabel
        if wantLetters and not statLabel then
            statLabel, terLabel = GetFFD(frame).statLetterLabels(slot)
        end
        if statLabel then
            -- Keep the letters' frame above the slot icon: the slots' strata
            -- and level can differ from the overlay's (and change after the
            -- build), and the icon would otherwise draw over the text.
            local letterFrame = statLabel:GetParent()
            if letterFrame:GetFrameStrata() ~= slot:GetFrameStrata() then
                letterFrame:SetFrameStrata(slot:GetFrameStrata())
            end
            if letterFrame:GetFrameLevel() <= slot:GetFrameLevel() + 5 then
                letterFrame:SetFrameLevel(math.max(100, slot:GetFrameLevel()) + 10)
            end
            lettersPending = EllesmereUI.PaintStatLetterRows(statLabel, terLabel, wantLetters and itemLink or nil,
                EllesmereUIDB and EllesmereUIDB.charSheetItemStatsTertiary == true)
        end

        if not itemLink then return true end
        local enchantID = tonumber(itemLink:match("item:%d+:(%d+)"))
        local enchantPending = enchantID and enchantID ~= 0 and enchantText == ""
        return itemQuality ~= nil and itemLevel ~= "" and not enchantPending and not lettersPending
    end

    -- Slots whose last read came back incomplete (item or tooltip data still on
    -- the way): waitLink holds the item each waits on, waitSince when that wait
    -- began this open. They sit in itemCache as false, never the link (an
    -- emptied slot must still compare unequal), so the next refresh reads them
    -- again; item-data events refresh only while one waits. A read still
    -- incomplete MAX_WAIT seconds into its wait stays as it is until the sheet
    -- opens again (rereadOnShow). The wait is bounded by time, not by reads, so
    -- passes that are not its data (a tooltip storm, an equipment-set swap)
    -- never use it up.
    local waitLink, waitSince, rereadOnShow = {}, {}, {}
    local MAX_WAIT = 5

    -- Event-driven per-slot label refresh; item-link cache guards redundant work, events catch upgrade/enchant/socket changes without polling.
    local function RefreshAllSlotLabels()
        if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end
        if not (frame and frame:IsShown()) then return end
        local now
        for _, slotName in ipairs(itemSlots) do
            local itemLink = GetInventoryItemLink("player", _G[slotName]:GetID())
            if itemCache[slotName] ~= itemLink then
                if UpdateSlotInfo(slotName) then
                    rereadOnShow[slotName] = nil
                    itemCache[slotName], waitLink[slotName], waitSince[slotName] = itemLink, nil, nil
                else
                    now = now or GetTime()
                    local since = waitLink[slotName] == itemLink and waitSince[slotName] or now
                    if now - since < MAX_WAIT then
                        itemCache[slotName], waitLink[slotName], waitSince[slotName] = false, itemLink, since
                    else
                        rereadOnShow[slotName] = true
                        itemCache[slotName], waitLink[slotName], waitSince[slotName] = itemLink, nil, nil
                    end
                end
            end
        end
    end

    -- True while a slot waits on the item GET_ITEM_INFO_RECEIVED reported.
    local function WaitsOnItem(itemID)
        for slotName in pairs(waitLink) do
            if GetInventoryItemID("player", _G[slotName]:GetID()) == itemID then return true end
        end
        return false
    end

    -- Public: force a full slot-label rebuild with no item change. Render-only settings (e.g.
    -- the Enchants mode) leave items untouched, so the item-link cache above would short-circuit every slot and never apply live.
    -- Every slot is marked unread (false), empty ones included: a slot emptied
    -- while the sheet was closed must still be read on the next open.
    function EllesmereUI._refreshCharSheetSlotLabels()
        for _, slotName in ipairs(itemSlots) do itemCache[slotName] = false end
        RefreshAllSlotLabels()
    end

    if not GetFFD(frame).itemLevelMonitor then
        local monitor = CreateFrame("Frame")
        GetFFD(frame).itemLevelMonitor = monitor
        -- No BAG_UPDATE_DELAYED: bag contents cannot change the displayed
        -- equipped-item info (ilvl / enchant / upgrade track). Registered only
        -- while the sheet is open; the OnShow pass catches up on the rest.
        local function watch(on)
            if on then
                monitor:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
                monitor:RegisterEvent("UNIT_INVENTORY_CHANGED")
                monitor:RegisterEvent("SOCKET_INFO_UPDATE")
                monitor:RegisterEvent("ITEM_UPGRADE_MASTER_UPDATE")
                -- Item/tooltip data arriving late for a slot whose read came back
                -- incomplete. Both storm in cities, so the handler drops them at once
                -- while no slot waits (and an item that no slot waits on) and
                -- debounces the rest.
                monitor:RegisterEvent("GET_ITEM_INFO_RECEIVED")
                monitor:RegisterEvent("TOOLTIP_DATA_UPDATE")
            else
                monitor:UnregisterAllEvents()
            end
        end
        local retryTimer
        -- The equipment events storm (a set swap fires one per changed slot):
        -- one pass on the next frame for the whole burst, on a frame shown only
        -- while that pass is pending.
        local flush = CreateFrame("Frame")
        flush:Hide()
        flush:SetScript("OnUpdate", function(self)
            self:Hide()
            RefreshAllSlotLabels()
        end)
        monitor:SetScript("OnEvent", function(_, event, arg1)
            if event == "GET_ITEM_INFO_RECEIVED" or event == "TOOLTIP_DATA_UPDATE" then
                if retryTimer or not next(waitLink) then return end
                if event == "GET_ITEM_INFO_RECEIVED" and not WaitsOnItem(arg1) then return end
                retryTimer = C_Timer.NewTimer(0.12, function()
                    retryTimer = nil
                    RefreshAllSlotLabels()
                end)
                return
            end
            if event == "UNIT_INVENTORY_CHANGED" and arg1 ~= "player" then return end
            if not (frame and frame:IsShown()) then return end
            flush:Show()
        end)
        frame:HookScript("OnShow", function() watch(true) end)
        frame:HookScript("OnHide", function() watch(false) end)
        watch(frame:IsShown())
        -- Each open gives every slot still waiting a fresh wait, and reads
        -- again the slots whose wait ran out.
        frame:HookScript("OnShow", function()
            wipe(waitSince)
            for slotName in pairs(rereadOnShow) do
                itemCache[slotName], rereadOnShow[slotName] = false, nil
            end
            RefreshAllSlotLabels()
        end)
        -- Skinning is deferred to first open, so the hook above is installed
        -- mid-show and misses this open event; refresh now to decorate it.
        RefreshAllSlotLabels()
    end

    -- Same deferred-skin timing for gem icons: the OnShow hook above is installed
    -- mid-show and won't fire for the first open.
    if RefreshAllSocketIcons and (frame.selectedTab or 1) == 1 then
        RefreshAllSocketIcons()
    end

    -- Re-apply tab visibility now that every element exists: the earlier call runs before the
    -- stats panel/model scene/slots are created, so opening Rep/Currency by hotkey would leave character-tab elements visible.
    local isCharTab = not (_G.ReputationFrame and _G.ReputationFrame:IsShown())
        and not (_G.TokenFrame and _G.TokenFrame:IsShown())
    ApplyTabVisibility(isCharTab)
end

-- Fake bottom tab on the character sheet, visually identical to the Blizzard
-- Character/Rep/Currency tabs. Built on first enable only (zero cost while off).
local function EnsureCalcTab(frame)
    local existing = GetFFD(frame).calcToggleBtn
    if existing then return existing end

    local fontPath = EllesmereUI.GetFontPath("blizzardSkin") or STANDARD_TEXT_FONT
    local PP = EllesmereUI and EllesmereUI.PP

    local refTab = _G["CharacterFrameTab1"]
    local tabW = refTab and refTab:GetWidth() or 80
    local tabH = refTab and refTab:GetHeight() or 32

    local calcTab = CreateFrame("Button", "EUI_CharSheet_CalcTab", frame)
    calcTab:SetSize(tabW, tabH)
    calcTab:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -10, -30)
    calcTab:SetFrameLevel(frame:GetFrameLevel() + 5)
    calcTab:EnableMouse(true)

    local bg = calcTab:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.068, 0.056, 0.052, 1)

    local activeHL = calcTab:CreateTexture(nil, "ARTWORK", nil, -6)
    activeHL:SetAllPoints()
    activeHL:SetColorTexture(1, 1, 1, 0.02)
    activeHL:SetBlendMode("ADD")
    activeHL:Hide()

    local label = calcTab:CreateFontString(nil, "OVERLAY")
    label:SetFont(fontPath, 9, "")
    label:SetPoint("CENTER", calcTab, "CENTER", 0, 0)
    label:SetJustifyH("CENTER")
    label:SetText(EllesmereUI.L("Upgrades"))

    local EG = EllesmereUI.ELLESMERE_GREEN or { r = 0.05, g = 0.82, b = 0.62 }
    local underline = calcTab:CreateTexture(nil, "OVERLAY", nil, 6)
    if PP and PP.DisablePixelSnap then
        PP.DisablePixelSnap(underline)
        underline:SetHeight(PP.mult or 1)
    else
        underline:SetHeight(1)
    end
    underline:SetPoint("BOTTOMLEFT", calcTab, "BOTTOMLEFT", 0, 0)
    underline:SetPoint("BOTTOMRIGHT", calcTab, "BOTTOMRIGHT", 0, 0)
    underline:SetColorTexture(EG.r, EG.g, EG.b, 1)
    underline:Hide()
    EllesmereUI.RegAccent({ type = "solid", obj = underline, a = 1 })

    local function RefreshCalcTab()
        local fr = _G["EUIUpgCalcFrame"]
        if fr and not GetFFD(calcTab)._calcHooked then
            GetFFD(calcTab)._calcHooked = true
            fr:HookScript("OnShow", RefreshCalcTab)
            fr:HookScript("OnHide", RefreshCalcTab)
        end
        local isOpen = fr and fr:IsShown()
        label:SetTextColor(1, 1, 1, isOpen and 1 or 0.5)
        underline:SetShown(isOpen)
        activeHL:SetShown(isOpen)
    end
    RefreshCalcTab()

    calcTab:SetScript("OnEnter", function()
        label:SetTextColor(1, 1, 1, 1)
    end)
    calcTab:SetScript("OnLeave", function()
        RefreshCalcTab()
    end)
    calcTab:SetScript("OnClick", function()
        local fr = _G["EUIUpgCalcFrame"]
        if fr then
            -- The calculator's own toggle (its close fades it under Relaxed Animations).
            local toggle = _G._EUI_ToggleUpgradeCalc
            if toggle then toggle() elseif fr:IsShown() then fr:Hide() else fr:Show() end
            RefreshCalcTab()
        end
    end)

    frame:HookScript("OnShow", RefreshCalcTab)
    GetFFD(frame).calcToggleBtn = calcTab
    GetFFD(frame).updateCalcBtnColor = RefreshCalcTab
    return calcTab
end

-- Show/hide the Upgrades calc tab from upgradeCalcOpts.showCalcButton (live toggle).
local function ApplyCharSheetCalcTab()
    -- Part of the retail makeover: nothing to hang it on under WoW Forever.
    if EllesmereUI.IS_FOREVER then return end
    if not CharacterFrame then return end
    if not skinned then return end
    if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then
        return
    end
    -- The stock styles keep Blizzard's own bottom tab row.
    if ns.CharSheetStock() then return end
    local show = false
    if EUIUpgCalc and EUIUpgCalc.GetOptsDB then
        local calcDb = EUIUpgCalc.GetOptsDB()
        show = calcDb and calcDb.showCalcButton or false
    end
    if show then
        EnsureCalcTab(CharacterFrame):SetShown(true)
    else
        local calcTab = GetFFD(CharacterFrame).calcToggleBtn
        if calcTab then calcTab:SetShown(false) end
    end
end

-- Blizzard shows these popout buttons on the Equipment tab. Alpha only hides
-- their artwork; native click handlers and modified-hover flyouts stay intact.
-- Show/Hide and arrow reversal do not reset alpha, so no hooks are needed.
local slotFlyoutArrowsHidden = false
function EllesmereUI._refreshCharSheetSlotFlyoutArrows()
    local hide = not EllesmereUI.IS_FOREVER and EllesmereUIDB
        and EllesmereUIDB.charSheetHideSlotFlyoutArrows == true
        and EllesmereUIDB.themedCharacterSheet ~= false
        and not EllesmereUI.BlizzWindowSkinsKilled()
    if not hide and not slotFlyoutArrowsHidden then return end

    for _, slotName in ipairs(EUI_ALL_SLOTS) do
        local slot = _G[slotName]
        local button = slot and slot.popoutButton
        if button then
            if hide then
                local data = GetFFD(button)
                if data.slotFlyoutAlpha == nil then
                    data.slotFlyoutAlpha = button:GetAlpha()
                end
                button:SetAlpha(0)
            else
                local data = FFD[button]
                if data and data.slotFlyoutAlpha ~= nil then
                    button:SetAlpha(data.slotFlyoutAlpha)
                    data.slotFlyoutAlpha = nil
                end
            end
        end
    end
    slotFlyoutArrowsHidden = hide
end

-- Gear flyout (hover/click a slot -> popup of same-slot items) in the
-- EllesmereUI sheet's look: Blizzard's parchment strips and paging bar give
-- way to a flat panel, the item icons are squared with a square rarity edge,
-- and the gold glow around the source slot (sized for Blizzard's slot art) is
-- dropped. A post-hook on EquipmentFlyout_UpdateItems, so it re-applies after
-- every fill (Blizzard re-shows and re-sizes its strips each time). Regions
-- only, plus child frames: no key is ever written onto a flyout button, and
-- the rarity edge takes an explicit color read off Blizzard's ring, so no
-- method hook lands on the buttons either.
do
    local function FlyoutSkinActive()
        if EllesmereUI.IS_FOREVER or ns.CharSheetStock() then return false end
        return not (EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false
            or EllesmereUI.BlizzWindowSkinsKilled()))
    end

    local function SkinFlyoutButton(btn)
        if not btn or btn:IsForbidden() then return end
        local WSkin = ns.WSkin
        local d = GetFFD(btn)
        if not d.euiFlyoutSkinned then
            d.euiFlyoutSkinned = true
            local nt = btn.GetNormalTexture and btn:GetNormalTexture()
            if nt then nt:SetAlpha(0) end
            if btn.icon then WSkin.SquareIcon(btn.icon) end
        end
        -- The ring is Blizzard's quality cue, rounded: hidden by alpha, its
        -- color carried over to the square edge on every fill.
        local ring = btn.IconBorder
        if ring then ring:SetAlpha(0) end
        if btn.icon then
            local r, g, b = WSkin.RingQuality(ring)
            WSkin.QualityBorder(btn, btn.icon, r or 0, g or 0, b or 0)
        end
    end

    local function SkinFlyout()
        if not FlyoutSkinActive() then return end
        local WSkin = ns.WSkin
        local flyout = _G.EquipmentFlyoutFrame
        if not (WSkin and flyout) then return end
        if flyout.Highlight then flyout.Highlight:SetAlpha(0) end

        local anchor = flyout.buttonFrame
        if anchor then
            -- Panel fades the strips it finds now; Blizzard adds more (bgN)
            -- as the flyout grows, so every strip is faded on every fill.
            WSkin.Panel(anchor)
            for i = 1, anchor.numBGs or 0 do
                local strip = anchor["bg" .. i]
                if strip then strip:SetAlpha(0) end
            end
        end

        local nav = flyout.NavigationFrame
        if nav and not GetFFD(nav).euiFlyoutSkinned then
            GetFFD(nav).euiFlyoutSkinned = true
            WSkin.Panel(nav)
            if nav.PrevButton then WSkin.PageButton(nav.PrevButton, "<", 12) end
            if nav.NextButton then WSkin.PageButton(nav.NextButton, ">", 12) end
            for _, region in ipairs({ nav:GetRegions() }) do
                if region:IsObjectType("FontString") then WSkin.Font(region) end
            end
        end

        for _, btn in ipairs(flyout.buttons or {}) do
            if btn:IsShown() then SkinFlyoutButton(btn) end
        end
    end

    local hooked = false
    function EllesmereUI._installEquipmentFlyoutSkin()
        if hooked or not _G.EquipmentFlyout_UpdateItems then return end
        hooked = true
        hooksecurefunc("EquipmentFlyout_UpdateItems", SkinFlyout)
    end
end

-- Entry point: apply the themed character sheet.
local function ApplyThemedCharacterSheet()
    -- WoW Forever: the full makeover stands down; the EllesmereUI look and
    -- Blizz Default's slot text there are
    -- EllesmereUIBlizzardSkin_CharacterSheetForever.lua.
    if EllesmereUI.IS_FOREVER then return end
    if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then
        return
    end

    if CharacterFrame then
        SkinCharacterSheet()
    end
end

if EllesmereUI then
    EllesmereUI.ApplyThemedCharacterSheet = ApplyThemedCharacterSheet
    EllesmereUI.ApplyCharSheetCalcTab = ApplyCharSheetCalcTab

    -- Setup at PLAYER_LOGIN to register drag hooks early
    local initFrame = CreateFrame("Frame")
    initFrame:RegisterEvent("PLAYER_LOGIN")
    initFrame:SetScript("OnEvent", function(self)
        self:UnregisterEvent("PLAYER_LOGIN")
        -- WoW Forever: none of this (pre-skin, portrait suppression, the
        -- makeover, the equipment-set watcher) runs; see the Forever file.
        if EllesmereUI.IS_FOREVER then return end
        if CharacterFrame then
            EllesmereUI._refreshCharSheetSlotFlyoutArrows()
            EllesmereUI._installEquipmentFlyoutSkin()
            -- Pre-skin runs early, while CharacterFrame is still hidden; running it
            -- mid-OnShow breaks the Rep/Currency ScrollBox data render.
            local sheetOn = not EllesmereUIDB or (EllesmereUIDB.themedCharacterSheet ~= false and not EllesmereUI.BlizzWindowSkinsKilled())
            if sheetOn and ns.CharSheetStock() then
                -- Stock styles: Blizzard's frame stays as it is. The one write is
                -- parking Blizzard's stats pane off-screen (method calls, never
                -- Hide) so the EllesmereUI stats section, a child of the pane
                -- anchored over its InsetRight slot, replaces its list while the
                -- pane's own Show/Hide keeps driving visibility. Done here, while
                -- the frame is hidden, for the same Rep/Currency reason.
                ns.CharSheetParkStatsPane()
            elseif sheetOn then
                PreSkinCharacterSheet()
                -- PreSkin hides the portrait once; Blizzard's CharacterFrameMixin:UpdatePortrait
                -- (RefreshDisplay/UNIT_PORTRAIT_UPDATE/spec icon) runs after OnShow hooks and redraws it -- re-hide via secure hook + deferred GetPortrait() passes too.
                if not GetFFD(CharacterFrame)._euiPortraitSuppressRegistered then
                    local function SuppressCharacterFramePortrait()
                        if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end
                        if not CharacterFrame then return end
                        -- Blizzard re-anchors CharacterFrameInsetRight (parent of PaperDollSidebarTabs,
                        -- Tab1 = circular player/spec portrait) on each open; re-park it off-screen as PreSkin does.
                        local inset = _G.CharacterFrameInsetRight
                        if inset then
                            if inset.NineSlice then inset.NineSlice:Hide() end
                            inset:ClearAllPoints()
                            inset:SetPoint("TOPLEFT", CharacterFrame, "TOPLEFT", 10000, -10000)
                        end
                        if CharacterFrame.Portrait then
                            CharacterFrame.Portrait:SetShown(false)
                            CharacterFrame.Portrait:SetAlpha(0)
                        end
                        local named = _G.CharacterFramePortrait
                        if named then
                            named:SetShown(false)
                            named:SetAlpha(0)
                            if named.EnableMouse then named:EnableMouse(false) end
                        end
                        if CharacterFrame.GetPortrait then
                            local tex = CharacterFrame:GetPortrait()
                            if tex then
                                if tex.SetShown then tex:SetShown(false) end
                                if tex.SetAlpha then tex:SetAlpha(0) end
                            end
                        end
                    end

                    local function RegisterPortraitSuppression()
                        if not CharacterFrame or not CharacterFrame.UpdatePortrait then return false end
                        if GetFFD(CharacterFrame)._euiPortraitSuppressRegistered then return true end
                        GetFFD(CharacterFrame)._euiPortraitSuppressRegistered = true

                        CharacterFrame:HookScript("OnShow", function()
                            SuppressCharacterFramePortrait()
                            C_Timer.After(0, SuppressCharacterFramePortrait)
                            C_Timer.After(0.05, SuppressCharacterFramePortrait)
                        end)

                        hooksecurefunc(CharacterFrame, "UpdatePortrait", function()
                            if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end
                            SuppressCharacterFramePortrait()
                        end)

                        if CharacterFrame.RefreshDisplay then
                            hooksecurefunc(CharacterFrame, "RefreshDisplay", function()
                                if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end
                                SuppressCharacterFramePortrait()
                            end)
                        end

                        if CharacterFrame.SetPortraitToSpecIcon then
                            hooksecurefunc(CharacterFrame, "SetPortraitToSpecIcon", function()
                                if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end
                                SuppressCharacterFramePortrait()
                            end)
                        end

                        local portrait = _G.CharacterFramePortrait
                        if portrait then
                            portrait:HookScript("OnShow", function(self)
                                if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end
                                self:SetShown(false)
                                self:SetAlpha(0)
                            end)
                        end

                        SuppressCharacterFramePortrait()
                        return true
                    end

                    if not RegisterPortraitSuppression() then
                        local tries = 0
                        local ticker
                        ticker = C_Timer.NewTicker(0.25, function()
                            tries = tries + 1
                            if RegisterPortraitSuppression() or tries >= 40 then
                                ticker:Cancel()
                            end
                        end)
                    end
                end
            end

            -- Heavy skin (model, slots, stats, tabs) defers to first OnShow.
            CharacterFrame:HookScript("OnShow", ApplyThemedCharacterSheet)

            -- Auto-equip equipment set when spec changes
            local specChangeFrame = CreateFrame("Frame")
            local lastSpecIndex = C_SpecializationInfo.GetSpecialization()
            specChangeFrame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
            specChangeFrame:SetScript("OnEvent", function()
                -- Auto-equip when spec actually changes (not just event noise)
                local currentSpecIndex = C_SpecializationInfo.GetSpecialization()
                if currentSpecIndex ~= lastSpecIndex then
                    lastSpecIndex = currentSpecIndex
                    local setIDs = C_EquipmentSet.GetEquipmentSetIDs()
                    if setIDs then
                        for _, setID in ipairs(setIDs) do
                            local assignedSpec = C_EquipmentSet.GetEquipmentSetAssignedSpec(setID)
                            if assignedSpec and assignedSpec == currentSpecIndex then
                                EUI_EquipSet(setID)
                                break
                            end
                        end
                    end
                end
            end)
        end
    end)
end

-- Apply the char-sheet label size / outline / shadow settings.
function EllesmereUI._applyCharSheetTextSizes()
    if not CharacterFrame then return end

    local itemLevelSize = EllesmereUIDB and EllesmereUIDB.charSheetItemLevelSize or 11
    local upgradeTrackSize = EllesmereUIDB and EllesmereUIDB.charSheetUpgradeTrackSize or 11
    local enchantSize = EllesmereUIDB and EllesmereUIDB.charSheetEnchantSize or 9

    local itemLevelShadow = EllesmereUIDB and EllesmereUIDB.charSheetItemLevelShadow or false
    local itemLevelOutline = EllesmereUIDB and EllesmereUIDB.charSheetItemLevelOutline or false
    local upgradeTrackShadow = EllesmereUIDB and EllesmereUIDB.charSheetUpgradeTrackShadow or false
    local upgradeTrackOutline = EllesmereUIDB and EllesmereUIDB.charSheetUpgradeTrackOutline or false
    local enchantShadow = EllesmereUIDB and EllesmereUIDB.charSheetEnchantShadow or false
    local enchantOutline = EllesmereUIDB and EllesmereUIDB.charSheetEnchantOutline or false

    local fontPath = EllesmereUI.GetFontPath("blizzardSkin") or STANDARD_TEXT_FONT

    local itemSlots = EUI_GEAR_SLOTS

    for _, slotName in ipairs(itemSlots) do
        local slot = _G[slotName]
        if slot then
            if GetFFD(slot).itemLevelLabel then
                local flags = ""
                if itemLevelOutline then
                    flags = EllesmereUI.SlugFlag("OUTLINE, SLUG")
                end
                EllesmereUI.PrimeFontShadow(GetFFD(slot).itemLevelLabel, itemLevelShadow)
                GetFFD(slot).itemLevelLabel:SetFont(fontPath, itemLevelSize, flags)
            end
            if GetFFD(slot).upgradeTrackLabel then
                local flags = ""
                if upgradeTrackOutline then
                    flags = EllesmereUI.SlugFlag("OUTLINE, SLUG")
                end
                EllesmereUI.PrimeFontShadow(GetFFD(slot).upgradeTrackLabel, upgradeTrackShadow)
                GetFFD(slot).upgradeTrackLabel:SetFont(fontPath, upgradeTrackSize, flags)
            end
            if GetFFD(slot).enchantLabel then
                local flags = ""
                if enchantOutline then
                    flags = EllesmereUI.SlugFlag("OUTLINE, SLUG")
                end
                EllesmereUI.PrimeFontShadow(GetFFD(slot).enchantLabel, enchantShadow)
                GetFFD(slot).enchantLabel:SetFont(fontPath, enchantSize, flags)
            end
        end
    end
end

function EllesmereUI._refreshCharacterSheetColors()
    local charFrame = CharacterFrame
    if not charFrame or not GetFFD(charFrame).statsSections then return end

    -- Default category colors
    local DEFAULT_CATEGORY_COLORS = {
        Attributes = { r = 0.047, g = 0.824, b = 0.616 },
        ["Secondary Stats"] = { r = 0.471, g = 0.255, b = 0.784 },
        ["Tertiary Stats"] = { r = 0.859, g = 0.325, b = 0.855 },
        Attack = { r = 1, g = 0.353, b = 0.122 },
        Defense = { r = 0.247, g = 0.655, b = 1 },
        Crests = { r = 1, g = 0.784, b = 0.341 },
        PvP = { r = 0.671, g = 0.431, b = 0.349 },
    }

    local function GetCategoryColor(title)
        local blizz = ns.CharSheetBlizzColor()
        if blizz then return blizz end
        local useCustom = EllesmereUIDB and EllesmereUIDB.statCategoryUseColor and EllesmereUIDB.statCategoryUseColor[title]
        if useCustom then
            local custom = EllesmereUIDB and EllesmereUIDB.statCategoryColors and EllesmereUIDB.statCategoryColors[title]
            if custom then return custom end
        end
        return DEFAULT_CATEGORY_COLORS[title] or { r = 1, g = 1, b = 1 }
    end

    -- Stock styles' "Blizzard UI Color": titles in Blizzard's yellow, values in
    -- the label grey (nil under the EllesmereUI look or with the toggle off).
    local blizzYellow = ns.CharSheetBlizzColor()

    -- Recolor each section by its persisted colorKey (DB key), not display title, so mismatches like "Secondary" vs "Secondary Stats" resolve correctly.
    for _, sectionData in ipairs(GetFFD(charFrame).statsSections) do
        local key = sectionData.colorKey or sectionData.sectionTitle
        local newColor = GetCategoryColor(key)

        if sectionData.titleFS then
            sectionData.titleFS:SetTextColor(newColor.r, newColor.g, newColor.b, 1)
        end
        if sectionData.leftBar then
            sectionData.leftBar:SetColorTexture(newColor.r, newColor.g, newColor.b, 0.8)
        end
        if sectionData.rightBar then
            sectionData.rightBar:SetColorTexture(newColor.r, newColor.g, newColor.b, 0.8)
        end
        if sectionData.upIcon then
            sectionData.upIcon:SetVertexColor(newColor.r, newColor.g, newColor.b, 1)
        end
        if sectionData.downIcon then
            sectionData.downIcon:SetVertexColor(newColor.r, newColor.g, newColor.b, 1)
        end
        for _, stat in ipairs(sectionData.stats) do
            if stat.value then
                if blizzYellow then
                    stat.value:SetTextColor(0.7, 0.7, 0.7, 0.8)
                else
                    stat.value:SetTextColor(newColor.r, newColor.g, newColor.b, 1)
                end
            end
        end
    end

    -- The item level follows the same toggle (Blizzard's yellow, else our purple).
    local ilvl = GetFFD(charFrame).iLvlText
    if ilvl then
        if blizzYellow then
            ilvl:SetTextColor(blizzYellow.r, blizzYellow.g, blizzYellow.b, 1)
        else
            ilvl:SetTextColor(0.6, 0.2, 1, 1)
        end
    end
end

-- Re-apply the equipment-icon crop when Icon Zoom changes (KeepIconCrop keeps it across item swaps, so only slider changes need this).
function EllesmereUI._refreshCharSheetIconZoom()
    -- Only the themed sheet crops its slot icons; if off, slots show Blizzard's default icons, which we must not re-crop.
    if EllesmereUIDB and (EllesmereUIDB.themedCharacterSheet == false or EllesmereUI.BlizzWindowSkinsKilled()) then return end
    -- Same for the stock styles: Blizzard's own slots (the inspect sheet reads the setting itself).
    if ns.CharSheetStock() then return end
    local z = (EllesmereUIDB and EllesmereUIDB.charSheetIconZoom) or 0.07
    for _, slotName in ipairs(EUI_ALL_SLOTS) do
        local slot = _G[slotName]
        if slot and slot.icon then
            ns.WSkin.KeepIconCrop(slot, slot.icon, z)
        end
    end
end

function EllesmereUI._refreshUpgradeTrackVisibility()
    local itemSlots = EUI_GEAR_SLOTS

    local showUpgradeTrack = (not EllesmereUIDB) or (EllesmereUIDB.showUpgradeTrack ~= false)

    for _, slotName in ipairs(itemSlots) do
        local slot = _G[slotName]
        if slot and GetFFD(slot).upgradeTrackLabel then
            if showUpgradeTrack then
                GetFFD(slot).upgradeTrackLabel:Show()
            else
                GetFFD(slot).upgradeTrackLabel:Hide()
            end
        end
    end
    -- A hidden label is not written: read the slots again for its text.
    if showUpgradeTrack and EllesmereUI._refreshCharSheetSlotLabels then EllesmereUI._refreshCharSheetSlotLabels() end
end

function EllesmereUI._refreshEnchantsVisibility()
    local itemSlots = EUI_GEAR_SLOTS

    local showEnchants = (not EllesmereUIDB) or (EllesmereUIDB.showEnchants ~= false)

    for _, slotName in ipairs(itemSlots) do
        local slot = _G[slotName]
        if slot and GetFFD(slot).enchantLabel then
            if showEnchants then
                GetFFD(slot).enchantLabel:Show()
                if GetFFD(slot).enchantHoverFrame then GetFFD(slot).enchantHoverFrame:Show() end
            else
                GetFFD(slot).enchantLabel:Hide()
                if GetFFD(slot).enchantHoverFrame then GetFFD(slot).enchantHoverFrame:Hide() end
            end
        end
    end
end

function EllesmereUI._refreshItemLevelVisibility()
    local itemSlots = EUI_GEAR_SLOTS

    local showItemLevel = (not EllesmereUIDB) or (EllesmereUIDB.showItemLevel ~= false)

    for _, slotName in ipairs(itemSlots) do
        local slot = _G[slotName]
        if slot and GetFFD(slot).itemLevelLabel then
            if showItemLevel then
                GetFFD(slot).itemLevelLabel:Show()
            else
                GetFFD(slot).itemLevelLabel:Hide()
            end
        end
    end
    -- A hidden label is not written: read the slots again for its text.
    if showItemLevel and EllesmereUI._refreshCharSheetSlotLabels then EllesmereUI._refreshCharSheetSlotLabels() end
end
